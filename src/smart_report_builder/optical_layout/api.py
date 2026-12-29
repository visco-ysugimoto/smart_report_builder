"""アプリから呼ぶ入口。UI にも PowerPoint にも依存しない。

  read_layout_spec(xlsm, svg_root)            xlsm → 仕様の初期値(LayoutSpec)
  build_layout(spec, svg_root)                仕様 → ステージごとの確定配置(StageLayout)
  layout_to_dict(layouts)                     確定配置 → JSON にできる dict(画面のプレビュー・確認用)
  fill_layout_slides(pptx, spec, out, names)  評価レポートのカメラレイアウトのスライドに描く
  layout_preview(spec, stage, png, template)  1 ステージのプレビュー PNG と確定配置
"""

from __future__ import annotations

import os
import threading
from collections import OrderedDict
from copy import deepcopy
from dataclasses import dataclass, field
from pathlib import Path

from .geometry import StageLayout, build_stage, light_xy_origin_point
from .library import PartLibrary
from .model import LayoutSpec, SpecError
from .topview import top_items
from .render_pptx import (PREFIX, _SvgParts, move_portrait_template_samples, uses_portrait_right_angle, layout_region, right_angle_region, duplicate_slide, find_slide, layout_slides,
                          set_slide_c_name, set_stage_title, slide_c_name, slide_with_group, stage_number, unique_layout_name,
                          write_scene)
from .scene import Scene, build_scene
from .spec_reader import read_layout_spec
from .theme import LayoutTheme

SVG_ROOT_ENV = "OPTICAL_LAYOUT_SVG_ROOT"
DEFAULT_PORTRAIT = (540.0, 720.0, (7.0, 76.0, 525.0, 528.0))
_region_cache: OrderedDict = OrderedDict()
_region_lock = threading.Lock()


def resolve_svg_root(spec: LayoutSpec | None = None, svg_root: str | Path | None = None) -> Path:
    for cand in (svg_root, spec.svg_root if spec else None, os.environ.get(SVG_ROOT_ENV)):
        if cand:
            p = Path(cand)
            if p.is_dir():
                return p
            raise SpecError(f"部品図のフォルダが見つかりません: {p}")
    raise SpecError(f"部品図のフォルダ(svg_cache)を指定してください(--svg-root か環境変数 {SVG_ROOT_ENV})")


_LIBS: dict[str, PartLibrary] = {}


def library(spec: LayoutSpec | None = None, svg_root: str | Path | None = None) -> PartLibrary:
    root = str(resolve_svg_root(spec, svg_root).resolve())
    if root not in _LIBS:
        _LIBS[root] = PartLibrary(root)
    else:
        # 別プロセスのリスト同期で svg_cache が更新されても、同じセッションで拾う
        _LIBS[root]._refresh_if_stale()
    return _LIBS[root]


def clear_libraries() -> None:
    """プロセス内の PartLibrary キャッシュを捨てる。"""
    _LIBS.clear()


def build_layout(spec: LayoutSpec, svg_root: str | Path | None = None) -> dict[str, StageLayout]:
    spec.validate()
    lib = library(spec, svg_root)
    return {s.name: build_stage(lib, spec, s.name) for s in spec.stages if spec.cameras_of(s.name)}


def _r(v: float, nd: int = 4) -> float:
    return round(float(v), nd) + 0.0


def layout_to_dict(layouts: dict[str, StageLayout]) -> dict:
    out = {"stages": []}
    for name, lay in layouts.items():
        out["stages"].append({
            "name": name,
            "pattern": lay.stage.pattern,
            "note": lay.note,
            "work_width_mm": _r(lay.work_width, 3),
            "cameras": [{
                "id": c.id, "ok": c.ok, "message": c.message, "tilt_deg": _r(c.tilt), "offset_x_mm": _r(c.offset_x),
                "wd_mm": _r(c.wd_used), "wd_source": c.wd_source, "cable_model": c.cable_model,
                "tip": [_r(v) for v in c.tip], "focus": [_r(v) for v in c.focus], "rear": [_r(v) for v in c.rear],
                "axis": [_r(v, 6) for v in c.axis], "flags": c.flags,
            } for c in lay.cameras],
            "lights": [{
                "id": l.id, "ok": l.ok, "message": l.message, "base": l.base, "distance_mm": _r(l.distance),
                "lwd_mm": _r(l.distance), "lwd_source": l.distance_source,
                "angle_deg": _r(l.angle), "face": [_r(v) for v in l.face], "focus": [_r(v) for v in l.focus],
                "flags": l.flags,
            } for l in lay.lights],
            "parts": [{
                "owner": k.label, "role": k.role, "drawing": k.part.key, "cx_mm": _r(k.cx), "cy_mm": _r(k.cy),
                "rot_deg": _r(k.rot), "w_mm": _r(k.part.w), "h_mm": _r(k.part.h),
            } for k in lay.placed],
            "checks": [{key: (None if v is None else (_r(v, 6) if isinstance(v, float) else v))
                        for key, v in vars(ch).items()} for ch in lay.checks],
            "notes": lay.notes,
        })
    return out


