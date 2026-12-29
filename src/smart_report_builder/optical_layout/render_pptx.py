"""シーンを python-pptx でスライドに書く。

図の貼り方(依存の追加なし):
  1. 目印・寸法を消した SVG から、Pillow だけで PNG を作る(raster.py)。
  2. その PNG で普通の画像(p:pic)を作る。PowerPoint 2016 より前や LibreOffice は、これを表示する。
  3. SVG をパッケージの部品(image/svg+xml)として加え、画像の a:blip に
     a:extLst/a:ext uri="{96DAC541-7B7A-43D3-8B79-37D633B846F1}"/asvg:svgBlip r:embed="…" を付ける。
     PowerPoint 2016 以降(Microsoft 365)は SVG の方を表示する(「図形に変換」で編集もできる)。
  PowerPoint が自分で SVG を貼ったときと同じ形。

作った図形はすべて名前の先頭が「OL_」。レイアウト図は「OL_layout_<ステージ>」、機器ごとの型番テキストは
「OL_models_<ステージ>」のグループにまとめる。
もう一度実行すると、前に作った OL_ の図形を消してから作り直す(手で足した図形・テンプレートの図形は消さない)。
"""

from __future__ import annotations

import hashlib
import io
import re
import threading
from contextvars import ContextVar
from copy import deepcopy
from functools import wraps
from dataclasses import replace

from lxml import etree
from pptx.dml.color import RGBColor
from pptx.enum.dml import MSO_LINE_DASH_STYLE
from pptx.enum.shapes import MSO_CONNECTOR, MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, MSO_AUTO_SIZE, PP_ALIGN
from pptx.opc.constants import RELATIONSHIP_TYPE as RT
from pptx.opc.package import Part as OpcPart
from pptx.opc.packuri import PackURI
from pptx.oxml.ns import qn
from pptx.util import Pt

from .labels import LABEL_FONT_NAME, text_width
from .library import cropped_svg
from .raster import svg_to_png
from .scene import Box, Line, Pic, Scene, Text

PREFIX = "OL_"
SVG_EXT_URI = "{96DAC541-7B7A-43D3-8B79-37D633B846F1}"
ASVG_NS = "http://schemas.microsoft.com/office/drawing/2016/SVG/main"
R_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
A_NS = "http://schemas.openxmlformats.org/drawingml/2006/main"
PNG_PX_PER_PT = 4.0
LAYOUT_SLIDE_PREFIX = "Slide_CAM_Layout"
LAYOUT_TITLE = "カメラレイアウト"


# ---------------------------------------------------------------- スライドを探す・増やす

def slide_c_name(slide) -> str | None:
    el = slide._element.find(qn("p:cSld"))
    return (el.get("name") or None) if el is not None else None


def set_slide_c_name(slide, name: str) -> None:
    slide._element.find(qn("p:cSld")).set("name", name)


def _on_slide(shape, sw: int, sh: int) -> bool:
    if shape.left is None or shape.top is None:
        return True
    return shape.left < sw and shape.top < sh and shape.left + (shape.width or 0) > 0 and shape.top + (shape.height or 0) > 0


def _plain(shape) -> str:
    return shape.text_frame.text if shape.has_text_frame else ""


def _is_layout_slide(slide) -> bool:
    if (slide_c_name(slide) or "").startswith(LAYOUT_SLIDE_PREFIX):
        return True
    for sh in slide.shapes:
        if sh.has_text_frame and _plain(sh).replace("\n", "").replace(" ", "").startswith(LAYOUT_TITLE):
            return True
    return False


def layout_slides(prs) -> list:
    """カメラレイアウトのスライド(スライド名「Slide_CAM_Layout…」か、題名「カメラレイアウト」)を順に。"""
    return [s for s in prs.slides if _is_layout_slide(s)]


