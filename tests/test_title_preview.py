import copy
import os
from dataclasses import replace

import pytest
from PIL import Image
from pptx import Presentation
from pptx.enum.text import MSO_ANCHOR
from pptx.oxml.ns import qn

from smart_report_builder import imaging_template as it
from smart_report_builder.layout import layout_slide
from smart_report_builder.models import layout_result_from_dict, layout_result_to_dict
from smart_report_builder.project_factory import create_report
from smart_report_builder.pptx_writer import write_pptx_slides


def project_for(paper):
    project = create_report(paper=paper, image_count=2, template="images")
    if paper != "16x9":
        path = it.bundled_template(paper)
        spec = it.read_imaging_template(path)
        design = project.design_master
        design.template_path = str(path)
        design.slide_width_pt = spec.slide_width_pt
        design.slide_height_pt = spec.slide_height_pt
        design.body = spec.body
        design.title_frame = spec.title_frame
        design.title_shape_name = spec.title_shape_name
        design.title_font = spec.title_font
        design.title_font_pt = spec.title_font_pt
        design.title_color = spec.title_color
    return project


LONG = "撮像画像の長いタイトルを確認するための文章です。複数行に折り返して表示します。"


def title_of(path, result):
    prs = Presentation(str(path))
    index = it.imaging_slide_indexes(prs)[0] if result.template_path else 0
    slide = prs.slides[index]
    name = result.title_shape_name or "タイトル"
    return next(s for s in slide.shapes if s.name == name)


def full_text(shape):
    return shape.text.replace("\v", "").replace("\n", "")


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
@pytest.mark.parametrize(
    "title,settings",
    [
        ("撮像画像", {}),
        (LONG, {}),
        ("検査結果 ABC", {"font": "Arial", "fontPt": 16, "bold": False, "align": "center", "color": "#FFFF00"}),
        ("検査\n結果", {"lineSpacing": 1.0, "font": "Yu Gothic"}),
        ("検査結果", {"color": "#FFFF00"}),
    ],
)
def test_template_titles_share_inherited_and_custom_formats(paper, title, settings, tmp_path):
    project = project_for(paper)
    project.slide.title = title
    if settings:
        project.slide.text_formats["title"] = dict(settings)
    before = copy.deepcopy(project)
    result = layout_slide(project)
    assert project == before
    fmt = result.title_format
    assert "previewHeader" not in fmt
    assert fmt["templateTitle"]["overrides"] == sorted(settings)
    expected = {
        "font": "Yu Gothic",
        "fontPt": 26.67 if paper == "landscape" else 20.0,
        "bold": True,
        "color": "#FFFFFF",
        "align": "left",
        "lineSpacing": 1.2,
        "padding": [7.2, 3.6, 7.2, 3.6],
    }
    expected.update(settings)
    for key, value in expected.items():
        assert fmt[key] == (pytest.approx(value) if isinstance(value, (float, list)) else value)
    assert fmt["anchor"] == "top"
    assert result.title_frame == project.design_master.title_frame
    assert result.title_font == project.design_master.title_font

    restored = layout_result_from_dict(layout_result_to_dict(result))
    assert restored.title_format == fmt

    path = tmp_path / "first.pptx"
    write_pptx_slides([result], path)
    shape = title_of(path, result)
    assert full_text(shape) == title.replace("\n", "")
    assert [shape.left.pt, shape.top.pt, shape.width.pt, shape.height.pt] == pytest.approx(
        [result.title_frame.x, result.title_frame.y, result.title_frame.width, result.title_frame.height],
        abs=0.01,
    )
    lines = []
    for paragraph in shape.text_frame.paragraphs:
        lines.append([run.text for run in paragraph.runs])
    assert lines == fmt["paragraphs"]

    original = Presentation(str(it.bundled_template(paper)))
    original_title = it._title_shape(it._prototype_slide(original))
    original_rpr = original_title.text_frame.paragraphs[0].runs[0]._r.find(qn("a:rPr"))
    run = shape.text_frame.paragraphs[0].runs[0]
    if not settings:
        assert run._r.find(qn("a:rPr")).xml == original_rpr.xml
        assert shape.text_frame.paragraphs[0].line_spacing is None
        assert shape.text_frame.vertical_anchor is None
    for key, value in settings.items():
        if key == "fontPt":
            assert run.font.size.pt == value
        elif key == "bold":
            assert run.font.bold == value
        elif key == "color":
            assert str(run.font.color.rgb) == value[1:]
        elif key == "font":
            assert run.font.name == value
            assert run._r.find(qn("a:rPr")).find(qn("a:ea")).get("typeface") == value
        elif key == "align":
            assert shape.text_frame.paragraphs[0]._p.find(qn("a:pPr")).get("algn") == "ctr"
        elif key == "lineSpacing":
            assert shape.text_frame.paragraphs[0].line_spacing.pt == pytest.approx(fmt["fontPt"] * value)


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
@pytest.mark.parametrize(
    "settings",
    [
        {"rect": {"x": 30, "y": 60, "width": 300, "height": 40}},
        {"height": 35},
        {"heightMode": "auto"},
        {"padding": [2, 8, 2, 1]},
        {"gap": 10},
    ],
)
def test_explicit_title_placement_is_preserved(paper, settings, tmp_path):
    project = project_for(paper)
    project.slide.title = "撮像画像"
    project.content_master.text_formats["title"] = dict(settings)
    result = layout_slide(project)
    path = tmp_path / "placed.pptx"
    write_pptx_slides([result], path)
    shape = title_of(path, result)
    frame = result.title_frame
    assert [shape.left.pt, shape.top.pt, shape.width.pt, shape.height.pt] == pytest.approx(
        [frame.x, frame.y, frame.width, frame.height], abs=0.01
    )
    if "rect" in settings:
        assert frame.to_dict() == settings["rect"]
    if "padding" in settings:
        tf = shape.text_frame
        assert [tf.margin_left.pt, tf.margin_top.pt, tf.margin_right.pt, tf.margin_bottom.pt] == settings["padding"]


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
def test_long_template_title_is_retained_and_warns(paper, tmp_path):
    from smart_report_builder.text_format_edit import check_pages

    project = project_for(paper)
    project.slide.title = LONG
    result = layout_slide(project)
    fmt = result.title_format
    assert "".join(line for p in fmt["paragraphs"] for line in p) == LONG
    assert fmt["overflow"] is True
    assert any(v.code == "text_overflow" and v.element_id == "title" for v in result.violations)
    issues = check_pages(project)["issues"]
    assert any(i["target"] == "title" and i["text"] == LONG for i in issues)

    path = tmp_path / "long.pptx"
    write_pptx_slides([result], path)
    shape = title_of(path, result)
    assert full_text(shape) == LONG
    body = shape.text_frame._txBody.find(qn("a:bodyPr"))
    assert body.get("vertOverflow") == "overflow"
    assert body.get("horzOverflow") == "overflow"

    project.slide.title = "撮像画像"
    short = layout_slide(project)
    assert short.title_format["overflow"] is False
    assert not any(v.code == "text_overflow" and v.element_id == "title" for v in short.violations)


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
@pytest.mark.parametrize("anchor", ["t", "ctr", "b"])
def test_template_anchor_is_inherited(paper, anchor, tmp_path):
    project = project_for(paper)
    prs = Presentation(project.design_master.template_path)
    slide = it._prototype_slide(prs)
    title = it._title_shape(slide)
    if paper == "landscape":
        title = next(s for s in slide.slide_layout.shapes if s.name == "タイトル 5")
    title.text_frame._txBody.find(qn("a:bodyPr")).set("anchor", anchor)
    path = tmp_path / "custom-template.pptx"
    prs.save(path)
    project.design_master.template_path = str(path)
    project.slide.title = "撮像画像"
    result = layout_slide(project)
    assert result.title_format["anchor"] == {"t": "top", "ctr": "middle", "b": "bottom"}[anchor]
    out = tmp_path / "out.pptx"
    write_pptx_slides([result], out)
    exported = Presentation(str(out))
    exported_slide = exported.slides[it.imaging_slide_indexes(exported)[0]]
    target = title_of(out, result)
    if paper == "landscape":
        target = next(s for s in exported_slide.slide_layout.shapes if s.name == "タイトル 5")
    assert target.text_frame.vertical_anchor == {
        "t": MSO_ANCHOR.TOP, "ctr": MSO_ANCHOR.MIDDLE, "b": MSO_ANCHOR.BOTTOM
    }[anchor]


