"""テンプレート スライドの見た目を PNG 背景／プレビューにする。

優先順:
  1. PowerPoint COM(PowerShell)で実スライドを書き出す(ヘッダー・フッター・ロゴ込み)
  2. win32com があれば同様に書き出す
  3. 失敗時は「2_ViSCO_評価」レイアウトの chrome + スライド本文を近似合成する
"""

from __future__ import annotations

import io
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from .labels import font_path
from .render_pptx import PREFIX, _on_slide, _plain, _run_size, find_slide, layout_slides


def _font(px: int):
    p = font_path()
    if p:
        try:
            return ImageFont.truetype(p, px)
        except OSError:
            pass
    return ImageFont.load_default()


def _rgb_tuple(rgb) -> tuple[int, int, int] | None:
    if rgb is None:
        return None
    try:
        return (int(rgb[0]), int(rgb[1]), int(rgb[2]))
    except Exception:
        pass
    text = str(rgb)
    if len(text) == 6:
        try:
            return (int(text[0:2], 16), int(text[2:4], 16), int(text[4:6], 16))
        except ValueError:
            return None
    return None


def _slide_bg_rgb(slide) -> tuple[int, int, int]:
    try:
        from pptx.enum.dml import MSO_FILL

        fill = slide.background.fill
        if fill.type == MSO_FILL.SOLID:
            got = _rgb_tuple(fill.fore_color.rgb)
            if got:
                return got
    except Exception:
        pass
    return (255, 255, 255)


def _shape_rgb(shape, default=(40, 40, 40)) -> tuple[int, int, int]:
    try:
        for p in shape.text_frame.paragraphs:
            for r in p.runs:
                try:
                    got = _rgb_tuple(r.font.color.rgb)
                    if got:
                        return got
                except Exception:
                    continue
    except Exception:
        pass
    return default


def _export_script() -> Path:
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "tools" / "export_slide_png.ps1"
        if candidate.is_file():
            return candidate
    return here.parents[3] / "tools" / "export_slide_png.ps1"


def export_slide_via_powershell(pptx_path: str | Path, slide_index_1based: int,
                                out_png: str | Path, width_px: int = 0, height_px: int = 0) -> bool:
    """PowerShell + PowerPoint COM でスライドを PNG 書き出し。"""
    script = _export_script()
    if not script.is_file():
        return False
    pptx_path = str(Path(pptx_path).resolve())
    out_png = str(Path(out_png).resolve())
    cmd = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(script),
        "-Pptx",
        pptx_path,
        "-SlideIndex",
        str(slide_index_1based),
        "-OutPng",
        out_png,
        "-Width",
        str(int(width_px)),
        "-Height",
        str(int(height_px)),
    ]
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=120,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return proc.returncode == 0 and Path(out_png).is_file()


def export_slide_via_powerpoint(pptx_path: str | Path, slide_index_1based: int,
                                out_png: str | Path, width_px: int, height_px: int) -> bool:
    """PowerPoint COM でスライドを PNG 書き出し。失敗したら False。"""
    if export_slide_via_powershell(pptx_path, slide_index_1based, out_png, width_px, height_px):
        return True
    try:
        import win32com.client  # type: ignore
    except ImportError:
        return False
    pptx_path = str(Path(pptx_path).resolve())
    out_png = str(Path(out_png).resolve())
    pp = None
    try:
        pp = win32com.client.Dispatch("PowerPoint.Application")
        try:
            pp.Visible = 0
        except Exception:
            pass
        pr = pp.Presentations.Open(pptx_path, WithWindow=False)
        try:
            slide = pr.Slides(slide_index_1based)
            slide.Export(out_png, "PNG", width_px, height_px)
        finally:
            pr.Close()
        return Path(out_png).is_file()
    except Exception:
        return False
    finally:
        if pp is not None:
            try:
                pp.Quit()
            except Exception:
                pass


