"""光学系レイアウトの入力仕様(optical_layout.json)。アプリの画面とコアの間の約束事。

単位はすべて mm と度。角度の決まり:
  カメラの角度 = 光軸の向き。0° = 真下を見る、+ = 画面上で時計回り、
  +90° = 右から水平に見る、-90° = 左から水平に見る、180° = 真下から上を見る。
  照明の角度 = 基準(カメラの光軸の逆向き、または基準=ワークなら真上)からの時計回りの角度。
  照明は常にピント面中心(基準=ワークならワーク点)を向く。

値が None の項目は「自動」。自動の決め方はコア(geometry)が持ち、結果の flags に記録する。
"""

from __future__ import annotations

import json
import math
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1

PATTERNS = (
    "並列", "対向(上下)", "対向(左右)", "直角", "V字",
    "T字(側面)", "T字(上面)",
    "Y字(側面)", "Y字(上面)",
    "X字(側面)", "X字(上面)",
    "X字斜め(側面)", "X字斜め(上面)",
    "自由配置", "自由配置(上面)",
)
TOP_PATTERNS = (
    "T字(上面)", "Y字(上面)", "X字(上面)", "X字斜め(上面)", "自由配置(上面)",
)
MAX_CAMERAS_PER_STAGE = 8
VIEWS = ("front", "top", "rear")
ORIENTATIONS = (0, 90, 180)
LIGHT_KINDS = ("front", "backlight")
LIGHT_XY_ORIGINS = ("work", "camera")
_LIGHT_KIND_ALIASES = {
    "front": "front", "フロント": "front", "frontlight": "front",
    "coaxial": "front", "同軸": "front", "other": "front", "その他": "front",
    "backlight": "backlight", "バックライト": "backlight", "面照明": "backlight",
}


def normalize_light_kind(kind: str | None) -> str:
    """照明種類を front / backlight に正規化する。不明なら SpecError。"""
    raw = (kind or "").strip()
    key = raw.lower() if raw.isascii() else raw
    mapped = _LIGHT_KIND_ALIASES.get(key) or _LIGHT_KIND_ALIASES.get(raw)
    if mapped:
        return mapped
    raise SpecError(f"照明の種類「{raw}」は使えません(フロント/バックライト)")
BASE_WORK = "ワーク"

_PATTERN_ALIASES = {
    "並列": "並列", "横並び": "並列", "並び": "並列", "PARALLEL": "並列", "": "並列",
    "対向": "対向(上下)", "対向(上下)": "対向(上下)", "上下対向": "対向(上下)", "対向上下": "対向(上下)",
    "向かい合わせ": "対向(上下)", "OPPOSED": "対向(上下)", "OPPOSED-UD": "対向(上下)",
    "対向(左右)": "対向(左右)", "左右対向": "対向(左右)", "対向左右": "対向(左右)", "OPPOSED-LR": "対向(左右)",
    "直角": "直角", "上と横": "直角", "RIGHT": "直角", "RIGHT-ANGLE": "直角",
    "V字": "V字", "V": "V字", "V字型": "V字",
    "T字(側面)": "T字(側面)", "T字側面": "T字(側面)",
    "T字(上面)": "T字(上面)", "T字上面": "T字(上面)",
    "Y字(側面)": "Y字(側面)", "Y字側面": "Y字(側面)",
    "Y字(上面)": "Y字(上面)", "Y字上面": "Y字(上面)",
    "X字(側面)": "X字(側面)", "X字側面": "X字(側面)", "十字(側面)": "X字(側面)",
    "X字(上面)": "X字(上面)", "X字上面": "X字(上面)", "十字(上面)": "X字(上面)",
    "X字斜め(側面)": "X字斜め(側面)", "X字斜め(上面)": "X字斜め(上面)",
    "自由配置": "自由配置", "自由配置(上面)": "自由配置(上面)",
}


def is_top_pattern(pattern: str | None) -> bool:
    return (pattern or "") in TOP_PATTERNS


