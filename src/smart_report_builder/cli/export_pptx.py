"""任意のパスへ PPTX を書き出す。元のテンプレートを残したまま N スライド分出力する。"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import replace
from pathlib import Path

from smart_report_builder import roi_edit
from smart_report_builder.layout import layout_slide
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.roi_edit import layouts_for_pptx


def export_issues(layouts, project=None) -> list[dict]:
    """配置結果から出力前チェック用の issue 一覧を作る。

    ``project`` を渡すと、個別に合わせた拡大範囲の拡大元が差し替わったページも警告する。
    """
    stale = [] if project is None else stale_roi_issues(project)
    return _layout_issues(layouts) + stale


def stale_roi_issues(project) -> list[dict]:
    """拡大範囲を合わせた後に、拡大元の枠の画像が変わったページ。"""
    reports = project.report_slides
    slides = [item.slide for item in reports] if reports else [project.slide]
    assets = {asset.id: asset for asset in project.assets}
    issues = []
    for page, slide in enumerate(slides, start=1):
        bound = {item.element_id: item.asset_id for item in slide.bindings if item.asset_id}
        for roi in slide.rois:
            if not roi.custom or not roi.source_asset_id:
                continue
            current = bound.get(roi.source_element_id)
            if current is None or current == roi.source_asset_id:
                continue
            name = assets[current].display_name if current in assets else current
            issues.append(
                {
                    "page": page,
                    "code": "stale_roi",
                    "elementId": roi.zoom_element_id or roi.source_element_id,
                    "message": f"拡大範囲を合わせた後に拡大元の画像が {name} に変わりました",
                }
            )
    return issues


def _layout_issues(layouts) -> list[dict]:
    used_paths = {
        element.asset_path
        for layout in layouts
        for element in layout.elements
        if element.asset_path
    }
    missing_paths = {path for path in used_paths if not Path(path).is_file()}
    return [
        {
            "page": page,
            "code": issue.code,
            "elementId": issue.element_id,
            "message": issue.message,
        }
        for page, layout in enumerate(layouts, start=1)
        for issue in layout.violations
    ] + [
        {
            "page": page,
            "code": "missing_asset",
            "elementId": element.element_id,
            "message": Path(element.asset_path).name,
        }
        for page, layout in enumerate(layouts, start=1)
        for element in layout.elements
        if element.asset_path in missing_paths
    ]


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="save-pptx",
        description="Write the current project to a PPTX file",
    )
    parser.add_argument("project")
    parser.add_argument("--out")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--base")
    args = parser.parse_args(argv)
    try:
        project = roi_edit.load_project(args.project)
        result = layout_slide(project)
        layouts = layouts_for_pptx(project, result)
        if args.check:
            print(json.dumps(export_issues(layouts, project), ensure_ascii=False))
            return 0
        if not args.out:
            parser.error("--out is required unless --check is set")
        write_export(layouts, Path(args.out), Path(args.base).resolve() if args.base else None)
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(f"saved {args.out}")
    return 0


def write_export(layouts, destination: Path, base: Path | None, *, prior_path: Path | None = None) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    if base is not None:
        if not base.is_file():
            raise ValueError("評価レポートが見つかりません")
        # 空のテンプレートではなく、表紙の入った評価レポートへ撮像内容を書く。
        layouts = [replace(item, template_path=str(base)) for item in layouts]
        prior = None
    else:
        prior = prior_path if prior_path is not None else destination
        if not prior.is_file():
            prior = None
    write_pptx_slides(layouts, destination, prior_path=prior)
