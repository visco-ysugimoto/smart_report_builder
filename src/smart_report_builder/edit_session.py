"""プレビュー用の編集セッション（メモリ上で編集し、明示的 save までディスクへ書かない）。

**CLI とセッションの境界**

- コマンドラインから ``python -m smart_report_builder.roi_edit ...`` を直接叩くと、
  ``load_project`` / ``_save_outputs`` は本来の実装のまま動き、``project.json`` や
  ``layout.pptx`` などはコマンド成功のたびに更新される。
- Flutter プレビューは ``edit-session`` サブプロセスを立て、JSON 行プロトコルで
  ``open`` / ``run`` / ``save`` を送る。``run`` 中だけ ``_install()`` が
  ``roi_edit.load_project`` と ``roi_edit._save_outputs`` をフックし、既に開いている
  プロジェクトパスならディスクを読まず・書かず、メモリ上の ``Project`` を返す /
  ``note_save`` で更新する。
- 実ファイルへの反映（project / layout / pptx / undo 履歴）は ``save`` だけ。
  ``run`` の応答に含まれる ``project`` / ``layout`` は UI 用のスナップショットである。

**履歴（undo/redo）**

編集前スナップショットは ``project_to_dict`` → JSON バイト列（``_token``）で保持する。
deepcopy は使わない。失敗時・undo/redo はそのバイト列の JSON 往復で復元する。
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import shutil
import sys
from contextlib import ExitStack, redirect_stderr, redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any

import smart_report_builder.roi_edit as roi_edit
from smart_report_builder.layout import layout_slide
from smart_report_builder.models import Project, layout_result_to_dict, project_to_dict
from smart_report_builder.project_store import (
    convert_library_paths,
    project_from_stored_dict,
    reuse_opening_paths,
    _to_stored_path,
    load_project,
    save_layout_result,
)
from smart_report_builder.pptx_writer import write_pptx_slides

_DIRECT = {
    "new-project",
    "open-pptx",
    "export-pptx",
    "fill-cover",
    "fill-equipment",
    "layout-spec",
    "layout-preview",
    "fill-layout",
    "sync-svg-list",
}
_CURRENT: EditSession | None = None
_INSTALLED = False
_REAL_LOAD = roi_edit.load_project
_REAL_SAVE = roi_edit._save_outputs


def _thumbnail(report, result) -> dict[str, Any]:
    elements = []
    for element in result.elements:
        if element.kind not in {"image_frame", "text"}:
            continue
        rect = element.content_rect if element.kind == "image_frame" and element.content_rect else element.frame
        item: dict[str, Any] = {"kind": element.kind, "rect": rect.to_dict()}
        if element.asset_path:
            item["assetPath"] = element.asset_path
        if element.crop is not None:
            item["crop"] = element.crop.to_dict()
        elements.append(item)
    return {
        "slideId": None if report is None else report.id,
        "kind": "auto" if report is None else report.kind,
        "slideWidthPt": result.slide_width_pt,
        "slideHeightPt": result.slide_height_pt,
        "elements": elements,
    }


def _shared_fingerprint(project) -> str:
    """全スライドの配置に効く入力（デザインと素材）。"""
    from smart_report_builder.models import _asset_to_dict, _design_to_dict

    # 全スライドのキーに全素材の JSON を複製しない。
    encoded = json.dumps(
        [_design_to_dict(project.design_master), [_asset_to_dict(a) for a in project.assets]],
        sort_keys=True,
        ensure_ascii=False,
        default=str,
    )
    return hashlib.sha256(encoded.encode("utf-8")).hexdigest()


def _slide_fingerprint(shared: str, master, item, index: int) -> str:
    from smart_report_builder.models import _content_to_dict, _slide_to_dict

    return json.dumps(
        [shared, index, _content_to_dict(master), _slide_to_dict(item.slide)],
        sort_keys=True,
        ensure_ascii=False,
        default=str,
    )


def _reuse_save_data(function):
    from functools import wraps

    @wraps(function)
    def wrapper(*args, **kwargs):
        from smart_report_builder.pptx_io import reuse_export_data

        with reuse_export_data():
            return function(*args, **kwargs)

    return wrapper


class EditSession:
    def __init__(self) -> None:
        self.project = None
        self.project_path: Path | None = None
        self.layout_path: Path | None = None
        self.pptx_path: Path | None = None
        self.result = None
        self.undo: list[bytes] = []
        self.redo: list[bytes] = []
        self.saved_token = b""
        self.active = False
        self._saved_this_run = False
        self._record_undo = True
        # slide_id → (入力の指紋, LayoutResult)。save / check-export で配置の再計算を避ける。
        # 共有の型やデザインを変えた編集でも古い配置を返さないよう、指紋が一致したときだけ使う。
        self._layout_cache: dict[str, tuple[str, Any]] = {}
        # 編集のたびに全素材の実パスを問い合わせない。開くときと保存するときに解決し直す。
        self._stored_paths: dict[tuple[Path, str], str] = {}
        self._loaded_paths: dict[tuple[Path, str], str] = {}

    def open(self, project_path: str, layout_path: str | None, pptx_path: str | None) -> None:
        with reuse_opening_paths():
            self._open(project_path, layout_path, pptx_path)

    def open_reply(self, project_path: str, layout_path: str | None, pptx_path: str | None) -> dict[str, Any]:
        with reuse_opening_paths():
            payload = self._open(project_path, layout_path, pptx_path)
        # 開いた直後の応答は、保存済み状態として作った同じデータを返す。
        return {
            "ok": True,
            "code": 0,
            "stdout": "opened\n",
            "stderr": "",
            "dirty": False,
            "canUndo": bool(self.undo),
            "canRedo": bool(self.redo),
            "project": payload,
            "layout": self._layout_payload(),
        }

    def _open(self, project_path: str, layout_path: str | None, pptx_path: str | None) -> dict[str, Any] | None:
        self._bind()
        self.active = False
        self._layout_cache.clear()
        self._clear_path_caches()
        self.project_path = Path(project_path).resolve()
        self.layout_path = Path(layout_path).resolve() if layout_path else None
        self.pptx_path = Path(pptx_path).resolve() if pptx_path else None
        self.project = load_project(self.project_path)
        from smart_report_builder.imaging_template import refresh_template_chrome

        # ヘッダー帯（グラデーション）やタイトル色の取りこぼしを直す（mtime 一致時はスキップ）。
        refresh_template_chrome(self.project)
        history = roi_edit._load_history(self.project_path)
        self.undo = [roi_edit._decode(item) for item in history["undo"]]
        self.redo = [roi_edit._decode(item) for item in history["redo"]]
        self.result = layout_slide(self.project)
        self._store_active_layout(self.result)
        payload = self._project_payload()
        self.saved_token = b"" if payload is None else _encode_payload(payload)
        self.active = True
        return payload

    def dirty(self) -> bool:
        if not self.active or self.project is None:
            return False
        return self._token() != self.saved_token

    def accepts(self, path: str | Path) -> bool:
        if not self.active or self.project_path is None:
            return False
        try:
            return Path(path).resolve() == self.project_path
        except OSError:
            return False

    def run(self, argv: list[str]) -> dict[str, Any]:
        self._bind()
        if not argv:
            return self._error("操作がありません")
        if argv[0] in _DIRECT:
            return self._direct(argv)
        if argv[0] in {"undo", "redo"}:
            return self._history(argv[0])
        if argv[0] == "check-export":
            return self.check_export()
        if argv[0] == "slide-thumbnails":
            return self.slide_thumbnails()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        before_bytes = self._token()
        previous_result = self.result
        previous_cache = dict(self._layout_cache)
        self._saved_this_run = False
        self._record_undo = True
        stdout, stderr = io.StringIO(), io.StringIO()
        try:
            with redirect_stdout(stdout), redirect_stderr(stderr):
                if argv[0] == "reset-image-placement":
                    import argparse
                    from smart_report_builder.image_reset import reset_image_placement
                    from smart_report_builder.models import project_to_dict

                    parser = argparse.ArgumentParser(description="Reset one image to automatic placement")
                    parser.add_argument("project")
                    parser.add_argument("element_id")
                    parser.add_argument("--slide")
                    args = parser.parse_args(argv[1:])
                    if not self.accepts(args.project):
                        raise ValueError("Project path differs from the open session")
                    original = project_to_dict(self.project)
                    reset_image_placement(self.project, args.element_id, args.slide)
                    if project_to_dict(self.project) != original:
                        self._layout_cache.clear()
                        self.note_save(self.project, record_undo=True)
                    print(f"reset {args.element_id}")
                    code = 0
                elif argv[0] == "edit-slide":
                    from smart_report_builder.cli import update_slide

                    args = update_slide.parse_args(argv[1:])
                    if not self.accepts(args.project):
                        raise ValueError("Project path differs from the open session")
                    slide_id = update_slide.apply_edit(self.project, args)
                    if args.scope == "layout":
                        self._layout_cache.clear()
                    self.note_save(self.project, record_undo=True)
                    print(f"updated {slide_id}")
                    code = 0
                elif argv[0] == "expand-slides":
                    from smart_report_builder.cli import expand

                    args = expand.parse_args(argv[1:])
                    if not self.accepts(args.project):
                        raise ValueError("Project path differs from the open session")
                    if args.preview:
                        print(json.dumps(expand.preview_expand(self.project, args)))
                        self._saved_this_run = False
                        self._record_undo = False
                    else:
                        applied = expand.apply_expand(self.project, args)
                        self._layout_cache.clear()
                        self.note_save(self.project, record_undo=True)
                        slides = len(self.project.report_slides) or 1
                        print(f"expanded slides {slides} applied {applied}")
                    code = 0
                else:
                    code = roi_edit.main(list(argv))
        except SystemExit as exc:
            code = exc.code if isinstance(exc.code, int) else 1
        except Exception as exc:
            self.project = self._restore(before_bytes)
            self.result = previous_result
            self._layout_cache = previous_cache
            self._saved_this_run = False
            return self._error(str(exc))
        if code != 0:
            self.project = self._restore(before_bytes)
            self.result = previous_result
            self._layout_cache = previous_cache
            self._saved_this_run = False
        elif self._saved_this_run and self._record_undo:
            self.undo.append(before_bytes)
            self.undo = self.undo[-roi_edit._HISTORY_LIMIT :]
            self.redo.clear()
        # スライド切替は Dart 側で selectSlide 済み。layout のみ返せば十分。
        omit_project = code == 0 and argv[0] == "activate-slide"
        return self.reply(
            code,
            stdout.getvalue(),
            stderr.getvalue(),
            include_project=not omit_project,
        )

    def update_library(self, request: dict[str, Any]) -> dict[str, Any]:
        """画像ソース一覧を、スライドの再計算をせずに編集セッションへ記録する。"""
        self._bind()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        try:
            from smart_report_builder.models import _image_library_from_dict

            if not self.accepts(str(request.get("project") or "")):
                raise ValueError("Project path differs from the open session")
            library = _image_library_from_dict(request.get("library"))
            if library is None:
                raise ValueError("画像ソースの保存データが正しくありません")
            unbind = request.get("unbind") or []
            targets = []
            for slide_id, frame_id, asset_id in unbind:
                slides = (
                    [item.slide for item in self.project.report_slides if item.id == slide_id]
                    if self.project.report_slides
                    else ([self.project.slide] if self.project.slide.id == slide_id else [])
                )
                binding = next(
                    (item for slide in slides for item in slide.bindings if item.element_id == frame_id),
                    None,
                )
                if binding is None or binding.asset_id != asset_id:
                    raise ValueError("画像枠の割当が変更されています")
                targets.append(binding)

            previous = self.project.image_library
            if request.get("metadataOnly"):
                if previous is not None:
                    self.project.image_library = library
                return self._library_reply()
            before = self._token()
            if previous == library and not targets:
                return self._library_reply()

            if previous is None:
                legacy = request.get("before")
                if legacy is None:
                    legacy = getattr(self.project, "_legacy_library", None)
                if legacy is not None:
                    legacy = _image_library_from_dict(legacy)
                    payload = json.loads(before.decode("utf-8"))
                    payload["imageLibraryRestore"] = convert_library_paths(
                        legacy, self.project_path.parent, store=True
                    )
                    before = _encode_payload(payload)

            self.project.image_library = library
            try:
                if targets:
                    for binding in targets:
                        binding.asset_id = None
                    self.note_save(self.project, record_undo=True)
            except Exception:
                self.project = self._restore(before)
                raise
            self.undo.append(before)
            self.undo = self.undo[-roi_edit._HISTORY_LIMIT :]
            self.redo.clear()
            if targets:
                return self.reply(0, "library updated\n", "")
            return self._library_reply()
        except Exception as exc:
            return self._error(str(exc))

    def _library_reply(self) -> dict[str, Any]:
        assert self.project is not None and self.project_path is not None
        return {
            "ok": True,
            "code": 0,
            "stdout": "",
            "stderr": "",
            "dirty": self.dirty(),
            "canUndo": bool(self.undo),
            "canRedo": bool(self.redo),
            "project": None,
            "layout": None,
            "imageLibrary": convert_library_paths(
                self.project.image_library, self.project_path.parent, store=True
            ),
        }

    def text_format(self, request: dict[str, Any]) -> dict[str, Any]:
        """書式変更を確認して適用する。画像へ影響する場合は承認まで変更しない。"""
        self._bind()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        from smart_report_builder import text_format_edit as formatting

        project = self.project
        if request.get("action") == "check":
            try:
                if not self.accepts(str(request.get("project") or "")):
                    raise ValueError("Project path differs from the open session")
                data = formatting.check_pages(project, self.layouts_for_pptx_cached())
                return self.reply(
                    0, json.dumps(data, ensure_ascii=False), "",
                    include_project=False, include_layout=False,
                )
            except Exception as exc:
                return self._error(str(exc))

        before_bytes = self._token()
        previous_result = self.result
        previous_cache = dict(self._layout_cache)
        saved = formatting.snapshot(project)
        try:
            if not self.accepts(str(request.get("project") or "")):
                raise ValueError("Project path differs from the open session")
            all_pages = list(formatting.pages(project))
            cached = self.layouts_for_pptx_cached()
            current = next((p for p in all_pages if p[0] == str(request.get("slide") or "")), None)
            if current is None:
                raise ValueError("対象のスライドが見つかりません")
            before = {
                p[0]: cached[i]
                for i, p in enumerate(all_pages)
                if p[0] == current[0]
                or (request.get("scope") == "layout" and p[1] == current[1])
            }
            data = formatting.edit(project, request)
            affected = formatting.impacts(project, before)
            signature = hashlib.sha256(
                json.dumps(affected, sort_keys=True, ensure_ascii=False).encode("utf-8")
            ).hexdigest()
            data["impacts"] = affected
            data["signature"] = signature
            if request.get("dryRun") or (
                affected and request.get("approved") != signature
            ):
                formatting.restore(saved)
                data["needsConfirmation"] = bool(affected)
                return self.reply(
                    0, json.dumps(data, ensure_ascii=False), "",
                    include_project=False, include_layout=False,
                )
            changed = any(
                obj.text_formats != value for obj, value in saved
            )
            if not changed:
                return self.reply(0, json.dumps(data, ensure_ascii=False), "")
            self.note_save(project, record_undo=True)
            self.undo.append(before_bytes)
            self.undo = self.undo[-roi_edit._HISTORY_LIMIT :]
            self.redo.clear()
            return self.reply(0, json.dumps(data, ensure_ascii=False), "")
        except Exception as exc:
            self.project = self._restore(before_bytes)
            self.result = previous_result
            self._layout_cache = previous_cache
            return self._error(str(exc))

    def check_export(self) -> dict[str, Any]:
        """メモリ上の配置から出力前チェック。フル project/layout は返さない。"""
        self._bind()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        try:
            from smart_report_builder.cli.export_pptx import export_issues

            layouts = self.layouts_for_pptx_cached()
            payload = json.dumps(export_issues(layouts, self.project), ensure_ascii=False)
        except Exception as exc:
            return self._error(str(exc))
        return self.reply(0, payload + "\n", "", include_project=False, include_layout=False)

    def slide_thumbnails(self) -> dict[str, Any]:
        """スライド一覧の縮小図用に、各ページの画像と文字の枠だけを返す。読み取りのみ。"""
        self._bind()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        try:
            layouts = self.layouts_for_pptx_cached()
            reports = self.project.report_slides or [None]
            payload = json.dumps(
                [_thumbnail(report, result) for report, result in zip(reports, layouts)],
                ensure_ascii=False,
            )
        except Exception as exc:
            return self._error(str(exc))
        return self.reply(0, payload + "\n", "", include_project=False, include_layout=False)

    def layouts_for_pptx_cached(self) -> list:
        """非アクティブスライドはキャッシュ命中時に layout_slide を省略する。"""
        if self.project is None:
            return []
        result = self.result if self.result is not None else layout_slide(self.project)
        self.result = result
        self._store_active_layout(result)
        project = self.project
        if len(project.report_slides) <= 1:
            return [result]
        shared = _shared_fingerprint(project)
        results = []
        for index, item in enumerate(project.report_slides):
            if item.id == project.active_slide_id:
                results.append(result)
                continue
            layout = roi_edit._layout_by_id(project, item.layout_id)
            key = _slide_fingerprint(shared, layout.content_master, item, index)
            cached = self._layout_cache.get(item.id)
            if cached is not None and cached[0] == key:
                results.append(cached[1])
                continue
            computed = layout_slide(
                Project(
                    design_master=project.design_master,
                    content_master=layout.content_master,
                    assets=project.assets,
                    slide=item.slide,
                    datasets=project.datasets,
                    layouts=project.layouts,
                    report_slides=project.report_slides,
                    active_slide_id=item.id,
                    schema_version=project.schema_version,
                )
            )
            self._layout_cache[item.id] = (key, computed)
            results.append(computed)
        return results

    @_reuse_save_data
    def save(self, export_path: str | None = None, base_path: str | None = None) -> dict[str, Any]:
        self._bind()
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        try:
            layouts = self.layouts_for_pptx_cached()
            result = self.result
            export = Path(export_path).resolve() if export_path else None
            if export and export.suffix.lower() != ".pptx":
                raise ValueError("Export requires a .pptx destination")
            self._clear_path_caches()
            token = self._token()
            with ExitStack() as cleanup:
                files: dict[Path, Path] = {}

                def stage(destination: Path) -> Path:
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    folder = cleanup.enter_context(TemporaryDirectory(dir=destination.parent, prefix=".srb-save-"))
                    staged = Path(folder) / destination.name
                    files[destination] = staged
                    return staged

                # export 先が作業用と同じなら作業用の二重書きをスキップ。
                if self.pptx_path is not None and self.pptx_path != export:
                    prior = self.pptx_path if self.pptx_path.is_file() else None
                    write_pptx_slides(layouts, stage(self.pptx_path), prior_path=prior)
                if export is not None:
                    from smart_report_builder.cli.export_pptx import write_export

                    base = Path(base_path).resolve() if base_path else None
                    write_export(layouts, stage(export), base, prior_path=export)
                if self.layout_path is not None:
                    save_layout_result(result, stage(self.layout_path))
                history = {"undo": [roi_edit._encode(v) for v in self.undo],
                           "redo": [roi_edit._encode(v) for v in self.redo]}
                stage(roi_edit._history_path(self.project_path)).write_text(json.dumps(history), encoding="utf-8")
                for versions, target in ((self.undo, roi_edit.undo_snapshot_path(self.project_path)),
                                         (self.redo, roi_edit.redo_snapshot_path(self.project_path))):
                    if versions or target.exists():
                        snapshot = stage(target)
                        if versions:
                            snapshot.write_bytes(versions[-1])
                stage(self.project_path).write_bytes(token)
                _commit_files(files)
            self.saved_token = token
        except Exception as exc:
            return self._error(str(exc))
        return self.reply(0, "saved\n", "")

    def reply(
        self,
        code: int,
        stdout: str,
        stderr: str,
        *,
        include_project: bool = True,
        include_layout: bool = True,
    ) -> dict[str, Any]:
        payload = self._project_payload() if include_project else None
        if include_project:
            token = None if payload is None else _encode_payload(payload)
            dirty = self.active and token is not None and token != self.saved_token
        else:
            dirty = self.dirty()
        return {
            "ok": code == 0,
            "code": code,
            "stdout": stdout,
            "stderr": stderr,
            "dirty": dirty,
            "canUndo": bool(self.undo),
            "canRedo": bool(self.redo),
            "project": payload,
            "layout": self._layout_payload() if include_layout else None,
        }

    def _direct(self, argv: list[str]) -> dict[str, Any]:
        stdout, stderr = io.StringIO(), io.StringIO()
        try:
            with redirect_stdout(stdout), redirect_stderr(stderr):
                code = roi_edit.main(list(argv))
        except SystemExit as exc:
            code = exc.code if isinstance(exc.code, int) else 1
        except Exception as exc:
            return self._error(str(exc))
        # layout-preview は stdout JSON + PNG だけで足り、フル project/layout は不要。
        slim = bool(argv) and argv[0] == "layout-preview"
        return self.reply(
            code,
            stdout.getvalue(),
            stderr.getvalue(),
            include_project=not slim,
            include_layout=not slim,
        )

    def _history(self, operation: str) -> dict[str, Any]:
        if not self.active or self.project is None or self.project_path is None:
            return self._error("プロジェクトを開いていません")
        old_project = self.project
        source_stack = self.undo if operation == "undo" else self.redo
        target_stack = self.redo if operation == "undo" else self.undo
        if not source_stack:
            return self._error(
                "戻せる操作がありません" if operation == "undo" else "やり直せる操作がありません"
            )
        current = self._token()
        legacy_current = getattr(old_project, "_legacy_library", None)
        if old_project.image_library is None and legacy_current is not None:
            payload = json.loads(current.decode("utf-8"))
            payload["imageLibraryRestore"] = convert_library_paths(
                legacy_current, self.project_path.parent, store=True
            )
            current = _encode_payload(payload)
        target = source_stack[-1]
        restored = self._restore(target)
        source_stack.pop()
        target_stack.append(current)
        target_stack[:] = target_stack[-roi_edit._HISTORY_LIMIT :]
        self.project = restored
        label = "undone\n" if operation == "undo" else "redone\n"
        self._layout_cache.clear()
        self.result = layout_slide(self.project)
        self._store_active_layout(self.result)
        reply = self.reply(0, label, "")
        old_library = old_project.image_library
        new_library = restored.image_library
        if old_library != new_library:
            reply["imageLibraryChanged"] = True
            if new_library is not None:
                reply["imageLibrary"] = new_library
            else:
                reply["imageLibrary"] = getattr(restored, "_legacy_library", None)
            reply["imageLibraryAbsolute"] = True
        return reply

    def _token(self) -> bytes:
        if self.project is None or self.project_path is None:
            return b""
        return _encode_payload(self._project_payload())

    def _clear_path_caches(self) -> None:
        self._stored_paths.clear()
        self._loaded_paths.clear()

    def _restore(self, payload: bytes):
        assert self.project_path is not None
        if len(self._loaded_paths) > 10000:
            self._loaded_paths.clear()
        data = json.loads(payload.decode("utf-8"))
        legacy = data.pop("imageLibraryRestore", None)
        project = project_from_stored_dict(
            data,
            self.project_path.parent,
            self._loaded_paths,
        )
        if legacy is not None:
            project._legacy_library = convert_library_paths(
                legacy, self.project_path.parent, store=False
            )
        return project

    def _project_payload(self) -> dict[str, Any] | None:
        if self.project is None or self.project_path is None:
            return None
        if len(self._stored_paths) > 10000:
            self._stored_paths.clear()
        return _stored_payload(self.project, self.project_path.parent, self._stored_paths)

    def _layout_payload(self) -> dict[str, Any] | None:
        if self.result is None:
            return None
        return layout_result_to_dict(self.result)

    def _error(self, message: str) -> dict[str, Any]:
        reply = self.reply(1, "", message)
        reply["ok"] = False
        return reply

    def note_save(self, project, record_undo: bool) -> None:
        self.project = project
        self._saved_this_run = True
        self._record_undo = record_undo
        self.result = layout_slide(project)
        # 編集したアクティブだけ更新。他スライドのキャッシュは save/check で再利用する。
        self._store_active_layout(self.result)

    def _store_active_layout(self, result) -> None:
        if self.project is None or result is None:
            return
        project = self.project
        active_id = project.active_slide_id
        if not active_id:
            return
        index, item = next(
            ((n, slide) for n, slide in enumerate(project.report_slides) if slide.id == active_id),
            (None, None),
        )
        if item is None:
            return
        layout = roi_edit._layout_by_id(project, item.layout_id)
        key = _slide_fingerprint(_shared_fingerprint(project), layout.content_master, item, index)
        self._layout_cache[active_id] = (key, result)

    def _bind(self) -> None:
        global _CURRENT
        _CURRENT = self
        _install()


def serve() -> int:
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8")
        sys.stdout.reconfigure(encoding="utf-8")
    session = EditSession()
    session._bind()
    for line in sys.stdin:
        text = line.strip()
        if not text:
            continue
        request: Any = None
        try:
            request = json.loads(text)
            if not isinstance(request, dict):
                reply = session._error("操作の形式が違います")
            else:
                reply = _dispatch(session, request)
        except Exception as exc:
            reply = session._error(str(exc))
        if isinstance(request, dict):
            request_id = request.get("id")
            if request_id is not None:
                reply["id"] = request_id
        sys.stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
        sys.stdout.flush()
    return 0


def _dispatch(session: EditSession, request: dict[str, Any]) -> dict[str, Any]:
    operation = request.get("op")
    if operation == "open":
        return session.open_reply(
            str(request["project"]),
            request.get("layout"),
            request.get("pptx"),
        )
    if operation == "run":
        args = request.get("args") or []
        return session.run([str(item) for item in args])
    if operation == "save":
        return session.save(request.get("export"), request.get("base"))
    if operation == "library":
        return session.update_library(request)
    if operation == "text-format":
        return session.text_format(request)
    return session._error("不明な操作です")


def _install() -> None:
    """セッション用に roi_edit の I/O を差し替える（プロセス全体で一度だけ）。

    フックは ``EditSession._bind()`` 経由で有効化される。CLI 単体実行では
    ``serve()`` / ``EditSession`` を使わない限り ``_install`` は呼ばれず、
    モンキーパッチも入らない。
    """
    global _INSTALLED
    if _INSTALLED:
        return
    roi_edit.load_project = _hooked_load
    roi_edit._save_outputs = _hooked_save
    _INSTALLED = True


def _hooked_load(path):
    session = _CURRENT
    if session is not None and session.accepts(path):
        return session.project
    return _REAL_LOAD(path)


def _hooked_save(project, project_path, layout_path, pptx_path, record_undo: bool = True):
    session = _CURRENT
    if session is None or not session.accepts(project_path):
        return _REAL_SAVE(
            project,
            project_path,
            layout_path,
            pptx_path,
            record_undo=record_undo,
        )
    session.note_save(project, record_undo)


def _commit_files(files: dict[Path, Path]) -> None:
    """Publish the project last and restore already-published files on failure."""
    backups: dict[Path, Path | None] = {}
    for destination, staged in files.items():
        backup = None
        if destination.is_file():
            backup = staged.parent / "previous"
            try:
                os.link(destination, backup)
            except OSError:
                shutil.copy2(destination, backup)
        backups[destination] = backup
    published = []
    try:
        for destination, staged in files.items():
            if staged.exists():
                staged.replace(destination)
            else:
                destination.unlink(missing_ok=True)
            published.append(destination)
    except OSError:
        for destination in reversed(published):
            backup = backups[destination]
            if backup is None:
                destination.unlink(missing_ok=True)
            else:
                backup.replace(destination)
        raise


def _stored_payload(
    project,
    directory: Path,
    path_cache: dict[tuple[Path, str], str] | None = None,
) -> dict[str, Any]:
    payload = project_to_dict(project)
    if project.image_library is not None:
        payload["imageLibrary"] = convert_library_paths(project.image_library, directory, store=True)
    assets = payload.get("assets")
    if isinstance(assets, list):
        for stored, asset in zip(assets, project.assets, strict=True):
            if isinstance(stored, dict) and stored.get("path") is not None:
                if path_cache is None:
                    stored["path"] = _to_stored_path(asset.path, directory)
                else:
                    key = (directory, asset.path)
                    converted = path_cache.get(key)
                    if converted is None:
                        converted = _to_stored_path(asset.path, directory)
                        path_cache[key] = converted
                    stored["path"] = converted
    return payload


def _encode_payload(payload: dict[str, Any]) -> bytes:
    return (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
