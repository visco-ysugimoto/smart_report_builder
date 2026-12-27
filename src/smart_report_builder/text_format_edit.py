"""書式・配置の編集、適用前の確認、全ページの収まり確認。"""

from __future__ import annotations

import copy
from dataclasses import replace
from typing import Any

from smart_report_builder.layout import layout_slide
from smart_report_builder.models import ImageFrameNode, Project, TextNode
from smart_report_builder.text_format import (
    FONTS,
    effective,
    measure,
    outside,
    overlap,
    validate_format,
    visible,
)


def pages(project: Project):
    if project.report_slides:
        layouts = {item.id: item for item in project.layouts}
        for item in project.report_slides:
            layout = layouts[item.layout_id]
            yield item.id, item.layout_id, item.slide, layout.content_master
    else:
        yield project.slide.id, "", project.slide, project.content_master


def page_project(project: Project, slide, master) -> Project:
    active = project.active_slide_id
    for item in project.report_slides:
        if item.slide is slide:
            active = item.id
            break
    return replace(project, slide=slide, content_master=master, active_slide_id=active)


def _nodes(node):
    yield node
    for child in getattr(node, "children", []) or []:
        yield from _nodes(child)


def _exists(master, key: str) -> bool:
    if key == "title":
        return True
    kind, _, element_id = key.partition(":")
    for node in _nodes(master.root):
        if getattr(node, "id", None) != element_id:
            continue
        if kind == "text" and isinstance(node, TextNode):
            return True
        if kind in {"heading", "image", "border"} and isinstance(node, ImageFrameNode):
            return True
    return False


def _images(result) -> dict[str, Any]:
    return {
        e.element_id: e
        for e in result.elements
        if e.kind == "image_frame"
    }


def _image_overlaps(result) -> set[tuple[str, str]]:
    found = set()
    images = [e for e in result.elements if e.kind == "image_frame"]
    texts = []
    if result.title_text and result.title_frame:
        texts.append(("title", result.title_frame))
    for e in result.elements:
        if e.kind == "text" and (e.rendered_text or e.text):
            texts.append((e.element_id, e.frame))
        elif e.kind == "image_frame" and e.label_frame is not None:
            texts.append((f"heading:{e.element_id}", e.label_frame))
    for key, frame in texts:
        for image in images:
            if overlap(frame, visible(image)):
                found.add((key, image.element_id))
    return found


