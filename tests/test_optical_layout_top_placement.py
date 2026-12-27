"""側面図つき横長スライドで、組み合わせ平面図が文字と重ならず読める大きさになること。"""

from __future__ import annotations

import shutil
from pathlib import Path

from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout.api import clear_libraries, stage_scene
from smart_report_builder.optical_layout.camera_info import fill_layout_info_text
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import layout_region


def _spec(views: list[str]) -> LayoutSpec:
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))
    spec = LayoutSpec.from_dict(data["spec"])
    st = spec.stage("ST2")
    st.pattern = "並列"
    st.params = []
    st.views = list(views)
    st.area_pt = None
    return spec


def _report(path: Path, *, side_label_y: float = 237.0) -> Path:
    """実レポートに近い横長: 視野情報は上、側面図はスライドの 4 割より下。"""
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    blank = prs.slide_layouts[6]
    prs.slides.add_slide(blank)
    slide = prs.slides.add_slide(blank)
    slide._element.find(qn("p:cSld")).set("name", "Slide_CAM_Layout1")
    slide.shapes.add_textbox(Pt(22), Pt(9), Pt(386), Pt(40)).text_frame.text = "カメラレイアウト"
    body = slide.shapes.add_textbox(Pt(22), Pt(64), Pt(351), Pt(79)).text_frame
    body.text = "カメラ："
    for text in ("レンズ：", "検査視野：", "分解能：", "検査項目："):
        body.add_paragraph().text = text
    unit = slide.shapes.add_textbox(Pt(574), Pt(64), Pt(131), Pt(22)).text_frame
    unit.text = "単位;mm, ( )概算寸法"
    side = slide.shapes.add_textbox(Pt(37), Pt(side_label_y), Pt(59), Pt(25)).text_frame
    side.text = "側面図"
    slide.shapes.add_textbox(Pt(37), Pt(407), Pt(646), Pt(79)).text_frame.text = "<注釈>\n○カメラを取り付ける際に"
    prs.save(path)
    return path


_LONG_INFO = "\n\n".join(
    [
        "カメラ1-3　：VT Digital Xカメラ6500万画素モノクロTypeBO\nレンズ1-3　：4倍テレセントリックレンズ\n検査視野： 7.48 mm × 5.60 mm\n分解能　： 0.8 μm/pix\n検査項目：",
        "カメラ1-4　：VT Digital Xカメラ510万画素モノクロTypeBO\nレンズ1-4　：0.4倍テレセントリックレンズ\n検査視野： 16.88 mm × 14.14 mm\n分解能　： 6.85 μm/pix\n検査項目：",
    ]
)


def _box(it):
    if hasattr(it, "cx"):
        return (it.cx - it.w / 2, it.cy - it.h / 2, it.cx + it.w / 2, it.cy + it.h / 2)
    if hasattr(it, "x") and hasattr(it, "w"):
        return (it.x, it.y, it.x + it.w, it.y + it.h)
    if hasattr(it, "x1"):
        return (min(it.x1, it.x2), min(it.y1, it.y2), max(it.x1, it.x2), max(it.y1, it.y2))
    return None


def _hit(a, b, tol=1.0) -> bool:
    return a[0] < b[2] - tol and b[0] < a[2] - tol and a[1] < b[3] - tol and b[1] < a[3] - tol


def _top_boxes(sc):
    boxes = []
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith("OL_平面_") or name.endswith("caption_top"):
            box = _box(it)
            if box:
                boxes.append(box)
    return boxes


def _obstacles(report: Path, info: str):
    prs = Presentation(str(report))
    slide = prs.slides[1]
    fill_layout_info_text(slide, info)
    _area, obst, _arr = layout_region(slide, 720, 540)
    return obst


