import copy

import pytest
from pptx import Presentation

from smart_report_builder.models import project_to_dict
from smart_report_builder.project_store import load_project
from test_text_format import change, element, make_project, open_session


def move(session, path, tmp_path, frame, rect, slide=None):
    args = ["resize-frame", str(path), frame, *map(str, rect),
            "--layout", str(tmp_path / "layout.json"),
            "--pptx", str(tmp_path / "layout.pptx")]
    if slide is not None:
        args += ["--slide", slide]
    reply = session.run(args)
    assert reply["ok"], reply


def reset(session, path, frame, slide=None):
    args = ["reset-image-placement", str(path), frame]
    if slide is not None:
        args += ["--slide", slide]
    return session.run(args)


def box(layout, frame):
    e = element(layout, frame)
    r = e.content_rect or e.frame
    return (r.x, r.y, r.width, r.height)


def preserved(project):
    data = project_to_dict(project)
    return {
        "assets": copy.deepcopy(data.get("assets")),
        "slides": [
            (copy.deepcopy(s.slide.bindings), copy.deepcopy(s.slide.rois))
            for s in project.report_slides
        ],
        "formats": [
            {k: copy.deepcopy(v) for k, v in owner.text_formats.items()
             if not k.startswith("image:")}
            for owner in [
                *[l.content_master for l in project.layouts],
                *[s.slide for s in project.report_slides],
            ]
        ],
    }


@pytest.mark.parametrize("paper", ["16x9", "landscape", "portrait"])
@pytest.mark.parametrize("template", ["images", "overall-zoom"])
def test_reset_only_selected_image_and_persist(tmp_path, paper, template):
    session, path = open_session(tmp_path, make_project(tmp_path, paper, template))
    ids = [s.id for s in session.project.report_slides]
    other = "frame-zoom" if template == "overall-zoom" else "frame-compare"
    reply, _ = change(session, ids[1], "border:frame-overall",
                      {"borderMode": "solid", "borderColor": "#AA0000", "borderWidth": 2})
    assert reply["ok"], reply
    reply, _ = change(session, ids[1], "heading:frame-overall", {"bold": True})
    assert reply["ok"], reply
    session._layout_cache.clear()
    initial = copy.deepcopy(session.layouts_for_pptx_cached())

    move(session, path, tmp_path, "frame-overall", (0.05, 0.1, 0.3, 0.4), ids[1])
    move(session, path, tmp_path, other, (0.6, 0.2, 0.3, 0.4), ids[1])
    moved = copy.deepcopy(session.layouts_for_pptx_cached())
    before = project_to_dict(session.project)
    keep = preserved(session.project)
    active = session.project.active_slide_id
    disk = path.read_bytes()
    images = {p.name: p.read_bytes() for p in tmp_path.glob("image-*.png")}

    reply = reset(session, path, "frame-overall", ids[1])
    assert reply["ok"], reply
    after = session.layouts_for_pptx_cached()
    assert box(after[1], "frame-overall") == pytest.approx(box(initial[1], "frame-overall"), abs=0.1)
    assert box(after[1], other) == pytest.approx(box(moved[1], other), abs=0.1)
    for i in range(len(ids)):
        if i != 1:
            assert after[i].elements == moved[i].elements
    assert preserved(session.project) == keep
    assert session.project.active_slide_id == active
    assert path.read_bytes() == disk

    reset_state = project_to_dict(session.project)
    assert session.run(["undo"])["ok"]
    assert project_to_dict(session.project) == before
    assert session.run(["redo"])["ok"]
    assert project_to_dict(session.project) == reset_state

    assert session.save()["ok"]
    loaded = load_project(path)
    assert project_to_dict(loaded) == project_to_dict(session.project)
    pptx = Presentation(str(tmp_path / "layout.pptx"))
    from smart_report_builder.imaging_template import imaging_slide_indexes
    indexes = imaging_slide_indexes(pptx) if paper != "16x9" else list(range(len(pptx.slides)))
    pictures = [s for s in pptx.slides[indexes[1]].shapes if s.shape_type == 13]
    expected = box(session.layouts_for_pptx_cached()[1], "frame-overall")
    assert any(
        (p.left.pt, p.top.pt, p.width.pt, p.height.pt) == pytest.approx(expected, abs=0.1)
        for p in pictures
    )

    reply = reset(session, path, other, ids[1])
    assert reply["ok"], reply
    final = session.layouts_for_pptx_cached()[1]
    assert box(final, other) == pytest.approx(box(initial[1], other), abs=0.1)
    assert box(final, "frame-overall") == pytest.approx(box(initial[1], "frame-overall"), abs=0.1)
    assert {p.name: p.read_bytes() for p in tmp_path.glob("image-*.png")} == images


