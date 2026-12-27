import copy
from pathlib import Path

import pytest
from pptx import Presentation
from pptx.oxml.ns import qn

from smart_report_builder.imaging_template import imaging_slide_indexes
from smart_report_builder.layout import layout_slide
from smart_report_builder.models import project_from_dict, project_to_dict
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.project_store import load_project
from test_text_format import change, element, make_project, open_session


@pytest.mark.parametrize("paper", ["16x9", "landscape", "portrait"])
def test_image_border_save_undo_bulk_export_and_expand(tmp_path, paper):
    project = make_project(tmp_path, paper)
    original_files = {
        asset.path: Path(asset.path).read_bytes() for asset in project.assets
    }
    session, path = open_session(tmp_path, project)
    ids = [s.id for s in session.project.report_slides]
    before = copy.deepcopy(session.layouts_for_pptx_cached())
    rois = [copy.deepcopy(s.slide.rois) for s in session.project.report_slides]
    assert all(e.image_border is None for layout in before for e in layout.elements)

    reply, data = change(
        session, ids[1], "border:frame-overall", {"borderMode": "none"}
    )
    assert reply["ok"], reply
    assert not data.get("needsConfirmation")

    settings = {
        "borderMode": "solid",
        "borderColor": "#AA0000",
        "borderWidth": 3,
        "borderStyle": "dash",
    }
    reply, data = change(
        session, ids[0], "border:frame-overall", settings, scope="layout"
    )
    assert reply["ok"], reply
    assert not data.get("needsConfirmation")
    assert 2 in data["protected"]

    layouts = session.layouts_for_pptx_cached()
    assert element(layouts[0], "frame-overall").image_border == {
        "mode": "solid", "color": "#AA0000", "width": 3.0, "style": "dash"
    }
    assert element(layouts[1], "frame-overall").image_border["mode"] == "none"
    for old, new in zip(before, layouts, strict=True):
        for a, b in zip(old.elements, new.elements, strict=True):
            assert a.frame == b.frame
            assert a.content_rect == b.content_rect
            assert a.crop == b.crop
    assert [s.slide.rois for s in session.project.report_slides] == rois

    assert session.run(["undo"])["ok"]
    assert element(
        session.layouts_for_pptx_cached()[0], "frame-overall"
    ).image_border is None
    assert session.run(["redo"])["ok"]

    saved = session.save()
    assert saved["ok"], saved
    loaded = load_project(path)
    assert loaded.report_slides[1].slide.text_formats["border:frame-overall"] == {
        "borderMode": "none",
        "borderColor": "#000000",
        "borderWidth": 1.0,
        "borderStyle": "solid",
    }
    pptx = Presentation(str(tmp_path / "layout.pptx"))
    indexes = (
        list(range(len(pptx.slides)))
        if paper == "16x9"
        else imaging_slide_indexes(pptx)
    )
    for number, index in enumerate(indexes):
        layout = session.layouts_for_pptx_cached()[number]
        e = element(layout, "frame-overall")
        suffix = f"{e.display_name}（画像）"
        picture = next(
            s for s in pptx.slides[index].shapes
            if s.name in {suffix, "SRB_" + suffix}
        )
        assert picture.left.pt == pytest.approx(e.content_rect.x, abs=0.01)
        assert picture.top.pt == pytest.approx(e.content_rect.y, abs=0.01)
        assert picture.width.pt == pytest.approx(e.content_rect.width, abs=0.01)
        assert picture.height.pt == pytest.approx(e.content_rect.height, abs=0.01)
        line = picture._element.spPr.find(qn("a:ln"))
        if e.image_border["mode"] == "none":
            assert line.find(qn("a:noFill")) is not None
        else:
            assert picture.line.width.pt == 3
            assert str(picture.line.color.rgb) == "AA0000"
            assert line.find(qn("a:prstDash")).get("val") == "dash"

    expanded = session.run(["expand-slides", str(path)])
    assert expanded["ok"], expanded
    assert any(
        s.slide.text_formats.get("border:frame-overall", {}).get("borderMode") == "none"
        for s in session.project.report_slides
    )
    assert (
        session.project.content_master.text_formats["border:frame-overall"]["borderColor"]
        == "#AA0000"
    )
    slides = [s.id for s in session.project.report_slides]
    reply, _ = change(
        session, slides[0], "border:frame-overall",
        {"borderMode": "solid", "borderColor": "#0000FF"},
    )
    assert reply["ok"]
    individual = copy.deepcopy(
        element(session.layouts_for_pptx_cached()[0], "frame-overall").image_border
    )
    reply, data = change(
        session, slides[0], "border:frame-overall",
        {"borderWidth": 5}, scope="layout",
    )
    assert reply["ok"]
    assert 1 in data["protected"]
    assert (
        element(session.layouts_for_pptx_cached()[0], "frame-overall").image_border
        == individual
    )

    for filename, content in original_files.items():
        assert Path(filename).read_bytes() == content


def test_default_border_and_invalid_values(tmp_path):
    project = make_project(tmp_path)
    session, _ = open_session(tmp_path, project)
    slide = session.project.report_slides[0].id
    for bad in [
        {"borderMode": "unknown"},
        {"borderMode": []},
        {"borderColor": "red"},
        {"borderWidth": 0},
        {"borderWidth": 21},
        {"borderWidth": True},
        {"borderStyle": "unknown"},
        {"fontPt": 12},
    ]:
        reply, _ = change(session, slide, "border:frame-overall", bad)
        assert not reply["ok"], bad
    reply, _ = change(
        session, slide, "text:text-caption", {"borderMode": "solid"}
    )
    assert not reply["ok"]

    broken = project_to_dict(session.project)
    broken["contentMaster"]["textFormats"] = {
        "border:frame-overall": {"borderWidth": -1}
    }
    with pytest.raises(ValueError):
        project_from_dict(broken)

    output = tmp_path / "default.pptx"
    write_pptx_slides([layout_slide(project)], output)
    pictures = [
        s for s in Presentation(str(output)).slides[0].shapes
        if s.name.endswith("（画像）")
    ]
    assert pictures
    assert all(p._element.spPr.find(qn("a:ln")) is None for p in pictures)

    reply, _ = change(
        session, slide, "border:frame-overall", {"borderMode": "solid"}
    )
    assert reply["ok"]
    reply, _ = change(
        session, slide, "border:frame-overall", action="reset"
    )
    assert reply["ok"]
    assert element(
        session.layouts_for_pptx_cached()[0], "frame-overall"
    ).image_border is None
