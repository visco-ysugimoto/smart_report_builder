"""正面図のカメラ・レンズの寸法線(VBA 版 CamDims と同じ規則)。

値は図の外形(1mm = 1pt)から求め、元の図の寸法文字に近い値(差 0.5mm 以内か 1% 以内)があればその値を使う。
  カメラ: 長さ = 結合の目印(JOIN)から背面まで / 幅 = 光軸に直角な外形の全幅
  レンズ: 長さ = JOIN から先端の目印(TIP)まで(TIP がなければ外形の先端まで) / 外径 = 光軸から外形までの小さい側 × 2
寸法線は光軸に沿わせ、長さ(カメラ + レンズの直列寸法)は外側、幅はカメラ背面の後ろ、外径はレンズ先端の前に置く。
"""

from __future__ import annotations

import math
from dataclasses import dataclass

from .geometry import CameraResult, LightResult, StageLayout, rot
from .library import JOIN, LIGHT, TIP

DIM_OFF = 10.0   # 寸法線と外形の間(mm)
DIM_EXT = 2.0    # 補助線の延長(mm)
# 縮尺 s が分かっているときは、スライド上(pt)で最低これだけ離す(縮尺が小さくても寸法が詰まらないように)
DIM_OFF_PT = 9.0     # 外形 → 寸法線
DIM_EXT_PT = 2.5     # 補助線の延長
WD_GAP_PT = 20.0     # 内側の寸法線(長さ・LWD)→ WD の寸法線。内側の寸法値(約 11pt)+ 余白


def dim_gaps(scale: float | None = None) -> tuple[float, float, float]:
    """(外形→寸法線, 補助線の延長, 内側→WD の寸法線) の間隔(mm)。
    scale(pt/mm)を渡すと、スライド上で DIM_OFF_PT などより狭くならないように広げる。None なら従来の mm 固定。"""
    if not scale or scale <= 0:
        return DIM_OFF, DIM_EXT, WD_GAP
    return (max(DIM_OFF, DIM_OFF_PT / scale), max(DIM_EXT, DIM_EXT_PT / scale),
            max(WD_GAP, WD_GAP_PT / scale))


@dataclass
class DimLine:
    kind: str            # "dim" = 寸法線(両矢印) / "ext" = 補助線
    x1: float
    y1: float
    x2: float
    y2: float
    text: str = ""
    text_mode: int = 0   # 0 = 文字なし / 1 = 線の中央の外側 (nx, ny) / 2 = 終点の先
    nx: float = 0.0
    ny: float = 0.0

    @property
    def length(self) -> float:
        return math.hypot(self.x2 - self.x1, self.y2 - self.y1)


@dataclass
class DimValue:
    value: float
    measured: float
    source: str          # "寸法文字" / "図形"


@dataclass
class CameraDims:
    camera_id: str
    lines: list[DimLine]
    camera_length: DimValue
    camera_width: DimValue
    lens_length: DimValue
    lens_diameter: DimValue

    def info(self, cam: CameraResult) -> str:
        c, l = cam.camera.part, cam.lens.part
        def txt(p):
            return ";".join(f"{v:g}" for v in p.dim_texts) + (";" if p.dim_texts else "")
        return (f"{cam.id} カメラ {cam.spec.camera_model}: 長さ {self.camera_length.value:.1f} (図形 {self.camera_length.measured:.2f} / "
                f"{self.camera_length.source})  幅 {self.camera_width.value:.1f} (図形 {self.camera_width.measured:.2f} / {self.camera_width.source})"
                f"  元の寸法文字 [{txt(c)}]\n"
                f"{cam.id} レンズ {cam.spec.lens_model}: 長さ {self.lens_length.value:.1f} (図形 {self.lens_length.measured:.2f} / "
                f"{self.lens_length.source})  外径 φ{self.lens_diameter.value:.1f} (図形 {self.lens_diameter.measured:.2f} / {self.lens_diameter.source})"
                f"  元の寸法文字 [{txt(l)}]")


