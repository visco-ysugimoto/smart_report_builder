"""平面図(上から見た図)の部品(VBA 版 TopItems / AddForeshort と同じ規則)。

座標: x = 正面図と同じ(右 +)、y = 奥行き(0 = 正面図の面、下 +)。
  カメラとワークは奥行き 0。照明は同じカメラ軸に重なるので、上面から見えるよう奥行きへずらす。
  傾き 10° 以上のカメラ: 側面図とは反対の面の図を、光軸方向だけ |sin(角度)| 倍に縮めて置く。
    図 1 と図 2 がどちらも側面図なら、側面図が図 1 のとき平面図は図 2、側面図が図 2 のとき平面図は図 1。
    反対の図が無ければ側面図と同じ図を使う。180° は平面図の図も光軸で反転する。
  傾き 10° 未満: レンズ先端と同じ径の円 + カメラの背面図(JOIN の目印がない、番号の最も大きい図 8→2)。
    取り付け向き 90° のカメラは背面図を 90° 回す。180° は背面図を 180° 回す。
    照明: light_top_part() で選んだ図(新型は図 3 上面、旧型は図 2)の横幅を |発光の向きの y 成分| 倍。
    LIGHT 付きなら長方形の中心を発光面 x に合わせ、無ければ図の中心を合わせる。
    同じカメラの照明が複数なら、カメラの上下へ振り分ける。
    lights[].x_mm があるときは発光面の左右をその値にする。y_mm があるときは照明図中心の奥行きをその値にする。
    原点は stages[].light_xy_origin。空欄は上記の自動のまま。
    lights[].top_angle_deg があるときは平面図の照明図をその角度だけ回す(正は時計回り)。
    発光面の目印がある図は、回しても発光面の左右が X のままになるよう図の中心をずらす。
    空欄なら回転 0 のまま。側面図の angle_deg はここでは使わない。
重なり順は高さ(z = -y、低いものから先に置く)。
"""

from __future__ import annotations

import math
from collections import defaultdict
from dataclasses import dataclass

from .geometry import CameraResult, Placed, StageLayout, ang, is_tilted_for_top, light_xy_origin_point, norm_deg, rot
from .library import CABLE, JOIN, LIGHT, TIP, Part, PartLibrary

WORK_COLOR = (200, 200, 200)
LENS_COLOR = (217, 217, 217)


@dataclass
class TopItem:
    kind: str                 # picture / rect / ellipse
    name: str
    x: float
    y: float
    w: float
    h: float
    rot: float = 0.0
    z: float = 0.0
    part: Part | None = None
    color: tuple[int, int, int] = (0, 0, 0)
    owner: str = ""           # カメラ id または照明 id
    flip: bool = False        # 図の左右反転。180° の傾いたカメラで使う

    def extent(self) -> tuple[float, float, float]:
        """(x0, x1, |y| の最大)。図は余白を除いた範囲で。"""
        if self.part is not None:
            kx, ky = self.w / self.part.w, self.h / self.part.h
            c0, c1, c2, c3 = self.part.content_box()
            loc = [((u - self.part.w / 2) * kx, (v - self.part.h / 2) * ky) for u in (c0, c2) for v in (c1, c3)]
            if self.flip:
                loc = [(-lx, ly) for lx, ly in loc]
        else:
            loc = [(sx * self.w / 2, sy * self.h / 2) for sx in (-1, 1) for sy in (-1, 1)]
        xs, ys = [], []
        for lx, ly in loc:
            px, py = rot(lx, ly, self.rot)
            xs.append(self.x + px)
            ys.append(self.y + py)
        ym = max((abs(y) for y in ys), default=0.0)
        return min(xs), max(xs), ym

    def bounds(self) -> tuple[float, float, float, float]:
        """(x0, x1, y0, y1)。図は余白を除いた範囲で。"""
        if self.part is not None:
            kx, ky = self.w / self.part.w, self.h / self.part.h
            c0, c1, c2, c3 = self.part.content_box()
            loc = [((u - self.part.w / 2) * kx, (v - self.part.h / 2) * ky) for u in (c0, c2) for v in (c1, c3)]
            if self.flip:
                loc = [(-lx, ly) for lx, ly in loc]
        else:
            loc = [(sx * self.w / 2, sy * self.h / 2) for sx in (-1, 1) for sy in (-1, 1)]
        xs, ys = [], []
        for lx, ly in loc:
            px, py = rot(lx, ly, self.rot)
            xs.append(self.x + px)
            ys.append(self.y + py)
        return min(xs), max(xs), min(ys), max(ys)


