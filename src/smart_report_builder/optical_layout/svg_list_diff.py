"""ローカル svg_cache とリモート想定パス一覧の差分。"""

from __future__ import annotations

from pathlib import Path


def local_svg_rel_paths(cache_dir: str | Path) -> set[str]:
    root = Path(cache_dir)
    if not root.is_dir():
        return set()
    found: set[str] = set()
    for path in root.rglob("*.svg"):
        if not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        if rel.startswith("_"):
            continue
        found.add(rel)
    return found


def diff_svg_lists(
    *,
    remote_paths: set[str] | list[str],
    local_paths: set[str] | list[str] | None = None,
    cache_dir: str | Path | None = None,
    changed_paths: set[str] | list[str] | None = None,
) -> dict[str, object]:
    """差分 JSON 互換の dict を返す。"""
    remote = {str(p).replace("\\", "/") for p in remote_paths}
    if local_paths is None:
        if cache_dir is None:
            raise ValueError("local_paths か cache_dir が必要です")
        local = local_svg_rel_paths(cache_dir)
    else:
        local = {str(p).replace("\\", "/") for p in local_paths}
    changed = {str(p).replace("\\", "/") for p in (changed_paths or [])}
    changed &= remote & local
    added = sorted(remote - local)
    removed = sorted(local - remote)
    changed_sorted = sorted(changed)
    return {
        "ok": True,
        "added": added,
        "changed": changed_sorted,
        "removed": removed,
        "remote_count": len(remote),
        "local_count": len(local),
        "has_updates": bool(added or changed_sorted or removed),
    }
