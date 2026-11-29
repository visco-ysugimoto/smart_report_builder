"""任意のパスへ PPTX を書き出す。元のテンプレートを残したまま N スライド分出力する。"""

from __future__ import annotations

import argparse
import sys
from dataclasses import replace
from pathlib import Path

from smart_report_builder import roi_edit
from smart_report_builder.layout import layout_slide
from smart_report_builder.pptx_writer import write_pptx_slides
from smart_report_builder.roi_edit import layouts_for_pptx


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="save-pptx",
        description="Write the current project to a PPTX file",
    )
    parser.add_argument("project")
    parser.add_argument("--out", required=True)
    parser.add_argument("--base")
    args = parser.parse_args(argv)
    try:
        project = roi_edit.load_project(args.project)
        result = layout_slide(project)
        destination = Path(args.out)
        destination.parent.mkdir(parents=True, exist_ok=True)
        layouts = layouts_for_pptx(project, result)
        base = Path(args.base).resolve() if args.base else None
        if base is not None:
            if not base.is_file():
                raise ValueError("評価レポートが見つかりません")
            # 空のテンプレートではなく、表紙の入った評価レポートへ撮像内容を書く。
            layouts = [replace(item, template_path=str(base)) for item in layouts]
            prior = None
        else:
            prior = destination if destination.is_file() else None
        write_pptx_slides(layouts, destination, prior_path=prior)
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(f"saved {args.out}")
    return 0
