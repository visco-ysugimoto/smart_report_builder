"""カメラレイアウト本文の視野情報。"""

from __future__ import annotations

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
