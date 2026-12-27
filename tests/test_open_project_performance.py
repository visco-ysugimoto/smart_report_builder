import json
import os
import subprocess

import pytest
from PIL import Image

from smart_report_builder import edit_session, project_store
from smart_report_builder.edit_session import EditSession
from smart_report_builder.models import Asset
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import load_project, reuse_opening_paths, save_project


def _project(tmp_path):
    directory = tmp_path / "case"
    images = tmp_path / "images"
    directory.mkdir()
    images.mkdir()
    paths = []
    for index in range(4):
        path = images / f"画像{index}.png"
        Image.new("RGB", (20 + index, 12), (index * 20, 30, 40)).save(path)
        paths.append(path)
    project = create_report()
    project.assets = [
        Asset(f"a{index}", str(path), 20 + index, 12, path.name)
        for index, path in enumerate(paths)
    ]
    project.assets.append(Asset("missing", str(images / "missing.png"), 20, 12, "missing"))
    path = directory / "project.json"
    save_project(project, path)
    return path, images, paths


def test_open_reply_matches_individual_resolution_and_serializes_once(tmp_path, monkeypatch):
    path, images, paths = _project(tmp_path)
    data = json.loads(path.read_text(encoding="utf-8"))
    data["assets"][1]["path"] = "../images/画像1.png".replace("images", "images/../images")
    data["assets"][2]["path"] = str(paths[2])
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    before = path.read_bytes()
    original_images = [p.read_bytes() for p in paths]

    expected = EditSession()
    expected.open(str(path), None, None)
    expected_reply = expected.reply(0, "opened\n", "")

    session = EditSession()
    calls = []
    original = session._project_payload

    def counted():
        calls.append(1)
        return original()

    monkeypatch.setattr(session, "_project_payload", counted)
    reply = edit_session._dispatch(session, {"op": "open", "project": str(path)})
    assert reply == expected_reply
    assert len(calls) == 1
    assert reply["dirty"] is False
    assert [a.path for a in session.project.assets] == [a.path for a in load_project(path).assets]
    assert session.saved_token == expected.saved_token
    assert path.read_bytes() == before
    assert [p.read_bytes() for p in paths] == original_images

    edited = session.run(["set-templates", str(path), "--title", "変更"])
    assert edited["code"] == 0
    assert edited["dirty"] is True
    failed = session.save(export_path=str(images))
    assert failed["code"] != 0
    assert failed["dirty"] is True
    assert path.read_bytes() == before

    saved = session.save()
    assert saved["code"] == 0, saved["stderr"]
    assert saved["dirty"] is False
    reopened = edit_session._dispatch(session, {"op": "open", "project": str(path)})
    assert reopened["project"] == saved["project"]


def test_opening_paths_preserve_case_missing_files_and_links(tmp_path):
    _, images, paths = _project(tmp_path)
    directory = tmp_path / "case"
    candidates = [
        *paths,
        images / "画像1.png",
        images / "missing.png",
        images / "missing2.png",
        images,
    ]
    ascii_file = images / "Photo.png"
    ascii_file.write_bytes(paths[0].read_bytes())
    candidates.extend([ascii_file, images / "PHOTO.PNG"])

    link = images / "linked.png"
    try:
        link.symlink_to(paths[0])
        candidates.append(link)
    except OSError:
        pass

    if os.name == "nt":
        junction = tmp_path / "junction"
        result = subprocess.run(
            ["cmd", "/c", "mklink", "/J", str(junction), str(images)],
            capture_output=True,
        )
        if result.returncode == 0:
            candidates.extend([junction / p.name for p in paths])

    expected_loaded = [
        project_store._from_stored_path(os.path.relpath(p, directory), directory)
        for p in candidates
    ]
    expected_stored = [project_store._to_stored_path(str(p), directory) for p in candidates]
    with reuse_opening_paths():
        loaded = [
            project_store._from_stored_path(os.path.relpath(p, directory), directory)
            for p in candidates
        ]
        stored = [project_store._to_stored_path(str(p), directory) for p in candidates]
        stored_loaded = [project_store._to_stored_path(p, directory) for p in loaded]
    assert loaded == expected_loaded
    assert stored == expected_stored
    assert stored_loaded == [
        project_store._to_stored_path(p, directory) for p in expected_loaded
    ]

    # 開く処理が終わった後は、ファイルの変更を再び確認する。
    missing = images / "missing.png"
    missing.write_bytes(paths[0].read_bytes())
    assert project_store._from_stored_path("../images/MISSING.png", directory) == str(
        (images / "MISSING.png").resolve()
    )


def test_failed_open_clears_temporary_path_cache(tmp_path):
    session = EditSession()
    with pytest.raises(FileNotFoundError):
        session.open_reply(str(tmp_path / "missing.json"), None, None)
    assert project_store._opening_paths.get() is None
    assert session.active is False
