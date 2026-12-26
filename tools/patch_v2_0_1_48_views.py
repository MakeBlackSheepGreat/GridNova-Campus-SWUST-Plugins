#!/usr/bin/env python3
"""0.1.48 视图补丁（独立 UI 侧脚本，只改 credit、calendar、plan 三页）。

由 ``build_v2_0_1_48.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_48_views.py --target <0.1.48目录>

只改 ``views.json`` 的 ``credit``、``calendar``、``plan`` 三页，不修改
``flows.json``，其余页面保持基线原样；原地幂等。

字段契约（``build_v2_0_1_48.py`` 流程侧 emit 与宿主快照）：
- ``refreshCredit`` emit ``planRequirementsView``（行含 ``name``、``status48``、
  ``earnedCreditText48``、``requiredCreditText48``）与 ``planRequirementActiveCount``。
- ``refreshCalendar`` emit ``upcomingHolidays`` / ``hasUpcomingHolidays`` 与
  ``calendarEventTop10`` / ``hasCalendarEvents``。
- ``refreshPlanState``（本地无网络）emit ``planPdfHasAny``（旧库 ``planCourseRows``
  非空）、``planMajorText``、``planCollegeText``、``planVersionText``、
  ``planIssueText``、``planFetchedAtText``、``planTotalCreditsText``、
  ``planCourseRowCount``、``planGroupedCourses``（行含 ``semesterTitle48``、
  ``courseName48``、``creditSum48``、``groupCount48``、``rawCountText48``）。

宿主渲染规则注意：
- `declarative_page.dart` 的 Row 对每个非 Icon 子节点都包 Expanded，flex 数组长度须
  等于 children 长度（Icon 不占 Expanded 但仍按索引取 flex）。
- 所有 ``varNotEquals: ""`` 的字段都由快照保证是字符串（无值 ``""``），避免 null 误判。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

REQUIREMENT_TITLE = "教务培养方案要求"
REQUIREMENT_DESC = "按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。"
HOLIDAY_LABEL = "放假安排"
HOLIDAY_NOTE = "只列放假，不列补班——学校学生不调休，教职工的补班日学生照常放假。"
AGENDA_LABEL = "我的日程"
PLAN_NOTE = "仅列出成功识别的课程，完整要求以教务原文为准。"
C34_TEXT = (
    "尚未获取培养方案。登录后执行全量同步可获取教务课程表；"
    "培养方案 PDF 需在本页点击「读取培养方案 PDF」手动读取解析。"
)

SEMESTER_TITLES = [f"第{i}学期" for i in range(1, 13)]


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value: str, style: str = "body", **extra) -> dict:
    node = {"type": "styledText", "value": value, "style": style}
    node.update(extra)
    return node


def _field_text(field: str, style: str = "body", **extra) -> dict:
    node = {
        "type": "styledText",
        "value": {"field": field},
        "style": style,
    }
    node.update(extra)
    return node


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
                or len(flex) != len(node["children"])
                or any(not isinstance(f, int) or f < 1 or f > 8 for f in flex)
            ):
                raise SystemExit(f"{path} 的 row flex 长度须与 children 等长")
        for key, value in node.items():
            _assert_valid_flex(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_valid_flex(item, f"{path}[{index}]")


def _check_flow_emits(target: Path) -> None:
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

    credit_emits = emit_pairs("refreshCredit")
    for pair in [
        ("planRequirementsView", "planRequirementsView"),
        ("planRequirementActiveCount", "planRequirementActiveCount"),
    ]:
        if pair not in credit_emits:
            raise SystemExit(f"refreshCredit 未 emit {pair}，拒绝写入 C-10 视图")

    cal_emits = emit_pairs("refreshCalendar")
    for pair in [
        ("upcomingHolidays", "upcomingHolidays"),
        ("hasUpcomingHolidays", "hasUpcomingHolidays"),
        ("calendarEventTop10", "calendarEventTop10"),
        ("hasCalendarEvents", "hasCalendarEvents"),
    ]:
        if pair not in cal_emits:
            raise SystemExit(f"refreshCalendar 未 emit {pair}，拒绝写入校历视图")

    plan_steps = flows.get("refreshPlanState", {}).get("steps", [])
    network_ops = {
        "request",
        "fetch_urls",
        "http_pages",
        "pdf_text",
        "session_activate",
    }
    bad_ops = {
        s.get("op")
        for s in plan_steps
        if isinstance(s, dict) and s.get("op") in network_ops
    }
    if bad_ops:
        raise SystemExit(f"refreshPlanState 含网络 op：{sorted(bad_ops)}")
    plan_saves = {
        save_as
        for (_input, save_as) in emit_pairs("refreshPlanState")
        if save_as is not None
    }
    for name in (
        "planPdfHasAny",
        "planMajorText",
        "planCollegeText",
        "planVersionText",
        "planIssueText",
        "planFetchedAtText",
        "planTotalCreditsText",
        "planCourseRowCount",
        "planGroupedCourses",
    ):
        if name not in plan_saves:
            raise SystemExit(f"refreshPlanState 未 emit {name}，拒绝写入方案视图")


def _requirement_card() -> dict:
    item = {
        "type": "panel",
        "tone": "surface",
        "padding": 12,
        "gap": 4,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [1],
                "children": [
                    {
                        "type": "wrap",
                        "spacing": 8,
                        "runSpacing": 4,
                        "children": [
                            _field_text("name", "body"),
                            _when(
                                "status48",
                                equals="satisfied",
                                children=[
                                    {
                                        "type": "tag",
                                        "label": "已满足",
                                        "tone": "success",
                                    }
                                ],
                            ),
                            _when(
                                "status48",
                                equals="unverified",
                                children=[
                                    {
                                        "type": "tag",
                                        "label": "待教务核实",
                                        "tone": "warning",
                                    }
                                ],
                            ),
                        ],
                    }
                ],
            },
            _when(
                "status48",
                equals="progress",
                children=[
                    _text(
                        "已修 {{earnedCreditText48}} / {{requiredCreditText48}} 学分",
                        "caption",
                        color="muted",
                    )
                ],
            ),
        ],
    }
    return {
        "type": "panel",
        "padding": 16,
        "tone": "surface",
        "gap": 10,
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


def patch_credit(views: dict) -> None:
    page = views["pages"]["credit"]
    children = page["root"]["children"]

    def is_req_card(node: object) -> bool:
        if not isinstance(node, dict):
            return False
        if node.get("type") != "panel" and not (
            node.get("type") == "when"
            and node.get("var") == "planRequirementActiveCount"
        ):
            return False
        has_list = any(
            sub.get("bind") == "planRequirementsView"
            or sub.get("id") == "planRequirementsList"
            for sub in _walk(node)
            if isinstance(sub, dict)
        )
        has_title = any(
            sub.get("value") == REQUIREMENT_TITLE
            for sub in _walk(node)
            if isinstance(sub, dict) and sub.get("type") == "styledText"
        )
        return has_list or has_title

    def is_general_card(node: object) -> bool:
        if not isinstance(node, dict) or node.get("type") != "panel":
            return False
        return any(
            sub.get("id") == "generalReqsList" or sub.get("value") == "通识选修"
            for sub in _walk(node)
            if isinstance(sub, dict)
        )

    indices = [i for i, c in enumerate(children) if is_req_card(c)]
    # 与 v5.1.1 一致：过滤 requiredCredit>0 后为空则整块不渲染。
    card = _when(
        "planRequirementActiveCount",
        not_equals=0,
        children=[_requirement_card()],
    )
    remaining = [c for c in children if not is_req_card(c)]
    general_indices = [
        i for i, c in enumerate(remaining) if is_general_card(c)
    ]
    insert_at = (
        general_indices[-1] + 1
        if general_indices
        else min(2, len(remaining))
    )
    remaining.insert(insert_at, card)
    page["root"]["children"] = remaining


def _holiday_block() -> dict:
    return _when(
        "hasUpcomingHolidays",
        equals=True,
        children=[
            {
                "type": "column",
                "gap": 8,
                "children": [
                    _text(HOLIDAY_LABEL, "subtitle"),
                    {
                        "type": "collection",
                        "id": "holidayList",
                        "bind": "upcomingHolidays",
                        "titleField": "name",
                        "emptyText": "暂无放假安排",
                        "hideWhenEmpty": True,
                        "item": {
                            "type": "panel",
                            "tone": "surface",
                            "padding": 12,
                            "children": [
                                {
                                    "type": "row",
                                    "alignment": "center",
                                    "gap": 8,
                                    "flex": [1, 5, 3],
                                    "children": [
                                        {
                                            "type": "tag",
                                            "label": "休",
                                            "tone": "danger",
                                        },
                                        _field_text(
                                            "name",
                                            "body",
                                            maxLines=1,
                                        ),
                                        _text(
                                            "{{rangeText}} · {{daysText}}",
                                            "caption",
                                            color="muted",
                                            align="end",
                                        ),
                                    ],
                                }
                            ],
                        },
                    },
                    _text(HOLIDAY_NOTE, "caption", color="muted"),
                ],
            }
        ],
    )


def _agenda_block() -> dict:
    time_col = {
        "type": "column",
        "gap": 2,
        "children": [
            _text("{{dayText}}", "caption", color="muted", align="end"),
            _when(
                "endHm",
                not_equals="",
                children=[
                    _text(
                        "{{startHm}}–{{endHm}}",
                        "caption",
                        color="muted",
                        align="end",
                    )
                ],
            ),
            _when(
                "endHm",
                equals="",
                children=[
                    _text("{{startHm}}", "caption", color="muted", align="end")
                ],
            ),
        ],
    }
    return _when(
        "hasCalendarEvents",
        equals=True,
        children=[
            {
                "type": "column",
                "gap": 8,
                "children": [
                    _text(AGENDA_LABEL, "subtitle"),
                    {
                        "type": "collection",
                        "id": "calendarEventsList",
                        "bind": "calendarEventTop10",
                        "titleField": "title",
                        "emptyText": "暂无日程数据。",
                        "hideWhenEmpty": True,
                        "item": {
                            "type": "panel",
                            "tone": "surface",
                            "padding": 12,
                            "gap": 4,
                            "children": [
                                {
                                    "type": "row",
                                    "alignment": "center",
                                    "gap": 8,
                                    "flex": [1, 6, 3],
                                    "children": [
                                        {
                                            "type": "icon",
                                            "name": "event",
                                            "size": 16,
                                            "tone": "accent",
                                        },
                                        _field_text(
                                            "title",
                                            "body",
                                            maxLines=1,
                                        ),
                                        time_col,
                                    ],
                                },
                                _when(
                                    "location",
                                    not_equals="",
                                    children=[
                                        _text(
                                            "@{{location}}",
                                            "caption",
                                            color="muted",
                                        )
                                    ],
                                ),
                                _when(
                                    "examMissing",
                                    equals=True,
                                    children=[
                                        {
                                            "type": "tag",
                                            "label": "关联考试已变更，请核对时间",
                                            "tone": "warning",
                                        }
                                    ],
                                ),
                            ],
                        },
                    },
                ],
            }
        ],
    )


def patch_calendar(views: dict) -> None:
    page = views["pages"]["calendar"]
    children = page["root"]["children"]

    def is_holiday_block(node: object) -> bool:
        if not isinstance(node, dict):
            return False
        return any(
            sub.get("bind") == "upcomingHolidays"
            for sub in _walk(node)
            if isinstance(sub, dict)
        )

    def is_agenda_label(node: object) -> bool:
        return (
            isinstance(node, dict)
            and node.get("type") == "styledText"
            and node.get("value") == AGENDA_LABEL
        )

    def is_agenda_block(node: object) -> bool:
        if not isinstance(node, dict):
            return False
        return any(
            sub.get("bind") in ("calendarAgenda", "calendarEventTop10")
            for sub in _walk(node)
            if isinstance(sub, dict)
        )

    agenda_pos = next(
        (
            i
            for i, c in enumerate(children)
            if is_agenda_label(c) or is_agenda_block(c)
        ),
        None,
    )

    rebuilt = []
    inserted_holiday = False
    inserted_agenda = False
    for node in children:
        if is_holiday_block(node):
            if not inserted_holiday:
                rebuilt.append(_holiday_block())
                inserted_holiday = True
            continue
        if is_agenda_label(node) or is_agenda_block(node):
            if not inserted_agenda:
                rebuilt.append(_agenda_block())
                inserted_agenda = True
            continue
        rebuilt.append(node)
    if not inserted_holiday:
        anchor = agenda_pos if agenda_pos is not None else len(rebuilt)
        rebuilt.insert(min(anchor, len(rebuilt)), _holiday_block())
    if not inserted_agenda:
        rebuilt.append(_agenda_block())
    page["root"]["children"] = rebuilt


def _plan_header_card() -> dict:
    return {
        "type": "panel",
        "tone": "warm",
        "radius": 16,
        "padding": 16,
        "gap": 6,
        "children": [
            _when(
                "planMajorText",
                not_equals="",
                children=[_text("{{planMajorText}}", "title", color="warm")],
            ),
            _text(
                "教务系统 PDF · {{planFetchedAtText}}",
                "caption",
                color="muted",
            ),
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
                            _text("{{planVersionText}} 版", "caption", color="muted")
                        ],
                    ),
                ],
            },
            {
                "type": "wrap",
                "spacing": 24,
                "runSpacing": 8,
                "children": [
                    {
                        "type": "metric",
                        "label": "课程记录",
                        "value": "{{planCourseRowCount}} 条",
                        "tone": "warm",
                    },
                    {
                        "type": "metric",
                        "label": "总学分",
                        "value": "{{planTotalCreditsText}}",
                        "tone": "warm",
                    },
                ],
            },
        ],
    }


def _plan_course_grouped_list() -> dict:
    return {
        "type": "groupedCollection",
        "id": "planCourseGroupedList",
        "bind": "planGroupedCourses",
        "emptyText": "这份方案没解析出学期信息",
        "dimensions": [
            {
                "label": "学期",
                "field": "semesterTitle48",
                "order": [*SEMESTER_TITLES, "未标学期"],
            }
        ],
        "defaultDimension": 0,
        "initialExpanded": [*SEMESTER_TITLES, "未标学期"],
        "countTemplate": "{{count}} 条",
        "sumField": "creditSum48",
        "sumTemplate": "{{sum}} 学分",
        "filterAllLabel": "全部学期",
        "item": {
            "type": "column",
            "gap": 2,
            "children": [
                {
                    "type": "row",
                    "alignment": "start",
                    "gap": 8,
                    "flex": [4, 1],
                    "children": [
                        {
                            "type": "column",
                            "gap": 2,
                            "children": [
                                _field_text(
                                    "courseName48",
                                    "body",
                                    maxLines=2,
                                ),
                                _when(
                                    "groupCount48",
                                    not_equals=1,
                                    children=[
                                        _text(
                                            "{{rawCountText48}} · 合计 {{creditSum48}} 学分",
                                            "caption",
                                            color="muted",
                                        ),
                                    ],
                                ),
                            ],
                        },
                        {
                            "type": "wrap",
                            "spacing": 4,
                            "runSpacing": 4,
                            "children": [
                                _when(
                                    "groupCount48",
                                    equals=1,
                                    children=[
                                        _text(
                                            "{{creditSum48}} 学分",
                                            "caption",
                                            align="end",
                                        )
                                    ],
                                ),
                                _when(
                                    "groupCount48",
                                    not_equals=1,
                                    children=[
                                        {
                                            "type": "tag",
                                            "label": "待核对",
                                            "tone": "warning",
                                        }
                                    ],
                                ),
                            ],
                        },
                    ],
                }
            ],
        },
    }


def _manual_pdf_section() -> dict:
    return {
        "type": "collapsible",
        "title": "手动读取与解析记录",
        "subtitle": "手动读取培养方案 PDF 后显示原文链接与识别统计",
        "initiallyExpanded": False,
        "children": [
            {
                "type": "collection",
                "id": "planPdfCardList",
                "bind": "planPdfCards",
                "hideWhenEmpty": True,
                "titleField": "pdfUrl",
                "emptyText": "尚未读取培养方案 PDF",
                "item": {
                    "type": "panel",
                    "tone": "card",
                    "radius": 12,
                    "padding": 12,
                    "gap": 6,
                    "children": [
                        _text("培养方案 PDF 已解析", "subtitle"),
                        _text(
                            "共 {{pages}} 页 · 文本 {{chars}} 字 · 版本 {{version}}",
                            "caption",
                            color="muted",
                        ),
                        _text(
                            "识别课程 {{courses}} 门 · 学位课 {{degreeCourses}} 门",
                            "caption",
                            color="muted",
                        ),
                        {
                            "type": "link",
                            "label": "打开培养方案 PDF",
                            "url": {"field": "pdfUrl"},
                            "target": "builtIn",
                            "icon": "openInNew",
                        },
                    ],
                },
            },
        ],
    }


def patch_plan(views: dict) -> None:
    page = views["pages"]["plan"]
    page["onLoad"] = "refreshPlanState"
    page["actions"] = {
        "refreshPlanState": "refreshPlanState",
        "refreshPlanPdf": "loadPlanPdf",
        "refreshPlan": "loadAcademicPlan",
    }
    page["routes"] = {"back": "jwPortal", "openSources": "auth"}

    buttons = {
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
                "padding": 20,
                "gap": 12,
                "children": [
                    {
                        "type": "icon",
                        "name": "description",
                        "size": 36,
                        "tone": "neutral",
                    },
                    _text("尚未获取培养方案", "title"),
                    _text(C34_TEXT, "body", color="muted"),
                    buttons,
                    {
                        "type": "button",
                        "label": "前往账号与同步",
                        "action": "openSources",
                        "tone": "accent",
                    },
                ],
            }
        ],
    )

    snapshot_body = _when(
        "planPdfHasAny",
        equals=True,
        children=[
            _when(
                "planIssueText",
                not_equals="",
                children=[
                    _text(
                        "{{planIssueText}}，以下为上次成功解析的内容。",
                        "body",
                        color="muted",
                    )
                ],
            ),
            _plan_header_card(),
            _plan_course_grouped_list(),
        ],
    )

    page["root"] = {
        "type": "column",
        "gap": 12,
        "children": [
            guide,
            snapshot_body,
            _when(
                "planPdfHasAny",
                equals=True,
                children=[
                    {
                        "type": "collapsible",
                        "title": "手动更新培养方案",
                        "subtitle": "重新读取教务 PDF 或教务课程表",
                        "initiallyExpanded": False,
                        "children": [buttons],
                    }
                ],
            ),
            _manual_pdf_section(),
        ],
    }


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    _check_flow_emits(target)
    patch_credit(views)
    patch_calendar(views)
    patch_plan(views)
    for key in ("credit", "calendar", "plan"):
        _assert_nonempty_children(views["pages"][key], f"pages.{key}")
        _assert_valid_flex(views["pages"][key], f"pages.{key}")
    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.48 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
