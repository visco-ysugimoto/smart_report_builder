"""文字書式、改行、配置の共通計算。UI と PPTX は同じ結果を使う。"""

from __future__ import annotations

import math
import os
import re
import unicodedata
from dataclasses import replace
from functools import lru_cache
from pathlib import Path
from typing import Any

from smart_report_builder.fit import contain_rect
from smart_report_builder.models import LayoutViolation, Point, Rect

FONTS = {
    "Yu Gothic": (("YuGothR.ttc", 0), ("YuGothB.ttc", 0)),
    "Yu Gothic Medium": (("YuGothM.ttc", 0), ("YuGothB.ttc", 0)),
    "Yu Gothic UI": (("YuGothM.ttc", 1), ("YuGothB.ttc", 1)),
    "Meiryo": (("meiryo.ttc", 0), ("meiryob.ttc", 0)),
    "Meiryo UI": (("meiryo.ttc", 2), ("meiryob.ttc", 2)),
    "MS Gothic": (("msgothic.ttc", 0), ("msgothic.ttc", 0)),
    "MS Mincho": (("msmincho.ttc", 0), ("msmincho.ttc", 0)),
    "BIZ UDGothic": (("BIZ-UDGothicR.ttc", 0), ("BIZ-UDGothicB.ttc", 0)),
    "BIZ UDMincho": (("BIZ-UDMinchoM.ttc", 0), ("BIZ-UDMinchoM.ttc", 0)),
    "Arial": (("arial.ttf", 0), ("arialbd.ttf", 0)),
    "Calibri": (("calibri.ttf", 0), ("calibrib.ttf", 0)),
}

_NO_START = set("、。，．・：；？！ー）」』】〕〉》］｝)]},.!?:;%ぁぃぅぇぉっゃゅょァィゥェォッャュョ")
_NO_END = set("（「『【〔〈《［｛([{")
_EPS = 0.05


def _number(value: Any, low: float, high: float, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"{name} は数値で指定してください")
    number = float(value)
    if not math.isfinite(number) or number < low or number > high:
        raise ValueError(f"{name} は {low:g}〜{high:g} の範囲で指定してください")
    return number


