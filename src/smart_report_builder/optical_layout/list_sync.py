"""SharePoint のテンプレート図形 List → ローカル svg_cache 同期 / 差分確認。"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

# 配布物に個人サイトを埋め込まない。呼び出し側で --site / --list-id を渡す。
DEFAULT_LIST_SITE = ""
DEFAULT_LIST_ID = ""


def sync_script_path() -> Path:
    """リポジトリの tools/sync_svg_list.ps1 を探す。"""
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "tools" / "sync_svg_list.ps1"
        if candidate.is_file():
            return candidate
    return here.parents[3] / "tools" / "sync_svg_list.ps1"


def _run_script(
    *,
    out_dir: Path,
    site: str,
    list_id: str,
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
        "-ResultJson",
        str(result_json),
    ]
    if check_only:
        cmd.append("-CheckOnly")
    if prune:
        cmd.append("-Prune")
    if approved_removed is not None:
        approved_path = out_dir / "approved_removed.json"
        approved_path.write_text(
            json.dumps(
                [str(p).replace("\\", "/") for p in approved_removed],
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        cmd.extend(["-ApprovedRemovedJson", str(approved_path)])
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
    return proc.returncode, combined, payload


def sync_svg_list(
    out_dir: str | Path,
    site: str = DEFAULT_LIST_SITE,
    list_id: str = DEFAULT_LIST_ID,
    timeout_sec: int = 3600,
    prune: bool = True,
    approved_removed: list[str] | None = None,
) -> tuple[int, str]:
    """List を out_dir に同期する。(exit_code, 結合ログ)。"""
    if not str(site).strip() or not str(list_id).strip():
        return 1, "SharePoint の --site と --list-id を指定してください（個人サイトの既定値はありません）。"
    code, text, _ = _run_script(
        out_dir=Path(out_dir),
        site=site,
        list_id=list_id,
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
    timeout_sec: int = 120,
) -> tuple[int, dict[str, object] | None, str]:
    """差分だけ確認する。(exit_code, JSON dict or None, log)。"""
    if not str(site).strip() or not str(list_id).strip():
        return 1, None, "SharePoint の --site と --list-id を指定してください。"
    code, text, payload = _run_script(
        out_dir=Path(out_dir),
        site=site,
        list_id=list_id,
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
        code, payload, text = check_svg_list(a.out, a.site, a.list_id)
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
        prune=not a.no_prune,
        approved_removed=approved,
    )
    if text:
        sys.stdout.write(text if text.endswith("\n") else text + "\n")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
