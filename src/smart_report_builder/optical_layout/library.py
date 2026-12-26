"""部品図(SVG)の読み込みと型式の解決。

図の置き場所(svg_cache)の形:  <root>/<分類>/<型式>_<図番>.svg
  分類 = cam_svg(カメラ) / cable_svg(ケーブル) / led_svg(照明) / lens_svg(レンズ)
  旧名(*_svg13 / svg13_raymac / svg13 / svg13_extra)も読む(互換)。
  図番 1 = 側面(正面図に使う)、2 = 発光面・背面など(平面図に使う)。
  照明の新しい並び: 1 = 側面、2 = 正面、3 = 上面。平面図の照明は light_top_part() で選ぶ。
図の中の目印(グループ id):
  JOIN_MARK(マゼンタ, 結合) / TIP_MARK(シアン, レンズ先端) / LIGHT_MARK(緑, 発光面) / CABLE_MARK(オレンジ, ケーブル)
  目印 = 長方形(位置) + 三角(向き)。位置 = 長方形の中心、向き = 長方形の中心 → 三角の中心。
尺度: 図は 4/3 px/mm なので、px × 0.75 = pt = mm。

計算は VBA 版(LayoutCore.ParsePart)と同じ規則で行う(結果を突き合わせるため、文字列の走査の仕方まで合わせている)。
"""

from __future__ import annotations

import math
import re
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path

PX2PT = 0.75
MARK_IDS = {"JOIN_MARK": 1, "TIP_MARK": 2, "LIGHT_MARK": 3, "CABLE_MARK": 4}
JOIN, TIP, LIGHT, CABLE = 1, 2, 3, 4
SUBFOLDERS = (
    "cam_svg",
    "cable_svg",
    "led_svg",
    "lens_svg",
    "cam_svg13",  # 旧
    "cable_svg13",
    "led_svg13",
    "lens_svg13",
    "svg13_raymac",
    "svg13",
    "svg13_extra",
    "",
)

_NUM_RE = re.compile(r"-?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?")
_TF_RE = re.compile(r"(\w+)\s*\(([^)]*)\)")
_TAG_RE = re.compile(r"<[^>]*>")
_WD_RE = re.compile(r"^\s*WD\s*[:：]?\s*([0-9]+\.?[0-9]*)\s*$")


@dataclass(frozen=True)
class Mark:
    px: float  # pt(図の左上が原点)
    py: float
    dx: float  # 三角の向き(単位ベクトル)
    dy: float


@dataclass(frozen=True)
class CameraCableSplit:
    """元のカメラ図に分けて書かれた、カメラ本体とケーブルの寸法。"""
    boundary: float                                  # JOIN から見たカメラ本体とケーブルの境界(u)
    camera: tuple[tuple[float, float, float], ...]   # (後ろの u, 前の u, 寸法値)
    cable: float


@dataclass
class Part:
    key: str
    path: Path
    w: float                      # 図の幅(pt = mm)
    h: float
    marks: dict[int, Mark]
    std_wd: float = 0.0           # 図の中の「WD 152.6」
    r_pos: float = 0.0            # 基準の目印を通る光軸から、三角の左手側の外形まで
    r_neg: float = 0.0            # 同じく右手側
    u_min: float = 0.0            # 光軸方向の外形(基準の目印から、三角の向きを +)
    u_max: float = 0.0
    ax_mark: int = 0              # 基準の目印(TIP → JOIN → LIGHT)
    dim_texts: list[float] = field(default_factory=list)
    clean_svg: str = ""           # 目印・寸法・破線を消した SVG(スライドに貼る図)
    content: tuple[float, float, float, float] | None = None  # 消した後に残る図の範囲 (x0, y0, x1, y1) pt
    cable_split: CameraCableSplit | None = None

    def content_box(self) -> tuple[float, float, float, float]:
        return self.content or (0.0, 0.0, self.w, self.h)

    def has(self, mark: int) -> bool:
        return mark in self.marks


# ---------------------------------------------------------------- SVG の読み取り

def _val(text: str) -> float:
    """VBA の Val と同じく、先頭の数値だけを読む(なければ 0)。"""
    m = re.match(r"\s*[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?", text or "")
    return float(m.group(0)) if m else 0.0


