"""コマンド(アプリの session からも、単独の python -m からも呼べる)。

  layout-spec    --xlsm 機器リスト.xlsm [--svg-root DIR] [--out spec.json]   仕様の初期値(JSON)を作る
  layout-preview --spec spec.json --stage ST1 [--png out.png] [--template report.pptx] [--svg-root DIR] [--xlsm 機器リスト.xlsm]
                 確定配置を JSON で標準出力に出す(--png があれば PNG も。xlsm で視野情報も載せる)
  fill-layout    REPORT.pptx --spec spec.json [--out OUT.pptx] [--slide ST1=Slide_CAM_Layout1 ...] [--svg-root DIR] [--xlsm 機器リスト.xlsm]
                 カメラレイアウトのスライドに描く(ステージごとに 1 枚。xlsm で視野情報も書く)
  layout-models  [--svg-root DIR]   図形のある型式の一覧(画面の候補リスト用)
  layout-schema                       仕様の JSON Schema
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from .api import build_layout, fill_layout_slides, layout_preview, library, read_layout_spec
from .model import LayoutSpec, SpecError, json_schema


def _print_json(data) -> None:
    text = json.dumps(data, ensure_ascii=False, indent=1)
    try:
        sys.stdout.write(text + "\n")
    except UnicodeEncodeError:
        sys.stdout.buffer.write((text + "\n").encode("utf-8"))


def _fail(exc: Exception) -> int:
    print(str(exc), file=sys.stderr)
    return 1


def run_spec(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="layout-spec", description="Make the default optical layout spec from the xlsm")
    p.add_argument("--xlsm", required=True)
    p.add_argument("--svg-root", default=None)
    p.add_argument("--out", default=None)
    a = p.parse_args(argv)
    try:
        spec = read_layout_spec(Path(a.xlsm), a.svg_root)
        for note in getattr(spec, "reader_notes", []):
            print(note, file=sys.stderr)
        if a.out:
            spec.save(a.out)
            print(f"saved {a.out}")
        else:
            sys.stdout.write(spec.to_json() + "\n")
    except (ValueError, OSError) as exc:
        return _fail(exc)
    return 0


def run_preview(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="layout-preview", description="Compute the layout of one stage (JSON, PNG)")
    p.add_argument("--spec", required=True)
    p.add_argument("--stage", default=None)
    p.add_argument("--png", default=None)
    p.add_argument("--template", default=None)
    p.add_argument("--svg-root", default=None)
    p.add_argument("--xlsm", default=None, help="機器リスト(視野情報をプレビューに載せる)")
    p.add_argument("--scale-px", type=float, default=2.0, help="PNG の解像度(px / pt)")
    p.add_argument("--quality", action="store_true",
                   help="PowerPoint で実スライド書き出し(遅い)。省略時は高速合成")
    a = p.parse_args(argv)
    try:
        spec = LayoutSpec.load(a.spec)
        if a.stage:
            data = layout_preview(
                spec, a.stage, a.png, a.template, a.svg_root, a.scale_px, fast=not a.quality,
                xlsm_path=a.xlsm,
            )
        else:
            from .api import layout_to_dict
            data = layout_to_dict(build_layout(spec, a.svg_root))
        _print_json(data)
    except (ValueError, OSError, KeyError) as exc:
        return _fail(exc)
    return 0


def run(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="fill-layout", description="Draw camera layout slides into an evaluation report")
    p.add_argument("pptx")
    p.add_argument("--spec", required=True)
    p.add_argument("--out", default=None)
    p.add_argument("--svg-root", default=None)
    p.add_argument("--xlsm", default=None, help="機器リスト(視野情報をレイアウト本文に書く)")
    p.add_argument("--slide", action="append", default=[], help="ステージ=スライド名(例 ST1=Slide_CAM_Layout1)")
    a = p.parse_args(argv)
    try:
        names = {}
        for item in a.slide:
            if "=" not in item:
                raise SpecError(f"--slide は ステージ=スライド名 の形で指定してください: {item}")
            k, v = item.split("=", 1)
            names[k.strip()] = v.strip()
        spec = LayoutSpec.load(a.spec)
        res = fill_layout_slides(Path(a.pptx), spec, a.out, names or None, a.svg_root, xlsm_path=a.xlsm)
        _print_json({"filled": [{"stage": r.stage, "slide": r.slide_name, "index": r.slide_index, "scale": r.scale,
                                 "created": r.created, "notes": r.notes} for r in res]})
    except (ValueError, OSError, KeyError) as exc:
        return _fail(exc)
    return 0


def run_models(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="layout-models")
    p.add_argument("--svg-root", default=None)
    a = p.parse_args(argv)
    try:
        _print_json(library(None, a.svg_root).models())
    except (ValueError, OSError) as exc:
        return _fail(exc)
    return 0


def run_schema(argv: list[str]) -> int:
    _print_json(json_schema())
    return 0


def run_sync_list(argv: list[str]) -> int:
    from .list_sync import main as sync_main

    return sync_main(argv)


HANDLERS = {
    "layout-spec": run_spec,
    "layout-preview": run_preview,
    "fill-layout": run,
    "layout-models": run_models,
    "layout-schema": run_schema,
    "sync-svg-list": run_sync_list,
}


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv or argv[0] not in HANDLERS:
        print(__doc__, file=sys.stderr)
        return 2
    return HANDLERS[argv[0]](argv[1:])
