#!/usr/bin/env python3
"""0.1.52 视图补丁：考试去空角标/独立地点行/紧凑行，学分页与培养方案紧凑布局。

由 ``build_v2_0_1_52.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_52_views.py --target <目录>

只修改 ``views.json`` 的 ``academics``、``credit``、``plan`` 三页，不修改
``flows.json``，其余页面保持基线原样；原地幂等。

字段契约（``build_v2_0_1_52.py`` 流程侧与宿主快照）：
- ``refreshAcademics`` 的 ``examOngoing``/``examUpcoming``/``examPending``/
  ``examFinished`` 行含 ``courseName``、``dateShort``（无日期为 ``""``）、
  ``weekdayName``、``weekText``、``startTime``、``timeRange``、``dayText``
  （待确认/已结束为 ``""``）、``examBatchText52``、``locationText52``、
  ``placeLineText52``、``dayTone52``、``startMark52``、``endMark52``（哨兵字符串）。
- ``refreshCredit`` emit ``planRequirementsView``（``status48`` 三态）与
  ``generalAllSatisfied``；快照 ``planCourses`` 行提供 ``courseType``、
  ``statusTag``、``scoreText``、``planMetaLine``（缺省均为 ``""``）。
- ``refreshPlanState`` 与 ``loadPlanPdf`` 的 ``planGroupedCourses`` 行含
  ``semesterTitle52``、``courseName52``、``creditText52``、``groupCount52``、
  ``courseDetailText52``、``courseDetailNoHoursText52``、``hasHours52``、
  ``needsReview52``、``reviewText52``；头卡标量 ``planIssueText``、
  ``planCollegeText``、``planVersionText`` 已由流程兜成非 null 字符串。

宿主渲染约束（已核对 ``lib/plugins/runtime/declarative_page.dart``）：
- ``badge`` 不做空 label 隐藏，必须用 ``when`` 包住 ``dayText`` 等守卫变量；
- ``Row`` 的非 ``icon`` 子节点一律包 ``Expanded``，``flex`` 长度必须等于
  ``children`` 长度且每项为 1..8 整数；
- ``groupedCollection`` 组头计数取合并后行数、学分固定 1 位小数且多分组时强制
  显示「全部学期」chip 行，因此方案课程列表改用平铺 ``collection``，避开这三项
  与 v5.1.1 不符的组头元素，同时保留 flow 排好的学期升序与同学期原表顺序。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

EXAM_COLLECTION_SPECS = {
    "examOngoingList": ("examOngoing", "暂无进行中的考试"),
    "examUpcomingList": ("examUpcoming", "暂无即将开始的考试"),
    "examPendingList": ("examPending", "暂无时间待确认的考试"),
    "examFinishedList": ("examFinished", "暂无已结束的考试"),
}
REQUIREMENT_TITLE = "教务培养方案要求"
REQUIREMENT_DESC = "按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。"
GENERAL_HINT_UNMET = (
    "距毕业还差 {{generalRemaining}} 学分通识选修。"
    "教务系统不返回通识课分类，这里按课程名关键词认定；"
    "若与实际不符，把课程名反馈给开发者补规则。"
)
PLAN_NOTE = "仅列出成功识别的课程，完整要求以教务原文为准。"
PLAN_EMPTY_TITLE = "尚未获取培养方案 PDF"
PLAN_EMPTY_DESC = "登录后执行全量同步，应用会自动从教务系统下载并解析你的培养方案。"


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value, style: str = "body", **extra) -> dict:
    node = {"type": "styledText", "value": value, "style": style}
    node.update(extra)
    return node


def _field_text(field: str, style: str = "body", **extra) -> dict:
    return _text({"field": field}, style, **extra)


def _when(var: str, *, equals=None, not_equals=None, children: list) -> dict:
    node: dict = {"type": "when", "var": var}
    if equals is not None:
        node["varEquals"] = equals
    elif not_equals is not None:
        node["varNotEquals"] = not_equals
    else:
        raise ValueError("when 必须指定 equals 或 not_equals")
    node["children"] = children
    return node


def _tag(label, tone="accent") -> dict:
    return {"type": "tag", "label": label, "tone": tone}


def _assert_nonempty_children(node: object, path: str) -> None:
    if isinstance(node, dict):
        if isinstance(node.get("children"), list) and not node["children"]:
            raise SystemExit(f"{path} 存在空 children 容器")
        for key, value in node.items():
            _assert_nonempty_children(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_nonempty_children(item, f"{path}[{index}]")


def _assert_valid_flex(node: object, path: str) -> None:
    if isinstance(node, dict):
        if node.get("type") == "row" and "flex" in node:
            flex = node["flex"]
            if (
                not isinstance(flex, list)
                or len(flex) != len(node.get("children", []))
                or any(not isinstance(f, int) or f < 1 or f > 8 for f in flex)
            ):
                raise SystemExit(f"{path} 的 row flex 长度须与 children 等长且在 1..8")
        for key, value in node.items():
            _assert_valid_flex(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_valid_flex(item, f"{path}[{index}]")


def _view_depth(node: object, depth: int = 0) -> int:
    if not isinstance(node, dict):
        return depth
    maximum = depth
    for key in ("children", "item"):
        value = node.get(key)
        children = (
            value
            if isinstance(value, list)
            else [value]
            if isinstance(value, dict)
            else []
        )
        for child in children:
            maximum = max(maximum, _view_depth(child, depth + 1))
    return maximum


def _check_flow_contract(target: Path) -> None:
    flows_path = target / "flows.json"
    if not flows_path.is_file():
        raise SystemExit(f"目标缺少 flows.json：{target}")
    flows = json.loads(flows_path.read_text(encoding="utf-8")).get("flows", {})

    def emit_pairs(flow_id: str) -> set[tuple[str, str]]:
        steps = flows.get(flow_id, {}).get("steps", [])
        return {
            (s.get("input"), s.get("saveAs"))
            for s in steps
            if isinstance(s, dict) and s.get("op") == "emit"
        }

    acad_emits = emit_pairs("refreshAcademics")
    for name in ("examOngoing", "examUpcoming", "examPending", "examFinished"):
        if (f"{name}52", name) not in acad_emits:
            raise SystemExit(f"refreshAcademics 未从 {name}52 回写 {name}，拒绝写入考试视图")
    steps_by_id = {
        s.get("id"): s for s in flows["refreshAcademics"].get("steps", [])
    }
    ongoing_map = steps_by_id.get("examBadge52Ongoing", {})
    required_exam_fields = {
        "dateShort",
        "startMark52",
        "endMark52",
        "examBatchText52",
        "locationText52",
        "placeLineText52",
        "dayText",
        "dayTone52",
    }
    if not required_exam_fields.issubset(ongoing_map.get("fields", {})):
        raise SystemExit("examBadge52Ongoing 缺少考试卡片所需 52 字段")

    credit_emits = emit_pairs("refreshCredit")
    for pair in [
        ("planRequirementsView", "planRequirementsView"),
        ("planRequirementActiveCount", "planRequirementActiveCount"),
        ("generalAllSatisfied", "generalAllSatisfied"),
    ]:
        if pair not in credit_emits:
            raise SystemExit(f"refreshCredit 未 emit {pair}，拒绝写入学分视图")

    plan_emits = emit_pairs("refreshPlanState")
    plan_emit_names = {save_as for (_inp, save_as) in plan_emits}
    for name in (
        "planPdfHasAny",
        "planMajorText",
        "planIssueText",
        "planFetchedAtText",
        "planCollegeText",
        "planVersionText",
        "planTotalCreditsText",
        "planCourseRowCount",
        "planGroupedCourses",
    ):
        if name not in plan_emit_names:
            raise SystemExit(f"refreshPlanState 未 emit {name}，拒绝写入方案视图")


def _exam_item() -> dict:
    # 宿主深度上限 12（root=0，考试 collection=7，item=8）：
    # item 直接为 column(8)，内部 wrap/row(9) -> when(10) -> when(11) -> text(12)，
    # 全部节点深度 <= 12。
    # 注意宿主 Row 会把非 icon 子节点包 Expanded，因此条件节点一律放进 wrap 或 column，
    # 避免隐藏的 SizedBox.shrink 仍占 Expanded 宽度。
    time_wrap = {
        "type": "wrap",
        "spacing": 8,
        "runSpacing": 2,
        "children": [
            _when(
                "startMark52",
                equals="",
                children=[_text("时间待定", "caption", color="muted")],
            ),
            _when(
                "startMark52",
                not_equals="",
                children=[
                    _when(
                        "endMark52",
                        not_equals="",
                        children=[_text("{{timeRange}}", "caption")],
                    ),
                    _when(
                        "endMark52",
                        equals="",
                        children=[
                            _text("{{startTime}} 开始 · 结束待定", "caption")
                        ],
                    ),
                ],
            ),
            _when(
                "examBatchText52",
                not_equals="",
                children=[
                    _text("{{examBatchText52}}", "caption", color="muted")
                ],
            ),
        ],
    }
    header_wrap = {
        "type": "wrap",
        "spacing": 8,
        "runSpacing": 3,
        "children": [
            _field_text("courseName", "cardTitle", maxLines=1),
            _when(
                "dayText",
                not_equals="",
                children=[
                    {
                        "type": "badge",
                        "label": {"field": "dayText"},
                        "tone": "neutral",
                        "toneField": "dayTone52",
                    }
                ],
            ),
        ],
    }
    return {
        "type": "column",
        "gap": 4,
        "children": [
            header_wrap,
            _when(
                "dateShort",
                not_equals="",
                children=[
                    _text("{{dateShort}} · {{weekdayName}}", "caption", color="muted")
                ],
            ),
            time_wrap,
            _when(
                "locationText52",
                not_equals="",
                children=[
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 4,
                        "flex": [1, 8],
                        "children": [
                            {
                                "type": "icon",
                                "name": "place",
                                "size": 12,
                                "tone": "neutral",
                            },
                            _field_text(
                                "placeLineText52",
                                "meta",
                                color="muted",
                                maxLines=1,
                            ),
                        ],
                    }
                ],
            ),
        ],
    }


def patch_academics(views: dict) -> None:
    page = views["pages"]["academics"]
    matched: set[str] = set()
    for node in _walk(page):
        if node.get("type") != "collection":
            continue
        cid = node.get("id")
        if cid in EXAM_COLLECTION_SPECS:
            bind, empty_text = EXAM_COLLECTION_SPECS[cid]
            if node.get("bind") != bind:
                raise SystemExit(f"{cid} 绑定异常：{node.get('bind')}")
            node["emptyText"] = empty_text
            node["hideWhenEmpty"] = True
            node["titleField"] = "courseName"
            node["item"] = _exam_item()
            matched.add(cid)
    missing = set(EXAM_COLLECTION_SPECS) - matched
    if missing:
        raise SystemExit(f"academics 缺少考试列表：{sorted(missing)}")


def _credit_requirement_card() -> dict:
    item = {
        "type": "panel",
        "tone": "surface",
        "padding": 12,
        "gap": 0,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [4, 5],
                "children": [
                    _field_text("name", "body", maxLines=1),
                    {
                        "type": "column",
                        "gap": 0,
                        "children": [
                            _when(
                                "status48",
                                equals="satisfied",
                                children=[
                                    _text(
                                        "已满足",
                                        "caption",
                                        color="success",
                                        align="end",
                                    )
                                ],
                            ),
                            _when(
                                "status48",
                                equals="unverified",
                                children=[
                                    _text(
                                        "待教务核实",
                                        "caption",
                                        color="warning",
                                        align="end",
                                    )
                                ],
                            ),
                            _when(
                                "status48",
                                equals="progress",
                                children=[
                                    _text(
                                        "已修 {{earnedCreditText48}} / "
                                        "{{requiredCreditText48}} 学分",
                                        "caption",
                                        color="muted",
                                        align="end",
                                    )
                                ],
                            ),
                        ],
                    },
                ],
            }
        ],
    }
    return _when(
        "planRequirementActiveCount",
        not_equals=0,
        children=[
            {
                "type": "panel",
                "padding": 16,
                "tone": "surface",
                "radius": 16,
                "gap": 8,
                "children": [
                    _text(REQUIREMENT_TITLE, "subtitle"),
                    _text(REQUIREMENT_DESC, "caption", color="muted"),
                    {
                        "type": "collection",
                        "id": "planRequirementsList",
                        "bind": "planRequirementsView",
                        "titleField": "name",
                        "emptyText": "暂无教务培养方案要求",
                        "hideWhenEmpty": True,
                        "item": item,
                    },
                ],
            }
        ],
    )


def _credit_overview_card() -> dict:
    return {
        "type": "panel",
        "tone": "warm",
        "radius": 16,
        "padding": 16,
        "gap": 10,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [3, 1],
                "children": [
                    _text(
                        "{{creditPlanEarnedText}} / {{creditRequiredTotalText}}",
                        "headline",
                        color="warm",
                        maxLines=1,
                    ),
                    _text(
                        "{{creditRatioText}}",
                        "subtitle",
                        color="warm",
                        align="end",
                    ),
                ],
            },
            _text(
                "计划内已修 / 需修学分 · 累计已修 {{creditEarnedText}}",
                "caption",
                color="warm",
            ),
            {
                "type": "progress",
                "value": {"field": "creditRatio"},
                "tone": "warm",
                "height": 7,
            },
            {
                "type": "row",
                "alignment": "center",
                "gap": 12,
                "flex": [1, 1],
                "children": [
                    _text(
                        "必修 {{creditRequiredEarnedText}}/"
                        "{{creditMandatoryTotalText}}",
                        "caption",
                        color="warm",
                    ),
                    _text(
                        "选修 {{creditElectiveEarnedText}}/"
                        "{{creditElectiveTotalText}}",
                        "caption",
                        color="warm",
                    ),
                ],
            },
            {
                "type": "divider",
                "thickness": 1,
            },
            {
                "type": "row",
                "alignment": "center",
                "gap": 16,
                "flex": [1, 1],
                "children": [
                    _text(
                        "在修 {{creditOngoingText}}",
                        "caption",
                        color="success",
                    ),
                    _text(
                        "还差 {{creditRemainingText}}",
                        "caption",
                        color="warning",
                    ),
                ],
            },
        ],
    }


def _credit_general_card() -> dict:
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 16,
        "padding": 16,
        "gap": 8,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [1, 1],
                "children": [
                    _text("通识选修", "subtitle"),
                    _text(
                        "{{generalEarnedTotal}} / {{generalRequiredTotal}}",
                        "subtitle",
                        align="end",
                    ),
                ],
            },
            {
                "type": "collection",
                "bind": "generalReqs",
                "id": "generalReqsList",
                "titleField": "name",
                "emptyText": "暂无通识要求",
                "hideWhenEmpty": True,
                "item": {
                    "type": "column",
                    "gap": 2,
                    "children": [
                        {
                            "type": "row",
                            "alignment": "center",
                            "gap": 8,
                            "flex": [4, 2],
                            "children": [
                                _field_text("name", "caption", maxLines=1),
                                _text(
                                    "{{earnedText}} / {{creditText}}",
                                    "caption",
                                    align="end",
                                ),
                            ],
                        },
                        _when(
                            "matchedText",
                            not_equals="",
                            children=[
                                _field_text(
                                    "matchedText",
                                    "micro",
                                    color="muted",
                                    maxLines=1,
                                )
                            ],
                        ),
                    ],
                },
            },
            _when(
                "generalAllSatisfied",
                equals=True,
                children=[
                    _text("通识选修学分已修满", "caption", color="success")
                ],
            ),
            _when(
                "generalAllSatisfied",
                not_equals=True,
                children=[
                    _text(GENERAL_HINT_UNMET, "caption", color="muted")
                ],
            ),
        ],
    }


def _credit_course_item() -> dict:
    return {
        "type": "panel",
        "tone": "card",
        "radius": 9,
        "padding": 10,
        "gap": 2,
        "children": [
            {
                "type": "row",
                "alignment": "start",
                "gap": 8,
                "flex": [5, 1],
                "children": [
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            {
                                "type": "wrap",
                                "spacing": 5,
                                "runSpacing": 2,
                                "children": [
                                    _field_text(
                                        "courseName",
                                        "tileTitle",
                                        maxLines=1,
                                    ),
                                    _when(
                                        "courseType",
                                        not_equals="",
                                        children=[
                                            {
                                                "type": "tag",
                                                "label": {
                                                    "field": "courseType"
                                                },
                                                "tone": "accent",
                                                "toneField": "courseTypeTone",
                                            }
                                        ],
                                    ),
                                    _when(
                                        "statusTag",
                                        not_equals="",
                                        children=[
                                            {
                                                "type": "tag",
                                                "label": {
                                                    "field": "statusTag"
                                                },
                                                "tone": "warning",
                                            }
                                        ],
                                    ),
                                ],
                            },
                            _when(
                                "planMetaLine",
                                not_equals="",
                                children=[
                                    _field_text(
                                        "planMetaLine",
                                        "micro",
                                        color="muted",
                                        maxLines=1,
                                    )
                                ],
                            ),
                        ],
                    },
                    {
                        "type": "column",
                        "gap": 0,
                        "children": [
                            _field_text(
                                "creditText",
                                "tileTitle",
                                align="end",
                            ),
                            _when(
                                "scoreText",
                                not_equals="",
                                children=[
                                    _field_text(
                                        "scoreText",
                                        "micro",
                                        color="muted",
                                        align="end",
                                    )
                                ],
                            ),
                        ],
                    },
                ],
            }
        ],
    }


def _is_general_card(node: object) -> bool:
    if not isinstance(node, dict) or node.get("type") != "panel":
        return False
    return any(
        sub.get("id") == "generalReqsList" or sub.get("value") == "通识选修"
        for sub in _walk(node)
        if isinstance(sub, dict)
    )


def _is_requirement_card(node: object) -> bool:
    if not isinstance(node, dict):
        return False
    has_list = any(
        sub.get("bind") == "planRequirementsView"
        for sub in _walk(node)
        if isinstance(sub, dict)
    )
    has_title = any(
        sub.get("value") == REQUIREMENT_TITLE
        for sub in _walk(node)
        if isinstance(sub, dict) and sub.get("type") == "styledText"
    )
    return has_list or has_title


def patch_credit(views: dict) -> None:
    page = views["pages"]["credit"]
    root_children = page["root"]["children"]
    group_nodes = [
        c
        for c in root_children
        if isinstance(c, dict) and c.get("type") == "groupedCollection"
    ]
    if len(group_nodes) != 1 or group_nodes[0].get("id") != "creditGroups":
        raise SystemExit("credit 页应恰有 1 个 creditGroups 分组列表")
    group_nodes[0]["item"] = _credit_course_item()
    credit_groups = group_nodes[0]

    overview_inserted = False
    rebuilt: list[dict] = []
    for node in root_children:
        if node is credit_groups:
            continue
        if _is_requirement_card(node) or _is_general_card(node):
            continue
        rebuilt.append(node)
        if not overview_inserted:
            rebuilt.append(_credit_general_card())
            rebuilt.append(_credit_requirement_card())
            overview_inserted = True

    page["root"] = {
        "type": "column",
        "gap": 12,
        "children": [_credit_overview_card(), *rebuilt[1:], credit_groups],
    }


def _plan_header_card() -> dict:
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 16,
        "padding": 16,
        "gap": 6,
        "children": [
            _text("{{planMajorText}}", "title"),
            _text("教务系统 PDF · {{planFetchedAtText}}", "caption", color="muted"),
            _text(PLAN_NOTE, "caption", color="muted"),
            {
                "type": "wrap",
                "spacing": 6,
                "runSpacing": 2,
                "children": [
                    _when(
                        "planCollegeText",
                        not_equals="",
                        children=[
                            _text("{{planCollegeText}}", "caption", color="muted")
                        ],
                    ),
                    _when(
                        "planVersionText",
                        not_equals="",
                        children=[
                            _text(
                                "{{planVersionText}} 版",
                                "caption",
                                color="muted",
                            )
                        ],
                    ),
                ],
            },
            {
                "type": "row",
                "alignment": "center",
                "gap": 24,
                "flex": [1, 1],
                "children": [
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            _text("课程记录", "tiny", color="muted"),
                            _text(
                                "{{planCourseRowCount}} 条",
                                "subtitle",
                            ),
                        ],
                    },
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            _text("总学分", "tiny", color="muted"),
                            _text(
                                "{{planTotalCreditsText}}",
                                "subtitle",
                            ),
                        ],
                    },
                ],
            },
        ],
    }


def _plan_course_item() -> dict:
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
                                "type": "wrap",
                                "spacing": 6,
                                "runSpacing": 2,
                                "children": [
                                    _tag(
                                        {"field": "semesterTitle52"},
                                        tone="neutral",
                                    ),
                                    _field_text(
                                        "courseName52",
                                        "body",
                                        maxLines=1,
                                    ),
                                ],
                            },
                            _when(
                                "groupCount52",
                                not_equals=1,
                                children=[
                                    _when(
                                        "hasHours52",
                                        equals=True,
                                        children=[
                                            _text(
                                                "{{courseDetailText52}}",
                                                "caption",
                                                color="muted",
                                            )
                                        ],
                                    ),
                                    _when(
                                        "hasHours52",
                                        equals=False,
                                        children=[
                                            _text(
                                                "{{courseDetailNoHoursText52}}",
                                                "caption",
                                                color="muted",
                                            )
                                        ],
                                    ),
                                ],
                            ),
                        ],
                    },
                    {
                        "type": "column",
                        "gap": 0,
                        "children": [
                            _when(
                                "needsReview52",
                                equals=True,
                                children=[
                                    {
                                        "type": "tag",
                                        "label": {
                                            "field": "reviewText52"
                                        },
                                        "tone": "warning",
                                    }
                                ],
                            ),
                            _when(
                                "needsReview52",
                                equals=False,
                                children=[
                                    _field_text(
                                        "creditText52",
                                        "body",
                                        align="end",
                                    )
                                ],
                            ),
                        ],
                    },
                ],
            }
        ],
    }


def _manual_update_blocks(original_children: list) -> list:
    update_block = None
    record_block = None
    for node in original_children:
        if not isinstance(node, dict):
            continue
        if any(
            sub.get("bind") == "planPdfCards"
            for sub in _walk(node)
            if isinstance(sub, dict)
        ):
            record_block = node
        elif any(
            sub.get("title") == "手动更新培养方案"
            for sub in _walk(node)
            if isinstance(sub, dict) and sub.get("type") == "collapsible"
        ):
            update_block = node
    blocks = []
    if update_block is not None:
        blocks.append(update_block)
    if record_block is not None:
        blocks.append(record_block)
    return blocks


def patch_plan(views: dict) -> None:
    page = views["pages"]["plan"]
    page["title"] = "培养方案"
    page["onLoad"] = "refreshPlanState"
    page["titleSize"] = 19
    page["routes"] = {"back": "jwPortal", "openSources": "auth"}
    page["actions"] = {
        "refreshPlanState": "refreshPlanState",
        "refreshPlanPdf": "loadPlanPdf",
        "refreshPlan": "loadAcademicPlan",
    }
    extra_blocks = _manual_update_blocks(page["root"].get("children", []))

    manual_buttons = {
        "type": "row",
        "gap": 8,
        "flex": [1, 1],
        "children": [
            {
                "type": "button",
                "label": "读取培养方案 PDF",
                "action": "refreshPlanPdf",
                "tone": "accent",
            },
            {
                "type": "button",
                "label": "读取教务课程表",
                "action": "refreshPlan",
                "tone": "surface",
            },
        ],
    }
    guide = _when(
        "planPdfHasAny",
        equals=False,
        children=[
            {
                "type": "panel",
                "tone": "surface",
                "radius": 16,
                "padding": 24,
                "gap": 12,
                "children": [
                    {"type": "icon", "name": "description", "size": 40, "tone": "neutral"},
                    _when(
                        "planIssueText",
                        not_equals="",
                        children=[
                            _text(
                                "{{planIssueText}}",
                                "title",
                                align="center",
                            )
                        ],
                    ),
                    _when(
                        "planIssueText",
                        equals="",
                        children=[
                            _text(
                                PLAN_EMPTY_TITLE,
                                "title",
                                align="center",
                            )
                        ],
                    ),
                    _text(PLAN_EMPTY_DESC, "body", color="muted", align="center"),
                    {
                        "type": "button",
                        "label": "前往账号与同步",
                        "action": "openSources",
                        "tone": "accent",
                    },
                    {
                        "type": "collapsible",
                        "title": "手动读取与解析",
                        "initiallyExpanded": False,
                        "children": [manual_buttons],
                    },
                ],
            }
        ],
    )
    body = _when(
        "planPdfHasAny",
        equals=True,
        children=[
            _when(
                "planIssueText",
                not_equals="",
                children=[
                    _text(
                        "{{planIssueText}}，以下为上次成功解析的内容。",
                        "caption",
                        color="muted",
                    )
                ],
            ),
            _plan_header_card(),
            {
                "type": "collection",
                "id": "planCourseCompactList",
                "bind": "planGroupedCourses",
                "titleField": "courseName52",
                "emptyText": "这份方案没解析出学期信息",
                "item": _plan_course_item(),
            },
        ],
    )
    page["root"] = {
        "type": "column",
        "gap": 12,
        "children": [guide, body, *extra_blocks],
    }


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    _check_flow_contract(target)
    patch_academics(views)
    patch_credit(views)
    patch_plan(views)
    for key in ("academics", "credit", "plan"):
        _assert_nonempty_children(views["pages"][key], f"pages.{key}")
        _assert_valid_flex(views["pages"][key], f"pages.{key}")
        depth = _view_depth(views["pages"][key]["root"])
        if depth > 12:
            raise SystemExit(f"pages.{key} 视图嵌套深度 {depth} 超过宿主上限 12")
    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.52 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
