#!/usr/bin/env python3
"""0.1.76 视图补丁：学分进度与培养方案视觉/密度/组件层级对齐（协议 1.16.0）。

只修改 ``pages.credit`` 与 ``pages.plan``；保留 .74/.75 的 ``pages.academics``
与全部其它页面原样。
"""
from __future__ import annotations

def _text(value, style: str = "body", color: str = "default", *, size=None, align="start", max_lines=None, fixed=False) -> dict:
    node: dict = {"type": "styledText", "value": value, "style": style, "align": align}
    if color != "default":
        node["color"] = color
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
        padded = list(flex) + [0] * max(0, len(children) - len(flex))
        node["flex"] = padded[: len(children)]
    if fixed:
        node["disableTextScaling"] = True
    return node


def _col(children: list, *, gap=4) -> dict:
    return {"type": "column", "gap": gap, "children": children}


def _dot(tone: str, size: float = 8) -> dict:
    return {
        "type": "styledText",
        "value": "●",
        "style": "micro",
        "color": tone,
        "fontSize": size,
    }


def _panel(children: list, *, tone="surface", radius=16, padding=14, gap=8, gradient=False) -> dict:
    node: dict = {
        "type": "panel", "tone": tone, "radius": radius, "padding": padding,
        "gap": gap, "children": children,
    }
    if gradient:
        node["gradient"] = True
    return node


def _spacer(height: float) -> dict:
    return {"type": "spacer", "height": height}


def _credit_empty() -> dict:
    # 基准：无外层卡片，居中 school 图标 + 标题 + 说明（credit_page.dart:91-115）
    return {
        "type": "when",
        "var": "hasPlan",
        "varEquals": False,
        "children": [
            {
                "type": "padding",
                "left": 16, "right": 16, "top": 64, "bottom": 32,
                "children": [
                    _col([
                        _row([{"type": "icon", "name": "school", "size": 40, "tone": "muted"}], gap=0, flex=[1]),
                        _text("还没有培养方案数据", "title", "default", size=16, align="center"),
                        _text(
                            "在教务系统同步一次后，这里会显示培养方案的全部课程、\n已修学分与还差多少。",
                            "caption", "muted", align="center",
                        ),
                    ], gap=12),
                ],
            },
        ],
    }


def _overview_panel() -> dict:
    main_row = _row([
        _row([
            _text("{{creditPlanEarnedText}}", "headline", "accent", size=30, fixed=True),
            _text("/ {{creditRequiredTotalText}}", "caption", "muted", size=13, fixed=True),
        ], gap=4, flex=[0, 0], align="end"),
        _text("{{creditRatioText}}", "subtitle", "accent", size=17, align="end", fixed=True),
    ], gap=6, flex=[1, 0], align="end")
    return _panel(
        [
            main_row,
            _text("计划内已修 / 需修学分 · 累计已修 {{creditEarnedText}}", "caption", "muted", size=12),
            _spacer(3),
            {
                "type": "segmentBar",
                "height": 7,
                "items": [
                    {"value": {"field": "segRate76ReqEarned"}, "tone": "accent"},
                    {"value": {"field": "segRate76EleEarned"}, "tone": "success"},
                    {"value": {"field": "segRate76ElePending"}, "tone": "muted"},
                    {"value": {"field": "segRate76ReqPending"}, "tone": "muted"},
                ],
            },
            _row([
                _row([
                    _dot("accent", 9),
                    _text("必修 {{creditRequiredEarnedText}}/{{creditMandatoryTotalText}}", "caption", "muted", size=11),
                ], gap=4, flex=[0, 0]),
                _row([
                    _dot("success", 9),
                    _text("选修 {{creditElectiveEarnedText}}/{{creditElectiveTotalText}}", "caption", "muted", size=11),
                ], gap=4, flex=[0, 0]),
            ], gap=18, flex=[0, 0]),
            {"type": "divider", "thickness": 1},
            _row([
                _row([
                    _text("在修", "caption", "muted", size=10.5),
                    _text("{{creditOngoingText}}", "tileTitle", "success", size=12.5),
                ], gap=5, flex=[0, 0]),
                _row([
                    _text("还差", "caption", "muted", size=10.5),
                    _text("{{creditRemainingText}}", "tileTitle", "warning", size=12.5),
                ], gap=5, flex=[0, 0]),
            ], gap=24, flex=[0, 0]),
        ],
        tone="surface",
        radius=16,
        padding=14,
        gap=8,
    )


