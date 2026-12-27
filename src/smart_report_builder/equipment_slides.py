"""機器リスト xlsm から、評価レポートの機器リストとカメラ視野スライドへ書き込む。"""

from __future__ import annotations

import math
import re
import threading
import unicodedata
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
    table_shape = _find_table(slide, header_tokens=("カテゴリ", "品名", "型式"))
    header_lines = [list(column.lines) for column in columns]
    body = [[item.get(column.key, "") for column in columns] for item in items]
    _write_fitted_table(
        presentation,
        slide,
        table_shape,
        header_lines,
        body,
        [column.weight for column in columns],
        [column.minimum_pt for column in columns],
        fallback_top_pt=70,
        no_wrap_columns={index for index, column in enumerate(columns) if column.key in {"category", "model"}},
    )
    _remove_content_placeholders(slide)
    _contain_overflowing_tables(presentation, slide)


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
    table_shape = _find_table(
        slide,
        header_tokens=("パーシャル", "分解能"),
        exclude_tokens=("ピクセルサイズ", "転送時間"),
    )
    if table_shape is None:
        raise ValueError("カメラ視野の表が見つかりません")
    table = table_shape.table
    headers = [_header_text(table.cell(0, col)) for col in range(len(table.columns))]
    _ensure_table_rows(table, max(len(items) + 1, 2))
    for row_index, item in enumerate(items, start=1):
        mapping = {
            "st": item["chassis"],
            "筐体": item["chassis"],
            "no": str(row_index),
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
        for col, header in enumerate(headers):
            key = _fov_column_key(header)
            if key is None:
                continue
            _set_cell_text(table.cell(row_index, col), mapping.get(key, ""))
    for row_index in range(len(items) + 1, len(table.rows)):
        for col in range(len(table.columns)):
            _set_cell_text(table.cell(row_index, col), "")
    _refit_table(presentation, table_shape, _fov_weight, _fov_min_pt, slide)
    _contain_overflowing_tables(presentation, slide)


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


def _char_em(char: str) -> float:
    if char.isspace():
        return 0.35
    kind = unicodedata.east_asian_width(char)
    if kind in {"F", "W"}:
        return 1.0
    if kind == "A":
        return 0.9
    return 0.55


def _text_width_pt(text: str, font_pt: float) -> float:
    return sum(font_pt * _char_em(char) for char in text)


def _lines_needed(text: str, width_pt: float, font_pt: float) -> int:
    usable = max(4.0, width_pt - 2.0)
    total = 0
    for part in text.split("\n") if text else [""]:
        if not part:
            total += 1
            continue
        total += max(1, math.ceil((_text_width_pt(part, font_pt) / usable) - 1e-9))
    return total


def _choose_font_pt(
    header_lines: list[list[str]],
    body: list[list[str]],
    widths_pt: list[float],
    no_wrap_columns: set[int] | None = None,
    *,
    available_height: int | None = None,
) -> float:
    no_wrap = no_wrap_columns or set()

    def fits_wrap(font_pt: float, body_lines: int) -> bool:
        for index, (lines, width) in enumerate(zip(header_lines, widths_pt)):
            allowed = 1 if index in no_wrap else max(2, len([line for line in lines if line]))
            if _lines_needed("\n".join(lines), width, font_pt) > allowed:
                return False
        for row in body:
            for index, (text, width) in enumerate(zip(row, widths_pt)):
                allowed = 1 if index in no_wrap else body_lines
                if _lines_needed(text, width, font_pt) > allowed:
                    return False
        return True

    # PowerPoint は行高を「最小」扱いして文字で伸ばす。行高見積もりに PPT 分を織り込む。
    candidates = (9, 8, 7, 6, 5)
    for font_pt in candidates:
        size = float(font_pt)
        if not fits_wrap(size, 2):
            continue
        if available_height is None:
            return size
        heights = _forced_heights(header_lines, body, widths_pt, size, available_height)
        if sum(heights) <= available_height:
            return size
    return 5.0


def _row_height(text: str, width_pt: float, font_pt: float) -> int:
    lines = max(1, _lines_needed(text, width_pt, font_pt))
    # PowerPoint が日本語フォントで伸ばしても収まるよう、文字より一段高い行にする
    return int(Pt(max(font_pt + 5.0, lines * (font_pt + 4.0) + 2.0)))


def _natural_heights(
    header_lines: list[list[str]],
    body: list[list[str]],
    widths_pt: list[float],
    font_pt: float,
) -> list[int]:
    heights = [
        max(_row_height("\n".join(lines), column_width, font_pt) for lines, column_width in zip(header_lines, widths_pt))
    ]
    for row in body:
        heights.append(max(_row_height(text, column_width, font_pt) for text, column_width in zip(row, widths_pt)))
    return heights


def _forced_heights(
    header_lines: list[list[str]],
    body: list[list[str]],
    widths_pt: list[float],
    font_pt: float,
    available_height: int,
) -> list[int]:
    """本文に合わせて行高を決め、スライド内に必ず収まるよう上限を掛ける。"""
    heights = _natural_heights(header_lines, body, widths_pt, font_pt)
    total = sum(heights)
    if total <= available_height:
        return heights
    # 均等に圧縮(ヘッダも本文も同じ比率)。下限は PPT でも文字が切れない程度。
    min_body = int(Pt(max(11.0, font_pt + 4.0)))
    min_head = int(Pt(max(13.0, font_pt + 6.0)))
    mins = [min_head] + [min_body] * (len(heights) - 1)
    factor = available_height / total
    scaled = [max(mins[i], int(h * factor)) for i, h in enumerate(heights)]
    overflow = sum(scaled) - available_height
    index = len(scaled) - 1
    while overflow > 0 and index >= 0:
        cut = min(overflow, scaled[index] - mins[index])
        if cut > 0:
            scaled[index] -= cut
            overflow -= cut
        index -= 1
    return scaled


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


def _cap_heights(presentation: Presentation, top: int, heights: list[int], slide=None) -> list[int]:
    available = _table_bottom_limit(presentation, slide) - top
    if not heights or sum(heights) <= available or available <= 0:
        return heights
    factor = available / sum(heights)
    min_h = int(Pt(9))
    scaled = [max(min_h, int(height * factor)) for height in heights]
    overflow = sum(scaled) - available
    index = len(scaled) - 1
    while overflow > 0 and index >= 0:
        reducible = scaled[index] - min_h
        if reducible > 0:
            cut = min(reducible, overflow)
            scaled[index] -= cut
            overflow -= cut
        index -= 1
    return scaled


def _write_fitted_table(
    presentation: Presentation,
    slide,
    shape,
    header_lines: list[list[str]],
    body: list[list[str]],
    weights: list[float],
    minimums_pt: list[float],
    fallback_top_pt: float,
    no_wrap_columns: set[int] | None = None,
):
    column_count = len(header_lines)
    row_count = max(2, len(body) + 1)
    left, top, width = _fitted_origin(presentation, shape, fallback_top_pt)
    widths = _allocate_widths(width, weights, [int(Pt(value)) for value in minimums_pt])
    width_pt = [value / 12700 for value in widths]
    available = max(1, _table_bottom_limit(presentation, slide) - top)
    font_pt = _choose_font_pt(
        header_lines, body, width_pt, no_wrap_columns=no_wrap_columns, available_height=available,
    )
    heights = _forced_heights(header_lines, body, width_pt, font_pt, available)
    while len(heights) < row_count:
        heights.append(heights[-1] if heights else int(Pt(12)))
    heights = _cap_heights(presentation, top, heights, slide)
    height = min(sum(heights), available)
    if shape is None:
        shape = slide.shapes.add_table(row_count, column_count, left, top, width, height)
    shape.left = left
    shape.top = top
    shape.width = sum(widths)
    shape.height = height
    table = shape.table
    _ensure_table_rows(table, row_count)
    _match_cell_count(table, column_count)
    _set_grid(table, widths)
    for column, lines in enumerate(header_lines):
        _set_cell_lines(table.cell(0, column), lines, font_pt, bold=True)
    for row_index, row in enumerate(body, start=1):
        for column, text in enumerate(row):
            _set_cell_lines(table.cell(row_index, column), [text], font_pt)
    for row_index in range(len(body) + 1, row_count):
        for column in range(column_count):
            _set_cell_lines(table.cell(row_index, column), [""], font_pt)
    _set_row_heights(table, heights)
    return shape


def _refit_table(presentation: Presentation, shape, weight_of, minimum_of, slide=None) -> None:
    table = shape.table
    column_count = len(table.columns)
    row_count = len(table.rows)
    if column_count == 0 or row_count == 0:
        return
    texts = [
        [_header_text(table.cell(row, column)) for column in range(column_count)]
        for row in range(row_count)
    ]
    headers = [[text] for text in texts[0]]
    body = texts[1:]
    weights = [weight_of(text) for text in texts[0]]
    minimums = [int(Pt(minimum_of(text))) for text in texts[0]]
    left, top, width = _fitted_origin(presentation, shape, 64)
    widths = _allocate_widths(width, weights, minimums)
    width_pt = [value / 12700 for value in widths]
    available = max(1, _table_bottom_limit(presentation, slide) - top)
    font_pt = _choose_font_pt(headers, body, width_pt, available_height=available)
    heights = _forced_heights(headers, body, width_pt, font_pt, available)
    heights = _cap_heights(presentation, top, heights, slide)
    shape.left = left
    shape.top = top
    shape.width = sum(widths)
    shape.height = min(sum(heights), available)
    _set_grid(table, widths)
    _resize_fonts(table, font_pt)
    _set_row_heights(table, heights)


def _fov_weight(header: str) -> float:
    key = _fov_column_key(header) or ""
    return {
        "st": 0.7,
        "no": 0.7,
        "cam": 1.3,
        "カメラ": 3.6,
        "パーシャル": 1.5,
        "倍率": 1.4,
        "視野": 2.3,
        "分解能": 1.7,
        "シャッター": 2.0,
    }.get(key, 1.2)


def _fov_min_pt(header: str) -> float:
    key = _fov_column_key(header) or ""
    if key in {"st", "no"}:
        return 22
    if key == "カメラ":
        return 78
    if key == "視野":
        return 72
    if key == "シャッター":
        return 58
    return 42


def _contain_overflowing_tables(presentation: Presentation, slide) -> None:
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
        if horizontal_ok and vertical_ok:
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


def _match_cell_count(table, column_count: int) -> None:
    for row in table._tbl.findall(qn("a:tr")):
        cells = row.findall(qn("a:tc"))
        if not cells:
            continue
        while len(cells) < column_count:
            cloned = deepcopy(cells[-1])
            row.append(cloned)
            cells.append(cloned)
        while len(cells) > column_count:
            row.remove(cells[-1])
            cells.pop()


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


def _ensure_table_rows(table, row_count: int) -> None:
    tbl = table._tbl
    rows = tbl.findall(qn("a:tr"))
    if not rows:
        raise ValueError("表に行がありません")
    while len(rows) < row_count:
        cloned = deepcopy(rows[-1])
        for text in cloned.findall(".//" + qn("a:t")):
            text.text = ""
        tbl.append(cloned)
        rows = tbl.findall(qn("a:tr"))
    while len(rows) > row_count:
        tbl.remove(rows[-1])
        rows = tbl.findall(qn("a:tr"))


def _set_cell_text(cell, text: str) -> None:
    _set_cell_lines(cell, ["" if text is None else str(text)], _TABLE_FONT_PT)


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
