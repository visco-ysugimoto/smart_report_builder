"""カメラ図に一体で描かれたケーブルと、カメラ本体の寸法を分けて表示する。"""

import math
import shutil

import pytest
from pptx import Presentation
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout import api, scene
from smart_report_builder.optical_layout.library import PartLibrary, parse_part
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import write_scene


def _arrow(a: float, b: float, y: float = 150) -> str:
    return (f'<path d="M{a + 5} {y} {b - 5} {y} {b - 5} {y + 1} {a + 5} {y + 1}Z'
            f'M{a + 5} {y + 3} {a} {y} {a + 5} {y - 3}Z'
            f'M{b - 5} {y - 3} {b} {y} {b - 5} {y + 3}Z"/>')


def _svg(camera=((0, 40, "40"),), cable="(100)") -> str:
    """4/3 px = 1 mm。左端がレンズとの結合面、右へカメラ本体とケーブルが続く。"""
    parts = [
        '<svg width="240" height="160" xmlns="http://www.w3.org/2000/svg">',
        '<g transform="scale(1.333333333333)">',
        '<path d="M10 10 50 10 50 40 10 40Z" fill="#000000"/>',
        '<path d="M50 23 150 23 150 27 50 27Z" fill="#000000"/>',
    ]
    for a, b, text in camera:
        parts.append(_arrow(10 + a, 10 + b))
        parts.append(f'<text x="{10 + (a + b) / 2}" y="154">{text}</text>')
    if cable:
        parts.append(_arrow(50, 150))
        parts.append(f'<text x="100" y="154">{cable}</text>')
    parts += [
        '<path d="M50 40 50 158" stroke="#000000" fill="none"/>',
        '</g>',
        '<g id="JOIN_MARK">',
        '<path d="M12.333 20 L14.333 20 L14.333 46.667 L12.333 46.667 Z" fill="#FF00FF"/>',
        '<path d="M12.333 28 L5 33.333 L12.333 38.667 Z" fill="#FF00FF"/>',
        '</g></svg>',
    ]
    return "".join(parts)


@pytest.fixture
def root(tmp_path):
    dest = tmp_path / "svg_cache"
    shutil.copytree(SVG_ROOT, dest)
    (dest / "cam_svg" / "VTC-D050M0A-SE_1.svg").write_text(_svg(), encoding="utf-8")
    yield dest
    api.clear_libraries()


def _layout(root, tilt=0):
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"]
    data["stages"] = [{"name": "ST1", "pattern": "並列", "params": [], "views": ["front"]}]
    cam = dict(data["cameras"][0], tilt_deg=tilt, cable_model="")
    data["cameras"] = [cam]
    data["lights"] = []
    spec = LayoutSpec.from_dict(data)
    lib = PartLibrary(root)
    from smart_report_builder.optical_layout.geometry import build_stage
    return lib, build_stage(lib, spec, "ST1"), spec


def _build(lib, lay):
    return scene.build_scene(lib, lay, (20, 60, 680, 450), 720, 540, ["front"])


def _length(line):
    return math.hypot(line.x2 - line.x1, line.y2 - line.y1)


def test_reads_separate_camera_and_cable_dimensions(root):
    path = root / "cam_svg" / "VTC-D050M0A-SE_1.svg"
    before = path.read_bytes()
    part = parse_part(path)
    split = part.cable_split
    assert split is not None
    assert split.boundary == pytest.approx(-40, abs=0.01)
    assert split.cable == 100
    assert [c[2] for c in split.camera] == [40]
    assert "(100)" not in part.clean_svg
    assert path.read_bytes() == before


@pytest.mark.parametrize("tilt", [0, 30, 90])
def test_front_dimensions_split_after_layout_is_fixed(root, monkeypatch, tmp_path, tilt):
    lib, lay, _ = _layout(root, tilt)
    with monkeypatch.context() as m:
        m.setattr(scene, "_split_camera_cable_dims", lambda *args: None)
        before = _build(lib, lay)
    after = _build(lib, lay)
    assert after.scale == before.scale

    old = {it.name: it for it in before.items}
    new = {it.name: it for it in after.items}
    assert len(new) == len(after.items)
    camera = new["OL_Cam1-1_寸法線1"]
    cable = next(it for it in after.items if isinstance(it, scene.Text) and it.text == "(100)")
    cable_line = new[cable.name.replace("寸法値", "寸法線")]
    assert new["OL_Cam1-1_寸法値1"].text == "40.0"
    assert _length(camera) == pytest.approx(40 * after.scale, abs=0.05)
    assert _length(cable_line) == pytest.approx(100 * after.scale, abs=0.05)

    original = old["OL_Cam1-1_寸法線1"]
    assert (cable_line.x1, cable_line.y1) == pytest.approx((original.x1, original.y1))
    assert (cable_line.x2, cable_line.y2) == pytest.approx((camera.x1, camera.y1))
    assert (camera.x2, camera.y2) == pytest.approx((original.x2, original.y2))
    for name, it in old.items():
        if name not in ("OL_Cam1-1_寸法線1", "OL_Cam1-1_寸法値1"):
            assert new[name] == it
    for it in (camera, cable_line):
        assert it.color == original.color
        assert it.arrows

    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    write_scene(prs, slide, after)
    out = tmp_path / "split.pptx"
    prs.save(out)
    groups = {s.name: s for s in Presentation(out).slides[0].shapes}
    shapes = {s.name: s for s in groups["OL_layout_ST1"].shapes}
    assert shapes["OL_Cam1-1_寸法値1"].text_frame.text == "40.0"
    assert shapes[cable.name].text_frame.text == "(100)"
    assert "OL_models_ST1" in groups


def test_sequential_camera_sections_keep_each_dimension(root):
    path = root / "cam_svg" / "VTC-D050M0A-SE_1.svg"
    path.write_text(_svg(camera=((0, 25, "25"), (25, 40, "15"))), encoding="utf-8")
    lib, lay, _ = _layout(root)
    texts = [it.text for it in _build(lib, lay).items if isinstance(it, scene.Text)]
    assert {"25.0", "15.0", "(100)"} <= set(texts)


def test_camera_without_separate_cable_dimension_keeps_single_length(root, monkeypatch):
    path = root / "cam_svg" / "VTC-D050M0A-SE_1.svg"
    path.write_text(_svg(cable=""), encoding="utf-8")
    assert parse_part(path).cable_split is None
    lib, lay, _ = _layout(root)
    after = _build(lib, lay)
    monkeypatch.setattr(scene, "_split_camera_cable_dims", lambda *args: None)
    assert _build(lib, lay).items == after.items
