"""光学系レイアウトのコマンドを、アプリの session コマンドに登録するための薄い入口。

cli/__init__.py の _HANDLERS に次の 3 行を足す(この写しは見本。アプリ側で登録する):
    "layout-spec": fill_layout.run_spec,
    "layout-preview": fill_layout.run_preview,
    "fill-layout": fill_layout.run,
edit_session._DIRECT と Flutter の _sessionDirectCommands にも同じ 3 つの名前を足す
(プロジェクトを開いていなくても使えるコマンドにする。fill-equipment と同じ扱い)。
"""

from __future__ import annotations

from smart_report_builder.optical_layout.cli import run, run_preview, run_spec, run_sync_list

__all__ = ["run", "run_preview", "run_spec", "run_sync_list"]