def slide_with_group(prs, group_name: str):
    """前に描いたグループ(OL_layout_<ステージ>)のあるスライド。描き直しで同じスライドを使うため。"""
    for s in prs.slides:
        if any(sh.name == group_name for sh in s.shapes):
            return s
    # レイアウト図のグループだけを削除した場合も、残った型番テキストのグループから探す
    layout_prefix = f"{PREFIX}layout_"
    if group_name.startswith(layout_prefix):
        models_name = f"{PREFIX}models_{group_name[len(layout_prefix):]}"
        for s in prs.slides:
            if any(sh.name == models_name for sh in s.shapes):
                return s
    return None


def unique_layout_name(prs, start: int) -> str:
    names = {slide_c_name(s) for s in prs.slides}
    n = start
    while f"{LAYOUT_SLIDE_PREFIX}{n}" in names:
        n += 1
    return f"{LAYOUT_SLIDE_PREFIX}{n}"


def find_slide(prs, name: str):
    return next((s for s in prs.slides if slide_c_name(s) == name), None)


def duplicate_slide(prs, slide):
    """同じレイアウトでスライドを複製し、元のすぐ後ろに置く。前に作った OL_ の図形はコピーしない。"""
    dest = prs.slides.add_slide(slide.slide_layout)
    for sh in list(dest.shapes):
        sh._element.getparent().remove(sh._element)
    mapping = {}
    for rel in slide.part.rels.values():
        if rel.reltype in (RT.SLIDE_LAYOUT, RT.NOTES_SLIDE):
            continue
        if rel.is_external:
            mapping[rel.rId] = dest.part.rels.get_or_add_ext_rel(rel.reltype, rel.target_ref)
        else:
            mapping[rel.rId] = dest.part.relate_to(rel.target_part, rel.reltype)
    for sh in slide.shapes:
        if (sh.name or "").startswith(PREFIX):
            continue
        el = deepcopy(sh._element)
        for node in el.iter():
            for k, v in list(node.attrib.items()):
                if k.startswith("{%s}" % R_NS) and v in mapping:
                    node.set(k, mapping[v])
        dest.shapes._spTree.append(el)
    lst = prs.slides._sldIdLst
    ids = list(lst)
    src_ix = next(i for i, s in enumerate(prs.slides) if s.slide_id == slide.slide_id)
    el = ids[-1]
    lst.remove(el)
    lst.insert(src_ix + 1, el)
    return dest


def stage_number(name) -> str | None:
    """機器リストの ST 見出し(ST1、ST 2、ステージ3 など)から番号を取り出す。"""
    import unicodedata

    text = unicodedata.normalize("NFKC", str(name or "")).strip()
    match = re.fullmatch(r"(?:ST|ステージ)?\s*(\d+)", text, re.I)
    return match.group(1) if match else None


def set_stage_title(slide, index: int | str, *, duplicated: bool = False) -> None:
    """題名のステージ番号を書き換える。分割された run と書式を保ち、手修正は残す。"""
    from smart_report_builder.slide_metadata import read_metadata, write_metadata

    saved = read_metadata(slide, "stage_title")
    candidates = [
        sh for sh in slide.shapes
        if sh.has_text_frame and not (sh.name or "").startswith(PREFIX)
    ]
    if isinstance(saved, dict):
        current = next((sh for sh in candidates if sh.shape_id == saved.get("shape_id")), None)
        if current is None:
            return
        if current.text_frame.text != saved.get("text"):
            if not duplicated:
                return
        candidates = [current]

    for sh in candidates:
        text = sh.text_frame.text
        if LAYOUT_TITLE not in text:
            continue
        standard = re.fullmatch(
            r"\s*カメラレイアウト\s*(?:[（(]\s*ステージ\s*\d+\s*[）)])?\s*",
            text,
        )
        if not standard:
            # 利用者が書き換えた題名は保持する。
            continue
        changed = False
        for p in sh.text_frame.paragraphs:
            segments: list[list] = [[]]
            for child in p._p:
                if child.tag == qn("a:br"):
                    segments.append([])
                elif child.tag in (qn("a:r"), qn("a:fld")):
                    node = child.find(qn("a:t"))
                    if node is not None:
                        segments[-1].append(node)
            for nodes in segments:
                joined = "".join(node.text or "" for node in nodes)
                match = re.search(r"ステージ\s*(\d+)", joined)
                if not match:
                    continue
                start, end = match.span(1)
                offset = 0
                inserted = False
                for node in nodes:
                    value = node.text or ""
                    left, right = offset, offset + len(value)
                    offset = right
                    if right <= start or left >= end:
                        continue
                    before = value[:max(0, start - left)]
                    after = value[min(len(value), end - left):]
                    node.text = before + ("" if inserted else str(index)) + after
                    inserted = True
                changed = True
                break
            if changed:
                break
        if not changed and text.strip() == LAYOUT_TITLE:
            # 横向きテンプレートの既定題名にはステージ番号がない。
            runs = [r for p in sh.text_frame.paragraphs for r in p.runs]
            if runs:
                runs[-1].text = runs[-1].text.rstrip() + f" (ステージ{index})"
                changed = True
        if changed:
            write_metadata(slide, "stage_title", {
                "shape_id": sh.shape_id,
                "text": sh.text_frame.text,
            })
            return


