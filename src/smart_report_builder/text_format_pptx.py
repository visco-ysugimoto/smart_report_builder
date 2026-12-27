"""確定した文字書式と改行を、編集可能な PowerPoint の文字として書く。"""

from __future__ import annotations

from lxml import etree
from pptx.dml.color import RGBColor
from pptx.enum.text import MSO_ANCHOR, MSO_AUTO_SIZE, PP_ALIGN
from pptx.oxml.ns import qn
from pptx.util import Pt

_NS = "urn:smart-report-builder:text-format"
_URI = "{6C1F6A54-8E0B-4D7A-9B55-2E7A4C9D1501}"
_ALIGN = {
    "left": PP_ALIGN.LEFT,
    "center": PP_ALIGN.CENTER,
    "right": PP_ALIGN.RIGHT,
    "justify": PP_ALIGN.JUSTIFY,
}


def restore_title(shape) -> bool:
    """以前の保存で変更したテンプレートのタイトルを、元の書式へ戻す。"""
    sp = shape._element
    ext_list = sp.find(qn("p:extLst"))
    if ext_list is None:
        return False
    for ext in list(ext_list):
        if ext.get("uri") != _URI:
            continue
        saved = ext.find(f"{{{_NS}}}original")
        if saved is None:
            continue
        for child in list(saved):
            tag = child.tag
            current = sp.find(tag)
            restored = child
            saved.remove(restored)
            if current is not None:
                sp.replace(current, restored)
            elif tag == qn("p:spPr"):
                nv = sp.find(qn("p:nvSpPr"))
                nv.addnext(restored)
            else:
                ext_list.addprevious(restored)
        ext_list.remove(ext)
        if len(ext_list) == 0:
            sp.remove(ext_list)
        return True
    return False


def save_title(shape) -> None:
    sp = shape._element
    ext_list = sp.find(qn("p:extLst"))
    if ext_list is None:
        ext_list = etree.SubElement(sp, qn("p:extLst"))
    ext = etree.SubElement(ext_list, qn("p:ext"))
    ext.set("uri", _URI)
    saved = etree.SubElement(ext, f"{{{_NS}}}original", nsmap={"srb": _NS})
    from copy import deepcopy

    for tag in ("p:spPr", "p:txBody"):
        node = sp.find(qn(tag))
        if node is not None:
            saved.append(deepcopy(node))


def write_formatted(shape, fmt: dict) -> None:
    from smart_report_builder.pptx_writer import _apply_font

    frame = shape.text_frame
    frame.clear()
    # テンプレートの段落に残る書式や終端要素を取り除き、共通の計算結果だけを書く。
    for paragraph in list(frame._txBody.findall(qn("a:p"))):
        frame._txBody.remove(paragraph)
    frame._txBody.append(etree.Element(qn("a:p")))
    # 改行位置は共通の配置計算で確定済み。PowerPoint 側で追加の折り返しをしない。
    frame.word_wrap = False
    frame.auto_size = MSO_AUTO_SIZE.NONE
    anchor = fmt.get("anchor", "top")
    frame.vertical_anchor = {
        "top": MSO_ANCHOR.TOP,
        "middle": MSO_ANCHOR.MIDDLE,
        "bottom": MSO_ANCHOR.BOTTOM,
    }.get(anchor, MSO_ANCHOR.TOP)
    left, top, right, bottom = fmt["padding"]
    frame.margin_left = Pt(left)
    frame.margin_top = Pt(top)
    frame.margin_right = Pt(right)
    frame.margin_bottom = Pt(bottom)
    body = frame._txBody.find(qn("a:bodyPr"))
    body.set("horzOverflow", "overflow")
    body.set("vertOverflow", "overflow")
    body.set("vert", "horz")

    color = str(fmt.get("color") or "#000000").lstrip("#")
    rgb = None
    if len(color) == 6:
        try:
            rgb = RGBColor.from_string(color)
        except ValueError:
            rgb = None
    size = float(fmt["fontPt"])
    line_height = size * float(fmt["lineSpacing"])

    def properties(node):
        node.set("lang", "ja-JP")
        node.set("altLang", "en-US")
        node.set("kern", "0")
        node.set("spc", "0")

    for index, lines in enumerate(fmt["paragraphs"]):
        paragraph = frame.paragraphs[0] if index == 0 else frame.add_paragraph()
        paragraph.alignment = _ALIGN.get(fmt.get("align", "left"), PP_ALIGN.LEFT)
        paragraph.line_spacing = Pt(line_height)
        paragraph.space_before = Pt(0)
        paragraph.space_after = Pt(0)
        ppr = paragraph._p.get_or_add_pPr()
        ppr.set("marL", "0")
        ppr.set("indent", "0")
        ppr.set("eaLnBrk", "1")
        ppr.set("hangingPunct", "0")
        ppr.set("fontAlgn", "ctr")
        etree.SubElement(ppr, qn("a:buNone"))
        for line_index, line in enumerate(lines):
            if line_index:
                br = etree.SubElement(paragraph._p, qn("a:br"))
                rpr = etree.SubElement(br, qn("a:rPr"))
                rpr.set("sz", str(int(round(size * 100))))
                properties(rpr)
            run = paragraph.add_run()
            run.text = line
            _apply_font(run, fmt["font"], size, color=rgb)
            run.font.bold = bool(fmt["bold"])
            properties(run._r.get_or_add_rPr())
        end = etree.SubElement(paragraph._p, qn("a:endParaRPr"))
        end.set("sz", str(int(round(size * 100))))
        properties(end)