def edit(project: Project, request: dict[str, Any]) -> dict[str, Any]:
    """変更を適用し、各ページへの影響を返す。呼び出し側が保存・取り消しを管理する。"""
    slide_id = str(request.get("slide") or "")
    key = request.get("target")
    scope = request.get("scope", "slide")
    action = request.get("action", "set")
    if scope not in {"slide", "layout"}:
        raise ValueError("適用範囲が正しくありません")
    if action not in {"set", "reset"}:
        raise ValueError("書式の操作が正しくありません")
    all_pages = list(pages(project))
    current = next((p for p in all_pages if p[0] == slide_id), None)
    if current is None:
        raise ValueError("対象のスライドが見つかりません")
    if not isinstance(key, str) or not _exists(current[3], key):
        raise ValueError("対象の枠が見つかりません")
    changes = validate_format(request.get("changes", {}))
    from smart_report_builder.text_format import validate_border_target

    validate_border_target(key, changes)
    if action == "set" and not changes:
        raise ValueError("変更する項目がありません")
    if key.startswith("image:") and set(changes) - {"rect"}:
        raise ValueError("画像枠では位置と寸法だけを変更できます")
    rect = changes.get("rect")
    if rect is not None:
        design = project.design_master
        if (
            rect["x"] + rect["width"] > design.slide_width_pt + 0.05
            or rect["y"] + rect["height"] > design.slide_height_pt + 0.05
        ):
            raise ValueError("スライドの内側に収まる位置と寸法を指定してください")

    targets = [current] if scope == "slide" else [
        p for p in all_pages if p[1] == current[1]
    ]
    protected: list[int] = []
    applied: list[int] = []
    numbers = {p[0]: i for i, p in enumerate(all_pages, start=1)}

    if scope == "layout":
        master = current[3]
        shared = copy.deepcopy(master.text_formats.get(key, {}))
        if action == "reset":
            master.text_formats.pop(key, None)
        else:
            master.text_formats[key] = _merge(shared, changes)
        for p in targets:
            if not _exists(p[3], key):
                continue
            local = p[2].text_formats.get(key, {})
            legacy = _legacy_protected(p[2], key, changes)
            if legacy:
                local = p[2].text_formats.setdefault(key, {})
                for name, value in legacy.items():
                    local.setdefault(name, value)
            whole_border = key.startswith("border:") and bool(local)
            if local and (
                whole_border or action == "reset" or set(local) & set(changes)
            ):
                protected.append(numbers[p[0]])
            if whole_border:
                # 個別に設定した画像の枠線は、色・太さ・種類をまとめて保持する。
                p[2].text_formats[key] = _complete_border(shared, local)
            elif action == "reset" or set(changes) - set(local):
                applied.append(numbers[p[0]])
    else:
        slide = current[2]
        if action == "reset":
            slide.text_formats.pop(key, None)
        elif key.startswith("border:"):
            slide.text_formats[key] = _complete_border(
                current[3].text_formats.get(key, {}),
                slide.text_formats.get(key, {}),
                changes,
            )
        else:
            slide.text_formats[key] = _merge(
                copy.deepcopy(slide.text_formats.get(key, {})), changes
            )
        applied.append(numbers[current[0]])

    return {
        "applied": applied,
        "protected": protected,
        "targets": [p[0] for p in targets],
    }


def _complete_border(*values: dict[str, Any]) -> dict[str, Any]:
    result: dict[str, Any] = {
        "borderMode": "default",
        "borderColor": "#000000",
        "borderWidth": 1.0,
        "borderStyle": "solid",
    }
    for value in values:
        result.update(copy.deepcopy(value))
    return result


def _legacy_protected(slide, key: str, changes: dict[str, Any]) -> dict[str, Any]:
    """従来の個別見出しサイズを、新しい一括変更からも保護する。"""
    if not key.startswith("heading:") or "fontPt" not in changes:
        return {}
    element_id = key.partition(":")[2]
    for binding in slide.bindings:
        if binding.element_id == element_id and binding.heading_locked and binding.font_pt is not None:
            return {"fontPt": float(binding.font_pt)}
    return {}


def _merge(current: dict[str, Any], changes: dict[str, Any]) -> dict[str, Any]:
    result = {**current, **copy.deepcopy(changes)}
    if "rect" in changes:
        # 数値で位置を指定した場合は、その位置を画像との間隔より優先する。
        if "gap" not in changes:
            result.pop("gap", None)
        if changes.get("heightMode") == "auto":
            result.pop("height", None)
        else:
            result["heightMode"] = "fixed"
            result.pop("height", None)
    elif "height" in changes:
        result["heightMode"] = "fixed"
        if "rect" in result:
            result["rect"] = {**result["rect"], "height": changes["height"]}
    elif changes.get("heightMode") == "auto":
        result.pop("height", None)
    return result


def snapshot(project: Project):
    """書式だけを退避する。画像や ROI のデータは変更しない。"""
    saved = []
    seen = set()
    objects = [project.content_master, project.slide]
    objects += [item.content_master for item in project.layouts]
    objects += [item.slide for item in project.report_slides]
    for obj in objects:
        if id(obj) not in seen:
            seen.add(id(obj))
            saved.append((obj, copy.deepcopy(obj.text_formats)))
    return saved


def restore(saved) -> None:
    for obj, value in saved:
        obj.text_formats = copy.deepcopy(value)


