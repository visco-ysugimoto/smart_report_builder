"""表紙と評価結果スライドへ、確認済みの項目を書き込む。

マクロ「タイトルページ自動作成」「評価結果記入」と同じ項目を入れる。
図形は消さない。同名の図形があればその文字だけを替え、評価結果の本文が無いときだけ追加する。
"""

from __future__ import annotations

import json
from copy import deepcopy
from dataclasses import dataclass
from pathlib import Path

from lxml import etree
from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE_TYPE
from pptx.enum.text import MSO_AUTO_SIZE, PP_ALIGN
from pptx.oxml.ns import qn
from pptx.util import Pt

from smart_report_builder.imaging_template import set_slide_c_name, slide_c_name

_BODY_FONT = "Yu Gothic"
_TITLE_FONT_PT = 20
_WORK_FONT_PT = 12


@dataclass(frozen=True)
class CoverFields:
    account: str
    contact: str
    project: str
    edition: str
    created_on: str
    updated_on: str
    product_name: str
    product_size: str
    inspection: str
    result: str
    opinion: str

    @classmethod
    def from_json(cls, path: str | Path) -> CoverFields:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("表紙の項目が読み取れません")

        def text(key: str) -> str:
            value = data.get(key, "")
            if value is None:
                return ""
            return str(value).strip()

        account = text("account")
        contact = text("contact")
        project = text("project")
        if not account or not contact or not project:
            raise ValueError("取引先、担当者、案件名が空です")
        return cls(
            account=account,
            contact=contact,
            project=project,
            edition=_edition_digit(text("edition")),
            created_on=text("createdOn"),
            updated_on=text("updatedOn"),
            product_name=text("productName"),
            product_size=text("productSize"),
            inspection=text("inspection"),
            result=text("result"),
            opinion=text("opinion"),
        )


def read_evaluation_cover(path: Path) -> dict[str, str]:
    """Read back editable fields from an evaluation report written by the builder."""
    presentation = Presentation(str(path))
    title = _find_title_slide(presentation)
    result = _find_result_slide(presentation)
    if title is None or result is None:
        return {}
    body = _shape_named(result, "TextResultBox")
    if body is None:
        return {}
    values = {}
    title_box = _shape_named(title, "TextTitleBox")
    if title_box is not None:
        lines = _plain(title_box).split("\n")
        if len(lines) == 3:
            values.update(account=lines[0], contact=lines[1], project=lines[2].removeprefix("【").removesuffix("】"))
    dates = _shape_named(title, "TextDateBox")
    if dates is not None:
        text = _plain(dates)
        created, _, updated = text.partition("最終更新日：")
        if created.startswith("初版作成日："):
            values["createdOn"] = created.removeprefix("初版作成日：").strip()
        if _:
            values["updatedOn"] = updated.strip()
    work = _shape_named(title, "TextWorkInfBox")
    if work is not None:
        keys = {"製品名称": "productName", "製品サイズ": "productSize", "検査項目": "inspection"}
        for line in _plain(work).splitlines():
            label, sep, value = line.partition("：")
            if sep and label.strip() in keys:
                values[keys[label.strip()]] = value
    text = _plain(body)
    before, sep, opinion = text.partition("見解\t：")
    if sep:
        values["opinion"] = opinion
    _, sep, result_text = before.partition("評価結果\t：")
    if sep:
        values["result"] = result_text.rstrip("\n")
    return values


