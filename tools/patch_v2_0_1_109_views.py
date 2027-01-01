#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""0.1.109 views 补丁：教务数据查询页的新版教务服务清单由裸行改成圆角卡。

`pages.jwPortal` 的 `jwServices` collection 原来是「全出血」裸行：

    {"type": "row", "alignment": "center", "flex": [2, 5],
     "children": [{"type": "badge", ...}, {"type": "styledText", ...}]}

同页 `planPdfResultCards` 用的是 `panel tone:card` 卡片，两者形状不一致，真机上
就是「十几行没有卡片容器、也没有分隔线」的那一段。本补丁只做一件事——把原来的
row 原样包进一个 panel，row 的 flex 与两个子节点一个字段都不动：

    {"type": "panel", "tone": "card", "radius": 13, "padding": 12, "gap": 6,
     "children": [<原来的 row>]}

`radius` 取 13，与同页「新版教务 jw-base 原生只读查询」那张说明卡同值；培养方案卡
的 12 是另一个数据源卡，本补丁不碰。

幂等：item 已经是这张卡时直接 `SystemExit`——`tools/validate_v2_chain.py` 的幂等性
检查把 SystemExit 当作「有重复应用守卫」，二次应用不会把文档改坏。
"""

from __future__ import annotations

PAGE_ID = "jwPortal"
COLLECTION_ID = "jwServices"
PLAN_PDF_COLLECTION_ID = "planPdfResultCards"
ITEM_BOTTOM_PADDING = 8

PANEL_TONE = "card"
PANEL_RADIUS = 13
PANEL_PADDING = 12
PANEL_GAP = 6

ROW_FLEX = [2, 5]
BADGE_LABEL = "{{group}}"
BADGE_TONE = "accent"
TEXT_VALUE = "{{name}}"
TEXT_STYLE = "body"


def _collect(node, out):
    """按出现顺序收集所有 collection 节点（root 里可能有嵌套）。"""
    if isinstance(node, dict):
        if node.get("type") == "collection" and isinstance(node.get("id"), str):
            out.append(node)
        for value in node.values():
            _collect(value, out)
    elif isinstance(node, list):
        for value in node:
            _collect(value, out)


def find_collection(document, page_id=PAGE_ID, collection_id=COLLECTION_ID):
    if not isinstance(document, dict):
        raise SystemExit("views 文档顶层不是对象")
    pages = document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    page = pages.get(page_id)
    if not isinstance(page, dict):
        raise SystemExit("views 缺少页面 " + page_id)
    found = []
    _collect(page.get("root"), found)
    hit = [node for node in found if node.get("id") == collection_id]
    if len(hit) != 1:
        raise SystemExit(
            page_id + " 里 " + collection_id + " 应恰好 1 个，实际 " + str(len(hit))
        )
    return hit[0]


def _check_row(item):
    """校验未打补丁前的裸行形状；形状不符就整篇不动，直接失败。"""
    if item.get("type") != "row":
        raise SystemExit(
            COLLECTION_ID + ".item.type 应为 row，实际 " + repr(item.get("type"))
        )
    if item.get("alignment") != "center":
        raise SystemExit(
            COLLECTION_ID
            + ".item.alignment 应为 center，实际 "
            + repr(item.get("alignment"))
        )
    if item.get("flex") != ROW_FLEX:
        raise SystemExit(COLLECTION_ID + ".item.flex 应为 " + repr(ROW_FLEX))
    children = item.get("children")
    if not isinstance(children, list) or len(children) != 2:
        raise SystemExit(COLLECTION_ID + ".item.children 应为 2 个子节点")
    badge, text = children
    if not isinstance(badge, dict) or badge.get("type") != "badge":
        raise SystemExit(COLLECTION_ID + ".item.children[0] 应为 badge")
    if badge.get("label") != BADGE_LABEL or badge.get("tone") != BADGE_TONE:
        raise SystemExit("badge 文案或色调变了：" + repr(badge))
    if not isinstance(text, dict) or text.get("type") != "styledText":
        raise SystemExit(COLLECTION_ID + ".item.children[1] 应为 styledText")
    if text.get("value") != TEXT_VALUE or text.get("style") != TEXT_STYLE:
        raise SystemExit("标题节点变了：" + repr(text))
    return item


def apply(document):
    """把 jwServices.item 的裸行包进 panel 卡；返回一句人读的摘要。"""
    collection = find_collection(document)
    item = collection.get("item")
    if not isinstance(item, dict):
        raise SystemExit(COLLECTION_ID + ".item 不是对象")
    if item.get("type") == "panel":
        raise SystemExit(
            COLLECTION_ID + ".item 已是 panel，0.1.109 的卡片补丁重复应用"
        )
    if collection.get("itemBottomPadding") != ITEM_BOTTOM_PADDING:
        raise SystemExit(
            COLLECTION_ID
            + ".itemBottomPadding 应为 "
            + str(ITEM_BOTTOM_PADDING)
            + "，实际 "
            + repr(collection.get("itemBottomPadding"))
        )
    row = _check_row(item)
    collection["item"] = {
        "type": "panel",
        "tone": PANEL_TONE,
        "radius": PANEL_RADIUS,
        "padding": PANEL_PADDING,
        "gap": PANEL_GAP,
        "children": [row],
    }
    return (
        COLLECTION_ID
        + ".item：row → panel("
        + PANEL_TONE
        + ", radius "
        + str(PANEL_RADIUS)
        + ", padding "
        + str(PANEL_PADDING)
        + ", gap "
        + str(PANEL_GAP)
        + ")，内层 row 与 flex "
        + repr(ROW_FLEX)
        + " 未变"
    )
