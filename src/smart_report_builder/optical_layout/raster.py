"""SVG を Pillow だけで描く小さな描画器(追加の依存なし)。

用途: (1) PowerPoint 2016 より前の環境向けの PNG の代わりの画像、(2) アプリのプレビュー PNG。
対応: g / rect / path(M L H V C S Q T A Z、相対座標も)/ circle / ellipse / line / polyline / polygon、
transform、fill・stroke・stroke-width・opacity・fill-opacity・style 属性、グラデーションは平均の色、
data: URI の image(と、それを指す use)。
対応しないもの(text / clipPath / パターン)は描かない。図面の確認用として十分な精度。
"""

from __future__ import annotations

import base64
import io
import math
import re
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops, ImageDraw

from .library import PX2PT, parse_transform

_NUM = re.compile(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")
_CMD = re.compile(r"([MmLlHhVvCcSsQqTtAaZz])|([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)")

_NAMED = {"black": (0, 0, 0), "white": (255, 255, 255), "red": (255, 0, 0), "green": (0, 128, 0),
          "blue": (0, 0, 255), "gray": (128, 128, 128), "grey": (128, 128, 128), "yellow": (255, 255, 0)}


def _mul(a, b):
    return (a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1],
            a[0] * b[2] + a[2] * b[3], a[1] * b[2] + a[3] * b[3],
            a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5])


def _ap(m, x, y):
    return m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]


def _local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def _color(v: str | None, grads: dict):
    if v is None:
        return None
    v = v.strip()
    if not v or v == "none" or v == "transparent":
        return None
    if v.startswith("url("):
        gid = v[v.find("#") + 1:v.rfind(")")]
        return grads.get(gid, (160, 160, 160))
    if v.startswith("#"):
        h = v[1:]
        if len(h) == 3:
            h = "".join(ch * 2 for ch in h)
        try:
            return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
        except ValueError:
            return (0, 0, 0)
    if v.startswith("rgb"):
        n = [float(x) for x in _NUM.findall(v)[:3]]
        return tuple(int(x) for x in n) if len(n) == 3 else (0, 0, 0)
    return _NAMED.get(v.lower(), (0, 0, 0))


def _style(el) -> dict:
    d = {k: v for k, v in el.attrib.items()}
    st = d.pop("style", "")
    for item in st.split(";"):
        if ":" in item:
            k, v = item.split(":", 1)
            d[k.strip()] = v.strip()
    return d


