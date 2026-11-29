"""光学系レイアウト(カメラ・レンズ・ケーブル・照明の配置図)を作るコア。

UI にも PowerPoint にも依存しない。依存: python-pptx・Pillow・openpyxl と標準ライブラリだけ。
VBA 版 layout_tool v0.6.1 の配置計算を移したもの(同じ入力で同じ位置になることを試験で確かめている)。
"""

from .api import (build_layout, fill_layout_slides, layout_preview, layout_to_dict, read_layout_spec,
                  resolve_svg_root, stage_scene)
from .model import PATTERNS, SCHEMA_VERSION, VIEWS, Camera, LayoutSpec, Light, SpecError, Stage, json_schema

__all__ = [
    "build_layout", "fill_layout_slides", "layout_preview", "layout_to_dict", "read_layout_spec", "resolve_svg_root",
    "stage_scene", "Camera", "Light", "Stage", "LayoutSpec", "SpecError", "PATTERNS", "VIEWS", "SCHEMA_VERSION",
    "json_schema",
]
