#!/usr/bin/env python3
"""0.1.86 calendar flow patch: attach label=休 to holidayMarks calendarMarks."""

from __future__ import annotations


def _add_label(step: dict) -> int:
    value = step.get("value")
    if not isinstance(value, list) or not value:
        raise SystemExit("holidayMarks 步骤 value 必须为非空日期列表")
    count = 0
    for item in value:
        if not isinstance(item, dict) or "date" not in item:
            raise SystemExit("holidayMarks 项缺少 date")
        if "label" in item:
            raise SystemExit(f"日期 {item['date']} 已存在 label（补丁重复应用）")
        item["label"] = "休"
        item["tone"] = "danger"
        count += 1
    return count


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")
    touched = 0
    total_marks = 0
    for flow_id in ("refreshCalendar", "pickMonth"):
        flow = definitions.get(flow_id)
        if not isinstance(flow, dict) or not isinstance(flow.get("steps"), list):
            continue
        for step in flow["steps"]:
            if (
                isinstance(step, dict)
                and step.get("op") == "set"
                and step.get("saveAs") == "calendarMarks"
            ):
                step["id"] = "holidayMarks86"
                total_marks = _add_label(step)
                touched += 1
    if touched != 1:
        raise SystemExit(f"期望恰 1 处 calendarMarks 常量步骤，实际 {touched}")
    return f"calendarMarks holiday labels 休: {total_marks} days"
