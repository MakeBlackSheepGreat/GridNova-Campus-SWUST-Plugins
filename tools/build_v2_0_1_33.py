#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build cn.swust.campus-v2 0.1.33 from the immutable 0.1.32 files.

0.1.33 replaces the 0.1.32 login/sync page with a declarative reproduction of
the v5.1.1 sources page: account card, official SMS login sheet, source
switches/legacy grouping, light/full sync and recent change row.

The script only reads 0.1.32 and writes 0.1.33; it never modifies old releases
and never reads or writes key material.
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.32"
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.33"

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
CAS_LOGIN_BASE = "https://cas.swust.edu.cn/authserver/login"
CAS_CODE = "https://cas.swust.edu.cn/authserver/getDynamicCode"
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


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(path, obj):
    path.write_text(
        json.dumps(obj, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def form_sheet(label, icon):
    return {
        "type": "formSheet",
        "label": label,
        "icon": icon,
        "tone": "accent",
        "title": "统一身份认证",
        "subtitle": "学校所有教务系统共用这个身份。验证一次手机号，全部系统都能同步。",
        "fields": [
            {
                "name": "phone",
                "label": "手机号",
                "default": "",
                "keyboard": "phone",
                "maxLength": 11,
                "secret": False,
                "prefixIcon": "phoneAndroid",
                "hint": "请输入绑定的手机号",
            },
            {
                "name": "code",
                "label": "短信动态码",
                "default": "",
                "keyboard": "otp",
                "maxLength": 8,
                "secret": False,
                "prefixIcon": "password",
                "hint": "6 位动态码",
            },
        ],
        "actions": [
            {
                "label": "获取动态码",
                "action": "sendSmsCode",
                "icon": "sms",
                "tone": "surface",
                "seedFields": {"phone": "phone"},
                "countdownSeconds": 60,
                "countdownLabel": "重新发送({{seconds}}s)",
            },
            {
                "label": "登录",
                "action": "loginWithSms",
                "tone": "accent",
                "seedFields": {"phone": "phone", "code": "code"},
                "closeOnSuccess": True,
            },
        ],
        "infoTextField": "smsInfo",
        "infoTone": "success",
        "errorTextField": "smsError",
        "errorTone": "danger",
        "footerText": "短信由学校统一身份认证平台下发。动态码有效期通常为 5 分钟。",
    }


def identity_panel(children):
    return {
        "type": "panel",
        "tone": "primary",
        "gradient": True,
        "radius": 18,
        "padding": 18,
        "gap": 14,
        "children": children,
    }


def logout_dialog():
    return {
        "type": "dialog",
        "label": "退出",
        "title": "退出统一身份认证？",
        "tone": "danger",
        "confirmLabel": "退出",
        "cancelLabel": "取消",
        "closeOnConfirm": True,
        "successMessage": "已退出登录",
        "action": "signOut",
        "children": [
            {
                "type": "styledText",
                "value": "会清除本机保存的会话，下次同步前需要重新验证手机号。已同步的课表与成绩不受影响。",
                "style": "caption",
            }
        ],
    }


def build_auth_page():
    signed_out_panel = {
        "type": "panel",
        "tone": "neutral",
        "gradient": True,
        "radius": 18,
        "padding": 18,
        "gap": 14,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 13,
                "children": [
                    {
                        "type": "icon",
                        "name": "personOff",
                        "size": 20,
                        "tone": "neutral",
                        "boxed": True,
                    },
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "styledText",
                                "value": "尚未登录",
                                "style": "title",
                            },
                            {
                                "type": "styledText",
                                "value": "验证手机号后可同步全部教务系统",
                                "style": "caption",
                                "color": "muted",
                            },
                        ],
                    },
                ],
            },
            form_sheet("手机号登录", "sms"),
        ],
    }

    def signed_in_panel(icon, icon_tone, badge_label, badge_tone):
        return identity_panel(
            [
                {
                    "type": "row",
                    "alignment": "center",
                    "gap": 13,
                    "children": [
                        {
                            "type": "icon",
                            "name": icon,
                            "size": 20,
                            "tone": icon_tone,
                            "boxed": True,
                        },
                        {
                            "type": "column",
                            "gap": 3,
                            "children": [
                                {
                                    "type": "wrap",
                                    "spacing": 8,
                                    "runSpacing": 3,
                                    "children": [
                                        {
                                            "type": "styledText",
                                            "value": "{{authPhoneMasked}}",
                                            "style": "title",
                                        },
                                        {
                                            "type": "badge",
                                            "label": badge_label,
                                            "tone": badge_tone,
                                        },
                                    ],
                                },
                                {
                                    "type": "styledText",
                                    "value": "校园统一身份 · {{authLastAtText}}认证",
                                    "style": "caption",
                                    "color": "muted",
                                },
                            ],
                        },
                    ],
                },
                {
                    "type": "row",
                    "alignment": "center",
                    "gap": 10,
                    "children": [
                        form_sheet("重新验证", "refresh"),
                        logout_dialog(),
                    ],
                },
            ]
        )

    card_panel = {
        "type": "panel",
        "tone": "card",
        "radius": 15,
        "padding": 13,
        "gap": 8,
        "borderToneField": "jwglxtBorderTone",
        "children": [
            {
                "type": "switchRow",
                "label": "新教务系统",
                "subtitle": "正方 jwglxt · 本研一体化管理平台",
                "icon": "school",
                "iconTone": "accent",
                "iconToneField": "jwglxtIconTone",
                "badge": "{{jwglxtStatusLabel}}",
                "badgeTone": "neutral",
                "badgeToneField": "jwglxtStatusTone",
                "valueField": "jwglxtEnabled",
                "action": "toggleJwglxt",
            },
            {
                "type": "when",
                "var": "syncBusy",
                "varEquals": True,
                "children": [
                    {
                        "type": "progress",
                        "value": 0,
                        "height": 3,
                        "tone": "accent",
                    },
                    {
                        "type": "styledText",
                        "value": "正在同步…",
                        "style": "tiny",
                        "color": "muted",
                    },
                ],
            },
            {
                "type": "when",
                "var": "syncResultNeedsLogin",
                "varEquals": True,
                "children": [
                    {
                        "type": "styledText",
                        "value": "需要重新验证手机号",
                        "style": "tiny",
                        "color": "danger",
                    }
                ],
            },
            {
                "type": "when",
                "var": "syncResultOffline",
                "varEquals": True,
                "children": [
                    {
                        "type": "styledText",
                        "value": "连不上学校服务器，请确认已连校园网或开启 aTrust",
                        "style": "tiny",
                        "color": "danger",
                    }
                ],
            },
            {
                "type": "when",
                "var": "hasSuccessfulSync",
                "varEquals": True,
                "children": [
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 5,
                        "children": [
                            {
                                "type": "icon",
                                "name": "checkCircle",
                                "size": 12,
                                "tone": "muted",
                            },
                            {
                                "type": "styledText",
                                "value": "{{lastSuccessfulSyncText}}",
                                "style": "tiny",
                                "color": "muted",
                            },
                        ],
                    }
                ],
            },
        ],
    }

    aexp_panel = {
        "type": "panel",
        "tone": "card",
        "radius": 15,
        "padding": 13,
        "gap": 6,
        "children": [
            {
                "type": "switchRow",
                "label": "实验教务系统",
                "subtitle": "正方 AEXP · 实践教学综合管理",
                "icon": "science",
                "iconTone": "success",
                "badge": "暂未接入",
                "badgeTone": "warning",
                "value": False,
                "enabled": False,
                "action": "toggleAexp",
            },
            {
                "type": "styledText",
                "value": "当前版本暂未接入实验教务查询，暂不可同步",
                "style": "tiny",
                "color": "muted",
            },
        ],
    }

    matrix_panel = {
        "type": "panel",
        "tone": "card",
        "radius": 15,
        "padding": 13,
        "gap": 6,
        "children": [
            {
                "type": "switchRow",
                "label": "老教务系统",
                "subtitle": "矩阵教务 · ColdFusion",
                "icon": "historyEdu",
                "iconTone": "accent",
                "badge": "暂未接入",
                "badgeTone": "warning",
                "value": False,
                "enabled": False,
                "action": "toggleMatrix",
            },
            {
                "type": "styledText",
                "value": "当前版本暂未接入老教务查询，暂不可同步",
                "style": "tiny",
                "color": "muted",
            },
        ],
    }

    sync_buttons = {
        "type": "row",
        "alignment": "center",
        "gap": 10,
        "flex": [3, 2],
        "children": [
            {
                "type": "button",
                "label": "轻量同步",
                "action": "lightSync",
                "tone": "accent",
                "icon": "refresh",
                "loadingField": "syncBusy",
                "disabledField": "syncBusy",
                "height": 46,
            },
            {
                "type": "button",
                "label": "全量",
                "action": "fullSync",
                "tone": "surface",
                "icon": "cloudDownload",
                "disabledField": "syncBusy",
                "height": 46,
            },
        ],
    }

    change_row = {
        "type": "when",
        "var": "hasSyncResult",
        "varEquals": True,
        "children": [
            {
                "type": "sheet",
                "variant": "row",
                "label": "最近一次同步变更",
                "subtitle": "{{syncResultSummary}}",
                "icon": "compareArrows",
                "trailingIcon": "chevronRight",
                "title": "最近一次同步变更",
                "maxLines": 2,
                "children": [
                    {
                        "type": "styledText",
                        "value": "{{syncResultSummary}}",
                        "style": "body",
                    },
                    {
                        "type": "styledText",
                        "value": "{{syncResultChanges}}",
                        "style": "caption",
                        "color": "muted",
                    },
                ],
            }
        ],
    }

    return {
        "title": "数据源",
        "titleSize": 19,
        "actions": {
            "refreshSources": "refreshSources",
            "sendSmsCode": "sendSmsCode",
            "loginWithSms": "loginWithSms",
            "signOut": "signOut",
            "toggleJwglxt": "toggleJwglxt",
            "toggleAexp": "toggleAexp",
            "toggleMatrix": "toggleMatrix",
            "lightSync": "lightSync",
            "fullSync": "fullSync",
        },
        "background": "surface",
        "onLoad": "refreshSources",
        "root": {
            "type": "column",
            "gap": 12,
            "children": [
                {
                    "type": "panel",
                    "tone": "warning",
                    "radius": 13,
                    "padding": 13,
                    "children": [
                        {
                            "type": "row",
                            "alignment": "start",
                            "gap": 11,
                            "children": [
                                {
                                    "type": "icon",
                                    "name": "wifiTethering",
                                    "size": 19,
                                    "tone": "warning",
                                },
                                {
                                    "type": "column",
                                    "gap": 4,
                                    "children": [
                                        {
                                            "type": "styledText",
                                            "value": "需要校园网环境",
                                            "style": "subtitle",
                                            "color": "warning",
                                        },
                                        {
                                            "type": "styledText",
                                            "value": "登录与同步必须连接 SWUST 校园网 WiFi，或先开启 aTrust VPN。\n在移动数据 / 校外网络下会提示登录失效或同步超时。",
                                            "style": "caption",
                                        },
                                    ],
                                },
                            ],
                        }
                    ],
                },
                {
                    "type": "when",
                    "var": "authState",
                    "varEquals": "signedOut",
                    "children": [signed_out_panel],
                },
                {
                    "type": "when",
                    "var": "authState",
                    "varEquals": "signedIn",
                    "children": [
                        signed_in_panel(
                            "verifiedUser", "success", "已登录", "success"
                        )
                    ],
                },
                {
                    "type": "when",
                    "var": "authState",
                    "varEquals": "reauthRequired",
                    "children": [
                        signed_in_panel(
                            "warningAmber", "warning", "需重新验证", "warning"
                        )
                    ],
                },
                {
                    "type": "styledText",
                    "value": "{{lastSuccessfulSyncText}}",
                    "style": "caption",
                    "color": "muted",
                },
                {
                    "type": "row",
                    "alignment": "center",
                    "gap": 8,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "数据源",
                            "style": "caption",
                        },
                        {
                            "type": "styledText",
                            "value": "{{jwglxtEnabledCount}} / 3 已启用",
                            "style": "caption",
                            "color": "muted",
                        },
                    ],
                },
                card_panel,
                aexp_panel,
                {
                    "type": "wrap",
                    "spacing": 8,
                    "runSpacing": 4,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "旧系统",
                            "style": "caption",
                        },
                        {
                            "type": "badge",
                            "label": "不建议使用",
                            "tone": "warning",
                        },
                    ],
                },
                {
                    "type": "styledText",
                    "value": "矩阵教务是老系统，只提供部分成绩，接口也不稳定。新教务已经覆盖它的功能，除非新教务取不到数据，否则不用开。",
                    "style": "caption",
                    "color": "muted",
                },
                matrix_panel,
                sync_buttons,
                {
                    "type": "when",
                    "var": "recommendedFull",
                    "varEquals": True,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "首次登录自动全量同步。若未取到数据，可点「全量」重试。",
                            "style": "caption",
                            "color": "accent",
                        }
                    ],
                },
                {
                    "type": "when",
                    "var": "recommendedFull",
                    "varEquals": False,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。",
                            "style": "caption",
                            "color": "muted",
                        }
                    ],
                },
                change_row,
                {
                    "type": "panel",
                    "tone": "card",
                    "radius": 14,
                    "padding": 14,
                    "gap": 8,
                    "children": [
                        {
                            "type": "row",
                            "alignment": "center",
                            "gap": 8,
                            "children": [
                                {
                                    "type": "icon",
                                    "name": "info",
                                    "size": 14,
                                    "tone": "muted",
                                },
                                {
                                    "type": "styledText",
                                    "value": "关于登录",
                                    "style": "caption",
                                },
                            ],
                        },
                        {
                            "type": "styledText",
                            "value": "学校的教务系统、实验系统、一站式大厅都用同一套统一身份认证，没有各自的账号密码。\n\n登录一次后得到的会话由应用在当前运行期间隔离保存在内存中，短时间内访问任何校内系统都不必重复验证。会话过期时（通常数小时到数天），或应用重启后，重新验证一次手机号即可。",
                            "style": "caption",
                            "color": "muted",
                        },
                    ],
                },
            ],
        },
    }


