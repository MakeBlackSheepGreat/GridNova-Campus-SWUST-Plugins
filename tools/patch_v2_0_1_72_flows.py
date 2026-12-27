#!/usr/bin/env python3
"""0.1.72 流程补丁：培养方案头卡标量与按学期分组的课程字段。

只在 ``refreshPlanState`` 末尾追加新步骤，不修改任何既有步骤，也不触碰
``refreshCredit``（GPA/四段学分）、``recoverSessionCaptcha``、``syncExamsLight``。
分组与合并复用既有 ``group_rows``（首现顺序）与学期升序稳定排序结果。
"""
from __future__ import annotations


def _new_steps() -> list:
    emit_pairs = [
        ("planCollegeTextSafe72", "planCollege72"),
        ("planVersionTextSafe72", "planVersion72"),
        ("planFetchedAtTextSafe72", "planFetchedAtText72"),
        ("planSemesterCourses72", "planSemesterCourses72"),
    ]
    return [
        {
            "id": "p72CollegeSeed",
            "op": "default_var",
            "input": "planCollegeText",
            "default": "",
            "saveAs": "planCollegeTextSafe72",
        },
        {
            "id": "p72VersionSeed",
            "op": "default_var",
            "input": "planVersionText",
            "default": "",
            "saveAs": "planVersionTextSafe72",
        },
        {
            "id": "p72FetchedSeed",
            "op": "default_var",
            "input": "planFetchedAtText",
            "default": "已缓存",
            "saveAs": "planFetchedAtTextSafe72",
        },
        {
            "id": "p72SemesterGroupsNumbered",
            "op": "filter_list",
            "input": "planCachedGroupsSorted",
            "field": "semesterTitle52",
            "matches": r"^第\d+学期$",
            "saveAs": "planSemesterGroupsNumbered72",
        },
        {
            "id": "p72SemesterCourses",
            "op": "map_records",
            "input": "planSemesterGroupsNumbered72",
            "skipNonMapItems": True,
            "saveAs": "planSemesterCourses72",
            "fields": {
                "semesterTitle72": {
                    "path": "semesterTitle52",
                    "type": "string",
                    "default": "其他学期",
                },
                "courseName72": {
                    "path": "courseName52",
                    "type": "string",
                    "default": "",
                },
                "courseCode72": {
                    "path": "courseCode52",
                    "type": "string",
                    "default": "",
                },
                "creditText72": {
                    "path": "creditText52",
                    "type": "string",
                    "default": "—",
                },
                "creditSum72": {
                    "path": "creditSum48",
                    "type": "double",
                    "default": 0,
                },
                "groupCount72": {
                    "path": "groupCount52",
                    "type": "int",
                    "default": 1,
                },
                "hoursText72": {
                    "path": "hoursSumText52",
                    "type": "string",
                    "default": "",
                },
                "hasHours72": {
                    "path": "hasHours52",
                    "type": "bool",
                    "default": False,
                },
                "courseDetailText72": {
                    "path": "courseDetailText52",
                    "type": "string",
                    "default": "",
                },
                "courseDetailNoHoursText72": {
                    "path": "courseDetailNoHoursText52",
                    "type": "string",
                    "default": "",
                },
            },
        },
        *[
            {
                "id": f"p72Emit{index}",
                "op": "emit",
                "input": source,
                "saveAs": target,
            }
            for index, (source, target) in enumerate(emit_pairs, start=1)
        ],
    ]


def apply(document: dict) -> dict:
    if not isinstance(document, dict):
        raise SystemExit("flows.json 根节点结构异常")
    flows = document.get("flows")
    if not isinstance(flows, dict) or "refreshPlanState" not in flows:
        raise SystemExit("flows.json 缺少 refreshPlanState")
    flow = flows["refreshPlanState"]
    steps = flow.get("steps") if isinstance(flow, dict) else None
    if not isinstance(steps, list) or not steps:
        raise SystemExit("refreshPlanState 缺少 steps")
    if any(
        isinstance(step, dict) and step.get("id") == "p72SemesterCourses"
        for step in steps
    ):
        raise SystemExit("refreshPlanState 已包含 0.1.72 步骤，补丁不可重复应用")
    new_steps = _new_steps()
    steps.extend(new_steps)
    return {
        "flowId": "refreshPlanState",
        "appendedSteps": len(new_steps),
        "existingStepsUntouched": True,
        "groupedBy": "semesterTitle72",
        "sourceOrder": "stable-semester-then-first-appearance",
    }
