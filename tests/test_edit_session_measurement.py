"""edit_session の JSON 往復と save 時 PPTX 書き込み回数の計測（閾値アサートなし）。"""

from __future__ import annotations

import json
import time
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

import pytest
from PIL import Image

from smart_report_builder import edit_session as es
from smart_report_builder.edit_session import EditSession
from smart_report_builder.models import Asset, Binding, LayoutDefinition, ReportSlide
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import save_project


def _paths(directory: Path) -> tuple[Path, Path, Path]:
    return (
        directory / "layout.project.json",
        directory / "layout.layout.json",
        directory / "layout.pptx",
    )


def _moderate_project(directory: Path, *, slides: int = 24, assets: int = 40) -> Path:
    project_path, _, _ = _paths(directory)
    project = create_report(image_count=4)
    layout_id = "layout-measure"
    project.layouts = [LayoutDefinition(layout_id, "Layout", project.content_master)]
    base_slide = project.slide
    project.report_slides = [
        ReportSlide(f"slide-{index + 1}", f"slide-{index + 1}", layout_id, deepcopy(base_slide))
        for index in range(slides)
    ]
    project.slide = project.report_slides[0].slide
    project.active_slide_id = project.report_slides[0].id
    for index in range(assets):
        image = directory / f"asset-{index}.png"
        Image.new("RGB", (8, 8), (index % 200, 40, 60)).save(image)
        project.assets.append(
            Asset(
                id=f"asset-{index + 1}",
                path=str(image.resolve()),
                width_px=8,
                height_px=8,
                display_name=image.stem,
            )
        )
        if index < slides * 4:
            slide = project.report_slides[index // 4].slide
            frame_id = f"frame-{(index % 4) + 1}"
            slide.bindings.append(Binding(frame_id, f"asset-{index + 1}"))
    save_project(project, project_path)
    return project_path


@pytest.mark.parametrize("edit_count", [8])
def test_title_edits_json_roundtrip_cost(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, edit_count: int, capsys: pytest.CaptureFixture[str]
) -> None:
    project_path, layout_path, pptx_path = _paths(tmp_path)
    _moderate_project(tmp_path)
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))

    real_dumps = json.dumps
    real_loads = json.loads
    counts = {"dumps": 0, "loads": 0}
    deepcopies = {"n": 0}
    real_deepcopy = deepcopy

    def counting_dumps(*args, **kwargs):
        counts["dumps"] += 1
        return real_dumps(*args, **kwargs)

    def counting_loads(*args, **kwargs):
        counts["loads"] += 1
        return real_loads(*args, **kwargs)

    def counting_deepcopy(obj, *args, **kwargs):
        deepcopies["n"] += 1
        return real_deepcopy(obj, *args, **kwargs)

    monkeypatch.setattr(es.json, "dumps", counting_dumps)
    monkeypatch.setattr(es.json, "loads", counting_loads)
    monkeypatch.setattr("copy.deepcopy", counting_deepcopy)

    started = time.perf_counter()
    for step in range(edit_count):
        reply = session.run(
            ["edit-slide", str(project_path), "--title", f"title-{step}", "--layout", str(layout_path), "--pptx", str(pptx_path)]
        )
        assert reply["code"] == 0, reply["stderr"]
    elapsed_ms = (time.perf_counter() - started) * 1000

    payload_kb = len(session._token()) / 1024
    sample = session.reply(0, "", "")
    reply_kb = len(json.dumps(sample, ensure_ascii=False).encode("utf-8")) / 1024
    activate = session.run(
        ["activate-slide", str(project_path), "slide-2", "--layout", str(layout_path), "--pptx", str(pptx_path)]
    )
    assert activate["code"] == 0, activate["stderr"]
    assert activate.get("project") is None
    assert activate.get("layout") is not None
    slim_kb = len(json.dumps(activate, ensure_ascii=False).encode("utf-8")) / 1024
    print(
        f"MEASURE edit_session edits={edit_count} slides=24 assets=40 "
        f"payload_kb={payload_kb:.1f} reply_kb={reply_kb:.1f} activate_slim_kb={slim_kb:.1f} "
        f"dumps={counts['dumps']} loads={counts['loads']} "
        f"deepcopy={deepcopies['n']} total_ms={elapsed_ms:.1f} "
        f"per_edit_ms={elapsed_ms / edit_count:.2f}"
    )
    assert counts["dumps"] >= edit_count
    assert deepcopies["n"] == 0
    assert slim_kb < reply_kb


