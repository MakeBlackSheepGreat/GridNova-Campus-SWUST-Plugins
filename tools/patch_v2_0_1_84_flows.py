#!/usr/bin/env python3
"""0.1.84 calendar flow patch (L-19 subline + L-20 single time range)."""

from __future__ import annotations


def _reminder_text(minutes: int) -> str:
    if minutes <= 0:
        return "准时提醒"
    if minutes < 60:
        return f"提前 {minutes} 分钟"
    if minutes % 60 == 0:
        return f"提前 {minutes // 60} 小时"
    return f"提前 {minutes // 60}h{minutes % 60}m"


def _reminder_map() -> dict[str, str]:
    # 0..250 分钟逐值映射 + 1440 分钟（24 小时）+ <=0 兜底，共 252 键（<=256 上限）。
    values = {"-1": "准时提醒", "-60": "准时提醒"}
    for minutes in range(0, 251):
        values[str(minutes)] = _reminder_text(minutes)
    values["1440"] = "提前 24 小时"
    return values


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict) or not isinstance(
        definitions.get("refreshCalendar"), dict
    ):
        raise SystemExit("缺少 refreshCalendar")
    steps = definitions["refreshCalendar"].get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("refreshCalendar.steps 缺失")
    if any(str(step.get("id", "")).endswith("84") for step in steps):
        raise SystemExit("refreshCalendar 已应用 0.1.84 补丁")

    agenda = next(
        (
            step
            for step in steps
            if step.get("id") == "agendaRows" and step.get("op") == "map_records"
        ),
        None,
    )
    if agenda is None:
        raise SystemExit("refreshCalendar 缺少 agendaRows")
    fields = agenda.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("agendaRows.fields 缺失")

    # CalendarEvent.remindBeforeMinutes 对齐；缺省路径或 null 回退空串（不渲染提醒段）。
    fields["reminderText"] = {
        "path": "remindBeforeMinutes",
        "type": "string",
        "default": "",
        "map": _reminder_map(),
    }
    fields["timeRange84"] = {
        "value": "{{dayText}} {{startHm}}–{{endHm}}",
        "type": "string",
        "default": "",
    }

    compose_step = {
        "id": "agendaCompose84",
        "op": "map_records",
        "input": "calendarAgenda",
        "saveAs": "calendarAgenda",
        "skipNonMapItems": True,
        "fields": {
            "title": {"path": "title", "type": "string", "default": ""},
            "sortDate": {
                "path": "sortDate",
                "type": "string",
                "default": "",
            },
            "location": {
                "path": "location",
                "type": "string",
                "default": "",
            },
            "reminderText": {
                "path": "reminderText",
                "type": "string",
                "default": "",
            },
            "locTag84": {
                "value": "@{{location}}",
                "type": "string",
                "regex": r"^(@.+)$",
                "group": 1,
                "default": "",
            },
            "remPart84": {
                "value": "· {{reminderText}}",
                "type": "string",
                "regex": r"^(· \S.*)$",
                "group": 1,
                "default": "",
            },
            "subLine84": {
                "value": "{{locTag84}} {{remPart84}}",
                "type": "string",
                "regex": r"^\s*(?:·\s*)?(.*?)\s*$",
                "group": 1,
                "default": "",
            },
            "timeRange84": {
                "path": "timeRange84",
                "type": "string",
                "default": "",
            },
            "eventBorderTone": {
                "value": "accent",
                "type": "string",
                "default": "accent",
            },
            "examMissing": {
                "path": "examMissing",
                "type": "bool",
                "default": False,
            },
        },
    }
    steps.insert(steps.index(agenda) + 1, compose_step)
    return "refreshCalendar agenda: remindBeforeMinutes, subLine84, timeRange84"
