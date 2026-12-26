"""直角配置: 使える領域いっぱいに描き、平面図と側面図を同じ縮尺にする。"""

from __future__ import annotations

import pytest
from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout import scene
from smart_report_builder.optical_layout.api import fill_layout_slides, stage_scene
from smart_report_builder.optical_layout.camera_info import format_camera_info_text
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import layout_region, template_obstacles


def _spec(views, pattern="直角"):
    spec = LayoutSpec.from_dict(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])
    st = spec.stage("ST2")
    st.pattern = pattern
    st.params = []
    st.views = list(views)
    st.area_pt = None
    return spec


@pytest.fixture
def report(tmp_path):
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    prs.slides.add_slide(prs.slide_layouts[6])
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    slide._element.find("{http://schemas.openxmlformats.org/presentationml/2006/main}cSld").set(
        "name", "Slide_CAM_Layout1")
    header = prs.slides[0].shapes.add_shape(MSO_SHAPE.RECTANGLE, Pt(0), Pt(0), Pt(720), Pt(48))
    slide.slide_layout.shapes._spTree.append(header._element)
    slide.shapes.add_textbox(Pt(22), Pt(9), Pt(386), Pt(36)).text_frame.text = "カメラレイアウト"
    body = slide.shapes.add_textbox(Pt(22), Pt(64), Pt(295), Pt(150)).text_frame
    body.text = "カメラ1：VTDigitalX超深度カメラ1240万画素カラー"
    for text in ("レンズ1：0.164倍テレセントリックレンズ", "検査視野：68.43 mm × 50.26 mm",
                 "分解能：16.7073 μm/pix", "検査項目：", "カメラ2：VTDigitalX超深度カメラ810万画素カラー",
                 "レンズ2：0.7倍テレセントリックレンズ", "検査視野：11.15 mm × 11.15 mm"):
        body.add_paragraph().text = text
    slide.shapes.add_textbox(Pt(574), Pt(64), Pt(131), Pt(22)).text_frame.text = "単位;mm, ( )概算寸法"
    slide.shapes.add_textbox(Pt(37), Pt(237), Pt(59), Pt(25)).text_frame.text = "側面図"
    slide.shapes.add_textbox(Pt(37), Pt(407), Pt(646), Pt(79)).text_frame.text = "<注釈>\n○カメラを取り付ける際に"
    path = tmp_path / "right_angle.pptx"
    prs.save(path)
    return path


def _hit(a, b, tol=0.5):
    return a[0] < b[2] - tol and b[0] < a[2] - tol and a[1] < b[3] - tol and b[1] < a[3] - tol


def _is_top(it):
    return it.name.startswith("OL_平面_") or it.name == "OL_caption_top"


def _is_rear(it):
    return it.name.startswith("OL_背面_") or it.name == "OL_caption_rear"


@pytest.mark.parametrize("views", [["front"], ["front", "top"], ["front", "rear"], ["front", "top", "rear"]])
def test_right_angle_uses_space_below_header(report, monkeypatch, views):
    spec = _spec(views)
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT)
    L, T, W, H = sc.area
    assert T == pytest.approx(52.0)
    obstacles = [o for o in template_obstacles(Presentation(report).slides[1], 720, 540) if o[3] > T]
    for it in sc.items:
        b = scene._item_box(it)
        if b is None:
            continue
        assert b[0] >= L - 1 and b[1] >= T - 1 and b[2] <= L + W + 1 and b[3] <= T + H + 1, it.name
        assert all(not _hit(b, o) for o in obstacles), it.name

    settings = [it for it in sc.items if getattr(it, "kind", "") == "settings"]
    assert settings
    for st in settings:
        sb = scene._item_box(st)
        for it in sc.items:
            if it is st:
                continue
            b = scene._item_box(it)
            assert b is None or not _hit(sb, b), it.name

    if "top" in views:
        top = [it for it in sc.items if _is_top(it)]
        front = [it for it in sc.items if not _is_top(it) and not _is_rear(it)
                 and getattr(it, "kind", "") != "settings"]
        assert top and sc.top_origin[0] < sc.front_origin[0]
        for a in top:
            for b in front:
                ab, bb = scene._item_box(a), scene._item_box(b)
                assert ab is None or bb is None or not _hit(ab, bb), (a.name, b.name)
        by_name = {it.name: it for it in sc.items}
        side = by_name["OL_Cam1-3_カメラ"]
        plan = by_name["OL_平面_Cam1-3_カメラ(上から)"]
        assert plan.w == pytest.approx(side.w)
        assert plan.h == pytest.approx(side.h)

    with monkeypatch.context() as m:
        m.setattr(scene, "_right_angle_scene", lambda ctx: None)
        old = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT)
    assert sc.scale >= old.scale - 1e-9
    if views == ["front"]:
        assert sc.scale > old.scale


def test_right_angle_rear_keeps_side_and_top(report):
    pair = stage_scene(_spec(["front", "top"]), "ST2", report, svg_root=SVG_ROOT)
    full = stage_scene(_spec(["front", "top", "rear"]), "ST2", report, svg_root=SVG_ROOT)
    assert full.scale == pytest.approx(pair.scale)
    assert full.front_origin == pytest.approx(pair.front_origin)
    before = {it.name: (it.w, it.h) for it in pair.items if isinstance(it, scene.Pic)}
    after = {it.name: (it.w, it.h) for it in full.items if isinstance(it, scene.Pic)}
    assert all(after[name] == pytest.approx(size) for name, size in before.items())
    rear = [it for it in full.items if _is_rear(it)]
    assert rear
    for a in rear:
        for b in full.items:
            if _is_rear(b):
                continue
            ab, bb = scene._item_box(a), scene._item_box(b)
            assert ab is None or bb is None or not _hit(ab, bb), (a.name, b.name)


def test_right_angle_export_matches_preview(report, tmp_path):
    spec = _spec(["front", "top"])
    info = format_camera_info_text(spec.cameras_of("ST2"), None)
    preview = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=info)
    result = fill_layout_slides(report, spec, tmp_path / "out.pptx", {"ST2": "Slide_CAM_Layout1"},
                                svg_root=SVG_ROOT)
    filled = next(r for r in result if r.stage == "ST2")
    assert filled.scale == pytest.approx(preview.scale)
    assert tuple(filled.area) == pytest.approx(tuple(preview.area))

    other = stage_scene(_spec(["front"], "並列"), "ST2", report, svg_root=SVG_ROOT)
    area, _, _ = layout_region(Presentation(report).slides[1], 720, 540)
    assert tuple(other.area) == pytest.approx(tuple(area))