def fill_evaluation_cover(path: str | Path, fields: CoverFields) -> None:
    """評価レポート pptx の表紙と評価結果を更新して、同じパスへ保存する。"""
    destination = Path(path)
    if not destination.is_file():
        raise ValueError("評価レポートが見つかりません")
    presentation = Presentation(str(destination))
    title_slide = _find_title_slide(presentation)
    if title_slide is None:
        raise ValueError("表紙のスライドが見つかりません")
    result_slide = _find_result_slide(presentation)
    if result_slide is None:
        raise ValueError("評価結果のスライドが見つかりません")

    title = _find_shape(
        title_slide,
        "TextTitleBox",
        lambda text: ("株式会社" in text or "◯" in text)
        and "初版" not in text
        and "製品名称" not in text,
    )
    dates = _find_shape(title_slide, "TextDateBox", lambda text: "初版作成日" in text)
    work = _find_shape(
        title_slide,
        "TextWorkInfBox",
        lambda text: "製品名称" in text and "検査" in text,
    )
    if title is None:
        raise ValueError("表紙の題名が見つかりません")
    if dates is None:
        raise ValueError("作成日の図形が見つかりません")
    if work is None:
        raise ValueError("作業情報の図形が見つかりません")

    title.name = "TextTitleBox"
    dates.name = "TextDateBox"
    work.name = "TextWorkInfBox"
    _set_lines(title, _title_lines(fields))
    _apply_font_size(title, _TITLE_FONT_PT)
    _set_dates(dates, fields.created_on, fields.updated_on)
    _set_edition(title_slide, fields.edition)
    _set_lines(work, _work_lines(fields))
    _apply_font_size(work, _WORK_FONT_PT)
    set_slide_c_name(title_slide, "Slide_Title")

    _fill_result(result_slide, fields)
    set_slide_c_name(result_slide, "Slide_Result")
    presentation.save(str(destination))


def _edition_digit(value: str) -> str:
    digits = "".join(char for char in value if char.isdigit())
    if not digits:
        return "1"
    return digits[-1]


def _title_lines(fields: CoverFields) -> list[str]:
    contact = fields.contact if fields.contact.endswith("様") else f"{fields.contact}様"
    project = fields.project
    if not (project.startswith("【") and project.endswith("】")):
        project = f"【{project}】"
    return [fields.account, contact, project]


def _work_lines(fields: CoverFields) -> list[str]:
    return [
        f"製品名称\t：{fields.product_name}",
        f"製品サイズ\t：{fields.product_size}",
        f"検査項目\t：{fields.inspection}",
    ]


def _result_lines(fields: CoverFields) -> list[str]:
    return [
        "【評価内容】",
        *_work_lines(fields),
        f"評価結果\t：{fields.result}",
        *_opinion_lines(fields.opinion),
    ]


def _opinion_lines(opinion: str) -> list[str]:
    parts = opinion.splitlines()
    if not parts:
        return ["見解\t："]
    return [f"見解\t：{parts[0]}", *parts[1:]]


def _find_title_slide(presentation: Presentation):
    named = _slide_named(presentation, "Slide_Title")
    if named is not None:
        return named
    for slide in presentation.slides:
        if _shape_named(slide, "TextTitleBox") is not None:
            return slide
        if _find_shape(slide, "TextDateBox", lambda text: "初版作成日" in text) is not None:
            return slide
    return None


def _find_result_slide(presentation: Presentation):
    named = _slide_named(presentation, "Slide_Result")
    if named is not None:
        return named
    for slide in presentation.slides:
        for shape in _walk_shapes(slide.shapes):
            if not getattr(shape, "has_text_frame", False):
                continue
            compact = _compact(_plain(shape))
            if compact == "評価結果" or "【評価内容】" in compact:
                return slide
    return None


def _fill_result(slide, fields: CoverFields) -> None:
    body = _shape_named(slide, "TextResultBox")
    created = False
    if body is None:
        for shape in _walk_shapes(slide.shapes):
            if not getattr(shape, "has_text_frame", False):
                continue
            if "【評価内容】" in _compact(_plain(shape)):
                body = shape
                break
    if body is None:
        body = _add_result_box(slide)
        created = True
    body.name = "TextResultBox"
    lines = _result_lines(fields)
    _set_lines(body, lines)
    _align_left(body)
    if created:
        _apply_body_font(body)
        _grow_result_box(body, len(lines))


def _add_result_box(slide):
    box = slide.shapes.add_textbox(Pt(15), Pt(60), Pt(400), Pt(180))
    box.name = "TextResultBox"
    frame = box.text_frame
    frame.word_wrap = True
    frame.auto_size = MSO_AUTO_SIZE.NONE
    return box


def _align_left(shape) -> None:
    body = shape.text_frame._txBody.find(qn("a:bodyPr"))
    if body is not None:
        body.set("anchor", "t")
    for paragraph in shape.text_frame.paragraphs:
        paragraph.alignment = PP_ALIGN.LEFT


