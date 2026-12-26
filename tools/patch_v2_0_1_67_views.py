#!/usr/bin/env python3
"""0.1.67 视图补丁：成绩统计卡徽标、36px GPA、学分百分比/chevron 与分数后缀门控（协议 1.9.0）。"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

PAGE_IDS = (
    "academics", "hub", "calendar", "innovation", "innovationDetail",
    "credit", "auth", "jwPortal", "plan",
)


def _walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value, *, style="tiny", color="hero", align="start", font_size=None):
    node = {
        "type": "styledText",
        "value": value,
        "style": style,
        "color": color,
        "align": align,
        "maxLines": 1,
    }
    if font_size is not None:
        node["fontSize"] = font_size
    return node


def _patch_top_row(hero_panel: dict) -> None:
    top_row = hero_panel["children"][0]
    children = top_row["children"]
    if len(children) != 2:
        raise SystemExit("0.1.66 标题行应只有 select 与 toggle 两个子节点")
    select = children[0]
    toggle = children[1]
    if select.get("type") != "select" or toggle.get("type") != "toggle":
        raise SystemExit("标题行子节点类型异常")
    badge = {
        "type": "when",
        "var": "gradeSemesterScope",
        "varEquals": "",
        "children": [
            {
                "type": "tag",
                "label": "累计",
                "tone": "hero",
                "radius": 5,
                "fontSize": 9.5,
                "fontWeight": "w500",
                "backgroundAlpha": 0.12,
                "paddingHorizontal": 7,
                "paddingVertical": 3,
            }
        ],
    }
    top_row["alignment"] = "center"
    top_row["gap"] = 6
    top_row["flex"] = [4, 1, 3]
    top_row["children"] = [select, badge, toggle]


def _patch_gpa_row(hero_panel: dict) -> None:
    visible_block = hero_panel["children"][1]
    outer_row = visible_block["children"][0]
    left_col = outer_row["children"][0]
    right_col = outer_row["children"][1]
    outer_row["gap"] = 8
    outer_row["flex"] = [6, 5]

    gpa_row = left_col["children"][0]
    gpa_row["alignment"] = "end"
    gpa_row["gap"] = 4
    gpa_row["flex"] = [3, 2]
    gpa_row["children"] = [
        _text("{{statsGpaText}}", style="headline", color="hero", font_size=36),
        _text("/ 5.0", style="tiny", color="hero", font_size=11),
    ]
    left_col["gap"] = 5

    right_col["gap"] = 5
    for block in right_col["children"]:
        row = block["children"][0] if block.get("type") == "when" else block
        row["flex"] = [1, 1]
        row["gap"] = 6


def _patch_credit_bar(hero_panel: dict) -> None:
    credit_block = hero_panel["children"][3]
    if credit_block.get("var") != "hasPlan":
        raise SystemExit("学分进度块缺少 hasPlan 条件")
    tap = credit_block["children"][0]
    if tap.get("type") != "tap" or tap.get("action") != "openCredit":
        raise SystemExit("学分进度入口必须保留 tap openCredit")
    credit_col = tap["children"][0]
    credit_col["gap"] = 5
    credit_row = credit_col["children"][0]
    credit_row["alignment"] = "center"
    credit_row["gap"] = 4
    credit_row["flex"] = [5, 3, 8, 3, 1]
    credit_row["children"] = [
        _text("学分进度", style="tiny", color="hero", font_size=11),
        _text("{{creditRatioPercent}}%", style="tiny", color="hero", font_size=10.5),
        _text(
            "{{creditPlanEarnedText}} / {{creditRequiredTotalText}}",
            style="tiny",
            color="hero",
            align="end",
            font_size=11,
        ),
        _text("查看", style="tiny", color="hero", align="end", font_size=10.5),
        {"type": "icon", "name": "chevronRight", "size": 15, "tone": "hero"},
    ]


def _patch_score_suffix(document: dict) -> int:
    fixed = 0
    for node in _walk(document):
        if node.get("type") != "row":
            continue
        children = node.get("children", [])
        if len(children) != 2:
            continue
        first = children[0]
        second = children[1]
        if (
            first.get("type") == "styledText"
            and isinstance(first.get("value"), dict)
            and first["value"].get("field") == "scoreDisplay"
            and second.get("type") == "when"
            and second.get("var") == "hasScoreSuffix57"
        ):
            second["var"] = "hasNumericScoreText"
            second.pop("varNotEquals", None)
            second["varEquals"] = True
            second["children"][0]["maxLines"] = 1
            fixed += 1
    return fixed


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or document.get("schemaVersion") != 2:
        raise SystemExit("views.json schemaVersion 必须为 2")
    pages = document.get("pages")
    if not isinstance(pages, dict) or set(pages.keys()) != set(PAGE_IDS):
        raise SystemExit(f"页面集合异常: {sorted(pages or {})}")
    hero_panel = pages["academics"]["root"]["children"][1]["children"][1]["children"][0]
    if hero_panel.get("type") != "panel" or hero_panel.get("tone") != "hero":
        raise SystemExit("成绩统计卡必须为 hero 面板")
    _patch_top_row(hero_panel)
    _patch_gpa_row(hero_panel)
    _patch_credit_bar(hero_panel)
    academics_page = pages["academics"]
    if "refresh" not in academics_page.get("actions", {}):
        raise SystemExit("academics 页面缺少 actions.refresh 绑定")
    academics_page["pullRefreshAction"] = "refresh"
    score_suffix_gates = _patch_score_suffix(document)
    if score_suffix_gates != 3:
        raise SystemExit(f"分数后缀分支应命中 3 处，实际 {score_suffix_gates}")
    return {
        "scopeBadgeWhen": 1,
        "gpaFontSize": 36,
        "creditPercentTemplate": "{{creditRatioPercent}}%",
        "chevronIcon": "chevronRight",
        "scoreSuffixGates": score_suffix_gates,
        "pullRefreshAction": "refresh",
    }


def dump_views(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    views_path = Path(args.target).resolve() / "views.json"
    original = views_path.read_text(encoding="utf-8")
    document = json.loads(original)
    summary = apply(document)
    text = dump_views(document)
    if args.check:
        if original != text:
            raise SystemExit(f"{views_path} 与重算结果不一致")
        print(f"check ok: {views_path} {summary}")
    else:
        views_path.write_text(text, encoding="utf-8", newline="\n")
        print(f"patched: {views_path} {summary}")


if __name__ == "__main__":
    main()
