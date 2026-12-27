import copy
import os
from dataclasses import replace

import pytest
from PIL import Image
from pptx import Presentation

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


@pytest.mark.parametrize("paper", ["landscape", "portrait"])
@pytest.mark.parametrize(
    "title,settings",
    [
        ("撮像画像", {}),
        ("撮像画像の長いタイトルを確認するための文章です。", {}),
        ("検査結果 ABC", {"font": "Arial", "fontPt": 16, "bold": False, "align": "center", "color": "#FFFF00"}),
        ("検査\n結果", {"lineSpacing": 1.0, "font": "Yu Gothic"}),
    ],
)
def test_template_titles_get_preview_only_header_data(paper, title, settings, tmp_path):
    project = project_for(paper)
    project.slide.title = title
    if settings:
        project.slide.text_formats["title"] = dict(settings)
    before = copy.deepcopy(project)
    result = layout_slide(project)
    assert project == before
    header = result.title_format["previewHeader"]
    assert header["top"] == 0
    assert header["bottom"] == pytest.approx(48.53, abs=0.01)
    lines = [line for paragraph in result.title_format["paragraphs"] for line in paragraph]
    assert len(header["ink"]) == len(lines)
    assert all(box[0] < box[1] for box in header["ink"] if box is not None)
    for key, value in settings.items():
        assert result.title_format[key] == value

    restored = layout_result_from_dict(layout_result_to_dict(result))
    assert restored.title_format == result.title_format

    first = tmp_path / "first.pptx"
    second = tmp_path / "second.pptx"
    write_pptx_slides([result], first)
    plain = {k: v for k, v in result.title_format.items() if k != "previewHeader"}
    write_pptx_slides([replace(result, title_format=plain)], second)

    def title_xml(path):
        prs = Presentation(str(path))
        slide = prs.slides[it.imaging_slide_indexes(prs)[0]]
        shape = next(s for s in slide.shapes if s.name == result.title_shape_name)
        return shape.text, shape.left, shape.top, shape.width, shape.height, shape._element.txBody.xml

    assert title_xml(first) == title_xml(second)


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
def test_explicit_title_placement_is_preserved(paper, settings):
    project = project_for(paper)
    project.content_master.text_formats["title"] = dict(settings)
    result = layout_slide(project)
    assert "previewHeader" not in result.title_format


def test_widescreen_and_missing_template_keep_existing_title(tmp_path):
    project = project_for("16x9")
    project.slide.title = "撮像画像"
    result = layout_slide(project)
    assert result.title_format is not None
    assert "previewHeader" not in result.title_format

    project = project_for("landscape")
    project.design_master.template_path = str(tmp_path / "missing.pptx")
    assert "previewHeader" not in layout_slide(project).title_format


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
