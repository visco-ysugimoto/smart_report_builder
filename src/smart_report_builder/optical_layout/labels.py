"""ラベル(カメラ名・照明名)の位置。すべて 1 行(折り返しなし)で、互いに重ならず、描画範囲の中に置く。

文字の幅は Pillow のフォント(Windows: Meiryo → Yu Gothic → MS Gothic、Linux: Noto Sans CJK)で測る。
フォントがなければ、全角 1.0・半角 0.55 文字幅の目安で測る。
"""

from __future__ import annotations

import math
import os
import unicodedata
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

from .dimensions import DIM_OFF, out_sign
from .geometry import CameraResult, LightResult, StageLayout, rot

LABEL_FONT_NAME = "Meiryo UI"
_FONT_CANDIDATES = [
    r"C:\Windows\Fonts\meiryo.ttc",
    r"C:\Windows\Fonts\YuGothM.ttc",
    r"C:\Windows\Fonts\msgothic.ttc",
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
]
MARGIN_LR = 1.0     # テキスト枠の左右の余白(pt)
LINE_FACTOR = 1.3   # 行の高さ = 文字の大きさ × これ
WIDTH_SAFETY = 1.06  # PowerPoint とフォントの違いに備えた幅の余裕


def font_path() -> str | None:
    env = os.environ.get("OPTICAL_LAYOUT_FONT")
    if env and Path(env).is_file():
        return env
    windir = os.environ.get("WINDIR")
    cands = list(_FONT_CANDIDATES)
    if windir:
        cands = [str(Path(windir) / "Fonts" / n) for n in ("meiryo.ttc", "YuGothM.ttc", "msgothic.ttc")] + cands
    for c in cands:
        if Path(c).is_file():
            return c
    return None


@lru_cache(maxsize=32)
def _font(size10: int):
    path = font_path()
    if not path:
        return None
    try:
        from PIL import ImageFont
        return ImageFont.truetype(path, size10)   # 10 倍の大きさで測って精度を上げる
    except OSError:
        return None


def text_width(text: str, size_pt: float) -> float:
    """1 行の文字の幅(pt)。"""
    f = _font(max(1, round(size_pt * 10)))
    if f is not None:
        return f.getlength(text) / 10
    w = 0.0
    for ch in text:
        w += 1.0 if unicodedata.east_asian_width(ch) in ("W", "F", "A") else 0.55
    return w * size_pt


def text_box_size(text: str, size_pt: float) -> tuple[float, float]:
    """1 行の文字の枠の大きさ(pt)。"""
    return text_width(text, size_pt) * WIDTH_SAFETY + 2 * MARGIN_LR + 1, size_pt * LINE_FACTOR


@dataclass
class Tag:
    text: str
    x: float         # 枠の左上(スライドの pt)
    y: float
    w: float
    h: float
    align: int       # 1 = 左揃え、2 = 中央、3 = 右揃え
    color: tuple[int, int, int]
    size: float
    name: str
    wanted_x: float | None = None   # 範囲に収める前の左端(縮尺を決めるときに使う)

    def overlaps(self, o: "Tag") -> bool:
        return self.x < o.x + o.w and self.x + self.w > o.x and self.y < o.y + o.h and self.y + self.h > o.y


class TagPlacer:
    """VBA 版 PlaceTag と同じ: 揃えの位置から枠を決め、範囲の左右に収め、先に置いたラベルと重なれば縦にずらす。"""

    def __init__(self, x_min: float, x_max: float, y_min: float | None = None, y_max: float | None = None):
        self.x_min, self.x_max, self.y_min, self.y_max = x_min, x_max, y_min, y_max
        self.tags: list[Tag] = []

    def block(self, x: float, y: float, w: float, h: float, name: str = "") -> None:
        """ラベルを置かない場所(テンプレートの文字・ほかの図など)。"""
        self.tags.append(Tag("", x, y, w, h, 1, (0, 0, 0), 0, name or "block"))

    def place(self, ax: float, y: float, align: int, text: str, color, size: float, name: str, dy: float = 1,
              x_min: float | None = None, x_max: float | None = None, y_max: float | None = None) -> Tag:
        x_min = self.x_min if x_min is None else x_min
        x_max = self.x_max if x_max is None else x_max
        y_max = self.y_max if y_max is None else y_max
        w, h = text_box_size(text, size)
        x = ax if align == 1 else ax - w / 2 if align == 2 else ax - w
        wanted = x
        x = max(x_min, min(x, x_max - w))
        if y_max is not None:
            y = min(y, y_max - h)
        if self.y_min is not None:
            y = max(y, self.y_min)
        tag = self._free(Tag(text, x, y, w, h, align, color, size, name, wanted), dy)
        if y_max is not None and tag.y + tag.h > y_max + 0.01:
            tag = self._free(Tag(text, x, y, w, h, align, color, size, name, wanted), -dy)   # 範囲の外へ出るなら逆へずらす
        self.tags.append(tag)
        return tag

    def _free(self, tag: Tag, dy: float) -> Tag:
        for _ in range(60):
            if not any(tag.overlaps(t) for t in self.tags):
                break
            tag.y += dy * tag.h * 0.5
        return tag


