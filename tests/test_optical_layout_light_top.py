"""平面図の照明図選択と発光部の位置合わせ。"""

from __future__ import annotations

from pathlib import Path

import pytest

from smart_report_builder.optical_layout.geometry import LightResult, StageLayout
from smart_report_builder.optical_layout.library import LIGHT, PartLibrary
from smart_report_builder.optical_layout.model import Light, Stage
from smart_report_builder.optical_layout.scene import cropped_pic
from smart_report_builder.optical_layout.topview import top_items


def _svg(*, width: float = 200.0, height: float = 80.0, light: bool = False, mark_cx: float | None = None) -> str:
    mark = ""
    if light:
        cx = width / 2.0 if mark_cx is None else mark_cx
        x0, x1 = cx - 20.0, cx + 20.0
        y0, y1 = height - 12.0, height - 8.0
        mark = (
            f'<g id="LIGHT_MARK">'
            f'<path d="M{x1:.2f} {y0:.2f} L{x1:.2f} {y1:.2f} L{x0:.2f} {y1:.2f} L{x0:.2f} {y0:.2f} Z" fill="#00FF00"/>'
            f'<path d="M{cx + 9:.2f} {y1:.2f} L{cx:.2f} {y1 + 15:.2f} L{cx - 9:.2f} {y1:.2f} Z" fill="#00FF00"/>'
            f"</g>"
        )
    return (
        f'<svg width="{width:.6f}" height="{height:.6f}" xmlns="http://www.w3.org/2000/svg">'
        f'<rect x="10" y="10" width="{width - 20:.2f}" height="{height - 30:.2f}" '
        f'stroke="#000000" stroke-width="2" fill="#FFFFFF"/>'
        f"{mark}</svg>"
    )


def _write(folder: Path, model: str, fig: int, *, light: bool = False, mark_cx: float | None = None) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"{model}_{fig}.svg").write_text(_svg(light=light, mark_cx=mark_cx), encoding="utf-8")


def _lib(tmp_path: Path) -> tuple[PartLibrary, Path]:
    led = tmp_path / "led_svg"
    led.mkdir()
    return PartLibrary(tmp_path), led


def _layout(model: str, face_x: float = 40.0, emit_y: float = 1.0) -> StageLayout:
    light = LightResult(
        spec=Light(id="L1", stage="ST1", model=model),
        ok=True,
        face=(face_x, -8.0),
        emit_dir=(0.0, emit_y),
    )
    return StageLayout(Stage("ST1"), [], [light], [], 120.0, "", [], [])


def test_new_three_views_select_top(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "NEW3", 1, light=True)
    _write(led, "NEW3", 2, light=True)
    _write(led, "NEW3", 3, light=True)
    part, fig = lib.light_top_part("NEW3")
    assert fig == 3 and part is not None and part.has(LIGHT)


def test_new_missing_front_selects_top(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "NOFRONT", 1, light=True)
    _write(led, "NOFRONT", 3, light=True)
    part, fig = lib.light_top_part("NOFRONT")
    assert fig == 3 and part is not None


def test_generated_front_still_selects_top(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "GENFRONT", 1, light=True)
    _write(led, "GENFRONT", 2, light=True)
    _write(led, "GENFRONT", 3, light=True)
    part, fig = lib.light_top_part("GENFRONT")
    assert fig == 3 and part is not None