def _attr(tag: str, name: str) -> str:
    key = f' {name}="'
    i = tag.find(key)
    if i < 0:
        return ""
    i += len(key)
    j = tag.find('"', i)
    return tag[i:j] if j > i else ""


def _tag_name(tag: str) -> str:
    pre = ""
    t = tag
    if t.startswith("/"):
        pre, t = "/", t[1:]
    k = 0
    while k < len(t) and t[k] not in " \t\r\n/":
        k += 1
    return pre + t[:k]


def _mul(a, b):
    return (a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1],
            a[0] * b[2] + a[2] * b[3], a[1] * b[2] + a[3] * b[3],
            a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5])


_IDENT = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)


def _apply(m, x, y):
    return m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]


def _nums(text: str) -> list[float]:
    return [float(m.group(0)) for m in _NUM_RE.finditer(text or "")]


def parse_transform(text: str):
    m = _IDENT
    for name, args in _TF_RE.findall(text or ""):
        a = _nums(args)
        if name == "scale" and a:
            m = _mul(m, (a[0], 0, 0, a[1] if len(a) > 1 else a[0], 0, 0))
        elif name == "translate" and a:
            m = _mul(m, (1, 0, 0, 1, a[0], a[1] if len(a) > 1 else 0))
        elif name == "matrix" and len(a) >= 6:
            m = _mul(m, tuple(a[:6]))
        elif name == "rotate" and a:
            r = math.radians(a[0])
            m = _mul(m, (math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0))
    return m


