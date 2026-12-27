#!/usr/bin/env python3
"""0.1.85 grade semester selector width patch (select.maxWidth = 230)."""

from __future__ import annotations


def _find_grade_semester_selects(node: object) -> list[dict]:
    found: list[dict] = []
    if isinstance(node, dict):
        if (
            node.get("type") == "select"
            and node.get("bind") == "gradeSemesterOptions"
            and node.get("compact") is True
        ):
            found.append(node)
        for value in node.values():
            found.extend(_find_grade_semester_selects(value))
    elif isinstance(node, list):
        for item in node:
            found.extend(_find_grade_semester_selects(item))
    return found


def _find_parent_row(node: object, target: dict) -> dict | None:
    if isinstance(node, dict):
        children = node.get("children")
        if node.get("type") == "row" and isinstance(children, list) and target in children:
            return node
        for value in node.values():
            found = _find_parent_row(value, target)
            if found is not None:
                return found
    elif isinstance(node, list):
        for item in node:
            found = _find_parent_row(item, target)
            if found is not None:
                return found
    return None


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict) or not isinstance(pages.get("academics"), dict):
        raise SystemExit("views.json 缺少 pages.academics")
    selects = _find_grade_semester_selects(pages["academics"])
    if len(selects) != 1:
        raise SystemExit(f"期望 1 个紧凑学期下拉，实际 {len(selects)}")
    select = selects[0]
    if "maxWidth" in select:
        raise SystemExit("pages.academics 学期下拉已声明 maxWidth")
    if (
        select.get("labelField") != "label"
        or select.get("valueField") != "value"
        or select.get("selected") != "gradeSemesterScope"
        or select.get("action") != "setGradeSemester"
        or select.get("seedField") != "gradeSemesterScope"
    ):
        raise SystemExit("学期下拉 label/value/selected/action 契约已变更，拒绝补丁")
    select["maxWidth"] = 230
    row = _find_parent_row(pages["academics"], select)
    if row is None or row.get("flex") != [1, 0]:
        raise SystemExit("学期下拉所在行 flex 契约异常，期望 [1, 0]")
    return "academics gradeSemesterOptions compact select maxWidth=230"
