"""プロジェクト JSON の保存と再読込。

素材はパス参照だけを保存し、画像本体はコピーも変更もしない。
同じドライブ上のパスはプロジェクトファイルからの相対パスにする。
配置結果は派生データで、再読込後に layout_slide で計算し直す。
"""

from __future__ import annotations

import json
import os
import stat
from contextlib import contextmanager
from contextvars import ContextVar
from pathlib import Path
from typing import Any

from smart_report_builder.models import (
    LayoutResult,
    Project,
    layout_result_from_dict,
    layout_result_to_dict,
    project_from_dict,
    project_to_dict,
)


def save_project(project: Project, path: str | Path) -> None:
    destination = Path(path)
    payload = project_to_dict(project)
    project_dir = destination.parent
    for stored, asset in zip(payload["assets"], project.assets, strict=True):
        stored["path"] = _to_stored_path(asset.path, project_dir)
    if project.image_library is not None:
        payload["imageLibrary"] = convert_library_paths(project.image_library, project_dir, store=True)
    _write_json(destination, payload)


def load_project(path: str | Path) -> Project:
    source = Path(path)
    payload = _read_json_object(source)
    return project_from_stored_dict(payload, source.parent)


def project_from_stored_dict(
    payload: dict[str, Any],
    project_dir: Path,
    path_cache: dict[tuple[Path, str], str] | None = None,
) -> Project:
    design = payload.get("designMaster")
    if isinstance(design, dict):
        for key, name in (("templatePath", "template.pptx"), ("chromeImage", "chrome.png")):
            stored = design.get(key)
            local = project_dir / name
            if isinstance(stored, str) and Path(stored).name == name and local.is_file():
                design[key] = str(local.resolve())
    assets = payload.get("assets")
    if isinstance(assets, list):
        for asset in assets:
            if isinstance(asset, dict) and "path" in asset and asset["path"] is not None:
                stored_path = str(asset["path"])
                if path_cache is None:
                    asset["path"] = _from_stored_path(stored_path, project_dir)
                else:
                    key = (project_dir, stored_path)
                    resolved = path_cache.get(key)
                    if resolved is None:
                        resolved = _from_stored_path(stored_path, project_dir)
                        path_cache[key] = resolved
                    asset["path"] = resolved
    if payload.get("imageLibrary") is not None:
        payload["imageLibrary"] = convert_library_paths(payload["imageLibrary"], project_dir, store=False)
    return project_from_dict(payload)


def convert_library_paths(library: Any, project_dir: Path, *, store: bool) -> Any:
    """画像ソースのパスを、プロジェクトと一緒に移動できる形へ変換する。"""
    if not isinstance(library, dict) or not isinstance(library.get("sources"), list):
        return library

    def convert(value: Any) -> Any:
        if not isinstance(value, str) or not value:
            return value
        path = Path(value)
        if store:
            if not path.is_absolute():
                return value
            try:
                return Path(os.path.relpath(value, project_dir)).as_posix()
            except (OSError, ValueError):
                return value
        if path.is_absolute():
            return value
        return os.path.normpath(os.path.join(str(project_dir), value))

    sources = []
    for source in library["sources"]:
        if not isinstance(source, dict):
            sources.append(source)
            continue
        copied = dict(source)
        if copied.get("zipPath"):
            copied["zipPath"] = convert(copied["zipPath"])
        if copied.get("kind") in {"folder", "vtv", "taskFile"} and copied.get("origin"):
            copied["origin"] = convert(copied["origin"])
        groups = copied.get("groups")
        if isinstance(groups, list):
            new_groups = []
            for group in groups:
                if not isinstance(group, dict) or not isinstance(group.get("images"), list):
                    new_groups.append(group)
                    continue
                new_group = dict(group)
                images = []
                for image in group["images"]:
                    if isinstance(image, dict):
                        image = dict(image)
                        for key in ("filePath", "importedPath"):
                            if image.get(key):
                                image[key] = convert(image[key])
                    images.append(image)
                new_group["images"] = images
                new_groups.append(new_group)
            copied["groups"] = new_groups
        sources.append(copied)
    result = dict(library)
    result["sources"] = sources
    return result