def _visco_layout_chrome(slide, slide_w: float, slide_h: float, px_per_pt: float) -> Image.Image | None:
    """撮像と同じ 2_ViSCO_評価 レイアウトなら、ヘッダー／フッター／ロゴを描く。"""
    try:
        layout = slide.slide_layout
        if layout.name != "2_ViSCO_評価":
            return None
        from smart_report_builder.imaging_template import (
            CHROME_DPI,
            _body_rect,
            _chrome_shape,
            _paint_shape,
            _theme_colors,
        )

        theme = _theme_colors(layout.slide_master)
        body = _body_rect(layout)
        chrome = [
            shape
            for shape in (_chrome_shape(item, theme, body) for item in layout.shapes)
            if shape is not None
        ]
        if not chrome:
            return None
        # タイトルはスライド側のプレースホルダ。ヘッダー帯の上に載せるので body 判定外で別途描く。
        W = max(1, round(slide_w * px_per_pt))
        H = max(1, round(slide_h * px_per_pt))
        # imaging の CHROME_DPI 基準と合わせつつ、要求解像度へリサイズ
        base_w = max(1, round(slide_w * CHROME_DPI / 72))
        base_h = max(1, round(slide_h * CHROME_DPI / 72))
        canvas = Image.new("RGBA", (base_w, base_h), (255, 255, 255, 255))
        for shape in chrome:
            _paint_shape(canvas, shape)
        if (base_w, base_h) != (W, H):
            canvas = canvas.resize((W, H), Image.Resampling.LANCZOS)
        return canvas
    except Exception:
        return None