def test_set_with_marked_figure2_is_omitted(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    for fig in range(1, 5):
        _write(led, "SETMARK", fig, light=(fig == 2))
    part, fig = lib.light_top_part("SETMARK")
    assert part is None and fig == 0


def test_set_without_marked_figure2_uses_figure2(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    for fig in range(1, 5):
        _write(led, "SETPLAIN", fig, light=False)
    part, fig = lib.light_top_part("SETPLAIN")
    assert fig == 2 and part is not None and not part.has(LIGHT)


def test_new_front_only_is_omitted_with_note(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "FRONTONLY", 1, light=True)
    _write(led, "FRONTONLY", 2, light=True)
    part, fig = lib.light_top_part("FRONTONLY")
    assert part is None and fig == 0
    notes: list[str] = []
    items = top_items(lib, _layout("FRONTONLY"), notes)
    assert all(it.owner != "L1" for it in items)
    assert any("図3/図2" in note and "省略" in note for note in notes)


def test_side_only_is_omitted(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "SIDEONLY", 1, light=True)
    part, fig = lib.light_top_part("SIDEONLY")
    assert part is None and fig == 0


def test_legacy_unmarked_figure2_is_kept(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "OLDNONE", 1, light=True)
    _write(led, "OLDNONE", 2, light=False)
    _write(led, "OLDPLAIN3", 1, light=True)
    _write(led, "OLDPLAIN3", 2, light=False)
    _write(led, "OLDPLAIN3", 3, light=False)
    _write(led, "OLDMARK3", 1, light=True)
    _write(led, "OLDMARK3", 2, light=False)
    _write(led, "OLDMARK3", 3, light=True)
    for model in ("OLDNONE", "OLDPLAIN3", "OLDMARK3"):
        part, fig = lib.light_top_part(model)
        assert fig == 2 and part is not None and not part.has(LIGHT)


def test_marked_top_aligns_emitter_and_extent(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "OFFSET", 1, light=True)
    _write(led, "OFFSET", 2, light=True)
    _write(led, "OFFSET", 3, light=True, mark_cx=70.0)
    layout = _layout("OFFSET", face_x=25.0, emit_y=0.5)
    notes: list[str] = []
    items = top_items(lib, layout, notes)
    light_items = [it for it in items if it.owner == "L1"]
    assert len(light_items) == 1
    item = light_items[0]
    part = item.part
    assert part is not None and part.has(LIGHT)
    assert item.rot == 0.0
    kx = item.w / part.w
    mark_x = item.x + (part.marks[LIGHT].px - part.w / 2.0) * kx
    assert abs(mark_x - 25.0) < 1e-6
    x0, x1, _ym = item.extent()
    c0, _c1, c2, _c3 = part.content_box()
    content_x0 = item.x + (c0 - part.w / 2.0) * kx
    content_x1 = item.x + (c2 - part.w / 2.0) * kx
    assert abs(x0 - content_x0) < 1e-6
    assert abs(x1 - content_x1) < 1e-6
    pic = cropped_pic("平面_L1", part, item.x, item.y, item.w, item.h, item.rot)
    content_cx = item.x + ((c0 + c2) / 2.0 - part.w / 2.0) * kx
    assert abs(pic.cx - content_cx) < 1e-6
    assert "LIGHT_MARK" not in part.clean_svg
    assert "#00FF00" not in part.clean_svg
    assert "#00ff00" not in part.clean_svg.lower()


def test_legacy_unmarked_keeps_drawing_center(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "CENTER", 1, light=True)
    _write(led, "CENTER", 2, light=False)
    items = top_items(lib, _layout("CENTER", face_x=18.0), [])
    item = next(it for it in items if it.owner == "L1")
    assert item.x == 18.0
    assert item.y == 0.0
    assert item.part is not None
    assert not item.part.has(LIGHT)


def _top_light(lib: PartLibrary, layout: StageLayout):
    return next(it for it in top_items(lib, layout, []) if it.owner == "L1")


def test_blank_xy_keeps_automatic_top_position(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "AUTOXY", 1, light=True)
    _write(led, "AUTOXY", 3, light=True, mark_cx=70.0)
    layout = _layout("AUTOXY", face_x=25.0, emit_y=0.5)
    assert layout.lights[0].spec.x_mm is None
    assert layout.lights[0].spec.y_mm is None
    item = _top_light(lib, layout)
    part = item.part
    assert part is not None and part.has(LIGHT)
    kx = item.w / part.w
    mark_x = item.x + (part.marks[LIGHT].px - part.w / 2.0) * kx
    assert abs(mark_x - 25.0) < 1e-6
    assert item.y == 0.0
    assert layout.lights[0].face == (25.0, -8.0)


def _mark_x(item) -> float:
    part = item.part
    assert part is not None
    if not part.has(LIGHT):
        return item.x
    kx = item.w / part.w
    return item.x + (part.marks[LIGHT].px - part.w / 2.0) * kx


def test_set_xy_moves_top_item_to_the_emitting_face(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "SETXY", 1, light=True)
    _write(led, "SETXY", 3, light=True, mark_cx=70.0)
    layout = _layout("SETXY", face_x=25.0, emit_y=0.5)
    auto = _top_light(lib, layout)
    layout.lights[0].spec.x_mm = 12.0
    layout.lights[0].spec.y_mm = -30.0
    item = _top_light(lib, layout)
    assert abs(_mark_x(item) - 12.0) < 1e-6
    assert item.y == -30.0
    assert item.z == 30.0
    assert item.x != auto.x or item.y != auto.y


def test_set_only_x_keeps_automatic_y(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "ONLYX", 1, light=True)
    _write(led, "ONLYX", 3, light=True)
    layout = _layout("ONLYX", face_x=18.0)
    auto = _top_light(lib, layout)
    layout.lights[0].spec.x_mm = -4.5
    item = _top_light(lib, layout)
    assert abs(_mark_x(item) - (-4.5)) < 1e-6
    assert item.y == auto.y


def test_set_only_y_keeps_automatic_x(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "ONLYY", 1, light=True)
    _write(led, "ONLYY", 3, light=True)
    layout = _layout("ONLYY", face_x=18.0)
    auto = _top_light(lib, layout)
    layout.lights[0].spec.y_mm = 22.0
    item = _top_light(lib, layout)
    assert abs(_mark_x(item) - _mark_x(auto)) < 1e-6
    assert item.y == 22.0


def test_camera_origin_shifts_top_x_by_the_base_camera() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import LIGHT, PartLibrary

    spec = _st2_spec()
    spec.stage("ST2").light_xy_origin = "camera"
    light = next(item for item in spec.lights if item.id == "Cam1-2_L1")
    light.x_mm = 5.0
    lib = PartLibrary(SVG_ROOT)
    layout = build_stage(lib, spec, "ST2")
    cam = next(item for item in layout.cameras if item.id == "Cam1-2")
    placed = next(item for item in layout.lights if item.id == "Cam1-2_L1")
    assert placed.face[0] == pytest.approx(cam.focus[0] + 5.0)
    part, _fig = lib.light_top_part(placed.spec.model)
    if part is not None:
        item = next(it for it in top_items(lib, layout, []) if it.owner == "Cam1-2_L1")
        assert abs(_mark_x(item) - (cam.focus[0] + 5.0)) < 1e-6
    mark = placed.placed.mark(LIGHT)
    assert abs(mark[0] - placed.face[0]) < 1e-6


def _st2_spec():
    from optical_layout_helpers import golden_files, load_golden
    from smart_report_builder.optical_layout.model import LayoutSpec

    return LayoutSpec.from_dict(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])


def test_blank_xy_keeps_side_face_from_lwd_and_angle() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary

    spec = _st2_spec()
    lib = PartLibrary(SVG_ROOT)
    before = {light.id: light.face for light in build_stage(lib, spec, "ST2").lights if light.ok}
    spec.stage("ST2").light_xy_origin = "camera"
    after = {light.id: light.face for light in build_stage(lib, spec, "ST2").lights if light.ok}
    assert before == after
    assert before


def test_work_xy_moves_side_face_and_top_together() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import LIGHT, PartLibrary

    spec = _st2_spec()
    light = next(item for item in spec.lights if item.id == "Cam1-2_L1")
    light.x_mm = 12.0
    light.y_mm = -8.0
    lib = PartLibrary(SVG_ROOT)
    layout = build_stage(lib, spec, "ST2")
    placed = next(item for item in layout.lights if item.id == "Cam1-2_L1")
    other = next(item for item in layout.lights if item.id == "Cam1-3_L1")
    assert placed.face == (12.0, -8.0)
    mark = placed.placed.mark(LIGHT)
    assert abs(mark[0] - 12.0) < 1e-6 and abs(mark[1] - (-8.0)) < 1e-6
    blank = _st2_spec()
    auto_layout = build_stage(lib, blank, "ST2")
    auto = next(item for item in auto_layout.lights if item.id == "Cam1-2_L1")
    assert placed.angle == pytest.approx(auto.angle)
    assert placed.distance == pytest.approx(auto.distance)
    other_auto = next(item for item in auto_layout.lights if item.id == "Cam1-3_L1")
    assert other.face == other_auto.face
    row = next(item for item in layout.checks if item.id == "Cam1-2_L1")
    assert row.light_face_error == pytest.approx(0.0, abs=1e-6)


def test_xy_keeps_entered_angle_and_lwd() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary

    spec = _st2_spec()
    spec.stage("ST2").light_xy_origin = "camera"
    light = next(item for item in spec.lights if item.id == "Cam1-2_L1")
    light.angle_deg = 0.0
    light.distance_mm = 38.3
    light.x_mm = 10.0
    light.y_mm = 10.0
    lib = PartLibrary(SVG_ROOT)
    placed = next(item for item in build_stage(lib, spec, "ST2").lights if item.id == "Cam1-2_L1")
    assert placed.angle == pytest.approx(0.0)
    assert placed.distance == pytest.approx(38.3)
    assert placed.face[0] == pytest.approx(placed.focus[0] + 10.0)
    assert placed.face[1] == pytest.approx(placed.focus[1] + 10.0)


def test_preview_xy_hints_follow_the_stage_origin() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.api import layout_preview

    spec = _st2_spec()
    lib_lights = {item["id"]: item for item in layout_preview(spec, "ST2", svg_root=SVG_ROOT)["lights"]}
    work_x = lib_lights["Cam1-2_L1"]["top_x_mm"]
    spec.stage("ST2").light_xy_origin = "camera"
    camera_lights = {item["id"]: item for item in layout_preview(spec, "ST2", svg_root=SVG_ROOT)["lights"]}
    camera = next(item for item in layout_preview(spec, "ST2", svg_root=SVG_ROOT)["cameras"] if item["id"] == "Cam1-2")
    assert camera_lights["Cam1-2_L1"]["top_x_mm"] == pytest.approx(work_x - camera["focus"][0])
    assert camera_lights["Cam1-2_L1"]["angle_deg"] == pytest.approx(lib_lights["Cam1-2_L1"]["angle_deg"])


def test_camera_origin_uses_each_lights_wd_point() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary

    spec = _st2_spec()
    spec.stage("ST2").light_xy_origin = "camera"
    for cam in spec.cameras:
        if cam.id == "Cam1-2":
            cam.offset_x_mm = -20.0
        elif cam.id == "Cam1-3":
            cam.offset_x_mm = 25.0
    for light in spec.lights:
        if light.stage == "ST2" and light.id in ("Cam1-2_L1", "Cam1-3_L1"):
            light.x_mm = 6.0
            light.y_mm = -10.0
    lib = PartLibrary(SVG_ROOT)
    layout = build_stage(lib, spec, "ST2")
    cams = {cam.id: cam for cam in layout.cameras}
    for light_id, cam_id in (("Cam1-2_L1", "Cam1-2"), ("Cam1-3_L1", "Cam1-3")):
        light = next(item for item in layout.lights if item.id == light_id)
        focus = cams[cam_id].focus
        assert light.face[0] == pytest.approx(focus[0] + 6.0)
        assert light.face[1] == pytest.approx(focus[1] - 10.0)
    assert cams["Cam1-2"].focus[0] != cams["Cam1-3"].focus[0]
    assert cams["Cam1-2"].focus[0] == pytest.approx(-20.0)
    assert cams["Cam1-3"].focus[0] == pytest.approx(25.0)


def _mark_xy(item) -> tuple[float, float]:
    from smart_report_builder.optical_layout.geometry import rot

    part = item.part
    assert part is not None and part.has(LIGHT)
    kx = item.w / part.w
    mx = (part.marks[LIGHT].px - part.w / 2.0) * kx
    my = part.marks[LIGHT].py - part.h / 2.0
    rx, ry = rot(mx, my, item.rot)
    return item.x + rx, item.y + ry


def test_blank_top_angle_keeps_the_current_top_orientation(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "TOPANG0", 1, light=True)
    _write(led, "TOPANG0", 3, light=True, mark_cx=70.0)
    layout = _layout("TOPANG0", face_x=25.0)
    assert layout.lights[0].spec.top_angle_deg is None
    item = _top_light(lib, layout)
    assert item.rot == 0.0
    assert abs(_mark_xy(item)[0] - 25.0) < 1e-6


def test_top_angle_rotates_the_plan_light_and_keeps_the_face_x(tmp_path: Path) -> None:
    lib, led = _lib(tmp_path)
    _write(led, "TOPANG", 1, light=True)
    _write(led, "TOPANG", 3, light=True, mark_cx=70.0)
    layout = _layout("TOPANG", face_x=25.0)
    layout.lights[0].spec.angle_deg = 18.0
    layout.lights[0].spec.top_angle_deg = 90.0
    layout.lights[0].spec.x_mm = 12.0
    layout.lights[0].spec.y_mm = -16.0
    item = _top_light(lib, layout)
    assert item.rot == pytest.approx(90.0)
    mark_x, _mark_y = _mark_xy(item)
    assert mark_x == pytest.approx(12.0)
    assert item.y == pytest.approx(-16.0)
    assert layout.lights[0].spec.angle_deg == 18.0


def test_top_angle_does_not_change_the_side_view_angle() -> None:
    from optical_layout_helpers import SVG_ROOT
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary
    from smart_report_builder.optical_layout.topview import top_items

    spec = _st2_spec()
    light = next(item for item in spec.lights if item.id == "Cam1-2_L1")
    light.angle_deg = 0.0
    light.top_angle_deg = 45.0
    lib = PartLibrary(SVG_ROOT)
    layout = build_stage(lib, spec, "ST2")
    placed = next(item for item in layout.lights if item.id == "Cam1-2_L1")
    assert placed.angle == pytest.approx(0.0)
    item = next(it for it in top_items(lib, layout, []) if it.owner == "Cam1-2_L1")
    assert item.rot == pytest.approx(45.0)


def test_two_lights_on_one_camera_separate_in_depth(tmp_path: Path) -> None:
    """同じカメラの照明は上面図でカメラ中心に重ねず、奥行き方向へ分ける。"""
    from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.model import LayoutSpec

    spec = LayoutSpec.from_dict(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])
    for light in spec.lights:
        if light.id == "Cam1-2_L2":
            light.model = "IFVA-70WHV"
    lib = PartLibrary(SVG_ROOT)
    layout = build_stage(lib, spec, "ST2")
    items = top_items(lib, layout, [])
    lights = [it for it in items if it.name.endswith("_発光面")]
    assert lights
    cams = {c.id: c for c in layout.cameras if c.ok}
    by_base: dict[str, list] = {}
    for light in layout.lights:
        if light.ok:
            by_base.setdefault(light.base, []).append(light.id)
    for it in lights:
        cam = cams.get(next(l.base for l in layout.lights if l.id == it.owner))
        if cam is not None:
            assert abs(it.y) > 1.0
    for ids in by_base.values():
        ys = [it.y for it in lights if it.owner in ids]
        if len(ys) >= 2:
            assert max(ys) - min(ys) > 8.0
