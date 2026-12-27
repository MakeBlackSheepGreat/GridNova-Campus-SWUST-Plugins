#!/usr/bin/env python3
"""0.1.71 视图补丁：学分四段条、要求行与培养方案明细的同行统计。

只改 ``credit`` 与 ``plan`` 两个页面：

- ``credit`` 总览的单条 ``progress`` 换成宿主 1.11.0 的 ``segmentBar``，
  四段依次为必修已得/必修未得/选修已得/选修未得；要求行右侧统计改为
  同一行、禁止系统字号放大，并使用去尾零的学分文本；无 ``hasPlan`` 时
  显示空态卡，已有数据时保持原有顺序与结构。
- ``plan`` 课程明细右侧统计改为同一行、禁止系统字号放大，学分文本保持
  去尾零；不改变 ``planPdfHasAny`` 的加载/空态语义与源顺序。
"""
from __future__ import annotations

import copy
from typing import Any


def _page(document: dict, page_id: str) -> dict:
    pages = document.get("pages")
    if not isinstance(pages, dict) or page_id not in pages:
        raise SystemExit(f"views.json 缺少页面 {page_id}")
    page = pages[page_id]
    if not isinstance(page, dict):
        raise SystemExit(f"页面 {page_id} 结构异常")
    return page


def _dict(value: Any, label: str) -> dict:
    if not isinstance(value, dict):
        raise SystemExit(f"{label} 结构异常")
    return value


def _list(value: Any, label: str) -> list:
    if not isinstance(value, list) or not value:
        raise SystemExit(f"{label} 结构异常")
    return value


def _find_dict(nodes: list, key: str, value: Any, label: str) -> dict:
    for node in nodes:
        if isinstance(node, dict) and node.get(key) == value:
            return node
    raise SystemExit(f"{label} 缺少 {key}={value!r} 的节点")


def _credit_empty_state() -> dict:
    return {
        "type": "when",
        "var": "hasPlan",
        "varEquals": False,
        "children": [
            {
                "type": "panel",
                "tone": "surface",
                "radius": 13,
                "padding": 16,
                "gap": 10,
                "children": [
                    {"type": "icon", "name": "school", "size": 40, "tone": "neutral"},
                    {
                        "type": "styledText",
                        "value": "还没有培养方案数据",
                        "style": "title",
                        "align": "center",
                    },
                    {
                        "type": "styledText",
                        "value": "在教务系统同步一次后，这里会显示培养方案课程、已修学分与还差多少。",
                        "style": "body",
                        "color": "muted",
                        "align": "center",
                    },
                    {
                        "type": "button",
                        "label": "前往登录与同步",
                        "action": "openSources",
                        "tone": "accent",
                    },
                ],
            }
        ],
    }


def _segment_bar() -> dict:
    return {
        "type": "segmentBar",
        "height": 7,
        "items": [
            {"value": {"field": "requiredEarnedRate71"}, "tone": "accent"},
            {"value": {"field": "requiredPendingRate71"}, "tone": "neutral"},
            {"value": {"field": "electiveEarnedRate71"}, "tone": "success"},
            {"value": {"field": "electivePendingRate71"}, "tone": "warning"},
        ],
    }


def _requirement_row() -> dict:
    def status_text(label: str, tone: str) -> dict:
        return {
            "type": "when",
            "var": "status48",
            "varEquals": tone,
            "children": [
                {
                    "type": "styledText",
                    "value": label,
                    "style": "caption",
                    "color": "success" if tone == "satisfied" else "warning",
                    "align": "end",
                    "maxLines": 1,
                }
            ],
        }

    return {
        "type": "row",
        "alignment": "center",
        "gap": 8,
        "flex": [2, 3],
        "disableTextScaling": True,
        "children": [
            {
                "type": "styledText",
                "value": {"field": "name"},
                "style": "body",
                "maxLines": 1,
            },
            {
                "type": "column",
                "gap": 0,
                "children": [
                    status_text("已满足", "satisfied"),
                    status_text("待教务核实", "unverified"),
                    {
                        "type": "when",
                        "var": "status48",
                        "varEquals": "progress",
                        "children": [
                            {
                                "type": "styledText",
                                "value": "已修 {{earnedCreditText52}} / {{requiredCreditText52}} 学分",
                                "style": "caption",
                                "color": "muted",
                                "align": "end",
                                "maxLines": 1,
                            }
                        ],
                    },
                ],
            },
        ],
    }


