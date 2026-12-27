#!/usr/bin/env python3
"""0.1.71 流程补丁：四段学分比例、去尾零文本与培养方案明细统计。

不新增宿主能力：四段比例用现有 ``grade_stats`` 的加权平均完成
``已得学分 / 总学分`` 的除法，输入仍全部来自宿主只读快照 ``planCourses``。
"""
from __future__ import annotations

from typing import Any


TRIM_CREDIT_REGEX = r"^(\d+(?:\.\d*[1-9])?|\.\d*[1-9])"


def _flow(document: dict, flow_id: str) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict) or flow_id not in flows:
        raise SystemExit(f"flows.json 缺少流程 {flow_id}")
    flow = flows[flow_id]
    if not isinstance(flow, dict):
        raise SystemExit(f"流程 {flow_id} 结构异常")
    return flow


def _steps(flow: dict, flow_id: str) -> list:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"流程 {flow_id} 缺少 steps")
    return steps


def _step(steps: list, step_id: str, flow_id: str) -> dict:
    for step in steps:
        if isinstance(step, dict) and step.get("id") == step_id:
            return step
    raise SystemExit(f"流程 {flow_id} 缺少步骤 {step_id}")


def _insert_after(steps: list, after_id: str, new_steps: list) -> None:
    for index, step in enumerate(steps):
        if isinstance(step, dict) and step.get("id") == after_id:
            steps[index + 1 : index + 1] = new_steps
            return
    raise SystemExit(f"找不到插入点 {after_id}")


def _map_fields(step: dict) -> dict:
    fields = step.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit(f"步骤 {step.get('id')} 缺少 fields")
    return fields


def _set_trim_regex(field: dict, label: str) -> None:
    if not isinstance(field, dict):
        raise SystemExit(f"{label} 字段结构异常")
    field["regex"] = TRIM_CREDIT_REGEX
    field["group"] = 1


