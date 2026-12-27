"""シーンを PNG にする(PowerPoint なしのプレビュー)。PPTX と同じシーン(同じ確定配置)から描く。"""

from __future__ import annotations

import io
import math
from functools import lru_cache
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from .labels import font_path
from .render_pptx import _png_for
from .scene import Box, Line, Pic, Scene, Text


@lru_cache(maxsize=32)
def _font(px: int):
    p = font_path()
    if p:
        try:
            return ImageFont.truetype(p, px)
        except OSError:
            pass
    return ImageFont.load_default()


def _rot(x, y, deg):
    t = math.radians(deg)
    return x * math.cos(t) - y * math.sin(t), x * math.sin(t) + y * math.cos(t)


def _paste_pic(img: Image.Image, pic: Pic, px_per_pt: float) -> None:
    """PPTX と同じ SVG→PNG キャッシュを使い、スライド上へ回転配置する。"""
    part = Image.open(io.BytesIO(_png_for(pic))).convert("RGBA")
    target_w = max(1, round(pic.w * px_per_pt))
    target_h = max(1, round(pic.h * px_per_pt))
    if part.size != (target_w, target_h):
        part = part.resize((target_w, target_h), Image.LANCZOS)
    if pic.flip:
        part = part.transpose(Image.FLIP_LEFT_RIGHT)
    if abs(pic.rot) > 0.01:
        part = part.rotate(-pic.rot, expand=True, resample=Image.BICUBIC)
    cx = round(pic.cx * px_per_pt - part.width / 2)
    cy = round(pic.cy * px_per_pt - part.height / 2)
    img.paste(part, (cx, cy), part)


def render_scene_png(scene: Scene, out_path: str | Path | None = None, px_per_pt: float = 2.0,
                     background: Image.Image | None = None, show_area: bool = False) -> Image.Image:
    k = px_per_pt
    W, H = round(scene.slide_w * k), round(scene.slide_h * k)
    img = background.convert("RGBA").resize((W, H)) if background is not None else Image.new("RGBA", (W, H), "white")
    d = ImageDraw.Draw(img)
    if show_area:
        L, T, AW, AH = scene.area
        d.rectangle([L * k, T * k, (L + AW) * k, (T + AH) * k], outline=(255, 160, 160), width=1)
    for it in scene.items:
        if isinstance(it, Pic):
            _paste_pic(img, it, k)
        elif isinstance(it, Box):
            fill = it.fill + (round(255 * (1 - it.transparency)),)
            layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
            ld = ImageDraw.Draw(layer)
            box = [it.x * k, it.y * k, (it.x + it.w) * k, (it.y + it.h) * k]
            (ld.ellipse if it.ellipse else ld.rectangle)(box, fill=fill, outline=it.line + (255,), width=1)
            img.alpha_composite(layer)
        elif isinstance(it, Line):
            _line(d, it, k)
        elif isinstance(it, Text):
            _text(img, it, k)
    if out_path:
        Path(out_path).parent.mkdir(parents=True, exist_ok=True)
        img.convert("RGB").save(str(out_path), format="PNG")
    return img


def _line(d: ImageDraw.ImageDraw, ln: Line, k: float) -> None:
    x1, y1, x2, y2 = ln.x1 * k, ln.y1 * k, ln.x2 * k, ln.y2 * k
    w = max(1, round(ln.width * k))
    L = math.hypot(x2 - x1, y2 - y1)
    if L < 0.01:
        return
    ux, uy = (x2 - x1) / L, (y2 - y1) / L
    if ln.dash:
        seg, gap = 4 * k, 3 * k
        t = 0.0
        while t < L:
            e = min(L, t + seg)
            d.line([(x1 + ux * t, y1 + uy * t), (x1 + ux * e, y1 + uy * e)], fill=ln.color, width=w)
            t = e + gap
    else:
        d.line([(x1, y1), (x2, y2)], fill=ln.color, width=w)
    if ln.arrows:
        a, b = 4 * k, 1.6 * k
        for (px, py, sx, sy) in ((x1, y1, ux, uy), (x2, y2, -ux, -uy)):
            d.polygon([(px, py), (px + sx * a - sy * b, py + sy * a + sx * b), (px + sx * a + sy * b, py + sy * a - sx * b)],
                      fill=ln.color)


def _text(img: Image.Image, t: Text, k: float) -> None:
    f = _font(max(6, round(t.size * k)))
    lines = t.text.split("\n")
    lh = t.size * 1.25 * k
    tw, th = max(1, round(t.w * k)), max(1, round(t.h * k))
    layer = Image.new("RGBA", (tw, th), (255, 255, 255, 0) if not t.fill else t.fill + (round(255 * (1 - t.fill_transparency)),))
    ld = ImageDraw.Draw(layer)
    if t.wrap:
        y = 0.0
        for line in lines:
            for part in _wrap(ld, line, f, tw - 2 * k):
                ld.text((1 * k, y), part, font=f, fill=t.color)
                y += lh
    else:
        y = (th - lh * len(lines)) / 2
        for line in lines:
            lw = ld.textlength(line, font=f)
            x = 1 * k if t.align == 1 else (tw - lw) / 2 if t.align == 2 else tw - lw - 1 * k
            ld.text((x, y), line, font=f, fill=t.color)
            y += lh
    if t.rot:
        layer = layer.rotate(-t.rot, expand=True, resample=Image.BICUBIC)
    cx, cy = (t.x + t.w / 2) * k, (t.y + t.h / 2) * k
    img.paste(layer, (round(cx - layer.width / 2), round(cy - layer.height / 2)), layer)


def _wrap(d, text, font, width):
    out, cur = [], ""
    for ch in text:
        if d.textlength(cur + ch, font=font) > width and cur:
            out.append(cur)
            cur = ch
        else:
            cur += ch
    out.append(cur)
    return out