def build_views(old_views):
    views = copy.deepcopy(old_views)
    views["pages"]["auth"] = build_auth_page()
    return views


REQUIRE_TERM_STEPS = [
    {
        "id": "requireSemester",
        "op": "assert",
        "input": "activeSemesterId",
        "matches": "^\\d{4}-\\d{4}-[123]$",
        "message": "当前学期不可用，请先在应用中选择学期",
    },
    {
        "id": "extractTermYear",
        "op": "extract",
        "input": "activeSemesterId",
        "format": "regex",
        "pattern": "^(\\d{4})-",
        "group": 1,
        "saveAs": "termYear",
    },
    {
        "id": "extractTermIndex",
        "op": "extract",
        "input": "activeSemesterId",
        "format": "regex",
        "pattern": "-([123])$",
        "group": 1,
        "saveAs": "termIndex",
    },
    {
        "id": "mapTermXqm",
        "op": "map_value",
        "input": "termIndex",
        "values": {"1": "3", "2": "12", "3": "16"},
        "saveAs": "termXqm",
    },
]

SESSION_PROBE_STEPS = [
    {
        "id": "probeSession",
        "op": "request",
        "method": "GET",
        "url": JW_MENU,
        "headers": {"User-Agent": UA_DESKTOP},
        "responseType": "text",
        "saveAs": "sessionPage",
        "saveUrlAs": "sessionUrl",
    },
    {
        "id": "requireSessionNoLogin",
        "op": "assert",
        "input": "sessionPage",
        "notContains": "login_slogin",
        "message": "登录状态已失效，请重新验证手机号",
    },
    {
        "id": "requireSessionMenu",
        "op": "assert",
        "input": "sessionPage",
        "contains": "gnmkmc",
        "message": "登录状态已失效，请重新验证手机号",
    },
]