def _draw_slide_body(img: Image.Image, slide, slide_w: float, slide_h: float, px_per_pt: float) -> None:
    """スライド本体の図形(OL_ 以外・プレースホルダ含む)を重ねる。タイトル／注釈／単位など。"""
    k = px_per_pt
    d = ImageDraw.Draw(img)
    sw, sh = int(slide_w * 12700), int(slide_h * 12700)
    for shp in slide.shapes:
        if (getattr(shp, "name", "") or "").startswith(PREFIX):
            continue
        if not _on_slide(shp, sw, sh) or shp.top is None or shp.left is None:
            continue
        x0, y0 = shp.left / 12700, shp.top / 12700
        x1 = x0 + (shp.width or 0) / 12700
        y1 = y0 + (shp.height or 0) / 12700
        box = [round(x0 * k), round(y0 * k), round(x1 * k), round(y1 * k)]
        try:
            if shp.shape_type == 13:  # PICTURE
                blob = shp.image.blob
                pic = Image.open(io.BytesIO(blob)).convert("RGBA")
                pic = pic.resize(
                    (max(1, box[2] - box[0]), max(1, box[3] - box[1])),
                    Image.Resampling.LANCZOS,
                )
                img.alpha_composite(pic, (box[0], box[1]))
                continue
        except Exception:
            pass
        if not getattr(shp, "has_text_frame", False):
            continue
        txt = _plain(shp)
        if not txt.strip():
            continue
        # レイアウトの本文プレースホルダ(マスター文言)はスキップ
        if "マスター" in txt or "大見出し" in txt:
            continue
        color = _shape_rgb(shp)
        camera_title = txt.strip().startswith("カメラレイアウト")
        title_size = None
        if camera_title:
            # 縦向きの題名はテーマ色 bg1 を使う。プレビューでも PowerPoint と同じ色にする。
            try:
                from pptx.oxml.ns import qn
                from smart_report_builder.imaging_template import _theme_colors

                master = slide.slide_layout.slide_master
                theme = _theme_colors(master)
                mapping = {"bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2"}
                clr_map = master._element.find(qn("p:clrMap"))
                if clr_map is not None:
                    for key in list(mapping):
                        mapping[key] = clr_map.get(key, mapping[key])
                for p in shp.text_frame.paragraphs:
                    for r in p.runs:
                        rpr = r._r.find(qn("a:rPr"))
                        scheme = rpr.find(qn("a:solidFill") + "/" + qn("a:schemeClr")) if rpr is not None else None
                        if scheme is not None:
                            key = scheme.get("val")
                            resolved = theme.get(mapping.get(key, key))
                            if resolved is not None:
                                color = resolved
                        break
                    break
                if not any(r.font.size for p in shp.text_frame.paragraphs for r in p.runs):
                    # サイズ指定のない題名は、レイアウトまたはマスターから継承する。
                    for source in (slide.slide_layout, master):
                        for candidate in source.shapes:
                            if candidate.has_text_frame and candidate.is_placeholder and candidate.placeholder_format.idx == 0:
                                inherited = candidate.text_frame._txBody.find(
                                    qn("a:lstStyle") + "/" + qn("a:lvl1pPr") + "/" + qn("a:defRPr")
                                )
                                if inherited is not None and inherited.get("sz"):
                                    title_size = int(inherited.get("sz")) / 100
                                    break
                                for p in candidate.text_frame.paragraphs:
                                    for r in p.runs:
                                        if r.font.size:
                                            title_size = r.font.size.pt
                                            break
                                    if title_size is None:
                                        ppr = p._p.find(qn("a:pPr"))
                                        default = ppr.find(qn("a:defRPr")) if ppr is not None else None
                                        if default is not None and default.get("sz"):
                                            title_size = int(default.get("sz")) / 100
                                    if title_size is not None:
                                        break
                        if title_size is not None:
                            break
                    if title_size is None:
                        styles = master._element.find(qn("p:txStyles"))
                        if styles is not None:
                            style = styles.find(qn("p:titleStyle") if shp.is_placeholder else qn("p:otherStyle"))
                            default = style.find(".//" + qn("a:defRPr")) if style is not None else None
                            if default is not None and default.get("sz"):
                                title_size = int(default.get("sz")) / 100
            except Exception:
                title_size = None
        # タイトルは白文字(ヘッダー上)
        try:
            if shp.is_placeholder and shp.placeholder_format.idx == 0:
                color = (255, 255, 255)
        except Exception:
            pass
        y = y0 * k
        title_x = x0 * k + 2
        if camera_title and not shp.is_placeholder:
            left_margin = shp.text_frame.margin_left
            top_margin = shp.text_frame.margin_top
            title_x = (x0 + (7.2 if left_margin is None else left_margin / 12700)) * k
            y = (y0 + (3.6 if top_margin is None else top_margin / 12700)) * k
        for p in shp.text_frame.paragraphs:
            line = "".join(r.text for r in p.runs)
            text = line if line else (p.text or "")
            if not text and not p.text:
                y += _run_size(p) * 1.25 * k
                continue
            size = max(6, round((title_size or _run_size(p)) * k))
            # タイトルプレースホルダは大きめ白
            try:
                if shp.is_placeholder and shp.placeholder_format.idx == 0:
                    size = max(size, round(22 * k))
                    color = (255, 255, 255)
            except Exception:
                pass
            ppr = p._p.find("{http://schemas.openxmlformats.org/drawingml/2006/main}pPr")
            tab = None
            if "\t" in text and ppr is not None:
                tab = ppr.find(
                    "{http://schemas.openxmlformats.org/drawingml/2006/main}tabLst/"
                    "{http://schemas.openxmlformats.org/drawingml/2006/main}tab"
                )
            if tab is not None and tab.get("pos") is not None:
                label, value = text.split("\t", 1)
                font = _font(size)
                d.text((x0 * k + 2, y), label, font=font, fill=color)
                d.text((x0 * k + 2 + int(tab.get("pos")) / 12700 * k, y), value, font=font, fill=color)
            else:
                draw_font = _font(size)
                if camera_title:
                    from smart_report_builder.text_format import _font as text_font

                    bold = any(r.font.bold for r in p.runs)
                    base_font = text_font("Yu Gothic", bold)
                    if base_font is not None:
                        from PIL import ImageFont
                        import os

                        filename = "YuGothB.ttc" if bold else "YuGothR.ttc"
                        path = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts", filename)
                        try:
                            draw_font = ImageFont.truetype(path, size)
                        except OSError:
                            pass
                d.text((title_x, y), text, font=draw_font, fill=color)
            y += size * 1.25


