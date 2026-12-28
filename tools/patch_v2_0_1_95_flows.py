#!/usr/bin/env python3
"""0.1.95 flows patch: 新教务全量同步按数据项拆分（部分成功可写回）。

问题：0.1.94 的 `syncJwglxtFull` 是单一流程，课表、考试、成绩、培养方案、
学籍五个数据项共用一次会话探测后串行请求，最后统一 `writeback=true`。
任一后续请求失败（例如培养方案页或学籍页跳到登录页）会让整条流程抛错，
宿主据此判定该来源写回失败，于是前面已经抓到的课表/考试/成绩全部丢弃，
表现为「轻量同步成功、全量同步失败、成绩页始终为空」。

本切片把新教务全量拆成可独立执行、独立写回的数据项流程，全部复用
`syncJwglxtFull` 现有的会话探测与解析步骤（不新造选择器、不改解析口径）：

* `syncJwglxtTimetable`：课表课程 + 时段。
* `syncJwglxtExams`：考试安排。
* `syncJwglxtPlan`：培养方案课程 + 学分要求。
* `syncJwglxtProfile`：学籍信息。

成绩沿用 0.1.93 已经存在的 `syncJwglxtGrades`（成绩页下拉同源），本切片只给
它补两处数据正确性修正（见下），不重复定义流程。

每条流程的口径：

1. 会话探测（probeSession + 验证码/登录失效判别）与原全量一致，保证未登录
   或会话失效时给出同样的「登录状态已失效」文案。
2. 数据项为空时用各数据项自己的 `assert` 拦截，消息写明「已保留原有数据」，
   避免空结果把已有本地数据替换成空。
3. 只有该数据项校验通过才 `writeback=true`，因此成功的数据项会在同一次全量
   里被宿主持久化，失败的数据项不影响其它数据项。
4. `syncScope` 使用数据项名（timetable/exams/plan/profile），`syncSummary`
   只描述本数据项，宿主按下发顺序逐项汇总成批次摘要。

原 `syncJwglxtFull` 整条删除：它仍是「全部或全无」的路径，留着等于留一条会
丢弃已成功数据的备用全量入口。删除后全量只走 `sourceSync.fullSync` 的数据项
编排，`sourceId` 仍为 `jwglxt`，重复出现由宿主按数据项编排。

成绩流程的两处修正：

1. 成绩行补稳定 `id`：`g-学期-课程号-课程名-修读性质-考试性质-成绩文本`。
   不补时宿主按 `source/semester/courseName/courseCode` 兜底，同一门课的重修/
   补考两次记录会塌成一条。字段全部取自已解析的接口字段，不猜测新字段名。
2. 单页上限保护：成绩查询固定 `queryModel.showCount=300`、只取第 1 页。
   接口若给出 `totalResult` 或 `totalCount` 且大于实际取回行数，该项直接失败
   并保留原成绩，避免按来源替换时把未取回的行删掉；接口不给任何总数字段时，
   取回行数正好等于 300 也按「无法确认完整」失败。不新增任何分页抓取。
"""

from __future__ import annotations

FULL_FLOW_ID = "syncJwglxtFull"
GRADES_FLOW_ID = "syncJwglxtGrades"

PRELUDE_END = "fetchTimetable"

TIMETABLE_FLOW_ID = "syncJwglxtTimetable"
EXAMS_FLOW_ID = "syncJwglxtExams"
PLAN_FLOW_ID = "syncJwglxtPlan"
PROFILE_FLOW_ID = "syncJwglxtProfile"

NEW_FLOW_IDS = (
    TIMETABLE_FLOW_ID,
    EXAMS_FLOW_ID,
    PLAN_FLOW_ID,
    PROFILE_FLOW_ID,
)

