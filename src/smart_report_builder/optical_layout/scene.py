"""1 枚のスライドに置く図形の一覧(シーン)。PPTX の書き出しとプレビュー PNG は、同じシーンから作る。

単位はスライドの pt(左上が原点)。側面図(正面図)の縮尺を基準にし、平面図と背面図の
カメラは側面図のカメラ短辺に概ね揃える。枠に入らないときだけ少し下げる。
平面図は選んだときだけ置く。縦長の正面図は右、平面図は左。対向(左右)は側面図と平面図を
同じ縮尺・同じ左右位置で縦に並べ、側面のカメラの真上に平面のカメラが来るようにする。
平面図と背面図は縦に積まず、左から背面図、平面図、側面図の順に横並びにする。
対向(上下)でも平面図は側面図の左隣に残し、背面図はその左へ置く。
対向(左右)は、右端のラベルではみ出した分だけ縮尺を落とさず、視野テキストの下の幅を使う。
照明ラベルは対応する照明の近くに置き、寸法値や他のラベルと重ねない。
横向きカメラの平面図は、レンズ先端からワークまで光軸を引き、カメラと視野を一塊に見せる。
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from .dimensions import LightDims, WdDims, stage_dims, stage_light_dims, stage_wd_dims
from .geometry import StageLayout, ang, norm_deg
from .labels import (Tag, TagPlacer, camera_label_point, drawing_top, camera_label_text, fmt_signed, light_label_text, text_box_size,
                     text_width)
from .library import Part, PartLibrary
from .rearview import REAR_GAP, rear_bbox, rear_items
from .theme import DEFAULT_THEME, LayoutTheme
from .topview import surround_pose, top_bbox, top_bounds, top_items

_ACTIVE_THEME = DEFAULT_THEME


def _theme() -> LayoutTheme:
    return _ACTIVE_THEME


def _axis():
    return _theme().axis


def _ray():
    return _theme().ray


def _light_label():
    return _theme().light_label


def _dim():
    return _theme().dim


def _work():
    return _theme().work


def _note():
    return _theme().note


def _caption():
    return _theme().caption


# 既存コード・試験向けの別名(既定テーマ)
AXIS_COLOR = DEFAULT_THEME.axis
RAY_COLOR = DEFAULT_THEME.ray
LIGHT_LABEL_COLOR = DEFAULT_THEME.light_label
DIM_COLOR = DEFAULT_THEME.dim
WORK_COLOR = DEFAULT_THEME.work
EDGE_COLOR = (90, 90, 90)
NOTE_COLOR = DEFAULT_THEME.note
CAPTION_COLOR = DEFAULT_THEME.caption

CAPTION_H = 14.0
VIEW_GAP = 10.0
COLUMN_GAP = 16.0
MIN_LEFT_W = 110.0
TOP_LABEL_H = 16.0
LABEL_MAX_SHIFT = 24.0     # 照明ラベルがこれより大きく上下にずれたら、反対側も試す(pt)
SETTINGS_SIZE = 7.0


@dataclass
class Pic:
    """図。中心 (cx, cy)・大きさ w × h・回転 rot。crop = 元の図の中で見せる範囲(pt)。"""
    name: str
    part: Part
    cx: float
    cy: float
    w: float
    h: float
    rot: float = 0.0
    crop: tuple[float, float, float, float] | None = None
    flip: bool = False


def cropped_pic(name: str, part: Part, cx: float, cy: float, w: float, h: float, rot: float,
                flip: bool = False) -> Pic:
    """図の余白(寸法を消した跡など)を切り抜いた Pic。見た目の位置は変わらない。"""
    x0, y0, x1, y1 = part.content_box()
    kx, ky = w / part.w, h / part.h
    lx, ly = ((x0 + x1) / 2 - part.w / 2) * kx, ((y0 + y1) / 2 - part.h / 2) * ky
    if flip:
        lx = -lx
    t = math.radians(rot)
    dx, dy = lx * math.cos(t) - ly * math.sin(t), lx * math.sin(t) + ly * math.cos(t)
    return Pic(name, part, cx + dx, cy + dy, max(0.5, (x1 - x0) * kx), max(0.5, (y1 - y0) * ky), rot,
               (x0, y0, x1, y1), flip)


@dataclass
class Box:
    name: str
    x: float
    y: float
    w: float
    h: float
    fill: tuple[int, int, int]
    line: tuple[int, int, int] = EDGE_COLOR
    ellipse: bool = False
    transparency: float = 0.0


@dataclass
class Line:
    name: str
    x1: float
    y1: float
    x2: float
    y2: float
    color: tuple[int, int, int]
    width: float = 0.75
    dash: bool = False
    arrows: bool = False


@dataclass
class Text:
    name: str
    text: str
    x: float
    y: float
    w: float
    h: float
    size: float
    color: tuple[int, int, int]
    align: int = 1
    rot: float = 0.0
    fill: tuple[int, int, int] | None = None
    fill_transparency: float = 0.0
    wrap: bool = False
    kind: str = "label"     # label / dim / caption / settings


@dataclass
class Scene:
    stage: str
    slide_w: float
    slide_h: float
    area: tuple[float, float, float, float]
    scale: float
    views: list[str]
    items: list = field(default_factory=list)
    notes: list[str] = field(default_factory=list)
    front_origin: tuple[float, float] = (0.0, 0.0)
    top_origin: tuple[float, float] | None = None
    rear_origin: tuple[float, float] | None = None
    arrangement: str = "stack"     # stack = 正面図の下に平面図 / columns = 右に正面図、左に平面図
    regions: dict = field(default_factory=dict)

    def labels(self) -> list[Text]:
        return [t for t in self.items if isinstance(t, Text) and t.kind == "label"]


def front_parts_bbox(layout: StageLayout, *, skip_roles: set[str] | None = None) -> tuple[float, float, float, float]:
    """機器本体だけの枠(寸法線・ラベルは含まない)。縦長配置の拡大用。"""
    skip = skip_roles or set()
    x0 = y0 = 1e30
    x1 = y1 = -1e30
    for k in layout.placed:
        if k.role in skip:
            continue
        cx0, cy0, cx1, cy1 = k.part.content_box()
        for sx, sy in (k.to_view(cx0, cy0), k.to_view(cx1, cy0), k.to_view(cx0, cy1), k.to_view(cx1, cy1)):
            x0, x1, y0, y1 = min(x0, sx), max(x1, sx), min(y0, sy), max(y1, sy)
    ww = layout.work_width
    if x1 < x0:
        return -ww / 2, 0.0, ww / 2, 5.0
    return min(x0, -ww / 2), min(y0, 0.0), max(x1, ww / 2), max(y1, 5.0)


def front_bbox(layout: StageLayout, dims) -> tuple[float, float, float, float]:
    x0, y0, x1, y1 = front_parts_bbox(layout)
    for d in dims.values():
        for ln in d.lines:
            pts = [(ln.x1, ln.y1), (ln.x2, ln.y2)]
            if ln.text_mode == 2 and ln.length > 0:
                pts.append((ln.x2 + 14 * (ln.x2 - ln.x1) / ln.length, ln.y2 + 14 * (ln.y2 - ln.y1) / ln.length))
            for sx, sy in pts:
                x0, x1, y0, y1 = min(x0, sx), max(x1, sx), min(y0, sy), max(y1, sy)
    return x0, y0, x1, y1


def _nudge_items(items, dx: float, dy: float) -> None:
    for it in items:
        if isinstance(it, Pic):
            it.cx += dx
            it.cy += dy
        elif isinstance(it, Box):
            it.x += dx
            it.y += dy
        elif isinstance(it, Line):
            it.x1 += dx
            it.y1 += dy
            it.x2 += dx
            it.y2 += dy
        elif isinstance(it, Text):
            it.x += dx
            it.y += dy


def _lens_settings_id(camera_id: str) -> str:
    """設定一覧用のレンズ ID。Cam1-1 → Lens1-1。"""
    if camera_id.startswith("Cam"):
        return "Lens" + camera_id[3:]
    return f"{camera_id}_Lens"


def settings_lines(layout: StageLayout, include_top: bool) -> list[str]:
    """設定一覧は機器の ID と型式だけ(角度・WD・注意は図側で分かるので省く)。"""
    out: list[str] = []
    for c in layout.cameras:
        if c.ok:
            out.append(f"{c.id}:{c.spec.camera_model}")
            if c.spec.lens_model:
                out.append(f"{_lens_settings_id(c.id)}:{c.spec.lens_model}")
        else:
            out.append(c.message)
    for light in layout.lights:
        if light.ok:
            out.append(f"{light.id}:{light.spec.model}")
        else:
            out.append(light.message)
    return [s for s in out if s]


def _wrapped_lines(lines: list[str], width: float, size: float) -> int:
    n = 0
    for s in lines:
        w = text_box_size(s, size)[0]
        n += max(1, math.ceil(w / max(width - 4, 10)))
    return n


def fit_settings(lines: list[str], width: float, max_h: float) -> tuple[list[str], float, float]:
    """設定一覧を範囲に収める: 文字を 7pt → 5.5pt まで小さくし、それでも入らなければ後ろを省く。"""
    size = SETTINGS_SIZE
    while True:
        need = _wrapped_lines(lines, width, size) * size * 1.25 + 4
        if need <= max_h or size <= 5.5:
            break
        size -= 0.5
    if need <= max_h:
        return lines, size, need
    keep = list(lines)
    while len(keep) > 1:
        keep.pop()
        trial = keep + [f"…ほか {len(lines) - len(keep)} 行(全文はアプリの確認画面に表示)"]
        need = _wrapped_lines(trial, width, size) * size * 1.25 + 4
        if need <= max_h:
            return trial, size, need
    return keep, size, min(need, max_h)


@dataclass
class Region:
    x: float
    y: float
    w: float
    h: float

    @property
    def x1(self) -> float:
        return self.x + self.w

    @property
    def y1(self) -> float:
        return self.y + self.h


def _free_top(obstacles, xa: float, xb: float, top: float, bottom: float) -> float:
    """x の範囲 [xa, xb] で、テンプレートの文字(obstacles)より下になる最初の y。"""
    y = top
    mid = top + (bottom - top) * 0.5
    for (ox0, oy0, ox1, oy1) in obstacles:
        if ox0 < xb and ox1 > xa and oy0 < bottom and oy0 <= mid:   # 下半分から始まる注釈などは下端側(_free_bottom)で扱う
            y = max(y, oy1 + 4)
    return y


def _clips_column_bottom(obstacle, slide_h: float) -> bool:
    """列の下端を切る障害物か。「側面図」のような短い見出しは下端扱いにしない。"""
    ox0, oy0, ox1, _oy1 = obstacle
    wide = (ox1 - ox0) >= 120.0
    low = oy0 > slide_h * 0.62
    return low or (wide and oy0 > slide_h * 0.4)


def _bottom_obstacles(obstacles, xa: float, xb: float, top: float, bottom: float, slide_h: float) -> list:
    """x の範囲 [xa, xb] に横で重なる、下側の障害物(注釈など)。"""
    return [o for o in obstacles
            if o[0] < xb and o[2] > xa and o[1] > max(top + 40.0, slide_h * 0.4) and o[1] < bottom
            and _clips_column_bottom(o, slide_h)]


def _free_bottom(obstacles, xa: float, xb: float, top: float, bottom: float, slide_h: float) -> float:
    """x の範囲 [xa, xb] で、下側の障害物(注釈など)の上端 − 4。無ければ bottom。"""
    y = bottom
    for o in obstacles:
        ox0, oy0, ox1, _oy1 = o
        if ox0 < xb and ox1 > xa and oy0 > max(top + 40.0, slide_h * 0.4) and oy0 < bottom and _clips_column_bottom(o, slide_h):
            y = min(y, oy0 - 4)
    return y


def build_scene(lib: PartLibrary, layout: StageLayout, area: tuple[float, float, float, float],
                slide_w: float, slide_h: float, views: list[str] | None = None, scale: float | None = None,
                show_settings: bool = True, prefix: str = "OL_", obstacles: list | None = None,
                arrangement: str | None = None, show_lwd: bool = True,
                show_wd: bool = True, theme: LayoutTheme | None = None) -> Scene:
    """1 ステージのシーンを作る。

    arrangement:
      "stack"    縦長の範囲: 正面図、その下に平面図(選んだとき)、いちばん下に設定一覧。
      "portrait" 縦向きスライド: 視野情報の下の全幅(_stack)と、題名下〜注釈上の全体(障害物を避けて右寄せ)を比べて大きい方。
      "columns"  横長の範囲(横向きのスライド): 正面図を右の列(右寄せ)、平面図と設定一覧を左の列。
                 obstacles(テンプレートの文字の範囲)を避けて、左右の列の境目を縮尺が最大になる位置に決める。
      None       範囲の形で決める(横長 = columns)。
    ラベルは 1 行で、はみ出す分も含めて範囲に収まるように縮尺を決める(ラベルが図に押し付けられないように)。
    """
    global _ACTIVE_THEME
    prev_theme = _ACTIVE_THEME
    _ACTIVE_THEME = theme or DEFAULT_THEME
    try:
        views = list(views or layout.stage.views or ["front"])
        from .model import is_top_pattern

        if is_top_pattern(layout.stage.pattern):
            # 上面配置は平面図を主図にする。側面図は全台が同じ向きに重なるので描かない。
            do_front = False
            do_top = True
            do_rear = "rear" in views
        else:
            do_front = "front" in views
            do_top = "top" in views
            do_rear = "rear" in views
        if not do_front and not do_top and not do_rear:
            do_front = True
        L, T, W, H = area
        if arrangement is None:
            arrangement = "columns" if (slide_w > slide_h or W > 1.3 * H) else "stack"
        if arrangement == "portrait" and not obstacles:
            arrangement = "stack"
        notes: list[str] = []
        ctx = _Ctx(lib, layout, area, slide_w, slide_h, do_front, do_top, scale if scale and scale > 0 else None,
                   prefix, obstacles or [])
        def make_dims(sc_hint):
            d = stage_dims(layout, sc_hint) if do_front else {}
            if do_front and show_lwd:          # 照明の LWD の寸法線(カメラの寸法と同じ描き方)
                d.update(stage_light_dims(layout, sc_hint))
            if do_front and show_wd:           # カメラの WD(レンズ先端 → ワーク)の寸法線: 長さ・LWD の寸法線の外側
                d.update(stage_wd_dims(layout, d, sc_hint))
            return d

        ctx.do_rear = do_rear
        ctx.make_dims = make_dims
        ctx.tops = top_items(lib, layout, notes) if do_top else []
        ctx.rears = rear_items(lib, layout, notes) if do_rear else []
        ctx.rbox = rear_bbox(ctx.rears)
        sl = settings_lines(layout, do_top) if show_settings else []
        sl += [n for n in notes if n not in sl]
        ctx.settings = sl
        ctx.tbox = top_bbox(ctx.tops) if do_top else (0.0, 0.0, 0.0)
        ctx.tbounds = top_bounds(ctx.tops) if do_top else (0.0, 0.0, 0.0, 0.0)
        if do_top and any(c.azimuth is not None for c in layout.cameras if c.ok):
            x0, x1, y0, y1 = ctx.tbounds
            ctx.tbox = (x0, x1, max(y1 - y0, 0.0))
        # 寸法線の間隔はスライド上の pt で確保する(dimensions.dim_gaps)。間隔は縮尺に、縮尺は間隔に依存するので、
        # 縮尺がほぼ変わらなくなるまで数回作り直す(1 回目は従来の mm 固定の間隔)
        s_hint = ctx.fixed
        scene = None
        for _ in range(4):
            ctx.dims = make_dims(s_hint)
            ctx.fbox = front_bbox(layout, ctx.dims) if do_front else (0.0, 0.0, 0.0, 0.0)
            if arrangement == "portrait":
                scene = _portrait(ctx)
            else:
                scene = _columns(ctx) if arrangement == "columns" else _stack(ctx)
            if ctx.fixed or not do_front:
                break
            if ctx.right_angle_fitted:
                break
            if s_hint and abs(scene.scale - s_hint) <= 0.02 * s_hint:
                break
            s_hint = scene.scale
        portrait_fitted = arrangement == "portrait" and ctx.right_angle_fitted
        if not portrait_fitted:
            _tidy_scene_labels(scene, ctx)
        if _front_is_wide(ctx) and ctx.do_front and not ctx.right_angle_fitted:
            _facing_drop_into_gap(scene, ctx)
        if do_front and not portrait_fitted:
            _split_camera_cable_dims(scene, layout, prefix)
        if do_front and (ctx.layout.stage.pattern or "") in (
            "T字(側面)", "Y字(側面)", "X字(側面)", "X字斜め(側面)", "自由配置",
        ):
            _recenter_front_above_settings(scene, ctx)
            _lift_settings_off_drawings(scene, ctx)
        scene.notes = layout.notes + [n for n in notes if n not in layout.notes]
        return scene
    finally:
        _ACTIVE_THEME = prev_theme


@dataclass
class _Ctx:
    lib: PartLibrary
    layout: StageLayout
    area: tuple
    slide_w: float
    slide_h: float
    do_front: bool
    do_top: bool
    fixed: float | None
    P: str
    obstacles: list
    dims: dict = field(default_factory=dict)
    tops: list = field(default_factory=list)
    settings: list = field(default_factory=list)
    fbox: tuple = (0.0, 0.0, 0.0, 0.0)
    tbox: tuple = (0.0, 0.0, 0.0)
    tbounds: tuple = (0.0, 0.0, 0.0, 0.0)
    do_rear: bool = False
    rears: list = field(default_factory=list)
    rbox: tuple = (0.0, 0.0, 0.0)
    make_dims: object = None
    right_angle_fitted: bool = False

    @property
    def n_views(self) -> int:
        return int(self.do_front) + int(self.do_top) + int(self.do_rear)

    @property
    def below_fixed_h(self) -> float:
        """平面図・背面図の見出しとラベルの高さ(縮尺によらない分。平面図と背面図の間の隙間も含む)。"""
        cap = CAPTION_H if self.n_views > 1 else 0.0
        h = 0.0
        if self.do_top:
            h += cap + self.top_label_h
        if self.do_rear:
            h += cap + TOP_LABEL_H + (VIEW_GAP if self.do_top else 0.0)
        return h

    @property
    def below_mm_h(self) -> float:
        """平面図・背面図の図の高さ(mm)の合計。"""
        return (self.th if self.do_top else 0.0) + (self.rh if self.do_rear else 0.0)

    @property
    def rw(self):
        return self.rbox[1] - self.rbox[0]

    @property
    def rh(self):
        return self.rbox[2]

    @property
    def top_label_h(self) -> float:
        """平面図のラベルの高さ。カメラの背面が左右に近い(100mm 未満)と、ラベルが 2 段以上になる。"""
        xs = sorted(c.rear[0] for c in self.layout.cameras if c.ok)
        rows = run = 1
        for a, b in zip(xs, xs[1:]):
            run = run + 1 if b - a < 100 else 1
            rows = max(rows, run)
        return TOP_LABEL_H * rows

    @property
    def fw(self):
        return self.fbox[2] - self.fbox[0]

    @property
    def fh(self):
        return self.fbox[3] - self.fbox[1]

    @property
    def tw(self):
        return self.tbox[1] - self.tbox[0]

    @property
    def th(self):
        return self.tbox[2]

    def new_scene(self, s: float, arrangement: str) -> Scene:
        views = (["front"] if self.do_front else []) + (["top"] if self.do_top else []) + \
            (["rear"] if self.do_rear else [])
        sc = Scene(self.layout.stage.name, self.slide_w, self.slide_h, self.area, s, views)
        sc.arrangement = arrangement
        return sc


def _floor(s: float) -> float:
    return max(0.02, math.floor(s * 1000) / 1000)


def _axis_box(it) -> tuple[float, float, float, float] | None:
    """回転を無視した軸平行の配置枠(cx±w/2 または x..x+w)。"""
    if hasattr(it, "cx") and hasattr(it, "w"):
        return (it.cx - it.w / 2, it.cy - it.h / 2, it.cx + it.w / 2, it.cy + it.h / 2)
    if hasattr(it, "x") and hasattr(it, "w") and getattr(it, "x", None) is not None:
        return (it.x, getattr(it, "y", 0.0), it.x + it.w, getattr(it, "y", 0.0) + getattr(it, "h", 0.0))
    if hasattr(it, "x1"):
        return (it.x1, it.y1, it.x2, it.y2)
    return None


def _item_box(it) -> tuple[float, float, float, float] | None:
    if isinstance(it, (Pic, Text)):
        if isinstance(it, Pic):
            cx, cy = it.cx, it.cy
        else:
            cx, cy = it.x + it.w / 2, it.y + it.h / 2
        t = math.radians(it.rot)
        cos_t, sin_t = math.cos(t), math.sin(t)
        pts = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                x, y = sx * it.w / 2, sy * it.h / 2
                pts.append((cx + x * cos_t - y * sin_t, cy + x * sin_t + y * cos_t))
    elif isinstance(it, Box):
        pts = [(it.x, it.y), (it.x + it.w, it.y + it.h)]
    elif isinstance(it, Line):
        pts = [(it.x1, it.y1), (it.x2, it.y2)]
    else:
        return None
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    return min(xs), min(ys), max(xs), max(ys)


def _content_box(items, tags) -> tuple[float, float, float, float]:
    """正面図の図形とラベル(範囲に収める前の位置)を全部含む枠(pt)。"""
    x0 = y0 = 1e30
    x1 = y1 = -1e30
    names = {t.name: t for t in tags}
    for it in items:
        b = _item_box(it)
        if b is None:
            continue
        if isinstance(it, Text) and it.name in names and names[it.name].wanted_x is not None:
            t = names[it.name]
            b = (t.wanted_x, t.y, t.wanted_x + t.w, t.y + t.h)
        x0, y0, x1, y1 = min(x0, b[0]), min(y0, b[1]), max(x1, b[2]), max(y1, b[3])
    return x0, y0, x1, y1


def _fit_front(ctx: _Ctx, region: Region, s_cap: float, align: str, placer_factory, vfrac: float = 0.25,
               extra_h=0.0, margins=None):
    """正面図を region に置く。ラベル・寸法の文字のはみ出し(余白 ml, mr, mt, mb)も含めて収まるよう、
    縮尺と位置を繰り返し合わせる。extra_h(s) = 正面図の下に置くもの(平面図など)の高さ。
    戻り値 (s, ox, oy, items, placer, margins)。"""
    fx0, fy0, fx1, fy1 = ctx.fbox
    fw, fh = max(ctx.fw, 1e-6), max(ctx.fh, 1e-6)
    eh0 = extra_h(0.0) if callable(extra_h) else 0.0
    eh1 = (extra_h(1.0) - eh0) if callable(extra_h) else 0.0
    ml, mr, mt, mb = margins or (0.0, 0.0, 0.0, 0.0)
    # 対向(上下)級の極端な縦長だけ寸法余白の上限を抑え、高さを図本体へ回す
    very_tall = ctx.do_front and ctx.fh > 2.0 * max(ctx.fw, 1.0)
    v_margin_cap = 0.04 if very_tall else 0.4
    spill = 18.0 if very_tall else 0.5  # 縦長は寸法のはみ出しを許容して本体を大きくする
    best = None
    fitted = None
    for _ in range(8):
        want = (ml, mr, mt, mb)
        # ラベルの余白は合わせて範囲の 6 割まで(それ以上は範囲の端に寄せて置く)
        k = min(1.0, region.w * 0.6 / max(ml + mr, 1e-6))
        ml, mr = ml * k, mr * k
        k = min(1.0, region.h * v_margin_cap / max(mt + mb, 1e-6))
        mt, mb = mt * k, mb * k
        if ctx.fixed:
            s = ctx.fixed
        else:
            s = _floor(min(s_cap, (region.w - ml - mr) / fw, (region.h - mt - mb - eh0) / (fh + eh1)))
        if align == "right":
            dx0 = region.x1 - mr - s * fw
        elif align == "left":
            dx0 = region.x + ml
        else:
            dx0 = region.x + ml + ((region.w - ml - mr) - s * fw) / 2
        free_h = region.h - mt - mb - s * fh - (extra_h(s) if callable(extra_h) else 0.0)
        dy0 = region.y + mt + max(0.0, free_h) * vfrac
        ox, oy = dx0 - s * fx0, dy0 - s * fy0
        placer = placer_factory()
        tmp = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        _front(tmp, ctx.layout, ctx.dims, s, ox, oy, placer, ctx.P)
        cb = _content_box(tmp.items, placer.tags)
        n = (max(0.0, dx0 - cb[0]), max(0.0, cb[2] - (dx0 + s * fw)),
             max(0.0, dy0 - cb[1]), max(0.0, cb[3] - (dy0 + s * fh)))
        cur = (s, ox, oy, tmp.items, placer, n)
        best = cur
        below = extra_h(s) if callable(extra_h) else 0.0      # 正面図の下に置くもの(平面図など)の分も残す
        ok = cb[0] >= region.x - spill and cb[2] <= region.x1 + spill and cb[1] >= region.y - spill and \
            cb[3] <= region.y1 - below + spill
        if ok and (fitted is None or s > fitted[0]):
            fitted = cur
        if ctx.fixed or all(abs(a - b) < 0.5 for a, b in zip(n, want)):
            break
        ml, mr, mt, mb = n
    return fitted or best


def _fit_scale(width: float, height: float, bw: float, bh: float, fixed: float | None = None) -> float:
    """幅×高さの枠に bw×bh(mm) を収める縮尺。列分割の見込み用で、1.0 を上限にする。"""
    if fixed:
        return fixed
    if bw <= 0 or bh <= 0:
        return 1.0
    return _floor(max(0.02, min(1.0, width / bw, height / max(bh, 1e-6))))


def _fit_scale_fill(width: float, height: float, bw: float, bh: float, fixed: float | None = None) -> float:
    """平面図・背面図を枠いっぱいに収める縮尺。小さいワークでも余白に合わせて拡大する。"""
    if fixed:
        return fixed
    if bw <= 0 or bh <= 0:
        return 1.0
    return _floor(max(0.02, min(width / bw, height / max(bh, 1e-6))))


SETTINGS_COL_W = 118.0


def _side_pair_widths(ctx: _Ctx, width: float) -> tuple[float, float]:
    """平面図と背面図を横に並べるときの幅。縦横比で分け、どちらも潰れない下限を残す。"""
    inner = max(width - COLUMN_GAP, 40.0)
    top_share = max(ctx.tw, 1.0) / max(ctx.th, 1.0)
    rear_share = max(ctx.rw, 1.0) / max(ctx.rh, 1.0)
    top_w = inner * top_share / max(top_share + rear_share, 1e-6)
    min_rear = min(max(inner * 0.34, 72.0), inner * 0.48)
    min_top = min(max(inner * 0.42, 84.0), inner * 0.64)
    if inner - top_w < min_rear:
        top_w = inner - min_rear
    if top_w < min_top:
        top_w = min(min_top, inner - 36.0)
    return top_w, max(inner - top_w, 36.0)


def _top_region_scale(ctx: _Ctx, region: Region, multi: bool) -> float:
    cap = CAPTION_H if multi else 0.0
    draw_h = max(region.h - cap - ctx.top_label_h, 16.0)
    return _fit_scale_fill(region.w, draw_h, ctx.tw, ctx.th, ctx.fixed)


def _side_scale(ctx: _Ctx, width: float, height: float) -> float:
    """平面図・背面図を width×height に収める縮尺(正面図とは独立)。

    両方あるときは横並びにした縮尺を返す(見込み用)。狭いときだけ高さを分ける。
    実際の配置は _place_left_side_views で帯ごとに独立縮尺にする。
    """
    if ctx.fixed:
        return ctx.fixed
    if ctx.do_top and ctx.do_rear:
        if width >= 150.0:
            top_w, rear_w = _side_pair_widths(ctx, width)
            return min(
                _fit_scale(top_w, height, ctx.tw, ctx.th),
                _fit_scale(rear_w, height, ctx.rw, ctx.rh),
            )
        h_top = height * 0.55
        h_rear = height * 0.45
        s_top = _fit_scale(width, h_top, ctx.tw, ctx.th)
        s_rear = _fit_scale(width, h_rear, ctx.rw, ctx.rh)
        return min(s_top, s_rear)
    if ctx.do_top:
        return _fit_scale(width, height, ctx.tw, ctx.th)
    if ctx.do_rear:
        return _fit_scale(width, height, ctx.rw, ctx.rh)
    return 1.0


def _top_only_scene(ctx: _Ctx, arrangement: str) -> Scene:
    """上面配置など、平面図だけを描画域いっぱいに置く。"""
    L, T, W, H = ctx.area
    hs, ssize, sl = 0.0, SETTINGS_SIZE, ctx.settings
    if sl:
        sl, ssize, hs = fit_settings(sl, min(W * 0.42, 220.0), H * 0.28)
    band = Region(L, T, W, max(H - hs - 6.0, 48.0))
    s = _fit_scale_fill(band.w, max(band.h - CAPTION_H - ctx.top_label_h, 20.0), ctx.tw, ctx.th, ctx.fixed)
    sc = ctx.new_scene(s, arrangement)
    _place_one_side_view(sc, ctx, band, "top", False)
    if sl:
        sc.items.append(Text(ctx.P + "settings", "\n".join(sl), L, T + H - hs, min(W * 0.42, 220.0), hs,
                             ssize, _note(), wrap=True, kind="settings"))
    return sc


def _stack(ctx: _Ctx) -> Scene:
    """縦長の範囲: 正面図 → 平面図 → 設定一覧。

    正面図と平面図は共有縮尺にしない。正面図は単体時と同じ条件で最大化し、
    平面図は設定一覧の右(取れなければ正面図本体の下の残り)で独立に合わせる。
    """
    if ctx.do_top and not ctx.do_front and not ctx.do_rear:
        return _top_only_scene(ctx, "stack")
    L, T, W, H = ctx.area
    hs, ssize, sl = 0.0, SETTINGS_SIZE, ctx.settings
    if sl:
        sl, ssize, hs = fit_settings(sl, W, H * 0.35)
    multi = ctx.n_views > 1
    below = ctx.do_top or ctx.do_rear
    s_cap = 1.0
    cap_h = CAPTION_H if ctx.do_front and multi else 0.0
    region = Region(L, T + cap_h, W, H - hs - cap_h)

    def factory():
        return TagPlacer(L, L + W, T, T + H - hs)

    settings_box = (L, T + H - hs, W, hs)
    ws = (max(text_width(t, ssize) for t in sl) + 8) if sl else 0.0
    # 注記が長くても設定幅に上限を付け、右に平面図スロットを残す
    ws_fit = min(ws, W * 0.40) if ws else 0.0

    # 平面・背面スロットを先に決め、正面図フィット時にブロックする(ラベル重なり防止)
    side_slot = None
    if below and ws_fit >= 40.0 and ws_fit + 48.0 < W:
        settings_box = (L, T + H - hs, ws_fit, hs)
        sx = L + ws_fit + 8.0
        sw = L + W - sx
        # 設定高だけより高くし、平面・背面を読める帯にする
        want = 96.0 + (40.0 if (ctx.do_top and ctx.do_rear) else 0.0)
        if ctx.do_top:
            want = max(want, min(H * 0.28, ctx.th * 0.40))
        if ctx.do_rear:
            want = max(want, min(H * 0.18, ctx.rh * 0.35))
        sh = max(hs, min(want, H * 0.36))
        sy = T + H - sh
        side_slot = (sx, sy, sw, sh)

    if ctx.do_front:
        # 下段は独立縮尺なので extra_h で正面図を縛らない
        vfrac = 0.5 if (ctx.layout.stage.pattern or "") in (
            "T字(側面)", "Y字(側面)", "X字(側面)", "X字斜め(側面)", "自由配置",
        ) else 0.25
        s, ox, oy, items, placer, _ = _fit_front(ctx, region, s_cap, "center", factory, vfrac, 0.0)
        # 設定を左下に寄せて図を大きくする(平面図ありでも同じ)。
        # 側スロットは後で置き、重なるラベルは配置後にずらす(先に塞ぐと正面図が潰れる)。
        if sl and not ctx.fixed and ws_fit >= 40.0:
            sbox = (L, T + H - hs, ws_fit, hs)
            full = Region(L, T, W, H)

            def factory2():
                p = TagPlacer(L, L + W, T, T + H)
                p.block(sbox[0], sbox[1], sbox[2], sbox[3])
                return p

            best = None
            for align in ("center", "right"):
                s_try = 1.0
                while s_try > s * 1.02:
                    cand = _fit_front(ctx, full, s_try, align, factory2, 0.25)
                    boxes = [b for b in (_item_box(it) for it in cand[3]) if b]
                    boxes += [(t.x, t.y, t.x + t.w, t.y + t.h) for t in cand[4].tags if t.text]
                    boxes += [_axis_box(it) for it in cand[3] if _axis_box(it)]
                    sb = (sbox[0], sbox[1], sbox[0] + sbox[2], sbox[1] + sbox[3])
                    in_area = all(b[0] >= L - 0.5 and b[2] <= L + W + 0.5 for b in boxes)
                    if in_area and not any(_boxes_hit(b, sb, 3.0) > 0 for b in boxes):
                        if cand[0] > s * 1.02 and (best is None or cand[0] > best[0]):
                            best = cand
                        break
                    s_try = min(s_try, cand[0]) * 0.95
            if best is not None:
                s, ox, oy, items, placer, _ = best
                settings_box = sbox
        # 中心基準の配置枠が範囲外なら縮尺を下げて収める
        if not ctx.fixed:
            for _ in range(12):
                axis = [b for it in items if (b := _axis_box(it))]
                if not axis:
                    break
                raw_l = min(b[0] for b in axis)
                raw_r = max(b[2] for b in axis)
                if raw_l >= L - 0.5 and raw_r <= L + W + 0.5:
                    break
                s_try = _floor(s * 0.96)
                if s_try >= s:
                    break
                s, ox, oy, items, placer, _ = _fit_front(ctx, region, s_try, "center", factory, 0.25, 0.0)
    else:
        s = _side_scale(ctx, W, H - hs - ctx.below_fixed_h)
        items, placer, ox, oy = [], factory(), 0.0, region.y

    sc = ctx.new_scene(s, "stack")
    P = ctx.P
    if ctx.do_front:
        if multi:
            fy_top = oy + s * ctx.fbox[1]
            sc.items.append(Text(P + "caption_front", "正面図(横から)", L, fy_top - CAPTION_H, 120, CAPTION_H, 9,
                                 _caption(), kind="caption"))
        sc.items.extend(items)
        sc.front_origin = (ox, oy)

    if side_slot is not None:
        sx, sy, sw, sh = side_slot
        # 帯ごとに独立縮尺(左列と同じ考え方)。設定は別枠なので予約しない
        dummy = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        used = _place_left_side_views(
            dummy, ctx, Region(sx, sy, sw, sh), None, ssize, 0.0, multi,
        )
        sc.items.extend(dummy.items)
        sc.top_origin = dummy.top_origin
        sc.rear_origin = dummy.rear_origin
        y = sy + used
        _separate_side_labels(sc, sx, sy, sw, sh)
    elif below:
        # 図本体の下端から設定までの残り(ラベル帯は食い込ませてよい)
        y = (oy + s * ctx.fbox[3] + VIEW_GAP) if ctx.do_front else region.y
        avail = max(settings_box[1] - y - 4.0, 28.0)
        band = Region(L, y, W, avail)
        dummy = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        used = _place_left_side_views(dummy, ctx, band, None, ssize, 0.0, multi)
        sc.items.extend(dummy.items)
        sc.top_origin = dummy.top_origin
        sc.rear_origin = dummy.rear_origin
        y = y + used
        _separate_side_labels(sc, L, y - used, W, used)

    if sl:
        sc.items.append(Text(P + "settings", "\n".join(sl), settings_box[0], settings_box[1], settings_box[2],
                             settings_box[3], ssize, _note(), wrap=True, kind="settings"))
    return sc


def _separate_side_labels(sc: Scene, sx: float, sy: float, sw: float, sh: float) -> None:
    """平面・背面のラベルと正面図ラベルが重なるとき、正面図ラベルを側スロット外へずらす。"""
    front_labels = []
    side_boxes = []
    for it in sc.items:
        if not isinstance(it, Text) or it.kind != "label":
            continue
        box = (it.x, it.y, it.x + it.w, it.y + it.h)
        if "平面_" in it.name or "背面_" in it.name:
            side_boxes.append(box)
        else:
            front_labels.append(it)
    if not front_labels or not side_boxes:
        return
    slot = (sx, sy, sx + sw, sy + sh)
    for lab in front_labels:
        for _ in range(10):
            lb = (lab.x, lab.y, lab.x + lab.w, lab.y + lab.h)
            hits_side = any(_boxes_hit(lb, sb, 1.0) > 0 for sb in side_boxes)
            hits_slot = _boxes_hit(lb, slot, 1.0) > 0
            if not hits_side and not hits_slot:
                break
            # 側スロットの左へ(設定側)、だめなら上へ
            lab.x = max(0.0, sx - lab.w - 4.0)
            lb = (lab.x, lab.y, lab.x + lab.w, lab.y + lab.h)
            if any(_boxes_hit(lb, sb, 1.0) > 0 for sb in side_boxes) or _boxes_hit(lb, slot, 1.0) > 0:
                lab.y = max(0.0, sy - lab.h - 4.0)


def _fit_avoiding(ctx: _Ctx, region: Region, blocks, s_hi: float, s_lo: float, aligns=("right", "center")):
    """region に正面図を置き、図・ラベルが blocks(x0, y0, x1, y1)に重ならない最大の縮尺を探す。
    s_lo より 2% 以上大きくならなければ None。"""
    def factory():
        p = TagPlacer(region.x, region.x1, region.y, region.y1)
        for b in blocks:
            p.block(b[0], b[1], b[2] - b[0], b[3] - b[1])
        return p

    best = None
    for align in aligns:
        s_try = s_hi
        while s_try > s_lo * 1.02:
            cand = _fit_front(ctx, region, s_try, align, factory, 0.0)
            boxes = [b for b in (_item_box(it) for it in cand[3]) if b]
            boxes += [(t.x, t.y, t.x + t.w, t.y + t.h) for t in cand[4].tags if t.text]
            if not any(_boxes_hit(b, o, 3.0) > 0 for b in boxes for o in blocks):
                if cand[0] > s_lo * 1.02 and (best is None or cand[0] > best[0]):
                    best = cand
                break
            s_try = min(s_try, cand[0]) * 0.95
    return best


def _portrait(ctx: _Ctx) -> Scene:
    """縦向きのスライド。次の 2 通りを作って縮尺の大きい方を使う(どちらも上下の並び = "stack")。
    (a) 視野情報などの文字の下の全幅に、正面図 → 平面図 → 設定一覧(_stack。設定一覧は左下の文字幅だけ)。
    (b) 題名の下〜注釈の上の全体に正面図を置き、視野情報・「側面図」などの文字と左下の設定一覧には重ねない
        (縦長の図は視野情報の右横から下へ伸ばせる)。平面図ありは (a) のみ。"""
    ctx.right_angle_fitted = False
    pattern = ctx.layout.stage.pattern or "並列"
    if ((pattern == "直角" and ctx.do_front
            and (ctx.do_top or ctx.do_rear) and ctx.slide_h > ctx.slide_w)
            or (pattern in ("並列", "対向(上下)", "対向(左右)", "V字")
                and (ctx.do_front or ctx.do_top or ctx.do_rear)
                and ctx.slide_h > ctx.slide_w)):
        from .portrait_right_angle import portrait_right_angle

        custom = portrait_right_angle(ctx)
        if custom is not None:
            ctx.right_angle_fitted = True
            return custom
    L, T, W, H = ctx.area
    B = T + H
    full_area, full_obst = ctx.area, ctx.obstacles
    ty = _free_top(full_obst, L, L + W, T, B)
    try:
        ctx.area = (L, ty, W, B - ty)
        ctx.obstacles = []
        a = _stack(ctx)
    finally:
        ctx.area, ctx.obstacles = full_area, full_obst
    a.area = full_area
    if ctx.fixed or ctx.do_top or ctx.do_rear or not ctx.do_front or ty <= T + 1:
        return a
    sl, ssize, hs = ctx.settings, SETTINGS_SIZE, 0.0
    if sl:
        sl, ssize, hs = fit_settings(sl, W, H * 0.35)
    ws = (max(text_width(t, ssize) for t in sl) + 8) if sl else 0.0
    blocks = [tuple(o) for o in full_obst]
    region = Region(L, T, W, H)
    if sl and ws <= W * 0.45:
        sbox = (L, B - hs, L + ws, B)
        blocks.append(sbox)
    elif sl:
        sbox = (L, B - hs, L + W, B)
        region = Region(L, T, W, H - hs)
    else:
        sbox = None
    c = _fit_avoiding(ctx, region, blocks, 1.0, a.scale)
    if c is None or c[0] <= a.scale * 1.03:
        return a
    s, ox, oy, items, placer, _ = c
    sc = ctx.new_scene(s, "stack")
    sc.area = full_area
    sc.items.extend(items)
    sc.front_origin = (ox, oy)
    if sbox:
        sc.items.append(Text(ctx.P + "settings", "\n".join(sl), sbox[0], sbox[1], sbox[2] - sbox[0], sbox[3] - sbox[1],
                             ssize, _note(), wrap=True, kind="settings"))
    return sc


def _left_info_right_edge(obstacles, L: float, W: float, T: float, B: float) -> float:
    """左上の視野情報など、左ペインに残す文字の右端。"""
    right = L + MIN_LEFT_W
    for ox0, oy0, ox1, oy1 in obstacles:
        if ox0 < L + W * 0.55 and oy1 > T and oy0 < B:
            right = max(right, ox1)
    return right


def _front_draw_left(sc: Scene, prefix: str) -> float:
    """正面図の図・寸法・ラベルの左端。平面図・背面図・見出し・設定は見ない。"""
    left = 1e30
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith(prefix + "平面_") or name.startswith(prefix + "背面_"):
            continue
        if getattr(it, "kind", "") in ("settings", "caption"):
            continue
        box = _item_box(it)
        if box:
            left = min(left, box[0])
    return left


SIDE_CLEAR = 10.0
LIGHT_TOP_CLEAR = 16.0
TOP_COMBINED_FILL = 1.0    # 組み合わせ平面図は側面図の縮尺を上限にする


def _has_top_lights(ctx: _Ctx) -> bool:
    return any("発光面" in getattr(it, "name", "") for it in ctx.tops)


def _side_clearance(ctx: _Ctx) -> float:
    return LIGHT_TOP_CLEAR if _has_top_lights(ctx) else SIDE_CLEAR


def _side_region_score(ctx: _Ctx, region: Region, multi: bool) -> float:
    if region.w < 60.0 or region.h < 40.0:
        return 0.0
    cap = CAPTION_H if multi else 0.0
    clear = _side_clearance(ctx)
    draw_h = max(region.h - cap - ctx.top_label_h - clear - 4.0, 20.0)
    width = region.w
    if ctx.settings and region.x - ctx.area[0] < SETTINGS_COL_W:
        draw_h = max(draw_h - 42.0, 20.0)
    if ctx.do_top and ctx.do_rear:
        if width >= 150.0:
            top_w, rear_w = _side_pair_widths(ctx, width)
            return min(
                _fit_scale_fill(top_w, draw_h, ctx.tw, ctx.th),
                _fit_scale_fill(rear_w, draw_h, ctx.rw, ctx.rh),
            )
        return min(
            _fit_scale_fill(width, draw_h * 0.55, ctx.tw, ctx.th),
            _fit_scale(width, draw_h * 0.45, ctx.rw, ctx.rh),
        )
    if ctx.do_top:
        return _fit_scale_fill(width, draw_h, ctx.tw, ctx.th)
    if ctx.do_rear:
        return _fit_scale(width, draw_h, ctx.rw, ctx.rh)
    return 1.0


def _region_hits_obstacle(region: Region, obstacles, pad: float) -> bool:
    box = (region.x, region.y, region.x1, region.y1)
    for ox0, oy0, ox1, oy1 in obstacles:
        if box[0] < ox1 + pad and ox0 < box[2] + pad and box[1] < oy1 + pad and oy0 < box[3] + pad:
            return True
    return False


def _best_side_region(ctx: _Ctx, sc: Scene, left: Region, multi: bool) -> Region:
    """正面図の左に残った空きも使い、平面図・背面図がいちばん大きくなる矩形を選ぶ。

    候補:
      1) 視野テキストと「側面図」の下で、左端から正面図手前まで
      2) 視野テキストの下、「側面図」の右
      3) 視野テキストの右で、題名付近から注釈手前まで
    """
    if not ctx.do_front or not (ctx.do_top or ctx.do_rear) or left.w <= 0:
        return left
    L, T, W, H = ctx.area
    area_bottom = T + H
    bottom = _free_bottom(ctx.obstacles, L, L + W * 0.55, T, area_bottom, ctx.slide_h)
    bottom = max(bottom, left.y1, left.y + 40.0)
    front_left = _front_draw_left(sc, ctx.P)
    x1 = min(L + W, front_left - COLUMN_GAP)
    if x1 < L + 60.0:
        return left
    clear = _side_clearance(ctx)
    below_y = max(T, _free_top(ctx.obstacles, L, x1, T, bottom)) + clear
    wide = Region(L, below_y, x1 - L, max(bottom - below_y, 40.0))
    # 「側面図」など短い見出しの右。見出しの下まで下げずに高さを取る
    label_right = L
    text_bottom = T
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 > L + W * 0.55 or oy1 <= T or oy0 >= bottom:
            continue
        if (oy1 - oy0) >= 36.0 or (ox1 - ox0) >= 120.0:
            text_bottom = max(text_bottom, oy1)
        elif ox0 < L + W * 0.4:
            label_right = max(label_right, ox1)
    beside_label_y = text_bottom + clear
    # 見出しがこの帯に掛かるときだけ右へ寄せる。見出しより下なら左端から使う
    label_blocks = False
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 < L + W * 0.4 and (oy1 - oy0) < 36.0 and (ox1 - ox0) < 120.0 and oy1 > beside_label_y and oy0 < bottom:
            label_blocks = True
            label_right = max(label_right, ox1)
    beside_label_x = L if not label_blocks else min(max(label_right + clear, L), x1 - 60.0)
    beside_label_y = max(beside_label_y, _free_top(ctx.obstacles, beside_label_x, x1, text_bottom, bottom))
    beside_label = Region(beside_label_x, beside_label_y, x1 - beside_label_x, max(bottom - beside_label_y, 40.0))
    # 平面図と背面図を横に並べるときは、「側面図」より下の広い帯も候補にする
    low = None
    if ctx.do_top and ctx.do_rear:
        low_y = text_bottom
        for ox0, oy0, ox1, oy1 in ctx.obstacles:
            if ox0 < L + W * 0.4 and (oy1 - oy0) < 36.0 and (ox1 - ox0) < 120.0 and oy1 > text_bottom - 4.0:
                low_y = max(low_y, oy1)
        low_y = max(low_y, text_bottom) + clear
        low = Region(L, low_y, max(x1 - L, 40.0), max(bottom - low_y, 40.0))
    fov_right = _left_info_right_edge(ctx.obstacles, L, W, T, T + H)
    beside_x = min(max(fov_right + clear, L), x1 - 60.0)
    header_y = T
    front_reg = sc.regions.get("front")
    if front_reg:
        header_y = max(header_y, front_reg[1])
    beside_y = max(header_y, _free_top(ctx.obstacles, beside_x, x1, header_y, bottom))
    beside = Region(beside_x, beside_y, x1 - beside_x, max(bottom - beside_y, 40.0))
    cands = [wide, beside_label, beside, left]
    if low is not None:
        cands.append(low)
    best = left
    best_score = -1.0
    for cand in cands:
        if cand.w < 60.0 or cand.h < 40.0:
            continue
        if _region_hits_obstacle(cand, ctx.obstacles, 2.0):
            continue
        opened = _open_settings_column(ctx, left, cand)
        score = _side_region_score(ctx, opened, multi)
        if ctx.do_top and ctx.do_rear and opened.w < 200.0:
            score *= 0.40
        if score > best_score + 1e-6:
            best, best_score = opened, score
    chosen = best if best_score > 0 else left
    return _open_settings_column(ctx, left, chosen)


def _side_items_bottom(sc: Scene, prefix: str, fallback: float) -> float:
    bottom = fallback
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith(prefix + "平面_") or name.startswith(prefix + "背面_"):
            box = _item_box(it)
            if box:
                bottom = max(bottom, box[3])
    return bottom


def _settings_slot(left: Region, side: Region, side_bottom: float, obstacles=None) -> Region:
    """設定一覧の置き場。左に読める幅があれば「側面図」の下、なければ平面図の下。"""
    below_y = side_bottom + 6.0
    remain = left.y1 - below_y
    strip_w = side.x - left.x - 6.0
    if strip_w >= 100.0 and left.y1 - left.y >= 36.0:
        y = side.y
        for ox0, oy0, ox1, oy1 in obstacles or []:
            if ox0 < left.x + strip_w and ox1 > left.x and oy1 > y and oy0 < side.y1:
                y = max(y, oy1 + 4.0)
        if side.y1 - y >= 36.0:
            return Region(left.x, y, strip_w, side.y1 - y)
    if remain >= 36.0:
        w = max(left.w, side.x1 - left.x, 60.0)
        return Region(left.x, below_y, w, remain)
    if strip_w >= 140.0 and left.y1 - left.y >= 36.0:
        return Region(left.x, left.y, strip_w, max(left.y1 - left.y, 20.0))
    if remain >= 20.0:
        w = max(left.w, side.x1 - left.x, 60.0)
        return Region(left.x, below_y, w, remain)
    if strip_w >= 60.0 and left.y1 - left.y >= 36.0:
        return Region(left.x, left.y, strip_w, max(left.y1 - left.y, 20.0))
    y = min(below_y, left.y1)
    return Region(left.x, y, max(left.w, 40.0), max(left.y1 - y, 8.0))


def _open_settings_column(ctx: _Ctx, left0: Region, side: Region) -> Region:
    """平面図を右へ寄せ、左に設定一覧の幅を空ける。"""
    if not ctx.settings or side.w < 150.0:
        return side
    # 高さが足りるとき、または平面と背面を横に並べるときは幅を残す
    if side.h >= 210.0 or (ctx.do_top and ctx.do_rear and side.w >= 220.0):
        return side
    gap = side.x - left0.x
    if gap >= SETTINGS_COL_W:
        return side
    need = SETTINGS_COL_W - gap
    if side.w - need < 150.0:
        return side
    shifted = Region(side.x + need, side.y, side.w - need, side.h)
    if _region_hits_obstacle(shifted, ctx.obstacles, 2.0):
        return side
    return shifted


def _columns_tall_right(ctx: _Ctx) -> Scene:
    """縦長正面図専用: 左に視野・設定(と平面図)、右半分に正面図をヘッダ〜フッタいっぱいに置く。

    左の視野テキストで右列の上端を下げない。ケーブルは縮尺計算から外し、カメラ本体を大きくする。
    平面図があるときも正面図は同じ右ペイン最大化を使い、平面図だけ左列で独立縮尺にする。
    """
    L, T, W, H = ctx.area
    B = T + H
    # 右ペインは描画域(題名の帯の下〜<注釈>の上)いっぱいを使う。注釈枠には重ねない
    T_right = T
    # 右上の短い注記(「単位」など)とは重ねない: その下から右ペインを始める
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 > L + W * 0.5 and oy0 < T + 60.0 and (oy1 - oy0) < 40.0 and oy1 > T:
            T_right = max(T_right, oy1 + 4.0)
    gap = COLUMN_GAP
    info_right = _left_info_right_edge(ctx.obstacles, L, W, T, B)
    x0 = max(info_right + gap, L + W * 0.36)
    if x0 > L + W - 120.0:                 # 右列が細すぎるときは幅 220pt を確保(文字の下から始まる)
        x0 = min(x0, L + W - 220.0)
    T_right = max(T_right, _free_top(ctx.obstacles, x0, L + W, T_right, B))
    # 下端は列ごと: 右列に横で重なる注釈などの上(注釈を左の列の幅に縮めれば、右列はフッタ手前まで伸びる)
    B_right = _free_bottom(ctx.obstacles, x0, L + W, T_right, B, ctx.slide_h)
    right = Region(x0, T_right, L + W - x0, B_right - T_right)
    # 左の設定・平面図は注釈より上。平面図は本文テキストを避けてから始める
    notes_bottom = B
    for obstacle in ctx.obstacles:
        ox0, oy0, _ox1, _oy1 = obstacle
        if ox0 < L + W * 0.55 and _clips_column_bottom(obstacle, ctx.slide_h):
            notes_bottom = min(notes_bottom, oy0 - 4)
    left_y = T
    if ctx.do_top or ctx.do_rear:
        left_y = _free_top(ctx.obstacles, L, x0 - gap, T, notes_bottom)
    left = Region(L, left_y, max(x0 - gap - L, 40.0), max(notes_bottom - left_y, 40.0))
    body = front_parts_bbox(ctx.layout)
    bw = max(body[2] - body[0], 1.0)
    bh = max(body[3] - body[1], 1.0)
    # ヘッダ〜フッタの高さに本体(+ケーブル)を収める最大縮尺
    s_body = _floor(min(1.0, right.w * 0.98 / bw, right.h * 0.995 / bh))
    _, plan = _columns_plan(ctx, right, left, (0.0, 0.0, 0.0, 0.0))
    right, left, _s_cap, sl, ssize, hs = plan
    blocks = [(o[0], o[1], o[2] - o[0], o[3] - o[1]) for o in ctx.obstacles
              if o[0] >= right.x - 2]
    # 左列(平面・設定)に正面図のラベルを食い込ませない
    if ctx.do_top or ctx.do_rear or sl:
        blocks.append((left.x, left.y, left.w + COLUMN_GAP, left.h))
    multi = ctx.n_views > 1
    cap = CAPTION_H if multi else 0.0
    # 平面・背面があるときは正面図を右へ寄せ、左と中央の空きを側ビューへ回す
    front_align = "right" if (ctx.do_top or ctx.do_rear) else "center"

    def factory():
        p = TagPlacer(right.x, right.x1, T_right, B_right)
        for b in blocks:
            p.block(*b)
        return p

    full_fbox = ctx.fbox
    ctx.fbox = (min(full_fbox[0], body[0]), body[1], max(full_fbox[2], body[2]), body[3])
    try:
        fregion = Region(right.x, right.y + cap, right.w, max(right.h - cap, 40.0))
        s, ox, oy, items, placer, _ = _fit_front(
            ctx, fregion, s_body, front_align, factory, 0.0, margins=(0.0, 0.0, 0.0, 0.0),
        )
    finally:
        ctx.fbox = full_fbox

    # 図全体の上端を題名直下へ(ヘッダ〜フッタを使い切る)
    tops = [_item_box(it)[1] for it in items if _item_box(it)]
    if tops:
        shift = min(tops) - (right.y + cap + 1.0)
        if abs(shift) > 0.5:
            _nudge_items(items, 0.0, -shift)
            oy -= shift
            for tag in placer.tags:
                tag.y -= shift

    sc = ctx.new_scene(s, "columns")
    sc.area = (L, T_right, W, B_right - T_right)
    sc.regions = {"front": (right.x, right.y, right.w, right.h), "left": (left.x, left.y, left.w, left.h)}
    P = ctx.P
    if multi:
        sc.items.append(Text(P + "caption_front", "正面図(横から)", max(right.x, ox + s * ctx.fbox[0]), right.y,
                             120, CAPTION_H, 9, _caption(), kind="caption"))
    sc.items.extend(items)
    sc.front_origin = (ox, oy)
    left0 = left
    left = _best_side_region(ctx, sc, left0, multi)
    sc.regions["left"] = (left.x, left.y, left.w, left.h)
    top_h = _place_left_side_views(sc, ctx, left, sl, ssize, hs, multi)
    if sl:
        slot = _settings_slot(left0, left, _side_items_bottom(sc, P, left.y + top_h), ctx.obstacles)
        front_x = sc.regions.get("front", (L + W, 0, 0, 0))[0]
        if slot.x + slot.w > front_x - 4.0:
            slot = Region(slot.x, slot.y, max(front_x - 4.0 - slot.x, 40.0), slot.h)
        sl, ssize, hs = fit_settings(ctx.settings, slot.w, slot.h)
        sy = slot.y
        sc.items.append(Text(P + "settings", "\n".join(sl), slot.x, sy, slot.w, min(hs, slot.y1 - sy),
                             ssize, _note(), wrap=True, kind="settings"))
    return sc


def _short_left_labels(ctx: _Ctx, text_bottom: float) -> list[tuple[float, float, float, float]]:
    """視野テキストより下にある「側面図」などの短い見出し。"""
    L, _T, W, H = ctx.area
    out = []
    for o in ctx.obstacles:
        if o[0] < L + W * 0.4 and (o[3] - o[1]) < 36.0 and (o[2] - o[0]) < 120.0 and o[3] > text_bottom - 4.0 and o[1] < ctx.area[1] + H:
            out.append(o)
    return out


def _side_camera_short_mm(ctx: _Ctx, owner: str) -> float:
    for cam in ctx.layout.cameras:
        if cam.ok and cam.camera is not None and cam.id == owner:
            return min(cam.camera.part.w, cam.camera.part.h)
    return 0.0


def _view_camera_mm(items, owner: str) -> float:
    sizes = []
    for it in items:
        if getattr(it, "owner", "") == owner and "カメラ" in getattr(it, "name", ""):
            sizes.append(max(it.w, it.h))
    return max(sizes) if sizes else 0.0


def _matched_view_scale(ctx: _Ctx, front_scale: float | None, which: str) -> float | None:
    """側面図のカメラ短辺に、平面図・背面図のカメラ背面が概ね揃う縮尺。"""
    if ctx.fixed:
        return ctx.fixed
    if not front_scale or front_scale <= 0 or not ctx.do_front:
        return None
    items = ctx.tops if which == "top" else ctx.rears
    ratios = []
    for cam in ctx.layout.cameras:
        if not cam.ok:
            continue
        side = _side_camera_short_mm(ctx, cam.id)
        view = _view_camera_mm(items, cam.id)
        if side > 1.0 and view > 1.0:
            ratios.append(side / view)
    if not ratios:
        return front_scale
    return front_scale * min(ratios)


def _reference_scale(sc: Scene, ctx: _Ctx, which: str = "top") -> float | None:
    """側面図があるときの、平面図または背面図の上限縮尺。"""
    if ctx.fixed:
        return ctx.fixed
    if ctx.do_front and sc.scale and sc.scale > 0:
        return _matched_view_scale(ctx, sc.scale, which)
    return None


def _cap_to_reference(s: float, ref: float | None) -> float:
    if ref is None:
        return s
    return _floor(min(s, ref))


def _place_aligned_top(sc: Scene, ctx: _Ctx, ox: float, top_bottom: float, multi: bool) -> float:
    """平面図を側面図と同じ縮尺・同じ左右原点で、指定下端の上に置く。戻り値 = 平面図の上端。"""
    P = ctx.P
    s = sc.scale
    surround = any(c.azimuth is not None for c in ctx.layout.cameras if c.ok)
    tx0, tx1, ty0, ty1 = ctx.tbounds
    th = max(ty1 - ty0, 1.0) if surround else ctx.th
    cap = CAPTION_H if multi else 0.0
    label_h = ctx.top_label_h
    if surround:
        toy = top_bottom - label_h - s * ty1
        top_y = toy + s * ty0
    else:
        toy = top_bottom - label_h - s * th / 2
        top_y = toy - s * th / 2
    cap_y = top_y - cap - 1.0
    if multi:
        sc.items.append(Text(P + "caption_top", "平面図" if surround else "平面図(上から)", ox + s * tx0, cap_y, 120, CAPTION_H, 9, _caption(),
                             kind="caption"))
    sc.top_origin = (ox, toy)
    tp = TagPlacer(ox + s * tx0 - 8.0, ox + s * tx1 + 8.0, cap_y, top_bottom + 4.0)
    _top(sc, ctx.layout, ctx.tops, s, ox, toy, tp, P)
    return cap_y


def _facing_band_scale(ctx: _Ctx, band: Region, span_w: float, top_mm: float, front_mm: float,
                      overhead: float) -> tuple[float, float]:
    """対向の帯に、同じ縮尺の側面図+平面図を収める見込み。

    背面図の幅は縮尺に使わない。側面図+平面図の大きさは、背面図を足しても同じにする。
    """
    s = ctx.fixed or 1.0
    # 平面図があるときは背面図の幅で縮尺を落とさない。平面図が無い正面+背面は、これまでどおり背面図の幅を残す
    reserve_rear = ctx.do_rear and not ctx.do_top
    if not ctx.fixed:
        for _ in range(6 if reserve_rear else 1):
            rear_s = _matched_view_scale(ctx, s, "rear") or s
            rear_w = (ctx.rw * rear_s + 18.0) if reserve_rear else 0.0
            pair_w = max(band.w - (rear_w + COLUMN_GAP if rear_w else 0.0), 60.0)
            s_w = pair_w / max(span_w, 1.0)
            s_h = max(band.h - overhead, 20.0) / max(top_mm + front_mm, 1.0)
            nxt = _floor(max(0.02, min(s_w, s_h, 1.0)))
            if abs(nxt - s) < 0.004:
                s = nxt
                break
            s = nxt
    rear_w = 0.0
    if ctx.do_rear:
        rear_s = _matched_view_scale(ctx, s, "rear") or s
        rear_w = ctx.rw * rear_s + 18.0
    return s, rear_w


def _facing_right_limit(ctx: _Ctx) -> float:
    L, _T, W, _H = ctx.area
    return min(ctx.slide_w - 4.0, L + W + 28.0)


def _facing_pair_boxes(sc: Scene, ctx: _Ctx) -> list[tuple[float, float, float, float]]:
    boxes = []
    for it in sc.items:
        if getattr(it, "kind", "") == "settings":
            continue
        name = getattr(it, "name", "") or ""
        if name.startswith(ctx.P + "背面_") or name.endswith("caption_rear"):
            continue
        box = _item_box(it)
        if box:
            boxes.append(box)
    return boxes


def _rear_row_width(ctx: _Ctx, s: float) -> float:
    """背面図を横一列に置いたときの幅。ラベル幅は縮尺で縮まない。"""
    rears = ctx.rears
    if not rears:
        return 0.0
    gap = max(s * REAR_GAP, 8.0)
    total = gap * (len(rears) - 1)
    for t in rears:
        x_lo, x_hi, _ = t.extent()
        total += max(s * (x_hi - x_lo), text_width(_rear_label(t), REAR_LABEL_SIZE) + 4.0)
    return total


def _facing_rear_need(ctx: _Ctx, scale: float) -> float:
    """側面図の縮尺に合わせた背面図が、横一列で要る幅。"""
    rear_s = _matched_view_scale(ctx, scale, "rear") or scale
    return max(_rear_row_width(ctx, rear_s), text_width("背面図(後ろから)", 9) + 8.0, 56.0)


def _facing_rear_slot(sc: Scene, ctx: _Ctx, band: Region, bottom: float, clear: float) -> Region:
    """側面図と平面図の左に残った幅へ、背面図の枠を置く。"""
    boxes = _facing_pair_boxes(sc, ctx)
    pair_left = min((b[0] for b in boxes), default=band.x + 80.0)
    slot_w = max(pair_left - 4.0 - band.x, 36.0)
    rear_y = band.y
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 < band.x + slot_w and ox1 > band.x and oy1 > band.y and oy0 < bottom:
            rear_y = max(rear_y, oy1 + clear)
    rear_y = min(rear_y, max(bottom - 56.0, band.y))
    return Region(band.x, rear_y, slot_w, max(bottom - rear_y, 48.0))


def _facing_item_boxes(sc: Scene, *, drawings_only: bool = False) -> list[tuple[float, float, float, float]]:
    boxes = []
    for it in sc.items:
        if getattr(it, "kind", "") == "settings":
            continue
        if drawings_only and isinstance(it, Text):
            continue
        box = _item_box(it)
        if box:
            boxes.append(box)
    return boxes


def _facing_pull_in_right(sc: Scene, ctx: _Ctx) -> None:
    """右端からはみ出したラベルを内側へ戻し、図本体だけがはみ出すときは左へ寄せる。

    ラベルが右へ伸びただけで縮尺を落とすと、対向の図が幅も高さも余らせて小さくなる。
    """
    limit = _facing_right_limit(ctx)
    for it in sc.items:
        if isinstance(it, Text) and it.x + it.w > limit + 0.2:
            it.x = max(4.0, limit - it.w)
    boxes = _facing_item_boxes(sc, drawings_only=True)
    if not boxes:
        return
    overflow = max(b[2] for b in boxes) - limit
    if overflow <= 0.5:
        return
    L, _T, _W, _H = ctx.area
    text_bottom, text_right = _text_block_bottom(ctx)
    top_boxes = [
        box for it in sc.items
        for box in [_item_box(it)]
        if box and (
            (getattr(it, "name", "") or "").startswith(ctx.P + "平面_")
            or (getattr(it, "name", "") or "").endswith("caption_top")
        )
    ]
    min_left = L - 8.0
    if top_boxes and min(b[1] for b in top_boxes) < text_bottom - 1.0:
        min_left = max(min_left, text_right + SIDE_CLEAR)
        top_left = min(b[0] for b in top_boxes)
    else:
        top_left = min(b[0] for b in boxes)
    shift = min(overflow + 0.5, max(0.0, top_left - min_left))
    if shift <= 0.5:
        return
    moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
    _nudge_items(moving, -shift, 0.0)
    if sc.front_origin:
        sc.front_origin = (sc.front_origin[0] - shift, sc.front_origin[1])
    if sc.top_origin:
        sc.top_origin = (sc.top_origin[0] - shift, sc.top_origin[1])


def _facing_content_floor(ctx: _Ctx) -> float:
    """視野テキストと左の「側面図」より下。設定一覧と正面図だけの対向はここから置く。"""
    L, T, W, _H = ctx.area
    text_bottom, _text_right = _text_block_bottom(ctx)
    floor = text_bottom
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 < L + W * 0.45 and oy1 > text_bottom - 1.0 and (oy1 - oy0) < 40.0:
            floor = max(floor, oy1)
    return floor


def _facing_drop_into_gap(sc: Scene, ctx: _Ctx) -> None:
    """対向の図の下に注釈までの空きが残っているときは、図を下げて余白を減らす。"""
    L, T, W, H = ctx.area
    bottom = _free_bottom(ctx.obstacles, L, L + W, T, T + H, ctx.slide_h)
    boxes = _facing_item_boxes(sc)
    if not boxes:
        return
    # 背面図の下端ではなく、側面図と平面図の下端で空きを見る。背面図を足しても図の位置を背面図なしに合わせる
    pair_boxes = []
    if ctx.do_top and ctx.do_rear:
        for it in sc.items:
            if getattr(it, "kind", "") == "settings":
                continue
            name = getattr(it, "name", "") or ""
            if name.startswith(ctx.P + "背面_") or name.endswith("caption_rear"):
                continue
            box = _item_box(it)
            if box:
                pair_boxes.append(box)
    gap_boxes = pair_boxes or boxes
    gap = bottom - max(b[3] for b in gap_boxes) - 4.0
    settings = next((it for it in sc.items if getattr(it, "name", "") == ctx.P + "settings"), None)
    if gap > 8.0:
        moving = [
            it for it in sc.items
            if getattr(it, "kind", "") != "settings"
            and not (
                ctx.do_top and ctx.do_rear and (
                    (getattr(it, "name", "") or "").startswith(ctx.P + "背面_")
                    or (getattr(it, "name", "") or "").endswith("caption_rear")
                )
            )
        ]
        _nudge_items(moving, 0.0, gap)
        if sc.front_origin:
            sc.front_origin = (sc.front_origin[0], sc.front_origin[1] + gap)
        if sc.top_origin:
            sc.top_origin = (sc.top_origin[0], sc.top_origin[1] + gap)
    if gap > 8.0 and settings is not None and (ctx.do_top or ctx.do_rear):
        floor = _facing_content_floor(ctx) + 4.0
        settings.x = ctx.area[0]
        settings.y = floor
        sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
        drawn = _facing_item_boxes(sc)
        if any(_boxes_hit(sbox, box, 2.0) > 0 for box in drawn):
            # 背面図と重なるときは、背面図を設定一覧の下へずらす
            rear_items = [it for it in sc.items if (getattr(it, "name", "") or "").startswith(ctx.P + "背面_")
                          or (getattr(it, "name", "") or "").endswith("caption_rear")]
            rear_boxes = [b for b in (_item_box(it) for it in rear_items) if b]
            if rear_boxes and any(_boxes_hit(sbox, box, 2.0) > 0 for box in rear_boxes):
                shift = settings.y + settings.h + 4.0 - min(b[1] for b in rear_boxes)
                if shift > 0.5 and max(b[3] for b in rear_boxes) + shift <= bottom + 1.0:
                    _nudge_items(rear_items, 0.0, shift)
    # 寸法が注釈の上端を越えていたら、設定一覧に当たらない範囲で上げる
    boxes = _facing_item_boxes(sc)
    if not boxes:
        return
    overflow = max(b[3] for b in boxes) - bottom
    if overflow <= 0.5:
        return
    ceiling = _facing_content_floor(ctx) + 4.0
    if settings is not None:
        ceiling = max(ceiling, settings.y + settings.h + 2.0)
    room = min(b[1] for b in boxes) - ceiling
    lift = min(overflow, max(0.0, room))
    if lift <= 0.5:
        return
    moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
    _nudge_items(moving, 0.0, -lift)
    if sc.front_origin:
        sc.front_origin = (sc.front_origin[0], sc.front_origin[1] - lift)
    if sc.top_origin:
        sc.top_origin = (sc.top_origin[0], sc.top_origin[1] - lift)


def _columns_wide_stack(ctx: _Ctx) -> Scene:
    """対向(左右): 側面図と平面図を同じ縮尺・同じ左右位置で縦に並べる。背面図は横へ置く。"""
    # 背面図を足しても、側面図+平面図の縮尺は背面図なしと同じにする
    if ctx.do_rear and ctx.do_top and ctx.do_front and not ctx.fixed:
        ctx.do_rear = False
        try:
            base = _columns_wide_stack(ctx)
        finally:
            ctx.do_rear = True
        saved = ctx.fixed
        ctx.fixed = base.scale
        try:
            sc = _columns_wide_stack_once(ctx)
            _facing_pull_in_right(sc, ctx)
            return sc
        finally:
            ctx.fixed = saved
    if ctx.fixed:
        sc = _columns_wide_stack_once(ctx)
        _facing_pull_in_right(sc, ctx)
        return sc
    saved = ctx.fixed
    sc = _columns_wide_stack_once(ctx)
    _facing_pull_in_right(sc, ctx)
    try:
        for _ in range(7):
            if _facing_stack_clear(sc, ctx):
                return sc
            # 背面図との重なりだけでは、側面図と平面図の縮尺を落とさない
            if ctx.do_rear and _facing_pair_clear(sc, ctx):
                return sc
            nxt = _floor(sc.scale * 0.94)
            if nxt >= sc.scale - 1e-6 or nxt < 0.04:
                return sc
            ctx.fixed = nxt
            sc = _columns_wide_stack_once(ctx)
            _facing_pull_in_right(sc, ctx)
        return sc
    finally:
        ctx.fixed = saved


def _facing_stack_clear(sc: Scene, ctx: _Ctx) -> bool:
    """対向の平面図・側面図が視野テキストや範囲外にかかっていないか。"""
    L, T, W, H = ctx.area
    text_bottom, text_right = _text_block_bottom(ctx)
    for it in sc.items:
        if getattr(it, "kind", "") == "settings":
            continue
        box = _item_box(it)
        if not box:
            continue
        # 右のラベルは範囲の余白まで使ってよい。スライド外へは出さない
        limit = min(ctx.slide_w - 4.0, L + W + 28.0)
        if box[2] > limit or box[0] < L - 8.0:
            return False
        name = getattr(it, "name", "") or ""
        rear_name = name.startswith(ctx.P + "背面_") or name.endswith("caption_rear")
        if ctx.do_rear and not rear_name:
            rear_boxes = [
                _item_box(other) for other in sc.items
                if (getattr(other, "name", "") or "").startswith(ctx.P + "背面_")
                or (getattr(other, "name", "") or "").endswith("caption_rear")
            ]
            rear_boxes = [b for b in rear_boxes if b]
            if rear_boxes and box[0] < max(b[2] for b in rear_boxes) + 2.0 and box[2] > min(b[0] for b in rear_boxes) - 2.0:
                if _boxes_hit(box, (min(b[0] for b in rear_boxes), min(b[1] for b in rear_boxes),
                                    max(b[2] for b in rear_boxes), max(b[3] for b in rear_boxes)), 1.5) > 0:
                    return False
        if rear_name:
            for o in ctx.obstacles:
                if _boxes_hit(box, o, 1.5) > 0:
                    return False
        if name.startswith(ctx.P + "平面_") or name.endswith("caption_top"):
            for o in ctx.obstacles:
                if _boxes_hit(box, o, 1.5) > 0:
                    return False
            if box[1] < text_bottom - 1.0 and box[0] < text_right + 2.0:
                return False
    return True


def _facing_pair_clear(sc: Scene, ctx: _Ctx) -> bool:
    """側面図と平面図だけを見る。背面図のはみ出しでは縮尺を落とさない。"""
    L, T, W, H = ctx.area
    text_bottom, text_right = _text_block_bottom(ctx)
    for it in sc.items:
        if getattr(it, "kind", "") == "settings":
            continue
        name = getattr(it, "name", "") or ""
        if name.startswith(ctx.P + "背面_") or name.endswith("caption_rear"):
            continue
        box = _item_box(it)
        if not box:
            continue
        limit = min(ctx.slide_w - 4.0, L + W + 28.0)
        if box[2] > limit or box[0] < L - 8.0:
            return False
        if name.startswith(ctx.P + "平面_") or name.endswith("caption_top"):
            for o in ctx.obstacles:
                if _boxes_hit(box, o, 1.5) > 0:
                    return False
            if box[1] < text_bottom - 1.0 and box[0] < text_right + 2.0:
                return False
    return True


def _columns_wide_stack_once(ctx: _Ctx) -> Scene:
    """対向(左右)を、今の縮尺上限で 1 回置く。"""
    L, T, W, H = ctx.area
    B = T + H
    obst = ctx.obstacles
    clear = SIDE_CLEAR
    text_bottom, text_right = _text_block_bottom(ctx)
    bottom = _free_bottom(obst, L, L + W, T, B, ctx.slide_h)
    multi = ctx.n_views > 1
    cap = CAPTION_H if multi else 0.0
    labels = _short_left_labels(ctx, text_bottom)
    settings_w = 118.0 if ctx.settings else 0.0

    fx0, fy0, fx1, fy1 = ctx.fbox
    tx0, tx1, th = ctx.tbox if ctx.do_top else (fx0, fx1, 0.0)
    span_w = max(max(fx1, tx1) - min(fx0, tx0), 1.0)
    top_mm = ctx.th if ctx.do_top else 0.0
    front_mm = ctx.fh if ctx.do_front else 0.0
    overhead = 0.0
    if ctx.do_top:
        overhead += cap + ctx.top_label_h + VIEW_GAP
    if ctx.do_front and multi:
        overhead += cap

    # 平面図があるときは、側面図と平面図を背面図なしと同じ帯・同じ縮尺で置く。背面図はあとで左の空きへ置く
    band = Region(L + 2.0, T, max(W - 4.0, 120.0), max(bottom - T, 60.0))
    s, rear_w = _facing_band_scale(ctx, band, span_w, top_mm, front_mm, overhead)
    right_limit = min(ctx.slide_w - 4.0, L + W + 28.0)
    pair_x = band.x
    rear_slot = None
    if ctx.do_rear and not ctx.do_top:
        rear_w = max(rear_w, text_width("背面図(後ろから)", 9) + 8.0, 72.0)
        rear_y = band.y
        for ox0, oy0, ox1, oy1 in obst:
            if ox0 < band.x + rear_w and ox1 > band.x and oy1 > band.y and oy0 < bottom:
                rear_y = max(rear_y, oy1 + clear)
        rear_y = min(rear_y, max(bottom - 56.0, band.y))
        rear_slot = Region(band.x, rear_y, rear_w, max(bottom - rear_y, 48.0))
        pair_x = band.x + rear_w + COLUMN_GAP
    if ctx.do_top and not ctx.fixed:
        top_room = max(right_limit - max(pair_x, text_right + clear), 80.0)
        s = min(s, _floor(top_room / max(tx1 - tx0, 1.0)))
    pair_w = max(band.x1 - pair_x, 60.0)
    top_need = (cap + s * top_mm + ctx.top_label_h + VIEW_GAP) if ctx.do_top else 0.0
    front_region = Region(pair_x, band.y + top_need + cap, pair_w, max(band.h - top_need - cap, 40.0))

    def factory():
        p = TagPlacer(L, L + W, T, B)
        for o in obst:
            p.block(o[0], o[1], o[2] - o[0], o[3] - o[1])
        for o in labels:
            p.block(o[0], o[1], o[2] - o[0], o[3] - o[1])
        if rear_slot is not None:
            p.block(rear_slot.x, rear_slot.y, rear_slot.w, rear_slot.h)
        return p

    s_fit, ox, oy, items, placer, _ = _fit_front(
        ctx, front_region, s if not ctx.fixed else ctx.fixed, "center", factory, 0.08,
    )
    if not ctx.fixed and s_fit < s - 1e-6:
        s = s_fit
    sc = ctx.new_scene(s, "stack")
    sc.area = (L, T, W, bottom - T)
    P = ctx.P
    front_boxes = [b for b in (_item_box(it) for it in items) if b]
    front_top = min((b[1] for b in front_boxes), default=front_region.y)
    front_bottom = max((b[3] for b in front_boxes), default=front_region.y1)
    front_left = min((b[0] for b in front_boxes), default=front_region.x)
    if multi and ctx.do_front:
        cap_y = max(band.y, front_top - CAPTION_H - 1.0)
        sc.items.append(Text(P + "caption_front", "正面図(横から)", front_left, cap_y,
                             120, CAPTION_H, 9, _caption(), kind="caption"))
    sc.items.extend(items)
    sc.front_origin = (ox, oy)
    sc.regions = {"front": (front_region.x, front_region.y - cap, front_region.w, front_region.h + cap)}

    def _drawing_boxes():
        out = []
        for it in sc.items:
            if getattr(it, "kind", "") == "settings":
                continue
            b = _item_box(it)
            if b:
                out.append(b)
        return out

    if ctx.do_top:
        top_limit = front_top - (CAPTION_H + 2.0 if multi else 2.0)
        # 平面図が帯の上へはみ出すときは、揃えたまま下へずらしてから置く
        top_need_now = (cap + s * top_mm + ctx.top_label_h + VIEW_GAP)
        if top_limit - top_need_now < band.y - 0.5:
            down = band.y - (top_limit - top_need_now)
            moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
            _nudge_items(moving, 0.0, down)
            oy += down
            sc.front_origin = (ox, oy)
            front_boxes = [b for b in (_item_box(it) for it in items) if b]
            front_top = min((b[1] for b in front_boxes), default=front_top + down)
            front_bottom = max((b[3] for b in front_boxes), default=front_bottom + down)
            top_limit = front_top - (CAPTION_H + 2.0 if multi else 2.0)
        top_top = _place_aligned_top(sc, ctx, ox, top_limit, multi)
        top_boxes = [b for b in (_item_box(it) for it in sc.items if (getattr(it, "name", "") or "").startswith(P + "平面_")) if b]
        if top_boxes:
            top_top = min(top_top, min(b[1] for b in top_boxes))
        sc.regions["left"] = (min((b[0] for b in top_boxes), default=band.x), top_top,
                              max((b[2] for b in top_boxes), default=band.x) - min((b[0] for b in top_boxes), default=band.x),
                              max(top_limit - top_top, 20.0))

    # 平面図の左端を視野テキストの右に揃える。右へ寄せすぎた分は、はみ出さない範囲で左へ戻す
    top_boxes = [b for b in (_item_box(it) for it in sc.items
                             if (getattr(it, "name", "") or "").startswith(P + "平面_")
                             or (getattr(it, "name", "") or "").endswith("caption_top")) if b]
    if top_boxes and min(b[1] for b in top_boxes) < text_bottom - 1.0:
        top_left = min(b[0] for b in top_boxes)
        need = text_right + clear - top_left
        if abs(need) > 0.5:
            moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
            _nudge_items(moving, need, 0.0)
            ox += need
            sc.front_origin = (ox, oy)
            if sc.top_origin:
                sc.top_origin = (ox, sc.top_origin[1])
    hits = [o for b in _drawing_boxes() for o in labels if _boxes_hit(b, o, 2.0) > 0]
    if hits:
        shift_y = 0.0
        for b in _drawing_boxes():
            for o in labels:
                if _boxes_hit(b, o, 2.0) > 0:
                    shift_y = max(shift_y, o[3] + clear - b[1])
        boxes = _drawing_boxes()
        low = max(b[3] for b in boxes) + shift_y
        if shift_y > 0.5 and low <= bottom + 0.5:
            moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
            _nudge_items(moving, 0.0, shift_y)
            oy += shift_y
            sc.front_origin = (ox, oy)
            if sc.top_origin:
                sc.top_origin = (sc.top_origin[0], sc.top_origin[1] + shift_y)

    if rear_slot is not None:
        rear_right = rear_slot.x1 + 2.0
        for it in sc.items:
            if not isinstance(it, Text) or it.kind != "label":
                continue
            if (it.name or "").startswith(P + "背面_"):
                continue
            if it.x < rear_right and it.x + it.w > rear_slot.x:
                it.x = rear_right
        _place_one_side_view(sc, ctx, rear_slot, "rear", multi)
        sc.regions["rear"] = (rear_slot.x, rear_slot.y, rear_slot.w, rear_slot.h)
    elif ctx.do_rear:
        min_rear = _facing_rear_need(ctx, sc.scale)
        pair_boxes = _facing_pair_boxes(sc, ctx)
        pair_left = min((b[0] for b in pair_boxes), default=band.x + min_rear)
        # 左の空きが足りないときは、縮尺を落とさず側面図と平面図を右へ寄せる
        need = band.x + min_rear + 4.0 - pair_left
        if need > 0.5 and pair_boxes:
            pair_right = max(b[2] for b in pair_boxes)
            room = max(0.0, _facing_right_limit(ctx) - pair_right)
            shift = min(need, room)
            if shift > 0.5:
                moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
                _nudge_items(moving, shift, 0.0)
                ox += shift
                sc.front_origin = (ox, oy)
                if sc.top_origin:
                    sc.top_origin = (sc.top_origin[0] + shift, sc.top_origin[1])
        rear_slot = _facing_rear_slot(sc, ctx, band, bottom, clear)
        if ctx.settings:
            label_bottom = max([o[3] for o in labels], default=text_bottom)
            settings_top = max(text_bottom, label_bottom) + 4.0
            # 設定一覧の高さを残してから背面図を置く
            rear_floor = settings_top + 76.0
            if rear_slot.y < rear_floor:
                cut = rear_floor - rear_slot.y
                rear_slot = Region(rear_slot.x, rear_floor, rear_slot.w, max(rear_slot.h - cut, 40.0))
        rear_right = rear_slot.x1 + 2.0
        # 背面図にかかったラベルは、背面図の右へ寄せる
        for it in sc.items:
            if not isinstance(it, Text) or it.kind != "label":
                continue
            if (it.name or "").startswith(P + "背面_"):
                continue
            if it.x < rear_right and it.x + it.w > rear_slot.x:
                it.x = rear_right
        _place_one_side_view(sc, ctx, rear_slot, "rear", multi)
        sc.regions["rear"] = (rear_slot.x, rear_slot.y, rear_slot.w, rear_slot.h)

    if ctx.settings:
        label_bottom = max([o[3] for o in labels], default=text_bottom)
        start_y = max(text_bottom, label_bottom) + 4.0
        drawn = _drawing_boxes()
        blocked = list(obst) + drawn
        pair_left = min(
            (
                b[0]
                for it in sc.items
                for b in [_item_box(it)]
                if b and (
                    (getattr(it, "name", "") or "").startswith(P + "平面_")
                    or (getattr(it, "name", "") or "").startswith(P + "Cam")
                    or (getattr(it, "name", "") or "") == P + "ワーク"
                )
            ),
            default=L + W,
        )
        # 一覧は背面図の列に収め、平面図・側面図の下まで広げない
        set_w = min(max(settings_w, 140.0), max(pair_left - L - 8.0, 90.0), max(text_right - L, 90.0))
        slot = Region(L, start_y, set_w, max(bottom - start_y - 4.0, 24.0))
        trial = (slot.x, slot.y, slot.x + slot.w, slot.y + min(56.0, slot.h))
        if any(_boxes_hit(trial, b, 2.0) > 0 for b in blocked):
            left_gap = min((b[0] for b in drawn), default=L) - L - 6.0
            if left_gap >= 90.0:
                slot = Region(L, start_y, min(left_gap, set_w), max(bottom - start_y - 4.0, 24.0))
            else:
                slot = Region(L, min(bottom - 36.0, max(front_bottom + 4.0, start_y)), set_w, 32.0)
        sl, ssize, hs = fit_settings(ctx.settings, slot.w, max(min(slot.h, 72.0), 20.0))
        set_h = min(hs, max(slot.h, 16.0))
        set_box = (slot.x, slot.y, slot.x + slot.w, slot.y + set_h)
        named_hits = []
        for it in sc.items:
            if getattr(it, "kind", "") == "settings":
                continue
            b = _item_box(it)
            if b and _boxes_hit(set_box, b, 2.0) > 0:
                named_hits.append(((getattr(it, "name", "") or ""), b))
        # 図本体に重なるときはその下へ。背面ラベルだけなら、一覧が読める高さが残るときに下へ逃がす。
        # 残らないときは一覧をそのまま置き、あとでラベルをカメラの横へ逃がす。
        drawing_hits = [b for name, b in named_hits if not (name.startswith(P + "背面_") and name.endswith("_ラベル"))]
        label_hits = [b for name, b in named_hits if name.startswith(P + "背面_") and name.endswith("_ラベル")]
        move_hits = drawing_hits or label_hits
        if move_hits:
            below = max(b[3] for b in move_hits) + 4.0
            room = 28.0 if not drawing_hits else 18.0
            if below + room <= bottom:
                slot = Region(L, below, slot.w, max(bottom - below - 2.0, 18.0))
                sl, ssize, hs = fit_settings(ctx.settings, slot.w, max(min(slot.h, 72.0), 18.0))
                set_h = min(hs, max(slot.h, 16.0))
        sc.items.append(Text(P + "settings", "\n".join(sl), slot.x, slot.y, slot.w, set_h,
                             ssize, _note(), wrap=True, kind="settings"))
    return sc


def _combined_top_scale(ctx: _Ctx, width: float, height: float, ref: float | None = None) -> float:
    """組み合わせ平面図の縮尺。側面図があるときはその縮尺を上限にする。"""
    s = _fit_scale_fill(width, height, ctx.tw, ctx.th, ctx.fixed)
    if ctx.fixed:
        return s
    return _cap_to_reference(s, ref)


def _place_left_side_views(sc: Scene, ctx: _Ctx, left: Region, sl, ssize, hs, multi: bool) -> float:
    """平面図・背面図を独立縮尺で置く。戻り値 = 使った高さ。

    両方あるときは縦に積まず、同じ帯へ横並びにする。設定一覧は呼び出し側が残りに載せる。
    """
    if not (ctx.do_top or ctx.do_rear):
        return 0.0
    P = ctx.P
    y = left.y
    # 設定一覧は呼び出し側が図の外へ置く。ここでは平面図・背面図の高さを削らない
    reserve = 0.0
    # 文字や「側面図」とのあいだ、照明の上面図が上へ伸びる分の余白
    inset = LIGHT_TOP_CLEAR if ctx.do_top and _has_top_lights(ctx) else 0.0
    y += inset
    avail = max(left.y1 - y - reserve, 36.0)
    plan_w = max(left.w, 60.0)
    both = ctx.do_top and ctx.do_rear
    cap = CAPTION_H if multi else 0.0
    ref = _reference_scale(sc, ctx, "top")
    # 平面図と背面図は、横に並べても背面図が潰れない幅があるときだけ横並びにする
    if both:
        gap = COLUMN_GAP
        top_w, rear_w = _side_pair_widths(ctx, plan_w)
        if ref:
            # 側面図のカメラ短辺に揃う縮尺で収まる幅を先に確保し、余った幅だけを分ける
            rear_ref = _reference_scale(sc, ctx, "rear") or ref
            top_need = ctx.tw * ref + 10.0
            rear_need = ctx.rw * rear_ref + 10.0
            if plan_w >= top_need + gap + rear_need:
                extra = plan_w - gap - top_need - rear_need
                top_w = top_need + extra * 0.58
                rear_w = plan_w - gap - top_w
            else:
                rear_need = min(plan_w * 0.42, max(rear_need, 56.0))
                if plan_w - gap - rear_need >= 72.0:
                    rear_w = rear_need
                    top_w = plan_w - gap - rear_w
        else:
            rear_need = min(plan_w * 0.58, max(rear_w, min(ctx.rw * 1.6, 180.0)))
            if rear_need > rear_w and plan_w - gap - rear_need >= 84.0:
                rear_w = rear_need
                top_w = plan_w - gap - rear_w
        side_draw_h = max(avail - cap - TOP_LABEL_H, 20.0)
        stack_rear_h = max(avail * 0.50, 108.0)
        stack_draw_h = max(stack_rear_h - cap - TOP_LABEL_H, 20.0)
        side_scale = _fit_scale_fill(rear_w, side_draw_h, ctx.rw, ctx.rh, ctx.fixed)
        stack_scale = _fit_scale_fill(plan_w, stack_draw_h, ctx.rw, ctx.rh, ctx.fixed)
        # 平面図と背面図は縦に積まない
        if plan_w >= 120.0:
            # 左から背面図、平面図。平面図は側面図の左隣に残す
            rear_region = Region(left.x, y, max(rear_w, 36.0), avail)
            top_region = Region(left.x + rear_w + gap, y, max(top_w, 36.0), avail)
            rear_bottom = _place_one_side_view(sc, ctx, rear_region, "rear", multi)
            top_bottom = _place_one_side_view(sc, ctx, top_region, "top", multi)
            return max(top_bottom, rear_bottom) - left.y
        top_bottom = _place_one_side_view(sc, ctx, Region(left.x, y, plan_w, avail), "top", multi)
        return top_bottom - left.y
    top_h = 0.0
    if ctx.do_top:
        top_h = _place_one_side_view(sc, ctx, Region(left.x, y, plan_w, avail), "top", multi) - left.y
    if ctx.do_rear:
        top_h = _place_one_side_view(sc, ctx, Region(left.x, y, plan_w, avail), "rear", multi) - left.y
    return top_h


def _place_one_side_view(sc: Scene, ctx: _Ctx, region: Region, which: str, multi: bool) -> float:
    """平面図または背面図を region に独立縮尺で置く。戻り値 = 置いたものの下端。"""
    P = ctx.P
    y = region.y
    cap = CAPTION_H if multi else 0.0
    if which == "top":
        surround = any(c.azimuth is not None for c in ctx.layout.cameras if c.ok)
        tx0, tx1, ty0, ty1 = ctx.tbounds
        th = max(ty1 - ty0, 1.0) if surround else ctx.th
        cap = CAPTION_H if (multi or surround) else 0.0
        draw_h = max(region.h - cap - ctx.top_label_h, 20.0)
        s_top = _combined_top_scale(ctx, region.w, draw_h, _reference_scale(sc, ctx, "top"))
        if multi or surround:
            sc.items.append(Text(P + "caption_top", "平面図" if surround else "平面図(上から)", region.x, y, 120, CAPTION_H, 9, _caption(),
                                 kind="caption"))
            y += CAPTION_H
        tox = region.x + (region.w - s_top * (tx1 - tx0)) / 2 - s_top * tx0
        toy = (y - s_top * ty0) if surround else (y + s_top * th / 2)
        sc.top_origin = (tox, toy)
        tp = TagPlacer(region.x, max(region.x + 40.0, region.x1 - 4.0), region.y, region.y1)
        n0 = len(sc.items)
        _top(sc, ctx.layout, ctx.tops, s_top, tox, toy, tp, P)
        boxes = [b for b in (_item_box(it) for it in sc.items[n0:]) if b]
        return max([y + s_top * th] + [b[3] for b in boxes])
    draw_h = max(region.h - cap - TOP_LABEL_H, 20.0)
    s_rear = _cap_to_reference(
        _fit_scale_fill(region.w, draw_h, ctx.rw, ctx.rh, ctx.fixed),
        _reference_scale(sc, ctx, "rear"),
    )
    stack = ctx.do_top and _rear_row_width(ctx, s_rear) > region.w + 0.5
    if stack and ctx.rears:
        n = len(ctx.rears)
        each_h = max((region.h - cap - 4.0 * (n - 1)) / n - TOP_LABEL_H, 16.0)
        s_rear = min(s_rear, _floor(each_h / max(ctx.rh, 1.0)))
        widest = max(text_width(_rear_label(t), REAR_LABEL_SIZE) + 4.0 for t in ctx.rears)
        if widest > region.w:
            s_rear = min(s_rear, _floor(max(region.w - 4.0, 12.0) / max(ctx.rw, 1.0)))
    if multi:
        sc.items.append(Text(P + "caption_rear", "背面図(後ろから)", region.x, y, min(120.0, region.w), CAPTION_H, 9, _caption(),
                             kind="caption"))
        y += CAPTION_H
    bottom = _place_rear(sc, ctx, s_rear, region.x, region.x1, y, stack=stack)
    _match_rear_cameras(sc, ctx, region)
    return bottom


def _match_rear_cameras(sc: Scene, ctx: _Ctx, region: Region) -> None:
    """背面図の各カメラを、側面図のそのカメラの短辺に概ね揃える。"""
    if not ctx.do_front or not sc.scale:
        return
    pics = [it for it in sc.items if isinstance(it, Pic) and (it.name or "").startswith(ctx.P + "背面_") and "カメラ" in (it.name or "")]
    if not pics:
        return
    saved = [(it, it.cx, it.cy, it.w, it.h) for it in pics]
    label_saved = [
        (it, it.x) for it in sc.items
        if isinstance(it, Text) and (it.name or "").startswith(ctx.P + "背面_") and (it.name or "").endswith("_ラベル")
    ]
    for cam in ctx.layout.cameras:
        if not cam.ok:
            continue
        placed = next((it for it in sc.items if isinstance(it, Pic) and (it.name or "") == f"{ctx.P}{cam.id}_カメラ"), None)
        target = min(placed.w, placed.h) if placed is not None else _side_camera_short_mm(ctx, cam.id) * sc.scale
        group = [it for it in pics if cam.id in (it.name or "")]
        if target < 4.0 or not group:
            continue
        cur = max(max(it.w, it.h) for it in group)
        if cur < 1.0:
            continue
        factor = target / cur
        if 0.88 <= factor <= 1.12:
            continue
        for it in group:
            it.w = max(0.5, it.w * factor)
            it.h = max(0.5, it.h * factor)
    # 大きくしたカメラ同士が重なるときは、右へずらして枠内に収める
    ordered = sorted(pics, key=lambda it: it.cx)
    for prev, cur_pic in zip(ordered, ordered[1:]):
        # 縦に積んだ背面図は、左右へ押し広げない
        if abs(prev.cy - cur_pic.cy) > min(prev.h, cur_pic.h) * 0.45:
            continue
        gap = (cur_pic.cx - cur_pic.w / 2) - (prev.cx + prev.w / 2)
        if gap < 6.0:
            cur_pic.cx += 6.0 - gap
    right = max(it.cx + it.w / 2 for it in pics)
    limit = min(ctx.slide_w - 4.0, region.x1)
    if right > limit:
        shift = right - limit
        for it in pics:
            it.cx -= shift
        for it in sc.items:
            if isinstance(it, Text) and (it.name or "").startswith(ctx.P + "背面_") and (it.name or "").endswith("_ラベル"):
                it.x -= shift
    # 枠からはみ出す大きさにはしない。側面図と平面図の縮尺は落とさない
    rear_boxes = [
        box for it in sc.items
        if ((getattr(it, "name", "") or "").startswith(ctx.P + "背面_")
            or (getattr(it, "name", "") or "").endswith("caption_rear"))
        for box in [_item_box(it)] if box
    ]
    if rear_boxes and (
        min(b[0] for b in rear_boxes) < region.x - 8.0
        or max(b[2] for b in rear_boxes) > region.x1 + 2.0
    ):
        for it, cx, cy, w, h in saved:
            it.cx, it.cy, it.w, it.h = cx, cy, w, h
        for it, x in label_saved:
            it.x = x


def _front_is_wide(ctx: _Ctx) -> bool:
    """対向(左右)など、正面図が横に長い配置。WD 寸法で縦に伸びても対向左右は横長扱い。"""
    if not ctx.do_front:
        return False
    if (ctx.layout.stage.pattern or "") == "対向(左右)":
        return True
    cams = [c for c in ctx.layout.cameras if getattr(c, "ok", False)]
    if cams and all(abs(abs(getattr(c, "tilt", 0.0)) - 90.0) <= 25.0 for c in cams):
        return True
    return ctx.fw > 1.15 * max(ctx.fh, 1.0)


def _text_block_bottom(ctx: _Ctx) -> tuple[float, float]:
    """左上の視野テキストの下端と右端。短い「側面図」は含めない。"""
    L, T, W, H = ctx.area
    bottom, right = T, L
    for ox0, oy0, ox1, oy1 in ctx.obstacles:
        if ox0 > L + W * 0.55 or oy1 <= T or oy0 >= T + H:
            continue
        if (oy1 - oy0) >= 36.0 and (ox1 - ox0) >= 80.0:
            bottom = max(bottom, oy1)
            right = max(right, ox1)
    return bottom, right


def _facing_front_band(ctx: _Ctx) -> Scene:
    """対向(左右)の正面図だけ。視野テキストの下で、範囲の全幅を使って置く。"""
    L, T, W, H = ctx.area
    B = T + H
    text_bottom, _text_right = _text_block_bottom(ctx)
    bottom = _free_bottom(ctx.obstacles, L, L + W, T, B, ctx.slide_h)
    floor = _facing_content_floor(ctx)
    top = max(T, floor + 4.0) if floor > T + 1.0 else T
    settings_h = 0.0
    settings_x = L
    if ctx.settings:
        side_right = L
        for ox0, oy0, ox1, oy1 in ctx.obstacles:
            if ox0 < L + W * 0.45 and (oy1 - oy0) < 40.0 and oy1 > text_bottom - 1.0:
                side_right = max(side_right, ox1)
        settings_x = side_right + 8.0 if side_right > L + 1.0 else L
        _sl, _ssize, settings_h = fit_settings(ctx.settings, min(180.0, max(W - (settings_x - L), 90.0)), 72.0)
        # 設定一覧は「側面図」の右、図はその下の全幅。高さを残して横幅を使う
        top = max(top, text_bottom + 4.0 + settings_h + 6.0, floor + 4.0)
    region = Region(L, top, W, max(bottom - top, 40.0))

    def factory():
        placer = TagPlacer(L, L + W, T, B)
        for o in ctx.obstacles:
            placer.block(o[0], o[1], o[2] - o[0], o[3] - o[1])
        return placer

    s, ox, oy, items, _placer, _ = _fit_front(ctx, region, ctx.fixed or 1.0, "center", factory, 0.35)
    sc = ctx.new_scene(s, "columns")
    sc.area = (L, T, W, bottom - T)
    sc.items.extend(items)
    sc.front_origin = (ox, oy)
    sc.regions = {"front": (region.x, region.y, region.w, region.h)}
    if ctx.settings:
        drawn = [b for b in (_item_box(it) for it in sc.items) if b]
        draw_top = min((b[1] for b in drawn), default=region.y)
        draw_left = min((b[0] for b in drawn), default=L + W)
        slot_w = min(180.0, max(L + W - settings_x, 90.0))
        slot_y = text_bottom + 4.0
        slot_h = max(min(settings_h, max(draw_top - slot_y - 4.0, 20.0)), 20.0)
        sl, ssize, hs = fit_settings(ctx.settings, slot_w, max(slot_h, 20.0))
        sc.items.append(Text(ctx.P + "settings", "\n".join(sl), settings_x, slot_y, slot_w, min(hs, max(slot_h, hs)),
                             ssize, _note(), wrap=True, kind="settings"))
        sc.regions["left"] = (settings_x, slot_y, slot_w, slot_h)
    return sc


def _ra_union(boxes) -> tuple[float, float, float, float]:
    return (min(b[0] for b in boxes), min(b[1] for b in boxes),
            max(b[2] for b in boxes), max(b[3] for b in boxes))


def _ra_boxes(items) -> list[tuple[float, float, float, float]]:
    return [b for b in (_item_box(it) for it in items) if b is not None]


def _ra_shift(b, dx: float, dy: float):
    return (b[0] + dx, b[1] + dy, b[2] + dx, b[3] + dy)


def _ra_hit(a, b, pad: float = 2.0) -> bool:
    return a[0] < b[2] + pad and b[0] < a[2] + pad and a[1] < b[3] + pad and b[1] < a[3] + pad


def _ra_free_rect(ctx: _Ctx, w: float, h: float, blocked, bounds=None, prefer=None):
    """w×h の矩形を置ける空き。左下、左上、右側の順に探す。"""
    L, T, R, B = bounds or (ctx.area[0], ctx.area[1], ctx.area[0] + ctx.area[2], ctx.area[1] + ctx.area[3])
    if w > R - L + 0.1 or h > B - T + 0.1:
        return None
    xs = {L, R - w}
    ys = {T, B - h}
    for b in blocked:
        xs.update((b[2] + 6.0, b[0] - 6.0 - w))
        ys.update((b[3] + 6.0, b[1] - 6.0 - h))
    xs = sorted(x for x in xs if L - 0.1 <= x <= R - w + 0.1)
    ys = sorted(y for y in ys if T - 0.1 <= y <= B - h + 0.1)
    # 近い候補をまとめて探索数を抑える
    def thin(values, step=8.0):
        out = []
        for v in values:
            if not out or v - out[-1] >= step:
                out.append(v)
        if values and out[-1] != values[-1]:
            out.append(values[-1])
        return out
    xs, ys = thin(xs), thin(ys)
    cands = []
    for x in xs:
        for y in ys:
            if prefer is not None:
                score = prefer(x, y)
            else:
                score = (x - L) + 0.35 * abs((B - h) - y)
            cands.append((score, x, y))
    cands.sort()
    for _, x, y in cands:
        rect = (x, y, x + w, y + h)
        if not any(_ra_hit(rect, b, 3.0) for b in blocked):
            return rect
    return None


def _ra_settings(ctx: _Ctx, blocked, allow_truncate: bool = False):
    if not ctx.settings:
        return None
    L, T, W, H = ctx.area
    obstacles = list(ctx.obstacles) + list(blocked)
    for size in (7.0, 6.5, 6.0, 5.5):
        w = min(W, max(text_width(line, size) for line in ctx.settings) + 8.0)
        h = _wrapped_lines(ctx.settings, w, size) * size * 1.25 + 4.0
        rect = _ra_free_rect(ctx, w, h, obstacles)
        if rect is not None:
            return Text(ctx.P + "settings", "\n".join(ctx.settings), rect[0], rect[1], w, h,
                        size, _note(), wrap=True, kind="settings")
    # 一覧を 2 列に分けても全文を残す
    n = len(ctx.settings)
    if n >= 4:
        half = (n + 1) // 2
        cols = [ctx.settings[:half], ctx.settings[half:]]
        size = 6.0
        widths = [max(text_width(line, size) for line in col) + 8.0 for col in cols]
        w = sum(widths)
        h = half * size * 1.25 + 4.0
        rect = _ra_free_rect(ctx, w, h, obstacles)
        if rect is not None:
            return [
                Text(ctx.P + ("settings" if i == 0 else "settings_2"), "\n".join(col),
                     rect[0] + sum(widths[:i]), rect[1], widths[i], h, size, _note(), wrap=True, kind="settings")
                for i, col in enumerate(cols)
            ]
    if allow_truncate:
        for w in (180.0, 130.0, 100.0):
            for h in (80.0, 56.0, 36.0, 24.0):
                rect = _ra_free_rect(ctx, w, h, obstacles)
                if rect is not None:
                    sl, size, hs = fit_settings(ctx.settings, w, h)
                    return Text(ctx.P + "settings", "\n".join(sl), rect[0], rect[1], w, hs,
                                size, _note(), wrap=True, kind="settings")
    return False


def _ra_add_settings(sc: Scene, settings) -> None:
    if settings:
        sc.items.extend(settings if isinstance(settings, list) else [settings])


def _columns_right_angle(ctx: _Ctx) -> Scene | None:
    """直角: 実際に描く図形とラベルの範囲で、使える領域いっぱいの縮尺を探す。
    平面図は側面図の左に、側面図と同じ縮尺で置く。背面図はさらに左へ置く。"""
    L, T, W, H = ctx.area
    R, B = L + W, T + H
    P = ctx.P
    obst = [tuple(o) for o in ctx.obstacles]
    with_top = ctx.do_top
    with_rear = ctx.do_rear
    multi = ctx.n_views > 1
    cap = CAPTION_H if multi else 0.0

    def draw_front(s):
        dims = ctx.make_dims(s) if ctx.make_dims else ctx.dims
        tmp = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        p = TagPlacer(-5000, 5000, -5000, 5000)
        _front(tmp, ctx.layout, dims, s, 0.0, 0.0, p, P)
        items = list(tmp.items)
        if multi and items:
            u = _ra_union(_ra_boxes(items))
            label = next((it for it in items if isinstance(it, Text) and it.name == f"{P}{ctx.layout.cameras[0].id}_ラベル"),
                         None) if ctx.layout.cameras else None
            cw = text_width("正面図(横から)", 9) + 6.0
            cx = label.x if label is not None else u[0]
            items.insert(0, Text(P + "caption_front", "正面図(横から)", cx, u[1] - cap - 1.0,
                                 cw, cap, 9, _caption(), kind="caption"))
        return items

    def draw_top(s):
        tmp = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        tx0, tx1, _ty0, _ty1 = ctx.tbounds
        # ラベルが平面図から大きく離れないよう、平面図の幅の中に置く
        p = TagPlacer(s * tx0 - 12.0, s * tx1 + 12.0, -5000, 5000)
        _top(tmp, ctx.layout, ctx.tops, s, 0.0, 0.0, p, P)
        items = list(tmp.items)
        if multi and items:
            u = _ra_union(_ra_boxes(items))
            cw = text_width("平面図", 9) + 6.0
            items.insert(0, Text(P + "caption_top", "平面図", u[0], u[1] - cap - 1.0,
                                 cw, cap, 9, _caption(), kind="caption"))
        return items

    def draw_rear(s, x0=0.0, x1=None, stack=False):
        tmp = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        rs = _matched_view_scale(ctx, s, "rear") or s
        width = _facing_rear_need(ctx, s)
        if x1 is not None:
            width = x1 - x0
        y = 0.0
        if multi:
            tmp.items.append(Text(P + "caption_rear", "背面図(後ろから)", x0, y,
                                  min(width, text_width("背面図(後ろから)", 9) + 6.0), cap, 9,
                                  _caption(), kind="caption"))
            y += cap
        _place_rear(tmp, ctx, rs, x0, x0 + width, y, stack=stack)
        return tmp.items, tmp.rear_origin

    def inside(u):
        return u[0] >= L - 0.1 and u[2] <= R + 0.1 and u[1] >= T - 0.1 and u[3] <= B + 0.1

    def clear(boxes, others, pad=2.0):
        if not boxes or not others:
            return True
        u = _ra_union(boxes)
        v = _ra_union(others)
        if not _ra_hit(u, v, pad):
            return True
        for a in boxes:
            for b in others:
                if _ra_hit(a, b, pad):
                    return False
        return True

    def unique(values, tol=3.0):
        out = []
        for v in values:
            if all(abs(v - o) > tol for o in out):
                out.append(v)
        return out

    def y_positions(boxes, u):
        h = u[3] - u[1]
        free = H - h
        if free < -0.1:
            return []
        tops = [T, T + free * 0.5, B - h]
        for o in obst:
            # 障害物の下へ置く候補と、障害物の下へ個々の図形を逃がす候補
            tops.append(o[3] + 4.0)
            tops.append(o[1] - 4.0 - h)
        out = []
        for y in unique(tops):
            if T - 0.1 <= y <= B - h + 0.1:
                out.append(y - u[1])
        return out

    def x_positions(boxes, u, dy, blockers):
        w = u[2] - u[0]
        if w > W + 0.1:
            return []
        vals = [R - u[2], L - u[0], L + (W - w) / 2 - u[0]]
        for o in blockers:
            right = [o[2] + 4.0 - b[0] for b in boxes if b[1] + dy < o[3] + 2 and b[3] + dy > o[1] - 2]
            left = [o[0] - 4.0 - b[2] for b in boxes if b[1] + dy < o[3] + 2 and b[3] + dy > o[1] - 2]
            if right:
                vals.append(max(right))
            if left:
                vals.append(min(left))
        return [x for x in unique(vals) if u[0] + x >= L - 0.1 and u[2] + x <= R + 0.1]

    def placements(items, blockers, limit=40):
        boxes = _ra_boxes(items)
        if not boxes:
            return []
        u = _ra_union(boxes)
        out = []
        for dy in y_positions(boxes, u):
            for dx in x_positions(boxes, u, dy, blockers):
                moved_u = _ra_shift(u, dx, dy)
                if not inside(moved_u):
                    continue
                # 全体枠が障害物にかからないなら個別判定は不要
                bad = False
                for o in blockers:
                    if _ra_hit(moved_u, o, 2.0):
                        if any(_ra_hit(_ra_shift(b, dx, dy), o, 2.0) for b in boxes):
                            bad = True
                            break
                if not bad:
                    out.append((dx, dy))
        return out

    def attempt(s, require_settings=True):
        front = draw_front(s)
        fboxes = _ra_boxes(front)
        if not fboxes:
            return None
        fu = _ra_union(fboxes)
        if fu[2] - fu[0] > W or fu[3] - fu[1] > H:
            return None
        fpos = placements(front, obst)
        if not fpos:
            return None

        left_items = []
        left_origin = (0.0, 0.0)
        if with_top:
            left_items = draw_top(s)
        elif with_rear:
            left_items, ro = draw_rear(s)
            left_origin = ro or (0.0, 0.0)

        if not left_items:
            # 正面図だけ: 設定一覧を左に残せる位置を優先し、図は上下中央へ寄せる
            def fscore(pos):
                dx, dy = pos
                u = _ra_shift(fu, dx, dy)
                cx = (u[0] + u[2]) / 2
                cy = (u[1] + u[3]) / 2
                target = L + W * (0.60 if ctx.settings else 0.5)
                return abs(cx - target) * 0.6 + abs(cy - (T + B) / 2)
            fpos.sort(key=fscore)
            for dx, dy in fpos[:16]:
                moved = [_ra_shift(b, dx, dy) for b in fboxes]
                settings = _ra_settings(ctx, moved) if require_settings else None
                if settings is False:
                    continue
                return front, (dx, dy), [], (0.0, 0.0), left_origin, settings
            return None

        lboxes = _ra_boxes(left_items)
        lu = _ra_union(lboxes)
        lpos = placements(left_items, obst)
        if not lpos:
            return None

        # 左の図は左へ、側面図は右へ寄せる
        lpos.sort(key=lambda p: (lu[0] + p[0]) + 0.15 * abs((lu[1] + lu[3]) / 2 + p[1] - (T + B) / 2))
        fpos.sort(key=lambda p: -(fu[2] + p[0]) + 0.15 * abs((fu[1] + fu[3]) / 2 + p[1] - (T + B) / 2))

        tries = 0
        for ldx, ldy in lpos[:18]:
            ml = [_ra_shift(b, ldx, ldy) for b in lboxes]
            mlu = _ra_shift(lu, ldx, ldy)
            for fdx, fdy in fpos[:24]:
                mfu = _ra_shift(fu, fdx, fdy)
                # 並びは左が平面図(または背面図)、右が側面図
                if mlu[0] > mfu[0] + 1.0:
                    continue
                if (mlu[0] + mlu[2]) / 2 >= (mfu[0] + mfu[2]) / 2:
                    continue
                # 側面図の機器本体より右へ平面図を入れない
                if mlu[2] > (mfu[0] + mfu[2]) / 2:
                    continue
                mf = [_ra_shift(b, fdx, fdy) for b in fboxes]
                if not clear(ml, mf, 4.0):
                    continue
                tries += 1
                settings = _ra_settings(ctx, ml + mf) if require_settings else None
                if settings is False:
                    if tries >= 12:
                        return None
                    continue
                return front, (fdx, fdy), left_items, (ldx, ldy), left_origin, settings
        return None

    # 背面図を足しても、側面図と平面図は背面図なしと同じ縮尺・位置にする
    upper = 1.0
    if ctx.fixed:
        chosen = ctx.fixed
        result = attempt(chosen, True) or attempt(chosen, False)
    else:
        body = front_parts_bbox(ctx.layout)
        bw, bh = max(body[2] - body[0], 1.0), max(body[3] - body[1], 1.0)
        upper = min(1.0, W / bw, (H - cap) / bh)
        lo, hi = 0.02, max(0.02, upper)
        result = attempt(hi, True)
        chosen = hi
        if result is None:
            best = None
            for _ in range(9):
                mid = (lo + hi) / 2
                cand = attempt(mid, True)
                if cand is not None:
                    lo, best = mid, cand
                else:
                    hi = mid
                if hi - lo < 0.003:
                    break
            result, chosen = best, lo
        if result is None:
            return None
        chosen = _floor(chosen)
        final = attempt(chosen, True)
        if final is not None:
            result = final
        else:
            return None
    if result is None:
        return None

    front, (fdx, fdy), left_items, (ldx, ldy), left_origin, settings = result
    sc = ctx.new_scene(chosen, "columns")
    _nudge_items(front, fdx, fdy)
    sc.items.extend(front)
    sc.front_origin = (fdx, fdy)
    fu = _ra_union(_ra_boxes(front))
    sc.regions = {"front": (fu[0], fu[1], fu[2] - fu[0], fu[3] - fu[1])}
    if left_items:
        _nudge_items(left_items, ldx, ldy)
        sc.items.extend(left_items)
        lu = _ra_union(_ra_boxes(left_items))
        sc.regions["left"] = (lu[0], lu[1], lu[2] - lu[0], lu[3] - lu[1])
        if with_top:
            sc.top_origin = (ldx, ldy)
        else:
            sc.rear_origin = (left_origin[0] + ldx, left_origin[1] + ldy)
    _ra_add_settings(sc, settings)
    return sc


def _right_angle_scene(ctx: _Ctx) -> Scene | None:
    if not (ctx.do_rear and ctx.do_top):
        return _columns_right_angle(ctx)
    ctx.do_rear = False
    try:
        sc = _columns_right_angle(ctx)
    finally:
        ctx.do_rear = True
    if sc is None:
        return None
    sc.views = ["front", "top", "rear"]
    L, T, W, H = ctx.area
    P = ctx.P
    s = sc.scale
    settings = [it for it in sc.items if getattr(it, "kind", "") == "settings"]
    sc.items = [it for it in sc.items if getattr(it, "kind", "") != "settings"]

    def make_rear(rs: float, stack: bool):
        tmp = Scene("", 0, 0, (0, 0, 0, 0), s, [])
        cw = text_width("背面図(後ろから)", 9) + 6.0
        if stack:
            width = max([cw] + [max(rs * (t.extent()[1] - t.extent()[0]),
                                    text_width(_rear_label(t), REAR_LABEL_SIZE) + 4.0) for t in ctx.rears])
        else:
            width = max(cw, _rear_row_width(ctx, rs))
        tmp.items.append(Text(P + "caption_rear", "背面図(後ろから)", 0.0, 0.0, cw, CAPTION_H, 9,
                              _caption(), kind="caption"))
        _place_rear(tmp, ctx, rs, 0.0, width, CAPTION_H, stack=stack)
        return tmp.items, tmp.rear_origin

    base_rear = _matched_view_scale(ctx, s, "rear") or s
    top_boxes = _ra_boxes([it for it in sc.items if it.name.startswith(P + "平面_") or it.name == P + "caption_top"])
    top_u = _ra_union(top_boxes) if top_boxes else (L + W, T, L + W, T + H)
    found = None

    def search(blocked_settings: bool, left_only: bool = False):
        for factor in ((1.0, 0.85, 0.7) if left_only else (1.0, 0.85, 0.7, 0.55, 0.4, 0.3)):
            for stack in (False, True):
                rear, origin = make_rear(base_rear * factor, stack)
                u = _ra_union(_ra_boxes(rear))
                w, h = u[2] - u[0], u[3] - u[1]
                blocked = list(ctx.obstacles) + _ra_boxes(sc.items)
                if blocked_settings:
                    blocked += _ra_boxes(settings)
                # 背面図は平面図の左。左に入らなければ平面図の上下など、側面図より左の空きを使う
                front_u = _ra_union(_ra_boxes([
                    it for it in sc.items
                    if not it.name.startswith(P + "平面_") and it.name != P + "caption_top"
                ]))
                limits = [top_u[0] - 6.0] if left_only else [top_u[0] - 6.0, top_u[2], front_u[0] - 6.0]
                for limit in limits:
                    if limit - L < w:
                        continue
                    rect = _ra_free_rect(
                        ctx, w, h, blocked, bounds=(L, T, limit, T + H),
                        prefer=lambda x, y: (x - L) + 0.5 * abs(y - top_u[1]),
                    )
                    if rect is not None:
                        return rear, origin, rect, u
        return None

    def move_top_for_rear():
        """縮尺を変えずに平面図だけを右へ移し、背面・平面・側面の順に並べる。"""
        nonlocal top_u
        top_items_ = [it for it in sc.items if it.name.startswith(P + "平面_") or it.name == P + "caption_top"]
        if not top_items_:
            return None
        front_items = [it for it in sc.items if not (it.name.startswith(P + "平面_") or it.name == P + "caption_top")]
        front_boxes = _ra_boxes(front_items)
        if not front_boxes:
            return None
        fu = _ra_union(front_boxes)
        tb = _ra_boxes(top_items_)
        tw, th = top_u[2] - top_u[0], top_u[3] - top_u[1]
        for factor in (1.0, 0.7):
            for stack in (True, False):
                rear, origin = make_rear(base_rear * factor, stack)
                u = _ra_union(_ra_boxes(rear))
                rw, rh = u[2] - u[0], u[3] - u[1]
                start_x = L + rw + 6.0
                if start_x <= top_u[0] + 0.1:
                    start_x = top_u[0]
                xs = {start_x}
                ys = {top_u[1], T, T + H - th}
                for b in list(ctx.obstacles) + front_boxes:
                    ys.update((b[3] + 6.0, b[1] - 6.0 - th))
                    xs.add(b[2] + 6.0)
                xs_ = sorted(x for x in xs if start_x - 0.1 <= x and x + tw <= (fu[0] + fu[2]) / 2)
                ys_ = sorted((y for y in ys if T - 0.1 <= y <= T + H - th + 0.1),
                             key=lambda y: abs(y - top_u[1]))
                for x in xs_[:6]:
                    rear_rect = _ra_free_rect(
                        ctx, rw, rh, list(ctx.obstacles) + front_boxes,
                        bounds=(L, T, x - 6.0, T + H),
                        prefer=lambda a, b: (a - L) + 0.5 * abs(b - top_u[1]),
                    )
                    if rear_rect is None:
                        continue
                    for y in ys_:
                        dx, dy = x - top_u[0], y - top_u[1]
                        moved = [_ra_shift(b, dx, dy) for b in tb]
                        mu = _ra_shift(top_u, dx, dy)
                        if _ra_hit(mu, rear_rect, 3.0):
                            continue
                        if any(_ra_hit(mu, b, 3.0) and any(_ra_hit(m, b, 3.0) for m in moved)
                               for b in list(ctx.obstacles) + front_boxes):
                            continue
                        if ctx.settings and _ra_settings(ctx, front_boxes + moved + [rear_rect]) is False:
                            continue
                        _nudge_items(top_items_, dx, dy)
                        if sc.top_origin:
                            sc.top_origin = (sc.top_origin[0] + dx, sc.top_origin[1] + dy)
                        top_u = mu
                        sc.regions["left"] = (mu[0], mu[1], tw, th)
                        return rear, origin, rear_rect, u
        return None

    # 背面図は平面図の左を優先する
    found = search(True, left_only=True)
    keep_settings = found is not None
    if found is None:
        found = search(False, left_only=True)
    if found is None and ctx.rears:
        found = move_top_for_rear()
    if found is None:
        # 左に入らなければ、縮尺を保ったまま側面図より左の空きへ置く
        found = search(True)
        keep_settings = found is not None
    if found is None:
        found = search(False)
    if found is None:
        # 側面図と平面図を右へ寄せ、左に背面図の場所を作る
        all_boxes = _ra_boxes(sc.items)
        room = (L + W) - max(b[2] for b in all_boxes)
        need = max(text_width("背面図(後ろから)", 9) + 6.0, _rear_row_width(ctx, base_rear)) + 8.0
        shift = min(room, need)
        if shift > 1.0:
            moved = [_ra_shift(b, shift, 0.0) for b in all_boxes]
            if not any(_ra_hit(b, o, 2.0) for b in moved for o in ctx.obstacles):
                _nudge_items(sc.items, shift, 0.0)
                sc.front_origin = (sc.front_origin[0] + shift, sc.front_origin[1])
                if sc.top_origin:
                    sc.top_origin = (sc.top_origin[0] + shift, sc.top_origin[1])
                top_u = _ra_shift(top_u, shift, 0.0)
                for key, reg in list(sc.regions.items()):
                    sc.regions[key] = (reg[0] + shift, reg[1], reg[2], reg[3])
                found = search(False)
    if found is None and ctx.rears:
        return None
    if found is not None:
        rear, origin, rect, u = found
        dx, dy = rect[0] - u[0], rect[1] - u[1]
        _nudge_items(rear, dx, dy)
        sc.items.extend(rear)
        if origin:
            sc.rear_origin = (origin[0] + dx, origin[1] + dy)
        sc.regions["rear"] = (rect[0], rect[1], rect[2] - rect[0], rect[3] - rect[1])
    if keep_settings:
        sc.items.extend(settings)
    elif ctx.settings:
        new_settings = _ra_settings(ctx, _ra_boxes(sc.items), allow_truncate=True)
        _ra_add_settings(sc, new_settings)
    return sc


def _columns(ctx: _Ctx) -> Scene:
    """横長の範囲: 右の列 = 正面図(右寄せ)、左の列 = 平面図(上)と設定一覧(下)。
    左右の境目は、テンプレートの文字を避けたうえで縮尺が最大になる位置を探す。
    対向(左右)は側面図の縮尺で平面図を真上に重ねる。"""
    L, T, W, H = ctx.area
    B = T + H
    obst = ctx.obstacles
    sl0 = ctx.settings
    gap = COLUMN_GAP
    ctx.right_angle_fitted = False
    if (ctx.layout.stage.pattern or "") == "直角" and ctx.do_front:
        custom = _right_angle_scene(ctx)
        if custom is not None:
            ctx.right_angle_fitted = True
            return custom
    if not ctx.do_front and ctx.do_top and not ctx.do_rear:
        return _top_only_scene(ctx, "columns")
    tall = ctx.do_front and ctx.fh > 1.25 * max(ctx.fw, 1.0)
    facing = _front_is_wide(ctx)
    # 対向(左右)は WD で縦に見えても、正面図と平面図を縦に並べる
    if facing and (ctx.do_top or ctx.do_rear):
        return _columns_wide_stack(ctx)
    # 正面図だけの対向は、視野テキストの下の全幅を使って横に広げる
    if facing and ctx.do_front and not ctx.do_top and not ctx.do_rear:
        return _facing_front_band(ctx)
    # 縦長は右ペイン全面で正面図を最大化。平面図オンでも同じ経路(平面図は左列で独立縮尺)。
    if tall:
        return _columns_tall_right(ctx)
    # 左の列に何も置かないなら、境目は文字の右端(または範囲の左端)
    left_needed = bool(sl0) or ctx.do_top or ctx.do_rear or not ctx.do_front
    left_views = ctx.do_top or ctx.do_rear
    # 平面・背面があるときは左列をある程度確保(狭すぎると図が潰れる)
    min_left = 130.0 if left_views else MIN_LEFT_W
    if ctx.do_top and ctx.do_rear:
        min_left = 240.0
    cands: list[float] = []
    lo = L + (min_left if left_needed else 0.0)
    for k in range(0, 41):
        x0 = lo + (W * 0.75 - (lo - L)) * k / 40
        if x0 > L + W * 0.75:
            break
        cands.append(x0)
    if not left_needed:
        cands = [L] + cands
    # 左上の視野情報などの右端の直後も候補に入れ、対向(上下)など縦長配置の高さを稼ぐ
    for ox0, oy0, ox1, oy1 in obst:
        if oy1 <= T + 20 or ox0 > L + W * 0.55:
            continue
        x0 = ox1 + gap
        if lo <= x0 <= L + W * 0.8:
            cands.append(x0)
    cands = sorted(set(round(x, 2) for x in cands))
    # 縦長配置では右上の短い注記(「単位」など)を避けず、高さ優先で描画域を取る
    obst_right = obst
    if tall:
        obst_right = [
            o for o in obst
            if not (o[1] < T + 90 and (o[3] - o[1]) < 32 and o[0] > L + W * 0.5)
        ]
    margins = (0.0, 0.0, 0.0, 0.0)
    if ctx.do_front:      # ラベル・寸法の文字のはみ出しの見込み(範囲全体に置いてみて測る)
        margins = _fit_front(
            ctx, Region(L, T, W, H), 1.0, "right",
            lambda: TagPlacer(L, L + W, T, B), 0.5,
        )[5]
    best = None
    ranked: list = []
    for x0 in cands:
        ry = _free_top(obst_right, x0, L + W, T, B)
        rb = _free_bottom(obst, x0, L + W, ry, B, ctx.slide_h)       # 列ごとの下端(注釈など)
        right = Region(x0, ry, L + W - x0, rb - ry)
        if left_needed:
            lx1 = x0 - gap
            ly = _free_top(obst, L, lx1, T, B)
            lb = _free_bottom(obst, L, lx1, ly, B, ctx.slide_h)
            left = Region(L, ly, lx1 - L, lb - ly)
        else:
            left = Region(L, T, 0, 0)
        if right.h < 40 or right.w < 60 or (left_needed and (left.w < 60 or left.h < 40)):
            continue
        score, plan = _columns_plan(ctx, right, left, margins)
        # 縦長配置は高さを特に重視
        if tall:
            score += 0.001 * right.h
        ranked.append((score, plan, False))
        if best is None or score > best[0] + 1e-9:
            best = (score, plan)
        # 右列の下端を注釈などが切っているが、注釈が列の一部(左側)にしかかからないとき:
        # 列の下端をフッタ手前まで伸ばした候補も試す(図を上に寄せ、注釈と重ならなければ採用。L 字の空きを使う)
        if ctx.do_front and rb < B - 1 and right.w >= 60:
            right2 = Region(x0, ry, L + W - x0, B - ry)
            if any(o[0] < x0 + 1 and o[2] < L + W - 60 for o in _bottom_obstacles(obst, x0, L + W, ry, B, ctx.slide_h)):
                score2, plan2 = _columns_plan(ctx, right2, left, margins)
                if tall:
                    score2 += 0.001 * right2.h
                ranked.append((score2, plan2, True))
    if best is None:            # 範囲が狭すぎる: 縦に並べる
        return _stack(ctx)
    ranked.sort(key=lambda r: -r[0])
    right, left, s_cap, sl, ssize, hs = best[1]
    two = ctx.do_front and (ctx.do_top or ctx.do_rear)
    multi = ctx.n_views > 1
    left_views = ctx.do_top or ctx.do_rear
    P = ctx.P
    cap = CAPTION_H if two else 0.0
    blocks = [(o[0], o[1], o[2] - o[0], o[3] - o[1]) for o in obst]
    top_h = 0.0
    def factory():
        p = TagPlacer(right.x, right.x1, T, B)
        for b in blocks:
            p.block(*b)
        # 左列に正面図ラベルを食い込ませない
        if left.w > 0:
            p.block(left.x, left.y, left.w + COLUMN_GAP, left.h)
        return p

    if ctx.do_front:
        right, left, s_cap, sl, ssize, hs = best[1]
        fregion = Region(right.x, right.y + cap, right.w, right.h - cap)
        fit = _fit_front(ctx, fregion, s_cap, "right", factory, 0.5, margins=margins)
        chosen = best[1]
        # L 字候補(右列を注釈の横からフッタ手前まで伸ばす): 図を上に寄せて置き、注釈などに重ならない最大の縮尺を探す。
        # 通常の候補より縮尺が大きくなるときだけ採用
        tried = 0
        for score_c, plan_c, lshape in ranked:
            if not lshape or ctx.fixed:
                continue
            if score_c <= fit[0] * 1.02 or tried >= 4:
                break
            tried += 1
            right, left, s_cap0, sl_c, ssize_c, hs_c = plan_c
            fregion = Region(right.x, right.y + cap, right.w, right.h - cap)
            bobs = _bottom_obstacles(obst, right.x, right.x1, right.y, right.y1, ctx.slide_h)
            s_try = s_cap0
            while s_try > fit[0] * 1.02:
                cand = _fit_front(ctx, fregion, s_try, "right", factory, 0.0, margins=margins)
                boxes = [b for b in (_item_box(it) for it in cand[3]) if b]
                boxes += [(t.x, t.y, t.x + t.w, t.y + t.h) for t in cand[4].tags if t.text]
                if not any(_boxes_hit(b, o, 2.0) > 0 for b in boxes for o in bobs):
                    if cand[0] > fit[0] * 1.02:
                        fit, chosen = cand, plan_c
                    break
                s_try = min(s_try, cand[0]) * 0.94
        right, left, s_cap, sl, ssize, hs = chosen
        s, ox, oy, items, placer, _ = fit
    else:
        s = ctx.fixed or s_cap
        items, placer, ox, oy = [], factory(), 0.0, 0.0
    sc = ctx.new_scene(s, "columns")
    sc.regions = {"front": (right.x, right.y, right.w, right.h), "left": (left.x, left.y, left.w, left.h)}
    if ctx.do_front:
        if two:
            sc.items.append(Text(P + "caption_front", "正面図(横から)", max(right.x, ox + s * ctx.fbox[0]), right.y,
                                 120, CAPTION_H, 9, _caption(), kind="caption"))
        sc.items.extend(items)
        sc.front_origin = (ox, oy)
    left0 = left
    if ctx.do_front and left_views:
        left = _best_side_region(ctx, sc, left0, multi)
        sc.regions["left"] = (left.x, left.y, left.w, left.h)
    top_h = _place_left_side_views(sc, ctx, left, sl, ssize, hs, multi)
    if sl:
        if left_views:
            slot = _settings_slot(left0, left, _side_items_bottom(sc, P, left.y + top_h), ctx.obstacles)
            front_x = sc.regions.get("front", (left.x1, 0, 0, 0))[0]
            if slot.x + slot.w > front_x - 4.0:
                slot = Region(slot.x, slot.y, max(front_x - 4.0 - slot.x, 40.0), slot.h)
            sl, ssize, hs = fit_settings(ctx.settings, slot.w, slot.h)
            sy = min(slot.y, max(left.y1 - max(hs, 12.0), left.y))
            sc.items.append(Text(P + "settings", "\n".join(sl), slot.x, sy, slot.w, min(hs, max(left.y1 - sy, 12.0)),
                                 ssize, _note(), wrap=True, kind="settings"))
        else:
            LB = left.y1 if left.h > 0 else B
            sy = max(LB - hs, left.y)
            sc.items.append(Text(P + "settings", "\n".join(sl), left.x, sy, left.w, min(hs, LB - sy), ssize, _note(),
                                 wrap=True, kind="settings"))
    return sc


def _columns_plan(ctx: _Ctx, right: Region, left: Region, margins=(0.0, 0.0, 0.0, 0.0)):
    """右の列と左の列の大きさから、縮尺の見込みと設定一覧の大きさを決める。

    正面図と平面図・背面図は独立縮尺。点数は正面図を主、左列の見やすさを副とする。
    """
    two = ctx.do_front and (ctx.do_top or ctx.do_rear)
    left_views = ctx.do_top or ctx.do_rear
    cap = CAPTION_H if two else 0.0
    s_front = 1.0
    if ctx.do_front:
        ml, mr, mt, mb = margins       # ラベルのはみ出しの見込み(本当の値は _fit_front で合わせる)
        very_tall = ctx.fh > 2.0 * max(ctx.fw, 1.0)
        # 列が狭いときに全幅見込みの余白をそのまま使うと縮尺が不当に小さくなる
        k = min(1.0, right.w * 0.6 / max(ml + mr, 1e-6))
        ml, mr = ml * k, mr * k
        k = min(1.0, right.h * (0.12 if very_tall else 0.4) / max(mt + mb, 1e-6))
        mt, mb = mt * k, mb * k
        s_front = min(
            s_front,
            max(right.w - ml - mr, 5) / max(ctx.fw, 1e-6),
            max(right.h - cap - mt - mb, 5) / max(ctx.fh, 1e-6),
        )
    sl, ssize, hs = ctx.settings, SETTINGS_SIZE, 0.0
    truncated = False
    if sl:
        max_h = left.h - (ctx.below_fixed_h + 20 if left_views else 0)
        if left_views:
            # 側ビューを大きく残す(設定は短く「…ほか」でもよい)
            max_h = min(max_h, left.h * 0.28)
        sl2, ssize, hs = fit_settings(sl, left.w, max(max_h, 20))
        truncated = len(sl2) != len(sl) or sl2[-1] != sl[-1]
        sl = sl2
    s_side = 1.0
    if left_views:
        # 配置時と同様、設定は最小限しか見込まない
        reserve = min(hs * 0.35, left.h * 0.18) if sl else 0.0
        avail = left.h - max(reserve, 20.0 if sl else 0.0) - 4
        s_side = _side_scale(ctx, left.w, max(avail, 5))
    if ctx.fixed:
        s_front = ctx.fixed
        s_side = ctx.fixed
    # 正面図を主にしつつ、平面・背面が読めない分割は大きく減点
    if left_views:
        score = (s_front * 0.72 + s_side * 0.28) * (0.92 if truncated else 1.0)
        if s_side < 0.12:
            score *= 0.35
        elif s_side < 0.20:
            score *= 0.65
        if left.w < 120:
            score *= 0.8
    else:
        score = s_front * (0.9 if truncated else 1.0)
    score -= 0.02 if ssize < SETTINGS_SIZE else 0.0
    s_cap = s_front if ctx.do_front else s_side
    return score, (right, left, max(0.02, min(1.0, s_cap * 1.05 if ctx.do_front else s_cap)), sl, ssize, hs)


def _front(scene: Scene, layout: StageLayout, dims, s, ox, oy, placer: TagPlacer, P: str) -> None:
    it = scene.items
    ww = layout.work_width
    it.append(Box(P + "ワーク", ox - s * ww / 2, oy, s * ww, s * 5, _work()))
    for role in ("照明", "ケーブル", "レンズ", "カメラ"):
        for k in layout.placed:
            if k.role == role:
                it.append(cropped_pic(f"{P}{k.label}_{k.role}", k.part, ox + s * k.cx, oy + s * k.cy,
                                      s * k.part.w, s * k.part.h, k.rot, k.flip))
    dim_items: list = []
    texts: list = []                       # (長さ, 名前, 文字, 線の両端)
    for cid, d in dims.items():
        for i, ln in enumerate(d.lines, 1):
            x1, y1, x2, y2 = ox + s * ln.x1, oy + s * ln.y1, ox + s * ln.x2, oy + s * ln.y2
            dim_items.append(Line(f"{P}{cid}_寸法線{i}", x1, y1, x2, y2, _dim(),
                                  0.75 if ln.kind == "dim" else 0.5, arrows=ln.kind == "dim"))
            if ln.text_mode and ln.text and math.hypot(x2 - x1, y2 - y1) > 0.001:
                texts.append((math.hypot(x2 - x1, y2 - y1), f"{P}{cid}_寸法値{i}", ln, (x1, y1, x2, y2)))
    pic_boxes = [b for b in (_item_box(p) for p in it if isinstance(p, (Pic, Box))) if b]
    dim_items.extend(_place_dim_texts(texts, pic_boxes))
    for t in dim_items:                    # 寸法の文字と寸法線にはラベルを重ねない
        b = _item_box(t)
        if not b:
            continue
        pad = 1.5 if isinstance(t, Line) else 0.0
        placer.block(b[0] - pad, b[1] - pad, b[2] - b[0] + 2 * pad, b[3] - b[1] + 2 * pad, getattr(t, "name", ""))
    for b in pic_boxes:                    # 図の本体にもラベルを重ねない
        placer.block(b[0], b[1], b[2] - b[0], b[3] - b[1])
    for c in layout.cameras:
        if c.ok:
            it.append(Line(f"{P}{c.id}_光軸", ox + s * c.tip[0], oy + s * c.tip[1], ox + s * c.focus[0],
                           oy + s * c.focus[1], _axis(), dash=True))
            text = camera_label_text(c, not isinstance(dims.get(f"{c.id}_WD"), WdDims))   # WD の寸法線があれば省く
            lw, _ = text_box_size(text, 10)
            lx, ly, al = camera_label_point(layout, c, s, lw)
            above = ly < drawing_top(layout)          # 図全体の上に置くときは、重なれば上へずらす
            tag = placer.place(ox + s * lx + {1: -lw / 2, 2: 0, 3: lw / 2}[al], oy + s * ly - 7, al, text,
                               _axis(), 10, f"{P}{c.id}_ラベル", dy=-1 if above else 1)
            it.append(_tag_text(tag))
    for l in layout.lights:
        if not l.ok:
            continue
        it.append(Line(f"{P}{l.id}_照射線", ox + s * l.face[0], oy + s * l.face[1], ox + s * l.focus[0],
                       oy + s * l.focus[1], _ray(), dash=True))
    it.extend(dim_items)
    _place_front_light_labels(scene, layout, dims, s, ox, oy, placer, P)



def _split_camera_cable_dims(sc: Scene, layout: StageLayout, P: str) -> None:
    """配置と縮尺を決めた後で、カメラとケーブルの合計寸法を元図の寸法に分ける。"""
    from dataclasses import replace

    from .dimensions import fmt_dim

    for cam in layout.cameras:
        if not cam.ok or cam.camera is None:
            continue
        pc = cam.camera.part
        split = pc.cable_split
        if split is None or pc.u_min >= 0:
            continue
        by_name = {it.name: it for it in sc.items}
        line = by_name.get(f"{P}{cam.id}_寸法線1")
        label = by_name.get(f"{P}{cam.id}_寸法値1")
        rear_ext = by_name.get(f"{P}{cam.id}_寸法線3")
        if not isinstance(line, Line) or not isinstance(label, Text) or not isinstance(rear_ext, Line):
            continue
        length = math.hypot(line.x2 - line.x1, line.y2 - line.y1)
        ext_len = math.hypot(rear_ext.x2 - rear_ext.x1, rear_ext.y2 - rear_ext.y1)
        if length <= 0.001 or ext_len <= 0.001:
            continue
        ux, uy = (line.x2 - line.x1) / length, (line.y2 - line.y1) / length
        nx, ny = (rear_ext.x2 - rear_ext.x1) / ext_len, (rear_ext.y2 - rear_ext.y1) / ext_len
        original = replace(line)

        def at(u: float) -> tuple[float, float]:
            t = (u - pc.u_min) / (-pc.u_min)
            return original.x1 + (original.x2 - original.x1) * t, original.y1 + (original.y2 - original.y1) * t

        indices = [0]
        stem = f"{P}{cam.id}_寸法線"
        for it in sc.items:
            if it.name.startswith(stem) and it.name[len(stem):].isdigit():
                indices.append(int(it.name[len(stem):]))
        next_index = max(indices) + 1

        # (後ろ, 前, 表示値, 番号)。元の番号 1 はレンズ側のカメラ寸法に残す
        segments = [(split.camera[-1][0], split.camera[-1][1], f"{split.camera[-1][2]:.1f}", 1)]
        extra = [(pc.u_min, split.boundary, f"({fmt_dim(split.cable)})")]
        extra.extend((back, front, f"{value:.1f}") for back, front, value in split.camera[:-1])
        boundaries = [split.boundary] + [front for _, front, _ in split.camera[:-1]]

        added_lines = []
        new_labels = []
        for back, front, text in extra:
            segments.append((back, front, text, next_index))
            next_index += 1

        sc.items.remove(label)
        for back, front, text, idx in segments:
            a, b = at(back), at(front)
            if idx == 1:
                line.x1, line.y1, line.x2, line.y2 = a[0], a[1], b[0], b[1]
            else:
                added_lines.append(replace(original, name=f"{P}{cam.id}_寸法線{idx}",
                                           x1=a[0], y1=a[1], x2=b[0], y2=b[1]))
            w, h = text_box_size(text, label.size)
            new_labels.append((back, front, replace(label, name=f"{P}{cam.id}_寸法値{idx}", text=text, w=w, h=h)))

        for boundary in boundaries:
            b = at(boundary)
            added_lines.append(replace(rear_ext, name=f"{P}{cam.id}_寸法線{next_index}",
                                       x1=b[0] + rear_ext.x1 - original.x1,
                                       y1=b[1] + rear_ext.y1 - original.y1,
                                       x2=b[0] + rear_ext.x2 - original.x1,
                                       y2=b[1] + rear_ext.y2 - original.y1))
            next_index += 1

        # 元の寸法線と同じ位置に追加し、文字は寸法線より手前に置く
        pos = sc.items.index(line) + 1
        sc.items[pos:pos] = added_lines

        camera_pic = f"{P}{cam.id}_カメラ"

        def aligned_box(it, inset: float = 0.0):
            # 寸法線に沿った座標で判定し、斜めの寸法でも文字を線の近くに置く
            if isinstance(it, Line):
                pts = [(it.x1, it.y1), (it.x2, it.y2)]
            elif isinstance(it, (Pic, Text)):
                if isinstance(it, Pic):
                    cx, cy = it.cx, it.cy
                else:
                    cx, cy = it.x + it.w / 2, it.y + it.h / 2
                t = math.radians(it.rot)
                pts = []
                for sx in (-1, 1):
                    for sy in (-1, 1):
                        x = sx * max(0.5, it.w / 2 - inset)
                        y = sy * it.h / 2
                        pts.append((cx + x * math.cos(t) - y * math.sin(t),
                                    cy + x * math.sin(t) + y * math.cos(t)))
            elif isinstance(it, Box):
                pts = [(it.x, it.y), (it.x + it.w, it.y), (it.x, it.y + it.h), (it.x + it.w, it.y + it.h)]
            else:
                return None
            us = [x * ux + y * uy for x, y in pts]
            vs = [x * nx + y * ny for x, y in pts]
            pad = 0.3 if isinstance(it, Line) else 0.0
            return min(us) - pad, min(vs) - pad, max(us) + pad, max(vs) + pad

        obstacles = []
        camera_box = None
        for it in sc.items:
            if "平面_" in it.name or "背面_" in it.name:
                continue
            box = aligned_box(it)
            if isinstance(it, Pic) and it.name == camera_pic:
                # 元図の寸法補助線が残っていると画像の枠が広いため、外側の文字判定では別に扱う
                camera_box = box
            elif box:
                obstacles.append(box)

        for back, front, text in new_labels:
            a, b = at(back), at(front)
            seg_len = math.hypot(b[0] - a[0], b[1] - a[1])
            mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
            room = max(0.0, (seg_len - text.w) / 2)
            shifts = [0.0]
            if room > 0:
                shifts += [-room * 0.5, room * 0.5, -room, room]
            best = None
            for side, distance in ((1, 1), (1, 2), (-1, 1), (1, 3), (-1, 2)):
                off = side * (text.h / 2 + 1.5 + (distance - 1) * (text.h + 2))
                for shift in shifts:
                    cx = mx + ux * shift + nx * off
                    cy = my + uy * shift + ny * off
                    cand = replace(text, x=cx - text.w / 2, y=cy - text.h / 2)
                    box = _item_box(cand)
                    # 文字枠の前後にある余白を除いて、実際の文字の範囲で判定する
                    collision_box = aligned_box(cand, 1.5)
                    hit = sum(_boxes_hit(collision_box, o, 0.0) for o in obstacles)
                    if side < 0 and camera_box:
                        hit += _boxes_hit(aligned_box(cand), camera_box, 0.5)
                    if box[0] < 0 or box[1] < 0 or box[2] > sc.slide_w or box[3] > sc.slide_h:
                        hit += 10000.0
                    if best is None or hit < best[0] - 1e-6:
                        best = (hit, cand)
                    if hit <= 0:
                        break
                if best is not None and best[0] <= 0:
                    break
            chosen = best[1]
            sc.items.append(chosen)
            obstacles.append(aligned_box(chosen))


DIM_TEXT_SIZE = 8
DIM_TEXT_PAD = 1.5        # 寸法値どうしの最小のすき間(pt)


def _boxes_hit(a, b, pad: float = DIM_TEXT_PAD) -> float:
    """2 つの枠の重なり面積(pad だけ広げて測る)。"""
    a0, a1, a2, a3 = a
    b0, b1, b2, b3 = b
    w = (a2 if a2 <= b2 else b2) + pad - (a0 if a0 >= b0 else b0)
    if w <= 0:
        return 0.0
    h = (a3 if a3 <= b3 else b3) + pad - (a1 if a1 >= b1 else b1)
    return w * h if h > 0 else 0.0


def _place_dim_texts(texts, obstacles=()) -> list:
    """寸法値を置く。長い寸法から順に、候補位置のうち他の寸法値と重ならない最初の位置へ。
    矢印の間に入らない短い寸法は、線の延長上(矢印の外)に出す。どこも重なるなら重なりの最も小さい位置。
    obstacles は図の本体など、寸法値を重ねたくない枠。"""
    out: list = []
    boxes: list = list(obstacles)
    for L, name, ln, (x1, y1, x2, y2) in sorted(texts, key=lambda t: -t[0]):
        ux, uy = (x2 - x1) / L, (y2 - y1) / L
        a = ang(ux, uy)
        while a > 90:
            a -= 180
        while a <= -90:
            a += 180
        w, h = text_box_size(ln.text, DIM_TEXT_SIZE)
        cands = []
        if ln.text_mode == 1:
            off = h / 2 + 1.5
            mx, my = (x1 + x2) / 2 + ln.nx * off, (y1 + y2) / 2 + ln.ny * off
            along = w / 2 + 3                       # 線の端から文字の中心まで(矢印の外)
            end2 = (x2 + ux * along + ln.nx * off, y2 + uy * along + ln.ny * off)
            end1 = (x1 - ux * along + ln.nx * off, y1 - uy * along + ln.ny * off)
            # 少し外側へ出した中央(隣の寸法値とずらす)
            far = (mx + ln.nx * (h + 2), my + ln.ny * (h + 2))
            sh = min(L / 2 - w / 2, w) if L > w else 0.0   # 線の範囲内で前後にずらす量
            slide1 = (mx + ux * sh, my + uy * sh)
            slide2 = (mx - ux * sh, my - uy * sh)
            far2 = (mx + ln.nx * 2 * (h + 2), my + ln.ny * 2 * (h + 2))
            if w + 1 <= L:
                cands = [(mx, my), slide1, slide2, end2, end1, far, far2]
            else:                                   # 矢印の間に入らない: 外に出す
                cands = [end2, end1, far, far2, (mx, my)]
        else:
            cands = [(x2 + ux * (w / 2 + 3), y2 + uy * (w / 2 + 3)),
                     (x1 - ux * (w / 2 + 3), y1 - uy * (w / 2 + 3))]
        best = None
        for (cx, cy) in cands:
            t = Text(name, ln.text, cx - w / 2, cy - h / 2, w, h, DIM_TEXT_SIZE, _dim(),
                     align=2, rot=norm_deg(a), fill=(255, 255, 255), fill_transparency=0.2, kind="dim")
            b = _item_box(t)
            hit = sum(_boxes_hit(b, o) for o in boxes)
            if best is None or hit < best[0] - 1e-6:
                best = (hit, t, b)
            if hit <= 0:
                break
        out.append(best[1])
        boxes.append(best[2])
    return out


def _light_pic_box(scene: Scene, prefix: str, light_id: str, s: float, ox: float, oy: float, light) -> tuple[float, float, float, float]:
    pic = next((it for it in scene.items if isinstance(it, Pic) and it.name == f"{prefix}{light_id}_照明"), None)
    if pic is not None:
        box = _item_box(pic)
        if box:
            return box
    cx, cy = ox + s * light.face[0], oy + s * light.face[1]
    return (cx - 8.0, cy - 6.0, cx + 8.0, cy + 6.0)


def _line_obstacle(line: Line, pad: float = 1.6) -> tuple[float, float, float, float]:
    """寸法線・光軸を、ラベルが線に乗らない幅の枠にする。"""
    x0, x1 = (line.x1, line.x2) if line.x1 <= line.x2 else (line.x2, line.x1)
    y0, y1 = (line.y1, line.y2) if line.y1 <= line.y2 else (line.y2, line.y1)
    if abs(line.x1 - line.x2) <= 0.8:
        return (line.x1 - pad, y0 - pad, line.x1 + pad, y1 + pad)
    if abs(line.y1 - line.y2) <= 0.8:
        return (x0 - pad, line.y1 - pad, x1 + pad, line.y1 + pad)
    return (x0 - pad, y0 - pad, x1 + pad, y1 + pad)


def _box_gap(a, b) -> float:
    dx = max(b[0] - a[2], a[0] - b[2], 0.0)
    dy = max(b[1] - a[3], a[1] - b[3], 0.0)
    return math.hypot(dx, dy)


def _front_text_obstacles(scene: Scene, skip: str | None = None) -> list[tuple[float, float, float, float]]:
    """正面図のラベルを重ねない枠。図本体、寸法値、寸法線、ほかのラベル。"""
    boxes = []
    for it in scene.items:
        name = getattr(it, "name", "") or ""
        if skip and name == skip:
            continue
        if "平面_" in name or "背面_" in name:
            continue
        if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
            box = _item_box(it)
            if box:
                boxes.append(box)
        elif isinstance(it, (Pic, Box)):
            box = _item_box(it)
            if box:
                boxes.append(box)
    return boxes


LIGHT_LABEL_GAP = 3.0


def _side_order(prefer: str) -> tuple[str, ...]:
    if prefer == "left":
        return ("left", "below", "above", "right")
    if prefer == "right":
        return ("right", "below", "above", "left")
    if prefer == "below":
        return ("below", "left", "right", "above")
    return ("above", "below", "left", "right")


def _light_label_candidates(box, tw: float, th: float, prefer: str) -> list[tuple[float, float]]:
    """照明のすぐ上下左右。prefer は above / below / left / right。"""
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    spots = []
    for gap in (2.0, 5.0, 9.0, 14.0, 20.0, 28.0):
        sides = {
            "left": (x0 - gap - tw, cy - th / 2),
            "right": (x1 + gap, cy - th / 2),
            "above": (cx - tw / 2, y0 - gap - th),
            "below": (cx - tw / 2, y1 + gap),
        }
        for side in _side_order(prefer):
            spots.append(sides[side])
            if side in ("above", "below"):
                spots.append((x0 - tw, sides[side][1]))
                spots.append((x1, sides[side][1]))
            else:
                spots.append((sides[side][0], y0 - th))
                spots.append((sides[side][0], y1))
    return spots


def _label_hits(cand, obstacles) -> float:
    return sum(_boxes_hit(cand, other, 1.4) for other in obstacles)


def _wrong_side(cand, box, origin_x: float | None) -> bool:
    """照明と反対側のカメラ側へはみ出したラベルは、対応が取りにくい。"""
    if origin_x is None:
        return False
    light_cx = (box[0] + box[2]) / 2
    label_cx = (cand[0] + cand[2]) / 2
    if light_cx <= origin_x - 4.0:
        return label_cx > origin_x + 8.0
    if light_cx >= origin_x + 4.0:
        return label_cx < origin_x - 8.0
    return False


def _choose_light_label(box, tw, th, prefer, obstacles, others, x_min, x_max, y_min, y_max, origin_x=None):
    best = None
    min_gap = 2.0
    for x, y in _light_label_candidates(box, tw, th, prefer):
        cand = (x, y, x + tw, y + th)
        if cand[0] < x_min - 0.5 or cand[2] > x_max + 0.5 or cand[1] < y_min - 0.5 or cand[3] > y_max + 0.5:
            continue
        if _wrong_side(cand, box, origin_x):
            continue
        own = _box_gap(cand, box)
        if own < min_gap:
            continue
        hit = _label_hits(cand, obstacles)
        nearer_other = min((_box_gap(cand, other) for other in others), default=99.0)
        if nearer_other + 1.0 < own:
            continue
        far = max(0.0, own - 16.0) * 2.0
        # 重なりのある候補は、空いている候補より必ず後ろにする
        score = (1000.0 if hit > 0 else 0.0) + hit + own + far
        if best is None or score < best[0] - 1e-6:
            best = (score, cand, hit)
        if hit <= 0 and own <= 10.0:
            break
    if best is None:
        x = box[2] + min_gap
        return (x, box[3] + min_gap, x + tw, box[3] + min_gap + th)
    return best[1]


def _column_boxes(union, sizes, side: str, gap: float):
    cx = (union[0] + union[2]) / 2
    cy = (union[1] + union[3]) / 2
    total_h = sum(th for _tw, th in sizes) + 2.0 * (len(sizes) - 1)
    spots = []
    if side in ("left", "right"):
        y = cy - total_h / 2
        for tw, th in sizes:
            x = union[0] - gap - tw if side == "left" else union[2] + gap
            spots.append((x, y, x + tw, y + th))
            y += th + 2.0
    else:
        y = union[1] - gap - total_h if side == "above" else union[3] + gap
        for tw, th in sizes:
            x = cx - tw / 2
            spots.append((x, y, x + tw, y + th))
            y += th + 2.0
    return spots


def _plan_view_right(scene: Scene) -> float | None:
    right = None
    for it in scene.items:
        name = getattr(it, "name", "") or ""
        if not (name.startswith("OL_平面_") or name.endswith("caption_top")):
            continue
        box = _item_box(it)
        if box:
            right = box[2] if right is None else max(right, box[2])
    return right


def _outward_label_gap(scene: Scene, union, side: str, base: str, label_w: float = 72.0) -> float:
    """照明のすぐ横。平面図にかかるときだけ、平面図の右へ寄せる。"""
    gap = 4.0
    if side == "left":
        plan_right = _plan_view_right(scene)
        if plan_right is not None:
            left = union[0] - gap - label_w
            if left < plan_right + 3.0:
                gap = max(2.0, union[0] - label_w - (plan_right + 3.0))
    return gap


def _clear_dims_from_boxes(scene: Scene, boxes, x_min: float, x_max: float) -> None:
    """照明ラベルの列にかかる寸法値を、列の上下へ寄せる。"""
    if not boxes:
        return
    top = min(box[1] for box in boxes)
    bottom = max(box[3] for box in boxes)
    for dim in [it for it in scene.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim"]:
        box = _item_box(dim)
        raw = (dim.x, dim.y, dim.x + dim.w, dim.y + dim.h)
        if not box:
            continue
        hits = any(_boxes_hit(box, other, 1.2) > 0 or _boxes_hit(raw, other, 1.2) > 0 for other in boxes)
        if not hits:
            continue
        if box[3] > top and box[1] < bottom:
            up = box[3] - (top - 2.0)
            down = (bottom + 2.0) - box[1]
            dim.y += -up if up <= down else down
        dim.x = min(max(dim.x, x_min), max(x_min, x_max - dim.w))


def _stacked_label_positions(union, sizes, prefer, obstacles, others, x_min, x_max, y_min, y_max, origin_x=None, side_gap=3.0):
    """重なった照明のラベルを、同じ側へ番号順に並べる。"""
    if not sizes:
        return None
    sides = []
    for side in (prefer, "below", "above", "left", "right"):
        if side not in sides:
            sides.append(side)
    best = None
    for gap in (3.0, 6.0, 10.0, 16.0, 22.0):
        for side in sides:
            use_gap = max(gap, side_gap) if side == prefer else gap
            boxes = _column_boxes(union, sizes, side, use_gap)
            if any(
                box[0] < x_min - 0.5 or box[2] > x_max + 0.5 or box[1] < y_min - 0.5 or box[3] > y_max + 0.5
                for box in boxes
            ):
                continue
            if any(_box_gap(box, union) < LIGHT_LABEL_GAP for box in boxes):
                continue
            if any(_wrong_side(box, union, origin_x) for box in boxes):
                continue
            hit = sum(_label_hits(box, obstacles) for box in boxes)
            hit += sum(_boxes_hit(a, b, 1.4) for i, a in enumerate(boxes) for b in boxes[i + 1:])
            own = max(_box_gap(box, union) for box in boxes)
            nearer = min((_box_gap(box, other) for box in boxes for other in others), default=99.0)
            if nearer + 1.0 < own:
                continue
            score = (1000.0 if hit > 0 else 0.0) + hit + own
            if best is None or score < best[0] - 1e-6:
                best = (score, [(box[0], box[1]) for box in boxes], hit, own)
            if hit <= 0 and own <= 12.0:
                return [(box[0], box[1]) for box in boxes]
    if best is None or best[2] > 0 or best[3] > 52.0:
        return None
    return best[1]


def _place_front_light_labels(scene: Scene, layout: StageLayout, dims, s: float, ox: float, oy: float,
                             placer: TagPlacer, prefix: str) -> None:
    """照明ラベルを、対応する照明のすぐ横へ置く。寸法線・カメラ・ほかの照明には重ねない。"""
    lights = [light for light in layout.lights if light.ok]
    boxes = {light.id: _light_pic_box(scene, prefix, light.id, s, ox, oy, light) for light in lights}
    grouped: dict[str, list] = {}
    for light in lights:
        grouped.setdefault(light.base, []).append(light)
    y_min = placer.y_min if placer.y_min is not None else 4.0
    y_max = placer.y_max if placer.y_max is not None else scene.slide_h - 4.0
    for base, group in grouped.items():
        group = sorted(group, key=lambda item: item.id)
        union = (
            min(boxes[item.id][0] for item in group),
            min(boxes[item.id][1] for item in group),
            max(boxes[item.id][2] for item in group),
            max(boxes[item.id][3] for item in group),
        )
        stacked = len(group) > 1 and (union[3] - union[1]) < 28.0
        prefer = "left" if union[0] <= ox else "right"
        texts = [light_label_text(light, not isinstance(dims.get(light.id), LightDims)) for light in group]
        sizes = [text_box_size(text, 9) for text in texts]
        placed_group = None
        if stacked:
            gap = _outward_label_gap(scene, union, prefer, base, max(tw for tw, _th in sizes))
            _clear_dims_from_boxes(scene, _column_boxes(union, sizes, prefer, gap), placer.x_min, placer.x_max)
            obstacles = _front_text_obstacles(scene)
            obstacles.extend((t.x, t.y, t.x + t.w, t.y + t.h) for t in placer.tags if t.name and not t.name.startswith("block"))
            others = [boxes[other.id] for other in lights if other.base != base]
            placed_group = _stacked_label_positions(
                union, sizes, prefer, obstacles, others,
                placer.x_min, placer.x_max, y_min, y_max, ox, gap,
            )
        for index, light in enumerate(group):
            box = boxes[light.id]
            text = texts[index]
            tw, th = sizes[index]
            if placed_group is not None:
                px, py = placed_group[index]
                placed = (px, py, px + tw, py + th)
            else:
                if (box[3] - box[1]) >= (box[2] - box[0]):
                    one_prefer = "below"
                    anchor = box
                else:
                    one_prefer = "left" if box[0] <= ox else "right"
                    anchor = box
                obstacles = _front_text_obstacles(scene, skip=f"{prefix}{light.id}_ラベル")
                obstacles.extend((t.x, t.y, t.x + t.w, t.y + t.h) for t in placer.tags if t.name and not t.name.startswith("block"))
                others = [boxes[other.id] for other in lights if other.id != light.id]
                placed = _choose_light_label(
                    anchor, tw, th, one_prefer, obstacles, others,
                    placer.x_min, placer.x_max, y_min, y_max, ox,
                )
            tag = Tag(text, placed[0], placed[1], tw, th, 1, _light_label(), 9, f"{prefix}{light.id}_ラベル")
            placer.tags.append(tag)
            item = _tag_text(tag)
            item.fill = (255, 255, 255)
            item.fill_transparency = 0.12
            scene.items.append(item)


def _realign_rear_labels(sc: Scene, ctx: _Ctx) -> None:
    """背面カメラを短辺に合わせたあと、ラベルをそのカメラの直下へ戻す。"""
    pics = [it for it in sc.items if isinstance(it, Pic) and (it.name or "").startswith(ctx.P + "背面_") and "カメラ" in (it.name or "")]
    for pic in pics:
        owner = (pic.name or "").replace(ctx.P + "背面_", "").split("_")[0]
        label = next((it for it in sc.items if isinstance(it, Text) and (it.name or "") == f"{ctx.P}背面_{owner}_ラベル"), None)
        if label is None:
            continue
        label.x = pic.cx - label.w / 2
        label.y = pic.cy + pic.h / 2 + 2.0
    labels = [it for it in sc.items if isinstance(it, Text) and (it.name or "").startswith(ctx.P + "背面_") and (it.name or "").endswith("_ラベル")]
    labels.sort(key=lambda it: it.x)
    for prev, cur in zip(labels, labels[1:]):
        if prev.x + prev.w + 2.0 > cur.x and abs(prev.y - cur.y) < prev.h:
            cur.x = prev.x + prev.w + 2.0


def _label_obstacles(sc: Scene, skip: Text, *, lines: bool = False) -> list[tuple[float, float, float, float]]:
    boxes = []
    for it in sc.items:
        if it is skip:
            continue
        name = getattr(it, "name", "") or ""
        if lines and isinstance(it, Line) and "寸法線" in name:
            boxes.append(_line_obstacle(it, 1.2))
            continue
        if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
            box = _item_box(it)
            if box:
                boxes.append(box)
        elif isinstance(it, (Pic, Box)):
            box = _item_box(it)
            if box:
                boxes.append(box)
    return boxes


def _nudge_label_clear(label: Text, obstacles, x_min: float, x_max: float,
                      y_min: float = 4.0, y_max: float = 536.0) -> None:
    box = (label.x, label.y, label.x + label.w, label.y + label.h)
    if not any(_boxes_hit(box, other, 0.8) > 0 for other in obstacles):
        return
    for dy in (0.0, 8.0, -8.0, 16.0, -16.0, 24.0, -24.0, 32.0, -32.0):
        for dx in (0.0, 8.0, -8.0, 16.0, -16.0, 28.0, -28.0):
            cand_x = min(max(label.x + dx, x_min), max(x_min, x_max - label.w))
            cand_y = min(max(label.y + dy, y_min), max(y_min, y_max - label.h))
            cand = (cand_x, cand_y, cand_x + label.w, cand_y + label.h)
            if not any(_boxes_hit(cand, other, 0.8) > 0 for other in obstacles):
                label.x, label.y = cand_x, cand_y
                return


def _drop_settings_clear_of_rear(sc: Scene, ctx: _Ctx) -> None:
    """背面ラベルを直下へ戻したあと一覧が重なるなら、読める高さが残る範囲で一覧を下げる。"""
    settings = next((it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "settings"), None)
    if settings is None or not ctx.do_rear:
        return
    rear_boxes = []
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith(ctx.P + "背面_") or name.endswith("caption_rear"):
            box = _item_box(it)
            if box:
                rear_boxes.append(box)
    sbox = _item_box(settings)
    if not rear_boxes or not sbox or not any(_boxes_hit(sbox, box, 1.0) > 0 for box in rear_boxes):
        return
    bottom = (sc.area[1] + sc.area[3]) if sc.area else sc.slide_h - 36.0
    below = max(box[3] for box in rear_boxes) + 4.0
    if below + 28.0 > bottom:
        return
    settings.y = below
    settings.h = min(settings.h, max(16.0, bottom - below - 2.0))
    _realign_rear_labels(sc, ctx)


def _free_rear_labels_from_settings(sc: Scene, ctx: _Ctx) -> None:
    """設定一覧にかかった背面ラベルを、対応する背面カメラの横へ逃がす。"""
    settings = next((it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "settings"), None)
    if settings is None or not ctx.do_rear:
        return
    sbox = _item_box(settings)
    if not sbox:
        return
    pics = [it for it in sc.items if isinstance(it, Pic) and (it.name or "").startswith(ctx.P + "背面_") and "カメラ" in (it.name or "")]
    others = []
    for it in sc.items:
        if it is settings:
            continue
        name = getattr(it, "name", "") or ""
        if name.startswith(ctx.P + "背面_") and name.endswith("_ラベル"):
            continue
        box = _item_box(it)
        if box:
            others.append(box)
    for pic in pics:
        owner = (pic.name or "").replace(ctx.P + "背面_", "").split("_")[0]
        label = next((it for it in sc.items if isinstance(it, Text) and (it.name or "") == f"{ctx.P}背面_{owner}_ラベル"), None)
        if label is None or _boxes_hit(_item_box(label), sbox, 1.0) <= 0:
            continue
        cy = pic.cy - label.h / 2
        candidates = (
            (pic.cx + pic.w / 2 + 4.0, cy),
            (pic.cx - pic.w / 2 - 4.0 - label.w, cy),
        )
        for x, y in candidates:
            cand = (x, y, x + label.w, y + label.h)
            if cand[0] < 4.0 or cand[2] > sc.slide_w - 4.0:
                continue
            if _boxes_hit(cand, sbox, 1.0) > 0:
                continue
            if any(_boxes_hit(cand, other, 1.0) > 0 for other in others):
                continue
            label.x, label.y = x, y
            others.append(cand)
            break


def _reseat_front_light_labels(sc: Scene, ctx: _Ctx) -> None:
    """照明ラベルを、自分の照明のすぐそばへ置き直す。重なった照明は上下に分ける。"""
    lights = [
        it for it in sc.items
        if isinstance(it, Pic) and (it.name or "").endswith("_照明")
        and "平面_" not in (it.name or "") and "背面_" not in (it.name or "")
    ]
    if not lights:
        return
    L, T, W, H = sc.area if sc.area else (0.0, 0.0, sc.slide_w, sc.slide_h)
    x_min, x_max = max(4.0, L - 8.0), min(sc.slide_w - 4.0, L + W + 28.0)
    y_min, y_max = max(4.0, T), min(sc.slide_h - 4.0, T + H)
    groups: dict[str, list] = {}
    for pic in lights:
        light_id = (pic.name or "")[len(ctx.P):-len("_照明")]
        base = light_id.rsplit("_L", 1)[0]
        groups.setdefault(base, []).append(pic)
    for base, group in groups.items():
        group = sorted(group, key=lambda pic: pic.name or "")
        boxes = [_item_box(pic) for pic in group]
        boxes = [box for box in boxes if box]
        if not boxes:
            continue
        union = (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))
        stacked = len(group) > 1 and (union[3] - union[1]) < 28.0
        origin_x = sc.front_origin[0] if sc.front_origin else union[0]
        prefer = "left" if union[0] <= origin_x else "right"
        labels = []
        for pic in group:
            light_id = (pic.name or "")[len(ctx.P):-len("_照明")]
            label = next((it for it in sc.items if isinstance(it, Text) and (it.name or "") == f"{ctx.P}{light_id}_ラベル"), None)
            if label is not None:
                labels.append(label)
        placed_group = None
        if stacked and len(labels) == len(group):
            gap = _outward_label_gap(sc, union, prefer, base, max(label.w for label in labels))
            _clear_dims_from_boxes(
                sc, _column_boxes(union, [(label.w, label.h) for label in labels], prefer, gap),
                x_min, x_max,
            )
            obstacles = []
            skip = {id(label) for label in labels}
            for it in sc.items:
                if id(it) in skip:
                    continue
                name = getattr(it, "name", "") or ""
                if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
                    box = _item_box(it)
                    if box:
                        obstacles.append(box)
                elif isinstance(it, (Pic, Box)):
                    box = _item_box(it)
                    if box:
                        obstacles.append(box)
            others = []
            for other in lights:
                other_id = (other.name or "")[len(ctx.P):-len("_照明")]
                if other_id.rsplit("_L", 1)[0] == base:
                    continue
                other_box = _item_box(other)
                if other_box:
                    others.append(other_box)
            placed_group = _stacked_label_positions(
                union, [(label.w, label.h) for label in labels], prefer, obstacles, others,
                x_min, min(sc.slide_w - 4.0, x_max + 8.0), y_min, y_max, origin_x, gap,
            )
        if placed_group is not None:
            for label, (px, py) in zip(labels, placed_group):
                label.x, label.y = px, py
                label.fill = (255, 255, 255)
                label.fill_transparency = 0.12
            continue
        for pic in group:
            light_id = (pic.name or "")[len(ctx.P):-len("_照明")]
            label = next((it for it in sc.items if isinstance(it, Text) and (it.name or "") == f"{ctx.P}{light_id}_ラベル"), None)
            box = _item_box(pic)
            if label is None or box is None:
                continue
            if (box[3] - box[1]) >= (box[2] - box[0]):
                one_prefer = "below"
            else:
                one_prefer = "left" if box[0] <= origin_x else "right"
            obstacles = _label_obstacles(sc, label, lines=False)
            others = []
            for other in lights:
                if other is pic:
                    continue
                other_box = _item_box(other)
                if other_box:
                    others.append(other_box)
            placed = _choose_light_label(
                box, label.w, label.h, one_prefer, obstacles, others, x_min, x_max, y_min, y_max, origin_x,
            )
            label.x, label.y = placed[0], placed[1]
            label.fill = (255, 255, 255)
            label.fill_transparency = 0.12


def _dim_line(sc: Scene, dim: Text):
    name = dim.name or ""
    if "寸法値" not in name:
        return None
    line_name = name.replace("寸法値", "寸法線")
    return next((it for it in sc.items if isinstance(it, Line) and (it.name or "") == line_name), None)


def _dim_line_offset(dim: Text, line: Line) -> float:
    """寸法値の中心が、寸法線の中央からどれだけ離れているか。"""
    box = _item_box(dim)
    if not box:
        return 0.0
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    mx, my = (line.x1 + line.x2) / 2, (line.y1 + line.y2) / 2
    return math.hypot(cx - mx, cy - my)


def _dim_text_obstacles(sc: Scene, dim: Text) -> list[tuple[float, float, float, float]]:
    obstacles = []
    for it in sc.items:
        if it is dim:
            continue
        name = getattr(it, "name", "") or ""
        if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
            box = _item_box(it)
            if box:
                obstacles.append(box)
        elif isinstance(it, (Pic, Box)) and "平面_" not in name and "背面_" not in name:
            box = _item_box(it)
            if box:
                obstacles.append(box)
    return obstacles


def _dim_overlaps_span(dim: Text, line: Line) -> bool:
    """寸法値の中心が、対応する寸法線の長さの範囲に入っているか。"""
    box = _item_box(dim)
    if not box:
        return False
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    if abs(line.x1 - line.x2) <= 1.0:
        lo, hi = sorted((line.y1, line.y2))
        return lo - 2.0 <= cy <= hi + 2.0
    lo, hi = sorted((line.x1, line.x2))
    return lo - 2.0 <= cx <= hi + 2.0


def _slide_wd_texts_onto_lines(sc: Scene) -> None:
    """寸法線の範囲から外れた WD 値を、線の上へ戻す。"""
    dims = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim" and "WD" in (it.name or "")]
    for _pass in range(2):
        for dim in dims:
            line = _dim_line(sc, dim)
            if line is None or _dim_overlaps_span(dim, line):
                continue
            box = _item_box(dim)
            if not box:
                continue
            obstacles = _dim_text_obstacles(sc, dim)
            mx, my = (line.x1 + line.x2) / 2, (line.y1 + line.y2) / 2
            vertical = abs(line.x1 - line.x2) <= 1.0
            cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
            best = None
            for shift in (0.0, -6.0, 6.0, -12.0, 12.0, -18.0, 18.0, -24.0, 24.0):
                for step in range(0, 24):
                    dist = 4.0 * step
                    if vertical:
                        cand_x = dim.x + shift
                        cand_y = dim.y + ((dist if my >= cy else -dist) if step else 0.0)
                    else:
                        cand_x = dim.x + ((dist if mx >= cx else -dist) if step else 0.0)
                        cand_y = dim.y + shift
                    moved = Text(dim.name, dim.text, cand_x, cand_y, dim.w, dim.h, dim.size, dim.color, dim.align, dim.rot)
                    cand = _item_box(moved)
                    if not cand or not _dim_overlaps_span(moved, line):
                        continue
                    if any(_boxes_hit(cand, other, 1.4) > 0 for other in obstacles):
                        continue
                    offset = _dim_line_offset(moved, line)
                    rank = (abs(shift), offset)
                    if best is None or rank < best[0]:
                        best = (rank, cand_x, cand_y)
                if best and best[0][0] == abs(shift):
                    break
            if best:
                dim.x, dim.y = best[1], best[2]


def _pull_wd_texts_to_line_side(sc: Scene) -> None:
    """線の範囲には戻ったが、線から上下に離れた WD 値を線の近くへ戻す。"""
    for dim in [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim" and "WD" in (it.name or "")]:
        line = _dim_line(sc, dim)
        box = _item_box(dim)
        if line is None or not box or not _dim_overlaps_span(dim, line):
            continue
        vertical = abs(line.x1 - line.x2) <= 1.0
        cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
        mx, my = (line.x1 + line.x2) / 2, (line.y1 + line.y2) / 2
        gap = abs(cx - mx) if vertical else abs(cy - my)
        if gap <= 14.0:
            continue
        obstacles = _dim_text_obstacles(sc, dim)
        best = None
        for step in range(1, 12):
            dist = 3.0 * step
            if vertical:
                cand_x = dim.x + (dist if mx >= cx else -dist)
                cand_y = dim.y
            else:
                cand_x = dim.x
                cand_y = dim.y + (dist if my >= cy else -dist)
            moved = Text(dim.name, dim.text, cand_x, cand_y, dim.w, dim.h, dim.size, dim.color, dim.align, dim.rot)
            cand = _item_box(moved)
            if not cand or not _dim_overlaps_span(moved, line):
                continue
            if any(_boxes_hit(cand, other, 1.4) > 0 for other in obstacles):
                continue
            mcx, mcy = (cand[0] + cand[2]) / 2, (cand[1] + cand[3]) / 2
            new_gap = abs(mcx - mx) if vertical else abs(mcy - my)
            if new_gap + 1.0 < gap and (best is None or new_gap < best[0]):
                best = (new_gap, cand_x, cand_y)
        if best:
            dim.x, dim.y = best[1], best[2]


def _spread_close_dim_texts(sc: Scene) -> None:
    """隣り合う寸法値が近すぎるとき、それぞれの寸法線側へ寄せる。"""
    dims = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim"]
    for _pass in range(2):
        moved_any = False
        for dim in dims:
            box = _item_box(dim)
            line = _dim_line(sc, dim)
            if not box or line is None:
                continue
            close = False
            for other in dims:
                if other is dim:
                    continue
                other_box = _item_box(other)
                if not other_box:
                    continue
                dx = max(other_box[0] - box[2], box[0] - other_box[2], 0.0)
                dy = max(other_box[1] - box[3], box[1] - other_box[3], 0.0)
                if (dx * dx + dy * dy) ** 0.5 < 3.0:
                    close = True
                    break
            if not close:
                continue
            obstacles = _dim_text_obstacles(sc, dim)
            mx, my = (line.x1 + line.x2) / 2, (line.y1 + line.y2) / 2
            vertical = abs(line.x1 - line.x2) <= 1.0
            cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
            best = None
            for dist in (3.0, 6.0, 9.0, 12.0):
                if vertical:
                    cand_x = dim.x + (dist if mx >= cx else -dist)
                    cand_y = dim.y
                else:
                    cand_x = dim.x
                    cand_y = dim.y + (dist if my >= cy else -dist)
                moved = Text(dim.name, dim.text, cand_x, cand_y, dim.w, dim.h, dim.size, dim.color, dim.align, dim.rot)
                cand = _item_box(moved)
                if not cand or any(_boxes_hit(cand, other, 1.4) > 0 for other in obstacles):
                    continue
                if not _dim_overlaps_span(moved, line):
                    continue
                best = (cand_x, cand_y)
                break
            if best:
                dim.x, dim.y = best
                moved_any = True
        if not moved_any:
            break


def _pull_dim_texts_to_lines(sc: Scene, ctx: _Ctx) -> None:
    """寸法線から離れすぎた寸法値を、重ならない範囲で線の近くへ戻す。"""
    dims = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim"]
    for dim in dims:
        line = _dim_line(sc, dim)
        if line is None:
            continue
        if _dim_line_offset(dim, line) <= 16.0:
            continue
        obstacles = []
        for it in sc.items:
            if it is dim:
                continue
            name = getattr(it, "name", "") or ""
            if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
                box = _item_box(it)
                if box:
                    obstacles.append(box)
            elif isinstance(it, (Pic, Box)) and "平面_" not in name and "背面_" not in name:
                box = _item_box(it)
                if box:
                    obstacles.append(box)
        mx, my = (line.x1 + line.x2) / 2, (line.y1 + line.y2) / 2
        vertical = abs(line.x1 - line.x2) <= 1.0
        box = _item_box(dim)
        if not box:
            continue
        cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
        best = None
        for step in (4.0, 8.0, 12.0, 16.0, 22.0):
            if vertical:
                target_x = mx + (6.7 if cx >= mx else -6.7)
                cand_x = dim.x + max(-step, min(step, target_x - cx))
                cand_y = dim.y
            else:
                target_y = my + (6.7 if cy >= my else -6.7)
                cand_x = dim.x
                cand_y = dim.y + max(-step, min(step, target_y - cy))
            moved = Text(dim.name, dim.text, cand_x, cand_y, dim.w, dim.h, dim.size, dim.color, dim.align, dim.rot)
            cand = _item_box(moved)
            if not cand:
                continue
            hit = sum(_boxes_hit(cand, other, 1.0) for other in obstacles)
            offset = _dim_line_offset(moved, line)
            if hit <= 0 and (best is None or offset < best[0]):
                best = (offset, cand_x, cand_y)
        if best and best[0] + 1.0 < _dim_line_offset(dim, line):
            dim.x, dim.y = best[1], best[2]


def _separate_dim_texts(sc: Scene, ctx: _Ctx) -> None:
    """寸法値が照明・ラベル・図に重なるときは、寸法線の近くで少しだけずらす。"""
    L, T, W, H = sc.area if sc.area else (0.0, 0.0, sc.slide_w, sc.slide_h)
    x_min, x_max = max(4.0, L - 8.0), min(sc.slide_w - 4.0, L + W + 28.0)
    y_min, y_max = max(4.0, T), min(sc.slide_h - 4.0, T + H)
    dims = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim"]
    for dim in dims:
        obstacles = []
        for it in sc.items:
            if it is dim:
                continue
            name = getattr(it, "name", "") or ""
            if isinstance(it, Text) and getattr(it, "kind", "") in ("label", "dim", "caption", "settings"):
                box = _item_box(it)
                if box:
                    obstacles.append(box)
            elif isinstance(it, (Pic, Box)) and "平面_" not in name and "背面_" not in name:
                box = _item_box(it)
                if box:
                    obstacles.append(box)
        box = _item_box(dim)
        raw = (dim.x, dim.y, dim.x + dim.w, dim.y + dim.h)
        if not box or not any(_boxes_hit(box, other, 1.2) > 0 or _boxes_hit(raw, other, 1.2) > 0 for other in obstacles):
            continue
        line = _dim_line(sc, dim)
        best = None
        for dist in (3.0, 6.0, 9.0, 12.0, 16.0):
            for dx, dy in ((0.0, -dist), (0.0, dist), (-dist, 0.0), (dist, 0.0), (-dist, -dist), (dist, -dist), (-dist, dist), (dist, dist)):
                cand_x = min(max(dim.x + dx, x_min), max(x_min, x_max - dim.w))
                cand_y = min(max(dim.y + dy, y_min), max(y_min, y_max - dim.h))
                moved = Text(dim.name, dim.text, cand_x, cand_y, dim.w, dim.h, dim.size, dim.color, dim.align, dim.rot)
                cand = _item_box(moved)
                if not cand:
                    continue
                raw_cand = (cand_x, cand_y, cand_x + dim.w, cand_y + dim.h)
                hit = sum(_boxes_hit(cand, other, 1.2) + _boxes_hit(raw_cand, other, 1.2) for other in obstacles)
                shift = abs(dx) + abs(dy)
                offset = _dim_line_offset(moved, line) if line is not None else 0.0
                rank = (hit, offset, shift)
                if best is None or rank < best[0]:
                    best = (rank, cand_x, cand_y)
                if hit <= 0:
                    break
            if best and best[0][0] <= 0:
                break
        if best:
            dim.x, dim.y = best[1], best[2]


def _tidy_scene_labels(sc: Scene, ctx: _Ctx) -> None:
    """ラベルを図・寸法値・他ラベルから離し、照明ラベルは自分の照明の近くに保つ。"""
    if ctx.do_rear:
        _realign_rear_labels(sc, ctx)
    L, T, W, H = sc.area if sc.area else (0.0, 0.0, sc.slide_w, sc.slide_h)
    x_min, x_max = max(4.0, L - 4.0), min(sc.slide_w - 4.0, L + W + 4.0)
    y_min, y_max = max(4.0, T), min(sc.slide_h - 4.0, T + H)
    _separate_dim_texts(sc, ctx)
    _reseat_front_light_labels(sc, ctx)
    for label in [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "label"]:
        name = label.name or ""
        if name.endswith("_ラベル") and "_L" in name and "平面_" not in name and "背面_" not in name:
            continue
        label.x = min(max(label.x, x_min), x_max - label.w)
        label.y = min(max(label.y, y_min), y_max - label.h)
        _nudge_label_clear(label, _label_obstacles(sc, label), x_min, x_max, y_min, y_max)
    # 寸法値がラベルや図に重なるときは、寸法値を少しずらす
    _separate_dim_texts(sc, ctx)
    _reseat_front_light_labels(sc, ctx)
    _separate_dim_texts(sc, ctx)
    _pull_dim_texts_to_lines(sc, ctx)
    for label in [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "label"]:
        name = label.name or ""
        if name.endswith("_ラベル") and "_L" in name and "平面_" not in name and "背面_" not in name:
            continue
        _nudge_label_clear(label, _label_obstacles(sc, label), x_min, x_max, y_min, y_max)
    _separate_dim_texts(sc, ctx)
    _pull_dim_texts_to_lines(sc, ctx)
    # まだ重なるラベルは、もう一度だけ離す
    labels = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "label"]
    for label in labels:
        name = label.name or ""
        if name.endswith("_ラベル") and "_L" in name and "平面_" not in name and "背面_" not in name:
            continue
        _nudge_label_clear(label, _label_obstacles(sc, label), x_min, x_max, y_min, y_max)
    labels = [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "label"]
    for i, a in enumerate(labels):
        for b in labels[i + 1:]:
            if _boxes_hit((a.x, a.y, a.x + a.w, a.y + a.h), (b.x, b.y, b.x + b.w, b.y + b.h), 0.6) <= 0:
                continue
            b.y = min(a.y + a.h + 1.5, max(y_min, y_max - b.h))
            if b.y < a.y + a.h and b.x < a.x + a.w and a.x < b.x + b.w:
                b.x = min(max(a.x + a.w + 2.0, x_min), max(x_min, x_max - b.w))
    _free_rear_labels_from_settings(sc, ctx)
    _drop_settings_clear_of_rear(sc, ctx)
    _slide_wd_texts_onto_lines(sc)
    _pull_wd_texts_to_line_side(sc)
    _spread_close_dim_texts(sc)
    _reseat_front_light_labels(sc, ctx)
    _separate_dim_texts(sc, ctx)
    _slide_wd_texts_onto_lines(sc)
    _pull_wd_texts_to_line_side(sc)
    _lift_dims_off_light_labels(sc)
    _spread_close_dim_texts(sc)
    _pull_wd_texts_to_line_side(sc)
    _restore_front_camera_labels(sc, ctx)


def _lift_dims_off_light_labels(sc: Scene) -> None:
    """照明ラベルにかかった WD 寸法値を、ラベルの上へ逃がす。"""
    labels = [
        it for it in sc.items
        if isinstance(it, Text) and (it.name or "").endswith("_ラベル") and "_L" in (it.name or "")
        and "平面_" not in (it.name or "") and "背面_" not in (it.name or "")
    ]
    for dim in [it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "dim" and "WD" in (it.name or "")]:
        box = _item_box(dim)
        if not box:
            continue
        hit = [lb for lb in labels if _boxes_hit(box, (lb.x, lb.y, lb.x + lb.w, lb.y + lb.h), 1.0) > 0]
        if not hit:
            continue
        top = min(lb.y for lb in hit)
        dim.y -= box[3] - (top - 2.0)


def _recenter_front_above_settings(sc: Scene, ctx: _Ctx) -> None:
    """側面図を描画域の上下中央へ寄せ、型番一覧の上に収める。"""
    if not ctx.do_front:
        return
    settings = next((it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "settings"), None)
    L, T, W, H = ctx.area
    floor = (settings.y - 6.0) if settings is not None else T + H
    boxes = []
    for it in sc.items:
        if getattr(it, "kind", "") == "settings":
            continue
        box = _item_box(it)
        if box:
            boxes.append(box)
    if not boxes:
        return
    y0, y1 = min(b[1] for b in boxes), max(b[3] for b in boxes)
    height = y1 - y0
    avail = max(floor - T, height)
    target = T + max(0.0, (avail - height) / 2.0)
    dy = target - y0
    if y1 + dy > floor:
        dy = floor - y1
    if y0 + dy < T:
        dy = T - y0
        if settings is not None and y1 + dy > settings.y - 4.0:
            # 下が一覧にかかるときは、一覧を図の上の空きへ移す
            settings.y = max(T, y0 + dy - settings.h - 4.0)
    if abs(dy) < 2.0:
        return
    moving = [it for it in sc.items if getattr(it, "kind", "") != "settings"]
    _nudge_items(moving, 0.0, dy)
    if sc.front_origin:
        sc.front_origin = (sc.front_origin[0], sc.front_origin[1] + dy)
    if sc.top_origin:
        sc.top_origin = (sc.top_origin[0], sc.top_origin[1] + dy)


def _lift_settings_off_drawings(sc: Scene, ctx: _Ctx) -> None:
    """型番一覧がカメラやレンズに重なるときは、図の外へ逃がす。"""
    settings = next((it for it in sc.items if isinstance(it, Text) and getattr(it, "kind", "") == "settings"), None)
    if settings is None:
        return
    drawings = []
    for it in sc.items:
        if it is settings:
            continue
        name = getattr(it, "name", "") or ""
        if isinstance(it, (Pic, Box)) and "平面_" not in name:
            box = _item_box(it)
            if box:
                drawings.append(box)
    box = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    if not any(_boxes_hit(box, other, 2.0) > 0 for other in drawings):
        return
    L, T, W, H = sc.area if sc.area else (0.0, 0.0, sc.slide_w, sc.slide_h)
    top = min((b[1] for b in drawings), default=T + H)
    bottom = max((b[3] for b in drawings), default=T)
    left_limit = min((b[0] for b in drawings), default=L + W)
    narrow = min(settings.w, max(96.0, left_limit - L - 6.0), 160.0)

    def clear(x, y, w, h) -> bool:
        box = (x, y, x + w, y + h)
        return not any(_boxes_hit(box, other, 2.0) > 0 for other in drawings)

    if bottom + 6.0 + settings.h <= T + H and clear(L, bottom + 6.0, settings.w, settings.h):
        settings.x, settings.y = L, bottom + 6.0
        return
    if settings.h + 4.0 <= top - T and clear(L, max(T, top - settings.h - 4.0), settings.w, settings.h):
        settings.x, settings.y = L, max(T, top - settings.h - 4.0)
        return
    for y in (T, max(T, T + H - settings.h)):
        if clear(L, y, narrow, settings.h):
            settings.x, settings.y, settings.w = L, y, narrow
            return
    settings.x, settings.y, settings.w = L, T, narrow


def _restore_front_camera_labels(sc: Scene, ctx: _Ctx) -> None:
    """図本体へ落ちたカメラ名を、カメラの横へ戻す。"""
    for pic in [it for it in sc.items if isinstance(it, Pic) and (it.name or "").endswith("_カメラ")
                and "平面_" not in (it.name or "") and "背面_" not in (it.name or "")]:
        cam_id = (pic.name or "")[len(ctx.P):-len("_カメラ")]
        label = next((it for it in sc.items if isinstance(it, Text) and (it.name or "") == f"{ctx.P}{cam_id}_ラベル"), None)
        body = _item_box(pic)
        if label is None or body is None:
            continue
        lens = next((it for it in sc.items if isinstance(it, Pic) and (it.name or "") == f"{ctx.P}{cam_id}_レンズ"), None)
        lens_box = _item_box(lens) if lens is not None else None
        lb = (label.x, label.y, label.x + label.w, label.y + label.h)
        on_body = _boxes_hit(lb, body, 0.6) > 0 or (lens_box is not None and _boxes_hit(lb, lens_box, 0.6) > 0)
        dropped = label.y > body[3] + 8.0
        spots = (
            (body[2] + 4.0, body[1] - label.h - 2.0),
            (body[2] + 4.0, (body[1] + body[3]) / 2 - label.h / 2),
            (body[0] - 4.0 - label.w, body[1] - label.h - 2.0),
            (body[0] - 4.0 - label.w, (body[1] + body[3]) / 2 - label.h / 2),
            ((body[0] + body[2]) / 2 - label.w / 2, body[1] - label.h - 3.0),
        )
        # 別カメラの近くにあるラベルも、自分のカメラへ戻す
        cx, cy = (label.x + label.w / 2, label.y + label.h / 2)
        own = math.hypot(cx - (body[0] + body[2]) / 2, cy - (body[1] + body[3]) / 2)
        others = []
        for other in sc.items:
            if not isinstance(other, Pic) or not (other.name or "").endswith("_カメラ"):
                continue
            if other is pic or "平面_" in (other.name or "") or "背面_" in (other.name or ""):
                continue
            ob = _item_box(other)
            if ob:
                others.append(math.hypot(cx - (ob[0] + ob[2]) / 2, cy - (ob[1] + ob[3]) / 2))
        stolen = bool(others) and min(others) + 8.0 < own
        if not on_body and not dropped and not stolen:
            continue
        obstacles = []
        for it in sc.items:
            if it is label:
                continue
            name = getattr(it, "name", "") or ""
            if "平面_" in name or "背面_" in name:
                continue
            box = _item_box(it)
            if box and (isinstance(it, (Pic, Box)) or getattr(it, "kind", "") in ("label", "dim")):
                obstacles.append(box)
        for x, y in spots:
            cand = (x, y, x + label.w, y + label.h)
            if cand[0] < 4.0 or cand[2] > sc.slide_w - 4.0:
                continue
            if any(_boxes_hit(cand, other, 1.0) > 0 for other in obstacles):
                continue
            label.x, label.y = x, y
            break

def _top(scene: Scene, layout: StageLayout, tops, s, ox, oy, placer: TagPlacer, P: str) -> None:
    it = scene.items
    hmax = 0.0
    for t in tops:
        w, h = max(0.5, s * t.w), max(0.5, s * t.h)
        cx, cy = ox + s * t.x, oy + s * t.y
        hmax = max(hmax, t.extent()[2])
        if t.kind == "picture":
            it.append(cropped_pic(P + "平面_" + t.name, t.part, cx, cy, s * t.w, s * t.h, t.rot, t.flip))
        else:
            it.append(Box(P + "平面_" + t.name, cx - w / 2, cy - h / 2, w, h, t.color, ellipse=t.kind == "ellipse",
                          transparency=0.35 if t.name == "ワーク" else 0.0))
    for c in layout.cameras:
        if not c.ok:
            continue
        # 横向きは先端と焦点の左右が離れる。縦向きは同じ点になるので線を引かない
        x1, x2 = ox + s * c.tip[0], ox + s * c.focus[0]
        if c.azimuth is None and abs(x2 - x1) > 1.0:
            it.append(Line(f"{P}平面_{c.id}_光軸", x1, oy, x2, oy, _axis(), dash=True))
        if c.azimuth is not None:
            cam, lens, tip, focus = surround_pose(c)
            rear = tip
            if cam is not None:
                rear = (cam.cx, cam.cy)
            elif lens is not None:
                rear = (lens.cx, lens.cy)
            it.append(Line(
                f"{P}平面_{c.id}_光軸",
                ox + s * rear[0], oy + s * rear[1], ox + s * focus[0], oy + s * focus[1],
                _axis(), dash=True,
            ))
            az = math.radians(float(c.azimuth))
            dx, dy = math.sin(az), math.cos(az)
            nx, ny = -dy, dx
            off = 8.0
            ax1, ay1 = ox + s * (tip[0] + nx * off), oy + s * (tip[1] + ny * off)
            ax2, ay2 = ox + s * (focus[0] + nx * off), oy + s * (focus[1] + ny * off)
            it.append(Line(f"{P}平面_{c.id}_WD寸法", ax1, ay1, ax2, ay2, _dim(), arrows=True))
            it.append(Line(
                f"{P}平面_{c.id}_WD補助1",
                ox + s * tip[0], oy + s * tip[1], ax1, ay1, _dim(), 0.5,
            ))
            it.append(Line(
                f"{P}平面_{c.id}_WD補助2",
                ox + s * focus[0], oy + s * focus[1], ax2, ay2, _dim(), 0.5,
            ))
            label = f"WD:{c.wd_used:.1f}"
            tw = text_width(label, 9)
            it.append(Text(
                f"{P}平面_{c.id}_WD寸法値", label,
                (ax1 + ax2) / 2 - tw / 2 + s * nx * 4, (ay1 + ay2) / 2 - 12 + s * ny * 4,
                tw + 4, 12, 9, _dim(),
            ))
    for c in layout.cameras:
        if c.ok:
            if c.azimuth is not None:
                text = f"{c.id} {fmt_signed(c.azimuth)}°"
                cam, lens, tip, focus = surround_pose(c)
                anchor = (cam.cx, cam.cy) if cam is not None else tip
                az = math.radians(float(c.azimuth))
                lx = ox + s * (anchor[0] + math.sin(az) * 10.0)
                ly = oy + s * (anchor[1] + math.cos(az) * 10.0)
            else:
                text = f"{c.id} {fmt_signed(c.tilt)}°"
                lx, ly = ox + s * c.rear[0], oy + s * hmax + 2
            tag = placer.place(lx, ly, 2, text, _axis(), 10, f"{P}平面_{c.id}_ラベル", dy=1)
            it.append(_tag_text(tag))


REAR_LABEL_SIZE = 10.0


def _rear_label(t) -> str:
    if abs(t.rot - 90) < 0.01:
        return f"{t.owner} (90°)"
    if abs(t.rot - 180) < 0.01 or abs(t.rot + 180) < 0.01:
        return f"{t.owner} (180°)"
    return t.owner


def _place_rear(sc: Scene, ctx: _Ctx, s: float, x0: float, x1: float, y: float, *, stack: bool = False) -> float:
    """背面図を x0〜x1 の中央、y から下に置く。
    横一列が枠に入らないときは縦に積む。戻り値 = 置いたもの(ラベルを含む)の下端。"""
    rears = ctx.rears
    rh = ctx.rbox[2]
    if not rears:
        return y
    gap = max(s * REAR_GAP, 8.0)
    slots = []
    for t in rears:
        x_lo, x_hi, _ = t.extent()
        slots.append(max(s * (x_hi - x_lo), text_width(_rear_label(t), REAR_LABEL_SIZE) + 4))
    P = ctx.P
    if stack:
        bottom = y
        sc.rear_origin = (x0, y + s * rh / 2)
        for t, w in zip(rears, slots):
            x_lo, x_hi, _ = t.extent()
            cx = (x0 + x1) / 2
            cy = y + s * rh / 2
            px = cx - s * ((x_lo + x_hi) / 2 - t.x)
            sc.items.append(cropped_pic(P + "背面_" + t.name, t.part, px, cy + s * t.y, s * t.w, s * t.h, t.rot, t.flip))
            text = _rear_label(t)
            tw = text_width(text, REAR_LABEL_SIZE) + 4
            label_y = y + s * rh + 2
            sc.items.append(Text(f"{P}背面_{t.owner}_ラベル", text, cx - tw / 2, label_y, tw, TOP_LABEL_H - 2,
                                 REAR_LABEL_SIZE, _axis(), 2))
            bottom = label_y + TOP_LABEL_H - 2
            y = bottom + 4.0
        return bottom
    total = sum(slots) + gap * (len(slots) - 1)
    left = max(x0, (x0 + x1) / 2 - total / 2)
    cy = y + s * rh / 2
    sc.rear_origin = (left, cy)
    label_y = y + s * rh + 2
    for t, w in zip(rears, slots):
        x_lo, x_hi, _ = t.extent()
        cx = left + w / 2
        # extent は図の見える範囲。その中心を枠の中心に合わせる
        px = cx - s * ((x_lo + x_hi) / 2 - t.x)
        sc.items.append(cropped_pic(P + "背面_" + t.name, t.part, px, cy + s * t.y, s * t.w, s * t.h, t.rot, t.flip))
        text = _rear_label(t)
        tw = text_width(text, REAR_LABEL_SIZE) + 4
        sc.items.append(Text(f"{P}背面_{t.owner}_ラベル", text, cx - tw / 2, label_y, tw, TOP_LABEL_H - 2,
                             REAR_LABEL_SIZE, _axis(), 2))
        left += w + gap
    return label_y + TOP_LABEL_H - 2


def _tag_text(tag) -> Text:
    return Text(tag.name, tag.text, tag.x, tag.y, tag.w, tag.h, tag.size, tag.color, tag.align)