def test_combined_top_clears_filled_info_and_side_label(tmp_path: Path) -> None:
    """長い視野情報と下寄りの側面図があっても、平面図は潰れず文字に重ならない。"""
    report = _report(tmp_path / "side.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    boxes = _top_boxes(sc)
    assert boxes
    height = max(b[3] for b in boxes) - min(b[1] for b in boxes)
    assert height >= 120.0
    obst = _obstacles(report, _LONG_INFO)
    for box in boxes:
        assert all(not _hit(box, o) for o in obst)
    settings = next(it for it in sc.items if getattr(it, "name", "") == "OL_settings")
    assert settings.w >= 90.0
    sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    assert all(not _hit(sbox, box) for box in boxes)


def _svg(width: float, height: float, *, light: bool) -> str:
    mark = ""
    if light:
        mark = (
            '<g id="LIGHT_MARK">'
            '<path d="M120 60 L120 68 L80 68 L80 60 Z" fill="#00FF00"/>'
            '<path d="M109 68 L100 80 L91 68 Z" fill="#00FF00"/>'
            "</g>"
        )
    return (
        f'<svg width="{width:.1f}" height="{height:.1f}" xmlns="http://www.w3.org/2000/svg">'
        f'<rect x="8" y="8" width="{width - 16:.1f}" height="{height - 16:.1f}" fill="#FFFFFF" stroke="#000000"/>'
        f"{mark}</svg>"
    )


def test_light_top_view_keeps_margin_from_info_text(tmp_path: Path) -> None:
    """図3がある照明は平面図に載り、視野テキストや側面図との余白を残す。"""
    root = tmp_path / "svg"
    shutil.copytree(SVG_ROOT, root)
    led = root / "led_svg"
    for model in ("IFVA-50WHV", "IFVA-70WHV", "IPQC-78WHV"):
        (led / f"{model}_2.svg").write_text(_svg(160, 70, light=True), encoding="utf-8")
        (led / f"{model}_3.svg").write_text(_svg(180, 90, light=True), encoding="utf-8")
    clear_libraries()
    report = _report(tmp_path / "lights.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=root, info_text=_LONG_INFO)
    lights = [it for it in sc.items if getattr(it, "name", "").endswith("_発光面")]
    assert lights
    boxes = _top_boxes(sc)
    obst = _obstacles(report, _LONG_INFO)
    text_bottom = max(o[3] for o in obst if o[2] - o[0] > 120)
    assert min(b[1] for b in boxes) >= text_bottom + 8.0
    for box in boxes:
        assert all(not _hit(box, o, 0.5) for o in obst)
    clear_libraries()


_SHORT_INFO = "カメラ2-1　：VTC DG30M00-SE\nレンズ2-1　：VTL0513\n検査視野：\n分解能：\n検査項目："


def test_short_info_top_stays_below_text_with_room_for_lights(tmp_path: Path) -> None:
    """短い視野情報でも平面図は文字の下に離れ、照明の上面図を足しても余白が残る。"""
    report = _report(tmp_path / "short.pptx")
    spec = _spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    boxes = _top_boxes(sc)
    assert boxes
    height = max(b[3] for b in boxes) - min(b[1] for b in boxes)
    assert height >= 120.0
    obst = _obstacles(report, _SHORT_INFO)
    text_bottom = max(o[3] for o in obst if o[2] - o[0] > 120)
    assert min(b[1] for b in boxes) >= text_bottom + 8.0
    for box in boxes:
        assert all(not _hit(box, o) for o in obst)

    root = tmp_path / "svg"
    shutil.copytree(SVG_ROOT, root)
    led = root / "led_svg"
    for model in ("IFVA-50WHV", "IFVA-70WHV", "IPQC-78WHV"):
        (led / f"{model}_2.svg").write_text(_svg(160, 70, light=True), encoding="utf-8")
        (led / f"{model}_3.svg").write_text(_svg(180, 90, light=True), encoding="utf-8")
    clear_libraries()
    lit = stage_scene(spec, "ST2", report, svg_root=root, info_text=_SHORT_INFO)
    lights = [it for it in lit.items if getattr(it, "name", "").endswith("_発光面")]
    assert lights
    lit_boxes = _top_boxes(lit)
    lit_obst = _obstacles(report, _SHORT_INFO)
    lit_bottom = max(o[3] for o in lit_obst if o[2] - o[0] > 120)
    assert min(b[1] for b in lit_boxes) >= lit_bottom + 12.0
    for box in lit_boxes:
        assert all(not _hit(box, o, 0.5) for o in lit_obst)
    for light in lights:
        lbox = _box(light)
        assert lbox is not None
        assert all(not _hit(lbox, o, 0.5) for o in lit_obst)
    clear_libraries()


def _facing_spec(views: list[str]) -> LayoutSpec:
    spec = _spec(views)
    st = spec.stage("ST2")
    st.pattern = "対向(左右)"
    st.params = []
    return spec


def _view_boxes(sc, prefix: str):
    boxes = []
    for it in sc.items:
        name = getattr(it, "name", "") or ""
        if name.startswith(prefix):
            box = _box(it)
            if box:
                boxes.append(box)
    return boxes


def test_facing_top_stacks_under_or_beside_text_and_stays_readable(tmp_path: Path) -> None:
    """対向(左右)では正面図と平面図を縦に分け、平面図は文字に重ねず読める大きさにする。"""
    report = _report(tmp_path / "facing.pptx")
    spec = _facing_spec(["front", "top"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    assert sc.arrangement == "stack"
    tops = _top_boxes(sc)
    fronts = _view_boxes(sc, "OL_Cam")
    assert tops and fronts
    top_w = max(b[2] for b in tops) - min(b[0] for b in tops)
    top_h = max(b[3] for b in tops) - min(b[1] for b in tops)
    assert top_w >= 160.0 or top_h >= 70.0
    # 平面図と正面図は縦方向に分かれる
    assert max(b[3] for b in tops) <= min(b[1] for b in fronts) + 8.0 or min(b[1] for b in tops) >= max(b[3] for b in fronts) - 8.0
    assert sc.top_origin is not None and sc.front_origin is not None
    assert abs(sc.top_origin[0] - sc.front_origin[0]) < 1.0
    front_cams = [it for it in sc.items if getattr(it, "name", "").startswith("OL_Cam") and getattr(it, "name", "").endswith("_カメラ")]
    top_cams = [it for it in sc.items if getattr(it, "name", "").startswith("OL_平面_") and "カメラ" in getattr(it, "name", "") and hasattr(it, "cx")]
    for cam in front_cams:
        mate = next((it for it in top_cams if cam.name.split("_")[1] in it.name), None)
        if mate is not None:
            assert abs(mate.cx - cam.cx) < 1.5
            assert mate.cy < cam.cy
    obst = _obstacles(report, _LONG_INFO)
    for box in tops:
        assert all(not _hit(box, o) for o in obst)
    settings = next(it for it in sc.items if getattr(it, "name", "") == "OL_settings")
    sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    assert all(not _hit(sbox, box) for box in tops)
    assert all(not _hit(sbox, o) for o in obst)


def _front_camera_shorts(sc) -> list[float]:
    return sorted(
        min(it.w, it.h)
        for it in sc.items
        if getattr(it, "name", "").startswith("OL_Cam") and getattr(it, "name", "").endswith("_カメラ") and hasattr(it, "w")
    )


def test_facing_rear_keeps_side_and_top_size(tmp_path: Path) -> None:
    """対向(左右)で背面図を足しても、側面図と平面図の大きさは側面図+平面図のまま。"""
    report = _report(tmp_path / "facing-rear-scale.pptx")
    both = stage_scene(_facing_spec(["front", "top"]), "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    three = stage_scene(_facing_spec(["front", "top", "rear"]), "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    assert both.scale > 0
    assert abs(three.scale - both.scale) <= 0.01
    both_cams = _front_camera_shorts(both)
    three_cams = _front_camera_shorts(three)
    assert both_cams and len(both_cams) == len(three_cams)
    for before, after in zip(both_cams, three_cams):
        assert abs(after - before) <= 1.0
    both_tops = _top_boxes(both)
    three_tops = _top_boxes(three)
    both_w = max(b[2] for b in both_tops) - min(b[0] for b in both_tops)
    both_h = max(b[3] for b in both_tops) - min(b[1] for b in both_tops)
    three_w = max(b[2] for b in three_tops) - min(b[0] for b in three_tops)
    three_h = max(b[3] for b in three_tops) - min(b[1] for b in three_tops)
    assert abs(three_w - both_w) <= 2.0
    assert abs(three_h - both_h) <= 2.0
    rears = _view_boxes(three, "OL_背面_")
    assert rears
    assert max(b[2] for b in rears) <= min(b[0] for b in three_tops) + 16.0
    for box in three_tops:
        assert all(not _hit(box, rear) for rear in rears)


def test_facing_rear_sits_beside_top_not_under_it(tmp_path: Path) -> None:
    """対向(左右)で背面図を足しても、平面図と背面図は縦積みにしない。"""
    report = _report(tmp_path / "facing-rear.pptx")
    spec = _facing_spec(["front", "top", "rear"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    tops = _top_boxes(sc)
    rears = _view_boxes(sc, "OL_背面_")
    assert tops and rears
    only = stage_scene(_facing_spec(["front", "top"]), "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    only_tops = _top_boxes(only)
    top_w = max(b[2] for b in tops) - min(b[0] for b in tops)
    top_h = max(b[3] for b in tops) - min(b[1] for b in tops)
    only_w = max(b[2] for b in only_tops) - min(b[0] for b in only_tops)
    assert top_w >= 160.0 or top_h >= 70.0
    assert only_w > 0
    # 平面図の真下へ背面図を積んで平面図を潰していない
    top_bottom = max(b[3] for b in tops)
    rear_top = min(b[1] for b in rears)
    same_column = min(b[0] for b in rears) < max(b[2] for b in tops) - 40.0 and max(b[2] for b in rears) > min(b[0] for b in tops) + 40.0
    assert not (same_column and rear_top >= top_bottom - 4.0 and top_w < only_w * 0.85)
    # 背面図は平面図より左
    assert max(b[2] for b in rears) <= min(b[0] for b in tops) + 16.0
    for box in tops:
        assert all(not _hit(box, rear) for rear in rears)
    obst = _obstacles(report, _LONG_INFO)
    for box in tops + rears:
        assert all(not _hit(box, o) for o in obst)
    settings = next(it for it in sc.items if getattr(it, "name", "") == "OL_settings")
    sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    assert all(not _hit(sbox, o) for o in obst)
    assert all(not _hit(sbox, box) for box in tops + rears)


def test_facing_top_keeps_camera_and_work_as_one_view(tmp_path: Path) -> None:
    """対向(左右)の平面図は側面図と同じ縮尺・同じ左右位置で、カメラとワークを光軸でつなぐ。"""
    report = _report(tmp_path / "facing-axis.pptx")
    spec = _facing_spec(["front", "top", "rear"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_LONG_INFO)
    assert sc.top_origin is not None and sc.front_origin is not None
    assert abs(sc.top_origin[0] - sc.front_origin[0]) < 1.0
    front_work = next(it for it in sc.items if getattr(it, "name", "") == "OL_ワーク")
    top_work = next(it for it in sc.items if getattr(it, "name", "") == "OL_平面_ワーク")
    assert abs((front_work.x + front_work.w / 2) - (top_work.x + top_work.w / 2)) < 1.0
    assert abs(front_work.w - top_work.w) < 1.0
    front_cams = [it for it in sc.items if getattr(it, "name", "").startswith("OL_Cam") and getattr(it, "name", "").endswith("_カメラ")]
    top_cams = [it for it in sc.items if getattr(it, "name", "").startswith("OL_平面_") and "カメラ" in getattr(it, "name", "") and hasattr(it, "cx")]
    assert front_cams and top_cams
    for cam in front_cams:
        mate = next(it for it in top_cams if cam.name.split("_")[1] in it.name)
        assert abs(mate.cx - cam.cx) < 1.5
        assert abs(mate.w - cam.w) < 1.5
        assert mate.cy < cam.cy
    axes = [it for it in sc.items if (getattr(it, "name", "") or "").startswith("OL_平面_") and (getattr(it, "name", "") or "").endswith("_光軸")]
    assert axes
    work_left, work_right = top_work.x, top_work.x + top_work.w
    for axis in axes:
        lo, hi = min(axis.x1, axis.x2), max(axis.x1, axis.x2)
        assert hi >= work_left - 1.0 and lo <= work_right + 1.0
        assert abs(axis.y1 - axis.y2) < 0.5
    rears = _view_boxes(sc, "OL_背面_")
    tops = _top_boxes(sc)
    assert max(b[2] for b in rears) <= min(b[0] for b in tops) + 16.0
    settings = next(it for it in sc.items if getattr(it, "name", "") == "OL_settings")
    sbox = (settings.x, settings.y, settings.x + settings.w, settings.y + settings.h)
    rear_labels = [_box(it) for it in sc.items if (getattr(it, "name", "") or "").startswith("OL_背面_") and (getattr(it, "name", "") or "").endswith("_ラベル")]
    assert rear_labels and all(box and not _hit(sbox, box) for box in rear_labels)


def test_parallel_rear_sits_beside_top(tmp_path: Path) -> None:
    """縦カメラでも平面図と背面図は横並びで、背面図は平面図の左。背面追加で平面図を潰さない。"""
    report = _report(tmp_path / "parallel-rear.pptx")
    both = stage_scene(_spec(["front", "top"]), "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    three = stage_scene(_spec(["front", "top", "rear"]), "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    top_both = _top_boxes(both)
    top_three = _top_boxes(three)
    rears = _view_boxes(three, "OL_背面_")
    assert top_both and top_three and rears
    h_both = max(b[3] for b in top_both) - min(b[1] for b in top_both)
    h_three = max(b[3] for b in top_three) - min(b[1] for b in top_three)
    assert h_three >= 90.0
    side_w = three.regions.get("left", (0, 0, 0, 0))[2]
    if side_w >= 260.0:
        top_cy = (min(b[1] for b in top_three) + max(b[3] for b in top_three)) / 2
        rear_cy = (min(b[1] for b in rears) + max(b[3] for b in rears)) / 2
        assert abs(top_cy - rear_cy) < 90.0
        assert max(b[2] for b in rears) <= min(b[0] for b in top_three) + 16.0
    for box in top_three:
        assert all(not _hit(box, rear) for rear in rears)
    obst = _obstacles(report, _SHORT_INFO)
    for box in top_three + rears:
        assert all(not _hit(box, o) for o in obst)


def test_facing_up_keeps_top_beside_side_and_puts_rear_left(tmp_path: Path) -> None:
    """対向(上下)では平面図を側面図の左隣に残し、背面図をいちばん左へ置く。"""
    report = _report(tmp_path / "facing-up.pptx")
    spec = _spec(["front", "top", "rear"])
    spec.stage("ST2").pattern = "対向(上下)"
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    tops = _top_boxes(sc)
    rears = _view_boxes(sc, "OL_背面_")
    fronts = [
        _box(it) for it in sc.items
        if getattr(it, "name", "").startswith("OL_Cam") and getattr(it, "name", "").endswith("_カメラ")
    ]
    fronts = [b for b in fronts if b]
    assert tops and rears and fronts
    assert max(b[2] for b in rears) <= min(b[0] for b in tops) + 16.0
    assert max(b[2] for b in tops) <= min(b[0] for b in fronts) + 24.0


def test_light_labels_stay_near_their_own_lights(tmp_path: Path) -> None:
    """照明ラベルは自分の照明に最も近く、他のラベルや寸法値と重ならない。"""
    report = _report(tmp_path / "lights.pptx")
    spec = _spec(["front", "top", "rear"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    lights = [it for it in sc.items if getattr(it, "name", "").endswith("_照明") and hasattr(it, "cx")]
    labels = [it for it in sc.items if getattr(it, "kind", "") == "label"]
    dims = [it for it in sc.items if getattr(it, "kind", "") == "dim"]
    assert lights and labels
    for light in lights:
        light_id = light.name[len("OL_"):-len("_照明")]
        label = next(it for it in labels if it.name == f"OL_{light_id}_ラベル")
        lb = (label.x, label.y, label.x + label.w, label.y + label.h)
        def _gap(pic):
            pb = (pic.cx - pic.w / 2, pic.cy - pic.h / 2, pic.cx + pic.w / 2, pic.cy + pic.h / 2)
            dx = max(pb[0] - lb[2], lb[0] - pb[2], 0.0)
            dy = max(pb[1] - lb[3], lb[1] - pb[3], 0.0)
            return (dx * dx + dy * dy) ** 0.5
        own = _gap(light)
        others = [
            _gap(other) for other in lights
            if other is not light and (abs(other.cx - light.cx) > 8.0 or abs(other.cy - light.cy) > 8.0)
        ]
        assert 2.0 <= own <= 36.0
        if others:
            assert own <= min(others) + 8.0
        light_box = (light.cx - light.w / 2, light.cy - light.h / 2, light.cx + light.w / 2, light.cy + light.h / 2)
        assert not _hit(lb, light_box, 0.4)
    bodies = [
        _box(it) for it in sc.items
        if getattr(it, "name", "").endswith(("_カメラ", "_レンズ")) and hasattr(it, "cx")
    ]
    for label in labels:
        if "_L" not in label.name or "平面_" in label.name or "背面_" in label.name:
            continue
        lb = (label.x, label.y, label.x + label.w, label.y + label.h)
        assert all(not _hit(lb, body, 0.4) for body in bodies if body)
    boxes = [_box(it) for it in labels + dims]
    boxes = [b for b in boxes if b]
    for i, a in enumerate(boxes):
        assert all(not _hit(a, b, 0.6) for b in boxes[i + 1:])


def test_facing_wd_texts_stay_on_their_dimension_lines(tmp_path: Path) -> None:
    """対向の WD 値は、対応する寸法線の範囲から外れない。"""
    report = _report(tmp_path / "facing-wd.pptx")
    spec = _facing_spec(["front", "top", "rear"])
    sc = stage_scene(spec, "ST2", report, svg_root=SVG_ROOT, info_text=_SHORT_INFO)
    dims = [it for it in sc.items if getattr(it, "kind", "") == "dim" and "WD" in getattr(it, "name", "")]
    assert dims
    for dim in dims:
        line_name = dim.name.replace("寸法値", "寸法線")
        line = next(it for it in sc.items if getattr(it, "name", "") == line_name)
        box = _box(dim)
        assert box is not None
        cx = (box[0] + box[2]) / 2
        lo, hi = sorted((line.x1, line.x2))
        assert lo - 2.0 <= cx <= hi + 2.0
