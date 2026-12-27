import json
import shutil
from copy import deepcopy
from pathlib import Path

from PIL import Image

from smart_report_builder.edit_session import EditSession
from smart_report_builder.models import Asset, Binding
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import load_project, save_project


def _setup(tmp_path: Path):
    directory = tmp_path / "case"
    directory.mkdir()
    project = create_report()
    images = []
    for index, folder in enumerate(("a", "b")):
        path = directory / folder / "same.png"
        path.parent.mkdir()
        Image.new("RGB", (32, 24), (20 * index, 40, 60)).save(path)
        project.assets.append(
            Asset(
                id=f"asset-{index + 1}",
                path=str(path),
                width_px=32,
                height_px=24,
                display_name="same",
            )
        )
        images.append(
            {
                "id": f"image-{index + 1}",
                "name": "same.png",
                "filePath": str(path),
                "assetId": f"asset-{index + 1}",
            }
        )
    project.slide.bindings = [
        Binding(element_id="frame-1", asset_id="asset-1"),
        Binding(element_id="frame-2", asset_id="asset-2"),
    ]
    project_path = directory / "project.json"
    save_project(project, project_path)
    session = EditSession()
    session.open(str(project_path), str(directory / "layout.json"), str(directory / "report.pptx"))
    library = {
        "version": 1,
        "sources": [
            {
                "id": "src-1",
                "kind": "folder",
                "label": "images",
                "origin": str(directory),
                "groups": [
                    {"id": "z", "label": "Z", "images": images},
                    {"id": "empty", "label": "Empty", "images": []},
                ],
            }
        ],
    }
    return session, project_path, library


def _update(session, path, library, **kwargs):
    return session.update_library({"project": str(path), "library": library, **kwargs})


def test_library_save_reload_and_move_project(tmp_path):
    session, path, library = _setup(tmp_path)
    original = path.read_bytes()
    changed = deepcopy(library)
    groups = changed["sources"][0]["groups"]
    groups[1]["images"] = [dict(groups[0]["images"].pop(), included=False)]
    groups.reverse()

    result = _update(session, path, changed, before=library)
    assert result["code"] == 0
    assert result["dirty"] is True
    assert path.read_bytes() == original
    assert session.save()["code"] == 0

    stored = json.loads(path.read_text(encoding="utf-8"))
    assert stored["imageLibrary"]["sources"][0]["groups"][0]["images"][0]["filePath"] == "b/same.png"

    moved = tmp_path / "moved"
    shutil.copytree(path.parent, moved)
    restored = load_project(moved / "project.json").image_library
    groups = restored["sources"][0]["groups"]
    assert [group["id"] for group in groups] == ["empty", "z"]
    assert groups[0]["images"][0]["included"] is False
    assert groups[0]["images"][0]["filePath"] == str(moved / "b" / "same.png")
    assert groups[1]["images"][0]["filePath"] == str(moved / "a" / "same.png")


def test_library_undo_is_ordered_with_slide_edits_and_preserves_legacy(tmp_path):
    session, path, library = _setup(tmp_path)
    assert "imageLibrary" not in session.open_reply(str(path), None, None)["project"]

    added = session.run(["add-slide", str(path)])
    assert added["code"] == 0

    changed = deepcopy(library)
    changed["sources"][0]["groups"][0]["images"][0]["included"] = False
    assert _update(session, path, changed, before=library)["code"] == 0

    added = session.run(["add-slide", str(path)])
    assert added["code"] == 0
    undone = session.run(["undo", str(path)])
    assert undone["code"] == 0
    assert not undone.get("imageLibraryChanged")
    assert session.project.image_library == changed

    undone = session.run(["undo", str(path)])
    assert undone["imageLibraryChanged"] is True
    assert undone["imageLibrary"] == library
    assert session.project.image_library is None

    redone = session.run(["redo", str(path)])
    assert redone["imageLibrary"] == changed
    undone = session.run(["undo", str(path)])
    assert undone["imageLibrary"] == library

    undone = session.run(["undo", str(path)])
    assert undone["code"] == 0
    assert not undone.get("imageLibraryChanged")


def test_bulk_removal_and_bindings_undo_together(tmp_path):
    session, path, library = _setup(tmp_path)
    assert _update(session, path, library, before=library)["code"] == 0
    removed = deepcopy(library)
    removed["sources"][0]["groups"][0]["images"] = [
        removed["sources"][0]["groups"][0]["images"][1]
    ]
    slide_id = session.project.slide.id

    failed = _update(
        session,
        path,
        removed,
        unbind=[[slide_id, "frame-1", "asset-2"]],
    )
    assert failed["code"] == 1
    assert session.project.image_library == library
    assert [b.asset_id for b in session.project.slide.bindings] == ["asset-1", "asset-2"]

    result = _update(
        session,
        path,
        removed,
        unbind=[[slide_id, "frame-1", "asset-1"]],
    )
    assert result["code"] == 0
    assert [b.asset_id for b in session.project.slide.bindings] == [None, "asset-2"]

    assert session.run(["undo", str(path)])["code"] == 0
    assert session.project.image_library == library
    assert [b.asset_id for b in session.project.slide.bindings] == ["asset-1", "asset-2"]
    assert (path.parent / "a" / "same.png").is_file()


def test_invalid_library_and_failed_save_keep_previous_data(tmp_path, monkeypatch):
    session, path, library = _setup(tmp_path)
    original = path.read_bytes()
    assert _update(session, path, {"version": 1, "sources": "bad"})["code"] == 1
    assert session.project.image_library is None

    assert _update(session, path, library, before=library)["code"] == 0

    def fail(*args, **kwargs):
        raise OSError("save failed")

    monkeypatch.setattr("smart_report_builder.edit_session._commit_files", fail)
    assert session.save()["code"] == 1
    assert path.read_bytes() == original
    assert session.project.image_library == library
    assert session.dirty()
