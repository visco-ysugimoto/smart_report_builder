"""光学系レイアウトの試験で共通に使うもの。"""

from __future__ import annotations

import json
import os
from pathlib import Path

FIXTURES = Path(__file__).resolve().parent / "fixtures" / "optical"
SVG_ROOT = FIXTURES / "svg_cache"
GOLDEN = FIXTURES / "golden"
DOCS = Path(__file__).resolve().parents[1] / "docs"


def golden_files() -> list[Path]:
    return sorted(GOLDEN.glob("*.json"))


def load_golden(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def find_doc(env: str, *names: str) -> Path | None:
    """試験に使う実物の資料(xlsm・評価レポート)。環境変数 → リポジトリの docs の順に探す。"""
    if os.environ.get(env) and Path(os.environ[env]).is_file():
        return Path(os.environ[env])
    for n in names:
        p = DOCS / n
        if p.is_file():
            return p
    return None
