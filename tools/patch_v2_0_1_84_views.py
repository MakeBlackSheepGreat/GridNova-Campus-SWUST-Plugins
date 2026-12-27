#!/usr/bin/env python3
"""0.1.84 calendar agenda density and readability patch (L-19/L-20)."""

from __future__ import annotations

import copy
import json


def _event_item() -> dict:
    return {
        "type": "panel",
        "tone": "surface",
        "borderToneField": "eventBorderTone",
        "padding": 10,
        "paddingLeft": 13,
        "radius": 11,
        "gap": 0,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 10,
                "flex": [0, 1, 0],
                "children": [
                    {
                        "type": "icon",
                        "name": "event",
                        "size": 15,
                        "tone": "accent",
                    },
                    {
                        "type": "column",
                        "align": "start",
                        "gap": 0,
                        "children": [
                            {
                                "type": "styledText",
                                "value": {"field": "title"},
                                "style": "body",
                                "fontSize": 13,
                                "maxLines": 1,
                            },
                            {
                                "type": "when",
                                "var": "subLine84",
                                "varNotEquals": "",
                                "children": [
                                    {
                                        "type": "row",
                                        "alignment": "center",
                                        "gap": 3,
                                        "flex": [0, 1],
                                        "children": [
                                            {
                                                "type": "when",
                                                "var": "reminderText",
                                                "varNotEquals": "",
                                                "children": [
                                                    {
                                                        "type": "icon",
                                                        "name": "schedule",
                                                        "size": 12,
                                                        "tone": "muted",
                                                    }
                                                ],
                                            },
                                            {
                                                "type": "styledText",
                                                "value": "{{subLine84}}",
                                                "style": "tiny",
                                                "fontSize": 10.5,
                                                "color": "muted",
                                                "maxLines": 1,
                                            },
                                        ],
                                    }
                                ],
                            },
                        ],
                    },
                    {
                        "type": "styledText",
                        "value": "{{timeRange84}}",
                        "style": "tiny",
                        "fontSize": 10.5,
                        "color": "muted",
                        "align": "end",
                        "maxLines": 1,
                        "disableTextScaling": True,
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
                "gap": 6,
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
                        "item": _event_item(),
                        "itemBottomPadding": 6,
                    },
                ],
            }
        ],
    }


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict) or not isinstance(pages.get("calendar"), dict):
        raise SystemExit("views.json 缺少 pages.calendar")
    children = pages["calendar"].get("root", {}).get("children")
    if not isinstance(children, list) or len(children) < 4:
        raise SystemExit("pages.calendar.root.children 结构异常")
    section = children[3]
    if not isinstance(section, dict) or section.get("var") != "hasCalendarEvents":
        raise SystemExit("第 4 区块不是「我的日程」")
    raw = json.dumps(section, ensure_ascii=False)
    if '"subLine84"' in raw:
        raise SystemExit("pages.calendar 已应用 0.1.84 补丁")
    updated = _event_section()
    if json.dumps(updated, ensure_ascii=False) == raw:
        raise SystemExit("0.1.84 日程视图补丁无实际改动")
    children[3] = copy.deepcopy(updated)
    return "calendar agenda: bell+subLine, M/D time range, radius 11 card"
