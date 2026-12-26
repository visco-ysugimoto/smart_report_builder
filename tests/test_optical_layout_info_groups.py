"""視野情報の「：」の位置揃えと、PPTX の型番テキストのグループ分け。"""

from PIL import Image, ImageDraw
from pptx import Presentation
from pptx.oxml.ns import qn
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder.optical_layout import fill_layout_slides
from smart_report_builder.optical_layout.camera_info import (
    fill_layout_info_text,
    find_layout_info_shape,
    format_camera_info_text,
    info_layout_text,
)
from smart_report_builder.optical_layout.model import Camera, LayoutSpec
from smart_report_builder.optical_layout.render_pptx import template_obstacles, write_scene
from smart_report_builder.optical_layout.scene import Box, Scene, Text
from smart_report_builder.optical_layout.slide_chrome import _draw_slide_body


def _slide():
    prs = Presentation()
    prs.slide_width, prs.slide_height = Pt(720), Pt(540)
    return prs, prs.slides.add_slide(prs.slide_layouts[6])


def _info():
    cams = [
        Camera(id=cid, stage="ST1", camera_model="CAM:MODEL", lens_model="LENS-MODEL")
        for cid in ("Cam2-2", "Cam10-100")
    ]
    return format_camera_info_text(
        cams, {"Cam2-2": {"fov": "7.20 mm × 5.40 mm", "resolution": "5"}}
    )


def test_info_colons_share_tab_position_within_each_block(tmp_path, monkeypatch):
    prs, slide = _slide()
    info = _info()
    fill_layout_info_text(slide, info)
    out = tmp_path / "info.pptx"
    prs.save(out)
    slide = Presentation(out).slides[0]
    shape = find_layout_info_shape(slide)

    blocks = [[]]
    restored = []
    for p in shape.text_frame.paragraphs:
        text = p.text
        restored.append(info_layout_text(text))
        if not text:
            blocks.append([])
            continue
        label, value = text.split("\t")
        assert value.startswith("：")
        assert label == label.strip()
        tab = p._p.find(qn("a:pPr")).find(qn("a:tabLst")).find(qn("a:tab"))
        assert tab.get("algn") == "l"
        blocks[-1].append((text, int(tab.get("pos"))))
    assert "\n".join(restored) == info
    assert [len(b) for b in blocks] == [5, 5]
    positions = []
    for b in blocks:
        assert len({pos for _, pos in b}) == 1
        positions.append(b[0][1])
    assert positions[1] > positions[0]

    drawn = []
    original = ImageDraw.ImageDraw.text

    def record(self, xy, text, *args, **kwargs):
        drawn.append((xy, text))
        return original(self, xy, text, *args, **kwargs)

    monkeypatch.setattr(ImageDraw.ImageDraw, "text", record)
    img = Image.new("RGBA", (1440, 1080), "white")
    _draw_slide_body(img, slide, 720, 540, 2.0)
    colons = [xy[0] for xy, text in drawn if text.startswith("：")]
    expected = [shape.left / 12700 * 2 + 2 + pos / 12700 * 2 for b in blocks for _, pos in b]
    assert colons == expected

    # 配置計算では従来の文字列の幅を使う
    obstacles = template_obstacles(slide, 720, 540)
    for p, old in zip(shape.text_frame.paragraphs, info.split("\n")):
        if p.runs:
            p.runs[0].text = old
    assert template_obstacles(slide, 720, 540) == obstacles


def _scene(items):
    return Scene(stage="ST1", slide_w=720, slide_h=540, area=(20, 20, 680, 500),
                 scale=1.0, views=["front"], items=items)


def test_model_texts_are_separate_group_with_one_box_per_device(tmp_path):
    prs, slide = _slide()
    lines = [
        "Cam1-1:CAM-A",
        "Lens1-1:LENS-A",
        "Cam1-1_L1:LIGHT-A",
        "Cam1-2:CAM-B",
        "…ほか 1 行(全文はアプリの確認画面に表示)",
    ]
    settings = Text("OL_settings", "\n".join(lines), 30, 40, 200, 60, 7, (60, 60, 60),
                    wrap=True, kind="settings")
    second = Text("OL_settings_2", "Cam1-2_L1:LIGHT-B", 240, 40, 200, 20, 7, (60, 60, 60),
                  wrap=True, kind="settings")
    box = Box("OL_work", 300, 300, 50, 50, (255, 255, 255), (0, 0, 0))
    caption = Text("OL_caption_top", "上面図", 300, 200, 80, 20, 10, (0, 0, 0), kind="caption")
    items = [settings, caption, second, box]
    write_scene(prs, slide, _scene(items))
    write_scene(prs, slide, _scene(items))
    out = tmp_path / "groups.pptx"
    prs.save(out)
    slide = Presentation(out).slides[0]
    groups = {s.name: s for s in slide.shapes}
    assert list(groups) == ["OL_layout_ST1", "OL_models_ST1"]
    assert "OL_caption_top" in [s.name for s in groups["OL_layout_ST1"].shapes]
    assert not any(s.name.startswith(("OL_settings", "OL_model")) for s in groups["OL_layout_ST1"].shapes)

    models = list(groups["OL_models_ST1"].shapes)
    assert [m.text_frame.text for m in models] == lines + ["Cam1-2_L1:LIGHT-B"]
    assert [m.name for m in models[:4]] == [
        "OL_model_Cam1-1", "OL_model_Lens1-1", "OL_model_Cam1-1_L1", "OL_model_Cam1-2"
    ]
    for i, m in enumerate(models[:5]):
        assert abs(m.left / 12700 - 30) < 0.01
        assert abs(m.top / 12700 - (40 + i * 7 * 1.2)) < 0.01
    assert abs(models[5].left / 12700 - 240) < 0.01
    assert abs(models[5].top / 12700 - 40) < 0.01

    write_scene(prs, slide, _scene([caption]))
    assert [s.name for s in slide.shapes] == ["OL_layout_ST1"]


def test_wrapped_model_text_keeps_following_devices_below():
    prs, slide = _slide()
    t = Text("OL_settings", "Cam1-1:" + "A" * 60 + "\nLens1-1:B", 30, 40, 100, 60, 7,
             (0, 0, 0), wrap=True, kind="settings")
    write_scene(prs, slide, _scene([t]))
    first, second = list(slide.shapes)[1].shapes
    assert first.height > Pt(7 * 1.2)
    assert abs(second.top - (first.top + first.height)) <= 2


def test_redraw_replaces_groups_when_only_model_group_remains(tmp_path):
    spec = LayoutSpec.from_dict(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])
    prs, slide = _slide()
    slide._element.find(qn("p:cSld")).set("name", "Slide_CAM_Layout1")
    report = tmp_path / "report.pptx"
    prs.save(report)
    fill_layout_slides(report, spec, svg_root=SVG_ROOT)
    prs = Presentation(report)
    before = len(prs.slides)
    for s in prs.slides:
        for sh in list(s.shapes):
            if sh.name.startswith("OL_layout_"):
                sh._element.getparent().remove(sh._element)
    prs.save(report)
    fill_layout_slides(report, spec, svg_root=SVG_ROOT)
    prs = Presentation(report)
    assert len(prs.slides) == before
    for s in prs.slides:
        names = [sh.name for sh in s.shapes if sh.name.startswith("OL_")]
        assert len(names) == len(set(names))
        assert sum(n.startswith("OL_models_") for n in names) <= 1
