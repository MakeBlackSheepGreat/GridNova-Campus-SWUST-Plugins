#!/usr/bin/env python3
"""0.1.93 views patch: 成绩页下拉触发显式成绩同步。

只改 `pages.academics`：

1. 新增 `sourceSync.gradesSync`，单源映射 `jwglxt`，动作绑定新的
   `syncJwglxtGrades`，启用字段沿用数据源开关 `jwglxtEnabled`。
2. `pullRefreshAction` 从本地重算的 `refresh` 改为 `gradesSync`，下拉走
   `sourceSync` 组编排（用户主动触发，直接 dryRun → 事务写回，不新增确认弹窗）。
3. `actionFollowUps` 补 `gradesSync → setGradeFilters`，与既有 `refresh`
   的跟随口径一致。

组内动作 `syncJwglxtGrades` 只经 `sourceSync` 引用，不额外登记进 `actions`：
宿主此前只把「清单贡献流程 + 各页面 actions 值」注册为可执行流程，`sourceSync`
引用会被漏掉；该宿主缺陷由宿主侧修复，插件侧不再补 `actions` 兜底，否则验证器
无法区分「sourceSync 接线真的生效」与「actions 兜底掩盖」。页面上也不新增按钮。

`onLoad`/`onTick` 保持 `refresh`（本地重算），不改为网络同步：进页面和 60 秒
轮询继续只读本地快照。其余页面与节点保持 `.92` 内容。
"""

from __future__ import annotations

PAGE_ID = "academics"
GROUP_ID = "gradesSync"
FLOW_ID = "syncJwglxtGrades"


def _page(views_document: dict) -> dict:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    page = pages.get(PAGE_ID)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {PAGE_ID}")
    return page


def apply(views_document: dict) -> str:
    page = _page(views_document)
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit(f"{PAGE_ID} 缺少 actions")
    if "setGradeFilters" not in actions:
        raise SystemExit(f"{PAGE_ID} 缺少 setGradeFilters 绑定")
    if page.get("onLoad") != "refresh" or page.get("onTick") != "refresh":
        raise SystemExit(f"{PAGE_ID} onLoad/onTick 应保持 refresh")
    if GROUP_ID in page.get("sourceSync", {}):
        raise SystemExit(f"{PAGE_ID} 已声明 sourceSync.{GROUP_ID}，拒绝重复补丁")
    if page.get("pullRefreshAction") != "refresh":
        raise SystemExit(
            f"{PAGE_ID} pullRefreshAction 期望 refresh，实际 "
            f"{page.get('pullRefreshAction')}"
        )

    page["pullRefreshAction"] = GROUP_ID
    page["sourceSync"] = {
        GROUP_ID: [
            {
                "action": FLOW_ID,
                "sourceId": "jwglxt",
                "enabledField": "jwglxtEnabled",
                "label": "新教务",
            }
        ]
    }
    follow_ups = page.get("actionFollowUps")
    if not isinstance(follow_ups, dict):
        raise SystemExit(f"{PAGE_ID} 缺少 actionFollowUps")
    if follow_ups.get("refresh") != ["setGradeFilters"]:
        raise SystemExit(f"{PAGE_ID} actionFollowUps.refresh 与预期不符")
    follow_ups[GROUP_ID] = ["setGradeFilters"]
    return (
        f"{PAGE_ID}: pullRefreshAction=refresh → {GROUP_ID}，"
        f"sourceSync.{GROUP_ID} 单源 jwglxt → {FLOW_ID}，跟随 setGradeFilters"
    )
