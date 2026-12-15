"""svg_list_diff / list_sync の差分ロジック。"""

from __future__ import annotations

import json
from pathlib import Path

from smart_report_builder.optical_layout.list_sync import sync_script_path
from smart_report_builder.optical_layout.svg_list_diff import (
    diff_svg_lists,
    local_svg_rel_paths,
    prune_paths_for_sync,
    should_abort_on_remote_fetch,
)


def test_local_svg_rel_paths_skips_underscore_prefix(tmp_path: Path) -> None:
    (tmp_path / "cam_svg").mkdir()
    (tmp_path / "cam_svg" / "a_1.svg").write_text("<svg/>", encoding="utf-8")
    (tmp_path / "_tmp_sync").mkdir()
    (tmp_path / "_tmp_sync" / "x.svg").write_text("<svg/>", encoding="utf-8")
    assert local_svg_rel_paths(tmp_path) == {"cam_svg/a_1.svg"}


def test_diff_svg_lists_added_changed_removed() -> None:
    result = diff_svg_lists(
        remote_paths={"cam_svg/a.svg", "cam_svg/b.svg"},
        local_paths={"cam_svg/a.svg", "cam_svg/c.svg"},
        changed_paths={"cam_svg/a.svg", "cam_svg/missing.svg"},
    )
    assert result["ok"] is True
    assert result["added"] == ["cam_svg/b.svg"]
    assert result["removed"] == ["cam_svg/c.svg"]
    assert result["changed"] == ["cam_svg/a.svg"]
    assert result["has_updates"] is True
    assert result["remote_count"] == 2
    assert result["local_count"] == 2


def test_diff_svg_lists_no_updates() -> None:
    result = diff_svg_lists(
        remote_paths=["lens_svg/x_1.svg"],
        local_paths=["lens_svg/x_1.svg"],
    )
    assert result["has_updates"] is False
    assert result["added"] == []
    assert result["changed"] == []
    assert result["removed"] == []


def test_diff_svg_lists_from_cache_dir(tmp_path: Path) -> None:
    (tmp_path / "led_svg").mkdir()
    (tmp_path / "led_svg" / "old_1.svg").write_text("<svg/>", encoding="utf-8")
    result = diff_svg_lists(
        remote_paths={"led_svg/new_1.svg"},
        cache_dir=tmp_path,
    )
    assert result["added"] == ["led_svg/new_1.svg"]
    assert result["removed"] == ["led_svg/old_1.svg"]
    assert json.dumps(result)  # JSON 互換


def test_sync_script_path_exists() -> None:
    assert sync_script_path().name == "sync_svg_list.ps1"
    assert sync_script_path().is_file()


def test_abort_on_fetch_failure_or_empty_response() -> None:
    assert should_abort_on_remote_fetch(fetch_failed=True, remote_count=10) is True
    assert should_abort_on_remote_fetch(fetch_failed=False, remote_count=0) is True
    assert should_abort_on_remote_fetch(fetch_failed=False, remote_count=3) is False


def test_prune_only_approved_removed_paths() -> None:
    approved = ["cam_svg/old_1.svg", "led_svg/gone_1.svg"]
    computed = ["cam_svg/old_1.svg", "cam_svg/extra_unapproved.svg"]
    assert prune_paths_for_sync(
        approved_removed=approved,
        computed_removed=computed,
    ) == ["cam_svg/old_1.svg", "led_svg/gone_1.svg"]
    # 承認リスト無しでは誤って計算差分を消さない
    assert prune_paths_for_sync(approved_removed=None, computed_removed=computed) == []
    assert prune_paths_for_sync(
        approved_removed=None,
        computed_removed=computed,
        allow_computed_without_approval=True,
    ) == sorted(computed)
    # 空の承認リストは「削除ゼロ」
    assert prune_paths_for_sync(approved_removed=[], computed_removed=computed) == []


def test_empty_remote_must_not_imply_delete_all(tmp_path: Path) -> None:
    (tmp_path / "cam_svg").mkdir()
    (tmp_path / "cam_svg" / "keep_1.svg").write_text("<svg/>", encoding="utf-8")
    # 取得失敗・空応答相当: abort なら diff の removed を適用しない
    assert should_abort_on_remote_fetch(fetch_failed=False, remote_count=0) is True
    dangerous = diff_svg_lists(remote_paths=set(), cache_dir=tmp_path)
    assert dangerous["removed"] == ["cam_svg/keep_1.svg"]
    assert prune_paths_for_sync(
        approved_removed=None,
        computed_removed=list(dangerous["removed"]),
    ) == []
