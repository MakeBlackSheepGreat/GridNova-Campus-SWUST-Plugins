#!/usr/bin/env python3
"""0.1.90 成绩顶部卡片对齐 v5.1.1 视图补丁。

基准来源：tag `v5.1.1`（commit `3e6b679`）`lib/ui/grades_page.dart` 的
`_StatsCard` / `_Metric` / `_ScopeSelector` / `_CreditBar` 源码与合成数据基准
截图 `build/emulator-smoke/v511-grades-data.png`。

仅改 `pages.academics` 的成绩统计卡与「成绩分析 / 试算」排序：
- 顶部行：`select.maxWidth` 从固定 230 放宽到 400，让胶囊在 360dp 以上机型的
  `flex: [1, 0]` 剩余槽位内按内容取宽（长学期名完整单行），右侧「累计」徽标
  与 `iconOnly` 眼睛开关仍固定在右端；
- 指标区恢复 5.1.1 主从层级：左列 36px GPA + `/ 5.0`（下方「平均学分绩点」
  10.5px），`1px` 竖线（高 32、hero alpha 0.14），右列依次「必修绩点」
  （`statsRequiredCredit > 0` 时显示）与「加权平均分」，每行 10.5px 标签在左、
  14px w600 数值在右（标签自适应压缩单行省略，数值不被挤换行）；
- 学分进度胶囊内边距与行间距收紧到基准的 9/10 与 7，图标用现有
  `menuBook`（宿主图标白名单不含 donut），文案与数值口径不变；
- 保留基准顺序「统计卡 -> 成绩分析（折叠） -> 预计成绩与目标绩点试算 -> 成绩明细」，不动 flows 与分析/试算动作。
"""

from __future__ import annotations

import copy

PAGE_ID = "academics"


def _text(
    value: object,
    color: str,
    size: float,
    style: str = "tiny",
    align: str = "start",
) -> dict:
    return {
        "type": "styledText",
        "value": value,
        "style": style,
        "color": color,
        "align": align,
        "fontSize": size,
        "maxLines": 1,
        "disableTextScaling": True,
    }


def _row(children: list, *, gap: float = 6, flex: list | None = None, align: str = "center") -> dict:
    node: dict = {
        "type": "row",
        "alignment": align,
        "gap": gap,
        "disableTextScaling": True,
        "children": children,
    }
    if flex is not None:
        node["flex"] = flex
    return node


def _secondary(label: str, value: object) -> dict:
    return _row(
        [
            _text(label, "heroTertiary", 10.5),
            {
                **_text(value, "hero", 14, "label"),
            },
        ],
        gap=6,
        flex=[0, 0],
        align="center",
    )


def _metric_row() -> dict:
    main_value_row = _row(
        [
            _text("{{statsGpaText}}", "hero", 36, "headline"),
            {
                "type": "padding",
                "left": 0,
                "right": 0,
                "top": 0,
                "bottom": 4,
                "children": [_text("/ 5.0", "heroTertiary", 11, "tiny")],
            },
        ],
        gap=4,
        flex=[0, 0],
        align="end",
    )
    main_col = {
        "type": "column",
        "align": "start",
        "gap": 7,
        "children": [main_value_row, _text("平均学分绩点", "heroTertiary", 10.5)],
    }
    divider = {
        "type": "divider",
        "orientation": "vertical",
        "thickness": 1,
        "height": 32,
        "tone": "hero",
        "alpha": 0.14,
    }
    right_col = {
        "type": "column",
        "align": "start",
        "gap": 7,
        "children": [
            {
                "type": "when",
                "var": "statsRequiredCredit",
                "varNotEquals": 0,
                "children": [_secondary("必修绩点", {"field": "statsRequiredGpaText"})],
            },
            _secondary("加权平均分", {"field": "w62WeightedText"}),
        ],
    }
    return {
        "type": "row",
        "alignment": "end",
        "gap": 16,
        "disableTextScaling": True,
        "flex": [0, 0, 1],
        "children": [
            main_col,
            divider,
            right_col,
        ],
    }


