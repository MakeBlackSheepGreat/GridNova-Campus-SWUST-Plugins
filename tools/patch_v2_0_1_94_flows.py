#!/usr/bin/env python3
"""0.1.94 flows patch: 老教务 matrixPages 课表单元格块与列表行回退（协议 1.28.0）。

基准依据：

* 宿主协议 1.28.0 的 `parse_timetable_tables` 新增可选 `cellBlockSelector`：
  对每个星期列单元格先按插件声明的相对选择器取子块，逐块解析课程；没有
  子块命中时回退整格解析。`.kbcontent`/`.kbcontent1` 只写在插件 JSON。
* 宿主协议 1.28.0 新增 `parse_timetable_rows`：把列表型课表行归一化为
  课程/时段，id 由宿主 `stableId` 生成（课程 `mx-`、时段 `mxs-`），周次
  缺省 `[1]`，缺课程名/星期/节次的行按 v5.1.1 列表解析语义跳过。
* 0.1.93 的 `syncMatrixFull` 已用 `parse_timetable_tables` 扫描 `matrixPages`，
  但只解析星期网格，不拆同格多课程，也没有 `#kblist` 这类列表型课表回退。

本切片只改 `syncMatrixFull`：

1. 保留 `matrixScanTimetable` 现有参数，只追加 `cellBlockSelector`
   （`.kbcontent, .kbcontent1`），网格扫描口径不变。
2. 在 `matrixDedupeSessions` 之后、`countMatrixCourses` 之前插入列表回退：
   先统计矩阵扫描得到的课程数 `matrixCourseCount`，再用 `parse_tables`
   （`tableSelector: table`、`all: true`、`allowEmpty: true`、通用列别名
   课程名称/课程、教师、地点、节次、周次、星期）从同一批 `matrixPages`
   读列表行；给行挂上 `gate={{matrixCourseCount}}` 并只保留 `gate == "0"`
   的行，因此矩阵扫描一旦产出课程，列表行全部被丢弃。
3. 过滤后的行交给 `parse_timetable_rows`，映射/过滤口径与矩阵路径一致，
   最后按 id 用 `append_list` 并入 `courses`/`sessions`；`countMatrixCourses`
   与 `countMatrixSessions` 在合并之后重算，摘要计数与 emit 自动包含回退
   结果。`sourceId` 仍固定为 `matrix`，`appendMatrixAnyRows` 与 emit 不变。

所有校本文本（列别名、单元格块选择器）都留在插件 JSON，宿主不读取固定
选择器。
"""

from __future__ import annotations

FLOW_ID = "syncMatrixFull"
SCAN_STEP_ID = "matrixScanTimetable"
ANCHOR_STEP_ID = "matrixDedupeSessions"
CELL_BLOCK_SELECTOR = ".kbcontent, .kbcontent1"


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


