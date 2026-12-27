"""カメラレイアウトスライド左上の視野情報(検査視野・分解能など)を埋める。

データは機器リスト xlsm の「カメラ視野と分解能」(Slide_FOV と同じ表)から取る。
コンテンツプレースホルダは空にすると「大見出し」が出るため削除し、
左揃えの通常テキストボックス「カメラ視野情報」へ書く。
"""

from __future__ import annotations

import math
import os
import re
from functools import lru_cache
from pathlib import Path

from lxml import etree
from pptx.oxml.ns import qn
from pptx.util import Pt

from .model import Camera

_FOV_SPLIT = re.compile(r"\s*[×xX*]\s*")
_MM_TAIL = re.compile(r"\s*mm\s*$", re.I)
INFO_SHAPE_NAME = "カメラ視野情報"
_INFO_WIDTH_PT = 300.0
_INFO_FONT_PT = 11.0
_FOV_CACHE: dict[tuple[str, int], dict[str, dict[str, str]]] = {}


def load_fov_by_cam(xlsm_path: str | Path | None) -> dict[str, dict[str, str]]:
    """xlsm から Cam 番号 → FOV 行。パスが無い・読めないときは空。

    同じパス・同じ mtime ならプロセス内キャッシュを返す（プレビュー連打向け）。
    """
    if not xlsm_path:
        return {}
    path = Path(xlsm_path)
    if not path.is_file():
        return {}
    try:
        key = (str(path.resolve()), path.stat().st_mtime_ns)
    except OSError:
        return {}
    cached = _FOV_CACHE.get(key)
    if cached is not None:
        return cached
    try:
        from smart_report_builder.equipment_slides import read_camera_fov
    except Exception:
        return {}
    try:
        items = read_camera_fov(path)
    except ValueError:
        # 対象シートのないブックも、ファイルが変わるまでは読み直さない。
        items = []
    except Exception:
        return {}
    out: dict[str, dict[str, str]] = {}
    for item in items:
        cam_id = _normalize_cam_id(item.get("cam", ""))
        if cam_id and cam_id not in out:
            out[cam_id] = item
    # 同一パスの古い mtime エントリは捨てる
    stale = [entry for entry in _FOV_CACHE if entry[0] == key[0] and entry != key]
    for entry in stale:
        _FOV_CACHE.pop(entry, None)
    _FOV_CACHE[key] = out
    return out


def format_camera_info_text(cameras: list[Camera], fov_by_cam: dict[str, dict[str, str]] | None) -> str:
    """ステージ内カメラごとの視野ブロック。検査項目は空行のまま。"""
    if not cameras:
        return ""
    fov_by_cam = fov_by_cam or {}
    blocks: list[str] = []
    for cam in cameras:
        fov = fov_by_cam.get(_normalize_cam_id(cam.id), {})
        num = _camera_number(cam.id)
        cam_name = (fov.get("camera") or cam.camera_model or "").strip()
        mag = (fov.get("mag") or "").strip()
        if mag:
            lens = f"{mag}倍テレセントリックレンズ"
        else:
            lens = (cam.lens_model or "").strip()
        fov_disp = _format_fov_display(fov.get("fov", ""))
        res = (fov.get("resolution") or "").strip()
        fov_line = f"検査視野： {fov_disp}" if fov_disp else "検査視野："
        res_line = f"分解能　： {res} μm/pix" if res else "分解能　："
        blocks.append(
            "\n".join(
                [
                    f"カメラ{num}　：{cam_name}",
                    f"レンズ{num}　：{lens}",
                    fov_line,
                    res_line,
                    "検査項目：",
                ]
            )
        )
    return "\n\n".join(blocks)


def find_layout_info_shape(slide):
    """視野情報の書き込み先(専用テキストボックス)。"""
    return next((shape for shape in slide.shapes if (shape.name or "") == INFO_SHAPE_NAME), None)


