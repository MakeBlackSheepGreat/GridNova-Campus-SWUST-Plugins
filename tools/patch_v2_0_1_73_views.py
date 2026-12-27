#!/usr/bin/env python3
"""0.1.73 视图补丁：培养方案学期组紧凑摘要、逐条拼接明细与头卡 16dp 圆角。

只修改 ``pages.plan``：基于 .72 头卡与 ``groupedCollection`` 结构，组头使用
协议 1.15 ``summaryTemplate``（``{{sumOf.rawCount}} 条 · {{sum}} 学分``，
``sumDecimals: 1``、``sumTrimZeros: true``），重复课程行展示聚合后的
``detailText``，头卡 ``panel.radius`` 调整为 16（对齐基准 GlassCard）。
"""
from __future__ import annotations


SEMESTER_TITLES = [f"第{index}学期" for index in range(1, 13)] + ["其他学期"]


def _find(nodes: list, predicate, label: str) -> dict:
    for node in nodes:
        if isinstance(node, dict) and predicate(node):
            return node
    raise SystemExit(f"未找到节点：{label}")


def _meta_line() -> dict:
    def text(value: str) -> dict:
        return {"type": "styledText", "value": value, "style": "caption", "color": "muted"}

    def branch(college: bool, version: bool, label: str) -> dict:
        node: dict = text(label)
        for var, present in reversed(
            (("planCollege72", college), ("planVersion72", version))
        ):
            node = {
                "type": "when",
                "var": var,
                ("varNotEquals" if present else "varEquals"): "",
                "children": [node],
            }
        return node

    return {
        "type": "column",
        "gap": 0,
        "children": [
            branch(True, True, "{{planCollege72}} · {{planVersion72}} 版"),
            branch(True, False, "{{planCollege72}}"),
            branch(False, True, "{{planVersion72}} 版"),
        ],
    }


def _stat_column(label: str, value: str) -> dict:
    return {
        "type": "column",
        "gap": 2,
        "children": [
            {"type": "styledText", "value": label, "style": "caption", "color": "muted"},
            {"type": "styledText", "value": value, "style": "title", "fontSize": 18},
        ],
    }


def _header_panel() -> dict:
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 16,
        "padding": 14,
        "gap": 6,
        "children": [
            {"type": "styledText", "value": "{{planMajorText}}", "style": "title"},
            {
                "type": "styledText",
                "value": "教务系统 PDF · {{planFetchedAtText72}}",
                "style": "caption",
                "color": "muted",
            },
            {
                "type": "styledText",
                "value": "仅列出成功识别的课程，完整要求以教务原文为准。",
                "style": "caption",
                "color": "muted",
            },
            _meta_line(),
            {
                "type": "padding",
                "top": 6,
                "children": [
                    {
                        "type": "row",
                        "gap": 16,
                        "flex": [1, 1],
                        "children": [
                            _stat_column("课程记录", "{{planCourseRowCount}} 条"),
                            _stat_column("总学分", "{{planTotalCreditsText}}"),
                        ],
                    }
                ],
            },
        ],
    }