def missing_asset_paths(project: Project) -> list[str]:
    missing: list[str] = []
    for asset in project.assets:
        if not Path(asset.path).is_file():
            missing.append(asset.path)
    return missing


def save_layout_result(result: LayoutResult, path: str | Path) -> None:
    _write_json(Path(path), layout_result_to_dict(result))


def load_layout_result(path: str | Path) -> LayoutResult:
    return layout_result_from_dict(_read_json_object(Path(path)))


class _OpeningPaths:
    """同じフォルダの素材を、開く処理の間だけまとめて解決する。"""

    def __init__(self) -> None:
        self.seen: set[Path] = set()
        self.directories: dict[Path, dict[str, Path] | None] = {}
        self.resolved: set[str] = set()
        self.project_dirs: dict[Path, Path] = {}

    def resolve(self, path: Path) -> Path:
        if os.name != "nt" or not path.is_absolute():
            return path.resolve()
        name = path.name
        if (
            not name
            or name in {".", ".."}
            or ":" in name
            or name.endswith((".", " "))
            or str(path).startswith("\\\\?\\")
        ):
            return path.resolve()
        parent = path.parent
        if parent not in self.seen:
            self.seen.add(parent)
            return path.resolve()
        if parent not in self.directories:
            entries: dict[str, Path] | None = {}
            try:
                resolved_parent = parent.resolve()
                folded: dict[str, Path | None] = {}
                with os.scandir(resolved_parent) as iterator:
                    for count, entry in enumerate(iterator):
                        if count >= 20000:
                            entries = None
                            break
                        info = entry.stat(follow_symlinks=False)
                        attributes = getattr(info, "st_file_attributes", 0)
                        key = entry.name.lower()
                        candidate = resolved_parent / entry.name
                        if (
                            attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT
                            or not stat.S_ISREG(info.st_mode)
                            or len(str(candidate)) >= 260
                            or key in folded
                        ):
                            folded[key] = None
                        else:
                            folded[key] = candidate
                if entries is not None:
                    entries = {
                        key: value
                        for key, value in folded.items()
                        if value is not None
                    }
            except (OSError, ValueError):
                entries = None
            self.directories[parent] = entries
        entries = self.directories[parent]
        if entries is not None:
            found = entries.get(name.lower())
            # Windows と Python で大文字小文字の扱いが異なる文字は個別に解決する。
            if found is not None and (name == found.name or (name.isascii() and found.name.isascii())):
                return found
        return path.resolve()

    def project_directory(self, directory: Path) -> Path:
        resolved = self.project_dirs.get(directory)
        if resolved is None:
            resolved = directory.resolve()
            self.project_dirs[directory] = resolved
        return resolved


_opening_paths: ContextVar[_OpeningPaths | None] = ContextVar("opening_paths", default=None)


@contextmanager
def reuse_opening_paths():
    token = _opening_paths.set(_OpeningPaths())
    try:
        yield
    finally:
        _opening_paths.reset(token)


def _to_stored_path(asset_path: str, project_dir: Path) -> str:
    source = Path(asset_path)
    if not source.is_absolute():
        return source.as_posix()
    try:
        cache = _opening_paths.get()
        if cache is None:
            relative = os.path.relpath(source.resolve(), project_dir.resolve())
        else:
            resolved = source if asset_path in cache.resolved else cache.resolve(source)
            relative = os.path.relpath(resolved, cache.project_directory(project_dir))
    except (OSError, ValueError):
        return str(source)
    return Path(relative).as_posix()


def _from_stored_path(stored: str, project_dir: Path) -> str:
    path = Path(stored)
    if path.is_absolute():
        return str(path)
    cache = _opening_paths.get()
    if cache is None:
        return str((project_dir / path).resolve())
    resolved = str(cache.resolve(project_dir / path))
    cache.resolved.add(resolved)
    return resolved


def _write_json(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.parent / f"{path.name}.tmp"
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    temporary.write_text(text, encoding="utf-8")
    try:
        os.replace(temporary, path)
    except Exception:
        temporary.unlink(missing_ok=True)
        raise


def _read_json_object(path: Path) -> dict[str, Any]:
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        raise
    try:
        payload = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError(f"JSON として読めない: {path.name}") from exc
    if not isinstance(payload, dict):
        raise ValueError(f"JSON オブジェクトではない: {path.name}")
    return payload