def vba_round(x: float, nd: int = 1) -> float:
    """VBA の Round(偶数丸め)。図形の値は実数なので普通の四捨五入とほぼ同じ。"""
    return round(x, nd)


def dim_value(measured: float, texts: list[float]) -> DimValue:
    """図形の値 measured に近い寸法文字があればその値、なければ measured(小数 1 桁)。"""
    best, bd = 0.0, 1e30
    for v in texts:
        if abs(v - measured) < bd:
            bd, best = abs(v - measured), v
    if bd <= 0.5 or bd <= 0.01 * measured:
        return DimValue(best, measured, "寸法文字")
    return DimValue(vba_round(measured, 1), measured, "図形")


def out_sign(layout: StageLayout, cam: CameraResult) -> tuple[int, float, float]:
    """寸法を置く側(+1 = 三角の左手側)と、外側の向き (outX, outY)。"""
    side = cam.rear[0]
    if abs(side) < 1:
        side = -sum(c.rear[0] for c in layout.cameras if c is not cam and c.ok)
        if abs(side) < 0.001:
            side = 1.0
    _, _, dx, dy = cam.camera.mark(cam.camera.part.ax_mark)
    # 斜めのカメラは、ワークから離れる向き(カメラ背面側)へ寸法を出す
    rx, ry = cam.rear[0] - cam.focus[0], cam.rear[1] - cam.focus[1]
    rl = math.hypot(rx, ry)
    many = sum(1 for other in layout.cameras if other.ok) > 2
    if many and rl > 1.0 and abs(dx) >= 0.2 and abs(dy) >= 0.2:
        ox, oy = rx / rl, ry / rl
    elif abs(dy) < 0.2:
        # 3 台以上の左右カメラは WD を上下に振り分け、中心で一本に重ならないようにする
        ox, oy = ((0.0, 1.0) if cam.tilt >= 0 else (0.0, -1.0)) if many else (0.0, -1.0)
    else:
        ox, oy = math.copysign(1.0, side), 0.0
    return (1 if (-dy) * ox + dx * oy >= 0 else -1), ox, oy


