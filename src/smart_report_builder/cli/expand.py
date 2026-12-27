"""登録した画像を 1 枚目の型に沿って N 枚のスライドへ展開する。

画像はプロジェクトへの登録順（トレイの並び）で取り、通常表示の枠の数ごとに
次のスライドへ進む。VTV の txt リストには分けない。
"""

from __future__ import annotations

import argparse
import copy
from dataclasses import dataclass, field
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
    parser.add_argument(
        "--overwrite-labels",
        action="store_true",
        help="手で固定したタイトル・見解・見出し・拡大範囲もすべてテンプレートと 1 枚目に戻す",
    )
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
            "lost": [],
            "moved": [],
            "retitled": 0,
        }
    report: dict = {}
    _expand_in_tray_order(
        draft,
        range_to=args.range_to or None,
        overwrite_labels=args.overwrite_labels,
        report=report,
    )
    before = project.report_slides
    after = draft.report_slides
    changed = [n for n, (a, b) in enumerate(zip(before, after), 1) if a != b]
    return {
        "changed": changed,
        "deleted": max(0, len(before) - len(after)),
        "total": len(after),
        "lost": report.get("lost", []),
        "moved": report.get("moved", []),
        "retitled": _retitled_count(project, draft),
        "manual": report.get("manual", 0),
        "displaced": report.get("displaced", []),
    }


def _retitled_count(before_project, after_project) -> int:
    """手で固定していない文章が、テンプレートで書き変わるページの数。"""
    caption_id = _caption_id(after_project.content_master.root)
    count = 0
    for old, new in zip(before_project.report_slides, after_project.report_slides):
        if new.kind != "auto":
            continue
        title_changed = not new.slide.title_locked and old.slide.title != new.slide.title
        old_caption = _text_binding(old.slide, caption_id)
        new_caption = _text_binding(new.slide, caption_id)
        caption_changed = (
            new_caption is not None
            and not new_caption.text_locked
            and (old_caption.text if old_caption is not None else None) != new_caption.text
        )
        if title_changed or caption_changed:
            count += 1
    return count


def _text_binding(slide, element_id: str | None) -> Binding | None:
    if element_id is None:
        return None
    return next((item for item in slide.bindings if item.element_id == element_id), None)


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


def _expand_in_tray_order(
    project,
    *,
    range_to: int | None,
    overwrite_labels: bool,
    report: dict | None = None,
) -> int:
    """取り込み順の画像を、通常表示の枠の数ごとにスライドへ割り当てる。

    VTV のタスクは txt ごとに別リストになる。リストの「1番目」だけを見ると、
    配置した画像が競合扱いになって1枚も載らない。

    手で固定したタイトル・見解・見出し・拡大範囲は、ページ番号ではなく
    先頭の画像についていく。``overwrite_labels`` のときは固定も含めて戻す。
    ``report`` には失われる手修正（``lost``）と移動したページ（``moved``）を入れる。
    """
    assets = list(project.assets)
    if not assets:
        raise ValueError("展開する画像がありません")
    if not project.report_slides:
        roi_edit._ensure_deck(project)
    order = {asset.id: index for index, asset in enumerate(assets)}
    full = list(project.report_slides)
    keepers = [item for item in full if item.kind != "auto"]
    autos = [item for item in full if item.kind == "auto"]
    if not autos:
        base = next((item for item in project.layouts if not roi_edit.is_section_layout(item)), None)
        if base is None:
            raise ValueError("レイアウトが見つからない")
        roi_edit._append_slide(project, base)
        autos = [project.report_slides.pop()]
    # 画像を割り当てる順は、トレイで先にある画像を持つページから。並べ替えたページ順は最後に戻す。
    old_page = {item.id: page for page, item in enumerate(full, start=1)}
    autos.sort(key=lambda item: (_first_order(item.slide, order), old_page.get(item.id, len(full) + 1)))
    layout = next((item for item in project.layouts if item.id == autos[0].layout_id), None)
    if layout is None:
        raise ValueError("レイアウトが見つからない")
    keeper_ids = {item.id for item in keepers}
    keeper_layouts = [
        item for item in project.layouts if item.id in {slide.layout_id for slide in keepers}
    ]
    manual = [item for item in _snapshot_manual(project) if full[item.page - 1].id not in keeper_ids]
    lost_layouts = [
        entry for entry in _per_slide_layouts(project, layout)
        if full[entry["page"] - 1].id not in keeper_ids
    ]
    previous_pages = _asset_pages(full, keeper_ids)
    markers = _keeper_markers(full)
    saved_formats = _snapshot_formats(project, full, keeper_ids, layout)
    for item in autos:
        item.slide.text_formats = {}
    project.report_slides = autos
    _strip_manual(project)
    # 再展開は 1 枚目の型に戻す。展開後に 1 枚だけ変えた並びはここで揃える。
    _align_slides_to_layout(project, layout)
    frames = _contain_frames(layout.content_master.root)
    if not frames:
        raise ValueError("通常表示の画像枠がありません")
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
    ordered = _sort_by_previous_pages(project.report_slides, previous_pages, frames)
    project.layouts = [layout, *[item for item in keeper_layouts if item.id != layout.id]]
    project.report_slides, displaced = _insert_keepers(ordered, keepers, markers)
    if rule is not None:
        rerender_labels(project, ordered)
    if overwrite_labels:
        lost = [entry for item in manual for entry in item.describe()]
        moved: list[dict] = []
    else:
        lost, moved = _restore_manual(project, manual, layout, targets=ordered)
    format_lost, format_moved = _restore_formats(saved_formats, ordered, layout)
    lost = [*lost, *format_lost]
    moved = [*moved, *[entry for entry in format_moved if entry not in moved]]
    if report is not None:
        report["lost"] = lost_layouts + lost
        report["moved"] = moved
        report["manual"] = len(keepers)
        report["displaced"] = [
            {"page": old_page[item.id], "name": item.name, "kind": item.kind} for item in displaced
        ]
    project.active_slide_id = first.id
    project.slide = first.slide
    project.content_master = layout.content_master
    return applied


