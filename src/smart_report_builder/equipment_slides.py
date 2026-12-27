"""機器リスト xlsm から、評価レポートの機器リストとカメラ視野スライドへ書き込む。"""

from __future__ import annotations

import re
import threading
from contextvars import ContextVar
from copy import deepcopy
from dataclasses import dataclass
from pathlib import Path

from lxml import etree
from openpyxl import load_workbook
from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from smart_report_builder.imaging_template import set_slide_c_name, slide_c_name

_LIST_SHEET = "PPT機器リスト"
_FOV_SHEET = "カメラ視野と分解能"
_BLANK = "\u3000"
_TABLE_FONT_PT = 11
_STAGE = re.compile(r"^st\d+$")


@dataclass(frozen=True)
class _ListColumn:
    key: str
    lines: tuple[str, ...]
    weight: float
    minimum_pt: float
    source: int | None = None


def fill_equipment_slides(pptx_path: str | Path, xlsm_path: str | Path) -> None:
    """機器リストとカメラ視野を、評価レポートの該当スライドへ書き込む。"""
    report = Path(pptx_path)
    workbook = Path(xlsm_path)
    if not report.is_file():
        raise ValueError("評価レポートが見つかりません")
    if not workbook.is_file():
        raise ValueError("機器リストの xlsm が見つかりません")

    columns, list_rows = _load_equipment_sheet(workbook)
    fov_rows = read_camera_fov(workbook)
    presentation = Presentation(str(report))
    _fill_list_slide(presentation, columns, list_rows)
    _fill_fov_slide(presentation, fov_rows)
    presentation.save(str(report))


def read_equipment_list(path: str | Path) -> list[dict[str, str]]:
    _columns, items = _load_equipment_sheet(path)
    return items


def _load_equipment_sheet(path: str | Path) -> tuple[list[_ListColumn], list[dict[str, str]]]:
    workbook = load_workbook(Path(path), data_only=True, read_only=True)
    try:
        if _LIST_SHEET not in workbook.sheetnames:
            raise ValueError(f"シート「{_LIST_SHEET}」が見つかりません")
        sheet = workbook[_LIST_SHEET]
        rows = [list(row) for row in sheet.iter_rows(values_only=True)]
    finally:
        workbook.close()
    if len(rows) < 2:
        return [], []

    header = [_text(value) for value in rows[0]]
    sub = [_text(value) for value in rows[1]]

    def index_of(*labels: str) -> int | None:
        for index, value in enumerate(header):
            compact = _compact(value)
            if any(_compact(label) == compact for label in labels):
                return index
        return None

    no_i = index_of("No", "NO", "番号")
    category_i = index_of("カテゴリ")
    name_i = index_of("品名")
    model_i = index_of("型式")
    common_i = index_of("共通")
    total_i = index_of("合計")
    columns = _list_columns(header, sub, no_i, category_i, name_i, model_i, common_i, total_i)

    items: list[dict[str, str]] = []
    for row in rows[2:]:
        values = list(row)
        category = _text(values[category_i]) if category_i is not None and category_i < len(values) else ""
        name = _text(values[name_i]) if name_i is not None and name_i < len(values) else ""
        model = _text(values[model_i]) if model_i is not None and model_i < len(values) else ""
        if not category and not name and not model:
            continue
        station_sum = 0.0
        has_station = False
        quantities: dict[str, str] = {}
        for column in columns:
            if not column.key.startswith("cam:") or column.source is None:
                continue
            number = _number(values[column.source]) if column.source < len(values) else None
            if number is None or number == 0:
                quantities[column.key] = ""
                continue
            has_station = True
            station_sum += number
            quantities[column.key] = _format_number(number)
        common = (
            _qty_text(values[common_i])
            if common_i is not None and common_i < len(values)
            else ""
        )
        total = (
            _qty_text(values[total_i])
            if total_i is not None and total_i < len(values)
            else ""
        )
        item = {
            "no": _text(values[no_i]) if no_i is not None and no_i < len(values) else str(len(items) + 1),
            "category": category,
            "name": name,
            "model": model,
            "common": common if common else (_BLANK if has_station else ""),
            "station": _format_number(station_sum) if has_station else _BLANK,
            "total": total,
        }
        item.update(quantities)
        items.append(item)
    return columns, items


