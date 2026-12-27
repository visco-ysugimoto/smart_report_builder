"""テンプレートから継承するタイトル書式。プレビューと PPTX が同じ値を使う。"""

from __future__ import annotations

from copy import deepcopy
from functools import lru_cache
from pathlib import Path
from typing import Any

from lxml import etree
from pptx import Presentation
from pptx.opc.constants import RELATIONSHIP_TYPE as RT
from pptx.oxml.ns import qn


def _placeholder(shape_element):
    for node in shape_element.iter(qn("p:ph")):
        return node
    return None


def _matching(container, ph):
    if ph is None:
        return None
    kind = ph.get("type", "obj")
    idx = ph.get("idx", "0")
    candidates = []
    for shape in container.shapes:
        other = _placeholder(shape._element)
        if other is None:
            continue
        other_kind = other.get("type", "obj")
        if kind in {"title", "ctrTitle"}:
            if other_kind in {"title", "ctrTitle"}:
                return shape
        elif other.get("idx", "0") == idx:
            candidates.append(shape)
        elif other_kind == kind:
            candidates.append(shape)
    return candidates[0] if candidates else None


def _theme_font(master, value: str | None) -> str | None:
    if not value or not value.startswith("+"):
        return value
    major = value.startswith("+mj")
    suffix = value[-2:]
    for rel in master.part.rels.values():
        if rel.reltype != RT.THEME:
            continue
        root = etree.fromstring(rel.target_part.blob)
        scheme = root.find(".//" + qn("a:fontScheme"))
        if scheme is None:
            return None
        fonts = scheme.find(qn("a:majorFont" if major else "a:minorFont"))
        if fonts is None:
            return None
        node = fonts.find(qn("a:ea" if suffix == "ea" else "a:latin"))
        if node is not None and node.get("typeface"):
            return node.get("typeface")
        if suffix == "ea":
            for font in fonts.findall(qn("a:font")):
                if font.get("script") == "Jpan" and font.get("typeface"):
                    return font.get("typeface")
        latin = fonts.find(qn("a:latin"))
        return latin.get("typeface") if latin is not None else None
    return None


@lru_cache(maxsize=32)
def _read(path: str, mtime: int, size: int) -> dict[str, Any] | None:
    from smart_report_builder import imaging_template as it
    from smart_report_builder.text_format_pptx import restore_title

    try:
        prs = Presentation(path)
        slide = it._prototype_slide(prs)
        title = it._title_shape(slide)
    except Exception:
        return None
    restore_title(title)
    layout = slide.slide_layout
    master = layout.slide_master
    ph = _placeholder(title._element)
    chain = [title]
    if ph is not None:
        parent = _matching(layout, ph)
        if parent is not None:
            chain.append(parent)
        parent = _matching(master, ph)
        if parent is not None:
            chain.append(parent)

    body: dict[str, str] = {}
    autofit = None
    for shape in reversed(chain):
        node = shape._element.find(qn("p:txBody"))
        props = node.find(qn("a:bodyPr")) if node is not None else None
        if props is None:
            continue
        body.update(props.attrib)
        for child in props:
            if child.tag in {qn("a:noAutofit"), qn("a:normAutofit"), qn("a:spAutoFit")}:
                autofit = deepcopy(child)

    paragraphs = []
    styles = master._element.find(qn("p:txStyles"))
    if ph is not None:
        kind = ph.get("type", "obj")
        style_name = "p:titleStyle" if kind in {"title", "ctrTitle"} else (
            "p:bodyStyle" if kind in {"body", "obj"} else "p:otherStyle"
        )
        if styles is not None:
            style = styles.find(qn(style_name))
            if style is not None:
                paragraphs.append(style.find(qn("a:lvl1pPr")))
    else:
        default = prs.part._element.find(qn("p:defaultTextStyle"))
        if default is not None:
            paragraphs.append(default.find(qn("a:lvl1pPr")))
    for shape in reversed(chain):
        tx = shape._element.find(qn("p:txBody"))
        if tx is not None:
            listing = tx.find(qn("a:lstStyle"))
            if listing is not None:
                paragraphs.append(listing.find(qn("a:lvl1pPr")))
    first = title._element.find(qn("p:txBody")).find(qn("a:p"))
    if first is not None:
        paragraphs.append(first.find(qn("a:pPr")))
    paragraphs = [p for p in paragraphs if p is not None]

    runs = [p.find(qn("a:defRPr")) for p in paragraphs]
    if first is not None:
        run = first.find(qn("a:r"))
        if run is not None:
            runs.append(run.find(qn("a:rPr")))
    runs = [r for r in runs if r is not None]

    result: dict[str, Any] = {}
    theme = it._theme_colors(master)
    latin = east = None
    for run in runs:
        if run.get("sz") is not None:
            result["fontPt"] = int(run.get("sz")) / 100
        if run.get("b") is not None:
            result["bold"] = run.get("b") in {"1", "true"}
        color = it._solid_rgba(run, theme)
        if color is not None:
            result["color"] = it._hex_color(color)
        node = run.find(qn("a:latin"))
        if node is not None:
            latin = node.get("typeface")
        node = run.find(qn("a:ea"))
        if node is not None and node.get("typeface"):
            east = node.get("typeface")
    font = _theme_font(master, east) or _theme_font(master, latin)
    if font:
        result["font"] = font

    spacing = ("pct", 100000)
    alignment = "l"
    for p in paragraphs:
        alignment = p.get("algn", alignment)
        line = p.find(qn("a:lnSpc"))
        if line is not None:
            pct = line.find(qn("a:spcPct"))
            pts = line.find(qn("a:spcPts"))
            if pct is not None:
                spacing = ("pct", int(pct.get("val")))
            elif pts is not None:
                spacing = ("pts", int(pts.get("val")))
    result["align"] = {
        "l": "left", "ctr": "center", "r": "right", "just": "justify", "dist": "justify",
    }.get(alignment, "left")
    result["anchor"] = {"t": "top", "ctr": "middle", "b": "bottom"}.get(body.get("anchor", "t"), "top")
    result["padding"] = [
        int(body.get(name, default)) / 12700
        for name, default in (
            ("lIns", "91440"), ("tIns", "45720"), ("rIns", "91440"), ("bIns", "45720")
        )
    ]
    result["wrap"] = body.get("wrap", "square") != "none"
    result["spacing"] = spacing
    result["frame"] = it._rect_pt(title)
    if autofit is not None and autofit.tag == qn("a:normAutofit") and autofit.get("fontScale"):
        result["fontScale"] = int(autofit.get("fontScale")) / 100000
    return result


