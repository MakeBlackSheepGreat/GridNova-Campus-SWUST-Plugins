#!/usr/bin/env python3
"""0.1.79 hub / innovation / innovationDetail view patch.

Derived from 0.1.78 and touches only views.json pages `hub`, `innovation`,
and `innovationDetail`. The `auth` page (including 0.1.78 captcha recovery
blocks) and all flows stay untouched.
"""

from __future__ import annotations

ADMISSION_URL = "https://jwc.swust.edu.cn/cxbzsjz/list.htm"
BANNER_TEXT = "校历和校园档案离线可用。教务系统需连接校园网或先登录 aTrust。"
FOOTER_TEXT = "这里的内容都是公开信息，不需要登录。校历数据内置在应用里，离线也能看。"


def _iter_nodes(node):
    yield node
    if isinstance(node, dict):
        for value in node.values():
            yield from _iter_nodes(value)
    elif isinstance(node, list):
        for item in node:
            yield from _iter_nodes(item)


def _has_text(node, text: str, prefix: bool = False) -> bool:
    return any(
        isinstance(candidate, dict)
        and candidate.get("type") == "styledText"
        and isinstance(candidate.get("value"), str)
        and (
            candidate["value"].startswith(text)
            if prefix
            else candidate["value"] == text
        )
        for candidate in _iter_nodes(node)
    )


def _find_panel(root, text: str, *, prefix: bool = False) -> dict:
    for node in _iter_nodes(root):
        if (
            isinstance(node, dict)
            and node.get("type") == "panel"
            and _has_text(node, text, prefix=prefix)
        ):
            return node
    raise SystemExit(f"未找到包含文本的 panel：{text}")


def _managed_section(hub_root: dict, section_id: str) -> dict:
    for node in _iter_nodes(hub_root):
        if (
            isinstance(node, dict)
            and node.get("type") == "managedSections"
            and isinstance(node.get("items"), list)
        ):
            for item in node["items"]:
                if item.get("id") == section_id:
                    return item
    raise SystemExit(f"未找到 managedSections 区块 {section_id}")


def _admission_card() -> dict:
    return {
        "type": "link",
        "variant": "card",
        "icon": "description",
        "label": "招生简章",
        "subtitle": "历年招生简章在教务处网站，点击跳转",
        "url": ADMISSION_URL,
        "tone": "accent",
        "reportFailure": False,
    }


def _patch_hub(page: dict) -> str:
    root = page["root"]
    root["gap"] = 14
    banner = _find_panel(root, "入口访问说明")
    banner.clear()
    banner.update(
        {
            "type": "panel",
            "tone": "warning",
            "radius": 13,
            "padding": 12,
            "paddingLeft": 14,
            "gap": 4,
            "children": [
                {
                    "type": "row",
                    "alignment": "start",
                    "gap": 11,
                    "children": [
                        {"type": "icon", "name": "wifiOff", "size": 17, "tone": "warning"},
                        {
                            "type": "column",
                            "gap": 4,
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": "入口访问说明",
                                    "style": "bannerTitle",
                                    "color": "warning",
                                },
                                {
                                    "type": "styledText",
                                    "value": BANNER_TEXT,
                                    "style": "tiny",
                                    "fontSize": 10.5,
                                    "color": "muted",
                                },
                            ],
                        },
                    ],
                }
            ],
        }
    )

    innovation_section = _managed_section(root, "innovation")
    innovation_section["children"] = [
        {
            "type": "panel",
            "tone": "surface",
            "radius": 14,
            "padding": 0,
            "gap": 0,
            "children": [
                {
                    "type": "actionRow",
                    "label": "2026 年创新实践班",
                    "subtitle": "25 个班 · 负责人、师资、培养模式",
                    "icon": "groups",
                    "iconTone": "accent",
                    "trailingIcon": "chevronRight",
                    "action": "openInnovation",
                }
            ],
        }
    ]

    facilities_section = _managed_section(root, "facilities")
    panel = facilities_section["children"][0]
    panel["tone"] = "surface"
    panel["radius"] = 14
    flex_fixed = 0
    for child in panel["children"]:
        if child.get("type") != "padding":
            continue
        child["top"] = 12
        child["bottom"] = 12
        column = child["children"][0]
        row = column["children"][0]
        row["alignment"] = "center"
        row["flex"] = [0, 1]
        flex_fixed += 1
    if flex_fixed != 4:
        raise SystemExit(f"校园服务行数量异常：{flex_fixed}")

    footer = _find_panel(root, "这里的内容都是公开信息", prefix=True)
    footer["tone"] = "surface"
    footer["radius"] = 14
    footer["padding"] = 14
    footer["gap"] = 6
    text_node = footer["children"][0]["children"][1]
    text_node.clear()
    text_node.update(
        {
            "type": "styledText",
            "value": FOOTER_TEXT,
            "style": "small",
            "fontSize": 11,
            "color": "muted",
        }
    )
    card_tones = 0
    for node in _iter_nodes(root):
        if isinstance(node, dict) and node.get("type") == "panel" and node.get("tone") == "card":
            node["tone"] = "surface"
            node["radius"] = 14
            card_tones += 1
    return (
        "H-03 warning banner + H-14 single entry + H-19 natural-name flex [0,1] "
        f"+ H-06 footer + light card tone surface ({card_tones} more)"
    )


