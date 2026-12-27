#!/usr/bin/env python3
"""0.1.81 view patch: grade/credit/exam alignment on top of 0.1.80 (protocol 1.19.0).

Merges the previously parallel 0.1.75 exam branch and 0.1.76 credit/plan branch
onto 0.1.80 (which already carries 0.1.79 hub/innovation/auth and the 90-minute
review dialog), then rebuilds only the grade segment of `pages.academics` to
match v5.1.1 `lib/ui/grades_page.dart`:
- stats card semester selector in a compact pill (`select.compact` + `icon`) with
  `累计` tag and iconOnly eye button on one row (`flex: [1, 0, 0]`);
- 36px main GPA + `/ 5.0`, vertical divider, right column 必修绩点 / 加权平均分
  (10.5px label + 14px value, `disableTextScaling`);
- credit progress strip (`hasPlan` gated) with `creditRatioPercentPlan` (same
  `credit_summary` numerator/denominator, integer percent);
- grade analytics before GPA trial, `trendList` rendered in a single dense row;
- ONE `gradesList` collection with a flat title row (`成绩明细` + count/hidden +
  sort menu on the right) and a single search row (`searchTrailing`: compact
  course-type menu + square errorOutline only-failed toggle). Empty text uses
  `{{emptyText}}` computed by `setGradeFilters` for all three branches.
"""
from __future__ import annotations

import copy
import importlib.util
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _load(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load {filename}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _iter_nodes(node):
    yield node
    if isinstance(node, dict):
        for value in node.values():
            yield from _iter_nodes(value)
    elif isinstance(node, list):
        for item in node:
            yield from _iter_nodes(item)


def _text(value, style="tiny", color="hero", size=None, align="start", max_lines=1, fixed=True) -> dict:
    node: dict = {"type": "styledText", "value": value, "style": style, "color": color, "align": align}
    if size is not None:
        node["fontSize"] = size
    if max_lines is not None:
        node["maxLines"] = max_lines
    if fixed:
        node["disableTextScaling"] = True
    return node


def _row(children: list, *, gap=8, flex=None, align="center", fixed=False) -> dict:
    node: dict = {"type": "row", "alignment": align, "gap": gap, "children": children}
    if flex is not None:
        node["flex"] = list(flex)
    if fixed:
        node["disableTextScaling"] = True
    return node


def _hero_panel() -> dict:
    # Three equal columns (平均学分绩点 / 加权平均分 / 必修绩点), each label on
    # top and value below; "/5.0" only follows the main GPA value.
    def metric_col(label: str, value, size: float, *, suffix: bool = False, gate: dict | None = None) -> dict:
        value_children = [
            {
                "type": "styledText",
                "value": value,
                "style": "headline" if size >= 26 else "title",
                "color": "hero",
                "align": "center",
                "fontSize": size,
                "maxLines": 1,
                "disableTextScaling": True,
            }
        ]
        if suffix:
            value_children.append({
                "type": "styledText",
                "value": "/5.0",
                "style": "tiny",
                "color": "heroTertiary",
                "align": "center",
                "fontSize": 11,
                "maxLines": 1,
                "disableTextScaling": True,
            })
        value_row = {
            "type": "row",
            "alignment": "end",
            "gap": 2,
            "children": value_children,
            "disableTextScaling": True,
            "flex": [1, 0] if suffix else [1],
        }
        col = {
            "type": "column",
            "align": "center",
            "gap": 6,
            "children": [
                {
                    "type": "styledText",
                    "value": label,
                    "style": "tiny",
                    "color": "heroTertiary",
                    "align": "center",
                    "fontSize": 11,
                    "maxLines": 1,
                    "disableTextScaling": True,
                },
                value_row,
            ],
        }
        return {"type": "when", "var": gate["var"], "varNotEquals": 0, "children": [col]} if gate else col

    main_row = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "disableTextScaling": True,
        "flex": [1, 1, 1],
        "children": [
            metric_col("平均学分绩点", "{{statsGpaText}}", 30, suffix=True),
            metric_col("加权平均分", {"field": "w62WeightedText"}, 24),
            metric_col("必修绩点", {"field": "statsRequiredGpaText"}, 24),
        ],
    }

    credit_strip = {
        "type": "tap",
        "action": "openCredit",
        "radius": 11,
        "children": [
            {
                "type": "panel",
                "tone": "hero",
                "radius": 11,
                "padding": 10,
                "paddingLeft": 12,
                "gap": 6,
                "children": [],
            }
        ],
    }
    # Put progress text row above bar (v5.1.1 _CreditBar column order).
    strip_panel = credit_strip["children"][0]
    strip_panel["children"] = [
        _row(
            [
                _row(
                    [
                        {"type": "icon", "name": "menuBook", "size": 13, "tone": "heroSecondary"},
                        _text("学分进度", "tiny", "heroSecondary", 11),
                        _text("{{creditRatioPercentPlan}}%", "tiny", "heroSecondary", 10.5),
                    ],
                    gap=6,
                    flex=[0, 0, 0],
                    fixed=True,
                ),
                _row(
                    [
                        _text("{{creditPlanEarnedText}} / {{creditRequiredTotalText}}", "tiny", "hero", 11.5),
                        _text("查看", "tiny", "heroSecondary", 10.5),
                        {"type": "icon", "name": "chevronRight", "size": 15, "tone": "heroSecondary"},
                    ],
                    gap=4,
                    flex=[1, 0, 0],
                    fixed=True,
                ),
            ],
            gap=6,
            flex=[6, 5],
            fixed=True,
        ),
        {"type": "progress", "value": {"field": "creditRatio"}, "height": 5, "tone": "hero"},
    ]

    return {
        "type": "panel",
        "tone": "hero",
        "gradient": True,
        "radius": 18,
        "padding": 12,
        "paddingLeft": 16,
        "gap": 12,
        "children": [
            _row(
                [
                    {
                        "type": "select",
                        "compact": True,
                        "icon": "event",
                        "bind": "gradeSemesterOptions",
                        "valueField": "value",
                        "labelField": "label",
                        "selected": "gradeSemesterScope",
                        "action": "setGradeSemester",
                        "seedField": "gradeSemesterScope",
                    },
                    {
                        "type": "when",
                        "var": "gradeSemesterScope",
                        "varEquals": "",
                        "children": [
                            {
                                "type": "tag",
                                "label": "累计",
                                "tone": "heroSecondary",
                                "radius": 5,
                                "fontSize": 9.5,
                                "fontWeight": "w400",
                                "backgroundAlpha": 0.08,
                                "paddingHorizontal": 7,
                                "paddingVertical": 3,
                            }
                        ],
                    },
                    {
                        "type": "toggle",
                        "id": "hideGrades",
                        "label": "隐藏成绩",
                        "altLabel": "显示成绩",
                        "iconOnly": True,
                    },
                ],
                gap=8,
                flex=[0, 0, 0],
            ),
            {
                "type": "when",
                "toggle": "hideGrades",
                "equals": False,
                "children": [main_row],
            },
            {
                "type": "when",
                "toggle": "hideGrades",
                "equals": True,
                "children": [
                    {
                        "type": "padding",
                        "top": 18,
                        "bottom": 18,
                        "left": 0,
                        "right": 0,
                        "children": [
                            _text("绩点、均分和成绩已隐藏", "body", "heroSecondary", align="center")
                        ],
                    }
                ],
            },
            {
                "type": "when",
                "var": "hasPlan",
                "varEquals": True,
                "children": [credit_strip],
            },
        ],
    }


