#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build cn.swust.campus-v2 0.1.32 from the immutable 0.1.31 source files.

The script only reads 0.1.31 and writes a new version directory; it never
modifies old releases. It exists so the 0.1.32 declarative changes remain
auditable and reproducible while the version directory contains the normal
plugin manifest/flows/views source files. Signing uses tool/plugin_sdk.dart
with the publisher's offline key and writes plugin.gnplugin/plugin.sig.json
separately; this builder never reads or writes key material.
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.31"
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.32"

UA_MOBILE = (
    "Mozilla/5.0 (Linux; Android 13; NX302J) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
)
UA_DESKTOP = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)
CAS_LOGIN = (
    "https://cas.swust.edu.cn/authserver/login"
    "?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin"
)
JW_HOME = "https://jwxt.swust.edu.cn/jw-base/#/jw/homepage"
JW_EVAL = "https://jwxt.swust.edu.cn/jw-base/#/05/N401605"
JW_SELECT = "https://jwxt.swust.edu.cn/jw-base/#/03/N253512"
JW_PLAN = "https://jwxt.swust.edu.cn/jw-base/#/04/N105515"
JW_INDEX = "https://jwxt.swust.edu.cn/xtgl/index_initMenu.html"
JW_MENU = "https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html"
JW_TIMETABLE = "https://jwxt.swust.edu.cn/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151"
JW_EXAMS = (
    "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html"
    "?doType=query&gnmkdm=N358105"
)
JW_GRADES = (
    "https://jwxt.swust.edu.cn/cjcx/cjcx_cxXsgrcj.html"
    "?doType=query&gnmkdm=N305005"
)
JW_PLAN_PAGE = (
    "https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html"
    "?echarts=1&gnmkdm=N105515&layout=default"
)
CAS_SETTING = "https://cas.swust.edu.cn/authserver/getMobileSmsLoginSetting"
CAS_CODE = "https://cas.swust.edu.cn/authserver/getDynamicCode"
CAS_LOGIN_BASE = "https://cas.swust.edu.cn/authserver/login"


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(path, obj):
    path.write_text(
        json.dumps(obj, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def action_row(label, subtitle, icon, *, icon_tone="neutral", badge=None,
               badge_tone="accent", trailing_icon="openInNew", url=None,
               action=None, target=None):
    row = {
        "type": "actionRow",
        "label": label,
        "subtitle": subtitle,
        "icon": icon,
        "iconTone": icon_tone,
    }
    if badge:
        row["badge"] = badge
        row["badgeTone"] = badge_tone
    if trailing_icon:
        row["trailingIcon"] = trailing_icon
    if url:
        row["url"] = url
        if target:
            row["target"] = target
    if action:
        row["action"] = action
    return row


def divider():
    return {
        "type": "divider",
        "indent": 16,
        "endIndent": 16,
        "thickness": 0.5,
    }


def rows_panel(rows):
    children = []
    for i, row in enumerate(rows):
        if i:
            children.append(divider())
        children.append(row)
    return {
        "type": "panel",
        "tone": "card",
        "radius": 14,
        "padding": 0,
        "gap": 0,
        "children": children,
    }


def build_views(old_views):
    views = copy.deepcopy(old_views)
    pages = views["pages"]

    # Remove obsolete draft/skeleton pages and their duplicate routes.
    for stale in ("oldJw", "labJw", "hall", "bus"):
        pages.pop(stale, None)

    # Innovation page: official admission-guide jump is consolidated on hub.
    innovation = pages["innovation"]
    header = innovation["root"]["children"][0]["header"]
    innovation["root"]["children"][0]["header"] = [
        node for node in header if node.get("type") != "link"
    ]
    # Drop the leading spacer that only separated the removed link.
    if (
        innovation["root"]["children"][0]["header"]
        and innovation["root"]["children"][0]["header"][0].get("type") == "spacer"
    ):
        innovation["root"]["children"][0]["header"] = innovation[
            "root"
        ]["children"][0]["header"][1:]

    # Rebuild hub while preserving the managed preferences of existing ids.
    old_hub = pages["hub"]
    old_sections = old_hub["root"]["children"][2]["items"]
    old_by_id = {item["id"]: item for item in old_sections}
    old_calendar_panel = old_by_id["calendar"]["children"][0]
    old_system_panel = old_by_id["calendar"]["children"][1]
    old_innovation_panel = old_by_id["innovation"]["children"][0]

    # Preserve existing system rows but force built-in browser target.
    system_panel = copy.deepcopy(old_system_panel)
    for row in system_panel["children"]:
        if row.get("type") == "actionRow" and row.get("url", "").startswith(
            "http"
        ):
            row["target"] = "builtIn"

    jw_children = [
        {
            "type": "styledText",
            "value": "新版教务（jw-base）",
            "style": "subtitle",
        },
        rows_panel(
            [
                action_row(
                    "教学管理信息服务平台",
                    "新版教务首页 · 课表 / 成绩 / 考试",
                    "school",
                    icon_tone="accent",
                    badge="需校园网 / aTrust",
                    badge_tone="warning",
                    url=JW_HOME,
                    target="builtIn",
                ),
                action_row(
                    "教学评价",
                    "查看未评 / 已评并前往官方页面提交",
                    "description",
                    badge="需校园网 / aTrust",
                    badge_tone="warning",
                    url=JW_EVAL,
                    target="builtIn",
                ),
                action_row(
                    "学生选课",
                    "查看选课开放状态并前往官方页面选课 / 退课",
                    "eventNote",
                    badge="需校园网 / aTrust",
                    badge_tone="warning",
                    url=JW_SELECT,
                    target="builtIn",
                ),
                action_row(
                    "学业情况 / 培养方案",
                    "培养方案课程、成绩与学分要求",
                    "menuBook",
                    badge="需校园网 / aTrust",
                    badge_tone="warning",
                    url=JW_PLAN,
                    target="builtIn",
                ),
                action_row(
                    "教务数据查询（原生）",
                    "服务清单、评价计数、选课状态、培养方案三表",
                    "search",
                    icon_tone="accent",
                    trailing_icon="chevronRight",
                    action="openJwPortal",
                ),
            ]
        ),
        {
            "type": "styledText",
            "value": "常用教务与校园系统",
            "style": "subtitle",
        },
        system_panel,
        {
            "type": "styledText",
            "value": "官方统一认证（内置浏览器兜底）",
            "style": "subtitle",
        },
        rows_panel(
            [
                action_row(
                    "打开官方统一认证",
                    "短信登录遇图形验证码 / 交互验证时手动完成；不读取或保存输入",
                    "link",
                    icon_tone="accent",
                    badge="需校园网 / aTrust",
                    badge_tone="warning",
                    url=CAS_LOGIN,
                    target="builtIn",
                ),
            ]
        ),
        {
            "type": "styledText",
            "value": "该入口仅在系统内置浏览器中打开官方网页，由你手动填写；插件不会读取、保存或把其中的登录结果当作本插件已认证。",
            "style": "tiny",
            "color": "muted",
        },
    ]

    innovation_panel = copy.deepcopy(old_innovation_panel)
    innovation_panel["children"].append(divider())
    innovation_panel["children"].append(
        action_row(
            "2026 年创新实践班招生简章",
            "历年招生简章在教务处网站，点击在内置浏览器打开",
            "description",
            icon_tone="accent",
            url="https://jwc.swust.edu.cn/cxbzsjz/list.htm",
            target="builtIn",
        )
    )

    sections = [
        {
            "id": "calendar",
            "title": "学习",
            "icon": "school",
            "children": [old_calendar_panel],
        },
        {
            "id": "jw",
            "title": "教务服务",
            "icon": "openInNew",
            "children": jw_children,
        },
        {
            "id": "innovation",
            "title": "特色培养",
            "icon": "autoAwesome",
            "children": [innovation_panel],
        },
        old_by_id["shuttle"],
        old_by_id["contacts"],
        old_by_id["facilities"],
    ]

    manage = copy.deepcopy(old_hub["root"]["children"][0])
    manage["items"] = [
        {"id": "calendar", "label": "学习"},
        {"id": "jw", "label": "教务服务"},
        {"id": "innovation", "label": "特色培养"},
        {"id": "shuttle", "label": "校园班车"},
        {"id": "contacts", "label": "校园电话"},
        {"id": "facilities", "label": "校园服务"},
    ]
    managed = copy.deepcopy(old_hub["root"]["children"][2])
    managed["items"] = sections

    notice_panel = copy.deepcopy(old_hub["root"]["children"][1])
    notice_panel["children"][0]["children"][1]["children"][1][
        "value"
    ] = (
        "校历和校园档案离线可用。教务与校园系统链接需连接校园网或先登录 aTrust，"
        "点击后在内置浏览器打开（右上角可切换外部浏览器）。"
    )
    footer = copy.deepcopy(old_hub["root"]["children"][3])
    footer["children"][0]["children"][1]["value"] = (
        "这里的内容都是公开信息，不需要登录。校历数据内置在应用里，离线也能看；"
        "新增网页入口统一收口在「教务服务」等分组中。"
    )

    old_routes = {
        k: v
        for k, v in old_hub.get("routes", {}).items()
        if k not in ("openOldJw", "openLabJw", "openHall", "openBus")
    }
    old_routes["openJwPortal"] = "jwPortal"
    new_hub = copy.deepcopy(old_hub)
    new_hub["root"]["children"] = [
        manage,
        notice_panel,
        managed,
        footer,
    ]
    new_hub["routes"] = old_routes
    pages["hub"] = new_hub

    # Native query page: keep queries, remove web jumps, direct-login experiment
    # and duplicated timetable previews.
    old_portal = pages["jwPortal"]
    old_children = old_portal["root"]["children"]
    new_portal = copy.deepcopy(old_portal)
    new_portal["title"] = "教务数据查询"
    new_portal["titleSize"] = 19
    new_portal["actions"] = {
        "refresh": "refreshJwPortal",
        "loadEvaluations": "loadEvaluations",
        "loadSelection": "loadSelectionStatus",
        "loadPlan": "loadAcademicPlan",
    }
    new_portal["routes"] = {"back": "hub", "openAuth": "auth"}
    header_panel = copy.deepcopy(old_children[1])
    header_panel["children"][0]["value"] = "新版教务 jw-base 原生只读查询"
    header_panel["children"][1]["value"] = (
        "读取服务清单、教学评价计数与列表、选课开放状态、学业情况/培养方案课程表；"
        "Cookie 由宿主隔离保存。网页入口已统一收口到综合页「教务服务」分组。"
    )
    portal_children = [
        copy.deepcopy(old_children[0]),
        header_panel,
        copy.deepcopy(old_children[3]),
        copy.deepcopy(old_children[4]),
        copy.deepcopy(old_children[7]),
        copy.deepcopy(old_children[9]),
        copy.deepcopy(old_children[10]),
        copy.deepcopy(old_children[11]),
        copy.deepcopy(old_children[12]),
        copy.deepcopy(old_children[13]),
        copy.deepcopy(old_children[14]),
        copy.deepcopy(old_children[15]),
        copy.deepcopy(old_children[17]),
        copy.deepcopy(old_children[18]),
        copy.deepcopy(old_children[19]),
        copy.deepcopy(old_children[21]),
        copy.deepcopy(old_children[22]),
        copy.deepcopy(old_children[23]),
    ]
    new_portal["root"]["children"] = portal_children
    pages["jwPortal"] = new_portal

    # Login & sync page: SMS login first; after authentication only light/full
    # sync operations plus re-auth and honest previews.
    auth_children = [
        {
            "type": "panel",
            "tone": "warm",
            "padding": 16,
            "gap": 8,
            "children": [
                {
                    "type": "styledText",
                    "value": "登录与同步",
                    "style": "title",
                    "color": "warm",
                },
                {
                    "type": "styledText",
                    "value": "使用学校统一身份认证短信登录；会话由宿主隔离保存，手机号与验证码只用于本次请求，不保存、不写入日志。",
                    "style": "caption",
                },
                {
                    "type": "badge",
                    "label": "需校园网 / aTrust",
                    "tone": "warning",
                },
            ],
        },
        {
            "type": "when",
            "var": "authenticated",
            "varEquals": "",
            "children": [
                {
                    "type": "panel",
                    "tone": "card",
                    "padding": 16,
                    "gap": 10,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "统一身份认证 · 短信登录",
                            "style": "subtitle",
                        },
                        {
                            "type": "styledText",
                            "value": "点击一次完成「输入手机号 → 接收动态码 → 输入动态码」；每次只发送一次动态码，取消或失败可重新发起。",
                            "style": "caption",
                        },
                        {
                            "type": "button",
                            "label": "统一认证短信登录",
                            "action": "login",
                            "tone": "accent",
                        },
                        {
                            "type": "styledText",
                            "value": "登录成功后由宿主教务页面校验通过才会显示已认证。若官方要求图形验证码或交互验证，请到综合页「教务服务」用内置浏览器打开官方统一认证页手动登录；插件不会读取或复用其中的输入。",
                            "style": "tiny",
                            "color": "muted",
                        },
                    ],
                },
                {
                    "type": "styledText",
                    "value": "同步结果目前只做原生只读查询与页面预览，尚未写回保险库。",
                    "style": "caption",
                },
            ],
        },
        {
            "type": "when",
            "var": "authenticated",
            "varEquals": "1",
            "children": [
                {
                    "type": "panel",
                    "tone": "card",
                    "padding": 14,
                    "gap": 8,
                    "children": [
                        {
                            "type": "row",
                            "alignment": "center",
                            "gap": 10,
                            "children": [
                                {
                                    "type": "icon",
                                    "name": "school",
                                    "size": 19,
                                    "tone": "success",
                                },
                                {
                                    "type": "column",
                                    "gap": 2,
                                    "children": [
                                        {
                                            "type": "styledText",
                                            "value": "已认证",
                                            "style": "subtitle",
                                            "color": "success",
                                        },
                                        {
                                            "type": "styledText",
                                            "value": "会话仅保留在当前应用进程，重启后请重新认证。",
                                            "style": "tiny",
                                            "color": "muted",
                                        },
                                    ],
                                },
                            ],
                        },
                        {
                            "type": "button",
                            "label": "重新认证",
                            "action": "login",
                            "tone": "surface",
                        },
                    ],
                },
                {
                    "type": "panel",
                    "tone": "card",
                    "padding": 14,
                    "gap": 10,
                    "children": [
                        {
                            "type": "button",
                            "label": "轻量同步",
                            "action": "syncLight",
                            "tone": "accent",
                        },
                        {
                            "type": "button",
                            "label": "全量同步",
                            "action": "syncFull",
                            "tone": "surface",
                        },
                        {
                            "type": "styledText",
                            "value": "轻量同步查询所选学期课表与考试；全量同步查询所选学期课表、考试、全部成绩与培养方案课程表。两者均为真实只读查询，结果仅在本页预览，尚未写回保险库；点击同步时选择学年与学期代码。",
                            "style": "caption",
                        },
                    ],
                },
                {
                    "type": "when",
                    "var": "syncDone",
                    "varEquals": "1",
                    "children": [
                        {
                            "type": "panel",
                            "tone": "warm",
                            "padding": 14,
                            "gap": 6,
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": "{{syncMode}}结果（仅预览，未写回）",
                                    "style": "subtitle",
                                    "color": "accent",
                                },
                                {
                                    "type": "styledText",
                                    "value": "{{syncSummary}}",
                                    "style": "body",
                                },
                            ],
                        },
                        {
                            "type": "styledText",
                            "value": "本学期课程",
                            "style": "subtitle",
                        },
                        {
                            "type": "collection",
                            "id": "syncCourses",
                            "bind": "syncCourses",
                            "titleField": "name",
                            "searchHint": "搜索同步课程",
                            "emptyText": "本次未查询到课程。",
                            "item": {
                                "type": "panel",
                                "tone": "surface",
                                "padding": 12,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{name}}",
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{teacher}} · {{credit}} 学分 · {{courseType}}",
                                        "style": "caption",
                                    },
                                ],
                            },
                        },
                        {
                            "type": "styledText",
                            "value": "本学期课程时段",
                            "style": "subtitle",
                        },
                        {
                            "type": "collection",
                            "id": "syncSessions",
                            "bind": "syncSessions",
                            "titleField": "courseId",
                            "searchHint": "搜索同步时段",
                            "emptyText": "本次未查询到课程时段。",
                            "item": {
                                "type": "panel",
                                "tone": "surface",
                                "padding": 12,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{courseId}} · 周{{weekday}} 第{{startSlot}}-{{endSlot}}节",
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{location}} · {{teacher}}",
                                        "style": "caption",
                                    },
                                ],
                            },
                        },
                        {
                            "type": "styledText",
                            "value": "本学期考试",
                            "style": "subtitle",
                        },
                        {
                            "type": "collection",
                            "id": "syncExams",
                            "bind": "syncExams",
                            "titleField": "courseName",
                            "searchHint": "搜索同步考试",
                            "emptyText": "本次未查询到考试。",
                            "item": {
                                "type": "panel",
                                "tone": "surface",
                                "padding": 12,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{courseName}}",
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{examTime}} · {{location}}",
                                        "style": "caption",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{examType}} · 座位 {{seatNo}}",
                                        "style": "caption",
                                    },
                                ],
                            },
                        },
                        {
                            "type": "when",
                            "var": "syncMode",
                            "varEquals": "全量同步",
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": "全部成绩",
                                    "style": "subtitle",
                                },
                                {
                                    "type": "collection",
                                    "id": "syncGrades",
                                    "bind": "syncGrades",
                                    "titleField": "courseName",
                                    "searchHint": "搜索同步成绩",
                                    "emptyText": "本次未查询到成绩。",
                                    "item": {
                                        "type": "panel",
                                        "tone": "surface",
                                        "padding": 12,
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "{{courseName}}",
                                                "style": "subtitle",
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{scoreText}} · {{credit}} 学分 · 绩点 {{gradePoint}}",
                                                "style": "caption",
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{semesterYear}} 学年 {{semesterTerm}} · {{courseType}}",
                                                "style": "caption",
                                            },
                                        ],
                                    },
                                },
                                {
                                    "type": "styledText",
                                    "value": "培养方案 · 必修",
                                    "style": "subtitle",
                                },
                                {
                                    "type": "collection",
                                    "id": "syncPlanRequired",
                                    "bind": "syncPlanRequired",
                                    "titleField": "courseName",
                                    "searchHint": "搜索必修课程",
                                    "emptyText": "本次未查询到必修课程。",
                                    "item": {
                                        "type": "panel",
                                        "tone": "surface",
                                        "padding": 12,
                                        "gap": 4,
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "{{courseName}}",
                                                "style": "subtitle",
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{studyStatus}} · {{courseType}} · {{credit}} 学分 · {{category}}",
                                                "style": "caption",
                                            },
                                        ],
                                    },
                                },
                                {
                                    "type": "styledText",
                                    "value": "培养方案 · 限选",
                                    "style": "subtitle",
                                },
                                {
                                    "type": "collection",
                                    "id": "syncPlanElective",
                                    "bind": "syncPlanElective",
                                    "titleField": "courseName",
                                    "searchHint": "搜索限选课程",
                                    "emptyText": "本次未查询到限选课程。",
                                    "item": {
                                        "type": "panel",
                                        "tone": "surface",
                                        "padding": 12,
                                        "gap": 4,
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "{{courseName}}",
                                                "style": "subtitle",
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{studyStatus}} · {{courseType}} · {{credit}} 学分 · {{category}}",
                                                "style": "caption",
                                            },
                                        ],
                                    },
                                },
                                {
                                    "type": "styledText",
                                    "value": "培养方案 · 其他",
                                    "style": "subtitle",
                                },
                                {
                                    "type": "collection",
                                    "id": "syncPlanOther",
                                    "bind": "syncPlanOther",
                                    "titleField": "courseName",
                                    "searchHint": "搜索其他课程",
                                    "emptyText": "本次未查询到其他课程。",
                                    "item": {
                                        "type": "panel",
                                        "tone": "surface",
                                        "padding": 12,
                                        "gap": 4,
                                        "children": [
                                            {
                                                "type": "styledText",
                                                "value": "{{courseName}}",
                                                "style": "subtitle",
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{studyStatus}} · {{courseType}} · {{credit}} 学分 · {{category}}",
                                                "style": "caption",
                                            },
                                        ],
                                    },
                                },
                            ],
                        },
                    ],
                },
            ],
        },
    ]
    pages["auth"] = {
        "title": "登录与同步",
        "actions": {
            "login": "smsLogin",
            "syncLight": "lightSync",
            "syncFull": "fullSync",
            "refreshAuth": "refreshAuth",
        },
        "routes": {"back": "hub"},
        "background": "surface",
        "onLoad": "refreshAuth",
        "root": {
            "type": "column",
            "gap": 12,
            "children": auth_children,
        },
    }
    return views


