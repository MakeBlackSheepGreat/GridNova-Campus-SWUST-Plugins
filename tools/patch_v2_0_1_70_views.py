#!/usr/bin/env python3
"""0.1.70 视图补丁：验证码恢复入口与考试分段轻量同步入口。

只新增两个显式动作入口，不改 0.1.69 的成绩统计卡、布局层级与页面下拉动作：

- 登录/数据源页：在未登录与需要重新认证两张卡里各加一个「验证码恢复登录」
  按钮，绑定 ``recoverSessionCaptcha``。
- 成绩/考试页的考试分段：标题行右侧加「同步考试」按钮，绑定
  ``syncExamsLight``。页面级 ``pullRefreshAction`` 仍为 ``refresh``；
  宿主 1.13 没有分段级下拉动作，不在此伪造。
"""
from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path

AUTH_RECOVERY_BUTTON = {
    "type": "button",
    "label": "验证码恢复登录",
    "action": "recoverSessionCaptcha",
    "tone": "neutral",
    "icon": "login",
    "height": 40,
    "loadingField": "syncBusy",
    "disabledField": "syncBusy",
}

EXAM_SYNC_BUTTON = {
    "type": "button",
    "label": "同步考试",
    "action": "syncExamsLight",
    "tone": "neutral",
    "icon": "refresh",
    "height": 32,
    "loadingField": "syncBusy",
    "disabledField": "syncBusy",
}


def _page(document: dict, page_id: str) -> dict:
    pages = document.get("pages")
    if not isinstance(pages, dict) or page_id not in pages:
        raise SystemExit(f"views.json 缺少页面 {page_id}")
    page = pages[page_id]
    if not isinstance(page, dict):
        raise SystemExit(f"页面 {page_id} 结构异常")
    return page


def _child(node: dict, index: int, label: str) -> dict:
    children = node.get("children")
    if not isinstance(children, list) or index >= len(children):
        raise SystemExit(f"{label} 缺少 children[{index}]")
    child = children[index]
    if not isinstance(child, dict):
        raise SystemExit(f"{label}.children[{index}] 结构异常")
    return child


def _apply_auth(document: dict) -> None:
    page = _page(document, "auth")
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit("auth 页面缺少 actions")
    actions["recoverSessionCaptcha"] = "recoverSessionCaptcha"
    root = page.get("root")
    if not isinstance(root, dict):
        raise SystemExit("auth 页面缺少 root")

    signed_out = _child(root, 1, "auth.root")
    if signed_out.get("type") != "when" or signed_out.get("var") != "authState":
        raise SystemExit("auth.root.children[1] 不是 authState 条件块")
    signed_out_panel = _child(signed_out, 0, "auth.signedOut")
    if signed_out_panel.get("type") != "panel":
        raise SystemExit("auth.signedOut 缺少 panel")
    signed_out_children = signed_out_panel.get("children")
    if not isinstance(signed_out_children, list):
        raise SystemExit("auth.signedOut panel 缺少 children")
    if not any(
        isinstance(item, dict) and item.get("action") == "recoverSessionCaptcha"
        for item in signed_out_children
    ):
        signed_out_children.append(copy.deepcopy(AUTH_RECOVERY_BUTTON))

    reauth = _child(root, 3, "auth.root")
    if reauth.get("type") != "when" or reauth.get("var") != "authState":
        raise SystemExit("auth.root.children[3] 不是 authState 条件块")
    reauth_panel = _child(reauth, 1, "auth.reauthRequired")
    if reauth_panel.get("type") != "panel":
        raise SystemExit("auth.reauthRequired 缺少 panel")
    reauth_children = reauth_panel.get("children")
    if not isinstance(reauth_children, list):
        raise SystemExit("auth.reauthRequired panel 缺少 children")
    if not any(
        isinstance(item, dict) and item.get("action") == "recoverSessionCaptcha"
        for item in reauth_children
    ):
        reauth_children.append(copy.deepcopy(AUTH_RECOVERY_BUTTON))


def _apply_exams(document: dict) -> None:
    page = _page(document, "academics")
    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit("academics 页面缺少 actions")
    actions["syncExamsLight"] = "syncExamsLight"
    reload_on_load = page.get("actionReloadOnLoad")
    if not isinstance(reload_on_load, list):
        raise SystemExit("academics 页面缺少 actionReloadOnLoad")
    if "syncExamsLight" not in reload_on_load:
        reload_on_load.append("syncExamsLight")
    root = page.get("root")
    if not isinstance(root, dict):
        raise SystemExit("academics 页面缺少 root")
    exam_segment = _child(root, 2, "academics.root")
    if (
        exam_segment.get("type") != "when"
        or exam_segment.get("segment") != "gradesSegment"
        or exam_segment.get("equals") != 1
    ):
        raise SystemExit("academics.root.children[2] 不是考试分段条件块")
    has_exams = _child(exam_segment, 1, "academics.examSegment")
    if has_exams.get("type") != "when" or has_exams.get("varEquals") is not True:
        raise SystemExit("考试分段缺少 hasAnyExam=true 分支")
    column = _child(has_exams, 0, "academics.hasAnyExam")
    if column.get("type") != "column":
        raise SystemExit("考试分段 hasAnyExam 分支不是 column")
    title = _child(column, 0, "academics.examColumn")
    if title.get("type") != "styledText" or title.get("value") != "考试":
        raise SystemExit("考试分段首节点不是「考试」标题")
    if title.get("style") != "title":
        raise SystemExit("考试分段标题 style 应为 title")
    column["children"][0] = {
        "type": "row",
        "gap": 8,
        "alignment": "center",
        "children": [copy.deepcopy(title), copy.deepcopy(EXAM_SYNC_BUTTON)],
    }
    empty_branch = _child(exam_segment, 0, "academics.examSegment")
    if empty_branch.get("type") != "when" or empty_branch.get("varEquals") is not False:
        raise SystemExit("考试分段缺少 hasAnyExam=false 分支")
    empty_panel = _child(empty_branch, 0, "academics.emptyExam")
    if empty_panel.get("type") != "panel":
        raise SystemExit("考试空态不是 panel")
    empty_children = empty_panel.get("children")
    if not isinstance(empty_children, list):
        raise SystemExit("考试空态 panel 缺少 children")
    if not any(
        isinstance(item, dict) and item.get("action") == "syncExamsLight"
        for item in empty_children
    ):
        empty_children.append(copy.deepcopy(EXAM_SYNC_BUTTON))


def apply(document: dict) -> dict:
    _apply_auth(document)
    _apply_exams(document)
    return {
        "authRecoveryButtons": 2,
        "examSyncButtons": 2,
        "pullRefreshAction": _page(document, "academics").get(
            "pullRefreshAction"
        ),
    }


def dump_views(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    path = Path(args.target).resolve() / "views.json"
    original = path.read_text(encoding="utf-8")
    document = json.loads(original)
    summary = apply(document)
    text = dump_views(document)
    if args.check:
        if original != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        print(f"check ok: {path} {summary}")
    else:
        path.write_text(text, encoding="utf-8", newline="\n")
        print(f"patched: {path} {summary}")


if __name__ == "__main__":
    main()