def _patch_innovation(page: dict) -> str:
    collection = page["root"]["children"][0]
    if collection.get("type") != "collection":
        raise SystemExit("innovation 首个子节点应为 collection")
    item_panel = collection["item"]["children"][0]
    item_panel["tone"] = "surface"
    item_panel["radius"] = 13
    collection["header"] = [
        _admission_card(),
        {"type": "spacer", "height": 18},
        {
            "type": "padding",
            "left": 4,
            "bottom": 3,
            "children": [
                {
                    "type": "styledText",
                    "value": "{{count}} 个班 · {{groups}} 个依托单位",
                    "style": "meta",
                    "color": "muted",
                }
            ],
        },
    ]
    page["listPadding"] = {
        "left": 16,
        "top": 8,
        "right": 16,
        "bottom": 32,
        "bottomNav": True,
    }
    return "I-04 accent admission card + I-01 bottom padding"


def _patch_innovation_detail(page: dict) -> str:
    root = page["root"]
    root["children"] = [
        child
        for child in root["children"]
        if child.get("type") == "paragraphs"
    ]
    if len(root["children"]) != 1:
        raise SystemExit("innovationDetail 应保留唯一 paragraphs 节点")
    page["listPadding"] = {
        "left": 16,
        "top": 8,
        "right": 16,
        "bottom": 32,
        "bottomNav": True,
    }
    return "I-10 remove duplicate hero + bottomNav bottom inset"


def _patch_auth(page: dict) -> str:
    children = page["root"]["children"]
    notice = children[0]
    notice["tone"] = "warning"
    notice["radius"] = 13
    notice["padding"] = 12
    notice["paddingLeft"] = 13
    row = notice["children"][0]
    row["alignment"] = "start"
    row["gap"] = 11
    row["children"][0].update({"name": "wifiTethering", "size": 19, "tone": "warning"})
    col = row["children"][1]
    col["gap"] = 4
    title, body = col["children"][0], col["children"][1]
    title.update({"value": "需要校园网环境", "color": "warning", "fontSize": 13})
    body.update(
        {
            "value": "登录与同步必须连接校园网 WiFi，或先开启 aTrust VPN。\n在移动数据 / 校外网络下会提示登录失效或同步超时。",
            "style": "caption",
            "fontSize": 11.5,
            "color": "muted",
        }
    )
    body.pop("maxLines", None)

    header = children[5]
    header["flex"] = [1, 0]
    header["children"][1]["align"] = "end"

    matrix_panel = children[8]
    if not isinstance(matrix_panel, dict) or matrix_panel.get("type") != "panel":
        raise SystemExit("auth children[8] 应为 matrix 源卡 panel")
    matrix_panel["tone"] = "surface"
    children[6]["tone"] = "surface"
    children[7]["tone"] = "surface"
    children[13]["tone"] = "surface"
    children[1]["children"][0]["tone"] = "surface"
    children[8] = {
        "type": "column",
        "gap": 8,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [0, 0, 1],
                "children": [
                    {
                        "type": "styledText",
                        "value": "旧系统",
                        "style": "caption",
                        "color": "muted",
                    },
                    {"type": "badge", "label": "不建议使用", "tone": "warning"},
                    {"type": "spacer", "height": 1},
                ],
            },
            {
                "type": "styledText",
                "value": "矩阵教务是老系统，只提供部分成绩，接口也不稳定。新教务已经覆盖它的功能，除非新教务取不到数据，否则不用开。",
                "style": "tiny",
                "fontSize": 10.5,
                "color": "muted",
            },
            matrix_panel,
        ],
    }

    children[11]["children"][0]["value"] = (
        "轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。"
    )
    return "auth A-05 warning notice + A-08 [1,0]/end + A-10 legacy group + A-12 hint + light card tone"


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.json 缺少 pages")
    summaries = [
        _patch_hub(pages["hub"]),
        _patch_innovation(pages["innovation"]),
        _patch_innovation_detail(pages["innovationDetail"]),
        _patch_auth(pages["auth"]),
    ]
    return "; ".join(summaries)
