"""側面図つき横長スライドで、組み合わせ平面図が文字と重ならず読める大きさになること。"""

from __future__ import annotations

import shutil
from pathlib import Path

from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.api import clear_libraries, stage_scene
from smart_report_builder.optical_layout.camera_info import fill_layout_info_text
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import layout_region


def _spec(views: list[str]) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))
    spec = LayoutSpec.from_dict(data["spec"])
    st = spec.stage("ST2")
    st.pattern = "並列"
    st.params = []
    st.views = list(views)
    st.area_pt = None
    return spec


def _report(path: Path, *, side_label_y: float = 237.0) -> Path:
    """実レポートに近い横長: 視野情報は上、側面図はスライドの 4 割より下。"""
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    blank = prs.slide_layouts[6]
    prs.slides.add_slide(blank)
    slide = prs.slides.add_slide(blank)
    slide._element.find(qn("p:cSld")).set("name", "Slide_CAM_Layout1")
    slide.shapes.add_textbox(Pt(22), Pt(9), Pt(386), Pt(40)).text_frame.text = "カメラレイアウト"
    body = slide.shapes.add_textbox(Pt(22), Pt(64), Pt(351), Pt(79)).text_frame
    body.text = "カメラ："
    for text in ("レンズ：", "検査視野：", "分解能：", "検査項目："):
        body.add_paragraph().text = text
    unit = slide.shapes.add_textbox(Pt(574), Pt(64), Pt(131), Pt(22)).text_frame
    unit.text = "単位;mm, ( )概算寸法"
    side = slide.shapes.add_textbox(Pt(37), Pt(side_label_y), Pt(59), Pt(25)).text_frame
    side.text = "側面図"
    slide.shapes.add_textbox(Pt(37), Pt(407), Pt(646), Pt(79)).text_frame.text = "<注釈>\n○カメラを取り付ける際に"
    prs.save(path)
    return path


_LONG_INFO = "\n\n".join(
    [
        "カメラ1-3　：VT Digital Xカメラ6500万画素モノクロTypeBO\nレンズ1-3　：4倍テレセントリックレンズ\n検査視野： 7.48 mm × 5.60 mm\n分解能　： 0.8 μm/pix\n検査項目：",
        "カメラ1-4　：VT Digital Xカメラ510万画素モノクロTypeBO\nレンズ1-4　：0.4倍テレセントリックレンズ\n検査視野： 16.88 mm × 14.14 mm\n分解能　： 6.85 μm/pix\n検査項目：",
    ]
)


def _box(it):
    if hasattr(it, "cx"):
        return (it.cx - it.w / 2, it.cy - it.h / 2, it.cx + it.w / 2, it.cy + it.h / 2)
    if hasattr(it, "x") and hasattr(it, "w"):
        return (it.x, it.y, it.x + it.w, it.y + it.h)
    if hasattr(it, "x1"):
        return (min(it.x1, it.x2), min(it.y1, it.y2), max(it.x1, it.x2), max(it.y1, it.y2))
    return None


def _hit(a, b, tol=1.0) -> bool:
    return a[0] < b[2] - tol and b[0] < a[2] - tol and a[1] < b[3] - tol and b[1] < a[3] - tol


def _top_boxes(sc):
    boxes = []
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith("OL_平面_") or name.endswith("caption_top"):
            box = _box(it)
            if box:
                boxes.append(box)
    return boxes


def _obstacles(report: Path, info: str):
    prs = Presentation(str(report))
    slide = prs.slides[1]
    fill_layout_info_text(slide, info)
    _area, obst, _arr = layout_region(slide, 720, 540)
    return obst


