#!/usr/bin/env python3
"""0.1.74 视图补丁：成绩卡信息层级与筛选控件分行（协议 1.15）。

只修改 ``pages.academics`` 的成绩分段：

* 统计卡顶部按基准恢复单行：学期下拉吃掉剩余宽度（去掉浮动标签），
  「累计」徽标与眼睛按钮用协议 1.15 的 `row.flex=0` 自然宽排在右侧；
* 主指标改回基准比例：平均学分绩点占左侧大区（36px + ``/ 5.0``），
  竖线之后右侧竖排「必修绩点」「加权平均分」，两处均 14px，关闭字号缩放；
* 学分进度压回单行紧凑条：「学分进度 + 百分比」在左，
  「已修 / 需修 + 查看 + chevron」在右，进度条在下方；
* 成绩明细的三个筛选分片（查询/非查询/不及格分支）把「课程类型」放剩余宽度、
  「只看不及格」按自然宽排在同一行，中文标签不再被等分挤成两行。
"""
from __future__ import annotations

PAGE_ID = "academics"


def _has_select(node: object, selected: str) -> bool:
    if isinstance(node, dict):
        if node.get("type") == "select" and node.get("selected") == selected:
            return True
        return any(_has_select(value, selected) for value in node.values())
    if isinstance(node, list):
        return any(_has_select(value, selected) for value in node)
    return False


def _hero_panel() -> dict:
    return {
        "type": "panel",
        "tone": "hero",
        "gradient": True,
        "radius": 18,
        "padding": 12,
        "paddingLeft": 16,
        "gap": 10,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 6,
                "flex": [1, 0],
                "children": [
                    {
                        "type": "select",
                        "bind": "gradeSemesterOptions",
                        "valueField": "value",
                        "labelField": "label",
                        "selected": "gradeSemesterScope",
                        "action": "setGradeSemester",
                        "seedField": "gradeSemesterScope",
                    },
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 6,
                        "flex": [0, 0],
                        "children": [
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
                    },
                ],
            },
            {
                "type": "when",
                "toggle": "hideGrades",
                "equals": False,
                "children": [_metric_row()],
            },
            {
                "type": "when",
                "toggle": "hideGrades",
                "equals": True,
                "children": [
                    {
                        "type": "padding",
                        "top": 8,
                        "bottom": 8,
                        "left": 0,
                        "right": 0,
                        "children": [
                            {
                                "type": "styledText",
                                "value": "绩点、均分和成绩已隐藏",
                                "style": "body",
                                "color": "heroSecondary",
                                "align": "center",
                                "maxLines": 1,
                            }
                        ],
                    }
                ],
            },
            {
                "type": "when",
                "var": "hasPlan",
                "varEquals": True,
                "children": [
                    {
                        "type": "tap",
                        "action": "openCredit",
                        "radius": 11,
                        "children": [_credit_strip()],
                    }
                ],
            },
        ],
    }


def _metric_row() -> dict:
    def text(value, color: str, size: float, style: str = "tiny") -> dict:
        return {
            "type": "styledText",
            "value": value,
            "style": style,
            "color": color,
            "align": "start",
            "maxLines": 1,
            "fontSize": size,
        }

    def secondary(label: str, value) -> dict:
        return {
            "type": "row",
            "alignment": "center",
            "gap": 6,
            "flex": [0, 1],
            "disableTextScaling": True,
            "children": [
                text(label, "heroTertiary", 10.5),
                {
                    **text(value, "hero", 14, "label"),
                    "value": value,
                },
            ],
        }

    return {
        "type": "row",
        "alignment": "end",
        "gap": 14,
        "disableTextScaling": True,
        "flex": [6, 1, 5],
        "children": [
            {
                "type": "column",
                "gap": 7,
                "children": [
                    {
                        "type": "row",
                        "alignment": "end",
                        "gap": 4,
                        "disableTextScaling": True,
                        "flex": [8, 3],
                        "children": [
                            text("{{statsGpaText}}", "hero", 36, "headline"),
                            text("/ 5.0", "heroTertiary", 11),
                        ],
                    },
                    text("平均学分绩点", "heroTertiary", 10.5),
                ],
            },
            {
                "type": "divider",
                "orientation": "vertical",
                "thickness": 1,
                "height": 32,
                "tone": "hero",
                "alpha": 0.14,
            },
            {
                "type": "column",
                "gap": 7,
                "children": [
                    {
                        "type": "when",
                        "var": "statsRequiredCredit",
                        "varNotEquals": 0,
                        "children": [secondary("必修绩点", {"field": "statsRequiredGpaText"})],
                    },
                    secondary("加权平均分", {"field": "statsWeightedText"}),
                ],
            },
        ],
    }


