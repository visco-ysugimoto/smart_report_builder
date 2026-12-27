import copy
import json

import pytest
from PIL import Image
from lxml import etree
from pptx import Presentation

from smart_report_builder.cli import expand
from smart_report_builder.edit_session import EditSession
from smart_report_builder.layout import layout_slide
from smart_report_builder.models import Asset, Binding, Roi, project_from_dict, project_to_dict
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.project_store import load_project, save_project
from smart_report_builder.project_factory import create_report


@pytest.fixture(params=["16x9", "landscape", "portrait"])
def paper(request):
    return request.param


def make_project(tmp_path, paper="16x9", template="images"):
    project = create_report(paper=paper, template=template)
    for i in range(6):
        path = tmp_path / f"image-{i}.png"
        Image.new("RGB", (160, 120), (30 * i, 80, 120)).save(path)
        project.assets.append(Asset(id=f"a{i}", path=str(path), width_px=160, height_px=120, display_name=f"画像{i}"))
    project.slide.title = "検査 {page}"
    project.slide.bindings = [
        Binding(element_id="frame-overall", asset_id="a0", text="全体の見出し"),
        Binding(
            element_id="frame-zoom" if template == "overall-zoom" else "frame-compare",
            asset_id=None if template == "overall-zoom" else "a1",
            text="比較の見出し",
        ),
    ]
    expand.apply_expand(project, expand.parse_args([str(tmp_path / "project.json")]))
    for item in project.report_slides:
        item.slide.bindings.append(
            Binding(element_id="text-caption", text="日本語の見解です。（確認）\n二行目の文章。", text_locked=True)
        )
    return project


def open_session(tmp_path, project):
    path = tmp_path / "project.json"
    save_project(project, path)
    session = EditSession()
    session.open(str(path), str(tmp_path / "layout.json"), str(tmp_path / "layout.pptx"))
    return session, path


def change(session, slide, target, changes=None, scope="slide", **extra):
    request = {
        "project": str(session.project_path),
        "slide": slide,
        "target": target,
        "scope": scope,
        "changes": changes or {},
        **extra,
    }
    reply = session.text_format(request)
    return reply, (json.loads(reply["stdout"]) if reply["ok"] and reply["stdout"].strip() else {})


def element(result, element_id):
    return next(e for e in result.elements if e.element_id == element_id)


def test_save_reload_undo_bulk_and_export(tmp_path, paper):
    project = make_project(tmp_path, paper)
    original = project_to_dict(project)
    assert "textFormats" not in json.dumps(original)
    session, path = open_session(tmp_path, project)
    ids = [s.id for s in session.project.report_slides]
    assert len(ids) >= 2

    reply, _ = change(session, ids[1], "text:text-caption", {"fontPt": 11, "color": "#AA0000"})
    assert reply["ok"], reply
    reply, data = change(
        session, ids[0], "text:text-caption",
        {"font": "Meiryo", "fontPt": 13, "bold": True, "align": "center",
         "lineSpacing": 1.4, "padding": [3, 2, 4, 2]},
        scope="layout",
    )
    assert reply["ok"], reply
    assert 2 in data["protected"]
    layouts = session.layouts_for_pptx_cached()
    first = element(layouts[0], "text-caption").text_format
    second = element(layouts[1], "text-caption").text_format
    assert first["fontPt"] == 13
    assert second["fontPt"] == 11
    assert second["color"] == "#AA0000"
    assert second["font"] == "Meiryo"

    reply, data = change(session, ids[0], "title", {"font": "MS Gothic", "bold": False, "fontPt": 16})
    assert reply["ok"], reply
    if data.get("needsConfirmation"):
        reply, data = change(
            session, ids[0], "title", {"font": "MS Gothic", "bold": False, "fontPt": 16},
            approved=data["signature"],
        )
        assert reply["ok"], reply
    reply, _ = change(session, ids[0], "heading:frame-overall", {"bold": True, "align": "right"})
    assert reply["ok"], reply

    saved = session.save()
    assert saved["ok"], saved
    loaded = load_project(path)
    assert loaded.report_slides[1].slide.text_formats["text:text-caption"]["fontPt"] == 11

    pptx = Presentation(str(tmp_path / "layout.pptx"))
    from smart_report_builder.imaging_template import imaging_slide_indexes

    indexes = imaging_slide_indexes(pptx) if paper != "16x9" else list(range(len(pptx.slides)))
    for index, layout in zip(indexes, session.layouts_for_pptx_cached(), strict=True):
        slide = pptx.slides[index]
        for e in layout.elements:
            if e.text_format is None:
                continue
            suffix = f"{e.display_name}（ラベル）" if e.kind == "image_frame" else e.display_name
            shape = next(s for s in slide.shapes if s.name in {suffix, "SRB_" + suffix})
            fmt = e.text_format
            frame = e.label_frame if e.kind == "image_frame" else e.frame
            assert shape.left.pt == pytest.approx(frame.x, abs=0.01)
            assert shape.top.pt == pytest.approx(frame.y, abs=0.01)
            assert shape.text_frame.margin_left.pt == pytest.approx(fmt["padding"][0])
            lines = [
                run.text
                for p in shape.text_frame.paragraphs
                for run in p.runs
            ]
            assert lines == [line for p in fmt["paragraphs"] for line in p]
            run = shape.text_frame.paragraphs[0].runs[0]
            assert run.font.size.pt == fmt["fontPt"]
            assert run.font.bold == fmt["bold"]
            assert run.font.name == fmt["font"]

    assert session.run(["undo"])["ok"]
    assert "heading:frame-overall" not in session.project.report_slides[0].slide.text_formats
    assert session.run(["redo"])["ok"]
    assert "heading:frame-overall" in session.project.report_slides[0].slide.text_formats

    # 再展開後も個別の書式を保つ。
    expanded = session.run(["expand-slides", str(path)])
    assert expanded["ok"], expanded
    assert any(
        s.slide.text_formats.get("text:text-caption", {}).get("fontPt") == 11
        for s in session.project.report_slides
    )
    assert session.project.content_master.text_formats["text:text-caption"]["font"] == "Meiryo"


