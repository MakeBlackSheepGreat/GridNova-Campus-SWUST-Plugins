#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""0.1.111 views 补丁：把 0.1.110 收二级菜单时漏掉的内容原样补回。

0.1.110 把综合页改成二级菜单，顺带丢了四块内容：特色培养 / 校园班车 / 校园电话 /
校园服务四个分组整组消失，教务组里的「一站式服务大厅 / 校历 / 图书馆」与「官方统一
认证」4 行也没进任何新页。本补丁不改 0.1.110 现有的行卡形状，只做加法：

    hub.managedSections
      ├─ section(calendar, «校历与学业»)  3 行 → 5 行
      │    + 特色培养   → openInnovation（副标题沿用原分组内的创新实践班文案）
      │    + 校园与生活 → openCampusLife（新页）
      └─ section(jw,       «教务数据»)    1 行不变

    pages.hubCampusLife（新）  校园班车 2 张 sheet / 校园电话 4 行 tel /
                               校园服务 4 块内联说明，逐字段取自 0.1.109
    pages.hubJwServices        原 5 行不动，补回 3 个组标题 + 一站式服务大厅 /
                               校历 / 图书馆 / 官方统一认证 4 行与末尾说明

RESTORED 登记的都是 0.1.109 综合页的原样拷贝（`build_v2_0_1_111.py` 会重新从
0.1.109 抽一遍逐字段比对，字面不符即失败），本模块运行时不读其他版本目录，
`--check` 只依赖 0.1.110 就能复现。

综合页「管理综合页」的 items 从 6 个 id 收敛成实际存在的 2 个分节（`calendar`
校历与学业 / `jw` 教务数据）：id 必须与冻结的 `refreshHub`（flows.json）默认顺序
一致，`orderField` / `pinnedField` / `hiddenField` 三个字段名不动。