def test_combined_top_clears_filled_info_and_side_label(tmp_path: Path) -> None:
    """長い視野情報と下寄りの側面図があっても、平面図は潰れず文字に重ならない。"""
    report = _report(tmp_path / "side.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    boxes = _top_boxes(sc)
    assert boxes
    height = max(b[3] for b in boxes) - min(b[1] for b in boxes)
    assert height >= 120.0
    obst = _obstacles(report, _LONG_INFO)
    for box in boxes:
        assert all(not _hit(box, o) for o in obst)
    settings = next(it for it in sc.items if getattr(it, "name", "") == "OL_settings")
    assert settings.w >= 90.0
    sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    assert all(not _hit(sbox, box) for box in boxes)


def _svg(width: float, height: float, *, light: bool) -> str:
    mark = ""
    if light:
        mark = (
            '<g id="LIGHT_MARK">'
            '<path d="M120 60 L120 68 L80 68 L80 60 Z" fill="#00FF00"/>'
            '<path d="M109 68 L100 80 L91 68 Z" fill="#00FF00"/>'
            "</g>"
        )
    return (
        f'<svg width="{width:.1f}" height="{height:.1f}" xmlns="http://www.w3.org/2000/svg">'
        f'<rect x="8" y="8" width="{width - 16:.1f}" height="{height - 16:.1f}" fill="#FFFFFF" stroke="#000000"/>'
        f"{mark}</svg>"
    )


def test_light_top_view_keeps_margin_from_info_text(tmp_path: Path) -> None:
    """図3がある照明は平面図に載り、視野テキストや側面図との余白を残す。"""
    root = tmp_path / "svg"
    shutil.copytree(SVG_ROOT, root)
    led = root / "led_svg"
    for model in ("IFVA-50WHV", "IFVA-70WHV", "IPQC-78WHV"):
        (led / f"{model}_2.svg").write_text(_svg(160, 70, light=True), encoding="utf-8")
        (led / f"{model}_3.svg").write_text(_svg(180, 90, light=True), encoding="utf-8")
    clear_libraries()
    report = _report(tmp_path / "lights.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=root, info_text=_LONG_INFO)
    lights = [it for it in sc.items if getattr(it, "name", "").endswith("_発光面")]
    assert lights
    boxes = _top_boxes(sc)
    obst = _obstacles(report, _LONG_INFO)
    text_bottom = max(o[3] for o in obst if o[2] - o[0] > 120)
    assert min(b[1] for b in boxes) >= text_bottom + 8.0
    for box in boxes:
        assert all(not _hit(box, o, 0.5) for o in obst)
    clear_libraries()


_SHORT_INFO = "カメラ2-1　：VTC DG30M00-SE\nレンズ2-1　：VTL0513\n検査視野：\n分解能：\n検査項目："


def test_short_info_top_stays_below_text_with_room_for_lights(tmp_path: Path) -> None:
    """短い視野情報でも平面図は文字の下に離れ、照明の上面図を足しても余白が残る。"""
    report = _report(tmp_path / "short.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    boxes = _top_boxes(sc)
    assert boxes
    height = max(b[3] for b in boxes) - min(b[1] for b in boxes)
    assert height >= 120.0
    obst = _obstacles(report, _SHORT_INFO)
    text_bottom = max(o[3] for o in obst if o[2] - o[0] > 120)
    assert min(b[1] for b in boxes) >= text_bottom + 8.0
    for box in boxes:
        assert all(not _hit(box, o) for o in obst)

    root = tmp_path / "svg"
    shutil.copytree(SVG_ROOT, root)
    led = root / "led_svg"
    for model in ("IFVA-50WHV", "IFVA-70WHV", "IPQC-78WHV"):
        (led / f"{model}_2.svg").write_text(_svg(160, 70, light=True), encoding="utf-8")
        (led / f"{model}_3.svg").write_text(_svg(180, 90, light=True), encoding="utf-8")
    clear_libraries()
    lit = stage_scene(spec, "ST2", report, svg_root=root, info_text=_SHORT_INFO)
    lights = [it for it in lit.items if getattr(it, "name", "").endswith("_発光面")]
    assert lights
    lit_boxes = _top_boxes(lit)
    lit_obst = _obstacles(report, _SHORT_INFO)
    lit_bottom = max(o[3] for o in lit_obst if o[2] - o[0] > 120)
    assert min(b[1] for b in lit_boxes) >= lit_bottom + 12.0
    for box in lit_boxes:
        assert all(not _hit(box, o, 0.5) for o in lit_obst)
    for light in lights:
        lbox = _box(light)
        assert lbox is not None
        assert all(not _hit(lbox, o, 0.5) for o in lit_obst)
    clear_libraries()
