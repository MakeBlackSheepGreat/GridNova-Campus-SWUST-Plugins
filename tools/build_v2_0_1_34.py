#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build cn.swust.campus-v2 0.1.34 from the immutable 0.1.33 files.

0.1.34 adds real, independently triggerable AEXP and matrix source flows,
keeps the data-source page switches truthful, and hardens jwglxt sync for
canonicalized packages, non-standard rows and empty lists.

The script only reads 0.1.33 and writes 0.1.34; it never modifies old releases
and never reads or writes key material.
"""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.33"
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.34"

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
CAS_SERVICE_AEXP = (
    "https://cas.swust.edu.cn/authserver/login"
    "?service=https%3A%2F%2Fsjjx.dean.swust.edu.cn%2Fswust%2F"
)
CAS_SERVICE_MATRIX = (
    "https://cas.swust.edu.cn/authserver/login"
    "?service=https%3A%2F%2Fmatrix.dean.swust.edu.cn"
    "%2FacadmicManager%2Findex.cfm%3Fevent%3DstudentPortal%3ADEFAULT_EVENT"
)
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
AEXP_ORIGIN = "https://sjjx.dean.swust.edu.cn"
AEXP_INDEX = AEXP_ORIGIN + "/aexp/stuIndex.jsp"
AEXP_LEFT = AEXP_ORIGIN + "/aexp/stuLeft.jsp"
AEXP_TIMETABLE = AEXP_ORIGIN + "/teachn/teachnAction/index.action"
MATRIX_ORIGIN = "https://matrix.dean.swust.edu.cn"
MATRIX_PORTAL = (
    MATRIX_ORIGIN
    + "/acadmicManager/index.cfm?event=studentPortal%3ADEFAULT_EVENT"
)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(path, obj):
    path.write_text(
        json.dumps(obj, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


# ---------------------------------------------------------------------------
# views
# ---------------------------------------------------------------------------


def walk(node):
    if isinstance(node, list):
        for item in node:
            yield from walk(item)
    elif isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)


def build_views(old_views):
    views = copy.deepcopy(old_views)
    auth = views["pages"]["auth"]
    auth["actions"].update(
        {
            "syncJwglxtLight": "syncJwglxtLight",
            "syncJwglxtFull": "syncJwglxtFull",
            "syncAexpLight": "syncAexpLight",
            "syncAexpFull": "syncAexpFull",
            "syncMatrixFull": "syncMatrixFull",
            "lightSync": "syncJwglxtLight",
            "fullSync": "syncJwglxtFull",
        }
    )
    auth["sourceSync"] = {
        "lightSync": [
            {
                "action": "syncJwglxtLight",
                "sourceId": "jwglxt",
                "enabledField": "jwglxtEnabled",
            },
            {
                "action": "syncAexpLight",
                "sourceId": "aexp",
                "enabledField": "aexpEnabled",
            },
        ],
        "fullSync": [
            {
                "action": "syncJwglxtFull",
                "sourceId": "jwglxt",
                "enabledField": "jwglxtEnabled",
            },
            {
                "action": "syncAexpFull",
                "sourceId": "aexp",
                "enabledField": "aexpEnabled",
            },
            {
                "action": "syncMatrixFull",
                "sourceId": "matrix",
                "enabledField": "matrixEnabled",
            },
        ],
    }
    # Replace unavailable cards with real switchable AEXP/matrix cards.
    root = auth["root"]
    for node in walk(root):
        if node.get("type") == "switchRow" and node.get("label") == "实验教务系统":
            node.update(
                {
                    "iconTone": "success",
                    "iconToneField": "aexpIconTone",
                    "badge": "{{aexpStatusLabel}}",
                    "badgeTone": "neutral",
                    "badgeToneField": "aexpStatusTone",
                    "valueField": "aexpEnabled",
                    "action": "toggleAexp",
                }
            )
            node.pop("value", None)
            node.pop("enabled", None)
        if node.get("type") == "switchRow" and node.get("label") == "老教务系统":
            node.update(
                {
                    "iconTone": "accent",
                    "iconToneField": "matrixIconTone",
                    "badge": "{{matrixStatusLabel}}",
                    "badgeTone": "neutral",
                    "badgeToneField": "matrixStatusTone",
                    "valueField": "matrixEnabled",
                    "action": "toggleMatrix",
                }
            )
            node.pop("value", None)
            node.pop("enabled", None)
        if node.get("type") == "styledText":
            value = node.get("value")
            if isinstance(value, str):
                if value == "{{jwglxtEnabledCount}} / 3 已启用":
                    node["value"] = "{{sourceCountText}} / 3 已启用"
                if value.startswith("当前版本暂未接入"):
                    node["value"] = ""

    def clean_empty_text(node):
        if isinstance(node, list):
            return [clean_empty_text(x) for x in node if not _empty_stale_text(x)]
        if isinstance(node, dict):
            out = {}
            for k, v in node.items():
                if isinstance(v, list):
                    v = [x for x in v if not _empty_stale_text(x)]
                out[k] = clean_empty_text(v) if k in ("children",) else v
            return out
        return node

    def _empty_stale_text(value):
        return (
            isinstance(value, dict)
            and value.get("type") == "styledText"
            and isinstance(value.get("value"), str)
            and (
                value.get("value", "").startswith("当前版本暂未接入")
                or value.get("value", "") == ""
            )
        )

    auth["root"] = clean_empty_text(root)
    return views


# ---------------------------------------------------------------------------
# flow helpers
# ---------------------------------------------------------------------------


def opt(var, default, save_as):
    return {
        "id": "default" + save_as[0].upper() + save_as[1:],
        "op": "default_var",
        "input": var,
        "default": default,
        "saveAs": save_as,
    }


def require_term_steps():
    return [
        {
            "id": "requireSemester",
            "op": "assert",
            "input": "activeSemesterId",
            "matches": "^\\d{4}-\\d{4}-[123]$",
            "message": "当前学期不可用，请先在应用中选择学期",
        },
        opt("activeSemesterName", "", "semesterNameSafe"),
        opt("activeSemesterStartDate", "", "semesterStartDateSafe"),
        opt("activeSemesterTotalWeeks", 20, "semesterTotalWeeksSafe"),
        {
            "id": "setSemesters",
            "op": "set",
            "value": [
                {
                    "id": "{{activeSemesterId}}",
                    "name": "{{semesterNameSafe}}",
                    "startDate": "{{semesterStartDateSafe}}",
                    "totalWeeks": "{{semesterTotalWeeksSafe}}",
                }
            ],
            "saveAs": "semesters",
        },
    ]


def jw_session_probe_steps():
    return [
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
            "id": "requireSessionHost",
            "op": "assert",
            "input": "sessionUrl",
            "contains": "jwxt.swust.edu.cn",
            "message": "登录状态已失效，请重新验证手机号",
        },
        {
            "id": "requireSessionNoLogin",
            "op": "assert",
            "input": "sessionPage",
            "notContains": "login_slogin",
            "message": "登录状态已失效，请重新验证手机号",
        },
    ]


def term_extract_steps():
    return [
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


def append_all(inputs, save_as, unique_by=None):
    step = {
        "id": "append" + save_as[0].upper() + save_as[1:],
        "op": "append_list",
        "inputs": inputs,
        "saveAs": save_as,
    }
    if unique_by:
        step["uniqueBy"] = unique_by
    return step


def filter_not_empty(step_id, source, field, save_as):
    return {
        "id": step_id,
        "op": "filter_list",
        "input": source,
        "field": field,
        "notEmpty": True,
        "saveAs": save_as,
    }


def filter_matches(step_id, source, field, pattern, save_as):
    return {
        "id": step_id,
        "op": "filter_list",
        "input": source,
        "field": field,
        "matches": pattern,
        "saveAs": save_as,
    }


def count_emit(flow_prefix, keys, emits):
    steps = []
    for key in keys:
        steps.append(
            {
                "id": "count" + key[0].upper() + key[1:],
                "op": "count_list",
                "input": key,
                "saveAs": key + "Count",
            }
        )
    return steps


def emit_steps(emits):
    return [
        {
            "id": "emit" + out[0].upper() + out[1:],
            "op": "emit",
            "input": var,
            "saveAs": out,
        }
        for var, out in emits
    ]


def build_jwglxt_sync(name, full):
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
        *require_term_steps(),
        *term_extract_steps(),
        *jw_session_probe_steps(),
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
            "id": "mapCoursesRaw",
            "op": "map_records",
            "input": "syncSchedule",
            "items": "kbList",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "coursesRaw",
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
        filter_not_empty("filterCourseId", "coursesRaw", "id", "courses0"),
        filter_not_empty("filterCourseName", "courses0", "name", "courses1"),
        {
            "id": "dedupeCourses",
            "op": "append_list",
            "inputs": ["courses1"],
            "uniqueBy": "id",
            "saveAs": "courses",
        },
        {
            "id": "mapSessionsRaw",
            "op": "map_records",
            "input": "syncSchedule",
            "items": "kbList",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "sessionsRaw",
            "fields": {
                "courseId": {"path": "kch", "type": "string", "default": ""},
                "courseName": {"path": "kcmc", "type": "string", "default": ""},
                "semesterId": {
                    "value": "{{activeSemesterId}}",
                    "type": "string",
                },
                "weekday": {
                    "path": "xqj",
                    "regex": "([0-9]+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "startSlot": {
                    "path": "jc",
                    "regex": "^(\\d+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "endSlot": {
                    "path": "jc",
                    "regex": "-(\\d+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "weeks": {"path": "zcd", "type": "weeks", "default": "1"},
                "location": {"path": "cdmc", "type": "string", "default": ""},
                "teacher": {"path": "xm", "type": "string", "default": ""},
            },
        },
        filter_not_empty("filterSessionCourse", "sessionsRaw", "courseId", "sessions0"),
        filter_not_empty("filterSessionCourseName", "sessions0", "courseName", "sessions1"),
        filter_matches("filterSessionWeekday", "sessions1", "weekday", "^[1-7]$", "sessions2"),
        filter_matches(
            "filterSessionStart",
            "sessions2",
            "startSlot",
            "^([1-9]|1[0-9]|2[0-4])$",
            "sessions3",
        ),
        filter_matches(
            "filterSessionEnd",
            "sessions3",
            "endSlot",
            "^([1-9]|1[0-9]|2[0-4])$",
            "sessions4",
        ),
        filter_not_empty("filterSessionWeeks", "sessions4", "weeks", "sessions"),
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
            "id": "mapExamsRaw",
            "op": "map_records",
            "input": "syncExamPage",
            "items": "items",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "examsRaw",
            "fields": {
                "yearStart": {
                    "path": "xnm",
                    "regex": "(\\d{4})",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "yearEnd": {
                    "path": "xnm",
                    "regex": "(\\d{4})",
                    "group": 1,
                    "offset": 1,
                    "type": "int",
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
                    "regex": "(\\d{1,2}:\\d{2})",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "endTime": {
                    "path": "kssj",
                    "regex": "\\d{1,2}:\\d{2}\\s*[-~至到]\\s*(\\d{1,2}:\\d{2})",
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
        filter_not_empty("filterExamCourse", "examsRaw", "courseName", "exams1"),
        filter_matches(
            "filterExamSemester",
            "exams1",
            "semesterId",
            "^\\d{4}-\\d{4}-[123]$",
            "exams",
        ),
    ]
    if full:
        steps.extend(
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
                    "id": "mapGradesRaw",
                    "op": "map_records",
                    "input": "syncGradePage",
                    "items": "items",
                    "itemsMissingAsEmpty": True,
                    "skipNonMapItems": True,
                    "saveAs": "gradesRaw",
                    "fields": {
                        "yearStart": {
                            "path": "xnm",
                            "regex": "(\\d{4})",
                            "group": 1,
                            "type": "int",
                            "default": 0,
                        },
                        "yearEnd": {
                            "path": "xnm",
                            "regex": "(\\d{4})",
                            "group": 1,
                            "offset": 1,
                            "type": "int",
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
                        "courseName": {
                            "path": "kcmc",
                            "type": "string",
                            "default": "",
                        },
                        "courseCode": {
                            "path": "kch",
                            "type": "string",
                            "default": "",
                        },
                        "credit": {
                            "path": "xf",
                            "type": "auto",
                            "default": None,
                        },
                        "score": {
                            "path": "cj",
                            "type": "auto",
                            "default": None,
                        },
                        "scoreText": {
                            "path": "cj",
                            "type": "string",
                            "default": "",
                        },
                        "gradePoint": {
                            "path": "jd",
                            "type": "auto",
                            "default": None,
                        },
                        "courseType": {
                            "path": "kcxzmc",
                            "type": "string",
                            "default": "",
                        },
                        "nature": {
                            "path": "kcbj",
                            "type": "string",
                            "default": "",
                        },
                        "examType": {
                            "path": "khfsmc",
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
                filter_not_empty("filterGradeCourse", "gradesRaw", "courseName", "grades1"),
                filter_matches(
                    "filterGradeSemester",
                    "grades1",
                    "semesterId",
                    "^\\d{4}-\\d{4}-[123]$",
                    "grades",
                ),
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
                    "input": "syncPlanUrl",
                    "contains": "jwxt.swust.edu.cn",
                    "message": "登录状态已失效，请重新验证手机号",
                },
                {
                    "id": "parsePlanRequired",
                    "op": "parse_table",
                    "input": "syncPlanPage",
                    "tableSelector": "table.table.text-center",
                    "tableIndex": 0,
                    "columns": {
                        "studyStatus": "修读状态",
                        "courseName": "课程名称",
                        "courseType": "课程性质",
                        "credit": "学分",
                        "category": "课程类别",
                        "score": "成绩",
                        "gradePoint": "绩点",
                        "suggestedYear": "建议修读学年",
                    },
                    "saveAs": "syncPlanRequired",
                },
                {
                    "id": "parsePlanElective",
                    "op": "parse_table",
                    "input": "syncPlanPage",
                    "tableSelector": "table.table.text-center",
                    "tableIndex": 1,
                    "columns": {
                        "studyStatus": "修读状态",
                        "courseName": "课程名称",
                        "courseType": "课程性质",
                        "credit": "学分",
                        "category": "课程类别",
                        "score": "成绩",
                        "gradePoint": "绩点",
                        "suggestedYear": "建议修读学年",
                    },
                    "saveAs": "syncPlanElective",
                },
                {
                    "id": "parsePlanOther",
                    "op": "parse_table",
                    "input": "syncPlanPage",
                    "tableSelector": "table.table.text-center",
                    "tableIndex": 2,
                    "columns": {
                        "studyStatus": "修读状态",
                        "courseName": "课程名称",
                        "courseType": "课程性质",
                        "credit": "学分",
                        "category": "课程类别",
                        "score": "成绩",
                        "gradePoint": "绩点",
                        "suggestedYear": "建议修读学年",
                    },
                    "saveAs": "syncPlanOther",
                },
            ]
        )
    data_keys = ["courses", "sessions", "exams"] + (["grades"] if full else [])
    steps.extend(
        [
            append_all([("courses"), ("sessions"), ("exams")]
                       + (["grades"] if full else []), "jwglxtAnyRows"),
            {
                "id": "requireAnyData",
                "op": "assert",
                "input": "jwglxtAnyRows",
                "empty": False,
                "message": "未获取到可写回的新教务数据（课表/考试/成绩为空或格式未识别），请稍后重试",
            },
        ]
    )
    steps.extend(count_emit(name, data_keys, []))
    mode = "全量同步" if full else "轻量同步"
    scope = "full" if full else "weekly"
    if full:
        summary = (
            "全量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条、"
            "考试 {{examsCount}} 门、成绩 {{gradesCount}} 条；培养方案三表仅预览；等待确认写回。"
        )
    else:
        summary = (
            "轻量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条、"
            "考试 {{examsCount}} 门；等待确认写回。"
        )
    steps.extend(
        [
            {"id": "setSyncMode", "op": "set", "value": mode, "saveAs": "syncMode"},
            {"id": "setSyncScope", "op": "set", "value": scope, "saveAs": "syncScope"},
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
    emits = [("semesters", "semesters")]
    for key in data_keys:
        emits.append((key, key))
    emits.extend(
        [
            ("syncMode", "syncMode"),
            ("syncScope", "syncScope"),
            ("syncSummary", "syncSummary"),
            ("syncDone", "syncDone"),
            ("writeback", "writeback"),
        ]
    )
    for key in data_keys:
        emits.append((key, "sync" + key[0].upper() + key[1:]))
    steps.extend(emit_steps(emits))
    return {"id": name, "steps": steps}


def build_aexp_sync(name, full):
    steps = [
        {
            "id": "readAexpEnabled",
            "op": "storage_read",
            "key": "source_aexp_enabled",
            "saveAs": "aexpEnabled",
            "default": True,
        },
        {
            "id": "requireAexpEnabled",
            "op": "assert",
            "input": "aexpEnabled",
            "equals": True,
            "message": "实验教务系统未启用",
        },
        *require_term_steps(),
        {
            "id": "aexpCas",
            "op": "request",
            "method": "GET",
            "url": CAS_SERVICE_AEXP,
            "headers": {"User-Agent": UA_MOBILE},
            "responseType": "html",
            "saveAs": "aexpCasPage",
            "saveUrlAs": "aexpCasUrl",
        },
        {
            "id": "aexpCasLanding",
            "op": "assert",
            "input": "aexpCasUrl",
            "contains": "sjjx.dean.swust.edu.cn",
            "message": "登录状态已失效，请重新验证手机号",
        },
        {
            "id": "aexpWarmIndex",
            "op": "request",
            "method": "GET",
            "url": AEXP_INDEX,
            "headers": {"User-Agent": UA_DESKTOP, "Referer": AEXP_INDEX},
            "responseType": "html",
            "saveAs": "aexpIndexPage",
        },
        {
            "id": "aexpWarmLeft",
            "op": "request",
            "method": "GET",
            "url": AEXP_LEFT,
            "headers": {"User-Agent": UA_DESKTOP, "Referer": AEXP_INDEX},
            "responseType": "html",
            "saveAs": "aexpLeftPage",
        },
        {
            "id": "aexpPages",
            "op": "http_pages",
            "firstUrl": (
                AEXP_TIMETABLE
                + "?currTeachCourseCode=%25&currWeek=%25"
                "&currYearterm={{activeSemesterId}}"
            ),
            "nextUrlTemplate": (
                AEXP_TIMETABLE
                + "?page.pageNum={{page}}&currTeachCourseCode=%25"
                "&currWeek=%25&currYearterm={{activeSemesterId}}"
            ),
            "pageStart": 2,
            "maxPages": 12,
            "totalPattern": "共\\s*(\\d+)\\s*页",
            "stopIfContainsAny": [
                "暂无数据",
                "暂无记录",
                "没有记录",
                "登录超时",
                "越权访问",
            ],
            "headers": {"User-Agent": UA_DESKTOP, "Referer": AEXP_LEFT},
            "responseType": "html",
            "savePagesAs": "aexpPageBodies",
            "saveHtmlAs": "aexpHtml",
            "saveCountAs": "aexpPageCount",
        },
        {
            "id": "aexpNoLoginTimeout",
            "op": "assert",
            "input": "aexpHtml",
            "notContains": "登录超时",
            "message": "实验教务会话已失效，请重新验证手机号",
        },
        {
            "id": "aexpNoForbidden",
            "op": "assert",
            "input": "aexpHtml",
            "notContains": "越权访问",
            "message": "实验教务初始化失败（越权访问），请稍后重试",
        },
        {
            "id": "parseAexpRows",
            "op": "parse_tables",
            "input": "aexpPageBodies",
            "tableSelector": "table.tablelist",
            "columns": {
                "courseName": ["课程名称", "课程"],
                "project": ["项目名称", "项目"],
                "timeText": ["上课时间", "时间"],
                "place": ["上课地点", "地点"],
                "teacher": ["指导老师", "教师"],
            },
            "all": True,
            "allowEmpty": True,
            "saveAs": "aexpRowsRaw",
        },
        filter_matches(
            "filterAexpTime",
            "aexpRowsRaw",
            "timeText",
            "[0-9]+\\s*周.*星期[一二三四五六日天].*[0-9]+\\s*-\\s*[0-9]+\\s*节",
            "aexpRows1",
        ),
        filter_not_empty("filterAexpCourse", "aexpRows1", "courseName", "aexpRows"),
        {
            "id": "mapAexpCoursesRaw",
            "op": "map_records",
            "input": "aexpRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "aexpCoursesRaw",
            "fields": {
                "semesterId": {
                    "value": "{{activeSemesterId}}",
                    "type": "string",
                },
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "id": {
                    "value": "{{activeSemesterId}}|{{courseName}}",
                    "type": "string",
                },
                "name": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "teacher": {
                    "path": "teacher",
                    "type": "string",
                    "default": "",
                },
                "remark": {
                    "path": "project",
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "dedupeAexpCourses",
            "op": "append_list",
            "inputs": ["aexpCoursesRaw"],
            "uniqueBy": "id",
            "saveAs": "aexpCourses",
        },
        {
            "id": "mapAexpSessionsRaw",
            "op": "map_records",
            "input": "aexpRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "aexpSessionsRaw",
            "fields": {
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "courseId": {
                    "value": "{{activeSemesterId}}|{{courseName}}",
                    "type": "string",
                },
                "semesterId": {
                    "value": "{{activeSemesterId}}",
                    "type": "string",
                },
                "weekday": {
                    "path": "timeText",
                    "regex": "星期([一二三四五六日天])",
                    "group": 1,
                    "map": {
                        "一": "1",
                        "二": "2",
                        "三": "3",
                        "四": "4",
                        "五": "5",
                        "六": "6",
                        "日": "7",
                        "天": "7",
                    },
                    "type": "int",
                    "default": 0,
                },
                "startSlot": {
                    "path": "timeText",
                    "regex": "(\\d+)\\s*-\\s*(\\d+)\\s*节",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "endSlot": {
                    "path": "timeText",
                    "regex": "(\\d+)\\s*-\\s*(\\d+)\\s*节",
                    "group": 2,
                    "type": "int",
                    "default": 0,
                },
                "week": {
                    "path": "timeText",
                    "regex": "第?([1-9][0-9]?)\\s*周",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "weeks": {"value": "{{week}}", "type": "string"},
                "location": {
                    "path": "place",
                    "type": "string",
                    "default": "",
                },
                "teacher": {
                    "path": "teacher",
                    "type": "string",
                    "default": "",
                },
                "topic": {
                    "path": "project",
                    "type": "string",
                    "default": "",
                },
            },
        },
        filter_matches("filterAexpWeekday", "aexpSessionsRaw", "weekday", "^[1-7]$", "aexpS1"),
        filter_matches(
            "filterAexpStart",
            "aexpS1",
            "startSlot",
            "^([1-9]|1[0-9]|2[0-4])$",
            "aexpS2",
        ),
        filter_matches(
            "filterAexpEnd",
            "aexpS2",
            "endSlot",
            "^([1-9]|1[0-9]|2[0-4])$",
            "aexpS3",
        ),
        filter_matches("filterAexpWeeks", "aexpS3", "weeks", "^[1-9][0-9]?$", "aexpSessions"),
        append_all(["aexpCourses", "aexpSessions"], "aexpAnyRows"),
        {
            "id": "requireAexpData",
            "op": "assert",
            "input": "aexpAnyRows",
            "empty": False,
            "message": "未从实验教务系统识别出可写回的实验课程/时段数据",
        },
        {"id": "countAexpCourses", "op": "count_list", "input": "aexpCourses", "saveAs": "aexpCoursesCount"},
        {"id": "countAexpSessions", "op": "count_list", "input": "aexpSessions", "saveAs": "aexpSessionsCount"},
        {"id": "setSyncMode", "op": "set", "value": "全量同步" if full else "轻量同步", "saveAs": "syncMode"},
        {"id": "setSyncScope", "op": "set", "value": "full" if full else "weekly", "saveAs": "syncScope"},
        {
            "id": "setSyncSummary",
            "op": "set",
            "value": (
                ("实验教务全量同步查询完成：当前学期实验课程 {{aexpCoursesCount}} 门、"
                 "实验时段 {{aexpSessionsCount}} 条（单 flow 预算上限 16，历史学期未覆盖）；"
                 "等待确认写回。")
                if full
                else
                ("实验教务轻量同步查询完成：当前学期实验课程 {{aexpCoursesCount}} 门、"
                 "实验时段 {{aexpSessionsCount}} 条；等待确认写回。")
            ),
            "saveAs": "syncSummary",
        },
        {"id": "setSyncDone", "op": "set", "value": "1", "saveAs": "syncDone"},
        {"id": "setWriteback", "op": "set", "value": True, "saveAs": "writeback"},
        {"id": "setSourceId", "op": "set", "value": "aexp", "saveAs": "sourceIdValue"},
    ]
    # emit standard keys: courses/sessions use aexp mapped lists; semesters set above.
    steps.extend(
        emit_steps(
            [
                ("semesters", "semesters"),
                ("courses", "courses"),
                ("sessions", "sessions"),
                ("syncCourses", "syncCourses"),
                ("syncSessions", "syncSessions"),
                ("syncMode", "syncMode"),
                ("syncScope", "syncScope"),
                ("syncSummary", "syncSummary"),
                ("syncDone", "syncDone"),
                ("writeback", "writeback"),
                ("sourceIdValue", "sourceId"),
            ]
        )
    )
    # Replace emit sources for courses/sessions to use aexpCourses/aexpSessions.
    for step in steps:
        if step["op"] == "emit" and step["saveAs"] in (
            "courses",
            "sessions",
            "syncCourses",
            "syncSessions",
        ):
            step["input"] = (
                "aexpCourses"
                if step["saveAs"] in ("courses", "syncCourses")
                else "aexpSessions"
            )
    return {"id": name, "steps": steps}


def build_matrix_full():
    grade_columns = {
        "courseName": ["课程名称", "课程名", "课程"],
        "courseCode": {"aliases": ["课程代码", "课程号", "课程编号"], "optional": True},
        "credit": {"aliases": ["学分"], "optional": True},
        "scoreText": ["成绩", "分数"],
        "gradePoint": {"aliases": ["绩点"], "optional": True},
        "courseType": {"aliases": ["课程性质", "性质", "类别"], "optional": True},
        "examType": {"aliases": ["考试性质", "考核方式", "考核"], "optional": True},
    }
    exam_columns = {
        "courseName": ["课程名称", "课程"],
        "examTime": ["考试时间", "时间"],
        "location": {"aliases": ["考试地点", "考场", "地点"], "optional": True},
        "seatNo": {"aliases": ["座位号", "座位"], "optional": True},
    }
    steps = [
        {
            "id": "readMatrixEnabled",
            "op": "storage_read",
            "key": "source_matrix_enabled",
            "saveAs": "matrixEnabled",
            "default": False,
        },
        {
            "id": "requireMatrixEnabled",
            "op": "assert",
            "input": "matrixEnabled",
            "equals": True,
            "message": "老教务系统未启用",
        },
        *require_term_steps(),
        {
            "id": "matrixCas",
            "op": "request",
            "method": "GET",
            "url": CAS_SERVICE_MATRIX,
            "headers": {"User-Agent": UA_MOBILE},
            "responseType": "html",
            "saveAs": "matrixPortalHtml",
            "saveUrlAs": "matrixPortalUrl",
        },
        {
            "id": "matrixCasLanding",
            "op": "assert",
            "input": "matrixPortalUrl",
            "contains": "matrix.dean.swust.edu.cn",
            "message": "登录状态已失效，请重新验证手机号",
        },
        {
            "id": "matrixNoLogin",
            "op": "assert",
            "input": "matrixPortalHtml",
            "notContains": "name=\"password\"",
            "message": "登录状态已失效，请重新验证手机号",
        },
        {
            "id": "matrixExtractLinks",
            "op": "extract_links",
            "input": "matrixPortalHtml",
            "baseUrl": MATRIX_PORTAL,
            "selector": "a[href]",
            "includeTextAny": ["课表", "课程表", "成绩", "考试", "安排", "查询", "学生课表", "学期"],
            "excludeUrlContains": ["logout", "javascript:"],
            "max": 8,
            "saveAs": "matrixLinks",
        },
        {
            "id": "matrixFetchLinks",
            "op": "fetch_urls",
            "input": "matrixLinks",
            "headers": {"User-Agent": UA_DESKTOP},
            "responseType": "html",
            "max": 8,
            "saveAs": "matrixPages",
        },
        {
            "id": "parseMatrixGradesPortal",
            "op": "parse_tables",
            "input": "matrixPortalHtml",
            "tableSelector": "table",
            "columns": copy.deepcopy(grade_columns),
            "all": True,
            "allowEmpty": True,
            "saveAs": "matrixGradesPortal",
        },
        {
            "id": "parseMatrixGradesPages",
            "op": "parse_tables",
            "input": "matrixPages",
            "tableSelector": "table",
            "columns": copy.deepcopy(grade_columns),
            "all": True,
            "allowEmpty": True,
            "saveAs": "matrixGradesPages",
        },
        append_all(
            ["matrixGradesPortal", "matrixGradesPages"],
            "matrixGradeRowsRaw",
        ),
        filter_not_empty(
            "filterMatrixGradeName",
            "matrixGradeRowsRaw",
            "courseName",
            "matrixGradeRows1",
        ),
        filter_not_empty(
            "filterMatrixGradeScore",
            "matrixGradeRows1",
            "scoreText",
            "matrixGradeRows",
        ),
        {
            "id": "mapMatrixGrades",
            "op": "map_records",
            "input": "matrixGradeRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "gradesRaw",
            "fields": {
                "semesterId": {
                    "value": "{{activeSemesterId}}",
                    "type": "string",
                },
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "courseCode": {
                    "path": "courseCode",
                    "type": "string",
                    "default": "",
                },
                "credit": {"path": "credit", "type": "auto", "default": None},
                "scoreText": {
                    "path": "scoreText",
                    "type": "string",
                    "default": "",
                },
                "score": {"path": "scoreText", "type": "auto", "default": None},
                "gradePoint": {
                    "path": "gradePoint",
                    "type": "auto",
                    "default": None,
                },
                "courseType": {
                    "path": "courseType",
                    "type": "string",
                    "default": "",
                },
                "examType": {
                    "path": "examType",
                    "type": "string",
                    "default": "",
                },
            },
        },
        filter_matches(
            "filterMatrixGradeSemester",
            "gradesRaw",
            "semesterId",
            "^\\d{4}-\\d{4}-[123]$",
            "grades",
        ),
        {
            "id": "parseMatrixExamsPortal",
            "op": "parse_tables",
            "input": "matrixPortalHtml",
            "tableSelector": "table",
            "columns": copy.deepcopy(exam_columns),
            "all": True,
            "allowEmpty": True,
            "saveAs": "matrixExamsPortal",
        },
        {
            "id": "parseMatrixExamsPages",
            "op": "parse_tables",
            "input": "matrixPages",
            "tableSelector": "table",
            "columns": copy.deepcopy(exam_columns),
            "all": True,
            "allowEmpty": True,
            "saveAs": "matrixExamsPages",
        },
        append_all(
            ["matrixExamsPortal", "matrixExamsPages"],
            "matrixExamRowsRaw",
        ),
        filter_not_empty(
            "filterMatrixExamName",
            "matrixExamRowsRaw",
            "courseName",
            "matrixExamRows",
        ),
        {
            "id": "mapMatrixExams",
            "op": "map_records",
            "input": "matrixExamRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "examsRaw",
            "fields": {
                "semesterId": {
                    "value": "{{activeSemesterId}}",
                    "type": "string",
                },
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "examDate": {
                    "path": "examTime",
                    "regex": "(\\d{4}-\\d{2}-\\d{2})",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "startTime": {
                    "path": "examTime",
                    "regex": "(\\d{1,2}:\\d{2})",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "endTime": {
                    "path": "examTime",
                    "regex": "\\d{1,2}:\\d{2}\\s*[-~至到]\\s*(\\d{1,2}:\\d{2})",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "location": {
                    "path": "location",
                    "type": "string",
                    "default": "",
                },
                "seatNo": {
                    "path": "seatNo",
                    "type": "string",
                    "default": "",
                },
            },
        },
        filter_matches(
            "filterMatrixExamSemester",
            "examsRaw",
            "semesterId",
            "^\\d{4}-\\d{4}-[123]$",
            "exams",
        ),
        append_all(["grades", "exams"], "matrixAnyRows"),
        {
            "id": "requireMatrixData",
            "op": "assert",
            "input": "matrixAnyRows",
            "empty": False,
            "message": "未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据",
        },
        {"id": "countMatrixGrades", "op": "count_list", "input": "grades", "saveAs": "gradesCount"},
        {"id": "countMatrixExams", "op": "count_list", "input": "exams", "saveAs": "examsCount"},
        {"id": "setSyncMode", "op": "set", "value": "全量同步", "saveAs": "syncMode"},
        {"id": "setSyncScope", "op": "set", "value": "full", "saveAs": "syncScope"},
        {
            "id": "setSyncSummary",
            "op": "set",
            "value": (
                "老教务全量同步查询完成：成绩 {{gradesCount}} 条、考试 {{examsCount}} 条；"
                "等待确认写回。"
            ),
            "saveAs": "syncSummary",
        },
        {"id": "setSyncDone", "op": "set", "value": "1", "saveAs": "syncDone"},
        {"id": "setWriteback", "op": "set", "value": True, "saveAs": "writeback"},
        {"id": "setSourceId", "op": "set", "value": "matrix", "saveAs": "sourceIdValue"},
    ]
    steps.extend(
        emit_steps(
            [
                ("semesters", "semesters"),
                ("grades", "grades"),
                ("exams", "exams"),
                ("grades", "syncGrades"),
                ("exams", "syncExams"),
                ("syncMode", "syncMode"),
                ("syncScope", "syncScope"),
                ("syncSummary", "syncSummary"),
                ("syncDone", "syncDone"),
                ("writeback", "writeback"),
                ("sourceIdValue", "sourceId"),
            ]
        )
    )
    return {"id": "syncMatrixFull", "steps": steps}


def build_refresh_sources():
    def read_bool(key, var, default):
        return {
            "id": "read" + var[0].upper() + var[1:],
            "op": "storage_read",
            "key": key,
            "saveAs": var,
            "default": default,
        }

    steps = [
        read_bool("source_jwglxt_enabled", "jwglxtEnabled", True),
        read_bool("source_aexp_enabled", "aexpEnabled", True),
        read_bool("source_matrix_enabled", "matrixEnabled", False),
    ]
    for var, prefix in (
        ("jwglxtEnabled", "jwglxt"),
        ("aexpEnabled", "aexp"),
        ("matrixEnabled", "matrix"),
    ):
        steps.append(
            {
                "id": "count" + prefix[0].upper() + prefix[1:],
                "op": "map_value",
                "input": var,
                "values": {"true": "1", "false": "0"},
                "default": "0",
                "saveAs": prefix + "EnabledCount",
            }
        )
        steps.append(
            {
                "id": "border" + prefix[0].upper() + prefix[1:],
                "op": "map_value",
                "input": var,
                "values": {"true": "accent", "false": "card"},
                "default": "card",
                "saveAs": prefix + "BorderTone",
            }
        )
        steps.append(
            {
                "id": "icon" + prefix[0].upper() + prefix[1:],
                "op": "map_value",
                "input": var,
                "values": {
                    "true": "success" if prefix == "aexp" else "accent",
                    "false": "neutral",
                },
                "default": "neutral",
                "saveAs": prefix + "IconTone",
            }
        )
    steps.extend(
        [
            {
                "id": "sourceRows",
                "op": "set",
                "value": [
                    {"name": "jwglxt", "enabled": "{{jwglxtEnabled}}"},
                    {"name": "aexp", "enabled": "{{aexpEnabled}}"},
                    {"name": "matrix", "enabled": "{{matrixEnabled}}"},
                ],
                "saveAs": "sourceToggleRows",
            },
            filter_matches(
                "enabledSources",
                "sourceToggleRows",
                "enabled",
                "^true$",
                "enabledSourceRows",
            ),
            {
                "id": "enabledCount",
                "op": "count_list",
                "input": "enabledSourceRows",
                "saveAs": "enabledCountValue",
            },
            {
                "id": "sourceCountText",
                "op": "set",
                "value": "{{enabledCountValue}}",
                "saveAs": "sourceCountText",
            },
            {
                "id": "statusKey",
                "op": "set",
                "value": "{{syncResultNeedsLogin}}-{{syncResultOffline}}-{{syncResultStatus}}",
                "saveAs": "sourceStatusKey",
            },
            {
                "id": "jwglxtStatusLabel",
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
                "saveAs": "jwglxtStatusLabelValue",
            },
            {
                "id": "jwglxtStatusTone",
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
                "saveAs": "jwglxtStatusToneValue",
            },
            opt("aexpStatusLabel", "未同步", "aexpStatusLabelValue"),
            opt("aexpStatusTone", "neutral", "aexpStatusToneValue"),
            opt("matrixStatusLabel", "未同步", "matrixStatusLabelValue"),
            opt("matrixStatusTone", "neutral", "matrixStatusToneValue"),
        ]
    )
    steps.extend(
        emit_steps(
            [
                ("jwglxtEnabled", "jwglxtEnabled"),
                ("jwglxtEnabledCount", "jwglxtEnabledCount"),
                ("jwglxtBorderTone", "jwglxtBorderTone"),
                ("jwglxtIconTone", "jwglxtIconTone"),
                ("jwglxtStatusLabelValue", "jwglxtStatusLabel"),
                ("jwglxtStatusToneValue", "jwglxtStatusTone"),
                ("aexpEnabled", "aexpEnabled"),
                ("aexpEnabledCount", "aexpEnabledCount"),
                ("aexpBorderTone", "aexpBorderTone"),
                ("aexpIconTone", "aexpIconTone"),
                ("aexpStatusLabelValue", "aexpStatusLabel"),
                ("aexpStatusToneValue", "aexpStatusTone"),
                ("matrixEnabled", "matrixEnabled"),
                ("matrixEnabledCount", "matrixEnabledCount"),
                ("matrixBorderTone", "matrixBorderTone"),
                ("matrixIconTone", "matrixIconTone"),
                ("matrixStatusLabelValue", "matrixStatusLabel"),
                ("matrixStatusToneValue", "matrixStatusTone"),
                ("sourceCountText", "sourceCountText"),
            ]
        )
    )
    return {"id": "refreshSources", "steps": steps}


def build_toggle_flow(name, key, var):
    return {
        "id": name,
        "steps": [
            {
                "id": "save" + var[0].upper() + var[1:],
                "op": "storage_write",
                "key": key,
                "input": "value",
            },
            {
                "id": "emit" + var[0].upper() + var[1:],
                "op": "emit",
                "input": "value",
                "saveAs": var,
            },
        ],
    }


def build_flows(old_flows):
    flows = copy.deepcopy(old_flows)
    body = flows["flows"]
    for stale in (
        "refreshSources",
        "toggleJwglxt",
        "toggleAexp",
        "toggleMatrix",
        "lightSync",
        "fullSync",
    ):
        body.pop(stale, None)

    body["refreshSources"] = build_refresh_sources()
    body["toggleJwglxt"] = build_toggle_flow(
        "toggleJwglxt", "source_jwglxt_enabled", "jwglxtEnabled"
    )
    body["toggleAexp"] = build_toggle_flow(
        "toggleAexp", "source_aexp_enabled", "aexpEnabled"
    )
    body["toggleMatrix"] = build_toggle_flow(
        "toggleMatrix", "source_matrix_enabled", "matrixEnabled"
    )
    body["syncJwglxtLight"] = build_jwglxt_sync("syncJwglxtLight", full=False)
    body["syncJwglxtFull"] = build_jwglxt_sync("syncJwglxtFull", full=True)
    body["syncAexpLight"] = build_aexp_sync("syncAexpLight", full=False)
    body["syncAexpFull"] = build_aexp_sync("syncAexpFull", full=True)
    body["syncMatrixFull"] = build_matrix_full()

    # Login proof: split URL/login markers (auth) from menu-format failure.
    login = body["loginWithSms"]["steps"]
    for i, step in enumerate(login):
        if step.get("op") == "request" and step.get("url") == JW_MENU:
            step["saveUrlAs"] = "menuUrl"
            insert_at = i + 1
            login.insert(
                insert_at,
                {
                    "id": "verifyMenuHost",
                    "op": "assert",
                    "input": "menuUrl",
                    "contains": "jwxt.swust.edu.cn",
                    "message": "登录状态未建立，请检查手机号与动态码后重试",
                },
            )
            # change later gnmkmc failure message to format error
            for later in login[insert_at:]:
                if later.get("id") == "verifyMenuMarkers":
                    later["message"] = (
                        "教务服务列表响应格式异常，无法确认登录状态，请稍后重试"
                    )
            break
    return flows


def build_manifest(old_manifest):
    manifest = copy.deepcopy(old_manifest)
    manifest["version"] = "0.1.34"
    manifest["description"] = (
        "外部插件运行时 v2 校务：数据源页支持真实可切换的新教务、实验教务（AEXP）"
        "与老教务（matrix）独立同步动作（每源有界≤16 请求）；保留短信登录、数据源页、"
        "确认写回与 0.1.33 其他页面。"
    )
    for permission in manifest["permissions"]:
        if permission.get("capability") == "network.request":
            origins = list(permission.get("origins", []))
            for origin in (
                "https://sjjx.dean.swust.edu.cn",
                "https://matrix.dean.swust.edu.cn",
            ):
                if origin not in origins:
                    origins.append(origin)
            permission["origins"] = origins
    manifest["features"] = [
        "数据源页（三张真实可切换源卡/账号卡/重验退出/轻量全量按钮）",
        "新教务同步动作（轻量/全量，确认写回，非标准行/空列表容错）",
        "实验教务 AEXP 同步动作（当前学期有界分页，真实表格解析，确认写回）",
        "老教务 matrix 同步动作（门户链接发现+页面抓取+表格解析，确认写回）",
        "统一身份认证短信登录（手机号/动态码/60 秒倒计时）",
        "登录后按 recommendedFull 自动触发全局同步编排（按启用源串行，单源失败继续）",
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
