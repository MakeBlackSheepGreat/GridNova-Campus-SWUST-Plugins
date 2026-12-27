#!/usr/bin/env python3
"""0.1.77 calendar flow patch.

Only changes refreshCalendar and pickMonth. The patch keeps every other flow
byte-for-byte equivalent after the JSON object is loaded.
"""

from __future__ import annotations

from datetime import date, timedelta


def _holiday_ranges() -> list[tuple[str, str, str]]:
    return [
        ("中秋节", "2026-09-15", "2026-09-15"),
        ("国庆节", "2026-10-01", "2026-10-07"),
        ("元旦", "2027-01-01", "2027-01-01"),
        ("清明节", "2027-04-03", "2027-04-05"),
        ("劳动节", "2027-05-01", "2027-05-05"),
        ("端午节", "2027-06-09", "2027-06-09"),
        ("中秋节", "2027-09-15", "2027-09-15"),
        ("国庆节", "2027-10-01", "2027-10-07"),
        ("元旦", "2028-01-01", "2028-01-01"),
    ]


def _all_holiday_marks() -> list[dict]:
    marks: list[dict] = []
    for _name, start_text, end_text in _holiday_ranges():
        start = date.fromisoformat(start_text)
        end = date.fromisoformat(end_text)
        current = start
        while current <= end:
            marks.append({"date": current.isoformat(), "tone": "danger"})
            current += timedelta(days=1)
    return marks


def _reminder_text(minutes: int) -> str:
    if minutes == 0:
        return "准时提醒"
    if minutes < 60:
        return f"提前 {minutes} 分钟"
    if minutes % 60 == 0:
        return f"提前 {minutes // 60} 小时"
    return f"提前 {minutes // 60}h{minutes % 60}m"


def _reminder_map() -> dict[str, str]:
    # Cover every value exposed by the event editor (0..1440) plus the common
    # sub-four-hour range. The host map_records field accepts at most 256 keys.
    values = {"-1": ""}
    for minutes in range(0, 251):
        values[str(minutes)] = _reminder_text(minutes)
    values["1440"] = "提前 24 小时"
    return values


def _term_rows_step() -> dict:
    return {
        "id": "terms77",
        "op": "map_records",
        "input": "termEntries",
        "skipNonMapItems": True,
        "saveAs": "termEntries",
        "fields": {
            "name": {"path": "name", "type": "string", "default": ""},
            "subtitle": {"path": "subtitle", "type": "string", "default": ""},
            "tagText": {"path": "tagText", "type": "string", "default": ""},
            "startMonth": {
                "path": "startMonth",
                "type": "string",
                "default": "",
            },
            "borderTone": {
                "path": "isActive",
                "type": "string",
                "map": {"true": "accent", "false": "neutral"},
                "default": "neutral",
            },
        },
    }


def _all_marks_step() -> dict:
    return {
        "id": "holidayMarks77",
        "op": "set",
        "value": _all_holiday_marks(),
        "saveAs": "calendarMarks",
    }


def _patch_refresh(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("refreshCalendar.steps 缺失")
    if any(str(step.get("id", "")).endswith("77") for step in steps):
        raise SystemExit("refreshCalendar 已应用 0.1.77 补丁")

    semester_index = next(
        (
            index
            for index, step in enumerate(steps)
            if step.get("id") == "so"
            and step.get("op") == "semester_overview"
        ),
        None,
    )
    if semester_index is None:
        raise SystemExit("refreshCalendar 缺少 semester_overview(so)")
    steps.insert(semester_index + 1, _term_rows_step())

    holiday_step = next(
        (
            step
            for step in steps
            if step.get("id") == "ho"
            and step.get("op") == "holiday_overview"
        ),
        None,
    )
    if holiday_step is None:
        raise SystemExit("refreshCalendar 缺少 holiday_overview(ho)")
    holiday_step.pop("saveMarksAs", None)
    holiday_index = steps.index(holiday_step)
    steps.insert(holiday_index + 1, _all_marks_step())

    agenda = next(
        (
            step
            for step in steps
            if step.get("id") == "agendaRows"
            and step.get("op") == "map_records"
        ),
        None,
    )
    if agenda is None:
        raise SystemExit("refreshCalendar 缺少 calendarAgenda 映射")
    fields = agenda.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("calendarAgenda.fields 缺失")
    fields["reminderText"] = {
        "path": "reminderMinutes",
        "type": "string",
        "default": "",
        "map": _reminder_map(),
    }


def _patch_pick_month(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("pickMonth.steps 缺失")
    if any(str(step.get("id", "")).endswith("77") for step in steps):
        raise SystemExit("pickMonth 已应用 0.1.77 补丁")
    holiday_step = next(
        (
            step
            for step in steps
            if step.get("id") == "ho"
            and step.get("op") == "holiday_overview"
        ),
        None,
    )
    if holiday_step is None:
        raise SystemExit("pickMonth 缺少 holiday_overview(ho)")
    holiday_step.pop("saveMarksAs", None)
    holiday_step.pop("saveUpcomingAs", None)
    holiday_step["saveUpcomingAs"] = "upcomingHolidays"

    steps[:] = [
        step
        for step in steps
        if not (
            step.get("op") == "emit"
            and step.get("input") == "calendarMarks"
        )
    ]
    emit_month = {
        "id": "month77",
        "op": "emit",
        "input": "calendarMonth",
        "saveAs": "calendarMonth",
    }
    insert_at = steps.index(holiday_step) + 1
    steps.insert(insert_at, emit_month)


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")
    refresh = definitions.get("refreshCalendar")
    pick_month = definitions.get("pickMonth")
    if not isinstance(refresh, dict) or not isinstance(pick_month, dict):
        raise SystemExit("缺少 refreshCalendar 或 pickMonth")

    _patch_refresh(refresh)
    _patch_pick_month(pick_month)

    marks = _all_holiday_marks()
    return f"refreshCalendar+pickMonth, all-year marks={len(marks)}"