DATASET_SCOPES = {
    TIMETABLE_FLOW_ID: "timetable",
    EXAMS_FLOW_ID: "exams",
    GRADES_FLOW_ID: "grades",
    PLAN_FLOW_ID: "plan",
    PROFILE_FLOW_ID: "profile",
}


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _steps_of(flows: dict, flow_id: str) -> list[dict]:
    flow = flows.get(flow_id)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {flow_id}")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{flow_id} 缺少 steps")
    return steps


def _index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"{FULL_FLOW_ID} 缺少步骤 {step_id}")


def _slice(steps: list[dict], first: str, last: str) -> list[dict]:
    start = _index_of(steps, first)
    end = _index_of(steps, last)
    if end < start:
        raise SystemExit(f"步骤区间无效：{first} → {last}")
    return [dict(step) for step in steps[start : end + 1]]


def _step_by_id(steps: list[dict], step_id: str) -> dict:
    return dict(steps[_index_of(steps, step_id)])


def _step_ref(steps: list[dict], step_id: str) -> dict:
    """返回步骤对象本体（就地修改用）。"""
    return steps[_index_of(steps, step_id)]


def _count(step_id: str, source: str, target: str) -> dict:
    return {
        "id": step_id,
        "op": "count_list",
        "input": source,
        "saveAs": target,
    }


def _assert_rows(step_id: str, source: str, message: str) -> dict:
    return {
        "id": step_id,
        "op": "assert",
        "input": source,
        "empty": False,
        "message": message,
    }


def _writeback_tail(
    *,
    prefix: str,
    mode: str,
    scope: str,
    summary: str,
    emits: list[tuple[str, str, str]],
) -> list[dict]:
    tail: list[dict] = [
        {"id": f"{prefix}Mode", "op": "set", "value": mode, "saveAs": "syncMode"},
        {
            "id": f"{prefix}Scope",
            "op": "set",
            "value": scope,
            "saveAs": "syncScope",
        },
        {
            "id": f"{prefix}Summary",
            "op": "set",
            "value": summary,
            "saveAs": "syncSummary",
        },
        {
            "id": f"{prefix}SummaryText",
            "op": "set",
            "value": summary,
            "saveAs": "jwglxtSummaryText",
        },
        {
            "id": f"{prefix}SuccessCode",
            "op": "set",
            "value": "success",
            "saveAs": "jwglxtSuccessCode",
        },
        {
            "id": f"{prefix}SaveSuccessCode",
            "op": "storage_write",
            "key": "state_jwglxt",
            "input": "jwglxtSuccessCode",
        },
        {
            "id": f"{prefix}SaveSummaryText",
            "op": "storage_write",
            "key": "detail_jwglxt",
            "input": "jwglxtSummaryText",
        },
        {"id": f"{prefix}SyncDone", "op": "set", "value": "1", "saveAs": "syncDone"},
        {"id": f"{prefix}Writeback", "op": "set", "value": True, "saveAs": "writeback"},
    ]
    for suffix, save_as, source in emits:
        tail.append(
            {
                "id": f"{prefix}Emit{suffix}",
                "op": "emit",
                "input": source,
                "saveAs": save_as,
            }
        )
    for suffix, source in (
        ("Mode", "syncMode"),
        ("Scope", "syncScope"),
        ("Summary", "syncSummary"),
        ("Done", "syncDone"),
        ("Writeback", "writeback"),
    ):
        tail.append(
            {
                "id": f"{prefix}Emit{suffix}",
                "op": "emit",
                "input": source,
                "saveAs": source,
            }
        )
    tail.append(
        {
            "id": f"{prefix}EmitCaptcha",
            "op": "emit",
            "input": "w78JwglxtCaptchaFlag",
            "saveAs": "jwglxtNeedCaptcha",
        }
    )
    return tail


