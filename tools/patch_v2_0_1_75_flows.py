#!/usr/bin/env python3
"""0.1.75 流程补丁：考试分组行补日期块底色色调字段。

只改 ``refreshAcademics`` 里四个 ``examBadge52*`` 映射步骤，字段数保持 32 项上限：

- 去掉 ``locationText52``（与已有 ``location`` 路径字段同值，视图改用 ``location``
  作为地点行守卫，语义不变）；
- 新增 ``dateBgTone56``：``phase=finished`` 给 ``neutral``（已结束日期块灰底），
  其余给 ``surface``。对应 v5.1.1 ``_ExamCard`` 的 ``muted ? surfaceHigh :
  accent.withValues(alpha: 0.12)`` 中「已结束日期块不用高亮底色」这一条。

``dayTone52``/``titleTone56``/``dateTone56``/``startMark52``/``endMark52``/
``startOnlyMark68`` 等既有字段语义不动。
"""
from __future__ import annotations

EXAM_STEP_IDS = (
    "examBadge52Ongoing",
    "examBadge52Upcoming",
    "examBadge52Pending",
    "examBadge52Finished",
)

REMOVED_FIELD = "locationText52"
ADDED_FIELD = "dateBgTone56"
ADDED_SPEC = {
    "value": "{{phase}}",
    "type": "string",
    "map": {"finished": "neutral"},
    "default": "surface",
}


def _patched_fields(fields: dict, step_id: str) -> dict:
    if REMOVED_FIELD not in fields:
        raise SystemExit(f"{step_id} 缺少 {REMOVED_FIELD}")
    if ADDED_FIELD in fields:
        raise SystemExit(f"{step_id} 已存在 {ADDED_FIELD}")
    if fields[REMOVED_FIELD].get("path") != "location":
        raise SystemExit(f"{step_id}.{REMOVED_FIELD} 不再是 location 路径")
    if "dateTone56" not in fields:
        raise SystemExit(f"{step_id} 缺少 dateTone56 基线字段")
    out: dict = {}
    for key, value in fields.items():
        if key == REMOVED_FIELD:
            continue
        out[key] = value
        if key == "dateTone56":
            out[ADDED_FIELD] = dict(ADDED_SPEC)
    if ADDED_FIELD not in out:
        raise SystemExit(f"{step_id} 未插入 {ADDED_FIELD}")
    if len(out) != 32:
        raise SystemExit(f"{step_id} 字段数应为 32，实际 {len(out)}")
    return out


def apply(flows: dict) -> dict:
    flows_doc = flows.get("flows")
    if not isinstance(flows_doc, dict):
        raise SystemExit("flows.json 缺少 flows")
    flow = flows_doc.get("refreshAcademics")
    if not isinstance(flow, dict):
        raise SystemExit("flows.json 缺少 refreshAcademics")
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit("refreshAcademics 缺少 steps")

    seen = set()
    for step in steps:
        if not isinstance(step, dict):
            raise SystemExit("refreshAcademics.steps 结构异常")
        if step.get("id") not in EXAM_STEP_IDS:
            continue
        step_id = step["id"]
        if step.get("op") != "map_records":
            raise SystemExit(f"{step_id} 不是 map_records")
        fields = step.get("fields")
        if not isinstance(fields, dict):
            raise SystemExit(f"{step_id} 缺少 fields")
        step["fields"] = _patched_fields(fields, step_id)
        seen.add(step_id)
    missing = [step_id for step_id in EXAM_STEP_IDS if step_id not in seen]
    if missing:
        raise SystemExit(f"缺少考试映射步骤：{', '.join(missing)}")
    return {
        "steps": len(EXAM_STEP_IDS),
        "removed": REMOVED_FIELD,
        "added": ADDED_FIELD,
        "fieldCount": 32,
    }