def camera_dims(layout: StageLayout, cam: CameraResult, scale: float | None = None) -> CameraDims | None:
    OFF, EXT, _ = dim_gaps(scale)
    kc, kl = cam.camera, cam.lens
    pc, pl = kc.part, kl.part
    mc, ml = pc.ax_mark, pl.ax_mark
    if not mc or not ml:
        return None
    _, _, dx, dy = kc.mark(mc)
    _, _, ldx, ldy = kl.mark(ml)
    sc, ox, oy = out_sign(layout, cam)
    sl = 1 if (-ldy) * ox + ldx * oy >= 0 else -1
    ec = pc.r_pos if sc > 0 else pc.r_neg
    cam_w = pc.r_pos + pc.r_neg
    u_rear = pc.u_min
    cam_l = -pc.u_min if mc == JOIN else pc.u_max - pc.u_min
    v_l, v_w = dim_value(cam_l, pc.dim_texts), dim_value(cam_w, pc.dim_texts)
    el = pl.r_pos if sl > 0 else pl.r_neg
    len_d = 2 * min(pl.r_pos, pl.r_neg)
    if len_d <= 0:
        len_d = 2 * max(pl.r_pos, pl.r_neg)
    if ml == TIP:
        u_tip = 0.0
        if pl.has(JOIN):
            a, b = pl.marks[JOIN], pl.marks[TIP]
            len_l = math.hypot(a.px - b.px, a.py - b.py)
        else:
            len_l = -pl.u_min
    else:
        u_tip, len_l = pl.u_min, -pl.u_min
    v_ll, v_d = dim_value(len_l, pl.dim_texts), dim_value(len_d, pl.dim_texts)
    d = max(ec, el) + OFF
    lines: list[DimLine] = []

    def seg(kind, p1, p2, text="", mode=0, nx=0.0, ny=0.0):
        lines.append(DimLine(kind, p1[0], p1[1], p2[0], p2[1], text, mode, nx, ny))

    # 1) 長さ(直列): カメラ背面 → 結合面 → レンズ先端
    p1, p2, p3 = kc.local(mc, u_rear, sc * d), kc.local(mc, 0, sc * d), kl.local(ml, u_tip, sl * d)
    seg("dim", p1, p2, f"{v_l.value:.1f}", 1, -dy * sc, dx * sc)
    seg("dim", p2, p3, f"{v_ll.value:.1f}", 1, -dy * sc, dx * sc)
    seg("ext", kc.local(mc, u_rear, sc * (ec + EXT)), kc.local(mc, u_rear, sc * (d + EXT)))
    seg("ext", kc.local(mc, 0, sc * (ec + EXT)), kc.local(mc, 0, sc * (d + EXT)))
    seg("ext", kl.local(ml, u_tip, sl * (el + EXT)), kl.local(ml, u_tip, sl * (d + EXT)))
    # 2) カメラの幅: 背面の後ろ。文字は外側の端の先
    a = kc.local(mc, u_rear - OFF, sc * (pc.r_pos if sc > 0 else pc.r_neg))
    b = kc.local(mc, u_rear - OFF, -sc * (pc.r_neg if sc > 0 else pc.r_pos))
    seg("dim", b, a, f"{v_w.value:.1f}", 2)
    seg("ext", kc.local(mc, u_rear - EXT, pc.r_pos), kc.local(mc, u_rear - OFF - EXT, pc.r_pos))
    seg("ext", kc.local(mc, u_rear - EXT, -pc.r_neg), kc.local(mc, u_rear - OFF - EXT, -pc.r_neg))
    # 3) レンズの外径: 先端の前(ワーク側)。文字は線の中央のワーク側
    r = len_d / 2
    fw = 1 if ml == TIP else -1
    seg("dim", kl.local(ml, u_tip + fw * OFF, sl * r), kl.local(ml, u_tip + fw * OFF, -sl * r),
        f"φ{v_d.value:.1f}", 1, dx, dy)
    seg("ext", kl.local(ml, u_tip + fw * EXT, r), kl.local(ml, u_tip + fw * (OFF + EXT), r))
    seg("ext", kl.local(ml, u_tip + fw * EXT, -r), kl.local(ml, u_tip + fw * (OFF + EXT), -r))
    return CameraDims(cam.id, lines, v_l, v_w, v_ll, v_d)


def stage_dims(layout: StageLayout, scale: float | None = None) -> dict[str, CameraDims]:
    out = {}
    for cam in layout.cameras:
        if cam.ok:
            d = camera_dims(layout, cam, scale)
            if d:
                out[cam.id] = d
    return out


@dataclass
class LightDims:
    """照明の LWD(発光面 → ワーク上の基準点)の寸法線。"""
    light_id: str
    lines: list[DimLine]
    lwd: float
    offset: float = 0.0        # 光軸から寸法線まで(mm)
    out_x: float = 0.0         # 寸法線を置いた側の向き(正面図、単位ベクトル)
    out_y: float = 0.0


MIN_LWD = 0.5    # これより短い LWD は寸法線を描かない(mm)


def fmt_dim(v: float) -> str:
    """寸法の値: 小数 1 桁、.0 は省く(25.0 → "25"、38.3 → "38.3")。"""
    t = f"{v:.1f}"
    return t[:-2] if t.endswith(".0") else t