def _append_unassigned(project, asset_ids: list[str] | None, range_to: int | None) -> int:
    if not project.report_slides:
        roi_edit._ensure_deck(project)
    first = roi_edit.master_report(project)
    if first is None:
        return _expand_in_tray_order(project, range_to=range_to, overwrite_labels=False)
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
    added: set[str] = set()
    for offset in range(0, len(remaining), len(frames)):
        added.add(roi_edit._append_slide(project, layout))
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
    if added:
        _copy_zoom_regions(project, only=added)
        _copy_frame_headings(project, _zoom_frames(layout.content_master.root), only=added)
    return len(remaining)


def rerender_labels(project, report_slides) -> None:
    """固定していないタイトルと見解を、いまの画像とテンプレートで書き直す。"""
    targets = {id(item) for item in report_slides}
    for number, report in enumerate(project.report_slides, start=1):
        if id(report) not in targets:
            continue
        layout = next((item for item in project.layouts if item.id == report.layout_id), None)
        master = layout.content_master if layout is not None else project.content_master
        rule = master.assignment_rule
        if rule is None:
            continue
        assets = {asset.id: asset for asset in project.assets}
        chunk = []
        for frame in _contain_frames(master.root):
            binding = next(
                (item for item in report.slide.bindings if item.element_id == frame.id and item.asset_id),
                None,
            )
            if binding is not None and binding.asset_id in assets:
                chunk.append(assets[binding.asset_id])
        _apply_templates(
            report.slide, rule, chunk, number, _caption_id(master.root),
            overwrite_labels=False, assets=project.assets,
        )


@dataclass
class _Manual:
    """再展開の前に退避した、1 ページ分の手修正。"""

    page: int
    anchor: str | None
    title: str | None = None
    texts: list[Binding] = field(default_factory=list)
    headings: list[tuple[Binding, bool]] = field(default_factory=list)
    rois: list[tuple[Roi, str | None]] = field(default_factory=list)

    def empty(self) -> bool:
        return self.title is None and not self.texts and not self.headings and not self.rois

    def describe(self) -> list[dict]:
        entries = []
        if self.title is not None:
            entries.append(_lost(self.page, "title", self.title))
        for item in self.texts:
            entries.append(_lost(self.page, "caption", item.text or ""))
        for item, _ in self.headings:
            entries.append(_lost(self.page, "heading", item.text or item.element_id))
        for roi, _ in self.rois:
            entries.append(_lost(self.page, "roi", roi.name))
        return entries


def _lost(page: int, kind: str, text: str) -> dict:
    return {"page": page, "kind": kind, "text": text}


def _anchor(slide, frames) -> str | None:
    """そのページの先頭の通常枠に載っている素材。手修正はこの画像のページについていく。"""
    for frame in frames:
        binding = next(
            (item for item in slide.bindings if item.element_id == frame.id and item.asset_id),
            None,
        )
        if binding is not None:
            return binding.asset_id
    return None