def cas_headers():
    return {"User-Agent": UA_MOBILE}


def build_flows(old_flows):
    flows = copy.deepcopy(old_flows)
    body = flows["flows"]

    # Remove obsolete login experiments and rebuild the auth/sync flows.
    for stale in ("loginAndTimetable", "loginJwxtDirectAndTimetable"):
        body.pop(stale, None)

    body["refreshHub"]["steps"][0]["default"] = (
        "calendar,jw,innovation,shuttle,contacts,facilities"
    )

    body["refreshAuth"] = {
        "id": "refreshAuth",
        "steps": [
            {
                "id": "readAuthenticated",
                "op": "storage_read",
                "key": "authenticated",
                "saveAs": "authenticated",
                "default": "",
            },
            {
                "id": "emitAuthenticated",
                "op": "emit",
                "input": "authenticated",
                "saveAs": "authenticated",
            },
        ],
    }

    body["smsLogin"] = {
        "id": "smsLogin",
        "steps": [
            {
                "id": "phonePrompt",
                "op": "prompt",
                "fields": [
                    {
                        "name": "phone",
                        "label": "绑定手机号",
                        "kind": "phone",
                        "secret": False,
                    }
                ],
            },
            {
                "id": "openSmsForm",
                "op": "request",
                "method": "GET",
                "url": CAS_LOGIN,
                "headers": cas_headers(),
                "responseType": "html",
                "saveAs": "smsLoginPage",
                "saveUrlAs": "smsLoginUrl",
            },
            {
                "id": "hasSmsForm",
                "op": "assert",
                "input": "smsLoginPage",
                "contains": "dynamicCode",
                "message": "统一身份认证未提供短信登录表单，请前往综合页使用内置浏览器打开官方统一认证页手动登录",
            },
            {
                "id": "smsSetting",
                "op": "request",
                "method": "GET",
                "url": CAS_SETTING,
                "headers": cas_headers(),
                "responseType": "json",
                "saveAs": "smsSetting",
            },
            {
                "id": "extractBind",
                "op": "extract",
                "input": "smsSetting",
                "format": "json",
                "path": "bind",
                "saveAs": "smsBound",
            },
            {
                "id": "requireBound",
                "op": "assert",
                "input": "smsBound",
                "equals": True,
                "message": "该手机号未绑定或短信登录未开放，请先确认统一身份认证已绑定手机号",
            },
            {
                "id": "sendDynamicCode",
                "op": "request",
                "method": "POST",
                "url": CAS_CODE,
                "headers": {
                    "User-Agent": UA_MOBILE,
                    "Referer": CAS_LOGIN,
                    "Origin": "https://cas.swust.edu.cn",
                },
                "form": {"mobile": "{{phone}}"},
                "responseType": "json",
                "saveAs": "smsSendResult",
            },
            {
                "id": "extractSendSuccess",
                "op": "extract",
                "input": "smsSendResult",
                "format": "json",
                "path": "success",
                "saveAs": "smsSendSuccess",
            },
            {
                "id": "requireSent",
                "op": "assert",
                "input": "smsSendSuccess",
                "equals": True,
                "message": "动态码发送失败，请稍后重试或检查手机号是否已绑定",
            },
            {
                "id": "codeAndTermPrompt",
                "op": "prompt",
                "fields": [
                    {
                        "name": "code",
                        "label": "短信动态码",
                        "kind": "otp",
                        "secret": True,
                    }
                ],
            },
            {
                "id": "refreshLoginPage",
                "op": "request",
                "method": "GET",
                "url": CAS_LOGIN,
                "headers": cas_headers(),
                "responseType": "html",
                "saveAs": "smsLoginPage2",
                "saveUrlAs": "smsLoginUrl2",
            },
            {
                "id": "extractExecution2",
                "op": "extract",
                "input": "smsLoginPage2",
                "format": "html",
                "selector": "input[name=\"execution\"]",
                "attribute": "value",
                "saveAs": "smsExecution2",
            },
            {
                "id": "submitSmsLogin",
                "op": "request",
                "method": "POST",
                "url": CAS_LOGIN_BASE,
                "headers": {
                    "User-Agent": UA_MOBILE,
                    "Referer": CAS_LOGIN,
                    "Origin": "https://cas.swust.edu.cn",
                },
                "form": {
                    "username": "{{phone}}",
                    "dynamicCode": "{{code}}",
                    "execution": "{{smsExecution2}}",
                    "_eventId": "submit",
                    "lm": "dynamicLogin",
                    "geolocation": "",
                },
                "responseType": "html",
                "saveAs": "smsLoginResult",
                "saveUrlAs": "smsFinalUrl",
                "saveStatusAs": "smsLoginStatus",
            },
            {
                "id": "rejectLoginForm",
                "op": "assert",
                "input": "smsLoginResult",
                "notContains": "dynamicCode",
                "message": "手机号或短信动态码不正确，请重新获取动态码后重试",
            },
            {
                "id": "rejectCaptchaPage",
                "op": "assert",
                "input": "smsLoginResult",
                "notContains": "请输入验证码",
                "message": "官方统一认证要求图形验证码，请前往综合页使用内置浏览器打开官方统一认证页手动登录",
            },
            {
                "id": "landedOnJwxt",
                "op": "assert",
                "input": "smsFinalUrl",
                "contains": "jwxt.swust.edu.cn",
                "message": "统一认证未进入教务系统，请检查动态码、验证码或校园网连接",
            },
            {
                "id": "verifyJwSession",
                "op": "request",
                "method": "GET",
                "url": JW_MENU,
                "headers": {"User-Agent": UA_DESKTOP},
                "responseType": "text",
                "saveAs": "jwSessionPage",
                "saveUrlAs": "jwSessionUrl",
            },
            {
                "id": "proveSessionNoLogin",
                "op": "assert",
                "input": "jwSessionPage",
                "notContains": "login_slogin",
                "message": "教务会话未建立，请重试或检查校园网 / aTrust",
            },
            {
                "id": "proveSessionMenu",
                "op": "assert",
                "input": "jwSessionPage",
                "contains": "gnmkmc",
                "message": "教务会话未验证通过，请重试或检查校园网 / aTrust",
            },
            {"id": "setAuthFlag", "op": "set", "value": "1", "saveAs": "authFlag"},
            {
                "id": "setSuccessText",
                "op": "set",
                "value": "已认证，可进行轻量同步或全量同步",
                "saveAs": "loginSuccessText",
            },
            {
                "id": "clearSyncDone",
                "op": "set",
                "value": "",
                "saveAs": "clearedSyncDone",
            },
            {
                "id": "clearSyncSummary",
                "op": "set",
                "value": "",
                "saveAs": "clearedSyncSummary",
            },
            {
                "id": "saveAuthenticated",
                "op": "storage_write",
                "key": "authenticated",
                "input": "authFlag",
            },
            {
                "id": "emitAuthenticated",
                "op": "emit",
                "input": "authFlag",
                "saveAs": "authenticated",
            },
            {
                "id": "emitSuccessText",
                "op": "emit",
                "input": "loginSuccessText",
                "saveAs": "loginSuccessText",
            },
            {
                "id": "emitSyncDone",
                "op": "emit",
                "input": "clearedSyncDone",
                "saveAs": "syncDone",
            },
            {
                "id": "emitSyncSummary",
                "op": "emit",
                "input": "clearedSyncSummary",
                "saveAs": "syncSummary",
            },
        ],
    }

    def require_auth_steps():
        return [
            {
                "id": "readAuthenticated",
                "op": "storage_read",
                "key": "authenticated",
                "saveAs": "authenticated",
                "default": "",
            },
            {
                "id": "requireAuthenticated",
                "op": "assert",
                "input": "authenticated",
                "equals": "1",
                "message": "请先完成统一认证短信登录",
            },
            {
                "id": "probeSession",
                "op": "request",
                "method": "GET",
                "url": JW_MENU,
                "headers": {"User-Agent": UA_DESKTOP},
                "responseType": "text",
                "saveAs": "jwSessionPage",
                "saveUrlAs": "jwSessionUrl",
            },
            {
                "id": "requireSession",
                "op": "assert",
                "input": "jwSessionPage",
                "notContains": "login_slogin",
                "message": "登录状态已失效，请重新认证",
            },
            {
                "id": "probeSessionMenu",
                "op": "assert",
                "input": "jwSessionPage",
                "contains": "gnmkmc",
                "message": "登录状态已失效，请重新认证",
            },
            {
                "id": "syncTermPrompt",
                "op": "prompt",
                "fields": [
                    {
                        "name": "termYear",
                        "label": "同步学年起始年（如 2026）",
                        "kind": "text",
                        "secret": False,
                    },
                    {
                        "name": "termXqm",
                        "label": "学期代码（秋 3 / 春 12）",
                        "kind": "text",
                        "secret": False,
                    },
                ],
            },
            {
                "id": "checkSyncTermYear",
                "op": "assert",
                "input": "termYear",
                "matches": "^20\\d{2}$",
                "message": "学年起始年应为 4 位年份，例如 2026",
            },
            {
                "id": "checkSyncTermXqm",
                "op": "assert",
                "input": "termXqm",
                "matches": "^(3|12|16)$",
                "message": "学期代码仅支持 3（秋）、12（春）或 16",
            },
        ]

    def timetable_steps():
        return [
            {
                "id": "fetchTimetable",
                "op": "request",
                "method": "POST",
                "url": JW_TIMETABLE,
                "headers": {
                    "User-Agent": UA_DESKTOP,
                    "Referer": JW_TIMETABLE,
                },
                "form": {
                    "xnm": "{{termYear}}",
                    "xqm": "{{termXqm}}",
                    "kzlx": "ck",
                },
                "responseType": "json",
                "saveAs": "syncSchedule",
            },
            {
                "id": "mapCourses",
                "op": "map_records",
                "input": "syncSchedule",
                "items": "kbList",
                "saveAs": "syncCourses",
                "fields": {
                    "id": {"path": "kch", "type": "string", "default": ""},
                    "name": {"path": "kcmc", "type": "string", "default": ""},
                    "teacher": {"path": "xm", "type": "string", "default": ""},
                    "credit": {
                        "path": "xf",
                        "type": "double",
                        "default": None,
                    },
                    "courseType": {
                        "path": "kcxzmc",
                        "type": "string",
                        "default": "",
                    },
                },
            },
            {
                "id": "mapSessions",
                "op": "map_records",
                "input": "syncSchedule",
                "items": "kbList",
                "saveAs": "syncSessions",
                "fields": {
                    "courseId": {
                        "path": "kch",
                        "type": "string",
                        "default": "",
                    },
                    "weekday": {
                        "path": "xqj",
                        "regex": "([0-9]+)",
                        "group": 1,
                        "type": "int",
                        "default": None,
                    },
                    "startSlot": {
                        "path": "jc",
                        "regex": "^(\\d+)",
                        "group": 1,
                        "type": "int",
                        "default": None,
                    },
                    "endSlot": {
                        "path": "jc",
                        "regex": "-(\\d+)",
                        "group": 1,
                        "type": "int",
                        "default": None,
                    },
                    "weeks": {
                        "path": "zcd",
                        "type": "weeks",
                        "default": None,
                    },
                    "location": {
                        "path": "cdmc",
                        "type": "string",
                        "default": "",
                    },
                    "teacher": {
                        "path": "xm",
                        "type": "string",
                        "default": "",
                    },
                },
            },
        ]

    def exam_steps():
        return [
            {
                "id": "fetchExams",
                "op": "request",
                "method": "POST",
                "url": JW_EXAMS,
                "headers": {
                    "User-Agent": UA_DESKTOP,
                    "Referer": (
                        "https://jwxt.swust.edu.cn/kwgl/"
                        "kscx_cxXsksxxIndex.html?gnmkdm=N358105"
                    ),
                    "X-Requested-With": "XMLHttpRequest",
                    "Accept": "application/json, text/javascript, */*; q=0.01",
                },
                "form": {
                    "xnm": "{{termYear}}",
                    "xqm": "{{termXqm}}",
                    "_search": "false",
                    "nd": "1",
                    "queryModel.showCount": "300",
                    "queryModel.currentPage": "1",
                    "queryModel.sortName": "",
                    "queryModel.sortOrder": "asc",
                },
                "responseType": "json",
                "saveAs": "syncExamPage",
            },
            {
                "id": "mapExams",
                "op": "map_records",
                "input": "syncExamPage",
                "items": "items",
                "saveAs": "syncExams",
                "fields": {
                    "id": {"path": "kch", "type": "string", "default": ""},
                    "courseName": {
                        "path": "kcmc",
                        "type": "string",
                        "default": "",
                    },
                    "examTime": {
                        "path": "kssj",
                        "type": "string",
                        "default": "",
                    },
                    "location": {
                        "path": "cdmc",
                        "type": "string",
                        "default": "",
                    },
                    "seatNo": {"path": "zwh", "type": "string", "default": ""},
                    "examType": {
                        "path": "ksfsmc",
                        "type": "string",
                        "default": "",
                    },
                },
            },
        ]

    def set_summary_steps(mode, summary_template, counts):
        steps = [
            {
                "id": "setSyncMode",
                "op": "set",
                "value": mode,
                "saveAs": "syncMode",
            },
            {
                "id": "setSyncSummary",
                "op": "set",
                "value": summary_template,
                "saveAs": "syncSummary",
            },
            {"id": "setSyncDone", "op": "set", "value": "1", "saveAs": "syncDone"},
        ]
        steps.extend(counts)
        return steps

    def count_steps(pairs):
        return [
            {
                "id": pair + "Count",
                "op": "count_list",
                "input": pair,
                "saveAs": pair + "Count",
            }
            for pair in pairs
        ]

    light_steps = []
    light_steps.extend(require_auth_steps())
    light_steps.extend(timetable_steps())
    light_steps.extend(exam_steps())
    light_steps.extend(
        count_steps(["syncCourses", "syncSessions", "syncExams"])
    )
    light_steps.extend(
        set_summary_steps(
            "轻量同步",
            "轻量同步完成（仅预览）：本学期课程 {{syncCoursesCount}} 门、"
            "时段 {{syncSessionsCount}} 条、考试 {{syncExamsCount}} 门；"
            "数据仅在本页预览，尚未写回保险库。",
            [],
        )
    )
    for key in ("syncCourses", "syncSessions", "syncExams", "syncMode",
                "syncSummary", "syncDone"):
        light_steps.append(
            {
                "id": "emit" + key[0].upper() + key[1:],
                "op": "emit",
                "input": key,
                "saveAs": key,
            }
        )
    body["lightSync"] = {"id": "lightSync", "steps": light_steps}

    full_steps = []
    full_steps.extend(require_auth_steps())
    full_steps.extend(timetable_steps())
    full_steps.extend(exam_steps())
    full_steps.extend(
        [
            {
                "id": "fetchGrades",
                "op": "request",
                "method": "POST",
                "url": JW_GRADES,
                "headers": {
                    "User-Agent": UA_DESKTOP,
                    "Referer": JW_GRADES,
                    "X-Requested-With": "XMLHttpRequest",
                    "Accept": "application/json, text/javascript, */*; q=0.01",
                },
                "form": {
                    "xnm": "",
                    "xqm": "",
                    "kcbj": "0",
                    "_search": "false",
                    "nd": "1",
                    "queryModel.showCount": "300",
                    "queryModel.currentPage": "1",
                    "queryModel.sortName": "",
                    "queryModel.sortOrder": "asc",
                },
                "responseType": "json",
                "saveAs": "syncGradePage",
            },
            {
                "id": "mapGrades",
                "op": "map_records",
                "input": "syncGradePage",
                "items": "items",
                "saveAs": "syncGrades",
                "fields": {
                    "id": {"path": "kch", "type": "string", "default": ""},
                    "courseName": {
                        "path": "kcmc",
                        "type": "string",
                        "default": "",
                    },
                    "credit": {
                        "path": "xf",
                        "type": "string",
                        "default": "",
                    },
                    "scoreText": {
                        "path": "cj",
                        "type": "string",
                        "default": "",
                    },
                    "gradePoint": {
                        "path": "jd",
                        "type": "string",
                        "default": "",
                    },
                    "courseType": {
                        "path": "kcxzmc",
                        "type": "string",
                        "default": "",
                    },
                    "semesterYear": {
                        "path": "xnm",
                        "type": "string",
                        "default": "",
                    },
                    "semesterTerm": {
                        "path": "xqm",
                        "type": "string",
                        "default": "",
                    },
                },
            },
            {
                "id": "fetchPlanPage",
                "op": "request",
                "method": "GET",
                "url": JW_PLAN_PAGE,
                "headers": {"User-Agent": UA_DESKTOP},
                "responseType": "html",
                "saveAs": "syncPlanPage",
                "saveUrlAs": "syncPlanUrl",
            },
            {
                "id": "requirePlanPage",
                "op": "assert",
                "input": "syncPlanPage",
                "notContains": "login_slogin",
                "message": "培养方案页面登录状态已失效，请重新认证",
            },
        ]
    )
    plan_columns = {
        "studyStatus": "修读状态",
        "courseCode": "课程号",
        "courseName": "课程名称",
        "hours": "学时",
        "courseType": "课程性质",
        "credit": "学分",
        "category": "课程类别",
        "maxScore": "最大成绩",
        "gradePoint": "绩点",
        "score": "成绩",
        "retake": "重修",
        "suggestedYear": "建议修读学年",
    }
    for idx, (step_id, save_as) in enumerate(
        (
            ("parsePlanRequired", "syncPlanRequired"),
            ("parsePlanElective", "syncPlanElective"),
            ("parsePlanOther", "syncPlanOther"),
        )
    ):
        full_steps.append(
            {
                "id": step_id,
                "op": "parse_table",
                "input": "syncPlanPage",
                "tableSelector": "table.table.text-center",
                "tableIndex": idx,
                "columns": copy.deepcopy(plan_columns),
                "saveAs": save_as,
            }
        )
    full_steps.extend(
        count_steps(
            [
                "syncCourses",
                "syncSessions",
                "syncExams",
                "syncGrades",
            ]
        )
    )
    for key in (
        "syncCourses",
        "syncSessions",
        "syncExams",
        "syncGrades",
        "syncMode",
        "syncSummary",
        "syncDone",
    ):
        full_steps.append(
            {
                "id": "emit" + key[0].upper() + key[1:],
                "op": "emit",
                "input": key,
                "saveAs": key,
            }
        )
    # Summary step must come after counts are computed; rebuild ordering.
    # Remove prematurely appended summary/mode/done emits and insert before emits.
    tail_emits = full_steps[-7:]
    full_steps = full_steps[:-7]
    full_steps.extend(
        [
            {
                "id": "setSyncMode",
                "op": "set",
                "value": "全量同步",
                "saveAs": "syncMode",
            },
            {
                "id": "setSyncSummary",
                "op": "set",
                "value": (
                    "全量同步完成（仅预览）：本学期课程 {{syncCoursesCount}} 门、"
                    "时段 {{syncSessionsCount}} 条、考试 {{syncExamsCount}} 门、"
                    "全部成绩 {{syncGradesCount}} 条、培养方案三张课程表已读取；"
                    "数据仅在本页预览，尚未写回保险库。"
                ),
                "saveAs": "syncSummary",
            },
            {
                "id": "setSyncDone",
                "op": "set",
                "value": "1",
                "saveAs": "syncDone",
            },
        ]
    )
    full_steps.extend(tail_emits)
    body["fullSync"] = {"id": "fullSync", "steps": full_steps}
    return flows


