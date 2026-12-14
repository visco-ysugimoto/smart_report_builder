"""背面図と取り付け向き。"""

from __future__ import annotations

import pytest

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.api import build_stage, library, stage_scene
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