def _snapshot_manual(project) -> list[_Manual]:
    found: list[_Manual] = []
    for page, report in enumerate(project.report_slides, start=1):
        layout = next((item for item in project.layouts if item.id == report.layout_id), None)
        root = (layout.content_master if layout is not None else project.content_master).root
        contain_ids = {frame.id for frame in _contain_frames(root)}
        slide = report.slide
        item = _Manual(page=page, anchor=_anchor(slide, _contain_frames(root)))
        if slide.title_locked:
            item.title = slide.title
        bound = {binding.element_id: binding.asset_id for binding in slide.bindings}
        for binding in slide.bindings:
            if binding.text_locked:
                item.texts.append(copy.copy(binding))
            if binding.heading_locked:
                item.headings.append((copy.copy(binding), binding.element_id in contain_ids))
        for roi in slide.rois:
            if roi.custom:
                item.rois.append((copy.copy(roi), bound.get(roi.source_element_id)))
        if not item.empty():
            found.append(item)
    return found


def _first_order(slide, order: dict[str, int]) -> float:
    """そのページに載った画像のうち、トレイでいちばん前のものの位置。"""
    positions = [order[item.asset_id] for item in slide.bindings if item.asset_id in order]
    return min(positions) if positions else float("inf")


def _asset_pages(report_slides, keeper_ids: set[str]) -> dict[str, int]:
    """自動ページに載っていた画像と、そのページ番号。"""
    pages: dict[str, int] = {}
    for page, report in enumerate(report_slides, start=1):
        if report.id in keeper_ids:
            continue
        for binding in report.slide.bindings:
            if binding.asset_id:
                pages.setdefault(binding.asset_id, page)
    return pages


def _keeper_markers(report_slides) -> dict[str, str | None]:
    """手動・区切りのページごとに、直前の自動ページの先頭画像。先頭にあれば None。"""
    markers: dict[str, str | None] = {}
    marker: str | None = None
    for report in report_slides:
        if report.kind == "auto":
            marker = _first_bound(report.slide) or marker
        else:
            markers[report.id] = marker
    return markers


def _first_bound(slide) -> str | None:
    return next((item.asset_id for item in slide.bindings if item.asset_id), None)


def _sort_by_previous_pages(report_slides, previous: dict[str, int], frames) -> list:
    """自動ページを前回のページ順に戻す。新しい画像のページは、トレイで直前のページの後ろへ。"""
    keyed = []
    last = 0.0
    for seq, report in enumerate(report_slides):
        anchor = _anchor(report.slide, frames)
        page = previous.get(anchor) if anchor is not None else None
        if page is None:
            keyed.append(((last, 1, seq), report))
        else:
            last = float(page)
            keyed.append(((last, 0, seq), report))
    return [report for _, report in sorted(keyed, key=lambda pair: pair[0])]


def _insert_keepers(ordered, keepers, markers: dict[str, str | None]) -> tuple[list, list]:
    """手動・区切りのページを、目印の画像が載ったページの後ろへ戻す。見つからなければ末尾へ。"""
    leading = [item for item in keepers if markers.get(item.id) is None]
    pending = [item for item in keepers if markers.get(item.id) is not None]
    result = list(leading)
    placed: set[str] = set()
    for report in ordered:
        result.append(report)
        bound = {item.asset_id for item in report.slide.bindings if item.asset_id}
        for keeper in pending:
            if keeper.id not in placed and markers[keeper.id] in bound:
                result.append(keeper)
                placed.add(keeper.id)
    displaced = [item for item in pending if item.id not in placed]
    return result + displaced, displaced


def _per_slide_layouts(project, layout) -> list[dict]:
    """全体を揃えると失われる、ページごとに変えた並び。"""
    names = {item.id: item.name for item in project.layouts}
    return [
        _lost(page, "layout", names.get(report.layout_id, report.layout_id))
        for page, report in enumerate(project.report_slides, start=1)
        if report.layout_id != layout.id
    ]


def _strip_manual(project) -> None:
    """固定の印を外す。手修正は ``_restore_manual`` で画像に合わせて戻す。"""
    for report in project.report_slides:
        report.slide.title_locked = False
        for binding in report.slide.bindings:
            binding.text_locked = False
            binding.heading_locked = False
        for roi in report.slide.rois:
            roi.custom = False


