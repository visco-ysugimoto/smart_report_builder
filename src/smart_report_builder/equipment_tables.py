"""機器リストとカメラ視野の表を、全文を残した編集可能な1行セルにする。"""

from __future__ import annotations

import math
import re
from copy import deepcopy
from functools import lru_cache

from lxml import etree
from pptx.util import Pt

from smart_report_builder.slide_metadata import read_metadata, write_metadata

_BREAK = re.compile(r"\r\n|[\r\n\x0b\x0c\u2028\u2029]")
_FONTS = (9.0, 8.5, 8.0, 7.5, 7.0)
_MARGINS = (3.0, 2.0, 1.5)
_ALIASES = {
    "游ゴシック": "Yu Gothic",
    "游ゴシック Medium": "Yu Gothic Medium",
    "メイリオ": "Meiryo",
    "ＭＳ ゴシック": "MS Gothic",
    "ＭＳ 明朝": "MS Mincho",
}


def single_line(value) -> str:
    text = "" if value is None else str(value)
    text = text.replace("\t", " ")
    if not _BREAK.search(text):
        return text
    parts = [part.strip() for part in _BREAK.split(text) if part.strip()]
    result = ""
    for part in parts:
        if result:
            # 日本語の単語を分けるための改行は、空白を入れずにつなぐ。
            japanese = _is_japanese(result[-1]) and _is_japanese(part[0])
            result += "" if japanese else " "
        result += part
    return result


def _is_japanese(char: str) -> bool:
    code = ord(char)
    return (
        0x3040 <= code <= 0x30FF
        or 0x3400 <= code <= 0x9FFF
        or 0xFF66 <= code <= 0xFF9F
    )


@lru_cache(maxsize=8192)
def text_em(text: str, font: str = "Yu Gothic", bold: bool = False) -> float:
    from smart_report_builder.text_format import FONTS, _advance

    name = _ALIASES.get(font, font)
    if name not in FONTS:
        name = "Yu Gothic"
    width = sum(_advance(char, name, bold) for char in text)
    # PowerPoint は日本語と英数字の間にも間隔を入れることがある。
    for left, right in zip(text, text[1:]):
        if (_is_japanese(left) and right.isascii() and right.isalnum()) or (
            _is_japanese(right) and left.isascii() and left.isalnum()
        ):
            width += 0.25
    return width


def _cell_font(cell) -> tuple[str, bool]:
    from pptx.oxml.ns import qn

    font = "Yu Gothic"
    bold = False
    props = cell._tc.find(".//" + qn("a:rPr"))
    if props is not None:
        bold = props.get("b") in {"1", "true"}
        latin = props.find(qn("a:latin"))
        if latin is not None and latin.get("typeface"):
            font = latin.get("typeface")
    return font, bold


def _matrix(table) -> list[list[str]]:
    return [[cell.text for cell in row.cells] for row in table.rows]


def _index(presentation, slide) -> int:
    return next(i for i, item in enumerate(presentation.slides) if item.slide_id == slide.slide_id)


def _continuations(presentation, kind: str) -> list:
    pattern = re.compile(re.escape(kind) + r"_Cont_(\d+)$")
    from smart_report_builder.imaging_template import slide_c_name

    found = []
    for slide in presentation.slides:
        match = pattern.fullmatch(slide_c_name(slide) or "")
        if match:
            found.append((int(match.group(1)), slide))
    return [slide for _, slide in sorted(found, key=lambda item: item[0])]


def _saved_table(slide):
    meta = read_metadata(slide, "equipment_table")
    if not isinstance(meta, dict):
        return None, None
    shape = next(
        (sh for sh in slide.shapes if sh.has_table and sh.shape_id == meta.get("shape_id")),
        None,
    )
    return shape, meta


def _other_shapes(slide, table_shape) -> list[str]:
    result = []
    for shape in slide.shapes:
        if table_shape is not None and shape.shape_id == table_shape.shape_id:
            continue
        result.append(etree.tostring(shape._element, encoding=str))
    if slide.has_notes_slide:
        result.append(etree.tostring(slide.notes_slide._element, encoding=str))
    return result


