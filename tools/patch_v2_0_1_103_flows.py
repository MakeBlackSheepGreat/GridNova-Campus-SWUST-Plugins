#!/usr/bin/env python3
"""0.1.103 flows 补丁：C-47 培养方案 PDF 文本校验（v5.1.1 `lib/fetch/plan_pdf.dart:108-137`）。

基准 `parsePlanPages` 的四条 issue 里，已有两条在 `loadPlanPdf` 上：

* `majorGuard`：缺专业 → 「未获取到学籍专业，请重新全量同步」（C-45）；
* `planGuard`：全文明文里须有「培养方案/培养计划」→「无法确认 PDF 与当前专业匹配」。

本轮补齐 C-47 剩下的三条判定，并按基准的同一句 issue 文案输出：

1. 专业名命中：基准先 `major.replaceAll(RegExp(r"\s+|[（(].*?[）)]"), "")` 去掉空白与
   括号说明，再要求空白收窄后的明文包含该专业名。流程侧用 `extract`（正则组 1）去掉
   括号说明与首尾空白，再用 `assert.containsVar` 要求 PDF 明文包含该专业名；失败文案
   与 `planGuard` 同句（基准这两条条件共用一个 issue）。
2. 年级不符：基准只对「以 培养方案/培养计划 结尾」的小标题行取 `(20\d{2})级`，与学籍
   年级里的第一个四位年份比较，任一不符即「培养方案 PDF 与当前年级不匹配」。流程侧用
   `match_records` 收集带年级的小标题、`filter_list.equalsVar` 取与学籍年级一致的部分，
   再用 `assert.lteVar` 比较两个计数（总数 <= 命中数 等价于「没有不符的行」）。
   `optionalVars: true` 让学籍年级为空时该筛选中性化，与基准 grade 为空时跳过一致。
3. 含其他专业：基准对同一个小标题取专业名命名组，以「大类」结尾的公共课标题放行，其余
   与本专业名不符的标题一律判「培养方案 PDF 包含其他专业，无法确定个人课程」。流程侧用
   `match_records` 收集标题里的专业名，两条 `filter_list`（`containsVar` 本专业名、
   `matches` 大类结尾）取放行项，`append_list` 合并后与标题总数比较计数。

空文本 issue「PDF 缺少文本层，暂不支持扫描版」由宿主 `pdf_text` 的 `PDF_TEXT_EMPTY` 抛出
（`lib/plugins/runtime/pdf_text.dart:150`，与基准逐字一致），流程侧既无法重述也不会重复
声明，见本轮报告。
"""

from __future__ import annotations

import copy

PLAN_FLOW = "loadPlanPdf"
ANCHOR_STEP = "planGuard"

# v5.1.1 `lib/fetch/plan_pdf.dart` 的 issue 原文（逐字）。
MAJOR_ISSUE = "无法确认 PDF 与当前专业匹配"
GRADE_ISSUE = "培养方案 PDF 与当前年级不匹配"
OTHER_MAJOR_ISSUE = "培养方案 PDF 包含其他专业，无法确定个人课程"

# 学籍专业去括号说明与首尾空白（基准先把专业名里的空白与括号说明去掉）。
MAJOR_TARGET_PATTERN = r"^\s*([^（(\s][^（(]*?)\s*(?:[（(].*)?$"
# 小标题里的专业名（基准 titles 命名组 + 以 培养方案/计划 结尾）。
HEADING_NAME_PATTERN = r"(?<name>[\u4e00-\u9fff]{2,32})专业(?:本科)?(?:人才)?培\s*养\s*(?:方\s*案|计\s*划)"
# 小标题里的年级：同一行 64 字内还有培养方案/计划算同一条标题（基准按行扫描）。
HEADING_YEAR_PATTERN = r"(?<year>20[0-9]{2})级(?=[^\n]{0,64}?培\s*养\s*(?:方\s*案|计\s*划))"
# 学籍年级取第一个四位年份（基准 RegExp(r"20\d{2}").firstMatch(grade)）。
GRADE_YEAR_PATTERN = r"(20[0-9]{2})"
# 基准放行以「大类」结尾的公共课标题。
CATEGORY_TITLE_PATTERN = r"大类$"