def _foreshort(k: Placed, mi: int, sg: int, axx: float, name: str, owner: str) -> TopItem:
    m = k.part.marks[mi]
    w, h = k.part.w, k.part.h
    # 反転した図は、目印の左右と向きも図の左右反転に合わせる
    px, dx = (w - m.px, -m.dx) if k.flip else (m.px, m.dx)
    lx, ly = dx * sg, m.dy * sg
    sx = 1.0 if axx >= 0 else -1.0
    s = abs(axx)
    qx, qy, _, _ = k.mark(mi)
    along_x = abs(lx) >= abs(ly)
    ox, oy = w / 2 - px, h / 2 - m.py
    if along_x:
        ox *= s
    else:
        oy *= s
    r = norm_deg(ang(sx, 0) - ang(lx, ly))
    ex, ey = rot(ox, oy, r)
    return TopItem("picture", name, qx + ex, ey, w * s if along_x else w, h if along_x else h * s, r, -qy, k.part,
                   owner=owner, flip=k.flip)


def _top_view_parts(lib: PartLibrary, c: CameraResult) -> tuple[Placed, Placed | None]:
    """傾いたカメラの平面図用。側面図と反対の面があればその図を、結合位置は側面図に合わせる。"""
    cam = c.camera
    fig = lib.top_fig(c.spec.camera_model, c.spec.camera_fig, c.spec.orientation)
    side_fig = lib.side_fig(c.spec.camera_model, c.spec.camera_fig, c.spec.orientation)
    if fig == side_fig or cam is None or not cam.part.has(JOIN):
        return cam, c.cable
    part = lib.part(c.spec.camera_model, fig)
    if part is None or not part.has(JOIN):
        return cam, c.cable
    placed = Placed.new(part, "カメラ", c.id)
    jx, jy, _, _ = cam.mark(JOIN)
    placed.align(JOIN, jx, jy, c.axis[0], c.axis[1])
    cable = None
    if c.cable is not None and part.has(CABLE):
        cable_ori = 90 if fig == 2 else 0
        figs = lib.cable_figs(c.cable_model or "", cable_ori)
        cable_part = None
        for model, cable_no in figs:
            p = lib.part(model, cable_no)
            if p is not None and p.has(CABLE):
                cable_part = p
                break
        if cable_part is None:
            cable_part = c.cable.part
        cable = Placed.new(cable_part, "ケーブル", c.id)
        kx, ky, kdx, kdy = placed.mark(CABLE)
        cable.align(CABLE, kx, ky, -kdx, -kdy)
    elif c.cable is not None:
        cable = c.cable
    if c.spec.orientation == 180:
        placed.mirror_across(c.focus[0], c.focus[1], c.axis[0], c.axis[1])
        if cable is not None and cable is not c.cable:
            cable.mirror_across(c.focus[0], c.focus[1], c.axis[0], c.axis[1])
    return placed, cable


def _placed_top_item(placed: Placed, name: str) -> TopItem:
    return TopItem(
        "picture", name, placed.cx, placed.cy, placed.part.w, placed.part.h,
        placed.rot, -placed.cy, placed.part, owner=placed.label, flip=placed.flip,
    )


