import json
from pathlib import Path
from unittest.mock import patch

from dataclasses import replace

from pptx import Presentation
from pptx.enum.text import PP_ALIGN
from pptx.util import Emu, Pt

from smart_report_builder.edit_session import _DIRECT
from smart_report_builder.evaluation_cover import CoverFields, fill_evaluation_cover, read_evaluation_cover
from smart_report_builder.imaging_template import APP_SHAPE_PREFIX, slide_c_name
from smart_report_builder.project_factory import create_report
from smart_report_builder.project_store import save_project
from smart_report_builder.roi_edit import main

_DOCS = Path(__file__).resolve().parents[1] / "docs"
_FIELDS = CoverFields(
    account="北辰テクノロジー株式会社",
    contact="森田",
    project="端子高さ検査",
    edition="2",
    created_on="2026/11/25",
    updated_on="2026/11/25",
    product_name="基板用コネクタ",
    product_size="125 × 45 × 18 mm",
    inspection="02:寸法検査",
    result="",
    opinion="端子の高さは許容内",
)


def _plain(shape) -> str:
    return "\n".join(
        "".join(run.text for run in paragraph.runs)
        for paragraph in shape.text_frame.paragraphs
    )


def _shape(slide, name: str):
    return next(shape for shape in slide.shapes if shape.name == name)


def _copy(tmp_path: Path, name: str) -> Path:
    destination = tmp_path / "report.pptx"
    destination.write_bytes((_DOCS / name).read_bytes())
    return destination


def test_fill_cover_is_available_before_a_project_is_open():
    assert "fill-cover" in _DIRECT


