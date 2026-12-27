"""自動生成したスライドの内容を記録し、再生成時に手修正を見分ける。"""

from __future__ import annotations

import json

from lxml import etree
from pptx.oxml.ns import qn

_NS = "urn:smart-report-builder:generated"
_URI = "{8A4D2C71-3B6E-4F90-A125-7D9E0C3B6418}"


def read_metadata(slide, key: str):
    c_sld = slide._element.find(qn("p:cSld"))
    ext_list = c_sld.find(qn("p:extLst"))
    if ext_list is None:
        return None
    for ext in ext_list:
        if ext.get("uri") == _URI:
            for item in ext:
                if item.get("key") == key:
                    try:
                        return json.loads(item.text or "null")
                    except ValueError:
                        return None
    return None


def write_metadata(slide, key: str, value) -> None:
    c_sld = slide._element.find(qn("p:cSld"))
    ext_list = c_sld.find(qn("p:extLst"))
    if ext_list is None:
        ext_list = etree.SubElement(c_sld, qn("p:extLst"))
    ext = next((item for item in ext_list if item.get("uri") == _URI), None)
    if ext is None:
        ext = etree.SubElement(ext_list, qn("p:ext"))
        ext.set("uri", _URI)
    item = next((node for node in ext if node.get("key") == key), None)
    if value is None:
        if item is not None:
            ext.remove(item)
        return
    if item is None:
        item = etree.SubElement(ext, f"{{{_NS}}}data", nsmap={"srb": _NS})
        item.set("key", key)
    item.text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
