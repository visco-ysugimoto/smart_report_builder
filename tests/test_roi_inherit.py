"""IN-07: 展開時の拡大範囲座標は同一 asset・確認済み座標変換・同じ縦横比のときだけ写す。

拡大枠と拡大元の対応自体は、別画像でも後続スライドへ残す。
"""

from __future__ import annotations

from pathlib import Path

from pytest import approx

from smart_report_builder.cli import (
    add_source,
    expand,
    pick_layout,
    pick_roles,
    update_slide,
)
from smart_report_builder.cli.expand import _copy_zoom_regions
from smart_report_builder.models import AssetRelation, Binding
from smart_report_builder.project_store import load_project, save_project
from tests.test_cli_flow import _png, _save_initial_project, _write_records


def _two_slide_zoom_project(tmp_path: Path) -> tuple[Path, str]:
    """横2・拡大枠付きの2スライド構成。1枚目に拡大範囲を置く。"""
    project_path = _save_initial_project(tmp_path)
    assert pick_layout.run([str(project_path), "--preset", "horizontal-2"]) == 0
    assert pick_roles.run([str(project_path), "--frame", "frame-2", "--role", "zoom"]) == 0
    images = [_png(tmp_path / f"img_{i}.png") for i in range(1, 4)]
    records_path = _write_records(tmp_path / "records.json", images)
    assert add_source.run([str(project_path), "--records", str(records_path)]) == 0
    project = load_project(project_path)
    asset0 = project.assets[0].id
    assert update_slide.run([str(project_path), "--bind", "frame-1", asset0]) == 0
    assert update_slide.run([str(project_path), "--zoom-from", "frame-2", "frame-1"]) == 0
    assert update_slide.run([str(project_path), "--zoom-move", "frame-2", "0.1", "0.4"]) == 0
    assert expand.run([str(project_path)]) == 0
    return project_path, asset0


def test_roi_copied_when_slide_shares_source_asset_id(tmp_path: Path):
    project_path, asset0 = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    first_roi = project.report_slides[0].slide.rois[0]
    second = project.report_slides[1].slide
    second.bindings = [
        item for item in second.bindings if item.element_id != "frame-1"
    ]
    second.bindings.append(Binding(element_id="frame-1", asset_id=asset0))
    second.rois = []
    _copy_zoom_regions(project)
    assert len(second.rois) == 1
    copied = second.rois[0]
    assert copied.source_element_id == first_roi.source_element_id
    assert (copied.x, copied.y, copied.width, copied.height) == (
        first_roi.x,
        first_roi.y,
        first_roi.width,
        first_roi.height,
    )
    assert copied.custom is False


def test_zoom_rect_follows_first_slide_for_same_aspect_assets(tmp_path: Path):
    """別の画像でも縦横比が同じなら、1 枚目と同じ位置を写す。"""
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    slide0 = project.report_slides[0].slide
    slide1 = project.report_slides[1].slide
    first_roi = slide0.rois[0]
    asset0 = next(item.asset_id for item in slide0.bindings if item.element_id == "frame-1")
    asset1 = next(item.asset_id for item in slide1.bindings if item.element_id == "frame-1")
    assert asset0 != asset1
    for asset in (project.assets[0], project.assets[2]):
        assert asset.width_px == project.assets[0].width_px
        assert asset.height_px == project.assets[0].height_px
    slide1.rois = []
    _copy_zoom_regions(project)
    assert len(slide1.rois) == 1
    copied = slide1.rois[0]
    assert copied.source_element_id == first_roi.source_element_id
    assert copied.zoom_element_id == first_roi.zoom_element_id
    assert (copied.x, copied.y, copied.width, copied.height) == (
        first_roi.x,
        first_roi.y,
        first_roi.width,
        first_roi.height,
    )
    assert copied.source_asset_id == asset1
    assert copied.custom is False


