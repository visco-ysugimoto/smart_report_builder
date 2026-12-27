"""縦型の直角配置: 全図を同じ縮尺にし、カメラ情報と注釈の間に重ならずに置く。"""

from __future__ import annotations

import shutil
from pathlib import Path

import pytest
from pptx import Presentation
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout import scene
from smart_report_builder.optical_layout.api import fill_layout_slides, layout_preview, stage_scene
from smart_report_builder.optical_layout.camera_info import format_camera_info_text
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import layout_region

TEMPLATES = Path(__file__).resolve().parents[1] / "src" / "smart_report_builder" / "templates"


def _spec(views):
    spec = LayoutSpec.from_dict(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])
    st = spec.stage("ST2")
    st.pattern = "直角"
    st.params = []
    st.views = list(views)
    st.area_pt = None
    st.slide_name = None
    spec.stages = [st]
    spec.cameras = [c for c in spec.cameras if c.stage == "ST2"]
    spec.lights = [light for light in spec.lights if light.stage == "ST2"]
    return spec


def _hit(a, b, tol=0.5):
    return a[0] < b[2] - tol and b[0] < a[2] - tol and a[1] < b[3] - tol and b[1] < a[3] - tol


def _exported_boxes(shapes):
    """出力した PPTX の図形を、回転を考慮した外接矩形にする。"""
    import math

    for shp in shapes:
        if shp.shape_type == 6:
            yield from _exported_boxes(shp.shapes)
            continue
        if not (shp.name or "").startswith("OL_"):
            continue
        x, y = shp.left / 12700, shp.top / 12700
        w, h = (shp.width or 0) / 12700, (shp.height or 0) / 12700
        angle = math.radians(shp.rotation or 0)
        cx, cy = x + w / 2, y + h / 2
        hw = (abs(w * math.cos(angle)) + abs(h * math.sin(angle))) / 2
        hh = (abs(w * math.sin(angle)) + abs(h * math.cos(angle))) / 2
        yield shp.name, (cx - hw, cy - hh, cx + hw, cy + hh)


def _assert_clear_of_notes(slide, sc, gap=12.0):
    notes = [
        s for s in slide.shapes
        if s.has_text_frame and "注釈" in s.text and not (s.name or "").startswith("OL_")
    ]
    assert notes
    exported = list(_exported_boxes(slide.shapes))
    assert exported
    preview = [(it.name, scene._item_box(it)) for it in sc.items if scene._item_box(it) is not None]
    for note in notes:
        nb = (
            note.left / 12700, note.top / 12700,
            (note.left + note.width) / 12700, (note.top + note.height) / 12700,
        )
        for name, b in preview + exported:
            assert not _hit(b, nb, tol=0), (name, b, nb)
            if b[0] < nb[2] and nb[0] < b[2]:
                assert b[3] <= nb[1] - gap, (name, b, nb)


def _group(it):
    if getattr(it, "kind", "") == "settings":
        return "settings"
    if it.name.startswith("OL_平面_") or it.name == "OL_caption_top":
        return "top"
    if it.name.startswith("OL_背面_") or it.name == "OL_caption_rear":
        return "rear"
    return "front"


@pytest.fixture
def portrait(tmp_path):
    path = tmp_path / "portrait.pptx"
    shutil.copyfile(TEMPLATES / "jp_portrait.pptx", path)
    return path