@pytest.mark.parametrize("paper", ["landscape", "portrait", "16x9"])
@pytest.mark.parametrize("custom", [False, True])
def test_reload_existing_project_restores_title_and_keeps_custom_format(paper, custom, tmp_path, monkeypatch):
    from smart_report_builder.edit_session import EditSession
    from smart_report_builder.project_store import save_layout_result, save_project

    project = project_for(paper)
    project.slide.title = "撮像画像"
    if paper != "16x9":
        template = tmp_path / "template.pptx"
        template.write_bytes(it.bundled_template(paper).read_bytes())
        project.design_master.template_path = str(template)
        chrome = tmp_path / "chrome.png"
        Image.new("RGB", (20, 20), "red").save(chrome)
        project.design_master.chrome_image = str(chrome)
    settings = {"font": "Meiryo", "fontPt": 15, "color": "#FFFF00"} if custom else {}
    if custom:
        project.slide.text_formats["title"] = dict(settings)

    # 旧版が保存した、継承書式を明示的な書式へ置き換えた PPTX を用意する。
    current = layout_slide(project)
    old = dict(current.title_format)
    old.pop("templateTitle", None)
    if not custom and paper != "16x9":
        old.update(font=project.design_master.title_font, fontPt=18.0, lineSpacing=1.25)
    working = tmp_path / "layout.pptx"
    write_pptx_slides([replace(current, title_format=old)], working)
    old["previewHeader"] = {"top": 0, "bottom": 48.53, "ink": []}
    layout_path = tmp_path / "layout.json"
    save_layout_result(replace(current, title_format=old), layout_path)
    project_path = tmp_path / "project.json"
    save_project(project, project_path)
    saved_project = project_path.read_bytes()

    def render(spec, destination, template_pptx=None):
        from PIL.PngImagePlugin import PngInfo
        info = PngInfo()
        info.add_text(it.CHROME_VERSION_KEY, it.CHROME_VERSION)
        Image.new("RGB", (20, 20), "navy").save(destination, pnginfo=info)

    monkeypatch.setattr(it, "render_chrome", render)
    session = EditSession()
    reply = session.open_reply(str(project_path), str(layout_path), str(working))
    assert reply["ok"], reply
    assert project_path.read_bytes() == saved_project
    result = session.result
    fmt = result.title_format
    assert "previewHeader" not in fmt
    if custom:
        for key, value in settings.items():
            assert fmt[key] == value
    elif paper != "16x9":
        assert fmt["font"] == "Yu Gothic"
        assert fmt["fontPt"] == (26.67 if paper == "landscape" else 20.0)
        assert fmt["bold"] is True
    else:
        assert "templateTitle" not in fmt

    saved = session.save(export_path=str(tmp_path / "export.pptx"))
    assert saved["ok"], saved
    reopened = EditSession()
    assert reopened.open_reply(str(project_path), str(layout_path), str(working))["ok"]
    assert reopened.result.title_format == fmt
    assert reopened.project.slide.text_formats.get("title", {}) == settings
    for path in (working, tmp_path / "export.pptx"):
        shape = title_of(path, result)
        assert shape.text == "撮像画像"
        run = shape.text_frame.paragraphs[0].runs[0]
        if custom:
            assert run.font.name == "Meiryo"
            assert run.font.size.pt == 15
            assert str(run.font.color.rgb) == "FFFF00"
        elif paper != "16x9":
            assert run.font.size is None or run.font.size.pt == fmt["fontPt"]
            if paper == "landscape":
                assert run.font.size is None

    if custom:
        reopened.project.slide.text_formats.clear()
        reset = layout_slide(reopened.project)
        write_pptx_slides([reset], working, prior_path=working)
        run = title_of(working, reset).text_frame.paragraphs[0].runs[0]
        if paper == "landscape":
            assert run.font.size is None
        elif paper == "portrait":
            assert run.font.size.pt == 20


