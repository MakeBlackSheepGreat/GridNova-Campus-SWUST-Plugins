#!/usr/bin/env python3
"""0.1.105 views 补丁：S-06① 把校历同步插到全量同步组首位。

基准 v5.1.1 `sources/swust-jwglxt/jwglxt.dart:141-146` 在 `fetchAll(full)`
的最前面先读校历，拿到各学期真实开学日；v2 把校历拆成独立动作
`syncCalendarTerms`（流程已存在，日历页绑定），本轮把它挂进 `auth` 与
`credit` 两页的全量同步组首位，让全量同步的第一行就是校历。

条目形状抄同组既有 `syncJwglxtTimetable` 声明：同一个数据源 `jwglxt`、同
一个启用位 `jwglxtEnabled`，需要登录态的页面补 `needsLoginAction`。
"""

from __future__ import annotations

import copy

CALENDAR_ACTION = "syncCalendarTerms"
PAGES = ("auth", "credit")
LABEL = "新教务校历"
SOURCE_ID = "jwglxt"
ENABLED_FIELD = "jwglxtEnabled"


def apply(document: dict) -> str:
    pages = document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    touched = []
    for page_id in PAGES:
        page = pages.get(page_id)
        if not isinstance(page, dict):
            raise SystemExit("缺少页面 " + page_id)
        source_sync = page.get("sourceSync")
        if not isinstance(source_sync, dict):
            raise SystemExit("页面 " + page_id + " 缺少 sourceSync")
        full = source_sync.get("fullSync")
        if not isinstance(full, list) or not full:
            raise SystemExit("页面 " + page_id + " 缺少 fullSync 组")
        if any(
            isinstance(entry, dict) and entry.get("action") == CALENDAR_ACTION
            for entry in full
        ):
            raise SystemExit(
                page_id + " 的 fullSync 已含 " + CALENDAR_ACTION + "，拒绝重复补丁"
            )
        head = full[0]
        if not isinstance(head, dict) or head.get("enabledField") != ENABLED_FIELD:
            raise SystemExit(
                page_id + " 的 fullSync 首项不再是 " + ENABLED_FIELD + " 数据源"
            )
        entry = {
            "action": CALENDAR_ACTION,
            "sourceId": SOURCE_ID,
            "enabledField": ENABLED_FIELD,
            "label": LABEL,
        }
        if "needsLoginAction" in head:
            entry["needsLoginAction"] = head["needsLoginAction"]
        full.insert(0, copy.deepcopy(entry))
        touched.append(page_id + "(" + str(len(full)) + " 项)")
    return (
        "S-06① " + "/".join(touched) + " 的 fullSync 首位插入 "
        + CALENDAR_ACTION
        + "（" + LABEL + "）"
    )


if __name__ == "__main__":
    raise SystemExit("本文件由 build_v2_0_1_105.py 加载，不单独运行")
