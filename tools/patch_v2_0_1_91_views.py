#!/usr/bin/env python3
"""0.1.91 views patch: 校历页挂上 S-20 的同步入口。

`syncCalendarTerms` 写回必须来自用户动作：宿主只允许
`DeclarativeActionSource.user` 触发 `writeback`，自动动作（onLoad/onTick/
followUp）会被拒绝。校历页原先只有 `refreshCalendar` 与 `pickMonth` 两个
动作，没有可复用的同步入口，因此在学期列表上方补一个「同步校历」按钮，
并把动作绑定到同名的 `syncCalendarTerms` 流程。

只改 `pages.calendar`：其余页面 JSON 与 `.90` 完全一致。
"""

from __future__ import annotations

PAGE_ID = "calendar"
ACTION_ID = "syncCalendarTerms"


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _sync_entry() -> dict:
    return {
        "type": "row",
        "alignment": "center",
        "gap": 8,
        "flex": [1, 0],
        "children": [
            {"type": "styledText", "value": "学期日期", "style": "subtitle"},
            {
                "type": "button",
                "label": "同步校历",
                "icon": "refresh",
                "tone": "neutral",
                "height": 34,
                "action": ACTION_ID,
            },
        ],
    }


def apply(views_document: dict) -> str:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    page = pages.get(PAGE_ID)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {PAGE_ID}")
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit(f"{PAGE_ID} 缺少 actions")
    if ACTION_ID in actions:
        raise SystemExit(f"{ACTION_ID} 已绑定，拒绝重复补丁")
    existing = [
        node
        for node in _walk(page.get("root"))
        if node.get("type") == "button" and node.get("action") == ACTION_ID
    ]
    if existing:
        raise SystemExit(f"{PAGE_ID} 已存在 {ACTION_ID} 按钮")

    root = page.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit(f"{PAGE_ID}.root 须为 column")
    children = root.get("children")
    if not isinstance(children, list) or not children:
        raise SystemExit(f"{PAGE_ID}.root.children 缺失")

    actions[ACTION_ID] = ACTION_ID
    children.insert(0, _sync_entry())
    return f"{PAGE_ID} actions={len(actions)} children={len(children)}"