def _apply_credit(document: dict) -> dict:
    page = _page(document, "credit")
    routes = page.get("routes")
    if not isinstance(routes, dict):
        raise SystemExit("credit 页面缺少 routes")
    routes["openSources"] = "auth"

    root = _dict(page.get("root"), "credit.root")
    children = _list(root.get("children"), "credit.root.children")

    hero = _find_dict(children, "tone", "hero", "credit.root.children")
    hero_children = _list(hero.get("children"), "credit.hero.children")
    progress_index = next(
        (index for index, node in enumerate(hero_children) if node.get("type") == "progress"),
        None,
    )
    if progress_index is None:
        raise SystemExit("credit.hero 缺少 progress 节点")
    hero_children[progress_index] = _segment_bar()

    requirement_gate = _find_dict(
        children,
        "var",
        "planRequirementActiveCount",
        "credit.root.children",
    )
    gate_children = _list(requirement_gate.get("children"), "credit.requirementGate")
    panel = _dict(gate_children[0], "credit.requirementPanel")
    panel_children = _list(panel.get("children"), "credit.requirementPanel.children")
    collection = _find_dict(
        panel_children,
        "id",
        "planRequirementsList",
        "credit.requirementPanel.children",
    )
    item = _dict(collection.get("item"), "credit.requirementItem")
    item_children = _list(item.get("children"), "credit.requirementItem.children")
    item_children[0] = _requirement_row()

    groups = _find_dict(
        children,
        "id",
        "creditGroups",
        "credit.root.children",
    )
    groups["bind"] = "creditCourses71"
    group_item = _dict(groups.get("item"), "credit.creditGroups.item")
    group_item_children = _list(
        group_item.get("children"),
        "credit.creditGroups.item.children",
    )
    group_row = _dict(group_item_children[0], "credit.creditGroups.item.row")
    right_column = _list(group_row.get("children"), "credit.creditGroups.item.row.children")[-1]
    right_children = _list(right_column.get("children"), "credit.creditGroups.item.right")
    for node in right_children:
        if isinstance(node, dict) and node.get("value") == {"field": "creditText"}:
            node["value"] = {"field": "creditText71"}

    if any(isinstance(node, dict) and node.get("var") == "hasPlan" for node in children):
        raise SystemExit("credit.root 已包含 hasPlan 分支，补丁不可重复应用")
    root["children"] = [
        _credit_empty_state(),
        {
            "type": "when",
            "var": "hasPlan",
            "varEquals": True,
            "children": children,
        },
    ]
    return {
        "creditEmptyState": True,
        "segmentBar": 4,
        "requirementRowsInline": True,
        "creditTextTrimmed": True,
    }


def _apply_plan(document: dict) -> dict:
    page = _page(document, "plan")
    root = _dict(page.get("root"), "plan.root")
    children = _list(root.get("children"), "plan.root.children")
    loaded_gate = _find_dict(
        [
            node
            for node in children
            if isinstance(node, dict) and node.get("var") == "planPdfHasAny"
        ],
        "varEquals",
        True,
        "plan.root.children",
    )
    gate_children = _list(loaded_gate.get("children"), "plan.loaded.children")
    collection = _find_dict(
        gate_children,
        "id",
        "planCourseCompactList",
        "plan.loaded.children",
    )
    item = _dict(collection.get("item"), "plan.collection.item")
    item_children = _list(item.get("children"), "plan.collection.item.children")
    row = _dict(item_children[0], "plan.collection.item.row")
    row["flex"] = [4, 3]
    row["disableTextScaling"] = True
    row_children = _list(row.get("children"), "plan.collection.item.row.children")
    right = _dict(row_children[1], "plan.collection.item.right")
    right_children = _list(right.get("children"), "plan.collection.item.right.children")
    for node in right_children:
        if not isinstance(node, dict) or node.get("type") != "when":
            continue
        for branch in _list(node.get("children"), "plan.reviewBranch"):
            if not isinstance(branch, dict) or branch.get("type") != "styledText":
                continue
            if branch.get("value") == {"field": "creditText52"}:
                branch["value"] = "{{creditText52}} 学分"
            branch["maxLines"] = 1
    return {
        "planStatsInline": True,
        "planStatsFixedTextScale": True,
        "planSourceOrder": True,
    }


def apply(document: dict) -> dict:
    if not isinstance(document, dict):
        raise SystemExit("views.json 根节点结构异常")
    summary: dict[str, Any] = {}
    summary.update(_apply_credit(document))
    summary.update(_apply_plan(document))
    return summary
