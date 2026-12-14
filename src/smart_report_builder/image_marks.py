"""画像に載せる判定。"""

from __future__ import annotations

VERDICTS = ("OK", "NG", "hold")

VERDICT_LABELS = {"OK": "OK", "NG": "NG", "hold": "保留"}


def image_mark_fields(asset) -> dict:
    """配置結果へ写す素材の判定。未設定なら空。"""
    if getattr(asset, "verdict", None) in VERDICTS:
        return {"verdict": asset.verdict}
    return {}
