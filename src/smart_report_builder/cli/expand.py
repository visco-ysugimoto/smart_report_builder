"""登録した画像を 1 枚目の型に沿って N 枚のスライドへ展開する。

画像はプロジェクトへの登録順（トレイの並び）で取り、通常表示の枠の数ごとに
次のスライドへ進む。VTV の txt リストには分けない。
"""

from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path
import sys

from smart_report_builder import roi_edit
from smart_report_builder.models import (
    Binding,
    CoordSpace,
    FitMode,
    ImageFrameNode,
    Roi,
    TextNode,
    confirmed_coordinate_transform,
    transform_normalized_rect,
)
from smart_report_builder.ordered_assignment import render_label


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="expand-slides",
        description="Expand the master into N slides using registered assets",
    )
    parser.add_argument("project")
    parser.add_argument("--range-to", type=int, default=0, help="終了スライド (0 で自動)")
    parser.add_argument("--overwrite-labels", action="store_true")
    parser.add_argument("--preserve-existing", action="store_true")
    parser.add_argument("--asset-id", action="append")
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--preview-records")
    parser.add_argument("--layout")
    parser.add_argument("--pptx")
    return parser.parse_args(argv)


def apply_expand(project, args: argparse.Namespace) -> int:
    """開いているプロジェクトへ展開を適用する。プレビューは ``preview_expand`` を使う。"""
    if args.preview:
        raise ValueError("プレビューは preview_expand を使ってください")
    if args.preserve_existing:
        return _append_unassigned(project, args.asset_id, args.range_to or None)
    return _expand_in_tray_order(
        project,
        range_to=args.range_to or None,
        overwrite_labels=args.overwrite_labels,
    )


def preview_expand(project, args: argparse.Namespace) -> dict:
    """展開結果の差分だけを返す。``project`` 自体は変更しない。"""
    from smart_report_builder.cli.add_source import _normalize_records, _retain_recorded_order
    from smart_report_builder.ordered_assignment import register_ordered_assets

    draft = copy.deepcopy(project)
    asset_ids: list[str] | None = None
    if args.preview_records:
        records = json.loads(Path(args.preview_records).read_text(encoding="utf-8"))
        _, _, ids = register_ordered_assets(
            draft, _normalize_records(records, list_name="", list_comment="")
        )
        _retain_recorded_order(draft, ids)
        asset_ids = ids
    if args.preserve_existing:
        before_count = len(draft.report_slides)
        _append_unassigned(draft, asset_ids, args.range_to or None)
        after_count = len(draft.report_slides)
        added = max(0, after_count - before_count)
        new_pages = list(range(before_count + 1, after_count + 1)) if added else []
        return {
            "changed": new_pages,
            "deleted": 0,
            "total": after_count,
            "added": added,
        }
    _expand_in_tray_order(
        draft,
        range_to=args.range_to or None,
        overwrite_labels=args.overwrite_labels,
    )
    before = project.report_slides
    after = draft.report_slides
    changed = [n for n, (a, b) in enumerate(zip(before, after), 1) if a != b]
    return {
        "changed": changed,
        "deleted": max(0, len(before) - len(after)),
        "total": len(after),
    }


