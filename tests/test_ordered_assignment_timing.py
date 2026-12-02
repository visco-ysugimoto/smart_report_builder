"""register_ordered_assets の登録速度計測（閾値アサートなし）。"""

from __future__ import annotations

import time
from pathlib import Path

import pytest
from PIL import Image

from smart_report_builder.ordered_assignment import register_ordered_assets
from smart_report_builder.project_factory import create_report


def _record(path: Path, index: int) -> dict:
    return {
        "path": str(path),
        "source": "folder",
        "listIndex": index,
        "fileName": path.name,
    }


@pytest.mark.parametrize("count", [300, 2000])
def test_register_ordered_assets_batch_timing(tmp_path: Path, count: int, capsys: pytest.CaptureFixture[str]) -> None:
    project = create_report()
    records = []
    for index in range(1, count + 1):
        image = tmp_path / f"img_{index:04d}.png"
        Image.new("RGB", (4, 4), (index % 250, 10, 20)).save(image)
        records.append(_record(image, index))

    started = time.perf_counter()
    added, updated, ids = register_ordered_assets(project, records)
    elapsed_ms = (time.perf_counter() - started) * 1000

    assert added == count and updated == 0
    assert len(ids) == count
    assert len({asset.id for asset in project.assets}) == count
    print(f"MEASURE register_ordered_assets count={count} ms={elapsed_ms:.1f} per_record_us={elapsed_ms * 1000 / count:.1f}")