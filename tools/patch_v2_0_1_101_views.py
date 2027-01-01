#!/usr/bin/env python3
"""0.1.101 views 补丁：A-15 / E-09 / L-06 / S-22（由 0.1.100 冻结基线派生）。

四组独立补丁，每组都带重复应用守卫（已打过就拒跑，不做叠加）：

1. A-15「关于登录」卡正文换回 v5.1.1 基准原文（`lib/ui/sources_page.dart` 的
   两段说明）。会话现在确实落盘在应用隔离存储里并在恢复前复核，这段原文不再
   与实现冲突。
2. E-09 考试列表内边距：基准是 `pagePadding / 8 / pagePadding / bottomPad`，
   `bottomPad` 即底栏避让本身。页面级 `listPadding.bottomNav=true` 已经把
   `bottomNavPadding` 算进去（`declarative_page.dart` 的 `bottomPadding`），
   这里多写的 `bottom: 8` 就是基准之外多出来的那 8。
3. L-06 学期行图标：基准「当前学期 accent、其余 textSecondary」。宿主 `icon`
   节点只支持静态 `tone`（没有 `toneField`），所以用两个 `when` 分支表达同
   一行内的两色，避免为此新增宿主能力。
4. S-22 实验教务源卡显示 `detectAexpSite` 的结果：三态中性文案（已识别 / 需重新
   登录 / 当前离线），基准原句暂缺，待补齐后替换。`detectAexpSite` 挂到启用
   开关的 follow-up 上——基准里站点识别是适配器内部动作，没有独立按钮。
"""

from __future__ import annotations

ABOUT_LOGIN_BODY = (
    "学校的教务系统、实验系统、一站式大厅都用同一套统一身份认证，"
    "没有各自的账号密码。\n\n"
    "登录一次后得到的会话会加密保存在本机，短时间内访问任何校内系统都不必重复验证。"
    "会话过期时（通常数小时到数天），重新验证一次手机号即可。"
)
ABOUT_LOGIN_TITLE = "关于登录"
TERM_ICON_NAME = "eventNote"
TERM_ICON_SIZE = 17
SITE_DETECT_ROW = [
    ("detected", "站点识别 · 已识别", "success"),
    ("needsLogin", "站点识别 · 需重新登录", "warning"),
    ("offline", "站点识别 · 当前离线", "neutral"),
]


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


def _by_type(node: dict, node_type: str) -> list:
    hits: list = []

    def visit(item: dict) -> None:
        if item.get("type") == node_type:
            hits.append(item)

    _walk(node, visit)
    return hits


def _patch_about_login(pages: dict) -> str:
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
        if ABOUT_LOGIN_TITLE not in _texts(head):
            return
        hits.append(node)

    _walk(pages, visit)
    if len(hits) != 1:
        raise SystemExit(f"A-15 关于登录卡应唯一，实际命中 {len(hits)} 处")
    panel = hits[0]
    body = panel["children"][1]
    if not isinstance(body, dict) or body.get("type") != "styledText":
        raise SystemExit("A-15 关于登录卡正文节点形状变化")
    if body.get("value") == ABOUT_LOGIN_BODY:
        raise SystemExit("A-15 正文已是基准原文，拒绝重复补丁")
    body["value"] = ABOUT_LOGIN_BODY
    return "A-15 关于登录卡正文回 5.1.1 基准原文"


def _patch_academics_padding(pages: dict) -> str:
    page = pages.get("academics")
    if not isinstance(page, dict):
        raise SystemExit("缺少 academics 页面")
    padding = page.get("listPadding")
    if not isinstance(padding, dict):
        raise SystemExit("academics 缺少 listPadding")
    if padding.get("bottom") != 8:
        raise SystemExit(f"E-09 预期 bottom=8，实际 {padding.get('bottom')}（已打过补丁？）")
    padding["bottom"] = 0
    return "E-09 考试列表底部去掉多出的 8（bottomNav 已含底栏避让）"


