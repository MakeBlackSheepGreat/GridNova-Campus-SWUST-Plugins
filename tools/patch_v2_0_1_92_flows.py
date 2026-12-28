#!/usr/bin/env python3
"""0.1.92 flows patch: 老教务 matrixPages 接入 parse_timetable_tables。

基准依据：

* 宿主协议 1.26.0 的 `parse_timetable_tables` 对齐 v5.1.1
  `GenericTableParser.scanPage`：按 `table_classify` 同阈值只解析课表表，
  `rowspan`/`colspan` 覆盖格、`<br>` 换行、节次/周次缺省与旧版一致。
* 0.1.91 的 `syncMatrixFull` 已有 `matrixPages` 多页 HTML 输入，成绩与考试
  分别由 `parseMatrixGradesPages` / `parseMatrixExamsPages` 解析。

本切片只改 `syncMatrixFull`：

1. 在 `matrixFetchLinks` 之后插入 `parse_timetable_tables`，输入
   `matrixPages`，`allowEmpty` 为 true；没有候选表、候选表都不是课表或课表
   没有可解析行时返回空结果，不使流程失败。
2. 把扫描结果的 `courses` / `sessions` 映射成宿主中性 schema，经名称/时间
   过滤和 id 去重后写入 `courses` / `sessions` 变量，并 emit 到
   `courses`、`sessions`、`syncCourses`、`syncSessions`。
3. `matrixAnyRows` 加入课程与时段，使纯课表页也能成功同步；成绩/考试步骤
   保持原样。没有课表匹配时课程/时段为空列表，宿主 `Repository.merge`
   不会用空 `sessions` 生成待替换学期集合，也不会删除已有课程/时段。
"""

from __future__ import annotations

FLOW_ID = "syncMatrixFull"
ANCHOR = "matrixFetchLinks"
SCAN_STEP_ID = "matrixScanTimetable"

SUMMARY = (
    "老教务全量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 个、"
    "成绩 {{gradesCount}} 条、考试 {{examsCount}} 条。"
)


def _steps(document: dict) -> list[dict]:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    flow = flows.get(FLOW_ID)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {FLOW_ID}")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{FLOW_ID} 缺少 steps")
    return steps


def _by_id(steps: list[dict], step_id: str) -> dict:
    for step in steps:
        if step.get("id") == step_id:
            return step
    raise SystemExit(f"{FLOW_ID} 缺少步骤 {step_id}")


def _insert_after(steps: list[dict], anchor_id: str, additions: list[dict]) -> None:
    index = next(
        (i for i, step in enumerate(steps) if step.get("id") == anchor_id),
        -1,
    )
    if index < 0:
        raise SystemExit(f"{FLOW_ID} 缺少锚点 {anchor_id}")
    steps[index + 1 : index + 1] = additions


def _emit(step_id: str, input_name: str, save_as: str) -> dict:
    return {
        "id": step_id,
        "op": "emit",
        "input": input_name,
        "saveAs": save_as,
    }