def _timetable_steps(full_steps: list[dict], prelude: list[dict]) -> list[dict]:
    body = _slice(full_steps, "fetchTimetable", "filterSessionWeeks")
    return [
        *prelude,
        *body,
        _count("t95CountCourses", "courses", "coursesCount"),
        _count("t95CountSessions", "sessions", "sessionsCount"),
        _assert_rows(
            "t95RequireTimetable",
            "courses",
            "未从新教务识别出课表课程（课程为空或格式未识别），已保留原课表",
        ),
        *_writeback_tail(
            prefix="t95",
            mode="全量同步·课表",
            scope=DATASET_SCOPES[TIMETABLE_FLOW_ID],
            summary="课表同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条。",
            emits=[
                ("Semesters", "semesters", "semesters"),
                ("Courses", "courses", "courses"),
                ("Sessions", "sessions", "sessions"),
            ],
        ),
    ]


def _exams_steps(full_steps: list[dict], prelude: list[dict]) -> list[dict]:
    body = _slice(full_steps, "fetchExams", "filterExamSemester")
    return [
        *prelude,
        *body,
        _count("e95CountExams", "exams", "examsCount"),
        _assert_rows(
            "e95RequireExams",
            "exams",
            "未从新教务识别出考试安排（考试为空或格式未识别），已保留原考试安排",
        ),
        *_writeback_tail(
            prefix="e95",
            mode="全量同步·考试",
            scope=DATASET_SCOPES[EXAMS_FLOW_ID],
            summary="考试同步查询完成：考试 {{examsCount}} 门。",
            emits=[("Exams", "exams", "exams")],
        ),
    ]


def _plan_steps(full_steps: list[dict], prelude: list[dict]) -> list[dict]:
    page = _slice(full_steps, "fetchPlanPage", "parsePlanOther")
    mapping = _slice(full_steps, "parsePlanRequirements", "countPlanRequirements")
    return [
        *_without_semester(prelude),
        *page,
        *mapping,
        {
            "id": "p95PlanAnyRows",
            "op": "append_list",
            "inputs": ["planCourses", "planRequirements"],
            "saveAs": "planAnyRows",
        },
        _assert_rows(
            "p95RequirePlan",
            "planAnyRows",
            "未从新教务识别出培养方案（方案为空或格式未识别），已保留原培养方案",
        ),
        *_writeback_tail(
            prefix="p95",
            mode="全量同步·培养方案",
            scope=DATASET_SCOPES[PLAN_FLOW_ID],
            summary=(
                "培养方案同步查询完成：课程 {{planCoursesCount}} 门、"
                "学分要求 {{planRequirementsCount}} 项。"
            ),
            emits=[
                ("PlanCourses", "planCourses", "planCourses"),
                ("PlanRequirements", "planRequirements", "planRequirements"),
            ],
        ),
    ]


def _profile_steps(full_steps: list[dict], prelude: list[dict]) -> list[dict]:
    body = _slice(full_steps, "fetchProfile", "requireProfileHost")
    parse_profile = _step_by_id(full_steps, "parseProfile")
    extract_profile = _step_by_id(full_steps, "extractProfile")
    return [
        *_without_semester(prelude),
        *body,
        parse_profile,
        {
            "id": "s95ProfileRows",
            "op": "filter_list",
            "input": "profileRows",
            "field": "studentNo",
            "notEmpty": True,
            "saveAs": "profileRowsFilled",
        },
        _assert_rows(
            "s95RequireProfile",
            "profileRowsFilled",
            "未从新教务识别到学籍信息（学号为空或页面结构未识别），已保留原学籍",
        ),
        {**extract_profile, "input": "profileRowsFilled"},
        *_writeback_tail(
            prefix="s95",
            mode="全量同步·学籍",
            scope=DATASET_SCOPES[PROFILE_FLOW_ID],
            summary="学籍同步查询完成：学号、院系与专业信息已更新。",
            emits=[("Profile", "profile", "profileRow")],
        ),
    ]


SEMESTER_PRELUDE_STEPS = (
    "requireSemester",
    "defaultSemesterNameSafe",
    "defaultSemesterStartDateSafe",
    "defaultSemesterTotalWeeksSafe",
    "setSemesters",
    "s10StudentIdSafe",
    "s10SemesterTerms",
)


