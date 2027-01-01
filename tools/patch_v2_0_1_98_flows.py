#!/usr/bin/env python3
"""0.1.98 flows patch：宿主 1.32.0 声明 + 剩余 plugin-gap（S-19/S-22/S-23/S-29）。

六组独立、带重复应用守卫的补丁：
1. L-23/L-24：校历页与日程不再写死学期/假期日期表，改读宿主快照
   schoolCalendar / schoolHolidays；假期色标由 holiday_overview 生成（只带 tone），
   「休」角标由插件自己补。
2. S-50：培养方案 PDF 字节请求声明 request.maxBytes=24 MiB 与
   followRedirects=false，登录跳转不再被静默跟随。
3. S-29：老教务「没识别出数据表」由 assert 整源失败改成 warnings 通道
   （count_list + map_value + emit），宿主据此保留上次数据并降为部分成功。
4. S-19：考试 kssj/cdmc/zwh 的占位词（-、待定、未放开不可查…）用负向前瞻正则
   剔除，真实值不受影响。
5. S-23：实验教务分页上限 12 页改 20 页。
6. S-22：新增 detectAexpSite（stuIndex.jsp 探测 + AEXP 版本与登录态判定）。
"""

from __future__ import annotations

HOLIDAY_MARK_LABEL = "休"
HOLIDAY_MARKS_RAW = "calendarMarksRaw"
HOLIDAY_MARKS_STEP = "holidayMarkLabels98"

PDF_REQUEST_STEP = "bytes"
PDF_MAX_BYTES = 24 * 1024 * 1024

MATRIX_NO_DATA_WARNING = "未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据"

PLACEHOLDER_GUARD = (
    "^(?!(?:-+|—+|.*待定|未安排|未公布|暂未公布|未放开不可查|暂无.*|无|null|None)$)"
    "(.+)$"
)
PLACEHOLDER_FIELDS = ("location", "seatNo", "examType")

AEXP_PAGE_MAX = 20
DETECT_AEXP_FLOW = "detectAexpSite"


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


def _by_id(steps: list, step_id: str, flow_name: str) -> dict:
    for step in steps:
        if step.get("id") == step_id:
            return step
    raise SystemExit(f"{flow_name} 缺少步骤 {step_id}")


def _insert_after_key(node: dict, anchor: str, key: str, value: object) -> None:
    if node.get(key) == value:
        return
    rebuilt: dict = {}
    placed = False
    for name, item in node.items():
        if name == key:
            continue
        rebuilt[name] = item
        if name == anchor:
            rebuilt[key] = value
            placed = True
    if not placed:
        rebuilt[key] = value
    node.clear()
    node.update(rebuilt)


def _insert_after_id(steps: list, anchor: str, block: list) -> None:
    index = [step.get("id") for step in steps].index(anchor)
    steps[index + 1 : index + 1] = block


def _holiday_marks_step() -> dict:
    return {
        "id": HOLIDAY_MARKS_STEP,
        "op": "map_records",
        "input": HOLIDAY_MARKS_RAW,
        "skipNonMapItems": True,
        "saveAs": "calendarMarks",
        "fields": {
            "date": {"path": "date", "type": "string", "default": ""},
            "tone": {"path": "tone", "type": "string", "default": "danger"},
            "label": {"value": HOLIDAY_MARK_LABEL, "type": "string"},
        },
    }


def _calendar_from_profile(flows: dict) -> str:
    """L-23/L-24：校历页与日程改用 schoolCalendar / schoolHolidays 快照。"""
    steps = _steps(flows, "refreshCalendar")
    ids = [step.get("id") for step in steps]
    if "hset" not in ids and "bset" not in ids:
        raise SystemExit("refreshCalendar 已无写死日期表，拒绝重复补丁")
    for step_id in ("hset", "bset"):
        if step_id in ids:
            steps.remove(_by_id(steps, step_id, "refreshCalendar"))

    semesters = _by_id(steps, "so", "refreshCalendar")
    if semesters.get("builtin") != "builtinTerms":
        raise SystemExit(f"semester_overview.builtin 现状不是 builtinTerms：{semesters.get('builtin')!r}")
    semesters["builtin"] = "schoolCalendar"

    holidays = _by_id(steps, "ho", "refreshCalendar")
    if holidays.get("holidays") != "holidays":
        raise SystemExit(f"holiday_overview.holidays 现状不是 holidays：{holidays.get('holidays')!r}")
    holidays["holidays"] = "schoolHolidays"
    _insert_after_key(holidays, "holidays", "saveMarksAs", HOLIDAY_MARKS_RAW)

    if "holidayMarks86" in [step.get("id") for step in steps]:
        steps.remove(_by_id(steps, "holidayMarks86", "refreshCalendar"))
    _insert_after_id(steps, "ho", [_holiday_marks_step()])

    month = _steps(flows, "pickMonth")
    month_holidays = _by_id(month, "ho", "pickMonth")
    if month_holidays.get("holidays") != "holidays":
        raise SystemExit(f"pickMonth.holiday_overview.holidays 现状不是 holidays：{month_holidays.get('holidays')!r}")
    month_holidays["holidays"] = "schoolHolidays"
    _insert_after_key(month_holidays, "holidays", "saveMarksAs", HOLIDAY_MARKS_RAW)
    _insert_after_id(month, "ho", [_holiday_marks_step()])
    _insert_after_id(
        month,
        "e2",
        [{"id": "e3marks", "op": "emit", "input": "calendarMarks", "saveAs": "calendarMarks"}],
    )

    remaining = [
        step.get("id")
        for step in steps
        if "2026-09-15" in str(step) or "2026-10-01" in str(step)
    ]
    if remaining:
        raise SystemExit(f"refreshCalendar 仍有写死假期日期：{remaining}")
    return (
        "校历改用 schoolCalendar/schoolHolidays 快照：删 hset/bset/holidayMarks86 三份写死表，"
        "semester_overview.builtin=schoolCalendar，holiday_overview 出 tone-only marks"
        f"（{HOLIDAY_MARKS_STEP} 补「{HOLIDAY_MARK_LABEL}」角标），pickMonth 同步重算并 emit"
    )


