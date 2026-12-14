"""再展開で手修正が消えたり、画像とずれたりしないことを確かめる。"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

from smart_report_builder.cli import (
    add_source,
    expand,
    pick_layout,
    pick_roles,
    pick_templates,
    update_slide,
)
from smart_report_builder.models import project_from_dict, project_to_dict
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import load_project, save_project


def _png(path: Path) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.new("RGB", (16, 16), (40, 80, 120)).save(path, format="PNG")
    return path


def _records(path: Path, images: list[Path]) -> Path:
    payload = [
        {"path": str(image), "source": "folder", "listIndex": index, "fileName": image.name}
        for index, image in enumerate(images, start=1)
    ]
    path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    return path


def _caption(slide) -> object:
    return next(item for item in slide.bindings if item.element_id == "text-caption")


def _deck(tmp_path: Path, count: int = 6) -> tuple[Path, list[Path]]:
    """2 枚横並び、タイトルと見解はファイル名のテンプレートで展開した報告。"""
    project_path = tmp_path / "project.json"
    save_project(create_report(), project_path)
    assert pick_layout.run([str(project_path), "--preset", "horizontal-2"]) == 0
    images = [_png(tmp_path / f"img_{i}.png") for i in range(1, count + 1)]
    records = _records(tmp_path / "records.json", images)
    assert add_source.run([str(project_path), "--records", str(records)]) == 0
    assert pick_templates.run(
        [str(project_path), "--title", "{file}", "--caption", "見解 {file}"]
    ) == 0
    assert expand.run([str(project_path)]) == 0
    return project_path, images


def _insert_two_images(tmp_path: Path, project_path: Path, images: list[Path]) -> None:
    extra = [_png(tmp_path / "new_a.png"), _png(tmp_path / "new_b.png")]
    order = images[:2] + extra + images[2:]
    records = _records(tmp_path / "records2.json", order)
    assert add_source.run(
        [str(project_path), "--records", str(records), "--replace", "--keep-bindings"]
    ) == 0


def test_locked_title_and_finding_follow_their_image(tmp_path: Path):
    project_path, images = _deck(tmp_path)
    project = load_project(project_path)
    assert [item.slide.title for item in project.report_slides] == [
        "img_1.png", "img_3.png", "img_5.png",
    ]
    assert update_slide.run(
        [str(project_path), "--slide", "slide-2", "--title", "手書き3", "--caption", "手書きの見解"]
    ) == 0
    slide = load_project(project_path).report_slides[1].slide
    assert slide.title_locked
    assert _caption(slide).text_locked

    # 2 枚を間に入れると、img_3 のページは 2 ページ目から 3 ページ目へずれる。
    _insert_two_images(tmp_path, project_path, images)
    assert expand.run([str(project_path)]) == 0
    project = load_project(project_path)
    titles = [item.slide.title for item in project.report_slides]
    assert titles == ["img_1.png", "new_a.png", "手書き3", "img_5.png"]
    moved = project.report_slides[2].slide
    assert moved.title_locked
    assert _caption(moved).text == "手書きの見解"
    assert _caption(moved).text_locked
    # 固定していないページは新しい画像のテンプレートで書き直す。
    assert _caption(project.report_slides[1].slide).text == "見解 new_a.png"
    assert not project.report_slides[1].slide.title_locked


def test_unchanged_text_does_not_lock(tmp_path: Path):
    project_path, _ = _deck(tmp_path, count=4)
    slide = load_project(project_path).report_slides[1].slide
    assert update_slide.run(
        [str(project_path), "--slide", "slide-2", "--title", slide.title, "--caption", _caption(slide).text]
    ) == 0
    slide = load_project(project_path).report_slides[1].slide
    assert not slide.title_locked
    assert not _caption(slide).text_locked


def test_overwrite_labels_resets_locked_text(tmp_path: Path):
    project_path, _ = _deck(tmp_path, count=4)
    assert update_slide.run([str(project_path), "--slide", "slide-2", "--title", "手書き"]) == 0
    assert expand.run([str(project_path), "--overwrite-labels"]) == 0
    slide = load_project(project_path).report_slides[1].slide
    assert slide.title == "img_3.png"
    assert not slide.title_locked


def test_unlock_rerenders_from_template(tmp_path: Path):
    project_path, _ = _deck(tmp_path, count=4)
    assert update_slide.run([str(project_path), "--slide", "slide-2", "--title", "手書き"]) == 0
    assert update_slide.run([str(project_path), "--slide", "slide-2", "--unlock", "title"]) == 0
    slide = load_project(project_path).report_slides[1].slide
    assert slide.title == "img_3.png"
    assert not slide.title_locked


def test_preview_lists_lost_and_moved_edits_without_changing_project(tmp_path: Path):
    project_path, images = _deck(tmp_path)
    assert update_slide.run([str(project_path), "--slide", "slide-2", "--title", "手書き3"]) == 0
    assert update_slide.run([str(project_path), "--slide", "slide-3", "--title", "手書き5"]) == 0
    _insert_two_images(tmp_path, project_path, images)
    project = load_project(project_path)
    before = project_to_dict(project)

    def preview(*extra: str) -> dict:
        args = expand.parse_args([str(project_path), "--preview", *extra])
        return expand.preview_expand(project, args)

    kept = preview()
    assert {"from": 2, "to": 3} in kept["moved"]
    assert {"from": 3, "to": 4} in kept["moved"]
    assert kept["lost"] == []
    assert kept["retitled"] >= 1

    # 範囲を 3 ページに絞ると、img_5 のページが無くなり手修正が失われる。
    narrowed = preview("--range-to", "3")
    assert {"page": 3, "kind": "title", "text": "手書き5"} in narrowed["lost"]

    reset = preview("--overwrite-labels")
    kinds = {(item["page"], item["kind"]) for item in reset["lost"]}
    assert {(2, "title"), (3, "title")} <= kinds
    assert project_to_dict(project) == before


def test_preserve_mode_applies_templates_and_zoom_links(tmp_path: Path):
    project_path = tmp_path / "project.json"
    save_project(create_report(), project_path)
    assert pick_layout.run([str(project_path), "--preset", "horizontal-2"]) == 0
    assert pick_roles.run([str(project_path), "--frame", "frame-2", "--role", "zoom"]) == 0
    project = load_project(project_path)
    project.design_master.orientation = "landscape"
    save_project(project, project_path)
    images = [_png(tmp_path / f"img_{i}.png") for i in range(1, 3)]
    assert add_source.run([str(project_path), "--records", str(_records(tmp_path / "r1.json", images))]) == 0
    assert pick_templates.run([str(project_path), "--title", "{file}", "--caption", ""]) == 0
    project = load_project(project_path)
    assert update_slide.run([str(project_path), "--bind", "frame-1", project.assets[0].id]) == 0
    assert update_slide.run([str(project_path), "--zoom-from", "frame-2", "frame-1"]) == 0
    assert expand.run([str(project_path)]) == 0
    assert len(load_project(project_path).report_slides) == 2

    more = images + [_png(tmp_path / "img_3.png"), _png(tmp_path / "img_4.png")]
    assert add_source.run(
        [str(project_path), "--records", str(_records(tmp_path / "r2.json", more)), "--replace", "--keep-bindings"]
    ) == 0
    assert expand.run([str(project_path), "--preserve-existing"]) == 0
    project = load_project(project_path)
    assert [item.slide.title for item in project.report_slides][2:] == ["img_3.png", "img_4.png"]
    for report in project.report_slides[2:]:
        assert [roi.zoom_element_id for roi in report.slide.rois] == ["frame-2"]
        assert report.slide.rois[0].source_element_id == "frame-1"


def test_scope_layout_writes_heading_and_zoom_to_every_slide(tmp_path: Path):
    project_path = tmp_path / "project.json"
    save_project(create_report(), project_path)
    assert pick_layout.run([str(project_path), "--preset", "horizontal-2"]) == 0
    assert pick_roles.run([str(project_path), "--frame", "frame-2", "--role", "zoom"]) == 0
    images = [_png(tmp_path / f"img_{i}.png") for i in range(1, 4)]
    assert add_source.run([str(project_path), "--records", str(_records(tmp_path / "r.json", images))]) == 0
    project = load_project(project_path)
    assert update_slide.run([str(project_path), "--bind", "frame-1", project.assets[0].id]) == 0
    assert update_slide.run([str(project_path), "--zoom-from", "frame-2", "frame-1"]) == 0
    assert expand.run([str(project_path)]) == 0
    assert update_slide.run(
        [str(project_path), "--slide", "slide-3", "--heading", "frame-1", "個別"]
    ) == 0
    assert update_slide.run(
        [str(project_path), "--slide", "slide-3", "--zoom-rect", "frame-2", "0.1", "0.2", "0.3", "0.3"]
    ) == 0
    third = load_project(project_path).report_slides[2].slide
    assert next(item for item in third.bindings if item.element_id == "frame-1").heading_locked
    assert third.rois[0].custom

    assert update_slide.run(
        [str(project_path), "--slide", "slide-2", "--scope", "layout", "--heading", "frame-1", "共通"]
    ) == 0
    assert update_slide.run(
        [
            str(project_path), "--slide", "slide-2", "--scope", "layout",
            "--zoom-rect", "frame-2", "0.4", "0.4", "0.2", "0.2",
        ]
    ) == 0
    project = load_project(project_path)
    for report in project.report_slides:
        heading = next(item for item in report.slide.bindings if item.element_id == "frame-1")
        assert heading.text == "共通"
        assert not heading.heading_locked
        roi = next(item for item in report.slide.rois if item.zoom_element_id == "frame-2")
        assert (roi.x, roi.y, roi.width, roi.height) == (0.4, 0.4, 0.2, 0.2)
        assert not roi.custom


def test_scope_layout_title_becomes_template(tmp_path: Path):
    project_path, _ = _deck(tmp_path, count=6)
    assert update_slide.run([str(project_path), "--slide", "slide-3", "--title", "手書き"]) == 0
    assert update_slide.run(
        [str(project_path), "--slide", "slide-1", "--scope", "layout", "--title", "検査 {file}"]
    ) == 0
    project = load_project(project_path)
    assert [item.slide.title for item in project.report_slides] == [
        "検査 img_1.png", "検査 img_3.png", "手書き",
    ]
    assert project.content_master.assignment_rule.title_template == "検査 {file}"


def test_old_json_without_lock_fields_loads(tmp_path: Path):
    project_path, _ = _deck(tmp_path, count=4)
    data = project_to_dict(load_project(project_path))
    for report in data["slides"]:
        report["slide"].pop("titleLocked", None)
        for binding in report["slide"]["bindings"]:
            binding.pop("textLocked", None)
    restored = project_from_dict(data)
    assert not any(item.slide.title_locked for item in restored.report_slides)
