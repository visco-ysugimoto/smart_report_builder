"""UI にも PPTX にも依存しない配置計算。

入力が同じなら同じ LayoutResult を返す。role 名では分岐しない。
はみ出しや未割当は検出する。通常の画像はトリミングしない。
矩形 ROI を指定した拡大枠だけ、元画像上のその範囲を表示する。
注釈がある ROI には、隣の文字枠とそこへ結ぶ接続線を足す。文字は短縮しない。
"""

from __future__ import annotations

import re
import unicodedata
from dataclasses import replace

from smart_report_builder.fit import contain_rect, map_normalized_rect
from smart_report_builder.image_marks import image_mark_fields
from smart_report_builder.models import (
    LAYOUT_SCHEMA_VERSION,
    SCHEMA_VERSION,
    Asset,
    Binding,
    CoordSpace,
    DesignMaster,
    Element,
    FitMode,
    GridNode,
    ImageFrameNode,
    Inheritance,
    LayoutResult,
    LayoutViolation,
    PlacedElement,
    Point,
    Project,
    Rect,
    Roi,
    StackDirection,
    StackNode,
    TableNode,
    TextNode,
    preview_mode_of,
)

_EPS = 1e-6
_MIN_FRAME_PT = 48.0


class UnsupportedFitModeError(ValueError):
    """cover など、未対応の表示モード。元画像の無断トリミングはしない。"""


def layout_slide(project: Project) -> LayoutResult:
    result = _layout_slide(project)
    from smart_report_builder.text_format import (
        add_default_formats,
        add_image_borders,
        apply_formats,
    )

    keys = (
        project.content_master.text_formats.keys()
        | project.slide.text_formats.keys()
    )
    if any(not key.startswith("border:") for key in keys):
        result = apply_formats(project, result)
    result = add_default_formats(project, result)
    if any(key.startswith("border:") for key in keys):
        result = add_image_borders(project, result)
    if project.design_master.template_path:
        from smart_report_builder.title_preview import add_title_preview

        result = add_title_preview(project, result)
    return result


def _layout_slide(project: Project) -> LayoutResult:
    if project.schema_version != SCHEMA_VERSION:
        raise ValueError(f"unsupported schemaVersion: {project.schema_version}")

    design = project.design_master
    violations: list[LayoutViolation] = []
    if project.content_master.design_master_id != design.id:
        violations.append(
            LayoutViolation(
                code="design_mismatch",
                element_id=project.content_master.id,
                message="内容マスターが参照するデザインマスターと一致しない",
            )
        )
    if project.slide.content_master_id != project.content_master.id:
        violations.append(
            LayoutViolation(
                code="master_mismatch",
                element_id=project.slide.id,
                message="スライドが参照する内容マスターと一致しない",
            )
        )

    assets = {asset.id: asset for asset in project.assets}
    bindings = _bindings_by_element(project.slide.bindings, violations)
    elements: list[PlacedElement] = []
    image_assets: dict[str, Asset] = {}
    bounds = _content_bounds(design)
    _place(
        project.content_master.root,
        bounds,
        assets,
        bindings,
        elements,
        violations,
        image_assets,
    )
    note_bounds = bounds if design.body is not None else Rect(0, 0, design.slide_width_pt, design.slide_height_pt)
    before_rois = list(elements)
    violation_count = len(violations)
    _apply_rois(elements, project, image_assets, violations, note_bounds)
    if _arrange_headings(project, elements, image_assets, violations):
        # 画像の位置が変わった場合は、拡大範囲も新しい位置に合わせて作り直す。
        adjusted = {
            element.element_id: element
            for element in elements
            if element.kind == "image_frame"
        }
        elements[:] = [
            adjusted.get(element.element_id, element)
            for element in before_rois
        ]
        del violations[violation_count:]
        _apply_rois(elements, project, image_assets, violations, note_bounds, preserve_zoom=True)
    reset_groups = _reset_image_groups(project.content_master.root)
    if reset_groups:
        saved = [
            (frame, frame.free_rect, frame.free_rect_image_only, frame.auto_placement)
            for group in reset_groups
            for frame in group.children
            if isinstance(frame, ImageFrameNode)
        ]
        try:
            for frame, _, _, _ in saved:
                frame.free_rect = None
                frame.free_rect_image_only = False
                frame.auto_placement = False
            automatic = _layout_slide(project)
        finally:
            for frame, rect, only, auto in saved:
                frame.free_rect = rect
                frame.free_rect_image_only = only
                frame.auto_placement = auto
        reset_ids = {
            frame.id for frame, rect, _, auto in saved if auto and rect is not None
        }
        automatic_images = {
            e.element_id: e
            for e in automatic.elements
            if e.kind == "image_frame" and e.element_id in reset_ids
        }
        elements[:] = [
            automatic_images.get(e.element_id, e) if e.kind == "image_frame" else e
            for e in elements
            if e.kind not in _OVERLAY_KINDS
        ]
        # ROI の表示を、戻した画像の位置に合わせて作り直す。
        del violations[violation_count:]
        _apply_rois(
            elements, project, image_assets, violations, note_bounds,
            preserve_zoom=True,
        )
    _render_heading_templates(project, elements)
    _annotate_geometry(elements, design, violations)
    title_text = project.slide.title.strip()
    if design.orientation:
        title_text = title_text or design.page_title or "撮像画像"
    else:
        title_text = title_text or None
    title_frame = design.title_frame
    if title_text and title_frame is None:
        title_frame = Rect(
            x=design.margin_pt,
            y=8,
            width=max(0.0, design.slide_width_pt - (2 * design.margin_pt)),
            height=28,
        )
    if title_text and "{" in title_text:
        by_id = {asset.id: asset for asset in project.assets}
        bindings_by_id = {item.element_id: item for item in project.slide.bindings}
        numbered: dict[int, Asset | None] = {}
        for index, frame_id in enumerate(_contain_frame_ids(project.content_master.root)):
            binding = bindings_by_id.get(frame_id)
            numbered[index] = (
                by_id.get(binding.asset_id)
                if binding is not None and binding.asset_id
                else None
            )
        title_text = _render_free_text(
            title_text, numbered, _slide_number(project), project.assets
        )
    return LayoutResult(
        schema_version=LAYOUT_SCHEMA_VERSION,
        slide_width_pt=design.slide_width_pt,
        slide_height_pt=design.slide_height_pt,
        elements=elements,
        violations=violations,
        preview_mode=preview_mode_of(elements),
        template_path=design.template_path,
        chrome_image=design.chrome_image,
        title_text=title_text,
        title_frame=title_frame,
        title_font=design.title_font,
        title_font_pt=design.title_font_pt,
        title_color=design.title_color,
        title_shape_name=design.title_shape_name,
    )