def light_dims(layout: StageLayout, light: LightResult, taken: list | None = None,
               scale: float | None = None) -> LightDims | None:
    """LWD の寸法線: 照明の光軸に平行に、照明の外形の横へ DIM_OFF 離して引く(カメラの寸法と同じ描き方)。
    置く側 = 縦向きの照明は発光面が中央より左なら左、それ以外は右、横向きの照明は上。
    ただし、その側が先に置いた LWD の寸法線や図(カメラ・レンズ)と込み合うなら反対側(taken = 先に置いた線の点)。
    照明ラベルは寸法線と同じ側の、文字の外側に置く。補助線は発光面の端と基準点(ワーク)から。文字は値だけ(「38.3」「25」)で、線の中央の外側。"""
    OFF, EXT, _ = dim_gaps(scale)
    kz = OFF / DIM_OFF                           # 込み具合の判定も同じ割合で広げる
    k = light.placed
    if not light.ok or k is None or LIGHT not in k.part.marks or light.distance < MIN_LWD:
        return None
    part = k.part
    u_end = light.distance                       # 発光面(u=0) → 基準点(u=distance)
    nx0, ny0 = k.local(LIGHT, 0, 0)
    nx1, ny1 = k.local(LIGHT, 0, 1)
    on = math.hypot(nx1 - nx0, ny1 - ny0) or 1.0
    nvx, nvy = (nx1 - nx0) / on, (ny1 - ny0) / on   # v = +1 の向き(正面図)
    hx, hy = light.face[0] - light.focus[0], light.face[1] - light.focus[1]
    if abs(hx) > abs(hy) + 0.001:                # 横向きの照明: 上へ
        sv = 1 if nvy < 0 else -1
    else:
        want = -1.0 if light.face[0] < -1 else 1.0
        sv = 1 if nvx * want > 0 else -1
    def pts(sg):
        e = (part.r_pos if sg > 0 else part.r_neg) + OFF
        return [k.local(LIGHT, u_end * t / 4, sg * (e + w)) for t in range(5) for w in (0.0, 8.0 * kz)]

    def crowd(sg):
        n = 0
        for (x, y) in pts(sg):
            n += sum(1 for (tx, ty) in (taken or []) if abs(tx - x) < 9 * kz and abs(ty - y) < 9 * kz)
            for kk in layout.placed:
                if kk.role == "照明":
                    continue
                lx, ly = rot(x - kk.cx, y - kk.cy, -kk.rot)
                c0, c1, c2, c3 = kk.part.content_box()
                lx, ly = lx + kk.part.w / 2, ly + kk.part.h / 2
                if c0 < lx < c2 and c1 < ly < c3:
                    n += 1
        return n

    if crowd(-sv) < crowd(sv):
        sv = -sv
    if taken is not None:
        taken.extend(pts(sv))
    edge = part.r_pos if sv > 0 else part.r_neg
    d = edge + OFF
    lines: list[DimLine] = []
    a, b = k.local(LIGHT, 0, sv * d), k.local(LIGHT, u_end, sv * d)
    lines.append(DimLine("dim", a[0], a[1], b[0], b[1], fmt_dim(light.distance), 1, sv * nvx, sv * nvy))
    p1, p2 = k.local(LIGHT, 0, sv * (edge + EXT)), k.local(LIGHT, 0, sv * (d + EXT))
    lines.append(DimLine("ext", p1[0], p1[1], p2[0], p2[1]))
    p1, p2 = k.local(LIGHT, u_end, sv * EXT), k.local(LIGHT, u_end, sv * (d + EXT))
    lines.append(DimLine("ext", p1[0], p1[1], p2[0], p2[1]))
    return LightDims(light.id, lines, light.distance, d, sv * nvx, sv * nvy)


def stage_light_dims(layout: StageLayout, scale: float | None = None) -> dict[str, LightDims]:
    out = {}
    taken: list = []
    for l in layout.lights:
        d = light_dims(layout, l, taken, scale)
        if d:
            out[l.id] = d
    return out


@dataclass
class WdDims:
    """カメラの WD(レンズ先端 → ワーク上のピント面中心)の寸法線。"""
    camera_id: str
    lines: list[DimLine]
    wd: float
    offset: float = 0.0


WD_GAP = 2 * DIM_OFF + 6     # 内側の寸法線(カメラ・レンズの長さ、LWD)から WD の寸法線までの間(mm)


