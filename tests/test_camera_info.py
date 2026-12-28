"""カメラレイアウト本文の視野情報。"""

from __future__ import annotations

import shutil
from pathlib import Path

from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from smart_report_builder.optical_layout.camera_info import (
    INFO_SHAPE_NAME,
    fill_layout_info_text,
    find_layout_info_shape,
    format_camera_info_text,
    load_fov_by_cam,
)
from smart_report_builder.optical_layout.model import Camera

_DOCS = Path(__file__).resolve().parents[1] / "docs"
_TEMPLATES = Path(__file__).resolve().parents[1] / "src" / "smart_report_builder" / "templates"
_XLSM = _DOCS / "機器リスト.xlsm"


def _cameras(*ids: str) -> list[Camera]:
    return [
        Camera(id=cid, stage="ST1", camera_model="CAM-MODEL", lens_model="LENS-MODEL")
        for cid in ids
    ]


def test_format_uses_fov_sheet_and_repeats_for_each_camera():
    fov = load_fov_by_cam(_XLSM)
    assert "Cam1-1" in fov
    text = format_camera_info_text(_cameras("Cam1-1", "Cam1-2"), fov)
    assert "カメラ1-1　：VT Digitalカメラ500万画素モノクロTypeSE" in text
    assert "レンズ1-1　：0.345倍テレセントリックレンズ" in text
    assert "検査視野： 24.48 mm × 20.48 mm" in text
    assert "分解能　： 10 μm/pix" in text
    assert "検査項目：" in text
    assert "カメラ1-2　：" in text
    assert "レンズ1-2　：0.5倍テレセントリックレンズ" in text
    assert text.count("検査項目：") == 2


def test_format_falls_back_to_optical_models_without_fov():
    text = format_camera_info_text(_cameras("Cam2-1"), {})
    assert "カメラ2-1　：CAM-MODEL" in text
    assert "レンズ2-1　：LENS-MODEL" in text
    assert "検査視野：" in text
    assert "分解能　：" in text


def test_fill_layout_info_text_writes_left_aligned_box_and_removes_placeholder(tmp_path):
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    slide._element.find(qn("p:cSld")).set("name", "Slide_CAM_Layout1")
    body = slide.shapes.add_textbox(Pt(37), Pt(89), Pt(300), Pt(200)).text_frame
    body.text = "カメラ　："
    for line in ("レンズ　：", "検査視野： mm", "分解能　： μm/pix", "検査項目："):
        body.add_paragraph().text = line

    info = format_camera_info_text(_cameras("Cam1-1"), load_fov_by_cam(_XLSM))
    assert fill_layout_info_text(slide, info)
    shape = find_layout_info_shape(slide)
    assert shape is not None
    assert shape.name == INFO_SHAPE_NAME
    assert "カメラ1-1\t：" in shape.text_frame.text
    assert "検査視野\t： 24.48 mm × 20.48 mm" in shape.text_frame.text
    tx = shape.text_frame._txBody
    paragraphs = tx.findall(qn("a:p"))
    assert paragraphs
    for paragraph in paragraphs:
        ppr = paragraph.find(qn("a:pPr"))
        assert ppr is not None
        assert ppr.get("algn") == "l"
        assert ppr.find(qn("a:buNone")) is not None
        assert ppr.find(qn("a:buChar")) is None
    # 旧「検査視野」枠は削除され、専用ボックスだけが残る
    with_fov = [
        s.name
        for s in slide.shapes
        if getattr(s, "has_text_frame", False) and "検査視野" in (s.text_frame.text or "")
    ]
    assert with_fov == [INFO_SHAPE_NAME]

    out = tmp_path / "filled.pptx"
    prs.save(out)
    assert out.is_file()


def _shape_with(slide, needle: str):
    return next(
        shape for shape in slide.shapes
        if getattr(shape, "has_text_frame", False) and needle in (shape.text_frame.text or "")
    )


def test_portrait_info_moves_to_note_left_and_unit_top(tmp_path):
    from smart_report_builder.optical_layout.camera_info import _header_bottom
    from smart_report_builder.optical_layout.render_pptx import layout_region, layout_slides

    path = tmp_path / "portrait.pptx"
    shutil.copyfile(_TEMPLATES / "jp_portrait.pptx", path)
    prs = Presentation(path)
    slide = layout_slides(prs)[0]
    note = _shape_with(slide, "注釈")
    unit = _shape_with(slide, "単位")
    info = format_camera_info_text(_cameras("Cam1-1"), load_fov_by_cam(_XLSM))
    assert fill_layout_info_text(slide, info)
    shape = find_layout_info_shape(slide)
    assert shape.left == note.left
    assert shape.top == unit.top
    assert shape.top / 12700 >= _header_bottom(slide, 720) - 0.1
    unit_box = (
        unit.left / 12700, unit.top / 12700,
        (unit.left + unit.width) / 12700, (unit.top + unit.height) / 12700,
    )
    info_box = (
        shape.left / 12700, shape.top / 12700,
        (shape.left + shape.width) / 12700, (shape.top + shape.height) / 12700,
    )
    assert not (
        info_box[0] < unit_box[2] and unit_box[0] < info_box[2]
        and info_box[1] < unit_box[3] and unit_box[1] < info_box[3]
    )
    # 1 台分の短い視野情報でも、題名の帯を押し下げない
    _area, _obst, arrangement = layout_region(slide, 540, 720)
    assert arrangement == "portrait"
    assert _area[1] < 90


def test_landscape_info_stays_on_template_placeholder(tmp_path):
    from smart_report_builder.optical_layout.render_pptx import layout_slides

    path = tmp_path / "landscape.pptx"
    shutil.copyfile(_TEMPLATES / "jp_landscape.pptx", path)
    prs = Presentation(path)
    slide = layout_slides(prs)[0]
    placeholder = next(
        shape for shape in slide.shapes
        if getattr(shape, "is_placeholder", False) and shape.placeholder_format.idx == 1
    )
    left, top = int(placeholder.left), int(placeholder.top)
    info = format_camera_info_text(_cameras("Cam1-1"), load_fov_by_cam(_XLSM))
    assert fill_layout_info_text(slide, info)
    shape = find_layout_info_shape(slide)
    assert (int(shape.left), int(shape.top)) == (left, top)
    assert fill_layout_info_text(slide, info)
    again = find_layout_info_shape(slide)
    assert (int(again.left), int(again.top)) == (left, top)