class SpecError(ValueError):
    """仕様の値が正しくない。メッセージはそのまま画面に出せる日本語。"""


def normalize_pattern(text: str | None) -> str:
    """配置パターン名を正規化する。不明なら SpecError。"""
    raw = (text or "").strip()
    key = _narrow(raw).upper().replace(" ", "")
    for alias, name in _PATTERN_ALIASES.items():
        if key == _narrow(alias).upper():
            return name
    raise SpecError(
        "配置パターン「"
        + raw
        + "」は使えません("
        + "/".join(PATTERNS)
        + ")"
    )


def _narrow(text: str) -> str:
    table = {ord("（"): "(", ord("）"): ")", ord("　"): " ", ord("，"): ",", ord("－"): "-", ord("＋"): "+"}
    out = text.translate(table)
    return "".join(chr(ord(ch) - 0xFEE0) if "！" <= ch <= "～" else ch for ch in out)


@dataclass
class Camera:
    id: str
    stage: str
    camera_model: str
    lens_model: str
    camera_fig: int = 1
    cable_model: str | None = None        # 図形名(None = カメラ型式から自動、"" = ケーブルなし)
    table_cable_model: str | None = None  # 表に書かれたケーブルの型式(記録用)
    wd_mm: float | None = None            # None = レンズ図の WD → wd_catalog_mm の順
    wd_catalog_mm: float | None = None    # Master(レンズ) の WD(図面に WD がないときだけ使う)
    tilt_deg: float | None = None         # None = ステージの配置パターンが決める
    offset_x_mm: float | None = None      # ピント面中心の左右位置。None = パターンが決める
    azimuth_deg: float | None = None      # 上面配置の方位。0 = 手前、正 = 上から見て時計回り。None = パターン
    offset_y_mm: float | None = None      # 上面配置のピント面の奥行き。None = ワーク中心
    orientation: int = 0                  # 取り付け向き(光軸まわり)。0 = 通常、90 = 90° 回転、180 = 反転
    flags: list[str] = field(default_factory=list)


@dataclass
class Light:
    id: str
    stage: str
    model: str
    base: str = BASE_WORK                 # 基準のカメラ id、または "ワーク"
    fig: int = 1
    kind: str = "front"                   # front(フロント) / backlight(バックライト=透過)
    distance_mm: float | None = None      # None = 種類ごとの既定
    angle_deg: float | None = None        # None = front 0°, backlight 180°。側面図の角度
    x_mm: float | None = None             # 発光面の左右。None = LWD と角度から自動。原点はステージの light_xy_origin
    y_mm: float | None = None             # 側面図は発光面の上下(下+)、平面図は照明図中心の奥行き(下+)。None = 自動
    top_angle_deg: float | None = None    # 平面図の照明の向き。None = 今の上面図の向き(回転 0)。正は時計回り
    table_model: str | None = None        # 表に書かれた型式(記録用)
    name: str = ""                        # 品名(記録用)
    flags: list[str] = field(default_factory=list)


@dataclass
class Stage:
    name: str
    pattern: str = "並列"
    params: list[float] = field(default_factory=list)   # 並列 = [間隔mm]、それ以外 = [角度, 角度, ...]
    views: list[str] = field(default_factory=lambda: ["front"])
    work_width_mm: float | None = None
    slide_name: str | None = None         # 描く先のスライド名(p:cSld@name)。None = 自動で探す
    area_pt: list[float] | None = None    # 描く範囲 [left, top, width, height] (pt)。None = 自動
    light_xy_origin: str = "work"         # ステージの照明全体。work = ワーク中心、camera = 各照明の基準カメラの WD 地点


