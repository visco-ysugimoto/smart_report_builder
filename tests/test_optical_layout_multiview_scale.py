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
    assert both.arrangement == "columns"
    assert both.scale >= front.scale * 0.8 - 1e-9
    assert _max_cam_h(both) >= _max_cam_h(front) * 0.8 - 1e-9
    tops = [it for it in both.items if getattr(it, "name", "").startswith("OL_平面_")]
    assert tops
    # 左列の平面図は正面図より左
    assert both.top_origin is not None and both.front_origin is not None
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