def _segment_steps() -> list:
    return [
        {
            "id": "c71PlanCoursesInPlan",
            "op": "filter_list",
            "input": "planCourses",
            "field": "inPlan",
            "notEquals": False,
            "saveAs": "creditPlanCourses71",
        },
        {
            "id": "c71SegmentBase",
            "op": "map_records",
            "input": "creditPlanCourses71",
            "skipNonMapItems": True,
            "saveAs": "creditSegmentBase71",
            "fields": {
                "credit": {"path": "planCredit", "type": "double", "default": 0},
                "natureGroup": {
                    "path": "natureGroup",
                    "type": "string",
                    "default": "",
                },
                "completed": {"path": "completed", "type": "bool", "default": False},
            },
        },
        {
            "id": "c71SegmentKeyed",
            "op": "map_records",
            "input": "creditSegmentBase71",
            "skipNonMapItems": True,
            "saveAs": "creditSegmentKeyed71",
            "fields": {
                "credit": {"path": "credit", "type": "double", "default": 0},
                "natureGroup": {
                    "path": "natureGroup",
                    "type": "string",
                    "default": "",
                },
                "completed": {"path": "completed", "type": "bool", "default": False},
                "segKey": {
                    "value": "{{natureGroup}}|{{completed}}",
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "c71ReqEarnedRows",
            "op": "map_records",
            "input": "creditSegmentKeyed71",
            "skipNonMapItems": True,
            "saveAs": "creditReqEarnedRows71",
            "fields": {
                "credit": {"path": "credit", "type": "double", "default": 0},
                "score": {
                    "path": "segKey",
                    "type": "double",
                    "map": {"必修|true": 1},
                    "default": 0,
                },
            },
        },
        {
            "id": "c71ReqPendingRows",
            "op": "map_records",
            "input": "creditSegmentKeyed71",
            "skipNonMapItems": True,
            "saveAs": "creditReqPendingRows71",
            "fields": {
                "credit": {"path": "credit", "type": "double", "default": 0},
                "score": {
                    "path": "segKey",
                    "type": "double",
                    "map": {"必修|false": 1},
                    "default": 0,
                },
            },
        },
        {
            "id": "c71EleEarnedRows",
            "op": "map_records",
            "input": "creditSegmentKeyed71",
            "skipNonMapItems": True,
            "saveAs": "creditEleEarnedRows71",
            "fields": {
                "credit": {"path": "credit", "type": "double", "default": 0},
                "score": {
                    "path": "segKey",
                    "type": "double",
                    "map": {"限选|true": 1, "任选|true": 1, "其他|true": 1},
                    "default": 0,
                },
            },
        },
        {
            "id": "c71ElePendingRows",
            "op": "map_records",
            "input": "creditSegmentKeyed71",
            "skipNonMapItems": True,
            "saveAs": "creditElePendingRows71",
            "fields": {
                "credit": {"path": "credit", "type": "double", "default": 0},
                "score": {
                    "path": "segKey",
                    "type": "double",
                    "map": {"限选|false": 1, "任选|false": 1, "其他|false": 1},
                    "default": 0,
                },
            },
        },
        {
            "id": "c71ReqEarnedStats",
            "op": "grade_stats",
            "input": "creditReqEarnedRows71",
            "saveWeightedAverageAs": "requiredEarnedRate71",
        },
        {
            "id": "c71ReqPendingStats",
            "op": "grade_stats",
            "input": "creditReqPendingRows71",
            "saveWeightedAverageAs": "requiredPendingRate71",
        },
        {
            "id": "c71EleEarnedStats",
            "op": "grade_stats",
            "input": "creditEleEarnedRows71",
            "saveWeightedAverageAs": "electiveEarnedRate71",
        },
        {
            "id": "c71ElePendingStats",
            "op": "grade_stats",
            "input": "creditElePendingRows71",
            "saveWeightedAverageAs": "electivePendingRate71",
        },
    ]


def _course_view_steps() -> list:
    return [
        {
            "id": "c71CreditCourses",
            "op": "map_records",
            "input": "planCourses",
            "skipNonMapItems": True,
            "saveAs": "creditCourses71",
            "fields": {
                "courseName": {"path": "courseName", "type": "string", "default": ""},
                "courseType": {"path": "courseType", "type": "string", "default": ""},
                "courseTypeTone": {
                    "path": "courseTypeTone",
                    "type": "string",
                    "default": "",
                },
                "statusTag": {"path": "statusTag", "type": "string", "default": ""},
                "planMetaLine": {
                    "path": "planMetaLine",
                    "type": "string",
                    "default": "",
                },
                "creditText71": {
                    "path": "credit",
                    "regex": TRIM_CREDIT_REGEX,
                    "group": 1,
                    "type": "string",
                    "default": "—",
                },
                "scoreText": {"path": "scoreText", "type": "string", "default": ""},
                "natureGroup": {"path": "natureGroup", "type": "string", "default": ""},
                "studyStatus": {"path": "studyStatus", "type": "string", "default": ""},
                "semesterGroup": {
                    "path": "semesterGroup",
                    "type": "string",
                    "default": "",
                },
                "credit": {"path": "credit", "type": "double", "default": 0},
            },
        },
        {
            "id": "c71EmitCreditCourses",
            "op": "emit",
            "input": "creditCourses71",
            "saveAs": "creditCourses71",
        },
    ]


def _emit_steps() -> list:
    return [
        {
            "id": f"c71Emit{name[0].upper()}{name[1:]}",
            "op": "emit",
            "input": name,
            "saveAs": name,
        }
        for name in (
            "requiredEarnedRate71",
            "requiredPendingRate71",
            "electiveEarnedRate71",
            "electivePendingRate71",
        )
    ]


def _apply_credit(document: dict) -> dict:
    flow = _flow(document, "refreshCredit")
    steps = _steps(flow, "refreshCredit")
    if any(isinstance(step, dict) and step.get("id") == "c71SegmentBase" for step in steps):
        raise SystemExit("refreshCredit 已包含 0.1.71 步骤，补丁不可重复应用")
    _insert_after(steps, "cs", _segment_steps() + _course_view_steps())
    steps.extend(_emit_steps())

    req_view = _step(steps, "reqView48", "refreshCredit")
    req_fields = _map_fields(req_view)
    for key in ("earnedCreditText52", "requiredCreditText52"):
        if key not in req_fields:
            raise SystemExit(f"reqView48 缺少字段 {key}")
        _set_trim_regex(req_fields[key], f"reqView48.{key}")
    return {
        "segmentRates": 4,
        "creditCourses": len(_course_view_steps()),
    }


def _apply_plan(document: dict) -> dict:
    flow = _flow(document, "refreshPlanState")
    steps = _steps(flow, "refreshPlanState")
    groups = _step(steps, "p48GroupsFlat", "refreshPlanState")
    fields = _map_fields(groups)
    for key in ("creditText52", "creditSumText52", "hoursSumText52"):
        if key not in fields:
            raise SystemExit(f"p48GroupsFlat 缺少字段 {key}")
        _set_trim_regex(fields[key], f"p48GroupsFlat.{key}")
    fields["courseDetailText52"]["value"] = (
        "原表 {{groupCount52}} 条 · 合计 {{creditSumText52}} 学分（{{hoursSumText52}} 学时）"
    )
    fields["courseDetailNoHoursText52"]["value"] = (
        "原表 {{groupCount52}} 条 · 合计 {{creditSumText52}} 学分"
    )
    return {
        "trimCreditFields": 3,
        "detailUsesSum": True,
        "groupOrder": "source-stable",
    }


def apply(document: dict) -> dict:
    if not isinstance(document, dict):
        raise SystemExit("flows.json 根节点结构异常")
    summary: dict[str, Any] = {}
    summary.update(_apply_credit(document))
    summary.update(_apply_plan(document))
    return summary