def clear_generated(slide) -> int:
    n = 0
    for sh in list(slide.shapes):
        if (sh.name or "").startswith(PREFIX):
            sh._element.getparent().remove(sh._element)
            n += 1
    return n


# ---------------------------------------------------------------- 描画範囲

def _shape_wraps(shape) -> bool:
    """テキスト枠が折り返すか。wrap=none のときだけ 1 行のまま右へはみ出す。"""
    try:
        body = shape.text_frame._txBody
        props = body.find(qn("a:bodyPr"))
        wrap = props.get("wrap") if props is not None else None
    except Exception:
        wrap = None
    return wrap != "none"


def _wrapped_row_count(text: str, size: float, inner_w: float) -> int:
    if not text or inner_w <= 8.0 or text_width(text, size) <= inner_w:
        return 1
    rows, cur = 1, ""
    for ch in text:
        trial = cur + ch
        if cur and text_width(trial, size) > inner_w:
            rows += 1
            cur = ch
        else:
            cur = trial
    return rows


def _text_bottom(shape) -> float:
    """テキストの下端の目安(pt)。大きな枠でも、文字の行数から見積もる。"""
    top = shape.top / 12700
    tf = shape.text_frame
    size_sum = 0.0
    inner = max((shape.width or 0) / 12700 - 4.0, 8.0)
    wraps = _shape_wraps(shape)
    for p in tf.paragraphs:
        sz = None
        for r in p.runs:
            if r.font.size:
                sz = r.font.size.pt
        sz = sz or 14.0
        text = "".join(r.text for r in p.runs) or (p.text or "")
        rows = _wrapped_row_count(text, sz, inner) if wraps else 1
        size_sum += rows * sz * 1.25
    bottom_text = top + size_sum + 8
    # 折り返しで枠より下へ出る文字も、図が重ならないよう下端に含める
    if wraps and bottom_text > top + shape.height / 12700:
        return bottom_text
    return min(top + shape.height / 12700, bottom_text)


def detect_area(slide, slide_w: float, slide_h: float) -> tuple[float, float, float, float]:
    """図を描く範囲 (左, 上, 幅, 高さ) を pt で。題名・「単位」の下、<注釈> の上。"""
    sw, sh = int(slide_w * 12700), int(slide_h * 12700)
    top, bottom = 40.0, slide_h - 20
    left, right = 15.0, slide_w - 15
    note = None
    for shp in slide.shapes:
        if not _on_slide(shp, sw, sh) or shp.top is None:
            continue
        if (shp.name or "").startswith(PREFIX):
            continue
        t = shp.top / 12700
        txt = _plain(shp)
        if "注釈" in txt and t > slide_h * 0.4:
            if note is None or t < note.top / 12700:
                note = shp
            continue
        if t < slide_h * 0.45:
            if shp.has_text_frame:
                if not txt.strip():
                    continue          # 空のテキスト枠は無視
                b = _text_bottom(shp)
            else:
                b = t + (shp.height or 0) / 12700
            top = max(top, b)
    if note is not None:
        bottom = note.top / 12700
        left = max(left, note.left / 12700)
        right = min(right, (note.left + note.width) / 12700)
    top += 4
    bottom -= 4
    if bottom - top < 80:
        top = max(40.0, bottom - 80)
    return left, top, right - left, bottom - top


