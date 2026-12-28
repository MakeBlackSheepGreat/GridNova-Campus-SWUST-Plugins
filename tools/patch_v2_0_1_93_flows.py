#!/usr/bin/env python3
"""0.1.93 flows patch: 新增 `syncJwglxtGrades`（成绩页下拉显式成绩同步）。

基准依据：

* 0.1.92 的 `syncJwglxtFull` 已经包含新教务登录态探测、验证码标记和成绩解析
  （`fetchGrades` → `mapGradesRaw` → `filterGradeCourse` → `filterGradeSemester`）。
* 成绩页（`pages.academics`）此前只声明本地重算的 `refresh`（`refreshAcademics`），
  下拉不会触发任何网络同步。

本切片只做两件事：

1. 从 `syncJwglxtFull` 原样复制登录态探测、验证码标记、成绩抓取/映射/过滤与计数
   步骤，组成独立的 `syncJwglxtGrades` 流程。复制是逐步骤复制的，避免两套成绩
   口径漂移；每个复制步骤都带有 `storage_read` 的 `uaDesktop`、`jwglxtPrevState`
   等自足的前置变量，不依赖 `syncJwglxtFull` 中段的课表/考试变量。
2. 流程末尾声明 `writeback=true` 并 emit 成绩、来源、同步摘要与验证码标记，
   供 `sourceSync` 组按用户主动触发直接 dryRun → 事务写回，不新增确认弹窗。

成绩为空时不写回（`g93RequireGrades` 失败并给出明确文案），与既有全量同步
`requireAnyData` 的空结果门禁保持一致。

另外给 `refreshAcademics` 末尾补两步：读取 `source_jwglxt_enabled` 并 emit
`jwglxtEnabled`。成绩页的 `sourceSync.gradesSync` 用该字段判定数据源是否启用，
与学分页 `refreshCredit` 的 `c64Read0JwglxtEnabled`/`e64Flag0JwglxtEnabled`
口径一致；此前成绩页页面数据没有这个字段，组会一直判为「没有启用的数据源」。
"""

from __future__ import annotations

SOURCE_FLOW = "syncJwglxtFull"
NEW_FLOW = "syncJwglxtGrades"
PAGE_FLOW = "refreshAcademics"

SUMMARY = "成绩同步查询完成：成绩 {{gradesCount}} 条。"

# 登录态/验证码门禁：与 `syncJwglxtFull` 前 31 步同名同序。
GUARD_STEP_IDS = [
    "w63ReadDesktopUa",
    "readPrevjwglxtState",
    "readPrevjwglxtDetail",
    "readJwglxtEnabled",
    "requireAnySource",
    "probeSession",
    "w78JwglxtCaptchaToken",
    "w78JwglxtCaptchaSeed",
    "w78JwglxtCaptchaHits",
    "w78JwglxtCaptchaFlag",
    "w78JwglxtCaptchaWrite",
    "w78JwglxtCaptchaDetail",
    "setjwglxtPreRequireSessionHost",
    "writejwglxtPreRequireSessionHost",
    "setjwglxtPreRequireSessionHostDetail",
    "writejwglxtPreRequireSessionHostDetail",
    "requireSessionHost",
    "restorerequireSessionHost",
    "setjwglxtPreRequireSessionNoLogin",
    "writejwglxtPreRequireSessionNoLogin",
    "setjwglxtPreRequireSessionNoLoginDetail",
    "writejwglxtPreRequireSessionNoLoginDetail",
    "requireSessionNoLogin",
    "restorerequireSessionNoLogin",
]

# 成绩抓取/映射/过滤/计数：与 `syncJwglxtFull` 同名步骤逐字节一致。
GRADE_STEP_IDS = [
    "fetchGrades",
    "mapGradesRaw",
    "filterGradeCourse",
    "filterGradeSemester",
    "countGrades",
]


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _steps(flow: object, flow_id: str) -> list[dict]:
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {flow_id}")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{flow_id} 缺少 steps")
    return steps


def _by_id(steps: list[dict], step_id: str, flow_id: str) -> dict:
    for step in steps:
        if step.get("id") == step_id:
            return step
    raise SystemExit(f"{flow_id} 缺少步骤 {step_id}")