def fill_layout_info_text(slide, text: str) -> bool:
    """視野情報を左揃えの通常テキストボックスへ書く。プレースホルダは削除する。"""
    if not text:
        return False
    lines = text.split("\n")
    left, top, width = _info_geometry(slide)
    _remove_content_placeholders(slide)

    box = next((shape for shape in slide.shapes if (shape.name or "") == INFO_SHAPE_NAME), None)
    # 行間を詰めて高さを抑え、対向(上下)など縦長配置の描画領域を残す
    height = int(Pt(max(40.0, len(lines) * (_INFO_FONT_PT * 1.2) + 6)))
    width = min(width, int(Pt(_INFO_WIDTH_PT)))
    if box is None:
        box = slide.shapes.add_textbox(left, top, width, height)
        box.name = INFO_SHAPE_NAME
    else:
        box.left = left
        box.top = top
        box.width = width
        box.height = height

    _write_plain_lines(box, lines, _INFO_FONT_PT)
    return True


def _info_geometry(slide) -> tuple[int, int, int]:
    """既存の情報枠 or コンテンツプレースホルダの位置を使う。"""
    named = next((shape for shape in slide.shapes if (shape.name or "") == INFO_SHAPE_NAME), None)
    if named is not None and named.left is not None:
        return int(named.left), int(named.top), min(int(named.width), int(Pt(_INFO_WIDTH_PT)))
    for shape in slide.shapes:
        if not getattr(shape, "has_text_frame", False):
            continue
        text = (shape.text_frame.text or "").replace(" ", "").replace("\u3000", "")
        if "検査視野" in text and shape.left is not None:
            return int(shape.left), int(shape.top), min(int(shape.width), int(Pt(_INFO_WIDTH_PT)))
        if getattr(shape, "is_placeholder", False):
            try:
                if shape.placeholder_format.idx == 1 and shape.left is not None:
                    return int(shape.left), int(shape.top), min(int(shape.width), int(Pt(_INFO_WIDTH_PT)))
            except Exception:
                pass
    return int(Pt(37)), int(Pt(89)), int(Pt(_INFO_WIDTH_PT))


def _remove_content_placeholders(slide) -> None:
    """空のコンテンツプレースホルダは「大見出し」と表示されるため取り除く。"""
    for shape in list(slide.shapes):
        if (shape.name or "") == INFO_SHAPE_NAME:
            continue
        if not getattr(shape, "is_placeholder", False):
            # 旧テンプレの「検査視野」枠も残すと二重表示になるので消す
            if getattr(shape, "has_text_frame", False):
                text = (shape.text_frame.text or "").replace(" ", "").replace("\u3000", "")
                if "検査視野" in text and "分解能" in text:
                    _delete_shape(shape)
            continue
        try:
            if shape.placeholder_format.idx == 1:
                _delete_shape(shape)
        except Exception:
            continue


def _delete_shape(shape) -> None:
    element = shape._element
    parent = element.getparent()
    if parent is not None:
        parent.remove(element)


_INFO_LINE = re.compile(r"^(カメラ[^：\s]*|レンズ[^：\s]*|検査視野|分解能|検査項目)[ \t\u3000]*：(.*)$")


@lru_cache(maxsize=4)
def _info_font(path: str):
    from PIL import ImageFont

    try:
        return ImageFont.truetype(path, 110)
    except OSError:
        return None


def _label_width(label: str, font_pt: float) -> float:
    """PPTX の游ゴシックとプレビューのフォントの、どちらでも重ならない幅。"""
    from .labels import font_path, text_width

    width = text_width(label, font_pt)
    paths = [font_path()]
    windir = os.environ.get("WINDIR")
    if windir:
        paths.append(str(Path(windir) / "Fonts" / "YuGothM.ttc"))
    for path in paths:
        if path and Path(path).is_file():
            f = _info_font(path)
            if f is not None:
                width = max(width, f.getlength(label) / 110 * font_pt)
    return width


def info_layout_text(text: str) -> str:
    """タブで揃えた視野情報を、配置計算で従来使っていた文字列に戻す。"""
    if "\t：" not in text:
        return text
    m = _INFO_LINE.match(text)
    if not m:
        return text
    label, value = m.groups()
    if label.startswith(("カメラ", "レンズ", "分解能")):
        return f"{label}　：{value}"
    return f"{label}：{value}"