def _run_size(p, default: float = 14.0) -> float:
    for r in p.runs:
        if r.font.size:
            return r.font.size.pt
    return default


def template_obstacles(slide, slide_w: float, slide_h: float) -> list[tuple[float, float, float, float]]:
    """テンプレートの文字・図の範囲 (x0, y0, x1, y1) pt。<注釈> と OL_ の図形と空の枠は除く。
    大きな文字枠(本文のプレースホルダーなど)は、実際の文字の幅と行数から見積もる。"""
    sw, sh = int(slide_w * 12700), int(slide_h * 12700)
    out = []
    for shp in slide.shapes:
        if not _on_slide(shp, sw, sh) or shp.top is None or shp.left is None:
            continue
        if (shp.name or "").startswith(PREFIX):
            continue
        x0, y0 = shp.left / 12700, shp.top / 12700
        x1, y1 = x0 + (shp.width or 0) / 12700, y0 + (shp.height or 0) / 12700
        txt = _plain(shp)
        if "注釈" in txt and y0 > slide_h * 0.4:
            continue
        if shp.has_text_frame:
            if not txt.strip():
                continue
            if (x1 - x0) > slide_w * 0.3:          # 大きな枠: 左寄せの文字として幅を見積もる
                tf = shp.text_frame
                ins = (tf.margin_left or 0) / 12700
                wmax = 0.0
                for p in tf.paragraphs:
                    t = "".join(r.text for r in p.runs)
                    if (shp.name or "") == "カメラ視野情報" and "\t" in t:
                        from .camera_info import info_layout_text

                        # 表示上の「：」を揃えても、従来のレイアウト計算を保つ
                        t = info_layout_text(t)
                    if t.strip():
                        wmax = max(wmax, text_width(t, _run_size(p)))
                text_right = x0 + ins + wmax * 1.06 + 4.0
                inner = max((x1 - x0) - 2.0 * ins, 8.0)
                # 左寄せの本文は文字幅まで障害物を縮める。折り返さず枠より長い行だけ右へ広げる
                if _shape_wraps(shp) and wmax > inner:
                    x1 = x1
                else:
                    x1 = max(text_right, x0 + 20.0)
            y1 = _text_bottom(shp)
        out.append((x0, y0, x1, y1))
    return out


def _info_origin(slide) -> tuple[float, float] | None:
    """カメラ視野情報の左上(pt)。題名の帯の判定から外すために使う。"""
    for shp in slide.shapes:
        if (shp.name or "") == "カメラ視野情報" and shp.left is not None and shp.top is not None:
            return shp.left / 12700, shp.top / 12700
    return None


