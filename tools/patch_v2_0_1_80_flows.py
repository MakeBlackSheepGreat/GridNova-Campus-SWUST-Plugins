#!/usr/bin/env python3
"""0.1.80 exam review duration flow patch.

Only ``addReview`` changes. It keeps the date/same-exam duplicate guards,
derives ``reviewEndAt`` from ``reviewStartAt`` with ``date_calc`` and
``offsetMinutes: 90``, and removes the user-entered end-time branch. The
``rescheduleReview`` flow remains byte-for-byte equivalent.
"""

from __future__ import annotations


def _index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def _patch_add_review(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("addReview.steps 缺失")
    if any(step.get("id") == "reviewEndCalc" for step in steps):
        raise SystemExit("addReview 已应用 0.1.80 补丁")

    end_step = steps[_index_of(steps, "e")]
    if end_step.get("op") != "set" or end_step.get("saveAs") != "reviewEndAt":
        raise SystemExit("addReview.e 不是预期的结束时间分支")
    if "reviewEnd" not in str(end_step.get("value", "")):
        raise SystemExit("addReview.e 未引用用户结束时间")

    duration_step = steps[_index_of(steps, "validDuration")]
    if duration_step.get("op") != "assert":
        raise SystemExit("addReview.validDuration 不是预期的断言")
    if duration_step.get("message") != "保存失败，请检查所选时间":
        raise SystemExit("addReview.validDuration 的失败文案异常")

    steps.remove(end_step)
    steps.remove(duration_step)
    start_index = _index_of(steps, "s")
    steps.insert(
        start_index + 1,
        {
            "id": "reviewEndCalc",
            "op": "date_calc",
            "input": "reviewStartAt",
            "offsetMinutes": 90,
            "saveDateTimeAs": "reviewEndAt",
        },
    )


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")
    flow = definitions.get("addReview")
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 addReview")
    _patch_add_review(flow)
    return "addReview 改为 date_calc +90 分钟，rescheduleReview 不变"