def _general_panel() -> dict:
    return _panel(
        [
            _row([
                _row([
                    {"type": "icon", "name": "school", "size": 17, "tone": "muted"},
                    _text("通识选修", "subtitle", "default", size=14),
                ], gap=7, flex=[0, 0]),
                _text("{{generalEarnedTotal}} / {{generalRequiredTotal}}", "subtitle", "default", size=14, align="end"),
            ], gap=8, flex=[1, 0]),
            {
                "type": "collection",
                "bind": "generalReqsView76",
                "id": "generalReqsList",
                "titleField": "name",
                "emptyText": "暂无通识要求",
                "hideWhenEmpty": True,
                "itemBottomPadding": 7,
                "listPaddingLeft": 0,
                "listPaddingTop": 4,
                "listPaddingRight": 0,
                "listPaddingBottom": 0,
                "item": _col([
                    _row([
                        _row([
                            {
                                "type": "tag",
                                "label": {"field": "dotPrefix"},
                                "tone": "success",
                                "toneField": "valueColor",
                                "radius": 0,
                                "fontSize": 7,
                                "backgroundAlpha": 0,
                                "paddingHorizontal": 0,
                                "paddingVertical": 0,
                            },
                            _text({"field": "name"}, "caption", "default", size=12.5, max_lines=1),
                        ], gap=7, flex=[0, 1]),
                        _text({"field": "ratioLabel"}, "caption", "default", size=12.5, align="end", max_lines=1),
                    ], gap=8, flex=[4, 2]),
                    {
                        "type": "when",
                        "var": "evidenceText",
                        "varNotEquals": "",
                        "children": [
                            _text({"field": "evidenceText"}, "micro", "muted", size=10.5, max_lines=1),
                        ],
                    },
                ], gap=2),
            },
            {
                "type": "when",
                "var": "generalAllSatisfied",
                "varEquals": True,
                "children": [_text("通识选修学分已修满", "caption", "success", size=11.5)],
            },
            {
                "type": "when",
                "var": "generalAllSatisfied",
                "varNotEquals": True,
                "children": [_text(
                    "距毕业还差 {{generalRemaining}} 学分通识选修。教务系统不返回通识课分类，这里按课程名关键词认定；若与实际不符，把课程名反馈给开发者补规则。",
                    "caption", "muted", size=11,
                )],
            },
        ],
        tone="surface",
        radius=16,
        padding=14,
        gap=8,
    )