def _points(d: str, m) -> list[tuple[float, float]]:
    a = _nums(d)
    return [_apply(m, a[2 * i], a[2 * i + 1]) for i in range(len(a) // 2)]


def _bbox_diag(pts) -> float:
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return math.hypot(max(xs) - min(xs), max(ys) - min(ys))


def _centroid(pts) -> tuple[float, float]:
    n = len(pts)
    if n > 3 and abs(pts[-1][0] - pts[0][0]) < 0.001 and abs(pts[-1][1] - pts[0][1]) < 0.001:
        n -= 1
    return sum(p[0] for p in pts[:n]) / n, sum(p[1] for p in pts[:n]) / n


def seg_dist(px, py, x1, y1, x2, y2) -> float:
    vx, vy = x2 - x1, y2 - y1
    l2 = vx * vx + vy * vy
    if l2 == 0:
        return math.hypot(px - x1, py - y1)
    t = max(0.0, min(1.0, ((px - x1) * vx + (py - y1) * vy) / l2))
    return math.hypot(px - x1 - t * vx, py - y1 - t * vy)


def _dim_num(text: str) -> float:
    t = text.replace("φ", "").replace("Φ", "").replace("ø", "").strip()
    if t and t[0].isdigit() and all(ch.isdigit() or ch == "." for ch in t):
        return _val(t)
    return 0.0


def parse_part(path: str | Path, key: str = "") -> Part:
    """SVG を読み、大きさ・目印・外形・寸法文字と、目印を消した SVG を返す。"""
    p = Path(path)
    s = p.read_text(encoding="utf-8-sig")
    w = h = 0.0
    marks: dict[int, Mark] = {}
    std_wd = 0.0
    dims: list[float] = []
    remove: list[tuple[int, int]] = []
    dim_vertices: list[tuple[float, float]] = []
    dim_arrows: list[tuple[tuple[float, float], tuple[float, float]]] = []
    dim_labels: list[tuple[str, tuple[float, float]]] = []
    ext_lines: list[tuple[int, int, float, float, float, float]] = []
    body: list[tuple[float, float]] = []
    pictures: list[tuple[float, float]] = []
    images: dict[str, tuple[float, float, float, float]] = {}
    open_paths: list[tuple[int, int, list]] = []
    stack = [_IDENT]
    in_mark = 0
    mark_id = 0
    mark_start = 0
    mark_shapes: list[tuple[float, tuple[float, float]]] = []
    defs_depth = 0
    pos = 0
    while True:
        i = s.find("<", pos)
        if i < 0:
            break
        j = s.find(">", i)
        if j < 0:
            break
        tag = s[i + 1:j]
        pos = j + 1
        name = _tag_name(tag)
        depth = len(stack) - 1
        if name == "svg":
            w = _val(_attr(tag, "width")) * PX2PT
            h = _val(_attr(tag, "height")) * PX2PT
        elif name == "g":
            if not tag.endswith("/") and depth < 63:
                stack.append(_mul(stack[-1], parse_transform(_attr(tag, "transform"))))
                gid = _attr(tag, "id")
                if in_mark == 0 and gid.endswith("_MARK") and gid in MARK_IDS:
                    in_mark = len(stack) - 1
                    mark_id = MARK_IDS[gid]
                    mark_start = i
                    mark_shapes = []
        elif name == "/g":
            if in_mark > 0 and depth == in_mark:
                mk = _finish_mark(mark_shapes)
                if mk is not None:
                    marks[mark_id] = mk
                remove.append((mark_start, j))
                in_mark = 0
            if len(stack) > 1:
                stack.pop()
        elif name in ("defs", "clipPath", "linearGradient", "radialGradient", "pattern", "mask", "symbol"):
            if not tag.endswith("/"):
                defs_depth += 1
        elif name in ("/defs", "/clipPath", "/linearGradient", "/radialGradient", "/pattern", "/mask", "/symbol"):
            if defs_depth > 0:
                defs_depth -= 1
        elif name == "text":
            k = s.find("</text>", j)
            if k >= 0:
                txt = _TAG_RE.sub("", s[j + 1:k])
                if std_wd <= 0:
                    m = _WD_RE.match(txt)
                    if m:
                        std_wd = float(m.group(1))
                v = _dim_num(txt)
                if v > 0:
                    dims.append(v)
                if v > 0 or _CABLE_DIM_RE.match(txt):
                    tm = _mul(stack[-1], parse_transform(_attr(tag, "transform")))
                    tx, ty = _apply(tm, _val(_attr(tag, "x")), _val(_attr(tag, "y")))
                    dim_labels.append((txt.strip(), (tx * PX2PT, ty * PX2PT)))
                remove.append((i, k + 6))
                pos = k + 7
        elif name == "path":
            m2 = _mul(stack[-1], parse_transform(_attr(tag, "transform")))
            d = _attr(tag, "d")
            pts = _points(d, m2)
            if pts:
                if in_mark > 0:
                    if len(mark_shapes) < 16:
                        mark_shapes.append((_bbox_diag(pts), _centroid(pts)))
                elif defs_depth == 0:
                    zc = d.count("Z") + d.count("z")
                    if "stroke-dasharray" in tag:
                        remove.append((i, j))
                    elif zc == 3 and len(pts) == 10:
                        remove.append((i, j))          # 寸法の矢印(三角 3 つ)
                        dim_vertices.extend(pts)
                        dim_arrows.append(tuple((x * PX2PT, y * PX2PT) for x, y in (pts[5], pts[8])))
                    elif _attr(tag, "fill") == "none":
                        open_paths.append((i, j, pts))
                        if len(pts) == 2 and (abs(pts[0][0] - pts[1][0]) < 0.01 or abs(pts[0][1] - pts[1][1]) < 0.01):
                            ext_lines.append((i, j, pts[0][0], pts[0][1], pts[1][0], pts[1][1]))
                    else:
                        body.extend(pts)
        elif name == "rect":
            if in_mark == 0 and defs_depth == 0:
                m2 = _mul(stack[-1], parse_transform(_attr(tag, "transform")))
                rx, ry = _val(_attr(tag, "x")), _val(_attr(tag, "y"))
                rw, rh = _val(_attr(tag, "width")), _val(_attr(tag, "height"))
                for q in range(4):
                    body.append(_apply(m2, rx + (rw if q % 2 == 1 else 0), ry + (rh if q >= 2 else 0)))
        elif name in ("image", "use"):
            # 写真の図(背面図など)は defs の image を use で置く。外形には入れず、見える範囲にだけ入れる
            rect = (_val(_attr(tag, "x")), _val(_attr(tag, "y")), _val(_attr(tag, "width")), _val(_attr(tag, "height")))
            if name == "image" and defs_depth > 0:
                iid = _attr(tag, "id")
                if iid:
                    images[iid] = rect
            elif in_mark == 0 and defs_depth == 0:
                if name == "use":
                    ref = images.get((_attr(tag, "xlink:href") or _attr(tag, "href")).lstrip("#"))
                    rect = (rect[0] + ref[0], rect[1] + ref[1], ref[2], ref[3]) if ref else None
                if rect and rect[2] > 0 and rect[3] > 0:
                    m2 = _mul(stack[-1], parse_transform(_attr(tag, "transform")))
                    rx, ry, rw, rh = rect
                    for q in range(4):
                        pictures.append(_apply(m2, rx + (rw if q % 2 == 1 else 0), ry + (rh if q >= 2 else 0)))
    # 寸法の引き出し線(矢印の頂点を通る縦横の線)も消す
    for (a, b, x1, y1, x2, y2) in ext_lines:
        if any(seg_dist(vx, vy, x1, y1, x2, y2) < 0.5 for vx, vy in dim_vertices):
            remove.append((a, b))
    part = Part(key=key or p.stem, path=p, w=w, h=h, marks=marks, std_wd=std_wd, dim_texts=dims)
    removed = set(remove)
    shown = list(body) + pictures + [q for (a, b, pts) in open_paths if (a, b) not in removed for q in pts]
    if shown:
        xs, ys = [q[0] * PX2PT for q in shown], [q[1] * PX2PT for q in shown]
        pad = 1.0
        part.content = (max(0.0, min(xs) - pad), max(0.0, min(ys) - pad), min(w, max(xs) + pad), min(h, max(ys) + pad))
    ax = TIP if TIP in marks else JOIN if JOIN in marks else LIGHT if LIGHT in marks else 0
    if ax:
        mk = marks[ax]
        ox, oy, adx, ady = mk.px / PX2PT, mk.py / PX2PT, mk.dx, mk.dy
        r_pos = r_neg = 0.0
        u_min, u_max = 1e30, -1e30
        for bx, by in body:
            dd = adx * (by - oy) - ady * (bx - ox)
            r_pos = max(r_pos, dd)
            r_neg = max(r_neg, -dd)
            uu = adx * (bx - ox) + ady * (by - oy)
            u_min = min(u_min, uu)
            u_max = max(u_max, uu)
        if not body:
            u_min = u_max = 0.0
        part.r_pos, part.r_neg = r_pos * PX2PT, r_neg * PX2PT
        part.u_min, part.u_max = u_min * PX2PT, u_max * PX2PT
        part.ax_mark = ax
        if ax == JOIN:
            part.cable_split = _camera_cable_split(part, dim_arrows, dim_labels, ext_lines)
    part.clean_svg = _remove_ranges(s, remove)
    return part


_CABLE_DIM_RE = re.compile(r"^\s*[(（]\s*([0-9]+(?:\.[0-9]+)?)\s*[)）]\s*$")


def _camera_cable_split(part, arrows, labels, ext_lines) -> CameraCableSplit | None:
    """括弧付きのケーブル寸法と、その前にあるカメラ本体の寸法を元図から読む。"""
    cables = [(t, p) for t, p in labels if _CABLE_DIM_RE.match(t)]
    if len(cables) != 1 or len(arrows) < 2:
        return None
    mk = part.marks[JOIN]

    def local(p):
        x, y = p[0] - mk.px, p[1] - mk.py
        return x * mk.dx + y * mk.dy, -x * mk.dy + y * mk.dx

    def nearest(p):
        return min(range(len(arrows)), key=lambda i: seg_dist(p[0], p[1], *arrows[i][0], *arrows[i][1]))

    cable_text, cable_pos = cables[0]
    ci = nearest(cable_pos)
    cable_pts = [local(p) for p in arrows[ci]]
    front_i = 0 if cable_pts[0][0] > cable_pts[1][0] else 1
    cable_front = cable_pts[front_i][0]
    cable_mid = sum(p[0] for p in cable_pts) / 2

    cameras = []
    used = {ci}
    for text, pos in labels:
        value = _dim_num(text)
        if value <= 0:
            continue
        i = nearest(pos)
        if i in used:
            continue
        a, b = (local(p)[0] for p in arrows[i])
        back, front = min(a, b), max(a, b)
        if (a + b) / 2 > cable_mid:
            cameras.append((back, front, value))
            used.add(i)
    if not cameras:
        return None
    cameras.sort(key=lambda c: c[0])

    # 斜めのカメラ図には、本体の長さと投影した長さが重なって書かれている。本体全体の長さを使う
    overlapping = any(
        min(a[1], b[1]) - max(a[0], b[0]) > 0.5 * min(a[1] - a[0], b[1] - b[0])
        for n, a in enumerate(cameras) for b in cameras[n + 1:]
    )
    if overlapping:
        cameras = [max(cameras, key=lambda c: c[2])]

    cam_back = cameras[0][0]
    boundary = cam_back
    # ケーブル寸法の前端に最も近い補助線が、カメラ本体との境界
    tip = arrows[ci][front_i]
    best = None
    for _, _, x1, y1, x2, y2 in ext_lines:
        a, b = (x1 * PX2PT, y1 * PX2PT), (x2 * PX2PT, y2 * PX2PT)
        dist = seg_dist(tip[0], tip[1], *a, *b)
        if dist <= 5.0 and (best is None or dist < best[0]):
            best = (dist, local(a), local(b))
    if best is not None:
        _, a, b = best
        if abs(a[0] - b[0]) < 0.5:
            boundary = (a[0] + b[0]) / 2
        elif abs(b[1] - a[1]) > 1e-6:
            # 斜めの図では、補助線と光軸の交点を境界にする
            t = -a[1] / (b[1] - a[1])
            boundary = a[0] + t * (b[0] - a[0])

    if not (part.u_min + 0.5 < boundary < -0.5):
        return None
    segments = []
    for n, (back, front, value) in enumerate(cameras):
        start = boundary if n == 0 else (cameras[n - 1][1] + back) / 2
        end = 0.0 if n == len(cameras) - 1 else (front + cameras[n + 1][0]) / 2
        if end <= start:
            return None
        segments.append((start, end, value))
    cable_value = float(_CABLE_DIM_RE.match(cable_text).group(1))
    return CameraCableSplit(boundary, tuple(segments), cable_value)


def _finish_mark(shapes) -> Mark | None:
    if len(shapes) < 2:
        return None
    # VBA と同じく、同じ大きさなら先に出てきた方
    ib = _first_extreme(shapes, max)
    iw = _first_extreme(shapes, min)
    if ib == iw:
        return None
    (bx, by), (wx, wy) = shapes[ib][1], shapes[iw][1]
    length = math.hypot(wx - bx, wy - by)
    if length == 0:
        return None
    return Mark(bx * PX2PT, by * PX2PT, (wx - bx) / length, (wy - by) / length)


def _first_extreme(shapes, fn) -> int:
    best = 0
    for k in range(1, len(shapes)):
        if fn is max and shapes[k][0] > shapes[best][0]:
            best = k
        if fn is min and shapes[k][0] < shapes[best][0]:
            best = k
    return best


def _remove_ranges(s: str, ranges: list[tuple[int, int]]) -> str:
    out = []
    pos = 0
    for a, b in sorted(ranges):
        if a >= pos:
            out.append(s[pos:a])
            pos = b + 1
        elif b + 1 > pos:
            pos = b + 1
    out.append(s[pos:])
    return "".join(out)


def cropped_svg(part: Part, box: tuple[float, float, float, float] | None = None) -> str:
    """図の範囲 box(pt)だけを見せる SVG(viewBox で切り抜く。中身は変えない)。"""
    x0, y0, x1, y1 = box or part.content_box()
    svg = part.clean_svg
    m = re.search(r"<svg\b[^>]*>", svg)
    if not m:
        return svg
    tag = m.group(0)
    tag = re.sub(r'\s(width|height|viewBox)="[^"]*"', "", tag)
    vb = f"{x0 / PX2PT:.4f} {y0 / PX2PT:.4f} {(x1 - x0) / PX2PT:.4f} {(y1 - y0) / PX2PT:.4f}"
    tag = tag[:-1].rstrip("/") + f' width="{(x1 - x0) / PX2PT:.4f}" height="{(y1 - y0) / PX2PT:.4f}" viewBox="{vb}"' + (
        "/>" if tag.endswith("/>") else ">")
    return svg[:m.start()] + tag + svg[m.end():]


# ---------------------------------------------------------------- 型式の解決

def _narrow_upper(text: str) -> str:
    t = unicodedata.normalize("NFKC", text or "")
    return t.replace(" ", "").replace("\u3000", "").upper()


def _lev(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j - 1] + (ca != cb), prev[j] + 1, cur[j - 1] + 1))
        prev = cur
    return prev[-1]


