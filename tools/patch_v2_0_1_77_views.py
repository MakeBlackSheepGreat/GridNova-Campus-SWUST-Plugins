#!/usr/bin/env python3
"""0.1.77 calendar view patch.

Only rewrites pages.calendar. All other pages stay unchanged.
"""

from __future__ import annotations

import copy


def _badge(label: str, tone: str, variable: str, expected: str) -> dict:
    return {
        "type": "when",
        "var": variable,
        "varEquals": expected,
        "children": [{"type": "badge", "label": label, "tone": tone}],
    }


def _term_item() -> dict:
    return {
        "type": "tap",
        "action": "pickMonth",
        "radius": 12,
        "seed": {"calendarMonth": "startMonth"},
        "children": [
            {
                "type": "panel",
                "tone": "surface",
                "borderToneField": "borderTone",
                "radius": 12,
                "padding": 12,
                "children": [
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 10,
                        "flex": [0, 1, 0],
                        "children": [
                            {
                                "type": "icon",
                                "name": "eventNote",
                                "size": 17,
                                "tone": "neutral",
                            },
                            {
                                "type": "column",
                                "gap": 3,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": {"field": "name"},
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": {"field": "subtitle"},
                                        "style": "caption",
                                    },
                                ],
                            },
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 4,
                                "flex": [0, 0, 0],
                                "children": [
                                    _badge("当前", "accent", "tagText", "当前"),
                                    _badge(
                                        "进行中",
                                        "success",
                                        "tagText",
                                        "进行中",
                                    ),
                                    {
                                        "type": "icon",
                                        "name": "chevronRight",
                                        "size": 17,
                                        "tone": "neutral",
                                    },
                                ],
                            },
                        ],
                    }
                ],
            }
        ],
    }


def _holiday_section() -> dict:
    return {
        "type": "when",
        "var": "hasUpcomingHolidays",
        "varEquals": True,
        "children": [
            {
                "type": "column",
                "gap": 8,
                "children": [
                    {
                        "type": "styledText",
                        "value": "放假安排",
                        "style": "subtitle",
                    },
                    {
                        "type": "collection",
                        "id": "holidayList",
                        "bind": "upcomingHolidays",
                        "titleField": "name",
                        "emptyText": "暂无放假安排",
                        "hideWhenEmpty": True,
                        "item": {
                            "type": "panel",
                            "tone": "surface",
                            "padding": 12,
                            "children": [
                                {
                                    "type": "row",
                                    "alignment": "center",
                                    "gap": 8,
                                    "flex": [1, 5, 3],
                                    "children": [
                                        {
                                            "type": "tag",
                                            "label": "休",
                                            "tone": "danger",
                                        },
                                        {
                                            "type": "styledText",
                                            "value": {"field": "name"},
                                            "style": "body",
                                            "maxLines": 1,
                                        },
                                        {
                                            "type": "styledText",
                                            "value": "{{rangeText}} · {{daysText}}",
                                            "style": "caption",
                                            "color": "muted",
                                            "align": "end",
                                        },
                                    ],
                                }
                            ],
                        },
                        "itemBottomPadding": 8,
                    },
                    {
                        "type": "styledText",
                        "value": "只列放假，不列补班——学校学生不调休，教职工的补班日学生照常放假。",
                        "style": "caption",
                        "color": "muted",
                    },
                ],
            }
        ],
    }