def _plan_item() -> dict:
    return {
        "type": "panel",
        "tone": "card",
        "radius": 10,
        "padding": 12,
        "gap": 4,
        "children": [
            {
                "type": "row",
                "alignment": "start",
                "gap": 8,
                "flex": [5, 2],
                "children": [
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            {
                                "type": "styledText",
                                "value": {"field": "courseName73"},
                                "style": "body",
                            },
                            {
                                "type": "when",
                                "var": "courseCode73",
                                "varNotEquals": "",
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{courseCode73}}",
                                        "style": "caption",
                                        "color": "muted",
                                    }
                                ],
                            },
                            {
                                "type": "when",
                                "var": "groupCount73",
                                "varNotEquals": 1,
                                "children": [
                                    {
                                        "type": "when",
                                        "var": "detailText",
                                        "varNotEquals": "",
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "原表 {{groupCount73}} 条 · {{detailText}}",
                                                "style": "caption",
                                                "color": "muted",
                                            }
                                        ],
                                    },
                                    {
                                        "type": "when",
                                        "var": "detailText",
                                        "varEquals": "",
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "原表 {{groupCount73}} 条",
                                                "style": "caption",
                                                "color": "muted",
                                            }
                                        ],
                                    },
                                ],
                            },
                            {
                                "type": "when",
                                "var": "groupCount73",
                                "varEquals": 1,
                                "children": [
                                    {
                                        "type": "when",
                                        "var": "hasHours73",
                                        "varEquals": True,
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "{{hoursText73}} 学时",
                                                "style": "caption",
                                                "color": "muted",
                                            }
                                        ],
                                    }
                                ],
                            },
                        ],
                    },
                    {
                        "type": "column",
                        "gap": 0,
                        "children": [
                            {
                                "type": "when",
                                "var": "groupCount73",
                                "varNotEquals": 1,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "待核对",
                                        "style": "caption",
                                        "color": "accent",
                                        "align": "end",
                                    }
                                ],
                            },
                            {
                                "type": "when",
                                "var": "groupCount73",
                                "varEquals": 1,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{creditText73}}",
                                        "style": "body",
                                        "align": "end",
                                    }
                                ],
                            },
                        ],
                    },
                ],
            }
        ],
    }


def _plan_collection() -> dict:
    return {
        "type": "groupedCollection",
        "id": "planSemesterGroups73",
        "bind": "planSemesterCourses73",
        "dimensions": [
            {
                "label": "按学期",
                "field": "semesterTitle73",
                "order": SEMESTER_TITLES,
                "tones": {"其他学期": "neutral"},
            }
        ],
        "defaultDimension": 0,
        "initialExpanded": SEMESTER_TITLES,
        "countTemplate": "{{count}} 条",
        "sumField": "creditSum73",
        "sumTemplate": "{{sum}} 学分",
        "sumDecimals": 1,
        "sumTrimZeros": True,
        "summaryTemplate": "{{sumOf.rawCount}} 条 · {{sum}} 学分",
        "emptyText": "这份方案没解析出学期信息",
        "filterAllLabel": "全部",
        "showControls": False,
        "item": _plan_item(),
    }


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or not isinstance(document.get("pages"), dict):
        raise SystemExit("views.json 根节点结构异常")
    page = document["pages"].get("plan")
    if not isinstance(page, dict) or not isinstance(page.get("root"), dict):
        raise SystemExit("缺少 pages.plan.root")
    children = page["root"].get("children")
    if not isinstance(children, list):
        raise SystemExit("plan.root.children 结构异常")

    loaded_gate = _find(
        children,
        lambda node: node.get("var") == "planPdfHasAny"
        and node.get("varEquals") is True
        and "planSemesterGroups72" in str(node),
        "planPdfHasAny=true loaded gate",
    )
    gate_children = loaded_gate.get("children")
    if not isinstance(gate_children, list):
        raise SystemExit("plan.loaded.children 结构异常")
    panel_index = next(
        (i for i, node in enumerate(gate_children) if node.get("type") == "panel"),
        None,
    )
    list_index = next(
        (
            i
            for i, node in enumerate(gate_children)
            if node.get("type") == "groupedCollection"
            and node.get("id") == "planSemesterGroups72"
        ),
        None,
    )
    if panel_index is None or list_index is None:
        raise SystemExit("plan.loaded 缺少头卡 panel 或 planCourseCompactList")
    gate_children[panel_index] = _header_panel()
    gate_children[list_index] = _plan_collection()
    return {
        "pageId": "plan",
        "headerRadius": 16,
        "groupedCollectionId": "planSemesterGroups73",
        "bind": "planSemesterCourses73",
        "summaryTemplate": "{{sumOf.rawCount}} 条 · {{sum}} 学分",
        "sumDecimals": 1,
        "sumTrimZeros": True,
    }
