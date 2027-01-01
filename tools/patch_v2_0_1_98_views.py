#!/usr/bin/env python3
"""0.1.98 views patch：宿主 1.32.0 可选能力 + G-53 课程名字号。

三组独立、带重复应用守卫的补丁：
1. G-53：成绩行课程名补 fontSize 14（基准 14px 单行省略）。
2. S-38：academics/credit/auth 声明 needsLoginAction 指向 restoreSession，
   登录态失效时宿主渲染「重新登录」并按该动作派发。
3. E-14/G-32 复核：其余三个对话框（改期、退出 ×2）在 v5.1.1 里就是无图标
   AlertDialog 标题，图标在触发器上而非标题区，因此不再补 dialog.icon；
   本脚本只做「漏网」校验，避免后续又改回带图标的形态。
"""

from __future__ import annotations

RESTORE_SESSION_ACTION = "restoreSession"
GRADE_NAME_FONT_SIZE = 14

# 需要「重新登录」入口的页面：academics/credit 走源级声明（多源各自有登录入口），
# auth 是数据源页本身，走页面级声明。
SOURCE_LEVEL_PAGES = ("academics", "credit")
PAGE_LEVEL_LOGIN_PAGES = ("auth",)

# v5.1.1 里带标题图标的对话框只有这两个；其余（改期 / 退出 ×2）标题区无图标。
DIALOG_ICON_ACTIONS = {"addReview": "addTask", "trialGpa": "calculate"}
DIALOG_PLAIN_ACTIONS = ("rescheduleReview", "signOut")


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


def _insert_after(node: dict, anchor: str, key: str, value: object) -> None:
    if node.get(key) == value:
        return
    rebuilt: dict = {}
    placed = False
    for name, item in node.items():
        if name == key:
            continue
        rebuilt[name] = item
        if name == anchor:
            rebuilt[key] = value
            placed = True
    if not placed:
        rebuilt[key] = value
    node.clear()
    node.update(rebuilt)


def _grade_row_course_font(pages: dict) -> str:
    """G-53：成绩行课程名 14px，单行省略沿用 maxLines=1。"""
    page = _page(pages, "academics")
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "styledText"
        and node.get("value") == {"field": "courseName"}
        and node.get("style") == "label"
        and node.get("color") == "onSurface"
        and node.get("maxLines") == 1
    ]
    if len(hits) != 1:
        raise SystemExit(f"G-53 成绩行课程名命中 {len(hits)} 个，应唯一")
    node = hits[0]
    if node.get("fontSize") == GRADE_NAME_FONT_SIZE:
        raise SystemExit("G-53 课程名字号已声明，拒绝重复补丁")
    if "fontSize" in node:
        raise SystemExit(f"G-53 课程名字号已被占用：{node.get('fontSize')}")
    _insert_after(node, "style", "fontSize", GRADE_NAME_FONT_SIZE)
    return f"G-53 成绩行课程名 fontSize={GRADE_NAME_FONT_SIZE}（单行省略不变）"


def _bind_restore_session(page: dict, page_id: str) -> bool:
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit(f"页面 {page_id} 缺少 actions")
    if RESTORE_SESSION_ACTION in actions:
        if actions[RESTORE_SESSION_ACTION] != RESTORE_SESSION_ACTION:
            raise SystemExit(
                f"页面 {page_id} 的 {RESTORE_SESSION_ACTION} 已被占用："
                f"{actions[RESTORE_SESSION_ACTION]!r}"
            )
        return False
    actions[RESTORE_SESSION_ACTION] = RESTORE_SESSION_ACTION
    return True