def test_save_counts_pptx_writes(tmp_path: Path) -> None:
    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))
    export = tmp_path / "export.pptx"

    with patch("smart_report_builder.edit_session.write_pptx_slides") as work_pptx, patch(
        "smart_report_builder.cli.export_pptx.write_pptx_slides"
    ) as export_pptx:
        assert session.save(str(export))["code"] == 0
        assert work_pptx.call_count == 1
        assert export_pptx.call_count == 1
        work_layouts = work_pptx.call_args[0][0]
        export_layouts = export_pptx.call_args[0][0]
        assert work_layouts is export_layouts

    with patch("smart_report_builder.edit_session.write_pptx_slides") as only:
        session2 = EditSession()
        session2.open(str(project_path), str(layout_path), str(pptx_path))
        assert session2.save()["code"] == 0
        assert only.call_count == 1


def test_same_path_export_skips_work_pptx(tmp_path: Path) -> None:
    """export 先が作業用 pptx と同じなら write_pptx_slides は export 経路のみ。"""
    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))

    with patch("smart_report_builder.edit_session.write_pptx_slides") as work_pptx, patch(
        "smart_report_builder.cli.export_pptx.write_pptx_slides"
    ) as export_pptx:
        assert session.save(str(pptx_path))["code"] == 0
        assert work_pptx.call_count == 0
        assert export_pptx.call_count == 1


def test_open_save_export_timing_and_layout_reuse(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """open / check-export / save(export) の配置回数と時間を計測する。"""
    project_path, layout_path, pptx_path = _paths(tmp_path)
    _moderate_project(tmp_path, slides=24, assets=40)
    export = tmp_path / "export.pptx"

    layout_calls = {"n": 0}
    real_layout = es.layout_slide

    def counting_layout(project):
        layout_calls["n"] += 1
        return real_layout(project)

    with patch("smart_report_builder.edit_session.layout_slide", side_effect=counting_layout), patch(
        "smart_report_builder.edit_session.write_pptx_slides"
    ), patch("smart_report_builder.cli.export_pptx.write_pptx_slides"):
        session = EditSession()
        t0 = time.perf_counter()
        session.open(str(project_path), str(layout_path), str(pptx_path))
        open_ms = (time.perf_counter() - t0) * 1000
        open_layouts = layout_calls["n"]

        t1 = time.perf_counter()
        check = session.check_export()
        check_ms = (time.perf_counter() - t1) * 1000
        assert check["code"] == 0, check["stderr"]
        check_layouts = layout_calls["n"] - open_layouts

        t2 = time.perf_counter()
        saved = session.save(str(export))
        save_ms = (time.perf_counter() - t2) * 1000
        assert saved["code"] == 0, saved["stderr"]
        save_layouts = layout_calls["n"] - open_layouts - check_layouts

    print(
        f"MEASURE open_save_export slides=24 "
        f"open_ms={open_ms:.1f} check_ms={check_ms:.1f} save_export_ms={save_ms:.1f} "
        f"layout_open={open_layouts} layout_check={check_layouts} layout_save={save_layouts}"
    )
    # check で埋めたキャッシュにより、直後の save は追加の layout_slide がほぼ不要。
    assert open_layouts >= 1
    assert check_layouts >= 1
    assert save_layouts == 0
    _ = capsys


def test_layout_cache_recomputes_after_shared_layout_edit(tmp_path: Path) -> None:
    """共有の型を変えた編集の後は、他スライドの配置キャッシュを使わない。"""
    project_path, layout_path, pptx_path = _paths(tmp_path)
    _moderate_project(tmp_path, slides=3, assets=12)
    layout_calls = {"n": 0}
    real_layout = es.layout_slide

    def counting_layout(project):
        layout_calls["n"] += 1
        return real_layout(project)

    with patch("smart_report_builder.edit_session.layout_slide", side_effect=counting_layout):
        session = EditSession()
        session.open(str(project_path), str(layout_path), str(pptx_path))
        assert session.check_export()["code"] == 0

        title = session.run(["edit-slide", str(project_path), "--slide", "slide-1", "--title", "個別"])
        assert title["code"] == 0, title["stderr"]
        layout_calls["n"] = 0
        assert session.check_export()["code"] == 0
        assert layout_calls["n"] == 0

        shared = session.run(
            ["edit-slide", str(project_path), "--slide", "slide-1", "--caption-place", "above"]
        )
        assert shared["code"] == 0, shared["stderr"]
        layout_calls["n"] = 0
        assert session.check_export()["code"] == 0
        assert layout_calls["n"] == 2


def test_check_export_omits_documents(tmp_path: Path) -> None:
    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))
    reply = session.run(["check-export"])
    assert reply["code"] == 0, reply["stderr"]
    assert reply.get("project") is None
    assert reply.get("layout") is None
    issues = json.loads(reply["stdout"])
    assert isinstance(issues, list)