def _render_heading_templates(project: Project, elements: list[PlacedElement]) -> None:
    """見出しの {page} や {comment} を、このスライドの画像に合わせて表示文字にする。"""
    from smart_report_builder.ordered_assignment import render_label

    order = _contain_frame_ids(project.content_master.root)
    by_id = {asset.id: asset for asset in project.assets}
    bindings = {item.element_id: item for item in project.slide.bindings}
    numbered: dict[int, Asset | None] = {}
    for index, frame_id in enumerate(order):
        binding = bindings.get(frame_id)
        asset = None
        if binding is not None and binding.asset_id:
            asset = by_id.get(binding.asset_id)
        numbered[index] = asset
    slide_number = _slide_number(project)
    index_of = {frame_id: index for index, frame_id in enumerate(order)}
    for index, element in enumerate(elements):
        template = element.text or ""
        free_text = element.kind == "text" and element.role_id in {"note", "caption"}
        if (element.kind != "image_frame" and not free_text) or "{" not in template:
            continue
        if free_text:
            rendered = _render_free_text(template, numbered, slide_number, project.assets)
            elements[index] = replace(element, rendered_text=rendered)
            continue
        focus = index_of.get(element.element_id)
        if focus is None and element.source_element_id:
            focus = index_of.get(element.source_element_id)
        rendered = render_label(
            template,
            numbered,
            slide_number,
            focus=focus,
            assets=project.assets,
        ).text
        elements[index] = replace(element, rendered_text=rendered)


def _render_free_text(template: str, numbered, slide_number: int, assets) -> str:
    """追加テキストの差し込み記号を、このスライドの値にする。保存する元の文は変えない。"""
    from smart_report_builder.ordered_assignment import LABEL_VARIABLES, render_label

    def replace_token(match: re.Match[str]) -> str:
        key = match.group(1)
        known = key in LABEL_VARIABLES or any(
            key.startswith(name) and key[len(name):].isdigit()
            for name in LABEL_VARIABLES
        )
        if not known:
            return match.group(0)
        return render_label(match.group(0), numbered, slide_number, assets=assets).text

    return re.sub(r"\{([A-Za-z0-9_]+)\}", replace_token, template)


def _contain_frame_ids(node: Element) -> list[str]:
    found: list[str] = []
    if isinstance(node, ImageFrameNode) and node.fit_mode == FitMode.CONTAIN:
        found.append(node.id)
    for child in getattr(node, "children", []) or []:
        found.extend(_contain_frame_ids(child))
    return found


def _slide_number(project: Project) -> int:
    for index, item in enumerate(project.report_slides, start=1):
        if item.id == project.active_slide_id or item.slide is project.slide:
            return index
    return 1


def _content_bounds(design: DesignMaster) -> Rect:
    if design.body is not None:
        return design.body
    margin = design.margin_pt
    return Rect(
        x=margin,
        y=margin,
        width=design.slide_width_pt - (2 * margin),
        height=design.slide_height_pt - (2 * margin),
    )


def _bindings_by_element(
    bindings: list[Binding],
    violations: list[LayoutViolation],
) -> dict[str, Binding]:
    found: dict[str, Binding] = {}
    conflicts: set[str] = set()
    for binding in bindings:
        element_id = binding.element_id
        if element_id in found or element_id in conflicts:
            conflicts.add(element_id)
            violations.append(
                LayoutViolation(
                    code="binding_conflict",
                    element_id=element_id,
                    message="同じ要素への割当が複数あるため、どちらも適用していない",
                )
            )
        else:
            found[element_id] = binding
    for element_id in conflicts:
        found.pop(element_id, None)
    return found


def _place(
    node: Element,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
    violations: list[LayoutViolation],
    image_assets: dict[str, Asset],
    group: Rect | None = None,
) -> None:
    if isinstance(node, StackNode):
        _place_stack(node, rect, assets, bindings, elements, violations, image_assets)
        return
    if isinstance(node, GridNode):
        _place_grid(node, rect, assets, bindings, elements, violations, image_assets)
        return
    if isinstance(node, ImageFrameNode):
        _place_image(
            node,
            rect,
            assets,
            bindings,
            elements,
            violations,
            image_assets,
            group if group is not None else rect,
        )
        return
    if isinstance(node, TextNode):
        _place_text(node, rect, bindings, elements)
        return
    if isinstance(node, TableNode):
        _place_table(node, rect, elements)
        return
    raise TypeError(f"unknown element: {type(node)!r}")


def _is_overlay_text(node: Element) -> bool:
    return isinstance(node, TextNode) and node.free_rect is not None


def _is_hidden_text(node: Element) -> bool:
    return isinstance(node, TextNode) and not node.shown and node.free_rect is None


def _mapped_free(rect: Rect, box: Rect | None) -> Rect:
    if box is None:
        return rect
    return Rect(
        rect.x + box.x * rect.width,
        rect.y + box.y * rect.height,
        max(0.0, box.width) * rect.width,
        max(0.0, box.height) * rect.height,
    )


def _place_stack(
    node: StackNode,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
    violations: list[LayoutViolation],
    image_assets: dict[str, Asset],
) -> None:
    overlays = [child for child in node.children if _is_overlay_text(child)]
    node = StackNode(
        id=node.id,
        direction=node.direction,
        children=_lead_texts(
            [
                child
                for child in node.children
                if not _is_overlay_text(child) and not _is_hidden_text(child)
            ]
        ),
        gap_pt=node.gap_pt,
        track_aspect=node.track_aspect,
        emphasize_first=node.emphasize_first,
    )
    children = node.children
    if not children:
        _place_overlays(overlays, rect, bindings, elements)
        return
    if _is_free_canvas(node):
        _place_free_frames(node, rect, assets, bindings, elements, violations, image_assets)
        _place_overlays(overlays, rect, bindings, elements)
        return
    sizes = _axis_sizes(node, rect, assets, bindings)
    horizontal = node.direction == StackDirection.HORIZONTAL
    cursor = rect.x if horizontal else rect.y
    for child, raw in zip(children, sizes, strict=True):
        size = raw if raw >= 0 else 0.0
        if raw < -_EPS:
            violations.append(
                LayoutViolation(
                    code="overflow",
                    element_id=child.id,
                    message="配分サイズが負になった",
                )
            )
        if horizontal:
            child_rect = Rect(cursor, rect.y, size, rect.height)
        else:
            child_rect = Rect(rect.x, cursor, rect.width, size)
        cursor += size + node.gap_pt
        _place(child, child_rect, assets, bindings, elements, violations, image_assets, rect)
    _place_overlays(overlays, rect, bindings, elements)