def _credit_strip() -> dict:
    def tiny(value, color: str, size: float) -> dict:
        return {
            "type": "styledText",
            "value": value,
            "style": "tiny",
            "color": color,
            "align": "start",
            "maxLines": 1,
            "fontSize": size,
        }

    return {
        "type": "panel",
        "tone": "hero",
        "radius": 11,
        "padding": 10,
        "paddingLeft": 12,
        "gap": 6,
        "children": [
            {
                "type": "column",
                "gap": 5,
                "children": [
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 6,
                        "disableTextScaling": True,
                        "flex": [5, 5],
                        "children": [
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 6,
                                "disableTextScaling": True,
                                "flex": [0, 0, 0],
                                "children": [
                                    {
                                        "type": "icon",
                                        "name": "menuBook",
                                        "size": 13,
                                        "tone": "heroSecondary",
                                    },
                                    tiny("学分进度", "heroSecondary", 11),
                                    tiny("{{creditRatioPercent}}%", "heroSecondary", 10.5),
                                ],
                            },
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 4,
                                "disableTextScaling": True,
                                "flex": [0, 0, 0],
                                "children": [
                                    tiny(
                                        "{{creditPlanEarnedText}} / {{creditRequiredTotalText}}",
                                        "hero",
                                        11.5,
                                    ),
                                    tiny("查看", "heroSecondary", 10.5),
                                    {
                                        "type": "icon",
                                        "name": "chevronRight",
                                        "size": 15,
                                        "tone": "heroSecondary",
                                    },
                                ],
                            },
                        ],
                    },
                    {
                        "type": "progress",
                        "value": {"field": "creditRatio"},
                        "height": 5,
                        "tone": "hero",
                    },
                ],
            }
        ],
    }


def _filter_row() -> dict:
    return {
        "type": "padding",
        "top": 10,
        "left": 0,
        "right": 0,
        "bottom": 0,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [1, 0],
                "children": [
                    {
                        "type": "select",
                        "label": "课程类型",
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
                    },
                ],
            }
        ],
    }


def _is_grade_row(node: dict) -> bool:
    """成绩行：左侧课程列 + 右侧「分数 + 分」两列，比例 [4,1]。"""
    if node.get("type") != "row" or node.get("flex") != [4, 1]:
        return False
    children = node.get("children")
    if not isinstance(children, list) or len(children) != 2:
        return False
    right = children[1]
    if not isinstance(right, dict) or right.get("type") != "row":
        return False
    right_children = right.get("children")
    if not isinstance(right_children, list) or not right_children:
        return False
    first = right_children[0]
    return isinstance(first, dict) and first.get("value") == {"field": "scoreDisplay"}


def _rewrite(node: object, counters: dict) -> object:
    if isinstance(node, list):
        return [_rewrite(item, counters) for item in node]
    if not isinstance(node, dict):
        return node
    if _is_grade_row(node):
        counters["scoreRow"] += 1
        rewritten = {key: _rewrite(value, counters) for key, value in node.items()}
        rewritten["flex"] = [7, 3]
        return rewritten
    if (
        node.get("type") == "panel"
        and node.get("tone") == "hero"
        and node.get("gradient") is True
        and _has_select(node, "gradeSemesterScope")
    ):
        counters["hero"] += 1
        return _hero_panel()
    if node.get("type") == "collection" and node.get("bind") == "gradeFilteredRows":
        counters["collection"] += 1
        rewritten = {key: _rewrite(value, counters) for key, value in node.items()}
        rewritten["header"] = [_filter_row()]
        return rewritten
    return {key: _rewrite(value, counters) for key, value in node.items()}


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or not isinstance(document.get("pages"), dict):
        raise SystemExit("views.json 根节点结构异常")
    page = document["pages"].get(PAGE_ID)
    if not isinstance(page, dict) or not isinstance(page.get("root"), dict):
        raise SystemExit("缺少 pages.academics.root")
    counters = {"hero": 0, "collection": 0, "scoreRow": 0}
    page["root"] = _rewrite(page["root"], counters)
    if counters["hero"] != 1:
        raise SystemExit(f"成绩统计卡应命中 1 次，实际 {counters['hero']}")
    if counters["collection"] != 3:
        raise SystemExit(f"成绩明细分片应为 3 处，实际 {counters['collection']}")
    if counters["scoreRow"] != 3:
        raise SystemExit(f"成绩行分数排版应命中 3 次，实际 {counters['scoreRow']}")
    return {
        "pageId": PAGE_ID,
        "heroCards": counters["hero"],
        "filterRows": counters["collection"],
        "scoreRows": counters["scoreRow"],
        "semesterSelectRow": "same-row-flex-0",
        "metricFlex": [6, 1, 5],
        "creditRowFlex": [5, 5],
    }
