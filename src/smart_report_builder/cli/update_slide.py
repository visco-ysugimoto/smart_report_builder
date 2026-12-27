"""展開後の個別スライドを更新する。タイトル、見解、画像の差し替え、枠の役割を扱う。"""

from __future__ import annotations

import argparse
import sys

from smart_report_builder.project_store import load_project
from smart_report_builder import roi_edit
from smart_report_builder.roi_edit import save_outputs
from smart_report_builder.models import (
    Binding,
    CoordSpace,
    FitMode,
    ImageFrameNode,
    Project,
    Rect,
    ReportSlide,
    Roi,
    SlideInstance,
    StackNode,
    TextNode,
)
from smart_report_builder.practical import record_roi_move, set_image_frame_kind


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="edit-slide",
        description="Update a single slide: title, caption, binding, role",
    )
    parser.add_argument("project")
    parser.add_argument("--slide")
    parser.add_argument("--title")
    parser.add_argument("--caption")
    parser.add_argument("--bind", nargs=2, metavar=("FRAME_ID", "ASSET_ID"))
    parser.add_argument("--unbind")
    parser.add_argument("--unbind-target", nargs=3, action="append", metavar=("SLIDE", "FRAME", "ASSET"))
    parser.add_argument("--role", nargs=2, metavar=("FRAME_ID", "ROLE"))
    parser.add_argument("--zoom-from", nargs=2, metavar=("ZOOM_ID", "SOURCE_ID"))
    parser.add_argument("--zoom-move", nargs=3, metavar=("ZOOM_ID", "X", "Y"))
    parser.add_argument("--zoom-rect", nargs=5, metavar=("ZOOM_ID", "X", "Y", "WIDTH", "HEIGHT"))
    parser.add_argument("--heading", nargs=2, metavar=("FRAME_ID", "TEXT"))
    parser.add_argument("--heading-place", nargs=2, metavar=("FRAME_ID", "PLACE"))
    parser.add_argument("--heading-size", nargs=2, metavar=("FRAME_ID", "PT"))
    parser.add_argument("--caption-place", choices=("above", "below"))
    parser.add_argument("--caption-use", choices=("on", "off"))
    parser.add_argument("--caption-height", metavar="PT")
    parser.add_argument("--text-size", nargs=2, metavar=("TEXT_ID", "PT"))
    parser.add_argument("--add-text", action="store_true")
    parser.add_argument("--text", default="テキスト")
    parser.add_argument("--text-box", nargs=5, metavar=("TEXT_ID", "X", "Y", "W", "H"))
    parser.add_argument("--text-body", nargs=2, metavar=("TEXT_ID", "TEXT"))
    parser.add_argument("--text-border", nargs=2, metavar=("TEXT_ID", "COLOR"))
    parser.add_argument("--text-color", nargs=2, metavar=("TEXT_ID", "COLOR"))
    parser.add_argument("--zoom-color", nargs=2, metavar=("ZOOM_ID", "COLOR"))
    parser.add_argument("--remove-text")
    parser.add_argument(
        "--unlock",
        action="append",
        metavar="TARGET",
        help="手修正の固定を外す: title / caption / text:ID / heading:FRAME / zoom:ZOOM",
    )
    parser.add_argument(
        "--scope",
        choices=("slide", "layout"),
        default="slide",
        help="layout のとき、タイトル・見解・見出し・拡大範囲を同じ型の全スライドへ書く",
    )
    parser.add_argument("--layout")
    parser.add_argument("--pptx")
    return parser.parse_args(argv)


