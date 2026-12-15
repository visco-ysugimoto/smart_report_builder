"""SharePoint のテンプレート図形 List → ローカル svg_cache 同期。"""

from __future__ import annotations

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


def sync_svg_list(
    out_dir: str | Path,
    site: str = DEFAULT_LIST_SITE,
    list_id: str = DEFAULT_LIST_ID,
    timeout_sec: int = 3600,
) -> tuple[int, str]:
    """List を out_dir に同期する。(exit_code, 結合ログ)。"""
    if not str(site).strip() or not str(list_id).strip():
        return 1, "SharePoint の --site と --list-id を指定してください（個人サイトの既定値はありません）。"
    script = sync_script_path()
    if not script.is_file():
        return 1, f"同期スクリプトがありません: {script}"
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    cmd = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(script),
        "-OutDir",
        str(out),
        "-Site",
        site,
        "-ListId",
        list_id,
    ]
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
        return 1, str(exc)
    log_path = out / "sync_list.log"
    log_text = ""
    if log_path.is_file():
        log_text = log_path.read_text(encoding="utf-8", errors="replace")
    combined = "\n".join(
        part for part in (proc.stdout.strip(), proc.stderr.strip(), log_text.strip()) if part
    )
    return proc.returncode, combined


def main(argv: list[str] | None = None) -> int:
    import argparse

    p = argparse.ArgumentParser(prog="sync-svg-list")
    p.add_argument("--out", required=True, help="svg_cache の出力先")
    p.add_argument("--site", default=DEFAULT_LIST_SITE, help="組織の SharePoint サイト URL")
    p.add_argument("--list-id", default=DEFAULT_LIST_ID, help="テンプレート図形 List の GUID")
    a = p.parse_args(argv)
    code, text = sync_svg_list(a.out, a.site, a.list_id)
    if text:
        sys.stdout.write(text if text.endswith("\n") else text + "\n")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