def test_portrait_cover_updates_named_shapes_and_adds_one_result_box(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP縦_230728.pptx")
    before = Presentation(str(path))
    title_count = len(before.slides[0].shapes)
    title_font = _shape(before.slides[0], "TextTitleBox").text_frame.paragraphs[0].runs[0]

    fill_evaluation_cover(path, _FIELDS)
    fill_evaluation_cover(
        path,
        CoverFields(
            account=_FIELDS.account,
            contact=_FIELDS.contact,
            project=_FIELDS.project,
            edition=_FIELDS.edition,
            created_on=_FIELDS.created_on,
            updated_on=_FIELDS.updated_on,
            product_name=_FIELDS.product_name,
            product_size=_FIELDS.product_size,
            inspection=_FIELDS.inspection,
            result="合格",
            opinion="再確認",
        ),
    )

    presentation = Presentation(str(path))
    title = presentation.slides[0]
    assert slide_c_name(title) == "Slide_Title"
    assert len(title.shapes) == title_count
    title_box = _shape(title, "TextTitleBox")
    assert _plain(title_box) == "北辰テクノロジー株式会社\n森田様\n【端子高さ検査】"
    kept = title_box.text_frame.paragraphs[0].runs[0]
    assert kept.font.size == Pt(20)
    assert kept.font.bold is True
    assert title_font.font.bold is True
    assert _plain(_shape(title, "TextDateBox")) == "初版作成日：2026/11/25\n最終更新日：2026/11/25"
    work = _shape(title, "TextWorkInfBox")
    assert "基板用コネクタ" in _plain(work)
    assert "125 × 45 × 18 mm" in _plain(work)
    assert work.text_frame.paragraphs[0].runs[0].font.size == Pt(12)
    edition = next(shape for shape in title.shapes if "評価レポート" in _plain(shape))
    assert "第2版" in _plain(edition).replace(" ", "")

    result = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_Result")
    bodies = [shape for shape in result.shapes if shape.name == "TextResultBox"]
    assert len(bodies) == 1
    body = _plain(bodies[0])
    assert body.startswith("【評価内容】")
    assert "評価結果\t：合格" in body
    assert "見解\t：再確認" in body
    assert bodies[0].text_frame.paragraphs[0].runs[0].font.size == Pt(12)
    assert bodies[0].text_frame.paragraphs[0].runs[0].font.name == "Yu Gothic"
    assert all(
        paragraph.alignment == PP_ALIGN.LEFT
        for paragraph in bodies[0].text_frame.paragraphs
    )
    heading = next(shape for shape in result.shapes if _plain(shape).strip() == "評価結果")
    assert heading.name != "TextResultBox"


def test_landscape_cover_updates_the_existing_result_body(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP横_260318.pptx")
    before = Presentation(str(path))
    result_count = len(before.slides[2].shapes)

    fill_evaluation_cover(path, _FIELDS)

    presentation = Presentation(str(path))
    title = presentation.slides[0]
    assert slide_c_name(title) == "Slide_Title"
    date = _plain(_shape(title, "TextDateBox"))
    assert date == "初版作成日：2026/11/25　　最終更新日：2026/11/25"
    assert "B" not in date
    edition_runs = [
        run.text
        for shape in title.shapes
        if shape.has_text_frame
        for paragraph in shape.text_frame.paragraphs
        for run in paragraph.runs
    ]
    assert "第" in edition_runs
    assert "2" in edition_runs
    assert "版" in edition_runs

    result = presentation.slides[2]
    assert slide_c_name(result) == "Slide_Result"
    assert len(result.shapes) == result_count
    body = _shape(result, "TextResultBox")
    text = _plain(body)
    assert "【評価内容】" in text
    assert "製品名称\t：基板用コネクタ" in text
    assert "見解\t：端子の高さは許容内" in text
    assert all(
        paragraph.alignment == PP_ALIGN.LEFT
        for paragraph in body.text_frame.paragraphs
    )
    assert _plain(next(shape for shape in result.shapes if shape.name == "タイトル 2")) == "評価結果"


def test_export_writes_imaging_into_the_evaluation_report(tmp_path):
    report = _copy(tmp_path, "評価レポートPPT版_JP縦_230728.pptx")
    fill_evaluation_cover(report, _FIELDS)
    project_path = tmp_path / "project.json"
    save_project(create_report(paper="portrait", image_count=2), project_path)
    exported = tmp_path / "exported.pptx"

    assert main(["save-pptx", str(project_path), "--out", str(exported), "--base", str(report)]) == 0

    saved = Presentation(str(exported))
    assert "北辰テクノロジー株式会社" in _plain(_shape(saved.slides[0], "TextTitleBox"))
    assert slide_c_name(saved.slides[2]) == "Slide_Result"
    imaging = next(slide for slide in saved.slides if slide_c_name(slide) == "Slide_Image1")
    assert any((shape.name or "").startswith(APP_SHAPE_PREFIX) for shape in imaging.shapes)
    assert "北辰テクノロジー株式会社" in _plain(
        _shape(Presentation(str(report)).slides[0], "TextTitleBox")
    )

    assert main(["save-pptx", str(project_path), "--out", str(report), "--base", str(report)]) == 0
    updated = Presentation(str(report))
    assert "北辰テクノロジー株式会社" in _plain(_shape(updated.slides[0], "TextTitleBox"))
    assert "基板用コネクタ" in _plain(_shape(updated.slides[0], "TextWorkInfBox"))


def test_opinion_line_breaks_stay_on_their_own_lines(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP縦_230728.pptx")
    fill_evaluation_cover(path, replace(_FIELDS, opinion="1行目\n2行目\n3行目"))
    presentation = Presentation(str(path))
    result = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_Result")
    assert "見解\t：1行目\n2行目\n3行目" in _plain(_shape(result, "TextResultBox"))


def test_reopen_restores_dates_and_multiline_opinion_and_allows_clearing(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP縦_230728.pptx")
    values = replace(_FIELDS, result="合格", opinion="一行目\n二行目")
    fill_evaluation_cover(path, values)
    restored = read_evaluation_cover(path)
    assert restored["createdOn"] == values.created_on
    assert restored["result"] == values.result
    assert restored["opinion"] == values.opinion
    fill_evaluation_cover(path, replace(values, opinion=""))
    assert read_evaluation_cover(path)["opinion"] == ""


def test_fill_cover_keeps_original_bytes_when_equipment_fails_after_staging(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP横_260318.pptx")
    fields = tmp_path / "fields.json"
    fields.write_text(
        json.dumps(
            {
                "account": "北辰テクノロジー株式会社",
                "contact": "粂田 様",
                "project": "【ランプソケット】",
                "edition": "T03",
                "createdOn": "2026/01/22",
                "updatedOn": "2026/01/22",
                "productName": "ランプソケット",
                "productSize": "40×15×15くらい",
                "inspection": "03:外観検査",
                "result": "",
                "opinion": "",
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    original = path.read_bytes()
    xlsm = tmp_path / "broken.xlsm"
    xlsm.write_bytes(b"not a workbook")

    def boom(staged, _xlsm):
        assert staged != path
        assert staged.is_file()
        raise ValueError("equipment failed after cover")

    with patch("smart_report_builder.cli.fill_cover.fill_equipment_slides", side_effect=boom):
        assert (
            main(
                [
                    "fill-cover",
                    str(path),
                    "--fields",
                    str(fields),
                    "--xlsm",
                    str(xlsm),
                ]
            )
            == 1
        )
    assert path.read_bytes() == original

    fixture = _DOCS / "機器リスト.xlsm"
    if fixture.is_file():
        assert main(["fill-cover", str(path), "--fields", str(fields), "--xlsm", str(fixture)]) == 0
        assert path.read_bytes() != original


def test_fill_cover_command_reads_the_fields_file(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP横_260318.pptx")
    fields = tmp_path / "fields.json"
    fields.write_text(
        json.dumps(
            {
                "account": "北辰テクノロジー株式会社",
                "contact": "粂田 様",
                "project": "【ランプソケット】",
                "edition": "T03",
                "createdOn": "2026/01/22",
                "updatedOn": "2026/01/22",
                "productName": "ランプソケット",
                "productSize": "40×15×15くらい",
                "inspection": "03:外観検査",
                "result": "",
                "opinion": "",
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    original = path.read_bytes()
    assert main(["fill-cover", str(path), "--fields", str(fields),
                 "--xlsm", str(tmp_path / "missing.xlsm")]) == 1
    assert path.read_bytes() == original
    assert list(tmp_path.glob("*.pptx")) == [path]
    assert main(["fill-cover", str(path), "--fields", str(fields)]) == 0
    presentation = Presentation(str(path))
    title = _plain(_shape(presentation.slides[0], "TextTitleBox"))
    assert title == "北辰テクノロジー株式会社\n粂田 様\n【ランプソケット】"
    assert "第3版" in "\n".join(
        _plain(shape) for shape in presentation.slides[0].shapes if shape.has_text_frame
    )


def test_fill_cover_rejects_a_deck_without_a_cover(tmp_path):
    presentation = Presentation()
    presentation.slides.add_slide(presentation.slide_layouts[-1])
    path = tmp_path / "blank.pptx"
    presentation.save(str(path))
    try:
        fill_evaluation_cover(path, _FIELDS)
    except ValueError as exc:
        assert "表紙" in str(exc)
    else:
        raise AssertionError("missing cover was accepted")
    assert main(["fill-cover", str(path), "--fields", str(tmp_path / "missing.json")]) == 1


def test_unnamed_shapes_are_found_by_their_text(tmp_path):
    presentation = Presentation()
    blank = presentation.slide_layouts[-1]
    cover = presentation.slides.add_slide(blank)
    _add_lines(cover, ["◯ ◯ ◯株式会社", "◯ ◯様"])
    _add_lines(cover, ["初版作成日：　　最終更新日："])
    edition = _add_lines(cover, [""])
    paragraph = edition.text_frame.paragraphs[0]
    paragraph.clear()
    for piece in ("評価レポート", "第", "1", "版"):
        paragraph.add_run().text = piece
    _add_lines(cover, ["製品名称　:", "製品サイズ　:", "検査項目　:"])
    result = presentation.slides.add_slide(blank)
    _add_lines(result, ["評価結果"])
    _add_lines(result, ["【評価内容】", "製品名称\t:", "見解\t:"])
    path = tmp_path / "unnamed.pptx"
    presentation.save(str(path))

    fill_evaluation_cover(path, _FIELDS)

    saved = Presentation(str(path))
    assert slide_c_name(saved.slides[0]) == "Slide_Title"
    assert "北辰テクノロジー株式会社" in _plain(_shape(saved.slides[0], "TextTitleBox"))
    assert _shape(saved.slides[0], "TextDateBox")
    assert "基板用コネクタ" in _plain(_shape(saved.slides[0], "TextWorkInfBox"))
    assert slide_c_name(saved.slides[1]) == "Slide_Result"
    assert "見解\t：端子の高さは許容内" in _plain(_shape(saved.slides[1], "TextResultBox"))
    assert len([shape for shape in saved.slides[1].shapes if shape.name == "TextResultBox"]) == 1


def _add_lines(slide, lines: list[str]):
    box = slide.shapes.add_textbox(Pt(20), Pt(20), Pt(300), Pt(80))
    frame = box.text_frame
    frame.paragraphs[0].text = lines[0]
    for line in lines[1:]:
        frame.add_paragraph().text = line
    return box


def test_result_box_uses_point_position(tmp_path):
    path = _copy(tmp_path, "評価レポートPPT版_JP縦_230728.pptx")
    fill_evaluation_cover(path, _FIELDS)
    presentation = Presentation(str(path))
    result = next(slide for slide in presentation.slides if slide_c_name(slide) == "Slide_Result")
    box = _shape(result, "TextResultBox")
    assert box.left == Emu(Pt(15))
    assert box.top == Emu(Pt(60))
    assert box.width == Emu(Pt(400))