def _event_section() -> dict:
    return {
        "type": "when",
        "var": "hasCalendarEvents",
        "varEquals": True,
        "children": [
            {
                "type": "column",
                "gap": 8,
                "children": [
                    {
                        "type": "styledText",
                        "value": "我的日程",
                        "style": "subtitle",
                    },
                    {
                        "type": "collection",
                        "id": "calendarEventsList",
                        "bind": "calendarEventTop10",
                        "titleField": "title",
                        "emptyText": "暂无日程数据。",
                        "hideWhenEmpty": True,
                        "item": {
                            "type": "panel",
                            "tone": "surface",
                            "padding": 12,
                            "radius": 11,
                            "gap": 4,
                            "children": [
                                {
                                    "type": "row",
                                    "alignment": "center",
                                    "gap": 8,
                                    "flex": [0, 6, 0],
                                    "children": [
                                        {
                                            "type": "icon",
                                            "name": "event",
                                            "size": 15,
                                            "tone": "accent",
                                        },
                                        {
                                            "type": "styledText",
                                            "value": {"field": "title"},
                                            "style": "body",
                                            "maxLines": 1,
                                        },
                                        {
                                            "type": "row",
                                            "alignment": "center",
                                            "gap": 4,
                                            "flex": [0, 0, 0],
                                            "children": [
                                                {
                                                    "type": "styledText",
                                                    "value": "{{dayText}}",
                                                    "style": "caption",
                                                    "color": "muted",
                                                    "align": "end",
                                                },
                                                {
                                                    "type": "when",
                                                    "var": "endHm",
                                                    "varNotEquals": "",
                                                    "children": [
                                                        {
                                                            "type": "styledText",
                                                            "value": "{{startHm}}–{{endHm}}",
                                                            "style": "caption",
                                                            "color": "muted",
                                                            "align": "end",
                                                        }
                                                    ],
                                                },
                                                {
                                                    "type": "when",
                                                    "var": "endHm",
                                                    "varEquals": "",
                                                    "children": [
                                                        {
                                                            "type": "styledText",
                                                            "value": "{{startHm}}",
                                                            "style": "caption",
                                                            "color": "muted",
                                                            "align": "end",
                                                        }
                                                    ],
                                                },
                                            ],
                                        },
                                    ],
                                },
                                {
                                    "type": "row",
                                    "alignment": "center",
                                    "gap": 4,
                                    "flex": [0, 0, 0],
                                    "children": [
                                        {
                                            "type": "when",
                                            "var": "location",
                                            "varNotEquals": "",
                                            "children": [
                                                {
                                                    "type": "styledText",
                                                    "value": "@{{location}}",
                                                    "style": "caption",
                                                    "color": "muted",
                                                    "maxLines": 1,
                                                }
                                            ],
                                        },
                                        {
                                            "type": "when",
                                            "var": "reminderText",
                                            "varNotEquals": "",
                                            "children": [
                                                {
                                                    "type": "styledText",
                                                    "value": "{{reminderText}}",
                                                    "style": "caption",
                                                    "color": "muted",
                                                    "maxLines": 1,
                                                }
                                            ],
                                        },
                                        {
                                            "type": "when",
                                            "var": "examMissing",
                                            "varEquals": True,
                                            "children": [
                                                {
                                                    "type": "tag",
                                                    "label": "关联考试已变更，请核对时间",
                                                    "tone": "warning",
                                                }
                                            ],
                                        },
                                    ],
                                },
                            ],
                        },
                        "itemBottomPadding": 8,
                    },
                ],
            }
        ],
    }


def _calendar_page(base_page: dict) -> dict:
    page = copy.deepcopy(base_page)
    page["title"] = "校历"
    page["titleSize"] = 19
    page["listPadding"] = {
        "left": 16,
        "top": 8,
        "right": 16,
        "bottom": 32,
        "bottomNav": False,
    }
    page["root"] = {
        "type": "column",
        "gap": 20,
        "children": [
            {
                "id": "termList",
                "bind": "termEntries",
                "titleField": "name",
                "type": "collection",
                "emptyText": "暂无学期数据",
                "hideWhenEmpty": True,
                "header": [
                    {
                        "type": "styledText",
                        "value": "学期",
                        "style": "subtitle",
                    }
                ],
                "item": _term_item(),
                "itemBottomPadding": 8,
            },
            {
                "type": "column",
                "gap": 6,
                "children": [
                    {
                        "type": "styledText",
                        "value": "月历",
                        "style": "subtitle",
                    },
                    {
                        "id": "calendar",
                        "month": "{{calendarMonth}}",
                        "type": "calendar",
                        "marks": "calendarMarks",
                    },
                ],
            },
            _holiday_section(),
            _event_section(),
        ],
    }
    return page


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.json 缺少 pages")
    calendar = pages.get("calendar")
    if not isinstance(calendar, dict):
        raise SystemExit("缺少 pages.calendar")
    if calendar.get("title") == "校历":
        raise SystemExit("pages.calendar 已应用 0.1.77 补丁")
    pages["calendar"] = _calendar_page(calendar)
    return "calendar title/term tap/month label/event row"
