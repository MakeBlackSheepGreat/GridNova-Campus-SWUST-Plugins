#!/usr/bin/env python3
"""0.1.76 flow patch for credit and plan display fields (protocol 1.16.0).

Only appends steps to refreshCredit and refreshPlanState; never touches other flows.
"""


def _map(step_id: str, source: str, target: str, fields: dict) -> dict:
    return {
        "id": step_id,
        "op": "map_records",
        "input": source,
        "skipNonMapItems": True,
        "saveAs": target,
        "fields": fields,
    }


def _emit(step_id: str, source: str, name: str) -> dict:
    return {"id": step_id, "op": "emit", "input": source, "saveAs": name}


def _fixed1_fields(raw_field: str, prefix: str) -> dict:
    return {
        f"{prefix}Whole": {
            "path": raw_field, "type": "string",
            "regex": r"^(\d+)", "group": 1, "default": "0",
        },
        f"{prefix}Dec": {
            "path": raw_field, "type": "string",
            "regex": r"^\d+\.(\d)", "group": 1, "default": "0",
        },
    }


def _patch_credit(flow: dict) -> None:
    steps = flow["steps"]
    if any(str(s.get("id", "")).startswith("c76") for s in steps):
        raise SystemExit("refreshCredit already patched for 0.1.76")

    extra: list[dict] = [
        {
            "id": "c76FilterPlanIn",
            "op": "filter_list",
            "input": "planCourses",
            "field": "inPlan",
            "notEquals": False,
            "saveAs": "creditPlanCoursesIn76",
        },
        _map(
            "c76TagSegments",
            "creditPlanCoursesIn76",
            "creditSegTagged76",
            {
                "credit": {"path": "planCredit", "type": "double", "default": 0},
                "natureGroup": {"path": "natureGroup", "type": "string", "default": ""},
                "completed": {"path": "completed", "type": "bool", "default": False},
                "segName": {
                    "value": "{{natureGroup}}|{{completed}}",
                    "type": "string",
                    "map": {
                        "必修|true": "reqEarned",
                        "限选|true": "eleEarned",
                        "任选|true": "eleEarned",
                        "其他|true": "eleEarned",
                        "必修|false": "reqPending",
                        "限选|false": "elePending",
                        "任选|false": "elePending",
                        "其他|false": "elePending",
                    },
                    "default": "elePending",
                },
            },
        ),
    ]
    for seg_key in ("reqEarned", "reqPending", "eleEarned", "elePending"):
        marked = f"creditSegMarked76{seg_key}"
        ratio_var = f"segRate76{seg_key[0].upper()}{seg_key[1:]}"
        extra.append(_map(
            f"c76Mark{seg_key[0].upper()}{seg_key[1:]}",
            "creditSegTagged76",
            marked,
            {
                "planCredit": {"path": "credit", "type": "double", "default": 0},
                "courseType": {"value": "必修", "type": "string", "default": "必修"},
                "completed": {
                    "path": "segName", "type": "bool",
                    "map": {seg_key: True}, "default": False,
                },
            },
        ))
        extra.append({
            "id": f"c76Summary{seg_key[0].upper()}{seg_key[1:]}",
            "op": "credit_summary",
            "input": marked,
            "saveRatioAs": ratio_var,
        })
        extra.append(_emit(f"c76EmitRate{seg_key[0].upper()}{seg_key[1:]}", ratio_var, ratio_var))

    extra.append(_map(
        "c76GeneralRows",
        "generalReqs",
        "generalReqsView76",
        {
            "name": {"path": "name", "type": "string", "default": ""},
            "earnedText": {"path": "earnedText", "type": "string", "default": "0"},
            "creditText": {"path": "creditText", "type": "string", "default": "0"},
            "ratioLabel": {
                "value": "{{earnedText}} / {{creditText}}",
                "type": "string", "default": "",
            },
            "dotPrefix": {
                "path": "satisfied", "type": "string",
                "map": {"true": "●", "false": "○"}, "default": "○",
            },
            "valueColor": {
                "path": "satisfied", "type": "string",
                "map": {"true": "success"}, "default": "muted",
            },
            "evidenceText": {
                "path": "matchedText", "type": "string",
                "regex": r"^(?!国家安全教育$)(?!美育通识课$)(?!其他任选通识课$)(.+)$",
                "group": 1, "default": "",
            },
        },
    ))
    extra.append(_emit("c76EmitGeneral", "generalReqsView76", "generalReqsView76"))

    req_fields = {
        "name": {"path": "name", "type": "string", "default": ""},
        "status48": {"path": "status", "type": "string", "default": "progress"},
        **_fixed1_fields("earnedCredit", "e76"),
        **_fixed1_fields("requiredCredit", "r76"),
    }
    req_fields["progressLabel"] = {
        "value": "已修 {{e76Whole}}.{{e76Dec}} / {{r76Whole}}.{{r76Dec}} 学分",
        "type": "string", "default": "",
    }
    extra.append(_map(
        "c76ReqRows",
        "planRequirementsActiveSafe",
        "planRequirementsView76",
        req_fields,
    ))
    extra.append(_emit("c76EmitReqView", "planRequirementsView76", "planRequirementsView76"))

    course_fields: dict = {
        key: {"path": key, "type": "string", "default": ""}
        for key in (
            "courseName", "courseType", "courseTypeTone", "statusTag",
            "planMetaLine", "studyStatus", "natureGroup", "semesterGroup", "scoreText",
        )
    }
    course_fields["credit"] = {"path": "credit", "type": "double", "default": 0}
    course_fields.update(_fixed1_fields("credit", "cr76"))
    course_fields["creditFixed1"] = {
        "value": "{{cr76Whole}}.{{cr76Dec}}", "type": "string", "default": "0.0",
    }
    extra.append(_map(
        "c76CourseRows",
        "creditCourses71",
        "creditCoursesView76",
        course_fields,
    ))
    extra.append(_emit("c76EmitCourses", "creditCoursesView76", "creditCoursesView76"))
    flow["steps"] = steps + extra


