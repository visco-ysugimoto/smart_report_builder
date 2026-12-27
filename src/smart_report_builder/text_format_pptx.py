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