def _lead_texts(children: list[Element]) -> list[Element]:
    """place が before の文章を、画像ブロックより前へ出す。"""
    lead = [
        child
        for child in children
        if isinstance(child, TextNode) and child.place == "before"
    ]
    if not lead:
        return children
    return [*lead, *[child for child in children if child not in lead]]


def _place_overlays(
    overlays: list[Element],
    rect: Rect,
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
) -> None:
    for child in overlays:
        if isinstance(child, TextNode):
            _place_text(child, _mapped_free(rect, child.free_rect), bindings, elements)


def _axis_sizes(
    node: StackNode,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
) -> list[float]:
    count = len(node.children)
    gap_total = node.gap_pt * (count - 1)
    if node.direction == StackDirection.HORIZONTAL:
        available = rect.width - gap_total
        if node.emphasize_first and count > 1:
            first = available / 2
            rest = (available - first) / (count - 1)
            return [first, *([rest] * (count - 1))]
        if node.track_aspect:
            weights = [
                _aspect_weight(child, assets, bindings, horizontal=True)
                for child in node.children
            ]
            return _share(available, weights)
        each = available / count
        return [each] * count

    fixed = 0.0
    flex_indexes: list[int] = []
    flags: list[float | None] = []
    for index, child in enumerate(node.children):
        if isinstance(child, (TextNode, TableNode)):
            flags.append(child.height_pt)
            fixed += child.height_pt
        else:
            flags.append(None)
            flex_indexes.append(index)
    remain = rect.height - gap_total - fixed
    if node.emphasize_first and len(flex_indexes) > 1:
        first = remain / 2
        rest = (remain - first) / (len(flex_indexes) - 1)
        flags[flex_indexes[0]] = first
        for index in flex_indexes[1:]:
            flags[index] = rest
        return [0.0 if flag is None else flag for flag in flags]
    if node.track_aspect and flex_indexes:
        weights = [
            _aspect_weight(node.children[index], assets, bindings, horizontal=False)
            for index in flex_indexes
        ]
        shared = _share(remain, weights)
        for index, size in zip(flex_indexes, shared, strict=True):
            flags[index] = size
        return [0.0 if flag is None else flag for flag in flags]
    flex = remain / len(flex_indexes) if flex_indexes else 0.0
    return [flex if flag is None else flag for flag in flags]


def _aspect_weight(
    node: Element,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    *,
    horizontal: bool,
) -> float:
    if not isinstance(node, ImageFrameNode) or node.fit_mode != FitMode.CONTAIN:
        return 1.0
    binding = bindings.get(node.id)
    if binding is None or binding.asset_id is None:
        return 1.0
    asset = assets.get(binding.asset_id)
    if asset is None or asset.width_px <= 0 or asset.height_px <= 0:
        return 1.0
    if horizontal:
        return asset.width_px / asset.height_px
    return asset.height_px / asset.width_px


def _share(available: float, weights: list[float]) -> list[float]:
    total = sum(weight if weight > 0 else 1.0 for weight in weights)
    if not weights:
        return []
    usable = [weight if weight > 0 else 1.0 for weight in weights]
    if abs(total) <= _EPS:
        each = available / len(usable)
        return [each] * len(usable)
    return [available * weight / total for weight in usable]


def _place_grid(
    node: GridNode,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
    violations: list[LayoutViolation],
    image_assets: dict[str, Asset],
) -> None:
    overlays = [child for child in node.children if _is_overlay_text(child)]
    children = [
        child
        for child in node.children
        if not _is_overlay_text(child) and not _is_hidden_text(child)
    ]
    if not children:
        _place_overlays(overlays, rect, bindings, elements)
        return
    if _is_free_canvas(node):
        _place_free_frames(node, rect, assets, bindings, elements, violations, image_assets)
        _place_overlays(overlays, rect, bindings, elements)
        return
    columns = node.columns
    if columns < 1:
        violations.append(
            LayoutViolation(
                code="overflow",
                element_id=node.id,
                message="格子の列数が不正",
            )
        )
        _place_overlays(overlays, rect, bindings, elements)
        return
    rows = (len(children) + columns - 1) // columns
    cell_w = (rect.width - node.gap_pt * (columns - 1)) / columns
    cell_h = (rect.height - node.gap_pt * (rows - 1)) / rows
    for index, child in enumerate(children):
        column = index % columns
        row = index // columns
        if cell_w < -_EPS or cell_h < -_EPS:
            violations.append(
                LayoutViolation(
                    code="overflow",
                    element_id=child.id,
                    message="配分サイズが負になった",
                )
            )
        width = cell_w if cell_w >= 0 else 0.0
        height = cell_h if cell_h >= 0 else 0.0
        child_rect = Rect(
            rect.x + column * (width + node.gap_pt),
            rect.y + row * (height + node.gap_pt),
            width,
            height,
        )
        _place(child, child_rect, assets, bindings, elements, violations, image_assets, rect)
    _place_overlays(overlays, rect, bindings, elements)


def _reset_image_groups(node: Element) -> list[StackNode | GridNode]:
    found: list[StackNode | GridNode] = []
    if isinstance(node, (StackNode, GridNode)):
        if _is_free_canvas(node) and any(
            isinstance(child, ImageFrameNode)
            and child.auto_placement
            and child.free_rect is not None
            for child in node.children
        ):
            found.append(node)
        for child in node.children:
            found.extend(_reset_image_groups(child))
    return found


def _is_free_canvas(node: StackNode | GridNode) -> bool:
    if not node.children or not all(isinstance(child, ImageFrameNode) for child in node.children):
        return False
    return any(child.free_rect is not None for child in node.children)


def _place_free_frames(
    node: StackNode | GridNode,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
    violations: list[LayoutViolation],
    image_assets: dict[str, Asset],
) -> None:
    for child in node.children:
        if not isinstance(child, ImageFrameNode):
            continue
        box = child.free_rect if child.free_rect is not None else Rect(0, 0, 1, 1)
        child_rect = Rect(
            rect.x + box.x * rect.width,
            rect.y + box.y * rect.height,
            box.width * rect.width,
            box.height * rect.height,
        )
        _place_image(child, child_rect, assets, bindings, elements, violations, image_assets, rect)