@dataclass
class FilledSlide:
    stage: str
    slide_name: str
    slide_index: int
    scale: float
    area: tuple[float, float, float, float]
    created: bool
    notes: list[str] = field(default_factory=list)


def fill_layout_slides(pptx_path: str | Path, spec: LayoutSpec, out_path: str | Path | None = None,
                       slide_names: dict[str, str] | list[str] | None = None,
                       svg_root: str | Path | None = None,
                       xlsm_path: str | Path | None = None) -> list[FilledSlide]:
    """評価レポートのカメラレイアウトのスライドに、ステージごとに 1 枚ずつ描く。

    描く先: slide_names[ステージ] → Stage.slide_name → 「Slide_CAM_Layout…」のスライドを順に。
    足りなければ最後のレイアウトのスライドを複製して足す(題名の「(ステージN)」も合わせる)。
    out_path を省くと pptx_path に上書きする。前に描いた OL_ の図形は消してから描き直す。
    xlsm_path があれば、左上の視野情報(検査視野・分解能)を Slide_FOV と同じ表から埋める。
    """
    from smart_report_builder.pptx_io import open_presentation, save_presentation

    from .camera_info import fill_layout_info_text, format_camera_info_text, load_fov_by_cam

    src = Path(pptx_path)
    if not src.is_file():
        raise ValueError(f"評価レポートが見つかりません: {src}")
    layouts = build_layout(spec, svg_root)
    if not layouts:
        raise SpecError("カメラのあるステージがありません")
    lib = library(spec, svg_root)
    fov_by_cam = load_fov_by_cam(xlsm_path)
    title_numbers = _stage_title_numbers(spec, xlsm_path)
    prs = open_presentation(src)
    sw, sh = prs.slide_width / 12700, prs.slide_height / 12700
    names = slide_names or {}
    if isinstance(names, list):
        names = {st: n for st, n in zip(layouts, names)}
    pool = layout_slides(prs)
    used: set = set()
    svgs = _SvgParts(prs)
    results: list[FilledSlide] = []
    for idx, (st_name, lay) in enumerate(layouts.items(), 1):
        stage = lay.stage
        want = names.get(st_name) or stage.slide_name
        slide, created = None, False
        if want:
            slide = find_slide(prs, want)
            if slide is None:
                raise SpecError(f"スライド「{want}」が見つかりません(ステージ {st_name})")
        else:
            prev = slide_with_group(prs, f"{PREFIX}layout_{st_name}")
            if prev is not None and prev.slide_id not in used:
                slide = prev
            else:
                slide = next((s for s in pool if s.slide_id not in used and not _drawn_for_other(s, st_name, layouts)),
                             None)
            if slide is None:
                if not pool:
                    raise SpecError("カメラレイアウトのスライド(Slide_CAM_Layout… か題名「カメラレイアウト」)がありません")
                base = find_slide(prs, results[-1].slide_name) if results else pool[-1]
                slide = duplicate_slide(prs, base or pool[-1])
                created = True
                pool.append(slide)
            if not (slide_c_name(slide) or "").startswith("Slide_CAM_Layout"):
                set_slide_c_name(slide, unique_layout_name(prs, idx))
        set_stage_title(
            slide,
            title_numbers.get(st_name, idx),
            duplicated=created,
        )
        used.add(slide.slide_id)
        info = format_camera_info_text(spec.cameras_of(st_name), fov_by_cam)
        if info:
            fill_layout_info_text(slide, info)
            overflow = getattr(slide, "_info_overflow", None) or []
            if overflow:
                extra = duplicate_slide(prs, slide)
                fill_layout_info_text(extra, "\n".join(overflow))
                pool.append(extra)
        move_portrait_template_samples(slide, sw, sh, stage)
        # 実スライドの範囲を使う(area_pt が残っていても視野テキスト下に固定しない)
        area, obst, arr = _region(slide, sw, sh, None)
        if stage.pattern == "直角":
            area, obst = right_angle_region(slide, sw, sh, area, obst, arr)
        scene = build_scene(lib, lay, area, sw, sh, stage.views, spec.scale, spec.show_settings, obstacles=obst,
                            arrangement=arr, show_lwd=spec.show_lwd, show_wd=spec.show_wd,
                            theme=LayoutTheme.from_dict(spec.appearance))
        write_scene(prs, slide, scene, svgs)
        sl_index = next(i for i, s in enumerate(prs.slides) if s.slide_id == slide.slide_id)
        results.append(FilledSlide(st_name, slide_c_name(slide) or "", sl_index + 1, scene.scale, area, created,
                                   scene.notes))
    dst = Path(out_path) if out_path else src
    dst.parent.mkdir(parents=True, exist_ok=True)
    import tempfile

    with tempfile.TemporaryDirectory(prefix=".srb-pptx-", dir=dst.parent) as directory:
        temporary = Path(directory) / dst.name
        save_presentation(prs, temporary)
        os.replace(temporary, dst)
    return results


