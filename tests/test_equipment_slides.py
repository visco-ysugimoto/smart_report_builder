from pathlib import Path

from pptx import Presentation
from pptx.util import Pt

from smart_report_builder.edit_session import _DIRECT
from smart_report_builder.equipment_slides import (
    fill_equipment_slides,
    read_camera_fov,
    read_equipment_list,
)
from smart_report_builder.imaging_template import slide_c_name
from smart_report_builder.roi_edit import main

_DOCS = Path(__file__).resolve().parents[1] / "docs"
_XLSM = _DOCS / "機器リスト.xlsm"


def _plain_cell(cell) -> str:
    return "".join(
        run.text
        for paragraph in cell.text_frame.paragraphs
        for run in paragraph.runs
    ).strip()


def _table_on(slide, *tokens: str):
    for shape in slide.shapes:
        if not shape.has_table:
            continue
        header = " ".join(_plain_cell(cell) for cell in shape.table.rows[0].cells)
        if all(token in header for token in tokens):
            return shape.table
    raise AssertionError(f"table not found: {tokens}")


def test_fill_equipment_is_available_before_a_project_is_open():
    assert "fill-equipment" in _DIRECT


def test_reads_equipment_and_fov_from_the_workbook():
    items = read_equipment_list(_XLSM)
    assert items[0]["category"] == "検査機"
    assert items[0]["model"] == "V9KMDPL9-4MV"
    camera = next(item for item in items if item["model"] == "VTC-D050M0A-SE")
    assert camera["station"] == "1"
    assert camera["common"] == "\u3000"

    fov = read_camera_fov(_XLSM)
    assert len(fov) >= 3
    assert "Digital" in fov[0]["camera"] or "カメラ" in fov[0]["camera"]
    assert fov[0]["partial"] == "FULL"
    assert fov[0]["mag"] == "0.345"


def test_landscape_report_receives_list_and_fov_tables(tmp_path):
    report = tmp_path / "report.pptx"
    report.write_bytes((_DOCS / "評価レポートPPT版_JP横_260318.pptx").read_bytes())
    assert main(["fill-equipment", str(report), "--xlsm", str(_XLSM)]) == 0

    presentation = Presentation(str(report))
    list_slide = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_List")
    list_table = _table_on(list_slide, "カテゴリ", "品名")
    assert _plain_cell(list_table.cell(1, 1)) == "検査機"
    assert _plain_cell(list_table.cell(1, 3)) == "V9KMDPL9-4MV"
    headers = [_plain_cell(list_table.cell(0, col)) for col in range(len(list_table.columns))]
    cam1 = next(index for index, header in enumerate(headers) if "Cam1-1" in header)
    cam2 = next(index for index, header in enumerate(headers) if "Cam1-2" in header)
    assert "ST1" in headers[cam1] and "ST2" in headers[cam2]
    model_col = next(index for index, header in enumerate(headers) if "型式" in header)
    wide = next(
        row
        for row in range(1, len(list_table.rows))
        if _plain_cell(list_table.cell(row, model_col)) == "VTC-R120M00-SE"
    )
    assert _plain_cell(list_table.cell(wide, cam1)) == ""
    assert _plain_cell(list_table.cell(wide, cam2)) == "1"
    assert len(list_table.rows) == 1 + len(read_equipment_list(_XLSM))
    body_font = list_table.cell(1, 1).text_frame.paragraphs[0].runs[0].font.size
    head_font = list_table.cell(0, 0).text_frame.paragraphs[0].runs[0].font.size
    assert body_font is not None and 5 <= body_font.pt <= 11
    assert head_font is not None and 5 <= head_font.pt <= 11
    list_shape = next(shape for shape in list_slide.shapes if shape.has_table)
    # フッター余白を残してスライド内に収める
    limit = presentation.slide_height - int(presentation.slide_width * 0.045)
    assert list_shape.top + list_shape.height <= limit + 2000
    # コンテンツプレースホルダ(大見出し)は残さない
    assert not any(
        getattr(shape, "is_placeholder", False)
        and getattr(shape, "placeholder_format", None) is not None
        and shape.placeholder_format.idx == 1
        for shape in list_slide.shapes
    )

    fov_slide = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_FOV")
    fov_table = _table_on(fov_slide, "パーシャル", "分解能")
    assert _plain_cell(fov_table.cell(1, 0)) == "1"
    assert "カメラ" in _plain_cell(fov_table.cell(1, 1)) or _plain_cell(fov_table.cell(1, 1))
    assert _plain_cell(fov_table.cell(1, 2)) == "FULL"


def test_portrait_report_creates_list_table_and_fills_fov(tmp_path):
    report = tmp_path / "report.pptx"
    report.write_bytes((_DOCS / "評価レポートPPT版_JP縦_230728.pptx").read_bytes())
    fill_equipment_slides(report, _XLSM)

    presentation = Presentation(str(report))
    list_slide = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_List")
    assert any(shape.has_table for shape in list_slide.shapes)
    list_table = _table_on(list_slide, "カテゴリ", "品名")
    assert _plain_cell(list_table.cell(1, 2)).startswith("VTV-9000")

    fov_slide = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_FOV")
    fov_table = _table_on(fov_slide, "パーシャル", "分解能")
    # 参考表（ピクセルサイズ）は残す
    assert any(
        "ピクセルサイズ" in " ".join(_plain_cell(cell) for cell in shape.table.rows[0].cells)
        for shape in fov_slide.shapes
        if shape.has_table
    )
    assert _plain_cell(fov_table.cell(1, 3)) == "FULL"
    slide_width = presentation.slide_width
    slide_height = presentation.slide_height
    for slide in (list_slide, fov_slide):
        for shape in slide.shapes:
            if not shape.has_table:
                continue
            assert shape.left >= 0
            assert shape.top >= 0
            assert shape.left + shape.width <= slide_width
            assert shape.top + shape.height <= slide_height