TIMETABLE_STEPS = [
    {
        "id": "fetchTimetable",
        "op": "request",
        "method": "POST",
        "url": JW_TIMETABLE,
        "headers": {"User-Agent": UA_DESKTOP, "Referer": JW_TIMETABLE},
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
        "saveAs": "courses",
        "fields": {
            "id": {"path": "kch", "type": "string", "default": ""},
            "semesterId": {
                "value": "{{activeSemesterId}}",
                "type": "string",
            },
            "name": {"path": "kcmc", "type": "string", "default": ""},
            "code": {"path": "kch", "type": "string", "default": ""},
            "teacher": {"path": "xm", "type": "string", "default": ""},
            "credit": {"path": "xf", "type": "auto", "default": None},
            "hours": {"path": "zhxs", "type": "auto", "default": None},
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
        "saveAs": "sessions",
        "fields": {
            "courseId": {"path": "kch", "type": "string", "default": ""},
            "semesterId": {
                "value": "{{activeSemesterId}}",
                "type": "string",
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
            "weeks": {"path": "zcd", "type": "weeks", "default": None},
            "location": {"path": "cdmc", "type": "string", "default": ""},
            "teacher": {"path": "xm", "type": "string", "default": ""},
        },
    },
]

EXAM_STEPS = [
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
        "saveAs": "exams",
        "fields": {
            "yearStart": {"path": "xnm", "type": "int", "default": 0},
            "yearEnd": {
                "path": "xnm",
                "type": "int",
                "offset": 1,
                "default": 0,
            },
            "termIndex": {
                "path": "xqm",
                "type": "string",
                "map": {"3": "1", "12": "2", "16": "3"},
                "default": "1",
            },
            "semesterId": {
                "value": "{{yearStart}}-{{yearEnd}}-{{termIndex}}",
                "type": "string",
            },
            "courseName": {"path": "kcmc", "type": "string", "default": ""},
            "examDate": {
                "path": "kssj",
                "regex": "(\\d{4}-\\d{2}-\\d{2})",
                "group": 1,
                "type": "string",
                "default": "",
            },
            "startTime": {
                "path": "kssj",
                "regex": "(\\d{2}:\\d{2})",
                "group": 1,
                "type": "string",
                "default": "",
            },
            "endTime": {
                "path": "kssj",
                "regex": "\\d{2}:\\d{2}-(\\d{2}:\\d{2})",
                "group": 1,
                "type": "string",
                "default": "",
            },
            "location": {"path": "cdmc", "type": "string", "default": ""},
            "seatNo": {"path": "zwh", "type": "string", "default": ""},
            "examType": {"path": "ksfsmc", "type": "string", "default": ""},
            "semesterYear": {"path": "xnm", "type": "string", "default": ""},
            "semesterTerm": {"path": "xqm", "type": "string", "default": ""},
        },
    },
]

GRADE_STEPS = [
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
        "saveAs": "grades",
        "fields": {
            "yearStart": {"path": "xnm", "type": "int", "default": 0},
            "yearEnd": {
                "path": "xnm",
                "type": "int",
                "offset": 1,
                "default": 0,
            },
            "termIndex": {
                "path": "xqm",
                "type": "string",
                "map": {"3": "1", "12": "2", "16": "3"},
                "default": "1",
            },
            "semesterId": {
                "value": "{{yearStart}}-{{yearEnd}}-{{termIndex}}",
                "type": "string",
            },
            "courseName": {"path": "kcmc", "type": "string", "default": ""},
            "courseCode": {"path": "kch", "type": "string", "default": ""},
            "credit": {"path": "xf", "type": "auto", "default": None},
            "score": {"path": "cj", "type": "auto", "default": None},
            "scoreText": {"path": "cj", "type": "string", "default": ""},
            "gradePoint": {"path": "jd", "type": "auto", "default": None},
            "courseType": {
                "path": "kcxzmc",
                "type": "string",
                "default": "",
            },
            "nature": {"path": "kcbj", "type": "string", "default": ""},
            "examType": {"path": "khfsmc", "type": "string", "default": ""},
            "semesterYear": {"path": "xnm", "type": "string", "default": ""},
            "semesterTerm": {"path": "xqm", "type": "string", "default": ""},
        },
    },
]

