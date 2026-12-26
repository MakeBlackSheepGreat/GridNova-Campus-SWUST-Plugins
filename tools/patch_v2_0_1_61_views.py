#!/usr/bin/env python3
"""0.1.61 视图补丁：全页宿主主题一致性与空间密度对齐（协议 1.9.0）。"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

PAGE_IDS = (
    "academics", "hub", "calendar", "innovation", "innovationDetail",
    "credit", "auth", "jwPortal", "plan",
)
LIST_PADDING = {"left": 16, "top": 8, "right": 16, "bottom": 8, "bottomNav": True}


def _walk(node, path=""):
    if isinstance(node, dict):
        yield path, node
        for key, value in node.items():
            yield from _walk(value, f"{path}.{key}" if path else str(key))
    elif isinstance(node, list):
        for index, item in enumerate(node):
            yield from _walk(item, f"{path}[{index}]")


def _find_node_by_path(document: dict, dotted: str):
    cur = document
    tokens = re.findall(r"[^.\[\]]+|\[\d+\]", dotted)
    for tok in tokens:
        if tok.startswith("["):
            cur = cur[int(tok[1:-1])]
        else:
            cur = cur[tok]
    return cur


def apply(document: dict) -> list[str]:
    if not isinstance(document, dict) or document.get("schemaVersion") != 2:
        raise SystemExit("views.json schemaVersion 必须为 2")
    pages = document.get("pages")
    if not isinstance(pages, dict) or set(pages.keys()) != set(PAGE_IDS):
        raise SystemExit(f"页面集合异常: {sorted(pages or {})}")

    changed_paths: list[str] = []
    for pid in PAGE_IDS:
        page = pages[pid]
        if pid != "innovationDetail" and page.get("listPadding") != LIST_PADDING:
            page["listPadding"] = dict(LIST_PADDING)
            changed_paths.append(f"pages.{pid}.listPadding")
        if page.get("background") != "surface":
            page["background"] = "surface"
            changed_paths.append(f"pages.{pid}.background")
        root = page.get("root")
        if isinstance(root, dict) and root.get("type") == "column":
            if pid != "innovationDetail" and isinstance(root.get("gap"), (int, float)):
                root["gap"] = min(root["gap"], 10)

    academics_hero_path = "pages.academics.root.children[1].children[1].children[0]"
    hero_rel = "academics.root.children[1].children[1].children[0]"
    for pid in PAGE_IDS:
        for path, node in _walk(pages[pid]):
            if node.get("type") == "panel" and "radius" in node:
                radius = node["radius"]
                is_hero = pid == "academics" and path == hero_rel
                if isinstance(radius, (int, float)) and radius > 13 and not is_hero:
                    node["radius"] = 13
                    changed_paths.append(f"pages.{path}.radius")
            if node.get("type") == "panel" and isinstance(node.get("padding"), (int, float)):
                if node["padding"] > 14 and node.get("tone") != "hero":
                    node["padding"] = 14
                    changed_paths.append(f"pages.{path}.padding")

    hero_panel = _find_node_by_path(document, academics_hero_path)
    if hero_panel.get("tone") != "warm" or hero_panel.get("type") != "panel":
        raise SystemExit("未找到成绩统计 warm hero 卡")
    hero_panel["tone"] = "hero"
    hero_panel["gradient"] = True
    hero_panel["radius"] = 18
    hero_panel["padding"] = 12
    hero_panel["paddingLeft"] = 16
    hero_panel["gap"] = 8
    changed_paths.append(f"{academics_hero_path}.tone=hero")
    for _, node in _walk(hero_panel):
        if node.get("color") == "warm":
            node["color"] = "hero"
        if node.get("tone") == "warm":
            node["tone"] = "hero"

    hero_top_row = hero_panel["children"][0]
    if hero_top_row.get("type") != "row" or len(hero_top_row.get("children", [])) != 2:
        raise SystemExit("成绩统计卡首行结构异常")
    scope_select = hero_top_row["children"][0]
    if scope_select.get("type") != "select":
        raise SystemExit("G-08 学期选择器不在统计卡标题行")
    scope_select["label"] = "学期"
    hero_top_row["flex"] = [4, 2]
    hero_top_row["gap"] = 8
    changed_paths.append("pages.academics G-08 title-row select")

    hub_notice = pages["hub"]["root"]["children"][1]
    if hub_notice.get("tone") == "warm":
        hub_notice["tone"] = "hero"
        changed_paths.append("pages.hub.root.children[1].tone=hero")
    for _, node in _walk(pages["credit"]["root"]["children"][0]):
        if node.get("type") == "panel" and node.get("tone") == "warm":
            node["tone"] = "hero"
            node["gradient"] = True
            node["radius"] = 18
            changed_paths.append("pages.credit.heroPanel.tone=hero")
        elif node.get("color") == "warm":
            node["color"] = "hero"
        elif node.get("type") == "progress" and node.get("tone") == "warm":
            node["tone"] = "hero"

    jw_info = pages["jwPortal"]["root"]["children"][1]
    if jw_info.get("tone") == "warm":
        jw_info["tone"] = "surface"
        jw_info["radius"] = 13
        for _, node in _walk(jw_info):
            if node.get("color") == "warm":
                node["color"] = "accent"
        changed_paths.append("pages.jwPortal.root.children[1].tone=surface")

    auth_root = pages["auth"]["root"]
    auth_root["gap"] = 10
    notice = auth_root["children"][0]
    if notice.get("tone") != "warning":
        raise SystemExit("认证页顶部校园网提示结构异常")
    notice["tone"] = "surface"
    notice["radius"] = 13
    notice["padding"] = 10
    notice["gap"] = 6
    notice_row = notice["children"][0]
    notice_row["alignment"] = "center"
    notice_row["gap"] = 10
    notice_col = notice_row["children"][1]
    notice_col["gap"] = 2
    notice_col["children"] = [
        {"type": "styledText", "value": "需校园网 WiFi 或 aTrust VPN", "style": "label", "color": "accent", "maxLines": 1},
        {"type": "styledText", "value": "校外未连 aTrust 时登录/同步可能超时或提示登录失效。", "style": "tiny", "color": "muted", "maxLines": 2},
    ]
    changed_paths.append("pages.auth.networkNotice compact")

    for idx in (1, 2, 3):
        for _, sub in _walk(auth_root["children"][idx]):
            if sub.get("type") == "panel" and sub.get("tone") in ("neutral", "primary"):
                sub["tone"] = "card" if idx == 1 else "hero"
                if idx != 1:
                    sub["gradient"] = True
                sub["radius"] = 13
                sub["padding"] = 14
                sub["gap"] = 10
        changed_paths.append(f"pages.auth.identityPanel[{idx}]")

    for idx in (6, 7, 8):
        card = auth_root["children"][idx]
        card["radius"] = 13
        card["padding"] = 12
        card["gap"] = 8
        for child in card.get("children", []):
            if child.get("type") == "when":
                for inner in child.get("children", []):
                    if inner.get("type") == "panel" and inner.get("tone") == "warning":
                        inner["tone"] = "neutral"
                        inner["padding"] = 8
                        inner["radius"] = 10
                        inner["gap"] = 2
        changed_paths.append(f"pages.auth.sourceCard[{idx}]")

    sync_row = auth_root["children"][9]
    for btn in sync_row.get("children", []):
        if btn.get("type") == "button":
            btn["height"] = 44
    changed_paths.append("pages.auth.syncButtons.height=44")

    detail_page = pages["innovationDetail"]
    detail_root = detail_page["root"]
    detail_root["gap"] = 0
    detail_page["listPadding"] = {"left": 16, "top": 4, "right": 16, "bottom": 24, "bottomNav": False}
    paragraphs_node = detail_root["children"][0]
    if paragraphs_node.get("type") != "paragraphs":
        raise SystemExit("创新班详情缺少 paragraphs 节点")
    detail_root["children"] = [
        {
            "type": "panel", "tone": "hero", "radius": 13, "padding": 14, "gap": 4,
            "children": [
                {"type": "styledText", "value": "{{className}}", "style": "cardTitle", "color": "hero"},
                {"type": "styledText", "value": "创新实践班介绍 · 分节速览", "style": "tiny", "color": "muted"},
            ],
        },
        paragraphs_node,
    ]
    changed_paths.append("pages.innovationDetail header hierarchy")

    for _, node in _walk(document):
        if node.get("type") == "collection" and node.get("itemBottomPadding", 10) == 10:
            node["itemBottomPadding"] = 8

    return changed_paths


def dump_views(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def patch_file(target: Path, *, check: bool) -> list[str]:
    views = target / "views.json"
    if not views.is_file():
        raise SystemExit(f"缺少 {views}")
    original = views.read_text(encoding="utf-8")
    document = json.loads(original)
    patched = apply(document)
    text = dump_views(document)
    if check:
        if original != text:
            raise SystemExit(f"{views} 与重算结果不一致")
        return patched
    if original != text:
        views.write_text(text, encoding="utf-8", newline="\n")
    return patched


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    patched = patch_file(Path(args.target).resolve(), check=args.check)
    print(f"{'check ok' if args.check else 'patched'}: {args.target} ({len(patched)} 组视图变更)")


if __name__ == "__main__":
    main()