def _restore_manual(
    project, manual: list[_Manual], layout, *, targets=None
) -> tuple[list[dict], list[dict]]:
    frames = _contain_frames(layout.content_master.root)
    text_ids = _text_ids(layout.content_master.root)
    # 先頭の画像が 2 枚目の枠へずれても、その画像の載ったページへ戻す。
    frame_ids = {frame.id for frame in frames}
    allowed = None if targets is None else {id(item) for item in targets}
    by_anchor: dict[str, tuple[int, object]] = {}
    for page, report in enumerate(project.report_slides, start=1):
        if allowed is not None and id(report) not in allowed:
            continue
        for binding in report.slide.bindings:
            if binding.element_id in frame_ids and binding.asset_id:
                by_anchor.setdefault(binding.asset_id, (page, report))
    lost: list[dict] = []
    moved: list[dict] = []
    for item in manual:
        hit = by_anchor.get(item.anchor) if item.anchor is not None else None
        if hit is None:
            lost.extend(item.describe())
            continue
        page, report = hit
        slide = report.slide
        kept = False
        if item.title is not None:
            slide.title = item.title
            slide.title_locked = True
            kept = True
        for saved in item.texts:
            if saved.element_id not in text_ids:
                lost.append(_lost(item.page, "caption", saved.text or ""))
                continue
            target = _text_binding(slide, saved.element_id)
            if target is None:
                target = Binding(element_id=saved.element_id)
                slide.bindings.append(target)
            target.text = saved.text
            target.text_locked = True
            kept = True
        for saved, is_contain in item.headings:
            target = _text_binding(slide, saved.element_id)
            if target is None or (is_contain and target.asset_id != saved.asset_id):
                lost.append(_lost(item.page, "heading", saved.text or saved.element_id))
                continue
            target.text = saved.text
            target.text_anchor = saved.text_anchor
            target.font_pt = saved.font_pt
            target.heading_locked = True
            kept = True
        bound = {binding.element_id: binding.asset_id for binding in slide.bindings}
        for roi, source_asset in item.rois:
            if source_asset is None or bound.get(roi.source_element_id) != source_asset:
                lost.append(_lost(item.page, "roi", roi.name))
                continue
            current = next(
                (other for other in slide.rois if other.zoom_element_id == roi.zoom_element_id),
                None,
            )
            restored = copy.copy(roi)
            restored.custom = True
            restored.id = current.id if current is not None else f"{roi.id}-r{page}"
            slide.rois = [
                other for other in slide.rois if other.zoom_element_id != roi.zoom_element_id
            ] + [restored]
            kept = True
        if kept and page != item.page:
            moved.append({"from": item.page, "to": page})
    return lost, moved


def _snapshot_formats(project, full, keeper_ids, layout) -> list[dict]:
    saved = []
    layouts = {item.id: item for item in project.layouts}
    for page, report in enumerate(full, start=1):
        if report.id in keeper_ids:
            continue
        source = layouts.get(report.layout_id)
        master = source.content_master if source is not None else project.content_master
        slide = report.slide
        formats = copy.deepcopy(slide.text_formats)
        if source is not None and source.id != layout.id and master.text_formats:
            # 別の型に揃える場合も、そのページの書式を個別設定として残す。
            for key, shared in master.text_formats.items():
                formats[key] = {**copy.deepcopy(shared), **formats.get(key, {})}
        if not formats:
            continue
        anchor = _anchor(slide, _contain_frames(master.root))
        bound = {b.element_id: b.asset_id for b in slide.bindings}
        contain = {frame.id for frame in _contain_frames(master.root)}
        for key, value in formats.items():
            kind, _, element_id = key.partition(":")
            specific = kind in {"heading", "image", "border"} and element_id in contain and bound.get(element_id)
            saved.append({
                "page": page,
                "slideId": report.id,
                "key": key,
                "value": value,
                "asset": bound.get(element_id) if specific else anchor,
                "specific": bool(specific),
            })
    return saved


def _restore_formats(saved: list[dict], ordered, layout) -> tuple[list[dict], list[dict]]:
    if not saved:
        return [], []
    frames = _contain_frames(layout.content_master.root)
    frame_ids = {frame.id for frame in frames}
    by_asset = {}
    for report in ordered:
        for binding in report.slide.bindings:
            if binding.element_id in frame_ids and binding.asset_id:
                by_asset.setdefault(binding.asset_id, (report, binding.element_id))
    lost, moved = [], []
    for item in saved:
        key = item["key"]
        kind, _, element_id = key.partition(":")
        target = None
        if item["asset"] is not None:
            hit = by_asset.get(item["asset"])
            if hit is not None:
                target, new_frame = hit
                if item["specific"]:
                    key = f"{kind}:{new_frame}"
        else:
            target = next((r for r in ordered if r.id == item["slideId"]), None)
            if target is None and item["page"] == 1 and ordered:
                target = ordered[0]
        from smart_report_builder.text_format_edit import _exists

        if target is None or not _exists(layout.content_master, key):
            lost.append(_lost(item["page"], "format", item["key"]))
            continue
        current = target.slide.text_formats.get(key)
        if current is not None and current != item["value"]:
            lost.append(_lost(item["page"], "format", item["key"]))
            continue
        target.slide.text_formats[key] = copy.deepcopy(item["value"])
    return lost, moved