def layout_region(slide, slide_w: float, slide_h: float):
    """(範囲, 避ける文字, 並べ方)。
    縦向きのスライド: 左右・下端(<注釈> の上)は detect_area。上端は題名の帯の下にし、
    視野情報などの文字は障害物で渡す("portrait")。障害物が無いときは従来どおり "stack"。
    横向きのスライド: 題名の下から <注釈> の上までの広い範囲を使い、本文などの文字は避けて左右の列に並べる("columns")。"""
    if slide_w <= slide_h:
        # 縦向き: 左右・下端(<注釈> の上)は detect_area。上端は題名の帯の下にして、視野情報などの文字は障害物で渡す。
        # scene 側("portrait")で「文字の下の全幅に上下に並べる」と「文字の横の右列に置く」を比べて大きい方を使う。
        L, _, W, H0 = detect_area(slide, slide_w, slide_h)
        _, T0, _, _ = detect_area(slide, slide_w, slide_h)
        bottom = T0 + H0
        obst = template_obstacles(slide, slide_w, slide_h)
        band = slide_h * 0.12
        top = 40.0
        info_origin = _info_origin(slide)
        for (x0, y0, x1, y1) in obst:
            if (x0, y0) == info_origin:
                continue
            if y0 < band and (y1 - y0) <= band:
                top = max(top, y1)
        top += 4
        if bottom - top < 80:
            return detect_area(slide, slide_w, slide_h), [], "stack"
        # 題名の帯の文字(「単位」など)も渡す: 図の上端のはみ出し(ケーブルなど)を重ねないため
        return (L, top, W, bottom - top), [o for o in obst if o[1] < bottom and o[3] > 0], "portrait"
    L, _, W, _ = detect_area(slide, slide_w, slide_h)
    obst = template_obstacles(slide, slide_w, slide_h)
    # 題名の帯 = 上端 12% から始まる「背の低い」文字(題名・単位など)だけ。
    # 視野情報のように上端付近から始まる背の高い本文は帯に含めず、左列の障害物として避ける
    # (含めると描画域の上端がその下端まで下がり、図が下に小さく押し込まれる)。
    band = slide_h * 0.12
    top = 40.0
    info_origin = _info_origin(slide)
    for (x0, y0, x1, y1) in obst:
        if (x0, y0) == info_origin:
            continue
        if y0 < band and (y1 - y0) <= band:
            top = max(top, y1)
    top += 4
    # 下端: <注釈> が描画域のほぼ全幅(7 割以上)なら、その上で切る(従来どおり)。
    # 注釈を左の列の幅に縮めたテンプレートでは、下端はフッタ手前(slide_h - 50)にし、注釈は障害物として渡す。
    # 列ごとの下端は scene 側で「その列に横で重なる障害物(注釈など)の上端 − 4」に決める(scene._free_bottom)。
    bottom = slide_h - 50.0
    for shp in slide.shapes:
        if not getattr(shp, "has_text_frame", False) or shp.top is None or shp.left is None:
            continue
        t = shp.top / 12700.0
        if "注釈" in _plain(shp) and t > slide_h * 0.4:
            x0 = shp.left / 12700.0
            x1 = x0 + (shp.width or 0) / 12700.0
            full_l = max(15.0, min(L, x0))                  # 左右の幅は注釈の左端を基準に左右対称
            full_w = slide_w - 2 * full_l
            if (x1 - x0) >= full_w * 0.7:
                bottom = min(bottom, t - 4)
            else:
                # detect_area は注釈の幅で左右を切るので、注釈が細いときはスライド幅(左右対称の余白)に戻す
                L, W = full_l, full_w
                obst.append((x0, t, x1, t + (shp.height or 0) / 12700.0))
    return (L, top, W, bottom - top), [o for o in obst if o[3] > top], "columns"


def uses_portrait_right_angle(stage, slide_w: float, slide_h: float) -> bool:
    views = list(stage.views or ["front"])
    if slide_h <= slide_w:
        return False
    if stage.pattern == "直角":
        return "front" in views and ("top" in views or "rear" in views)
    return ((stage.pattern or "並列") in ("並列", "対向(上下)", "対向(左右)", "V字")
            and any(v in views for v in ("front", "top", "rear")))


def move_portrait_template_samples(slide, slide_w: float, slide_h: float, stage) -> bool:
    """カメラ情報に重なる縦型テンプレートの見本を、削除せずスライド外へ移す。"""
    if slide is None or not uses_portrait_right_angle(stage, slide_w, slide_h):
        return False
    info = next((s for s in slide.shapes if (s.name or "") == "カメラ視野情報"), None)
    if info is None or info.left is None or info.top is None:
        return False
    ib = (info.left, info.top, info.left + (info.width or 0), info.top + (info.height or 0))
    # 視野情報を左上へ寄せた後も、従来の位置で重なっていた見本は移す。
    legacy_l, legacy_t = max(int(info.left), int(Pt(37))), max(int(info.top), int(Pt(89)))
    legacy = (legacy_l, legacy_t, legacy_l + (info.width or 0), legacy_t + (info.height or 0))
    moved = False
    for shp in list(slide.shapes):
        if shp.left is None or shp.top is None:
            continue
        is_label = ((shp.name or "") == "テキスト ボックス 43" and _plain(shp).strip() == "側面図"
                    and shp.left < Pt(20))
        is_group = ((shp.name or "") == "グループ化 6177" and shp._element.tag == qn("p:grpSp")
                    and shp.left < Pt(20))
        if not (is_label or is_group):
            continue
        if not any(shp.left < b[2] and b[0] < shp.left + (shp.width or 0)
                   and shp.top < b[3] and b[1] < shp.top + (shp.height or 0)
                   for b in (ib, legacy)):
            continue
        right = max([int(Pt(slide_w))] + [
            int(s.left + (s.width or 0)) for s in slide.shapes if s.left is not None
        ])
        shp.left = right + int(Pt(20))
        moved = True
    return moved