def _pdf_request_limits(flows: dict) -> str:
    """S-50：PDF 字节请求声明 24 MiB 上限并关掉重定向跟随。"""
    steps = _steps(flows, "loadPlanPdf")
    step = _by_id(steps, PDF_REQUEST_STEP, "loadPlanPdf")
    if step.get("op") != "request":
        raise SystemExit(f"loadPlanPdf.{PDF_REQUEST_STEP} 不是 request 步骤")
    if step.get("maxBytes") == PDF_MAX_BYTES and step.get("followRedirects") is False:
        raise SystemExit("PDF 请求已声明 maxBytes/followRedirects，拒绝重复补丁")
    if step.get("responseType") != "base64":
        raise SystemExit(f"PDF 请求 responseType 不是 base64：{step.get('responseType')!r}")
    _insert_after_key(step, "responseType", "maxBytes", PDF_MAX_BYTES)
    _insert_after_key(step, "maxBytes", "followRedirects", False)
    return (
        f"loadPlanPdf.{PDF_REQUEST_STEP} 补 request.maxBytes={PDF_MAX_BYTES}（24 MiB）"
        "与 followRedirects=false"
    )


def _matrix_no_data_warning(flows: dict) -> str:
    """S-29：老教务无数据不再整源失败，改走 warnings 通道。"""
    steps = _steps(flows, "syncMatrixFull")
    ids = [step.get("id") for step in steps]
    if "s29EmitWarnings" in ids:
        raise SystemExit("syncMatrixFull 已走 warnings 通道，拒绝重复补丁")
    if "requireMatrixData" not in ids:
        raise SystemExit("syncMatrixFull 缺少 requireMatrixData 断言")
    steps.remove(_by_id(steps, "requireMatrixData", "syncMatrixFull"))
    _insert_after_id(
        steps,
        "appendMatrixAnyRows",
        [
            {
                "id": "s29AnyRowsCount",
                "op": "count_list",
                "input": "matrixAnyRows",
                "saveAs": "matrixAnyCount",
            },
            {
                "id": "s29NoDataWarning",
                "op": "map_value",
                "input": "matrixAnyCount",
                "values": {"0": MATRIX_NO_DATA_WARNING},
                "default": "",
                "saveAs": "matrixNoDataWarning",
            },
            {
                "id": "s29EmitWarnings",
                "op": "emit",
                "input": "matrixNoDataWarning",
                "saveAs": "warnings",
            },
        ],
    )
    for step in steps:
        if step.get("op") == "assert" and step.get("id") == "requireMatrixData":
            raise SystemExit("requireMatrixData 未被移除")
    return (
        "syncMatrixFull 去掉 requireMatrixData 硬失败，补 count_list+map_value+emit 三步行，"
        f"零条记录时输出 warnings「{MATRIX_NO_DATA_WARNING}」"
    )


def _exam_placeholders(flows: dict) -> str:
    """S-19：考试字段占位词剔除（真实值不动）。"""
    steps = _steps(flows, "syncJwglxtExams")
    step = _by_id(steps, "mapExamsRaw", "syncJwglxtExams")
    fields = step.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("mapExamsRaw 缺少 fields")
    changed = []
    for name in PLACEHOLDER_FIELDS:
        field = fields.get(name)
        if not isinstance(field, dict):
            raise SystemExit(f"mapExamsRaw 缺少字段 {name}")
        if field.get("regex") == PLACEHOLDER_GUARD:
            continue
        if "regex" in field:
            raise SystemExit(f"mapExamsRaw.{name} 已有其他正则：{field.get('regex')!r}")
        _insert_after_key(field, "path", "regex", PLACEHOLDER_GUARD)
        _insert_after_key(field, "regex", "group", 1)
        changed.append(name)
    if not changed:
        raise SystemExit("考试占位词守卫已声明，拒绝重复补丁")
    return f"mapExamsRaw 占位词守卫：{', '.join(changed)} 用负向前瞻剔除占位词后保留真实值"


