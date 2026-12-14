"""スライド一覧の操作（並べ替え・複製・区切り）と、再展開での扱いを確かめる。"""

from __future__ import annotations

import json
from pathlib import Path

from pptx import Presentation

from smart_report_builder import roi_edit
from smart_report_builder.edit_session import EditSession
from smart_report_builder.cli import expand, pick_roles, update_slide
from smart_report_builder.cli.export_pptx import stale_roi_issues
from smart_report_builder.layout import layout_slide
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.project_store import load_project, save_project
from tests.test_expand_protection import _deck, _insert_two_images


def _titles(project) -> list[str]:
    return [item.slide.title for item in project.report_slides]


def _edit(project_path: Path, change) -> None:
    project = load_project(project_path)
    change(project)
    save_project(project, project_path)


def _preview(project_path: Path) -> dict:
    args = expand.parse_args([str(project_path), "--preview"])
    return expand.preview_expand(load_project(project_path), args)


def test_reordered_pages_keep_their_order_after_reexpand(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    _edit(project_path, lambda project: roi_edit.move_slide(project, "slide-3", 0))
    assert _titles(load_project(project_path)) == ["img_5.png", "img_1.png", "img_3.png"]

    assert expand.run([str(project_path)]) == 0
    assert _titles(load_project(project_path)) == ["img_5.png", "img_1.png", "img_3.png"]


def test_new_images_follow_their_tray_neighbour_in_reordered_deck(tmp_path: Path):
    project_path, images = _deck(tmp_path)
    _edit(project_path, lambda project: roi_edit.move_slide(project, "slide-3", 0))
    _insert_two_images(tmp_path, project_path, images)

    assert expand.run([str(project_path)]) == 0
    assert _titles(load_project(project_path)) == [
        "img_5.png", "img_1.png", "new_a.png", "img_3.png",
    ]


def test_manual_and_section_pages_stay_after_their_marker(tmp_path: Path):
    project_path, images = _deck(tmp_path)

    def arrange(project) -> None:
        roi_edit.add_slide_after(project, "slide-1", "section")
        roi_edit.duplicate_slide(project, "slide-2")

    _edit(project_path, arrange)
    before = load_project(project_path)
    assert [item.kind for item in before.report_slides] == [
        "auto", "section", "auto", "manual", "auto",
    ]
    _insert_two_images(tmp_path, project_path, images)

    preview = _preview(project_path)
    assert preview["manual"] == 2
    assert preview["displaced"] == []

    assert expand.run([str(project_path)]) == 0
    project = load_project(project_path)
    assert [item.kind for item in project.report_slides] == [
        "auto", "section", "auto", "auto", "manual", "auto",
    ]
    assert _titles(project) == [
        "img_1.png", "区切り", "new_a.png", "img_3.png", "img_3.png", "img_5.png",
    ]
    # 手動ページの画像は自動ページにも割り当てられ、手動ページは画像を消費しない。
    auto_assets = [
        binding.asset_id
        for item in project.report_slides
        if item.kind == "auto"
        for binding in item.slide.bindings
        if binding.asset_id
    ]
    assert len(auto_assets) == len(set(auto_assets)) == len(project.assets)


def test_manual_page_moves_to_end_when_marker_page_is_gone(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    _edit(project_path, lambda project: roi_edit.add_slide_after(project, "slide-2", "manual"))
    # 1 ページだけに絞ると、手動ページの目印（img_3）のページが無くなる。
    args = expand.parse_args([str(project_path), "--preview", "--range-to", "1"])
    preview = expand.preview_expand(load_project(project_path), args)
    assert [item["kind"] for item in preview["displaced"]] == ["manual"]

    assert expand.run([str(project_path), "--range-to", "1"]) == 0
    project = load_project(project_path)
    assert [item.kind for item in project.report_slides] == ["auto", "manual"]


def test_section_page_exports_to_pptx(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    project = load_project(project_path)
    section = roi_edit.add_slide_after(project, "slide-1", "section")
    assert roi_edit.is_section_layout(
        next(item for item in project.layouts if item.id == project.report_slides[1].layout_id)
    )
    layouts = roi_edit.layouts_for_pptx(project, layout_slide(project))
    out = tmp_path / "out.pptx"
    write_pptx_slides(layouts, out)
    slides = list(Presentation(out).slides)
    assert len(slides) == 4
    texts = [shape.text_frame.text for shape in slides[1].shapes if shape.has_text_frame]
    assert "区切り" in texts
    assert section == project.report_slides[1].id


def test_slide_thumbnails_list_every_page_without_documents(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    _edit(project_path, lambda project: roi_edit.add_slide_after(project, "slide-1", "section"))
    session = EditSession()
    session.open(str(project_path), str(tmp_path / "layout.json"), str(tmp_path / "out.pptx"))
    reply = session.run(["slide-thumbnails"])
    assert reply["code"] == 0, reply["stderr"]
    assert reply.get("project") is None
    thumbs = json.loads(reply["stdout"])
    project = load_project(project_path)
    assert [item["slideId"] for item in thumbs] == [item.id for item in project.report_slides]
    assert [item["kind"] for item in thumbs] == ["auto", "section", "auto", "auto"]
    images = [element for element in thumbs[0]["elements"] if element["kind"] == "image_frame"]
    assert len(images) == 2
    assert all(Path(element["assetPath"]).name.startswith("img_") for element in images)
    assert [element["kind"] for element in thumbs[1]["elements"]] == ["text"]


def test_slide_operations_run_in_session(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    session = EditSession()
    session.open(str(project_path), str(tmp_path / "layout.json"), str(tmp_path / "out.pptx"))
    path = str(project_path)
    for argv in (
        ["move-slide", path, "slide-3", "0"],
        ["duplicate-slide", path, "slide-1"],
        ["add-slide", path, "--after", "slide-2", "--kind", "section"],
    ):
        reply = session.run(argv)
        assert reply["code"] == 0, reply["stderr"]
    slides = session.project.report_slides
    assert [item.kind for item in slides] == ["auto", "auto", "manual", "auto", "section"]
    assert slides[0].id == "slide-3"
    section = slides[-1].id
    reply = session.run(["remove-slide", path, section])
    assert reply["code"] == 0, reply["stderr"]
    assert [item.kind for item in session.project.report_slides] == ["auto", "auto", "manual", "auto"]
    assert not any(roi_edit.is_section_layout(item) for item in session.project.layouts)
    undo = session.run(["undo"])
    assert undo["code"] == 0, undo["stderr"]
    assert session.project.report_slides[-1].kind == "section"


def test_stale_roi_reported_when_source_image_changes(tmp_path: Path):
    project_path, _ = _deck(tmp_path)
    assert pick_roles.run([str(project_path), "--frame", "frame-2", "--role", "zoom"]) == 0
    assert update_slide.run([str(project_path), "--zoom-from", "frame-2", "frame-1"]) == 0
    assert expand.run([str(project_path)]) == 0
    assert update_slide.run(
        [str(project_path), "--slide", "slide-2", "--zoom-move", "frame-2", "0.1", "0.2"]
    ) == 0
    project = load_project(project_path)
    assert stale_roi_issues(project) == []

    slide = project.report_slides[1].slide
    binding = next(item for item in slide.bindings if item.element_id == "frame-1")
    other = next(asset.id for asset in project.assets if asset.id != binding.asset_id)
    binding.asset_id = other
    issues = stale_roi_issues(project)
    assert [item["code"] for item in issues] == ["stale_roi"]
    assert issues[0]["elementId"] == "frame-2"
