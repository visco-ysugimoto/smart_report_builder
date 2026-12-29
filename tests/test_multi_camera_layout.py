"""3 台以上の配置パターンと、情報欄のまとめ。"""

from __future__ import annotations

from smart_report_builder.optical_layout.camera_info import format_camera_info_text
from smart_report_builder.optical_layout.geometry import apply_pattern, camera_azimuth
from smart_report_builder.optical_layout.model import Camera, LayoutSpec, Stage, is_top_pattern


def _cams(n: int) -> list[Camera]:
    return [
        Camera(id=f"Cam1-{i}", stage="ST1", camera_model="CAM", lens_model="LENS")
        for i in range(1, n + 1)
    ]


def test_existing_two_camera_defaults_stay():
    stage = Stage(name="ST1", pattern="対向(左右)")
    values, _note = apply_pattern(None, stage, _cams(2), [], [])
    assert values["Cam1-1"][0] == -90
    assert values["Cam1-2"][0] == 90


def test_side_y_defaults_and_top_azimuths():
    side = Stage(name="ST1", pattern="Y字(側面)")
    values, _note = apply_pattern(None, side, _cams(3), [], [])
    assert [values[f"Cam1-{i}"][0] for i in (1, 2, 3)] == [0.0, 135.0, -135.0]
    top = Stage(name="ST1", pattern="Y字(上面)")
    cams = _cams(3)
    assert [camera_azimuth(top, cam, i, 3) for i, cam in enumerate(cams)] == [0.0, 120.0, 240.0]
    assert is_top_pattern("X字(上面)")
    assert not is_top_pattern("X字(側面)")


def test_stage_warns_when_more_than_eight_cameras():
    spec = LayoutSpec(stages=[Stage(name="ST1")], cameras=_cams(9))
    spec.validate()
    assert len(spec.cameras) == 9
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary
    from optical_layout_helpers import SVG_ROOT

    for cam in spec.cameras:
        cam.camera_model = "VTC-R120M00-SE"
        cam.lens_model = "FTV05-150"
    layout = build_stage(PartLibrary(SVG_ROOT), spec, "ST1")
    assert any("推奨は 8 台まで" in note for note in layout.notes)
    assert sum(1 for cam in layout.cameras if cam.ok) == 9


def test_free_placement_spreads_cameras():
    stage = Stage(name="ST1", pattern="自由配置")
    values, note = apply_pattern(None, stage, _cams(8), [], [])
    xs = [values[f"Cam1-{i}"][1] for i in range(1, 9)]
    assert len(set(round(x, 3) for x in xs)) == 8
    assert max(xs) - min(xs) > 100
    assert "自由配置" in note


def test_free_top_azimuths_are_even():
    stage = Stage(name="ST1", pattern="自由配置(上面)")
    cams = _cams(8)
    azimuths = [camera_azimuth(stage, cam, i, 8) for i, cam in enumerate(cams)]
    assert azimuths == [i * 45.0 for i in range(8)]
    assert is_top_pattern("自由配置(上面)")


def test_three_identical_cameras_share_one_info_block():
    text = format_camera_info_text(_cams(3), {})
    assert "カメラ1-1〜1-3" in text
    assert text.count("検査項目：") == 1
    two = format_camera_info_text(_cams(2), {})
    assert "カメラ1-1　：" in two
    assert "カメラ1-2　：" in two
    assert "〜" not in two