def _without_semester(prelude: list[dict]) -> list[dict]:
    """培养方案/学籍与当前学期无关：去掉学期断言与学期枚举，保留会话校验。"""
    return [
        step for step in prelude if step.get("id") not in SEMESTER_PRELUDE_STEPS
    ]


GRADE_ID_TEMPLATE = (
    "g-{{semesterId?}}-{{courseCode?}}-{{courseName?}}"
    "-{{nature?}}-{{examType?}}-{{scoreText?}}"
)


def _patch_grades(flows: dict) -> str:
    """成绩行补稳定 id，并加单页上限保护（不改查询参数、不加分页）。"""
    steps = _steps_of(flows, GRADES_FLOW_ID)
    map_step = next(
        (step for step in steps if step.get("id") == "mapGradesRaw"),
        None,
    )
    if map_step is None:
        raise SystemExit(f"{GRADES_FLOW_ID} 缺少 mapGradesRaw")
    fields = map_step.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("mapGradesRaw 缺少 fields")
    if "id" in fields:
        raise SystemExit("mapGradesRaw 已有 id，拒绝重复补丁")
    map_step["fields"] = {"id": {"value": GRADE_ID_TEMPLATE, "type": "string"}, **fields}

    if any(step.get("id") == "g95GradeTotalResultRaw" for step in steps):
        raise SystemExit(f"{GRADES_FLOW_ID} 已含上限保护，拒绝重复补丁")

    guard = [
        {
            "id": "g95GradeTotalResultRaw",
            "op": "extract",
            "input": "syncGradePage",
            "format": "json",
            "path": "totalResult",
            "optional": True,
            "default": "",
            "saveAs": "g95GradeTotalResultRaw",
        },
        {
            "id": "g95GradeTotalCountRaw",
            "op": "extract",
            "input": "syncGradePage",
            "format": "json",
            "path": "totalCount",
            "optional": True,
            "default": "",
            "saveAs": "g95GradeTotalCountRaw",
        },
        {
            "id": "g95GradeTotalSeed",
            "op": "set",
            "value": [
                {
                    "result": "{{g95GradeTotalResultRaw?}}",
                    "count": "{{g95GradeTotalCountRaw?}}",
                }
            ],
            "saveAs": "g95GradeTotalSeed",
        },
        {
            "id": "g95GradeTotalRows",
            "op": "map_records",
            "input": "g95GradeTotalSeed",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "g95GradeTotalRows",
            "fields": {
                "result": {"path": "result", "type": "int", "default": 0},
                "count": {"path": "count", "type": "int", "default": 0},
            },
        },
        {
            "id": "g95GradeTotalResultNum",
            "op": "extract",
            "input": "g95GradeTotalRows",
            "format": "json",
            "path": "0.result",
            "optional": True,
            "default": 0,
            "saveAs": "g95GradeTotalResultNum",
        },
        {
            "id": "g95GradeTotalCountNum",
            "op": "extract",
            "input": "g95GradeTotalRows",
            "format": "json",
            "path": "0.count",
            "optional": True,
            "default": 0,
            "saveAs": "g95GradeTotalCountNum",
        },
        {
            "id": "g95GradeFetchedCount",
            "op": "count_list",
            "input": "gradesRaw",
            "saveAs": "g95GradeFetchedCount",
        },
        {
            "id": "g95GradeTotalResultGuard",
            "op": "assert",
            "input": "g95GradeTotalResultNum",
            "lteVar": "g95GradeFetchedCount",
            "message": "成绩接口声明的总条数超过本次取回条数；为避免漏记已保留原成绩，请缩小查询范围后重试",
        },
        {
            "id": "g95GradeTotalCountGuard",
            "op": "assert",
            "input": "g95GradeTotalCountNum",
            "lteVar": "g95GradeFetchedCount",
            "message": "成绩接口声明的总条数超过本次取回条数；为避免漏记已保留原成绩，请缩小查询范围后重试",
        },
        {
            "id": "g95GradeTotalFieldSeed",
            "op": "set",
            "value": [
                {"present": "{{g95GradeTotalResultRaw?}}"},
                {"present": "{{g95GradeTotalCountRaw?}}"},
            ],
            "saveAs": "g95GradeTotalFieldSeed",
        },
        {
            "id": "g95GradeTotalFieldRows",
            "op": "filter_list",
            "input": "g95GradeTotalFieldSeed",
            "field": "present",
            "notEmpty": True,
            "saveAs": "g95GradeTotalFieldRows",
        },
        {
            "id": "g95GradeTotalFieldCount",
            "op": "count_list",
            "input": "g95GradeTotalFieldRows",
            "saveAs": "g95GradeTotalFieldCount",
        },
        {
            "id": "g95GradeLimitSeed",
            "op": "set",
            "value": [
                {
                    "fetched": "{{g95GradeFetchedCount}}",
                    "known": "{{g95GradeTotalFieldCount}}",
                }
            ],
            "saveAs": "g95GradeLimitSeed",
        },
        {
            "id": "g95GradeLimitRows",
            "op": "map_records",
            "input": "g95GradeLimitSeed",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "g95GradeLimitRows",
            "fields": {
                "fetched": {"path": "fetched", "type": "int", "default": 0},
                "known": {"path": "known", "type": "int", "default": 0},
            },
        },
        {
            "id": "g95GradeFullPageRows",
            "op": "filter_list",
            "input": "g95GradeLimitRows",
            "field": "fetched",
            "equals": 300,
            "saveAs": "g95GradeFullPageRows",
        },
        {
            "id": "g95GradeUnknownTotalRows",
            "op": "filter_list",
            "input": "g95GradeFullPageRows",
            "field": "known",
            "equals": 0,
            "saveAs": "g95GradeUnknownTotalRows",
        },
        {
            "id": "g95GradePageLimitGuard",
            "op": "assert",
            "input": "g95GradeUnknownTotalRows",
            "empty": True,
            "message": "成绩查询单页上限为 300 条，本次正好取满且接口未给出总条数，无法确认是否完整；已保留原成绩，请稍后重试",
        },
    ]

    anchor = _index_of(steps, "filterGradeSemester")
    steps[anchor + 1 : anchor + 1] = guard
    return "成绩行稳定 id + 300 条单页上限保护"


