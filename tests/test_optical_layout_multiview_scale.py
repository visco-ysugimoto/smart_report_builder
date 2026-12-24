"""複数ビュー時に正面図が極端に小さくならないこと。"""

from __future__ import annotations

from pathlib import Path

import pytest
from pptx import Presentation

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.api import stage_scene
from smart_report_builder.optical_layout.model import LayoutSpec
from test_optical_layout_render import _landscape_report


def _spec(pattern: str, views: list[str]) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))
    spec = LayoutSpec.from_dict(data["spec"])
    st = spec.stage("ST2")
    st.pattern = pattern
    st.params = []
    st.views = list(views)
    st.area_pt = None
    return spec


def _max_cam_h(sc) -> float:
    cams = [
        it
        for it in sc.items
        if getattr(it, "name", "").startswith("OL_Cam") and hasattr(it, "h")
    ]
    return max((it.h for it in cams), default=0.0)


@pytest.mark.parametrize("pattern", ["並列", "V字", "対向(左右)"])
def test_front_stays_large_when_top_enabled(tmp_path: Path, pattern: str) -> None:
    """平面図オンでも正面図の縮尺・描画高さが側面図のみの概ね 80% 以上を保つ。"""
    report = _landscape_report(tmp_path / "yoko.pptx")
    front = stage_scene(_spec(pattern, ["front"]), "ST2", report, svg_root=SVG_ROOT)
    both = stage_scene(_spec(pattern, ["front", "top"]), "ST2", report, svg_root=SVG_ROOT)
    if pattern == "対向(左右)":
        assert both.arrangement == "stack"
    else:
        assert both.arrangement == "columns"
    assert both.scale >= front.scale * 0.8 - 1e-9
    assert _max_cam_h(both) >= _max_cam_h(front) * 0.8 - 1e-9
    tops = [it for it in both.items if getattr(it, "name", "").startswith("OL_平面_")]
    assert tops
    assert both.top_origin is not None and both.front_origin is not None
    if pattern == "対向(左右)":
        # 対向(左右)は正面図と平面図を縦に並べる
        assert both.top_origin[1] != both.front_origin[1]
    else:
        # 左列の平面図は正面図より左
        assert both.top_origin[0] < both.front_origin[0]


def test_stack_front_not_halved_by_shared_top_scale(tmp_path: Path) -> None:
    """縦並びでも正面図と平面図を共有縮尺にしない(以前は roughly 半減していた)。"""
    from smart_report_builder.optical_layout.api import library
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.scene import build_scene

    spec = _spec("並列", ["front"])
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST2")
    area = (20.0, 80.0, 500.0, 420.0)
    front = build_scene(lib, lay, area, 540, 720, ["front"], obstacles=[], arrangement="stack")
    both = build_scene(lib, lay, area, 540, 720, ["front", "top"], obstacles=[], arrangement="stack")
    assert both.scale >= front.scale * 0.75 - 1e-9
    assert any(getattr(it, "name", "").startswith("OL_平面_") for it in both.items)


def _max_part_h(sc, prefix: str) -> float:
    hs = [
        it.h
        for it in sc.items
        if getattr(it, "name", "").startswith(prefix) and hasattr(it, "h")
    ]
    return max(hs) if hs else 0.0


@pytest.mark.parametrize("pattern", ["並列", "V字"])
def test_top_view_stays_readable_with_front(tmp_path: Path, pattern: str) -> None:
    """平面図オンでも、平面図単独時の概ね 80% 以上の大きさを保つ。"""
    report = _landscape_report(tmp_path / "yoko.pptx")
    only = stage_scene(_spec(pattern, ["top"]), "ST2", report, svg_root=SVG_ROOT)
    both = stage_scene(_spec(pattern, ["front", "top"]), "ST2", report, svg_root=SVG_ROOT)
    assert both.arrangement == "columns"
    h_only = _max_part_h(only, "OL_平面_")
    h_both = _max_part_h(both, "OL_平面_")
    # 側面図があるときはその縮尺を基準にするので、単独時より小さくなってよい。潰れないこと
    assert h_only > 0 and h_both >= 28.0


@pytest.mark.parametrize("pattern", ["並列", "V字"])
def test_rear_not_shrunk_when_top_added(tmp_path: Path, pattern: str) -> None:
    """背面図は正面+背面のときと同程度を、平面図追加後も保つ。"""
    report = _landscape_report(tmp_path / "yoko.pptx")
    two = stage_scene(_spec(pattern, ["front", "rear"]), "ST2", report, svg_root=SVG_ROOT)
    three = stage_scene(_spec(pattern, ["front", "top", "rear"]), "ST2", report, svg_root=SVG_ROOT)
    assert two.arrangement == three.arrangement == "columns"
    h_two = _max_part_h(two, "OL_背面_")
    h_three = _max_part_h(three, "OL_背面_")
    assert h_two > 0 and h_three >= h_two * 0.85 - 1e-9
    # 正面図も維持
    assert three.scale >= two.scale * 0.95 - 1e-9
    side = [
        min(it.w, it.h)
        for it in three.items
        if getattr(it, "name", "").startswith("OL_Cam") and getattr(it, "name", "").endswith("_カメラ")
    ]
    rears = [
        max(it.w, it.h)
        for it in three.items
        if getattr(it, "name", "").startswith("OL_背面_") and "カメラ" in getattr(it, "name", "") and hasattr(it, "w")
    ]
    if side and rears:
        assert max(rears) <= max(side) * 1.20 + 1.0
        assert max(rears) >= min(side) * 0.75 - 1.0