def _aligned_info_lines(lines: list[str], font_pt: float) -> list[tuple[str, float | None]]:
    """空行で区切られたカメラごとのブロック内で、「：」を同じタブ位置に揃える。"""
    out: list[tuple[str, float | None]] = [(line, None) for line in lines]
    start = 0
    while start < len(lines):
        end = start
        while end < len(lines) and lines[end]:
            end += 1
        matched = {}
        for i in range(start, end):
            m = _INFO_LINE.match(lines[i])
            if m:
                matched[i] = m.groups()
        if matched:
            longest = max(_label_width(label, font_pt) for label, _ in matched.values())
            tab = float(math.ceil(longest + font_pt * 0.5))
            for i, (label, value) in matched.items():
                out[i] = (f"{label}\t：{value}", tab)
        start = end + 1
    return out


def _write_plain_lines(shape, lines: list[str], font_pt: float) -> None:
    body = shape.text_frame._txBody
    properties = body.find(qn("a:bodyPr"))
    if properties is None:
        properties = etree.Element(qn("a:bodyPr"))
        body.insert(0, properties)
    # プレビューは 1 行のまま描く。枠より長い型名も折り返さず、配置側でその幅を避ける
    properties.set("wrap", "none")
    for key in ("lIns", "tIns", "rIns", "bIns"):
        properties.set(key, "0")
    # autofit があると文字サイズが狂うので外す
    for child in list(properties):
        properties.remove(child)
    lst = body.find(qn("a:lstStyle"))
    if lst is not None:
        body.remove(lst)
    style = etree.SubElement(body, qn("a:lstStyle"))
    for level in range(1, 10):
        lvl = etree.SubElement(style, qn(f"a:lvl{level}pPr"))
        lvl.set("marL", "0")
        lvl.set("indent", "0")
        etree.SubElement(lvl, qn("a:buNone"))
    for paragraph in list(body.findall(qn("a:p"))):
        body.remove(paragraph)
    hundredths = str(int(round(font_pt * 100)))
    for line, tab in _aligned_info_lines(lines, font_pt):
        paragraph = etree.SubElement(body, qn("a:p"))
        ppr = etree.SubElement(paragraph, qn("a:pPr"))
        ppr.set("marL", "0")
        ppr.set("indent", "0")
        ppr.set("algn", "l")
        etree.SubElement(ppr, qn("a:buNone"))
        spc = etree.SubElement(ppr, qn("a:spcBef"))
        etree.SubElement(spc, qn("a:spcPts")).set("val", "0")
        spc = etree.SubElement(ppr, qn("a:spcAft"))
        etree.SubElement(spc, qn("a:spcPts")).set("val", "0")
        if tab is not None:
            tabs = etree.SubElement(ppr, qn("a:tabLst"))
            etree.SubElement(tabs, qn("a:tab"), pos=str(int(Pt(tab))), algn="l")
        run = etree.SubElement(paragraph, qn("a:r"))
        run_properties = etree.SubElement(run, qn("a:rPr"))
        run_properties.set("lang", "ja-JP")
        run_properties.set("sz", hundredths)
        run_properties.set("dirty", "0")
        for tag in ("latin", "ea"):
            face = etree.SubElement(run_properties, qn(f"a:{tag}"))
            face.set("typeface", "游ゴシック")
        node = etree.SubElement(run, qn("a:t"))
        node.text = line


def _normalize_cam_id(value: str) -> str:
    text = (value or "").strip()
    if not text:
        return ""
    if text.lower().startswith("cam"):
        return "Cam" + text[3:]
    if re.fullmatch(r"\d+-\d+", text):
        return f"Cam{text}"
    return text


def _camera_number(cam_id: str) -> str:
    cid = _normalize_cam_id(cam_id)
    if cid.startswith("Cam"):
        return cid[3:]
    return cid


def _format_fov_display(raw: str) -> str:
    """『24.48 × 20.48 mm』→『24.48 mm × 20.48 mm』。"""
    text = (raw or "").strip()
    if not text:
        return ""
    stripped = _MM_TAIL.sub("", text).strip()
    parts = [p.strip() for p in _FOV_SPLIT.split(stripped) if p.strip()]
    if len(parts) == 2:
        return f"{parts[0]} mm × {parts[1]} mm"
    return text