def right_angle_region(slide, slide_w: float, slide_h: float, area, obst, arr):
    """直角配置では、題名の帯の直下から使う。右上の「単位」などの文字は障害物として避ける。"""
    if slide is None or arr != "columns":
        return area, obst
    L, T, W, H = area
    header = 0.0
    inherited = []
    try:
        layout = slide.slide_layout
        containers = [layout.slide_master, layout]
    except (AttributeError, KeyError):
        return area, obst
    for container in containers:
        for shp in container.shapes:
            if shp.top is None or shp.left is None or shp.is_placeholder:
                continue
            x0, y0 = shp.left / 12700.0, shp.top / 12700.0
            x1 = x0 + (shp.width or 0) / 12700.0
            y1 = y0 + (shp.height or 0) / 12700.0
            if x1 <= x0 or y1 <= y0:
                continue
            if y0 <= 4.0 and y1 <= slide_h * 0.2:
                header = max(header, y1)
            else:
                inherited.append((x0, y0, x1, y1))
    if header <= 0.0:
        return area, obst
    all_obst = template_obstacles(slide, slide_w, slide_h)
    band = slide_h * 0.12
    for o in all_obst:
        # 題名の帯から始まる文字は、帯の一部として下端を決める
        if o[1] < header and o[3] - o[1] <= band:
            header = max(header, o[3])
    top = header + 4.0
    if top >= T - 1.0:
        return area, obst
    bottom = T + H
    expanded = list(obst)
    for o in all_obst + inherited:
        if o[3] > top and o[1] < T and tuple(o) not in [tuple(e) for e in expanded]:
            expanded.append(o)
    return (L, top, W, bottom - top), expanded


# ---------------------------------------------------------------- 図形を書く

class _SvgParts:
    """同じ SVG はパッケージに 1 回だけ入れる。"""

    def __init__(self, prs):
        self.prs = prs
        self.cache: dict[str, OpcPart] = {}

    def get(self, svg: str) -> OpcPart:
        key = hashlib.sha1(svg.encode("utf-8")).hexdigest()
        if key not in self.cache:
            pkg = self.prs.part.package
            name = pkg.next_partname("/ppt/media/image%d.svg")
            self.cache[key] = OpcPart(PackURI(str(name)), "image/svg+xml", pkg, svg.encode("utf-8"))
        return self.cache[key]


_PNG_CACHE: dict[str, bytes] = {}


def _svg_for(pic: Pic) -> str:
    return cropped_svg(pic.part, pic.crop) if pic.crop else pic.part.clean_svg


def _png_for(pic: Pic) -> bytes:
    """PNG の代わりの画像。svg_cache に同じ名前の PNG があっても、目印が写っているので使わず、SVG から作る。"""
    svg = _svg_for(pic)
    key = hashlib.sha1(svg.encode("utf-8")).hexdigest()
    if key not in _PNG_CACHE:
        x0, y0, x1, y1 = pic.crop or (0.0, 0.0, pic.part.w, pic.part.h)
        buf = io.BytesIO()
        svg_to_png(svg, x1 - x0, y1 - y0, PNG_PX_PER_PT).save(buf, format="PNG")
        _PNG_CACHE[key] = buf.getvalue()
    return _PNG_CACHE[key]


def _rgb(c) -> RGBColor:
    return RGBColor(*c)


