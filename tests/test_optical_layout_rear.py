"""背面図と取り付け向き。"""

from __future__ import annotations

import shutil

import pytest

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.api import build_stage, clear_libraries, library, stage_scene
from smart_report_builder.optical_layout.geometry import rot
from smart_report_builder.optical_layout.library import CABLE, JOIN, TIP
from smart_report_builder.optical_layout.topview import top_items
from smart_report_builder.optical_layout.model import LayoutSpec, SpecError
from smart_report_builder.optical_layout.raster import svg_to_png
from smart_report_builder.optical_layout.scene import Pic, Text


def _spec(views=("front",), orientation=0, area=None) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"]
    spec = LayoutSpec.from_dict(data)
    for c in spec.cameras:
        c.orientation = orientation
    for s in spec.stages:
        s.views = list(views)
        s.area_pt = list(area) if area else None
    return spec


def test_orientation_default_and_validation():
    spec = _spec()
    assert all(c.orientation == 0 for c in spec.cameras)
    data = spec.to_dict()
    data["cameras"][0]["orientation"] = 45
    with pytest.raises(SpecError):
        LayoutSpec.from_dict(data)
    data["cameras"][0]["orientation"] = 90
    assert LayoutSpec.from_dict(data).cameras[0].orientation == 90
    data["cameras"][0]["orientation"] = 180
    assert LayoutSpec.from_dict(data).cameras[0].orientation == 180


@pytest.mark.parametrize("orientation, drawing", [(0, ("VT Digital E SE", 1)), (90, ("VT Digital通常", 2))])
def test_orientation_switches_cable_figure(orientation, drawing):
    """E SE のケーブル: 0° は正面から見た図 1、90° はコネクタを横から見た細長い図(VT Digital通常 の図 2)。"""
    spec = _spec(orientation=orientation)
    lib = library(spec, SVG_ROOT)
    stage = spec.stages[0].name
    lay = build_stage(lib, spec, stage)
    cams = [c for c in lay.cameras if c.ok]
    assert cams
    for c in cams:
        assert c.cable is not None and c.cable_model == "VT Digital E SE"
        assert c.cable.part is lib.part(*drawing)


def test_cable_figures_for_orientation():
    lib = library(_spec(), SVG_ROOT)
    assert lib.cable_figs("VT Digital E SE", 0) == [("VT Digital E SE", 1)]
    assert lib.cable_figs("VT Digital E SE", 180) == [("VT Digital E SE", 1)]
    assert lib.cable_figs("VT Digital E SN", 90)[0] == ("VT Digital通常", 2)
    assert lib.cable_figs("VT Digital通常", 90)[0] == ("VT Digital通常", 2)
    assert lib.cable_figs("VT Digital高速", 90)[0] == ("VT Digital高速", 2)


@pytest.mark.parametrize("pattern", ["対向(左右)", "対向(上下)", "並列", "V字"])
def test_rotated_cable_uses_figure2_in_every_pattern(pattern):
    spec = _spec(orientation=90)
    st = spec.stage("ST2")
    st.pattern, st.params = pattern, []
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST2")
    cams = [c for c in lay.cameras if c.ok and c.cable is not None]
    assert cams
    assert all(c.cable.part is lib.part("VT Digital通常", 2) for c in cams)


@pytest.mark.parametrize("area", [None, (20, 80, 680, 400)])      # 縦向き(stack) / 横長(columns)
@pytest.mark.parametrize("views", [("front", "rear"), ("front", "top", "rear"), ("rear",)])
def test_rear_view_items(views, area):
    spec = _spec(views, area=area)
    stage = spec.stages[0].name
    sc = stage_scene(spec, stage, svg_root=SVG_ROOT)
    names = [it.name for it in sc.items]
    pics = [it for it in sc.items if isinstance(it, Pic) and it.name.startswith("OL_背面_")]
    assert pics
    assert sc.rear_origin is not None and "rear" in sc.views
    assert ("OL_caption_rear" in names) == (len(views) > 1)
    labels = [it for it in sc.items if isinstance(it, Text) and it.name.startswith("OL_背面_") and it.name.endswith("ラベル")]
    assert len(labels) == len(pics)
    # 背面図は正面図・平面図より下(縦並び)か左の列(横並び)にあり、図どうしは重ならない
    xs = sorted((p.cx - p.w / 2, p.cx + p.w / 2) for p in pics)
    for (a0, a1), (b0, b1) in zip(xs, xs[1:]):
        assert a1 <= b0 + 0.5


