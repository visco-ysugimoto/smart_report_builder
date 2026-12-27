"""選択した画像枠だけを自動配置へ戻す。"""

from __future__ import annotations

from smart_report_builder.layout import _is_free_canvas, _layout_slide
from smart_report_builder.models import ImageFrameNode, Rect
from smart_report_builder.text_format_edit import _nodes, page_project, pages


def _visible(element) -> Rect:
    return element.content_rect or element.frame


def _same(a: Rect, b: Rect) -> bool:
    return all(
        abs(x - y) <= 0.05
        for x, y in (
            (a.x, b.x), (a.y, b.y),
            (a.width, b.width), (a.height, b.height),
        )
    )


def _images(project) -> dict:
    return {
        e.element_id: e
        for e in _layout_slide(project).elements
        if e.kind == "image_frame"
    }


def reset_image_placement(project, element_id: str, slide_id: str | None = None) -> bool:
    from smart_report_builder import roi_edit
    from smart_report_builder.cli.pick_layout import _prepare_one_slide

    all_pages = list(pages(project))
    if slide_id:
        current = next((p for p in all_pages if p[0] == slide_id), None)
        if current is None:
            raise ValueError("スライドが見つかりません")
    else:
        active = project.active_slide_id
        current = next((p for p in all_pages if p[0] == active), None)
        if current is None:
            current = next(
                (p for p in all_pages if p[2] is project.slide),
                all_pages[0],
            )

    master = current[3]
    target = next(
        (n for n in _nodes(master.root) if isinstance(n, ImageFrameNode) and n.id == element_id),
        None,
    )
    if target is None:
        raise ValueError("対象の画像枠が見つかりません")

    key = f"image:{element_id}"
    parent = roi_edit._image_frame_parent(master.root, element_id)
    free = parent is not None and _is_free_canvas(parent)
    shared_numeric = key in master.text_formats
    local_numeric = key in current[2].text_formats

    if not free and not shared_numeric and not local_numeric:
        return False

    original_active = project.active_slide_id
    original_master = project.content_master
    original_slide = project.slide

    def restore_active():
        if original_active and any(s.id == original_active for s in project.report_slides):
            roi_edit._activate_slide(project, original_active)
        else:
            project.active_slide_id = original_active
            project.content_master = original_master
            project.slide = original_slide

    try:
        if slide_id and project.report_slides:
            shared = any(
                p[1] == current[1] and p[0] != current[0] for p in all_pages
            )
            if shared and (free or shared_numeric):
                _prepare_one_slide(project, slide_id)
            else:
                roi_edit._activate_slide(project, slide_id)
        elif project.report_slides:
            roi_edit._activate_slide(project, current[0])

        master = project.content_master
        changed = False

        if key in master.text_formats:
            master.text_formats.pop(key)
            changed = True
        if key in project.slide.text_formats:
            project.slide.text_formats.pop(key)
            changed = True

        parent = roi_edit._image_frame_parent(master.root, element_id)
        if parent is not None and _is_free_canvas(parent):
            frames = [c for c in parent.children if isinstance(c, ImageFrameNode)]
            target = next(f for f in frames if f.id == element_id)

            def automatic(p):
                previous = [
                    (f, f.free_rect, f.free_rect_image_only, f.auto_placement)
                    for f in frames
                ]
                try:
                    for f in frames:
                        f.free_rect = None
                        f.free_rect_image_only = False
                        f.auto_placement = False
                    return _images(p)
                finally:
                    for f, rect, only, auto in previous:
                        f.free_rect = rect
                        f.free_rect_image_only = only
                        f.auto_placement = auto

            if not target.auto_placement:
                # 並びを手動配置のまま保つため、他の画像の位置は変えない。
                if target.free_rect is None:
                    target.free_rect = Rect(0, 0, 1, 1)
                target.auto_placement = True
                changed = True

            # 同じ並びの全画像が自動配置と同じなら、並び全体を自動配置に戻す。
            related = [
                page_project(project, slide, m)
                for _, _, slide, m in pages(project)
                if m is master
            ] or [project]
            can_clear = True
            for p in related:
                p_auto = automatic(p)
                p_now = _images(p)
                for f in frames:
                    a = p_auto.get(f.id)
                    b = p_now.get(f.id)
                    if a is None or b is None or not _same(_visible(a), _visible(b)):
                        can_clear = False
                        break
                if not can_clear:
                    break

            if can_clear:
                for f in frames:
                    f.free_rect = None
                    f.free_rect_image_only = False
                    f.auto_placement = False
                changed = True
        return changed
    finally:
        restore_active()
