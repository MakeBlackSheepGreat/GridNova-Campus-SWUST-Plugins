#!/usr/bin/env python3
"""0.1.104 flows 补丁：C-20 按学期分组改用宿主 `group_courses`。

基准 v5.1.1 `lib/ui/credit_model.dart:114-154` 的 `SemesterGroup` / `groupBySemester`：
按 `semesterName ?? '未安排学期'` 分组，未安排永远排最后、其余按学期名倒序，每组带
学分合计、门数、已修学分与「全完成」标记。宿主协议 1.37.0 新增 `group_courses`
（`lib/plugins/runtime/credit_metrics.dart:287` 的 `groupCoursesBySemester`，解析
`declarative_flow_parse_part.dart:1721`、执行 `declarative_flow.dart:1111-1122`），
口径与基准逐条一致，插件因此不再自行维护学期分组。

本轮在 `refreshCredit` 里声明两步：

- `c104SemesterGroups`：`group_courses` 以插件数据快照的 `semesterGroup`
  （`plugin_data_snapshot.dart:350-354`，已是建议学期优先、缺省「未安排」的口径）
  为分组键，`unassignedLabel` 取基准在学分页用的「未安排」；
- `c104EmitSemesterGroups`：把分组模型发光成 `creditSemesterGroups`，由学分页
  「按学期汇总」列表绑定（未安排置尾、学期倒序、门数/学分/已修学分/全完成）。

培养方案页的按学期课程表仍用 `group_rows`（按「学期 + 课程号 + 课程名」合并重复行，
是去重口径而不是学期分组），不在本步替换范围，理由见本轮报告。
"""

from __future__ import annotations

import copy

CREDIT_FLOW = "refreshCredit"
ANCHOR_STEP = "cs"

# 分组来源：宿主快照给每门课算好的学期分组键（建议学期 → 实际学期 → 未安排）。
SEMESTER_FIELD = "semesterGroup"
# 学分页沿用基准 credit_page.dart:248 的「未安排」文案。
UNASSIGNED_LABEL = "未安排"
GROUP_SAVE_AS = "creditSemesterGroups104"
EMIT_SAVE_AS = "creditSemesterGroups"

# C-47：培养方案 PDF 的空文本降级与专业名归一比较（宿主 1.38.0）。
PLAN_FLOW = "loadPlanPdf"
PDF_TEXT_STEP = "text"
PDF_RESULT_VAR = "planPdfResult"
PDF_TEXT_VAR = "planPdfText"
PDF_FAILURE_VAR = "c47PdfTextFailure"
PDF_EMPTY_GUARD = "c47PdfEmptyIssue"
EMPTY_ISSUE = "PDF 缺少文本层，暂不支持扫描版"
PLAN_GUARD_STEP = "planGuard"
MAJOR_TARGET_STEP = "c47MajorTarget"
MAJOR_GUARD_STEP = "c47MajorGuard"
MAJOR_NORM_STEP = "c47MajorNorm104"
PDF_NORM_STEP = "c47PdfTextNorm104"
MAJOR_ISSUE = "无法确认 PDF 与当前专业匹配"


def build_steps() -> list:
    """锚点之后插入的两步（顺序即执行顺序）。"""

    return [
        {
            "id": "c104SemesterGroups",
            "op": "group_courses",
            "courses": "planCourses",
            "field": SEMESTER_FIELD,
            "unassignedLabel": UNASSIGNED_LABEL,
            "saveAs": GROUP_SAVE_AS,
        },
        {
            "id": "c104EmitSemesterGroups",
            "op": "emit",
            "input": GROUP_SAVE_AS,
            "saveAs": EMIT_SAVE_AS,
        },
    ]


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _patch_pdf_degrade(steps: list) -> str:
    """C-47：pdf_text 空文本降级成 issue，不再中断整轮。"""
    target = None
    for step in steps:
        if isinstance(step, dict) and step.get("id") == PDF_TEXT_STEP:
            target = step
            break
    if target is None:
        raise SystemExit("C-47 缺少 pdf_text 步骤 " + PDF_TEXT_STEP)
    if target.get("op") != "pdf_text":
        raise SystemExit("C-47 锚点步骤不是 pdf_text：" + repr(target.get("op")))
    if "onFail" in target:
        raise SystemExit("C-47 pdf_text 已声明 onFail，拒绝重复补丁")
    target["onFail"] = "continue"
    target["saveErrorAs"] = PDF_FAILURE_VAR
    steps.insert(
        steps.index(target) + 1,
        {
            "id": PDF_EMPTY_GUARD,
            "op": "assert",
            "input": PDF_RESULT_VAR,
            "empty": False,
            "message": EMPTY_ISSUE,
        },
    )
    return (
        "C-47 pdf_text 声明 onFail=continue（saveErrorAs=" + PDF_FAILURE_VAR
        + "），失败时 " + PDF_EMPTY_GUARD + " 逐字给「" + EMPTY_ISSUE + "」"
    )


