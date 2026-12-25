"""保存した寸法線色などが、プレビューのシーンと PPTX に出ること。配置は変えない。"""

from __future__ import annotations

from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE_TYPE

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout import fill_layout_slides, layout_preview
from smart_report_builder.optical_layout.api import stage_scene
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.scene import Line, Text
from smart_report_builder.optical_layout.theme import LayoutTheme

from test_optical_layout_render import _report


CUSTOM = {
    "dim_color": "#000000",
    "axis_color": "#FF0000",
    "light_label_color": "#2F6BFF",
}


def _spec(appearance=None) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"]
    spec = LayoutSpec.from_dict(data)
    spec.appearance = appearance
    return spec


def _lines(scene, needle: str) -> list[Line]:
    return [it for it in scene.items if isinstance(it, Line) and needle in it.name]


def _geometry(scene) -> list[tuple]:
    rows = []
    for it in scene.items:
        if isinstance(it, Line):
            rows.append((it.name, round(it.x1, 3), round(it.y1, 3), round(it.x2, 3), round(it.y2, 3)))
        elif hasattr(it, "x") and hasattr(it, "y") and hasattr(it, "w"):
            rows.append((it.name, round(it.x, 3), round(it.y, 3), round(it.w, 3), round(it.h, 3)))
    return rows


def test_theme_reads_saved_appearance_colors():
    theme = LayoutTheme.from_dict(CUSTOM)
    assert theme.dim == (0, 0, 0)
    assert theme.axis == (255, 0, 0)
    assert theme.light_label == (47, 107, 255)
    assert LayoutTheme.from_dict(None).dim == (192, 0, 192)


def test_preview_scene_uses_saved_colors_and_keeps_placement():
    plain = stage_scene(_spec(), "ST1", svg_root=SVG_ROOT)
    colored = stage_scene(_spec(CUSTOM), "ST1", svg_root=SVG_ROOT)

    dims = _lines(colored, "寸法線")
    axes = _lines(colored, "光軸")
    labels = [
        it for it in colored.items
        if isinstance(it, Text) and it.name.endswith("_ラベル") and "_L" in it.name
    ]
    assert dims and all(line.color == (0, 0, 0) for line in dims)
    assert axes and all(line.color == (255, 0, 0) for line in axes)
    assert labels and all(label.color == (47, 107, 255) for label in labels)

    assert plain.scale == colored.scale
    assert plain.front_origin == colored.front_origin
    assert plain.top_origin == colored.top_origin
    assert _geometry(plain) == _geometry(colored)


def test_preview_and_pptx_keep_saved_colors_after_reload(tmp_path):
    spec = _spec(CUSTOM)
    path = tmp_path / "optical_layout.json"
    spec.save(path)
    reloaded = LayoutSpec.load(path)
    assert reloaded.appearance["dim_color"] == "#000000"

    png = tmp_path / "preview.png"
    layout_preview(reloaded, "ST1", png, svg_root=SVG_ROOT)
    assert png.is_file() and png.stat().st_size > 0
    scene = stage_scene(reloaded, "ST1", svg_root=SVG_ROOT)
    assert all(line.color == (0, 0, 0) for line in _lines(scene, "寸法線"))

    report = _report(tmp_path / "report.pptx", n_layout=1)
    out = tmp_path / "out.pptx"
    fill_layout_slides(report, reloaded, out, svg_root=SVG_ROOT)
    group = next(
        sh for sh in Presentation(out).slides[1].shapes if sh.name.startswith("OL_layout_")
    )
    dim_shapes = [
        sh for sh in group.shapes
        if sh.shape_type == MSO_SHAPE_TYPE.LINE and "寸法線" in (sh.name or "")
    ]
    axis_shapes = [
        sh for sh in group.shapes
        if sh.shape_type == MSO_SHAPE_TYPE.LINE and "光軸" in (sh.name or "")
    ]
    assert dim_shapes and all(tuple(sh.line.color.rgb) == (0, 0, 0) for sh in dim_shapes)
    assert axis_shapes and all(tuple(sh.line.color.rgb) == (255, 0, 0) for sh in axis_shapes)
