"""List 同期の接続方式、エラー案内、キャッシュ入れ替え。"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

from smart_report_builder.optical_layout.list_sync import (
    AUTH_MODE_INTERACTIVE,
    AUTH_MODE_WEBLOGIN,
    DEFAULT_LIST_ID,
    DEFAULT_LIST_NAME,
    DEFAULT_LIST_SITE,
    USE_WEBLOGIN_MESSAGE,
    build_sync_command,
    final_cache_rels,
    friendly_connect_message,
    normalize_auth_mode,
    resolve_list_id,
    resolve_list_site,
    sync_script_path,
    visible_removed_rels,
)


TEAM_SITE = "https://viscotech.sharepoint.com/sites/ViSCOEvalutionReportTemplate"
TEAM_LIST_ID = "e453bf9b-2ca0-4e73-b2f1-c222bb69f132"


def test_default_site_list_and_auth_mode() -> None:
    assert DEFAULT_LIST_SITE == TEAM_SITE
    assert DEFAULT_LIST_ID == TEAM_LIST_ID
    assert DEFAULT_LIST_NAME == "レポートテンプレート図形"
    assert resolve_list_site("") == TEAM_SITE
    assert resolve_list_id("") == TEAM_LIST_ID
    assert resolve_list_id(DEFAULT_LIST_NAME) == DEFAULT_LIST_NAME
    assert (
        resolve_list_site("https://viscotech-my.sharepoint.com/personal/example")
        == "https://viscotech-my.sharepoint.com/personal/example"
    )
    assert normalize_auth_mode("") == AUTH_MODE_WEBLOGIN
    assert normalize_auth_mode("weblogin") == AUTH_MODE_WEBLOGIN
    assert normalize_auth_mode("Interactive") == AUTH_MODE_INTERACTIVE


def test_build_command_weblogin_omits_client_id(tmp_path: Path) -> None:
    script = sync_script_path()
    cmd = build_sync_command(
        script=script,
        out_dir=tmp_path,
        site="https://contoso.sharepoint.com/sites/team",
        list_id="11111111-2222-3333-4444-555555555555",
        client_id="",
        auth_mode=AUTH_MODE_WEBLOGIN,
        check_only=True,
        prune=False,
        result_json=tmp_path / "check_list.json",
    )
    assert "-AuthMode" in cmd
    assert cmd[cmd.index("-AuthMode") + 1] == AUTH_MODE_WEBLOGIN
    assert "-ClientId" not in cmd
    assert "-CheckOnly" in cmd


def test_build_command_interactive_passes_client_id(tmp_path: Path) -> None:
    cmd = build_sync_command(
        script=sync_script_path(),
        out_dir=tmp_path,
        site="https://contoso.sharepoint.com/sites/team",
        list_id="11111111-2222-3333-4444-555555555555",
        client_id="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
        auth_mode="interactive",
        check_only=False,
        prune=True,
        result_json=tmp_path / "sync_result.json",
        approved_removed_json=tmp_path / "approved_removed.json",
    )
    assert cmd[cmd.index("-AuthMode") + 1] == AUTH_MODE_INTERACTIVE
    assert cmd[cmd.index("-ClientId") + 1] == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    assert "-Prune" in cmd
    assert "-ApprovedRemovedJson" in cmd


def test_friendly_message_hides_aadsts_details() -> None:
    raw = (
        "AADSTS700016: Application with identifier '1866dbf6-128b-436d-b548-3ae78b492d6a' "
        "was not found in the directory 'd04e51b7-1496-43d1-b604-7b5e91af6d9e'."
    )
    message = friendly_connect_message(raw)
    assert message == USE_WEBLOGIN_MESSAGE
    assert "AADSTS700016" not in (message or "")
    assert friendly_connect_message("AADSTS65001: admin consent required") == USE_WEBLOGIN_MESSAGE
    assert friendly_connect_message("User canceled authentication") is None


def test_swap_keeps_cable_drawings_and_replaces_the_rest() -> None:
    remote = {"cam_svg/new_1.svg", "cable_svg/listed.svg"}
    local = {
        "cam_svg/old_1.svg",
        "cable_svg/VT Digital通常.svg",
        "cable_svg/listed.svg",
    }
    assert final_cache_rels(remote, local) == {
        "cam_svg/new_1.svg",
        "cable_svg/listed.svg",
        "cable_svg/VT Digital通常.svg",
    }
    assert visible_removed_rels(remote, local) == ["cam_svg/old_1.svg"]


def test_powershell_swap_selftest() -> None:
    script = sync_script_path()
    proc = subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(script),
            "-SelfTest",
        ],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr
    payload = json.loads(proc.stdout.strip().splitlines()[-1])
    assert payload["ok"] is True
    assert payload.get("attachment_ok") is True
    assert payload.get("swap_ok") is True
    assert payload.get("abort_ok") is True
    files = set(payload["files"])
    assert "cam_svg/new_1.svg" in files
    assert "cable_svg/VT Digital通常.svg" in files
    assert "cam_svg/old_1.svg" not in files


def test_powershell_rejects_space_joined_attachment_urls() -> None:
    """複数添付の Object[] 連結 URL を捨て、単一 FileName 照合と fallback を使う。"""
    script = sync_script_path()
    proc = subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(script),
            "-SelfTest",
        ],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
        check=False,
    )
    assert proc.returncode == 0, proc.stderr + proc.stdout
    payload = json.loads(proc.stdout.strip().splitlines()[-1])
    assert payload["attachment_ok"] is True
