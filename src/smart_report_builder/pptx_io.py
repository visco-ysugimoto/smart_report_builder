"""PPTX の画像を必要なときだけ読み、変更のない圧縮データをそのまま書き戻す。

画像のバイト列は変えない。ZIP の圧縮方法だけを再利用する。
"""

from __future__ import annotations

import hashlib
import os
import struct
import threading
import time
import zipfile
import zlib
from collections import OrderedDict
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from contextvars import ContextVar
from io import BytesIO
from pathlib import Path

from pptx import Presentation
from pptx.opc import package as opc_package
from pptx.opc.constants import RELATIONSHIP_TYPE as RT
from pptx.opc.package import Part
from pptx.opc.packuri import PackURI
from pptx.opc.serialized import PackageReader, PackageWriter, _PhysPkgWriter
from pptx.parts.image import Image, ImagePart
from pptx.parts.media import MediaPart


def file_signature(path: str | Path) -> tuple:
    st = os.stat(path)
    return (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns)


class _Source:
    def __init__(self, path: Path, *, snapshot: bool):
        self.path = path
        self.signature = file_signature(path)
        self.data: bytes | None = None
        self._archive: zipfile.ZipFile | None = None
        self._depth = 0
        self._lock = threading.RLock()
        if snapshot:
            # 書き出し中に元ファイルが置き換わっても、開いた時点の内容を使う。
            self.data = path.read_bytes()
            if file_signature(path) != self.signature:
                raise OSError(f"読み込み中にファイルが変更されました: {path}")

    def _open(self) -> zipfile.ZipFile:
        if self.data is not None:
            return zipfile.ZipFile(BytesIO(self.data), "r")
        if file_signature(self.path) != self.signature:
            raise OSError(f"読み込み中にファイルが変更されました: {self.path}")
        return zipfile.ZipFile(self.path, "r")

    @contextmanager
    def opened(self):
        with self._lock:
            if self._depth == 0:
                self._archive = self._open()
            self._depth += 1
            try:
                yield self._archive
            finally:
                self._depth -= 1
                if self._depth == 0:
                    archive = self._archive
                    self._archive = None
                    if archive is not None:
                        archive.close()

    def read(self, name: str) -> bytes:
        with self.opened() as archive:
            return archive.read(name)

    def raw(self, name: str) -> tuple[zipfile.ZipInfo, bytes] | None:
        with self.opened() as archive:
            info = archive.getinfo(name)
            if info.flag_bits & 0x1:
                return None
            if info.compress_type not in {zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED}:
                return None
            fp = archive.fp
            fp.seek(info.header_offset)
            header = fp.read(30)
            if len(header) != 30 or header[:4] != b"PK\x03\x04":
                raise zipfile.BadZipFile("Bad local file header")
            name_len, extra_len = struct.unpack("<HH", header[26:30])
            fp.seek(name_len + extra_len, os.SEEK_CUR)
            data = fp.read(info.compress_size)
            if len(data) != info.compress_size:
                raise zipfile.BadZipFile("Truncated zip entry")
            return info, data


class _Lazy:
    def __init__(self, source: _Source, info: zipfile.ZipInfo):
        self.source = source
        self.info = info

    def read(self) -> bytes:
        return self.source.read(self.info.filename)


class _LazyBlob:
    @property
    def _blob(self):
        lazy = self.__dict__.get("_srb_lazy")
        if lazy is not None:
            value = lazy.read()
            self.__dict__["_srb_data"] = value
            self.__dict__["_srb_original"] = lazy
            self.__dict__["_srb_lazy"] = None
            return value
        return self.__dict__.get("_srb_data")

    @_blob.setter
    def _blob(self, value):
        self.__dict__["_srb_lazy"] = None
        self.__dict__["_srb_original"] = None
        self.__dict__["_srb_data"] = value


class _LazyImagePart(_LazyBlob, ImagePart):
    pass


class _LazyMediaPart(_LazyBlob, MediaPart):
    pass


class _LazyPart(_LazyBlob, Part):
    pass


_LAZY_TYPES = {
    ImagePart: _LazyImagePart,
    MediaPart: _LazyMediaPart,
    Part: _LazyPart,
}