def _lens_tip_axis(lens: Placed) -> tuple[float, float, float, float]:
    """レンズ先端の位置と、先端が向く向き(カメラからワークへ)。"""
    if lens.part.has(TIP):
        return lens.mark(TIP)
    if lens.part.has(JOIN):
        jx, jy, jdx, jdy = lens.mark(JOIN)
        # JOIN の三角はカメラ側を向くので、先端はその反対
        ax, ay = -jdx, -jdy
        length = 0.0
        if lens.part.ax_mark == JOIN and lens.part.u_min < 0:
            length = -lens.part.u_min
        else:
            for sx, sy in lens.corners():
                length = max(length, (sx - jx) * ax + (sy - jy) * ay)
        return jx + ax * length, jy + ay * length, ax, ay
    return lens.cx, lens.cy, 1.0, 0.0


def surround_pose(c: CameraResult) -> tuple[Placed | None, Placed | None, tuple[float, float], tuple[float, float]]:
    """上面配置のカメラ・レンズ。方位 0° は手前(+y)。レンズ先端をワーク側へ向ける。"""
    az = float(c.azimuth or 0.0)
    rad = math.radians(az)
    outward = (math.sin(rad), math.cos(rad))
    inward = (-outward[0], -outward[1])
    focus = (float(c.offset_x or 0.0), float(c.offset_y or 0.0))
    wd = float(c.wd_used or 0.0)
    tip = (focus[0] + outward[0] * wd, focus[1] + outward[1] * wd)
    cam_src, lens_src = c.camera, c.lens
    cam = Placed.new(cam_src.part, "カメラ", c.id) if cam_src is not None else None
    lens = Placed.new(lens_src.part, "レンズ", c.id) if lens_src is not None else None
    if cam is not None and lens is not None and cam.part.has(JOIN) and lens.part.has(JOIN):
        cpx, cpy, cdx, cdy = cam.mark(JOIN)
        lens.align(JOIN, cpx, cpy, -cdx, -cdy)
    if lens is not None:
        tx, ty, ax, ay = _lens_tip_axis(lens)
    elif cam is not None and cam.part.has(JOIN):
        tx, ty, ax, ay = cam.mark(JOIN)
        ax, ay = -ax, -ay
    else:
        return cam, lens, tip, focus
    dr = norm_deg(ang(inward[0], inward[1]) - ang(ax, ay))
    t2x, t2y = rot(tx, ty, dr)
    ox, oy = tip[0] - t2x, tip[1] - t2y
    for placed in (cam, lens):
        if placed is not None:
            placed.transform(dr, ox, oy)
    return cam, lens, tip, focus


def _surround_camera(lib: PartLibrary, c: CameraResult) -> list[TopItem]:
    """上面配置。方位 0° は手前(+y)。カメラはワークの外側に置き、レンズを中心へ向ける。"""
    del lib
    cam, lens, _tip, _focus = surround_pose(c)
    items: list[TopItem] = []
    if lens is not None:
        items.append(_placed_top_item(lens, f"{c.id}_レンズ(上から)"))
    if cam is not None:
        items.append(_placed_top_item(cam, f"{c.id}_カメラ(上から)"))
    return items


