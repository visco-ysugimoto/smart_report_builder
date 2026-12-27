"""SharePoint のテンプレート図形 List → ローカル svg_cache 同期 / 差分確認。"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

# 既定はチームサイトの「レポートテンプレート図形」。個人サイトや他人のアプリ ID は埋め込まない。
# 設定でサイト URL / リスト ID（またはリスト名）を変更できる。ID を優先し、空なら既定 ID。
# Interactive のときだけ --client-id。
DEFAULT_LIST_SITE = "https://viscotech.sharepoint.com/sites/ViSCOEvalutionReportTemplate"
DEFAULT_LIST_ID = "e453bf9b-2ca0-4e73-b2f1-c222bb69f132"
DEFAULT_LIST_NAME = "レポートテンプレート図形"
DEFAULT_CLIENT_ID = ""
AUTH_MODE_WEBLOGIN = "WebLogin"
AUTH_MODE_INTERACTIVE = "Interactive"
USE_WEBLOGIN_MESSAGE = (
    "アプリ登録では接続できません。設定の接続方式を WebLogin に切り替えて、"
    "もう一度リスト更新を押してください。"
)
CABLE_CARRY_PREFIX = "cable_svg/"


def resolve_list_site(value: str | None) -> str:
    text = str(value or "").strip()
    return text or DEFAULT_LIST_SITE


def resolve_list_id(value: str | None) -> str:
    """空なら既定の List ID。GUID でもリスト名でも、指定があればそのまま使う。"""
    text = str(value or "").strip()
    return text or DEFAULT_LIST_ID


def normalize_auth_mode(value: str | None) -> str:
    if str(value or "").strip().lower() == AUTH_MODE_INTERACTIVE.lower():
        return AUTH_MODE_INTERACTIVE
    return AUTH_MODE_WEBLOGIN


def friendly_connect_message(raw: str) -> str | None:
    """Interactive のアプリ未登録・管理者同意エラーは、生の AADSTS を返さない。"""
    text = raw or ""
    if "AADSTS700016" in text or "AADSTS65001" in text:
        return USE_WEBLOGIN_MESSAGE
    return None


def final_cache_rels(remote_rels: set[str] | list[str], local_rels: set[str] | list[str]) -> set[str]:
    """入れ替え後に残す相対パス。リストの図に加え、リストに無い cable_svg を引き継ぐ。"""
    remote = {str(p).replace("\\", "/") for p in remote_rels}
    kept = set(remote)
    for raw in local_rels:
        rel = str(raw).replace("\\", "/")
        if rel.startswith(CABLE_CARRY_PREFIX) and rel not in remote:
            kept.add(rel)
    return kept


def visible_removed_rels(remote_rels: set[str] | list[str], local_rels: set[str] | list[str]) -> list[str]:
    """差分の削除候補。引き継ぐ cable_svg は消えないので出さない。"""
    remote = {str(p).replace("\\", "/") for p in remote_rels}
    local = {str(p).replace("\\", "/") for p in local_rels}
    return sorted(
        rel
        for rel in local
        if rel not in remote and not rel.startswith(CABLE_CARRY_PREFIX)
    )


def build_sync_command(
    *,
    script: Path,
    out_dir: Path,
    site: str,
    list_id: str,
    client_id: str,
    auth_mode: str,
    check_only: bool,
    prune: bool,
    result_json: Path,
    approved_removed_json: Path | None = None,
) -> list[str]:
    mode = normalize_auth_mode(auth_mode)
    cmd = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(script),
        "-OutDir",
        str(out_dir),
        "-Site",
        site,
        "-ListId",
        list_id,
        "-AuthMode",
        mode,
        "-ResultJson",
        str(result_json),
    ]
    if mode == AUTH_MODE_INTERACTIVE:
        cmd.extend(["-ClientId", client_id])
    if check_only:
        cmd.append("-CheckOnly")
    if prune:
        cmd.append("-Prune")
    if approved_removed_json is not None:
        cmd.extend(["-ApprovedRemovedJson", str(approved_removed_json)])
    return cmd


def sync_script_path() -> Path:
    """リポジトリの tools/sync_svg_list.ps1 を探す。"""
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "tools" / "sync_svg_list.ps1"
        if candidate.is_file():
            return candidate
    return here.parents[3] / "tools" / "sync_svg_list.ps1"


def _apply_friendly_auth(payload: dict[str, object] | None, combined: str) -> dict[str, object] | None:
    message = friendly_connect_message(combined)
    if payload is None or message is None:
        return payload
    rewritten = dict(payload)
    rewritten["ok"] = False
    rewritten["error"] = "use_weblogin"
    rewritten["message"] = message
    return rewritten


def _run_script(
    *,
    out_dir: Path,
    site: str,
    list_id: str,
    client_id: str,
    auth_mode: str,
    check_only: bool,
    prune: bool,
    timeout_sec: int,
    approved_removed: list[str] | None = None,
) -> tuple[int, str, dict[str, object] | None]:
    script = sync_script_path()
    if not script.is_file():
        return 1, f"同期スクリプトがありません: {script}", None
    out_dir.mkdir(parents=True, exist_ok=True)
    result_json = out_dir / ("check_list.json" if check_only else "sync_result.json")
    approved_path: Path | None = None
    if approved_removed is not None:
        approved_path = out_dir / "approved_removed.json"
        approved_path.write_text(
            json.dumps(
                [str(p).replace("\\", "/") for p in approved_removed],
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
    cmd = build_sync_command(
        script=script,
        out_dir=out_dir,
        site=site,
        list_id=list_id,
        client_id=client_id,
        auth_mode=auth_mode,
        check_only=check_only,
        prune=prune,
        result_json=result_json,
        approved_removed_json=approved_path,
    )
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout_sec,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, str(exc), None
    log_path = out_dir / "sync_list.log"
    log_text = ""
    if log_path.is_file():
        log_text = log_path.read_text(encoding="utf-8", errors="replace")
    combined = "\n".join(
        part for part in (proc.stdout.strip(), proc.stderr.strip(), log_text.strip()) if part
    )
    payload: dict[str, object] | None = None
    if result_json.is_file():
        try:
            decoded = json.loads(result_json.read_text(encoding="utf-8"))
            if isinstance(decoded, dict):
                payload = decoded
        except (OSError, json.JSONDecodeError):
            payload = None
    payload = _apply_friendly_auth(payload, combined)
    return proc.returncode, combined, payload


def _missing_credentials(site: str, list_id: str, auth_mode: str, client_id: str) -> str | None:
    if not resolve_list_site(site) or not resolve_list_id(list_id):
        return "SharePoint の --site と --list-id を指定してください。"
    if normalize_auth_mode(auth_mode) == AUTH_MODE_INTERACTIVE and not str(client_id).strip():
        return "Interactive では --client-id を指定してください。WebLogin なら不要です。"
    return None


def sync_svg_list(
    out_dir: str | Path,
    site: str = DEFAULT_LIST_SITE,
    list_id: str = DEFAULT_LIST_ID,
    client_id: str = DEFAULT_CLIENT_ID,
    auth_mode: str = AUTH_MODE_WEBLOGIN,
    timeout_sec: int = 3600,
    prune: bool = True,
    approved_removed: list[str] | None = None,
) -> tuple[int, str]:
    """List を out_dir に同期する。(exit_code, 結合ログ)。"""
    site = resolve_list_site(site)
    list_id = resolve_list_id(list_id)
    missing = _missing_credentials(site, list_id, auth_mode, client_id)
    if missing:
        return 1, missing
    code, text, _ = _run_script(
        out_dir=Path(out_dir),
        site=site,
        list_id=list_id,
        client_id=client_id,
        auth_mode=auth_mode,
        check_only=False,
        prune=prune,
        timeout_sec=timeout_sec,
        approved_removed=approved_removed,
    )
    return code, text


def check_svg_list(
    out_dir: str | Path,
    site: str = DEFAULT_LIST_SITE,
    list_id: str = DEFAULT_LIST_ID,
    client_id: str = DEFAULT_CLIENT_ID,
    auth_mode: str = AUTH_MODE_WEBLOGIN,
    timeout_sec: int = 600,
) -> tuple[int, dict[str, object] | None, str]:
    """差分だけ確認する。(exit_code, JSON dict or None, log)。"""
    site = resolve_list_site(site)
    list_id = resolve_list_id(list_id)
    missing = _missing_credentials(site, list_id, auth_mode, client_id)
    if missing:
        return 1, None, missing
    code, text, payload = _run_script(
        out_dir=Path(out_dir),
        site=site,
        list_id=list_id,
        client_id=client_id,
        auth_mode=auth_mode,
        check_only=True,
        prune=False,
        timeout_sec=timeout_sec,
    )
    return code, payload, text


def main(argv: list[str] | None = None) -> int:
    import argparse

    p = argparse.ArgumentParser(prog="sync-svg-list")
    p.add_argument("--out", required=True, help="svg_cache の出力先")
    p.add_argument("--site", default=DEFAULT_LIST_SITE, help="組織の SharePoint サイト URL")
    p.add_argument("--list-id", default=DEFAULT_LIST_ID, help="テンプレート図形 List の GUID")
    p.add_argument(
        "--client-id",
        default=DEFAULT_CLIENT_ID,
        help="Interactive のときだけ使う自社 Entra アプリのクライアント ID",
    )
    p.add_argument(
        "--auth-mode",
        default=AUTH_MODE_WEBLOGIN,
        choices=(AUTH_MODE_WEBLOGIN, AUTH_MODE_INTERACTIVE),
        help="WebLogin（既定）または Interactive",
    )
    p.add_argument(
        "--check-only",
        action="store_true",
        help="ダウンロードせず差分 JSON だけ出す",
    )
    p.add_argument(
        "--no-prune",
        action="store_true",
        help="同期後にリモートに無いローカル SVG を残す",
    )
    p.add_argument(
        "--approved-removed-json",
        default="",
        help="承認済み削除パスの JSON 配列ファイル（指定時はこの一覧だけ削除）",
    )
    a = p.parse_args(argv)
    if a.check_only:
        code, payload, text = check_svg_list(
            a.out, a.site, a.list_id, a.client_id, a.auth_mode
        )
        if payload is not None:
            sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        elif text:
            sys.stdout.write(text if text.endswith("\n") else text + "\n")
        return code
    approved: list[str] | None = None
    if str(a.approved_removed_json).strip():
        path = Path(a.approved_removed_json)
        try:
            decoded = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(decoded, list):
                approved = [str(item) for item in decoded]
            else:
                return 1
        except (OSError, json.JSONDecodeError):
            return 1
    code, text = sync_svg_list(
        a.out,
        a.site,
        a.list_id,
        a.client_id,
        a.auth_mode,
        prune=not a.no_prune,
        approved_removed=approved,
    )
    if text:
        sys.stdout.write(text if text.endswith("\n") else text + "\n")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
