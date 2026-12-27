from dataclasses import replace

from PIL import Image

from smart_report_builder import edit_session
from smart_report_builder.edit_session import EditSession
from smart_report_builder.models import Asset
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import (
    _to_stored_path,
    load_project,
    save_project,
)


def _create(directory, name="one"):
    directory.mkdir(parents=True, exist_ok=True)
    first = directory / f"{name}.png"
    second = directory / "images" / f"{name}-2.png"
    second.parent.mkdir(exist_ok=True)
    Image.new("RGB", (32, 24), (10, 20, 30)).save(first)
    Image.new("RGB", (24, 32), (30, 20, 10)).save(second)
    project = create_report()
    project.assets = [
        Asset("a1", str(first), 32, 24, name),
        Asset("a2", str(second), 24, 32, name),
    ]
    path = directory / "project.json"
    save_project(project, path)
    return path, first, second


def _open(session, path):
    session.open(
        str(path),
        str(path.parent / "layout.json"),
        str(path.parent / "report.pptx"),
    )


def test_repeated_reads_reuse_paths_and_preserve_saved_data(tmp_path, monkeypatch):
    path, first, second = _create(tmp_path / "case")
    original_disk = path.read_bytes()
    original_images = [first.read_bytes(), second.read_bytes()]
    calls = []

    def counted(asset_path, directory):
        calls.append((asset_path, directory))
        return _to_stored_path(asset_path, directory)

    monkeypatch.setattr(edit_session, "_to_stored_path", counted)
    session = EditSession()
    _open(session, path)
    initial_calls = len(calls)
    assert initial_calls == 2

    for _ in range(3):
        reply = session.run(["slide-thumbnails"])
        assert reply["code"] == 0
        assert reply["dirty"] is False
    assert len(calls) == initial_calls

    edited = session.run(["set-templates", str(path), "--title", "新しいタイトル"])
    assert edited["code"] == 0, edited["stderr"]
    assert edited["dirty"] is True
    assert session.run(["slide-thumbnails"])["dirty"] is True
    assert path.read_bytes() == original_disk

    undone = session.run(["undo"])
    assert undone["code"] == 0
    assert undone["dirty"] is False
    redone = session.run(["redo"])
    assert redone["code"] == 0
    assert redone["dirty"] is True

    saved = session.save()
    assert saved["code"] == 0, saved["stderr"]
    assert saved["dirty"] is False
    assert len(calls) > initial_calls
    reloaded = load_project(path)
    assert [a.path for a in reloaded.assets] == [str(first.resolve()), str(second.resolve())]
    assert reloaded.content_master.assignment_rule.title_template == "新しいタイトル"
    assert [first.read_bytes(), second.read_bytes()] == original_images


def test_changed_assets_failed_edits_and_project_switch(tmp_path):
    path, first, second = _create(tmp_path / "a")
    other, other_first, _ = _create(tmp_path / "b", "other")
    session = EditSession()
    _open(session, path)

    session.project.assets[0] = replace(session.project.assets[0], path=str(other_first))
    changed = session.reply(0, "", "")
    assert changed["dirty"] is True
    assert changed["project"]["assets"][0]["path"] == _to_stored_path(
        str(other_first), path.parent
    )
    session.project.assets[0] = replace(session.project.assets[0], path=str(first))
    assert session.dirty() is False

    before = session.reply(0, "", "")["project"]
    failed = session.run(
        ["set-frame-kind", str(path), "missing-frame", "--kind", "zoom"]
    )
    assert failed["code"] == 1
    assert failed["project"] == before
    assert failed["dirty"] is False

    _open(session, other)
    reply = session.reply(0, "", "")
    assert reply["dirty"] is False
    assert reply["project"]["assets"][0]["path"] == other_first.name
    assert session.project.assets[0].path == str(other_first.resolve())


def test_save_resolves_paths_again_and_failed_save_keeps_edits(tmp_path, monkeypatch):
    path, first, _ = _create(tmp_path / "case")
    session = EditSession()
    _open(session, path)
    edited = session.run(["set-templates", str(path), "--title", "保存前"])
    assert edited["code"] == 0, edited["stderr"]
    disk = path.read_bytes()

    invalid = session.save(export_path=str(tmp_path / "invalid.txt"))
    assert invalid["code"] != 0
    assert invalid["dirty"] is True
    assert path.read_bytes() == disk

    calls = []

    def counted(asset_path, directory):
        calls.append(asset_path)
        return _to_stored_path(asset_path, directory)

    monkeypatch.setattr(edit_session, "_to_stored_path", counted)
    saved = session.save()
    assert saved["code"] == 0, saved["stderr"]
    assert str(first.resolve()) in calls
    assert saved["dirty"] is False