def _list_columns(header, sub, no_i, category_i, name_i, model_i, common_i, total_i) -> list[_ListColumn]:
    """見出しの結合セルをたどり、ステージとカメラを別の列として残す。"""
    columns: list[_ListColumn] = []
    fixed = (
        (no_i, "no", ("No",), 1.0, 26),
        (category_i, "category", ("カテゴリ",), 2.4, 92),
        (name_i, "name", ("品名",), 4.4, 90),
        (model_i, "model", ("型式",), 3.2, 78),
        (common_i, "common", ("共通",), 1.15, 28),
    )
    for index, key, lines, weight, minimum in fixed:
        if index is None:
            continue
        columns.append(_ListColumn(key, lines, weight, minimum))
    stage = ""
    width = max(len(header), len(sub))
    for index in range(width):
        label = header[index] if index < len(header) else ""
        compact = _compact(label)
        if compact == "合計":
            break
        if _STAGE.fullmatch(compact):
            stage = re.sub(r"\s+", "", label).upper()
        camera = sub[index] if index < len(sub) else ""
        if not camera.lower().startswith("cam"):
            continue
        columns.append(
            _ListColumn(
                f"cam:{camera}",
                (stage or "ST1", camera),
                1.35,
                38,
                index,
            )
        )
    if total_i is not None:
        columns.append(_ListColumn("total", ("合計",), 1.15, 28))
    return columns


_fast_strings = ContextVar("srb_fast_workbook_strings", default=False)
_strings_lock = threading.Lock()
_strings_installed = False


def _read_shared_strings(xml_source) -> list[str]:
    """書式情報をオブジェクトにせず、共有文字列の本文だけを読む。"""
    from openpyxl.xml.constants import SHEET_MAIN_NS

    string_tag = "{%s}si" % SHEET_MAIN_NS
    strings = []
    parser = etree.XMLParser(resolve_entities=False, no_network=True)
    root = etree.parse(xml_source, parser).getroot()
    nodes = root.iter(string_tag)
    for node in nodes:
        plain = None
        runs = []
        for child in node:
            tag = child.tag
            if not isinstance(tag, str):
                continue
            local = tag.rsplit("}", 1)[-1]
            if local == "t":
                plain = child.text
            elif local == "r":
                run = None
                for part in child:
                    if isinstance(part.tag, str) and part.tag.rsplit("}", 1)[-1] == "t":
                        run = part.text
                if run is not None:
                    runs.append(run)
        text = (plain or "") + "".join(runs)
        strings.append(text.replace("x005F_", ""))
    return strings


def _load_fov_workbook(path: str | Path):
    global _strings_installed
    from openpyxl.reader import excel

    with _strings_lock:
        if not _strings_installed:
            original = excel.read_string_table

            def reader(xml_source):
                if _fast_strings.get():
                    return _read_shared_strings(xml_source)
                return original(xml_source)

            excel.read_string_table = reader
            _strings_installed = True
    token = _fast_strings.set(True)
    try:
        return load_workbook(Path(path), data_only=True, read_only=True)
    finally:
        _fast_strings.reset(token)


def read_camera_fov(path: str | Path) -> list[dict[str, str]]:
    workbook = _load_fov_workbook(path)
    try:
        if _FOV_SHEET not in workbook.sheetnames:
            raise ValueError(f"シート「{_FOV_SHEET}」が見つかりません")
        sheet = workbook[_FOV_SHEET]
        rows = [list(row) for row in sheet.iter_rows(values_only=True)]
    finally:
        workbook.close()
    if len(rows) < 2:
        return []

    header = [_text(value) for value in rows[0]]

    def index_of(*labels: str) -> int | None:
        for index, value in enumerate(header):
            compact = _compact(value)
            if any(_compact(label) in compact for label in labels):
                return index
        return None

    chassis_i = index_of("筐体", "St", "ST")
    cam_i = index_of("Cam")
    camera_i = index_of("カメラ")
    partial_i = index_of("パーシャル")
    mag_i = index_of("倍率")
    fov_i = index_of("視野")
    res_i = index_of("分解能")
    shutter_i = index_of("シャッター")

    items: list[dict[str, str]] = []
    for row in rows[2:]:
        values = list(row)
        camera = _camera_label(
            values[camera_i] if camera_i is not None and camera_i < len(values) else ""
        )
        if not camera:
            continue
        items.append(
            {
                "chassis": _text(values[chassis_i]) if chassis_i is not None and chassis_i < len(values) else "",
                "cam": _text(values[cam_i]) if cam_i is not None and cam_i < len(values) else "",
                "camera": camera,
                "partial": _text(values[partial_i]) if partial_i is not None and partial_i < len(values) else "",
                "mag": _format_value(values[mag_i]) if mag_i is not None and mag_i < len(values) else "",
                "fov": _text(values[fov_i]) if fov_i is not None and fov_i < len(values) else "",
                "resolution": _format_value(values[res_i]) if res_i is not None and res_i < len(values) else "",
                "shutter": _text(values[shutter_i]) if shutter_i is not None and shutter_i < len(values) else "",
            }
        )
    return items