def _requirements_panel() -> dict:
    # 外层卡直接放 Row 行，不再嵌套每行一张小 panel（消除 .74 行内灰卡叠加与换行）
    return _panel(
        [
            _row([
                {"type": "icon", "name": "menuBook", "size": 17, "tone": "accent"},
                _text("教务培养方案要求", "subtitle", "default", size=14),
            ], gap=8, flex=[0, 1]),
            _text("按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。", "caption", "muted", size=10.5),
            {
                "type": "collection",
                "id": "planRequirementsList",
                "bind": "planRequirementsView76",
                "titleField": "name",
                "emptyText": "暂无教务培养方案要求",
                "hideWhenEmpty": True,
                "itemBottomPadding": 10,
                "listPaddingLeft": 0,
                "listPaddingTop": 4,
                "listPaddingRight": 0,
                "listPaddingBottom": 0,
                "item": _row([
                    _text({"field": "name"}, "body", "default", size=12, max_lines=1),
                    {
                        "type": "when",
                        "var": "status48",
                        "varEquals": "satisfied",
                        "children": [_text("已满足", "caption", "success", size=10.5, align="end", max_lines=1)],
                    },
                    {
                        "type": "when",
                        "var": "status48",
                        "varEquals": "unverified",
                        "children": [_text("待教务核实", "caption", "muted", size=10.5, align="end", max_lines=1)],
                    },
                    {
                        "type": "when",
                        "var": "status48",
                        "varEquals": "progress",
                        "children": [_text({"field": "progressLabel"}, "caption", "muted", size=10.5, align="end", max_lines=1)],
                    },
                ], gap=8, flex=[1, 0]),
            },
        ],
        tone="surface",
        radius=14,
        padding=14,
        gap=6,
    )


def _stale_hint() -> dict:
    return {
        "type": "when",
        "var": "creditStaleVisible",
        "varEquals": True,
        "children": [
            _panel(
                [
                    _row([
                        {"type": "icon", "name": "info", "size": 16, "tone": "warning"},
                        _text(
                            "有 {{creditStaleCount}} 门课没有建议学期。教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。",
                            "caption", "default", size=10.5,
                        ),
                    ], gap=8, flex=[0, 1], align="start"),
                ],
                tone="warning",
                radius=12,
                padding=11,
                gap=6,
            ),
        ],
    }


def _credit_collection() -> dict:
    return {
        "type": "groupedCollection",
        "id": "creditGroups",
        "bind": "creditCoursesView76",
        "dimensions": [
            {
                "label": "按性质",
                "field": "natureGroup",
                "order": ["必修", "限选", "任选", "其他"],
                "tones": {"必修": "accent", "限选": "success", "任选": "warning"},
            },
            {
                "label": "按状态",
                "field": "studyStatus",
                "order": ["已修", "在修", "未修"],
                "tones": {"已修": "accent", "在修": "success", "未修": "warning"},
            },
            {"label": "按学期", "field": "semesterGroup"},
        ],
        "defaultDimension": 0,
        "initialExpanded": ["未修"],
        "countTemplate": "{{count}} 门",
        "sumField": "credit",
        "sumTemplate": "{{sum}} 分",
        "sumDecimals": 1,
        "sumTrimZeros": False,
        "emptyText": "这个筛选下没有课程",
        "filterAllLabel": "全部",
        "showControls": True,
        "item": {
            "type": "padding",
            "left": 0, "top": 0, "right": 0, "bottom": 0,
            "children": [
                _panel(
                    [
                        _row([
                            _col([
                                {
                                    "type": "wrap",
                                    "spacing": 5,
                                    "runSpacing": 2,
                                    "children": [
                                        _text({"field": "courseName"}, "tileTitle", "default", size=12.5, max_lines=1),
                                        {
                                            "type": "tag",
                                            "label": {"field": "courseType"},
                                            "tone": "accent",
                                            "toneField": "courseTypeTone",
                                            "radius": 3,
                                            "fontSize": 8.5,
                                            "fontWeight": "w600",
                                            "backgroundAlpha": 0.13,
                                            "paddingHorizontal": 4,
                                            "paddingVertical": 1,
                                        },
                                        {
                                            "type": "when",
                                            "var": "statusTag",
                                            "varNotEquals": "",
                                            "children": [
                                                {
                                                    "type": "tag",
                                                    "label": {"field": "statusTag"},
                                                    "tone": "warning",
                                                    "radius": 3,
                                                    "fontSize": 8.5,
                                                    "fontWeight": "w600",
                                                    "backgroundAlpha": 0.13,
                                                    "paddingHorizontal": 4,
                                                    "paddingVertical": 1,
                                                },
                                            ],
                                        },
                                    ],
                                },
                                {
                                    "type": "when",
                                    "var": "planMetaLine",
                                    "varNotEquals": "",
                                    "children": [
                                        _text({"field": "planMetaLine"}, "micro", "muted", size=9.5, max_lines=1),
                                    ],
                                },
                            ], gap=2),
                            _row([
                                _text({"field": "creditFixed1"}, "tileTitle", "default", size=12.5, align="end", max_lines=1, fixed=True),
                                _row([
                                    {
                                        "type": "when",
                                        "var": "scoreText",
                                        "varNotEquals": "",
                                        "children": [
                                            {
                                                "type": "when",
                                                "var": "studyStatus",
                                                "varEquals": "已修",
                                                "children": [
                                                    _text({"field": "scoreText"}, "micro", "muted", size=10, align="end", max_lines=1, fixed=True),
                                                ],
                                            },
                                        ],
                                    },
                                ], gap=0, flex=[0]),
                            ], gap=5, flex=[0, 0]),
                        ], gap=8, flex=[1, 0]),
                    ],
                    tone="card",
                    radius=9,
                    padding=9,
                    gap=2,
                ),
            ],
        },
    }