def validate_format(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ValueError("文字書式の形式が正しくありません")
    result: dict[str, Any] = {}
    for key, item in value.items():
        if key == "font":
            if not isinstance(item, str) or not item.strip() or len(item) > 100:
                raise ValueError("フォント名が正しくありません")
            result[key] = item.strip()
        elif key == "fontPt":
            result[key] = _number(item, 4, 200, "文字サイズ")
        elif key == "bold":
            if not isinstance(item, bool):
                raise ValueError("太字の指定が正しくありません")
            result[key] = item
        elif key == "color":
            if not isinstance(item, str) or not re.fullmatch(r"#[0-9A-Fa-f]{6}", item):
                raise ValueError("文字色は #RRGGBB で指定してください")
            result[key] = item.upper()
        elif key == "align":
            if item not in {"left", "center", "right", "justify"}:
                raise ValueError("揃えの指定が正しくありません")
            result[key] = item
        elif key == "lineSpacing":
            result[key] = _number(item, 0.8, 4, "行間")
        elif key == "padding":
            if not isinstance(item, list) or len(item) != 4:
                raise ValueError("枠内余白は左・上・右・下の4つで指定してください")
            result[key] = [_number(v, 0, 200, "枠内余白") for v in item]
        elif key == "gap":
            result[key] = _number(item, 0, 500, "画像との間隔")
        elif key == "heightMode":
            if item not in {"auto", "fixed"}:
                raise ValueError("枠の高さの指定が正しくありません")
            result[key] = item
        elif key == "height":
            result[key] = _number(item, 4, 3000, "枠の高さ")
        elif key == "rect":
            if not isinstance(item, dict) or set(item) != {"x", "y", "width", "height"}:
                raise ValueError("位置と寸法の指定が正しくありません")
            result[key] = {
                "x": _number(item["x"], 0, 3000, "X"),
                "y": _number(item["y"], 0, 3000, "Y"),
                "width": _number(item["width"], 4, 3000, "幅"),
                "height": _number(item["height"], 4, 3000, "高さ"),
            }
        elif key == "borderMode":
            if item not in ("default", "none", "solid"):
                raise ValueError("画像の枠線の指定が正しくありません")
            result[key] = item
        elif key == "borderColor":
            if not isinstance(item, str) or not re.fullmatch(r"#[0-9A-Fa-f]{6}", item):
                raise ValueError("枠線の色は #RRGGBB で指定してください")
            result[key] = item.upper()
        elif key == "borderWidth":
            result[key] = _number(item, 0.25, 20, "枠線の太さ")
        elif key == "borderStyle":
            if item not in ("solid", "dash", "dot"):
                raise ValueError("枠線の種類が正しくありません")
            result[key] = item
        elif key == "adjustImages":
            if not isinstance(item, bool):
                raise ValueError("画像調整の指定が正しくありません")
            result[key] = item
        else:
            raise ValueError(f"未対応の書式項目です: {key}")
    return result


def validate_formats(value: Any) -> dict[str, dict[str, Any]]:
    if not isinstance(value, dict):
        raise ValueError("文字書式の保存データが正しくありません")
    result = {}
    for key, item in value.items():
        if not isinstance(key, str) or not (
            key == "title" or re.fullmatch(r"(text|heading|image|border):.+", key)
        ):
            raise ValueError("文字書式の対象が正しくありません")
        result[key] = validate_format(item)
        validate_border_target(key, result[key])
    return result


BORDER_KEYS = {"borderMode", "borderColor", "borderWidth", "borderStyle"}


def validate_border_target(key: str, value: dict[str, Any]) -> None:
    if key.startswith("border:"):
        if set(value) - BORDER_KEYS:
            raise ValueError("画像の枠線では、有無・色・太さ・種類だけを変更できます")
    elif set(value) & BORDER_KEYS:
        raise ValueError("画像の枠線の対象が正しくありません")


def add_image_borders(project, result):
    """画像の表示範囲に枠線の設定を付ける。画像の位置と寸法は変えない。"""
    shared = project.content_master.text_formats
    local = project.slide.text_formats
    elements = None
    for i, element in enumerate(result.elements):
        if element.kind != "image_frame":
            continue
        key = f"border:{element.element_id}"
        if key not in shared and key not in local:
            continue
        merged = {**shared.get(key, {}), **local.get(key, {})}
        mode = merged.get("borderMode", "default")
        if mode == "default":
            continue
        border = {
            "mode": mode,
            "color": merged.get("borderColor", "#000000"),
            "width": merged.get("borderWidth", 1.0),
            "style": merged.get("borderStyle", "solid"),
        }
        if elements is None:
            elements = list(result.elements)
        elements[i] = replace(element, image_border=border)
    return result if elements is None else replace(result, elements=elements)


@lru_cache(maxsize=64)
def _font(name: str, bold: bool):
    spec = FONTS.get(name)
    if spec is None:
        return None
    filename, index = spec[1 if bold else 0]
    path = Path(os.environ.get("WINDIR", r"C:\Windows")) / "Fonts" / filename
    try:
        from PIL import ImageFont

        return ImageFont.truetype(str(path), 100, index=index)
    except (OSError, ImportError):
        return None


@lru_cache(maxsize=30000)
def _advance(char: str, name: str, bold: bool) -> float:
    if char == "\t":
        return 2.0
    font = _font(name, bold)
    if font is not None:
        if name in {"Arial", "Calibri"} and ord(char) > 255:
            font = _font("Yu Gothic", bold) or font
        return float(font.getlength(char)) / 100.0
    if unicodedata.combining(char):
        return 0.0
    return 1.0 if unicodedata.east_asian_width(char) in {"F", "W", "A"} else 0.55


@lru_cache(maxsize=4096)
def _wrap(text: str, width: float, size: float, name: str, bold: bool) -> tuple[tuple[str, ...], ...]:
    paragraphs = []
    for paragraph in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        lines: list[str] = []
        current = ""
        used = 0.0
        for char in paragraph:
            advance = _advance(char, name, bold) * size
            if current and used + advance > width + _EPS:
                # 欧文は直前の空白で折り返す。
                split = -1
                if char.isascii() and char.isalnum():
                    split = current.rfind(" ")
                if split > 0:
                    lines.append(current[: split + 1])
                    current = current[split + 1 :] + char
                else:
                    carry = ""
                    while current and len(current) > 1 and (
                        (not carry and char in _NO_START) or current[-1] in _NO_END
                    ):
                        carry = current[-1] + carry
                        current = current[:-1]
                    lines.append(current)
                    current = carry + char
                used = sum(_advance(c, name, bold) * size for c in current)
            else:
                current += char
                used += advance
        lines.append(current)
        paragraphs.append(tuple(lines))
    return tuple(paragraphs)


def measure(text: str, frame: Rect, fmt: dict[str, Any]) -> dict[str, Any]:
    left, top, right, bottom = fmt["padding"]
    width = frame.width - left - right
    height = frame.height - top - bottom
    size = float(fmt["fontPt"])
    template = fmt.get("templateTitle")
    if isinstance(template, dict) and template.get("wrap") is False:
        normalized = text.replace("\r\n", "\n").replace("\r", "\n")
        paragraphs = tuple((paragraph,) for paragraph in normalized.split("\n"))
    else:
        paragraphs = _wrap(text, max(0.0, width), size, fmt["font"], bool(fmt["bold"]))
    count = sum(len(p) for p in paragraphs)
    needed = count * size * float(fmt["lineSpacing"])
    too_wide = any(
        sum(_advance(c, fmt["font"], bool(fmt["bold"])) * size for c in line.rstrip(" "))
        > width + 0.5
        for paragraph in paragraphs
        for line in paragraph
    )
    overflow = bool(text) and (
        width <= 0 or height <= 0 or needed > height + 0.5 or too_wide
    )
    return {
        "paragraphs": [list(p) for p in paragraphs],
        "neededHeight": needed + top + bottom,
        "overflow": overflow,
    }


def effective(project, key: str) -> dict[str, Any]:
    shared = project.content_master.text_formats.get(key, {})
    local = project.slide.text_formats.get(key, {})
    merged = {**shared, **local}
    # 位置指定と高さ指定は、個別に設定した側を優先する。
    if "rect" in local:
        if "height" not in local:
            merged.pop("height", None)
        if "gap" not in local:
            merged.pop("gap", None)
    if "height" in local:
        merged["heightMode"] = local.get("heightMode", "fixed")
        if "rect" not in local and "rect" in merged:
            merged["rect"] = {**merged["rect"], "height": local["height"]}
    if local.get("heightMode") == "auto":
        merged.pop("height", None)
    return merged


def overlap(a: Rect, b: Rect) -> bool:
    return (
        min(a.x + a.width, b.x + b.width) - max(a.x, b.x) > 0.5
        and min(a.y + a.height, b.y + b.height) - max(a.y, b.y) > 0.5
    )


def outside(a: Rect, width: float, height: float) -> bool:
    return (
        a.x < -0.5
        or a.y < -0.5
        or a.x + a.width > width + 0.5
        or a.y + a.height > height + 0.5
    )


def visible(element) -> Rect:
    return element.content_rect or element.frame


def _horizontal(a: Rect, b: Rect) -> bool:
    return min(a.x + a.width, b.x + b.width) - max(a.x, b.x) > 0.5


def _resolved(project, result, kind: str, element, settings: dict[str, Any]) -> dict[str, Any]:
    design = project.design_master
    if kind == "title":
        font = design.title_font or "Yu Gothic"
        size = design.title_font_pt or 18.0
        color = design.title_color or "#000000"
        bold = bool(design.template_path) and design.orientation in {"portrait", "landscape"}
        align = "left"
        padding = [7.2, 3.6, 7.2, 3.6] if design.template_path else [0.0, 0.0, 0.0, 0.0]
    elif kind == "heading":
        font = design.title_font or "Yu Gothic"
        size = element.font_pt or 14.0
        color = "#000000"
        bold = False
        align = "center" if element.text_anchor == "below" else "left"
        padding = [0.0, 0.0, 0.0, 0.0]
    else:
        font = design.title_font or "Yu Gothic"
        size = element.font_pt or 16.0
        color = element.font_color or "#000000"
        bold = False
        align = "left"
        padding = [0.0, 0.0, 0.0, 0.0]
    inherited = None
    if kind == "title":
        from smart_report_builder.template_title import inherited_title

        inherited = inherited_title(design)
    anchor = (
        "middle"
        if kind == "title" and design.template_path and design.orientation == "landscape"
        else "top"
    )
    spacing = 1.25
    if inherited is not None:
        font = inherited.get("font", font)
        size = inherited.get("fontPt", size)
        color = inherited.get("color", color)
        bold = inherited.get("bold", bold)
        align = inherited.get("align", align)
        padding = inherited["padding"]
        anchor = inherited["anchor"]
        from smart_report_builder.template_title import line_spacing

        spacing = line_spacing(inherited, float(settings.get("fontPt", size)))
    result = {
        "font": settings.get("font", font),
        "fontPt": settings.get("fontPt", size),
        "bold": settings.get("bold", bold),
        "color": settings.get("color", color),
        "align": settings.get("align", align),
        "lineSpacing": settings.get("lineSpacing", spacing),
        "padding": list(settings.get("padding", padding)),
        "heightMode": settings.get("heightMode", "fixed"),
        "anchor": anchor,
    }
    if inherited is not None:
        result["templateTitle"] = {
            "wrap": inherited["wrap"] or "rect" in settings,
            "overrides": sorted(settings),
            "nativeSpacing": "lineSpacing" not in settings,
        }
    return result


def add_default_formats(project, result):
    """未設定の文章にも、プレビューと PPTX が共有する表示情報を付ける。保存データは変えない。"""
    elements = list(result.elements)
    for i, element in enumerate(elements):
        if element.text_format is not None:
            continue
        if element.kind == "text":
            kind, frame = "text", element.frame
        elif element.kind == "image_frame" and element.label_frame is not None:
            kind, frame = "heading", element.label_frame
        else:
            continue
        text = element.rendered_text if element.rendered_text is not None else (element.text or "")
        if not text:
            continue
        fmt = _resolved(project, result, kind, element, {})
        fmt.update(measure(text, frame, fmt))
        fmt["default"] = True
        elements[i] = replace(element, text_format=fmt)
    title_format = result.title_format
    if title_format is None and result.title_text and result.title_frame is not None:
        title_format = _resolved(project, result, "title", None, {})
        title_format.update(measure(result.title_text, result.title_frame, title_format))
        title_format["default"] = True
    return replace(result, elements=elements, title_format=title_format)


def _fit_image(element, frame: Rect):
    content = element.content_rect
    if content is not None:
        content = contain_rect(frame, content.width, content.height)
    return replace(element, frame=frame, content_rect=content)


def _shift(rect: Rect | None, dx: float, dy: float) -> Rect | None:
    if rect is None:
        return None
    return Rect(rect.x + dx, rect.y + dy, rect.width, rect.height)


def apply_formats(project, result):
    """保存された書式を配置結果へ反映する。画像は明示的に指定された場合だけ変える。"""
    keys = list(dict.fromkeys([
        *project.content_master.text_formats.keys(),
        *project.slide.text_formats.keys(),
    ]))
    if not keys:
        return result
    elements = list(result.elements)
    original = list(result.elements)
    title_frame = result.title_frame
    title_format = None
    changed_text: set[str] = set()

    def index_of(element_id: str, kind: str):
        return next(
            (i for i, e in enumerate(elements) if e.element_id == element_id and e.kind == kind),
            None,
        )

    # 画像の位置を先に決め、その画像に付く見出しを追従させる。
    keys.sort(key=lambda key: 0 if key.startswith("image:") else 1)
    for key in keys:
        settings = effective(project, key)
        if not settings:
            continue
        kind, _, element_id = key.partition(":")
        if kind == "image":
            i = index_of(element_id, "image_frame")
            if i is None or "rect" not in settings:
                continue
            old = elements[i]
            frame = Rect(**settings["rect"])
            new = _fit_image(old, frame)
            if old.label_frame is not None:
                before = visible(old)
                after = visible(new)
                below = old.text_anchor == "below"
                gap = (
                    old.label_frame.y - (before.y + before.height)
                    if below
                    else before.y - (old.label_frame.y + old.label_frame.height)
                )
                y = after.y + after.height + gap if below else after.y - gap - old.label_frame.height
                new = replace(
                    new,
                    label_frame=Rect(frame.x, y, frame.width, old.label_frame.height),
                )
            elements[i] = new
            continue

        if kind == "title":
            if title_frame is None or not result.title_text:
                continue
            i = None
            element = None
            frame = title_frame
            text = result.title_text
        elif kind == "heading":
            i = index_of(element_id, "image_frame")
            if i is None or elements[i].label_frame is None:
                continue
            element = elements[i]
            frame = element.label_frame
            text = element.rendered_text if element.rendered_text is not None else (element.text or "")
        elif kind == "text":
            i = index_of(element_id, "text")
            if i is None:
                continue
            element = elements[i]
            frame = element.frame
            text = element.rendered_text if element.rendered_text is not None else (element.text or "")
        else:
            continue

        fmt = _resolved(project, result, kind, element, settings)
        base = frame
        if "rect" in settings:
            frame = Rect(**settings["rect"])
        if settings.get("heightMode") != "auto" and "height" in settings:
            frame = replace(frame, height=float(settings["height"]))

        measured = measure(text, frame, fmt)
        if settings.get("heightMode") == "auto":
            height = max(4.0, measured["neededHeight"] + 0.5)
            y = frame.y
            # 下側の文章は下端を保ち、上方向へ広げる。
            if (
                kind == "text"
                and "rect" not in settings
                and base.y + base.height / 2 > result.slide_height_pt / 2
            ):
                y = base.y + base.height - height
            frame = Rect(frame.x, y, frame.width, height)
        elif kind != "heading" and "height" in settings and "rect" not in settings:
            if (
                kind == "text"
                and base.y + base.height / 2 > result.slide_height_pt / 2
            ):
                frame = replace(frame, y=base.y + base.height - frame.height)

        if kind == "heading":
            image = visible(elements[i])
            below = element.text_anchor == "below"
            old_label = original[i].label_frame or base
            old_image = visible(original[i])
            gap = settings.get("gap")
            if gap is None:
                gap = (
                    old_label.y - (old_image.y + old_image.height)
                    if below
                    else old_image.y - (old_label.y + old_label.height)
                )
            if "rect" not in settings:
                if settings.get("heightMode") == "auto" or "height" in settings or "gap" in settings:
                    y = image.y + image.height + gap if below else image.y - gap - frame.height
                    frame = replace(frame, y=y)
            elif "gap" in settings:
                y = image.y + image.height + gap if below else image.y - gap - frame.height
                frame = replace(frame, y=y)
        elif "gap" in settings:
            gap = float(settings["gap"])
            images = [
                (j, visible(e))
                for j, e in enumerate(elements)
                if e.kind == "image_frame" and _horizontal(frame, visible(e))
            ]
            center = base.y + base.height / 2
            above = [(j, r) for j, r in images if r.y + r.height / 2 <= center]
            below_images = [(j, r) for j, r in images if r.y + r.height / 2 > center]
            if kind == "title":
                above, below_images = [], images
            if settings.get("adjustImages"):
                protected = _protected_images(project, key)
                above = [(j, r) for j, r in above if elements[j].element_id not in protected]
                below_images = [(j, r) for j, r in below_images if elements[j].element_id not in protected]
                for j, image in above:
                    limit = frame.y - gap
                    if image.y + image.height > limit:
                        elements[j] = _limit_image(elements[j], top=None, bottom=limit)
                for j, image in below_images:
                    limit = frame.y + frame.height + gap
                    if image.y < limit:
                        elements[j] = _limit_image(elements[j], top=limit, bottom=None)
            else:
                # 画像を動かさず、文章枠を画像から離す。
                if above:
                    nearest = max(r.y + r.height for _, r in above)
                    frame = replace(frame, y=nearest + gap)
                elif below_images:
                    nearest = min(r.y for _, r in below_images)
                    frame = replace(frame, y=nearest - gap - frame.height)

        if kind != "heading" and settings.get("adjustImages") and "gap" not in settings:
            center = base.y + base.height / 2
            protected = _protected_images(project, key)
            for j, e in enumerate(list(elements)):
                if e.kind != "image_frame" or e.element_id in protected:
                    continue
                image = visible(e)
                if not _horizontal(frame, image) or not overlap(frame, image):
                    continue
                if kind != "title" and image.y + image.height / 2 <= center:
                    elements[j] = _limit_image(e, top=None, bottom=frame.y)
                else:
                    elements[j] = _limit_image(e, top=frame.y + frame.height, bottom=None)

        measured = measure(text, frame, fmt)
        fmt.update(measured)
        if kind == "title":
            title_frame = frame
            title_format = fmt
        elif kind == "heading":
            elements[i] = replace(elements[i], label_frame=frame, font_pt=fmt["fontPt"], text_format=fmt)
        else:
            elements[i] = replace(
                elements[i],
                frame=frame,
                font_pt=fmt["fontPt"],
                font_color=fmt["color"],
                text_format=fmt,
            )
        changed_text.add(key)

    _follow_images(project, original, elements)

    violations = list(result.violations)
    # 書式を変えた文章は、確定した改行で収まりを判定し直す。
    formatted_ids = {
        e.element_id for e in elements if e.kind == "text" and e.text_format is not None
    }
    moved = any(
        a.frame != b.frame or a.content_rect != b.content_rect
        for a, b in zip(original, elements, strict=True)
    )
    violations = [
        v for v in violations
        if not (v.code == "text_overflow" and v.element_id in formatted_ids)
    ]
    if moved:
        # 元の配置に基づく重なり・はみ出しを作り直す。
        from smart_report_builder.layout import _annotate_geometry

        kept = [
            v for v in violations
            if v.code not in {"overlap", "overflow", "text_overflow"}
        ]
        _annotate_geometry(elements, project.design_master, kept)
        violations = [
            v for v in kept
            if not (v.code == "text_overflow" and v.element_id in formatted_ids)
        ]

    def add(code: str, element_id: str, message: str):
        item = LayoutViolation(code=code, element_id=element_id, message=message)
        if item not in violations:
            violations.append(item)

    checks = []
    if title_format is not None and title_frame is not None:
        checks.append(("title", title_frame, title_format, None))
    for e in elements:
        if e.text_format is not None:
            if e.kind == "image_frame" and e.label_frame is not None:
                checks.append((f"heading:{e.element_id}", e.label_frame, e.text_format, e.element_id))
            elif e.kind == "text":
                checks.append((e.element_id, e.frame, e.text_format, None))
    for element_id, frame, fmt, own in checks:
        if fmt["overflow"]:
            add("text_overflow", element_id, "文章が枠に入りきらないため、末尾が切れて見えることがあります。文章は省略していません")
        if outside(frame, result.slide_width_pt, result.slide_height_pt):
            add("overflow", element_id, "要素がスライドの外にはみ出している")
        for e in elements:
            if e.kind == "image_frame" and overlap(frame, visible(e)):
                add("overlap", element_id, f"{e.element_id} と重なっている")

    return replace(
        result,
        elements=elements,
        violations=violations,
        title_frame=title_frame,
        title_format=title_format,
        # title_font は他の文章の既定フォントにも使われるため、元の値を保つ。
        title_font=result.title_font,
        title_font_pt=title_format["fontPt"] if title_format else result.title_font_pt,
        title_color=title_format["color"] if title_format else result.title_color,
    )


def _protected_images(project, key: str) -> set[str]:
    """共通設定による画像調整から、このページで個別に配置した画像を守る。"""
    if "adjustImages" in project.slide.text_formats.get(key, {}):
        return set()
    return {
        name.partition(":")[2]
        for name, value in project.slide.text_formats.items()
        if name.startswith("image:") and value
    }


def _limit_image(element, *, top: float | None, bottom: float | None):
    frame = element.frame
    y0 = frame.y if top is None else max(frame.y, top)
    y1 = frame.y + frame.height if bottom is None else min(frame.y + frame.height, bottom)
    if y1 - y0 < 4:
        raise ValueError(
            f"「{element.display_name}」の画像を置く場所がありません。画像を保持するか、文章枠を調整してください"
        )
    new = _fit_image(element, Rect(frame.x, y0, frame.width, y1 - y0))
    if element.label_frame is not None:
        before, after = visible(element), visible(new)
        if element.text_anchor == "below":
            dy = (after.y + after.height) - (before.y + before.height)
        else:
            dy = after.y - before.y
        new = replace(new, label_frame=_shift(element.label_frame, 0, dy))
    return new


def _follow_images(project, original, elements) -> None:
    """画像が動いた場合、ROI と接続線の表示だけを追従させる。保存された ROI は変えない。"""
    before = {e.element_id: e for e in original if e.kind == "image_frame"}
    after = {e.element_id: e for e in elements if e.kind == "image_frame"}
    transforms = {}
    for key, old in before.items():
        new = after[key]
        a, b = old.content_rect, new.content_rect
        if a is not None and b is not None and a != b and a.width > 0 and a.height > 0:
            transforms[key] = (a, b)
    if not transforms:
        return

    def point(p: Point, transform) -> Point:
        a, b = transform
        return Point(
            b.x + (p.x - a.x) * b.width / a.width,
            b.y + (p.y - a.y) * b.height / a.height,
        )

    def rect(r: Rect, transform) -> Rect:
        a, b = transform
        p = point(Point(r.x, r.y), transform)
        return Rect(p.x, p.y, r.width * b.width / a.width, r.height * b.height / a.height)

    roi_moves: dict[str, tuple[float, float]] = {}
    for i, e in enumerate(elements):
        if e.kind == "roi" and e.source_element_id in transforms:
            moved = rect(e.frame, transforms[e.source_element_id])
            roi_moves[e.element_id] = (moved.x - e.frame.x, moved.y - e.frame.y)
            elements[i] = replace(e, frame=moved)

    for i, e in enumerate(elements):
        if e.kind == "roi_label" and e.source_element_id in roi_moves:
            dx, dy = roi_moves[e.source_element_id]
            elements[i] = replace(e, frame=_shift(e.frame, dx, dy))
        elif e.kind == "connector" and e.source_element_id in roi_moves:
            dx, dy = roi_moves[e.source_element_id]
            elements[i] = replace(
                e,
                frame=_shift(e.frame, dx, dy),
                line_start=None if e.line_start is None else Point(e.line_start.x + dx, e.line_start.y + dy),
                line_end=None if e.line_end is None else Point(e.line_end.x + dx, e.line_end.y + dy),
            )
