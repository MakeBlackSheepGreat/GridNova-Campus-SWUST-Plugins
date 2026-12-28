#!/usr/bin/env python3
"""0.1.95 views patch: 全量按数据项编排、批次明细与成绩页跟随刷新。"""

from __future__ import annotations

GROUP_PAGES = ("auth", "credit")
GROUP_ID = "fullSync"
ENABLED_FIELD = "jwglxtEnabled"
LEGACY_FLOW_ID = "syncJwglxtFull"
DATASET_FLOW_IDS = (
    "syncJwglxtTimetable",
    "syncJwglxtExams",
    "syncJwglxtPlan",
    "syncJwglxtProfile",
    "syncJwglxtGrades",
)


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


def _dataset_entry(action: str, label: str) -> dict:
    return {
        "action": action,
        "sourceId": "jwglxt",
        "enabledField": ENABLED_FIELD,
        "label": label,
    }


def _split_page(page_id: str, page: dict) -> str:
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit(f"{page_id} 缺少 actions")
    source_sync = page.get("sourceSync")
    if not isinstance(source_sync, dict):
        raise SystemExit(f"{page_id} 缺少 sourceSync")
    group = source_sync.get(GROUP_ID)
    if not isinstance(group, list) or not group:
        raise SystemExit(f"{page_id} 缺少 sourceSync.{GROUP_ID}")
    if any(entry.get("action") == "syncJwglxtTimetable" for entry in group):
        raise SystemExit(f"{page_id}.sourceSync.{GROUP_ID} 已拆分，拒绝重复补丁")
    if actions.get("fullSync") not in (None, LEGACY_FLOW_ID):
        raise SystemExit(
            f"{page_id}.actions.fullSync 期望指向组动作，实际 {actions.get('fullSync')}"
        )

    dataset_entries = [
        _dataset_entry("syncJwglxtTimetable", "新教务课表"),
        _dataset_entry("syncJwglxtExams", "新教务考试"),
        _dataset_entry("syncJwglxtPlan", "新教务培养方案"),
        _dataset_entry("syncJwglxtProfile", "新教务·学籍"),
        _dataset_entry("syncJwglxtGrades", "新教务成绩"),
    ]
    other_sources = [
        entry for entry in group if entry.get("sourceId") != "jwglxt"
    ]
    if len(other_sources) != 2:
        raise SystemExit(
            f"{page_id}.sourceSync.{GROUP_ID} 期望保留实验教务与老教务两条，"
            f"实际 {len(other_sources)}"
        )

    source_sync[GROUP_ID] = [*dataset_entries, *other_sources]
    for action in DATASET_FLOW_IDS:
        actions[action] = action
    for key in [key for key, value in actions.items() if value == LEGACY_FLOW_ID]:
        del actions[key]

    return (
        f"{page_id}.sourceSync.{GROUP_ID} = 5 个新教务数据项"
        f" + {len(other_sources)} 个其它来源"
    )


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from _walk(value)


