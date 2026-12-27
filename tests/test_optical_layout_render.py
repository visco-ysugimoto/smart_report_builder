"""PPTX への書き込みとプレビュー(シーン)。"""

from __future__ import annotations

import json

import pytest
from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, find_doc, golden_files, load_golden
from smart_report_builder.optical_layout import fill_layout_slides, layout_preview
from smart_report_builder.optical_layout.api import stage_scene
from smart_report_builder.optical_layout.cli import main
from smart_report_builder.optical_layout.labels import text_box_size
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import ASVG_NS, slide_c_name

ASVG = "{%s}svgBlip" % ASVG_NS


def _spec(pattern2="V字", views2=("front", "top")) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"]
    spec = LayoutSpec.from_dict(data)
    for s in spec.stages:
        s.views = ["front"]
    spec.stage("ST2").pattern = pattern2
    spec.stage("ST2").params = []
    spec.stage("ST2").views = list(views2)
    return spec


def _report(path, n_layout=2, portrait=True):
    """評価レポートの代わり: 題名・単位・注釈のある「カメラレイアウト」のスライド。"""
    prs = Presentation()
    prs.slide_width, prs.slide_height = (Pt(540), Pt(720)) if portrait else (Pt(720), Pt(540))
    blank = prs.slide_layouts[6]
    prs.slides.add_slide(blank)          # 表紙の代わり
    for k in range(n_layout):
        s = prs.slides.add_slide(blank)
        s._element.find(qn("p:cSld")).set("name", f"Slide_CAM_Layout{2 * k + 1}")
        tb = s.shapes.add_textbox(Pt(18), Pt(0), Pt(160), Pt(50))
        tb.text_frame.text = f"カメラレイアウト\n(ステージ{k + 1})"
        u = s.shapes.add_textbox(Pt(404), Pt(50), Pt(121), Pt(21))
        u.text_frame.text = "単位;mm, ( )概算寸法"
        n = s.shapes.add_textbox(Pt(7), Pt(608 if portrait else 420), Pt(525), Pt(79))
        n.text_frame.text = "<注釈>\n○カメラを取り付ける際に"
    prs.slides.add_slide(blank)
    prs.save(path)
    return path


def _generated(slide):
    return [sh for sh in slide.shapes if sh.name.startswith("OL_")]


def _label_boxes(group):
    out = []
    for sh in group.shapes:
        if sh.name.endswith("ラベル"):
            out.append(sh)
    return out


def test_fill_two_stages(tmp_path):
    report = _report(tmp_path / "report.pptx")
    out = tmp_path / "out.pptx"
    res = fill_layout_slides(report, _spec(), out, svg_root=SVG_ROOT)
    assert [(r.stage, r.slide_name, r.created) for r in res] == [("ST1", "Slide_CAM_Layout1", False),
                                                                 ("ST2", "Slide_CAM_Layout3", False)]
    prs = Presentation(out)
    for r in res:
        slide = prs.slides[r.slide_index - 1]
        gen = _generated(slide)
        assert [g.name for g in gen] == [f"OL_layout_{r.stage}", f"OL_models_{r.stage}"]
        grp = gen[0]
        pics = [sh for sh in grp.shapes if sh.shape_type == 13]
        assert pics
        for p in pics:
            blip = p._element.find(".//" + qn("a:blip"))
            svg = blip.find(".//" + ASVG)
            assert svg is not None
            part = slide.part.related_part(svg.get(qn("r:embed")))
            assert part.content_type == "image/svg+xml" and part.blob.startswith(b"<svg")
            assert slide.part.related_part(blip.get(qn("r:embed"))).content_type == "image/png"
        labels = _label_boxes(grp)
        assert labels
        for lb in labels:
            body = lb._element.find(".//" + qn("a:bodyPr"))
            assert body.get("wrap") == "none"            # 折り返しなし
            assert len(lb.text_frame.paragraphs) == 1 and "\n" not in lb.text_frame.text
            assert lb.left >= Pt(r.area[0]) - 2 and lb.left + lb.width <= Pt(r.area[0] + r.area[2]) + 2
        for i, a in enumerate(labels):
            for b in labels[i + 1:]:
                assert not (a.left < b.left + b.width and a.left + a.width > b.left and
                            a.top < b.top + b.height and a.top + a.height > b.top), (a.name, b.name)
    # ST2 は平面図も選んだので、平面図の図形がある
    st2 = prs.slides[res[1].slide_index - 1]
    names = [sh.name for sh in _generated(st2)[0].shapes]
    assert any(n.startswith("OL_平面_") for n in names) and "OL_caption_top" in names
    st1 = prs.slides[res[0].slide_index - 1]
    assert not any(sh.name.startswith("OL_平面_") for sh in _generated(st1)[0].shapes)   # 既定は正面図だけ


