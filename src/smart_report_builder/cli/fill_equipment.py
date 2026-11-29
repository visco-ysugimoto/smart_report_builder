"""機器リスト xlsm の内容を評価レポートへ書き込む。"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from smart_report_builder.equipment_slides import fill_equipment_slides


def run(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="fill-equipment",
        description="Write equipment list and camera FOV tables into an evaluation report",
    )
    parser.add_argument("pptx")
    parser.add_argument("--xlsm", required=True)
    args = parser.parse_args(argv)
    try:
        fill_equipment_slides(Path(args.pptx), Path(args.xlsm))
    except (ValueError, OSError) as exc:
        print(str(exc), file=sys.stderr)
        return 1
    print("filled")
    return 0