def build_steps() -> list:
    """planGuard 之后插入的 C-47 判定块（顺序即执行顺序）。"""

    return [
        {
            "id": "c47MajorTarget",
            "op": "extract",
            "input": "planMajorText",
            "format": "regex",
            "pattern": MAJOR_TARGET_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "c47MajorTarget",
        },
        {
            "id": "c47MajorGuard",
            "op": "assert",
            "input": "planPdfText",
            "containsVar": "c47MajorTarget",
            "message": MAJOR_ISSUE,
        },
        {
            "id": "c47HeadingNames",
            "op": "match_records",
            "input": "planPdfPages",
            "itemPath": "text",
            "pattern": HEADING_NAME_PATTERN,
            "max": 40,
            "allowEmpty": True,
            "saveAs": "c47HeadingNames",
        },
        {
            "id": "c47SelfNames",
            "op": "filter_list",
            "input": "c47HeadingNames",
            "field": "name",
            "containsVar": "c47MajorTarget",
            "trimVar": True,
            "saveAs": "c47SelfNames",
        },
        {
            "id": "c47CategoryNames",
            "op": "filter_list",
            "input": "c47HeadingNames",
            "field": "name",
            "matches": CATEGORY_TITLE_PATTERN,
            "saveAs": "c47CategoryNames",
        },
        {
            "id": "c47AcceptedNames",
            "op": "append_list",
            "inputs": [
                "c47SelfNames",
                "c47CategoryNames",
            ],
            "uniqueBy": "name",
            "saveAs": "c47AcceptedNames",
        },
        {
            "id": "c47HeadingCount",
            "op": "count_list",
            "input": "c47HeadingNames",
            "saveAs": "c47HeadingCount",
        },
        {
            "id": "c47AcceptedCount",
            "op": "count_list",
            "input": "c47AcceptedNames",
            "saveAs": "c47AcceptedCount",
        },
        {
            "id": "c47OtherMajorGuard",
            "op": "assert",
            "input": "c47HeadingCount",
            "lteVar": "c47AcceptedCount",
            "message": OTHER_MAJOR_ISSUE,
        },
        {
            "id": "c47GradeYear",
            "op": "extract",
            "input": "planGradeTextRaw",
            "format": "regex",
            "pattern": GRADE_YEAR_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "c47GradeYear",
        },
        {
            "id": "c47PdfYears",
            "op": "match_records",
            "input": "planPdfPages",
            "itemPath": "text",
            "pattern": HEADING_YEAR_PATTERN,
            "max": 40,
            "allowEmpty": True,
            "saveAs": "c47PdfYears",
        },
        {
            "id": "c47YearEqual",
            "op": "filter_list",
            "input": "c47PdfYears",
            "field": "year",
            "equalsVar": "c47GradeYear",
            "optionalVars": True,
            "saveAs": "c47YearEqual",
        },
        {
            "id": "c47YearTotal",
            "op": "count_list",
            "input": "c47PdfYears",
            "saveAs": "c47YearTotal",
        },
        {
            "id": "c47YearEqualCount",
            "op": "count_list",
            "input": "c47YearEqual",
            "saveAs": "c47YearEqualCount",
        },
        {
            "id": "c47GradeGuard",
            "op": "assert",
            "input": "c47YearTotal",
            "lteVar": "c47YearEqualCount",
            "message": GRADE_ISSUE,
        },
    ]


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def apply(document: dict) -> str:
    flows = _flows(document)
    flow = flows.get(PLAN_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + PLAN_FLOW)
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit("流程 " + PLAN_FLOW + " 缺少 steps 数组")
    block = build_steps()
    block_ids = [step["id"] for step in block]
    present = [step.get("id") for step in steps if isinstance(step, dict)]
    existing = [step_id for step_id in block_ids if step_id in present]
    if existing:
        raise SystemExit("C-47 判定块已存在，拒绝重复补丁：" + repr(existing))
    anchor = None
    for index, step in enumerate(steps):
        if isinstance(step, dict) and step.get("id") == ANCHOR_STEP:
            anchor = index
            break
    if anchor is None:
        raise SystemExit("C-47 缺少锚点步骤 " + ANCHOR_STEP)
    guard = steps[anchor]
    if guard.get("op") != "assert" or guard.get("message") != MAJOR_ISSUE:
        raise SystemExit("C-47 锚点形状变化：" + repr(guard))
    if guard.get("input") != "planPdfText":
        raise SystemExit("C-47 锚点输入变化：" + repr(guard.get("input")))
    steps[anchor + 1 : anchor + 1] = copy.deepcopy(block)
    return (
        "C-47 补三条 PDF 文本判定（专业名命中 / 年级不符 / 含其他专业），"
        "插入 " + str(len(block)) + " 步，文案取 v5.1.1 原文"
    )
