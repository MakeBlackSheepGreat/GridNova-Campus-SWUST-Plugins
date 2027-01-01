#!/usr/bin/env python3
"""0.1.97 flows patch：剩余插件侧缺口（I-11/I-12、S-17、S-28、A-13）。

四组独立、带重复应用守卫的补丁：
1. I-11/I-12：按四条切分规则把创新班详情剩余 18 处标题误切并回所属段正文
   （标题只认 一、… 这类小节名；编号列表与「（一）」形态并入正文；切分点不落在
   数字+小数点上；回归门 paragraphs.length ∈ [5,8]）。
2. S-17：成绩 id 从六元组回到基准的「学期 + 课程名」，改分不再换 id。
3. S-28：syncMatrixFull 删除课表链路（步骤 40–73 与课程/时段计数），能力边界
   收回到 grades/exams，输出不再含 courses/sessions。
4. A-13：三源同步的登录态断言补 errorKind=needsLogin，让「这是登录态校验」
   这条语义由宿主识别（验证码弹窗本身仍缺运行时的条件步进，见交付说明）。
"""

from __future__ import annotations

import re

TITLE_PATTERN = re.compile(r"^[一二三四五六七八九十]+、.{0,16}$")
EXPECTED_MERGES = {"inn03": 8, "inn04": 6, "inn17": 4}
PARAGRAPH_MIN = 5
PARAGRAPH_MAX = 8

GRADE_ID_STEP = "mapGradesRaw"
GRADE_ID_OLD = (
    "g-{{semesterId?}}-{{courseCode?}}-{{courseName?}}-{{nature?}}"
    "-{{examType?}}-{{scoreText?}}"
)
GRADE_ID_NEW = "g-{{semesterId?}}-{{courseName?}}"

MATRIX_FLOW = "syncMatrixFull"
TIMETABLE_CHAIN_IDS = [
    "matrixScanTimetable",
    "matrixMapCoursesRaw",
    "matrixFilterCourseId",
    "matrixFilterCourseName",
    "matrixDedupeCourses",
    "matrixMapSessionsRaw",
    "matrixFilterSessionCourse",
    "matrixFilterSessionSemester",
    "matrixFilterSessionWeekday",
    "matrixFilterSessionStart",
    "matrixFilterSessionEnd",
    "matrixFilterSessionWeeks",
    "matrixDedupeSessions",
    "matrixTimetableCourseCount",
    "matrixListRows",
    "matrixListRowsGated",
    "matrixListRowsWhenMatrixEmpty",
    "matrixListTimetable",
    "matrixListMapCoursesRaw",
    "matrixListFilterCourseId",
    "matrixListFilterCourseName",
    "matrixListDedupeCourses",
    "matrixListMapSessionsRaw",
    "matrixListFilterSessionCourse",
    "matrixListFilterSessionSemester",
    "matrixListFilterSessionWeekday",
    "matrixListFilterSessionStart",
    "matrixListFilterSessionEnd",
    "matrixListFilterSessionWeeks",
    "matrixListDedupeSessions",
    "matrixMergeCourses",
    "matrixMergeSessions",
    "countMatrixCourses",
    "countMatrixSessions",
]
TIMETABLE_EMIT_IDS = [
    "emitCourses",
    "emitSessions",
    "emitSyncCourses",
    "emitSyncSessions",
]
MATRIX_ANY_ROWS_STEP = "appendMatrixAnyRows"
MATRIX_ANY_ROWS_INPUTS = ["grades", "exams"]
MATRIX_SUMMARY_STEPS = ("setSyncSummary", "copymatrixSummaryText")
MATRIX_SUMMARY_OLD = (
    "老教务全量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 个、"
    "成绩 {{gradesCount}} 条、考试 {{examsCount}} 条。"
)
MATRIX_SUMMARY_NEW = (
    "老教务全量同步查询完成：成绩 {{gradesCount}} 条、考试 {{examsCount}} 条。"
)