_stage_cache: dict[str, tuple] = {}


def _workbook_stages(xlsm_path: str | Path | None) -> dict[str, str]:
    """現在の機器リストから、カメラ ID ごとの ST 番号を読む。"""
    if not xlsm_path:
        return {}
    path = Path(xlsm_path)
    if not path.is_file():
        return {}
    try:
        stat = path.stat()
        key = str(path.resolve())
        signature = (stat.st_mtime_ns, stat.st_size)
        cached = _stage_cache.get(key)
        if cached is not None and cached[0] == signature:
            return cached[1]
        import openpyxl

        from .spec_reader import read_equipment_columns

        wb = openpyxl.load_workbook(str(path), read_only=True, data_only=True, keep_vba=False)
        try:
            cols, _notes = read_equipment_columns(wb)
        finally:
            wb.close()
        mapping = {c["id"].lower(): c["stage"] for c in cols}
    except Exception:
        # 読めない機器リストでは、保存済みの配置仕様にある ST を使う。
        return {}
    if len(_stage_cache) >= 8:
        _stage_cache.clear()
    _stage_cache[key] = (signature, mapping)
    return mapping


def _stage_title_numbers(spec: LayoutSpec, xlsm_path: str | Path | None = None) -> dict[str, str]:
    mapping = _workbook_stages(xlsm_path)
    result: dict[str, str] = {}
    for index, st in enumerate(spec.stages, 1):
        cameras = spec.cameras_of(st.name)
        actual = [mapping.get(c.id.lower()) for c in cameras]
        if cameras and all(value for value in actual):
            numbers = list(dict.fromkeys(stage_number(value) for value in actual))
            if all(number is not None for number in numbers):
                result[st.name] = "・".join(numbers)
                continue
        number = stage_number(st.name)
        result[st.name] = number if number is not None else (st.name or str(index))
    return result


def _preview_layout_slide(prs, spec: LayoutSpec, stage: str):
    st = spec.stage(stage)
    if st.slide_name:
        target = find_slide(prs, st.slide_name)
        if target is not None:
            return target
    previous = slide_with_group(prs, f"{PREFIX}layout_{stage}")
    if previous is not None:
        return previous
    slides = layout_slides(prs)
    active = [s.name for s in spec.stages if spec.cameras_of(s.name)]
    if stage in active:
        # 他のステージが描画済みのスライドを避け、書き出しと同じ順で選ぶ。
        layouts = {name: None for name in active}
        used = set()
        for name in active:
            other = spec.stage(name)
            chosen = find_slide(prs, other.slide_name) if other.slide_name else None
            if chosen is None:
                chosen = slide_with_group(prs, f"{PREFIX}layout_{name}")
                if chosen is not None and chosen.slide_id in used:
                    chosen = None
            if chosen is None:
                chosen = next(
                    (s for s in slides if s.slide_id not in used and not _drawn_for_other(s, name, layouts)),
                    None,
                )
            if name == stage:
                return chosen or (slides[-1] if slides else None)
            if chosen is not None:
                used.add(chosen.slide_id)
    return slides[0] if slides else None


def _drawn_for_other(slide, stage: str, layouts) -> bool:
    """別のステージ(今回も描くもの)のグループがあるスライドは、そのステージ用に残す。"""
    for sh in slide.shapes:
        n = sh.name or ""
        for kind in ("layout_", "models_"):
            prefix = f"{PREFIX}{kind}"
            if n.startswith(prefix):
                other = n[len(prefix):]
                if other != stage and other in layouts:
                    return True
    return False


