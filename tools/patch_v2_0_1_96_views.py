#!/usr/bin/env python3
"""0.1.96 views patch：成绩明细门数副标题、最近一场考试主色底、综合页校历/图书馆入口与分组标签。

四条缺口各自独立、带重复应用守卫：G-47（views.json 成绩明细 collapsible 副标题）、
E-12（本场考试面板补 tone primary）、H-27（calendar 分组标签按基准改名）、
H-28（常用教务与校园系统面板补「校历」「图书馆」两条外部浏览器入口）。
"""

from __future__ import annotations

GRADE_COUNT_OLD = "{{gradeDetailCountText}}"
GRADE_COUNT_NEW = "共 {{filteredCount}} 门"
NEXT_EXAM_LABEL = "最近一场考试"
CALENDAR_LABEL_OLD = "学习"
CALENDAR_LABEL_NEW = "学习与教务入口"
COMMON_SYSTEMS_TITLE = "常用教务与校园系统"
CALENDAR_URL = "https://www.swust.edu.cn/11130/list.htm"
LIBRARY_URL = "https://lib.swust.edu.cn/"


def _pages(views_document: dict) -> dict:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    return pages


def _page(pages: dict, page_id: str) -> dict:
    page = pages.get(page_id)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {page_id}")
    return page


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from _walk(value)


def _has_text(node: object, text: str) -> bool:
    return any(
        isinstance(child, dict)
        and child.get("type") == "styledText"
        and child.get("value") == text
        for child in _walk(node)
    )


def _grade_detail_count(pages: dict) -> str:
    """G-47：副标题回到宿主已注入的 filteredCount。"""
    matches = [
        node
        for node in _walk(_page(pages, "academics"))
        if node.get("type") == "collapsible"
        and node.get("subtitle") == GRADE_COUNT_OLD
    ]
    if not matches:
        already = [
            node
            for node in _walk(_page(pages, "academics"))
            if node.get("type") == "collapsible"
            and node.get("subtitle") == GRADE_COUNT_NEW
        ]
        if already:
            raise SystemExit("成绩明细副标题已修正，拒绝重复补丁")
        raise SystemExit("未找到绑定 gradeDetailCountText 的成绩明细 collapsible")
    if len(matches) != 1:
        raise SystemExit(f"成绩明细 collapsible 应唯一，实际 {len(matches)}")
    collapsible = matches[0]
    if collapsible.get("countFrom") != "gradesList":
        raise SystemExit(
            f"成绩明细 collapsible countFrom 变更：{collapsible.get('countFrom')}"
        )
    collapsible["subtitle"] = GRADE_COUNT_NEW
    return f"成绩明细副标题 {GRADE_COUNT_OLD} -> {GRADE_COUNT_NEW}"


def _next_exam_tone(pages: dict) -> str:
    """E-12：最近一场考试面板补 tone primary（宿主 primary 分支即 primaryContainer）。"""
    candidates = [
        node
        for node in _walk(_page(pages, "academics"))
        if node.get("type") == "panel"
        and isinstance(node.get("children"), list)
        and any(
            isinstance(child, dict)
            and child.get("type") == "row"
            and _has_text(child, NEXT_EXAM_LABEL)
            for child in node["children"]
        )
    ]
    if not candidates:
        raise SystemExit(f"未找到直接承载「{NEXT_EXAM_LABEL}」的面板")
    if len(candidates) != 1:
        raise SystemExit(f"最近一场考试面板应唯一，实际 {len(candidates)}")
    panel = candidates[0]
    if panel.get("tone") == "primary":
        # 0.1.95 制品里 tone 写在 children 之后（views.json:1406），验收文档只读了
        # 对象头两行就判成「无 tone」；此处按现役制品复核并保持原状，记录事实。
        return (
            "最近一场考试面板 tone 已是 primary（E-12 判定过期，制品本已具备）"
        )
    if "tone" in panel:
        raise SystemExit(f"最近一场考试面板 tone 已被占用：{panel.get('tone')}")
    rebuilt = {"type": "panel", "tone": "primary"}
    rebuilt.update({key: value for key, value in panel.items() if key not in ("type", "tone")})
    panel.clear()
    panel.update(rebuilt)
    return "最近一场考试面板 tone <缺省 surface> -> primary"


def _managed_sections(page: dict) -> dict:
    sections = [
        node for node in _walk(page.get("root")) if node.get("type") == "managedSections"
    ]
    if len(sections) != 1:
        raise SystemExit(f"hub 页应只有 1 个 managedSections，实际 {len(sections)}")
    return sections[0]