def test_rerun_replaces_and_keeps_template_shapes(tmp_path):
    report = _report(tmp_path / "report.pptx")
    fill_layout_slides(report, _spec(), None, svg_root=SVG_ROOT)
    prs = Presentation(report)
    before = [(slide_c_name(s), len(s.shapes)) for s in prs.slides]
    fill_layout_slides(report, _spec("対向(左右)", ("front",)), None, svg_root=SVG_ROOT)
    prs = Presentation(report)
    assert [(slide_c_name(s), len(s.shapes)) for s in prs.slides] == before
    for s in prs.slides:
        names = [g.name for g in _generated(s)]
        assert len(names) <= 2 and len(names) == len(set(names))
        assert any("注釈" in sh.text_frame.text for sh in s.shapes if sh.has_text_frame) or not _generated(s)


def test_more_stages_than_slides_duplicates(tmp_path):
    report = _report(tmp_path / "report.pptx", n_layout=1)
    res = fill_layout_slides(report, _spec(), tmp_path / "o.pptx", svg_root=SVG_ROOT)
    assert [r.created for r in res] == [False, True]
    prs = Presentation(tmp_path / "o.pptx")
    s2 = prs.slides[res[1].slide_index - 1]
    assert res[1].slide_index == res[0].slide_index + 1
    assert any("(ステージ2)" in sh.text_frame.text for sh in s2.shapes if sh.has_text_frame)
    assert slide_c_name(s2).startswith("Slide_CAM_Layout")


def test_named_slide_and_missing_slide(tmp_path):
    report = _report(tmp_path / "report.pptx")
    res = fill_layout_slides(report, _spec(), tmp_path / "o.pptx", {"ST1": "Slide_CAM_Layout3", "ST2": "Slide_CAM_Layout1"},
                             svg_root=SVG_ROOT)
    assert [r.slide_name for r in res] == ["Slide_CAM_Layout3", "Slide_CAM_Layout1"]
    with pytest.raises(ValueError, match="見つかりません"):
        fill_layout_slides(report, _spec(), tmp_path / "o2.pptx", {"ST1": "Nope"}, svg_root=SVG_ROOT)


def test_preview_png_and_geometry(tmp_path):
    png = tmp_path / "st2.png"
    data = layout_preview(_spec(), "ST2", png, svg_root=SVG_ROOT)
    assert png.is_file() and png.stat().st_size > 5000
    assert data["scale_pt_per_mm"] > 0 and len(data["cameras"]) == 2
    assert [c["tilt_deg"] for c in data["cameras"]] == [0.0, 30.0]
    tops = [light for light in data["lights"] if "top_x_mm" in light]
    assert tops
    json.dumps(data, ensure_ascii=False)
    from PIL import Image
    im = Image.open(png).convert("L")
    assert im.getextrema()[0] < 50              # 何か描かれている