def render_slide_chrome(slide, slide_w: float, slide_h: float, px_per_pt: float = 2.0) -> Image.Image:
    """テンプレートの見た目を近似した背景。ViSCO レイアウトの帯・ロゴと本文を含める。"""
    W, H = round(slide_w * px_per_pt), round(slide_h * px_per_pt)
    chrome = _visco_layout_chrome(slide, slide_w, slide_h, px_per_pt)
    if chrome is not None:
        img = chrome
    else:
        img = Image.new("RGBA", (W, H), _slide_bg_rgb(slide) + (255,))
    _draw_slide_body(img, slide, slide_w, slide_h, px_per_pt)
    return img


_CHROME_CACHE: dict[tuple, Image.Image] = {}


def template_background(template_pptx: str | Path, stage_slide_name: str | None,
                        slide_w: float, slide_h: float, px_per_pt: float = 2.0,
                        *, allow_powerpoint: bool = True,
                        info_text: str | None = None,
                        stage_title: tuple | None = None,
                        portrait_stage=None) -> Image.Image | None:
    """評価レポートの対象スライドを背景にする(配置図を載せる前の見た目)。

    同じテンプレートはキャッシュする(対話プレビューのたびに PPTX を開き直さない)。
    info_text があれば、背景描画前に視野情報の本文を埋める(キャッシュキーにも含める)。
    """
    from pptx import Presentation

    from .camera_info import fill_layout_info_text

    path = Path(template_pptx)
    if not path.is_file():
        return None
    try:
        mtime = path.stat().st_mtime_ns
    except OSError:
        mtime = 0
    cache_key = (
        str(path.resolve()),
        stage_slide_name or "",
        round(slide_w, 3),
        round(slide_h, 3),
        round(px_per_pt, 4),
        allow_powerpoint,
        mtime,
        info_text or "",
        stage_title[0] if stage_title is not None else None,
    )
    if portrait_stage is not None:
        cache_key += ("portrait_right_angle",)
    cached = _CHROME_CACHE.get(cache_key)
    if cached is not None:
        return cached.copy()

    from smart_report_builder.pptx_io import preview_presentation

    prs = preview_presentation(path)
    slides = layout_slides(prs)
    target = find_slide(prs, stage_slide_name) if stage_slide_name else None
    target = target or (slides[0] if slides else None)
    title_changed = False
    if stage_title is not None:
        from .render_pptx import set_stage_title

        _key, select, number = stage_title
        target = select(prs) or target
        if target is not None:
            before = [sh.text_frame.text for sh in target.shapes if sh.has_text_frame]
            set_stage_title(target, number)
            after = [sh.text_frame.text for sh in target.shapes if sh.has_text_frame]
            title_changed = before != after or target != (
                find_slide(prs, stage_slide_name) if stage_slide_name else (slides[0] if slides else None)
            )
    if target is None:
        return None
    if info_text:
        fill_layout_info_text(target, info_text)
    if portrait_stage is not None:
        from .render_pptx import move_portrait_template_samples

        if move_portrait_template_samples(target, slide_w, slide_h, portrait_stage):
            title_changed = True
    index = None
    for i, s in enumerate(prs.slides, 1):
        if s == target:
            index = i
            break
    W, H = round(slide_w * px_per_pt), round(slide_h * px_per_pt)
    background: Image.Image | None = None
    if allow_powerpoint and index is not None and not info_text and not title_changed:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "slide.png"
            if export_slide_via_powerpoint(path, index, out, W, H):
                background = Image.open(out).convert("RGBA").resize((W, H), Image.Resampling.LANCZOS)
    if background is None:
        background = render_slide_chrome(target, slide_w, slide_h, px_per_pt)
    _CHROME_CACHE[cache_key] = background
    return background.copy()


def render_filled_slide_preview(
    filled_pptx: str | Path,
    slide_index_1based: int,
    out_png: str | Path,
    width_px: int,
    height_px: int,
) -> bool:
    """配置済み PPTX の 1 枚を PNG にする。PowerPoint があれば実見た目そのもの。"""
    return export_slide_via_powerpoint(filled_pptx, slide_index_1based, out_png, width_px, height_px)


def copy_template_for_preview(template_pptx: str | Path, dest: str | Path) -> Path:
    dest = Path(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(template_pptx, dest)
    return dest