def _fill_list_slide(
    presentation: Presentation,
    columns: list[_ListColumn],
    items: list[dict[str, str]],
) -> None:
    slide = _find_slide(
        presentation,
        "Slide_List",
        title_texts={"機器リスト"},
        header_tokens=("カテゴリ", "品名", "型式"),
    )
    if slide is None:
        raise ValueError("機器リストのスライドが見つかりません")
    set_slide_c_name(slide, "Slide_List")
    if not columns:
        return
    from smart_report_builder.equipment_tables import _saved_table, single_line, write_paginated_table

    table_shape, _meta = _saved_table(slide)
    if table_shape is None:
        table_shape = _find_table(slide, header_tokens=("カテゴリ", "品名", "型式"))
    keys = [column.key for column in columns]
    # 同じカメラ名が複数あっても列を区別する。
    unique_keys = _unique_keys(keys)
    headers = [single_line("\n".join(column.lines)) for column in columns]
    body = [[item.get(column.key, "") for column in columns] for item in items]

    def anchors(*names):
        return [index for index, key in enumerate(keys) if key in names]

    options = []
    for option in (
        anchors("no", "category", "name", "model"),
        anchors("no", "name", "model"),
        anchors("no", "name"),
        anchors("no"),
    ):
        if option and option not in options:
            options.append(option)
    if not options:
        options = [[0]] if len(columns) > 1 else [[]]

    write_paginated_table(
        presentation, slide, table_shape,
        kind="Slide_List",
        headers=headers,
        body=body,
        column_keys=unique_keys,
        anchor_options=options,
        fallback_top_pt=70,
    )
    _remove_content_placeholders(slide)
    _contain_other_tables(presentation, slide)


def _separate_fov_reference(presentation: Presentation, slide) -> None:
    """カメラ視野の表と重なった参考表を、その下へ移す。"""
    from smart_report_builder.equipment_tables import _saved_table

    target, meta = _saved_table(slide)
    if target is None:
        return
    bottom = (meta or {}).get("bottom") or _table_bottom_limit(presentation, slide)
    for shape in slide.shapes:
        if not shape.has_table or shape.shape_id == target.shape_id:
            continue
        if not (
            _table_matches(shape.table, ("ピクセルサイズ",))
            or _table_matches(shape.table, ("転送時間",))
        ):
            continue
        overlaps = (
            shape.left < target.left + target.width
            and target.left < shape.left + shape.width
            and shape.top < target.top + target.height
            and target.top < shape.top + shape.height
        )
        if not overlaps:
            continue
        top = int(target.top) + int(target.height) + int(Pt(10))
        limit = int(bottom)
        middle = []
        for other in slide.shapes:
            if other.has_text_frame and other.text_frame.text.strip() and other.top is not None:
                if int(other.top) <= top:
                    continue
                if int(other.top) >= int(presentation.slide_height * 0.8):
                    limit = min(limit, int(other.top) - int(Pt(8)))
                else:
                    middle.append(other)
        middle.sort(key=lambda other: int(other.top))
        middle_height = sum(int(other.height) + int(Pt(6)) for other in middle)
        available = limit - top - middle_height
        if available < int(Pt(40)):
            continue
        height = min(int(shape.height), available)
        shape.top = top
        if height != int(shape.height):
            shape.height = height
            _distribute_row_heights(shape.table, height)
        cursor = top + height + int(Pt(6))
        for other in middle:
            if int(other.top) < cursor:
                other.top = cursor
            cursor = int(other.top) + int(other.height) + int(Pt(6))


def _unique_keys(keys: list[str]) -> list[str]:
    counts: dict[str, int] = {}
    result = []
    for key in keys:
        count = counts.get(key, 0)
        counts[key] = count + 1
        result.append(key if count == 0 else f"{key}#{count}")
    return result