def test_layout_preview_timing_baseline(tmp_path, capsys):
    """layout_preview の連続 2 回を計測（閾値なし。回帰比較用の MEASURE 行）。"""
    import time

    spec = _spec()
    png1 = tmp_path / "t1.png"
    png2 = tmp_path / "t2.png"
    t0 = time.perf_counter()
    first = layout_preview(spec, "ST2", png1, svg_root=SVG_ROOT, fast=True)
    mid = time.perf_counter()
    second = layout_preview(spec, "ST2", png2, svg_root=SVG_ROOT, fast=True)
    end = time.perf_counter()
    assert first["name"] == "ST2" and second["name"] == "ST2"
    assert png1.is_file() and png2.is_file()
    print(
        f"MEASURE layout_preview stage=ST2 "
        f"first_ms={(mid - t0) * 1000:.1f} second_ms={(end - mid) * 1000:.1f}"
    )
    # 捨てないよう capsys に残す
    _ = capsys


def test_scene_labels_fit_text():
    sc = stage_scene(_spec(), "ST2", svg_root=SVG_ROOT)
    for t in sc.labels():
        w, h = text_box_size(t.text, t.size)
        assert t.w >= w - 0.01 and t.h >= h - 0.01


def test_cli_commands(tmp_path, capsys):
    spec_path = tmp_path / "spec.json"
    _spec().save(spec_path)
    report = _report(tmp_path / "report.pptx")
    assert main(["layout-preview", "--spec", str(spec_path), "--stage", "ST1", "--svg-root", str(SVG_ROOT),
                 "--png", str(tmp_path / "p.png")]) == 0
    out = json.loads(capsys.readouterr().out)
    assert out["name"] == "ST1" and (tmp_path / "p.png").is_file()
    assert main(["fill-layout", str(report), "--spec", str(spec_path), "--svg-root", str(SVG_ROOT),
                 "--out", str(tmp_path / "o.pptx"), "--slide", "ST1=Slide_CAM_Layout1"]) == 0
    out = json.loads(capsys.readouterr().out)
    assert [f["stage"] for f in out["filled"]] == ["ST1", "ST2"]
    assert main(["fill-layout", str(report), "--spec", str(spec_path), "--svg-root", str(tmp_path / "none")]) == 1
    assert "見つかりません" in capsys.readouterr().err
    assert main(["layout-models", "--svg-root", str(SVG_ROOT)]) == 0
    assert "FTV05-150" in json.loads(capsys.readouterr().out)["lens"]


@pytest.mark.parametrize("env,names", [
    ("OPTICAL_TEST_REPORT_PORTRAIT", ("評価レポートPPT版_JP縦_230728.pptx",)),
    ("OPTICAL_TEST_REPORT_LANDSCAPE", ("評価レポートPPT版_JP横_260318.pptx",)),
])
def test_real_report_templates(tmp_path, env, names):
    """実物の評価レポート(リポジトリの docs か環境変数)に描けること。"""
    src = find_doc(env, *names)
    if src is None:
        pytest.skip("実物の評価レポートがありません")
    copy = tmp_path / ("report" + src.suffix)
    copy.write_bytes(src.read_bytes())
    res = fill_layout_slides(copy, _spec(), None, svg_root=SVG_ROOT)
    assert len(res) == 2 and all(r.scale > 0 for r in res)
    prs = Presentation(copy)
    for r in res:
        assert _generated(prs.slides[r.slide_index - 1])