SYNC_SOURCES = ("jwglxt", "aexp", "matrix")
PERSISTED_STATES = ("none", "syncing", "success", "needsLogin", "offline", "failed")


def _flag(value: bool) -> str:
    """布尔变量在 `set` 模板里的插值文本。"""
    return "true" if value else "false"


def _host_code(flags: dict[str, bool]) -> str:
    if flags["ok"]:
        return "success"
    if flags["partial"]:
        return "partial"
    if flags["needsLogin"]:
        return "needsLogin"
    if flags["offline"]:
        return "offline"
    return "failed"


def _effective_code_values() -> dict[str, str]:
    """按 `hasHost-ok-partial-login-offline|persisted` 生成完整映射表。"""
    values: dict[str, str] = {}
    for has_host in (True, False):
        for ok in (True, False):
            for partial in (True, False):
                for login in (True, False):
                    for offline in (True, False):
                        state = (
                            f'{_flag(has_host)}-{_flag(ok)}-{_flag(partial)}'
                            f'-{_flag(login)}-{_flag(offline)}'
                        )
                        host_code = _host_code(
                            {
                                "ok": ok,
                                "partial": partial,
                                "needsLogin": login,
                                "offline": offline,
                            }
                        )
                        for persisted in PERSISTED_STATES:
                            values[f"{state}|{persisted}"] = (
                                host_code if has_host else persisted
                            )
    return values


