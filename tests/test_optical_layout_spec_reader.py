"""機器リスト xlsm → 仕様の初期値。"""

from __future__ import annotations

import pytest
from openpyxl import Workbook

from optical_layout_helpers import SVG_ROOT, find_doc
from smart_report_builder.optical_layout.geometry import build_stage
from smart_report_builder.optical_layout.library import PartLibrary
from smart_report_builder.optical_layout.spec_reader import light_kind, read_layout_spec


def _make_xlsm(path):
    """実物の「PPT機器リスト」と同じ形の小さな表(見出し 2 行、ST2 は 2 列の結合セル)。"""
    wb = Workbook()
    ws = wb.active
    ws.title = "PPT機器リスト"
    ws.append(["No", "カテゴリ", "品名", "型式", "共通", "ST1", "ST2", None, "合計"])
    ws.append([None, None, None, None, None, "Cam1-1", "Cam1-2", "Cam1-3", None])
    ws.merge_cells("G1:H1")
    rows = [
        (1, "検査機", "VTV-9000mini", "V9KMDPL9-4MV", 1, None, None, None),
        (11, "カメラ", "500万画素", "VTC-D050M0A-SE", None, 1, None, None),
        (12, "カメラ", "1200万画素", "VTC-R120M00-SE", None, None, 1, 1),
        (13, "カメラケーブル", "3m ﾛﾎﾞｯﾄ", "VTCC-3SSRN003H", None, 1, 1, 1),
        (14, "レンズ", "ﾃﾚｾﾝﾄﾘｯｸﾚﾝｽﾞ x0.345 WD=111", "MGTL0345VM", None, 1, None, None),
        (15, "レンズ", "ﾃﾚｾﾝﾄﾘｯｸﾚﾝｽﾞ", "FTV05-150", None, None, 1, 1),
        (16, "照明", "疑似同軸落射照明(白)", "IFVA-50WHV", None, 1, None, None),
        (17, "照明", "疑似同軸落射照明(白)", "IFVA-70WHV", None, None, 1, 1),
        (18, "照明", "角型面照明(白)", "IPQC-78DWHV", None, None, 1, 1),
        (19, "照明延長ケーブル", "延長 3m", "VTLC-3", None, 1, 2, 2),
    ]
    for r in rows:
        ws.append(list(r) + [None])
    m = wb.create_sheet("Master(レンズ)")
    m.append(["ID", "x", "x", "x", "x", "カテゴリ", "メーカ", "型式", "状態", "棚No", "品名", "", "", "", "", "WD"])
    m.append([1, "", "", "", "", "レンズ", "x", "FTV05-150", "", "", "", "", "", "", "", 150.0])
    wb.save(path)
    return path


@pytest.fixture()
def xlsm(tmp_path):
    return _make_xlsm(tmp_path / "機器リスト.xlsx")


def test_reads_camera_columns_and_stages(xlsm):
    spec = read_layout_spec(xlsm, SVG_ROOT)
    assert [s.name for s in spec.stages] == ["ST1", "ST2"]
    assert [(c.id, c.stage) for c in spec.cameras] == [("Cam1-1", "ST1"), ("Cam1-2", "ST2"), ("Cam1-3", "ST2")]
    c1, c2, _ = spec.cameras
    assert (c1.camera_model, c1.lens_model, c1.table_cable_model) == ("VTC-D050M0A-SE", "MGTL0345VM", "VTCC-3SSRN003H")
    assert c1.wd_catalog_mm == 111.0          # 品名の WD=111(Master にない)
    assert c2.wd_catalog_mm == 150.0          # Master(レンズ)
    assert all(c.tilt_deg is None and c.wd_mm is None for c in spec.cameras)
    assert all(s.views == ["front"] for s in spec.stages)   # 既定は正面図(側面図)だけ


def test_lights_kind_and_alias(xlsm):
    spec = read_layout_spec(xlsm, SVG_ROOT)
    ids = [(l.id, l.base, l.kind, l.model) for l in spec.lights]
    assert ids == [
        ("Cam1-1_L1", "Cam1-1", "front", "IFVA-50WHV"),
        ("Cam1-2_L1", "Cam1-2", "front", "IFVA-70WHV"),
        ("Cam1-2_L2", "Cam1-2", "backlight", "IPQC-78WHV"),
        ("Cam1-3_L1", "Cam1-3", "front", "IFVA-70WHV"),
        ("Cam1-3_L2", "Cam1-3", "backlight", "IPQC-78WHV"),
    ]
    assert spec.lights[2].table_model == "IPQC-78DWHV" and "後継品" in spec.lights[2].flags[0]


def test_default_spec_builds_with_drawing_wd(xlsm):
    spec = read_layout_spec(xlsm, SVG_ROOT)
    lay = build_stage(PartLibrary(SVG_ROOT), spec, "ST2")
    assert all(c.ok for c in lay.cameras) and all(l.ok for l in lay.lights)
    assert [c.wd_used for c in lay.cameras] == [pytest.approx(152.6)] * 2    # 図面の WD を優先(Master は 150)
    assert [l.distance for l in lay.lights] == [38.3, 20.0, 38.3, 20.0]


def test_missing_sheet_message(tmp_path):
    wb = Workbook()
    wb.active.title = "別のシート"
    p = tmp_path / "x.xlsx"
    wb.save(p)
    with pytest.raises(ValueError, match="PPT機器リスト"):
        read_layout_spec(p)


def test_light_kind_rules():
    assert light_kind("疑似同軸落射照明") == "front"
    assert light_kind("角型面照明(白)") == "backlight"
    assert light_kind("リング照明") == "front"
    assert light_kind("バックライト") == "backlight"


def test_real_equipment_list():
    """実物の機器リスト(リポジトリの docs/機器リスト.xlsm か、環境変数 OPTICAL_TEST_XLSM)。"""
    path = find_doc("OPTICAL_TEST_XLSM", "機器リスト.xlsm")
    if path is None:
        pytest.skip("実物の機器リストがありません")
    spec = read_layout_spec(path, SVG_ROOT)
    assert spec.cameras and spec.stages
    assert all(c.camera_model and c.lens_model for c in spec.cameras)