def _trend_item() -> dict:
    return {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [1, 0],
        "children": [
            {
                "type": "column",
                "gap": 2,
                "children": [
                    {"type": "styledText", "value": "{{semesterId}}", "style": "label", "maxLines": 1},
                    {
                        "type": "styledText",
                        "value": "{{count}} 门 · {{creditText}} 学分 · 加权均分 {{weightedAverageText}}",
                        "style": "caption",
                        "color": "muted",
                        "maxLines": 1,
                    },
                ],
            },
            {
                "type": "styledText",
                "value": "{{gpaText}}",
                "style": "body",
                "color": "accent",
                "align": "end",
                "maxLines": 1,
                "fontSize": 14,
            },
        ],
    }


def _fix_analytics_trend(page: dict) -> None:
    for node in _iter_nodes(page):
        if isinstance(node, dict) and node.get("type") == "collection" and node.get("id") == "trendList":
            node["item"] = _trend_item()
            node["itemBottomPadding"] = 2
            return
    raise SystemExit("trendList not found")


def _grade_item(original: dict) -> dict:
    item = copy.deepcopy(original)
    for node in _iter_nodes(item):
        if isinstance(node, dict) and node.get("type") == "tag" and node.get("label") == {"field": "retakeTag57"}:
            node["tone"] = "warning"
        if isinstance(node, dict) and node.get("type") == "row" and node.get("flex") == [7, 3]:
            node["flex"] = [1, 0]
        if isinstance(node, dict) and node.get("type") == "row" and node.get("alignment") == "end" and node.get("flex") == [3, 1]:
            # score row trailing: scoreDisplay + tiny 分 natural width
            node["flex"] = [0, 0]
    return item