def write_template_title(shape, fmt: dict) -> None:
    """テンプレートの継承書式を残し、利用者が指定した書式だけを上書きする。"""
    from copy import deepcopy

    overrides = set(fmt["templateTitle"].get("overrides", []))
    frame = shape.text_frame
    body = frame._txBody
    original = body.find(qn("a:p"))
    original_ppr = original.find(qn("a:pPr")) if original is not None else None
    original_end = original.find(qn("a:endParaRPr")) if original is not None else None
    original_rpr = None
    if original is not None:
        run = original.find(qn("a:r"))
        if run is not None:
            original_rpr = run.find(qn("a:rPr"))

    original_ppr = deepcopy(original_ppr) if original_ppr is not None else None
    original_end = deepcopy(original_end) if original_end is not None else None
    original_rpr = deepcopy(original_rpr) if original_rpr is not None else None

    if "padding" in overrides:
        left, top, right, bottom = fmt["padding"]
        frame.margin_left = Pt(left)
        frame.margin_top = Pt(top)
        frame.margin_right = Pt(right)
        frame.margin_bottom = Pt(bottom)
    if overrides.intersection({"rect", "height", "heightMode"}):
        frame.word_wrap = bool(fmt["templateTitle"].get("wrap", True))
        frame.auto_size = MSO_AUTO_SIZE.NONE

    props = body.find(qn("a:bodyPr"))
    if props is not None:
        props.set("horzOverflow", "overflow")
        props.set("vertOverflow", "overflow")

    for paragraph in list(body.findall(qn("a:p"))):
        body.remove(paragraph)

    for lines in fmt["paragraphs"]:
        p = etree.SubElement(body, qn("a:p"))
        if original_ppr is not None:
            p.append(deepcopy(original_ppr))
        from pptx.text.text import _Paragraph

        paragraph = _Paragraph(p, frame)
        if "align" in overrides:
            paragraph.alignment = _ALIGN.get(fmt.get("align", "left"), PP_ALIGN.LEFT)
        if "lineSpacing" in overrides:
            paragraph.line_spacing = Pt(float(fmt["fontPt"]) * float(fmt["lineSpacing"]))
        for index, line in enumerate(lines):
            if index:
                br = etree.SubElement(p, qn("a:br"))
                if original_rpr is not None:
                    br.append(deepcopy(original_rpr))
            r = etree.SubElement(p, qn("a:r"))
            if original_rpr is not None:
                r.append(deepcopy(original_rpr))
            t = etree.SubElement(r, qn("a:t"))
            t.text = line
        if original_end is not None:
            p.append(deepcopy(original_end))

    from pptx.text.text import _Run

    for p in body.findall(qn("a:p")):
        for r in p.findall(qn("a:r")):
            run = _Run(r, frame)
            if "fontPt" in overrides:
                run.font.size = Pt(float(fmt["fontPt"]))
            if "bold" in overrides:
                run.font.bold = bool(fmt["bold"])
            if "color" in overrides:
                run.font.color.rgb = RGBColor.from_string(str(fmt["color"]).lstrip("#"))
            if "font" in overrides:
                run.font.name = fmt["font"]
                rpr = run._r.get_or_add_rPr()
                ea = rpr.find(qn("a:ea"))
                if ea is None:
                    ea = etree.Element(qn("a:ea"))
                    latin = rpr.find(qn("a:latin"))
                    latin.addnext(ea)
                ea.set("typeface", fmt["font"])
        # 改行にも同じ文字サイズを適用する。
        runs = p.findall(qn("a:r"))
        if runs:
            rpr = runs[0].find(qn("a:rPr"))
            for br in p.findall(qn("a:br")):
                old = br.find(qn("a:rPr"))
                if old is not None:
                    br.remove(old)
                if rpr is not None:
                    br.insert(0, deepcopy(rpr))
            end = p.find(qn("a:endParaRPr"))
            if end is not None and "fontPt" in overrides:
                end.set("sz", str(int(round(float(fmt["fontPt"]) * 100))))