def stage_scene(spec: LayoutSpec, stage: str, template_pptx: str | Path | None = None,
                svg_root: str | Path | None = None, slide_name: str | None = None,
                info_text: str | None = None, layout: StageLayout | None = None) -> Scene:
    """1 ステージのシーン(PPTX と同じ確定配置)。テンプレートがあれば、その描画範囲で作る。

    info_text があれば、避ける文字の見積もり前に本文プレースホルダへ書いておく。
    layout を渡せば build_stage を再実行しない（layout_preview の二重計算回避）。
    """
    from .camera_info import fill_layout_info_text

    lib = library(spec, svg_root)
    lay = layout if layout is not None else build_stage(lib, spec, stage)
    st = spec.stage(stage)
    sw, sh, area = DEFAULT_PORTRAIT
    obst, arr = [], None
    if template_pptx:
        from smart_report_builder.pptx_io import file_signature, preview_presentation

        path = Path(template_pptx)
        key = None
        if path.is_file():
            key = (
                str(path.resolve()), file_signature(path),
                slide_name or st.slide_name, info_text, st.pattern == "直角",
                tuple(st.views or ["front"]), st.pattern,
            )
        with _region_lock:
            cached = _region_cache.get(key) if key is not None else None
            if cached is not None:
                _region_cache.move_to_end(key)
        if cached is not None:
            sw, sh, area, obst, arr = deepcopy(cached)
        else:
            prs = preview_presentation(template_pptx)
            sw, sh = prs.slide_width / 12700, prs.slide_height / 12700
            slides = layout_slides(prs)
            target = find_slide(prs, slide_name or st.slide_name) if (slide_name or st.slide_name) else None
            target = target or (slides[0] if slides else None)
            if target is not None:
                if info_text:
                    fill_layout_info_text(target, info_text)
                move_portrait_template_samples(target, sw, sh, st)
                area, obst, arr = _region(target, sw, sh, None)
                if st.pattern == "直角":
                    area, obst = right_angle_region(target, sw, sh, area, obst, arr)
            if key is not None and path.is_file() and file_signature(path) == key[1]:
                with _region_lock:
                    _region_cache[key] = deepcopy((sw, sh, area, obst, arr))
                    _region_cache.move_to_end(key)
                    while len(_region_cache) > 16:
                        _region_cache.popitem(last=False)
    # area_pt はテンプレ無しのテスト用。テンプレがあるときはスライド実測を優先
    if st.area_pt and not template_pptx:
        area, obst, arr = _region(None, sw, sh, st.area_pt)
    theme = LayoutTheme.from_dict(spec.appearance)
    return build_scene(lib, lay, area, sw, sh, st.views, spec.scale, spec.show_settings, obstacles=obst,
                       arrangement=arr, show_lwd=spec.show_lwd, show_wd=spec.show_wd, theme=theme)


def _region(slide, sw: float, sh: float, area_pt):
    """範囲・避ける文字・並べ方。area_pt を指定したときは、その形(横長 = 左右)で決める。"""
    if area_pt:
        a = tuple(area_pt)
        return a, [], ("columns" if a[2] > 1.3 * a[3] else "stack")
    return layout_region(slide, sw, sh)


def _preview_spec_one_stage(spec: LayoutSpec, stage: str) -> LayoutSpec:
    """プレビュー用に 1 ステージだけ残した仕様(配置の書き込みを軽くする)。"""
    st = spec.stage(stage)
    cameras = [c for c in spec.cameras if c.stage == stage]
    lights = [light for light in spec.lights if light.stage == stage]
    return LayoutSpec(
        stages=[st],
        cameras=cameras,
        lights=lights,
        svg_root=spec.svg_root,
        work_width_mm=spec.work_width_mm,
        scale=spec.scale,
        show_settings=spec.show_settings,
        show_lwd=spec.show_lwd,
        show_wd=spec.show_wd,
        appearance=spec.appearance,
        schema_version=spec.schema_version,
    )


