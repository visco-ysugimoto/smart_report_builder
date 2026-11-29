"""VBA 版 layout_tool v0.6.1 と同じ位置になること(正解 = VBA 版の試験結果の DUMP 行)。"""

from __future__ import annotations

import copy

import pytest

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.dimensions import stage_dims
from smart_report_builder.optical_layout.geometry import build_stage
from smart_report_builder.optical_layout.library import PartLibrary
from smart_report_builder.optical_layout.model import LayoutSpec

TOL_MM = 0.001
TOL_DEG = 0.001


@pytest.fixture(scope="module")
def lib():
    return PartLibrary(SVG_ROOT)


def _angle_diff(a: float, b: float) -> float:
    d = abs(a - b) % 360
    return min(d, 360 - d)


@pytest.mark.parametrize("path", golden_files(), ids=lambda p: p.stem)
def test_positions_match_vba(lib, path):
    g = load_golden(path)
    spec = LayoutSpec.from_dict(g["spec"])
    for stage, expected in g["expected"].items():
        lay = build_stage(lib, spec, stage)
        got = {f"{p.label}|{p.role}": p for p in lay.placed}
        assert set(got) == set(expected), stage
        for key, (cx, cy, rot) in expected.items():
            p = got[key]
            assert abs(p.cx - cx) <= TOL_MM, (stage, key, p.cx, cx)
            assert abs(p.cy - cy) <= TOL_MM, (stage, key, p.cy, cy)
            assert _angle_diff(p.rot, rot) <= TOL_DEG, (stage, key, p.rot, rot)
        for cam_id, t in g["tilts"].get(stage, {}).items():
            row = next(r for r in lay.checks if r.id == cam_id)
            assert abs(row.actual_tilt - t["tilt"]) <= TOL_DEG
            assert row.focus_error <= TOL_MM
            assert row.join_error <= TOL_MM


@pytest.mark.parametrize("path", golden_files(), ids=lambda p: p.stem)
def test_dimensions_match_vba(lib, path):
    g = load_golden(path)
    spec = LayoutSpec.from_dict(g["spec"])
    seen = 0
    for stage in g["expected"]:
        dims = stage_dims(build_stage(lib, spec, stage))
        for cam_id, d in dims.items():
            for idx, (text, length) in g["dims"].get(cam_id, {}).items():
                line = d.lines[int(idx) - 1]
                assert line.text == text, (cam_id, idx)
                assert abs(line.length - length) <= 0.006, (cam_id, idx, line.length, length)   # 正解は小数 2 桁
                seen += 1
    assert seen > 0


def test_light_defaults_reproduce_vba(lib):
    """距離・角度を空欄(自動)にしても、VBA 版の表読み込みと同じ値・同じ位置になる。"""
    g = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))
    data = copy.deepcopy(g["spec"])
    kinds = {"IFVA-50WHV": "coaxial", "IFVA-70WHV": "coaxial", "IPQC-78WHV": "backlight"}
    for light in data["lights"]:
        light["kind"] = kinds[light["model"]]
        light["distance_mm"] = None
        light["angle_deg"] = None
    spec = LayoutSpec.from_dict(data)
    for stage, expected in g["expected"].items():
        lay = build_stage(lib, spec, stage)
        for l in lay.lights:
            want = next(x for x in g["spec"]["lights"] if x["id"] == l.id)
            assert l.distance == pytest.approx(want["distance_mm"], abs=1e-9)
            assert l.angle == pytest.approx(want["angle_deg"], abs=1e-9)
            assert l.flags   # 自動で決めた値は記録が残る
        got = {f"{p.label}|{p.role}": p for p in lay.placed}
        for key, (cx, cy, rot) in expected.items():
            assert abs(got[key].cx - cx) <= TOL_MM and abs(got[key].cy - cy) <= TOL_MM


def test_wd_prefers_drawing_then_catalog(lib):
    """WD: 入力値 → レンズ図の WD → Master(レンズ) の順。"""
    spec = LayoutSpec.from_dict({
        "stages": [{"name": "ST1"}],
        "cameras": [{"id": "C1", "stage": "ST1", "camera_model": "VTC-R120M00-SE", "lens_model": "FTV05-150",
                     "wd_catalog_mm": 999.0}],
        "lights": [],
    })
    lay = build_stage(lib, spec, "ST1")
    assert lay.cameras[0].wd_used == pytest.approx(152.6)
    assert lay.cameras[0].wd_source == "レンズ図"
    spec.cameras[0].wd_mm = 140.0
    lay = build_stage(lib, spec, "ST1")
    assert lay.cameras[0].wd_used == 140.0 and lay.cameras[0].wd_source == "入力"


def test_lr_opposed_defaults_and_focus(lib):
    spec = LayoutSpec.from_dict({
        "stages": [{"name": "ST1", "pattern": "対向(左右)"}],
        "cameras": [{"id": f"C{k}", "stage": "ST1", "camera_model": "VTC-R120M00-SE", "lens_model": "FTV05-150"}
                    for k in (1, 2)],
        "lights": [],
    })
    lay = build_stage(lib, spec, "ST1")
    assert [c.tilt for c in lay.cameras] == [-90.0, 90.0]
    assert lay.cameras[0].tip[0] < 0 < lay.cameras[1].tip[0]     # 1 台目が左
    for c in lay.cameras:
        assert abs(c.focus[0]) < 1e-6 and abs(c.focus[1]) < 1e-6


def test_missing_drawing_is_reported_not_raised(lib):
    spec = LayoutSpec.from_dict({
        "stages": [{"name": "ST1"}],
        "cameras": [{"id": "C1", "stage": "ST1", "camera_model": "NO-SUCH", "lens_model": "FTV05-150"}],
        "lights": [{"id": "L1", "stage": "ST1", "model": "NO-LIGHT", "base": "C1"}],
    })
    lay = build_stage(lib, spec, "ST1")
    assert not lay.cameras[0].ok and "カメラ図がありません" in lay.cameras[0].message
    assert not lay.lights[0].ok
    assert any("NO-SUCH" in n for n in lay.notes)
