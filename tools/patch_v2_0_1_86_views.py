#!/usr/bin/env python3
"""0.1.86 calendar view patch: enable generic calendar.markLabels (L-13)."""

from __future__ import annotations


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict) or not isinstance(pages.get("calendar"), dict):
        raise SystemExit("views.json 缺少 pages.calendar")
    root = pages["calendar"].get("root")
    children = root.get("children") if isinstance(root, dict) else None
    if not isinstance(children, list) or len(children) < 2:
        raise SystemExit("pages.calendar.root.children 结构异常")
    month_section = children[1]
    if not isinstance(month_section, dict):
        raise SystemExit("第 2 区块（月历）结构异常")
    month_children = month_section.get("children")
    if not isinstance(month_children, list) or not month_children:
        raise SystemExit("月历区块缺少 children")
    calendar_nodes = [
        item
        for item in month_children
        if isinstance(item, dict) and item.get("type") == "calendar"
    ]
    if len(calendar_nodes) != 1:
        raise SystemExit(f"月历 calendar 节点数异常：{len(calendar_nodes)}")
    calendar = calendar_nodes[0]
    if "markLabels" in calendar:
        raise SystemExit("calendar 节点已声明 markLabels")
    if calendar.get("marks") != "calendarMarks":
        raise SystemExit(f"calendar.marks 绑定异常：{calendar.get('marks')}")
    calendar["markLabels"] = True
    return "pages.calendar calendar.markLabels=true"