def _place_image(
    node: ImageFrameNode,
    rect: Rect,
    assets: dict[str, Asset],
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
    violations: list[LayoutViolation],
    image_assets: dict[str, Asset],
    group: Rect,
) -> None:
    binding = bindings.get(node.id)
    heading = "" if binding is None or binding.text is None else binding.text.strip()
    anchor = "below" if binding is not None and binding.text_anchor == "below" else "above"
    font_pt = 14.0 if binding is None or binding.font_pt is None else float(binding.font_pt)
    image_rect, label_rect = _split_heading(rect, heading, anchor, font_pt)
    if node.fit_mode == FitMode.ROI:
        elements.append(
            PlacedElement(
                element_id=node.id,
                kind="image_frame",
                role_id=node.role_id,
                display_name=node.display_name,
                frame=image_rect,
                content_rect=None,
                text=heading or None,
                asset_path=None,
                fit_mode=FitMode.ROI.value,
                group_frame=group,
                text_anchor=anchor if heading else None,
                label_frame=label_rect,
                font_pt=font_pt if heading else None,
            )
        )
        return
    if node.fit_mode != FitMode.CONTAIN:
        raise UnsupportedFitModeError(
            f"fit mode '{node.fit_mode.value}' は未実装。"
            "画像をトリミングせず処理を止めた。対応しているのは contain と roi です。"
        )

    asset: Asset | None = None
    if binding is None or binding.asset_id is None:
        violations.append(
            LayoutViolation(
                code="unassigned_image",
                element_id=node.id,
                message="画像枠に素材が割り当てられていない",
            )
        )
    else:
        asset = assets.get(binding.asset_id)
        if asset is None:
            violations.append(
                LayoutViolation(
                    code="missing_asset",
                    element_id=node.id,
                    message="割当先の素材が見つからない",
                )
            )

    content: Rect | None = None
    asset_path = asset.path if asset is not None else None
    if image_rect.width <= _EPS or image_rect.height <= _EPS:
        violations.append(
            LayoutViolation(
                code="overflow",
                element_id=node.id,
                message="画像枠の幅または高さが確保できない",
            )
        )
    elif asset is not None and (asset.width_px <= 0 or asset.height_px <= 0):
        violations.append(
            LayoutViolation(
                code="invalid_image_size",
                element_id=node.id,
                message="画像のピクセル寸法が不正",
            )
        )
    elif asset is not None:
        content = contain_rect(image_rect, asset.width_px, asset.height_px)
        image_assets[node.id] = asset

    elements.append(
        PlacedElement(
            element_id=node.id,
            kind="image_frame",
            role_id=node.role_id,
            display_name=node.display_name,
            frame=image_rect,
            content_rect=content,
            text=heading or None,
            asset_path=asset_path,
            fit_mode=FitMode.CONTAIN.value,
            group_frame=group,
            text_anchor=anchor if heading else None,
            label_frame=label_rect,
            font_pt=font_pt if heading else None,
            **({} if asset is None else image_mark_fields(asset)),
        )
    )


def _place_table(node: TableNode, rect: Rect, elements: list[PlacedElement]) -> None:
    rows = [list(node.headers), *([list(row) for row in node.rows])]
    elements.append(
        PlacedElement(
            element_id=node.id,
            kind="table",
            role_id="table",
            display_name=node.display_name,
            frame=rect,
            content_rect=None,
            text=None,
            asset_path=None,
            fit_mode=FitMode.CONTAIN.value,
            table_rows=rows,
        )
    )


def _place_text(
    node: TextNode,
    rect: Rect,
    bindings: dict[str, Binding],
    elements: list[PlacedElement],
) -> None:
    binding = bindings.get(node.id)
    if binding is not None and binding.text is not None:
        text = binding.text
    else:
        text = node.text
    border = None if not node.border_color or node.border_color.lower() == "none" else node.border_color
    font_color = None if not node.font_color or node.font_color.lower() == "none" else node.font_color
    elements.append(
        PlacedElement(
            element_id=node.id,
            kind="text",
            role_id=node.role_id,
            display_name=node.display_name,
            frame=rect,
            content_rect=None,
            text=text,
            asset_path=None,
            fit_mode=FitMode.CONTAIN.value,
            font_pt=node.font_pt,
            stroke_color=border,
            font_color=font_color,
        )
    )


def _split_heading(rect: Rect, heading: str, anchor: str, font_pt: float) -> tuple[Rect, Rect | None]:
    """見出しは画像枠の外。戻り値は画像枠と、その上下に付ける見出し枠。"""
    if not heading.strip():
        return rect, None
    band = min(max(font_pt * 1.35, font_pt + 4.0), rect.height * 0.45)
    if anchor == "below":
        image = Rect(rect.x, rect.y, rect.width, max(0.0, rect.height - band))
        label = Rect(rect.x, rect.y + image.height, rect.width, min(band, rect.height))
        return image, label
    label = Rect(rect.x, rect.y, rect.width, min(band, rect.height))
    image = Rect(rect.x, rect.y + label.height, rect.width, max(0.0, rect.height - label.height))
    return image, label


_NOTE_WIDTH_PT = 180.0
_NOTE_HEIGHT_PT = 64.0
_NOTE_GAP_PT = 12.0
_OVERLAY_KINDS = {"roi", "roi_label", "connector"}


def _automatic_image_ids(node: Element) -> set[str]:
    if isinstance(node, ImageFrameNode):
        return {node.id}
    if isinstance(node, (StackNode, GridNode)) and _is_free_canvas(node):
        return {
            child.id
            for child in node.children
            if isinstance(child, ImageFrameNode) and child.free_rect_image_only
        }
    found: set[str] = set()
    for child in getattr(node, "children", []) or []:
        found.update(_automatic_image_ids(child))
    return found


def _shift_y(rect: Rect | None, dy: float) -> Rect | None:
    if rect is None:
        return None
    return Rect(rect.x, rect.y + dy, rect.width, rect.height)


def _manual_image_ids(node: Element) -> set[str]:
    if isinstance(node, (StackNode, GridNode)) and _is_free_canvas(node):
        return {
            child.id
            for child in node.children
            if isinstance(child, ImageFrameNode) and child.free_rect_image_only
        }
    found: set[str] = set()
    for child in getattr(node, "children", []) or []:
        found.update(_manual_image_ids(child))
    return found


def _arrange_headings(
    project: Project,
    elements: list[PlacedElement],
    image_assets: dict[str, Asset],
    violations: list[LayoutViolation],
) -> bool:
    manual = _manual_image_ids(project.content_master.root)
    if not manual:
        return _arrange_heading_group(project, elements, image_assets, violations)
    automatic = _automatic_image_ids(project.content_master.root) - manual
    changed = _arrange_heading_group(
        project, elements, image_assets, violations, selected=manual, fixed=True
    )
    if automatic:
        changed = _arrange_heading_group(
            project, elements, image_assets, violations, selected=automatic
        ) or changed
    return changed