def _patch_plan(flow: dict) -> None:
    steps = flow["steps"]
    if any(str(s.get("id", "")).startswith("p76") for s in steps):
        raise SystemExit("refreshPlanState already patched for 0.1.76")

    # 直接复用 .73 已产出的合并行列表（含 rawCount / creditSum73 / detailText），
    # 把组名改为带空格「第 N 学期」后供单个 groupedCollection 平铺渲染。
    project = _map(
        "p76ProjectItems",
        "planSemesterCourses73",
        "planSemesterCourses76Flat",
        {
            "semesterGroup76": {
                "path": "semesterTitle73", "type": "string",
                "map": {
                    "第1学期": "第 1 学期",
                    "第2学期": "第 2 学期",
                    "第3学期": "第 3 学期",
                    "第4学期": "第 4 学期",
                    "第5学期": "第 5 学期",
                    "第6学期": "第 6 学期",
                    "第7学期": "第 7 学期",
                    "第8学期": "第 8 学期",
                    "第9学期": "第 9 学期",
                    "第10学期": "第 10 学期",
                    "第11学期": "第 11 学期",
                    "第12学期": "第 12 学期",
                },
                "default": "其他学期",
            },
            "courseName": {"path": "courseName73", "type": "string", "default": ""},
            "creditSum": {"path": "creditSum73", "type": "double", "default": 0},
            "creditText": {"path": "creditText73", "type": "string", "default": "—"},
            "rawCount": {"path": "rawCount", "type": "int", "default": 1},
            "groupCount": {"path": "groupCount73", "type": "int", "default": 1},
            "detailText": {"path": "detailText", "type": "string", "default": ""},
        },
    )
    sort_step = {
        "id": "p76SortItems",
        "op": "sort_list",
        "input": "planSemesterCourses76Flat",
        "keys": [{"field": "semesterSort73", "order": "asc", "kind": "number"}],
        "saveAs": "planSemesterCourses76Sorted",
    }
    # 保留原 semesterSort73 排序（上面 project 未带该字段，补上 sort 直接排 semesterGroup76 文本会因「第 10 学期」排在「第 2 学期」前）
    sort_step["keys"] = [{"field": "semesterSort", "order": "asc", "kind": "number"}]
    project["fields"]["semesterSort"] = {
        "path": "semesterTitle73", "type": "int",
        "regex": r"^第(\d+)学期$", "group": 1, "default": 99,
    }
    flow["steps"] = steps + [
        project, sort_step,
        _emit("p76EmitItems", "planSemesterCourses76Sorted", "planSemesterCourses76"),
    ]


def apply(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json missing flows")
    if "refreshCredit" not in flows or "refreshPlanState" not in flows:
        raise SystemExit("missing refreshCredit or refreshPlanState")
    _patch_credit(flows["refreshCredit"])
    _patch_plan(flows["refreshPlanState"])
    return {
        "flows": ["refreshCredit", "refreshPlanState"],
        "creditRates": [
            "segRate76ReqEarned", "segRate76ReqPending",
            "segRate76EleEarned", "segRate76ElePending",
        ],
        "planTermCount": 12,
    }
