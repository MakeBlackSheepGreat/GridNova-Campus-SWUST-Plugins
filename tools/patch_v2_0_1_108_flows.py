#!/usr/bin/env python3
"""0.1.108 flows 补丁：分段条四段改由宿主 credit_summary 一遍算完。

改动只有两处，都在 `refreshCredit`：

1. `cs`（`credit_summary`）补四个输出：`saveSegReqEarnedAs` /
   `saveSegReqPendingAs` / `saveSegEleEarnedAs` / `saveSegElePendingAs`，
   直接写到视图变量 `segRate76*`。四段比例与图例/大字来自同一次聚合。
2. 删掉插件内的第二套实现：
   - 14 步 `c76FilterPlanIn` … `c76EmitRateElePending`（`natureGroup` 等值白名单
     + `default: elePending` 兜底、恒用 `planCredit`、只认布尔 `completed`）；
   - 已无视图引用的 c71 旧段：`c71PlanCoursesInPlan` … `c71ElePendingStats` 与四个
     `c71Emit*Rate71`（`views.json` 对 `*Rate71` 零引用）。

`c71CreditCourses` / `c71EmitCreditCourses` **保留**：`creditCourses71` 是
`c76CourseRows` 的输入，课程列表还靠它。

幂等：`apply()` 发现 `cs` 已声明 `saveSegReqEarnedAs` 即抛 `SystemExit`，
`validate_v2_chain.py` 的二次应用守卫据此判为「有守卫」。
"""

from __future__ import annotations

FLOW = "refreshCredit"
CS_ID = "cs"

# 四个新输出键 → 视图变量（`views.json` 里 `segmentBar` 绑的就是这四个字段）。
SEG_KEYS = {
    "saveSegReqEarnedAs": "segRate76ReqEarned",
    "saveSegReqPendingAs": "segRate76ReqPending",
    "saveSegEleEarnedAs": "segRate76EleEarned",
    "saveSegElePendingAs": "segRate76ElePending",
}

# c76 段里真正要删的是 10 步「重算」：白名单 + 三个 map_records + 四次
# credit_summary。剩下的 4 步 `c76Emit*` 必须留着——宿主只把 emit 过的变量
# 交给视图（`external_plugin.dart:179 data: result.outputs`），删掉 emit 分段条
# 就没有数据源了。
DROP_C76 = (
    "c76FilterPlanIn",
    "c76TagSegments",
    "c76MarkReqEarned",
    "c76SummaryReqEarned",
    "c76MarkReqPending",
    "c76SummaryReqPending",
    "c76MarkEleEarned",
    "c76SummaryEleEarned",
    "c76MarkElePending",
    "c76SummaryElePending",
)

# 必须留下的四步 emit：把四个 segRate76* 送进页面数据。
KEEP_C76_EMIT = {
    "c76EmitRateReqEarned": "segRate76ReqEarned",
    "c76EmitRateReqPending": "segRate76ReqPending",
    "c76EmitRateEleEarned": "segRate76EleEarned",
    "c76EmitRateElePending": "segRate76ElePending",
}

# c71 旧段：`*Rate71` 四个变量在 `views.json` 零引用（0.1.71 的 `grade_stats`
# 拼法），留着只会让「分段条口径」在插件侧继续存在两种写法。
DROP_C71 = (
    "c71PlanCoursesInPlan",
    "c71SegmentBase",
    "c71SegmentKeyed",
    "c71ReqEarnedRows",
    "c71ReqPendingRows",
    "c71EleEarnedRows",
    "c71ElePendingRows",
    "c71ReqEarnedStats",
    "c71ReqPendingStats",
    "c71EleEarnedStats",
    "c71ElePendingStats",
    "c71EmitRequiredEarnedRate71",
    "c71EmitRequiredPendingRate71",
    "c71EmitElectiveEarnedRate71",
    "c71EmitElectivePendingRate71",
)

DROP_IDS = DROP_C76 + DROP_C71

# 删除后必须仍然存在的 c71 步骤（课程列表来源）。
KEEP_C71 = ("c71CreditCourses", "c71EmitCreditCourses")

# 旧段产出的变量名：删除后不得再被任何步骤引用。
DROPPED_VARS = (
    "creditPlanCourses71",
    "creditSegmentBase71",
    "creditSegmentKeyed71",
    "creditReqEarnedRows71",
    "creditReqPendingRows71",
    "creditEleEarnedRows71",
    "creditElePendingRows71",
    "requiredEarnedRate71",
    "requiredPendingRate71",
    "electiveEarnedRate71",
    "electivePendingRate71",
    "creditPlanCoursesIn76",
    "creditSegTagged76",
    "creditSegMarked76reqEarned",
    "creditSegMarked76reqPending",
    "creditSegMarked76eleEarned",
    "creditSegMarked76elePending",
)


def _step(steps: list, step_id: str) -> dict:
    for step in steps:
        if isinstance(step, dict) and step.get("id") == step_id:
            return step
    raise SystemExit("缺少步骤 " + step_id)


def apply(document: dict) -> str:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    flow = flows.get(FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + FLOW)
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(FLOW + " 缺少 steps 数组")

    cs = _step(steps, CS_ID)
    if cs.get("op") != "credit_summary" or cs.get("input") != "planCourses":
        raise SystemExit("cs 不再是 input=planCourses 的 credit_summary")
    if any(key in cs for key in SEG_KEYS):
        raise SystemExit(FLOW + " 的 cs 已声明 saveSeg*As，拒绝重复补丁")

    ids = [step.get("id") for step in steps if isinstance(step, dict)]
    missing = [step_id for step_id in DROP_IDS if step_id not in ids]
    if missing:
        raise SystemExit(FLOW + " 缺少待删步骤：" + ", ".join(missing))
    unused = [step_id for step_id in KEEP_C71 if step_id not in ids]
    if unused:
        raise SystemExit(FLOW + " 缺少必须保留的步骤：" + ", ".join(unused))
    for step_id, var in KEEP_C76_EMIT.items():
        step = _step(steps, step_id)
        if (
            step.get("op") != "emit"
            or step.get("input") != var
            or step.get("saveAs") != var
        ):
            raise SystemExit(step_id + " 不再是 " + var + " 的 emit")

    # 1) 四个 saveSeg*As 直连视图变量（键追加在 cs 末尾，输出顺序稳定）。
    for key, value in SEG_KEYS.items():
        cs[key] = value

    # 2) 删掉 14 步重算与 c71 旧段；其余步骤的相对顺序不变。
    before = len(steps)
    dropped = set(DROP_IDS)
    steps[:] = [step for step in steps if step.get("id") not in dropped]
    removed = before - len(steps)
    if removed != len(DROP_IDS):
        raise SystemExit("删除步数 " + str(removed) + " != " + str(len(DROP_IDS)))

    # 3) 旧变量不得再被引用（同流程内自查）。
    text = repr(steps)
    for name in DROPPED_VARS:
        if name in text:
            raise SystemExit("删除后仍有步骤引用旧变量 " + name)

    return (
        "cs 接上 "
        + str(len(SEG_KEYS))
        + " 个 saveSeg*As；删除 "
        + str(len(DROP_C76))
        + " 步 c76 重算 + "
        + str(len(DROP_C71))
        + " 步 c71 旧段；"
        + FLOW
        + " 从 "
        + str(before)
        + " 步降到 "
        + str(len(steps))
        + " 步"
    )