class _Deferred:
    def __init__(self, lazy: _Lazy):
        self.lazy = lazy


_current: ContextVar[_Source | None] = ContextVar("srb_pptx_source", default=None)
_install_lock = threading.Lock()
_installed = False


def _install() -> None:
    global _installed
    with _install_lock:
        if _installed:
            return
        original_reader = opc_package.PackageReader
        original_factory = opc_package.PartFactory

        class Reader(original_reader):
            def __init__(self, pkg_file):
                super().__init__(pkg_file)
                self._srb_source = _current.get()
                self._srb_infos = None

            def _infos(self):
                if self._srb_infos is None:
                    with self._srb_source.opened() as archive:
                        self._srb_infos = {info.filename: info for info in archive.infolist()}
                return self._srb_infos

            def rels_xml_for(self, partname):
                if self._srb_source is None:
                    return super().rels_xml_for(partname)
                uri = partname.rels_uri
                return self[uri] if uri in self else None

            def __contains__(self, pack_uri):
                if self._srb_source is None:
                    return super().__contains__(pack_uri)
                return isinstance(pack_uri, PackURI) and pack_uri.membername in self._infos()

            def __getitem__(self, pack_uri):
                if self._srb_source is None:
                    return super().__getitem__(pack_uri)
                info = self._infos().get(pack_uri.membername)
                if info is None:
                    raise KeyError(pack_uri)
                name = info.filename
                if name.startswith("ppt/media/"):
                    return _Deferred(_Lazy(self._srb_source, info))
                cache = self._srb_source.__dict__.get("_entries_cache")
                if cache is not None:
                    if name not in cache:
                        cache[name] = self._srb_source.read(name)
                    return cache[name]
                return self._srb_source.read(name)

        def factory(partname, content_type, package, blob):
            if not isinstance(blob, _Deferred):
                return original_factory(partname, content_type, package, blob)
            cls = original_factory._part_cls_for(content_type)
            lazy_cls = _LAZY_TYPES.get(cls)
            if lazy_cls is None:
                return original_factory(partname, content_type, package, blob.lazy.read())
            part = lazy_cls.load(partname, content_type, package, b"")
            part.__dict__["_srb_lazy"] = blob.lazy
            part.__dict__["_srb_original"] = blob.lazy
            return part

        opc_package.PackageReader = Reader
        opc_package.PartFactory = factory
        _installed = True


def open_presentation(path: str | Path, *, snapshot: bool = True):
    """画像を遅延読み込みする Presentation。ディレクトリ形式などは従来どおり開く。"""
    path = Path(path)
    if not path.is_file() or not zipfile.is_zipfile(path):
        return Presentation(str(path))
    _install()
    source = _Source(path, snapshot=snapshot)
    token = _current.set(source)
    try:
        with source.opened():
            presentation = Presentation(str(path))
    finally:
        _current.reset(token)
    presentation.part.package.__dict__["_srb_source"] = source
    return presentation


def _original(part) -> _Lazy | None:
    if isinstance(part, _LazyBlob):
        return part.__dict__.get("_srb_original")
    return None


_reuse: ContextVar[dict | None] = ContextVar("srb_pptx_reuse", default=None)
_REUSE_LIMIT = 256 * 1024 * 1024


@contextmanager
def reuse_export_data():
    """同じ保存で作業用と書き出し用を作るとき、画像の読み込みと圧縮結果を共有する。"""
    token = _reuse.set({"images": {}, "compressed": {}, "bytes": 0, "lock": threading.Lock()})
    try:
        yield
    finally:
        _reuse.reset(token)


def _deflate(blob: bytes, scope: dict | None = None) -> tuple[bytes, int]:
    key = hashlib.sha256(blob).digest() if scope is not None else None
    if scope is not None:
        with scope["lock"]:
            cached = scope["compressed"].get(key)
        if cached is not None:
            return cached
    compressor = zlib.compressobj(1, zlib.DEFLATED, -15)
    result = (compressor.compress(blob) + compressor.flush(), zlib.crc32(blob))
    if scope is not None:
        with scope["lock"]:
            if key not in scope["compressed"] and scope["bytes"] + len(result[0]) <= _REUSE_LIMIT:
                scope["compressed"][key] = result
                scope["bytes"] += len(result[0])
    return result