幂等：目标文档里已经出现 `pages.hubCampusLife` 时直接 SystemExit——
`tools/validate_v2_chain.py` 的幂等性检查把 SystemExit 当作「有重复应用守卫」。
"""

from __future__ import annotations

import copy

PAGE_ID = "hub"
SERVICES_PAGE = "hubJwServices"
SYSTEMS_PAGE = "hubJwSystems"
CAMPUS_PAGE = "hubCampusLife"

SECTION_STUDY = "calendar"
SECTION_JW = "jw"
CAMPUS_PAGE_TITLE = "校园与生活"
INNOVATION_LABEL = "特色培养"
CAMPUS_LABEL = "校园与生活"
INNOVATION_SUBTITLE = "2026 年创新实践班 · 25 个班 · 负责人、师资、培养模式"
CAMPUS_SUBTITLE = "班车时刻 · 常用电话 · 校园服务"

CARD_RADIUS = 13
CARD_PADDING = 12
ROW_GAP = 11
COLUMN_GAP = 3
LEAD_ICON_SIZE = 18
TAIL_ICON_SIZE = 16
PAGE_ROOT_GAP = 10

# 0.1.110 里教务服务页应有的行数（4 外链 + 1 原生查询），补回前先核对。
BASELINE_SERVICE_ROWS = 5

# 「管理综合页」收敛后的两项：id 与冻结的 refreshHub 默认顺序一致，只改 title。
MANAGE_ITEMS = [
    {"id": SECTION_STUDY, "label": "校历与学业"},
    {"id": SECTION_JW, "label": "教务数据"},
]

# 0.1.109 综合页里被 0.1.110 漏掉的节点：原样登记，字段一个不动。
# shuttle_panel / contacts_panel / facilities_panel 是整个内联卡片（含分隔线）；
# system_rows 是「常用教务与校园系统」卡里的后 3 行（一站式 / 校历 / 图书馆）；
# cas_row 是「官方统一认证」卡的唯一一行；headers / tail_note 是该分组的三个
# 小标题与末尾说明。
RESTORED = {
    "shuttle_panel": {
        "type": "panel",
        "tone": "surface",
        "radius": 14,
        "padding": 0,
        "gap": 0,
        "children": [
            {
                "type": "sheet",
                "variant": "row",
                "label": "青义校区（油库） → 西山校区（行政楼）",
                "subtitle": "首班 7:20 · 末班 16:00 · 共 7 班",
                "icon": "directionsBus",
                "trailingIcon": "expandMore",
                "maxLines": 2,
                "title": "青义校区（油库） → 西山校区（行政楼）",
                "children": [
                    {
                        "type": "chips",
                        "items": [
                            "7:20",
                            "8:00",
                            "9:20",
                            "10:00",
                            "12:00",
                            "13:20",
                            "16:00"
                        ],
                        "tone": "accent"
                    },
                    {
                        "type": "styledText",
                        "value": "法定节假日停运；如遇校内交通管制按保卫处路线运行",
                        "style": "small",
                        "color": "muted"
                    }
                ]
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "sheet",
                "variant": "row",
                "label": "西山校区（子云路） → 青义校区（油库）",
                "subtitle": "首班 7:20 · 末班 20:30 · 共 8 班",
                "icon": "directionsBus",
                "trailingIcon": "expandMore",
                "maxLines": 2,
                "title": "西山校区（子云路） → 青义校区（油库）",
                "children": [
                    {
                        "type": "chips",
                        "items": [
                            "7:20",
                            "8:00",
                            "9:20",
                            "10:00",
                            "12:00",
                            "13:20",
                            "17:50",
                            "20:30"
                        ],
                        "tone": "accent"
                    },
                    {
                        "type": "styledText",
                        "value": "7:20 / 8:00 / 13:20 三班从西山校区西门始发",
                        "style": "small",
                        "color": "muted"
                    }
                ]
            }
        ]
    },
    "contacts_panel": {
        "type": "panel",
        "tone": "surface",
        "radius": 14,
        "padding": 0,
        "gap": 0,
        "children": [
            {
                "type": "actionRow",
                "label": "校医院急诊",
                "subtitle": "校本部 24 小时",
                "icon": "localHospital",
                "iconTone": "danger",
                "trailingText": "0816-2419120",
                "trailingTone": "danger",
                "url": "tel:0816-2419120"
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "actionRow",
                "label": "西山校区医务室",
                "subtitle": "24 小时应诊",
                "icon": "localHospital",
                "iconTone": "danger",
                "trailingText": "0816-6332173",
                "trailingTone": "danger",
                "url": "tel:0816-6332173"
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "actionRow",
                "label": "校园卡服务",
                "subtitle": "运维 6089289",
                "icon": "call",
                "iconTone": "neutral",
                "trailingText": "0816-6089286",
                "trailingTone": "accent",
                "url": "tel:0816-6089286"
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "actionRow",
                "label": "网络与信息化处",
                "subtitle": "校园网 / 一卡通系统故障",
                "icon": "call",
                "iconTone": "neutral",
                "trailingText": "0816-6089289",
                "trailingTone": "accent",
                "url": "tel:0816-6089289"
            }
        ]
    },
    "facilities_panel": {
        "type": "panel",
        "tone": "surface",
        "radius": 14,
        "padding": 0,
        "gap": 0,
        "children": [
            {
                "type": "padding",
                "left": 16,
                "right": 16,
                "top": 12,
                "bottom": 12,
                "children": [
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "row",
                                "gap": 8,
                                "flex": [
                                    0,
                                    1
                                ],
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "图书馆",
                                        "style": "body"
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "7:30 – 22:00",
                                        "style": "small",
                                        "color": "accent",
                                        "maxLines": 2
                                    }
                                ],
                                "alignment": "center"
                            },
                            {
                                "type": "styledText",
                                "value": "每周五 17:30 关闭书库整理；本科生可借 5 册，借期 90 天",
                                "style": "tiny",
                                "color": "muted"
                            }
                        ]
                    }
                ]
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "padding",
                "left": 16,
                "right": 16,
                "top": 12,
                "bottom": 12,
                "children": [
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "row",
                                "gap": 8,
                                "flex": [
                                    0,
                                    1
                                ],
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "学生食堂",
                                        "style": "body"
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "7 个",
                                        "style": "small",
                                        "color": "accent",
                                        "maxLines": 2
                                    }
                                ],
                                "alignment": "center"
                            },
                            {
                                "type": "styledText",
                                "value": "西区 清芬苑 / 龙山苑 / 梧桐苑 / 西苑，中区 五洲苑，东区 科大苑 / 龙溪苑，西山 子云苑",
                                "style": "tiny",
                                "color": "muted"
                            }
                        ]
                    }
                ]
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "padding",
                "left": 16,
                "right": 16,
                "top": 12,
                "bottom": 12,
                "children": [
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "row",
                                "gap": 8,
                                "flex": [
                                    0,
                                    1
                                ],
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "游泳池",
                                        "style": "body"
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "工作日 18:00 – 19:30 · 周末 17:00 – 18:30",
                                        "style": "small",
                                        "color": "accent",
                                        "maxLines": 2
                                    }
                                ],
                                "alignment": "center"
                            },
                            {
                                "type": "styledText",
                                "value": "6/1–7/5 西区，7/6–9/30 东区；「西南科大场馆中心」购票",
                                "style": "tiny",
                                "color": "muted"
                            }
                        ]
                    }
                ]
            },
            {
                "type": "divider",
                "indent": 16,
                "endIndent": 16,
                "thickness": 0.5
            },
            {
                "type": "padding",
                "left": 16,
                "right": 16,
                "top": 12,
                "bottom": 12,
                "children": [
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "row",
                                "gap": 8,
                                "flex": [
                                    0,
                                    1
                                ],
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "师生综合服务大厅",
                                        "style": "body"
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "一窗受理 · 集成服务",
                                        "style": "small",
                                        "color": "accent",
                                        "maxLines": 2
                                    }
                                ],
                                "alignment": "center"
                            },
                            {
                                "type": "styledText",
                                "value": "2025 年 3 月启用，线上 100+ 服务走一站式大厅",
                                "style": "tiny",
                                "color": "muted"
                            }
                        ]
                    }
                ]
            }
        ]
    },
    "system_rows": [
        {
            "type": "actionRow",
            "label": "一站式服务大厅",
            "subtitle": "各类校内办事入口",
            "icon": "apps",
            "iconTone": "neutral",
            "badge": "需校园网 / aTrust",
            "badgeTone": "warning",
            "trailingIcon": "openInNew",
            "url": "https://soa.swust.edu.cn/",
            "target": "builtIn"
        },
        {
            "type": "actionRow",
            "label": "校历",
            "subtitle": "每学期的开学日与教学周安排",
            "icon": "eventNote",
            "iconTone": "neutral",
            "trailingIcon": "openInNew",
            "url": "https://www.swust.edu.cn/11130/list.htm",
            "target": "external"
        },
        {
            "type": "actionRow",
            "label": "图书馆",
            "subtitle": "借阅查询 · 电子资源",
            "icon": "menuBook",
            "iconTone": "neutral",
            "badge": "需校园网 / aTrust",
            "badgeTone": "warning",
            "trailingIcon": "openInNew",
            "url": "https://lib.swust.edu.cn/",
            "target": "external"
        }
    ],
    "cas_row": {
        "type": "actionRow",
        "label": "打开官方统一认证",
        "subtitle": "短信登录遇图形验证码 / 交互验证时手动完成；不读取或保存输入",
        "icon": "link",
        "iconTone": "accent",
        "badge": "需校园网 / aTrust",
        "badgeTone": "warning",
        "trailingIcon": "openInNew",
        "url": "https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin",
        "target": "builtIn"
    },
    "headers": [
        "新版教务（jw-base）",
        "常用教务与校园系统",
        "官方统一认证（内置浏览器兜底）"
    ],
    "tail_note": {
        "type": "styledText",
        "value": "该入口仅在系统内置浏览器中打开官方网页，由你手动填写；插件不会读取、保存或把其中的登录结果当作本插件已认证。",
        "style": "tiny",
        "color": "muted"
    }
}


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


def _page(document, page_id):
    pages, _hub_page = _hub(document)
    page = pages.get(page_id)
    if not isinstance(page, dict):
        raise SystemExit("views 缺少页面 " + page_id)
    return page


def find_managed_sections(document):
    _pages, hub = _hub(document)
    found = []
    _collect(hub.get("root"), found, "managedSections")
    if len(found) != 1:
        raise SystemExit(PAGE_ID + " 里 managedSections 应恰好 1 个，实际 " + str(len(found)))
    return found[0]


def _leading_manage(document):
    """综合页顶部的「管理综合页」节点（必须在首个子节点里）。"""
    _pages, hub = _hub(document)
    found = []
    _collect(hub.get("root"), found, "manage")
    if len(found) != 1:
        raise SystemExit("综合页 manage 应恰好 1 个，实际 " + str(len(found)))
    node = found[0]
    if (
        node.get("orderField") != "hubOrder"
        or node.get("pinnedField") != "hubPinned"
        or node.get("hiddenField") != "hubHidden"
    ):
        raise SystemExit("manage 的 orderField / pinnedField / hiddenField 不应改动")
    return node


def _route_row(label, subtitle, icon, tone, action):
    """一级菜单行：tap → panel(card) → row(icon + 标题/副标题 + chevron)，与 0.1.110 同形。"""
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
    """外链 / 电话行：同形状卡片包住原封不动的 actionRow（url / badge 原样保留）。"""
    if not isinstance(action_row, dict) or action_row.get("type") != "actionRow":
        raise SystemExit("_url_row 只接受 actionRow 节点")
    url = action_row.get("url")
    if not isinstance(url, str) or not url:
        raise SystemExit("外链行缺少 url：" + repr(action_row.get("label")))
    return {
        "type": "panel",
        "tone": "card",
        "radius": CARD_RADIUS,
        "padding": 0,
        "children": [action_row],
    }


def _section_header(text):
    """二级页里的小标题：沿用 0.1.109 分组内小标题的型号（styledText / subtitle）。"""
    return {"type": "styledText", "value": text, "style": "subtitle"}


def _new_page(title, rows, routes):
    return {
        "title": title,
        "routes": routes,
        "background": "surface",
        "titleSize": 19,
        "root": {"type": "column", "gap": PAGE_ROOT_GAP, "children": rows},
        "listPadding": {"left": 16, "top": 8, "right": 16, "bottom": 8, "bottomNav": True},
    }


def restored_nodes():
    """供构建脚本与 0.1.109 逐字段核对用的原样节点（深拷贝，调用方可随意改）。"""
    return copy.deepcopy(RESTORED)


def parity_exemptions():
    """本版唯一被合并的两段文案，及它们合并后的落点。

    0.1.109 的「特色培养」分组只有一行（标题「2026 年创新实践班」+ 副标题
    「25 个班 · 负责人、师资、培养模式」）。它现在是一级菜单行，标题必须叫
    「特色培养」，于是原标题与副标题合并进这一行的副标题；两段都以子串形式
    保留，验证器逐条核对，其他文案一律要求逐字相同。
    """
    return {
        "merged_into": INNOVATION_SUBTITLE,
        "fragments": ["2026 年创新实践班", "25 个班 · 负责人、师资、培养模式"],
    }


def apply(document):
    pages, hub = _hub(document)
    if CAMPUS_PAGE in pages:
        raise SystemExit("pages." + CAMPUS_PAGE + " 已存在，0.1.111 恢复补丁重复应用")

    routes = hub.get("routes")
    if not isinstance(routes, dict):
        raise SystemExit("hub 缺少 routes")
    if "openCampusLife" in routes:
        raise SystemExit("hub.routes 已含 openCampusLife，0.1.111 恢复补丁重复应用")
    for required in ("openCalendar", "openInnovation", "openJwPortal"):
        if required not in routes:
            raise SystemExit("hub.routes 缺少 " + required)

    managed = find_managed_sections(document)
    items = managed.get("items")
    if not isinstance(items, list) or len(items) != 2:
        raise SystemExit("0.1.110 的 managedSections 应恰好 2 个分组")
    if [item.get("id") for item in items] != [SECTION_STUDY, SECTION_JW]:
        raise SystemExit("分组 id 应为 calendar / jw：" + repr([item.get("id") for item in items]))
    study_rows = items[0].get("children")
    jw_rows = items[1].get("children")
    if not isinstance(study_rows, list) or len(study_rows) != 3:
        raise SystemExit("校历与学业应为 3 行，实际 " + str(len(study_rows)))
    if not isinstance(jw_rows, list) or len(jw_rows) != 1:
        raise SystemExit("教务数据应为 1 行，实际 " + str(len(jw_rows)))
    for node, action in zip(study_rows, ("openCalendar", "openJwServices", "openJwSystems")):
        if node.get("action") != action:
            raise SystemExit("校历与学业第 " + action + " 行顺序变了：" + repr(node.get("action")))
    if jw_rows[0].get("action") != "openJwPortal":
        raise SystemExit("教务数据唯一一行应指向 openJwPortal")

    services = _page(document, SERVICES_PAGE)
    service_children = services["root"]["children"]
    if len(service_children) != BASELINE_SERVICE_ROWS:
        raise SystemExit("hubJwServices 应为 5 行，实际 " + str(len(service_children)))
    if service_children[4].get("action") != "openJwPortal":
        raise SystemExit("hubJwServices 第 5 行应指向 openJwPortal")

    # 1. 综合页「校历与学业」补两行：特色培养（原分组内容）与校园与生活（新页）。
    study_rows.append(
        _route_row(INNOVATION_LABEL, INNOVATION_SUBTITLE, "autoAwesome", "accent", "openInnovation")
    )
    study_rows.append(
        _route_row(CAMPUS_LABEL, CAMPUS_SUBTITLE, "locationOn", "neutral", "openCampusLife")
    )

    # 2. 新页「校园与生活」：三个小标题 + 三块原样内容。
    pages[CAMPUS_PAGE] = _new_page(
        CAMPUS_PAGE_TITLE,
        [
            _section_header("校园班车"),
            copy.deepcopy(RESTORED["shuttle_panel"]),
            _section_header("校园电话"),
            copy.deepcopy(RESTORED["contacts_panel"]),
            _section_header("校园服务"),
            copy.deepcopy(RESTORED["facilities_panel"]),
        ],
        {"back": PAGE_ID},
    )

    # 3. 教务服务页：原 5 行不动，补回第二、三块（系统行 + 统一认证）与三个组标题。
    restored_system_rows = [_url_row(copy.deepcopy(row)) for row in RESTORED["system_rows"]]
    restored_cas_row = _url_row(copy.deepcopy(RESTORED["cas_row"]))
    if len(restored_system_rows) != 3:
        raise SystemExit("补回的系统行应为 3 行，实际 " + str(len(restored_system_rows)))
    rebuilt = [_section_header(RESTORED["headers"][0])]
    rebuilt.extend(service_children[:4])
    rebuilt.append(service_children[4])
    rebuilt.append(_section_header(RESTORED["headers"][1]))
    rebuilt.extend(restored_system_rows)
    rebuilt.append(_section_header(RESTORED["headers"][2]))
    rebuilt.append(restored_cas_row)
    rebuilt.append(copy.deepcopy(RESTORED["tail_note"]))
    services["root"]["children"] = rebuilt

    # 4. 「管理综合页」只列实际存在的分节：id 不动，标签换成新标题。
    manage = _leading_manage(document)
    manage["items"] = [dict(item) for item in MANAGE_ITEMS]

    # 5. 新页路由。
    routes["openCampusLife"] = CAMPUS_PAGE

    return (
        "hub：校历与学业 3 → 5 行（+特色培养 +校园与生活）；"
        + "新增 " + CAMPUS_PAGE + "（班车 2 张 sheet / 电话 4 行 / 服务 4 块）；"
        + SERVICES_PAGE + " 5 → 13 块（补回 3 个组标题 + 4 行 + 末尾说明）；"
        + "manage items 6 → 2；hub.routes += openCampusLife"
    )

