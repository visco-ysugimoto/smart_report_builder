"""プレビューのタイトルだけを、テンプレートのヘッダー内で上下中央に置く。"""

from __future__ import annotations

from dataclasses import replace
from functools import lru_cache
from pathlib import Path

from smart_report_builder.models import Rect
from smart_report_builder.text_format import _font, effective

_PLACEMENT_KEYS = {"rect", "height", "heightMode", "padding", "gap"}


@lru_cache(maxsize=32)
def _headers(path: str, mtime: int, size: int) -> tuple[Rect, ...]:
    from smart_report_builder.imaging_template import read_imaging_template

    try:
        spec = read_imaging_template(path)
    except Exception:
        return ()
    return tuple(
        shape.rect
        for shape in spec.chrome
        if shape.kind in {"rect", "text"}
        and (shape.fill is not None or shape.gradient is not None)
        and abs(shape.rect.y) <= 1
        and 0 < shape.rect.height < spec.slide_height_pt / 3
    )


@lru_cache(maxsize=4096)
def _character_bounds(char: str, name: str, bold: bool) -> tuple[float, float] | None:
    font = _font(name, bold)
    if font is None or (name in {"Arial", "Calibri"} and ord(char) > 255):
        font = _font("Yu Gothic", bold)
    if font is None:
        return (-0.85, 0.1)
    box = font.getbbox(char, anchor="ls")
    if box[2] <= box[0] or box[3] <= box[1]:
        return None
    return (box[1] / 100.0, box[3] / 100.0)


def add_title_preview(project, result):
    design = project.design_master
    fmt = result.title_format
    frame = result.title_frame
    if (
        not design.template_path
        or design.orientation not in {"landscape", "portrait"}
        or fmt is None
        or frame is None
        or not result.title_text
    ):
        return result
    settings = effective(project, "title")
    # 利用者が指定した位置、高さ、余白はプレビューでも維持する。
    if _PLACEMENT_KEYS.intersection(settings):
        return result
    if design.title_frame is not None and frame != design.title_frame:
        return result
    path = Path(design.template_path)
    try:
        stat = path.stat()
    except OSError:
        return result
    candidates = []
    for header in _headers(str(path), stat.st_mtime_ns, stat.st_size):
        width = min(frame.x + frame.width, header.x + header.width) - max(frame.x, header.x)
        if width > 0 and frame.y < header.y + header.height and frame.y + frame.height > header.y:
            candidates.append((width, header.height, header))
    if not candidates:
        return result
    header = max(candidates, key=lambda item: (item[0], item[1]))[2]

    bounds: list[list[float] | None] = []
    for paragraph in fmt["paragraphs"]:
        for line in paragraph:
            chars = [
                box
                for char in set(line)
                if not char.isspace()
                and (box := _character_bounds(char, fmt["font"], bool(fmt["bold"]))) is not None
            ]
            bounds.append(
                [min(box[0] for box in chars), max(box[1] for box in chars)]
                if chars
                else None
            )
    if not any(box is not None for box in bounds):
        return result
    preview = {
        "top": max(0.0, header.y),
        "bottom": header.y + header.height,
        "ink": bounds,
    }
    return replace(result, title_format={**fmt, "previewHeader": preview})
