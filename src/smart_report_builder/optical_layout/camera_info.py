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


def _camera_block(cam: Camera, fov_by_cam: dict[str, dict[str, str]]) -> tuple[str, str]:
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
    body = "\n".join([f"レンズ　：{lens}", fov_line, res_line, "検査項目："])
    return num, f"カメラ{num}　：{cam_name}\n{body}"


def format_camera_info_text(cameras: list[Camera], fov_by_cam: dict[str, dict[str, str]] | None) -> str:
    """ステージ内カメラごとの視野ブロック。3 台以上で同じ構成はまとめる。"""
    if not cameras:
        return ""
    fov_by_cam = fov_by_cam or {}
    if len(cameras) < 3:
        blocks = []
        for cam in cameras:
            num, _grouped = _camera_block(cam, fov_by_cam)
            fov = fov_by_cam.get(_normalize_cam_id(cam.id), {})
            cam_name = (fov.get("camera") or cam.camera_model or "").strip()
            mag = (fov.get("mag") or "").strip()
            lens = f"{mag}倍テレセントリックレンズ" if mag else (cam.lens_model or "").strip()
            fov_disp = _format_fov_display(fov.get("fov", ""))
            res = (fov.get("resolution") or "").strip()
            blocks.append("\n".join([
                f"カメラ{num}　：{cam_name}",
                f"レンズ{num}　：{lens}",
                f"検査視野： {fov_disp}" if fov_disp else "検査視野：",
                f"分解能　： {res} μm/pix" if res else "分解能　：",
                "検査項目：",
            ]))
        return "\n\n".join(blocks)
    groups: list[tuple[list[str], str]] = []
    for cam in cameras:
        num, block = _camera_block(cam, fov_by_cam)
        key = block.split("\n", 1)[1]
        if groups and groups[-1][1] == key:
            groups[-1][0].append(num)
        else:
            groups.append(([num], key))
    blocks = []
    for nums, key in groups:
        label = nums[0] if len(nums) == 1 else f"{nums[0]}〜{nums[-1]}"
        cam_line = key  # unused
        head = block_head(cameras, fov_by_cam, nums[0])
        blocks.append(f"カメラ{label}　：{head}\n{key}")
    return "\n\n".join(blocks)


def block_head(cameras: list[Camera], fov_by_cam: dict[str, dict[str, str]], num: str) -> str:
    for cam in cameras:
        if _camera_number(cam.id) == num:
            fov = fov_by_cam.get(_normalize_cam_id(cam.id), {})
            return (fov.get("camera") or cam.camera_model or "").strip()
    return ""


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
    font_pt = _INFO_FONT_PT
    columns = 1
    available = _info_available_height(slide, top)
    height = int(Pt(max(40.0, len(lines) * (font_pt * 1.2) + 6)))
    if available and height / 12700 > available and len(lines) > 12:
        columns = 2
        rows = (len(lines) + 1) // 2
        height = int(Pt(max(40.0, rows * (font_pt * 1.2) + 6)))
        width = min(int(Pt(420)), max(width, int(Pt(360))))
    if available and height / 12700 > available:
        font_pt = 8.0
        rows = (len(lines) + columns - 1) // columns
        height = int(Pt(max(40.0, rows * (font_pt * 1.2) + 6)))
    width = min(width, int(Pt(420 if columns == 2 else _INFO_WIDTH_PT)))
    left, top = _top_left_position(slide, left, top, height, lines)
    if box is None:
        box = slide.shapes.add_textbox(left, top, width, height)
        box.name = INFO_SHAPE_NAME
    else:
        box.left = left
        box.top = top
        box.width = width
        box.height = height

    shown = lines
    if columns == 2:
        mid = (len(lines) + 1) // 2
        left_lines, right_lines = lines[:mid], lines[mid:]
        shown = [
            (left_lines[i] if i < len(left_lines) else "")
            + "    "
            + (right_lines[i] if i < len(right_lines) else "")
            for i in range(max(len(left_lines), len(right_lines)))
        ]
    overflow = []
    if available and height / 12700 > available:
        fit = max(1, int((available - 6) / (font_pt * 1.2)))
        overflow = shown[fit:]
        shown = shown[:fit] + ["（続きは次のスライド）"]
        height = int(Pt(available))
        box.height = height
    _write_plain_lines(box, shown, font_pt)
    slide._info_overflow = overflow  # 次のスライドへ回す行。無ければ空。
    return True


def _info_available_height(slide, top: int) -> float | None:
    size = _slide_size(slide)
    if size is None:
        return None
    _slide_w, slide_h = size
    note_top = slide_h - 20
    for shape in slide.shapes:
        if not getattr(shape, "has_text_frame", False) or shape.top is None:
            continue
        if "注釈" in (shape.text_frame.text or "") and shape.top / 12700 > slide_h * 0.4:
            note_top = min(note_top, shape.top / 12700)
    return max(40.0, note_top - top / 12700 - 8)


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