def _contain_other_tables(presentation: Presentation, slide) -> None:
    """参考表だけを従来どおり調整し、1行表示にした表の書式を保つ。"""
    from smart_report_builder.equipment_tables import _saved_table

    target, _meta = _saved_table(slide)
    if target is None:
        _contain_overflowing_tables(presentation, slide)
        return
    _contain_overflowing_tables(presentation, slide, protected=target)


def _fill_fov_slide(presentation: Presentation, items: list[dict[str, str]]) -> None:
    slide = _find_slide(
        presentation,
        "Slide_FOV",
        title_texts={"カメラ視野と分解能"},
        header_tokens=("パーシャル", "分解能"),
    )
    if slide is None:
        raise ValueError("カメラ視野のスライドが見つかりません")
    set_slide_c_name(slide, "Slide_FOV")
    from smart_report_builder.equipment_tables import _continuations, _saved_table, write_paginated_table

    table_shape, meta = _saved_table(slide)
    if table_shape is None and meta is None:
        table_shape = _find_table(
            slide,
            header_tokens=("パーシャル", "分解能"),
            exclude_tokens=("ピクセルサイズ", "転送時間"),
        )
    if table_shape is None:
        if meta is not None:
            return
        raise ValueError("カメラ視野の表が見つかりません")
    table = table_shape.table
    if meta and meta.get("source_headers"):
        headers = list(meta["source_headers"])
    else:
        headers = [table.cell(0, col).text.strip() for col in range(len(table.columns))]

    # 対応する入力項目のない列は、既存の値を保持する。
    unknown: dict[tuple[int, int], str] = {}
    if meta:
        for page in [slide, *_continuations(presentation, "Slide_FOV")]:
            page_shape, page_meta = _saved_table(page)
            if page_shape is None or not page_meta:
                continue
            offset = page_meta.get("row_offset", 0)
            for c, key in enumerate(page_meta.get("columns", [])):
                if key.startswith("unknown:"):
                    col = int(key.split(":")[1])
                    for r in range(1, len(page_shape.table.rows)):
                        if c < len(page_shape.table.columns):
                            unknown[(offset + r - 1, col)] = page_shape.table.cell(r, c).text
    else:
        for col, header in enumerate(headers):
            if _fov_column_key(header) is None:
                for r in range(1, len(table.rows)):
                    unknown[(r - 1, col)] = table.cell(r, col).text

    column_keys = []
    for col, header in enumerate(headers):
        key = _fov_column_key(header)
        column_keys.append(key if key is not None else f"unknown:{col}")

    body = []
    for row_index, item in enumerate(items):
        mapping = {
            "st": item["chassis"],
            "筐体": item["chassis"],
            "no": str(row_index + 1),
            "cam": item["cam"],
            "カメラ": item["camera"],
            "パーシャル": item["partial"],
            "倍率": item["mag"],
            "レンズ倍率": item["mag"],
            "視野": item["fov"],
            "カメラ視野": item["fov"],
            "分解能": item["resolution"],
            "シャッター": item["shutter"],
        }
        row = []
        for col, key in enumerate(column_keys):
            if key.startswith("unknown:"):
                row.append(unknown.get((row_index, col), ""))
            else:
                row.append(mapping.get(key, ""))
        body.append(row)

    options = []
    for names in (("st", "筐体", "no", "カメラ"), ("no", "カメラ"), ("no",), ("st", "筐体")):
        option = [index for index, key in enumerate(column_keys) if key in names]
        if option and option not in options:
            options.append(option)
    if not options:
        options = [[0]] if len(headers) > 1 else [[]]

    write_paginated_table(
        presentation, slide, table_shape,
        kind="Slide_FOV",
        headers=headers,
        body=body,
        column_keys=_unique_keys(column_keys),
        anchor_options=options,
        fallback_top_pt=64,
    )
    _contain_other_tables(presentation, slide)
    _separate_fov_reference(presentation, slide)


def _slide_margin(presentation: Presentation) -> int:
    """横テンプレートと同じ比率で、スライド端から表を離す。"""
    return max(int(Pt(16)), int(presentation.slide_width * 0.045))


def _fitted_origin(presentation: Presentation, shape, fallback_top_pt: float) -> tuple[int, int, int]:
    margin = _slide_margin(presentation)
    slide_width = int(presentation.slide_width)
    if shape is None:
        return margin, int(Pt(fallback_top_pt)), slide_width - (2 * margin)
    left, top, width = int(shape.left), int(shape.top), int(shape.width)
    right = left + width
    if left < margin or right > slide_width - margin:
        return margin, top, slide_width - (2 * margin)
    return left, top, width


