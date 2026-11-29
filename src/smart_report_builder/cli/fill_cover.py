"""評価レポートの表紙と評価結果を、確認済みの項目で更新する。"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from smart_report_builder.evaluation_cover import CoverFields, fill_evaluation_cover


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="fill-cover",
        description="Write the cover and the result slide of an evaluation report",
    )
    parser.add_argument("pptx")
    parser.add_argument("--fields", required=True)
    args = parser.parse_args(argv)
    try:
        fill_evaluation_cover(Path(args.pptx), CoverFields.from_json(args.fields))
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print("filled")
    return 0
