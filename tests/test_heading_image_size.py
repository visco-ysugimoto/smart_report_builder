import json
from pathlib import Path

import pytest
from PIL import Image, ImageDraw
from pptx import Presentation

from smart_report_builder.cli import add_source, pick_layout, update_slide
from smart_report_builder.layout import layout_slide
from smart_report_builder.models import Binding
from smart_report_builder.pptx_writer import write_pptx
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import load_project, save_project


def make_project(tmp_path: Path, size=(400, 200), preset="grid-2x2", template=False):
    if template:
        from smart_report_builder.imaging_template import bundled_template, read_imaging_template

        project = create_report(paper="landscape")
        spec = read_imaging_template(bundled_template("landscape"))
        project.design_master.body = spec.body
        project.design_master.title_frame = spec.title_frame
    else:
        project = create_report()
    path = tmp_path / "project.json"
    save_project(project, path)
    assert pick_layout.run([str(path), "--preset", preset]) == 0
    records = []
    for i in range(4):
        image = Image.new("RGB", size, (235 - i * 30, 240, 245))
        draw = ImageDraw.Draw(image)
        w, h = size
        radius = min(w, h) // 3
        draw.ellipse((w / 2 - radius, h / 2 - radius, w / 2 + radius, h / 2 + radius), fill=(40, 80, 140))
        file = tmp_path / f"image-{i}.png"
        image.save(file)
        records.append({"path": str(file), "source": "folder", "listIndex": i + 1, "fileName": file.name})
    records_path = tmp_path / "records.json"
    records_path.write_text(json.dumps(records), encoding="utf-8")
    assert add_source.run([str(path), "--records", str(records_path)]) == 0
    project = load_project(path)
    project.slide.bindings = [
        Binding(element_id=f"frame-{i + 1}", asset_id=project.assets[i].id)
        for i in range(4)
    ]
    save_project(project, path)
    return path


def set_headings(path: Path, headings: dict[str, str]):
    project = load_project(path)
    for binding in project.slide.bindings:
        if binding.element_id in headings:
            binding.text = "fw"
            binding.text_anchor = headings[binding.element_id]
    save_project(project, path)


def images(result):
    return {e.element_id: e for e in result.elements if e.kind == "image_frame"}


def overlap(a, b):
    return (
        a.x < b.x + b.width - 0.01
        and b.x < a.x + a.width - 0.01
        and a.y < b.y + b.height - 0.01
        and b.y < a.y + a.height - 0.01
    )


@pytest.mark.parametrize("template", [False, True])
@pytest.mark.parametrize("size", [(400, 200), (400, 300), (200, 400)])
@pytest.mark.parametrize(
    "headings",
    [
        {"frame-1": "above"},
        {"frame-3": "above"},
        {"frame-4": "below"},
        {"frame-1": "below", "frame-3": "above"},
        {"frame-1": "above", "frame-2": "above", "frame-3": "above", "frame-4": "above"},
    ],
)
def test_headings_preserve_image_size(tmp_path, template, size, headings):
    path = make_project(tmp_path, size=size, template=template)
    before = images(layout_slide(load_project(path)))
    originals = {p: p.read_bytes() for p in tmp_path.glob("image-*.png")}
    set_headings(path, headings)
    result = layout_slide(load_project(path))
    after = images(result)

    for key, element in after.items():
        content = element.content_rect
        original = before[key].content_rect
        assert content.width == pytest.approx(original.width)
        assert content.height == pytest.approx(original.height)
        assert content.width / content.height == pytest.approx(size[0] / size[1])

    for key, anchor in headings.items():
        element = after[key]
        label = element.label_frame
        content = element.content_rect
        assert label is not None
        if anchor == "above":
            assert label.y + label.height <= content.y + 0.01
        else:
            assert label.y >= content.y + content.height - 0.01
        assert label.y >= 0
        assert label.y + label.height <= result.slide_height_pt
        for other in after.values():
            assert not overlap(label, other.content_rect), (key, label, other.element_id, other.content_rect)
        caption = next(e for e in result.elements if e.role_id == "caption")
        assert not overlap(label, caption.frame)
        assert not overlap(content, caption.frame)

    out = tmp_path / "out.pptx"
    write_pptx(result, out)
    pictures = [
        s
        for slide in Presentation(out).slides
        for s in slide.shapes
        if s.shape_type == 13 and s.name.endswith("（画像）")
    ]
    assert len(pictures) == 4
    for picture, element in zip(pictures, after.values()):
        assert picture.left.pt == pytest.approx(element.content_rect.x, abs=0.01)
        assert picture.top.pt == pytest.approx(element.content_rect.y, abs=0.01)
        assert picture.width.pt == pytest.approx(element.content_rect.width, abs=0.01)
        assert picture.height.pt == pytest.approx(element.content_rect.height, abs=0.01)
        assert picture.crop_left == picture.crop_top == picture.crop_right == picture.crop_bottom == 0
    for file, data in originals.items():
        assert file.read_bytes() == data


def test_moving_another_image_keeps_headed_image_size(tmp_path):
    from smart_report_builder.roi_edit import set_image_frame_rect

    path = make_project(tmp_path)
    set_headings(path, {"frame-1": "above", "frame-4": "below"})
    project = load_project(path)
    before = images(layout_slide(project))
    target = before["frame-2"]
    group = target.group_frame
    content = target.content_rect
    set_image_frame_rect(
        project,
        "frame-2",
        (content.x - group.x) / group.width,
        (content.y - group.y) / group.height,
        content.width / group.width,
        content.height / group.height,
    )
    save_project(project, path)
    after = images(layout_slide(load_project(path)))
    for key in before:
        assert after[key].content_rect.width == pytest.approx(before[key].content_rect.width)
        assert after[key].content_rect.height == pytest.approx(before[key].content_rect.height)