def test_widescreen_and_missing_template_keep_existing_title(tmp_path):
    project = project_for("16x9")
    project.slide.title = "撮像画像"
    result = layout_slide(project)
    assert result.title_format is not None
    assert "templateTitle" not in result.title_format

    project = project_for("landscape")
    project.design_master.template_path = str(tmp_path / "missing.pptx")
    assert "templateTitle" not in layout_slide(project).title_format


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
def test_old_background_is_refreshed_without_painting_over_header(paper, tmp_path, monkeypatch):
    project = project_for(paper)
    template = tmp_path / "template.pptx"
    template.write_bytes(it.bundled_template(paper).read_bytes())
    project.design_master.template_path = str(template)
    chrome = tmp_path / "chrome.png"
    Image.new("RGB", (20, 20), "red").save(chrome)
    os.utime(template, ns=(1_000_000_000, 1_000_000_000))
    project.design_master.title_font = "Arial"
    calls = []

    def export(copy_path, index, out, width, height):
        calls.append(copy_path)
        prs = Presentation(str(copy_path))
        slide = prs.slides[index - 1]
        title = next(s for s in slide.shapes if s.name == project.design_master.title_shape_name)
        assert title.text == ""
        # 上下方向に変化する背景を使い、単色で塗りつぶされないことを確認する。
        column = Image.new("RGB", (1, height))
        column.putdata([(20, 40 + y % 100, 90) for y in range(height)])
        column.resize((width, height)).save(out)
        return True

    monkeypatch.setattr(
        "smart_report_builder.optical_layout.slide_chrome.export_slide_via_powerpoint",
        export,
    )
    assert it.refresh_template_chrome(project, tmp_path)
    assert len(calls) == 1
    with Image.open(chrome) as image:
        assert image.info[it.CHROME_VERSION_KEY] == it.CHROME_VERSION
        for y in range(0, 60, 3):
            assert image.getpixel((40, y)) == (20, 40 + y % 100, 90)
    assert project.design_master.title_font == "Arial"
    assert template.read_bytes() == it.bundled_template(paper).read_bytes()

    saved = chrome.read_bytes()
    assert it.refresh_template_chrome(project, tmp_path)
    assert len(calls) == 1
    assert chrome.read_bytes() == saved


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
def test_fallback_background_is_cached(paper, tmp_path, monkeypatch):
    project = project_for(paper)
    template = tmp_path / "template.pptx"
    template.write_bytes(it.bundled_template(paper).read_bytes())
    project.design_master.template_path = str(template)
    monkeypatch.setattr(it, "_render_chrome_via_powerpoint", lambda *args: False)
    assert it.refresh_template_chrome(project, tmp_path)
    chrome = tmp_path / "chrome.png"
    with Image.open(chrome) as image:
        assert image.info[it.CHROME_VERSION_KEY] == it.CHROME_VERSION
    assert it._chrome_cache_fresh(project.design_master, template, chrome)
