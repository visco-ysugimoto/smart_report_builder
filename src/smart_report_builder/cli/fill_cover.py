"""評価レポートの表紙と評価結果を、確認済みの項目で更新する。"""

from __future__ import annotations

import argparse
import json
import sys
from tempfile import NamedTemporaryFile
from shutil import copyfile
from pathlib import Path

from smart_report_builder.equipment_slides import fill_equipment_slides
from smart_report_builder.evaluation_cover import CoverFields, fill_evaluation_cover, read_evaluation_cover


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="fill-cover",
        description="Write the cover and the result slide of an evaluation report",
    )
    parser.add_argument("pptx")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--fields")
    mode.add_argument("--read", action="store_true")
    parser.add_argument("--xlsm")
    parser.add_argument("--keep-cover", action="store_true")
    args = parser.parse_args(argv)
    try:
        report = Path(args.pptx)
        if args.read:
            print(json.dumps(read_evaluation_cover(report)))
            return 0
        fields = CoverFields.from_json(args.fields)
        with NamedTemporaryFile(dir=report.parent, suffix=".pptx", delete=False) as handle:
            staged = Path(handle.name)
        try:
            copyfile(report, staged)
            if not args.keep_cover:
                fill_evaluation_cover(staged, fields)
            if args.xlsm:
                fill_equipment_slides(staged, Path(args.xlsm))
            staged.replace(report)
        finally:
            staged.unlink(missing_ok=True)
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print("filled")
    return 0