def layout_preview(spec: LayoutSpec, stage: str, out_png: str | Path | None = None,
                   template_pptx: str | Path | None = None, svg_root: str | Path | None = None,
                   px_per_pt: float = 2.0, *, fast: bool = True,
                   xlsm_path: str | Path | None = None) -> dict:
    """プレビュー: 確定配置の dict を返し、out_png があれば PNG も書く。

    fast=True(既定): キャッシュしたスライド chrome にシーンを重ねる(LWD/ST 切替向け)。
    fast=False: 一時 PPTX を PowerPoint で書き出す(実見た目確認用。数秒かかる)。
    xlsm_path があれば、プレビュー背景の視野情報も埋める。
    """
    import tempfile

    from .camera_info import format_camera_info_text, load_fov_by_cam
    from .preview import render_scene_png
    from .slide_chrome import render_filled_slide_preview, template_background

    fov_by_cam = load_fov_by_cam(xlsm_path)
    info_text = format_camera_info_text(spec.cameras_of(stage), fov_by_cam) or None
    lib = library(spec, svg_root)
    lay = build_stage(lib, spec, stage)
    scene = stage_scene(
        spec, stage, template_pptx, svg_root, info_text=info_text, layout=lay,
    )
    data = layout_to_dict({stage: lay})["stages"][0]
    data["stage_number"] = _stage_title_numbers(spec, xlsm_path)[stage]
    tops = {item.owner: item for item in top_items(lib, lay, []) if item.name.endswith("_発光面")}
    origin = lay.stage.light_xy_origin if lay.stage.light_xy_origin in ("work", "camera") else "work"
    placed = {light.id: light for light in lay.lights}
    for light in data.get("lights", []):
        resolved = placed.get(light.get("id"))
        if resolved is None or not resolved.ok:
            continue
        ox, oy = light_xy_origin_point(origin, resolved.spec, lay.cameras)
        light["top_x_mm"] = _r(resolved.face[0] - ox)
        item = tops.get(light.get("id"))
        if item is not None:
            light["top_y_mm"] = _r(item.y)
            light["top_angle_deg"] = _r(item.rot)
        else:
            light["top_y_mm"] = _r(resolved.face[1] - oy)
            light["top_angle_deg"] = _r(0.0 if resolved.spec.top_angle_deg is None else float(resolved.spec.top_angle_deg))
    data["scale_pt_per_mm"] = scene.scale
    data["area_pt"] = list(scene.area)
    data["slide_pt"] = [scene.slide_w, scene.slide_h]
    data["arrangement"] = scene.arrangement          # "stack"(上下) / "columns"(右に正面図、左に平面図)
    data["regions_pt"] = {k: list(v) for k, v in scene.regions.items()}
    data["labels"] = [{"name": t.name, "text": t.text, "x": round(t.x, 2), "y": round(t.y, 2), "w": round(t.w, 2),
                       "h": round(t.h, 2)} for t in scene.labels()]
    if info_text:
        data["camera_info"] = info_text
    if out_png:
        out_png = Path(out_png)
        out_png.parent.mkdir(parents=True, exist_ok=True)
        W = round(scene.slide_w * px_per_pt)
        H = round(scene.slide_h * px_per_pt)
        if not fast and template_pptx and Path(template_pptx).is_file():
            exported = False
            try:
                with tempfile.TemporaryDirectory() as tmp:
                    filled = Path(tmp) / "preview.pptx"
                    one = _preview_spec_one_stage(spec, stage)
                    results = fill_layout_slides(
                        template_pptx, one, filled, svg_root=svg_root, xlsm_path=xlsm_path,
                    )
                    if results:
                        exported = render_filled_slide_preview(
                            filled, results[0].slide_index, out_png, W, H
                        )
            except Exception:
                exported = False
            if exported:
                data["png"] = str(out_png)
                data["has_slide_chrome"] = True
                data["preview_mode"] = "powerpoint"
                return data
        background = None
        if template_pptx:
            st = spec.stage(stage)
            number = _stage_title_numbers(spec, xlsm_path)[stage]
            selection = (
                stage,
                number,
                tuple((s.name, s.slide_name, bool(spec.cameras_of(s.name))) for s in spec.stages),
            )
            background = template_background(
                template_pptx, st.slide_name, scene.slide_w, scene.slide_h, px_per_pt,
                allow_powerpoint=False, info_text=info_text,
                stage_title=(selection, lambda prs: _preview_layout_slide(prs, spec, stage), number),
                **({"portrait_stage": st} if uses_portrait_right_angle(st, scene.slide_w, scene.slide_h) else {}),
            )
        render_scene_png(scene, out_png, px_per_pt, background=background)
        data["png"] = str(out_png)
        data["has_slide_chrome"] = background is not None
        data["preview_mode"] = "composite"
    return data


__all__ = ["read_layout_spec", "build_layout", "layout_to_dict", "fill_layout_slides", "layout_preview",
           "clear_libraries",
           "stage_scene", "resolve_svg_root"]