def _fallback_steps() -> list[dict]:
    return [
        {
            "id": "matrixTimetableCourseCount",
            "op": "count_list",
            "input": "courses",
            "saveAs": "matrixCourseCount",
        },
        {
            "id": "matrixListRows",
            "op": "parse_tables",
            "input": "matrixPages",
            "tableSelector": "table",
            "all": True,
            "allowEmpty": True,
            "saveAs": "matrixListRows",
            "columns": {
                "name": {
                    "aliases": ["课程名称", "课程", "课程名"],
                    "optional": False,
                },
                "teacher": {
                    "aliases": ["教师", "任课教师"],
                    "optional": True,
                },
                "location": {
                    "aliases": ["地点", "上课地点"],
                    "optional": True,
                },
                "slots": {
                    "aliases": ["节次", "上课节次"],
                    "optional": False,
                },
                "weeks": {
                    "aliases": ["周次", "上课周次"],
                    "optional": True,
                },
                "weekday": {
                    "aliases": ["星期", "上课星期"],
                    "optional": False,
                },
            },
        },
        {
            "id": "matrixListRowsGated",
            "op": "map_records",
            "input": "matrixListRows",
            "saveAs": "matrixListRowsGated",
            "fields": {
                "name": {"path": "name", "type": "auto", "default": None},
                "teacher": {"path": "teacher", "type": "auto", "default": None},
                "location": {"path": "location", "type": "auto", "default": None},
                "slots": {"path": "slots", "type": "auto", "default": None},
                "weeks": {"path": "weeks", "type": "auto", "default": None},
                "weekday": {"path": "weekday", "type": "auto", "default": None},
                "gate": {
                    "value": "{{matrixCourseCount}}",
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "matrixListRowsWhenMatrixEmpty",
            "op": "filter_list",
            "input": "matrixListRowsGated",
            "field": "gate",
            "equals": "0",
            "saveAs": "matrixListRows0",
        },
        {
            "id": "matrixListTimetable",
            "op": "parse_timetable_rows",
            "input": "matrixListRows0",
            "semesterId": "{{activeSemesterId}}",
            "allowEmpty": True,
            "saveAs": "matrixListTimetable",
        },
        {
            "id": "matrixListMapCoursesRaw",
            "op": "map_records",
            "input": "matrixListTimetable",
            "items": "courses",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "matrixListCoursesRaw",
            "fields": {
                "id": {"path": "id", "type": "string"},
                "semesterId": {"path": "semesterId", "type": "string"},
                "name": {"path": "name", "type": "string"},
                "teacher": {"path": "teacher", "type": "auto", "default": None},
            },
        },
        {
            "id": "matrixListFilterCourseId",
            "op": "filter_list",
            "input": "matrixListCoursesRaw",
            "field": "id",
            "notEmpty": True,
            "saveAs": "matrixListCourses0",
        },
        {
            "id": "matrixListFilterCourseName",
            "op": "filter_list",
            "input": "matrixListCourses0",
            "field": "name",
            "notEmpty": True,
            "saveAs": "matrixListCourses1",
        },
        {
            "id": "matrixListDedupeCourses",
            "op": "append_list",
            "inputs": ["matrixListCourses1"],
            "uniqueBy": "id",
            "saveAs": "matrixListCourses",
        },
        {
            "id": "matrixListMapSessionsRaw",
            "op": "map_records",
            "input": "matrixListTimetable",
            "items": "sessions",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "matrixListSessionsRaw",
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
            "id": "matrixListFilterSessionCourse",
            "op": "filter_list",
            "input": "matrixListSessionsRaw",
            "field": "courseId",
            "notEmpty": True,
            "saveAs": "matrixListSessions0",
        },
        {
            "id": "matrixListFilterSessionSemester",
            "op": "filter_list",
            "input": "matrixListSessions0",
            "field": "semesterId",
            "notEmpty": True,
            "saveAs": "matrixListSessions1",
        },
        {
            "id": "matrixListFilterSessionWeekday",
            "op": "filter_list",
            "input": "matrixListSessions1",
            "field": "weekday",
            "matches": "^[1-7]$",
            "saveAs": "matrixListSessions2",
        },
        {
            "id": "matrixListFilterSessionStart",
            "op": "filter_list",
            "input": "matrixListSessions2",
            "field": "startSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "matrixListSessions3",
        },
        {
            "id": "matrixListFilterSessionEnd",
            "op": "filter_list",
            "input": "matrixListSessions3",
            "field": "endSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "matrixListSessions4",
        },
        {
            "id": "matrixListFilterSessionWeeks",
            "op": "filter_list",
            "input": "matrixListSessions4",
            "field": "weeks",
            "notEmpty": True,
            "saveAs": "matrixListSessions5",
        },
        {
            "id": "matrixListDedupeSessions",
            "op": "append_list",
            "inputs": ["matrixListSessions5"],
            "uniqueBy": "id",
            "saveAs": "matrixListSessions",
        },
        {
            "id": "matrixMergeCourses",
            "op": "append_list",
            "inputs": ["courses", "matrixListCourses"],
            "uniqueBy": "id",
            "saveAs": "courses",
        },
        {
            "id": "matrixMergeSessions",
            "op": "append_list",
            "inputs": ["sessions", "matrixListSessions"],
            "uniqueBy": "id",
            "saveAs": "sessions",
        },
    ]


def apply(flows_document: dict) -> str:
    steps = _steps(flows_document)
    ids = [step.get("id") for step in steps]
    if "matrixListRows" in ids or "matrixListTimetable" in ids:
        raise SystemExit(f"{FLOW_ID} 已接入课表列表回退，拒绝重复补丁")
    if ids.count(ANCHOR_STEP_ID) != 1:
        raise SystemExit(f"{FLOW_ID} 缺少唯一锚点 {ANCHOR_STEP_ID}")

    scan = _by_id(steps, SCAN_STEP_ID)
    if scan.get("op") != "parse_timetable_tables":
        raise SystemExit(f"{SCAN_STEP_ID} 不是 parse_timetable_tables")
    if scan.get("input") != "matrixPages" or scan.get("saveAs") != "matrixTimetableScan":
        raise SystemExit(f"{SCAN_STEP_ID} 基线输入/输出与预期不符")
    if scan.get("cellBlockSelector") is not None:
        raise SystemExit(f"{SCAN_STEP_ID} 已声明 cellBlockSelector，拒绝重复补丁")
    scan["cellBlockSelector"] = CELL_BLOCK_SELECTOR

    anchor_index = ids.index(ANCHOR_STEP_ID)
    if ids[anchor_index + 1] != "countMatrixCourses":
        raise SystemExit("countMatrixCourses 不在 matrixDedupeSessions 之后，拒绝叠加")
    merge_steps = _fallback_steps()
    _insert_after(steps, ANCHOR_STEP_ID, merge_steps)

    append_rows = _by_id(steps, "appendMatrixAnyRows")
    if append_rows.get("inputs") != ["courses", "sessions", "grades", "exams"]:
        raise SystemExit("appendMatrixAnyRows 基线不是 courses/sessions/grades/exams")
    source_id = _by_id(steps, "setSourceId")
    if source_id.get("value") != "matrix" or source_id.get("saveAs") != "sourceIdValue":
        raise SystemExit("setSourceId 基线不是 matrix/sourceIdValue")

    return (
        f"{FLOW_ID} steps={len(steps)} "
        f"cellBlockSelector={CELL_BLOCK_SELECTOR!r} "
        f"fallback={len(merge_steps)} steps (gate=matrixCourseCount==0)"
    )
