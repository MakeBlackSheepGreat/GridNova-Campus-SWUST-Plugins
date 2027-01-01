#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""0.1.110 views 补丁：综合页从长列表直铺改成二级菜单，并把行统一成设置页式行卡。

0.1.109 的 `pages.hub` 把分组连同行内卡片一起直铺在页面上：校历 1 行、教务服务 5 行、
「常用教务与校园系统」7 行、官方统一认证 1 行，外加特色培养 / 校园班车 / 校园电话 /
校园设施各自的内联卡片。本补丁把 managedSections 收成两个二级菜单分组：

    managedSections
      ├─ section(calendar, «校历与学业», eventNote)    → 3 行路由菜单
      └─ section(jw,       «教务数据»,   description)  → 1 行路由菜单

每个 section 内的一行是同一形状：`tap` → `panel tone:card / radius 13 / padding 12`
→ `row alignment:center`（`icon` + `column`（标题 + 副标题）+ 尾部 `chevronRight`）。
带 URL 的行必须走 `actionRow`：v2 里只有 actionRow / link 携带 url，而 link 不支持
badge，本版要求 badge 与 url 原样保留，所以这些行 = 同形状的 `panel tone:card /
radius 13` 包住原封不动的 `actionRow`（padding 交给 actionRow 自带的 16/13，卡片内
不再二次加 padding，避免双内边距）。

原行不重写、不重排：`_action_rows()` 从 0.1.109 的 hub 里把 actionRow 节点整块取出，
只换外层容器，`label / subtitle / icon / iconTone / badge / badgeTone / trailingIcon /
url / target` 一个字段都不动。新增两页 `hubJwServices`、`hubJwSystems`，各自
`routes.back` 指回 `hub`（照 `jwPortal` 的写法）。

section id 沿用 `calendar` / `jw`：managedSections 的排序与置顶 / 隐藏靠 `hubOrder`
`hubPinned` `hubHidden` 里的 id 匹配，而 `refreshHub`（flows.json，本版冻结）的默认
顺序仍是 `calendar,jw,innovation,...`；换成新 id 会让首屏顺序变成「教务数据」在前，
并丢掉用户已保存的隐藏 / 置顶选择。