def test_arrangement_stack_or_columns():
    """縦長の範囲では正面図の下に平面図。横長の範囲では右に正面図、左に平面図。
    正面図だけの縦長は右ペイン(視野テキスト右隣)に置く。"""
    spec = _spec()
    assert stage_scene(spec, "ST2", svg_root=SVG_ROOT).arrangement == "stack"
    spec.stage("ST2").area_pt = [20, 120, 680, 260]
    sc = stage_scene(spec, "ST2", svg_root=SVG_ROOT)
    assert sc.arrangement == "columns" and sc.front_origin[0] > sc.top_origin[0]
    tops = [it for it in sc.items if getattr(it, "name", "").startswith("OL_平面_")]
    fronts = [it for it in sc.items if getattr(it, "name", "").startswith("OL_Cam") and hasattr(it, "cx")]
    assert tops and fronts
    assert max(_drawn_box(type("S", (), {"items": [t]})())[2] for t in tops) <= min(it.cx - it.w / 2 for it in fronts) + 1.0
    spec.stage("ST2").views = ["front"]
    sc = stage_scene(spec, "ST2", svg_root=SVG_ROOT)
    assert sc.top_origin is None and not any(getattr(i, "name", "").startswith("OL_平面_") for i in sc.items)
    fr = sc.regions["front"]
    x0, _, x1, _ = _drawn_box(sc)
    assert fr[0] > 20 + 50 and fr[0] + fr[2] == pytest.approx(20 + 680)
    assert x0 >= fr[0] - 1 and x1 <= fr[0] + fr[2] + 1


def _drawn_box(sc, with_labels=True):
    xs, ys = [], []
    for it in sc.items:
        if not hasattr(it, "w") and not hasattr(it, "x1"):
            continue
        if getattr(it, "kind", "") in ("settings", "caption"):
            continue
        if not with_labels and getattr(it, "name", "").endswith("ラベル"):
            continue
        if hasattr(it, "x1"):
            xs += [it.x1, it.x2]
            ys += [it.y1, it.y2]
        elif hasattr(it, "cx"):
            xs += [it.cx - it.w / 2, it.cx + it.w / 2]
            ys += [it.cy - it.h / 2, it.cy + it.h / 2]
        else:
            xs += [it.x, it.x + it.w]
            ys += [it.y, it.y + it.h]
    return min(xs), min(ys), max(xs), max(ys)


def _landscape_report(path):
    """横向きの評価レポートの代わり: 題名、左上の本文(5 行)、右上の「単位」、「側面図」、下の注釈。"""
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    blank = prs.slide_layouts[6]
    prs.slides.add_slide(blank)
    for k in range(2):
        s = prs.slides.add_slide(blank)
        s._element.find(qn("p:cSld")).set("name", f"Slide_CAM_Layout{k + 1}")
        s.shapes.add_textbox(Pt(22), Pt(9), Pt(386), Pt(40)).text_frame.text = "カメラレイアウト"
        body = s.shapes.add_textbox(Pt(37), Pt(89), Pt(646), Pt(300)).text_frame
        body.text = "カメラ："
        for t in ("レンズ：", "検査視野： mm", "分解能：μm/pix", "検査項目："):
            body.add_paragraph().text = t
        for p in body.paragraphs:
            p.runs[0].font.size = Pt(14)
        u = s.shapes.add_textbox(Pt(533), Pt(89), Pt(150), Pt(24)).text_frame
        u.text = "単位;mm, ( )概算寸法"
        u.paragraphs[0].runs[0].font.size = Pt(14)
        sv = s.shapes.add_textbox(Pt(42), Pt(191), Pt(59), Pt(25)).text_frame
        sv.text = "側面図"
        sv.paragraphs[0].runs[0].font.size = Pt(14.67)
        s.shapes.add_textbox(Pt(37), Pt(407), Pt(646), Pt(79)).text_frame.text = "<注釈>\n○カメラを取り付ける際に"
    prs.save(path)
    return path


def _overlap(a, b, tol=0.5):
    return a[0] < b[2] - tol and b[0] < a[2] - tol and a[1] < b[3] - tol and b[1] < a[3] - tol


@pytest.mark.parametrize("pattern,views", [("並列", ["front"]), ("V字", ["front", "top"]), ("V字", ["front"]),
                                           ("対向(上下)", ["front"]), ("対向(左右)", ["front"]),
                                           ("直角", ["front", "top"])])
