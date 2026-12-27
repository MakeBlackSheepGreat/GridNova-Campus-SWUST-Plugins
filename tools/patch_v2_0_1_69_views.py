#!/usr/bin/env python3
"""0.1.69 成绩统计卡 v5.1.1 对齐补丁（协议 1.13.0）。"""
from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value, style: str, color: str, *, font_size=None, max_lines=1, align="start", disable=False) -> dict:
    node = {
        "type": "styledText",
        "value": value,
        "style": style,
        "color": color,
        "align": align,
        "maxLines": max_lines,
    }
    if font_size is not None:
        node["fontSize"] = font_size
    if disable:
        node["disableTextScaling"] = True
    return node


def _metric(label: str, value, *, when_credit=False) -> dict:
    row = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [1, 1],
        "disableTextScaling": True,
        "children": [
            _text(label, "tiny", "heroTertiary", font_size=10.5),
            _text(value, "label", "hero", font_size=14, align="start"),
        ],
    }
    if when_credit:
        return {
            "type": "when",
            "var": "statsRequiredCredit",
            "varNotEquals": 0,
            "children": [row],
        }
    return row


def _credit_bar() -> dict:
    # 两行固定排版：首行左侧「图标+学分进度+百分比」、右侧「已修/需修」；
    # 次行左侧「查看学分进度」自然单行、右侧 chevron，进度条放底部通栏。
    # 所有文字行单独 disableTextScaling，行容器也关闭缩放，杜绝 1.3x 压缩折行。
    line1 = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "disableTextScaling": True,
        "flex": [5, 4],
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 6,
                "disableTextScaling": True,
                "children": [
                    {"type": "icon", "name": "menuBook", "size": 13, "tone": "heroSecondary"},
                    _text("学分进度", "tiny", "heroSecondary", font_size=11),
                    _text("{{creditRatioPercent}}%", "tiny", "heroSecondary", font_size=10.5),
                ],
            },
            _text(
                "{{creditPlanEarnedText}} / {{creditRequiredTotalText}}",
                "tiny",
                "hero",
                font_size=11.5,
                align="end",
            ),
        ],
    }
    line2 = {
        "type": "row",
        "alignment": "center",
        "gap": 4,
        "disableTextScaling": True,
        "flex": [7, 1],
        "children": [
            _text("查看学分进度", "tiny", "heroSecondary", font_size=10.5),
            {"type": "icon", "name": "chevronRight", "size": 15, "tone": "heroSecondary"},
        ],
    }
    return {
        "type": "tap",
        "action": "openCredit",
        "radius": 11,
        "children": [
            {
                "type": "panel",
                "tone": "hero",
                "radius": 11,
                "padding": 10,
                "paddingLeft": 12,
                "gap": 6,
                "children": [
                    {
                        "type": "column",
                        "gap": 5,
                        "children": [line1, line2],
                    },
                    {
                        "type": "progress",
                        "value": {"field": "creditRatio"},
                        "height": 5,
                        "tone": "hero",
                    },
                ],
            }
        ],
    }


def _build_hero() -> dict:
    top_row = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [5, 2, 3],
        "children": [
            {
                "type": "select",
                "label": "学期",
                "bind": "gradeSemesterOptions",
                "valueField": "value",
                "labelField": "label",
                "selected": "gradeSemesterScope",
                "action": "setGradeSemester",
                "seedField": "gradeSemesterScope",
            },
            {
                "type": "when",
                "var": "gradeSemesterScope",
                "varEquals": "",
                "children": [
                    {
                        "type": "tag",
                        "label": "累计",
                        "tone": "heroSecondary",
                        "radius": 5,
                        "fontSize": 9.5,
                        "fontWeight": "w400",
                        "backgroundAlpha": 0.08,
                        "paddingHorizontal": 7,
                        "paddingVertical": 3,
                    }
                ],
            },
            {
                "type": "toggle",
                "id": "hideGrades",
                "label": "隐藏成绩",
                "altLabel": "显示成绩",
            },
        ],
    }
    metrics_row = {
        "type": "row",
        "alignment": "end",
        "gap": 14,
        "disableTextScaling": True,
        "flex": [1, 1, 1],
        "children": [
            {
                "type": "column",
                "gap": 6,
                "disableTextScaling": True,
                "children": [
                    {
                        "type": "row",
                        "alignment": "end",
                        "gap": 4,
                        "disableTextScaling": True,
                        "flex": [8, 3],
                        "children": [
                            _text("{{statsGpaText}}", "headline", "hero", font_size=36, disable=True),
                            _text("/ 5.0", "tiny", "heroTertiary", font_size=11),
                        ],
                    },
                    _text("平均学分绩点", "tiny", "heroTertiary", font_size=10.5),
                ],
            },
            {
                "type": "divider",
                "orientation": "vertical",
                "thickness": 1,
                "height": 32,
                "tone": "hero",
                "alpha": 0.14,
            },
            {
                "type": "column",
                "gap": 7,
                "children": [
                    _metric("必修绩点", {"field": "statsRequiredGpaText"}, when_credit=True),
                    _metric("加权平均分", {"field": "statsWeightedText"}),
                ],
            },
        ],
    }
    visible = {
        "type": "when",
        "toggle": "hideGrades",
        "equals": False,
        "children": [metrics_row],
    }
    hidden = {
        "type": "when",
        "toggle": "hideGrades",
        "equals": True,
        "children": [
            {
                "type": "padding",
                "top": 8,
                "bottom": 8,
                "left": 0,
                "right": 0,
                "children": [
                    _text("绩点、均分和成绩已隐藏", "body", "heroSecondary", align="center")
                ],
            }
        ],
    }
    credit = {
        "type": "when",
        "var": "hasPlan",
        "varEquals": True,
        "children": [_credit_bar()],
    }
    return {
        "type": "panel",
        "tone": "hero",
        "gradient": True,
        "radius": 18,
        "padding": 12,
        "paddingLeft": 16,
        "gap": 10,
        "children": [top_row, visible, hidden, credit],
    }


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or document.get("schemaVersion") != 2:
        raise SystemExit("views.json schemaVersion 必须为 2")
    academics = document["pages"]["academics"]
    panels = [
        node
        for node in _walk(academics["root"])
        if node.get("type") == "panel"
        and node.get("tone") == "hero"
        and node.get("radius") == 18
    ]
    if len(panels) != 1:
        raise SystemExit(f"成绩统计卡 hero panel 应唯一，实际 {len(panels)}")
    target = panels[0]
    target.clear()
    target.update(_build_hero())

    for node in _walk(academics["root"]):
        if node.get("type") == "column":
            node.pop("disableTextScaling", None)

    return {
        "heroTone": "hero",
        "gpaFontSize": 36,
        "gpaColor": "hero",
        "metricLabelColor": "heroTertiary",
        "metricValueFontSize": 14,
        "badgeTone": "heroSecondary",
        "badgeAlpha": 0.08,
        "badgeFontWeight": "w400",
        "verticalDividers": 1,
        "creditTwoLines": True,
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
    summary = apply(copy.deepcopy(document))
    apply(document)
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
