#!/usr/bin/env python3
"""0.1.92 views patch: 学分进度 trailing 行使用 1.27.0 的 mainAxisAlignment。

只改 `pages.academics` 里学分进度卡片右侧的 trailing row：
`{{creditPlanEarnedText}} / {{creditRequiredTotalText}}` + 「查看」+ 右箭头。
该行声明 `"mainAxisAlignment": "end"`，让自然宽 trailing 组贴右。

宿主 1.27.0 才接受 `row.mainAxisAlignment`；`.92` manifest 的 hostRange 因此
写 `>=1.27.0 <2.0.0`。其余页面/节点保持 `.91` 内容。
"""

from __future__ import annotations

PAGE_ID = "academics"
TARGET_TEXT = "{{creditPlanEarnedText}} / {{creditRequiredTotalText}}"
SEE_TEXT = "查看"


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _is_target(row: object) -> bool:
    if not isinstance(row, dict) or row.get("type") != "row":
        return False
    children = row.get("children")
    if not isinstance(children, list):
        return False
    has_amount = any(
        isinstance(child, dict)
        and child.get("type") == "styledText"
        and child.get("value") == TARGET_TEXT
        for child in children
    )
    has_see = any(
        isinstance(child, dict)
        and child.get("type") == "styledText"
        and isinstance(child.get("value"), str)
        and SEE_TEXT in child["value"]
        for child in children
    )
    return has_amount and has_see


def apply(views_document: dict) -> str:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    page = pages.get(PAGE_ID)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {PAGE_ID}")
    matches = [node for node in _walk(page) if _is_target(node)]
    if len(matches) != 1:
        raise SystemExit(
            f"{PAGE_ID} 学分进度 trailing row 匹配数为 {len(matches)}，拒绝补丁"
        )
    row = matches[0]
    if "mainAxisAlignment" in row:
        raise SystemExit(f"{PAGE_ID} 学分进度 trailing row 已声明 mainAxisAlignment")
    row["mainAxisAlignment"] = "end"
    return f"{PAGE_ID} 学分进度 trailing mainAxisAlignment=end"