NEEDS_LOGIN_ASSERTS = {
    "syncJwglxtTimetable": ["requireSessionHost", "requireSessionNoLogin"],
    "syncJwglxtExams": ["requireSessionHost", "requireSessionNoLogin"],
    "syncAexpFull": ["aexpCasLanding", "aexpNoLoginTimeout"],
    "syncMatrixFull": ["matrixCasLanding", "matrixNoLogin"],
}


def _flows(flows_document: dict) -> dict:
    flows = flows_document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _steps(flows: dict, name: str) -> list:
    flow = flows.get(name)
    if not isinstance(flow, dict):
        raise SystemExit(f"flows 缺少 {name}")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{name} 缺少 steps")
    return steps


def _innovation_step(flows: dict) -> dict:
    steps = _steps(flows, "innovationData")
    step = steps[0]
    if not isinstance(step.get("value"), list) or not step["value"]:
        raise SystemExit("innovationData.steps[0].value 应为班级数组")
    return step


def _merged_text(previous: dict, paragraph: dict) -> str:
    title = paragraph.get("title") or ""
    body = paragraph.get("text") or ""
    addition = title if not body else title + "\n" + body
    existing = previous.get("text") or ""
    return addition if not existing else existing + "\n" + addition


def _innovation_paragraphs(flows: dict) -> str:
    """I-11/I-12：非小节名标题一律并回所属段正文。"""
    classes = _innovation_step(flows)["value"]
    changed: dict[str, int] = {}
    for item in classes:
        paragraphs = item.get("paragraphs")
        if not isinstance(paragraphs, list) or not paragraphs:
            raise SystemExit(f"{item.get('id')} 缺少 paragraphs")
        kept: list = []
        merged = 0
        for paragraph in paragraphs:
            title = paragraph.get("title") or ""
            if title and not TITLE_PATTERN.match(title):
                if not kept:
                    raise SystemExit(
                        f"{item.get('id')} 首段标题 {title!r} 不是小节名，无从并回"
                    )
                kept[-1]["text"] = _merged_text(kept[-1], paragraph)
                merged += 1
                continue
            kept.append(paragraph)
        if merged:
            item["paragraphs"] = kept
            changed[item.get("id")] = merged

    if not changed:
        raise SystemExit("创新班标题误切已全部修复，拒绝重复补丁")
    if changed != EXPECTED_MERGES:
        raise SystemExit(f"标题误切分布与基准不符：{changed} != {EXPECTED_MERGES}")

    for item in classes:
        paragraphs = item["paragraphs"]
        if not PARAGRAPH_MIN <= len(paragraphs) <= PARAGRAPH_MAX:
            raise SystemExit(
                f"{item.get('id')} 段落数 {len(paragraphs)} 超出 "
                f"[{PARAGRAPH_MIN},{PARAGRAPH_MAX}]"
            )
        for paragraph in paragraphs:
            title = paragraph.get("title") or ""
            if title and not TITLE_PATTERN.match(title):
                raise SystemExit(f"{item.get('id')} 仍有非小节名标题 {title!r}")
    detail = ", ".join(f"{name}+{count}" for name, count in sorted(changed.items()))
    return (
        f"创新班标题误切并回正文 {sum(changed.values())} 处（{detail}），"
        "全部班级段落落在 [5,8]"
    )


def _grade_id(flows: dict) -> str:
    """S-17：成绩 id 只由学期与课程名决定。"""
    steps = _steps(flows, "syncJwglxtGrades")
    target = None
    for step in steps:
        if step.get("id") == GRADE_ID_STEP:
            target = step
            break
    if target is None:
        raise SystemExit(f"syncJwglxtGrades 缺少 {GRADE_ID_STEP}")
    fields = target.get("fields")
    if not isinstance(fields, dict) or "id" not in fields:
        raise SystemExit(f"{GRADE_ID_STEP} 缺少 id 字段")
    current = fields["id"].get("value")
    if current == GRADE_ID_NEW:
        raise SystemExit("成绩 id 已是「学期+课程名」，拒绝重复补丁")
    if current != GRADE_ID_OLD:
        raise SystemExit(f"成绩 id 现状既非旧值也非新值：{current!r}")
    fields["id"]["value"] = GRADE_ID_NEW
    return "成绩 id 六元组 -> g-{{semesterId?}}-{{courseName?}}"


