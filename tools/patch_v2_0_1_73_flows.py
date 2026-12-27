#!/usr/bin/env python3
"""0.1.73 流程补丁：培养方案 C-38 逐条预格式化明细与原始条数聚合（协议 1.15.0）。

只在 ``refreshPlanState`` 末尾追加新步骤，不修改 .72 及更早的任何既有步骤，
也不触碰其它流程。先逐行生成 ``detailText73``（如 ``5学分（80学时）``、
``5学分``、``80学时``，缺学分/缺学时均不产生 0 占位，二者皆缺为空串），
再使用协议 1.15 的 ``group_rows``（``detailField``/``detailAs``/
``detailSeparator``/``skipEmpty``）按输入顺序聚合成 ``detailText``，并用
``countAs: rawCount`` 保留合并前源行计数供组头 ``{{sumOf.rawCount}}`` 求和。
"""
from __future__ import annotations


SEMESTER_MAP = {str(index): f"第{index}学期" for index in range(1, 13)}
TRIM_NUMBER_REGEX = r"^(\d+(?:\.\d*[1-9])?|\.\d*[1-9])"


def _new_steps() -> list:
    return [
        {
            "id": "p73RowsPreformatDetail",
            "op": "map_records",
            "input": "planCourseRowsKeyed",
            "skipNonMapItems": True,
            "saveAs": "planCourseRowsDetail73",
            "fields": {
                "courseCode": {
                    "path": "courseCode",
                    "type": "string",
                    "default": "",
                },
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "credit": {
                    "path": "credit",
                    "type": "double",
                    "default": None,
                },
                "hours": {
                    "path": "hours",
                    "type": "int",
                    "default": None,
                },
                "semester": {
                    "path": "semester",
                    "type": "int",
                    "default": None,
                },
                "creditToken73": {
                    "path": "credit",
                    "regex": r"^([1-9]\d*(?:\.\d*[1-9])?|0?\.\d*[1-9])",
                    "group": 1,
                    "type": "string",
                    "default": "NONE73",
                },
                "hoursToken73": {
                    "path": "hours",
                    "regex": r"^([1-9]\d*)",
                    "group": 1,
                    "type": "string",
                    "default": "NONE73",
                },
                "creditLabel73": {
                    "value": "{{creditToken73}}",
                    "regex": r"^([1-9]\d*(?:\.\d*[1-9])?|0?\.\d*[1-9])",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "hoursLabel73": {
                    "value": "{{hoursToken73}}",
                    "regex": r"^([1-9]\d*)",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "creditState73": {
                    "value": "{{creditToken73}}",
                    "map": {"NONE73": "none"},
                    "type": "string",
                    "default": "some",
                },
                "hoursState73": {
                    "value": "{{hoursToken73}}",
                    "map": {"NONE73": "none"},
                    "type": "string",
                    "default": "some",
                },
                "kindKey73": {
                    "value": "{{creditState73}}_{{hoursState73}}",
                    "type": "string",
                    "default": "none_none",
                },
                "creditUnit73": {
                    "value": "{{kindKey73}}",
                    "type": "string",
                    "map": {"none_some": "", "none_none": ""},
                    "default": "学分",
                },
                "openParen73": {
                    "value": "{{kindKey73}}",
                    "type": "string",
                    "map": {"some_some": "（"},
                    "default": "",
                },
                "hoursUnit73": {
                    "value": "{{kindKey73}}",
                    "type": "string",
                    "map": {"none_none": "", "some_none": ""},
                    "default": "学时",
                },
                "closeParen73": {
                    "value": "{{kindKey73}}",
                    "type": "string",
                    "map": {"some_some": "）"},
                    "default": "",
                },
                "detailText73": {
                    "value": "{{creditLabel73}}{{creditUnit73}}{{openParen73}}{{hoursLabel73}}{{hoursUnit73}}{{closeParen73}}",
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "p73GroupCourseDetails",
            "op": "group_rows",
            "input": "planCourseRowsDetail73",
            "keyFields": ["semester", "courseCode", "courseName"],
            "nameField": "courseName",
            "ignoreWhitespace": True,
            "unifyHyphens": True,
            "countAs": "rawCount",
            "sumFields": {
                "credit": "creditSum73",
                "hours": "hoursSum73",
            },
            "firstRowAs": "row",
            "detailField": "detailText73",
            "detailAs": "detailText",
            "detailSeparator": "、",
            "skipEmpty": True,
            "saveAs": "planCourseGroups73",
        },
        {
            "id": "p73FlattenSemesterCourses",
            "op": "map_records",
            "input": "planCourseGroups73",
            "skipNonMapItems": True,
            "saveAs": "planSemesterCoursesFlat73",
            "fields": {
                "semesterSort73": {
                    "path": "semester",
                    "type": "int",
                    "default": 0,
                },
                "semesterTitle73": {
                    "path": "semester",
                    "type": "string",
                    "map": SEMESTER_MAP,
                    "default": "未标学期",
                },
                "courseName73": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "courseCode73": {
                    "path": "courseCode",
                    "type": "string",
                    "default": "",
                },
                "creditSum73": {
                    "path": "creditSum73",
                    "type": "double",
                    "default": 0,
                },
                "rawCount": {
                    "path": "rawCount",
                    "type": "int",
                    "default": 1,
                },
                "groupCount73": {
                    "path": "rawCount",
                    "type": "int",
                    "default": 1,
                },
                "detailText": {
                    "path": "detailText",
                    "type": "string",
                    "default": "",
                },
                "creditText73": {
                    "path": "row.credit",
                    "regex": TRIM_NUMBER_REGEX,
                    "group": 1,
                    "type": "string",
                    "default": "—",
                },
                "hoursText73": {
                    "path": "row.hours",
                    "regex": r"^([1-9]\d*)",
                    "group": 1,
                    "type": "string",
                    "default": "",
                },
                "hoursInt73": {
                    "path": "row.hours",
                    "type": "int",
                    "default": 0,
                },
                "hasHoursLabel73": {
                    "value": "{{hoursInt73}}",
                    "regex": r"^0$",
                    "type": "string",
                    "map": {"0": "false"},
                    "default": "true",
                },
                "hasHours73": {
                    "value": "{{hasHoursLabel73}}",
                    "type": "bool",
                    "default": False,
                },
            },
        },
        {
            "id": "p73SortSemesterCourses",
            "op": "sort_list",
            "input": "planSemesterCoursesFlat73",
            "keys": [
                {
                    "field": "semesterSort73",
                    "order": "asc",
                    "kind": "number",
                }
            ],
            "saveAs": "planSemesterCoursesSorted73",
        },
        {
            "id": "p73FilterNumberedSemesters",
            "op": "filter_list",
            "input": "planSemesterCoursesSorted73",
            "field": "semesterTitle73",
            "matches": r"^第\d+学期$",
            "saveAs": "planSemesterCourses73",
        },
        {
            "id": "p73EmitSemesterCourses",
            "op": "emit",
            "input": "planSemesterCourses73",
            "saveAs": "planSemesterCourses73",
        },
    ]


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or not isinstance(document.get("flows"), dict):
        raise SystemExit("flows.json 根节点结构异常")
    flows = document["flows"]
    flow = flows.get("refreshPlanState")
    steps = flow.get("steps") if isinstance(flow, dict) else None
    if not isinstance(steps, list) or not steps:
        raise SystemExit("refreshPlanState 缺少 steps")
    if any(
        isinstance(step, dict) and step.get("id") == "p73GroupCourseDetails"
        for step in steps
    ):
        raise SystemExit("refreshPlanState 已包含 0.1.73 步骤，补丁不可重复应用")
    new_steps = _new_steps()
    steps.extend(new_steps)
    return {
        "flowId": "refreshPlanState",
        "appendedSteps": len(new_steps),
        "existingStepsUntouched": True,
        "detailField": "detailText73",
        "detailAs": "detailText",
        "countAs": "rawCount",
    }