def _patch_major_normalize(steps: list) -> str:
    """C-47：专业名比较两侧都过 normalize_text（去空白 + 全角折半角）。"""
    ids = [step.get("id") for step in steps if isinstance(step, dict)]
    for step_id in (MAJOR_NORM_STEP, PDF_NORM_STEP):
        if step_id in ids:
            raise SystemExit("C-47 归一化步骤已存在，拒绝重复补丁：" + step_id)
    guard = None
    for step in steps:
        if isinstance(step, dict) and step.get("id") == MAJOR_GUARD_STEP:
            guard = step
            break
    if guard is None:
        raise SystemExit("C-47 缺少断言步骤 " + MAJOR_GUARD_STEP)
    if guard.get("message") != MAJOR_ISSUE:
        raise SystemExit("C-47 专业名断言文案变化：" + repr(guard.get("message")))
    if guard.get("input") != PDF_TEXT_VAR or guard.get("containsVar") != MAJOR_TARGET_STEP:
        raise SystemExit("C-47 专业名断言形状变化，拒绝重复补丁：" + repr(guard))
    rebuilt: list = []
    for step in steps:
        rebuilt.append(step)
        if not isinstance(step, dict):
            continue
        if step.get("id") == PLAN_GUARD_STEP:
            rebuilt.append(
                {
                    "id": PDF_NORM_STEP,
                    "op": "normalize_text",
                    "input": PDF_TEXT_VAR,
                    "stripWhitespace": True,
                    "fullWidthToHalf": True,
                    "saveAs": PDF_NORM_STEP,
                }
            )
        elif step.get("id") == MAJOR_TARGET_STEP:
            rebuilt.append(
                {
                    "id": MAJOR_NORM_STEP,
                    "op": "normalize_text",
                    "input": MAJOR_TARGET_STEP,
                    "stripWhitespace": True,
                    "fullWidthToHalf": True,
                    "saveAs": MAJOR_NORM_STEP,
                }
            )
    if len(rebuilt) != len(steps) + 2:
        raise SystemExit("C-47 归一化步骤插入位置异常")
    steps[:] = rebuilt
    guard["input"] = PDF_NORM_STEP
    guard["containsVar"] = MAJOR_NORM_STEP
    return (
        "C-47 专业名比较改为两侧 " + MAJOR_NORM_STEP + "/" + PDF_NORM_STEP
        + " 各过一遍 normalize_text（去空白 + 全角折半角）后字面包含"
    )


def apply(document: dict) -> str:
    flows = _flows(document)
    flow = flows.get(CREDIT_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + CREDIT_FLOW)
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit("流程 " + CREDIT_FLOW + " 缺少 steps 数组")
    block = build_steps()
    block_ids = [step["id"] for step in block]
    present = [step.get("id") for step in steps if isinstance(step, dict)]
    existing = [step_id for step_id in block_ids if step_id in present]
    if existing:
        raise SystemExit("C-20 分组块已存在，拒绝重复补丁：" + repr(existing))
    anchor = None
    for index, step in enumerate(steps):
        if isinstance(step, dict) and step.get("id") == ANCHOR_STEP:
            anchor = index
            break
    if anchor is None:
        raise SystemExit("C-20 缺少锚点步骤 " + ANCHOR_STEP)
    guard = steps[anchor]
    if guard.get("op") != "credit_summary" or guard.get("input") != "planCourses":
        raise SystemExit("C-20 锚点形状变化：" + repr(guard))
    steps[anchor + 1 : anchor + 1] = copy.deepcopy(block)
    plan_flow = flows.get(PLAN_FLOW)
    if not isinstance(plan_flow, dict):
        raise SystemExit("缺少流程 " + PLAN_FLOW)
    plan_steps = plan_flow.get("steps")
    if not isinstance(plan_steps, list):
        raise SystemExit("流程 " + PLAN_FLOW + " 缺少 steps 数组")
    degrade = _patch_pdf_degrade(plan_steps)
    normalize = _patch_major_normalize(plan_steps)
    return "；".join(
        [
            "C-20 学分页按学期分组改用 group_courses（field=" + SEMESTER_FIELD
            + "、未安排置尾、学期倒序、带 credit/completedCredit/allCompleted），插入 "
            + str(len(block)) + " 步",
            degrade,
            normalize,
        ]
    )


if __name__ == "__main__":
    raise SystemExit("本文件由 build_v2_0_1_104.py 加载，不单独运行")

