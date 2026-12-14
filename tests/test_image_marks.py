"""画像ごとの判定が保存され、スライドへ出る。"""

from __future__ import annotations

from pptx import Presentation

from smart_report_builder.cli import set_asset
from smart_report_builder.layout import layout_slide
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.project_store import load_project
from smart_report_builder.roi_edit import layouts_for_pptx
from tests.test_expand_protection import _deck


def test_asset_verdict_is_kept_and_drawn_on_the_slide(tmp_path):
    project_path, _ = _deck(tmp_path, count=2)
    project = load_project(project_path)
    asset_id = project.assets[0].id
    assert set_asset.run([str(project_path), asset_id, "--verdict", "NG"]) == 0
    project = load_project(project_path)
    asset = next(item for item in project.assets if item.id == asset_id)
    assert asset.verdict == "NG"

    placed = next(
        element
        for element in layout_slide(project).elements
        if element.kind == "image_frame" and element.asset_path == asset.path
    )
    assert placed.verdict == "NG"

    layouts = layouts_for_pptx(project, layout_slide(project))
    out = tmp_path / "out.pptx"
    write_pptx_slides(layouts, out)
    texts = [
        shape.text_frame.text
        for slide in Presentation(out).slides
        for shape in slide.shapes
        if shape.has_text_frame
    ]
    assert "NG" in texts

    assert set_asset.run([str(project_path), asset_id, "--verdict", "none"]) == 0
    cleared = next(item for item in load_project(project_path).assets if item.id == asset_id)
    assert cleared.verdict is None
