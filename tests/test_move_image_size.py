import pytest
from pptx import Presentation

from smart_report_builder.layout import layout_slide
from smart_report_builder.models import Rect
from smart_report_builder.pptx_writer import write_pptx
from smart_report_builder.project_store import load_project, save_project
from smart_report_builder.roi_edit import set_image_frame_rect
from test_heading_image_size import images, make_project, set_headings


def values(rect):
    return (rect.x, rect.y, rect.width, rect.height)


def move(project, element_id, dx, dy, *, to_edge=False):
    element = images(layout_slide(project))[element_id]
    group = element.group_frame
    content = element.content_rect
    if to_edge:
        x, y = group.x, group.y
    else:
        x = min(max(group.x, content.x + dx), group.x + group.width - content.width)
        y = min(max(group.y, content.y + dy), group.y + group.height - content.height)
    set_image_frame_rect(
        project,
        element_id,
        (x - group.x) / group.width,
        (y - group.y) / group.height,
        content.width / group.width,
        content.height / group.height,
    )
    return Rect(x, y, content.width, content.height)


@pytest.mark.parametrize("template", [False, True])
@pytest.mark.parametrize("size", [(300, 300), (400, 200), (400, 300), (200, 400)])
@pytest.mark.parametrize(
    "headings",
    [
        {},
        {"frame-1": "below", "frame-2": "above"},
        {"frame-1": "above", "frame-2": "above", "frame-3": "below", "frame-4": "below"},
    ],
)
@pytest.mark.parametrize("target", ["frame-1", "frame-4"])
def test_moving_image_preserves_all_sizes_and_other_positions(
    tmp_path, template, size, headings, target
):
    path = make_project(tmp_path, size=size, template=template)
    set_headings(path, headings)
    project = load_project(path)
    originals = {p: p.read_bytes() for p in tmp_path.glob("image-*.png")}
    before = images(layout_slide(project))

    expected = {key: element.content_rect for key, element in before.items()}
    for step in range(3):
        if step == 0:
            expected[target] = move(project, target, -25, -20)
        elif step == 1:
            expected[target] = move(project, target, 0, 0, to_edge=True)
        else:
            other = "frame-3"
            expected[other] = move(project, other, 60, -60)
        save_project(project, path)
        project = load_project(path)
        result = layout_slide(project)
        after = images(result)
        for key in before:
            assert values(after[key].content_rect) == pytest.approx(values(expected[key]), abs=0.01), (
                step, key
            )
            content = after[key].content_rect
            assert content.width / content.height == pytest.approx(size[0] / size[1])
        for key, anchor in headings.items():
            label = after[key].label_frame
            content = after[key].content_rect
            assert label is not None
            if anchor == "above":
                assert label.y + label.height == pytest.approx(content.y, abs=0.01)
            else:
                assert label.y == pytest.approx(content.y + content.height, abs=0.01)

    out = tmp_path / "out.pptx"
    write_pptx(result, out)
    pictures = [
        shape
        for slide in Presentation(out).slides
        for shape in slide.shapes
        if shape.shape_type == 13 and shape.name.endswith("（画像）")
    ]
    assert len(pictures) == 4
    for picture, element in zip(pictures, after.values()):
        assert (picture.left.pt, picture.top.pt, picture.width.pt, picture.height.pt) == pytest.approx(
            values(element.content_rect), abs=0.01
        )
        assert picture.crop_left == picture.crop_top == picture.crop_right == picture.crop_bottom == 0
    for file, data in originals.items():
        assert file.read_bytes() == data


def test_explicit_resize_after_moving_still_changes_only_that_image(tmp_path):
    path = make_project(tmp_path, size=(300, 300), template=True)
    set_headings(path, {"frame-1": "below", "frame-2": "above"})
    project = load_project(path)
    move(project, "frame-4", -20, -10)
    before = images(layout_slide(project))
    target = before["frame-2"]
    group = target.group_frame
    content = target.content_rect
    set_image_frame_rect(
        project,
        "frame-2",
        (content.x - group.x) / group.width,
        (content.y - group.y) / group.height,
        content.width * 0.7 / group.width,
        content.height * 0.7 / group.height,
    )
    after = images(layout_slide(project))
    assert after["frame-2"].content_rect.width == pytest.approx(content.width * 0.7)
    assert after["frame-2"].content_rect.height == pytest.approx(content.height * 0.7)
    for key in ("frame-1", "frame-3", "frame-4"):
        assert values(after[key].content_rect) == pytest.approx(values(before[key].content_rect))
