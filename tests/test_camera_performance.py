from io import BytesIO
import pytest
from openpyxl.reader.strings import read_string_table
from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE
from pptx.oxml.ns import qn
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder import pptx_io
from smart_report_builder.equipment_slides import _read_shared_strings
from smart_report_builder.optical_layout import api, render_pptx
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.scene import Box, Scene
from test_optical_layout_render import _report


def test_shared_strings_match_openpyxl():
    xml = """<?xml version="1.0" encoding="UTF-8"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<si><t>カメラ</t></si>
<si><t xml:space="preserve"> 前後 </t></si>
<si><r><rPr><b/></rPr><t>視野</t></r><r><t>と分解能</t></r><rPh sb="0" eb="1"><t>しや</t></rPh></si>
<si><t/></si>
<si/>
<si><t>A&amp;B_x005F_C</t></si>
</sst>""".encode("utf-8")
    assert _read_shared_strings(BytesIO(xml)) == read_string_table(BytesIO(xml))


def test_group_bounds_are_calculated_once_and_match_children(monkeypatch):
    from pptx.oxml.shapes.groupshape import CT_GroupShape

    prs = Presentation()
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    user = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Pt(1), Pt(2), Pt(3), Pt(4))
    user.name = "手で追加"
    calls = []
    original = CT_GroupShape.recalculate_extents

    def count(self):
        if self.tag == qn("p:grpSp"):
            calls.append(1)
        return original(self)

    monkeypatch.setattr(CT_GroupShape, "recalculate_extents", count)
    items = [
        Box(name=f"box{i}", x=10 + i * 30, y=20 + i * 5, w=20, h=10, fill=(255, 255, 255))
        for i in range(5)
    ]
    scene = Scene(stage="ST1", slide_w=720, slide_h=540, area=(0, 0, 720, 540),
                  scale=1, views=[], items=items)
    render_pptx.write_scene(prs, slide, scene)
    group = next(s for s in slide.shapes if s.name == "OL_layout_ST1")
    assert len(calls) == 1
    children = list(group.shapes)
    assert len(children) == 5
    assert group.left == min(c.left for c in children)
    assert group.top == min(c.top for c in children)
    assert group.left + group.width == max(c.left + c.width for c in children)
    assert group.top + group.height == max(c.top + c.height for c in children)
    assert any(s.name == "手で追加" for s in slide.shapes)

    other = slide.shapes.add_group_shape()
    other.shapes.add_textbox(Pt(5), Pt(5), Pt(10), Pt(10))
    assert len(calls) == 2


def test_failed_group_write_restores_normal_recalculation(monkeypatch):
    prs = Presentation()
    slide = prs.slides.add_slide(prs.slide_layouts[6])

    def fail(*args):
        raise ValueError("failed")

    monkeypatch.setattr(render_pptx, "_add_box", fail)
    scene = Scene(stage="ST1", slide_w=720, slide_h=540, area=(0, 0, 720, 540),
                  scale=1, views=[],
                  items=[Box(name="a", x=1, y=1, w=2, h=2, fill=(255, 255, 255))])
    with pytest.raises(ValueError, match="failed"):
        render_pptx.write_scene(prs, slide, scene)
    group = slide.shapes.add_group_shape()
    group.shapes.add_textbox(Pt(30), Pt(40), Pt(10), Pt(10))
    assert group.left == Pt(30)
    assert group.top == Pt(40)


def test_template_region_cache_tracks_changes(tmp_path, monkeypatch):
    data = load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"]
    spec = LayoutSpec.from_dict(data)
    spec.stage("ST1").slide_name = None
    path = _report(tmp_path / "report.pptx", n_layout=1)
    api._region_cache.clear()
    calls = []
    original = pptx_io.preview_presentation

    def opened(p):
        calls.append(p)
        return original(p)

    monkeypatch.setattr(pptx_io, "preview_presentation", opened)
    first = api.stage_scene(spec, "ST1", path, svg_root=SVG_ROOT)
    second = api.stage_scene(spec, "ST1", path, svg_root=SVG_ROOT)
    assert len(calls) == 1
    assert first.area == second.area
    assert first.scale == second.scale

    prs = Presentation(path)
    prs.slide_width = int(prs.slide_width * 1.2)
    prs.save(path)
    changed = api.stage_scene(spec, "ST1", path, svg_root=SVG_ROOT)
    assert len(calls) == 2
    assert changed.slide_w != first.slide_w

    path.write_bytes(b"broken")
    with pytest.raises(Exception):
        api.stage_scene(spec, "ST1", path, svg_root=SVG_ROOT)