def _source_sheet(page: dict) -> str:
    """批次详情：源级显示宿主聚合状态，另加一段数据集明细分行。"""
    collections = [
        node
        for node in _walk(page.get("root"))
        if isinstance(node, dict)
        and node.get("type") == "collection"
        and node.get("bind") == "sourceSyncResults"
    ]
    if len(collections) != 1:
        raise SystemExit(f"auth 页应只有 1 个 sourceSyncResults 列表，实际 {len(collections)}")
    collection = collections[0]
    if collection.get("id") != "liveBatchSourceSyncList":
        raise SystemExit(
            f"sourceSyncResults 列表 id 变更：{collection.get('id')}"
        )
    item = collection.get("item")
    if not isinstance(item, dict):
        raise SystemExit("sourceSyncResults 列表缺少 item")
    children = item.get("children")
    if not isinstance(children, list):
        raise SystemExit("sourceSyncResults item 缺少 children")
    if any(child.get("type") == "badge" for child in children if isinstance(child, dict)):
        raise SystemExit("sourceSyncResults item 已含 badge，拒绝重复补丁")
    children.insert(
        1,
        {
            "type": "badge",
            "label": {"field": "label"},
            "tone": "neutral",
        },
    )
    collection["titleField"] = "sourceId"

    if any(
        node.get("bind") == "sourceSyncDatasetResults" for node in _walk(page.get("root"))
    ):
        raise SystemExit("auth 页已绑定 sourceSyncDatasetResults，拒绝重复补丁")
    dataset_collection = {
        "type": "collection",
        "bind": "sourceSyncDatasetResults",
        "id": "batchDatasetSyncList",
        "emptyText": "本次批次没有数据集明细；重新同步后可再次查看",
        "hideWhenEmpty": False,
        "titleField": "label",
        "item": {
            "type": "panel",
            "tone": "card",
            "radius": 12,
            "padding": 12,
            "gap": 6,
            "children": [
                {"type": "styledText", "value": "{{label}}", "style": "subtitle"},
                {
                    "type": "badge",
                    "label": {"field": "statusLabel"},
                    "toneField": "statusTone",
                },
                {
                    "type": "styledText",
                    "value": "{{summary}}",
                    "style": "caption",
                    "color": "muted",
                },
            ],
        },
        "itemBottomPadding": 8,
    }
    parent = _parent_of(page.get("root"), collection)
    if parent is None or not isinstance(parent.get("children"), list):
        raise SystemExit("找不到 sourceSyncResults 列表的父节点")
    siblings = parent["children"]
    siblings.insert(siblings.index(collection) + 1, dataset_collection)
    return "批次详情新增数据集明细列表"


def _parent_of(node: object, target: dict) -> dict | None:
    if isinstance(node, dict):
        children = node.get("children")
        if isinstance(children, list) and any(child is target for child in children):
            return node
        for value in node.values():
            found = _parent_of(value, target)
            if found is not None:
                return found
    elif isinstance(node, list):
        for value in node:
            found = _parent_of(value, target)
            if found is not None:
                return found
    return None


def _grade_follow_ups(page: dict) -> str:
    """成绩页下拉写回后先重算派生字段，再应用筛选。"""
    follow_ups = page.get("actionFollowUps")
    if not isinstance(follow_ups, dict):
        raise SystemExit("academics 缺少 actionFollowUps")
    current = follow_ups.get("gradesSync")
    if current == ["refresh", "setGradeFilters"]:
        raise SystemExit("academics.gradesSync 已完成跟随刷新，拒绝重复补丁")
    if current != ["setGradeFilters"]:
        raise SystemExit(f"academics.gradesSync 跟随动作变更：{current}")
    if page.get("actions", {}).get("refresh") != "refreshAcademics":
        raise SystemExit("academics.actions.refresh 应绑定 refreshAcademics")
    follow_ups["gradesSync"] = ["refresh", "setGradeFilters"]
    return "gradesSync→refresh→setGradeFilters"


def apply(views_document: dict) -> str:
    pages = _pages(views_document)
    light = _page(pages, "auth").get("sourceSync", {}).get("lightSync")
    if not isinstance(light, list) or len(light) != 2:
        raise SystemExit(f"auth.sourceSync.lightSync 应保持 2 条，实际 {light}")
    summaries = [
        _split_page(page_id, _page(pages, page_id)) for page_id in GROUP_PAGES
    ]
    summaries.append(_source_sheet(_page(pages, "auth")))
    summaries.append(_grade_follow_ups(_page(pages, "academics")))
    remaining = []
    for page_id, page in pages.items():
        actions = page.get("actions") if isinstance(page, dict) else None
        if isinstance(actions, dict) and LEGACY_FLOW_ID in actions.values():
            remaining.append(page_id)
    if remaining:
        raise SystemExit(f"仍有页面绑定已删除的 {LEGACY_FLOW_ID}：{remaining}")
    return "; ".join(summaries)