class _FastWriter(_PhysPkgWriter):
    def __init__(self, pkg_file, parts):
        self._pkg_file = pkg_file
        self._parts = {part.partname: part for part in parts}
        self._prepared: dict = {}
        self._executor = None

    def __enter__(self):
        self._zip = zipfile.ZipFile(
            self._pkg_file, "w", compression=zipfile.ZIP_DEFLATED, strict_timestamps=False
        )
        pending = []
        for name, part in self._parts.items():
            if _original(part) is None and str(name).startswith("/ppt/media/"):
                blob = part.blob
                if len(blob) >= 64 * 1024:
                    pending.append((name, blob))
        if len(pending) > 1:
            workers = max(1, min(6, (os.cpu_count() or 2) - 1))
            self._executor = ThreadPoolExecutor(max_workers=workers)
            scope = _reuse.get()
            for name, blob in pending:
                self._prepared[name] = (blob, self._executor.submit(_deflate, blob, scope))
        return self

    def __exit__(self, exc_type, exc, tb):
        try:
            if self._executor is not None:
                self._executor.shutdown(wait=True, cancel_futures=True)
        finally:
            self._zip.close()
            self._prepared.clear()

    def _write_raw(self, name: str, data: bytes, compress_type: int, crc: int, size: int) -> None:
        info = zipfile.ZipInfo(filename=name, date_time=time.localtime(time.time())[:6])
        info.compress_type = compress_type
        info.CRC = crc
        info.file_size = size
        info.compress_size = len(data)
        info.external_attr = 0o600 << 16
        archive = self._zip
        with archive._lock:
            if archive._writing:
                raise ValueError("ZIP archive is already writing an entry")
            archive._writecheck(info)
            archive.fp.seek(archive.start_dir)
            info.header_offset = archive.fp.tell()
            zip64 = size > zipfile.ZIP64_LIMIT or len(data) > zipfile.ZIP64_LIMIT
            archive.fp.write(info.FileHeader(zip64))
            archive.fp.write(data)
            archive.filelist.append(info)
            archive.NameToInfo[info.filename] = info
            archive.start_dir = archive.fp.tell()
            archive._didModify = True

    def write(self, pack_uri, blob) -> None:
        self._zip.writestr(pack_uri.membername, blob)


class _PackageWriter(PackageWriter):
    def _write(self) -> None:
        parts = self._parts
        source = None
        for part in parts:
            original = _original(part)
            if original is not None:
                source = original.source
                break
        writer = _FastWriter(self._pkg_file, parts)
        with writer:
            if source is None:
                self._write_all(writer)
            else:
                with source.opened():
                    self._write_all(writer)

    def _write_all(self, writer: _FastWriter) -> None:
        self._write_content_types_stream(writer)
        self._write_pkg_rels(writer)
        for part in self._parts:
            name = part.partname.membername
            original = _original(part)
            raw = original.source.raw(original.info.filename) if original is not None else None
            if raw is not None:
                info, data = raw
                writer._write_raw(name, data, info.compress_type, info.CRC, info.file_size)
            elif part.partname in writer._prepared:
                blob, future = writer._prepared.pop(part.partname)
                data, crc = future.result()
                writer._write_raw(name, data, zipfile.ZIP_DEFLATED, crc, len(blob))
            else:
                blob = part.blob
                if str(part.partname).startswith("/ppt/media/"):
                    writer._zip.writestr(name, blob, compress_type=zipfile.ZIP_DEFLATED, compresslevel=1)
                else:
                    writer._zip.writestr(name, blob)
            if part._rels:
                writer._zip.writestr(part.partname.rels_uri.membername, part.rels.xml)


def save_presentation(presentation, destination) -> None:
    package = presentation.part.package
    parts = tuple(package.iter_parts())
    _PackageWriter(destination, package._rels, parts)._write()