def run(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        project = roi_edit.load_project(args.project)
        if args.preview:
            print(json.dumps(preview_expand(project, args)))
            return 0
        applied = apply_expand(project, args)
        roi_edit._save_outputs(project, args.project, args.layout, args.pptx, record_undo=True)
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    slides = len(project.report_slides) or 1
    print(f"expanded slides {slides} applied {applied}")
    return 0


def _expand_in_tray_order(project, *, range_to: int | None, overwrite_labels: bool) -> int:
    """取り込み順の画像を、通常表示の枠の数ごとにスライドへ割り当てる。

    VTV のタスクは txt ごとに別リストになる。リストの「1番目」だけを見ると、
    配置した画像が競合扱いになって1枚も載らない。
    """
    assets = list(project.assets)
    if not assets:
        raise ValueError("展開する画像がありません")
    if not project.report_slides:
        roi_edit._ensure_deck(project)
    layout = next(
        (item for item in project.layouts if item.id == project.report_slides[0].layout_id),
        None,
    )
    if layout is None:
        raise ValueError("レイアウトが見つからない")
    # 再展開は 1 枚目の型に戻す。展開後に 1 枚だけ変えた並びはここで揃える。
    _align_slides_to_layout(project, layout)
    frames = _contain_frames(layout.content_master.root)
    if not frames:
        raise ValueError("通常表示の画像枠がありません")
    order = {asset.id: index for index, asset in enumerate(assets)}
    preserved, last_used = _preserved_first_slide(project.report_slides[0].slide, frames, order)
    tail = assets[last_used + 1 :]
    per_slide = len(frames)
    empty_on_first = sum(1 for frame in frames if frame.id not in preserved)
    rest = max(0, len(tail) - empty_on_first)
    needed = 1 if rest == 0 else 1 + (rest + per_slide - 1) // per_slide
    if not preserved and not tail:
        raise ValueError("展開する画像がありません")
    if range_to is not None:
        needed = max(1, min(needed, range_to))
    while len(project.report_slides) < needed:
        roi_edit._append_slide(project, layout)
    if len(project.report_slides) > needed:
        del project.report_slides[needed:]
    frame_ids = {frame.id for frame in frames}
    caption_id = _caption_id(project.content_master.root)
    rule = project.content_master.assignment_rule
    master_headings = _heading_snapshot(project.report_slides[0].slide, frame_ids)
    saved_headings = {
        report.id: _heading_snapshot(report.slide, frame_ids) for report in project.report_slides
    }
    applied = 0
    cursor = 0
    for ordinal, report_slide in enumerate(project.report_slides):
        slide = report_slide.slide
        prior = saved_headings.get(report_slide.id, {})
        slide.bindings = [item for item in slide.bindings if item.element_id not in frame_ids]
        chunk = []
        for frame in frames:
            if ordinal == 0 and frame.id in preserved:
                asset_id = preserved[frame.id]
                slide.bindings.append(
                    _binding_with_heading(frame.id, asset_id, prior.get(frame.id), master_headings.get(frame.id))
                )
                chunk.append(next(asset for asset in assets if asset.id == asset_id))
                applied += 1
                continue
            if cursor >= len(tail):
                break
            asset = tail[cursor]
            cursor += 1
            slide.bindings.append(
                _binding_with_heading(frame.id, asset.id, prior.get(frame.id), master_headings.get(frame.id))
            )
            chunk.append(asset)
            applied += 1
        if rule is not None and chunk:
            _apply_templates(
                slide,
                rule,
                chunk,
                ordinal + 1,
                caption_id,
                overwrite_labels=overwrite_labels,
                assets=project.assets,
            )
    _ensure_default_zoom_links(project, layout)
    _copy_zoom_regions(project)
    _copy_frame_headings(project, _zoom_frames(layout.content_master.root))
    first = project.report_slides[0]
    project.active_slide_id = first.id
    project.slide = first.slide
    project.content_master = layout.content_master
    return applied


def _append_unassigned(project, asset_ids: list[str] | None, range_to: int | None) -> int:
    if not project.report_slides:
        roi_edit._ensure_deck(project)
    first = project.report_slides[0]
    layout = next(item for item in project.layouts if item.id == first.layout_id)
    frames = _contain_frames(layout.content_master.root)
    if not frames:
        raise ValueError("通常表示の画像枠がありません")
    assigned = {
        binding.asset_id
        for report in project.report_slides
        for binding in report.slide.bindings
    }
    assets = {asset.id: asset for asset in project.assets}
    ordered_ids = dict.fromkeys(asset_ids if asset_ids is not None else assets)
    remaining = [
        assets[asset_id] for asset_id in ordered_ids
        if asset_id in assets and asset_id not in assigned
    ]
    count = len(project.report_slides)
    if range_to is not None:
        remaining = remaining[:max(0, range_to - count) * len(frames)]
    rule = layout.content_master.assignment_rule
    caption_id = _caption_id(layout.content_master.root)
    headings = _heading_snapshot(first.slide, {frame.id for frame in frames})
    for offset in range(0, len(remaining), len(frames)):
        roi_edit._append_slide(project, layout)
        report = project.report_slides[-1]
        chunk = remaining[offset:offset + len(frames)]
        for frame, asset in zip(frames, chunk):
            report.slide.bindings.append(
                _binding_with_heading(frame.id, asset.id, None, headings.get(frame.id))
            )
        if rule is not None:
            _apply_templates(
                report.slide, rule, chunk, len(project.report_slides), caption_id,
                overwrite_labels=False, assets=project.assets,
            )
    return len(remaining)


def _align_slides_to_layout(project, layout) -> None:
    """全スライドを 1 枚目の型へ戻す。もともと別の型だったスライドの拡大範囲は外す。"""
    for report in project.report_slides:
        if report.layout_id != layout.id:
            report.layout_id = layout.id
            report.slide.content_master_id = layout.content_master.id
            report.slide.rois = []
        elif report.slide.content_master_id != layout.content_master.id:
            report.slide.content_master_id = layout.content_master.id
    project.layouts = [layout]
    project.content_master = layout.content_master


def _copy_frame_headings(project, frames) -> None:
    """拡大画像などの見出しを、個別に変えていない後続スライドへ写す。"""
    frame_ids = {frame.id for frame in frames}
    slides = project.report_slides
    if not frame_ids or len(slides) < 2:
        return
    master = _heading_snapshot(slides[0].slide, frame_ids)
    for report in slides[1:]:
        prior = _heading_snapshot(report.slide, frame_ids)
        report.slide.bindings = [
            item for item in report.slide.bindings if item.element_id not in frame_ids
        ]
        for frame_id in frame_ids:
            previous = prior.get(frame_id)
            template = master.get(frame_id)
            if previous is None and template is None:
                continue
            asset_id = previous.asset_id if previous is not None and previous.asset_id else None
            if asset_id is None and template is not None:
                asset_id = template.asset_id
            report.slide.bindings.append(
                _binding_with_heading(frame_id, asset_id, previous, template)
            )


def _ensure_default_zoom_links(project, layout) -> None:
    """1枚目の拡大枠に拡大元が無いとき、先頭の通常枠へつなぐ。"""
    zooms = _zoom_frames(layout.content_master.root)
    sources = _contain_frames(layout.content_master.root)
    if not zooms or not sources:
        return
    slide = project.report_slides[0].slide
    linked = {roi.zoom_element_id for roi in slide.rois if roi.zoom_element_id}
    source = sources[0]
    used = {roi.id for report in project.report_slides for roi in report.slide.rois}
    number = 1
    for zoom in zooms:
        if zoom.id in linked:
            continue
        while f"roi-{number}" in used:
            number += 1
        roi_id = f"roi-{number}"
        used.add(roi_id)
        number += 1
        slide.rois.append(
            Roi(
                id=roi_id,
                name=f"{source.display_name}の拡大",
                source_element_id=source.id,
                zoom_element_id=zoom.id,
                x=0.25,
                y=0.25,
                width=0.5,
                height=0.5,
                coord_space=CoordSpace.NORMALIZED,
            )
        )


def _copy_zoom_regions(project) -> None:
    """1枚目で決めた拡大のつながりを、個別に動かしていない後続スライドへ写す。

    拡大枠と拡大元の対応は、拡大元枠に素材がある後続スライドへ必ず残す。
    範囲の座標を写せるのは次のいずれかだけ。
    - 拡大元枠が 1 枚目と同じ ``asset_id``
    - 確認済み ``coordinate_transform`` が素材間にある

    解像度だけ揃っている、``same_subject`` だけ、未確認の変換では座標は写さず、
    中央 50% の初期範囲でつながりだけ残す（拡大元の再選択を不要にする）。
    """
    import copy

    slides = project.report_slides
    if len(slides) < 2:
        return
    assets_by_id = {asset.id: asset for asset in project.assets}
    template = slides[0].slide.rois
    for index, report in enumerate(slides[1:], start=2):
        if any(roi.custom for roi in report.slide.rois):
            continue
        first_assets = {
            binding.element_id: binding.asset_id for binding in slides[0].slide.bindings
        }
        target_assets = {
            binding.element_id: binding.asset_id for binding in report.slide.bindings
        }
        cloned = []
        for roi in template:
            source_asset_id = first_assets.get(roi.source_element_id)
            target_asset_id = target_assets.get(roi.source_element_id)
            if source_asset_id is None or target_asset_id is None:
                continue
            item = copy.copy(roi)
            item.id = f"{roi.id}-s{index}"
            item.custom = False
            if source_asset_id == target_asset_id:
                cloned.append(item)
                continue
            matrix = confirmed_coordinate_transform(
                project, source_asset_id, target_asset_id
            )
            if matrix is not None:
                mapped = _map_roi_through_transform(
                    item,
                    matrix,
                    source=assets_by_id.get(source_asset_id),
                    target=assets_by_id.get(target_asset_id),
                )
                if mapped is not None:
                    cloned.append(mapped)
                    continue
            # 別画像で座標を写せないときも、拡大元の指定だけは残す。
            item.x, item.y, item.width, item.height = 0.25, 0.25, 0.5, 0.5
            item.coord_space = CoordSpace.NORMALIZED
            cloned.append(item)
        report.slide.rois = cloned


def _map_roi_through_transform(roi, matrix, *, source, target):
    """ROI を正規化空間のアフィンで写す。寸法が取れないピクセル ROI は諦める。"""
    if roi.coord_space == CoordSpace.NORMALIZED:
        x, y, width, height = transform_normalized_rect(
            matrix, roi.x, roi.y, roi.width, roi.height
        )
        roi.x, roi.y, roi.width, roi.height = x, y, width, height
        return roi
    if source is None or target is None:
        return None
    if source.width_px <= 0 or source.height_px <= 0:
        return None
    if target.width_px <= 0 or target.height_px <= 0:
        return None
    nx = roi.x / source.width_px
    ny = roi.y / source.height_px
    nw = roi.width / source.width_px
    nh = roi.height / source.height_px
    x, y, width, height = transform_normalized_rect(matrix, nx, ny, nw, nh)
    roi.x = x * target.width_px
    roi.y = y * target.height_px
    roi.width = width * target.width_px
    roi.height = height * target.height_px
    return roi


def _apply_templates(
    slide,
    rule,
    chunk,
    slide_number: int,
    caption_id: str | None,
    *,
    overwrite_labels: bool,
    assets,
) -> None:
    numbered = {index: asset for index, asset in enumerate(chunk)}
    if rule.title_template and (overwrite_labels or not slide.title.strip()):
        slide.title = render_label(rule.title_template, numbered, slide_number, assets=assets).text
    if caption_id is None:
        return
    template = next((item.template for item in rule.text_templates if item.element_id == caption_id), "")
    if not template:
        return
    text = render_label(template, numbered, slide_number, assets=assets).text
    existing = [item for item in slide.bindings if item.element_id == caption_id]
    if existing and not overwrite_labels and (existing[0].text or "").strip():
        return
    if existing:
        existing[0].text = text
        return
    slide.bindings.append(Binding(element_id=caption_id, text=text))


def _heading_snapshot(slide, frame_ids: set[str]) -> dict[str, Binding]:
    return {item.element_id: item for item in slide.bindings if item.element_id in frame_ids}


def _binding_with_heading(
    frame_id: str,
    asset_id: str | None,
    previous: Binding | None,
    master: Binding | None,
) -> Binding:
    """見出しは 1 枚目に合わせる。そのスライドだけ変えた見出しは残す。"""
    locked = previous is not None and previous.heading_locked
    source = previous if locked else master if master is not None else previous
    return Binding(
        element_id=frame_id,
        asset_id=asset_id,
        text=None if source is None else source.text,
        text_anchor=None if source is None else source.text_anchor,
        font_pt=None if source is None else source.font_pt,
        heading_locked=locked,
    )


def _preserved_first_slide(slide, frames, order: dict[str, int]) -> tuple[dict[str, str], int]:
    """1枚目に置いてある画像は残し、続きはその次の画像からにする。"""
    preserved: dict[str, str] = {}
    last_used = -1
    for frame in frames:
        asset_id = next(
            (
                item.asset_id
                for item in slide.bindings
                if item.element_id == frame.id and item.asset_id in order
            ),
            None,
        )
        if asset_id is None:
            continue
        preserved[frame.id] = asset_id
        last_used = max(last_used, order[asset_id])
    return preserved, last_used


def _caption_id(node) -> str | None:
    if isinstance(node, TextNode) and node.role_id == "caption":
        return node.id
    for child in getattr(node, "children", []) or []:
        found = _caption_id(child)
        if found:
            return found
    return None


def _zoom_frames(node) -> list[ImageFrameNode]:
    found: list[ImageFrameNode] = []

    def walk(current) -> None:
        if isinstance(current, ImageFrameNode) and current.fit_mode == FitMode.ROI:
            found.append(current)
            return
        for child in getattr(current, "children", []) or []:
            walk(child)

    walk(node)
    return found


def _contain_frames(node) -> list[ImageFrameNode]:
    found: list[ImageFrameNode] = []

    def walk(current) -> None:
        if isinstance(current, ImageFrameNode) and current.fit_mode == FitMode.CONTAIN:
            found.append(current)
            return
        for child in getattr(current, "children", []) or []:
            walk(child)

    walk(node)
    return found