PLAN_PREVIEW_STEPS = [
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
        "message": "登录状态已失效，请重新验证手机号",
    },
]

PLAN_COLUMNS = {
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


def build_sync_flow(name, full):
    steps = [
        {
            "id": "readJwglxtEnabled",
            "op": "storage_read",
            "key": "source_jwglxt_enabled",
            "saveAs": "jwglxtEnabled",
            "default": True,
        },
        {
            "id": "requireAnySource",
            "op": "assert",
            "input": "jwglxtEnabled",
            "equals": True,
            "message": "没有启用的数据源",
        },
        *copy.deepcopy(REQUIRE_TERM_STEPS),
        *copy.deepcopy(SESSION_PROBE_STEPS),
        {
            "id": "setSemesters",
            "op": "set",
            "value": [
                {
                    "id": "{{activeSemesterId}}",
                    "name": "{{activeSemesterName}}",
                    "startDate": "{{activeSemesterStartDate}}",
                    "totalWeeks": "{{activeSemesterTotalWeeks}}",
                }
            ],
            "saveAs": "semesters",
        },
        *copy.deepcopy(TIMETABLE_STEPS),
        *copy.deepcopy(EXAM_STEPS),
    ]
    if full:
        steps.extend(copy.deepcopy(GRADE_STEPS))
        steps.extend(copy.deepcopy(PLAN_PREVIEW_STEPS))
        for index, (step_id, save_as) in enumerate(
            (
                ("parsePlanRequired", "syncPlanRequired"),
                ("parsePlanElective", "syncPlanElective"),
                ("parsePlanOther", "syncPlanOther"),
            )
        ):
            steps.append(
                {
                    "id": step_id,
                    "op": "parse_table",
                    "input": "syncPlanPage",
                    "tableSelector": "table.table.text-center",
                    "tableIndex": index,
                    "columns": copy.deepcopy(PLAN_COLUMNS),
                    "saveAs": save_as,
                }
            )
    count_keys = ["courses", "sessions", "exams"]
    if full:
        count_keys.append("grades")
    for key in count_keys:
        steps.append(
            {
                "id": key + "Count",
                "op": "count_list",
                "input": key,
                "saveAs": key + "Count",
            }
        )
    if full:
        summary = (
            "全量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条、"
            "考试 {{examsCount}} 门、成绩 {{gradesCount}} 条；培养方案三表已获取（仅预览）；"
            "等待确认写回。"
        )
        mode = "全量同步"
        scope = "full"
    else:
        summary = (
            "轻量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条、"
            "考试 {{examsCount}} 门；等待确认写回。"
        )
        mode = "轻量同步"
        scope = "weekly"
    steps.extend(
        [
            {
                "id": "setSyncMode",
                "op": "set",
                "value": mode,
                "saveAs": "syncMode",
            },
            {
                "id": "setSyncScope",
                "op": "set",
                "value": scope,
                "saveAs": "syncScope",
            },
            {
                "id": "setSyncSummary",
                "op": "set",
                "value": summary,
                "saveAs": "syncSummary",
            },
            {"id": "setSyncDone", "op": "set", "value": "1", "saveAs": "syncDone"},
            {"id": "setWriteback", "op": "set", "value": True, "saveAs": "writeback"},
        ]
    )
    emit_keys = ["semesters", "courses", "sessions", "exams"]
    if full:
        emit_keys.append("grades")
    emit_keys.extend(["syncMode", "syncScope", "syncSummary", "syncDone", "writeback"])
    for key in emit_keys:
        steps.append(
            {
                "id": "emit" + key[0].upper() + key[1:],
                "op": "emit",
                "input": key,
                "saveAs": key,
            }
        )
    # Keep the 0.1.32 preview aliases for compatibility.
    for key in ["courses", "sessions", "exams"] + (["grades"] if full else []):
        steps.append(
            {
                "id": "emitPreview" + key[0].upper() + key[1:],
                "op": "emit",
                "input": key,
                "saveAs": "sync" + key[0].upper() + key[1:],
            }
        )
    return {"id": name, "steps": steps}


def build_flows(old_flows):
    flows = copy.deepcopy(old_flows)
    body = flows["flows"]
    for stale in ("refreshAuth", "smsLogin", "lightSync", "fullSync"):
        body.pop(stale, None)

    body["refreshSources"] = {
        "id": "refreshSources",
        "steps": [
            {
                "id": "readJwglxtEnabled",
                "op": "storage_read",
                "key": "source_jwglxt_enabled",
                "saveAs": "jwglxtEnabled",
                "default": True,
            },
            {
                "id": "countEnabled",
                "op": "map_value",
                "input": "jwglxtEnabled",
                "values": {"true": "1", "false": "0"},
                "default": "0",
                "saveAs": "jwglxtEnabledCount",
            },
            {
                "id": "borderTone",
                "op": "map_value",
                "input": "jwglxtEnabled",
                "values": {"true": "accent", "false": "card"},
                "default": "card",
                "saveAs": "jwglxtBorderTone",
            },
            {
                "id": "iconTone",
                "op": "map_value",
                "input": "jwglxtEnabled",
                "values": {"true": "accent", "false": "neutral"},
                "default": "neutral",
                "saveAs": "jwglxtIconTone",
            },
            {
                "id": "statusKey",
                "op": "set",
                "value": "{{syncResultNeedsLogin}}-{{syncResultOffline}}-{{syncResultStatus}}",
                "saveAs": "sourceStatusKey",
            },
            {
                "id": "statusLabel",
                "op": "map_value",
                "input": "sourceStatusKey",
                "values": {
                    "true-false-": "需要重新登录",
                    "true-false-success": "需要重新登录",
                    "true-false-cancelled": "需要重新登录",
                    "true-false-failed": "需要重新登录",
                    "true-true-": "需要重新登录",
                    "true-true-success": "需要重新登录",
                    "true-true-cancelled": "需要重新登录",
                    "true-true-failed": "需要重新登录",
                    "false-true-": "同步失败",
                    "false-true-success": "同步失败",
                    "false-true-cancelled": "同步失败",
                    "false-true-failed": "同步失败",
                    "false-false-success": "同步成功",
                    "false-false-cancelled": "未同步",
                    "false-false-failed": "同步失败",
                    "false-false-": "未同步",
                },
                "default": "未同步",
                "saveAs": "jwglxtStatusLabel",
            },
            {
                "id": "statusTone",
                "op": "map_value",
                "input": "sourceStatusKey",
                "values": {
                    "true-false-": "warning",
                    "true-false-success": "warning",
                    "true-false-cancelled": "warning",
                    "true-false-failed": "warning",
                    "true-true-": "warning",
                    "true-true-success": "warning",
                    "true-true-cancelled": "warning",
                    "true-true-failed": "warning",
                    "false-true-": "danger",
                    "false-true-success": "danger",
                    "false-true-cancelled": "danger",
                    "false-true-failed": "danger",
                    "false-false-success": "success",
                    "false-false-cancelled": "neutral",
                    "false-false-failed": "danger",
                    "false-false-": "neutral",
                },
                "default": "neutral",
                "saveAs": "jwglxtStatusTone",
            },
        ]
        + [
            {
                "id": "emit" + key[0].upper() + key[1:],
                "op": "emit",
                "input": key,
                "saveAs": key,
            }
            for key in (
                "jwglxtEnabled",
                "jwglxtEnabledCount",
                "jwglxtBorderTone",
                "jwglxtIconTone",
                "jwglxtStatusLabel",
                "jwglxtStatusTone",
            )
        ],
    }

    body["toggleJwglxt"] = {
        "id": "toggleJwglxt",
        "steps": [
            {
                "id": "saveJwglxtEnabled",
                "op": "storage_write",
                "key": "source_jwglxt_enabled",
                "input": "value",
            },
            {
                "id": "emitJwglxtEnabled",
                "op": "emit",
                "input": "value",
                "saveAs": "jwglxtEnabled",
            },
        ],
    }
    for source_id, label in (
        ("Aexp", "实验教务系统"),
        ("Matrix", "老教务系统"),
    ):
        body["toggle" + source_id] = {
            "id": "toggle" + source_id,
            "steps": [
                {
                    "id": "setNotice",
                    "op": "set",
                    "value": "当前版本暂未接入" + label + "，暂不可同步",
                    "saveAs": "sourceNotice",
                },
                {
                    "id": "emitNotice",
                    "op": "emit",
                    "input": "sourceNotice",
                    "saveAs": "sourceNotice",
                },
            ],
        }

    body["sendSmsCode"] = {
        "id": "sendSmsCode",
        "steps": [
            {
                "id": "checkPhone",
                "op": "assert",
                "input": "phone",
                "matches": "^1[3-9]\\d{9}$",
                "message": "请输入正确的 11 位手机号",
            },
            {
                "id": "sendCode",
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
                "id": "extractSuccess",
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
                "message": "发送失败，请检查手机号或稍后重试",
            },
            {
                "id": "setInfo",
                "op": "set",
                "value": "动态码已发送，请查收短信",
                "saveAs": "smsInfoValue",
            },
            {"id": "setError", "op": "set", "value": "", "saveAs": "smsErrorValue"},
            {"id": "emitInfo", "op": "emit", "input": "smsInfoValue", "saveAs": "smsInfo"},
            {"id": "emitError", "op": "emit", "input": "smsErrorValue", "saveAs": "smsError"},
        ],
    }

    body["loginWithSms"] = {
        "id": "loginWithSms",
        "steps": [
            {
                "id": "checkPhone",
                "op": "assert",
                "input": "phone",
                "matches": "^1[3-9]\\d{9}$",
                "message": "请输入正确的 11 位手机号",
            },
            {
                "id": "checkCode",
                "op": "assert",
                "input": "code",
                "matches": "^[0-9]{4,8}$",
                "message": "请输入短信里的动态码",
            },
            {
                "id": "openLoginPage",
                "op": "request",
                "method": "GET",
                "url": CAS_LOGIN,
                "headers": {"User-Agent": UA_MOBILE},
                "responseType": "html",
                "saveAs": "loginPage",
                "saveUrlAs": "loginUrl",
            },
            {
                "id": "hasSmsForm",
                "op": "assert",
                "input": "loginPage",
                "contains": "dynamicCode",
                "message": "统一身份认证短信登录暂不可用，请稍后重试",
            },
            {
                "id": "extractExecution",
                "op": "extract",
                "input": "loginPage",
                "format": "html",
                "selector": "input[name=\"execution\"]",
                "attribute": "value",
                "saveAs": "execution",
            },
            {
                "id": "submitLogin",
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
                    "execution": "{{execution}}",
                    "_eventId": "submit",
                    "lm": "dynamicLogin",
                    "geolocation": "",
                },
                "responseType": "html",
                "saveAs": "loginResult",
                "saveUrlAs": "finalUrl",
                "saveStatusAs": "loginStatus",
            },
            {
                "id": "rejectLoginForm",
                "op": "assert",
                "input": "loginResult",
                "notContains": "dynamicCode",
                "message": "账号或动态码不正确",
            },
            {
                "id": "rejectCaptcha",
                "op": "assert",
                "input": "loginResult",
                "notContains": "请输入验证码",
                "message": "统一身份认证要求图形验证码，请稍后重试",
            },
            {
                "id": "landedOnJwxt",
                "op": "assert",
                "input": "finalUrl",
                "contains": "jwxt.swust.edu.cn",
                "message": "登录未通过，请检查手机号与动态码",
            },
            {
                "id": "verifyMenuApi",
                "op": "request",
                "method": "GET",
                "url": JW_MENU,
                "headers": {"User-Agent": UA_DESKTOP},
                "responseType": "text",
                "saveAs": "sessionPage",
            },
            {
                "id": "verifyNoLogin",
                "op": "assert",
                "input": "sessionPage",
                "notContains": "login_slogin",
                "message": "登录状态未建立，请检查手机号与动态码后重试",
            },
            {
                "id": "verifyMenuMarkers",
                "op": "assert",
                "input": "sessionPage",
                "contains": "gnmkmc",
                "message": "登录状态未建立，请检查手机号与动态码后重试",
            },
            {
                "id": "activateSession",
                "op": "session_activate",
                "input": "phone",
                "saveAs": "authPhoneMasked",
            },
            {
                "id": "setAuthenticated",
                "op": "set",
                "value": "1",
                "saveAs": "authenticatedValue",
            },
            {
                "id": "setLoginSucceeded",
                "op": "set",
                "value": "1",
                "saveAs": "loginSucceededValue",
            },
            {
                "id": "setAfterFull",
                "op": "set",
                "value": "fullSync",
                "saveAs": "afterLoginFullValue",
            },
            {
                "id": "setAfterWeekly",
                "op": "set",
                "value": "lightSync",
                "saveAs": "afterLoginWeeklyValue",
            },
            {"id": "clearInfo", "op": "set", "value": "", "saveAs": "smsInfoValue"},
            {"id": "clearError", "op": "set", "value": "", "saveAs": "smsErrorValue"},
            {
                "id": "emitAuthenticated",
                "op": "emit",
                "input": "authenticatedValue",
                "saveAs": "authenticated",
            },
            {
                "id": "emitPhone",
                "op": "emit",
                "input": "authPhoneMasked",
                "saveAs": "authPhoneMasked",
            },
            {
                "id": "emitLoginSucceeded",
                "op": "emit",
                "input": "loginSucceededValue",
                "saveAs": "loginSucceeded",
            },
            {
                "id": "emitAfterFull",
                "op": "emit",
                "input": "afterLoginFullValue",
                "saveAs": "afterLoginFullAction",
            },
            {
                "id": "emitAfterWeekly",
                "op": "emit",
                "input": "afterLoginWeeklyValue",
                "saveAs": "afterLoginWeeklyAction",
            },
            {"id": "emitInfo", "op": "emit", "input": "smsInfoValue", "saveAs": "smsInfo"},
            {"id": "emitError", "op": "emit", "input": "smsErrorValue", "saveAs": "smsError"},
        ],
    }

    body["signOut"] = {
        "id": "signOut",
        "steps": [
            {"id": "clearHostSession", "op": "session_logout"},
            {"id": "setAuthEmpty", "op": "set", "value": "", "saveAs": "authEmpty"},
            {"id": "setLoginEmpty", "op": "set", "value": "", "saveAs": "loginEmpty"},
            {"id": "setInfoEmpty", "op": "set", "value": "", "saveAs": "infoEmpty"},
            {"id": "setErrorEmpty", "op": "set", "value": "", "saveAs": "errorEmpty"},
            {
                "id": "emitAuthenticated",
                "op": "emit",
                "input": "authEmpty",
                "saveAs": "authenticated",
            },
            {
                "id": "emitPhone",
                "op": "emit",
                "input": "authEmpty",
                "saveAs": "authPhoneMasked",
            },
            {
                "id": "emitLoginSucceeded",
                "op": "emit",
                "input": "loginEmpty",
                "saveAs": "loginSucceeded",
            },
            {"id": "emitInfo", "op": "emit", "input": "infoEmpty", "saveAs": "smsInfo"},
            {"id": "emitError", "op": "emit", "input": "errorEmpty", "saveAs": "smsError"},
        ],
    }

    body["lightSync"] = build_sync_flow("lightSync", full=False)
    body["fullSync"] = build_sync_flow("fullSync", full=True)
    return flows


def build_manifest(old_manifest):
    manifest = copy.deepcopy(old_manifest)
    manifest["version"] = "0.1.33"
    manifest["description"] = (
        "外部插件运行时 v2 校务：数据源页复刻 v5.1.1（统一身份认证短信登录、"
        "账号状态/重验/退出、数据源开关与旧系统分组、轻量/全量同步及确认写回）；"
        "新教务为真实可用数据源，实验教务与老教务按未接入如实标注。"
    )
    manifest["features"] = [
        "数据源页（账号卡/重验退出/来源开关/旧系统分组/轻量全量同步）",
        "统一身份认证短信登录（手机号+动态码、获取动态码、60 秒倒计时）",
        "登录后按推荐范围自动首次同步（经确认写回）",
        "新教务真实查询与确认写回（课表/考试/成绩；培养方案预览）",
        "实验教务/老教务按未接入如实标注",
        "综合主页分组与内置浏览器入口（0.1.32 保留）",
        "新版教务原生只读查询（服务清单/评价/选课/培养方案）",
        "成绩与考试主页（v2 重制）",
        "data.read 只读课表数据快照",
        "创新实践班 25 班分组、搜索与详情（v2 重制）",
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