@dataclass
class LayoutSpec:
    stages: list[Stage]
    cameras: list[Camera]
    lights: list[Light] = field(default_factory=list)
    svg_root: str | None = None
    work_width_mm: float = 60.0
    scale: float | None = None            # 1mm = scale pt。None = 範囲に合わせて自動(最大 1)
    show_settings: bool = True            # スライドに設定一覧(機器 ID と型式のみ)を書く
    show_lwd: bool = True                 # 正面図に照明の LWD(lights[].distance_mm)の寸法線を描く
    show_wd: bool = True                  # 正面図にカメラの WD(レンズ先端 → ワーク)の寸法線を描く
    appearance: dict[str, Any] | None = None  # 寸法線色など(theme.LayoutTheme)。省略可
    schema_version: int = SCHEMA_VERSION

    # ---- JSON ----
    def to_dict(self) -> dict[str, Any]:
        data = asdict(self)
        if not data.get("appearance"):
            data.pop("appearance", None)
        return data

    def to_json(self) -> str:
        return json.dumps(self.to_dict(), ensure_ascii=False, indent=2)

    def save(self, path: str | Path) -> None:
        Path(path).write_text(self.to_json() + "\n", encoding="utf-8")

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> "LayoutSpec":
        if not isinstance(data, dict):
            raise SpecError("仕様は JSON のオブジェクトにしてください")
        version = data.get("schema_version", SCHEMA_VERSION)
        if version != SCHEMA_VERSION:
            raise SpecError(f"仕様の版 {version} には対応していません(対応: {SCHEMA_VERSION})")
        try:
            stages = [Stage(**_known(Stage, s)) for s in data.get("stages", [])]
            cameras = [Camera(**_known(Camera, c)) for c in data.get("cameras", [])]
            lights = [Light(**_known(Light, l)) for l in data.get("lights", [])]
        except TypeError as exc:
            raise SpecError(f"仕様の項目が足りません: {exc}") from exc
        spec = cls(
            stages=stages,
            cameras=cameras,
            lights=lights,
            svg_root=data.get("svg_root"),
            work_width_mm=float(data.get("work_width_mm", 60.0)),
            scale=data.get("scale"),
            show_settings=bool(data.get("show_settings", True)),
            show_lwd=bool(data.get("show_lwd", True)),
            show_wd=bool(data.get("show_wd", True)),
            appearance=data.get("appearance") if isinstance(data.get("appearance"), dict) else None,
        )
        spec.validate()
        return spec

    @classmethod
    def from_json(cls, text: str) -> "LayoutSpec":
        try:
            data = json.loads(text)
        except json.JSONDecodeError as exc:
            raise SpecError(f"仕様の JSON が読めません: {exc}") from exc
        return cls.from_dict(data)

    @classmethod
    def load(cls, path: str | Path) -> "LayoutSpec":
        return cls.from_json(Path(path).read_text(encoding="utf-8-sig"))

    # ---- 検査 ----
    def validate(self) -> None:
        """値の範囲と参照を調べ、パターン名などを正規化する。問題があれば SpecError。"""
        errors: list[str] = []
        names = [s.name for s in self.stages]
        if len(set(names)) != len(names):
            errors.append("ステージ名が重複しています")
        for stage in self.stages:
            count = len(self.cameras_of(stage.name))
            if count > MAX_CAMERAS_PER_STAGE:
                errors.append(
                    f"{stage.name}: カメラは {MAX_CAMERAS_PER_STAGE} 台までです({count} 台)"
                )
            try:
                stage.pattern = normalize_pattern(stage.pattern)
            except SpecError as exc:
                errors.append(f"{stage.name}: {exc}")
            stage.params = [float(v) for v in stage.params]
            bad = [v for v in stage.views if v not in VIEWS]
            if bad or not stage.views:
                errors.append(f"{stage.name}: views は front / top / rear から選んでください({stage.views})")
            if stage.pattern == "並列" and stage.params and stage.params[0] <= 0:
                errors.append(f"{stage.name}: 並列の間隔は正の数にしてください")
            if stage.area_pt is not None and (len(stage.area_pt) != 4 or min(stage.area_pt[2:]) <= 0):
                errors.append(f"{stage.name}: area_pt は [left, top, width, height] で指定してください")
            origin = (stage.light_xy_origin or "work").strip() or "work"
            if origin not in LIGHT_XY_ORIGINS:
                errors.append(f"{stage.name}: 照明 XY の基準は work か camera にしてください")
            else:
                stage.light_xy_origin = origin
        cam_ids = [c.id for c in self.cameras]
        if len(set(cam_ids)) != len(cam_ids):
            errors.append("カメラ id が重複しています")
        for cam in self.cameras:
            if cam.stage not in names:
                errors.append(f"{cam.id}: ステージ「{cam.stage}」がありません")
            if not cam.camera_model or not cam.lens_model:
                errors.append(f"{cam.id}: カメラとレンズの型式は必須です")
            if cam.wd_mm is not None and cam.wd_mm <= 0:
                errors.append(f"{cam.id}: WD は正の数にしてください")
            try:
                cam.orientation = int(cam.orientation or 0)
            except (TypeError, ValueError):
                cam.orientation = -1
            if cam.orientation not in ORIENTATIONS:
                errors.append(f"{cam.id}: 取り付け向きは 0、90、180 のいずれかにしてください")
        light_ids = [l.id for l in self.lights]
        if len(set(light_ids)) != len(light_ids):
            errors.append("照明 id が重複しています")
        for light in self.lights:
            if light.stage not in names:
                errors.append(f"{light.id}: ステージ「{light.stage}」がありません")
            if light.base != BASE_WORK and light.base not in cam_ids:
                errors.append(f"{light.id}: 基準「{light.base}」はカメラ id か「ワーク」にしてください")
            try:
                light.kind = normalize_light_kind(light.kind)
            except SpecError as exc:
                errors.append(f"{light.id}: {exc}")
            if light.distance_mm is not None and light.distance_mm < 0:
                errors.append(f"{light.id}: 距離は 0 以上にしてください")
            for attr, label in (("x_mm", "X"), ("y_mm", "Y"), ("top_angle_deg", "上面角度")):
                value = getattr(light, attr)
                if value is None:
                    continue
                try:
                    number = float(value)
                except (TypeError, ValueError):
                    errors.append(f"{light.id}: {label} は数値にしてください")
                    continue
                if not math.isfinite(number):
                    errors.append(f"{light.id}: {label} は有限の数にしてください")
                    continue
                setattr(light, attr, number)
        if self.work_width_mm <= 0:
            errors.append("ワーク幅は正の数にしてください")
        if self.scale is not None and self.scale <= 0:
            errors.append("縮尺は正の数にしてください")
        if errors:
            raise SpecError("\n".join(errors))

    # ---- 便利関数 ----
    def stage(self, name: str) -> Stage:
        for stage in self.stages:
            if stage.name == name:
                return stage
        raise SpecError(f"ステージ「{name}」がありません")

    def cameras_of(self, stage: str) -> list[Camera]:
        return [c for c in self.cameras if c.stage == stage]

    def lights_of(self, stage: str) -> list[Light]:
        return [l for l in self.lights if l.stage == stage]