def _arrange_heading_group(
    project: Project,
    elements: list[PlacedElement],
    image_assets: dict[str, Asset],
    violations: list[LayoutViolation],
    *,
    selected: set[str] | None = None,
    fixed: bool = False,
) -> bool:
    """見出しを画像の外へ置き、自動配置の画像は見出しがないときと同じ大きさにする。"""
    automatic = _automatic_image_ids(project.content_master.root) if selected is None else selected
    indexes = [
        i for i, element in enumerate(elements)
        if element.kind == "image_frame" and element.element_id in automatic
    ]
    if not any(elements[i].label_frame is not None for i in indexes):
        return False

    design = project.design_master
    cells: dict[int, Rect] = {}
    base: dict[int, PlacedElement] = {}

    def with_heading(element: PlacedElement, cell: Rect, content: Rect | None, band: float) -> PlacedElement:
        picture = content if content is not None else cell
        if element.label_frame is None:
            return replace(element, frame=cell, content_rect=content)
        below = element.text_anchor == "below"
        if below:
            label = Rect(picture.x, picture.y + picture.height, picture.width, band)
            top = min(cell.y, picture.y)
            bottom = min(max(cell.y + cell.height, picture.y + picture.height), label.y)
        else:
            label = Rect(picture.x, picture.y - band, picture.width, band)
            top = max(min(cell.y, picture.y), label.y + label.height)
            bottom = max(cell.y + cell.height, picture.y + picture.height)
        # 縦長で幅の狭い画像でも見出しを読めるよう、枠の幅まで広げる。
        left = cell.x
        right = cell.x + cell.width
        if picture.width >= cell.width * 0.5:
            left = picture.x
            right = picture.x + picture.width
        label = Rect(left, label.y, right - left, label.height)
        frame = Rect(cell.x, top, cell.width, max(0.0, bottom - top))
        return replace(element, frame=frame, content_rect=content, label_frame=label)

    bands: dict[int, float] = {}
    for i in indexes:
        element = elements[i]
        label = element.label_frame
        if label is None:
            cells[i] = element.frame
            base[i] = element
            continue
        top = min(element.frame.y, label.y)
        bottom = max(element.frame.y + element.frame.height, label.y + label.height)
        cell = Rect(element.frame.x, top, element.frame.width, bottom - top)
        cells[i] = cell
        bands[i] = label.height
        content = element.content_rect
        if content is not None and content.width > 0 and content.height > 0:
            content = contain_rect(cell, content.width, content.height)
        if content is None:
            # 画像が未割当の枠は、見出しを置ける範囲を残す。
            base[i] = element
        else:
            base[i] = with_heading(element, cell, content, label.height)

    if fixed:
        # 手動配置では、保存された画像の位置と大きさをそのまま使う。
        # 見出しだけを各画像の上下に付け、重なりを避けるための縮小や移動はしない。
        changed = False
        for i in indexes:
            old = elements[i]
            new = base[i]
            elements[i] = new
            if old.content_rect != new.content_rect:
                changed = True
        return changed

    title_text = project.slide.title.strip()
    if design.orientation:
        title_text = title_text or design.page_title or "撮像画像"
    title = design.title_frame
    if title is None and title_text:
        title = Rect(design.margin_pt, 8, max(0.0, design.slide_width_pt - 2 * design.margin_pt), 28)

    top_limit = 4.0
    if title is not None and (title_text or design.title_frame is not None):
        top_limit = max(top_limit, title.y + title.height + 2.0)
    bottom_limit = design.slide_height_pt - 4.0
    if design.body is not None:
        bottom_limit = min(bottom_limit, design.body.y + design.body.height)

    image_top = min(cells[i].y for i in indexes)
    image_bottom = max(cells[i].y + cells[i].height for i in indexes)
    middle = (image_top + image_bottom) / 2
    for element in elements:
        if element.kind not in {"text", "table"} or element.role_id == "note":
            continue
        r = element.frame
        if r.y + r.height / 2 < middle:
            top_limit = max(top_limit, r.y + r.height)
        else:
            bottom_limit = min(bottom_limit, r.y)

    top_limit = min(top_limit, image_top)
    bottom_limit = max(bottom_limit, image_bottom)

    def visible(element: PlacedElement) -> Rect:
        return element.content_rect if element.content_rect is not None else element.frame

    def valid(state: dict[int, PlacedElement]) -> bool:
        for i in indexes:
            element = state[i]
            label = element.label_frame
            if label is None:
                continue
            if label.y < top_limit - _EPS or label.y + label.height > bottom_limit + _EPS:
                return False
            picture = visible(element)
            if picture.y < top_limit - _EPS or picture.y + picture.height > bottom_limit + _EPS:
                return False
            for j in indexes:
                if i == j:
                    continue
                other = state[j]
                if _overlap(label, visible(other)):
                    return False
                if other.label_frame is not None and _overlap(label, other.label_frame):
                    return False
                if _overlap(picture, visible(other)):
                    return False
            for j, other in enumerate(elements):
                if j in state:
                    continue
                if other.kind == "image_frame":
                    if _overlap(label, visible(other)) or _overlap(picture, visible(other)):
                        return False
                elif other.kind in {"text", "table"} and other.role_id not in {"note", "roi_note"}:
                    if _overlap(label, other.frame):
                        return False
        return True

    state = dict(base)
    if not valid(state):
        # 各枠の中の余白で見出しを置ける場合は、その画像だけを最小限ずらす。
        for i in indexes:
            element = state[i]
            if element.label_frame is None or element.content_rect is None:
                continue
            cell = cells[i]
            content = element.content_rect
            label = element.label_frame
            dy = 0.0
            if element.text_anchor == "below":
                dy = min(0.0, cell.y + cell.height - (label.y + label.height))
            else:
                dy = max(0.0, cell.y - label.y)
            if abs(dy) > _EPS:
                moved = _shift_y(content, dy)
                assert moved is not None
                if moved.y >= cell.y - _EPS and moved.y + moved.height <= cell.y + cell.height + _EPS:
                    state[i] = with_heading(element, cell, moved, bands[i])

    if not valid(state):
        state = _shift_heading_rows(base, cells, bands, indexes, top_limit, bottom_limit, with_heading)

    if state is None or not valid(state):
        # 上下の見出しが混在する場合は、列ごとにずらして画像の大きさを保つ。
        columns: list[list[int]] = []
        for i in sorted(indexes, key=lambda k: cells[k].x):
            matching = [
                column for column in columns
                if any(
                    min(cells[i].x + cells[i].width, cells[j].x + cells[j].width)
                    - max(cells[i].x, cells[j].x) > _EPS
                    for j in column
                )
            ]
            merged = [i]
            for column in matching:
                merged.extend(column)
                columns.remove(column)
            columns.append(merged)
        by_column: dict[int, PlacedElement] = {}
        for column in columns:
            solved = _shift_heading_rows(base, cells, bands, column, top_limit, bottom_limit, with_heading)
            if solved is None:
                by_column = {}
                break
            for i in column:
                by_column[i] = solved[i]
        state = by_column or None

    if state is None or not valid(state):
        # 周囲にも余白がない場合だけ、同じ並びの全画像を同じ条件で配置する。
        state = dict(base)
        groups: dict[Rect, list[int]] = {}
        for i in indexes:
            key = elements[i].group_frame or cells[i]
            groups.setdefault(key, []).append(i)
        for members in groups.values():
            headed = [i for i in members if i in bands]
            if not headed:
                continue
            above = max((bands[i] for i in headed if elements[i].text_anchor != "below"), default=0.0)
            below = max((bands[i] for i in headed if elements[i].text_anchor == "below"), default=0.0)
            for i in members:
                element = base[i]
                cell = cells[i]
                a = min(above, cell.height * 0.4)
                b = min(below, cell.height * 0.4)
                area = Rect(cell.x, cell.y + a, cell.width, max(0.0, cell.height - a - b))
                content = element.content_rect
                if content is not None:
                    content = contain_rect(area, content.width, content.height)
                if element.label_frame is not None and content is not None:
                    state[i] = with_heading(element, area, content, bands[i])
                elif content is not None:
                    state[i] = replace(element, frame=area, content_rect=content)
                else:
                    state[i] = replace(element, frame=area)

    changed = False
    for i in indexes:
        old = elements[i]
        new = state[i]
        elements[i] = new
        if old.content_rect != new.content_rect:
            changed = True
    return changed


