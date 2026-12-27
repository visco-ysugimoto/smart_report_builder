from io import BytesIO
import zipfile

import pytest
from PIL import Image
from pptx import Presentation
from pptx.util import Inches

from smart_report_builder.imaging_template import APP_SHAPE_PREFIX, prepare_imaging_shell
from smart_report_builder.pptx_io import (
    indexed_images,
    open_presentation,
    preview_presentation,
    reuse_export_data,
    save_presentation,
)


def _image(path, color, fmt="BMP", size=(180, 160)):
    Image.new("RGB", size, color).save(path, format=fmt)
    return path


def _deck(tmp_path):
    first = _image(tmp_path / "first.bmp", "red")
    second = _image(tmp_path / "second.bmp", "blue")
    prs = Presentation()
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    a = slide.shapes.add_picture(str(first), Inches(1), Inches(1))
    a.name = APP_SHAPE_PREFIX + "first"
    b = slide.shapes.add_picture(str(second), Inches(3), Inches(1))
    b.name = "保持する画像"
    other = prs.slides.add_slide(prs.slide_layouts[6])
    shared = other.shapes.add_picture(str(first), Inches(1), Inches(1))
    shared.name = "共有画像"
    slide.shapes.add_textbox(Inches(1), Inches(4), Inches(2), Inches(1)).text = "編集できる文字"
    path = tmp_path / "deck.pptx"
    prs.save(path)
    return path, first, second


def _media(path):
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
        return sorted(
            archive.read(name)
            for name in archive.namelist()
            if name.startswith("ppt/media/")
        )


def test_roundtrip_preserves_images_and_editable_shapes(tmp_path):
    path, first, second = _deck(tmp_path)
    original = _media(path)
    prs = open_presentation(path)
    images = [p for p in prs.part.package.iter_parts() if str(p.partname).startswith("/ppt/media/")]
    assert images
    assert all(p.__dict__.get("_srb_lazy") is not None for p in images)

    prs.slides[0].shapes[-1].text = "変更後"
    save_presentation(prs, path)

    assert _media(path) == original
    reopened = Presentation(path)
    assert len(reopened.slides) == 2
    assert reopened.slides[0].shapes[-1].text == "変更後"
    pictures = [s for s in reopened.slides[0].shapes if s.shape_type == 13]
    assert [p.image.blob for p in pictures] == [first.read_bytes(), second.read_bytes()]


def test_replacing_image_blob_writes_new_content(tmp_path):
    path, _, _ = _deck(tmp_path)
    prs = open_presentation(path)
    picture = prs.slides[0].shapes[0]
    part = picture.part.related_part(picture._element.blipFill.blip.rEmbed)
    buffer = BytesIO()
    Image.new("RGB", (180, 160), "green").save(buffer, format="BMP")
    part.blob = buffer.getvalue()
    save_presentation(prs, path)
    assert buffer.getvalue() in _media(path)


def test_indexed_images_reuse_existing_and_new_images(tmp_path):
    path, first, _ = _deck(tmp_path)
    third = _image(tmp_path / "third.png", "yellow")
    prs = open_presentation(path)
    slide = prs.slides[0]
    with reuse_export_data(), indexed_images(prs):
        existing = slide.shapes.add_picture(str(first), 0, 0)
        added = slide.shapes.add_picture(str(third), 0, 0)
        duplicate = slide.shapes.add_picture(str(third), 0, 0)
    assert existing._element.blipFill.blip.rEmbed == slide.shapes[0]._element.blipFill.blip.rEmbed
    assert added._element.blipFill.blip.rEmbed == duplicate._element.blipFill.blip.rEmbed
    assert "get_or_add_image_part" not in prs.part.package.__dict__
    save_presentation(prs, path)
    assert _media(path) == sorted(
        [first.read_bytes(), (tmp_path / "second.bmp").read_bytes(), third.read_bytes()]
    )


def test_removing_generated_shape_keeps_shared_and_user_images(tmp_path):
    path, first, second = _deck(tmp_path)
    prs = open_presentation(path)
    prepare_imaging_shell(prs.slides[0], int(prs.slide_width), int(prs.slide_height))
    save_presentation(prs, path)
    assert _media(path) == sorted([first.read_bytes(), second.read_bytes()])

    prs = open_presentation(path)
    prs.slides[1].shapes[0].name = APP_SHAPE_PREFIX + "shared"
    prepare_imaging_shell(prs.slides[1], int(prs.slide_width), int(prs.slide_height))
    save_presentation(prs, path)
    assert _media(path) == [second.read_bytes()]


def test_preview_cache_follows_file_changes_and_isolates_mutations(tmp_path):
    path, _, _ = _deck(tmp_path)
    first = preview_presentation(path)
    first.slides[0].shapes[-1].text = "保存しない変更"
    second = preview_presentation(path)
    assert second.slides[0].shapes[-1].text == "編集できる文字"

    changed = Presentation(path)
    changed.slides[0].shapes[-1].text = "外部で変更"
    changed.save(path)
    third = preview_presentation(path)
    assert third.slides[0].shapes[-1].text == "外部で変更"


def test_preview_detects_source_change_before_lazy_read(tmp_path):
    path, _, _ = _deck(tmp_path)
    preview = preview_presentation(path)
    picture = preview.slides[0].shapes[0]
    part = picture.part.related_part(picture._element.blipFill.blip.rEmbed)
    path.write_bytes(b"changed")
    with pytest.raises(OSError):
        _ = part.blob


def test_failed_image_insertion_restores_package(tmp_path):
    path, _, _ = _deck(tmp_path)
    prs = open_presentation(path)
    with pytest.raises(FileNotFoundError):
        with indexed_images(prs):
            prs.slides[0].shapes.add_picture(str(tmp_path / "missing.png"), 0, 0)
    assert "get_or_add_image_part" not in prs.part.package.__dict__


def test_invalid_presentation_is_rejected(tmp_path):
    path = tmp_path / "broken.pptx"
    path.write_bytes(b"not a presentation")
    with pytest.raises(Exception):
        open_presentation(path)