幂等：目标文档里已经出现 `pages.hubJwServices` 时直接 SystemExit——
`tools/validate_v2_chain.py` 的幂等性检查把 SystemExit 当作「有重复应用守卫」。
"""

from __future__ import annotations

import copy

PAGE_ID = "hub"
SERVICES_PAGE = "hubJwServices"
SYSTEMS_PAGE = "hubJwSystems"
JW_PORTAL_PAGE = "jwPortal"

SECTION_STUDY = "calendar"
SECTION_JW = "jw"
SECTION_STUDY_TITLE = "校历与学业"
SECTION_JW_TITLE = "教务数据"
SECTION_STUDY_ICON = "eventNote"
SECTION_JW_ICON = "description"

SERVICES_PAGE_TITLE = "教务服务"
SYSTEMS_PAGE_TITLE = "常用教务系统"
SERVICES_MENU_SUBTITLE = "培养方案 · 成绩 · 选课 · 教学评价"
SYSTEMS_MENU_SUBTITLE = "新教务 / 老教务 / 实验教务"

CARD_RADIUS = 13
CARD_PADDING = 12
ROW_GAP = 11
COLUMN_GAP = 3
LEAD_ICON_SIZE = 18
TAIL_ICON_SIZE = 16
PAGE_ROOT_GAP = 10

BASELINE_SECTION_IDS = ("calendar", "jw", "innovation", "shuttle", "contacts", "facilities")
BASELINE_ROW_COUNTS = {"calendar": 1, "services": 5, "systems": 6, "cas": 1}


def _collect(node, out, kind):
    """按出现顺序收集指定 type 的节点（root 里可能有嵌套）。"""
    if isinstance(node, dict):
        if node.get("type") == kind:
            out.append(node)
        for value in node.values():
            _collect(value, out, kind)
    elif isinstance(node, list):
        for value in node:
            _collect(value, out, kind)


def _hub(document):
    if not isinstance(document, dict):
        raise SystemExit("views 文档顶层不是对象")
    pages = document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    hub = pages.get(PAGE_ID)
    if not isinstance(hub, dict):
        raise SystemExit("views 缺少页面 " + PAGE_ID)
    return pages, hub


def find_managed_sections(document):
    _pages, hub = _hub(document)
    found = []
    _collect(hub.get("root"), found, "managedSections")
    if len(found) != 1:
        raise SystemExit(PAGE_ID + " 里 managedSections 应恰好 1 个，实际 " + str(len(found)))
    return found[0]


def _action_rows(node):
    found = []
    _collect(node, found, "actionRow")
    return found


def _route_row(label, subtitle, icon, tone, action):
    """一级菜单行：tap → panel(card) → row(icon + 标题/副标题 + chevron)。"""
    return {
        "type": "tap",
        "action": action,
        "radius": CARD_RADIUS,
        "children": [
            {
                "type": "panel",
                "tone": "card",
                "radius": CARD_RADIUS,
                "padding": CARD_PADDING,
                "gap": 0,
                "children": [
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": ROW_GAP,
                        "flex": [0, 1, 0],
                        "children": [
                            {"type": "icon", "name": icon, "size": LEAD_ICON_SIZE, "tone": tone},
                            {
                                "type": "column",
                                "gap": COLUMN_GAP,
                                "children": [
                                    {"type": "styledText", "value": label, "style": "body"},
                                    {
                                        "type": "styledText",
                                        "value": subtitle,
                                        "style": "tiny",
                                        "color": "muted",
                                        "maxLines": 2,
                                    },
                                ],
                            },
                            {
                                "type": "icon",
                                "name": "chevronRight",
                                "size": TAIL_ICON_SIZE,
                                "tone": "muted",
                            },
                        ],
                    }
                ],
            }
        ],
    }


def _url_row(action_row):
    """外链行：同形状卡片包住原封不动的 actionRow（url / badge 原样保留）。"""
    if not isinstance(action_row, dict) or action_row.get("type") != "actionRow":
        raise SystemExit("_url_row 只接受 actionRow 节点")
    url = action_row.get("url")
    if not isinstance(url, str) or not url.startswith("http"):
        raise SystemExit("外链行缺少 http(s) url：" + repr(action_row.get("label")))
    return {
        "type": "panel",
        "tone": "card",
        "radius": CARD_RADIUS,
        "padding": 0,
        "children": [action_row],
    }


def _row_subtitle(action_row):
    subtitle = action_row.get("subtitle")
    if not isinstance(subtitle, str) or not subtitle:
        raise SystemExit("基线行缺少 subtitle：" + repr(action_row.get("label")))
    return subtitle


def _new_page(title, rows, routes):
    return {
        "title": title,
        "routes": routes,
        "background": "surface",
        "titleSize": 19,
        "root": {"type": "column", "gap": PAGE_ROOT_GAP, "children": rows},
        "listPadding": {"left": 16, "top": 8, "right": 16, "bottom": 8, "bottomNav": True},
    }


def _baseline(document):
    """从 0.1.109 的 hub 里取出要搬动的 actionRow 与要移出页面的节点。"""
    managed = find_managed_sections(document)
    items = managed.get("items")
    if not isinstance(items, list):
        raise SystemExit("managedSections.items 不是数组")
    ids = tuple(item.get("id") for item in items)
    if ids != BASELINE_SECTION_IDS:
        raise SystemExit("managedSections 分组顺序变了：" + repr(ids))
    by_id = {item["id"]: item for item in items}

    calendar_rows = _action_rows(by_id["calendar"].get("children"))
    if len(calendar_rows) != BASELINE_ROW_COUNTS["calendar"]:
        raise SystemExit("校历分组行数应为 1，实际 " + str(len(calendar_rows)))

    jw_children = by_id["jw"].get("children") or []
    jw_panels = [
        node
        for node in jw_children
        if isinstance(node, dict) and node.get("type") == "panel"
    ]
    if len(jw_panels) != 3:
        raise SystemExit("jw 分组应有 3 张内联卡（教务服务 / 常用系统 / 统一认证），实际 " + str(len(jw_panels)))
    services_rows = _action_rows(jw_panels[0].get("children"))
    systems_rows = _action_rows(jw_panels[1].get("children"))
    cas_rows = _action_rows(jw_panels[2].get("children"))
    if len(services_rows) != BASELINE_ROW_COUNTS["services"]:
        raise SystemExit("教务服务应为 5 行，实际 " + str(len(services_rows)))
    if len(systems_rows) != BASELINE_ROW_COUNTS["systems"]:
        raise SystemExit("常用教务与校园系统应为 6 行，实际 " + str(len(systems_rows)))
    if len(cas_rows) != BASELINE_ROW_COUNTS["cas"]:
        raise SystemExit("官方统一认证应为 1 行，实际 " + str(len(cas_rows)))

    parked_sections = [
        copy.deepcopy(by_id[key]) for key in ("innovation", "shuttle", "contacts", "facilities")
    ]
    return {
        "calendar_rows": calendar_rows,
        "services_rows": services_rows,
        "systems_rows": systems_rows,
        "cas_rows": cas_rows,
        "parked_sections": parked_sections,
    }


def parked_summary():
    """本版从综合页移出、且没有进任何新页的节点清单（供构建脚本打印与断言）。"""
    return {
        "sections": ["innovation", "shuttle", "contacts", "facilities"],
        "section_labels": ["特色培养", "校园班车", "校园电话", "校园设施"],
        "extra_system_labels": ["一站式服务大厅", "校历", "图书馆"],
        "extra_system_urls": [
            "https://soa.swust.edu.cn/",
            "https://www.swust.edu.cn/11130/list.htm",
            "https://lib.swust.edu.cn/",
        ],
        "cas_label": "打开官方统一认证",
        "cas_url": "https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin",
    }


def apply(document):
    pages, hub = _hub(document)
    if SERVICES_PAGE in pages or SYSTEMS_PAGE in pages:
        raise SystemExit("pages." + SERVICES_PAGE + " 已存在，0.1.110 综合页二级菜单补丁重复应用")

    root = hub.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit("hub.root 应为 column")
    children = root.get("children")
    if not isinstance(children, list) or len(children) != 4:
        raise SystemExit("hub.root 应有 4 个子节点（管理入口 / 入口说明 / 分组 / 页脚说明）")
    if not isinstance(children[2], dict) or children[2].get("type") != "managedSections":
        raise SystemExit("hub.root.children[2] 应为 managedSections")

    routes = hub.get("routes")
    if not isinstance(routes, dict):
        raise SystemExit("hub 缺少 routes")
    for required in ("openCalendar", "openJwPortal"):
        if required not in routes:
            raise SystemExit("hub.routes 缺少 " + required)
    if "openJwServices" in routes or "openJwSystems" in routes:
        raise SystemExit("hub.routes 已含 openJwServices / openJwSystems，补丁重复应用")

    base = _baseline(document)
    services_rows = base["services_rows"]
    calendar_row = base["calendar_rows"][0]
    portal_row = services_rows[4]
    if portal_row.get("action") != "openJwPortal":
        raise SystemExit("教务服务第 5 行应已指向 openJwPortal，实际 " + repr(portal_row.get("action")))

    calendar_menu = _route_row(
        calendar_row["label"],
        _row_subtitle(calendar_row),
        calendar_row.get("icon", "eventNote"),
        calendar_row.get("iconTone", "accent"),
        "openCalendar",
    )
    services_menu = _route_row(
        SERVICES_PAGE_TITLE,
        SERVICES_MENU_SUBTITLE,
        "school",
        "accent",
        "openJwServices",
    )
    systems_menu = _route_row(
        SYSTEMS_PAGE_TITLE,
        SYSTEMS_MENU_SUBTITLE,
        "apps",
        "neutral",
        "openJwSystems",
    )
    portal_menu = _route_row(
        portal_row["label"],
        _row_subtitle(portal_row),
        portal_row.get("icon", "search"),
        portal_row.get("iconTone", "accent"),
        "openJwPortal",
    )

    services_page_rows = [_url_row(row) for row in services_rows[:4]] + [portal_menu]
    systems_page_rows = [_url_row(row) for row in base["systems_rows"][:3]]

    managed = children[2]
    managed["items"] = [
        {
            "id": SECTION_STUDY,
            "title": SECTION_STUDY_TITLE,
            "icon": SECTION_STUDY_ICON,
            "children": [calendar_menu, services_menu, systems_menu],
        },
        {
            "id": SECTION_JW,
            "title": SECTION_JW_TITLE,
            "icon": SECTION_JW_ICON,
            "children": [portal_menu],
        },
    ]

    routes["openJwServices"] = SERVICES_PAGE
    routes["openJwSystems"] = SYSTEMS_PAGE

    pages[SERVICES_PAGE] = _new_page(
        SERVICES_PAGE_TITLE,
        services_page_rows,
        {"back": PAGE_ID, "openJwPortal": JW_PORTAL_PAGE},
    )
    pages[SYSTEMS_PAGE] = _new_page(
        SYSTEMS_PAGE_TITLE,
        systems_page_rows,
        {"back": PAGE_ID},
    )

    return (
        "hub.managedSections：6 分组 → 2 分组（3 + 1 行路由菜单）；"
        + "新增 " + SERVICES_PAGE + "（5 行）与 " + SYSTEMS_PAGE + "（3 行）；"
        + "hub.routes += openJwServices/openJwSystems"
    )