def _aexp_page_limit(flows: dict) -> str:
    """S-23：实验教务分页上限 12 → 20。"""
    changed = []
    for flow_name in ("syncAexpLight", "syncAexpFull"):
        step = _by_id(_steps(flows, flow_name), "aexpPages", flow_name)
        if step.get("op") != "http_pages":
            raise SystemExit(f"{flow_name}.aexpPages 不是 http_pages")
        if step.get("maxPages") == AEXP_PAGE_MAX:
            continue
        if step.get("maxPages") != 12:
            raise SystemExit(f"{flow_name}.aexpPages.maxPages 现状不是 12：{step.get('maxPages')!r}")
        step["maxPages"] = AEXP_PAGE_MAX
        changed.append(flow_name)
    if not changed:
        raise SystemExit("实验教务分页上限已是 20，拒绝重复补丁")
    return f"{' / '.join(changed)} 的 aexpPages.maxPages 12 -> {AEXP_PAGE_MAX}"


def _detect_aexp_flow() -> dict:
    probe_url = "https://sjjx.dean.swust.edu.cn/aexp/stuIndex.jsp"
    return {
        "steps": [
            {
                "id": "s22ReadDesktopUa",
                "op": "storage_read",
                "key": "ua.desktop",
                "default": (
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                ),
                "saveAs": "uaDesktop",
            },
            {
                "id": "s22ProbeTargets",
                "op": "set",
                "value": [{"label": "aexp 实践教学首页", "url": probe_url}],
                "saveAs": "aexpSiteProbeTargets",
            },
            {
                "id": "s22ProbePages",
                "op": "fetch_urls",
                "input": "aexpSiteProbeTargets",
                "headers": {
                    "User-Agent": "{{uaDesktop}}",
                    "Accept": "text/html,application/xhtml+xml",
                },
                "responseType": "text",
                "max": 1,
                "saveAs": "aexpSiteProbePages",
            },
            {
                "id": "s22ProbeStatus",
                "op": "extract",
                "input": "aexpSiteProbePages",
                "format": "json",
                "path": "0.status",
                "optional": True,
                "default": 0,
                "saveAs": "aexpSiteProbeStatus",
            },
            {
                "id": "s22ProbeOk",
                "op": "extract",
                "input": "aexpSiteProbePages",
                "format": "json",
                "path": "0.ok",
                "optional": True,
                "default": False,
                "saveAs": "aexpSiteProbeOk",
            },
            {
                "id": "s22ProbeUrl",
                "op": "extract",
                "input": "aexpSiteProbePages",
                "format": "json",
                "path": "0.url",
                "saveAs": "aexpSiteProbeUrl",
            },
            {
                "id": "s22ProbeFinalUrl",
                "op": "extract",
                "input": "aexpSiteProbePages",
                "format": "json",
                "path": "0.finalUrl",
                "optional": True,
                "default": "",
                "saveAs": "aexpSiteProbeFinalUrl",
            },
            {
                "id": "s22ProbeBody",
                "op": "extract",
                "input": "aexpSiteProbePages",
                "format": "json",
                "path": "0.body",
                "optional": True,
                "default": "",
                "saveAs": "aexpSiteBody",
            },
            {
                "id": "s22EvidenceRows",
                "op": "filter_list",
                "input": "aexpSiteProbePages",
                "field": "body",
                "matches": "aexp|实践教学|stuIndex",
                "saveAs": "aexpSiteEvidenceRows",
            },
            {
                "id": "s22EvidenceCount",
                "op": "count_list",
                "input": "aexpSiteEvidenceRows",
                "saveAs": "aexpSiteEvidenceCount",
                "saveNonEmptyAs": "aexpSiteMatched",
            },
            {
                "id": "s22LoginRows",
                "op": "filter_list",
                "input": "aexpSiteProbePages",
                "field": "body",
                "matches": "login\\.jsp|请输入用户名|统一身份认证",
                "saveAs": "aexpSiteLoginRows",
            },
            {
                "id": "s22LoginHit",
                "op": "count_list",
                "input": "aexpSiteLoginRows",
                "saveNonEmptyAs": "aexpSiteLoginHit",
            },
            {
                "id": "s22StateKey",
                "op": "set",
                "value": "{{aexpSiteProbeOk}}|{{aexpSiteLoginHit}}",
                "saveAs": "aexpSiteStateKey",
            },
            {
                "id": "s22State",
                "op": "map_value",
                "input": "aexpSiteStateKey",
                "values": {
                    "true|true": "needsLogin",
                    "true|false": "detected",
                    "false|true": "needsLogin",
                    "false|false": "offline",
                },
                "default": "offline",
                "saveAs": "aexpSiteDetectState",
            },
            {
                "id": "s22TokAexp",
                "op": "extract",
                "input": "aexpSiteBody",
                "format": "regex",
                "pattern": "(aexp)",
                "group": 1,
                "optional": True,
                "default": "",
                "saveAs": "aexpSiteTokenAexp",
            },
            {
                "id": "s22TokPractice",
                "op": "extract",
                "input": "aexpSiteBody",
                "format": "regex",
                "pattern": "(实践教学)",
                "group": 1,
                "optional": True,
                "default": "",
                "saveAs": "aexpSiteTokenPractice",
            },
            {
                "id": "s22TokStuIndex",
                "op": "extract",
                "input": "aexpSiteBody",
                "format": "regex",
                "pattern": "(stuIndex)",
                "group": 1,
                "optional": True,
                "default": "",
                "saveAs": "aexpSiteTokenStuIndex",
            },
            {
                "id": "s22EvidenceText",
                "op": "set",
                "value": "{{aexpSiteTokenAexp}}|{{aexpSiteTokenPractice}}|{{aexpSiteTokenStuIndex}}",
                "saveAs": "aexpSiteEvidence",
            },
            {
                "id": "s22Version",
                "op": "set",
                "value": "AEXP",
                "saveAs": "aexpSiteVersion",
            },
            {
                "id": "emitAexpSiteMatched",
                "op": "emit",
                "input": "aexpSiteMatched",
                "saveAs": "aexpSiteMatched",
            },
            {
                "id": "emitAexpSiteVersion",
                "op": "emit",
                "input": "aexpSiteVersion",
                "saveAs": "aexpSiteVersion",
            },
            {
                "id": "emitAexpSiteDetectState",
                "op": "emit",
                "input": "aexpSiteDetectState",
                "saveAs": "aexpSiteDetectState",
            },
            {
                "id": "emitAexpSiteEvidence",
                "op": "emit",
                "input": "aexpSiteEvidence",
                "saveAs": "aexpSiteEvidence",
            },
            {
                "id": "emitAexpSiteEvidenceCount",
                "op": "emit",
                "input": "aexpSiteEvidenceCount",
                "saveAs": "aexpSiteEvidenceCount",
            },
            {
                "id": "emitAexpSiteProbeStatus",
                "op": "emit",
                "input": "aexpSiteProbeStatus",
                "saveAs": "aexpSiteProbeStatus",
            },
            {
                "id": "emitAexpSiteProbeUrl",
                "op": "emit",
                "input": "aexpSiteProbeUrl",
                "saveAs": "aexpSiteProbeUrl",
            },
            {
                "id": "emitAexpSiteProbeFinalUrl",
                "op": "emit",
                "input": "aexpSiteProbeFinalUrl",
                "saveAs": "aexpSiteProbeFinalUrl",
            },
        ],
        "id": DETECT_AEXP_FLOW,
    }