def test_custom_roi_on_following_slide_is_not_overwritten(tmp_path: Path):
    project_path, _ = _two_slide_zoom_project(tmp_path)
    assert update_slide.run(
        [
            str(project_path),
            "--slide",
            "slide-2",
            "--zoom-from",
            "frame-2",
            "frame-1",
        ]
    ) == 0
    assert update_slide.run(
        [
            str(project_path),
            "--slide",
            "slide-2",
            "--zoom-rect",
            "frame-2",
            "0.2",
            "0.1",
            "0.3",
            "0.15",
        ]
    ) == 0
    project = load_project(project_path)
    before = project.report_slides[1].slide.rois[0]
    assert before.custom is True
    assert update_slide.run(
        [str(project_path), "--zoom-move", "frame-2", "0.05", "0.05"]
    ) == 0
    project = load_project(project_path)
    _copy_zoom_regions(project)
    after = project.report_slides[1].slide.rois[0]
    assert (after.x, after.y, after.width, after.height) == (
        before.x,
        before.y,
        before.width,
        before.height,
    )


def test_same_subject_alone_keeps_link_with_default_rect(tmp_path: Path):
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    slide0 = project.report_slides[0].slide
    slide1 = project.report_slides[1].slide
    first_roi = slide0.rois[0]
    asset0 = next(item.asset_id for item in slide0.bindings if item.element_id == "frame-1")
    asset1 = next(item.asset_id for item in slide1.bindings if item.element_id == "frame-1")
    assert asset0 != asset1
    project.asset_relations = [
        AssetRelation(
            kind="same_subject",
            from_asset_id=asset0,
            to_asset_id=asset1,
            confirmed=True,
        )
    ]
    _widen(project, asset1)
    slide1.rois = []
    _copy_zoom_regions(project)
    assert len(slide1.rois) == 1
    copied = slide1.rois[0]
    assert copied.zoom_element_id == first_roi.zoom_element_id
    assert (copied.x, copied.y, copied.width, copied.height) == (0.25, 0.25, 0.5, 0.5)


def test_unconfirmed_coordinate_transform_keeps_link_with_default_rect(tmp_path: Path):
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    slide0 = project.report_slides[0].slide
    slide1 = project.report_slides[1].slide
    first_roi = slide0.rois[0]
    asset0 = next(item.asset_id for item in slide0.bindings if item.element_id == "frame-1")
    asset1 = next(item.asset_id for item in slide1.bindings if item.element_id == "frame-1")
    project.asset_relations = [
        AssetRelation(
            kind="coordinate_transform",
            from_asset_id=asset0,
            to_asset_id=asset1,
            matrix=(1.0, 0.0, 0.0, 0.0, 1.0, 0.0),
            confirmed=False,
        )
    ]
    _widen(project, asset1)
    slide1.rois = []
    _copy_zoom_regions(project)
    assert len(slide1.rois) == 1
    copied = slide1.rois[0]
    assert copied.source_element_id == first_roi.source_element_id
    assert (copied.x, copied.y, copied.width, copied.height) == (0.25, 0.25, 0.5, 0.5)


def test_confirmed_identity_transform_copies_roi(tmp_path: Path):
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    first_roi = project.report_slides[0].slide.rois[0]
    slide1 = project.report_slides[1].slide
    asset0 = next(
        item.asset_id
        for item in project.report_slides[0].slide.bindings
        if item.element_id == "frame-1"
    )
    asset1 = next(item.asset_id for item in slide1.bindings if item.element_id == "frame-1")
    project.asset_relations = [
        AssetRelation(
            kind="coordinate_transform",
            from_asset_id=asset0,
            to_asset_id=asset1,
            matrix=(1.0, 0.0, 0.0, 0.0, 1.0, 0.0),
            confirmed=True,
        )
    ]
    slide1.rois = []
    _copy_zoom_regions(project)
    assert len(slide1.rois) == 1
    copied = slide1.rois[0]
    assert (copied.x, copied.y, copied.width, copied.height) == (
        first_roi.x,
        first_roi.y,
        first_roi.width,
        first_roi.height,
    )
    assert copied.custom is False