@pytest.mark.parametrize("views", [["front", "top"], ["front", "rear"], ["front", "top", "rear"]])
@pytest.mark.parametrize("show_settings", [True, False])
def test_portrait_right_angle_views_share_scale_without_overlap(portrait, tmp_path, views, show_settings):
    spec = _spec(views)
    spec.show_settings = show_settings
    info = format_camera_info_text(spec.cameras_of("ST2"), None)
    preview = stage_scene(spec, "ST2", portrait, svg_root=SVG_ROOT, info_text=info)
    dst = tmp_path / "out.pptx"
    result = fill_layout_slides(portrait, spec, dst, svg_root=SVG_ROOT)
    filled = result[0]
    exported = stage_scene(spec, "ST2", dst, svg_root=SVG_ROOT, info_text=info)

    assert filled.scale == pytest.approx(preview.scale)
    assert exported.scale == pytest.approx(preview.scale)
    assert [(it.name, scene._item_box(it)) for it in exported.items] == [
        (it.name, pytest.approx(scene._item_box(it))) for it in preview.items
    ]

    prs = Presentation(dst)
    slide = prs.slides[filled.slide_index - 1]
    sw, sh = prs.slide_width / 12700, prs.slide_height / 12700
    _assert_clear_of_notes(slide, preview)
    area, obstacles, _ = layout_region(slide, sw, sh)
    L, T, W, H = area
    groups = {}
    for it in preview.items:
        b = scene._item_box(it)
        if b is None:
            continue
        assert b[0] >= L - 0.5 and b[1] >= T - 0.5 and b[2] <= L + W + 0.5 and b[3] <= T + H + 0.5, it.name
        assert all(not _hit(b, o) for o in obstacles), it.name
        groups.setdefault(_group(it), []).append((it, b))

    assert set(views) <= set(groups)
    settings_text = "\n".join(it.text for it, _ in groups.get("settings", []))
    camera = spec.cameras_of("ST2")[0]
    assert (f"{camera.id}:{camera.camera_model}" in settings_text) == show_settings
    names = list(groups)
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            for x, xb in groups[a]:
                for y, yb in groups[b]:
                    assert not _hit(xb, yb), (x.name, y.name)

    texts = [it for it in preview.items if isinstance(it, scene.Text)]
    for i, a in enumerate(texts):
        for b in texts[i + 1:]:
            assert not _hit(scene._item_box(a), scene._item_box(b)), (a.name, b.name)

    by_name = {it.name: it for it in preview.items}
    for cam in spec.cameras_of("ST2"):
        side = by_name.get(f"OL_{cam.id}_カメラ")
        plan = by_name.get(f"OL_平面_{cam.id}_カメラ(上から)")
        rear = by_name.get(f"OL_背面_{cam.id}_カメラ背面")
        if side is not None and plan is not None and plan.part.key == side.part.key:
            assert plan.w == pytest.approx(side.w)
            assert plan.h == pytest.approx(side.h)
        if side is not None and rear is not None:
            assert max(rear.w, rear.h) == pytest.approx(min(side.w, side.h), rel=0.02)

    if "rear" in views and "top" in views:
        rear_box = scene._ra_union([b for _, b in groups["rear"]])
        top_box = scene._ra_union([b for _, b in groups["top"]])
        assert top_box[0] >= rear_box[2] - 1 or top_box[1] >= rear_box[3] - 1

    info_shape = next(s for s in slide.shapes if s.name == "カメラ視野情報")
    ib = tuple(v / 12700 for v in (
        info_shape.left, info_shape.top,
        info_shape.left + info_shape.width, info_shape.top + info_shape.height,
    ))
    for shp in slide.shapes:
        if shp.name == "グループ化 6177" or (shp.has_text_frame and shp.text.strip() == "側面図"):
            b = tuple(v / 12700 for v in (
                shp.left, shp.top, shp.left + shp.width, shp.top + shp.height,
            ))
            assert not _hit(ib, b), shp.name


def test_portrait_right_angle_preview_and_repeated_export(portrait, tmp_path):
    spec = _spec(["front", "top", "rear"])
    png = tmp_path / "preview.png"
    data = layout_preview(spec, "ST2", png, template_pptx=portrait, svg_root=SVG_ROOT)
    assert png.is_file()
    first = fill_layout_slides(portrait, spec, svg_root=SVG_ROOT)[0]
    second = fill_layout_slides(portrait, spec, svg_root=SVG_ROOT)[0]
    assert first.scale == pytest.approx(data["scale_pt_per_mm"])
    assert second.scale == pytest.approx(first.scale)
    slide = Presentation(portrait).slides[second.slide_index - 1]
    samples = [s for s in slide.shapes if s.name == "グループ化 6177"]
    assert len(samples) == 1


@pytest.mark.parametrize("size", [(720, 540), (960, 540)])
def test_landscape_right_angle_keeps_existing_layout(tmp_path, monkeypatch, size):
    from smart_report_builder.optical_layout import portrait_right_angle

    def unexpected(ctx):
        raise AssertionError("横向きでは縦型専用の配置を使わない")

    monkeypatch.setattr(portrait_right_angle, "portrait_right_angle", unexpected)
    path = tmp_path / "landscape.pptx"
    shutil.copyfile(TEMPLATES / "jp_landscape.pptx", path)
    prs = Presentation(path)
    prs.slide_width, prs.slide_height = Pt(size[0]), Pt(size[1])
    prs.save(path)
    spec = _spec(["front", "top", "rear"])
    sc = stage_scene(spec, "ST2", path, svg_root=SVG_ROOT)
    assert sc.arrangement == "columns"
    fill_layout_slides(path, spec, svg_root=SVG_ROOT)


@pytest.mark.parametrize("views", [["front", "top"], ["front", "rear"], ["front", "top", "rear"]])
def test_portrait_right_angle_keeps_gap_when_notes_move_up(portrait, tmp_path, views):
    prs = Presentation(portrait)
    for slide in prs.slides:
        for shp in slide.shapes:
            if shp.has_text_frame and "注釈" in shp.text:
                shp.top -= Pt(40)
    prs.save(portrait)

    spec = _spec(views)
    info = format_camera_info_text(spec.cameras_of("ST2"), None)
    preview = stage_scene(spec, "ST2", portrait, svg_root=SVG_ROOT, info_text=info)
    dst = tmp_path / "moved_notes.pptx"
    filled = fill_layout_slides(portrait, spec, dst, svg_root=SVG_ROOT)[0]
    slide = Presentation(dst).slides[filled.slide_index - 1]
    assert filled.scale == pytest.approx(preview.scale)
    _assert_clear_of_notes(slide, preview)

    texts = [it for it in preview.items if isinstance(it, scene.Text)]
    for i, a in enumerate(texts):
        for b in texts[i + 1:]:
            assert not _hit(scene._item_box(a), scene._item_box(b)), (a.name, b.name)