def _matrix_without_timetable(flows: dict) -> str:
    """S-28：matrix 只同步成绩与考试，删掉整段课表链路。"""
    steps = _steps(flows, MATRIX_FLOW)
    ids = [step.get("id") for step in steps]
    if "matrixScanTimetable" not in ids:
        raise SystemExit("syncMatrixFull 已不含课表链路，拒绝重复补丁")
    missing = [step_id for step_id in TIMETABLE_CHAIN_IDS if step_id not in ids]
    if missing:
        raise SystemExit(f"课表链路步骤缺失：{missing}")
    removed = len(TIMETABLE_CHAIN_IDS) + len(TIMETABLE_EMIT_IDS)
    drop = set(TIMETABLE_CHAIN_IDS) | set(TIMETABLE_EMIT_IDS)

    kept = [step for step in steps if step.get("id") not in drop]
    steps[:] = kept

    by_id = {step.get("id"): step for step in steps}
    any_rows = by_id.get(MATRIX_ANY_ROWS_STEP)
    if any_rows is None:
        raise SystemExit(f"syncMatrixFull 缺少 {MATRIX_ANY_ROWS_STEP}")
    if any_rows.get("inputs") != MATRIX_ANY_ROWS_INPUTS:
        any_rows["inputs"] = list(MATRIX_ANY_ROWS_INPUTS)

    for summary_id in MATRIX_SUMMARY_STEPS:
        summary = by_id.get(summary_id)
        if summary is None:
            raise SystemExit(f"syncMatrixFull 缺少 {summary_id}")
        if summary.get("value") == MATRIX_SUMMARY_OLD:
            summary["value"] = MATRIX_SUMMARY_NEW
        elif summary.get("value") != MATRIX_SUMMARY_NEW:
            raise SystemExit(
                f"{summary_id} 汇总文案既非旧值也非新值：{summary.get('value')!r}"
            )

    for step in steps:
        if step.get("op") == "emit" and step.get("input") in ("courses", "sessions"):
            raise SystemExit(f"syncMatrixFull 仍有课表输出：{step.get('id')}")
    return (
        f"syncMatrixFull 删除课表链路 {len(TIMETABLE_CHAIN_IDS)} 步与 "
        f"{len(TIMETABLE_EMIT_IDS)} 个 courses/sessions 输出，共 -{removed} 步，"
        f"剩 {len(steps)} 步；断言输入收回到 grades/exams"
    )


def _needs_login_asserts(flows: dict) -> str:
    """A-13：三源同步的登录态断言声明 errorKind=needsLogin。"""
    touched = 0
    changed = 0
    for flow_name, assert_ids in NEEDS_LOGIN_ASSERTS.items():
        steps = _steps(flows, flow_name)
        by_id = {step.get("id"): step for step in steps}
        for assert_id in assert_ids:
            step = by_id.get(assert_id)
            if step is None or step.get("op") != "assert":
                raise SystemExit(f"{flow_name} 缺少登录态断言 {assert_id}")
            touched += 1
            if step.get("errorKind") == "needsLogin":
                continue
            step["errorKind"] = "needsLogin"
            changed += 1
    if changed == 0:
        raise SystemExit("同步登录态断言已声明 errorKind，拒绝重复补丁")
    return f"三源同步 {changed}/{touched} 处登录态断言补 errorKind=needsLogin"


def apply(flows_document: dict) -> str:
    flows = _flows(flows_document)
    summaries = [
        _innovation_paragraphs(flows),
        _grade_id(flows),
        _matrix_without_timetable(flows),
        _needs_login_asserts(flows),
    ]
    return "; ".join(summaries)


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_97.py 调用")
