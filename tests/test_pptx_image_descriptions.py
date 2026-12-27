import shutil

import pytest
from PIL import Image
from pptx import Presentation
from pptx.util import Inches

from smart_report_builder.imaging_template import (
    APP_SHAPE_PREFIX,
    bundled_template,
    imaging_slide_indexes,
    read_imaging_template,
)
from smart_report_builder.models import LayoutResult, PlacedElement, Rect
from smart_report_builder.pptx_io import reuse_export_data
from smart_report_builder.pptx_writer import write_pptx_slides


@pytest.mark.parametrize("use_template", [False, True])
def test_reused_images_keep_each_pictures_filename(tmp_path, use_template):
    front = tmp_path / "正面.jpg"
    duplicate = tmp_path / "複製.jpg"
    back = tmp_path / "背面.jpg"
    Image.new("RGB", (100, 80), "red").save(front)
    shutil.copy2(front, duplicate)
    Image.new("RGB", (100, 80), "blue").save(back)

    template = bundled_template("landscape")
    info = read_imaging_template(template)

    def layout(paths):
        elements = []
        for i, path in enumerate(paths):
            rect = Rect(50 + i * 120, 100, 100, 80)
            elements.append(
                PlacedElement(
                    element_id=f"f{i}",
                    kind="image_frame",
                    role_id=f"r{i}",
                    display_name=f"画像{i + 1}",
                    frame=rect,
                    content_rect=rect,
                    asset_path=str(path),
                )
            )
        return LayoutResult(
            slide_width_pt=960,
            slide_height_pt=540,
            elements=elements,
            violations=[],
            template_path=str(template) if use_template else None,
            title_shape_name=info.title_shape_name,
        )

    destination = tmp_path / "report.pptx"

    def generated(presentation):
        indexes = (
            imaging_slide_indexes(presentation)
            if use_template
            else list(range(len(presentation.slides)))
        )
        return [
            [
                shape
                for shape in presentation.slides[index].shapes
                if shape.shape_type == 13 and shape.name != "手動画像"
                and (not use_template or shape.name.startswith(APP_SHAPE_PREFIX))
            ]
            for index in indexes
        ]

    def check(expected):
        presentation = Presentation(destination)
        slides = generated(presentation)
        assert len(slides) == len(expected)
        for pictures, paths in zip(slides, expected, strict=True):
            assert len(pictures) == len(paths)
            for picture, path in zip(pictures, paths, strict=True):
                assert picture._element.nvPicPr.cNvPr.get("descr") == path.name
                assert picture.image.blob == path.read_bytes()
        return presentation

    initial = [[front, duplicate, back], [back, duplicate, front]]
    with reuse_export_data():
        write_pptx_slides([layout(paths) for paths in initial], destination)
        write_pptx_slides([layout(paths) for paths in initial], tmp_path / "export.pptx")
    saved = check(initial)

    # 同じ内容の画像は、ファイル名が異なっても埋め込みデータを共有する。
    first, second = generated(saved)[0][:2]
    assert (
        first.part.related_part(first._element.blipFill.blip.rEmbed)
        is second.part.related_part(second._element.blipFill.blip.rEmbed)
    )

    exported = Presentation(tmp_path / "export.pptx")
    assert [
        [p._element.nvPicPr.cNvPr.get("descr") for p in pictures]
        for pictures in generated(exported)
    ] == [[p.name for p in paths] for paths in initial]

    if not use_template:
        return

    index = imaging_slide_indexes(saved)[0]
    manual = saved.slides[index].shapes.add_picture(str(front), Inches(1), Inches(5))
    manual.name = "手動画像"
    properties = manual._element.nvPicPr.cNvPr
    properties.set("descr", "ユーザーが入力した説明")
    properties.set("title", "ユーザーが入力したタイトル")
    saved.save(destination)

    for expected in [initial, [[back, front, duplicate], [duplicate, front, back]]]:
        write_pptx_slides(
            [layout(paths) for paths in expected],
            destination,
            prior_path=destination,
        )
        saved = check(expected)
        manual = next(
            shape for shape in saved.slides[index].shapes if shape.name == "手動画像"
        )
        properties = manual._element.nvPicPr.cNvPr
        assert properties.get("descr") == "ユーザーが入力した説明"
        assert properties.get("title") == "ユーザーが入力したタイトル"
        assert manual.image.blob == front.read_bytes()
