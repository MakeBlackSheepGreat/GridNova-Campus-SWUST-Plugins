#!/usr/bin/env python3
"""0.1.68 视图补丁：考试分段页标题、E-13 最近卡、E-31 地点行与行布局、E-32 无空角标。

只改 ``views.json`` 的 ``academics`` 页考试分段与成绩统计卡 GPA 行 ``disableTextScaling``，
保留成绩段其余结构与 ``.67`` 既有补丁；原地幂等，由 ``build_v2_0_1_68.py`` 默认调用。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

EXAM_COLLECTIONS = {
    "examOngoingList": ("examOngoing", "进行中"),
    "examUpcomingList": ("examUpcoming", "即将开始"),
    "examPendingList": ("examPending", "时间待确认"),
    "examFinishedList": ("examFinished", "已结束"),
}


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value, style: str = "caption", **extra) -> dict:
    node = {"type": "styledText", "value": value, "style": style}
    node.update(extra)
    return node


def _when(var: str, *, equals=None, not_equals=None, children: list) -> dict:
    node: dict = {"type": "when", "var": var}
    if equals is not None:
        node["varEquals"] = equals
    elif not_equals is not None:
        node["varNotEquals"] = not_equals
    else:
        raise ValueError("when 必须指定 equals 或 not_equals")
    node["children"] = children
    return node


def _dated_panel() -> dict:
    # 最大节点深度为 12（item column 5 -> when 6 -> panel 7 -> when 8 -> row 9 -> date panel 10 -> week when 11 -> text 12）。
    date_block = {
        "type": "panel",
        "tone": "surface",
        "radius": 10,
        "padding": 5,
        "paddingLeft": 5,
        "gap": 2,
        "children": [
            _text(
                "{{dateShort}}",
                "label",
                color={"field": "dateTone56"},
                fontSize=13,
                align="center",
                maxLines=1,
            ),
            _text(
                "{{weekdayName}}",
                "micro",
                color="muted",
                align="center",
                maxLines=1,
            ),
            _when(
                "weekText",
                not_equals="",
                children=[
                    _text(
                        "{{weekText}}",
                        "micro",
                        color={"field": "dateTone56"},
                        fontSize=8.5,
                        align="center",
                        maxLines=1,
                    )
                ],
            ),
        ],
    }

    def mid_col() -> dict:
        return {
            "type": "column",
            "gap": 4,
            "children": [
                _text(
                    {"field": "courseName"},
                    "label",
                    color={"field": "titleTone56"},
                    fontSize=14.5,
                    maxLines=1,
                ),
                _when(
                    "startMark52",
                    equals="",
                    children=[
                        _text("时间待定", "caption", color="muted", fontSize=12, maxLines=1)
                    ],
                ),
                _when(
                    "endMark52",
                    not_equals="",
                    children=[
                        _text("{{timeRange}}", "caption", fontSize=12, maxLines=1)
                    ],
                ),
                _when(
                    "startOnlyMark68",
                    not_equals="",
                    children=[
                        _text(
                            "{{startTime}} 开始 · 结束待定",
                            "caption",
                            fontSize=12,
                            maxLines=1,
                        )
                    ],
                ),
                _when(
                    "examBatchText52",
                    not_equals="",
                    children=[
                        _text("{{examBatchText52}}", "tiny", color="muted", maxLines=1)
                    ],
                ),
            ],
        }

    badge = {
        "type": "tag",
        "label": {"field": "dayText"},
        "tone": "neutral",
        "toneField": "dayTone52",
        "radius": 6,
        "fontSize": 10,
        "fontWeight": "w700",
        "backgroundAlpha": 0.14,
        "paddingHorizontal": 8,
        "paddingVertical": 4,
    }

    def main_row(with_badge: bool) -> dict:
        return {
            "type": "row",
            "alignment": "start",
            "gap": 10,
            "flex": [2, 7, 3] if with_badge else [2, 8],
            "children": (
                [date_block, mid_col(), badge]
                if with_badge
                else [date_block, mid_col()]
            ),
        }

    # item(5) -> dateShort when(6) -> panel(7) -> children(8):
    #   when(dayText!="")(8) -> row(9) -> datePanel(10)->... (11/12), midCol(10)->text(11)
    #   when(dayText=="")(8) -> row(9) -> ...
    #   placeWhen(8) -> placeRow(9) -> icon(10) + text(10)
    # 最大深度 12（weekText when(11) -> text(12)），完全符合 <=12！
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 15,
        "padding": 10,
        "paddingLeft": 12,
        "gap": 4,
        "borderToneField": "dayTone52",
        "children": [
            _when("dayText", not_equals="", children=[main_row(True)]),
            _when("dayText", equals="", children=[main_row(False)]),
            _when(
                "locationText52",
                not_equals="",
                children=[
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 4,
                        "children": [
                            {"type": "icon", "name": "place", "size": 12, "tone": "neutral"},
                            _text(
                                {"field": "placeLineText52"},
                                "meta",
                                color="muted",
                                fontSize=11,
                                maxLines=1,
                            ),
                        ],
                    }
                ],
            ),
        ],
    }


def _exam_item() -> dict:
    compact_panel = {
        "type": "panel",
        "tone": "surface",
        "radius": 11,
        "padding": 10,
        "paddingLeft": 13,
        "gap": 0,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [1, 4, 1],
                "children": [
                    {"type": "icon", "name": "schedule", "size": 14, "tone": "neutral"},
                    _text(
                        {"field": "courseName"},
                        "label",
                        fontSize=13,
                        color={"field": "titleTone56"},
                        maxLines=1,
                    ),
                    _text(
                        "时间待定",
                        "tiny",
                        fontSize=10,
                        color="muted",
                        align="end",
                        maxLines=1,
                    ),
                ],
            }
        ],
    }
    return {
        "type": "column",
        "gap": 0,
        "children": [
            _when("dateShort", equals="", children=[compact_panel]),
            _when("dateShort", not_equals="", children=[_dated_panel()]),
        ],
    }


def _patch_exam_title(exam_column: dict) -> None:
    title = {
        "type": "styledText",
        "value": "考试",
        "style": "title",
        "fontSize": 20,
        "color": "onSurface",
        "maxLines": 1,
    }
    children = exam_column["children"]
    if not (
        isinstance(children[0], dict)
        and children[0].get("type") == "styledText"
        and children[0].get("value") == "考试"
    ):
        children.insert(0, title)


def _patch_next_exam_card(exam_column: dict) -> None:
    panels = [
        node
        for node in _walk(exam_column)
        if node.get("type") == "panel"
        and any(
            child.get("type") == "row"
            and any(
                sub.get("value") == "最近一场考试"
                for sub in child.get("children", [])
            )
            for child in node.get("children", [])
        )
    ]
    if len(panels) != 1:
        raise SystemExit(f"最近一场考试卡应恰有 1 个，实际 {len(panels)}")
    panel = panels[0]
    panel["tone"] = "primary"
    panel["radius"] = 16
    panel["padding"] = 14
    panel["gap"] = 4
    children = panel["children"]
    if not any(
        child.get("type") == "icon" and child.get("name") == "pushPinOutlined"
        for child in children[0].get("children", [])
    ):
        children[0]["children"].insert(
            0, {"type": "icon", "name": "pushPinOutlined", "size": 17, "tone": "accent"}
        )
    for child in children:
        if child.get("type") != "styledText":
            continue
        value = child.get("value")
        if value == "{{nextExamCourse}}":
            child.update(
                {"style": "title", "fontSize": 17, "color": "onSurface", "maxLines": 1}
            )
        elif value == "{{nextExamDetail}}":
            child.update(
                {
                    "style": "body",
                    "fontSize": 12,
                    "color": "onSurface",
                    "maxLines": 1,
                }
            )

    sem_nodes = [
        child
        for child in children
        if child.get("type") == "styledText"
        and child.get("value") == "{{nextExamSemesterLine}}"
    ]
    if len(sem_nodes) == 1:
        idx = children.index(sem_nodes[0])
        children[idx] = _when(
            "nextExamSemesterLine",
            not_equals="",
            children=[
                _text(
                    "{{nextExamSemesterLine}}",
                    "caption",
                    color="muted",
                    maxLines=1,
                )
            ],
        )
    else:
        gated = [
            child
            for child in children
            if child.get("type") == "when"
            and child.get("var") == "nextExamSemesterLine"
        ]
        if len(gated) != 1:
            raise SystemExit("最近卡缺少 nextExamSemesterLine 学期行")


def _patch_collections(exam_column: dict) -> None:
    by_id = {}
    for node in _walk(exam_column):
        if node.get("type") == "collection" and node.get("id") in EXAM_COLLECTIONS:
            by_id[node["id"]] = node
    if set(by_id) != set(EXAM_COLLECTIONS):
        raise SystemExit(f"考试 collection 集合异常：{sorted(by_id)}")

    for cid, (label_key, label) in EXAM_COLLECTIONS.items():
        col = by_id[cid]
        if col.get("bind") != label_key:
            raise SystemExit(f"{cid} bind 异常：{col.get('bind')}")
        col["emptyText"] = f"暂无{label}的考试"
        col["hideWhenEmpty"] = True
        col["titleField"] = "courseName"
        col["itemBottomPadding"] = 10
        col["header"] = [
            _text(f"{label} · {{{{count}}}}", "caption", fontSize=15, color="muted", maxLines=1)
        ]
        col["item"] = _exam_item()

    replaced = []
    for child in exam_column["children"]:
        if child.get("type") == "when" and child.get("var") in (
            "examOngoingCount",
            "examUpcomingCount",
            "examPendingCount",
            "examFinishedCount",
        ):
            nested = [
                n
                for n in _walk(child)
                if n.get("type") == "collection" and n.get("id") in EXAM_COLLECTIONS
            ]
            if len(nested) != 1:
                raise SystemExit("计数 when 内应恰有一个考试 collection")
            replaced.append(by_id[nested[0]["id"]])
        else:
            replaced.append(child)
    exam_column["children"] = replaced
    exam_column["gap"] = 12


def _patch_gpa_scaling(academics: dict) -> None:
    matches = []
    for node in _walk(academics["root"]):
        if node.get("type") == "row":
            vals = [
                child.get("value")
                for child in node.get("children", [])
                if isinstance(child, dict)
            ]
            if "{{statsGpaText}}" in vals and "/ 5.0" in vals:
                matches.append(node)
    if len(matches) != 1:
        raise SystemExit(f"GPA 主数字行应恰有 1 个，实际 {len(matches)}")
    matches[0]["disableTextScaling"] = True


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or document.get("schemaVersion") != 2:
        raise SystemExit("views.json schemaVersion 必须为 2")
    pages = document.get("pages")
    if not isinstance(pages, dict) or "academics" not in pages:
        raise SystemExit("views.json 缺少 pages.academics")
    academics = pages["academics"]
    matches = [
        node
        for node in _walk(academics["root"])
        if node.get("type") == "when"
        and node.get("segment") == "gradesSegment"
        and node.get("equals") == 1
        and node.get("children")
    ]
    if len(matches) != 1:
        raise SystemExit("academics 缺少唯一的 gradesSegment==1 考试分支")
    seg_when = matches[0]
    nonempty = [
        child
        for child in seg_when["children"]
        if isinstance(child, dict)
        and child.get("type") == "when"
        and child.get("var") == "hasAnyExam"
        and child.get("varEquals") is True
    ]
    if len(nonempty) != 1 or len(nonempty[0].get("children", [])) != 1:
        raise SystemExit("考试分支缺少唯一的 hasAnyExam==true 非空分支")
    exam_column = nonempty[0]["children"][0]
    if exam_column.get("type") != "column":
        raise SystemExit("考试非空分支根节点应为 column")

    _patch_exam_title(exam_column)
    _patch_next_exam_card(exam_column)
    _patch_collections(exam_column)
    _patch_gpa_scaling(academics)
    return {
        "examSegmentTitle": "考试",
        "nextCourseFontSize": 17,
        "nextDetailMaxLines": 1,
        "datedRowLayout": "datePanel + infoColumn + optionalBadge",
        "placeGuardField": "locationText52",
        "badgeGuardField": "dayText",
        "groupHeaderInCollection": 4,
        "gpaDisableTextScaling": True,
    }


def dump_views(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    path = Path(args.target).resolve() / "views.json"
    original = path.read_text(encoding="utf-8")
    document = json.loads(original)
    summary = apply(document)
    text = dump_views(document)
    if args.check:
        if original != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        print(f"check ok: {path} {summary}")
    else:
        path.write_text(text, encoding="utf-8", newline="\n")
        print(f"patched: {path} {summary}")


if __name__ == "__main__":
    main()