def _flatten(d: str) -> list[tuple[list[tuple[float, float]], bool]]:
    """パスを折れ線の並びにする。戻り値 = [(点の並び, 閉じているか)]"""
    toks = [(m.group(1), m.group(2)) for m in _CMD.finditer(d or "")]
    subs: list[tuple[list, bool]] = []
    cur: list = []
    x = y = sx = sy = 0.0
    lc = None   # 直前の制御点(S/T 用)
    cmd = None
    i = 0

    def num():
        nonlocal i
        v = float(toks[i][1])
        i += 1
        return v

    def has_num():
        return i < len(toks) and toks[i][1] is not None

    def flush(closed=False):
        nonlocal cur
        if len(cur) >= 2:
            subs.append((cur, closed))
        cur = []

    while i < len(toks):
        if toks[i][0]:
            cmd = toks[i][0]
            i += 1
            if cmd in "Zz":
                if cur:
                    cur.append((sx, sy))
                flush(True)
                x, y = sx, sy
                cur = []
                lc = None
                continue
        elif cmd is None:
            i += 1
            continue
        rel = cmd.islower()
        c = cmd.upper()
        try:
            if c == "M":
                nx, ny = num(), num()
                if rel:
                    nx, ny = x + nx, y + ny
                flush()
                x, y, sx, sy = nx, ny, nx, ny
                cur = [(x, y)]
                cmd = "l" if rel else "L"
                lc = None
            elif c == "L":
                nx, ny = num(), num()
                x, y = (x + nx, y + ny) if rel else (nx, ny)
                cur.append((x, y))
                lc = None
            elif c == "H":
                nx = num()
                x = x + nx if rel else nx
                cur.append((x, y))
                lc = None
            elif c == "V":
                ny = num()
                y = y + ny if rel else ny
                cur.append((x, y))
                lc = None
            elif c in "CSQT":
                if c == "C":
                    p = [num() for _ in range(6)]
                    if rel:
                        p = [p[k] + (x if k % 2 == 0 else y) for k in range(6)]
                    c1, c2, e = (p[0], p[1]), (p[2], p[3]), (p[4], p[5])
                    lc = c2
                elif c == "S":
                    p = [num() for _ in range(4)]
                    if rel:
                        p = [p[k] + (x if k % 2 == 0 else y) for k in range(4)]
                    c1 = (2 * x - lc[0], 2 * y - lc[1]) if lc else (x, y)
                    c2, e = (p[0], p[1]), (p[2], p[3])
                    lc = c2
                elif c == "Q":
                    p = [num() for _ in range(4)]
                    if rel:
                        p = [p[k] + (x if k % 2 == 0 else y) for k in range(4)]
                    q, e = (p[0], p[1]), (p[2], p[3])
                    c1 = (x + 2 / 3 * (q[0] - x), y + 2 / 3 * (q[1] - y))
                    c2 = (e[0] + 2 / 3 * (q[0] - e[0]), e[1] + 2 / 3 * (q[1] - e[1]))
                    lc = q
                else:
                    p = [num() for _ in range(2)]
                    if rel:
                        p = [p[0] + x, p[1] + y]
                    q = (2 * x - lc[0], 2 * y - lc[1]) if lc else (x, y)
                    e = (p[0], p[1])
                    c1 = (x + 2 / 3 * (q[0] - x), y + 2 / 3 * (q[1] - y))
                    c2 = (e[0] + 2 / 3 * (q[0] - e[0]), e[1] + 2 / 3 * (q[1] - e[1]))
                    lc = q
                for k in range(1, 13):
                    t = k / 12
                    a, b = (1 - t) ** 3, 3 * (1 - t) ** 2 * t
                    cc, dd = 3 * (1 - t) * t * t, t ** 3
                    cur.append((a * x + b * c1[0] + cc * c2[0] + dd * e[0], a * y + b * c1[1] + cc * c2[1] + dd * e[1]))
                x, y = e
            elif c == "A":
                rx, ry, phi, fa, fs, ex, ey = (num() for _ in range(7))
                if rel:
                    ex, ey = x + ex, y + ey
                cur.extend(_arc(x, y, rx, ry, phi, int(fa), int(fs), ex, ey))
                x, y = ex, ey
                lc = None
            else:
                i += 1
        except (IndexError, TypeError, ValueError):
            break
        if not has_num() and i < len(toks) and not toks[i][0]:
            i += 1
    flush()
    return subs


def _arc(x1, y1, rx, ry, phi, fa, fs, x2, y2):
    if rx == 0 or ry == 0:
        return [(x2, y2)]
    rx, ry = abs(rx), abs(ry)
    p = math.radians(phi)
    cp, sp = math.cos(p), math.sin(p)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p, y1p = cp * dx + sp * dy, -sp * dx + cp * dy
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    co = math.sqrt(max(0.0, num / den)) if den else 0.0
    if fa == fs:
        co = -co
    cxp, cyp = co * rx * y1p / ry, -co * ry * x1p / rx
    cx = cp * cxp - sp * cyp + (x1 + x2) / 2
    cy = sp * cxp + cp * cyp + (y1 + y2) / 2
    t1 = math.atan2((y1p - cyp) / ry, (x1p - cxp) / rx)
    t2 = math.atan2((-y1p - cyp) / ry, (-x1p - cxp) / rx)
    dt = t2 - t1
    if fs and dt < 0:
        dt += 2 * math.pi
    elif not fs and dt > 0:
        dt -= 2 * math.pi
    n = max(4, int(abs(dt) / (math.pi / 16)))
    out = []
    for k in range(1, n + 1):
        t = t1 + dt * k / n
        ux, uy = rx * math.cos(t), ry * math.sin(t)
        out.append((cp * ux - sp * uy + cx, sp * ux + cp * uy + cy))
    return out


def _ellipse(cx, cy, rx, ry):
    return [(cx + rx * math.cos(2 * math.pi * k / 48), cy + ry * math.sin(2 * math.pi * k / 48)) for k in range(49)]


