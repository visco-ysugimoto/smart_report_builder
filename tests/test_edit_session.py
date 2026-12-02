import json
from copy import deepcopy
from pathlib import Path

from PIL import Image

from smart_report_builder.edit_session import EditSession
from smart_report_builder.models import Asset, Binding, LayoutDefinition, ReportSlide
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import load_project, save_project


def _paths(directory: Path) -> tuple[Path, Path, Path]:
    return (
        directory / "layout.project.json",
        directory / "layout.layout.json",
        directory / "layout.pptx",
    )


def test_edits_stay_in_memory_until_save(tmp_path: Path) -> None:
    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    before = project_path.read_bytes()
    session = EditSession()
    session.open(project_path, layout_path, pptx_path)

    added = session.run(
        [
            "add-slide",
            str(project_path),
            "--layout",
            str(layout_path),
            "--pptx",
            str(pptx_path),
        ]
    )
    assert added["code"] == 0
    assert added["dirty"] is True
    assert "slides" in added["project"]
    assert project_path.read_bytes() == before
    assert not layout_path.exists()
    assert not pptx_path.exists()

    kept = session.run(
        [
            "add-slide",
            str(project_path),
            "--layout",
            str(layout_path),
            "--pptx",
            str(pptx_path),
        ]
    )
    assert kept["code"] == 0
    assert len(kept["project"]["slides"]) == 3
    assert project_path.read_bytes() == before

    undone = session.run(["undo", str(project_path), "--layout", str(layout_path), "--pptx", str(pptx_path)])
    assert undone["code"] == 0
    assert len(undone["project"]["slides"]) == 2
    assert project_path.read_bytes() == before

    failed = session.run(
        [
            "set-frame-kind",
            str(project_path),
            "missing-frame",
            "--kind",
            "zoom",
            "--layout",
            str(layout_path),
            "--pptx",
            str(pptx_path),
        ]
    )
    assert failed["code"] == 1
    assert len(failed["project"]["slides"]) == 2
    assert project_path.read_bytes() == before

    saved = session.save()
    assert saved["code"] == 0
    assert saved["dirty"] is False
    assert project_path.read_bytes() != before
    assert layout_path.is_file()
    assert pptx_path.is_file()
    assert len(load_project(project_path).report_slides) == 2


def test_frame_drop_keeps_unsaved_layout_and_shows_the_image(tmp_path: Path) -> None:
    """トレイからの割当は、保存前のメモリ上のプロジェクトに対して行う。

    ディスクを読み直すと、直前に選んだ枠の並びと登録した素材が消え、
    レイアウトに画像が出ない。
    """
    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    before = project_path.read_bytes()
    image = tmp_path / "shot.png"
    Image.new("RGB", (32, 24), (20, 40, 60)).save(image)
    records = tmp_path / "records.json"
    records.write_text(
        json.dumps(
            [
                {
                    "path": str(image),
                    "source": "folder",
                    "listIndex": 1,
                    "fileName": image.name,
                }
            ]
        ),
        encoding="utf-8",
    )
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))
    common = ["--layout", str(layout_path), "--pptx", str(pptx_path)]

    laid_out = session.run(["pick-layout", str(project_path), "--preset", "horizontal-4", *common])
    assert laid_out["code"] == 0

    registered = session.run(
        ["register-source", str(project_path), "--records", str(records), *common]
    )
    assert registered["code"] == 0
    assert len(registered["project"]["assets"]) == 1
    asset_id = registered["project"]["assets"][0]["id"]

    bound = session.run(
        ["edit-slide", str(project_path), "--slide", "slide-1", "--bind", "frame-1", asset_id, *common]
    )
    assert bound["code"] == 0, bound["stderr"]
    frames = [item for item in bound["layout"]["elements"] if item["kind"] == "image_frame"]
    assert len(frames) == 4
    placed = next(item for item in frames if item["elementId"] == "frame-1")
    assert placed["assetPath"]
    assert placed["contentRect"] is not None
    assert project_path.read_bytes() == before

def test_batch_unbind_validates_all_twenty_frames_and_uses_one_undo(tmp_path):
    path, layout, pptx = _paths(tmp_path)
    image = tmp_path / "sample.png"
    Image.new("RGB", (32, 24)).save(image)
    project = create_report(image_count=4)
    project.assets = [Asset("photo", str(image), 32, 24, "sample")]
    project.layouts = [LayoutDefinition("layout", "Layout", project.content_master)]
    command = ["edit-slide", str(path)]
    for index in range(5):
        slide = deepcopy(project.slide)
        slide.id = f"slide-{index + 1}"
        slide.bindings = [Binding(f"frame-{n}", "photo", text="heading") for n in range(1, 5)]
        project.report_slides.append(ReportSlide(slide.id, slide.id, "layout", slide))
        for binding in slide.bindings:
            command.extend(["--unbind-target", slide.id, binding.element_id, "photo"])
    project.slide = project.report_slides[0].slide
    project.active_slide_id = project.slide.id
    save_project(project, path)
    session = EditSession()
    session.open(path, layout, pptx)
    original = session.reply(0, "", "")["project"]
    failed = session.run([*command, "--unbind-target", "slide-5", "frame-4", "changed"])
    assert failed["code"] == 1
    assert failed["project"] == original
    assert not session.undo
    result = session.run(command)
    assert result["code"] == 0
    for item in result["project"]["slides"]:
        for binding in item["slide"]["bindings"]:
            assert not binding.get("assetId")
            assert binding["text"] == "heading"
    assert session.run(["undo", str(path)])["project"] == original
    assert session.run(["redo", str(path)])["project"] == result["project"]