def _grow_result_box(shape, line_count: int) -> None:
    needed = Pt(28 + 18 * line_count)
    limit = Pt(480)
    target = needed if needed < limit else limit
    if shape.height < target:
        shape.height = target


def _apply_font_size(shape, size_pt: float) -> None:
    size = Pt(size_pt)
    hundredths = str(int(size_pt * 100))
    for paragraph in shape.text_frame.paragraphs:
        for run in paragraph.runs:
            if not run.text:
                continue
            run.font.size = size
            props = run._r.get_or_add_rPr()
            props.set("sz", hundredths)
        end = paragraph._p.find(qn("a:endParaRPr"))
        if end is not None:
            end.set("sz", hundredths)


def _apply_body_font(shape) -> None:
    for paragraph in shape.text_frame.paragraphs:
        for run in paragraph.runs:
            run.font.size = Pt(12)
            run.font.name = _BODY_FONT
            properties = run._r.get_or_add_rPr()
            for tag in ("a:latin", "a:ea", "a:cs"):
                node = properties.find(qn(tag))
                if node is None:
                    node = etree.SubElement(properties, qn(tag))
                node.set("typeface", _BODY_FONT)


def _set_dates(shape, created_on: str, updated_on: str) -> None:
    paragraphs = list(shape.text_frame.paragraphs)
    if len(paragraphs) >= 2:
        _set_run_line(paragraphs[0], f"初版作成日：{created_on}")
        _set_run_line(paragraphs[1], f"最終更新日：{updated_on}")
        for extra in paragraphs[2:]:
            extra._p.getparent().remove(extra._p)
        return
    _set_run_line(
        paragraphs[0],
        f"初版作成日：{created_on}　　最終更新日：{updated_on}",
    )


def _set_edition(slide, edition: str) -> None:
    box = _shape_named(slide, "TextEditionNoBox")
    if box is not None and getattr(box, "has_text_frame", False):
        paragraphs = list(box.text_frame.paragraphs)
        if paragraphs:
            _set_run_line(paragraphs[0], f"第{edition}版")
    for shape in _walk_shapes(slide.shapes):
        if shape is box or not getattr(shape, "has_text_frame", False):
            continue
        runs = [run for paragraph in shape.text_frame.paragraphs for run in paragraph.runs]
        for index, run in enumerate(runs):
            if run.text.strip() != "第" or index + 2 >= len(runs):
                continue
            if not runs[index + 2].text.strip().startswith("版"):
                continue
            runs[index + 1].text = edition
            return


def _set_lines(shape, lines: list[str]) -> None:
    frame = shape.text_frame
    frame.word_wrap = True
    while len(frame.paragraphs) < len(lines):
        frame._txBody.append(deepcopy(frame.paragraphs[-1]._p))
    paragraphs = list(frame.paragraphs)
    for paragraph, line in zip(paragraphs, lines):
        _set_run_line(paragraph, line)
    for extra in paragraphs[len(lines) :]:
        extra._p.getparent().remove(extra._p)


def _set_run_line(paragraph, text: str) -> None:
    runs = list(paragraph.runs)
    if not runs:
        paragraph.text = text
        return
    runs[0].text = text
    for run in runs[1:]:
        run.text = ""


def _slide_named(presentation: Presentation, name: str):
    for slide in presentation.slides:
        if slide_c_name(slide) == name:
            return slide
    return None


def _shape_named(slide, name: str):
    for shape in _walk_shapes(slide.shapes):
        if shape.name == name:
            return shape
    return None


def _find_shape(slide, name: str, predicate):
    named = _shape_named(slide, name)
    if named is not None:
        return named
    for shape in _walk_shapes(slide.shapes):
        if getattr(shape, "has_text_frame", False) and predicate(_plain(shape)):
            return shape
    return None


def _walk_shapes(shapes):
    for shape in shapes:
        yield shape
        if shape.shape_type == MSO_SHAPE_TYPE.GROUP:
            yield from _walk_shapes(shape.shapes)


def _plain(shape) -> str:
    return "\n".join(
        "".join(run.text for run in paragraph.runs)
        for paragraph in shape.text_frame.paragraphs
    )


def _compact(text: str) -> str:
    return text.replace("\n", "").replace(" ", "").replace("\u3000", "").replace("\t", "")
