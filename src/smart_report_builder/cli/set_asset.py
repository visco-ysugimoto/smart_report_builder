"""画像ごとの判定を保存する。"""

from __future__ import annotations

import argparse
import sys

from smart_report_builder import roi_edit
from smart_report_builder.image_marks import VERDICTS


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="set-asset-meta", description="Set the per-image verdict")
    parser.add_argument("project")
    parser.add_argument("asset_id")
    parser.add_argument("--verdict", choices=(*VERDICTS, "none"))
    parser.add_argument("--layout")
    parser.add_argument("--pptx")
    args = parser.parse_args(argv)
    try:
        project = roi_edit.load_project(args.project)
        asset = next((item for item in project.assets if item.id == args.asset_id), None)
        if asset is None:
            raise ValueError("画像が見つからない")
        if args.verdict == "none":
            asset.verdict = None
        elif args.verdict is not None:
            asset.verdict = args.verdict
        roi_edit._save_outputs(project, args.project, args.layout, args.pptx, record_undo=True)
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print(f"asset {args.asset_id}")
    return 0