def test_expand_stays_in_memory_until_save(tmp_path: Path) -> None:
    import json

    from PIL import Image

    from smart_report_builder.cli import expand

    project_path, layout_path, pptx_path = _paths(tmp_path)
    save_project(create_report(), project_path)
    before = project_path.read_bytes()
    image = tmp_path / "shot.png"
    Image.new("RGB", (32, 24), (20, 40, 60)).save(image)
    records = tmp_path / "records.json"
    records.write_text(
        json.dumps(
            [
                {
                    "path": str(image),
                    "source": "folder",
                    "listIndex": 1,
                    "fileName": image.name,
                }
            ]
        ),
        encoding="utf-8",
    )
    session = EditSession()
    session.open(str(project_path), str(layout_path), str(pptx_path))
    common = ["--layout", str(layout_path), "--pptx", str(pptx_path)]

    registered = session.run(
        ["register-source", str(project_path), "--records", str(records), *common]
    )
    assert registered["code"] == 0

    expanded = session.run(["expand-slides", str(project_path), *common])
    assert expanded["code"] == 0
    assert expanded["dirty"] is True
    assert project_path.read_bytes() == before

    cli_path = tmp_path / "cli.project.json"
    cli_layout = tmp_path / "cli.layout.json"
    cli_pptx = tmp_path / "cli.pptx"
    save_project(create_report(), cli_path)
    cli_before = cli_path.read_bytes()
    from smart_report_builder.roi_edit import main as roi_main

    assert roi_main(["register-source", str(cli_path), "--records", str(records)]) == 0
    assert expand.run([str(cli_path), "--layout", str(cli_layout), "--pptx", str(cli_pptx)]) == 0
    assert cli_path.read_bytes() != cli_before


def test_cli_and_session_apply_the_same_edit_with_independent_storage(tmp_path):
    from smart_report_builder.cli import update_slide

    path, layout, pptx = _paths(tmp_path)
    save_project(create_report(), path)
    before = path.read_bytes()
    session = EditSession()
    session.open(path, layout, pptx)
    args = [str(path), "--title", "updated", "--caption", "notes"]
    assert session.run(["edit-slide", *args])["code"] == 0
    assert path.read_bytes() == before
    assert not pptx.exists()
    cli_path = tmp_path / "cli.json"
    cli_path.write_bytes(before)
    assert update_slide.run([str(cli_path), *args[1:]]) == 0
    assert session.save()["code"] == 0
    assert json.loads(cli_path.read_bytes()) == json.loads(path.read_bytes())


def test_failed_export_preserves_saved_project_and_can_be_retried(tmp_path):
    path, layout, work = _paths(tmp_path)
    save_project(create_report(), path)
    before = path.read_bytes()
    session = EditSession()
    session.open(path, layout, work)
    assert session.run(["edit-slide", str(path), "--title", "pending"])["code"] == 0
    destination = tmp_path / "export.pptx"
    failed = session.save(str(destination), str(tmp_path / "missing-base.pptx"))
    assert failed["code"] == 1 and failed["dirty"]
    assert path.read_bytes() == before
    assert not destination.exists()
    assert not work.exists() and not layout.exists()
    saved = session.save(str(destination))
    assert saved["code"] == 0 and not saved["dirty"]
    assert load_project(path).slide.title == "pending"
    assert destination.is_file() and work.is_file()

def test_save_rolls_back_after_late_replace_failure(tmp_path, monkeypatch):
    path, layout, work = _paths(tmp_path)
    save_project(create_report(), path)
    session = EditSession()
    session.open(path, layout, work)
    assert session.save()["code"] == 0
    originals = {file: file.read_bytes() for file in tmp_path.iterdir() if file.is_file()}
    assert session.run(["edit-slide", str(path), "--title", "next"])["code"] == 0
    replace = Path.replace

    def locked(source, target):
        if target == path:
            raise PermissionError("locked")
        return replace(source, target)

    with monkeypatch.context() as patch:
        patch.setattr(Path, "replace", locked)
        assert session.save()["code"] == 1
    assert {file: file.read_bytes() for file in tmp_path.iterdir() if file.is_file()} == originals
    assert session.save()["code"] == 0
    assert load_project(path).slide.title == "next"
