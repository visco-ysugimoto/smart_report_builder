"""配置の計算(UI にも PowerPoint にも依存しない)。

座標: 正面図の面。原点 = ワーク点(ワーク上面の中心)、x = 右、y = 下(スライドと同じ向き)、単位 mm。
角度の正方向 = 時計回り(PowerPoint の回転と同じ)。
計算の規則は VBA 版 LayoutCore(BuildCamera / BuildLight / ApplyPattern)と同じ。
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from .library import CABLE, JOIN, LIGHT, TIP, Part, PartLibrary, seg_dist
from .model import BASE_WORK, Camera, LayoutSpec, Light, Stage

TOP_TILT_MIN = 10.0     # これ未満の傾きは平面図で「背面図 + レンズの円」
BACKLIGHT_DISTANCE = 20.0
MIN_FRONT_DISTANCE = 5.0


# ---------------------------------------------------------------- 基本の計算

def rot(x: float, y: float, deg: float) -> tuple[float, float]:
    t = math.radians(deg)
    return x * math.cos(t) - y * math.sin(t), x * math.sin(t) + y * math.cos(t)


def ang(x: float, y: float) -> float:
    return math.degrees(math.atan2(y, x))


def norm_deg(d: float) -> float:
    d = d % 360.0
    if d > 359.9999999:
        d = 0.0
    return d


def norm_signed(d: float) -> float:
    d = norm_deg(d)
    return d - 360.0 if d > 180 else d


@dataclass
class Placed:
    """置いた図。中心 (cx, cy) と回転 rot(度, 時計回り)。図の大きさは part.w × part.h。"""
    part: Part
    role: str            # カメラ / レンズ / ケーブル / 照明
    label: str           # カメラ id または照明 id
    cx: float = 0.0
    cy: float = 0.0
    rot: float = 0.0
    flip: bool = False       # 図の左右を反転してから rot する。180° の取り付けで使う

    @classmethod
    def new(cls, part: Part, role: str, label: str) -> "Placed":
        return cls(part, role, label, part.w / 2, part.h / 2, 0.0)

    def to_view(self, px: float, py: float) -> tuple[float, float]:
        lx, ly = px - self.part.w / 2, py - self.part.h / 2
        if self.flip:
            lx = -lx
        rx, ry = rot(lx, ly, self.rot)
        return self.cx + rx, self.cy + ry

    def mark(self, mi: int) -> tuple[float, float, float, float]:
        m = self.part.marks[mi]
        x, y = self.to_view(m.px, m.py)
        dx, dy = (-m.dx, m.dy) if self.flip else (m.dx, m.dy)
        dx, dy = rot(dx, dy, self.rot)
        return x, y, dx, dy

    def mirror_across(self, ox: float, oy: float, ax: float, ay: float) -> None:
        """光軸(原点 ox,oy、向き ax,ay)で図を反転する。目印の位置も反転後に合う。"""
        vx, vy = self.cx - ox, self.cy - oy
        dot = vx * ax + vy * ay
        self.cx = ox + 2 * dot * ax - vx
        self.cy = oy + 2 * dot * ay - vy
        ux, uy = rot(1.0, 0.0, self.rot)
        udot = ux * ax + uy * ay
        mx, my = 2 * udot * ax - ux, 2 * udot * ay - uy
        self.rot = norm_deg(ang(-mx, -my) - ang(1.0, 0.0))
        self.flip = not self.flip

    def align(self, mi: int, tx: float, ty: float, tdx: float, tdy: float) -> None:
        """目印 mi の位置を (tx, ty) に、向きを (tdx, tdy) に合わせる。"""
        m = self.part.marks[mi]
        r = norm_deg(ang(tdx, tdy) - ang(m.dx, m.dy))
        rx, ry = rot(m.px - self.part.w / 2, m.py - self.part.h / 2, r)
        self.rot, self.cx, self.cy = r, tx - rx, ty - ry

    def transform(self, deg: float, offx: float, offy: float) -> None:
        nx, ny = rot(self.cx, self.cy, deg)
        self.cx, self.cy = nx + offx, ny + offy
        self.rot = norm_deg(self.rot + deg)

    def local(self, mi: int, u: float, v: float) -> tuple[float, float]:
        """目印 mi を原点、u = 三角の向き、v = その左手 の点を正面図の座標へ。"""
        m = self.part.marks[mi]
        return self.to_view(m.px + u * m.dx - v * m.dy, m.py + u * m.dy + v * m.dx)

    def corners(self) -> list[tuple[float, float]]:
        w, h = self.part.w, self.part.h
        return [self.to_view(x, y) for x, y in ((0, 0), (w, 0), (0, h), (w, h))]


@dataclass
class CameraResult:
    spec: Camera
    ok: bool = False
    message: str = ""
    tilt: float = 0.0
    offset_x: float = 0.0
    azimuth: float | None = None
    offset_y: float = 0.0
    wd_used: float = 0.0
    wd_source: str = ""
    camera: Placed | None = None
    lens: Placed | None = None
    cable: Placed | None = None
    cable_model: str = ""
    tip: tuple[float, float] = (0.0, 0.0)
    axis: tuple[float, float] = (0.0, 1.0)
    focus: tuple[float, float] = (0.0, 0.0)
    join: tuple[float, float] = (0.0, 0.0)
    rear: tuple[float, float] = (0.0, 0.0)
    has_tip: bool = False
    flags: list[str] = field(default_factory=list)

    @property
    def id(self) -> str:
        return self.spec.id


@dataclass
class LightResult:
    spec: Light
    ok: bool = False
    message: str = ""
    distance: float = 0.0
    angle: float = 0.0
    base: str = BASE_WORK
    placed: Placed | None = None
    face: tuple[float, float] = (0.0, 0.0)
    focus: tuple[float, float] = (0.0, 0.0)
    emit_dir: tuple[float, float] = (0.0, 1.0)   # 発光の向き(三角の向き)
    flags: list[str] = field(default_factory=list)
    distance_source: str = ""                    # LWD の出どころ: "入力" / "既定:<規則>"

    @property
    def lwd(self) -> float:
        """LWD(照明の発光面 → ワーク上の基準点 = カメラのピント面中心、光の向きに沿った距離 mm)。= distance。"""
        return self.distance

    @property
    def id(self) -> str:
        return self.spec.id


@dataclass
class CheckRow:
    """検証値(すべて mm / 度)。ずれは 0 になるのが正しい。"""
    id: str
    join_error: float | None = None
    focus_error: float | None = None
    actual_tilt: float | None = None
    cable_error: float | None = None
    light_distance: float | None = None
    light_face_error: float | None = None
    light_aim: float | None = None     # 照射の向きとピント面への向きの内積(1 が正しい)


@dataclass
class StageLayout:
    stage: Stage
    cameras: list[CameraResult]
    lights: list[LightResult]
    placed: list[Placed]
    work_width: float
    note: str
    notes: list[str]
    checks: list[CheckRow]

    def camera(self, cam_id: str) -> CameraResult | None:
        return next((c for c in self.cameras if c.id == cam_id), None)


# ---------------------------------------------------------------- 配置パターン

def _cam_span(lib: PartLibrary, cam: Camera, lights: list[Light]) -> float:
    """並列の間隔用の幅: カメラの幅・レンズ外径・そのカメラ基準の照明の図の幅の最大。"""
    w = 0.0
    pc = lib.part(cam.camera_model, lib.side_fig(cam.camera_model, cam.camera_fig, cam.orientation))
    if pc:
        w = pc.r_pos + pc.r_neg
    pl = lib.part(cam.lens_model, 1)
    if pl:
        w = max(w, 2 * pl.r_pos, 2 * pl.r_neg)
    for light in lights:
        if light.base == cam.id:
            p = lib.part(light.model, light.fig)
            if p:
                w = max(w, p.w)
    return w


def _top_azimuths(pattern: str, count: int) -> list[float]:
    if pattern == "T字(上面)":
        return [180.0, -90.0, 90.0]
    if pattern == "Y字(上面)":
        return [0.0, 120.0, 240.0]
    if pattern == "X字(上面)":
        return [0.0, 90.0, 180.0, 270.0]
    if pattern == "X字斜め(上面)":
        return [45.0, 135.0, 225.0, 315.0]
    return [i * (360.0 / max(count, 1)) for i in range(count)]


def camera_azimuth(stage: Stage, cam: Camera, index: int, count: int) -> float | None:
    """上面配置の方位。側面配置では None。"""
    from .model import is_top_pattern

    if cam.azimuth_deg is not None:
        return float(cam.azimuth_deg)
    if not is_top_pattern(stage.pattern):
        return None
    azimuths = list(stage.params) or _top_azimuths(stage.pattern, count)
    if index < len(azimuths):
        return float(azimuths[index])
    return float(azimuths[-1]) if azimuths else 0.0


def apply_pattern(lib: PartLibrary, stage: Stage, cams: list[Camera], lights: list[Light],
                  notes: list[str]) -> tuple[dict[str, tuple[float, float, str]], str]:
    """角度・位置X が空欄のカメラに、ステージの配置パターンで値を決める。
    戻り値 = {カメラ id: (角度, 位置X, 印)} と、スライドに書く配置の説明。"""
    out: dict[str, tuple[float, float, str]] = {}
    for cam in cams:
        if cam.tilt_deg is not None or cam.offset_x_mm is not None:
            out[cam.id] = (cam.tilt_deg or 0.0, cam.offset_x_mm or 0.0, "")
    free = [c for c in cams if c.tilt_deg is None and c.offset_x_mm is None]
    pat = stage.pattern
    note = f"配置: {pat}"
    n = len(free)
    if n == 0:
        return out, note + "(全カメラの角度・位置は個別の入力値)"
    if pat in ("T字(上面)", "Y字(上面)", "X字(上面)", "X字斜め(上面)", "自由配置(上面)"):
        azimuths = list(stage.params) or _top_azimuths(pat, n)
        parts = []
        for k, cam in enumerate(free, 1):
            az = azimuths[k - 1] if k <= len(azimuths) else azimuths[-1]
            if cam.azimuth_deg is not None:
                az = float(cam.azimuth_deg)
            # 側面図を足したときは、代表として水平の 1 方向を描く。
            out[cam.id] = (90.0, 0.0, f"方位=配置({pat})")
            parts.append(f"{cam.id} {az:g}°")
        if pat == "自由配置(上面)":
            return out, note + " (" + ", ".join(parts) + ") / 上面の自由配置。既定は円周に等間隔、光軸はワーク中心へ向ける"
        return out, note + " (" + ", ".join(parts) + ") / 上面配置。光軸はワーク中心へ向ける"
    if pat == "並列":
        sp = stage.params[0] if stage.params else 0.0
        if sp <= 0:
            sp = max(_cam_span(lib, c, lights) for c in free) + 20
            note += f" 間隔 {sp:.1f}mm(自動 = 最大幅+20)"
        else:
            note += f" 間隔 {sp:.1f}mm"
        for k, cam in enumerate(free, 1):
            out[cam.id] = (0.0, (k - (n + 1) / 2) * sp, "角度・位置X=配置(並列)")
        return out, note + " / 全カメラ真下(0°)を左右に並べる"
    angles = list(stage.params)
    if not angles:
        if pat == "対向(上下)":
            angles = [0.0, 180.0]
        elif pat == "対向(左右)":
            angles = [-90.0, 90.0]
        elif pat == "直角":
            angles = [0.0, 90.0]
        elif pat == "V字":
            angles = [0.0, 30.0] if n <= 2 else [(j - (n + 1) / 2) * 30 for j in range(1, n + 1)]
        elif pat == "T字(側面)":
            angles = [0.0, -90.0, 90.0]
        elif pat == "Y字(側面)":
            # 上下方向の Y。上の 1 台と、下側の左右。角度は params で変えられる。
            angles = [0.0, 135.0, -135.0]
        elif pat == "X字(側面)":
            angles = [0.0, 90.0, 180.0, -90.0]
        elif pat == "X字斜め(側面)":
            angles = [45.0, 135.0, -135.0, -45.0]
        elif pat == "自由配置":
            angles = [0.0] * n
    parts = []
    span = 0.0
    if pat == "自由配置" and n > 1:
        if lib is not None:
            span = max(_cam_span(lib, c, lights) for c in free) + 20.0
        else:
            span = 80.0
        note += f" 間隔 {span:.1f}mm(自動 = 最大幅+20)"
    for k, cam in enumerate(free, 1):
        if k <= len(angles):
            a = angles[k - 1]
        else:
            a = angles[-1]
            notes.append(f"ステージ {stage.name}: 配置 {pat} の角度が足りないため {cam.id} は {a:g}°")
        offx = (k - (n + 1) / 2) * span if pat == "自由配置" else 0.0
        out[cam.id] = (a, offx, f"角度=配置({pat})")
        parts.append(f"{cam.id} {a:+.1f}°" if a else f"{cam.id} 0.0°")
    if pat == "自由配置":
        return out, note + " (" + ", ".join(parts) + ") / 真下向きで左右に離して並べる"
    return out, note + " (" + ", ".join(parts) + ") / 全カメラのピント面中心 = ワーク点"


# ---------------------------------------------------------------- 組み立て

def _wd_for(cam: Camera, lens: Part | None) -> tuple[float, str]:
    if cam.wd_mm and cam.wd_mm > 0:
        return float(cam.wd_mm), "入力"
    if lens and lens.std_wd > 0:
        return lens.std_wd, "レンズ図"
    if cam.wd_catalog_mm and cam.wd_catalog_mm > 0:
        return float(cam.wd_catalog_mm), "Master(レンズ)"
    return 0.0, ""


def build_camera(lib: PartLibrary, cam: Camera, tilt: float, offx: float, placed: list[Placed],
                 notes: list[str]) -> CameraResult:
    res = CameraResult(cam, tilt=tilt, offset_x=offx)
    fig = lib.side_fig(cam.camera_model, cam.camera_fig, cam.orientation)
    pc = lib.part(cam.camera_model, fig)
    if pc is None:
        res.message = f"{cam.id}: カメラ図がありません ({cam.camera_model}_{fig})"
        notes.append(res.message)
        return res
    if not pc.has(JOIN):
        res.message = f"{cam.id}: カメラ図に結合の目印(マゼンタ)がありません"
        notes.append(res.message)
        return res
    pl = lib.part(cam.lens_model, 1)
    if pl is None:
        res.message = f"{cam.id}: レンズ図がありません ({cam.lens_model}_1)"
        notes.append(res.message)
        return res
    if not pl.has(JOIN):
        res.message = f"{cam.id}: レンズ図に結合の目印(マゼンタ)がありません"
        notes.append(res.message)
        return res
    kc, kl = Placed.new(pc, "カメラ", cam.id), Placed.new(pl, "レンズ", cam.id)
    # 1) レンズをカメラに結合(目印の三角を向かい合わせる)
    cpx, cpy, cdx, cdy = kc.mark(JOIN)
    kl.align(JOIN, cpx, cpy, -cdx, -cdy)
    # 2) 光軸 = レンズ先端の目印(TIP)。ないときは本体の外形から先端を決める
    res.has_tip = pl.has(TIP)
    if res.has_tip:
        tx, ty, ax, ay = kl.mark(TIP)
    else:
        ax, ay = cdx, cdy
        length = 0.0
        if pl.ax_mark == JOIN and pl.u_min < 0:
            length = -pl.u_min
        else:
            for sx, sy in kl.corners():
                length = max(length, (sx - cpx) * ax + (sy - cpy) * ay)
        tx, ty = cpx + ax * length, cpy + ay * length
        notes.append(f"{cam.id}: レンズ {cam.lens_model} に先端の目印(TIP)がないため、本体の外形から先端を推定")
    wd, src = _wd_for(cam, pl)
    if wd <= 0:
        res.message = f"{cam.id}: WD が未入力で、レンズ図にも Master(レンズ) にもありません"
        notes.append(res.message)
        return res
    res.wd_used, res.wd_source = wd, src
    # 3) ケーブル(オレンジの目印)
    cable_model = cam.cable_model if cam.cable_model is not None else lib.cable_for(cam.camera_model)
    kb = None
    if cable_model:
        figs = lib.cable_figs(cable_model, cam.orientation)
        pb = None
        for model, fig in figs:
            p = lib.part(model, fig)
            if p is not None and p.has(CABLE):
                pb = p
                break
        if pb is None:
            pb = lib.part(cable_model, 1)
        if len(figs) > 1 and pb is not None and pb is not lib.part(*figs[0]):
            notes.append(f"{cam.id}: 向き 90° 用のケーブル図がないため通常の図を使用 ({figs[0][0]}_{figs[0][1]})")
        if pb is None:
            notes.append(f"{cam.id}: ケーブル図がありません ({cable_model}_1)")
        elif pc.has(CABLE) and pb.has(CABLE):
            kb = Placed.new(pb, "ケーブル", cam.id)
            kx, ky, kdx, kdy = kc.mark(CABLE)
            kb.align(CABLE, kx, ky, -kdx, -kdy)
            res.cable_model = cable_model
        else:
            notes.append(f"{cam.id}: ケーブルの目印(オレンジ)がないため、ケーブルは置きません")
    # 4) 全体を回して光軸を tilt に向け、ピント面中心を (offx, 0) に合わせる
    dx, dy = rot(0, 1, tilt)
    dr = norm_deg(ang(dx, dy) - ang(ax, ay))
    t2x, t2y = rot(tx, ty, dr)
    ox, oy = offx - dx * wd - t2x, 0 - dy * wd - t2y
    for k in (kc, kl, kb):
        if k is not None:
            k.transform(dr, ox, oy)
    if cam.orientation == 180:
        # 180° は光軸まわりの反転。図と目印を光軸で折り返し、ピント位置は動かさない。
        for k in (kc, kl, kb):
            if k is not None:
                k.mirror_across(offx, 0.0, dx, dy)
    if res.has_tip:
        x, y, adx, ady = kl.mark(TIP)
        res.tip, res.axis = (x, y), (adx, ady)
    else:
        res.tip, res.axis = (t2x + ox, t2y + oy), (dx, dy)
    res.focus = (res.tip[0] + res.axis[0] * wd, res.tip[1] + res.axis[1] * wd)
    jx, jy, _, _ = kc.mark(JOIN)
    res.join = (jx, jy)
    if pc.has(CABLE):
        rx, ry, _, _ = kc.mark(CABLE)
        res.rear = (rx, ry)
    else:
        length = 0.0
        for sx, sy in kc.corners():
            length = max(length, -((sx - jx) * res.axis[0] + (sy - jy) * res.axis[1]))
        res.rear = (jx - res.axis[0] * length, jy - res.axis[1] * length)
    res.camera, res.lens, res.cable = kc, kl, kb
    placed.extend(k for k in (kc, kl, kb) if k is not None)
    res.ok = True
    return res


def light_defaults(light: Light, part: Part | None, wd: float) -> tuple[float, float, list[str]]:
    """距離・角度が None の照明に既定値を決める(VBA 版の表読み込みと同じ規則)。"""
    flags: list[str] = []
    thick = -part.u_min if part else 0.0
    if light.kind == "backlight":
        dist, rule, default_angle = BACKLIGHT_DISTANCE, f"距離{BACKLIGHT_DISTANCE:g}", 180.0
    else:
        # フロント照明(旧 coaxial / other)。厚みがあるときは (WD-厚み)/2
        default_angle = 0.0
        if thick > 0 and wd > 0:
            dist = (wd - thick) / 2
            rule = "距離=(WD-厚み)/2"
            if dist < MIN_FRONT_DISTANCE:
                dist = MIN_FRONT_DISTANCE
                flags.append(f"WD {wd:.1f} に対して照明の厚み {thick:.1f} のため干渉の可能性")
        else:
            dist = wd / 2 if wd > 0 else 50.0
            rule = "距離=WD/2"
    if light.distance_mm is None:
        distance = round(dist + 1e-9, 1)
        flags.append(rule)
    else:
        distance = float(light.distance_mm)
    if light.angle_deg is None:
        angle = default_angle
        flags.append(f"角度{default_angle:g}" + ("(ワークの下=透過)" if default_angle == 180 else ""))
    else:
        angle = float(light.angle_deg)
    return distance, angle, flags


def light_xy_origin_point(origin: str, light: Light, cams: list[CameraResult]) -> tuple[float, float]:
    """照明 XY の原点。camera のときは基準カメラのピント面中心(WD 地点)。置けないときはワーク中心。"""
    if origin == "camera" and light.base != BASE_WORK:
        base = next((c for c in cams if c.id == light.base and c.ok), None)
        if base is not None:
            return base.focus
    return 0.0, 0.0


def build_light(lib: PartLibrary, light: Light, cams: list[CameraResult], placed: list[Placed],
                notes: list[str], xy_origin: str = "work") -> LightResult:
    res = LightResult(light, base=light.base)
    part = lib.part(light.model, light.fig)
    if part is None:
        res.message = f"{light.id}: 照明図がありません ({light.model}_{light.fig})"
        notes.append(res.message)
        return res
    if not part.has(LIGHT):
        res.message = f"{light.id}: 照明図に発光面の目印(緑)がありません"
        notes.append(res.message)
        return res
    fx, fy, upx, upy, wd = 0.0, 0.0, 0.0, -1.0, 0.0
    if light.base != BASE_WORK:
        base = next((c for c in cams if c.id == light.base and c.ok), None)
        if base is not None:
            fx, fy = base.focus
            upx, upy = -base.axis[0], -base.axis[1]
            wd = base.wd_used
        else:
            notes.append(f"{light.id}: 基準のカメラ {light.base} が置けないため、ワーク基準で置きます")
    res.distance, res.angle, res.flags = light_defaults(light, part, wd)
    res.distance_source = "入力" if light.distance_mm is not None else "既定:" + (res.flags[0] if res.flags else "")
    vx, vy = rot(upx, upy, res.angle)
    res.focus = (fx, fy)
    res.face = (fx + vx * res.distance, fy + vy * res.distance)
    k = Placed.new(part, "照明", light.id)
    k.align(LIGHT, res.face[0], res.face[1], -vx, -vy)
    _, _, ddx, ddy = k.mark(LIGHT)
    res.emit_dir = (ddx, ddy)
    if light.x_mm is not None or light.y_mm is not None:
        ox, oy = light_xy_origin_point(xy_origin, light, cams)
        face_x, face_y = res.face
        if light.x_mm is not None:
            face_x = ox + float(light.x_mm)
        if light.y_mm is not None:
            face_y = oy + float(light.y_mm)
        res.face = (face_x, face_y)
        # 位置だけ動かす。角度と LWD は入力値（または既定）のまま。
        k.align(LIGHT, face_x, face_y, -vx, -vy)
        _, _, ddx, ddy = k.mark(LIGHT)
        res.emit_dir = (ddx, ddy)
    res.placed = k
    placed.append(k)
    res.ok = True
    return res


def build_stage(lib: PartLibrary, spec: LayoutSpec, stage_name: str) -> StageLayout:
    """1 つのステージの配置を計算する(描画はしない)。"""
    stage = spec.stage(stage_name)
    cams = spec.cameras_of(stage_name)
    lights = spec.lights_of(stage_name)
    notes: list[str] = []
    from .model import MAX_CAMERAS_PER_STAGE

    if len(cams) > MAX_CAMERAS_PER_STAGE:
        notes.append(
            f"{stage.name}: カメラが {len(cams)} 台あります。推奨は {MAX_CAMERAS_PER_STAGE} 台までです"
        )
    values, note = apply_pattern(lib, stage, cams, lights, notes)
    placed: list[Placed] = []
    results: list[CameraResult] = []
    for cam in cams:
        tilt, offx, flag = values.get(cam.id, (0.0, 0.0, ""))
        res = build_camera(lib, cam, tilt, offx, placed, notes)
        index = cams.index(cam)
        res.azimuth = camera_azimuth(stage, cam, index, len(cams))
        res.offset_y = float(cam.offset_y_mm or 0.0)
        if cam.offset_x_mm is not None and res.azimuth is not None:
            res.offset_x = float(cam.offset_x_mm)
        if flag:
            res.flags.append(flag)
        if res.ok and res.wd_source and res.wd_source != "入力":
            res.flags.append(f"WD={res.wd_source} {res.wd_used:.1f}")
        results.append(res)
    origin = stage.light_xy_origin if stage.light_xy_origin in ("work", "camera") else "work"
    lres = [build_light(lib, light, results, placed, notes, origin) for light in lights]
    base_w = stage.work_width_mm or spec.work_width_mm
    mx = max((abs(c.offset_x) for c in results), default=0.0)
    work_w = base_w + 2 * mx if mx > 0 else base_w
    layout = StageLayout(stage, results, lres, placed, work_w, note, notes, [])
    layout.checks = check_layout(layout)
    notes.extend(interference_notes(layout))
    layout.notes = _unique(notes)
    return layout


def _unique(items: list[str]) -> list[str]:
    seen: list[str] = []
    for item in items:
        if item not in seen:
            seen.append(item)
    return seen


# ---------------------------------------------------------------- 検証と干渉

def check_layout(layout: StageLayout) -> list[CheckRow]:
    """置いた図の位置と回転から、目印の位置を計算し直して確かめる(VBA 版 CheckFront と同じ項目)。"""
    rows: list[CheckRow] = []
    for c in layout.cameras:
        if not c.ok:
            continue
        ax, ay, adx, ady = c.camera.mark(JOIN)
        bx, by, bdx, bdy = c.lens.mark(JOIN)
        row = CheckRow(c.id, join_error=math.hypot(ax - bx, ay - by))
        if c.lens.part.has(TIP):
            tx, ty, tdx, tdy = c.lens.mark(TIP)
            fx, fy = tx + tdx * c.wd_used, ty + tdy * c.wd_used
        else:
            tdx, tdy = -bdx, -bdy
            ln = -c.lens.part.u_min + c.wd_used
            fx, fy = bx + tdx * ln, by + tdy * ln
        row.focus_error = math.hypot(fx - c.offset_x, fy)
        row.actual_tilt = norm_signed(ang(tdx, tdy) - 90)
        if c.cable is not None:
            kx, ky, _, _ = c.camera.mark(CABLE)
            lx, ly, _, _ = c.cable.mark(CABLE)
            row.cable_error = math.hypot(kx - lx, ky - ly)
        rows.append(row)
    for l in layout.lights:
        if not l.ok:
            continue
        ex, ey, adx, ady = l.placed.mark(LIGHT)
        fx, fy = l.focus
        d = math.hypot(ex - fx, ey - fy)
        aim = (adx * (fx - ex) + ady * (fy - ey)) / d if d > 0 else 1.0
        rows.append(CheckRow(l.id, light_distance=d, light_face_error=math.hypot(ex - l.face[0], ey - l.face[1]),
                             light_aim=aim))
    return rows


def interference_notes(layout: StageLayout) -> list[str]:
    """干渉の目安: 照明の発光面や他カメラのレンズ先端が、別のカメラの光軸(レンズ先端〜ピント面)にかかっていないか。"""
    out: list[str] = []
    name = layout.stage.name
    for c2 in layout.cameras:
        if not c2.ok:
            continue
        for l in layout.lights:
            if l.ok and l.base != c2.id:
                d = seg_dist(*l.face, *c2.tip, *c2.focus)
                if d < l.placed.part.w / 2:
                    out.append(f"[{name}] 干渉の可能性: {l.id} が {c2.id} の光軸(レンズ先端〜ピント面)にかかっています({d:.1f}mm)")
        for c in layout.cameras:
            if c is not c2 and c.ok:
                d = seg_dist(*c.tip, *c2.tip, *c2.focus)
                if d < 20:
                    out.append(f"[{name}] 干渉の可能性: {c.id} のレンズ先端が {c2.id} の光軸の近く({d:.1f}mm)")
    return out


def is_tilted_for_top(c: CameraResult) -> bool:
    return abs(c.axis[0]) >= math.sin(math.radians(TOP_TILT_MIN))