def top_items(lib: PartLibrary, layout: StageLayout, notes: list[str] | None = None) -> list[TopItem]:
    notes = notes if notes is not None else layout.notes
    ww = layout.work_width
    items = [TopItem("rect", "ワーク", 0, 0, ww, ww, 0, 0, color=WORK_COLOR)]
    for c in layout.cameras:
        if not c.ok:
            continue
        if c.azimuth is not None:
            items.extend(_surround_camera(lib, c))
            continue
        cs = abs(c.axis[1])
        if is_tilted_for_top(c):
            lp = c.lens.part
            has_tip = lp.has(TIP)
            items.append(_foreshort(c.lens, TIP if has_tip else JOIN, 1 if has_tip else -1, c.axis[0],
                                    f"{c.id}_レンズ(上から)", c.id))
            top_cam, top_cable = _top_view_parts(lib, c)
            items.append(_foreshort(top_cam, JOIN, 1, c.axis[0], f"{c.id}_カメラ(上から)", c.id))
            if top_cable is not None:
                items.append(_foreshort(top_cable, CABLE, 1, c.axis[0], f"{c.id}_ケーブル(上から)", c.id))
        else:
            lp = c.lens.part
            d = 2 * min(lp.r_pos, lp.r_neg)
            if d <= 0:
                d = 2 * max(lp.r_pos, lp.r_neg)
            items.append(TopItem("ellipse", f"{c.id}_レンズ", c.tip[0], 0, d * cs, d, 0, -c.tip[1], color=LENS_COLOR,
                                 owner=c.id))
            rear = lib.rear_part(c.spec.camera_model)
            if rear is not None:
                if c.spec.orientation == 90:
                    # 回すと図の高さが左右(x)になるので、縮めるのは高さの方
                    items.append(TopItem("picture", f"{c.id}_カメラ背面", c.rear[0], 0, rear.w, rear.h * cs, 90,
                                         -c.rear[1], rear, owner=c.id))
                elif c.spec.orientation == 180:
                    items.append(TopItem("picture", f"{c.id}_カメラ背面", c.rear[0], 0, rear.w * cs, rear.h, 180,
                                         -c.rear[1], rear, owner=c.id))
                else:
                    items.append(TopItem("picture", f"{c.id}_カメラ背面", c.rear[0], 0, rear.w * cs, rear.h, 0,
                                         -c.rear[1], rear, owner=c.id))
            else:
                notes.append(f"{c.id}: カメラ背面の図がないため、平面図ではカメラを省略")
    pending: list[tuple] = []
    for l in layout.lights:
        if not l.ok:
            continue
        p, _fig = lib.light_top_part(l.spec.model)
        if p is not None:
            kx = abs(l.emit_dir[1])
            face_x = l.face[0]
            if l.spec.x_mm is not None:
                ox, _oy = light_xy_origin_point(layout.stage.light_xy_origin, l.spec, layout.cameras)
                face_x = ox + float(l.spec.x_mm)
            theta = 0.0 if l.spec.top_angle_deg is None else float(l.spec.top_angle_deg)
            pending.append((l, p, face_x, kx, theta))
        else:
            notes.append(f"{l.id}: 発光面の図(図3/図2)がないため、平面図では照明を省略")
    for l, p, x, y, kx, theta in _place_top_lights(layout, items, pending):
        items.append(TopItem("picture", f"{l.id}_発光面", x, y, p.w * kx, p.h, theta, -y,
                             p, owner=l.id))
    # 重なり順: 低いものから(同じ高さは元の順)
    return sorted(items, key=lambda it: it.z)


PLAN_GAP = 4.0


def _owner_half_y(items: list[TopItem], owner: str) -> float:
    hs = [it.extent()[2] for it in items if it.owner == owner]
    return max(hs) if hs else 0.0


def _place_top_lights(layout: StageLayout, items: list[TopItem], pending: list[tuple]) -> list[tuple]:
    """カメラと同じ x に乗る照明を、上面から見える奥行きへずらす。

    戻り値は (light, part, x, y, kx, theta)。カメラが無い照明は y=0 のまま。
    """
    if not pending:
        return []
    by_base: dict[str, list] = defaultdict(list)
    for rec in pending:
        by_base[rec[0].base].append(rec)
    placed: list[tuple] = []
    cam_ids = {c.id for c in layout.cameras if c.ok}
    for base, recs in by_base.items():
        owner = base if base in cam_ids else ""
        first = recs[0]
        first_x = _top_light_center_x(first[1], first[2], first[3], first[4])
        if not owner:
            owner = _camera_under_light(layout, items, first_x, _top_light_half_x(first[1], first[3], first[4]))
        half_c = _owner_half_y(items, owner) if owner else 0.0
        n = len(recs)
        for i, (light, part, face_x, kx, theta) in enumerate(recs):
            half_l = _top_light_half_y(part, kx, theta)
            span = 2.0 * half_l
            if half_c <= 0.0:
                y = 0.0
            elif n == 1:
                y = half_c + half_l + PLAN_GAP
            else:
                side = -1.0 if i % 2 == 0 else 1.0
                row = i // 2
                y = side * (half_c + half_l + PLAN_GAP + row * (span + PLAN_GAP))
            if light.spec.y_mm is not None:
                # 平面図の奥行き 0 は正面図の面。WD 地点も奥行き 0 なので、Y はそのまま使う。
                y = float(light.spec.y_mm)
            x = _top_light_center_x(part, face_x, kx, theta)
            placed.append((light, part, x, y, kx, theta))
    order = {id(rec[0]): i for i, rec in enumerate(pending)}
    placed.sort(key=lambda rec: order[id(rec[0])])
    return placed