def _needs_login_actions(pages: dict) -> str:
    """S-38：登录态失效时渲染「重新登录」并派发 restoreSession。"""
    source_hits = 0
    page_hits = 0
    for page_id in SOURCE_LEVEL_PAGES:
        page = _page(pages, page_id)
        bound = _bind_restore_session(page, page_id)
        source_sync = page.get("sourceSync")
        if not isinstance(source_sync, dict) or not source_sync:
            raise SystemExit(f"页面 {page_id} 缺少 sourceSync 分组")
        entries = 0
        for group in source_sync.values():
            if not isinstance(group, list):
                raise SystemExit(f"页面 {page_id} 的 sourceSync 分组须为数组")
            for entry in group:
                if not isinstance(entry, dict):
                    raise SystemExit(f"页面 {page_id} 的 sourceSync 条目须为对象")
                if entry.get("needsLoginAction") == RESTORE_SESSION_ACTION:
                    entries += 1
                    continue
                if "needsLoginAction" in entry:
                    raise SystemExit(
                        f"页面 {page_id} 源级 needsLoginAction 已被占用："
                        f"{entry.get('needsLoginAction')!r}"
                    )
                entry["needsLoginAction"] = RESTORE_SESSION_ACTION
                entries += 1
        if entries == 0:
            raise SystemExit(f"页面 {page_id} 没有声明任何源级 needsLoginAction")
        source_hits += entries
        if bound:
            pass

    for page_id in PAGE_LEVEL_LOGIN_PAGES:
        page = _page(pages, page_id)
        if page.get("needsLoginAction") == RESTORE_SESSION_ACTION:
            page_hits += 1
            continue
        if "needsLoginAction" in page:
            raise SystemExit(
                f"页面 {page_id} 的 needsLoginAction 已被占用："
                f"{page.get('needsLoginAction')!r}"
            )
        _bind_restore_session(page, page_id)
        _insert_after(page, "actions", "needsLoginAction", RESTORE_SESSION_ACTION)
        page_hits += 1

    if source_hits == 0 and page_hits == 0:
        raise SystemExit("needsLoginAction 已全部声明，拒绝重复补丁")
    return (
        f"needsLoginAction：{' / '.join(SOURCE_LEVEL_PAGES)} 源级 {source_hits} 条 + "
        f"{' / '.join(PAGE_LEVEL_LOGIN_PAGES)} 页面级 {page_hits} 条 → {RESTORE_SESSION_ACTION}"
    )


def _dialog_icon_audit(pages: dict) -> str:
    """E-14/G-32 复核：确认没有漏掉「需要标题图标」的对话框。"""
    seen: dict[str, int] = {}
    for page_id, page in pages.items():
        for node in _walk(page):
            if node.get("type") != "dialog":
                continue
            action = node.get("action")
            key = action if isinstance(action, str) else f"{page_id}:无动作"
            seen[key] = seen.get(key, 0) + 1
            expected = DIALOG_ICON_ACTIONS.get(key)
            if action in DIALOG_PLAIN_ACTIONS:
                if "icon" in node:
                    raise SystemExit(f"{key} 对话框基准无标题图标，制品不应声明 icon")
                continue
            if expected is None:
                raise SystemExit(f"未登记的对话框动作 {key}，请先核对基准再决定是否补图标")
            if node.get("icon") != expected:
                raise SystemExit(
                    f"{key} 对话框图标应为 {expected}，实际 {node.get('icon')!r}"
                )
    return (
        f"对话框图标复核：{len(DIALOG_ICON_ACTIONS)} 个带图标（"
        + " / ".join(f"{k}={v}" for k, v in DIALOG_ICON_ACTIONS.items())
        + "），"
        + " / ".join(DIALOG_PLAIN_ACTIONS)
        + f" 共 {sum(seen.get(k, 0) for k in DIALOG_PLAIN_ACTIONS)} 处保持无图标"
    )


def apply(views_document: dict) -> str:
    pages = _pages(views_document)
    summaries = [
        _grade_row_course_font(pages),
        _needs_login_actions(pages),
        _dialog_icon_audit(pages),
    ]
    return "; ".join(summaries)


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_98.py 调用")