def _patch_term_icon(pages: dict) -> str:
    calendar = pages.get("calendar")
    if not isinstance(calendar, dict):
        raise SystemExit("缺少 calendar 页面")
    lists = [
        node
        for node in _by_type(calendar, "collection")
        if node.get("bind") == "termEntries"
    ]
    if len(lists) != 1:
        raise SystemExit(f"L-06 学期集合应唯一，实际 {len(lists)} 处")
    item = lists[0].get("item")
    if not isinstance(item, dict):
        raise SystemExit("L-06 学期集合缺少 item")
    panels = _children(item)
    if len(panels) != 1 or not isinstance(panels[0], dict):
        raise SystemExit("L-06 学期行结构变化")
    rows = _children(panels[0])
    if len(rows) != 1 or not isinstance(rows[0], dict) or rows[0].get("type") != "row":
        raise SystemExit("L-06 学期行缺少 row")
    row = rows[0]
    kids = _children(row)
    if not kids or not isinstance(kids[0], dict) or kids[0].get("type") != "icon":
        raise SystemExit("L-06 学期行首个子节点不再是 icon（已打过补丁？）")
    icon = kids[0]
    if icon.get("tone") != "neutral" or icon.get("name") != TERM_ICON_NAME:
        raise SystemExit("L-06 学期行图标形状变化")
    name = icon["name"]
    size = icon.get("size", TERM_ICON_SIZE)
    row["children"][0:1] = [
        {
            "type": "when",
            "var": "tagText",
            "varEquals": "当前",
            "children": [{"type": "icon", "name": name, "size": size, "tone": "accent"}],
        },
        {
            "type": "when",
            "var": "tagText",
            "varNotEquals": "当前",
            "children": [{"type": "icon", "name": name, "size": size, "tone": "neutral"}],
        },
    ]
    row["flex"] = [0, 0, 1, 0]
    return "L-06 学期行图标：当前学期 accent、其余 neutral"


def _patch_aexp_site_row(pages: dict) -> str:
    auth = pages.get("auth")
    if not isinstance(auth, dict):
        raise SystemExit("缺少 auth 页面")
    actions = auth.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit("auth 缺少 actions")
    if "detectAexpSite" in actions:
        raise SystemExit("S-22 detectAexpSite 已绑定动作，拒绝重复补丁")
    actions["detectAexpSite"] = "detectAexpSite"
    follow_ups = auth.get("actionFollowUps")
    if follow_ups is None:
        follow_ups = {}
        auth["actionFollowUps"] = follow_ups
    if not isinstance(follow_ups, dict):
        raise SystemExit("auth.actionFollowUps 形状变化")
    follow_ups["toggleAexp"] = ["detectAexpSite"]
    panels = [
        node
        for node in _by_type(auth, "switchRow")
        if node.get("label") == "实验教务系统"
    ]
    if len(panels) != 1:
        raise SystemExit(f"S-22 实验教务源卡应唯一，实际 {len(panels)} 处")
    switch = panels[0]
    parents = [
        node
        for node in _by_type(auth, "panel")
        if any(child is switch for child in _children(node))
    ]
    if len(parents) != 1:
        raise SystemExit("S-22 实验教务源卡缺少唯一容器")
    container = parents[0]
    kids = _children(container)
    at = kids.index(switch) + 1
    if any(
        isinstance(child, dict)
        and child.get("var") == "aexpSiteDetectState"
        for child in kids
    ):
        raise SystemExit("S-22 源卡已含站点识别行，拒绝重复补丁")
    inserted = [
        {
            "type": "when",
            "var": "aexpSiteDetectState",
            "varEquals": state,
            "children": [{"type": "badge", "label": label, "tone": tone}],
        }
        for state, label, tone in SITE_DETECT_ROW
    ]
    for offset, node in enumerate(inserted):
        kids.insert(at + offset, node)
    return "S-22 实验教务源卡显示站点识别三态并在启用开关后自动探测"


def apply(document: dict) -> str:
    pages = _pages(document)
    summaries = [
        _patch_about_login(pages),
        _patch_academics_padding(pages),
        _patch_term_icon(pages),
        _patch_aexp_site_row(pages),
    ]
    return "；".join(summaries)