def _build_grade_list(collection_orig: dict) -> list:
    template_item = _grade_item(collection_orig.get("item", {}))
    sorts = copy.deepcopy(collection_orig.get("sorts", []))
    base_collection = {
        "type": "collection",
        "id": "gradesList",
        "bind": "gradeFilteredRows",
        "titleField": "courseName",
        "searchHint": "搜索课程",
        "emptyText": "这个学期暂无成绩",
        "emptyVariants": [
            {"var": "gradeQuery", "nonEmpty": True, "text": "没有匹配「{{query}}」的课程"},
            {"var": "gradeOnlyFailed", "equals": True, "text": "没有不及格记录"},
        ],
        "localFilterSort": False,
        "searchAction": "setGradeFilters",
        "searchVar": "gradeQuery",
        "debounceMs": 250,
        "searchHeight": 34,
        "searchRadius": 9,
        "sortAction": "setGradeFilters",
        "sortVar": "gradeSort",
        "sortDefaultValue": "",
        "itemBottomPadding": 8,
        "sortDefaultLabel": "默认顺序",
        "sortInactiveText": "排序",
        "sortTooltip": "排序方式",
        "sortShowCheck": True,
        "sortAccentActive": True,
        "sortMenuIcon": "swapVert",
        "sortItemHeight": 40,
        "hideSortMenu": True,
        "sorts": sorts,
        "searchTrailing": [
            {
                "type": "select",
                "label": "课程类型",
                "compact": True,
                "options": ["全部", "必修", "限选", "任选", "体育"],
                "valueField": "value",
                "labelField": "label",
                "selected": "gradeType",
                "action": "setGradeFilters",
                "seedField": "gradeType",
            },
            {
                "type": "toggle",
                "id": "gradeOnlyFailed",
                "label": "只看不及格",
                "altLabel": "显示全部",
                "valueVar": "gradeOnlyFailed",
                "action": "setGradeFilters",
                "icon": "errorOutline",
            },
        ],
        "item": template_item,
    }
    return [
        {
            "type": "collapsible",
            "title": "成绩明细",
            "subtitle": "{{gradeDetailCountText}}",
            "initiallyExpanded": True,
            "flat": True,
            "countFrom": "gradesList",
            "collectionSortFor": "gradesList",
            "children": [base_collection],
        },
        {
            "type": "when",
            "toggle": "hideGrades",
            "equals": True,
            "children": [
                {
                    "type": "collapsible",
                    "title": "成绩明细",
                    "subtitle": "已隐藏",
                    "initiallyExpanded": True,
                    "flat": True,
                    "children": [
                        {
                            "type": "padding",
                            "top": 12,
                            "bottom": 12,
                            "left": 0,
                            "right": 0,
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": "成绩明细已隐藏",
                                    "style": "caption",
                                    "color": "muted",
                                    "align": "center",
                                }
                            ],
                        }
                    ],
                }
            ],
        },
    ]


def _patch_grade_segment(page: dict) -> None:
    root_children = page["root"]["children"]
    grade_when = root_children[1]
    if grade_when.get("segment") != "gradesSegment" or grade_when.get("equals") != 0:
        raise SystemExit("academics root.children[1] is not grade segment")
    non_empty_gate = [
        c for c in grade_when["children"]
        if isinstance(c, dict) and c.get("var") == "gradeCount" and c.get("varNotEquals") == 0
    ][0]
    non_empty_children = non_empty_gate["children"]
    # Existing non_empty_children: [heroPanel, analyticsWhen, detailWhen, hiddenDetailWhen]
    hero_orig = non_empty_children[0]
    analytics_when = non_empty_children[1]
    detail_when = non_empty_children[2]
    # Find original gradesList item inside detail_when for reuse.
    found_coll = []
    for n in _iter_nodes(detail_when):
        if isinstance(n, dict) and n.get("type") == "collection" and n.get("id") == "gradesList":
            found_coll.append(n)
    if not found_coll:
        raise SystemExit("gradesList not found")

    hero_new = _hero_panel()
    # Preserve top-row spacing tweak from v5.1.1: row.flex [1,0] on semester select vs badges+eye
    top_row = hero_new["children"][0]
    right_group = {
        "type": "row",
        "alignment": "center",
        "gap": 8,
        "flex": [0, 0],
        "children": [top_row["children"][1], top_row["children"][2]],
    }
    top_row["children"] = [top_row["children"][0], right_group]
    top_row["flex"] = [1, 0]

    grade_blocks = [
        hero_new,
        analytics_when,
        {
            "type": "when",
            "toggle": "hideGrades",
            "equals": False,
            "children": _build_grade_list(found_coll[0]),
        },
        {
            "type": "when",
            "toggle": "hideGrades",
            "equals": True,
            "children": [
                {
                    "type": "collapsible",
                    "title": "成绩明细",
                    "subtitle": "已隐藏",
                    "initiallyExpanded": True,
                    "flat": True,
                    "children": [
                        {
                            "type": "padding",
                            "top": 18,
                            "bottom": 18,
                            "left": 0,
                            "right": 0,
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": "成绩明细已隐藏",
                                    "style": "caption",
                                    "color": "muted",
                                    "align": "center",
                                }
                            ],
                        }
                    ],
                }
            ],
        },
    ]
    non_empty_gate["children"] = grade_blocks
    _fix_analytics_trend(page)


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or not isinstance(document.get("pages"), dict):
        raise SystemExit("views.json root malformed")
    v75 = _load("patch_v2_0_1_75_views_81", "patch_v2_0_1_75_views.py")
    v76 = _load("patch_v2_0_1_76_views_81", "patch_v2_0_1_76_views.py")
    summary75 = v75.apply(document)
    summary76 = v76.apply(document)
    page = document["pages"]["academics"]
    _patch_grade_segment(page)
    return {
        "merged75": summary75["examBinds"],
        "merged76Pages": summary76["pages"],
        "gradeCompactSelect": True,
        "singleGradesList": True,
        "protocol": "1.19.0",
    }
