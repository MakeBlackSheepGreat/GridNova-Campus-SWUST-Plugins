#!/usr/bin/env python3
"""0.1.102 views 补丁：G-19 成绩分析折叠卡圆角 / C-11 通识选修卡图标与着色。

两组独立补丁，各自带重复应用守卫（已打过就拒跑，不做叠加）：

1. G-19（v5.1.1 `lib/ui/grades_page.dart:437-451`）：成绩分析折叠卡圆角 16。
   宿主协议 1.34.0 的 `collapsible.radius` 已可声明（解析期 0..32、渲染期按
   `_v2DeclaredRadius` 钳到 0..G20），0.1.101 没声明该字段，界面一直落
   kCardRadius，矩阵 G-19 因此记「圆角 16 未生效」。标题「成绩分析」、副标题
   「分布、学期变化与计算口径」以及「装在 `when(hideGrades=false)` 内且排第一」
   在 0.1.101 已成立，本轮只补圆角，不动位置与文案。

2. C-11（v5.1.1 `lib/ui/credit_page.dart:386-410`）：通识选修卡头部两处状态色——
   图标随「全部满足」切换（基准 `check_circle_rounded` + success / `school_outlined`
   + textSecondary），右侧「已得 / 要求」在全部满足时也用 success 着色。
   宿主 `icon` 节点只有静态 `name`/`tone`（无 nameField/toneField），所以
   与 0.1.101 的 L-06 同一套写法：用两个 `when` 分支表达同一行内的两态，
   不为此新增宿主能力。数字格式（整数不带小数、小数 1 位）由宿主
   `formatCreditText`（`lib/plugins/runtime/credit_metrics.dart:104`）输出，
   视图层不需要改写。
"""

from __future__ import annotations

ANALYSIS_TITLE = "成绩分析"
ANALYSIS_SUBTITLE = "分布、学期变化与计算口径"
ANALYSIS_RADIUS = 16
GENERAL_TITLE = "通识选修"
GENERAL_RATIO_TEMPLATE = "{{generalEarnedTotal}} / {{generalRequiredTotal}}"
GENERAL_SATISFIED_VAR = "generalAllSatisfied"
DONE_ICON = "checkCircleFilled"
IDLE_ICON = "school"
ICON_SIZE = 17
IDLE_ICON_TONE = "muted"
DONE_TONE = "success"
IDLE_TONE = "neutral"


def _pages(document: dict) -> dict:
    pages = document.get("pages")
    if not isinstance(pages, dict) or not pages:
        raise SystemExit("views 文档缺少 pages")
    return pages


def _walk(node: object, visit) -> None:
    if isinstance(node, dict):
        visit(node)
        for value in node.values():
            _walk(value, visit)
    elif isinstance(node, list):
        for value in node:
            _walk(value, visit)


def _children(node: dict) -> list:
    kids = node.get("children")
    return kids if isinstance(kids, list) else []


def _texts(node: dict) -> list:
    return [
        child.get("value")
        for child in _children(node)
        if isinstance(child, dict) and isinstance(child.get("value"), str)
    ]


def _patch_analysis_radius(pages: dict) -> str:
    academics = pages.get("academics")
    if not isinstance(academics, dict):
        raise SystemExit("缺少 academics 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") != "when":
            return
        if node.get("toggle") != "hideGrades" or node.get("equals") is not False:
            return
        kids = _children(node)
        if not kids or not isinstance(kids[0], dict):
            return
        head = kids[0]
        if head.get("type") != "collapsible" or head.get("title") != ANALYSIS_TITLE:
            return
        hits.append(node)

    _walk(academics, visit)
    if len(hits) != 1:
        raise SystemExit(f"G-19 成绩分析所在的 when(hideGrades=false) 应唯一，实际 {len(hits)} 处")
    card = _children(hits[0])[0]
    if card.get("subtitle") != ANALYSIS_SUBTITLE:
        raise SystemExit(f"G-19 副标题非预期：{card.get('subtitle')!r}")
    if "radius" in card:
        raise SystemExit("G-19 成绩分析卡已声明 radius，拒绝重复补丁")
    card["radius"] = ANALYSIS_RADIUS
    return "G-19 成绩分析折叠卡圆角 16（文案与排第一的位置不变）"


def _patch_general_card(pages: dict) -> str:
    credit = pages.get("credit")
    if not isinstance(credit, dict):
        raise SystemExit("缺少 credit 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") != "panel":
            return
        kids = _children(node)
        if len(kids) < 2 or not isinstance(kids[0], dict):
            return
        head = kids[0]
        if head.get("type") != "row":
            return
        inner = _children(head)
        if not inner or not isinstance(inner[0], dict):
            return
        title_row = inner[0]
        if title_row.get("type") != "row" or GENERAL_TITLE not in _texts(title_row):
            return
        hits.append((node, head, title_row))

    _walk(credit, visit)
    if len(hits) != 1:
        raise SystemExit(f"C-11 通识选修卡应唯一，实际命中 {len(hits)} 处")
    panel, head, title_row = hits[0]

    icon_kids = _children(title_row)
    if len(icon_kids) != 2 or not isinstance(icon_kids[0], dict):
        raise SystemExit("C-11 通识选修标题行形状变化（已打过补丁？）")
    icon = icon_kids[0]
    if icon.get("type") != "icon":
        raise SystemExit(f"C-11 标题行首个子节点不再是 icon：{icon.get('type')!r}")
    if (
        icon.get("name") != IDLE_ICON
        or icon.get("size") != ICON_SIZE
        or icon.get("tone") != IDLE_ICON_TONE
    ):
        raise SystemExit(f"C-11 图标形状非预期：{icon}")

    ratio_kids = _children(head)
    if len(ratio_kids) != 2 or not isinstance(ratio_kids[1], dict):
        raise SystemExit("C-11 通识选修卡头部形状变化（已打过补丁？）")
    ratio = ratio_kids[1]
    if ratio.get("type") != "styledText" or ratio.get("value") != GENERAL_RATIO_TEMPLATE:
        raise SystemExit(f"C-11 右侧合计节点非预期：{ratio}")

    title_row["children"][0:1] = [
        {
            "type": "when",
            "var": GENERAL_SATISFIED_VAR,
            "varEquals": True,
            "children": [
                {
                    "type": "icon",
                    "name": DONE_ICON,
                    "size": ICON_SIZE,
                    "tone": DONE_TONE,
                }
            ],
        },
        {
            "type": "when",
            "var": GENERAL_SATISFIED_VAR,
            "varNotEquals": True,
            "children": [
                {
                    "type": "icon",
                    "name": IDLE_ICON,
                    "size": ICON_SIZE,
                    "tone": IDLE_TONE,
                }
            ],
        },
    ]
    title_row["flex"] = [0, 0, 0]

    done_ratio = dict(ratio)
    done_ratio["color"] = DONE_TONE
    idle_ratio = dict(ratio)
    head["children"][1:2] = [
        {
            "type": "when",
            "var": GENERAL_SATISFIED_VAR,
            "varEquals": True,
            "children": [done_ratio],
        },
        {
            "type": "when",
            "var": GENERAL_SATISFIED_VAR,
            "varNotEquals": True,
            "children": [idle_ratio],
        },
    ]
    head["flex"] = [1, 0, 0]
    return "C-11 通识选修卡图标随全满足切换、右侧合计满足时 success 着色"


def apply(document: dict) -> str:
    pages = _pages(document)
    summaries = [
        _patch_analysis_radius(pages),
        _patch_general_card(pages),
    ]
    return "；".join(summaries)