def impacts(project: Project, before: dict[str, Any]) -> list[dict[str, Any]]:
    found = []
    for number, (slide_id, _, slide, master) in enumerate(pages(project), start=1):
        if slide_id not in before:
            continue
        old = before[slide_id]
        new = layout_slide(page_project(project, slide, master))
        old_images, new_images = _images(old), _images(new)
        images = []
        for element_id, a in old_images.items():
            b = new_images.get(element_id)
            if b is None:
                continue
            av, bv = visible(a), visible(b)
            if av != bv or a.frame != b.frame:
                ratio = bv.width / av.width * 100 if av.width > 0 else 100.0
                images.append({
                    "id": element_id,
                    "name": a.display_name,
                    "before": av.to_dict(),
                    "after": bv.to_dict(),
                    "scalePercent": round(ratio, 1),
                })
        new_overlaps = sorted(_image_overlaps(new) - _image_overlaps(old))
        if images or new_overlaps:
            names = {e.element_id: e.display_name for e in new.elements}
            found.append({
                "page": number,
                "slideId": slide_id,
                "images": images,
                "overlaps": [
                    {
                        "text": text,
                        "image": image,
                        "imageName": names.get(image, image),
                    }
                    for text, image in new_overlaps
                ],
            })
    return found


def check_pages(project: Project, layouts=None) -> dict[str, Any]:
    """差し込み後の全文について、全ページの収まりと画像との重なりを確認する。"""
    issues = []
    all_pages = list(pages(project))
    for index, (slide_id, _, slide, master) in enumerate(all_pages):
        current = page_project(project, slide, master)
        result = layouts[index] if layouts is not None else layout_slide(current)
        design = project.design_master

        def check(key, element_id, name, text, frame, fmt, size, font, bold, padding):
            if not text or frame is None:
                return
            if fmt is None:
                fmt = {
                    "font": font,
                    "fontPt": size,
                    "bold": bold,
                    "lineSpacing": 1.25,
                    "padding": padding,
                }
                measured = measure(text, frame, fmt)
            else:
                measured = fmt
            messages = []
            if measured["overflow"]:
                needed = measured["neededHeight"]
                messages.append(
                    f"文章が枠に収まりません（必要 {needed:.1f} pt、枠 {frame.height:.1f} pt）"
                )
            if outside(frame, result.slide_width_pt, result.slide_height_pt):
                messages.append("枠がスライドの外にはみ出しています")
            own = element_id if key.startswith("heading:") else None
            overlapped = [
                e.display_name
                for e in result.elements
                if e.kind == "image_frame"
                and overlap(frame, visible(e))
                and (own is None or e.element_id != own or fmt is not None)
            ]
            if overlapped:
                messages.append("画像と重なっています：" + "、".join(overlapped))
            if messages:
                issues.append({
                    "page": index + 1,
                    "slideId": slide_id,
                    "target": key,
                    "elementId": element_id,
                    "name": name,
                    "text": text,
                    "messages": messages,
                    "individual": key in slide.text_formats,
                })

        check(
            "title", "title", "タイトル", result.title_text, result.title_frame,
            result.title_format, result.title_font_pt or 18.0,
            result.title_font or "Yu Gothic", design.orientation == "portrait",
            [7.2, 3.6, 7.2, 3.6] if design.template_path else [0.0, 0.0, 0.0, 0.0],
        )
        for e in result.elements:
            text = e.rendered_text if e.rendered_text is not None else (e.text or "")
            if e.kind == "text":
                name = "見解" if e.role_id == "caption" else e.display_name
                check(
                    f"text:{e.element_id}", e.element_id, name, text, e.frame,
                    e.text_format, e.font_pt or 16.0, design.title_font or "Yu Gothic",
                    False, [0.0, 0.0, 0.0, 0.0],
                )
            elif e.kind == "image_frame" and e.label_frame is not None:
                check(
                    f"heading:{e.element_id}", e.element_id,
                    f"{e.display_name}の見出し", text, e.label_frame,
                    e.text_format, e.font_pt or 14.0, design.title_font or "Yu Gothic",
                    False, [7.2, 3.6, 7.2, 3.6],
                )
    return {"pages": len(all_pages), "issues": issues, "fonts": list(FONTS)}
