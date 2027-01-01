#!/usr/bin/env python3
"""0.1.100 views 补丁：小标签基准圆角 4（宿主 1.34.0 起声明值按原值生效）。

宿主此前对 `tag.radius` 一律绘 `kCardRadius`（G20），插件里 4/5/6 的声明全是
空转；宿主 1.34.0 改为「按声明值绘制、上限钳到 G20、缺省 3」后，未声明或仍写
3 的小标签需要显式给基准圆角 4，否则它们会和已声明的 4 明显不一致。

只动三类节点：`fontSize <= 10` 且 `radius` 缺省或等于 3 的 `tag`。已有 0/4/5/6
等显式基准一律保留（0 是直角热区、6 是日序徽标，属于刻意差异）。
"""

from __future__ import annotations

BASE_RADIUS = 4
SMALL_FONT = 10.0


def _target(node: dict) -> bool:
    if node.get("type") != "tag":
        return False
    font = node.get("fontSize")
    if font is None:
        font = 8.5
    if not isinstance(font, (int, float)) or float(font) > SMALL_FONT:
        return False
    radius = node.get("radius")
    return radius is None or float(radius) == 3.0


def _walk(node: object, hits: list) -> None:
    if isinstance(node, dict):
        if _target(node):
            hits.append(node)
        for value in node.values():
            _walk(value, hits)
    elif isinstance(node, list):
        for value in node:
            _walk(value, hits)


def apply(document: dict) -> str:
    pages = document.get("pages")
    if not isinstance(pages, dict) or not pages:
        raise SystemExit("views 文档缺少 pages")
    hits: list = []
    _walk(pages, hits)
    if not hits:
        raise SystemExit("小标签圆角已全部声明，拒绝重复补丁")
    for node in hits:
        node["radius"] = BASE_RADIUS
    return f"小标签基准圆角 4：{len(hits)} 个 tag 节点"