def test_landscape_columns(tmp_path, pattern, views):
    """横向きのテンプレート: 本文・単位・側面図の文字を避け、正面図は右の列に右寄せ、平面図と設定一覧は左の列。
    ラベルは範囲内・重ならない・テンプレートの文字にかからない。"""
    from smart_report_builder.optical_layout.render_pptx import layout_region
    report = _landscape_report(tmp_path / "yoko.pptx")
    spec = _spec(pattern, views)
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT)
    assert sc.arrangement == "columns"
    area, obst, arr = layout_region(Presentation(report).slides[1], 720, 540)
    assert arr == "columns" and area[1] < 89            # 題名のすぐ下から(本文の横も使う)
    L, T, W, H = sc.area
    x0, y0, x1, y1 = _drawn_box(sc)
    # ヘッダ〜フッタいっぱいに拡大するため、寸法・ケーブルのはみ出しを少し許容
    pad = 24.0
    assert x0 >= L - pad and x1 <= L + W + pad and y0 >= T - pad and y1 <= T + H + pad
    fr = sc.regions["front"]
    facing_front = pattern == "対向(左右)" and views == ["front"]
    assert fr[0] + fr[2] == pytest.approx(L + W)
    if facing_front:
        # 対向(左右)の正面図だけは、視野テキストの下で全幅を使う
        assert fr[0] == pytest.approx(L)
    else:
        assert fr[0] > L + 50
    fx = [it for it in sc.items if getattr(it, "name", "").startswith("OL_Cam") and hasattr(it, "cx")]
    # 縦長配置は平面図オンでも右ペイン最大化(正面図と平面図は独立縮尺)
    tall_right = pattern in ("並列", "V字", "対向(上下)")
    if tall_right:
        # 縦長は視野テキスト右隣を題名直下から使い、本体は上詰め
        assert fr[1] <= T + 12
        assert fr[0] >= L + W * 0.35
        assert min(it.cx - it.w / 2 for it in fx) >= fr[0] - 1.0
        assert max(it.cx + it.w / 2 for it in fx) <= fr[0] + fr[2] + 1.0
        assert min(it.cy - it.h / 2 for it in fx) <= fr[1] + 0.15 * fr[3]
    else:
        assert max(it.cx + it.w / 2 for it in fx) > (L + W) - 0.45 * fr[2]       # 右寄り
    labels = [(t.x, t.y, t.x + t.w, t.y + t.h) for t in sc.labels()]
    for i, a in enumerate(labels):
        assert all(not _overlap(a, b) for b in labels[i + 1:]), sc.labels()[i].name
        if not tall_right:
            assert all(not _overlap(a, o) for o in obst), sc.labels()[i].name
    if "top" in views:
        assert sc.top_origin[0] < sc.front_origin[0]
        tops = [it for it in sc.items if getattr(it, "name", "").startswith("OL_平面_")]
        assert tops
        # 平面図は正面図の図・寸法より左。右ペインの空きには入ってよい
        front_draw_left = min(
            (it.cx - it.w / 2 for it in sc.items
             if getattr(it, "name", "").startswith("OL_Cam") and hasattr(it, "cx")),
            default=fr[0],
        )
        assert all(_drawn_box(type("S", (), {"items": [t]})())[2] <= front_draw_left + 1.0 for t in tops)
    st = [it for it in sc.items if getattr(it, "kind", "") == "settings"]
    assert st and st[0].y + st[0].h <= T + H + 0.5
    if facing_front or pattern == "直角":
        # 直角配置では、図を大きくするため設定一覧を図の周りの空きへ置く
        from smart_report_builder.optical_layout.scene import _item_box
        for setting in st:
            sbox = (setting.x, setting.y, setting.x + setting.w, setting.y + setting.h)
            if pattern == "直角":
                drawn = [_item_box(it) for it in sc.items if getattr(it, "kind", "") != "settings"]
            else:
                drawn = [_drawn_box(type("S", (), {"items": [it]})()) for it in sc.items
                         if getattr(it, "kind", "") != "settings"]
            assert all(box is None or not _overlap(sbox, box) for box in drawn)
            assert all(not _overlap(sbox, o) for o in obst)
    else:
        assert st[0].x + st[0].w <= fr[0]
    # 狭い帯だけ使うより小さくならない(高さで決まる図は大きくなる)
    from smart_report_builder.optical_layout.api import library
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.scene import build_scene
    lib = library(spec, SVG_ROOT)
    lay = build_stage(lib, spec, "ST2")
    old = build_scene(lib, lay, (37, 220, 646, 183), 720, 540, views, obstacles=[], arrangement="columns",
                      show_lwd=True, show_wd=True)
    assert sc.scale >= old.scale - 1e-9
    if pattern in ("並列", "対向(上下)"):
        assert sc.scale > old.scale * 1.2


