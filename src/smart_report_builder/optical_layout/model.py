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
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1

PATTERNS = ("並列", "対向(上下)", "対向(左右)", "直角", "V字")
VIEWS = ("front", "top")
LIGHT_KINDS = ("coaxial", "backlight", "other")
BASE_WORK = "ワーク"

_PATTERN_ALIASES = {
    "並列": "並列", "横並び": "並列", "並び": "並列", "PARALLEL": "並列", "": "並列",
    "対向": "対向(上下)", "対向(上下)": "対向(上下)", "上下対向": "対向(上下)", "対向上下": "対向(上下)",
    "向かい合わせ": "対向(上下)", "OPPOSED": "対向(上下)", "OPPOSED-UD": "対向(上下)",
    "対向(左右)": "対向(左右)", "左右対向": "対向(左右)", "対向左右": "対向(左右)", "OPPOSED-LR": "対向(左右)",
    "直角": "直角", "上と横": "直角", "RIGHT": "直角", "RIGHT-ANGLE": "直角",
    "V字": "V字", "V": "V字", "V字型": "V字",
}


class SpecError(ValueError):
    """仕様の値が正しくない。メッセージはそのまま画面に出せる日本語。"""


def normalize_pattern(text: str | None) -> str:
    """配置パターン名を正規化する。不明なら SpecError。"""
    raw = (text or "").strip()
    key = _narrow(raw).upper().replace(" ", "")
    for alias, name in _PATTERN_ALIASES.items():
        if key == _narrow(alias).upper():
            return name
    raise SpecError(f"配置パターン「{raw}」は使えません(並列/対向(上下)/対向(左右)/直角/V字)")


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
    flags: list[str] = field(default_factory=list)


@dataclass
class Light:
    id: str
    stage: str
    model: str
    base: str = BASE_WORK                 # 基準のカメラ id、または "ワーク"
    fig: int = 1
    kind: str = "other"                   # coaxial(同軸) / backlight(面照明=透過) / other
    distance_mm: float | None = None      # None = 種類ごとの既定
    angle_deg: float | None = None        # None = coaxial/other 0°, backlight 180°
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


@dataclass
class LayoutSpec:
    stages: list[Stage]
    cameras: list[Camera]
    lights: list[Light] = field(default_factory=list)
    svg_root: str | None = None
    work_width_mm: float = 60.0
    scale: float | None = None            # 1mm = scale pt。None = 範囲に合わせて自動(最大 1)
    show_settings: bool = True            # スライドに設定一覧(型式・角度・WD)を書く
    schema_version: int = SCHEMA_VERSION

    # ---- JSON ----
    def to_dict(self) -> dict[str, Any]:
        return asdict(self)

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
            try:
                stage.pattern = normalize_pattern(stage.pattern)
            except SpecError as exc:
                errors.append(f"{stage.name}: {exc}")
            stage.params = [float(v) for v in stage.params]
            bad = [v for v in stage.views if v not in VIEWS]
            if bad or not stage.views:
                errors.append(f"{stage.name}: views は front / top から選んでください({stage.views})")
            if stage.pattern == "並列" and stage.params and stage.params[0] <= 0:
                errors.append(f"{stage.name}: 並列の間隔は正の数にしてください")
            if stage.area_pt is not None and (len(stage.area_pt) != 4 or min(stage.area_pt[2:]) <= 0):
                errors.append(f"{stage.name}: area_pt は [left, top, width, height] で指定してください")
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
        light_ids = [l.id for l in self.lights]
        if len(set(light_ids)) != len(light_ids):
            errors.append("照明 id が重複しています")
        for light in self.lights:
            if light.stage not in names:
                errors.append(f"{light.id}: ステージ「{light.stage}」がありません")
            if light.base != BASE_WORK and light.base not in cam_ids:
                errors.append(f"{light.id}: 基準「{light.base}」はカメラ id か「ワーク」にしてください")
            if light.kind not in LIGHT_KINDS:
                errors.append(f"{light.id}: kind は coaxial / backlight / other です")
            if light.distance_mm is not None and light.distance_mm < 0:
                errors.append(f"{light.id}: 距離は 0 以上にしてください")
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
                    "flags": {"type": "array", "items": {"type": "string"}},
                }}},
            "lights": {"type": "array", "items": {
                "type": "object", "required": ["id", "stage", "model"],
                "properties": {
                    "id": {"type": "string"}, "stage": {"type": "string"}, "model": {"type": "string"},
                    "base": {"type": "string"}, "fig": {"type": "integer"},
                    "kind": {"enum": list(LIGHT_KINDS)},
                    "distance_mm": num_or_null, "angle_deg": num_or_null,
                    "table_model": {"type": ["string", "null"]}, "name": {"type": "string"},
                    "flags": {"type": "array", "items": {"type": "string"}},
                }}},
        },
    }