def template_slide(path):
    from smart_report_builder.imaging_template import imaging_slide_indexes
    pptx = Presentation(str(path))
    return pptx.slides[imaging_slide_indexes(pptx)[0]]


def test_template_title_restores_after_reset(tmp_path):
    project = make_project(tmp_path, "landscape")
    path = tmp_path / "out.pptx"
    original = layout_slide(project)
    legacy = copy.deepcopy(original)
    from dataclasses import replace

    legacy = replace(legacy, title_format=None)
    write_pptx_slides([legacy], path)
    before = next(s for s in template_slide(path).shapes if s.name == original.title_shape_name)
    before_xml = etree.tostring(before._element)

    project.slide.text_formats["title"] = {"fontPt": 12, "color": "#123456"}
    write_pptx_slides([layout_slide(project)], path, prior_path=path)
    changed = next(s for s in template_slide(path).shapes if s.name == original.title_shape_name)
    assert changed.text_frame.paragraphs[0].runs[0].font.size.pt == 12
    from pptx.oxml.ns import qn

    for paragraph in changed.text_frame.paragraphs:
        assert len(paragraph._p.findall(qn("a:endParaRPr"))) == 1

    project.slide.text_formats.clear()
    write_pptx_slides([legacy], path, prior_path=path)
    restored = next(s for s in template_slide(path).shapes if s.name == original.title_shape_name)
    assert etree.tostring(restored._element) == before_xml


def test_image_impact_requires_confirmation_and_preserves_roi(tmp_path):
    project = make_project(tmp_path, template="overall-zoom")
    session, path = open_session(tmp_path, project)
    ids = [s.id for s in session.project.report_slides]
    before = session.layouts_for_pptx_cached()
    rois = [copy.deepcopy(s.slide.rois) for s in session.project.report_slides]
    caption = element(before[0], "text-caption")
    changes = {"height": caption.frame.height + 80, "adjustImages": True}

    reply, data = change(session, ids[0], "text:text-caption", changes, scope="layout")
    assert reply["ok"], reply
    assert data["needsConfirmation"]
    assert data["impacts"]
    assert not session.project.content_master.text_formats
    assert not session.undo

    reply, local = change(session, ids[0], "text:text-caption", changes)
    assert reply["ok"], reply
    assert local["needsConfirmation"]
    reply, _ = change(
        session, ids[0], "text:text-caption", changes, approved=local["signature"]
    )
    assert reply["ok"], reply
    after = session.layouts_for_pptx_cached()
    assert element(after[0], "frame-overall").content_rect != element(before[0], "frame-overall").content_rect
    assert element(after[1], "frame-overall").content_rect == element(before[1], "frame-overall").content_rect
    assert element(after[0], "frame-overall").crop == element(before[0], "frame-overall").crop
    assert [s.slide.rois for s in session.project.report_slides] == rois

    # 画像を保持したまま文章だけを変更できる。
    reply, data = change(session, ids[1], "text:text-caption", {"heightMode": "auto", "fontPt": 14})
    assert reply["ok"], reply
    after2 = session.layouts_for_pptx_cached()
    assert element(after2[1], "frame-overall").content_rect == element(before[1], "frame-overall").content_rect


def test_long_text_check_and_invalid_values(tmp_path):
    project = make_project(tmp_path)
    session, path = open_session(tmp_path, project)
    ids = [s.id for s in session.project.report_slides]
    target = session.project.report_slides[-1].slide
    text = "長い日本語の文章を省略せずに保持します。" * 30
    next(b for b in target.bindings if b.element_id == "text-caption").text = text

    reply, data = change(session, ids[-1], "text:text-caption", {"fontPt": 18})
    assert reply["ok"], reply
    reply = session.text_format({"project": str(path), "action": "check"})
    assert reply["ok"], reply
    issues = json.loads(reply["stdout"])["issues"]
    found = [i for i in issues if i["slideId"] == ids[-1] and i["target"] == "text:text-caption"]
    assert found and found[0]["text"] == text
    assert any("収まりません" in m for m in found[0]["messages"])

    layout = session.layouts_for_pptx_cached()[-1]
    fmt = element(layout, "text-caption").text_format
    assert "".join("".join(p) for p in fmt["paragraphs"]) == text
    assert fmt["fontPt"] == 18

    for bad in [
        {"fontPt": -1},
        {"fontPt": float("nan")},
        {"padding": [1, 2]},
        {"color": "red"},
        {"rect": {"x": 9000, "y": 0, "width": 20, "height": 20}},
        {"unknown": 1},
    ]:
        reply, _ = change(session, ids[0], "text:text-caption", bad)
        assert not reply["ok"]

    broken = project_to_dict(session.project)
    broken["contentMaster"]["textFormats"] = {"text:text-caption": {"align": "bad"}}
    with pytest.raises(ValueError):
        project_from_dict(broken)