def _manage_node(page: dict) -> dict:
    manages = [node for node in _walk(page.get("root")) if node.get("type") == "manage"]
    if len(manages) != 1:
        raise SystemExit(f"hub 页应只有 1 个 manage 节点，实际 {len(manages)}")
    return manages[0]


def _section_entry(sections: dict, section_id: str) -> dict:
    for entry in sections.get("items") or []:
        if isinstance(entry, dict) and entry.get("id") == section_id:
            return entry
    raise SystemExit(f"managedSections 缺少分组 {section_id}")


def _calendar_label(pages: dict) -> str:
    """H-27：manage 项文案与分组标题同步改成基准的「学习与教务入口」。"""
    hub = _page(pages, "hub")
    manage = _manage_node(hub)
    sections = _managed_sections(hub)
    manage_item = None
    for item in manage.get("items") or []:
        if isinstance(item, dict) and item.get("id") == "calendar":
            manage_item = item
            break
    if manage_item is None:
        raise SystemExit("manage.items 缺少 calendar")
    section = _section_entry(sections, "calendar")
    manage_label = manage_item.get("label")
    section_title = section.get("title")
    if manage_label == CALENDAR_LABEL_NEW and section_title == CALENDAR_LABEL_NEW:
        raise SystemExit("calendar 分组标签已改名，拒绝重复补丁")
    if manage_label != CALENDAR_LABEL_OLD or section_title != CALENDAR_LABEL_OLD:
        raise SystemExit(
            "calendar 分组标签现状既非旧值也非新值："
            f"manage={manage_label!r} section={section_title!r}"
        )
    manage_item["label"] = CALENDAR_LABEL_NEW
    section["title"] = CALENDAR_LABEL_NEW
    return f"calendar 分组标签 {CALENDAR_LABEL_OLD} -> {CALENDAR_LABEL_NEW}（manage 与分组标题同步）"


def _divider() -> dict:
    return {"type": "divider", "indent": 16, "endIndent": 16, "thickness": 0.5}


def _campus_link_rows(pages: dict) -> str:
    """H-28：常用教务与校园系统面板补「校历」「图书馆」，target 与基准一致走外部浏览器。"""
    jw = _section_entry(_managed_sections(_page(pages, "hub")), "jw")
    children = jw.get("children")
    if not isinstance(children, list):
        raise SystemExit("hub jw 分组缺少 children")
    panel_index = None
    for index, node in enumerate(children):
        if isinstance(node, dict) and node.get("type") == "styledText":
            if node.get("value") == COMMON_SYSTEMS_TITLE:
                panel_index = index + 1
                break
    if panel_index is None or panel_index >= len(children):
        raise SystemExit(f"hub jw 分组缺少「{COMMON_SYSTEMS_TITLE}」面板")
    panel = children[panel_index]
    if not isinstance(panel, dict) or panel.get("type") != "panel":
        raise SystemExit("常用教务与校园系统标题后不是 panel")
    rows = panel.get("children")
    if not isinstance(rows, list) or not rows:
        raise SystemExit("常用教务与校园系统面板缺少子节点")
    urls = [node.get("url") for node in rows if isinstance(node, dict)]
    if CALENDAR_URL in urls or LIBRARY_URL in urls:
        raise SystemExit("校历/图书馆入口已存在，拒绝重复补丁")
    panel["children"] = [
        *rows,
        _divider(),
        {
            "type": "actionRow",
            "label": "校历",
            "subtitle": "每学期的开学日与教学周安排",
            "icon": "eventNote",
            "iconTone": "neutral",
            "trailingIcon": "openInNew",
            "url": CALENDAR_URL,
            "target": "external",
        },
        _divider(),
        {
            "type": "actionRow",
            "label": "图书馆",
            "subtitle": "借阅查询 · 电子资源",
            "icon": "menuBook",
            "iconTone": "neutral",
            "badge": "需校园网 / aTrust",
            "badgeTone": "warning",
            "trailingIcon": "openInNew",
            "url": LIBRARY_URL,
            "target": "external",
        },
    ]
    return "常用教务与校园系统面板末尾补「校历」「图书馆」两条 actionRow（target external）"


def apply(views_document: dict) -> str:
    pages = _pages(views_document)
    summaries = [
        _grade_detail_count(pages),
        _next_exam_tone(pages),
        _calendar_label(pages),
        _campus_link_rows(pages),
    ]
    return "; ".join(summaries)


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_96.py 调用")