def _allocate_widths(total: int, weights: list[float], minimums: list[int]) -> list[int]:
    count = len(weights)
    if count == 0:
        return []
    if total <= count:
        return [1] * (count - 1) + [max(1, total - count + 1)]
    requested = [max(1, int(minimum)) for minimum in minimums]
    if sum(requested) > total:
        factor = total / sum(requested)
        requested = [max(1, int(minimum * factor)) for minimum in requested]
    safe_minimums = requested
    weight_sum = sum(weights) or 1.0
    widths = [weights[index] / weight_sum * total for index in range(count)]
    for _ in range(6):
        deficit = 0.0
        spare_indexes = []
        for index, minimum in enumerate(safe_minimums):
            if widths[index] < minimum:
                deficit += minimum - widths[index]
                widths[index] = float(minimum)
            else:
                spare_indexes.append(index)
        if deficit <= 1:
            break
        spare = sum(widths[index] - safe_minimums[index] for index in spare_indexes)
        if spare <= 1:
            break
        for index in spare_indexes:
            room = widths[index] - safe_minimums[index]
            widths[index] -= deficit * room / spare
    integers = [max(1, int(width)) for width in widths]
    integers[-1] += total - sum(integers)
    if integers[-1] < 1:
        integers[0] = max(1, integers[0] + integers[-1] - 1)
        integers[-1] = 1
    return integers


def _table_bottom_limit(presentation: Presentation, slide=None) -> int:
    """表の下端上限(EMU)。本文プレースホルダがあればその下端、なければフッター余白を残す。"""
    footer = max(_slide_margin(presentation), int(Pt(40)))
    limit = int(presentation.slide_height) - footer
    if slide is None:
        return limit
    for shape in slide.shapes:
        try:
            if not getattr(shape, "is_placeholder", False):
                continue
            if shape.placeholder_format.idx != 1 and "コンテンツ" not in (shape.name or ""):
                continue
            if shape.top is None or shape.height is None:
                continue
            return min(limit, int(shape.top) + int(shape.height))
        except Exception:
            continue
    return limit


def _contain_overflowing_tables(presentation: Presentation, slide, protected=None) -> None:
    """スライドの外にはみ出した表を、空いている範囲へ縮めて戻す。"""
    margin = _slide_margin(presentation)
    slide_width = int(presentation.slide_width)
    bottom_limit = _table_bottom_limit(presentation, slide)
    fitting = []
    overflowing = []
    for shape in slide.shapes:
        if not shape.has_table:
            continue
        right = int(shape.left) + int(shape.width)
        bottom = int(shape.top) + int(shape.height)
        horizontal_ok = int(shape.left) >= margin - 4000 and right <= slide_width - margin + 4000
        vertical_ok = bottom <= bottom_limit + 4000
        if (horizontal_ok and vertical_ok) or (
            protected is not None and shape.shape_id == protected.shape_id
        ):
            fitting.append(shape)
        else:
            overflowing.append(shape)
    cursor = margin
    for shape in fitting:
        cursor = max(cursor, int(shape.top) + int(shape.height))
    for shape in overflowing:
        width = slide_width - (2 * margin)
        top = min(int(shape.top), cursor + int(Pt(8))) if fitting else int(shape.top)
        top = max(margin, top)
        available = bottom_limit - top
        if available < int(Pt(70)):
            top = max(margin, bottom_limit - int(Pt(70)))
            available = bottom_limit - top
        if available < int(Pt(40)):
            continue
        height = min(int(shape.height), available)
        shape.left = margin if int(shape.left) < margin - 4000 or int(shape.left) + int(shape.width) > slide_width - margin + 4000 else int(shape.left)
        if shape.left == margin:
            shape.width = width
            _scale_grid(shape.table, width)
        shape.top = top
        shape.height = height
        _distribute_row_heights(shape.table, height)
        _resize_fonts(shape.table, 8)
        cursor = top + height


def _set_grid(table, widths: list[int]) -> None:
    grid = table._tbl.find(qn("a:tblGrid"))
    for column in list(grid.findall(qn("a:gridCol"))):
        grid.remove(column)
    for width in widths:
        column = etree.SubElement(grid, qn("a:gridCol"))
        column.set("w", str(int(width)))