def _timetable_steps() -> list[dict]:
    return [
        {
            "id": SCAN_STEP_ID,
            "op": "parse_timetable_tables",
            "input": "matrixPages",
            "tableSelector": "table",
            "headerRows": 5,
            "semesterId": "{{activeSemesterId}}",
            "allowEmpty": True,
            "saveAs": "matrixTimetableScan",
        },
        {
            "id": "matrixMapCoursesRaw",
            "op": "map_records",
            "input": "matrixTimetableScan",
            "items": "courses",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "matrixCoursesRaw",
            "fields": {
                "id": {"path": "id", "type": "string"},
                "semesterId": {"path": "semesterId", "type": "string"},
                "name": {"path": "name", "type": "string"},
                "teacher": {"path": "teacher", "type": "auto", "default": None},
            },
        },
        {
            "id": "matrixFilterCourseId",
            "op": "filter_list",
            "input": "matrixCoursesRaw",
            "field": "id",
            "notEmpty": True,
            "saveAs": "matrixCourses0",
        },
        {
            "id": "matrixFilterCourseName",
            "op": "filter_list",
            "input": "matrixCourses0",
            "field": "name",
            "notEmpty": True,
            "saveAs": "matrixCourses1",
        },
        {
            "id": "matrixDedupeCourses",
            "op": "append_list",
            "inputs": ["matrixCourses1"],
            "uniqueBy": "id",
            "saveAs": "courses",
        },
        {
            "id": "matrixMapSessionsRaw",
            "op": "map_records",
            "input": "matrixTimetableScan",
            "items": "sessions",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "matrixSessionsRaw",
            "fields": {
                "id": {"path": "id", "type": "string"},
                "courseId": {"path": "courseId", "type": "string"},
                "semesterId": {"path": "semesterId", "type": "string"},
                "weekday": {"path": "weekday", "type": "int"},
                "startSlot": {"path": "startSlot", "type": "int"},
                "endSlot": {"path": "endSlot", "type": "int"},
                "weeks": {"path": "weeks", "type": "weeks"},
                "location": {"path": "location", "type": "auto", "default": None},
                "teacher": {"path": "teacher", "type": "auto", "default": None},
            },
        },
        {
            "id": "matrixFilterSessionCourse",
            "op": "filter_list",
            "input": "matrixSessionsRaw",
            "field": "courseId",
            "notEmpty": True,
            "saveAs": "matrixSessions0",
        },
        {
            "id": "matrixFilterSessionSemester",
            "op": "filter_list",
            "input": "matrixSessions0",
            "field": "semesterId",
            "notEmpty": True,
            "saveAs": "matrixSessions1",
        },
        {
            "id": "matrixFilterSessionWeekday",
            "op": "filter_list",
            "input": "matrixSessions1",
            "field": "weekday",
            "matches": "^[1-7]$",
            "saveAs": "matrixSessions2",
        },
        {
            "id": "matrixFilterSessionStart",
            "op": "filter_list",
            "input": "matrixSessions2",
            "field": "startSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "matrixSessions3",
        },
        {
            "id": "matrixFilterSessionEnd",
            "op": "filter_list",
            "input": "matrixSessions3",
            "field": "endSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "matrixSessions4",
        },
        {
            "id": "matrixFilterSessionWeeks",
            "op": "filter_list",
            "input": "matrixSessions4",
            "field": "weeks",
            "notEmpty": True,
            "saveAs": "matrixSessions5",
        },
        {
            "id": "matrixDedupeSessions",
            "op": "append_list",
            "inputs": ["matrixSessions5"],
            "uniqueBy": "id",
            "saveAs": "sessions",
        },
        {
            "id": "countMatrixCourses",
            "op": "count_list",
            "input": "courses",
            "saveAs": "coursesCount",
        },
        {
            "id": "countMatrixSessions",
            "op": "count_list",
            "input": "sessions",
            "saveAs": "sessionsCount",
        },
    ]


def apply(flows_document: dict) -> str:
    steps = _steps(flows_document)
    ids = [step.get("id") for step in steps]
    if SCAN_STEP_ID in ids:
        raise SystemExit(f"{FLOW_ID} 已接入 {SCAN_STEP_ID}，拒绝重复补丁")
    if ids.count(ANCHOR) != 1:
        raise SystemExit(f"{FLOW_ID} 缺少唯一锚点 {ANCHOR}")

    append_rows = _by_id(steps, "appendMatrixAnyRows")
    if append_rows.get("inputs") != ["grades", "exams"]:
        raise SystemExit("appendMatrixAnyRows 基线不是 grades/exams，拒绝叠加")
    append_rows["inputs"] = ["courses", "sessions", "grades", "exams"]

    for step_id in ("setSyncSummary", "copymatrixSummaryText"):
        _by_id(steps, step_id)["value"] = SUMMARY

    _insert_after(steps, ANCHOR, _timetable_steps())
    _insert_after(
        steps,
        "emitSemesters",
        [
            _emit("emitCourses", "courses", "courses"),
            _emit("emitSessions", "sessions", "sessions"),
        ],
    )
    _insert_after(
        steps,
        "emitSyncExams",
        [
            _emit("emitSyncCourses", "courses", "syncCourses"),
            _emit("emitSyncSessions", "sessions", "syncSessions"),
        ],
    )

    return (
        f"{FLOW_ID} steps={len(steps)} "
        f"scan={SCAN_STEP_ID} emits=courses,sessions,syncCourses,syncSessions"
    )
