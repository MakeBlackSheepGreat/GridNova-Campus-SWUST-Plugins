#!/usr/bin/env python3
"""0.1.66 视图补丁：主题 role 统一与成绩统计卡 v5.1.1 布局对齐（协议 1.9.0）。"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

PAGE_IDS = (
    "academics", "hub", "calendar", "innovation", "innovationDetail",
    "credit", "auth", "jwPortal", "plan",
)


def _walk(node, path=""):
    if isinstance(node, dict):
        yield path, node
        for key, value in node.items():
            yield from _walk(value, f"{path}.{key}" if path else str(key))
    elif isinstance(node, list):
        for index, item in enumerate(node):
            yield from _walk(item, f"{path}[{index}]")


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


def _metric_row(label: str, value, *, condition: dict | None = None) -> dict:
    row = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [3, 2],
        "children": [
            _text(label, style="tiny", color="hero"),
            _text(value, style="label", color="hero", align="end"),
        ],
    }
    if condition is None:
        return row
    return {**condition, "children": [row]}


def _build_hero(hero_panel: dict) -> None:
    if hero_panel.get("type") != "panel" or hero_panel.get("tone") != "hero":
        raise SystemExit("成绩统计卡必须为 hero 面板")
    top_row = hero_panel["children"][0]
    if top_row.get("type") != "row" or len(top_row.get("children", [])) != 2:
        raise SystemExit("成绩统计卡标题行结构异常")
    scope_select = top_row["children"][0]
    conceal_toggle = top_row["children"][1]
    if scope_select.get("type") != "select" or conceal_toggle.get("type") != "toggle":
        raise SystemExit("成绩统计卡标题行必须保留学期 select 与隐藏 toggle")
    scope_select["label"] = "学期"
    top_row["alignment"] = "center"
    top_row["gap"] = 6
    top_row["flex"] = [3, 2]

    visible_block = hero_panel["children"][1]
    if (
        visible_block.get("type") != "when"
        or visible_block.get("toggle") != "hideGrades"
        or visible_block.get("equals") is not False
        or not visible_block.get("children")
    ):
        raise SystemExit("成绩统计卡未隐藏内容分支结构异常")
    old_inner = visible_block["children"][0]
    if old_inner.get("type") != "column" or len(old_inner.get("children", [])) < 4:
        raise SystemExit("成绩统计卡绩点列结构异常")

    visible_block["children"] = [
        {
            "type": "row",
            "alignment": "end",
            "gap": 10,
            "flex": [1, 1],
            "children": [
                {
                    "type": "column",
                    "gap": 2,
                    "children": [
                        {
                            "type": "row",
                            "alignment": "end",
                            "gap": 4,
                            "flex": [2, 1],
                            "children": [
                                _text("{{statsGpaText}}", style="headline", color="hero", font_size=26),
                                _text("/ 5.0", style="tiny", color="hero", font_size=11),
                            ],
                        },
                        _text("平均学分绩点", style="tiny", color="hero"),
                    ],
                },
                {
                    "type": "column",
                    "gap": 5,
                    "children": [
                        _metric_row(
                            "必修绩点",
                            {"field": "statsRequiredGpaText"},
                            condition={"type": "when", "var": "statsRequiredCredit", "varNotEquals": 0},
                        ),
                        _metric_row("加权平均分", {"field": "statsWeightedText"}),
                    ],
                },
            ],
        }
    ]

    credit_block = hero_panel["children"][3]
    if (
        credit_block.get("type") != "when"
        or credit_block.get("var") != "hasPlan"
        or credit_block.get("varEquals") is not True
    ):
        raise SystemExit("成绩统计卡学分进度条件块结构异常")
    credit_col = credit_block["children"][0]["children"][0]
    credit_row = credit_col["children"][0]
    if credit_row.get("type") != "row" or len(credit_row.get("children", [])) != 3:
        raise SystemExit("成绩统计卡学分进度标题行结构异常")
    credit_row["alignment"] = "center"
    credit_row["gap"] = 4
    credit_row["flex"] = [3, 5, 2]
    credit_row["children"][0]["maxLines"] = 1
    credit_row["children"][1].update({"align": "end", "maxLines": 1})
    credit_row["children"][2].update({"align": "end", "maxLines": 1})
    credit_col["gap"] = 4

    hero_panel["tone"] = "hero"
    hero_panel["gradient"] = True
    hero_panel["radius"] = 18
    hero_panel["padding"] = 12
    hero_panel["paddingLeft"] = 16
    hero_panel["gap"] = 8


def _fix_filter_headers(document: dict) -> int:
    fixed = 0
    for _, node in _walk(document):
        if node.get("type") != "collection":
            continue
        bind = node.get("bind")
        header = node.get("header")
        if bind != "gradeFilteredRows" or not isinstance(header, list):
            continue
        for item in header:
            if item.get("type") != "row":
                continue
            children = item.get("children", [])
            if len(children) == 2 and children[0].get("type") == "select" and children[1].get("type") == "toggle":
                item["alignment"] = "center"
                item["gap"] = 4
                item["flex"] = [4, 5]
                fixed += 1
    return fixed


def _fix_score_wrap(document: dict) -> int:
    fixed = 0
    for _, node in _walk(document):
        if node.get("type") != "wrap":
            continue
        children = node.get("children", [])
        if (
            len(children) == 2
            and children[0].get("type") == "styledText"
            and isinstance(children[0].get("value"), dict)
            and children[0]["value"].get("field") == "scoreDisplay"
        ):
            node["type"] = "row"
            node.pop("spacing", None)
            node.pop("runSpacing", None)
            node["alignment"] = "end"
            node["gap"] = 2
            node["flex"] = [3, 1]
            children[0]["maxLines"] = 1
            fixed += 1
    return fixed


def _normalize_theme_roles(document: dict) -> dict:
    stats = {"pagesSurface": 0, "heroPanels": 0, "heroTextRecolored": 0, "heroIconsRecolored": 0}
    pages = document["pages"]
    for pid in PAGE_IDS:
        page = pages[pid]
        page["background"] = "surface"
        stats["pagesSurface"] += 1
        for _, node in _walk(page["root"]):
            if node.get("type") == "panel" and node.get("tone") == "hero":
                stats["heroPanels"] += 1
                for _, sub in _walk(node):
                    if sub.get("type") == "styledText" and isinstance(sub.get("color"), str) and sub["color"] != "hero":
                        sub["color"] = "hero"
                        stats["heroTextRecolored"] += 1
                    if sub.get("type") == "icon" and sub.get("tone") not in (None, "hero"):
                        sub["tone"] = "hero"
                        stats["heroIconsRecolored"] += 1
    academics = pages["academics"]["root"]
    for _, node in _walk(academics):
        if node.get("type") == "tag" and node.get("tone") == "warning":
            node["tone"] = "accent"
    return stats


def apply(document: dict) -> dict:
    if not isinstance(document, dict) or document.get("schemaVersion") != 2:
        raise SystemExit("views.json schemaVersion 必须为 2")
    pages = document.get("pages")
    if not isinstance(pages, dict) or set(pages.keys()) != set(PAGE_IDS):
        raise SystemExit(f"页面集合异常: {sorted(pages or {})}")
    hero_panel = pages["academics"]["root"]["children"][1]["children"][1]["children"][0]
    _build_hero(hero_panel)
    filter_headers = _fix_filter_headers(document)
    score_rows = _fix_score_wrap(document)
    theme_stats = _normalize_theme_roles(document)
    return {
        **theme_stats,
        "filterHeadersSingleRow": filter_headers,
        "scoreSuffixSingleRow": score_rows,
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
