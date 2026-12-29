"""機器リスト xlsm から、レイアウト仕様の初期値を作る。

読むシート:
  「PPT機器リスト」  見出し行(カテゴリ・品名・型式・ST1・ST2…・合計)と、その下の行のカメラ ID(Cam1-1 など)。
                    1 列 = カメラ 1 台。その列に数量のあるカメラ・レンズ・カメラケーブル・照明をそのカメラに付ける。
                    ステージは、見出し行の結合セル(ST1、ST2…)から決める。
  「Master(レンズ)」 型式と WD。図面に WD がないときの予備(wd_catalog_mm)。品名の「WD=111」も予備に使う。
角度・距離などは空欄(None = 自動)のまま。画面で入力して上書きする。
"""

from __future__ import annotations

import re
import unicodedata
from pathlib import Path

from .library import PartLibrary
from .model import Camera, LayoutSpec, Light, Stage

LIST_SHEET = "PPT機器リスト"
LENS_MASTER_SHEET = "Master(レンズ)"
_CAM_ID = re.compile(r"^Cam\d+-\d+$", re.I)
_STAGE = re.compile(r"^ST\s*\d+$", re.I)
_WD_IN_NAME = re.compile(r"WD\s*[=＝:：]\s*([0-9]+(?:\.[0-9]+)?)", re.I)


def _t(v) -> str:
    if v is None:
        return ""
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    return unicodedata.normalize("NFKC", str(v)).strip()


def _qty(v) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        t = _t(v)
        return 1.0 if t and t not in ("0", "-", "ー") and re.match(r"^\d", t) else 0.0


def light_kind(name: str) -> str:
    """品名から照明の種類: 面照明/バックライト → backlight、それ以外(同軸含む) → front。"""
    n = _t(name)
    if "面照明" in n or "バックライト" in n or "backlight" in n.lower():
        return "backlight"
    return "front"


def _sheet(wb, name: str):
    want = _t(name).replace(" ", "")
    for ws_name in wb.sheetnames:
        if _t(ws_name).replace(" ", "") == want:
            return wb[ws_name]
    return None


def read_lens_wd(wb) -> dict[str, float]:
    ws = _sheet(wb, LENS_MASTER_SHEET)
    out: dict[str, float] = {}
    if ws is None:
        return out
    rows = ws.iter_rows(values_only=True)
    header = next(rows, None)
    if not header:
        return out
    names = [_t(h) for h in header]
    try:
        im, iw = names.index("型式"), names.index("WD")
    except ValueError:
        return out
    for r in rows:
        if r is None or len(r) <= max(im, iw):
            continue
        model, wd = _t(r[im]), r[iw]
        if model and isinstance(wd, (int, float)) and wd > 0:
            out.setdefault(model, float(wd))
    return out


def read_equipment_columns(wb) -> tuple[list[dict], list[str]]:
    """「PPT機器リスト」をカメラの列ごとにまとめる。戻り値 = ([{id, stage, rows: [(カテゴリ, 品名, 型式)]}], 注記)。"""
    ws = _sheet(wb, LIST_SHEET)
    if ws is None:
        raise ValueError(f"機器リストにシート「{LIST_SHEET}」がありません")
    grid = [list(r) for r in ws.iter_rows(values_only=True)]
    notes: list[str] = []
    hr = next((i for i, r in enumerate(grid) if "カテゴリ" in [_t(v) for v in r] and "型式" in [_t(v) for v in r]), None)
    if hr is None or hr + 1 >= len(grid):
        raise ValueError(f"「{LIST_SHEET}」に見出し行(カテゴリ・型式)がありません")
    head = [_t(v) for v in grid[hr]]
    sub = [_t(v) for v in grid[hr + 1]]
    ic, iname, imodel = head.index("カテゴリ"), head.index("品名") if "品名" in head else None, head.index("型式")
    cols: list[dict] = []
    stage = ""
    for j in range(len(head)):
        h = head[j] if j < len(head) else ""
        if h == "合計":
            break
        if _STAGE.match(h):
            stage = h.replace(" ", "").upper()
        cid = sub[j] if j < len(sub) else ""
        if _CAM_ID.match(cid):
            cols.append({"id": cid, "stage": stage or "ST1", "col": j, "rows": []})
    if not cols:
        raise ValueError(f"「{LIST_SHEET}」にカメラ ID(Cam1-1 など)の列がありません")
    for r in grid[hr + 2:]:
        cat = _t(r[ic]) if ic < len(r) else ""
        model = _t(r[imodel]) if imodel < len(r) else ""
        name = _t(r[iname]) if iname is not None and iname < len(r) else ""
        if not cat or not model:
            continue
        for c in cols:
            q = _qty(r[c["col"]]) if c["col"] < len(r) else 0
            if q > 0:
                c["rows"].append((cat, name, model, q))
    return cols, notes