class SvgPainter:
    """SVG の図形を、行列 m(SVG の px → 描画先の px)で Pillow の画像に描く。"""

    def __init__(self, svg_text: str):
        self.root = ET.fromstring(svg_text)
        self.grads = {}
        self.ids = {el.get("id"): el for el in self.root.iter() if el.get("id")}
        for el in self.root.iter():
            if _local(el.tag) in ("linearGradient", "radialGradient"):
                cols = [_color(_style(s).get("stop-color"), {}) for s in el if _local(s.tag) == "stop"]
                cols = [c for c in cols if c]
                if cols:
                    self.grads[el.get("id", "")] = tuple(sum(c[k] for c in cols) // len(cols) for k in range(3))

    def paint(self, img: Image.Image, m, alpha: float = 1.0) -> None:
        vb = [float(v) for v in _NUM.findall(self.root.get("viewBox", ""))]
        if len(vb) == 4 and vb[2] > 0 and vb[3] > 0:
            w = float((_NUM.findall(self.root.get("width", "")) or [vb[2]])[0])
            h = float((_NUM.findall(self.root.get("height", "")) or [vb[3]])[0])
            m = _mul(m, (w / vb[2], 0, 0, h / vb[3], -vb[0] * w / vb[2], -vb[1] * h / vb[3]))
        self._walk(img, self.root, m, {"fill": "#000000", "stroke": None, "stroke-width": "1"}, alpha)

    def _walk(self, img, el, m, inh, alpha):
        name = _local(el.tag)
        if name in ("image", "use"):
            self._picture(img, el, m, alpha)
            return
        if name in ("defs", "clipPath", "linearGradient", "radialGradient", "pattern", "mask", "symbol", "text",
                    "style", "title", "desc", "metadata"):
            return
        st = _style(el)
        cur = dict(inh)
        for k in ("fill", "stroke", "stroke-width", "fill-opacity", "stroke-opacity"):
            if k in st:
                cur[k] = st[k]
        a = alpha * float(st.get("opacity", 1) or 1)
        mm = _mul(m, parse_transform(st.get("transform", ""))) if "transform" in st else m
        if name in ("svg", "g"):
            for ch in el:
                self._walk(img, ch, mm, cur, a)
            return
        subs = []
        f = lambda k: float(_NUM.findall(st.get(k, "0") or "0")[0]) if _NUM.findall(st.get(k, "0") or "0") else 0.0
        if name == "path":
            subs = _flatten(st.get("d", ""))
        elif name == "rect":
            x, y, w, h = f("x"), f("y"), f("width"), f("height")
            subs = [([(x, y), (x + w, y), (x + w, y + h), (x, y + h), (x, y)], True)]
        elif name in ("circle", "ellipse"):
            r = f("r")
            rx, ry = (r, r) if name == "circle" else (f("rx"), f("ry"))
            subs = [(_ellipse(f("cx"), f("cy"), rx, ry), True)]
        elif name == "line":
            subs = [([(f("x1"), f("y1")), (f("x2"), f("y2"))], False)]
        elif name in ("polyline", "polygon"):
            v = [float(t) for t in _NUM.findall(st.get("points", ""))]
            pts = [(v[2 * k], v[2 * k + 1]) for k in range(len(v) // 2)]
            if name == "polygon" and pts:
                pts.append(pts[0])
            subs = [(pts, name == "polygon")]
        if not subs:
            return
        tsubs = [([_ap(mm, px, py) for px, py in pts], closed) for pts, closed in subs]
        fill = _color(cur.get("fill"), self.grads)
        if fill and name not in ("line", "polyline"):
            fa = a * float(cur.get("fill-opacity", 1) or 1)
            self._fill(img, tsubs, fill, fa)
        stroke = _color(cur.get("stroke"), self.grads)
        if stroke:
            sw = float(_NUM.findall(str(cur.get("stroke-width", "1")))[0]) if _NUM.findall(str(cur.get("stroke-width", "1"))) else 1.0
            sc = math.sqrt(abs(mm[0] * mm[3] - mm[1] * mm[2]))
            width = max(1, round(sw * sc))
            sa = a * float(cur.get("stroke-opacity", 1) or 1)
            self._stroke(img, tsubs, stroke, width, sa)

    def _picture(self, img, el, m, alpha):
        """data: URI の画像(image、または defs の image を指す use)を貼る。clipPath は無視する。"""
        st = _style(el)
        num = lambda k: float((_NUM.findall(st.get(k, "0") or "0") or ["0"])[0])
        mm = _mul(m, parse_transform(st.get("transform", ""))) if "transform" in st else m
        if _local(el.tag) == "use":
            href = el.get("{http://www.w3.org/1999/xlink}href") or el.get("href") or ""
            target = self.ids.get(href.lstrip("#"))
            if target is None or _local(target.tag) != "image":
                return
            mm = _mul(mm, (1, 0, 0, 1, num("x"), num("y")))
            self._picture(img, target, mm, alpha)
            return
        href = el.get("{http://www.w3.org/1999/xlink}href") or el.get("href") or ""
        if not href.startswith("data:") or "," not in href:
            return
        try:
            src = Image.open(io.BytesIO(base64.b64decode(href.split(",", 1)[1]))).convert("RGBA")
        except (ValueError, OSError):
            return
        iw, ih = src.size
        w, h = num("width") or iw, num("height") or ih
        a = _mul(mm, (w / iw, 0, 0, h / ih, num("x"), num("y")))     # 画像の px → 描画先の px
        det = a[0] * a[3] - a[1] * a[2]
        if abs(det) < 1e-12:
            return
        corners = [_ap(a, u, v) for u in (0, iw) for v in (0, ih)]
        x0, y0 = max(0, int(min(p[0] for p in corners))), max(0, int(min(p[1] for p in corners)))
        x1 = min(img.width, int(math.ceil(max(p[0] for p in corners))))
        y1 = min(img.height, int(math.ceil(max(p[1] for p in corners))))
        if x1 <= x0 or y1 <= y0:
            return
        # Image.transform は描画先 → 元画像の対応を使う
        ia, ib, ic, id_ = a[3] / det, -a[2] / det, -a[1] / det, a[0] / det
        coeffs = (ia, ib, ia * (x0 - a[4]) + ib * (y0 - a[5]),
                  ic, id_, ic * (x0 - a[4]) + id_ * (y0 - a[5]))
        out = src.transform((x1 - x0, y1 - y0), Image.AFFINE, coeffs, resample=Image.BILINEAR)
        if alpha < 1:
            out.putalpha(out.getchannel("A").point(lambda v: int(v * alpha)))
        img.alpha_composite(out, (x0, y0))

    @staticmethod
    def _bbox(tsubs, img, pad=2):
        xs = [p[0] for pts, _ in tsubs for p in pts]
        ys = [p[1] for pts, _ in tsubs for p in pts]
        x0, y0 = max(0, int(min(xs)) - pad), max(0, int(min(ys)) - pad)
        x1, y1 = min(img.width, int(max(xs)) + pad + 1), min(img.height, int(max(ys)) + pad + 1)
        return x0, y0, x1, y1

    def _fill(self, img, tsubs, color, alpha):
        x0, y0, x1, y1 = self._bbox(tsubs, img)
        if x1 <= x0 or y1 <= y0:
            return
        mask = Image.new("1", (x1 - x0, y1 - y0), 0)
        for pts, _ in tsubs:
            if len(pts) < 3:
                continue
            one = Image.new("1", mask.size, 0)
            ImageDraw.Draw(one).polygon([(px - x0, py - y0) for px, py in pts], fill=1)
            mask = ImageChops.logical_xor(mask, one)   # 穴は偶奇規則で抜く
        m = mask.convert("L")
        if alpha < 1:
            m = m.point(lambda v: int(v * alpha))
        img.paste(Image.new("RGBA", mask.size, color + (255,)), (x0, y0), m)

    def _stroke(self, img, tsubs, color, width, alpha):
        x0, y0, x1, y1 = self._bbox(tsubs, img, pad=width + 2)
        if x1 <= x0 or y1 <= y0:
            return
        m = Image.new("L", (x1 - x0, y1 - y0), 0)
        d = ImageDraw.Draw(m)
        for pts, _ in tsubs:
            d.line([(px - x0, py - y0) for px, py in pts], fill=int(255 * alpha), width=width, joint="curve")
        img.paste(Image.new("RGBA", m.size, color + (255,)), (x0, y0), m)


def svg_to_png(svg_text: str, w_pt: float, h_pt: float, px_per_pt: float = 4.0) -> Image.Image:
    """SVG を透明な背景の PNG(RGBA)にする。大きさ = w_pt × h_pt を px_per_pt 倍。"""
    W, H = max(1, round(w_pt * px_per_pt)), max(1, round(h_pt * px_per_pt))
    ss = 2
    img = Image.new("RGBA", (W * ss, H * ss), (255, 255, 255, 0))
    k = PX2PT * px_per_pt * ss
    SvgPainter(svg_text).paint(img, (k, 0, 0, k, 0, 0))
    return img.resize((W, H), Image.LANCZOS)
