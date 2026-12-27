#!/usr/bin/env python3
"""0.1.91 flows patch: S-10 `semester_terms` + S-20 `calendar_terms`。

基准依据（v5.1.1 `sources/swust-jwglxt/jwglxt.dart`）：

* S-10 `_resolveTerm`（约 487-525 行）：学期 id → 课表页 `select#xnm/xqm`
  选中项/首项 → `input#xnm/xqm` → 按 8 月分界的月份兜底；`_xqmToSemesterIndex`
  固定 3↔1、12↔2、16↔3。
* S-10 `_enumerateTerms`（约 527-570 行）：入学年取学号前 4 位且落在
  2015..当前学年，否则当前学年往前 3 年；逐学年倒序枚举，当前学年只补已经
  开始的学期。
* S-20 `_fetchCalendar`（约 1550-1634 行）：按顺序 POST 四个校历候选
  （`/xtgl/index_cxXqlb.html` 无参、带 `gnmkdm=N2151`、`/xqlb`、`/jcxx`），
  读取 `xqlbList/items/rows`，`xnm/xqm/xqkssj(qsrq|startDate)/
  xqjssj(jsrq|endDate)`，周数 `ceil((end-start)/7).clamp(16,26)`，无结束日按
  20；空表继续下一个候选，全部失败返回空表且调用方保留旧学期。

本切片只改三处：

1. `syncJwglxtLight`：删掉 `extractTermYear`/`extractTermIndex`/`mapTermXqm`
   三条手写解码，改为在 `fetchTimetable` 前插入 `semester_terms`。写入
   `termYear`/`termXqm` 两个既有变量名，`fetchTimetable`/`fetchExams` 的
   表单与全部 emit 输出保持不变；枚举结果只落在内部变量 `termOptions`，
   不经 emit 暴露（宿主没有循环 op，本切片不宣称多学期批抓）。
2. `syncJwglxtFull`：同一替换，保持 `termYear`/`termXqm` 与既有输出不变。
3. 新增 `syncCalendarTerms`：候选 URL、方法、表单与 Referer 全部声明在插件
   自己的 flows.json，宿主不新增任何校历常量；`calendar_terms` 结果映射回
   既有 `semesters` schema（id/name/startDate/totalWeeks），`writeback` 只在
   至少一个学期时输出 true，全候选失败或空表时不写回。
"""

from __future__ import annotations

FLOW_IDS = ("syncJwglxtLight", "syncJwglxtFull")
LEGACY_STEPS = ("extractTermYear", "extractTermIndex", "mapTermXqm")
ANCHOR = "fetchTimetable"
NEW_FLOW_ID = "syncCalendarTerms"

DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)

# 与 v5.1.1 `_fetchCalendar` 的候选顺序一致；路径、查询与表单都声明在插件仓。
CALENDAR_CANDIDATES = (
    (
        "校历列表",
        "https://jwxt.swust.edu.cn/xtgl/index_cxXqlb.html",
    ),
    (
        "校历列表 N2151",
        "https://jwxt.swust.edu.cn/xtgl/index_cxXqlb.html?gnmkdm=N2151",
    ),
    (
        "xqlb 列表",
        "https://jwxt.swust.edu.cn/xqlb/xqlb_cxXqlb.html",
    ),
    (
        "jcxx 列表",
        "https://jwxt.swust.edu.cn/jcxx/xqlb_cxXqlb.html",
    ),
)


def _s10_steps() -> list[dict]:
    return [
        {
            "id": "s10StudentIdSafe",
            "op": "default_var",
            "input": "studentId",
            "default": "",
            "saveAs": "studentIdSafe",
        },
        {
            "id": "s10SemesterTerms",
            "op": "semester_terms",
            "semester": "activeSemesterId",
            "page": "sessionPage",
            "studentId": "studentIdSafe",
            "studentIdYearDigits": 4,
            "minEnrollmentYear": 2015,
            "historyYears": 3,
            "indexCodes": ["3", "12", "16"],
            "saveXnmAs": "termYear",
            "saveXqmAs": "termXqm",
            "saveSourceAs": "termSource",
            "saveTermsAs": "termOptions",
            "saveSemesterIdAs": "termSemesterId",
        },
    ]


def _calendar_candidates() -> list[dict]:
    candidates: list[dict] = []
    for label, url in CALENDAR_CANDIDATES:
        candidates.append(
            {
                "label": label,
                "url": url,
                "method": "POST",
                "form": {"xnm": "", "xqm": ""},
                "headers": {
                    "User-Agent": "{{uaDesktop}}",
                    "Referer": url,
                },
            }
        )
    return candidates