def run(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        project = load_project(args.project)
        slide_id = apply_edit(project, args)
        save_outputs(project, args.project, args.layout, args.pptx, record_undo=True)
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(f"updated {slide_id}")
    return 0


def apply_edit(project: Project, args: argparse.Namespace) -> str:
    slide = _resolve_slide(project, args.slide)
    if args.unbind_target:
        targets = []
        for slide_id, frame_id, asset_id in args.unbind_target:
            target = _resolve_slide(project, slide_id)
            if not project.report_slides and slide_id != target.id:
                raise ValueError("スライドが見つかりません")
            binding = next((item for item in target.bindings if item.element_id == frame_id), None)
            if binding is None or binding.asset_id != asset_id:
                raise ValueError("画像枠の割当が変更されています")
            targets.append(binding)
        for binding in targets:
            binding.asset_id = None
    shared = args.scope == "layout"
    if args.title is not None:
        if shared:
            _store_layout_templates(project, slide, title=args.title)
        elif args.title != slide.title:
            slide.title = args.title
            slide.title_locked = True
    if args.caption is not None:
        if shared:
            _store_layout_templates(project, slide, caption=args.caption)
        else:
            _set_caption(project, slide, args.caption)
    if args.bind:
        frame_id, asset_id = args.bind
        if not any(asset.id == asset_id for asset in project.assets):
            raise ValueError("割当先の素材が見つからない")
        _set_binding(slide, frame_id, asset_id=asset_id)
    if args.unbind:
        _clear_binding(slide, args.unbind)
    if args.role:
        frame_id, role = args.role
        # 役割は master に属するため、slide を 1 枚だけ編集するときにも
        # master を更新して全スライドに影響する点に注意。
        set_image_frame_kind(project, frame_id, role)
    if args.zoom_from:
        zoom_id, source_id = args.zoom_from
        _link_zoom(project, slide, zoom_id, source_id)
    targets = _same_layout_slides(project, slide) if shared else [slide]
    if args.zoom_move:
        zoom_id, raw_x, raw_y = args.zoom_move
        _move_zoom_in(project, targets, zoom_id, float(raw_x), float(raw_y))
    if args.zoom_rect:
        zoom_id, raw_x, raw_y, raw_width, raw_height = args.zoom_rect
        _move_zoom_in(
            project,
            targets,
            zoom_id,
            float(raw_x),
            float(raw_y),
            width=float(raw_width),
            height=float(raw_height),
        )
    if args.heading_place and args.heading_place[1] not in {"above", "below"}:
        raise ValueError("見出しの位置は上か下です")
    for target in targets:
        lock = not shared and _is_later_slide(project, target)
        if args.heading:
            frame_id, text = args.heading
            _set_binding(target, frame_id, text=text, lock_heading=lock)
        if args.heading_place:
            frame_id, place = args.heading_place
            _set_binding(target, frame_id, text_anchor=place, lock_heading=lock)
        if args.heading_size:
            frame_id, raw_size = args.heading_size
            _set_binding(target, frame_id, font_pt=_text_size(raw_size), lock_heading=lock)
        if shared:
            for frame_id in {
                item[0] for item in (args.heading, args.heading_place, args.heading_size) if item
            }:
                for binding in target.bindings:
                    if binding.element_id == frame_id:
                        binding.heading_locked = False
    if args.caption_place:
        _set_caption_place(project, args.caption_place)
    if args.caption_use:
        _set_caption_shown(project, args.caption_use == "on")
    if args.caption_height is not None:
        _set_caption_height(project, slide, args.caption_height)
    if args.text_size:
        text_id, raw_size = args.text_size
        _set_text_size(project, text_id, _text_size(raw_size))
    if args.add_text:
        _add_free_text(project, args.text)
    if args.text_box:
        text_id, raw_x, raw_y, raw_w, raw_h = args.text_box
        _move_free_text(
            project,
            text_id,
            float(raw_x),
            float(raw_y),
            float(raw_w),
            float(raw_h),
        )
    if args.text_body:
        text_id, body = args.text_body
        _set_free_text(project, slide, text_id, body)
    if args.text_border:
        text_id, color = args.text_border
        _set_text_border(project, text_id, color)
    if args.text_color:
        text_id, color = args.text_color
        _set_text_color(project, text_id, color)
    if args.zoom_color:
        zoom_id, color = args.zoom_color
        if shared:
            for target in targets:
                if any(roi.zoom_element_id == zoom_id for roi in target.rois):
                    _set_zoom_color(target, zoom_id, color)
        else:
            _set_zoom_color(slide, zoom_id, color)
    if args.remove_text:
        _remove_free_text(project, args.remove_text)
    for target in args.unlock or []:
        _unlock(project, slide, target)
    _sync_text_formats(project, slide, args)
    return slide.id


def _sync_text_formats(project: Project, slide: SlideInstance, args: argparse.Namespace) -> None:
    """従来の入力欄やキャンバス操作を、保存済みの書式にも反映する。個別修正は保つ。"""
    from smart_report_builder.text_format_edit import _merge

    report = _report_for(project, slide)
    master = project.content_master
    if report is not None:
        layout = next((item for item in project.layouts if item.id == report.layout_id), None)
        if layout is not None:
            master = layout.content_master

    def update(key: str, changes: dict | None, remove: tuple[str, ...] = (), *, individual=False):
        shared = master.text_formats.get(key)
        local = slide.text_formats.get(key)
        if individual:
            if local is None and shared is None:
                return
            if local is None:
                local = slide.text_formats.setdefault(key, {})
            target = local
        else:
            target = shared
        if target is None:
            if not individual and changes:
                # 他ページだけの個別修正は残し、現在ページに共通設定がなければ従来値を使う。
                return
            return
        for name in remove:
            target.pop(name, None)
        if changes:
            merged = _merge(target, changes)
            target.clear()
            target.update(merged)
        if individual and not local:
            slide.text_formats.pop(key, None)
        elif not individual and shared is not None and not shared:
            master.text_formats.pop(key, None)

    if args.text_size:
        update(f"text:{args.text_size[0]}", {"fontPt": float(args.text_size[1])})
    if args.text_color:
        update(f"text:{args.text_color[0]}", {"color": _normalize_color(args.text_color[1], allow_none=False)})
    if args.heading_size:
        frame_id = args.heading_size[0]
        size = float(args.heading_size[1])
        individual = args.scope != "layout" and _is_later_slide(project, slide)
        key = f"heading:{frame_id}"
        if individual:
            if key in slide.text_formats or key in master.text_formats:
                slide.text_formats.setdefault(key, {})["fontPt"] = size
        else:
            update(key, {"fontPt": size})
    if args.heading_place:
        key = f"heading:{args.heading_place[0]}"
        individual = args.scope != "layout" and _is_later_slide(project, slide)
        if not individual:
            update(key, None, ("rect", "gap"))
        elif key in slide.text_formats:
            for name in ("rect", "gap"):
                slide.text_formats[key].pop(name, None)
            if not slide.text_formats[key]:
                slide.text_formats.pop(key, None)
    if args.caption_height is not None or args.caption_place:
        caption = _find_caption(master.root)
        if caption is not None:
            key = f"text:{caption.id}"
            if args.caption_height is not None:
                update(key, {"height": float(caption.height_pt), "heightMode": "fixed"})
            if args.caption_place:
                update(key, None, ("rect", "gap"))
    if args.text_box:
        text_id, x, y, width, height = args.text_box
        key = f"text:{text_id}"
        shared = master.text_formats.get(key)
        if shared is not None:
            for name in ("rect", "height", "heightMode", "gap"):
                shared.pop(name, None)
            if not shared:
                master.text_formats.pop(key, None)
        local = slide.text_formats.get(key)
        if local is not None:
            for name in ("rect", "height", "heightMode", "gap"):
                local.pop(name, None)
            if not local:
                slide.text_formats.pop(key, None)
    if args.remove_text:
        key = f"text:{args.remove_text}"
        master.text_formats.pop(key, None)
        for current in [project.slide, *[item.slide for item in project.report_slides]]:
            current.text_formats.pop(key, None)


def _report_for(project: Project, slide: SlideInstance) -> ReportSlide | None:
    return next((item for item in project.report_slides if item.slide is slide), None)


def _same_layout_slides(project: Project, slide: SlideInstance) -> list[SlideInstance]:
    """編集中のスライドと同じ型を使うスライド。編集中のスライドを先頭にする。"""
    report = _report_for(project, slide)
    if report is None:
        return [slide]
    others = [
        item.slide
        for item in project.report_slides
        if item.layout_id == report.layout_id and item.slide is not slide
    ]
    return [slide, *others]


def _move_zoom_in(
    project: Project,
    targets: list[SlideInstance],
    zoom_id: str,
    x: float,
    y: float,
    *,
    width: float | None = None,
    height: float | None = None,
) -> None:
    """拡大範囲を動かす。複数のスライドのときは全てへ同じ範囲を書き、個別の印を外す。"""
    head, *rest = targets
    _move_zoom(project, head, zoom_id, x, y, width=width, height=height)
    if not rest:
        return
    for target in targets:
        roi = next((item for item in target.rois if item.zoom_element_id == zoom_id), None)
        if roi is None or roi.coord_space != CoordSpace.NORMALIZED:
            continue
        if target is not head:
            _move_zoom(project, target, zoom_id, x, y, width=width, height=height)
        roi.custom = False


def _store_layout_templates(
    project: Project,
    slide: SlideInstance,
    *,
    title: str | None = None,
    caption: str | None = None,
) -> None:
    """入力をテンプレートとして保存し、同じ型の固定していないスライドを書き直す。"""
    from smart_report_builder.cli import expand, pick_templates

    rule = project.content_master.assignment_rule
    caption_node = pick_templates._caption_node(project.content_master.root)
    current_caption = ""
    if rule is not None and caption_node is not None:
        current_caption = next(
            (item.template for item in rule.text_templates if item.element_id == caption_node.id),
            "",
        )
    pick_templates._store(
        project,
        title=title if title is not None else (rule.title_template if rule is not None else ""),
        caption=caption if caption is not None else current_caption,
    )
    report = _report_for(project, slide)
    if report is None:
        return
    targets = [item for item in project.report_slides if item.layout_id == report.layout_id]
    if title is not None:
        report.slide.title_locked = False
    if caption is not None and caption_node is not None:
        for binding in report.slide.bindings:
            if binding.element_id == caption_node.id:
                binding.text_locked = False
    expand.rerender_labels(project, targets)


def _unlock(project: Project, slide: SlideInstance, target: str) -> None:
    """手修正の固定を外し、テンプレートや 1 枚目の設定へ戻す。"""
    from smart_report_builder.cli import expand

    kind, _, element_id = target.partition(":")
    report = _report_for(project, slide)
    if kind == "title":
        slide.title_locked = False
    elif kind in {"caption", "text"}:
        if kind == "caption":
            element_id = _caption_element_id(project) or ""
        for binding in slide.bindings:
            if binding.element_id == element_id:
                binding.text_locked = False
    elif kind == "heading":
        binding = next((item for item in slide.bindings if item.element_id == element_id), None)
        if binding is None:
            return
        binding.heading_locked = False
        if project.report_slides and _is_later_slide(project, slide):
            master = next(
                (
                    item
                    for item in roi_edit.master_report(project).slide.bindings
                    if item.element_id == element_id
                ),
                None,
            )
            binding.text = None if master is None else master.text
            binding.text_anchor = None if master is None else master.text_anchor
            binding.font_pt = None if master is None else master.font_pt
        return
    elif kind == "zoom":
        for roi in slide.rois:
            if roi.zoom_element_id == element_id:
                roi.custom = False
        if report is not None and not any(roi.custom for roi in slide.rois):
            expand._copy_zoom_regions(project, only={report.id})
        return
    else:
        raise ValueError("固定を外す対象は title / caption / text:ID / heading:FRAME / zoom:ZOOM です")
    if report is not None and kind in {"title", "caption"}:
        expand.rerender_labels(project, [report])


def _resolve_slide(project: Project, slide_id: str | None) -> SlideInstance:
    if project.report_slides:
        if slide_id:
            item = next((s for s in project.report_slides if s.id == slide_id), None)
            if item is None:
                raise ValueError("スライドが見つからない")
            return item.slide
        return project.slide if project.active_slide_id is None else _active(project).slide
    return project.slide


def _active(project: Project) -> ReportSlide:
    for item in project.report_slides:
        if item.id == project.active_slide_id:
            return item
    return project.report_slides[0]


def _set_caption(project: Project, slide: SlideInstance, text: str) -> None:
    caption_id = _caption_element_id(project)
    if caption_id is None:
        raise ValueError("説明枠がありません")
    _set_locked_text(slide, caption_id, text)


def _set_locked_text(slide: SlideInstance, element_id: str, text: str) -> None:
    """文章を書き、変わったときだけ手修正の印を付ける。"""
    current = next((item for item in slide.bindings if item.element_id == element_id), None)
    if current is not None and (current.text or "") == text:
        return
    _set_binding(slide, element_id, text=text)
    for binding in slide.bindings:
        if binding.element_id == element_id:
            binding.text_locked = True


def _caption_element_id(project: Project) -> str | None:
    from smart_report_builder.models import TextNode

    def walk(node) -> str | None:
        if isinstance(node, TextNode) and node.role_id == "caption":
            return node.id
        for child in getattr(node, "children", []) or []:
            found = walk(child)
            if found:
                return found
        return None

    return walk(project.content_master.root)


def _is_later_slide(project: Project, slide: SlideInstance) -> bool:
    first = roi_edit.master_report(project) if project.report_slides else None
    return first is not None and first.slide is not slide


def _set_binding(
    slide: SlideInstance,
    element_id: str,
    *,
    asset_id: str | None = None,
    text: str | None = None,
    text_anchor: str | None = None,
    font_pt: float | None = None,
    lock_heading: bool = False,
) -> None:
    existing = [b for b in slide.bindings if b.element_id == element_id]
    if not existing:
        slide.bindings.append(
            Binding(
                element_id=element_id,
                asset_id=asset_id,
                text=text,
                text_anchor=text_anchor,
                font_pt=font_pt,
                heading_locked=lock_heading,
            )
        )
        return
    binding = existing[0]
    if asset_id is not None:
        binding.asset_id = asset_id
    if text is not None:
        binding.text = text
    if text_anchor is not None:
        binding.text_anchor = text_anchor
    if font_pt is not None:
        binding.font_pt = font_pt
    if lock_heading and (text is not None or text_anchor is not None or font_pt is not None):
        binding.heading_locked = True


_TEXT_SIZES = {9.0, 10.0, 11.0, 12.0, 14.0, 16.0, 18.0, 22.0, 28.0, 36.0}


def _text_size(raw: str) -> float:
    try:
        size = float(raw)
    except ValueError as exc:
        raise ValueError("文字サイズは 9, 10, 11, 12, 14, 16, 18, 22, 28, 36 のいずれかです") from exc
    if size not in _TEXT_SIZES:
        raise ValueError("文字サイズは 9, 10, 11, 12, 14, 16, 18, 22, 28, 36 のいずれかです")
    return size


def _set_caption_place(project: Project, place: str) -> None:
    node = _find_caption(project.content_master.root)
    if node is None:
        raise ValueError("説明枠がありません")
    node.place = "before" if place == "above" else "after"


def _set_caption_shown(project: Project, shown: bool) -> None:
    node = _find_caption(project.content_master.root)
    if node is None:
        raise ValueError("説明枠がありません")
    node.shown = shown


_MIN_CAPTION_HEIGHT = 28.0
_MAX_CAPTION_HEIGHT = 360.0


def _set_caption_height(project: Project, slide: SlideInstance, raw: str) -> None:
    try:
        height = float(raw)
    except ValueError as exc:
        raise ValueError("説明文の縦幅が数値ではない") from exc
    node = _find_caption(_layout_root(project, slide))
    if node is None:
        raise ValueError("説明枠がありません")
    node.height_pt = min(max(height, _MIN_CAPTION_HEIGHT), _MAX_CAPTION_HEIGHT)


def _layout_root(project: Project, slide: SlideInstance):
    for item in project.report_slides:
        if item.slide is slide:
            layout = next((candidate for candidate in project.layouts if candidate.id == item.layout_id), None)
            if layout is not None:
                return layout.content_master.root
    return project.content_master.root


def _set_text_size(project: Project, text_id: str, size: float) -> None:
    node = _find_text(project.content_master.root, text_id)
    if node is None:
        raise ValueError("テキストが見つからない")
    node.font_pt = size


def _normalize_color(raw: str, *, allow_none: bool) -> str | None:
    value = (raw or "").strip()
    if not value or value.lower() == "none":
        if allow_none:
            return None
        raise ValueError("色に none は使えません")
    hex_value = value[1:] if value.startswith("#") else value
    if len(hex_value) != 6 or any(ch not in "0123456789abcdefABCDEF" for ch in hex_value):
        raise ValueError("色は #RRGGBB か none です")
    return f"#{hex_value.upper()}"


def _set_text_border(project: Project, text_id: str, color: str) -> None:
    normalized = _normalize_color(color, allow_none=True)
    roots = [project.content_master.root, *[item.content_master.root for item in project.layouts]]
    updated = False
    for root in roots:
        node = _find_text(root, text_id)
        if node is None:
            continue
        node.border_color = normalized
        updated = True
    if not updated:
        raise ValueError("テキストが見つからない")


def _set_text_color(project: Project, text_id: str, color: str) -> None:
    normalized = _normalize_color(color, allow_none=False)
    roots = [project.content_master.root, *[item.content_master.root for item in project.layouts]]
    updated = False
    for root in roots:
        node = _find_text(root, text_id)
        if node is None:
            continue
        node.font_color = normalized
        updated = True
    if not updated:
        raise ValueError("テキストが見つからない")


def _set_zoom_color(slide: SlideInstance, zoom_id: str, color: str) -> None:
    roi = next((item for item in slide.rois if item.zoom_element_id == zoom_id), None)
    if roi is None:
        raise ValueError("拡大枠の ROI が見つからない")
    roi.line_color = _normalize_color(color, allow_none=False)


def _clear_binding(slide: SlideInstance, element_id: str) -> None:
    """画像の割当だけ外す。見出しなど枠の他の設定は残す。"""
    for binding in slide.bindings:
        if binding.element_id == element_id:
            binding.asset_id = None
            return


def _link_zoom(project: Project, slide: SlideInstance, zoom_id: str, source_id: str) -> None:
    """拡大枠がどの画像枠のどの範囲を見せるかを決める。

    範囲は元画像の中央 50% を初期値にする。拡大元を変えたときだけ範囲を戻す。
    """
    if source_id == "-":
        slide.rois = [roi for roi in slide.rois if roi.zoom_element_id != zoom_id]
        return
    zoom = _find_frame(project.content_master.root, zoom_id)
    source = _find_frame(project.content_master.root, source_id)
    if zoom is None or zoom.fit_mode != FitMode.ROI:
        raise ValueError("拡大画像の枠を選んでください")
    if source is None or source.fit_mode != FitMode.CONTAIN:
        raise ValueError("拡大元は通常の画像枠です")
    if zoom.id == source.id:
        raise ValueError("拡大元に同じ枠は選べません")
    current = next((roi for roi in slide.rois if roi.zoom_element_id == zoom.id), None)
    others = [roi for roi in slide.rois if roi.zoom_element_id != zoom.id]
    if current is None:
        current = Roi(
            id=_next_roi_id(project),
            name=f"{source.display_name}の拡大",
            source_element_id=source.id,
            zoom_element_id=zoom.id,
            x=0.25,
            y=0.25,
            width=0.5,
            height=0.5,
            coord_space=CoordSpace.NORMALIZED,
        )
    else:
        if current.source_element_id != source.id:
            current.x, current.y, current.width, current.height = 0.25, 0.25, 0.5, 0.5
        current.source_element_id = source.id
        current.zoom_element_id = zoom.id
        current.name = f"{source.display_name}の拡大"
    if _is_later_slide(project, slide):
        current.custom = True
    current.source_asset_id = _bound_asset(slide, source.id)
    slide.rois = [*others, current]


def _move_zoom(
    project: Project,
    slide: SlideInstance,
    zoom_id: str,
    x: float,
    y: float,
    *,
    width: float | None = None,
    height: float | None = None,
) -> None:
    """拡大範囲を、元画像に対する正規化座標で置き換える。幅と高さの省略時は現状を保つ。"""
    roi = next((item for item in slide.rois if item.zoom_element_id == zoom_id), None)
    if roi is None:
        raise ValueError("拡大範囲がありません")
    if roi.coord_space != CoordSpace.NORMALIZED:
        raise ValueError("この拡大範囲は移動できません")
    roi.width = _clamp_size(roi.width if width is None else width)
    roi.height = _clamp_size(roi.height if height is None else height)
    roi.x = _clamp_origin(x, roi.width)
    roi.y = _clamp_origin(y, roi.height)
    if _is_later_slide(project, slide):
        roi.custom = True
    roi.source_asset_id = _bound_asset(slide, roi.source_element_id)
    record_roi_move(project, roi)


def _bound_asset(slide: SlideInstance, element_id: str) -> str | None:
    return next(
        (item.asset_id for item in slide.bindings if item.element_id == element_id and item.asset_id),
        None,
    )


def _clamp_origin(value: float, size: float) -> float:
    limit = max(0.0, 1.0 - size)
    return min(max(0.0, value), limit)


def _clamp_size(value: float) -> float:
    return min(max(_MIN_ZOOM_SIZE, value), 1.0)


_MIN_ZOOM_SIZE = 0.02


def _add_free_text(project: Project, text: str) -> None:
    root = project.content_master.root
    if not isinstance(root, StackNode):
        raise ValueError("この配置にはテキストを追加できません")
    number = 1
    while _find_text(root, f"text-free-{number}") is not None:
        number += 1
    root.children.append(
        TextNode(
            id=f"text-free-{number}",
            role_id="note",
            display_name="テキスト",
            text=text,
            height_pt=28,
            free_rect=Rect(0.58, 0.06, 0.34, 0.12),
        )
    )


def _move_free_text(project: Project, text_id: str, x: float, y: float, width: float, height: float) -> None:
    node = _find_text(project.content_master.root, text_id)
    if node is None:
        raise ValueError("テキストが見つからない")
    from smart_report_builder.layout import _content_bounds

    bounds = _content_bounds(project.design_master)
    if bounds.width <= 0 or bounds.height <= 0:
        raise ValueError("テキストを置く領域がありません")
    node.free_rect = Rect(
        (x - bounds.x) / bounds.width,
        (y - bounds.y) / bounds.height,
        width / bounds.width,
        height / bounds.height,
    )


def _remove_free_text(project: Project, text_id: str) -> None:
    node = _find_text(project.content_master.root, text_id)
    if node is None or node.role_id != "note":
        raise ValueError("削除できるのは追加したテキストです")
    if not _detach_text(project.content_master.root, text_id):
        raise ValueError("テキストが見つからない")
    slides = [item.slide for item in project.report_slides] or [project.slide]
    if all(item is not project.slide for item in slides):
        slides.append(project.slide)
    for current in slides:
        current.bindings = [item for item in current.bindings if item.element_id != text_id]


def _detach_text(node, text_id: str) -> bool:
    children = getattr(node, "children", None)
    if not children:
        return False
    for child in list(children):
        if isinstance(child, TextNode) and child.id == text_id:
            children.remove(child)
            return True
        if _detach_text(child, text_id):
            return True
    return False


def _set_free_text(project: Project, slide: SlideInstance, text_id: str, text: str) -> None:
    node = _find_text(project.content_master.root, text_id)
    if node is None:
        raise ValueError("テキストが見つからない")
    node.text = text
    _set_locked_text(slide, text_id, text)


def _find_caption(node) -> TextNode | None:
    if isinstance(node, TextNode) and node.role_id == "caption":
        return node
    for child in getattr(node, "children", []) or []:
        found = _find_caption(child)
        if found is not None:
            return found
    return None


def _find_text(node, text_id: str) -> TextNode | None:
    if isinstance(node, TextNode) and node.id == text_id:
        return node
    for child in getattr(node, "children", []) or []:
        found = _find_text(child, text_id)
        if found is not None:
            return found
    return None


def _find_frame(node, frame_id: str) -> ImageFrameNode | None:
    if isinstance(node, ImageFrameNode) and node.id == frame_id:
        return node
    for child in getattr(node, "children", []) or []:
        found = _find_frame(child, frame_id)
        if found is not None:
            return found
    return None


def _next_roi_id(project: Project) -> str:
    slides = [item.slide for item in project.report_slides] or [project.slide]
    used = {roi.id for slide in slides for roi in slide.rois}
    number = 1
    while f"roi-{number}" in used:
        number += 1
    return f"roi-{number}"