def wd_dims(layout: StageLayout, cam: CameraResult, inner=(), scale: float | None = None) -> WdDims | None:
    """WD の寸法線: 光軸に平行に、カメラ・レンズの長さの寸法線のさらに外側(同じ側)に引く。
    レンズ先端(TIP)からピント面中心(ワーク)まで。文字「WD:152.6」は線の中央の外側。
    inner = 先に描く寸法(LWD など)。同じ側で WD の範囲にかかる線があれば、その外側へ出す。"""
    OFF, EXT, GAP = dim_gaps(scale)
    if not cam.ok or cam.wd_used <= 0:
        return None
    kc, kl = cam.camera, cam.lens
    pc, pl = kc.part, kl.part
    mc, ml = pc.ax_mark, pl.ax_mark
    if not mc or not ml:
        return None
    _, _, ldx, ldy = kl.mark(ml)
    sc, ox, oy = out_sign(layout, cam)
    sl = 1 if (-ldy) * ox + ldx * oy >= 0 else -1
    ec = pc.r_pos if sc > 0 else pc.r_neg
    el = pl.r_pos if sl > 0 else pl.r_neg
    if ml == TIP:
        u_tip, fw = 0.0, 1
    else:
        u_tip, fw = pl.u_min, -1
    u_end = u_tip + fw * cam.wd_used
    o0 = kl.local(ml, u_tip, 0)
    o1 = kl.local(ml, u_tip, 1)
    nvx, nvy = o1[0] - o0[0], o1[1] - o0[1]
    nl = math.hypot(nvx, nvy) or 1.0
    nvx, nvy = nvx / nl * sl, nvy / nl * sl          # 外側(寸法を置く側)
    e0 = kl.local(ml, u_end, 0)
    ax, ay = e0[0] - o0[0], e0[1] - o0[1]
    al = math.hypot(ax, ay) or 1.0
    ax, ay = ax / al, ay / al
    dw = max(ec, el) + OFF + GAP              # カメラ・レンズの長さの寸法線(max(ec, el)+OFF)の外側
    # 複数カメラが同じピントを見るときは、WD を外側へ離して中心で交差させない
    if sum(1 for other in layout.cameras if other.ok) > 2:
        dw += 6.0
    for d in inner:
        for ln in d.lines:
            if ln.kind != "dim":
                continue
            # WD と平行な線(同じ向きに並ぶ寸法)だけ避ける。直交する他のカメラの寸法まで避けると WD が遠くへ飛ぶ
            if ln.length <= 0 or abs(((ln.x2 - ln.x1) * ax + (ln.y2 - ln.y1) * ay) / ln.length) < 0.9:
                continue
            dists, us = [], []
            for (x, y) in ((ln.x1, ln.y1), (ln.x2, ln.y2)):
                dists.append((x - o0[0]) * nvx + (y - o0[1]) * nvy)
                us.append((x - o0[0]) * ax + (y - o0[1]) * ay)
            if min(dists) > 0 and max(us) > 0 and min(us) < cam.wd_used:
                dw = max(dw, max(dists) + GAP)
    lines: list[DimLine] = []
    a, b = kl.local(ml, u_tip, sl * dw), kl.local(ml, u_end, sl * dw)
    lines.append(DimLine("dim", a[0], a[1], b[0], b[1], "WD:" + fmt_dim(cam.wd_used), 1, nvx, nvy))
    p1, p2 = kl.local(ml, u_tip, sl * (el + EXT)), kl.local(ml, u_tip, sl * (dw + EXT))
    lines.append(DimLine("ext", p1[0], p1[1], p2[0], p2[1]))
    p1, p2 = kl.local(ml, u_end, sl * EXT), kl.local(ml, u_end, sl * (dw + EXT))
    lines.append(DimLine("ext", p1[0], p1[1], p2[0], p2[1]))
    return WdDims(cam.id, lines, cam.wd_used, dw)


def stage_wd_dims(layout: StageLayout, inner: dict | None = None, scale: float | None = None) -> dict[str, WdDims]:
    """ステージの全カメラの WD の寸法線。キー = "<カメラ id>_WD"。"""
    out = {}
    others = list((inner or {}).values())
    for cam in layout.cameras:
        # 避けるのは自分のカメラ・レンズの寸法と照明の LWD だけ(他のカメラの寸法まで避けると WD が遠くへ飛ぶ)
        mine = [d for d in others if not (isinstance(d, CameraDims) and d.camera_id != cam.id)]
        d = wd_dims(layout, cam, mine, scale)
        if d:
            out[f"{cam.id}_WD"] = d
    return out
