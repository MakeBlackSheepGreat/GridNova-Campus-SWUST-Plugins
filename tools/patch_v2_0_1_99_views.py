#!/usr/bin/env python3
"""0.1.99 views 补丁：宿主 1.33.0 图标能力（触发器图标 / 实心完成勾 / 48px PDF 图标）。

三组独立、带重复应用守卫的补丁：

1. E-15 / G-32：安排复习与绩点试算两个对话框的图标从标题区移到触发器
   （dialog.triggerIcon，宿主渲染 OutlinedButton.icon，图标 17）。
2. E-14：复习任务行的完成态改用实心勾 checkCircleFilled（宿主映射
   Icons.check_circle）；描边版仍留在未完成分支。
3. C-33：培养方案空态 PDF 图标 40 -> 48（icon.size 上限已放宽到 48）。
"""

from __future__ import annotations

# 图标在触发器上的两个对话框（v5.1.1 规格：add_task_rounded / calculate_outlined）。
TRIGGER_ICON_ACTIONS = {"addReview": "addTask", "trialGpa": "calculate"}
# 完成态实心勾：图标名换成宿主新增的 checkCircleFilled。
DONE_ICON_FROM = "checkCircle"
DONE_ICON_TO = "checkCircleFilled"
PDF_ICON_NAME = "pictureAsPdf"
PDF_ICON_SIZE = 48
PDF_ICON_SIZE_FROM = 40


def _pages(views_document: dict) -> dict:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    return pages


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from _walk(value)


def _move_after(node: dict, anchor: str, key: str, value: object) -> None:
    """把 key 插到 anchor 之后（保持其余键顺序）。"""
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


def _dialog_trigger_icons(pages: dict) -> str:
    hits = [
        node
        for page in pages.values()
        for node in _walk(page)
        if node.get("type") == "dialog" and node.get("action") in TRIGGER_ICON_ACTIONS
    ]
    if len(hits) != len(TRIGGER_ICON_ACTIONS):
        raise SystemExit(
            "E-15/G-32 命中 %d 个对话框，应为 %d"
            % (len(hits), len(TRIGGER_ICON_ACTIONS))
        )
    for node in hits:
        action = node["action"]
        expected = TRIGGER_ICON_ACTIONS[action]
        if node.get("triggerIcon") == expected:
            raise SystemExit("E-15/G-32 %s 已声明 triggerIcon，拒绝重复补丁" % action)
        if node.get("icon") not in (None, expected):
            raise SystemExit(
                "E-15/G-32 %s 标题区图标与预期不符：%r" % (action, node.get("icon"))
            )
        node.pop("icon", None)
        _move_after(node, "label", "triggerIcon", expected)
    return "E-15/G-32 两个对话框图标改到触发器（%s）" % ", ".join(
        "%s=%s" % (key, value) for key, value in sorted(TRIGGER_ICON_ACTIONS.items())
    )


def _done_icon(pages: dict) -> str:
    hits = [
        node
        for page in pages.values()
        for node in _walk(page)
        if node.get("type") == "icon"
        and node.get("name") in (DONE_ICON_FROM, DONE_ICON_TO)
    ]
    if len(hits) != 1:
        raise SystemExit("E-14 完成态图标命中 %d 个，应唯一" % len(hits))
    node = hits[0]
    if node.get("name") == DONE_ICON_TO:
        raise SystemExit("E-14 完成态已是 %s，拒绝重复补丁" % DONE_ICON_TO)
    node["name"] = DONE_ICON_TO
    return "E-14 复习任务完成态改用 %s（%dpx，tone 不变）" % (
        DONE_ICON_TO,
        int(node.get("size") or 0),
    )


def _pdf_icon(pages: dict) -> str:
    hits = [
        node
        for page in pages.values()
        for node in _walk(page)
        if node.get("type") == "icon" and node.get("name") == PDF_ICON_NAME
    ]
    if len(hits) != 1:
        raise SystemExit("C-33 PDF 图标命中 %d 个，应唯一" % len(hits))
    node = hits[0]
    if node.get("size") == PDF_ICON_SIZE:
        raise SystemExit("C-33 PDF 图标已是 %d，拒绝重复补丁" % PDF_ICON_SIZE)
    if node.get("size") != PDF_ICON_SIZE_FROM:
        raise SystemExit("C-33 PDF 图标尺寸与预期不符：%r" % node.get("size"))
    node["size"] = PDF_ICON_SIZE
    return "C-33 培养方案空态 PDF 图标 %d -> %d" % (PDF_ICON_SIZE_FROM, PDF_ICON_SIZE)


def apply(document: dict) -> str:
    pages = _pages(document)
    return "；".join(
        [_dialog_trigger_icons(pages), _done_icon(pages), _pdf_icon(pages)]
    )