def _patch_credit(page: dict) -> None:
    root = page["root"]
    root["gap"] = 10
    loaded_children = [
        _stale_hint(),
        _overview_panel(),
        _general_panel(),
    ]
    # 要求卡：有数据时与上方通识卡保持 10dp 间距，与筛选分段保持 16dp 间距
    req_gate = {
        "type": "when",
        "var": "planRequirementActiveCount",
        "varNotEquals": 0,
        "children": [_requirements_panel()],
    }
    loaded_children.append({
        "type": "column",
        "gap": 16,
        "children": [
            req_gate,
            _credit_collection(),
        ],
    })
    root["children"] = [
        _credit_empty(),
        {
            "type": "when",
            "var": "hasPlan",
            "varEquals": True,
            "children": [
                {
                    "type": "column",
                    "gap": 12,
                    "children": loaded_children,
                },
            ],
        },
    ]
    page["listPadding"] = {
        "left": 16, "top": 8, "right": 16, "bottom": 24, "bottomNav": False,
    }


def _plan_empty() -> dict:
    # 基准：无外层卡、居中大 PDF 图标 + issue/默认标题 + 原文说明 + 实心主按钮
    return {
        "type": "when",
        "var": "planPdfHasAny",
        "varEquals": False,
        "children": [
            {
                "type": "padding",
                "left": 12, "right": 12, "top": 64, "bottom": 24,
                "children": [
                    _col([
                        _row([{"type": "icon", "name": "description", "size": 40, "tone": "muted"}], gap=0, flex=[1]),
                        {
                            "type": "when",
                            "var": "planIssueText",
                            "varNotEquals": "",
                            "children": [_text("{{planIssueText}}", "title", "default", align="center")],
                        },
                        {
                            "type": "when",
                            "var": "planIssueText",
                            "varEquals": "",
                            "children": [_text("尚未获取培养方案 PDF", "title", "default", align="center")],
                        },
                        _text(
                            "登录后执行全量同步，应用会自动从教务系统下载并解析你的培养方案。",
                            "body", "muted", align="center",
                        ),
                        _row([
                            {
                                "type": "button",
                                "label": "前往账号与同步",
                                "action": "openSources",
                                "tone": "accent",
                            },
                        ], flex=[1], gap=0),
                    ], gap=12),
                ],
            },
        ],
    }