class _ImageLookup:
    """既存画像を CRC とサイズで絞り込み、同一画像だけを再利用する。"""

    def __init__(self, package):
        self.package = package
        self.by_sha1: dict[str, object] = {}
        self.pending: dict[tuple[int, int], list] = {}
        self.used: set[int] = set()
        self.next_index = 1

        for part in package.iter_parts():
            if part.partname.startswith("/ppt/media/image") and part.partname.idx is not None:
                self.used.add(part.partname.idx)

        seen = set()
        for rel in package.iter_rels():
            if rel.is_external or rel.reltype != RT.IMAGE:
                continue
            part = rel.target_part
            if id(part) in seen:
                continue
            seen.add(id(part))
            if not hasattr(part, "sha1"):
                continue
            original = _original(part)
            if original is not None and part.__dict__.get("_srb_lazy") is not None:
                key = (original.info.file_size, original.info.CRC)
                self.pending.setdefault(key, []).append(part)
            else:
                self.by_sha1.setdefault(part.sha1, part)

    def _next_name(self, ext: str) -> PackURI:
        while self.next_index in self.used:
            self.next_index += 1
        index = self.next_index
        self.used.add(index)
        self.next_index += 1
        return PackURI(f"/ppt/media/image{index}.{ext}")

    def add(self, image_file):
        scope = _reuse.get()
        if scope is not None and isinstance(image_file, str):
            signature = file_signature(image_file)
            cached = scope["images"].get(image_file)
            if cached is not None and cached[0] == signature:
                image = cached[1]
            else:
                image = Image.from_file(image_file)
                # 画像本体は各 Presentation が保持する。共有量は制限する。
                total = scope.get("image_bytes", 0)
                if total + len(image.blob) <= _REUSE_LIMIT:
                    scope["images"][image_file] = (signature, image)
                    scope["image_bytes"] = total + len(image.blob)
        else:
            image = Image.from_file(image_file)
        sha1 = image.sha1
        existing = self.by_sha1.get(sha1)
        if existing is not None:
            return existing
        key = (len(image.blob), zlib.crc32(image.blob))
        candidates = self.pending.pop(key, [])
        found = None
        for part in candidates:
            self.by_sha1.setdefault(part.sha1, part)
            if found is None and part.sha1 == sha1:
                found = part
        if found is not None:
            return found
        part = ImagePart(
            self._next_name(image.ext),
            image.content_type,
            self.package,
            image.blob,
            image.filename,
        )
        self.by_sha1[sha1] = part
        return part


@contextmanager
def indexed_images(presentation):
    """連続して画像を追加する間だけ、画像の重複確認と名前割り当てを索引で行う。"""
    package = presentation.part.package
    lookup = _ImageLookup(package)
    had_override = "get_or_add_image_part" in package.__dict__
    previous = package.__dict__.get("get_or_add_image_part")
    package.get_or_add_image_part = lookup.add
    try:
        yield
    finally:
        if had_override:
            package.get_or_add_image_part = previous
        else:
            del package.get_or_add_image_part


_preview_cache: OrderedDict[str, tuple[tuple, _Source, dict]] = OrderedDict()
_preview_lock = threading.RLock()


def preview_presentation(path: str | Path):
    """プレビュー専用。同じファイルなら XML の読み込みを再利用する。

    呼び出し側は返された Presentation を変更してよい。次の呼び出しには新しい
    Presentation を返す。
    """
    path = Path(path)
    if not path.is_file() or not zipfile.is_zipfile(path):
        return Presentation(str(path))
    key = str(path.resolve())
    signature = file_signature(path)
    _install()
    with _preview_lock:
        cached = _preview_cache.get(key)
        if cached is not None and cached[0] == signature:
            _preview_cache.move_to_end(key)
            source, entries = cached[1], cached[2]
        else:
            source = _Source(path, snapshot=False)
            entries = {}
            _preview_cache[key] = (signature, source, entries)
            _preview_cache.move_to_end(key)
            while len(_preview_cache) > 2:
                _preview_cache.popitem(last=False)
        try:
            with source.opened():
                presentation = _open_cached(path, source, entries)
            if file_signature(path) != signature:
                raise OSError(f"読み込み中にファイルが変更されました: {path}")
            return presentation
        except Exception:
            _preview_cache.pop(key, None)
            raise


def _open_cached(path: Path, source: _Source, entries: dict):
    # 読み込んだ XML を _Source ごとに保持する。
    source.__dict__["_entries_cache"] = entries
    token = _current.set(source)
    try:
        return Presentation(str(path))
    finally:
        _current.reset(token)