def _shift_heading_rows(
    base: dict[int, PlacedElement],
    cells: dict[int, Rect],
    bands: dict[int, float],
    indexes: list[int],
    top_limit: float,
    bottom_limit: float,
    with_heading,
) -> dict[int, PlacedElement] | None:
    """画像の大きさを保ったまま、行ごとに上下へずらして見出しの場所を作る。"""
    rows: list[list[int]] = []
    for i in sorted(indexes, key=lambda k: cells[k].y):
        cell = cells[i]
        if rows:
            previous = cells[rows[-1][0]]
            if abs(cell.y - previous.y) < 1.0 and abs(cell.height - previous.height) < 1.0:
                rows[-1].append(i)
                continue
        rows.append([i])

    upper: list[float] = []
    lower: list[float] = []
    for row in rows:
        tops = []
        bottoms = []
        for i in row:
            element = base[i]
            picture = element.content_rect if element.content_rect is not None else element.frame
            tops.append(picture.y)
            bottoms.append(picture.y + picture.height)
            if element.label_frame is not None:
                tops.append(element.label_frame.y)
                bottoms.append(element.label_frame.y + element.label_frame.height)
        upper.append(min(tops))
        lower.append(max(bottoms))

    count = len(rows)

    def forward(shifts: list[float]) -> None:
        for r in range(count):
            minimum = top_limit if r == 0 else lower[r - 1] + shifts[r - 1]
            if upper[r] + shifts[r] < minimum:
                shifts[r] = minimum - upper[r]

    def backward(shifts: list[float]) -> None:
        for r in range(count - 1, -1, -1):
            maximum = bottom_limit if r == count - 1 else upper[r + 1] + shifts[r + 1]
            if lower[r] + shifts[r] > maximum:
                shifts[r] = maximum - lower[r]

    first = [0.0] * count
    forward(first)
    backward(first)
    second = [0.0] * count
    backward(second)
    forward(second)

    def feasible(shifts: list[float]) -> bool:
        if upper[0] + shifts[0] < top_limit - _EPS:
            return False
        if lower[-1] + shifts[-1] > bottom_limit + _EPS:
            return False
        return all(
            lower[r] + shifts[r] <= upper[r + 1] + shifts[r + 1] + _EPS
            for r in range(count - 1)
        )

    candidates = [s for s in (first, second) if feasible(s)]
    if not candidates:
        return None
    if len(candidates) == 2:
        candidates.append([(a + b) / 2 for a, b in zip(first, second)])
    shifts = min(candidates, key=lambda s: sum(abs(v) for v in s))

    result = dict(base)
    for row, dy in zip(rows, shifts):
        if abs(dy) <= _EPS:
            continue
        for i in row:
            element = base[i]
            content = _shift_y(element.content_rect, dy)
            if element.label_frame is not None and content is not None:
                result[i] = with_heading(element, cells[i], content, bands[i])
            else:
                result[i] = replace(
                    element,
                    frame=_shift_y(element.frame, dy),
                    content_rect=content,
                    label_frame=_shift_y(element.label_frame, dy),
                )
    return result


def _apply_rois(
    elements: list[PlacedElement],
    project: Project,
    image_assets: dict[str, Asset],
    violations: list[LayoutViolation],
    bounds: Rect,
    *,
    preserve_zoom: bool = False,
) -> None:
    rois = project.slide.rois
    zoom_targets: dict[str, list[Roi]] = {}
    for roi in rois:
        if roi.zoom_element_id is not None:
            zoom_targets.setdefault(roi.zoom_element_id, []).append(roi)

    for roi in rois:
        roi = _effective_roi(project, roi, violations)
        if roi.zoom_element_id is not None and len(zoom_targets[roi.zoom_element_id]) > 1:
            violations.append(
                LayoutViolation(
                    code="roi_conflict",
                    element_id=roi.id,
                    message="同じ拡大枠への ROI が複数あるため、どちらも適用していない",
                )
            )
            continue
        source = _element_by_id(elements, roi.source_element_id)
        asset = image_assets.get(roi.source_element_id)
        if source is None or source.kind != "image_frame" or source.content_rect is None or asset is None:
            violations.append(
                LayoutViolation(
                    code="roi_unmapped",
                    element_id=roi.id,
                    message="ROI を載せる元画像の表示矩形がない",
                )
            )
            continue
        normalized = _normalized_roi(roi, asset, violations)
        if normalized is None:
            continue
        stroke = roi.line_color or "#FF0000"
        elements.append(
            PlacedElement(
                element_id=roi.id,
                kind="roi",
                role_id="roi",
                display_name=roi.name,
                frame=map_normalized_rect(source.content_rect, normalized),
                content_rect=None,
                text=None,
                asset_path=None,
                fit_mode=FitMode.ROI.value,
                crop=normalized,
                source_element_id=source.element_id,
                zoom_element_id=roi.zoom_element_id,
                stroke_color=stroke,
            )
        )
        _append_roi_note(elements, roi, elements[-1].frame, bounds)
        if roi.zoom_element_id is None:
            continue
        zoom = _element_by_id(elements, roi.zoom_element_id)
        if zoom is None or zoom.fit_mode != FitMode.ROI.value:
            violations.append(
                LayoutViolation(
                    code="roi_unmapped",
                    element_id=roi.id,
                    message="ROI の拡大先が roi 表示の画像枠ではない",
                )
            )
            continue
        if preserve_zoom:
            continue
        _replace_element(
            elements,
            PlacedElement(
                element_id=zoom.element_id,
                kind="image_frame",
                role_id=zoom.role_id,
                display_name=zoom.display_name,
                frame=zoom.frame,
                content_rect=contain_rect(
                    zoom.frame,
                    normalized.width * asset.width_px,
                    normalized.height * asset.height_px,
                ),
                text=zoom.text,
                asset_path=asset.path,
                fit_mode=FitMode.ROI.value,
                crop=normalized,
                source_element_id=source.element_id,
                group_frame=zoom.group_frame,
                text_anchor=zoom.text_anchor,
                label_frame=zoom.label_frame,
                font_pt=zoom.font_pt,
                **image_mark_fields(asset),
            ),
        )