def _known(cls, data: dict[str, Any]) -> dict[str, Any]:
    if not isinstance(data, dict):
        raise SpecError("仕様の要素はオブジェクトにしてください")
    names = set(cls.__dataclass_fields__)
    return {k: v for k, v in data.items() if k in names}


def json_schema() -> dict[str, Any]:
    """optical_layout.json の JSON Schema(画面側の入力チェックや文書用)。"""
    num_or_null = {"type": ["number", "null"]}
    return {
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "title": "optical_layout.json",
        "type": "object",
        "required": ["schema_version", "stages", "cameras"],
        "properties": {
            "schema_version": {"const": SCHEMA_VERSION},
            "svg_root": {"type": ["string", "null"]},
            "work_width_mm": {"type": "number", "exclusiveMinimum": 0},
            "scale": num_or_null,
            "show_settings": {"type": "boolean"},
            "show_lwd": {"type": "boolean", "default": True,
                         "description": "正面図に照明の LWD(発光面→ワーク上の基準点)の寸法線を描く。値は lights[].distance_mm"},
            "show_wd": {"type": "boolean", "default": True,
                        "description": "正面図にカメラの WD(レンズ先端→ワーク上のピント面中心)の寸法線「WD:152.6」を、"
                                       "カメラ・レンズの寸法の外側に描く。値は cameras[].wd_mm → レンズ図の WD → wd_catalog_mm"},
            "stages": {"type": "array", "items": {
                "type": "object", "required": ["name"],
                "properties": {
                    "name": {"type": "string"},
                    "pattern": {"enum": list(PATTERNS)},
                    "params": {"type": "array", "items": {"type": "number"}},
                    "views": {"type": "array", "items": {"enum": list(VIEWS)}, "minItems": 1},
                    "work_width_mm": num_or_null,
                    "slide_name": {"type": ["string", "null"]},
                    "area_pt": {"type": ["array", "null"], "items": {"type": "number"}, "minItems": 4, "maxItems": 4},
                    "light_xy_origin": {"enum": list(LIGHT_XY_ORIGINS), "default": "work",
                                        "description": "ステージ上の照明全体の XY 原点。work = ワーク中心、camera = 各照明の基準カメラの WD 地点。省略時は work"},
                }}},
            "cameras": {"type": "array", "items": {
                "type": "object", "required": ["id", "stage", "camera_model", "lens_model"],
                "properties": {
                    "id": {"type": "string"}, "stage": {"type": "string"},
                    "camera_model": {"type": "string"}, "camera_fig": {"type": "integer"},
                    "lens_model": {"type": "string"},
                    "cable_model": {"type": ["string", "null"]}, "table_cable_model": {"type": ["string", "null"]},
                    "wd_mm": num_or_null, "wd_catalog_mm": num_or_null,
                    "tilt_deg": num_or_null, "offset_x_mm": num_or_null,
                    "azimuth_deg": num_or_null, "offset_y_mm": num_or_null,
                    "orientation": {"enum": list(ORIENTATIONS), "default": 0,
                                    "description": "取り付け向き(光軸まわり)。0 = 通常、90 = 90° 回転(ケーブル図 2、背面図を 90° 回す)、180 = 反転(上下向きは左右反転、左右向きは上下反転。背面図は 180° 回す)"},
                    "flags": {"type": "array", "items": {"type": "string"}},
                }}},
            "lights": {"type": "array", "items": {
                "type": "object", "required": ["id", "stage", "model"],
                "properties": {
                    "id": {"type": "string"}, "stage": {"type": "string"}, "model": {"type": "string"},
                    "base": {"type": "string"}, "fig": {"type": "integer"},
                    "kind": {"enum": list(LIGHT_KINDS)},
                    "distance_mm": {"type": ["number", "null"], "minimum": 0,
                                    "description": "LWD = 発光面から基準点(カメラのピント面中心 = ワーク)までの mm。null = 種類ごとの既定"},
                    "angle_deg": {"type": ["number", "null"],
                                  "description": "側面図の照明角度。null = フロント 0°、バックライト 180°"},
                    "x_mm": {"type": ["number", "null"],
                             "description": "発光面の左右位置 mm。右+。原点は stages[].light_xy_origin。null = LWD と角度から自動"},
                    "y_mm": {"type": ["number", "null"],
                             "description": "側面図は発光面の上下 mm（下+）、平面図は照明図中心の奥行き mm（下+）。原点は stages[].light_xy_origin。null = 自動"},
                    "top_angle_deg": {"type": ["number", "null"],
                                      "description": "平面図の照明の向き。正は時計回り。null = 今の上面図の向き(回転 0)。側面図の angle_deg とは別"},
                    "table_model": {"type": ["string", "null"]}, "name": {"type": "string"},
                    "flags": {"type": "array", "items": {"type": "string"}},
                }}},
        },
    }
