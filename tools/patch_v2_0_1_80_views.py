#!/usr/bin/env python3
"""0.1.80 exam review dialog patch.

Removes the user-entered end time from the ``addReview`` dialog. The host
``date_calc`` flow action derives ``endAt`` as start + 90 minutes. No other
view or dialog changes.
"""

from __future__ import annotations


def _iter_nodes(node):
    yield node
    if isinstance(node, dict):
        for value in node.values():
            yield from _iter_nodes(value)
    elif isinstance(node, list):
        for item in node:
            yield from _iter_nodes(item)


def _patch_academics(page: dict) -> str:
    dialogs = [
        node
        for node in _iter_nodes(page)
        if isinstance(node, dict)
        and node.get("type") == "dialog"
        and node.get("action") == "addReview"
    ]
    if len(dialogs) != 1:
        raise SystemExit(f"addReview 对话框数量异常：{len(dialogs)}")
    dialog = dialogs[0]
    fields = dialog.get("fields")
    if not isinstance(fields, list):
        raise SystemExit("addReview.fields 缺失")
    names = [
        field.get("name")
        for field in fields
        if isinstance(field, dict)
    ]
    if names != ["reviewDate", "reviewStart", "reviewEnd"]:
        raise SystemExit(f"addReview 字段基线异常：{names}")
    dialog["fields"] = [field for field in fields if field.get("name") != "reviewEnd"]
    if [field.get("name") for field in dialog["fields"]] != [
        "reviewDate",
        "reviewStart",
    ]:
        raise SystemExit("addReview 应只保留日期与开始时间")
    return "安排复习移除结束时间输入，仅保留复习日期与开始时间"


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.json 缺少 pages")
    return _patch_academics(pages["academics"])