def test_portrait_labels_inside_area(tmp_path):
    """縦向き: ラベルを含めて範囲に収まり、ラベル同士は重ならない。"""
    report = _report(tmp_path / "tate.pptx")
    for pattern, views in [("V字", ["front", "top"]), ("対向(左右)", ["front"]), ("並列", ["front"])]:
        sc = stage_scene(_spec(pattern, views), "ST2", report, svg_root=SVG_ROOT)
        assert sc.arrangement == "stack"
        L, T, W, H = sc.area
        x0, y0, x1, y1 = _drawn_box(sc)
        assert x0 >= L - 0.5 and x1 <= L + W + 0.5 and y0 >= T - 0.5 and y1 <= T + H + 0.5, pattern
        labels = [(t.x, t.y, t.x + t.w, t.y + t.h) for t in sc.labels()]
        for i, a in enumerate(labels):
            assert all(not _overlap(a, b) for b in labels[i + 1:])


def test_real_landscape_scale(tmp_path):
    """実物の横向きレポート: 前の版の縮尺(ST1 0.362、V字+平面図 0.194)より大きい。"""
    src = find_doc("OPTICAL_TEST_REPORT_LANDSCAPE", "評価レポートPPT版_JP横_260318.pptx")
    if src is None:
        pytest.skip("実物の評価レポートがありません")
    spec = _spec("V字", ["front", "top"])
    s1 = stage_scene(spec, "ST1", src, svg_root=SVG_ROOT)
    s2 = stage_scene(spec, "ST2", src, svg_root=SVG_ROOT)
    assert s1.arrangement == s2.arrangement == "columns"
    assert s1.scale > 0.362 * 1.3 and s2.scale > 0.194 * 1.5


def test_settings_list_is_id_and_model_only():
    """設定一覧は ID:型式 だけ(配置説明・角度規則・WD・ケーブルは出さない)。"""
    from smart_report_builder.optical_layout.geometry import build_stage
    from smart_report_builder.optical_layout.library import PartLibrary
    from smart_report_builder.optical_layout.scene import settings_lines

    spec = _spec("対向(左右)", ["front"])
    layout = build_stage(PartLibrary(SVG_ROOT), spec, "ST2")
    lines = settings_lines(layout, False)
    assert lines
    assert all("角度" not in line and "WD" not in line and "配置:" not in line for line in lines)
    cam = next(c for c in layout.cameras if c.ok)
    assert f"{cam.id}:{cam.spec.camera_model}" in lines
    assert f"Lens{cam.id[3:]}:{cam.spec.lens_model}" in lines
    if any(light.ok for light in layout.lights):
        light = next(light for light in layout.lights if light.ok)
        assert f"{light.id}:{light.spec.model}" in lines


def test_preview_uses_template_chrome(tmp_path):
    """プレビュー PNG はテンプレートの文字を背景に載せる。"""
    report = _report(tmp_path / "chrome.pptx", portrait=False)
    spec_path = tmp_path / "spec.json"
    _spec("対向(左右)", ["front"]).save(spec_path)
    png = tmp_path / "prev.png"
    data = layout_preview(
        LayoutSpec.load(spec_path), "ST2", png, report, SVG_ROOT, px_per_pt=1.0
    )
    assert png.is_file() and data.get("has_slide_chrome") is True
