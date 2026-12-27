from copy import deepcopy
from pathlib import Path

import pytest
from openpyxl import Workbook
from pptx import Presentation
from pptx.util import Pt

from optical_layout_helpers import SVG_ROOT, golden_files, load_golden
from smart_report_builder import equipment_slides as eq
from smart_report_builder.equipment_tables import single_line, text_em
from smart_report_builder.imaging_template import slide_c_name
from smart_report_builder.optical_layout import fill_layout_slides, layout_preview
from smart_report_builder.optical_layout.api import _stage_title_numbers
from smart_report_builder.optical_layout.model import LayoutSpec
from smart_report_builder.optical_layout.render_pptx import layout_slides, set_stage_title

TEMPLATES = Path(__file__).resolve().parents[1] / "src" / "smart_report_builder" / "templates"
LONG_NAME = "VT Digital Xカメラ6500万画素モノクロTypeBO"


def _workbook(path, count=40, stages=(2, 5), cameras=6):
    wb = Workbook()
    ws = wb.active
    ws.title = "PPT機器リスト"
    header = ["No", "カテゴリ", "品名", "型式", "共通"]
    sub = [None] * 5
    for i in range(cameras):
        stage = stages[min(len(stages) - 1, i * len(stages) // cameras)]
        previous = stages[min(len(stages) - 1, (i - 1) * len(stages) // cameras)] if i else None
        header.append(f"ST{stage}" if stage != previous else None)
        sub.append(f"Cam1-{i + 1}")
    header.append("合計")
    sub.append(None)
    ws.append(header)
    ws.append(sub)
    for i in range(count):
        name = LONG_NAME if i % 3 == 0 else f"検査用機器\n{i + 1}"
        ws.append([i + 1, "照明コントローラー", name, f"PW-IM300A-{i + 1:04d}", 1]
                  + [1 if j == i % cameras else None for j in range(cameras)] + [2])
    fov = wb.create_sheet("カメラ視野と分解能")
    fov.append(["筐体", "Cam", "カメラ", "パーシャル", "倍率", "視野（mm）", "分解能", "シャッタースピード"])
    fov.append([None] * 8)
    for i in range(max(2, min(count, 6))):
        fov.append([f"筐体{1 + i // 3}", f"Cam1-{i + 1}", LONG_NAME, "FULL", 0.345,
                    "68.43 × 50.26 mm", 16.7, "1/1000\n秒"])
    wb.save(path)
    return path


def _report(path, paper):
    source = TEMPLATES / ("jp_portrait.pptx" if paper == "portrait" else "jp_landscape.pptx")
    prs = Presentation(source)
    if paper == "wide":
        prs.slide_width = Pt(960)
        prs.slide_height = Pt(540)
    prs.save(path)
    return path


def _pages(prs, kind):
    return [
        s for s in prs.slides
        if (slide_c_name(s) or "") == kind or (slide_c_name(s) or "").startswith(kind + "_Cont_")
    ]


def _tables(prs, kind):
    from smart_report_builder.slide_metadata import read_metadata

    result = []
    for slide in _pages(prs, kind):
        meta = read_metadata(slide, "equipment_table")
        shape = next(sh for sh in slide.shapes if sh.has_table and sh.shape_id == meta["shape_id"])
        result.append((slide, shape, meta))
    return result


def _assert_single_line(prs, kind, minimum_font=None):
    for slide, shape, meta in _tables(prs, kind):
        assert shape.left >= 0
        assert shape.left + shape.width <= prs.slide_width
        assert shape.top + shape.height <= meta["bottom"] + 1000
        table = shape.table
        assert sum(col.width for col in table.columns) == shape.width
        for r, row in enumerate(table.rows):
            for c, cell in enumerate(row.cells):
                text = cell.text
                assert not any(ch in text for ch in ("\n", "\r", "\x0b"))
                assert len(cell.text_frame.paragraphs) == 1
                run = cell.text_frame.paragraphs[0].runs[0]
                font = run.font.size.pt
                if minimum_font is not None:
                    assert font >= minimum_font
                elif kind == "Slide_List" and prs.slide_width < prs.slide_height:
                    assert font >= 5
                else:
                    assert font >= 7
                needed = text_em(text, "Yu Gothic", r == 0) * font
                available = (table.columns[c].width - cell.margin_left - cell.margin_right) / 12700
                assert needed <= available + 0.01, (text, needed, available)


@pytest.mark.parametrize("paper", ["landscape", "portrait", "wide"])
def test_both_tables_keep_full_text_on_single_lines(tmp_path, paper):
    workbook = _workbook(tmp_path / "equipment.xlsx")
    report = _report(tmp_path / "report.pptx", paper)
    eq.fill_equipment_slides(report, workbook)
    prs = Presentation(report)

    for kind in ("Slide_List", "Slide_FOV"):
        _assert_single_line(prs, kind)

    # 分割しても、すべての列と行の値が残る。
    for kind in ("Slide_List", "Slide_FOV"):
        restored = {}
        for _slide, shape, meta in _tables(prs, kind):
            table = shape.table
            for c, key in enumerate(meta["columns"]):
                restored[(-1, key)] = table.cell(0, c).text
                for r in range(1, len(table.rows)):
                    restored[(meta["row_offset"] + r - 1, key)] = table.cell(r, c).text
        if kind == "Slide_List":
            columns, items = eq._load_equipment_sheet(workbook)
            for r, item in enumerate(items):
                for column in columns:
                    assert restored[(r, column.key)] == single_line(item[column.key])
            assert restored[(0, "cam:Cam1-1")] == "1"
            assert restored[(-1, "cam:Cam1-1")] == "ST2 Cam1-1"
        else:
            for r, item in enumerate(eq.read_camera_fov(workbook)):
                assert restored[(r, "カメラ")] == LONG_NAME
                if (-1, "st") in restored:
                    assert restored[(r, "st")] == item["chassis"]
                assert restored[(r, "シャッター")] == "1/1000 秒"

    before = [
        (slide_c_name(s), [[c.text for c in row.cells] for row in sh.table.rows],
         [col.width for col in sh.table.columns])
        for kind in ("Slide_List", "Slide_FOV")
        for s, sh, _ in _tables(prs, kind)
    ]
    count = len(prs.slides)
    eq.fill_equipment_slides(report, workbook)
    prs = Presentation(report)
    after = [
        (slide_c_name(s), [[c.text for c in row.cells] for row in sh.table.rows],
         [col.width for col in sh.table.columns])
        for kind in ("Slide_List", "Slide_FOV")
        for s, sh, _ in _tables(prs, kind)
    ]
    assert len(prs.slides) == count
    assert after == before


def _assert_list_sequence(prs, workbook):
    columns, items = eq._load_equipment_sheet(workbook)
    keys = [column.key for column in columns]
    headers = [single_line("\n".join(column.lines)) for column in columns]
    expected = [[single_line(item.get(key, "")) for key in keys] for item in items]
    actual = []
    widths = None
    for _slide, shape, meta in _tables(prs, "Slide_List"):
        table = shape.table
        assert meta["columns"] == keys
        assert [cell.text for cell in table.rows[0].cells] == headers
        current_widths = [column.width for column in table.columns]
        if widths is None:
            widths = current_widths
        assert current_widths == widths
        assert meta["row_offset"] == len(actual)
        actual.extend([cell.text for cell in row.cells] for row in list(table.rows)[1:])
    assert actual == expected


@pytest.mark.parametrize("paper", ["landscape", "portrait", "wide"])
@pytest.mark.parametrize("cameras", [6, 14])
def test_equipment_list_continues_rows_with_all_columns(tmp_path, paper, cameras):
    workbook = _workbook(tmp_path / "equipment.xlsx", count=80, cameras=cameras)
    report = _report(tmp_path / "report.pptx", paper)
    eq.fill_equipment_slides(report, workbook)
    prs = Presentation(report)
    assert len(_pages(prs, "Slide_List")) > 1
    _assert_list_sequence(prs, workbook)
    _assert_single_line(prs, "Slide_List", minimum_font=3 if cameras == 14 else None)


def _make_legacy_column_pages(report, count=3):
    """旧方式で、識別列を繰り返して列を分けた機器リストを作る。"""
    from pptx.oxml.ns import qn
    from smart_report_builder.equipment_tables import _hash, _matrix, _other_shapes
    from smart_report_builder.imaging_template import duplicate_slide, move_slide, set_slide_c_name
    from smart_report_builder.slide_metadata import write_metadata

    prs = Presentation(report)
    pages = _tables(prs, "Slide_List")
    slide, shape, meta = pages[0]
    assert len(pages) == 1
    original_table = deepcopy(shape.table._tbl)
    original_meta = deepcopy(meta)
    keys = meta["columns"]
    remaining = list(range(4, len(keys)))
    size = (len(remaining) + count - 1) // count
    index = next(i for i, s in enumerate(prs.slides) if s.slide_id == slide.slide_id)
    targets = [(slide, shape)]
    for page_index in range(1, count):
        continuation = duplicate_slide(prs, index)
        set_slide_c_name(continuation, f"Slide_List_Cont_{page_index + 1}")
        move_slide(prs, len(prs.slides) - 1, index + page_index)
        target = next(sh for sh in continuation.shapes if sh.shape_id == shape.shape_id)
        targets.append((continuation, target))

    for page_index, (page, target) in enumerate(targets):
        cols = list(range(4)) + remaining[page_index * size:(page_index + 1) * size]
        tbl = deepcopy(original_table)
        grid = tbl.find(qn("a:tblGrid"))
        for c, column in reversed(list(enumerate(list(grid)))):
            if c not in cols:
                grid.remove(column)
        for row in tbl.findall(qn("a:tr")):
            for c, cell in reversed(list(enumerate(row.findall(qn("a:tc"))))):
                if c not in cols:
                    row.remove(cell)
        target.table._tbl.getparent().replace(target.table._tbl, tbl)
        target.width = sum(column.width for column in target.table.columns)
        page_meta = deepcopy(original_meta)
        page_meta["columns"] = [keys[c] for c in cols]
        page_meta["text"] = _matrix(target.table)
        if page_index:
            for key in ("prototype", "alignments", "source_headers"):
                page_meta.pop(key, None)
            page_meta["others"] = _hash(_other_shapes(page, target))
        write_metadata(page, "equipment_table", page_meta)
    prs.save(report)


@pytest.mark.parametrize("paper", ["landscape", "portrait", "wide"])
def test_regeneration_migrates_legacy_column_pages(tmp_path, paper):
    report = _report(tmp_path / "report.pptx", paper)
    workbook = _workbook(tmp_path / "equipment.xlsx", count=10)
    eq.fill_equipment_slides(report, workbook)
    initial_count = len(Presentation(report).slides)
    _make_legacy_column_pages(report)
    prs = Presentation(report)
    old = _tables(prs, "Slide_List")
    assert len(old) == 3
    last_shape, last_meta = old[-1][1], old[-1][2]
    last_column = len(last_meta["columns"]) - 1
    last_shape.table.cell(10, last_column).text = "99"
    old[1][1].table.cell(2, 3).text = "手動型式"
    from pptx.dml.color import RGBColor
    last_shape.table.cell(0, last_column).fill.solid()
    last_shape.table.cell(0, last_column).fill.fore_color.rgb = RGBColor(120, 30, 60)
    prs.save(report)

    for _ in range(2):
        eq.fill_equipment_slides(report, workbook)
        prs = Presentation(report)
        pages = _tables(prs, "Slide_List")
        assert len(pages) == 1
        assert len(prs.slides) == initial_count
        table = pages[0][1].table
        assert pages[0][2]["columns"] == [
            column.key for column in eq._load_equipment_sheet(workbook)[0]
        ]
        assert table.cell(10, len(table.columns) - 1).text == "99"
        assert table.cell(2, 3).text == "手動型式"
        assert table.cell(0, len(table.columns) - 1).fill.fore_color.rgb == RGBColor(120, 30, 60)
        assert [table.cell(r, 0).text for r in range(1, 11)] == [str(r) for r in range(1, 11)]
        assert not any((slide_c_name(s) or "").startswith("Slide_List_Retained_") for s in prs.slides)


def test_legacy_continuation_with_added_shape_is_retained(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    workbook = _workbook(tmp_path / "equipment.xlsx", count=10)
    eq.fill_equipment_slides(report, workbook)
    _make_legacy_column_pages(report)
    prs = Presentation(report)
    old = _pages(prs, "Slide_List")[-1]
    note = old.shapes.add_textbox(Pt(20), Pt(680), Pt(100), Pt(10))
    note.text = "追加メモ"
    retained_id = old.slide_id
    prs.save(report)

    for _ in range(2):
        eq.fill_equipment_slides(report, workbook)
        prs = Presentation(report)
        assert len(_pages(prs, "Slide_List")) == 1
        _assert_list_sequence(prs, workbook)
        retained = [s for s in prs.slides if s.slide_id == retained_id]
        assert len(retained) == 1
        assert any(sh.has_text_frame and sh.text == "追加メモ" for sh in retained[0].shapes)


def test_reused_continuation_keeps_protection_for_added_shapes(tmp_path):
    report = _report(tmp_path / "report.pptx", "landscape")
    workbook = _workbook(tmp_path / "equipment.xlsx", count=40)
    eq.fill_equipment_slides(report, workbook)
    prs = Presentation(report)
    continuation = _pages(prs, "Slide_List")[1]
    continuation_id = continuation.slide_id
    note = continuation.shapes.add_textbox(Pt(20), Pt(480), Pt(100), Pt(10))
    note.text = "続きページのメモ"
    prs.save(report)

    eq.fill_equipment_slides(report, workbook)
    small = _workbook(tmp_path / "small.xlsx", count=2)
    eq.fill_equipment_slides(report, small)
    prs = Presentation(report)
    assert len(_pages(prs, "Slide_List")) == 1
    retained = next(s for s in prs.slides if s.slide_id == continuation_id)
    assert any(sh.has_text_frame and sh.text == "続きページのメモ" for sh in retained.shapes)


def test_conflicting_legacy_edits_are_preserved(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    workbook = _workbook(tmp_path / "equipment.xlsx", count=10)
    eq.fill_equipment_slides(report, workbook)
    _make_legacy_column_pages(report, count=2)
    prs = Presentation(report)
    pages = _tables(prs, "Slide_List")
    pages[0][1].table.cell(1, 3).text = "修正A"
    pages[1][1].table.cell(1, 3).text = "修正B"
    prs.save(report)

    eq.fill_equipment_slides(report, workbook)
    pages = _tables(Presentation(report), "Slide_List")
    assert [shape.table.cell(1, 3).text for _, shape, _ in pages] == ["修正A", "修正B"]


def test_regeneration_removes_unneeded_continuation_pages(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    workbook = _workbook(tmp_path / "equipment.xlsx", count=80)
    eq.fill_equipment_slides(report, workbook)
    assert len(_pages(Presentation(report), "Slide_List")) > 1

    small = _workbook(tmp_path / "small.xlsx", count=2, stages=(3,), cameras=1)
    eq.fill_equipment_slides(report, small)
    prs = Presentation(report)
    assert len(_pages(prs, "Slide_List")) == 1
    assert len(_tables(prs, "Slide_List")[0][1].table.rows) == 3


def test_regeneration_preserves_manual_table_edits_and_shapes(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    workbook = _workbook(tmp_path / "equipment.xlsx", count=80)
    eq.fill_equipment_slides(report, workbook)
    prs = Presentation(report)
    pages = _tables(prs, "Slide_List")
    assert len(pages) > 1
    pages[-1][1].table.cell(1, 1).text = "手動で修正した品名"
    fov = _tables(prs, "Slide_FOV")[0][1]
    fov.table.cell(1, 0).text = "手動筐体"
    note = pages[0][0].shapes.add_textbox(Pt(20), Pt(680), Pt(100), Pt(10))
    note.text = "追加メモ"
    prs.save(report)

    for _ in range(2):
        eq.fill_equipment_slides(report, workbook)
        prs = Presentation(report)
        texts = [
            cell.text
            for _s, shape, _m in _tables(prs, "Slide_List")
            for row in shape.table.rows for cell in row.cells
        ]
        assert "手動で修正した品名" in texts
        assert _tables(prs, "Slide_FOV")[0][1].table.cell(1, 0).text == "手動筐体"
        assert any(sh.has_text_frame and sh.text == "追加メモ" for sh in _pages(prs, "Slide_List")[0].shapes)


def test_portrait_reference_table_does_not_overlap_fov(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    eq.fill_equipment_slides(report, _workbook(tmp_path / "equipment.xlsx", count=3))
    prs = Presentation(report)
    slide, target, _ = _tables(prs, "Slide_FOV")[0]
    others = [sh for sh in slide.shapes if sh.has_table and sh.shape_id != target.shape_id]
    assert others
    for other in others:
        assert other.top >= target.top + target.height


def _spec():
    data = deepcopy(load_golden(next(p for p in golden_files() if p.stem == "q5_v"))["spec"])
    spec = LayoutSpec.from_dict(data)
    mapping = {"ST1": "ST2", "ST2": "ST5"}
    for stage in spec.stages:
        stage.name = mapping.get(stage.name, stage.name)
        stage.views = ["front"]
    for camera in spec.cameras:
        camera.stage = mapping.get(camera.stage, camera.stage)
    for light in spec.lights:
        light.stage = mapping.get(light.stage, light.stage)
    return spec


def _title(slide):
    return next(
        sh for sh in slide.shapes
        if sh.has_text_frame and "カメラレイアウト" in sh.text_frame.text
    )


@pytest.mark.parametrize("paper", ["landscape", "portrait", "wide"])
def test_layout_titles_use_equipment_stage_numbers(tmp_path, paper):
    report = _report(tmp_path / "report.pptx", paper)
    spec = _spec()
    results = fill_layout_slides(report, spec, svg_root=SVG_ROOT)
    prs = Presentation(report)
    titles = [_title(prs.slides[r.slide_index - 1]).text for r in results]
    assert ["ステージ2" in titles[0], "ステージ5" in titles[1]] == [True, True]

    # 保存済み案件を再生成しても同じ番号になる。
    saved = tmp_path / "spec.json"
    spec.save(saved)
    fill_layout_slides(report, LayoutSpec.load(saved), svg_root=SVG_ROOT)
    prs = Presentation(report)
    assert [_title(s).text for s in layout_slides(prs)] == titles


def test_split_title_runs_and_manual_titles(tmp_path):
    report = _report(tmp_path / "report.pptx", "portrait")
    prs = Presentation(report)
    slide = layout_slides(prs)[0]
    title = _title(slide)
    runs = [run for p in title.text_frame.paragraphs for run in p.runs]
    assert len(runs) > 2
    set_stage_title(slide, 12)
    assert title.text == "カメラレイアウト\n(ステージ12)"
    assert [run for p in title.text_frame.paragraphs for run in p.runs].__len__() == len(runs)

    title.text_frame.paragraphs[1].runs[-1].text = "9) 手動"
    set_stage_title(slide, 3)
    assert title.text.endswith("9) 手動")

    prs.save(report)
    spec = _spec()
    fill_layout_slides(report, spec, svg_root=SVG_ROOT)
    prs = Presentation(report)
    assert _title(layout_slides(prs)[0]).text.endswith("9) 手動")


def test_current_workbook_overrides_saved_stage_for_title_only(tmp_path):
    spec = _spec()
    wb = Workbook()
    ws = wb.active
    ws.title = "PPT機器リスト"
    cameras = [c for stage in spec.stages for c in spec.cameras_of(stage.name)]
    stages = {stage.name: number for stage, number in zip(spec.stages, (4, 8, 10, 12))}
    ws.append(["カテゴリ", "品名", "型式"] + [f"ST{stages[c.stage]}" for c in cameras] + ["合計"])
    ws.append([None, None, None] + [c.id for c in cameras] + [None])
    path = tmp_path / "equipment.xlsx"
    wb.save(path)

    numbers = _stage_title_numbers(spec, path)
    assert numbers["ST2"] == "4"
    assert numbers["ST5"] == "8"
    assert [s.name for s in spec.stages][:2] == ["ST2", "ST5"]

    report = _report(tmp_path / "report.pptx", "portrait")
    results = fill_layout_slides(report, spec, svg_root=SVG_ROOT, xlsm_path=path)
    prs = Presentation(report)
    assert "(ステージ4)" in _title(prs.slides[results[0].slide_index - 1]).text
    assert "(ステージ8)" in _title(prs.slides[results[1].slide_index - 1]).text


def test_preview_title_matches_written_title(tmp_path, monkeypatch):
    from smart_report_builder.optical_layout import slide_chrome

    report = _report(tmp_path / "report.pptx", "portrait")
    spec = _spec()
    seen = []
    original = slide_chrome.render_slide_chrome

    def capture(slide, *args, **kwargs):
        seen.append(_title(slide).text)
        return original(slide, *args, **kwargs)

    monkeypatch.setattr(slide_chrome, "render_slide_chrome", capture)
    data = layout_preview(spec, "ST5", tmp_path / "preview.png", report, SVG_ROOT, px_per_pt=1)
    assert data["stage_number"] == "5"
    assert seen[-1] == "カメラレイアウト\n(ステージ5)"

    fill_layout_slides(report, spec, svg_root=SVG_ROOT)
    prs = Presentation(report)
    second = layout_slides(prs)[1]
    _title(second).text_frame.paragraphs[0].runs[0].text = "カメラレイアウト 手動"
    prs.save(report)
    layout_preview(spec, "ST5", tmp_path / "preview2.png", report, SVG_ROOT, px_per_pt=1)
    assert seen[-1] == _title(second).text