def _patch_refresh_sources(flows: dict) -> str:
    """refreshSources 消费宿主新的「源级聚合 + 数据集明细」批次结果。"""
    steps = _steps_of(flows, "refreshSources")
    host_map = next(
        (step for step in steps if step.get("id") == "mapHostBatchSourceResults"),
        None,
    )
    if host_map is None:
        raise SystemExit("refreshSources 缺少 mapHostBatchSourceResults")
    fields = host_map.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("mapHostBatchSourceResults 缺少 fields")
    if "partial" in fields:
        raise SystemExit("mapHostBatchSourceResults 已含 partial，拒绝重复补丁")
    fields["partial"] = {"path": "partial", "type": "bool", "default": False}
    fields["label"] = {"path": "label", "type": "string", "default": ""}

    effective_values = _effective_code_values()
    for source in SYNC_SOURCES:
        partial_filter = [
            {
                "id": f"pt{source}Cnt",
                "op": "filter_list",
                "input": f"{source}HostMatch",
                "field": "partial",
                "equals": True,
                "saveAs": f"{source}PartialRows",
            },
            {
                "id": f"cpt{source}",
                "op": "count_list",
                "input": f"{source}PartialRows",
                "saveNonEmptyAs": f"{source}HostPartialFlag",
            },
        ]
        anchor = _index_of(steps, f"cof{source}")
        steps[anchor + 1 : anchor + 1] = partial_filter

        state_step = _step_ref(steps, f"key{source}HostState")
        state_step["value"] = (
            f"{{{{{source}HasHost}}}}"
            f"-{{{{{source}HostOkFlag}}}}"
            f"-{{{{{source}HostPartialFlag}}}}"
            f"-{{{{{source}HostLoginFlag}}}}"
            f"-{{{{{source}HostOfflineFlag}}}}"
        )

        code_step = _step_ref(steps, f"map{source}EffectiveCode")
        code_step["values"] = dict(effective_values)
        code_step["default"] = "none"

        label_step = _step_ref(steps, f"map{source}HostLabel")
        label_step["values"]["partial"] = "部分成功"
        tone_step = _step_ref(steps, f"map{source}HostTone")
        tone_step["values"]["partial"] = "warning"
        progress_step = _step_ref(steps, f"map{source}ProgressTone")
        progress_step["values"]["partial"] = "warning"

    return "源级 partial→部分成功 与数据集明细接线"


def apply(flows_document: dict) -> str:
    flows = _flows(flows_document)
    for flow_id in NEW_FLOW_IDS:
        if flow_id in flows:
            raise SystemExit(f"{flow_id} 已存在，拒绝重复补丁")
    if GRADES_FLOW_ID not in flows:
        raise SystemExit(f"缺少 {GRADES_FLOW_ID}，0.1.93 成绩同步流程应已存在")
    full_steps = _steps_of(flows, FULL_FLOW_ID)
    prelude = full_steps[: _index_of(full_steps, PRELUDE_END)]
    if not prelude:
        raise SystemExit("会话探测前置步骤为空")

    flows[TIMETABLE_FLOW_ID] = {
        "id": TIMETABLE_FLOW_ID,
        "steps": _timetable_steps(full_steps, prelude),
    }
    flows[EXAMS_FLOW_ID] = {
        "id": EXAMS_FLOW_ID,
        "steps": _exams_steps(full_steps, prelude),
    }
    flows[PLAN_FLOW_ID] = {
        "id": PLAN_FLOW_ID,
        "steps": _plan_steps(full_steps, prelude),
    }
    flows[PROFILE_FLOW_ID] = {
        "id": PROFILE_FLOW_ID,
        "steps": _profile_steps(full_steps, prelude),
    }
    grades_summary = _patch_grades(flows)
    refresh_summary = _patch_refresh_sources(flows)
    del flows[FULL_FLOW_ID]

    return (
        f"{len(NEW_FLOW_IDS)} 个数据项流程（课表/考试/培养方案/学籍），"
        f"成绩复用 {GRADES_FLOW_ID}（{grades_summary}）；{refresh_summary}；"
        f"已删除 {FULL_FLOW_ID}"
    )