def _calendar_flow() -> dict:
    return {
        "id": NEW_FLOW_ID,
        "steps": [
            {
                "id": "s20ReadDesktopUa",
                "op": "storage_read",
                "key": "ua.desktop",
                "default": DESKTOP_UA,
                "saveAs": "uaDesktop",
            },
            {
                "id": "s20CalendarTerms",
                "op": "calendar_terms",
                "candidates": _calendar_candidates(),
                "allowEmpty": True,
                "saveTermsAs": "calendarTerms",
                "saveSourceAs": "calendarSource",
            },
            {
                "id": "s20MapSemesters",
                "op": "map_records",
                "input": "calendarTerms",
                "skipNonMapItems": True,
                "saveAs": "semesters",
                "fields": {
                    "id": {
                        "path": "semesterId",
                        "type": "string",
                        "default": "",
                    },
                    "name": {"path": "name", "type": "string", "default": ""},
                    "startDate": {
                        "path": "startDate",
                        "type": "string",
                        "default": "",
                    },
                    "totalWeeks": {
                        "path": "totalWeeks",
                        "type": "auto",
                        "default": 20,
                    },
                },
            },
            {
                "id": "s20CountSemesters",
                "op": "count_list",
                "input": "semesters",
                "saveAs": "calendarTermCount",
                "saveNonEmptyAs": "hasCalendarTerms",
            },
            {
                "id": "s20Summary",
                "op": "map_value",
                "input": "hasCalendarTerms",
                "values": {
                    "true": "校历同步完成：学期开学日与周数已写回。",
                    "false": "校历接口未返回学期，未写入任何数据，原学期保留。",
                },
                "default": "校历接口未返回学期，未写入任何数据，原学期保留。",
                "saveAs": "calendarSummary",
            },
            {
                "id": "s20Writeback",
                "op": "emit",
                "input": "hasCalendarTerms",
                "saveAs": "writeback",
            },
            {
                "id": "s20EmitSemesters",
                "op": "emit",
                "input": "semesters",
                "saveAs": "semesters",
            },
            {
                "id": "s20EmitSummary",
                "op": "emit",
                "input": "calendarSummary",
                "saveAs": "syncSummary",
            },
            {
                "id": "s20EmitCount",
                "op": "emit",
                "input": "calendarTermCount",
                "saveAs": "calendarTermCount",
            },
        ],
    }


def _apply_s10(flow: dict, flow_id: str) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit(f"{flow_id} 缺少 steps")
    ids = [step.get("id") for step in steps if isinstance(step, dict)]
    if len(ids) != len(steps):
        raise SystemExit(f"{flow_id} 存在非对象步骤")

    new_ids = {step["id"] for step in _s10_steps()}
    if new_ids & set(ids):
        raise SystemExit(f"{flow_id} 已应用 S-10 补丁")
    missing = [step_id for step_id in LEGACY_STEPS if step_id not in ids]
    if missing:
        raise SystemExit(f"{flow_id} 缺少待替换步骤：{', '.join(missing)}")
    if ANCHOR not in ids:
        raise SystemExit(f"{flow_id} 缺少锚点步骤 {ANCHOR}")

    before = len(steps)
    steps[:] = [step for step in steps if step.get("id") not in LEGACY_STEPS]
    anchor_index = [step.get("id") for step in steps].index(ANCHOR)
    steps[anchor_index:anchor_index] = _s10_steps()

    if len(steps) != before - len(LEGACY_STEPS) + len(_s10_steps()):
        raise SystemExit(f"{flow_id} 步骤数变化超出预期")
    inserted = [step.get("id") for step in steps[anchor_index : anchor_index + 2]]
    if inserted != [step["id"] for step in _s10_steps()]:
        raise SystemExit(f"{flow_id} 新步骤未落在 {ANCHOR} 之前：{inserted}")
    after_ids = [step.get("id") for step in steps]
    if any(step_id in after_ids for step_id in LEGACY_STEPS):
        raise SystemExit(f"{flow_id} 仍残留手写学期解码步骤")

    term_consumers = [
        step
        for step in steps
        if step.get("op") == "request"
        and any(
            "{{termYear}}" in str(value) or "{{termXqm}}" in str(value)
            for value in (step.get("form") or {}).values()
        )
    ]
    if not term_consumers:
        raise SystemExit(f"{flow_id} 没有继续使用 termYear/termXqm 的请求")


def apply(flows_document: dict) -> str:
    flows = flows_document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    if NEW_FLOW_ID in flows:
        raise SystemExit(f"{NEW_FLOW_ID} 已存在，拒绝重复添加")

    for flow_id in FLOW_IDS:
        flow = flows.get(flow_id)
        if not isinstance(flow, dict):
            raise SystemExit(f"缺少流程 {flow_id}")
        if flow.get("id") != flow_id:
            raise SystemExit(f"{flow_id} 的 id 字段不一致")
        _apply_s10(flow, flow_id)

    flows[NEW_FLOW_ID] = _calendar_flow()
    total_steps = sum(
        1 for flow in flows.values() for _ in flow.get("steps", [])
    )
    return (
        f"s10={','.join(FLOW_IDS)} replaced={len(LEGACY_STEPS)}; "
        f"s20={NEW_FLOW_ID} steps={len(flows[NEW_FLOW_ID]['steps'])}; "
        f"flows={len(flows)} steps={total_steps}"
    )
