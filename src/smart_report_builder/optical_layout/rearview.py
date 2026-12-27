"""背面図(カメラを後ろから見た図)の部品。

座標: x = 左から順に並べた位置(正面図の位置 X の順)、y = 0 が図の中心(下 +)。縮尺は実寸。
  図はカメラの背面図(JOIN の目印がない、番号の最も大きい図 8→2)。取り付け向き 90° は 90°、180° は 180° 回す。
"""

from __future__ import annotations

from .geometry import StageLayout
from .library import PartLibrary
from .topview import TopItem, top_bbox

REAR_GAP = 20.0   # 図と図の間(mm)


def rear_items(lib: PartLibrary, layout: StageLayout, notes: list[str] | None = None) -> list[TopItem]:
    notes = notes if notes is not None else layout.notes
    items: list[TopItem] = []
    x = 0.0
    for c in sorted((c for c in layout.cameras if c.ok), key=lambda c: c.focus[0]):
        p = lib.rear_part(c.spec.camera_model)
        if p is None:
            notes.append(f"{c.id}: カメラ背面の図がないため、背面図ではカメラを省略")
            continue
        rot = 90.0 if c.spec.orientation == 90 else 180.0 if c.spec.orientation == 180 else 0.0
        span = p.h if c.spec.orientation == 90 else p.w
        if items:
            x += REAR_GAP
        items.append(TopItem("picture", f"{c.id}_カメラ背面", x + span / 2, 0, p.w, p.h, rot, 0, p, owner=c.id))
        x += span
    return items


def rear_bbox(items: list[TopItem]) -> tuple[float, float, float]:
    """(x0, x1, 全高さ)。高さは y = 0 を中心に対称。"""
    return top_bbox(items) if items else (0.0, 0.0, 0.0)