def _plan_header() -> dict:
    def branch(college: bool, version: bool, label: str) -> dict:
        node: dict = _text(label, "caption", "muted")
        for var, present in reversed((("planCollege72", college), ("planVersion72", version))):
            node = {
                "type": "when",
                "var": var,
                ("varNotEquals" if present else "varEquals"): "",
                "children": [node],
            }
        return node

    meta_line = _col([
        branch(True, True, "{{planCollege72}} · {{planVersion72}} 版"),
        branch(True, False, "{{planCollege72}}"),
        branch(False, True, "{{planVersion72}} 版"),
    ], gap=0)

    def stat(label: str, value: str) -> dict:
        return _col([
            _text(label, "caption", "muted"),
            _text(value, "title", "default", size=18),
        ], gap=2)

    return _panel(
        [
            _text("{{planMajorText}}", "title"),
            _text("教务系统 PDF · {{planFetchedAtText72}}", "caption", "muted"),
            _text("仅列出成功识别的课程，完整要求以教务原文为准。", "caption", "muted"),
            meta_line,
            _spacer(4),
            _row([
                stat("课程记录", "{{planCourseRowCount}} 条"),
                stat("总学分", "{{planTotalCreditsText}}"),
            ], gap=24, flex=[0, 0], align="start"),
        ],
        tone="surface",
        radius=16,
        padding=16,
        gap=5,
    )


def _plan_collection() -> dict:
    titles = [f"第 {i} 学期" for i in range(1, 13)]
    return {
        "type": "groupedCollection",
        "id": "planSemesterGroups76",
        "bind": "planSemesterCourses76",
        "dimensions": [
            {
                "label": "按学期",
                "field": "semesterGroup76",
                "order": titles,
                "tones": {"其他学期": "neutral"},
            },
        ],
        "defaultDimension": 0,
        "initialExpanded": titles,
        "countTemplate": "{{count}} 门",
        "sumField": "creditSum",
        "sumTemplate": "{{sum}} 学分",
        "sumDecimals": 1,
        "sumTrimZeros": True,
        "summaryTemplate": "{{count}} 条 · {{sum}} 学分",
        "emptyText": "这份方案没解析出学期信息",
        "filterAllLabel": "全部",
        "showControls": False,
        "item": _row([
            _col([
                _text({"field": "courseName"}, "body", "default", size=13, max_lines=2),
                {
                    "type": "when",
                    "var": "groupCount",
                    "varNotEquals": 1,
                    "children": [
                        _text("原表 {{groupCount}} 条 · {{detailText}}", "caption", "muted", size=11),
                    ],
                },
            ], gap=3),
            {
                "type": "when",
                "var": "groupCount",
                "varEquals": 1,
                "children": [
                    _text({"field": "creditText"}, "caption", "muted", size=12, align="end", max_lines=1, fixed=True),
                ],
            },
            {
                "type": "when",
                "var": "groupCount",
                "varNotEquals": 1,
                "children": [
                    _text("待核对", "caption", "accent", size=12, align="end", max_lines=1, fixed=True),
                ],
            },
        ], gap=8, flex=[1, 0, 0], align="start"),
    }


def _patch_plan(page: dict) -> None:
    children = page["root"]["children"]
    new_root_children: list = [_plan_empty()]
    loaded_inner: list = [_plan_header(), _spacer(4), _plan_collection()]
    for node in children[2:]:
        loaded_inner.append(node)
    new_root_children.append({
        "type": "when",
        "var": "planPdfHasAny",
        "varEquals": True,
        "children": [
            _col(loaded_inner, gap=12),
        ],
    })
    page["root"]["gap"] = 12
    page["root"]["children"] = new_root_children
    page["listPadding"] = {
        "left": 16, "top": 8, "right": 16, "bottom": 12, "bottomNav": True,
    }


def apply(document: dict) -> dict:
    pages = document.get("pages")
    if not isinstance(pages, dict) or "credit" not in pages or "plan" not in pages:
        raise SystemExit("views.json 缺少 credit 或 plan 页面")
    _patch_credit(pages["credit"])
    _patch_plan(pages["plan"])
    return {
        "pages": ["credit", "plan"],
        "planCollection": "planSemesterGroups76",
        "creditOverviewTone": "surface",
        "requirementItemWrapper": "row",
    }