def _detect_aexp_site(flows: dict) -> str:
    """S-22：新增 detectAexpSite（站点识别 + 版本 + 登录态）。"""
    if DETECT_AEXP_FLOW in flows:
        raise SystemExit(f"{DETECT_AEXP_FLOW} 已存在，拒绝重复补丁")
    rebuilt: dict = {}
    placed = False
    for name, flow in flows.items():
        if name == DETECT_AEXP_FLOW:
            continue
        rebuilt[name] = flow
        if name == "detectJwglxtSite":
            rebuilt[DETECT_AEXP_FLOW] = _detect_aexp_flow()
            placed = True
    if not placed:
        raise SystemExit("flows 缺少 detectJwglxtSite，无法定位新 flow 位置")
    flows.clear()
    flows.update(rebuilt)
    steps = _steps(flows, DETECT_AEXP_FLOW)
    return (
        f"新增 {DETECT_AEXP_FLOW}（{len(steps)} 步）：stuIndex.jsp 探测、"
        "aexp/实践教学/stuIndex 三段证据、版本 AEXP、login.jsp/请输入用户名 判 needsLogin"
    )


def apply(flows_document: dict) -> str:
    flows = _flows(flows_document)
    summaries = [
        _calendar_from_profile(flows),
        _pdf_request_limits(flows),
        _matrix_no_data_warning(flows),
        _exam_placeholders(flows),
        _aexp_page_limit(flows),
        _detect_aexp_site(flows),
    ]
    return "; ".join(summaries)


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_98.py 调用")