def _credit_strip() -> dict:
    left = _row(
        [
            {"type": "icon", "name": "menuBook", "size": 13, "tone": "heroSecondary"},
            _text("学分进度", "heroSecondary", 11),
            _text("{{creditRatioPercentPlan}}%", "heroSecondary", 10.5),
        ],
        gap=6,
        flex=[0, 0, 0],
    )
    right_items = [
        _text("{{creditPlanEarnedText}} / {{creditRequiredTotalText}}", "hero", 11.5),
        _text("查看", "heroSecondary", 10.5),
        {"type": "icon", "name": "chevronRight", "size": 15, "tone": "heroSecondary"},
    ]
    return {
        "type": "panel",
        "tone": "hero",
        "radius": 11,
        "padding": 9,
        "paddingLeft": 12,
        "gap": 7,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 6,
                "disableTextScaling": True,
                "flex": [0, 1],
                "children": [
                    left,
                    {
                        "type": "column",
                        "align": "end",
                        "gap": 0,
                        "children": [_row(right_items, gap=4, flex=[0, 0, 0])],
                    },
                ],
            },
            {"type": "progress", "value": {"field": "creditRatio"}, "height": 5, "tone": "hero"},
        ],
    }


def _build_hero_panel(existing: dict) -> dict:
    children = existing["children"]
    top_row = children[0]
    if top_row.get("type") != "row" or top_row.get("flex") != [1, 0]:
        raise SystemExit("成绩卡首行 flex 契约异常，期望 [1, 0]")
    select_row = top_row["children"][0]
    if select_row.get("type") != "select" or select_row.get("bind") != "gradeSemesterOptions":
        raise SystemExit("成绩卡首行第一槽不是学期下拉")
    select = dict(select_row)
    if select.get("maxWidth") == 400:
        raise SystemExit("成绩学期下拉已应用 0.1.90 补丁，拒绝重复应用")
    select["maxWidth"] = 400

    # 累计徽标和眼睛开关原样继承，只保留节点形状校验。
    trailing = top_row["children"][1]
    new_top_row = _row([select, trailing], gap=8, flex=[1, 0], align="center")

    credit_when = children[3]
    if credit_when.get("type") != "when" or credit_when.get("var") != "hasPlan":
        raise SystemExit("第 4 块应为 hasPlan 学分进度 when")
    credit_tap = copy.deepcopy(credit_when["children"][0])
    if credit_tap.get("type") != "tap" or credit_tap.get("action") != "openCredit":
        raise SystemExit("学分进度 tap/action 契约异常")
    credit_tap["children"] = [_credit_strip()]

    return {
        "type": "panel",
        "tone": "hero",
        "gradient": True,
        "radius": 18,
        "padding": 12,
        "paddingLeft": 16,
        "gap": 12,
        "children": [
            new_top_row,
            {
                "type": "when",
                "toggle": "hideGrades",
                "equals": False,
                "children": [_metric_row()],
            },
            children[2],
            {
                "type": "when",
                "var": "hasPlan",
                "varEquals": True,
                "children": [credit_tap],
            },
        ],
    }


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict) or not isinstance(pages.get(PAGE_ID), dict):
        raise SystemExit("views.json 缺少 pages.academics")
    root_children = pages[PAGE_ID]["root"]["children"]
    grade_seg = next(
        (
            child for child in root_children
            if child.get("type") == "when" and child.get("segment") == "gradesSegment" and child.get("equals") == 0
        ),
        None,
    )
    if grade_seg is None:
        raise SystemExit("未找到成绩分段 when 节点")
    populated = next(
        (
            child for child in grade_seg["children"]
            if child.get("type") == "when"
            and child.get("var") == "gradeCount"
            and child.get("varNotEquals") == 0
        ),
        None,
    )
    if populated is None or len(populated.get("children", [])) < 4:
        raise SystemExit("成绩有数据分支 children 结构异常")
    items = populated["children"]
    items[0] = _build_hero_panel(items[0])

    return "academics stats card v5.1.1 hierarchy + maxWidth=400 + credit strip compact"