def test_numeric_placement_reset_shared_and_individual(tmp_path):
    session, path = open_session(tmp_path, make_project(tmp_path))
    ids = [s.id for s in session.project.report_slides]
    initial = copy.deepcopy(session.layouts_for_pptx_cached())
    rect = {"x": 40, "y": 100, "width": 160, "height": 120}
    reply, _ = change(session, ids[0], "image:frame-overall", {"rect": rect}, scope="layout")
    assert reply["ok"], reply
    reply, _ = change(session, ids[1], "image:frame-overall",
                      {"rect": {"x": 60, "y": 120, "width": 180, "height": 130}})
    assert reply["ok"], reply
    second = copy.deepcopy(session.layouts_for_pptx_cached()[1])

    reply = reset(session, path, "frame-overall")
    assert reply["ok"], reply
    layouts = session.layouts_for_pptx_cached()
    assert box(layouts[0], "frame-overall") == pytest.approx(box(initial[0], "frame-overall"), abs=0.1)
    # 他のページ固有の数値指定は保持する。
    assert box(layouts[1], "frame-overall") == pytest.approx(box(second, "frame-overall"), abs=0.1)

    reply = reset(session, path, "frame-overall", ids[1])
    assert reply["ok"], reply
    assert box(session.layouts_for_pptx_cached()[1], "frame-overall") == pytest.approx(
        box(initial[1], "frame-overall"), abs=0.1)


def test_move_again_after_partial_reset(tmp_path):
    session, path = open_session(tmp_path, make_project(tmp_path))
    ids = [s.id for s in session.project.report_slides]
    move(session, path, tmp_path, "frame-overall", (0.05, 0.1, 0.3, 0.4), ids[1])
    move(session, path, tmp_path, "frame-compare", (0.6, 0.2, 0.3, 0.4), ids[1])
    assert reset(session, path, "frame-overall", ids[1])["ok"]
    moved_once = box(session.layouts_for_pptx_cached()[1], "frame-compare")
    move(session, path, tmp_path, "frame-overall", (0.1, 0.2, 0.25, 0.3), ids[1])
    after = session.layouts_for_pptx_cached()[1]
    assert box(after, "frame-compare") == pytest.approx(moved_once, abs=0.1)
    assert "autoPlacement" not in str(project_to_dict(session.project))


@pytest.mark.parametrize("frame,slide", [("missing", None), ("frame-overall", "missing")])
def test_reset_invalid_target_keeps_project(tmp_path, frame, slide):
    session, path = open_session(tmp_path, make_project(tmp_path))
    before = project_to_dict(session.project)
    reply = reset(session, path, frame, slide)
    assert not reply["ok"]
    assert project_to_dict(session.project) == before
    assert not session.undo


def test_reset_automatic_image_does_not_add_undo(tmp_path):
    session, path = open_session(tmp_path, make_project(tmp_path))
    before = project_to_dict(session.project)
    assert reset(session, path, "frame-overall")["ok"]
    assert project_to_dict(session.project) == before
    assert not session.undo