@dataclass
class Resolved:
    model: str           # 図形の名前(見つからなければ "")
    note: str = ""       # 画面に出す説明(空 = そのまま見つかった)
    warning: bool = False


class PartLibrary:
    """svg_cache を読む。図は一度だけ読んでとっておく。

    リスト同期は別プロセスで svg_cache を差し替えるため、sync_result.json の
    更新時刻が変わったらキャッシュを捨てる。見つからなかった型式はキャッシュせず、
    同期後の再試行で拾えるようにする。
    """

    def __init__(self, root: str | Path):
        self.root = Path(root)
        if not self.root.is_dir():
            raise FileNotFoundError(f"部品図のフォルダが見つかりません: {self.root}")
        self._parts: dict[tuple[str, int], Part] = {}
        self._index: dict[str, list[str]] | None = None
        self._stamp: float | None = None

    def _cache_stamp(self) -> float:
        stamp = self.root / "sync_result.json"
        try:
            if stamp.is_file():
                return stamp.stat().st_mtime
        except OSError:
            pass
        return 0.0

    def _refresh_if_stale(self) -> None:
        stamp = self._cache_stamp()
        if self._stamp is None:
            self._stamp = stamp
            return
        if stamp != self._stamp:
            self._parts.clear()
            self._index = None
            self._stamp = stamp

    def invalidate(self) -> None:
        """手動で部品図キャッシュを捨てる(テスト・明示リロード用)。"""
        self._parts.clear()
        self._index = None
        self._stamp = None

    def find_svg(self, model: str, fig: int) -> Path | None:
        for sub in SUBFOLDERS:
            p = (self.root / sub if sub else self.root) / f"{model}_{fig}.svg"
            if p.is_file():
                return p
        return None

    def part(self, model: str, fig: int = 1) -> Part | None:
        self._refresh_if_stale()
        key = (model, int(fig))
        hit = self._parts.get(key)
        if hit is not None:
            return hit
        path = self.find_svg(model, int(fig)) if model else None
        if path is None:
            return None
        parsed = parse_part(path, f"{model}|{fig}")
        self._parts[key] = parsed
        return parsed

    def rear_part(self, model: str) -> Part | None:
        """カメラの背面図 = JOIN の目印がない、番号の最も大きい図(8→2)。"""
        for f in range(8, 1, -1):
            p = self.part(model, f)
            if p is not None and not p.has(JOIN):
                return p
        return None

    def light_top_part(self, model: str) -> tuple[Part | None, int]:
        """平面図に使う照明の図。(図, 図番)。省略時は (None, 0)。

        4〜8 図のセット品は従来どおり図 2(LIGHT 付きなら省略)。
        1〜3 図は、図 3 が上面図(LIGHT 付き)なら図 3、
        古い並びで図 2 に LIGHT が無ければ図 2。上面図が無ければ省略。
        """
        self._refresh_if_stale()
        extra = any(self.find_svg(model, fig) is not None for fig in range(4, 9))
        p2 = self.part(model, 2)
        if extra:
            if p2 is not None and not p2.has(LIGHT):
                return p2, 2
            return None, 0
        p3 = self.part(model, 3)
        fig2_open_for_top = p2 is None or p2.has(LIGHT)
        if p3 is not None and p3.has(LIGHT) and fig2_open_for_top:
            return p3, 3
        if p2 is not None and not p2.has(LIGHT):
            return p2, 2
        return None, 0

    def side_fig(self, model: str, fig: int = 1, orientation: int = 0) -> int:
        """正面図に使うカメラの図番。90° 回転のとき、図 2 も JOIN 付きの側面図ならそれを使う。"""
        if orientation == 90 and fig == 1:
            p = self.part(model, 2)
            if p is not None and p.has(JOIN):
                return 2
        return fig

    def top_fig(self, model: str, fig: int = 1, orientation: int = 0) -> int:
        """傾いたカメラの平面図に使う図番。側面図とは反対の面を見せる。
        図 1 と図 2 がどちらも JOIN 付きなら、側面図が図 1 のときは図 2、図 2 のときは図 1。
        反対の図が無ければ側面図と同じ図番。"""
        side = self.side_fig(model, fig, orientation)
        other = 1 if side == 2 else 2
        p = self.part(model, other)
        if other != side and p is not None and p.has(JOIN):
            return other
        return side

    # ---- 分類ごとの型式一覧(画面の候補リストにも使える)
    def models(self) -> dict[str, list[str]]:
        self._refresh_if_stale()
        if self._index is None:
            cams = set(self._names("cam_svg")) | set(self._names("cam_svg13"))
            cables = set(self._names("cable_svg")) | set(self._names("cable_svg13"))
            lights = (
                set(self._names("led_svg"))
                | set(self._names("led_svg13"))
                | set(self._names("svg13_raymac"))
            )
            lenses: set[str] = set()
            for sub in ("lens_svg", "lens_svg13", "svg13", "svg13_extra"):
                folder = self.root / sub
                if not folder.is_dir():
                    continue
                for f in folder.glob("*_1.svg"):
                    name = f.name[:-6]
                    text = f.read_text(encoding="utf-8-sig", errors="replace")
                    if "LIGHT_MARK" in text:
                        lights.add(name)
                    elif "JOIN_MARK" in text and name not in cams:
                        lenses.add(name)
            cams = sorted(cams)
            cables = sorted(cables)
            self._index = {
                "camera": cams,
                "lens": sorted(lenses),
                "cable": cables,
                "light": sorted(lights),
            }
        return self._index

    def _names(self, sub: str) -> list[str]:
        folder = self.root / sub
        return sorted(f.name[:-6] for f in folder.glob("*_1.svg")) if folder.is_dir() else []

    def resolve(self, model: str, category: str) -> Resolved:
        """表の型式を図形の名前に合わせる。
        完全一致 → 空白・全角・大小文字の違いを無視 → 後継品(IPQC-xxDWHV → IPQC-xxWHV、情報のみ)
        → 1 文字違いがちょうど 1 つ(代用、要確認)。"""
        if not model:
            return Resolved("", "型式がありません", True)
        names = self.models().get(category, [])
        if model in names:
            return Resolved(model)
        n = _narrow_upper(model)
        for cand in names:
            if _narrow_upper(cand) == n:
                return Resolved(cand, f"表記ゆれ: {model} → {cand}")
        for src, dst in ALIASES:
            if re.fullmatch(src, n):
                want = re.sub(src, dst, n)
                for cand in names:
                    if _narrow_upper(cand) == want:
                        return Resolved(cand, f"(情報) {model} は {cand} の後継品・同じ図面")
        near = [cand for cand in names if _lev(n, _narrow_upper(cand)) == 1]
        if len(near) == 1:
            return Resolved(near[0], f"図形なし: {model} → 1文字違いの {near[0]} で代用(要確認)", True)
        extra = f" (近い候補が {len(near)} 件あり特定できず)" if len(near) > 1 else ""
        return Resolved("", f"図形なし: {model}{extra}", True)

    def cable_figs(self, cable_model: str, orientation: int = 0) -> list[tuple[str, int]]:
        """取り付け向きに使うケーブルの図の候補(先頭から使える図を選ぶ)。
        90° はコネクタを横から見た細長い図(図 2)。E SE / E SN には無いので VT Digital通常 の図 2 を使う。"""
        if orientation != 90:
            return [(cable_model, 1)]
        return [ROTATED_CABLE.get(cable_model, (cable_model, 2)), (cable_model, 1)]

    def cable_for(self, camera_model: str) -> str:
        """カメラケーブルの図はコネクタの種類ごと。カメラ型式の末尾で選ぶ(-SE → VT Digital E SE)。"""
        tail = camera_model.upper()[-3:]
        want = "VT Digital E SE" if tail == "-SE" else "VT Digital E SN" if tail == "-SN" else "VT Digital通常"
        return want if want in self.models()["cable"] else ""


# 取り付け向き 90° のケーブルの図(ケーブル図形名 → (図形名, 図番))。ここに無いものは同じ図形の図 2。
ROTATED_CABLE: dict[str, tuple[str, int]] = {
    "VT Digital E SE": ("VT Digital通常", 2),
    "VT Digital E SN": ("VT Digital通常", 2),
}

# 後継品など「同じ図面」の読み替え(正規表現, 置き換え)。必要に応じて足す。
ALIASES: list[tuple[str, str]] = [
    (r"(IPQC-.*)DWHV(.*)", r"\1WHV\2"),
]