def _effective_roi(project: Project, roi: Roi, violations: list[LayoutViolation]) -> Roi:
    if roi.master_roi_id is None or roi.inheritance == Inheritance.DETACHED:
        return roi
    master = next(
        (item for item in project.content_master.master_rois if item.id == roi.master_roi_id),
        None,
    )
    if master is None:
        violations.append(
            LayoutViolation(
                code="master_missing",
                element_id=roi.id,
                message="参照するマスター ROI が見つからない",
            )
        )
        return roi
    if roi.inheritance == Inheritance.RELATIVE:
        x = master.x + roi.dx
        y = master.y + roi.dy
        width = master.width + roi.dw
        height = master.height + roi.dh
    else:
        x, y, width, height = master.x, master.y, master.width, master.height
    return Roi(
        id=roi.id,
        name=roi.name,
        source_element_id=roi.source_element_id,
        x=x,
        y=y,
        width=width,
        height=height,
        zoom_element_id=roi.zoom_element_id,
        coord_space=master.coord_space,
        note=roi.note,
        note_dx=roi.note_dx,
        note_dy=roi.note_dy,
        master_roi_id=roi.master_roi_id,
        inheritance=roi.inheritance,
        dx=roi.dx,
        dy=roi.dy,
        dw=roi.dw,
        dh=roi.dh,
        custom=roi.custom,
        line_color=roi.line_color,
    )


def _normalized_roi(
    roi: Roi,
    asset: Asset,
    violations: list[LayoutViolation],
) -> Rect | None:
    if roi.coord_space == CoordSpace.PIXEL:
        if asset.width_px <= 0 or asset.height_px <= 0:
            violations.append(
                LayoutViolation(
                    code="roi_unmapped",
                    element_id=roi.id,
                    message="ピクセル ROI を正規化するための画像寸法がない",
                )
            )
            return None
        normalized = Rect(
            x=roi.x / asset.width_px,
            y=roi.y / asset.height_px,
            width=roi.width / asset.width_px,
            height=roi.height / asset.height_px,
        )
    elif roi.coord_space == CoordSpace.NORMALIZED:
        normalized = Rect(roi.x, roi.y, roi.width, roi.height)
    else:
        violations.append(
            LayoutViolation(
                code="roi_unmapped",
                element_id=roi.id,
                message="未対応の ROI 座標方式",
            )
        )
        return None
    inside = (
        normalized.width > _EPS
        and normalized.height > _EPS
        and normalized.x >= -_EPS
        and normalized.y >= -_EPS
        and normalized.x + normalized.width <= 1 + _EPS
        and normalized.y + normalized.height <= 1 + _EPS
    )
    if not inside:
        violations.append(
            LayoutViolation(
                code="roi_out_of_bounds",
                element_id=roi.id,
                message="ROI が元画像の外にはみ出すため、適用していない",
            )
        )
        return None
    return normalized


def _append_roi_note(
    elements: list[PlacedElement],
    roi: Roi,
    roi_frame: Rect,
    bounds: Rect,
) -> None:
    note = roi.note.strip()
    if not note:
        return
    label_frame = _placed_note_frame(roi, roi_frame, bounds)
    start, end = _connector_points(roi_frame, label_frame)
    elements.append(
        PlacedElement(
            element_id=f"{roi.id}-connector",
            kind="connector",
            role_id="connector",
            display_name=f"{roi.name} の接続線",
            frame=_line_frame(start, end),
            text=None,
            source_element_id=roi.id,
            line_start=start,
            line_end=end,
            stroke_color=roi.line_color or "#FF0000",
        )
    )
    elements.append(
        PlacedElement(
            element_id=f"{roi.id}-note",
            kind="roi_label",
            role_id="roi_note",
            display_name=f"{roi.name} の注釈",
            frame=label_frame,
            text=note,
            source_element_id=roi.id,
        )
    )


def _placed_note_frame(roi: Roi, roi_frame: Rect, bounds: Rect) -> Rect:
    anchored = _anchored_note_frame(roi_frame, bounds)
    if roi.note_dx is None or roi.note_dy is None:
        return anchored
    return _clamp_note_frame(
        Rect(anchored.x + roi.note_dx, anchored.y + roi.note_dy, anchored.width, anchored.height),
        bounds,
    )


def _clamp_note_frame(frame: Rect, bounds: Rect) -> Rect:
    return Rect(
        min(max(frame.x, bounds.x), max(bounds.x, bounds.x + bounds.width - frame.width)),
        min(max(frame.y, bounds.y), max(bounds.y, bounds.y + bounds.height - frame.height)),
        frame.width,
        frame.height,
    )


