"""縦型の並列・対向・V字配置: 全表示の組み合わせで縮尺を揃え、重なりを防ぐ。"""

from __future__ import annotations

import shutil
import pytest
from pptx import Presentation

from optical_layout_helpers import SVG_ROOT
from smart_report_builder.optical_layout import api, scene
from smart_report_builder.optical_layout import portrait_right_angle as portrait_layout
from smart_report_builder.optical_layout.camera_info import format_camera_info_text
from smart_report_builder.optical_layout.render_pptx import layout_region
from smart_report_builder.optical_layout.topview import top_items
from test_optical_layout_portrait_right_angle import (
    TEMPLATES, _assert_clear_of_notes, _exported_boxes, _group, _hit, _spec,
)

PATTERNS = ["並列", "対向(上下)", "対向(左右)", "V字"]
VIEWS = [
    ["front"], ["front", "top"], ["front", "rear"], ["front", "top", "rear"],
    ["top"], ["rear"], ["top", "rear"],
]


@pytest.mark.parametrize("views", VIEWS)
@pytest.mark.parametrize("pattern", PATTERNS)
def test_portrait_patterns_share_scale_without_overlap(tmp_path, pattern, views):
    source = tmp_path / "portrait.pptx"
    shutil.copyfile(TEMPLATES / "jp_portrait.pptx", source)
    spec = _spec(views)
    spec.stage("ST2").pattern = pattern
    info = format_camera_info_text(spec.cameras_of("ST2"), None)

    # 直角配置の側面図のみの後でも、キャッシュが別の配置に影響しない。
    previous = _spec(["front"])
    api.stage_scene(previous, "ST2", source, svg_root=SVG_ROOT, info_text=info)
    preview = api.stage_scene(spec, "ST2", source, svg_root=SVG_ROOT, info_text=info)
    dst = tmp_path / "out.pptx"
    filled = api.fill_layout_slides(source, spec, dst, svg_root=SVG_ROOT)[0]
    exported = api.stage_scene(spec, "ST2", dst, svg_root=SVG_ROOT, info_text=info)

    assert filled.scale == pytest.approx(preview.scale)
    assert exported.scale == pytest.approx(preview.scale)
    assert [it.name for it in exported.items] == [it.name for it in preview.items]
    for a, b in zip(exported.items, preview.items):
        assert scene._item_box(a) == pytest.approx(scene._item_box(b)), a.name

    prs = Presentation(dst)
    slide = prs.slides[filled.slide_index - 1]
    sw, sh = prs.slide_width / 12700, prs.slide_height / 12700
    _assert_clear_of_notes(slide, preview)
    L, T, W, H = preview.area
    _, obstacles, _ = layout_region(slide, sw, sh)

    groups = {}
    for it in preview.items:
        b = scene._item_box(it)
        if b is None:
            continue
        assert b[0] >= L - 0.5 and b[1] >= T - 0.5 and b[2] <= L + W + 0.5 and b[3] <= T + H + 0.5, it.name
        assert all(not _hit(b, o) for o in obstacles), it.name
        groups.setdefault(_group(it), []).append(it)
    assert set(views) == set(groups) - {"settings"}

    names = list(groups)
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            for x in groups[a]:
                for y in groups[b]:
                    assert not _hit(scene._item_box(x), scene._item_box(y)), (x.name, y.name)

    texts = [it for it in preview.items if isinstance(it, scene.Text)]
    for i, a in enumerate(texts):
        for b in texts[i + 1:]:
            assert not _hit(scene._item_box(a), scene._item_box(b)), (a.name, b.name)
        tb = scene._item_box(a)
        inner = (tb[0] + 0.5, tb[1] + 0.5, tb[2] - 0.5, tb[3] - 0.5)
        for line in preview.items:
            if isinstance(line, scene.Line):
                assert all(portrait_layout._distance(inner, seg) > 0
                           for seg in portrait_layout._segments(line)), (a.name, a.text, line.name)

    by_name = {it.name: it for it in preview.items}
    lib = api.library(spec, SVG_ROOT)
    lay = api.build_layout(spec, SVG_ROOT)["ST2"]
    tops = {t.name: t for t in top_items(lib, lay, [])}
    for cam in lay.cameras:
        if not cam.ok:
            continue
        side = by_name.get(f"OL_{cam.id}_カメラ")
        rear = by_name.get(f"OL_背面_{cam.id}_カメラ背面")
        camera = cam.camera.part
        c0 = camera.content_box()
        cross = min(c0[2] - c0[0], c0[3] - c0[1])
        if rear is not None:
            assert max(rear.w, rear.h) == pytest.approx(cross * preview.scale, rel=0.02)
        if side is not None:
            assert side.w == pytest.approx((c0[2] - c0[0]) * preview.scale, rel=0.02)
        for suffix in ("_レンズ(上から)", "_カメラ背面"):
            plan = by_name.get(f"OL_平面_{cam.id}{suffix}")
            top = tops.get(f"{cam.id}{suffix}")
            if plan is not None and top is not None and suffix == "_レンズ(上から)":
                p0 = top.part.content_box()
                assert plan.w == pytest.approx(top.w * (p0[2] - p0[0]) / top.part.w * preview.scale, rel=0.02)
                assert plan.h == pytest.approx(top.h * (p0[3] - p0[1]) / top.part.h * preview.scale, rel=0.02)

    actual = dict(_exported_boxes(slide.shapes))
    for it in preview.items:
        if isinstance(it, scene.Pic):
            assert it.name in actual
            assert actual[it.name] == pytest.approx(scene._item_box(it), abs=0.1)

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


@pytest.mark.parametrize("pattern", PATTERNS)
def test_landscape_patterns_keep_existing_layout(tmp_path, monkeypatch, pattern):
    def unexpected(ctx):
        raise AssertionError("横向きでは縦型専用の配置を使わない")

    monkeypatch.setattr(portrait_layout, "portrait_right_angle", unexpected)
    path = tmp_path / "landscape.pptx"
    shutil.copyfile(TEMPLATES / "jp_landscape.pptx", path)
    spec = _spec(["front", "top", "rear"])
    spec.stage("ST2").pattern = pattern
    sc = api.stage_scene(spec, "ST2", path, svg_root=SVG_ROOT)
    assert sc.slide_w > sc.slide_h
    assert sc.items
    api.fill_layout_slides(path, spec, svg_root=SVG_ROOT)