def _emit(step_id: str, input_name: str, save_as: str) -> dict:
    return {
        "id": step_id,
        "op": "emit",
        "input": input_name,
        "saveAs": save_as,
    }


def _storage_write(step_id: str, key: str, input_name: str) -> dict:
    return {
        "id": step_id,
        "op": "storage_write",
        "key": key,
        "input": input_name,
    }


def _new_steps() -> list[dict]:
    return [
        {
            "id": "g93RequireGrades",
            "op": "assert",
            "input": "grades",
            "empty": False,
            "message": "未获取到可写回的成绩（成绩为空或格式未识别），请稍后重试",
        },
        {
            "id": "setSyncMode",
            "op": "set",
            "value": "成绩同步",
            "saveAs": "syncMode",
        },
        {
            "id": "setSyncScope",
            "op": "set",
            "value": "grades",
            "saveAs": "syncScope",
        },
        {
            "id": "setSyncSummary",
            "op": "set",
            "value": SUMMARY,
            "saveAs": "syncSummary",
        },
        {
            "id": "copyjwglxtSummaryText",
            "op": "set",
            "value": SUMMARY,
            "saveAs": "jwglxtSummaryText",
        },
        {
            "id": "setSyncDone",
            "op": "set",
            "value": "1",
            "saveAs": "syncDone",
        },
        {
            "id": "setWriteback",
            "op": "set",
            "value": True,
            "saveAs": "writeback",
        },
        {
            "id": "setjwglxtSuccessCode",
            "op": "set",
            "value": "success",
            "saveAs": "jwglxtSuccessCode",
        },
        _storage_write("savejwglxtSuccessCode", "state_jwglxt", "jwglxtSuccessCode"),
        _storage_write("savejwglxtSummaryText", "detail_jwglxt", "jwglxtSummaryText"),
        _emit("emitGrades", "grades", "grades"),
        _emit("emitSyncGrades", "grades", "syncGrades"),
        _emit("emitSyncMode", "syncMode", "syncMode"),
        _emit("emitSyncScope", "syncScope", "syncScope"),
        _emit("emitSyncSummary", "syncSummary", "syncSummary"),
        _emit("emitSyncDone", "syncDone", "syncDone"),
        _emit("emitWriteback", "writeback", "writeback"),
        _emit("w78JwglxtCaptchaEmit", "w78JwglxtCaptchaFlag", "jwglxtNeedCaptcha"),
    ]


def apply(flows_document: dict) -> str:
    flows = _flows(flows_document)
    if NEW_FLOW in flows:
        raise SystemExit(f"流程 {NEW_FLOW} 已存在，拒绝重复补丁")
    base_steps = _steps(flows.get(SOURCE_FLOW), SOURCE_FLOW)
    steps: list[dict] = []
    seen: set[str] = set()
    for step_id in GUARD_STEP_IDS + GRADE_STEP_IDS:
        step = _by_id(base_steps, step_id, SOURCE_FLOW)
        if step_id in seen:
            raise SystemExit(f"步骤 {step_id} 重复引用")
        seen.add(step_id)
        steps.append(step)
    steps.extend(_new_steps())
    flows[NEW_FLOW] = {"id": NEW_FLOW, "steps": steps}
    page_steps = _steps(flows.get(PAGE_FLOW), PAGE_FLOW)
    if any(step.get("id") == "g93ReadJwglxtEnabled" for step in page_steps):
        raise SystemExit(f"{PAGE_FLOW} 已包含 g93ReadJwglxtEnabled，拒绝重复补丁")
    page_steps.extend(
        [
            {
                "id": "g93ReadJwglxtEnabled",
                "op": "storage_read",
                "key": "source_jwglxt_enabled",
                "saveAs": "jwglxtEnabled",
                "default": True,
            },
            _emit("g93EmitJwglxtEnabled", "jwglxtEnabled", "jwglxtEnabled"),
        ]
    )
    return (
        f"{NEW_FLOW}: 复用 {len(GUARD_STEP_IDS)} 步门禁 + "
        f"{len(GRADE_STEP_IDS)} 步成绩逻辑 + {len(_new_steps())} 步汇总写回，共 "
        f"{len(steps)} 步；{PAGE_FLOW}: 追加 jwglxtEnabled 读取/emit"
    )