def _add_pic(shapes, slide, svgs: _SvgParts, p: Pic):
    pic = shapes.add_picture(io.BytesIO(_png_for(p)), Pt(p.cx - p.w / 2), Pt(p.cy - p.h / 2), Pt(p.w), Pt(p.h))
    part = svgs.get(_svg_for(p))
    rid = slide.part.relate_to(part, RT.IMAGE)
    blip = pic._element.find(".//" + qn("a:blip"))
    ext_lst = blip.find(qn("a:extLst"))
    if ext_lst is None:
        ext_lst = etree.SubElement(blip, qn("a:extLst"))
    ext = etree.SubElement(ext_lst, qn("a:ext"), uri=SVG_EXT_URI)
    svg_blip = etree.SubElement(ext, "{%s}svgBlip" % ASVG_NS, nsmap={"asvg": ASVG_NS})
    svg_blip.set("{%s}embed" % R_NS, rid)
    pic.rotation = p.rot
    if p.flip:
        xfrm = pic._element.spPr.find(qn("a:xfrm"))
        if xfrm is not None:
            xfrm.set("flipH", "1")
    pic.name = p.name
    return pic


def _add_box(shapes, b: Box):
    shp = shapes.add_shape(MSO_SHAPE.OVAL if b.ellipse else MSO_SHAPE.RECTANGLE, Pt(b.x), Pt(b.y), Pt(max(b.w, 0.5)),
                           Pt(max(b.h, 0.5)))
    shp.fill.solid()
    shp.fill.fore_color.rgb = _rgb(b.fill)
    if b.transparency:
        _set_alpha(shp._element.spPr.find(qn("a:solidFill")), b.transparency)
    shp.line.color.rgb = _rgb(b.line)
    shp.line.width = Pt(0.5)
    shp.shadow.inherit = False
    _no_effects(shp)
    if shp.has_text_frame:
        shp.text_frame.text = ""
    shp.name = b.name
    return shp


def _set_alpha(solid_fill, transparency: float) -> None:
    if solid_fill is None:
        return
    clr = solid_fill[0]
    a = etree.SubElement(clr, qn("a:alpha"))
    a.set("val", str(int(round((1 - transparency) * 100000))))


def _add_line(shapes, ln: Line):
    c = shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Pt(ln.x1), Pt(ln.y1), Pt(ln.x2), Pt(ln.y2))
    c.line.color.rgb = _rgb(ln.color)
    c.line.width = Pt(ln.width)
    if ln.dash:
        c.line.dash_style = MSO_LINE_DASH_STYLE.DASH
    lnel = c._element.spPr.find(qn("a:ln"))
    if ln.arrows:
        for tag in ("a:headEnd", "a:tailEnd"):
            e = etree.SubElement(lnel, qn(tag))
            e.set("type", "triangle")
            e.set("w", "sm")
            e.set("len", "sm")
    _no_effects(c)
    c.name = ln.name
    return c


def _no_effects(shape) -> None:
    """テーマの効果(影など)を使わない: 空の a:effectLst を置き、p:style の effectRef を 0 にする。
    python-pptx のコネクタは p:style に effectRef idx="1" を持ち、テーマによっては影が付くため。"""
    spPr = shape._element.spPr
    if spPr.find(qn("a:effectLst")) is None:
        eff = etree.Element(qn("a:effectLst"))
        ln = spPr.find(qn("a:ln"))
        if ln is not None:
            ln.addnext(eff)
        else:
            spPr.append(eff)
    style = shape._element.find(qn("p:style"))
    if style is not None:
        ref = style.find(qn("a:effectRef"))
        if ref is not None:
            ref.set("idx", "0")