def _top_light_center_x(part: Part, face_x: float, kx: float, theta: float) -> float:
    """回したあとも、発光面の左右が face_x に来る図の中心 x。目印がなければ図の中心を face_x にする。"""
    if not part.has(LIGHT):
        return face_x
    mark = part.marks[LIGHT]
    mx = (mark.px - part.w / 2.0) * kx
    my = mark.py - part.h / 2.0
    rx, _ry = rot(mx, my, theta)
    return face_x - rx


def _top_light_half_x(part: Part, kx: float, theta: float) -> float:
    hw, hh = part.w * kx / 2.0, part.h / 2.0
    return max(abs(rot(sx * hw, sy * hh, theta)[0]) for sx in (-1.0, 1.0) for sy in (-1.0, 1.0))


def _top_light_half_y(part: Part, kx: float, theta: float) -> float:
    if abs(theta) < 1e-9:
        return part.h / 2.0
    hw, hh = part.w * kx / 2.0, part.h / 2.0
    return max(abs(rot(sx * hw, sy * hh, theta)[1]) for sx in (-1.0, 1.0) for sy in (-1.0, 1.0))


def _camera_under_light(layout: StageLayout, items: list[TopItem], x: float, half_w: float) -> str:
    """ワーク基準などでカメラ ID が無い照明が、どのカメラの上に乗るか。"""
    best, best_d = "", 1e30
    for c in layout.cameras:
        if not c.ok:
            continue
        half_c = _owner_half_y(items, c.id) or 12.0
        d = abs(x - c.rear[0])
        if d <= half_c + half_w + PLAN_GAP and d < best_d:
            best, best_d = c.id, d
    return best


def top_bounds(items: list[TopItem]) -> tuple[float, float, float, float]:
    """(x0, x1, y0, y1)。図の見える範囲。"""
    if not items:
        return 0.0, 0.0, 0.0, 0.0
    x0, x1, y0, y1 = 1e30, -1e30, 1e30, -1e30
    for it in items:
        a, b, c, d = it.bounds()
        x0, x1, y0, y1 = min(x0, a), max(x1, b), min(y0, c), max(y1, d)
    return x0, x1, y0, y1


def top_bbox(items: list[TopItem]) -> tuple[float, float, float]:
    """(x0, x1, 全高さ)。高さは y = 0 を中心に対称。"""
    x0, x1, hm = 1e30, -1e30, 0.0
    for it in items:
        a, b, ym = it.extent()
        x0, x1, hm = min(x0, a), max(x1, b), max(hm, 2 * ym)
    if x0 > x1:
        return 0.0, 0.0, 0.0
    return x0, x1, hm


def top_summary(layout: StageLayout) -> list[str]:
    lines = []
    for c in layout.cameras:
        if c.ok:
            if is_tilted_for_top(c):
                how = f"  (光軸方向 ×{abs(c.axis[0]):.2f})"
            elif c.axis[1] < 0:
                how = "  (下から上向き: ワークの下)"
            else:
                how = "  (背面図+レンズ円)"
            lines.append(f"{c.id}: 背面中心 x={c.rear[0]:.1f}mm 高さ {-c.rear[1]:.1f}mm / レンズ先端 x={c.tip[0]:.1f}mm "
                         f"高さ {-c.tip[1]:.1f}mm{how}")
    for l in layout.lights:
        if l.ok:
            lines.append(f"{l.id}: 発光面中心 x={l.face[0]:.1f}mm 高さ {-l.face[1]:.1f}mm  (平面図の照明 横×{abs(l.emit_dir[1]):.2f})")
    return lines
