"""正面図のカメラ・レンズの寸法線(VBA 版 CamDims と同じ規則)。

値は図の外形(1mm = 1pt)から求め、元の図の寸法文字に近い値(差 0.5mm 以内か 1% 以内)があればその値を使う。
  カメラ: 長さ = 結合の目印(JOIN)から背面まで / 幅 = 光軸に直角な外形の全幅
  レンズ: 長さ = JOIN から先端の目印(TIP)まで(TIP がなければ外形の先端まで) / 外径 = 光軸から外形までの小さい側 × 2
寸法線は光軸に沿わせ、長さ(カメラ + レンズの直列寸法)は外側、幅はカメラ背面の後ろ、外径はレンズ先端の前に置く。
"""

from __future__ import annotations

import math
from dataclasses import dataclass

from .geometry import CameraResult, StageLayout
from .library import JOIN, TIP

DIM_OFF = 10.0   # 寸法線と外形の間(mm)
DIM_EXT = 2.0    # 補助線の延長(mm)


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
    if abs(dy) < 0.2:
        ox, oy = 0.0, -1.0
    else:
        ox, oy = math.copysign(1.0, side), 0.0
    return (1 if (-dy) * ox + dx * oy >= 0 else -1), ox, oy


def camera_dims(layout: StageLayout, cam: CameraResult) -> CameraDims | None:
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
    d = max(ec, el) + DIM_OFF
    lines: list[DimLine] = []

    def seg(kind, p1, p2, text="", mode=0, nx=0.0, ny=0.0):
        lines.append(DimLine(kind, p1[0], p1[1], p2[0], p2[1], text, mode, nx, ny))

    # 1) 長さ(直列): カメラ背面 → 結合面 → レンズ先端
    p1, p2, p3 = kc.local(mc, u_rear, sc * d), kc.local(mc, 0, sc * d), kl.local(ml, u_tip, sl * d)
    seg("dim", p1, p2, f"{v_l.value:.1f}", 1, -dy * sc, dx * sc)
    seg("dim", p2, p3, f"{v_ll.value:.1f}", 1, -dy * sc, dx * sc)
    seg("ext", kc.local(mc, u_rear, sc * (ec + DIM_EXT)), kc.local(mc, u_rear, sc * (d + DIM_EXT)))
    seg("ext", kc.local(mc, 0, sc * (ec + DIM_EXT)), kc.local(mc, 0, sc * (d + DIM_EXT)))
    seg("ext", kl.local(ml, u_tip, sl * (el + DIM_EXT)), kl.local(ml, u_tip, sl * (d + DIM_EXT)))
    # 2) カメラの幅: 背面の後ろ。文字は外側の端の先
    a = kc.local(mc, u_rear - DIM_OFF, sc * (pc.r_pos if sc > 0 else pc.r_neg))
    b = kc.local(mc, u_rear - DIM_OFF, -sc * (pc.r_neg if sc > 0 else pc.r_pos))
    seg("dim", b, a, f"{v_w.value:.1f}", 2)
    seg("ext", kc.local(mc, u_rear - DIM_EXT, pc.r_pos), kc.local(mc, u_rear - DIM_OFF - DIM_EXT, pc.r_pos))
    seg("ext", kc.local(mc, u_rear - DIM_EXT, -pc.r_neg), kc.local(mc, u_rear - DIM_OFF - DIM_EXT, -pc.r_neg))
    # 3) レンズの外径: 先端の前(ワーク側)。文字は線の中央のワーク側
    r = len_d / 2
    fw = 1 if ml == TIP else -1
    seg("dim", kl.local(ml, u_tip + fw * DIM_OFF, sl * r), kl.local(ml, u_tip + fw * DIM_OFF, -sl * r),
        f"φ{v_d.value:.1f}", 1, dx, dy)
    seg("ext", kl.local(ml, u_tip + fw * DIM_EXT, r), kl.local(ml, u_tip + fw * (DIM_OFF + DIM_EXT), r))
    seg("ext", kl.local(ml, u_tip + fw * DIM_EXT, -r), kl.local(ml, u_tip + fw * (DIM_OFF + DIM_EXT), -r))
    return CameraDims(cam.id, lines, v_l, v_w, v_ll, v_d)


def stage_dims(layout: StageLayout) -> dict[str, CameraDims]:
    out = {}
    for cam in layout.cameras:
        if cam.ok:
            d = camera_dims(layout, cam)
            if d:
                out[cam.id] = d
    return out
