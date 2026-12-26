import pytest
from pptx import Presentation

from smart_report_builder.cli import expand, update_slide
from smart_report_builder.layout import layout_slide
from smart_report_builder.project_store import load_project, save_project
from smart_report_builder.pptx_writer import write_pptx
from test_heading_image_size import make_project


TEMPLATE = "{page}|{index}|{n}|{group}|{task}|{comment}"


@pytest.mark.parametrize("anchor", ["above", "below"])
def test_tokens_render_for_each_slide_in_preview_and_pptx(tmp_path, anchor):
    path = make_project(tmp_path, preset="horizontal-2", template=True)
    project = load_project(path)
    for i, asset in enumerate(project.assets):
        asset.group = f"G{i + 1}"
        asset.task = f"T{i + 1}"
        asset.list_comment = f"C{i + 1}"
    save_project(project, path)

    assert expand.run([str(path)]) == 0
    project = load_project(path)
    assert len(project.report_slides) == 2
    for report in project.report_slides:
        assert update_slide.run([
            str(path),
            "--slide", report.id,
            "--title", "タイトル " + TEMPLATE,
            "--caption", "見解 " + TEMPLATE,
            "--heading", "frame-1", "見出し " + TEMPLATE,
            "--heading-place", "frame-1", anchor,
        ]) == 0
        assert update_slide.run([
            str(path), "--slide", report.id,
            "--heading", "frame-2", "見出し " + TEMPLATE,
        ]) == 0

    project = load_project(path)
    saved = path.read_bytes()
    for ordinal, report in enumerate(project.report_slides):
        layout = next(item for item in project.layouts if item.id == report.layout_id)
        project.content_master = layout.content_master
        project.slide = report.slide
        project.active_slide_id = report.id
        result = layout_slide(project)
        elements = {element.element_id: element for element in result.elements}
        bindings = {binding.element_id: binding for binding in project.slide.bindings}

        def expected(frame_id):
            asset_id = bindings[frame_id].asset_id
            i = next(i for i, asset in enumerate(project.assets) if asset.id == asset_id)
            return f"{ordinal + 1}|{i + 1}|{i + 1}|G{i + 1}|T{i + 1}|C{i + 1}"

        assert result.title_text == "タイトル " + expected("frame-1")
        assert elements["text-caption"].rendered_text == "見解 " + expected("frame-1")
        for frame_id in ("frame-1", "frame-2"):
            assert elements[frame_id].text == "見出し " + TEMPLATE
            assert elements[frame_id].rendered_text == "見出し " + expected(frame_id)

        first = elements["frame-1"].content_rect
        second = elements["frame-2"].content_rect
        assert first.width == pytest.approx(second.width)
        assert first.height == pytest.approx(second.height)

        out = tmp_path / f"slide-{ordinal}.pptx"
        write_pptx(result, out)
        texts = [
            shape.text
            for slide in Presentation(out).slides
            for shape in slide.shapes
            if shape.has_text_frame
        ]
        assert result.title_text in texts
        assert elements["text-caption"].rendered_text in texts
        for frame_id in ("frame-1", "frame-2"):
            assert elements[frame_id].rendered_text in texts

    assert path.read_bytes() == saved
    reloaded = load_project(path)
    for report in reloaded.report_slides:
        assert report.slide.title == "タイトル " + TEMPLATE