def _anchored_note_frame(roi: Rect, bounds: Rect) -> Rect:
    """ROI の隣に、決まった大きさの注釈枠を置く。入る位置を右、左、下、上の順で選ぶ。"""
    vertical_middle = roi.y + roi.height / 2 - _NOTE_HEIGHT_PT / 2
    horizontal_middle = roi.x + roi.width / 2 - _NOTE_WIDTH_PT / 2
    candidates = (
        Rect(roi.x + roi.width + _NOTE_GAP_PT, vertical_middle, _NOTE_WIDTH_PT, _NOTE_HEIGHT_PT),
        Rect(roi.x - _NOTE_GAP_PT - _NOTE_WIDTH_PT, vertical_middle, _NOTE_WIDTH_PT, _NOTE_HEIGHT_PT),
        Rect(horizontal_middle, roi.y + roi.height + _NOTE_GAP_PT, _NOTE_WIDTH_PT, _NOTE_HEIGHT_PT),
        Rect(horizontal_middle, roi.y - _NOTE_GAP_PT - _NOTE_HEIGHT_PT, _NOTE_WIDTH_PT, _NOTE_HEIGHT_PT),
    )
    for frame in candidates:
        if not _outside(frame, bounds):
            return frame
    fallback = candidates[0]
    return Rect(
        min(max(fallback.x, bounds.x), max(bounds.x, bounds.x + bounds.width - fallback.width)),
        min(max(fallback.y, bounds.y), max(bounds.y, bounds.y + bounds.height - fallback.height)),
        fallback.width,
        fallback.height,
    )


def _connector_points(roi: Rect, label: Rect) -> tuple[Point, Point]:
    roi_center_x = roi.x + roi.width / 2
    roi_center_y = roi.y + roi.height / 2
    label_center_x = label.x + label.width / 2
    label_center_y = label.y + label.height / 2
    if abs(label_center_x - roi_center_x) >= abs(label_center_y - roi_center_y):
        if label_center_x >= roi_center_x:
            return Point(roi.x + roi.width, roi_center_y), Point(label.x, label_center_y)
        return Point(roi.x, roi_center_y), Point(label.x + label.width, label_center_y)
    if label_center_y >= roi_center_y:
        return Point(roi_center_x, roi.y + roi.height), Point(label_center_x, label.y)
    return Point(roi_center_x, roi.y), Point(label_center_x, label.y + label.height)


def _line_frame(start: Point, end: Point) -> Rect:
    return Rect(
        min(start.x, end.x),
        min(start.y, end.y),
        abs(end.x - start.x),
        abs(end.y - start.y),
    )


def _element_by_id(elements: list[PlacedElement], element_id: str) -> PlacedElement | None:
    for element in elements:
        if element.element_id == element_id:
            return element
    return None


def _replace_element(elements: list[PlacedElement], replacement: PlacedElement) -> None:
    for index, element in enumerate(elements):
        if element.element_id == replacement.element_id:
            elements[index] = replacement
            return


def _annotate_geometry(
    elements: list[PlacedElement],
    design: DesignMaster,
    violations: list[LayoutViolation],
) -> None:
    slide = Rect(0, 0, design.slide_width_pt, design.slide_height_pt)
    for element in elements:
        if _outside(element.frame, slide):
            violations.append(
                LayoutViolation(
                    code="overflow",
                    element_id=element.element_id,
                    message="要素がスライドの外にはみ出している",
                )
            )
        if (
            element.kind in {"image_frame", "text"}
            and element.role_id not in {"note", "caption"}
            and _tight(element.frame)
        ):
            violations.append(
                LayoutViolation(
                    code="overflow",
                    element_id=element.element_id,
                    message="枠が小さすぎる",
                )
            )
        if element.content_rect is not None and _outside(element.content_rect, element.frame):
            violations.append(
                LayoutViolation(
                    code="overflow",
                    element_id=element.element_id,
                    message="描画矩形が画像枠の外にはみ出している",
                )
            )
        if element.kind == "text" and _text_is_clipped(
            element.frame,
            (element.rendered_text if element.rendered_text is not None else element.text) or "",
            element.font_pt or _TEXT_FONT_PT,
        ):
            violations.append(
                LayoutViolation(
                    code="text_overflow",
                    element_id=element.element_id,
                    message="文章が枠に入りきらないため、末尾が切れて見えることがあります。文章は省略していません",
                )
            )
    for index, left in enumerate(elements):
        for right in elements[index + 1 :]:
            if left.kind in _OVERLAY_KINDS or right.kind in _OVERLAY_KINDS:
                continue
            if left.role_id == "note" or right.role_id == "note":
                continue
            if _overlap(left.frame, right.frame):
                violations.append(
                    LayoutViolation(
                        code="overlap",
                        element_id=right.element_id,
                        message=f"{left.element_id} と重なっている",
                    )
                )


_TEXT_FONT_PT = 16.0


def _text_is_clipped(frame: Rect, text: str, font_pt: float = _TEXT_FONT_PT) -> bool:
    """指定サイズ・行高 1 の見積もり。文字は削らず、枠より多くなるときだけ真にする。"""
    if not text or frame.width <= _EPS or frame.height <= _EPS:
        return False
    size = font_pt if font_pt > 0 else _TEXT_FONT_PT
    capacity = int(frame.height // size)
    if capacity < 1:
        return True
    needed = 0
    for paragraph in text.split("\n"):
        needed += _wrapped_lines(paragraph, frame.width, size)
    return needed > capacity


def _wrapped_lines(paragraph: str, width: float, font_pt: float = _TEXT_FONT_PT) -> int:
    if paragraph == "":
        return 1
    lines = 1
    used = 0.0
    scale = font_pt / _TEXT_FONT_PT if _TEXT_FONT_PT else 1.0
    for char in paragraph:
        advance = _char_width(char) * scale
        if used > 0 and used + advance > width + _EPS:
            lines += 1
            used = advance
        else:
            used += advance
    return lines


def _char_width(char: str) -> float:
    if char == "\t":
        return _TEXT_FONT_PT * 2
    width = unicodedata.east_asian_width(char)
    if width in {"F", "W", "A"}:
        return _TEXT_FONT_PT
    return _TEXT_FONT_PT * 0.5


def _tight(rect: Rect) -> bool:
    return (0 < rect.width < _MIN_FRAME_PT) or (0 < rect.height < _MIN_FRAME_PT)


def _outside(rect: Rect, bounds: Rect) -> bool:
    return (
        rect.x < bounds.x - _EPS
        or rect.y < bounds.y - _EPS
        or rect.x + rect.width > bounds.x + bounds.width + _EPS
        or rect.y + rect.height > bounds.y + bounds.height + _EPS
    )


def _overlap(left: Rect, right: Rect) -> bool:
    if left.width <= 0 or left.height <= 0 or right.width <= 0 or right.height <= 0:
        return False
    separated = (
        left.x + left.width <= right.x + _EPS
        or right.x + right.width <= left.x + _EPS
        or left.y + left.height <= right.y + _EPS
        or right.y + right.height <= left.y + _EPS
    )
    return not separated