def build_manifest(old_manifest):
    manifest = copy.deepcopy(old_manifest)
    manifest["version"] = "0.1.32"
    manifest["description"] = (
        "外部插件运行时 v2 校务草稿：综合页分组收口内置浏览器网页入口，"
        "保留新版教务原生只读查询；登录与同步页支持统一身份认证短信登录，"
        "认证后仅保留轻量同步与全量同步两种真实只读查询预览。"
    )
    manifest["contributes"] = [
        c for c in manifest["contributes"]
        if c.get("id") != "v2-jw-portal"
    ]
    manifest["features"] = [
        "成绩与考试主页（v2 重制）",
        "综合主页分组与教务服务链接（内置浏览器）",
        "新版教务原生只读查询（服务清单/评价/选课/培养方案）",
        "统一身份认证短信登录（用户触发发码、不保存凭据）",
        "登录后轻量同步与全量同步只读预览（尚未写回）",
        "data.read 只读课表数据快照",
        "创新实践班 25 班分组、搜索与详情（v2 重制）",
        "综合页管理（拖动排序、固定、显隐、恢复默认与本地持久化）",
        "学分页三维度分组筛选（性质/状态/学期与二级 chips）",
    ]
    return manifest


def main():
    old_manifest = load(OLD / "manifest.json")
    old_flows = load(OLD / "flows.json")
    old_views = load(OLD / "views.json")

    NEW.mkdir(parents=True, exist_ok=True)
    save(NEW / "manifest.json", build_manifest(old_manifest))
    save(NEW / "flows.json", build_flows(old_flows))
    save(NEW / "views.json", build_views(old_views))
    print("wrote", NEW)


if __name__ == "__main__":
    main()