def read_layout_spec(xlsm_path: str | Path, svg_root: str | Path | None = None) -> LayoutSpec:
    """xlsm から仕様の初期値を作る。svg_root があれば、型式を図形の名前に合わせる(DWHV → WHV など)。"""
    import openpyxl

    path = Path(xlsm_path)
    if not path.is_file():
        raise ValueError(f"機器リストの xlsm が見つかりません: {path}")
    wb = openpyxl.load_workbook(str(path), read_only=True, data_only=True, keep_vba=False)
    try:
        cols, notes = read_equipment_columns(wb)
        lens_wd = read_lens_wd(wb)
    finally:
        wb.close()
    lib = PartLibrary(svg_root) if svg_root else None
    cameras: list[Camera] = []
    lights: list[Light] = []
    stages: list[Stage] = []
    for c in cols:
        if not any(s.name == c["stage"] for s in stages):
            stages.append(Stage(name=c["stage"]))
        cam_rows = [r for r in c["rows"] if r[0] == "カメラ"]
        lens_rows = [r for r in c["rows"] if r[0] == "レンズ"]
        cable_rows = [r for r in c["rows"] if r[0] == "カメラケーブル"]
        light_rows = [r for r in c["rows"] if r[0] == "照明"]
        if not cam_rows:
            notes.append(f"{c['id']}: カメラの行がないため省略")
            continue
        flags: list[str] = []
        cam_model, lens_model = cam_rows[0][2], lens_rows[0][2] if lens_rows else ""
        if len(cam_rows) > 1:
            flags.append(f"カメラが {len(cam_rows)} 行あるため先頭の {cam_model} を使用")
        if len(lens_rows) > 1:
            flags.append(f"レンズが {len(lens_rows)} 行あるため先頭の {lens_model} を使用")
        if lib:
            for cat, key in (("camera", "cam"), ("lens", "lens")):
                m = cam_model if key == "cam" else lens_model
                res = lib.resolve(m, cat)
                if res.note:
                    flags.append(res.note)
                if res.model:
                    if key == "cam":
                        cam_model = res.model
                    else:
                        lens_model = res.model
        wd_cat = lens_wd.get(lens_rows[0][2]) if lens_rows else None
        if wd_cat is None and lens_rows:
            m = _WD_IN_NAME.search(lens_rows[0][1])
            if m:
                wd_cat = float(m.group(1))
        cameras.append(Camera(id=c["id"], stage=c["stage"], camera_model=cam_model, lens_model=lens_model,
                              cable_model=None, table_cable_model=cable_rows[0][2] if cable_rows else None,
                              wd_catalog_mm=wd_cat, flags=flags))
        for k, (_, name, model, q) in enumerate(light_rows, 1):
            lf: list[str] = []
            mdl = model
            if lib:
                res = lib.resolve(model, "light")
                if res.note:
                    lf.append(res.note)
                if res.model:
                    mdl = res.model
            if q > 1:
                lf.append(f"数量 {q:g} のうち 1 台だけ配置")
            lights.append(Light(id=f"{c['id']}_L{k}", stage=c["stage"], model=mdl, base=c["id"], kind=light_kind(name),
                                table_model=model, name=name, flags=lf))
    for stage in stages:
        if sum(1 for cam in cameras if cam.stage == stage.name) >= 5:
            stage.pattern = "自由配置"
    spec = LayoutSpec(stages=stages, cameras=cameras, lights=lights, svg_root=str(svg_root) if svg_root else None)
    spec.reader_notes = notes  # type: ignore[attr-defined]  (保存しない。読み込み時の注意)
    spec.validate()
    return spec