def _scale_grid(table, total: int) -> None:
    columns = table._tbl.find(qn("a:tblGrid")).findall(qn("a:gridCol"))
    current = sum(int(column.get("w") or 0) for column in columns)
    if not columns or current <= 0:
        return
    _set_grid(table, _allocate_widths(total, [int(column.get("w") or 1) for column in columns], [1] * len(columns)))


def _set_row_heights(table, heights: list[int]) -> None:
    for row, height in zip(table._tbl.findall(qn("a:tr")), heights):
        row.set("h", str(int(height)))


def _distribute_row_heights(table, total: int) -> None:
    rows = table._tbl.findall(qn("a:tr"))
    if not rows:
        return
    each = max(1, total // len(rows))
    heights = [each] * len(rows)
    heights[-1] += total - sum(heights)
    _set_row_heights(table, heights)


def _resize_fonts(table, font_pt: float) -> None:
    hundredths = str(int(round(font_pt * 100)))
    for row in table.rows:
        for cell in row.cells:
            body = cell.text_frame._txBody
            properties = body.find(qn("a:bodyPr"))
            if properties is None:
                properties = etree.Element(qn("a:bodyPr"))
                body.insert(0, properties)
            properties.set("wrap", "square")
            for key in ("lIns", "tIns", "rIns", "bIns"):
                properties.set(key, "0")
            for run_properties in body.findall(".//" + qn("a:rPr")):
                run_properties.set("sz", hundredths)
            for end in body.findall(".//" + qn("a:endParaRPr")):
                end.set("sz", hundredths)
            cell_properties = cell._tc.find(qn("a:tcPr"))
            if cell_properties is None:
                cell_properties = etree.SubElement(cell._tc, qn("a:tcPr"))
            for key in ("marL", "marR", "marT", "marB"):
                cell_properties.set(key, "0")


def _find_slide(presentation: Presentation, name: str, *, title_texts: set[str], header_tokens: tuple[str, ...]):
    named = next((slide for slide in presentation.slides if slide_c_name(slide) == name), None)
    if named is not None:
        return named
    for slide in presentation.slides:
        for shape in slide.shapes:
            if shape.has_text_frame and _compact(_plain(shape)) in {_compact(text) for text in title_texts}:
                return slide
            if shape.has_table and _table_matches(shape.table, header_tokens):
                return slide
    return None


def _find_table(slide, *, header_tokens: tuple[str, ...], exclude_tokens: tuple[str, ...] = ()):
    for shape in slide.shapes:
        if not shape.has_table:
            continue
        if exclude_tokens and _table_matches(shape.table, exclude_tokens):
            continue
        if header_tokens and not _table_matches(shape.table, header_tokens):
            continue
        if not header_tokens:
            return shape
        return shape
    return None


def _table_matches(table, tokens: tuple[str, ...]) -> bool:
    if not table.rows:
        return False
    header = " ".join(_header_text(cell) for cell in table.rows[0].cells)
    compact = _compact(header)
    return all(_compact(token) in compact for token in tokens)


def _remove_content_placeholders(slide) -> None:
    """機器リスト表の下に残るコンテンツプレースホルダ(大見出し)を消す。"""
    for shape in list(slide.shapes):
        if not getattr(shape, "is_placeholder", False):
            continue
        try:
            if shape.placeholder_format.idx != 1:
                continue
        except Exception:
            continue
        element = shape._element
        parent = element.getparent()
        if parent is not None:
            parent.remove(element)


def _set_cell_lines(cell, lines: list[str], font_pt: float, bold: bool = False) -> None:
    body = cell.text_frame._txBody
    properties = body.find(qn("a:bodyPr"))
    if properties is None:
        properties = etree.Element(qn("a:bodyPr"))
        body.insert(0, properties)
    properties.set("wrap", "square")
    for key in ("lIns", "tIns", "rIns", "bIns"):
        properties.set(key, "0")
    for child in list(properties):
        # autofit があると行高が暴れる
        if "autofit" in child.tag.lower() or child.tag.endswith("Autofit"):
            properties.remove(child)
    prototype = body.find(".//" + qn("a:rPr"))
    prototype = None if prototype is None else deepcopy(prototype)
    if prototype is not None:
        prototype.set("sz", str(int(round(font_pt * 100))))
        if bold:
            prototype.set("b", "1")
        else:
            prototype.attrib.pop("b", None)
    for paragraph in list(body.findall(qn("a:p"))):
        body.remove(paragraph)
    hundredths = str(int(round(font_pt * 100)))
    cell_lines = lines or [""]
    # 空白セルも同じフォントサイズの run を必ず持ち、行高が暴れないようにする
    for line in cell_lines:
        paragraph = etree.SubElement(body, qn("a:p"))
        paragraph_properties = etree.SubElement(paragraph, qn("a:pPr"))
        paragraph_properties.set("algn", "l")
        spc = etree.SubElement(paragraph_properties, qn("a:spcBef"))
        etree.SubElement(spc, qn("a:spcPts")).set("val", "0")
        spc = etree.SubElement(paragraph_properties, qn("a:spcAft"))
        etree.SubElement(spc, qn("a:spcPts")).set("val", "0")
        ln = etree.SubElement(paragraph_properties, qn("a:lnSpc"))
        etree.SubElement(ln, qn("a:spcPct")).set("val", "100000")
        run = etree.SubElement(paragraph, qn("a:r"))
        if prototype is not None:
            run.append(deepcopy(prototype))
        else:
            run_properties = etree.SubElement(run, qn("a:rPr"))
            run_properties.set("lang", "ja-JP")
            run_properties.set("sz", hundredths)
            run_properties.set("dirty", "0")
            if bold:
                run_properties.set("b", "1")
            for tag in ("latin", "ea"):
                face = etree.SubElement(run_properties, qn(f"a:{tag}"))
                face.set("typeface", "游ゴシック")
        text = etree.SubElement(run, qn("a:t"))
        text.text = line
        end = etree.SubElement(paragraph, qn("a:endParaRPr"))
        end.set("lang", "ja-JP")
        end.set("sz", hundredths)
    cell_properties = cell._tc.find(qn("a:tcPr"))
    if cell_properties is None:
        cell_properties = etree.SubElement(cell._tc, qn("a:tcPr"))
    for key in ("marL", "marR", "marT", "marB"):
        cell_properties.set(key, "0")
    cell_properties.set("anchor", "ctr")


def _fov_column_key(header: str) -> str | None:
    compact = _compact(header)
    if compact in {"st", "筐体"}:
        return "st"
    if compact in {"no", "番号"}:
        return "no"
    if compact == "cam":
        return "cam"
    if "カメラ" in compact and "視野" not in compact:
        return "カメラ"
    if "パーシャル" in compact:
        return "パーシャル"
    if "倍率" in compact:
        return "倍率"
    if "視野" in compact:
        return "視野"
    if "分解能" in compact:
        return "分解能"
    if "シャッター" in compact:
        return "シャッター"
    return None


def _header_text(cell) -> str:
    return "".join(
        run.text
        for paragraph in cell.text_frame.paragraphs
        for run in paragraph.runs
    ).replace("\x0b", "\n").strip()


def _plain(shape) -> str:
    return "\n".join(
        "".join(run.text for run in paragraph.runs)
        for paragraph in shape.text_frame.paragraphs
    )


def _camera_label(value) -> str:
    text = _text(value).replace("\r", "")
    if not text:
        return ""
    if " / " in text:
        return text.split(" / ", 1)[1].strip()
    if "\n" in text:
        parts = [part.strip() for part in text.split("\n") if part.strip()]
        if len(parts) >= 2:
            return parts[-1]
        return parts[0] if parts else ""
    return text


def _qty_text(value) -> str:
    number = _number(value)
    if number is None:
        text = _text(value)
        return text
    return _format_number(number)


def _format_value(value) -> str:
    number = _number(value)
    if number is None:
        return _text(value)
    return _format_number(number)


def _format_number(value: float) -> str:
    if abs(value - round(value)) < 1e-9:
        return str(int(round(value)))
    text = f"{value:.4f}".rstrip("0").rstrip(".")
    return text


def _number(value) -> float | None:
    if value is None or value == "":
        return None
    if isinstance(value, (int, float)):
        return float(value)
    text = str(value).strip().replace(",", "")
    if not text:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def _text(value) -> str:
    if value is None:
        return ""
    return str(value).strip()


def _compact(text: str) -> str:
    return (
        text.replace("\n", "")
        .replace("\r", "")
        .replace("\x0b", "")
        .replace(" ", "")
        .replace("\u3000", "")
        .replace("\t", "")
        .lower()
    )