def test_rear_picture_svg_content_and_raster():
    lib = library(_spec(), SVG_ROOT)
    p = lib.rear_part("VTC-R120M00-SE")
    assert p is not None and not p.marks
    x0, y0, x1, y1 = p.content_box()
    assert y1 - y0 > p.h * 0.8          # 写真(image を use で置く)も図の範囲に入る
    img = svg_to_png(p.clean_svg, p.w, p.h, 4.0)
    alpha = img.getchannel("A")
    top_half = alpha.crop((0, 0, img.width, img.height // 2))
    assert top_half.getbbox() is not None    # 写真の部分も描かれる


def test_rear_view_rotates_with_orientation():
    sc = stage_scene(_spec(("front", "rear"), orientation=90), "ST1", svg_root=SVG_ROOT)
    pics = [it for it in sc.items if isinstance(it, Pic) and it.name.startswith("OL_背面_")]
    assert pics and all(p.rot == 90 for p in pics)
    labels = [it.text for it in sc.items if isinstance(it, Text) and it.name.startswith("OL_背面_")]
    assert all(t.endswith("(90°)") for t in labels)


def test_orientation_180_keeps_normal_cable_and_turns_rear():
    spec = _spec(("front", "rear"), orientation=180)
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST1")
    cams = [c for c in lay.cameras if c.ok]
    assert cams
    assert all(c.cable is not None and c.cable.part is lib.part("VT Digital E SE", 1) for c in cams)
    assert all(c.camera.flip for c in cams)
    sc = stage_scene(spec, "ST1", svg_root=SVG_ROOT)
    rear = [it for it in sc.items if isinstance(it, Pic) and it.name.startswith("OL_背面_")]
    assert rear and all(p.rot == 180 for p in rear)
    labels = [it.text for it in sc.items if isinstance(it, Text) and it.name.startswith("OL_背面_")]
    assert all(t.endswith("(180°)") for t in labels)
    front = [it for it in sc.items if isinstance(it, Pic) and it.name.endswith("_カメラ")]
    assert front and all(p.flip for p in front)


def test_orientation_180_mirrors_side_view_without_moving_focus():
    base = _spec(orientation=0)
    flipped = _spec(orientation=180)
    lib = library(base, SVG_ROOT)
    plain = build_stage(lib, base, "ST1")
    turned = build_stage(lib, flipped, "ST1")
    for before, after in zip(plain.cameras, turned.cameras):
        assert before.ok and after.ok
        assert after.focus == pytest.approx(before.focus)
        assert after.tip == pytest.approx(before.tip)
        assert after.axis == pytest.approx(before.axis)
        assert after.camera.flip and not before.camera.flip
        # 上下向きなら、図の角は光軸を境に左右が入れ替わる
        axis_x = before.focus[0]
        mirrored = sorted((round(2 * axis_x - x, 4), round(y, 4)) for x, y in before.camera.corners())
        got = sorted((round(x, 4), round(y, 4)) for x, y in after.camera.corners())
        assert got == mirrored
        # 上下向きなら、光軸から左右に外れたケーブル位置が反対側へ移る
        if before.cable is not None and after.cable is not None:
            bx, by, _, _ = before.cable.mark(CABLE)
            ax, ay, _, _ = after.cable.mark(CABLE)
            assert ax == pytest.approx(2 * axis_x - bx)
            assert ay == pytest.approx(by)


def test_orientation_180_flips_horizontal_camera_up_down():
    spec = _spec(orientation=180)
    for cam in spec.cameras:
        cam.tilt_deg = 90.0
        cam.offset_x_mm = 0.0
    plain = _spec(orientation=0)
    for cam in plain.cameras:
        cam.tilt_deg = 90.0
        cam.offset_x_mm = 0.0
    lib = library(spec, SVG_ROOT)
    before = build_stage(lib, plain, "ST1")
    after = build_stage(lib, spec, "ST1")
    for a, b in zip(before.cameras, after.cameras):
        assert a.ok and b.ok and b.camera.flip
        assert b.focus == pytest.approx(a.focus)
        if a.cable is None or b.cable is None:
            continue
        _, ay, _, _ = a.cable.mark(CABLE)
        _, by, _, _ = b.cable.mark(CABLE)
        assert by == pytest.approx(2 * a.focus[1] - ay)
        mirrored = sorted((round(x, 4), round(2 * a.focus[1] - y, 4)) for x, y in a.camera.corners())
        got = sorted((round(x, 4), round(y, 4)) for x, y in b.camera.corners())
        assert got == mirrored


@pytest.mark.parametrize("orientation", [0, 90])
def test_normal_and_90_are_not_flipped(orientation):
    spec = _spec(("front", "top", "rear"), orientation=orientation)
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST1")
    assert all(c.ok and not c.camera.flip for c in lay.cameras)
    sc = stage_scene(spec, "ST1", svg_root=SVG_ROOT)
    pics = [it for it in sc.items if isinstance(it, Pic)]
    assert pics and all(not p.flip for p in pics)


def _top_mark_x(item, mi):
    m = item.part.marks[mi]
    lx = (m.px - item.part.w / 2) * (item.w / item.part.w)
    ly = (m.py - item.part.h / 2) * (item.h / item.part.h)
    if item.flip:
        lx = -lx
    rx, _ = rot(lx, ly, item.rot)
    return item.x + rx


def test_orientation_180_top_view_keeps_mark_x():
    spec = _spec(("front", "top"), orientation=180)
    for cam in spec.cameras:
        cam.tilt_deg = 90.0
        cam.offset_x_mm = 0.0
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST1")
    tops = {t.name: t for t in top_items(lib, lay, []) if t.kind == "picture"}
    for cam in lay.cameras:
        assert cam.ok and cam.camera.flip
        body = tops[f"{cam.id}_カメラ(上から)"]
        assert body.flip
        mx, _, _, _ = cam.camera.mark(JOIN)
        assert _top_mark_x(body, JOIN) == pytest.approx(mx, abs=0.05)
        lens = tops[f"{cam.id}_レンズ(上から)"]
        mark = TIP if cam.lens.part.has(TIP) else JOIN
        lx, _, _, _ = cam.lens.mark(mark)
        assert _top_mark_x(lens, mark) == pytest.approx(lx, abs=0.05)


def test_pptx_sets_flip_for_orientation_180(tmp_path):
    from pptx import Presentation
    from pptx.oxml.ns import qn
    from smart_report_builder.optical_layout.render_pptx import write_scene

    def camera_flips(orientation):
        spec = _spec(("front",), orientation=orientation)
        sc = stage_scene(spec, "ST1", svg_root=SVG_ROOT)
        prs = Presentation()
        prs.slide_width, prs.slide_height = 540 * 12700, 720 * 12700
        slide = prs.slides.add_slide(prs.slide_layouts[6])
        write_scene(prs, slide, sc)
        found = []

        def walk(shapes):
            for sh in shapes:
                if sh.shape_type == 6:
                    walk(sh.shapes)
                elif sh.name.endswith("_カメラ"):
                    xfrm = sh._element.spPr.find(qn("a:xfrm"))
                    found.append(xfrm.get("flipH") == "1")

        walk(slide.shapes)
        return found

    assert camera_flips(0) and not any(camera_flips(0))
    assert camera_flips(90) and not any(camera_flips(90))
    flipped = camera_flips(180)
    assert flipped and all(flipped)


_FIG2 = """<svg width="80" height="40" xmlns="http://www.w3.org/2000/svg">
<rect x="4" y="4" width="70" height="30" fill="#000"/>
<g id="JOIN_MARK"><path d="M15.42 16 L19.42 16 L19.42 28 L15.42 28 Z" fill="#FF00FF"/><path d="M15.42 18 L0.42 22 L15.42 26 Z" fill="#FF00FF"/></g>
<g id="CABLE_MARK"><path d="M70 16 L74 16 L74 28 L70 28 Z" fill="#FF8000"/><path d="M74 18 L88 22 L74 26 Z" fill="#FF8000"/></g>
</svg>
"""


def test_tilted_top_view_uses_the_other_camera_face(tmp_path):
    root = tmp_path / "svg_cache"
    shutil.copytree(SVG_ROOT, root)
    (root / "cam_svg" / "VTC-R120M00-SE_2.svg").write_text(_FIG2, encoding="utf-8")
    clear_libraries()
    try:
        spec = _spec(("front", "top"), orientation=0)
        for cam in spec.cameras:
            if cam.stage == "ST2":
                cam.tilt_deg = 90.0
                cam.offset_x_mm = 0.0
        lib = library(spec, root)
        assert lib.side_fig("VTC-R120M00-SE", 1, 0) == 1
        assert lib.top_fig("VTC-R120M00-SE", 1, 0) == 2
        assert lib.side_fig("VTC-R120M00-SE", 1, 90) == 2
        assert lib.top_fig("VTC-R120M00-SE", 1, 90) == 1
        lay = build_stage(lib, spec, "ST2")
        tops = {t.name: t for t in top_items(lib, lay, []) if t.kind == "picture"}
        for cam in lay.cameras:
            assert cam.ok and cam.tilt == 90.0
            assert cam.camera.part.key.endswith("|1")
            assert tops[f"{cam.id}_カメラ(上から)"].part.key.endswith("|2")
        spec90 = _spec(("front", "top"), orientation=90)
        for cam in spec90.cameras:
            if cam.stage == "ST2":
                cam.tilt_deg = 90.0
                cam.offset_x_mm = 0.0
        lay90 = build_stage(lib, spec90, "ST2")
        tops90 = {t.name: t for t in top_items(lib, lay90, []) if t.kind == "picture"}
        for cam in lay90.cameras:
            assert cam.camera.part.key.endswith("|2")
            assert tops90[f"{cam.id}_カメラ(上から)"].part.key.endswith("|1")
        front = [it for it in stage_scene(spec90, "ST2", svg_root=root).items
                 if isinstance(it, Pic) and it.name.endswith("_カメラ")]
        assert front and all(it.part.key.endswith("|2") for it in front)
    finally:
        clear_libraries()


def test_tilted_top_view_keeps_side_figure_without_the_other_face():
    spec = _spec(("front", "top"), orientation=0)
    for cam in spec.cameras:
        if cam.stage == "ST2":
            cam.tilt_deg = 90.0
            cam.offset_x_mm = 0.0
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST2")
    tops = {t.name: t for t in top_items(lib, lay, []) if t.kind == "picture"}
    for cam in lay.cameras:
        assert cam.camera.part.key.endswith("|1")
        assert tops[f"{cam.id}_カメラ(上から)"].part is cam.camera.part
