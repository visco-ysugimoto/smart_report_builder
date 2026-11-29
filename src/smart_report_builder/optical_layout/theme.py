"""レイアウトの色テーマ。設定ウインドウから渡す(省略時は従来の既定色)。"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any


Rgb = tuple[int, int, int]


def parse_rgb(value: Any, default: Rgb) -> Rgb:
    """#RRGGBB / [r,g,b] / (r,g,b) を (r,g,b) にする。読めなければ default。"""
    if value is None:
        return default
    if isinstance(value, (list, tuple)) and len(value) >= 3:
        try:
            return (int(value[0]) & 255, int(value[1]) & 255, int(value[2]) & 255)
        except (TypeError, ValueError):
            return default
    text = str(value).strip()
    if text.startswith("#") and len(text) == 7:
        try:
            return (int(text[1:3], 16), int(text[3:5], 16), int(text[5:7], 16))
        except ValueError:
            return default
    return default


def rgb_to_hex(rgb: Rgb) -> str:
    return f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"


@dataclass(frozen=True)
class LayoutTheme:
    axis: Rgb = (0, 112, 192)
    ray: Rgb = (0, 160, 0)
    light_label: Rgb = (0, 128, 0)
    dim: Rgb = (192, 0, 192)
    work: Rgb = (200, 200, 200)
    note: Rgb = (60, 60, 60)
    caption: Rgb = (64, 64, 64)

    @classmethod
    def from_dict(cls, data: dict[str, Any] | None) -> "LayoutTheme":
        base = cls()
        if not data:
            return base
        return cls(
            axis=parse_rgb(data.get("axis_color") or data.get("axis"), base.axis),
            ray=parse_rgb(data.get("ray_color") or data.get("ray"), base.ray),
            light_label=parse_rgb(
                data.get("light_label_color") or data.get("light_label"), base.light_label
            ),
            dim=parse_rgb(data.get("dim_color") or data.get("dim"), base.dim),
            work=parse_rgb(data.get("work_color") or data.get("work"), base.work),
            note=parse_rgb(data.get("note_color") or data.get("note"), base.note),
            caption=parse_rgb(data.get("caption_color") or data.get("caption"), base.caption),
        )

    def to_dict(self) -> dict[str, str]:
        return {
            "axis_color": rgb_to_hex(self.axis),
            "ray_color": rgb_to_hex(self.ray),
            "light_label_color": rgb_to_hex(self.light_label),
            "dim_color": rgb_to_hex(self.dim),
            "work_color": rgb_to_hex(self.work),
            "note_color": rgb_to_hex(self.note),
            "caption_color": rgb_to_hex(self.caption),
        }


DEFAULT_THEME = LayoutTheme()