def _text_ids(node) -> set[str]:
    found: set[str] = set()

    def walk(current) -> None:
        if isinstance(current, TextNode):
            found.add(current.id)
        for child in getattr(current, "children", []) or []:
            walk(child)

    walk(node)
    return found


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


def _copy_frame_headings(project, frames, *, only: set[str] | None = None) -> None:
    """拡大画像などの見出しを、個別に変えていない後続スライドへ写す。

    ``only`` を渡すと、その ID のスライドだけに写す。
    """
    frame_ids = {frame.id for frame in frames}
    first = roi_edit.master_report(project)
    slides = [item for item in project.report_slides if item.kind == "auto" and item is not first]
    if not frame_ids or first is None or not slides:
        return
    master = _heading_snapshot(first.slide, frame_ids)
    for report in slides:
        if only is not None and report.id not in only:
            continue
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
    first = roi_edit.master_report(project)
    if first is None:
        return
    slide = first.slide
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
                source_asset_id=_bound_asset(slide, source.id),
            )
        )


def _bound_asset(slide, element_id: str) -> str | None:
    return next(
        (item.asset_id for item in slide.bindings if item.element_id == element_id and item.asset_id),
        None,
    )


def _copy_zoom_regions(project, *, only: set[str] | None = None) -> None:
    """1枚目で決めた拡大のつながりを、個別に動かしていない後続スライドへ写す。

    ``only`` を渡すと、その ID のスライドだけに写す。

    拡大枠と拡大元の対応は、拡大元枠に素材がある後続スライドへ必ず残す。
    範囲の座標を写せるのは次のいずれかだけ。
    - 拡大元枠が 1 枚目と同じ ``asset_id``
    - 確認済み ``coordinate_transform`` が素材間にある
    - 拡大元の 2 つの素材の縦横比が揃っている（同じカメラの別画像を想定）

    それ以外では座標は写さず、中央 50% の初期範囲でつながりだけ残す
    （拡大元の再選択を不要にする）。
    """
    import copy

    first = roi_edit.master_report(project)
    slides = [item for item in project.report_slides if item.kind == "auto" and item is not first]
    if first is None or not slides:
        return
    assets_by_id = {asset.id: asset for asset in project.assets}
    template = first.slide.rois
    for index, report in enumerate(slides, start=2):
        if only is not None and report.id not in only:
            continue
        if any(roi.custom for roi in report.slide.rois):
            continue
        first_assets = {
            binding.element_id: binding.asset_id for binding in first.slide.bindings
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
            item.source_asset_id = target_asset_id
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
            # 同じカメラの別画像を想定し、縦横比が揃っていれば 1 枚目と同じ位置から始める。
            if item.coord_space == CoordSpace.NORMALIZED and _same_aspect(
                assets_by_id.get(source_asset_id), assets_by_id.get(target_asset_id)
            ):
                cloned.append(item)
                continue
            # 別画像で座標を写せないときも、拡大元の指定だけは残す。
            item.x, item.y, item.width, item.height = 0.25, 0.25, 0.5, 0.5
            item.coord_space = CoordSpace.NORMALIZED
            cloned.append(item)
        report.slide.rois = cloned


def _same_aspect(source, target) -> bool:
    """縦横比の差が 1% 以内か。寸法が分からない素材は揃っていないものとする。"""
    if source is None or target is None:
        return False
    if min(source.width_px, source.height_px, target.width_px, target.height_px) <= 0:
        return False
    first = source.width_px / source.height_px
    second = target.width_px / target.height_px
    return abs(first - second) <= 0.01 * first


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
    """手で固定していないタイトルと見解をテンプレートで書く。

    ``overwrite_labels`` のときは固定したものも書き直し、固定を外す。
    """
    numbered = {index: asset for index, asset in enumerate(chunk)}
    if rule.title_template and (overwrite_labels or not slide.title_locked):
        slide.title = render_label(rule.title_template, numbered, slide_number, assets=assets).text
        slide.title_locked = False
    if caption_id is None:
        return
    template = next((item.template for item in rule.text_templates if item.element_id == caption_id), "")
    if not template:
        return
    text = render_label(template, numbered, slide_number, assets=assets).text
    existing = [item for item in slide.bindings if item.element_id == caption_id]
    if existing and not overwrite_labels and existing[0].text_locked:
        return
    if existing:
        existing[0].text = text
        existing[0].text_locked = False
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