def _info_text_width(lines: list[str]) -> float:
    """視野情報の最も長い行の幅(pt)。"""
    from .labels import text_width

    width = 0.0
    for line, (aligned, tab) in zip(lines, _aligned_info_lines(lines, _INFO_FONT_PT)):
        if not line.strip():
            continue
        width = max(width, text_width(line, _INFO_FONT_PT) * 1.06)
        if tab is not None:
            value = aligned.split("\t", 1)[1]
            width = max(width, tab + _label_width(value, _INFO_FONT_PT))
    return width


def _slide_size(slide) -> tuple[float, float] | None:
    try:
        prs = slide.part.package.presentation_part.presentation
        return prs.slide_width / 12700, prs.slide_height / 12700
    except Exception:
        return None


def _header_bottom(slide, slide_h: float) -> float:
    """マスターとレイアウトのヘッダー帯の下端(pt)。"""
    header = 0.0
    try:
        layout = slide.slide_layout
        containers = [layout.slide_master, layout]
    except (AttributeError, KeyError):
        return header
    for container in containers:
        for shape in container.shapes:
            if shape.top is None or shape.left is None or shape.is_placeholder:
                continue
            y0 = shape.top / 12700
            y1 = y0 + (shape.height or 0) / 12700
            if y0 <= 4.0 and y0 < y1 <= slide_h * 0.2:
                header = max(header, y1)
    return header


def _top_left_position(slide, left: int, top: int, height: int, lines: list[str]) -> tuple[int, int]:
    """視野情報を左上へ寄せる。左端は注釈、上端は単位表記に揃える。

    右や下へは動かさない。ほかの図形に重なる場合は、その図形の下へ逃がす。
    """
    size = _slide_size(slide)
    if size is None:
        return left, top
    slide_w, slide_h = size
    note = unit = None
    others: list[tuple[float, float, float, float]] = []
    for shape in slide.shapes:
        name = shape.name or ""
        if name == INFO_SHAPE_NAME or name.startswith("OL_"):
            continue
        if shape.left is None or shape.top is None:
            continue
        x0, y0 = shape.left / 12700, shape.top / 12700
        x1 = x0 + (shape.width or 0) / 12700
        y1 = y0 + (shape.height or 0) / 12700
        if x0 >= slide_w or y0 >= slide_h or x1 <= 0 or y1 <= 0:
            continue
        has_text = getattr(shape, "has_text_frame", False)
        text = shape.text_frame.text if has_text else ""
        if has_text and not text.strip():
            continue
        if "注釈" in text and y0 > slide_h * 0.4:
            if note is None or shape.top < note.top:
                note = shape
            continue
        if text.strip().startswith("単位") and y0 < slide_h * 0.3 and unit is None:
            unit = shape
        # 縦型テンプレートの見本は、配置時にスライド外へ移す。
        if slide_h > slide_w and x0 < 20 and (
            (name == "テキスト ボックス 43" and text.strip() == "側面図")
            or (name == "グループ化 6177" and shape._element.tag == qn("p:grpSp"))
        ):
            continue
        others.append((x0, y0, x1, y1))
    if note is None and unit is None:
        return left, top

    old_x, old_y = left / 12700, top / 12700
    new_x, new_y = old_x, old_y
    if note is not None:
        # プレビューは余白を足さず枠の左端へ描く。注釈枠の左端に合わせる。
        new_x = min(old_x, max(0.0, note.left / 12700))
    header = _header_bottom(slide, slide_h)
    if unit is not None:
        target = unit.top / 12700
    elif header > 0:
        target = header + 4.0
    else:
        target = old_y
    if header > 0:
        target = max(target, header)
    new_y = min(old_y, target)
    text_w = _info_text_width(lines) + 4.0
    text_h = height / 12700

    def hits(x: float, y: float):
        return [
            o for o in others
            if x < o[2] and o[0] < x + text_w and y < o[3] and o[1] < y + text_h
        ]

    before = hits(old_x, old_y)
    if unit is not None:
        ux, uy = unit.left / 12700, unit.top / 12700
        unit_box = (ux, uy, ux + (unit.width or 0) / 12700, uy + (unit.height or 0) / 12700)
        if unit_box in before:
            # 前回寄せた後に型名が長くなった場合も、単位表記の下へ逃がす。
            before.remove(unit_box)
            old_y = max(old_y, unit_box[3] + 2.0)
            top = int(round(old_y * 12700))
    if new_x == old_x and new_y == old_y:
        return left, top

    def blocked(x: float, y: float):
        return [o for o in hits(x, y) if o not in before]

    for x in dict.fromkeys((new_x, old_x)):
        y = new_y
        while y <= old_y:
            found = blocked(x, y)
            if not found:
                if x == old_x and y == old_y:
                    return left, top
                return int(round(x * 12700)), int(round(y * 12700))
            y = max(o[3] for o in found) + 2.0
    return left, top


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