def inherited_title(design) -> dict[str, Any] | None:
    if not design.template_path or design.orientation not in {"landscape", "portrait"}:
        return None
    path = Path(design.template_path)
    try:
        stat = path.stat()
    except OSError:
        return None
    data = _read(str(path), stat.st_mtime_ns, stat.st_size)
    return deepcopy(data) if data is not None else None


def line_spacing(data: dict[str, Any], size: float) -> float:
    kind, value = data["spacing"]
    if kind == "pts" and size > 0:
        return value / 100 / size
    # PowerPoint の 1 行は文字サイズの 1.2 倍。
    return value / 100000 * 1.2


# PowerPoint の自然な行間における、行頭からベースラインまでの割合。
_BASELINES = {
    "Yu Gothic": 0.92,
    "Yu Gothic Medium": 0.92,
    "Yu Gothic UI": 0.94,
    "Meiryo UI": 0.975,
    "Meiryo": 0.892,
    "MS Gothic": 0.987,
    "MS Mincho": 0.987,
    "BIZ UDGothic": 0.993,
    "BIZ UDMincho": 0.993,
    "Arial": 0.978,
    "Calibri": 0.938,
}


def finalize_title(project, result):
    """テンプレートのタイトルを両出力で同じ配置にし、はみ出しを警告する。"""
    from dataclasses import replace

    from smart_report_builder.models import LayoutViolation
    from smart_report_builder.text_format import _advance, _wrap

    fmt = result.title_format
    frame = result.title_frame
    if fmt is None or frame is None or not isinstance(fmt.get("templateTitle"), dict):
        return result

    fmt = dict(fmt)
    meta = dict(fmt["templateTitle"])
    size = float(fmt["fontPt"])
    left, top, right, bottom = fmt["padding"]

    def width_of(line: str) -> float:
        return sum(
            _advance(char, fmt["font"], bool(fmt["bold"])) * size
            for char in line.rstrip(" ")
        )

    # 折り返さない縦テンプレートでも、スライドの外へ出る長文はスライド内で折り返す。
    if not meta["wrap"]:
        available = max(0.0, result.slide_width_pt - frame.x - left - right)
        if fmt["align"] == "center":
            center = frame.x + left + (frame.width - left - right) / 2
            available = max(0.0, 2 * min(center, result.slide_width_pt - center) - left - right)
        elif fmt["align"] == "right":
            available = max(0.0, frame.x + frame.width - left - right)
        paragraphs = []
        for paragraph in fmt["paragraphs"]:
            lines = []
            for line in paragraph:
                if width_of(line) > available + 0.5 and available > 0:
                    lines.extend(_wrap(line, available, size, fmt["font"], bool(fmt["bold"]))[0])
                else:
                    lines.append(line)
            paragraphs.append(lines)
        fmt["paragraphs"] = paragraphs
        count = sum(len(p) for p in paragraphs)
        fmt["neededHeight"] = count * size * float(fmt["lineSpacing"]) + top + bottom

    # 元の行間では、行頭からベースラインまでの距離をフォントに合わせる。
    baseline = _BASELINES.get(fmt["font"], 0.92)
    if not meta.get("nativeSpacing", True):
        baseline = float(fmt["lineSpacing"]) * 0.8
    meta["baseline"] = baseline
    fmt["templateTitle"] = meta

    violations = list(result.violations)
    if fmt.get("overflow"):
        violation = LayoutViolation(
            code="text_overflow",
            element_id="title",
            message="タイトルが枠に収まりません。文章は省略せず全文を表示します",
        )
        if not any(v.code == "text_overflow" and v.element_id == "title" for v in violations):
            violations.append(violation)
    return replace(result, title_format=fmt, violations=violations)