def test_confirmed_translation_transform_shifts_roi(tmp_path: Path):
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    first_roi = project.report_slides[0].slide.rois[0]
    slide1 = project.report_slides[1].slide
    asset0 = next(
        item.asset_id
        for item in project.report_slides[0].slide.bindings
        if item.element_id == "frame-1"
    )
    asset1 = next(item.asset_id for item in slide1.bindings if item.element_id == "frame-1")
    dx, dy = 0.05, -0.02
    project.asset_relations = [
        AssetRelation(
            kind="coordinate_transform",
            from_asset_id=asset0,
            to_asset_id=asset1,
            matrix=(1.0, 0.0, dx, 0.0, 1.0, dy),
            confirmed=True,
        )
    ]
    slide1.rois = []
    _copy_zoom_regions(project)
    assert len(slide1.rois) == 1
    copied = slide1.rois[0]
    assert copied.x == approx(first_roi.x + dx)
    assert copied.y == approx(first_roi.y + dy)
    assert copied.width == approx(first_roi.width)
    assert copied.height == approx(first_roi.height)


def test_expand_keeps_zoom_link_on_later_slides_for_different_assets(tmp_path: Path):
    """展開直後、別画像の後続スライドでも拡大枠に拡大元が付いている。"""
    project_path, _ = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    assert len(project.report_slides) >= 2
    first = project.report_slides[0].slide.rois[0]
    second = project.report_slides[1].slide
    assert len(second.rois) == 1
    copied = second.rois[0]
    assert copied.source_element_id == first.source_element_id
    assert copied.zoom_element_id == first.zoom_element_id
    asset0 = next(item.asset_id for item in project.report_slides[0].slide.bindings if item.element_id == "frame-1")
    asset1 = next(item.asset_id for item in second.bindings if item.element_id == "frame-1")
    assert asset0 != asset1
    assert (copied.x, copied.y, copied.width, copied.height) == (
        first.x,
        first.y,
        first.width,
        first.height,
    )


def _widen(project, asset_id: str) -> None:
    """縦横比を変えて、範囲を写せない別画像にする。"""
    asset = next(item for item in project.assets if item.id == asset_id)
    asset.width_px = (asset.width_px or 1) * 2


def test_expand_links_zoom_to_first_contain_when_source_missing(tmp_path: Path):
    """拡大枠だけ指定して展開しても、拡大元は先頭の通常枠になる。"""
    project_path = _save_initial_project(tmp_path)
    assert pick_layout.run([str(project_path), "--preset", "horizontal-2"]) == 0
    assert pick_roles.run([str(project_path), "--frame", "frame-2", "--role", "zoom"]) == 0
    images = [_png(tmp_path / f"img_{i}.png") for i in range(1, 4)]
    records_path = _write_records(tmp_path / "records.json", images)
    assert add_source.run([str(project_path), "--records", str(records_path)]) == 0
    project = load_project(project_path)
    assert update_slide.run([str(project_path), "--bind", "frame-1", project.assets[0].id]) == 0
    project = load_project(project_path)
    assert not project.slide.rois
    assert expand.run([str(project_path)]) == 0
    project = load_project(project_path)
    assert len(project.report_slides) >= 2
    first = project.report_slides[0].slide.rois
    assert len(first) == 1
    assert first[0].zoom_element_id == "frame-2"
    assert first[0].source_element_id == "frame-1"
    second = project.report_slides[1].slide.rois
    assert len(second) == 1
    assert second[0].zoom_element_id == "frame-2"
    assert second[0].source_element_id == "frame-1"


def test_asset_relations_round_trip(tmp_path: Path):
    project_path, asset0 = _two_slide_zoom_project(tmp_path)
    project = load_project(project_path)
    asset1 = project.assets[1].id
    project.asset_relations = [
        AssetRelation(
            kind="coordinate_transform",
            from_asset_id=asset0,
            to_asset_id=asset1,
            matrix=(1.0, 0.0, 0.1, 0.0, 1.0, 0.2),
            confirmed=True,
        )
    ]
    save_project(project, project_path)
    reloaded = load_project(project_path)
    assert len(reloaded.asset_relations) == 1
    relation = reloaded.asset_relations[0]
    assert relation.kind == "coordinate_transform"
    assert relation.from_asset_id == asset0
    assert relation.to_asset_id == asset1
    assert relation.confirmed is True
    assert relation.matrix == (1.0, 0.0, 0.1, 0.0, 1.0, 0.2)