from __future__ import annotations

import json

import pytest

from smart_report_builder.optical_layout.library import PartLibrary
from smart_report_builder.optical_layout.model import (SCHEMA_VERSION, LayoutSpec, SpecError, json_schema,
                                                       normalize_pattern)
from optical_layout_helpers import SVG_ROOT, golden_files, load_golden


def _spec() -> LayoutSpec:
    return LayoutSpec.from_dict(load_golden(golden_files()[0])["spec"])


def test_json_round_trip(tmp_path):
    spec = _spec()
    spec.stages[0].views = ["front", "top"]
    spec.stages[0].area_pt = [10, 80, 500, 500]
    path = tmp_path / "optical_layout.json"
    spec.save(path)
    again = LayoutSpec.load(path)
    assert again.to_dict() == spec.to_dict()
    assert json.loads(path.read_text(encoding="utf-8"))["schema_version"] == SCHEMA_VERSION


@pytest.mark.parametrize("text,name", [("対向", "対向(上下)"), ("左右対向", "対向(左右)"), ("対向（左右）", "対向(左右)"),
                                       ("Ｖ字", "V字"), ("並列", "並列"), ("直角", "直角")])
def test_pattern_aliases(text, name):
    assert normalize_pattern(text) == name


@pytest.mark.parametrize("change,message", [
    (lambda d: d["stages"][0].update(pattern="斜め"), "配置パターン"),
    (lambda d: d["stages"][0].update(views=["side"]), "views"),
    (lambda d: d["cameras"][0].update(stage="ST9"), "ST9"),
    (lambda d: d["lights"][0].update(base="Cam9"), "Cam9"),
    (lambda d: d.update(schema_version=99), "版"),
    (lambda d: d["cameras"].append(dict(d["cameras"][0])), "重複"),
])
def test_validation_errors(change, message):
    data = _spec().to_dict()
    change(data)
    with pytest.raises(SpecError) as e:
        LayoutSpec.from_dict(data)
    assert message in str(e.value)


def test_bad_json_message():
    with pytest.raises(SpecError):
        LayoutSpec.from_json("{not json")


def test_schema_lists_fields():
    s = json_schema()
    assert "stages" in s["properties"] and "cameras" in s["properties"]
    lights = s["properties"]["lights"]["items"]["properties"]
    assert "x_mm" in lights and "y_mm" in lights and "top_angle_deg" in lights
    assert "light_xy_origin" in s["properties"]["stages"]["items"]["properties"]


def test_missing_light_xy_origin_stays_work_center():
    spec = _spec()
    assert spec.stages[0].light_xy_origin == "work"
    spec.stages[0].light_xy_origin = "camera"
    again = LayoutSpec.from_dict(spec.to_dict())
    assert again.stages[0].light_xy_origin == "camera"
    data = _spec().to_dict()
    data["stages"][0].pop("light_xy_origin", None)
    assert LayoutSpec.from_dict(data).stages[0].light_xy_origin == "work"


def test_light_xy_round_trip_and_blank_stays_automatic():
    spec = _spec()
    assert spec.lights[0].x_mm is None and spec.lights[0].y_mm is None
    spec.lights[0].x_mm = -12.5
    spec.lights[0].y_mm = 8
    again = LayoutSpec.from_dict(spec.to_dict())
    assert again.lights[0].x_mm == -12.5
    assert again.lights[0].y_mm == 8.0
    blank = LayoutSpec.from_dict(_spec().to_dict())
    assert blank.lights[0].x_mm is None and blank.lights[0].y_mm is None


def test_light_top_angle_round_trip_and_blank_stays_unset():
    spec = _spec()
    assert spec.lights[0].top_angle_deg is None
    spec.lights[0].angle_deg = 15
    spec.lights[0].top_angle_deg = -25
    again = LayoutSpec.from_dict(spec.to_dict())
    assert again.lights[0].angle_deg == 15
    assert again.lights[0].top_angle_deg == -25
    blank = LayoutSpec.from_dict(_spec().to_dict())
    assert blank.lights[0].top_angle_deg is None


def test_light_top_angle_rejects_non_finite():
    data = _spec().to_dict()
    data["lights"][0]["top_angle_deg"] = "斜め"
    with pytest.raises(SpecError) as err:
        LayoutSpec.from_dict(data)
    assert "上面角度" in str(err.value)


def test_light_xy_rejects_non_finite():
    data = _spec().to_dict()
    data["lights"][0]["x_mm"] = "横"
    with pytest.raises(SpecError) as err:
        LayoutSpec.from_dict(data)
    assert "X" in str(err.value)


def test_library_resolve_and_cable():
    lib = PartLibrary(SVG_ROOT)
    r = lib.resolve("IPQC-78DWHV", "light")
    assert r.model == "IPQC-78WHV" and not r.warning
    assert lib.resolve("ｖｔｃ－ｒ１２０ｍ００－ｓｅ", "camera").model == "VTC-R120M00-SE"
    near = lib.resolve("VTC-R120M00-SX", "camera")
    assert near.model == "VTC-R120M00-SE" and near.warning
    assert lib.resolve("XYZ", "camera").model == ""
    assert lib.cable_for("VTC-R120M00-SE") == "VT Digital E SE"


def test_parse_part_marks_and_wd():
    lib = PartLibrary(SVG_ROOT)
    lens = lib.part("FTV05-150", 1)
    assert lens.std_wd == pytest.approx(152.6)
    assert 125.5 in lens.dim_texts
    assert "JOIN_MARK" not in lens.clean_svg and "<text" not in lens.clean_svg
    x0, y0, x1, y1 = lens.content_box()
    assert 0 <= x0 < x1 <= lens.w and 0 <= y0 < y1 <= lens.h


def test_library_retries_missing_part_after_sync(tmp_path):
    """リスト同期前の「図なし」を、同期後の再試行で拾えること。"""
    import os

    root = tmp_path / "svg_cache"
    cam = root / "cam_svg"
    cam.mkdir(parents=True)
    stamp = root / "sync_result.json"
    stamp.write_text('{"ok":true}', encoding="utf-8")
    os.utime(stamp, (1_700_000_000, 1_700_000_000))
    lib = PartLibrary(root)
    assert lib.part("CAM-NEW", 1) is None
    assert lib.resolve("CAM-NEW", "camera").model == ""

    src = next((SVG_ROOT / "cam_svg").glob("*_1.svg"))
    (cam / "CAM-NEW_1.svg").write_bytes(src.read_bytes())
    stamp.write_text('{"ok":true,"n":1}', encoding="utf-8")
    os.utime(stamp, (1_700_000_100, 1_700_000_100))

    assert lib.part("CAM-NEW", 1) is not None
    assert "CAM-NEW" in lib.models()["camera"]
    assert lib.resolve("CAM-NEW", "camera").model == "CAM-NEW"
