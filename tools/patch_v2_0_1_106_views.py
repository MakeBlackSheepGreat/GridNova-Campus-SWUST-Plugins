#!/usr/bin/env python3
"""0.1.106 views 补丁：把校历同步从全量同步组**首位**搬到**组尾**。

0.1.105 把 `syncCalendarTerms` 插到 `auth` / `credit` 两页 `sourceSync.fullSync`
的首位（对齐 v5.1.1 `jwglxt.dart:141-146`「先读校历」）。副作用是：校历先写入真实
开学日，紧接着的逐学期抓课表（`syncJwglxtTimetable` 的 `repeat`）会给历史学期
**推算**开学日（秋 09-01 / 春 02-23），而 `Repository.merge` 对同 id 学期是
「日期不同就更新、后写者胜」（`lib/data/repository_merge_part.dart:62-85`），
于是真值被推算值覆盖。宿主按 `sourceSync` 声明顺序串行执行、每个动作各自写回
（`lib/ui/external_plugin_page.dart:1127-1171` → `app_state_import_part.dart:62`），
所以把校历移到组尾就等于「真值最后写」。

本补丁只做首 → 尾的搬移，不动条目形状、不动组内项数，也不改其余项的相对顺序。
幂等守卫：条目已不在首位、或已在组尾时直接抛 SystemExit。
"""

from __future__ import annotations

CALENDAR_ACTION = "syncCalendarTerms"
PAGES = ("auth", "credit")


def _actions(entries: list) -> list:
    return [entry.get("action") if isinstance(entry, dict) else None for entry in entries]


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
        count = len(full)
        before = _actions(full)
        hits = [
            index
            for index, entry in enumerate(full)
            if isinstance(entry, dict) and entry.get("action") == CALENDAR_ACTION
        ]
        if not hits:
            raise SystemExit(page_id + " 的 fullSync 不含 " + CALENDAR_ACTION + "，无可搬移条目")
        if len(hits) > 1:
            raise SystemExit(page_id + " 的 fullSync 含多个 " + CALENDAR_ACTION + "：" + repr(hits))
        if hits[0] == count - 1:
            raise SystemExit(page_id + " 的 fullSync 校历已在组尾，拒绝重复补丁")
        if hits[0] != 0:
            raise SystemExit(
                page_id + " 的 fullSync 校历不在首位（index=" + str(hits[0]) + "），拒绝在未知形状上搬移"
            )
        entry = full.pop(0)
        rest = _actions(full)
        if rest != [item for item in before[1:]]:
            raise SystemExit(page_id + " 的 fullSync 其余项顺序在搬移中变化")
        full.append(entry)
        after = _actions(full)
        if len(full) != count:
            raise SystemExit(page_id + " 的 fullSync 项数在搬移中变化")
        if after[:-1] != rest or after[-1] != CALENDAR_ACTION:
            raise SystemExit(page_id + " 的 fullSync 搬移后顺序不符合预期")
        touched.append(
            page_id
            + "("
            + str(count)
            + " 项) "
            + "->".join(str(name) for name in before)
            + " | "
            + "->".join(str(name) for name in after)
        )
    return "S-06 " + "; ".join(touched)


if __name__ == "__main__":
    raise SystemExit("本文件由 build_v2_0_1_106.py 加载，不单独运行")