def fmt_signed(v: float, nd: int = 1) -> str:
    """VBA の Format "+0.0;-0.0;0.0"(0 は符号なし)。"""
    r = round(v, nd)
    if r == 0:
        return f"{0:.{nd}f}"
    return f"{r:+.{nd}f}"


def camera_label_text(c: CameraResult, with_wd: bool = True) -> str:
    """カメラのラベル。WD の寸法線を描くときは WD を省く(with_wd=False)。"""
    if not with_wd:
        return f"{c.id}  {fmt_signed(c.tilt)}°"
    return f"{c.id}  {fmt_signed(c.tilt)}°  WD {c.wd_used:.1f}mm"


def light_label_text(l: LightResult, with_distance: bool = True) -> str:
    """照明のラベル。LWD の寸法線を描くときは距離を省く(with_distance=False)。"""
    if not with_distance:
        return f"{l.id} {fmt_signed(l.angle, 0)}°"
    return f"{l.id} {l.distance:.0f}mm {fmt_signed(l.angle, 0)}°"


def label_hits(layout: StageLayout, x: float, y: float, hx: float, hy: float) -> int:
    """中心 (x, y)・半幅 hx・半高 hy の枠のうち、置いた図(回転した外形の四角)にかかる点の数(5×3 点、照明以外は 3 倍)。"""
    n = 0
    for k in layout.placed:
        for i in range(-2, 3):
            for j in range(-1, 2):
                lx, ly = rot(x + i * hx / 2 - k.cx, y + j * hy - k.cy, -k.rot)
                c0, c1, c2, c3 = k.part.content_box()
                lx, ly = lx + k.part.w / 2, ly + k.part.h / 2
                if c0 < lx < c2 and c1 < ly < c3:
                    n += 1 if k.role == "照明" else 3
    return n


def camera_label_point(layout: StageLayout, c: CameraResult, scale: float, lw: float = 150, lh: float = 16):
    """カメラ名ラベルの中心(正面図の mm)と揃え。
    候補 = ①本体の横(寸法と反対側) ②背面の後ろ ③寸法の外側 ④図全体の上(ケーブルより上)。
    図にかからない最初の候補を使う(全部かかるなら、かかりが最も少ないもの)。"""
    kc, kl = c.camera, c.lens
    pc, mc = kc.part, kc.part.ax_mark
    sc, _, _ = out_sign(layout, c)
    hx, hy = lw / 2 / scale, lh / 2 / scale
    el = max(kl.part.r_pos, kl.part.r_neg, pc.r_pos, pc.r_neg)
    best = (10 ** 9, 0.0, 0.0, 2)
    for j in (1, 2, 3):
        if j == 1:
            e = (pc.r_neg if sc > 0 else pc.r_pos) + 6
            p, q = kc.local(mc, pc.u_min * 0.6, -sc * e), kc.local(mc, pc.u_min * 0.6, 0)
        elif j == 2:
            p, q = kc.local(mc, pc.u_min - DIM_OFF - 6, 0), kc.local(mc, pc.u_min - DIM_OFF - 5, 0)
        else:
            e = el + DIM_OFF + 3 + 16 / scale
            p, q = kc.local(mc, pc.u_min * 0.6, sc * e), kc.local(mc, pc.u_min * 0.6, sc * (e - 1))
        nx, ny = p[0] - q[0], p[1] - q[1]
        ln = math.hypot(nx, ny)
        if ln > 0:
            nx, ny = nx / ln, ny / ln
        x = p[0] + math.copysign(hx, nx) if abs(nx) > 0.3 else p[0]
        y = p[1] + math.copysign(hy, ny) if abs(ny) > 0.3 else p[1]
        hit = label_hits(layout, x, y, hx, hy)
        if hit < best[0]:
            best = (hit, x, y, 1 if nx > 0.3 else 3 if nx < -0.3 else 2)
        if hit == 0:
            break
    if best[0] > 0:
        x, y = c.rear[0], drawing_top(layout) - 3 - hy
        hit = label_hits(layout, x, y, hx, hy)
        if hit < best[0]:
            best = (hit, x, y, 2)
    return best[1], best[2], best[3]


def drawing_top(layout: StageLayout) -> float:
    """正面図で、置いた図(中身の範囲)のいちばん上の y(mm)。"""
    y = 0.0
    for k in layout.placed:
        c0, c1, c2, c3 = k.part.content_box()
        for (u, v) in ((c0, c1), (c2, c1), (c0, c3), (c2, c3)):
            lx, ly = rot(u - k.part.w / 2, v - k.part.h / 2, k.rot)
            y = min(y, k.cy + ly)
    return y