def _add_text(shapes, t: Text):
    tb = shapes.add_textbox(Pt(t.x), Pt(t.y), Pt(t.w), Pt(t.h))
    tf = tb.text_frame
    tf.word_wrap = bool(t.wrap)
    tf.auto_size = MSO_AUTO_SIZE.NONE
    tf.margin_left = tf.margin_right = Pt(1)
    tf.margin_top = tf.margin_bottom = Pt(0)
    tf.vertical_anchor = MSO_ANCHOR.TOP if t.wrap else MSO_ANCHOR.MIDDLE
    for i, line in enumerate(t.text.split("\n")):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = {1: PP_ALIGN.LEFT, 2: PP_ALIGN.CENTER, 3: PP_ALIGN.RIGHT}[t.align]
        r = p.add_run()
        r.text = line
        r.font.size = Pt(t.size)
        r.font.color.rgb = _rgb(t.color)
        r.font.name = LABEL_FONT_NAME
        rpr = r._r.get_or_add_rPr()
        ea = rpr.find(qn("a:ea"))
        if ea is None:
            ea = etree.SubElement(rpr, qn("a:ea"))
        ea.set("typeface", LABEL_FONT_NAME)
    if t.fill:
        tb.fill.solid()
        tb.fill.fore_color.rgb = _rgb(t.fill)
        if t.fill_transparency:
            _set_alpha(tb._element.spPr.find(qn("a:solidFill")), t.fill_transparency)
    if t.rot:
        tb.rotation = t.rot
    tb.name = t.name
    return tb


def _add_model_texts(shapes, t: Text, used: set[str]) -> None:
    """型番一覧を機器ごとのテキストボックスに分ける。PowerPoint の既定の行送りは文字サイズの 1.2 倍。"""
    if t.rot or not t.wrap:
        _add_text(shapes, t)
        return
    line_h = t.size * 1.2
    row = 0
    for i, line in enumerate(t.text.split("\n"), 1):
        rows = _wrapped_row_count(line, t.size, t.w - 2.0)
        m = re.match(r"^([^:：\s]+)[:：]", line)
        if m and not line.startswith("…"):
            base = f"{PREFIX}model_{m.group(1)}"
        else:
            base = f"{PREFIX}model_note_{i}"
        name = base
        n = 2
        while name in used:
            name = f"{base}_{n}"
            n += 1
        used.add(name)
        y = t.y + row * line_h
        _add_text(shapes, replace(t, name=name, text=line, y=y, h=rows * line_h))
        row += rows


_deferred_groups: ContextVar[dict | None] = ContextVar("srb_deferred_groups", default=None)
_group_hook_lock = threading.Lock()
_group_hook_installed = False


def _defer_group_extents(function):
    """図形を追加するたびの再計算を省き、グループごとに最後に一度だけ求める。"""

    @wraps(function)
    def wrapper(*args, **kwargs):
        global _group_hook_installed
        from pptx.shapes.shapetree import GroupShapes

        with _group_hook_lock:
            if not _group_hook_installed:
                original = GroupShapes._recalculate_extents

                def recalculate(self):
                    pending = _deferred_groups.get()
                    if pending is None:
                        return original(self)
                    pending[self._grpSp] = self

                GroupShapes._recalculate_extents = recalculate
                _group_hook_installed = True

        pending: dict = {}
        token = _deferred_groups.set(pending)
        try:
            return function(*args, **kwargs)
        finally:
            _deferred_groups.reset(token)
            for group in pending:
                group.recalculate_extents()

    return wrapper


@_defer_group_extents
def write_scene(prs, slide, scene: Scene, svgs: _SvgParts | None = None) -> None:
    """シーンをスライドに書く。前に作った OL_ の図形は先に消す。"""
    clear_generated(slide)
    svgs = svgs or _SvgParts(prs)
    grp = slide.shapes.add_group_shape()
    grp.name = f"{PREFIX}layout_{scene.stage}"
    models = []
    for it in scene.items:
        if isinstance(it, Pic):
            _add_pic(grp.shapes, slide, svgs, it)
        elif isinstance(it, Box):
            _add_box(grp.shapes, it)
        elif isinstance(it, Line):
            _add_line(grp.shapes, it)
        elif isinstance(it, Text):
            if it.kind == "settings":
                models.append(it)
            else:
                _add_text(grp.shapes, it)
    if models:
        model_grp = slide.shapes.add_group_shape()
        model_grp.name = f"{PREFIX}models_{scene.stage}"
        used: set[str] = set()
        for it in models:
            _add_model_texts(model_grp.shapes, it, used)
