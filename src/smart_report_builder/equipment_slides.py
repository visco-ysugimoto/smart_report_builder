"""機器リスト xlsm から、評価レポートの機器リストとカメラ視野スライドへ書き込む。"""

from __future__ import annotations

from copy import deepcopy
from pathlib import Path

from lxml import etree
from openpyxl import load_workbook
from pptx import Presentation
from pptx.enum.text import PP_ALIGN
from pptx.oxml.ns import qn
from pptx.util import Emu, Pt

from smart_report_builder.imaging_template import set_slide_c_name, slide_c_name

_LIST_SHEET = "PPT機器リスト"
_FOV_SHEET = "カメラ視野と分解能"
_BLANK = "\u3000"
_TABLE_FONT_PT = 11


def fill_equipment_slides(pptx_path: str | Path, xlsm_path: str | Path) -> None:
    """機器リストとカメラ視野を、評価レポートの該当スライドへ書き込む。"""
    report = Path(pptx_path)
    workbook = Path(xlsm_path)
    if not report.is_file():
        raise ValueError("評価レポートが見つかりません")
    if not workbook.is_file():
        raise ValueError("機器リストの xlsm が見つかりません")

    list_rows = read_equipment_list(workbook)
    fov_rows = read_camera_fov(workbook)
    presentation = Presentation(str(report))
    _fill_list_slide(presentation, list_rows)
    _fill_fov_slide(presentation, fov_rows)
    presentation.save(str(report))


def read_equipment_list(path: str | Path) -> list[dict[str, str]]:
    workbook = load_workbook(Path(path), data_only=True, read_only=True)
    try:
        if _LIST_SHEET not in workbook.sheetnames:
            raise ValueError(f"シート「{_LIST_SHEET}」が見つかりません")
        sheet = workbook[_LIST_SHEET]
        rows = [list(row) for row in sheet.iter_rows(values_only=True)]
    finally:
        workbook.close()
    if len(rows) < 2:
        return []

    header = [_text(value) for value in rows[0]]
    sub = [_text(value) for value in rows[1]]
    # 2 行目の Cam1-1 などがステーション数量の列。
    station_indexes = [
        index for index, value in enumerate(sub) if value.lower().startswith("cam")
    ]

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
        for index in station_indexes:
            if index >= len(values):
                continue
            number = _number(values[index])
            if number is None:
                continue
            has_station = True
            station_sum += number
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
        items.append(
            {
                "no": _text(values[no_i]) if no_i is not None and no_i < len(values) else str(len(items) + 1),
                "category": category,
                "name": name,
                "model": model,
                "common": common if common else (_BLANK if has_station else ""),
                "station": _format_number(station_sum) if has_station else _BLANK,
                "total": total,
            }
        )
    return items


def read_camera_fov(path: str | Path) -> list[dict[str, str]]:
    workbook = load_workbook(Path(path), data_only=True, read_only=True)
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


def _fill_list_slide(presentation: Presentation, items: list[dict[str, str]]) -> None:
    slide = _find_slide(
        presentation,
        "Slide_List",
        title_texts={"機器リスト"},
        header_tokens=("カテゴリ", "品名", "型式"),
    )
    if slide is None:
        raise ValueError("機器リストのスライドが見つかりません")
    set_slide_c_name(slide, "Slide_List")
    table_shape = _find_table(slide, header_tokens=("カテゴリ", "品名", "型式"))
    if table_shape is None:
        rows = max(2, len(items) + 1)
        table = slide.shapes.add_table(
            rows,
            7,
            Emu(int(Pt(15))),
            Emu(int(Pt(60))),
            Emu(int(Pt(510))),
            Emu(int(Pt(24 * rows))),
        ).table
        headers = ["No", "カテゴリ", "品名", "型式", "共通", "St1", "合計"]
        for index, label in enumerate(headers):
            _set_cell_text(table.cell(0, index), label)
    else:
        table = table_shape.table

    headers = [_header_text(table.cell(0, col)) for col in range(len(table.columns))]
    _ensure_table_rows(table, len(items) + 1)
    for row_index, item in enumerate(items, start=1):
        mapping = {
            "no": item["no"],
            "カテゴリ": item["category"],
            "品名": item["name"],
            "型式": item["model"],
            "共通": item["common"] or _BLANK,
            "st1": item["station"] or _BLANK,
            "st": item["station"] or _BLANK,
            "合計": item["total"],
        }
        for col, header in enumerate(headers):
            key = _list_column_key(header)
            if key is None:
                continue
            _set_cell_text(table.cell(row_index, col), mapping.get(key, ""))
    for row_index in range(len(items) + 1, len(table.rows)):
        for col in range(len(table.columns)):
            _set_cell_text(table.cell(row_index, col), "")
    _apply_table_font(table)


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
    _apply_table_font(table)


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
    value = "" if text is None else str(text)
    frame = cell.text_frame
    paragraph = frame.paragraphs[0]
    runs = list(paragraph.runs)
    if runs:
        runs[0].text = value
        for run in runs[1:]:
            run.text = ""
    else:
        run = paragraph.add_run()
        run.text = value
    if paragraph.alignment is None:
        paragraph.alignment = PP_ALIGN.CENTER
    # 余分な段落の文字を消す
    body = frame._txBody
    for extra in body.findall(qn("a:p"))[1:]:
        for node in extra.findall(".//" + qn("a:t")):
            node.text = ""
    _apply_cell_font(cell)


def _apply_table_font(table) -> None:
    for row in table.rows:
        for cell in row.cells:
            _apply_cell_font(cell)


def _apply_cell_font(cell) -> None:
    size = Pt(_TABLE_FONT_PT)
    hundredths = str(int(_TABLE_FONT_PT * 100))
    for paragraph in cell.text_frame.paragraphs:
        for run in paragraph.runs:
            run.font.size = size
        end = paragraph._p.find(qn("a:endParaRPr"))
        if end is not None:
            end.set("sz", hundredths)
        for run in paragraph._p.findall(qn("a:r")):
            props = run.find(qn("a:rPr"))
            if props is None:
                props = etree.Element(qn("a:rPr"))
                run.insert(0, props)
            props.set("sz", hundredths)


def _list_column_key(header: str) -> str | None:
    compact = _compact(header)
    if compact in {"no", "番号"}:
        return "no"
    if "カテゴリ" in compact:
        return "カテゴリ"
    if "品名" in compact:
        return "品名"
    if "型式" in compact:
        return "型式"
    if "共通" in compact:
        return "共通"
    if compact.startswith("st1") or compact == "st":
        return "st1"
    if "合計" in compact:
        return "合計"
    return None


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