def _hash(values) -> str:
    import hashlib
    import json

    return hashlib.sha256(
        json.dumps(values, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    ).hexdigest()


def _required(ems: list[float], cols: list[int], font: float, margin: float) -> float:
    return sum(_column_width(ems[col], font, margin) for col in cols)


def _column_width(em: float, font: float, margin: float) -> float:
    # 短い見出しも PowerPoint の描画で余白に食い込まないようにする。
    short = 1.5 if em < 4.0 else 0.0
    return em * font * 1.03 + 2 * margin + 1.0 + short


def _fit(ems, cols, width: float, fonts=_FONTS):
    for font in fonts:
        for margin in _MARGINS:
            if _required(ems, cols, font, margin) <= width + 0.01:
                return font, margin
    return None


def _split_columns(ems, anchors: list[int], width: float, font: float, margin: float,
                   later: list[int] | None = None):
    """最初のページに識別列をまとめ、続きのページでは必要な識別列を繰り返す。"""
    later = anchors if later is None else later
    count = len(ems)
    remaining = [col for col in range(count) if col not in anchors]
    if not remaining:
        return None
    n = len(remaining)
    # ページ数を最小にし、同じページ数なら各ページの幅の使い方を均等にする。
    best: list = [None] * (n + 1)
    best[0] = (0, 0.0, [])
    for start in range(n):
        if best[start] is None:
            continue
        repeated = anchors if start == 0 else later
        for end in range(start + 1, n + 1):
            cols = sorted(set(repeated + remaining[start:end]))
            used = _required(ems, cols, font, margin)
            if used > width:
                break
            candidate = (
                best[start][0] + 1,
                best[start][1] + (used / width) ** 2,
                best[start][2] + [cols],
            )
            if best[end] is None or candidate[:2] < best[end][:2]:
                best[end] = candidate
    return best[n][2] if best[n] is not None else None


def _row_heights(font: float, count: int) -> tuple[int, int]:
    # 游ゴシックの行間を含めても PowerPoint が行を広げない高さ。
    header = int(Pt(font * 1.5 + 3.0))
    body = int(Pt(font * 1.5 + 1.5))
    return header, body


def _capacity(available: int, font: float) -> int:
    header, body = _row_heights(font, 1)
    return max(1, (available - header) // body)


def _write_cell(cell, text: str, font: float, margin: float, bold: bool, alignment=None) -> None:
    from pptx.oxml.ns import qn
    from smart_report_builder.equipment_slides import _set_cell_lines

    _set_cell_lines(cell, [text], font, bold=bold)
    body = cell.text_frame._txBody
    props = body.find(qn("a:bodyPr"))
    props.set("wrap", "none")
    props.set("horzOverflow", "clip")
    for ppr in body.findall(".//" + qn("a:pPr")):
        if alignment:
            ppr.set("algn", alignment)
    cell_props = cell._tc.find(qn("a:tcPr"))
    for key in ("marL", "marR"):
        cell_props.set(key, str(int(Pt(margin))))
    for key in ("marT", "marB"):
        cell_props.set(key, "0")
    cell_props.set("anchor", "ctr")


def _collect_edits(presentation, slide, kind: str):
    pages = [slide, *_continuations(presentation, kind)]
    edits = []
    structural = False
    for page in pages:
        shape, meta = _saved_table(page)
        if meta is None:
            continue
        if shape is None:
            structural = True
            continue
        current = _matrix(shape.table)
        generated = meta.get("text", [])
        if len(current) != len(generated) or any(
            len(a) != len(b) for a, b in zip(current, generated)
        ):
            structural = True
            continue
        for r, row in enumerate(current):
            for c, value in enumerate(row):
                if value != generated[r][c]:
                    edits.append({
                        "header": r == 0,
                        "row": meta["rows"][r - 1] if r else None,
                        "column": meta["columns"][c],
                        "value": value,
                    })
    return edits, structural


def _row_keys(body: list[list[str]]) -> list[str]:
    counts: dict[str, int] = {}
    result = []
    for row in body:
        base = _hash(row)
        occurrence = counts.get(base, 0)
        counts[base] = occurrence + 1
        result.append(f"{base}:{occurrence}")
    return result


def write_paginated_table(
    presentation,
    slide,
    shape,
    *,
    kind: str,
    headers: list[str],
    body: list[list[str]],
    column_keys: list[str],
    anchor_options: list[list[int]],
    fallback_top_pt: float,
) -> None:
    from pptx.oxml.ns import qn
    from smart_report_builder import equipment_slides as eq
    from smart_report_builder.imaging_template import (
        delete_slide, duplicate_slide, move_slide, set_slide_c_name,
    )

    edits, structural = _collect_edits(presentation, slide, kind)
    if structural:
        # 行・列の追加削除や表自体の削除は、利用者の編集として全体を残す。
        return
    if kind == "Slide_List":
        seen = {}
        for edit in edits:
            key = (edit["header"], edit["row"], edit["column"])
            if key in seen and seen[key] != edit["value"]:
                # 旧ページ間で異なる手動修正がある場合は、どちらも失わないよう保持する。
                return
            seen[key] = edit["value"]

    headers = [single_line(value) for value in headers]
    body = [[single_line(value) for value in row] for row in body]
    source_headers = list(headers)
    row_keys = _row_keys(body)
    row_lookup = {key: index for index, key in enumerate(row_keys)}
    column_lookup = {key: index for index, key in enumerate(column_keys)}
    for edit in edits:
        col = column_lookup.get(edit["column"])
        if col is None:
            return
        if edit["header"]:
            edit["original"] = headers[col]
            headers[col] = edit["value"]
        else:
            row = row_lookup.get(edit["row"])
            if row is None:
                # 元データから消えた行への手修正も失わないよう、表を保持する。
                return
            edit["original"] = body[row][col]
            body[row][col] = edit["value"]

    root_meta = read_metadata(slide, "equipment_table") or {}
    left, top, width = eq._fitted_origin(presentation, shape, fallback_top_pt)
    margin = eq._slide_margin(presentation)
    full_width = int(presentation.slide_width) - 2 * margin

    bottom = eq._table_bottom_limit(presentation, slide)
    saved_bottom = root_meta.get("bottom")
    if isinstance(saved_bottom, int):
        bottom = min(bottom, saved_bottom)
    # フッターとの間に余白を残す。
    bottom -= int(Pt(4)) if saved_bottom is None else 0
    available = max(1, bottom - top)

    if shape is None:
        shape = slide.shapes.add_table(
            max(2, len(body) + 1), len(headers), left, top, width, int(Pt(30)),
        )

    table = shape.table
    prototypes = _restore_prototypes(
        slide, shape, len(headers), column_keys,
        _continuations(presentation, kind) if kind == "Slide_List" else [],
    )
    header_proto, body_proto = prototypes

    ems = []
    for col in range(len(headers)):
        hcell = header_proto[col]
        bcell = body_proto[col]
        from pptx.table import _Cell

        hf, _ = _cell_font(_Cell(hcell, table))
        bf, bb = _cell_font(_Cell(bcell, table))
        values = [text_em(headers[col], hf, True)]
        values.extend(text_em(row[col], bf, bb) for row in body)
        ems.append(max(values))

    all_cols = list(range(len(headers)))
    width_pt = width / 12700
    full_pt = full_width / 12700

    chosen = None
    for font in _FONTS:
        for candidate_left, candidate_width in ((left, width), (margin, full_width)):
            fit = _fit(ems, all_cols, candidate_width / 12700, (font,))
            if fit:
                chosen = (fit[0], fit[1], candidate_left, candidate_width, [all_cols])
                break
        if chosen:
            break

    if chosen is None:
        # 分割する前に、スライド端の余白を少しだけ使って1枚に収められないか試す。
        narrow = min(margin, int(Pt(16)))
        extended = int(presentation.slide_width) - 2 * narrow
        fit = _fit(ems, all_cols, extended / 12700, (7.0,))
        if fit:
            chosen = (fit[0], fit[1], narrow, extended, [all_cols])
        else:
            # 列を分割する表でも、同じ余白まで広げて文字の読みやすさを保つ。
            margin = narrow
            full_width = extended
            full_pt = extended / 12700

    if chosen is None and kind == "Slide_List":
        # 機器リストは全ページに全列を載せ、行だけを次ページへ続ける。
        dense_font = 6.5
        dense_margin = 1.5
        while dense_font > 1.0:
            if _required(ems, all_cols, dense_font, 1.5) <= full_pt + 0.01:
                dense_margin = 1.5
                break
            if _required(ems, all_cols, dense_font, 1.0) <= full_pt + 0.01:
                dense_margin = 1.0
                break
            dense_font -= 0.5
        chosen = (dense_font, dense_margin, margin, full_width, [all_cols])

    if chosen is None:
        # 横に収まらない表は、識別用の列を繰り返して列方向に分割する。
        best = None
        for first_index, anchors in enumerate(anchor_options):
            for later_index in range(first_index, len(anchor_options)):
                later = anchor_options[later_index]
                if not set(later).issubset(anchors):
                    continue
                for font in (8.0, 7.5, 7.0):
                    groups = _split_columns(ems, anchors, full_pt, font, 1.5, later)
                    if groups:
                        # ページ数を抑えつつ、識別列を多く繰り返す分割を選ぶ。
                        score = (len(groups), first_index, later_index, -font)
                        if best is None or score < best[0]:
                            best = (score, font, groups)
        if best is not None:
            groups = best[2]
            chosen = (7.0, 1.5, margin, full_width, groups)
        else:
            # 1つのセル自体が非常に長い場合も、全文を保持する。
            anchors = anchor_options[-1] if anchor_options else []
            groups = []
            if anchors and len(anchors) < len(headers):
                groups = [sorted(anchors + [col]) for col in all_cols if col not in anchors]
            if not groups:
                groups = [all_cols]
            chosen = (7.0, 1.5, margin, full_width, groups)

    font, cell_margin, left, width, groups = chosen

    if len(groups) > 1:
        fits = [_fit(ems, group, width / 12700, _FONTS) for group in groups]
        if all(fits):
            font = min(item[0] for item in fits)

    # 縦方向は文字を小さくせず、行を分割する。
    dense = kind == "Slide_List" and font < 7.0
    layout_font = max(font, 6.5) if dense else font
    rows_per_page = _capacity(available, layout_font)
    page_count = max(1, math.ceil(len(body) / rows_per_page))
    if page_count > 1:
        rows_per_page = math.ceil(len(body) / page_count)
    row_groups = [
        list(range(start, min(start + rows_per_page, len(body))))
        for start in range(0, len(body), rows_per_page)
    ] or [[]]

    pages = [(rows, cols) for rows in row_groups for cols in groups]

    # 全列の書式を保存し、再生成時に列を復元できるようにする。
    prototype_data = {
        "keys": column_keys,
        "header": [etree.tostring(cell, encoding=str) for cell in header_proto],
        "body": [etree.tostring(cell, encoding=str) for cell in body_proto],
    }
    base_element = deepcopy(shape._element)

    existing = _continuations(presentation, kind)
    preserved_others = {}
    if kind == "Slide_List":
        # 再利用する続きページでも、以前の手動変更を検出できる状態を保つ。
        for continuation in existing:
            saved_shape, saved_meta = _saved_table(continuation)
            if saved_meta is not None and "others" in saved_meta:
                if saved_meta["others"] != _hash(_other_shapes(continuation, saved_shape)):
                    preserved_others[continuation.slide_id] = saved_meta["others"]
    targets = [(slide, shape)]
    previous = slide
    for page_index in range(1, len(pages)):
        if page_index - 1 < len(existing):
            continuation = existing[page_index - 1]
            target, _meta = _saved_table(continuation)
            if target is None:
                target = next((sh for sh in continuation.shapes if sh.has_table), None)
            if target is None:
                element = deepcopy(base_element)
                continuation.shapes._spTree.append(element)
                target = continuation.shapes[-1]
        else:
            continuation = duplicate_slide(presentation, _index(presentation, slide))
            set_slide_c_name(continuation, f"{kind}_Cont_{page_index + 1}")
            source_c = slide._element.find(qn("p:cSld"))
            dest_c = continuation._element.find(qn("p:cSld"))
            background = source_c.find(qn("p:bg"))
            if background is not None:
                dest_c.insert(0, deepcopy(background))
            target = next(
                (sh for sh in continuation.shapes if sh.has_table and sh.shape_id == shape.shape_id),
                None,
            )
            for other in list(continuation.shapes):
                if target is not None and other.shape_id == target.shape_id:
                    continue
                # 参考表や注記は最初のページに残し、続きのページには表と題名を置く。
                if not _is_title(other):
                    other._element.getparent().remove(other._element)
            if target is None:
                element = deepcopy(base_element)
                continuation.shapes._spTree.append(element)
                target = continuation.shapes[-1]
            old = _index(presentation, continuation)
            new = _index(presentation, previous)
            move_slide(presentation, old, new + 1 if old > new else new)
        targets.append((continuation, target))
        previous = continuation

    # 不要になった続きのページを整理する。手で追加した内容があるページは残す。
    for continuation in existing[len(pages) - 1:]:
        saved_shape, meta = _saved_table(continuation)
        unchanged = (
            meta is not None
            and meta.get("others") == _hash(_other_shapes(continuation, saved_shape))
        )
        if unchanged:
            delete_slide(presentation, _index(presentation, continuation))
        else:
            set_slide_c_name(continuation, f"{kind}_Retained_{continuation.slide_id}")
            write_metadata(continuation, "equipment_table", None)

    alignments = root_meta.get("alignments")
    if not alignments or len(alignments) != len(headers):
        alignments = []
        for col in range(len(headers)):
            pair = []
            for proto in (header_proto[col], body_proto[col]):
                ppr = proto.find(".//" + qn("a:pPr"))
                pair.append(ppr.get("algn") if ppr is not None else None)
            alignments.append(pair)

    for page_index, ((page, target), (rows, cols)) in enumerate(zip(targets, pages)):
        page_fit = _fit(ems, cols, width / 12700, tuple(f for f in _FONTS if f <= font) or (font,))
        if len(groups) > 1:
            page_fit = _fit(ems, cols, width / 12700, _FONTS)
        if kind == "Slide_List" and font < 7.0:
            page_font, page_margin = font, cell_margin
        elif page_fit is None:
            page_font = 6.5
            while page_font > 1 and _required(ems, cols, page_font, 1.0) > width / 12700:
                page_font -= 0.5
            page_margin = 1.0
        else:
            page_font, page_margin = page_fit

        # 分割した列ページ間で文字サイズをそろえる。
        if len(groups) > 1:
            common = [
                _fit(ems, group, width / 12700, _FONTS)
                for group in groups
            ]
            if all(common):
                page_font = min(item[0] for item in common)
                fitting = _fit(ems, cols, width / 12700, (page_font,))
                page_margin = fitting[1] if fitting else 1.5

        tbl = target.table._tbl
        grid = tbl.find(qn("a:tblGrid"))
        for child in list(grid):
            grid.remove(child)
        for row in list(tbl.findall(qn("a:tr"))):
            tbl.remove(row)

        height_font = max(page_font, 6.5) if dense else page_font
        header_height, body_height = _row_heights(height_font, len(rows))
        count = max(1, len(rows))
        # 列ごとに異なるページでも、行分割時の高さを超えないようにする。
        total_height = header_height + body_height * count
        if total_height < available and len(body) > 10:
            comfortable = int(Pt(height_font * 1.9 + 3.0))
            body_height = max(body_height, min(comfortable, (available - header_height) // count))
            total_height = header_height + body_height * count
        if total_height > available:
            body_height = max(int(Pt(height_font * 1.6)), (available - header_height) // count)

        required = [_column_width(ems[col], page_font, page_margin) for col in cols]
        extra = max(0.0, width / 12700 - sum(required))
        total_required = sum(required) or 1
        widths = [
            int(Pt(value + extra * value / total_required))
            for value in required
        ]
        if sum(required) > width / 12700:
            scale = (width / 12700) / sum(required)
            widths = [int(Pt(value * scale)) for value in required]
        widths[-1] += int(width) - sum(widths)
        for value in widths:
            etree.SubElement(grid, qn("a:gridCol")).set("w", str(value))

        for r in range(count + 1):
            tr = etree.SubElement(tbl, qn("a:tr"))
            tr.set("h", str(header_height if r == 0 else body_height))
            for col in cols:
                cell = deepcopy(header_proto[col] if r == 0 else body_proto[col])
                for attr in ("gridSpan", "rowSpan", "hMerge", "vMerge"):
                    cell.attrib.pop(attr, None)
                tr.append(cell)

        target_table = target.table

        def cell_size(cell, value: str, c: int, bold: bool) -> float:
            if not dense:
                return page_font
            # 長い文字列のある列でも、短いセルは読みやすい大きさにする。
            preferred = max(page_font, 6.5)
            if not value.strip():
                return preferred
            face, _ = _cell_font(cell)
            em = text_em(value, face, bold)
            candidate = preferred
            while candidate > page_font:
                if _column_width(em, candidate, page_margin) <= widths[c] / 12700 + 0.01:
                    return candidate
                candidate -= 0.5
            return page_font

        for c, col in enumerate(cols):
            cell = target_table.cell(0, c)
            _write_cell(cell, headers[col], cell_size(cell, headers[col], c, True), page_margin, True, alignments[col][0])
        for r in range(count):
            for c, col in enumerate(cols):
                value = body[rows[r]][col] if r < len(rows) else ""
                cell = target_table.cell(r + 1, c)
                _write_cell(cell, value, cell_size(cell, value, c, False), page_margin, False, alignments[col][1])

        target.left = int(left)
        target.top = int(top)
        target.width = sum(widths)
        target.height = header_height + body_height * count

        # 手修正を次回も認識できるよう、生成時の内容ではなく元データを基準に保存する。
        # 手修正したセルは、元の値を記録しておくと次回も手修正として検出できる。
        generated = _matrix(target_table)
        for edit in edits:
            col = column_lookup[edit["column"]]
            if col not in cols:
                continue
            c = cols.index(col)
            if edit["header"]:
                generated[0][c] = edit.get("original", generated[0][c])
            else:
                row = row_lookup[edit["row"]]
                if row in rows:
                    generated[rows.index(row) + 1][c] = edit.get("original", generated[rows.index(row) + 1][c])

        meta = {
            "shape_id": target.shape_id,
            "text": generated,
            "rows": [row_keys[r] for r in rows] if rows else [""],
            "columns": [column_keys[col] for col in cols],
            "bottom": bottom,
        }
        meta["row_offset"] = rows[0] if rows else 0
        if page_index == 0:
            meta["prototype"] = prototype_data
            meta["alignments"] = alignments
            meta["source_headers"] = source_headers
        else:
            meta["others"] = preserved_others.get(
                page.slide_id, _hash(_other_shapes(page, target))
            )
        write_metadata(page, "equipment_table", meta)
def _is_title(shape) -> bool:
    if not shape.has_text_frame:
        return False
    if shape.is_placeholder:
        try:
            if shape.placeholder_format.type is not None and int(shape.placeholder_format.type) in (1, 3):
                return True
        except (ValueError, AttributeError):
            pass
    text = shape.text_frame.text.strip()
    return text in {"機器リスト", "カメラ視野と分解能"} or "タイトル" in (shape.name or "")


def _restore_prototypes(slide, shape, count: int, column_keys: list[str], continuations=()):
    from pptx.oxml.ns import qn

    table = shape.table._tbl
    rows = table.findall(qn("a:tr"))
    if not rows:
        raise ValueError("表に行がありません")
    current_header = rows[0].findall(qn("a:tc"))
    current_body = rows[1].findall(qn("a:tc")) if len(rows) > 1 else current_header
    meta = read_metadata(slide, "equipment_table") or {}
    saved = meta.get("prototype") or {}

    def build(current, saved_key):
        mapping = {}
        saved_keys = saved.get("keys", [])
        for key, xml in zip(saved_keys, saved.get(saved_key, [])):
            from pptx.oxml import parse_xml

            mapping[key] = parse_xml(xml.encode("utf-8"))
        # 旧方式で続きのページにだけあった列も、そのページの書式を引き継ぐ。
        for continuation in continuations:
            other, other_meta = _saved_table(continuation)
            if other is None or not other_meta:
                continue
            other_rows = other.table._tbl.findall(qn("a:tr"))
            if not other_rows:
                continue
            index = 0 if saved_key == "header" else min(1, len(other_rows) - 1)
            other_cells = other_rows[index].findall(qn("a:tc"))
            other_keys = other_meta.get("columns", [])
            if len(other_keys) == len(other_cells):
                for key, cell in zip(other_keys, other_cells):
                    if key not in (meta.get("columns") or []):
                        mapping[key] = deepcopy(cell)

        # 現在のセルの書式を優先し、利用者が変えた色なども引き継ぐ。
        current_keys = meta.get("columns")
        if current_keys and len(current_keys) == len(current):
            for key, cell in zip(current_keys, current):
                mapping[key] = deepcopy(cell)
        elif len(current) == count:
            mapping = {key: deepcopy(cell) for key, cell in zip(column_keys, current)}
        result = []
        for index, key in enumerate(column_keys):
            if key in mapping:
                result.append(deepcopy(mapping[key]))
            elif not meta and index < len(current):
                result.append(deepcopy(current[index]))
            else:
                source = current[min(index, len(current) - 1)] if current else current_header[0]
                result.append(deepcopy(source))
        return result

    return build(current_header, "header"), build(current_body, "body")
