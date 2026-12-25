#!/usr/bin/env python3
"""0.1.47 视图补丁（独立 UI 侧脚本，只改 academics 与 plan 页视图声明）。

由 ``build_v2_0_1_47.py --views-patch`` 或手工调用::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_47_views.py --target <0.1.47目录>

只修改 ``views.json`` 的 ``academics``、``plan`` 两页，不修改 ``flows.json``，
其他页面保持基线原样；原地幂等。

范围（基线 v5.1.1 ``lib/ui/grades_page.dart`` / ``lib/ui/plan_page.dart``）：
- ``academics``：
  - C-41：成绩列表 ``bind`` 从 ``gradesInScope`` 切到流程真实 emit 的 ``gradeDegreeRows``，
    保留原列表 ``id``（筛选状态按 id 隔离）、``filters``、``sorts`` 与行布局；行标题旁
    以 ``when(var=isDegree, varEquals=true)`` 绑定布尔字段显示「学位课」徽标。
  - 不及格列表保持 ``bind == failedGrades``（.47 流程原地输出带 ``isDegree`` 的行），
    同样绑定 ``isDegree == true`` 徽标。
  - 两个列表与徽标节点都必须位于 ``when(toggle=hideGrades, equals=false)`` 内，
    隐藏成绩时不渲染、不泄露。
  - G-06 与考试空态：核对并保留 .46 已验收的「还没有成绩数据」/考试空态文案与
    「手机号登录 / 同步」按钮（``openAuth`` → ``routes.openAuth = "auth"``，登录同步直达）。
- ``plan``：
  - ``onLoad`` 切到本地无网络的 ``refreshPlanState``（``actions.refreshPlanState = "refreshPlanState"``），
    保留手动 ``refreshPlan`` → ``loadAcademicPlan`` 与 ``refreshPlanPdf`` → ``loadPlanPdf`` 入口。
  - C-34（部分对齐）：本地无方案（``refreshPlanState`` emit ``planPdfHasAny == false``）时显示
    引导说明与「前往账号与同步」（``routes.openSources = "auth"``）。说明文案如实区分
    「全量同步获取教务课程表」与「手动读取培养方案 PDF」，不承诺全量同步自动下载 PDF。
  - 脚本校验 ``flows.json`` 的 ``refreshPlanState`` 无网络 op 且 emit ``planPdfHasAny``，
    不满足即失败，拒绝写入引用不存在/虚假变量的视图。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

DEGREE_BADGE_LABEL = "学位课"
C34_TEXT = (
    "尚未获取培养方案。登录后执行全量同步可获取教务课程表；"
    "培养方案 PDF 需在本页点击「读取培养方案 PDF」手动读取解析。"
)
NETWORK_OPS = {
    "request",
    "fetch_urls",
    "http_pages",
    "pdf_text",
    "session_activate",
}


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _assert_nonempty_children(node: object, path: str) -> None:
    if isinstance(node, dict):
        if isinstance(node.get("children"), list) and not node["children"]:
            raise SystemExit(f"{path} 存在空 children 容器")
        for key, value in node.items():
            _assert_nonempty_children(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_nonempty_children(item, f"{path}[{index}]")


def _segment_when(page: dict, segment_value: int) -> dict:
    node = next(
        (
            child
            for child in page["root"]["children"]
            if isinstance(child, dict)
            and child.get("type") == "when"
            and child.get("segment") == "gradesSegment"
            and child.get("equals") == segment_value
        ),
        None,
    )
    if node is None:
        raise SystemExit(f"academics 缺少 gradesSegment={segment_value} 分段")
    return node


def _find_collection(page: dict, binds: tuple[str, ...]) -> dict:
    matches = [
        node
        for node in _walk(page)
        if isinstance(node, dict)
        and node.get("type") == "collection"
        and node.get("bind") in binds
    ]
    if len(matches) != 1:
        raise SystemExit(
            f"成绩列表 {binds} 应恰好 1 个，实际 {len(matches)}"
        )
    return matches[0]


def _is_ours_degree_badge(node: object) -> bool:
    if not isinstance(node, dict) or node.get("type") != "when":
        return False
    if node.get("var") != "isDegree" or node.get("varEquals") is not True:
        return False
    encoded = json.dumps(node, ensure_ascii=False)
    return DEGREE_BADGE_LABEL in encoded


def _strip_ours_degree_nodes(node: object) -> None:
    if isinstance(node, dict):
        children = node.get("children")
        if isinstance(children, list):
            rebuilt = []
            for child in children:
                if _is_ours_degree_badge(child):
                    continue
                if (
                    isinstance(child, dict)
                    and child.get("type") == "wrap"
                    and child.get("spacing") == 6
                    and child.get("runSpacing") == 2
                    and isinstance(child.get("children"), list)
                    and any(_is_ours_degree_badge(c) for c in child["children"])
                ):
                    inner = [
                        c for c in child["children"] if not _is_ours_degree_badge(c)
                    ]
                    rebuilt.extend(inner)
                    continue
                rebuilt.append(child)
            children[:] = rebuilt
            for child in children:
                _strip_ours_degree_nodes(child)
        for key, value in list(node.items()):
            if key != "children":
                _strip_ours_degree_nodes(value)
    elif isinstance(node, list):
        for item in node:
            _strip_ours_degree_nodes(item)


def _apply_degree_badge(col: dict) -> None:
    item = col.get("item")
    if not isinstance(item, dict):
        raise SystemExit(f"列表 {col.get('bind')} 缺少 item 模板")
    _strip_ours_degree_nodes(item)
    if item.get("type") != "panel" or not isinstance(item.get("children"), list):
        raise SystemExit(f"列表 {col.get('bind')} item 预期为 panel 容器")
    top_row = next(
        (
            child
            for child in item["children"]
            if isinstance(child, dict) and child.get("type") == "row"
        ),
        None,
    )
    if top_row is None or not isinstance(top_row.get("children"), list):
        raise SystemExit(f"列表 {col.get('bind')} item 缺少标题 Row")
    title_column = next(
        (
            child
            for child in top_row["children"]
            if isinstance(child, dict) and child.get("type") == "column"
        ),
        None,
    )
    if title_column is None or not title_column.get("children"):
        raise SystemExit(f"列表 {col.get('bind')} 缺少课程名列")
    title_node = title_column["children"][0]
    title_column["children"][0] = {
        "type": "wrap",
        "spacing": 6,
        "runSpacing": 2,
        "children": [
            title_node,
            {
                "type": "when",
                "var": "isDegree",
                "varEquals": True,
                "children": [
                    {
                        "type": "tag",
                        "label": DEGREE_BADGE_LABEL,
                        "tone": "accent",
                    }
                ],
            },
        ],
    }


def _under_hide_grades_false(root: object, target: dict) -> bool:
    if root is target:
        return False
    if isinstance(root, dict):
        if (
            root.get("type") == "when"
            and root.get("toggle") == "hideGrades"
            and root.get("equals") is False
        ):
            if any(n is target for n in _walk(root)):
                return True
        return any(
            _under_hide_grades_false(value, target) for value in root.values()
        )
    if isinstance(root, list):
        return any(_under_hide_grades_false(item, target) for item in root)
    return False


def _assert_g06_and_exam_empty(academics: dict) -> None:
    if academics.get("routes", {}).get("openAuth") != "auth":
        raise SystemExit("academics.routes.openAuth 必须指向 auth（登录同步直达）")
    grades_when = _segment_when(academics, 0)
    empty_branch = next(
        (
            n
            for n in grades_when["children"]
            if isinstance(n, dict)
            and n.get("type") == "when"
            and n.get("var") == "gradeCount"
            and n.get("varEquals") == 0
        ),
        None,
    )
    if empty_branch is None:
        raise SystemExit("缺少 G-06 全局空成绩分支（gradeCount == 0）")
    encoded = json.dumps(empty_branch, ensure_ascii=False)
    for required in (
        "还没有成绩数据",
        "同步一次教务系统后，这里会显示全部修读成绩与绩点统计。",
        "手机号登录 / 同步",
        '"action": "openAuth"',
    ):
        if required not in encoded:
            raise SystemExit(f"G-06 空态缺少「{required}」")

    exams_when = _segment_when(academics, 1)
    exam_empty = next(
        (
            n
            for n in exams_when["children"]
            if isinstance(n, dict)
            and n.get("type") == "when"
            and n.get("var") == "hasAnyExam"
            and n.get("varEquals") is False
        ),
        None,
    )
    if exam_empty is None:
        raise SystemExit("考试页缺少 hasAnyExam == false 空态分支")
    exam_encoded = json.dumps(exam_empty, ensure_ascii=False)
    if "手机号登录 / 同步" not in exam_encoded or '"action": "openAuth"' not in exam_encoded:
        raise SystemExit("考试空态缺少「手机号登录 / 同步」openAuth 按钮")


def patch_academics(views: dict) -> None:
    page = views["pages"]["academics"]
    _assert_g06_and_exam_empty(page)
    grades_col = _find_collection(page, ("gradesInScope", "gradeDegreeRows"))
    grades_col["bind"] = "gradeDegreeRows"
    _apply_degree_badge(grades_col)

    failed_col = _find_collection(page, ("failedGrades",))
    failed_col["bind"] = "failedGrades"
    _apply_degree_badge(failed_col)

    for col in (grades_col, failed_col):
        if not _under_hide_grades_false(page["root"], col):
            raise SystemExit(
                f"列表 {col['bind']} 不在 hideGrades == false 分支内，隐藏成绩会泄露"
            )
    for badge in _walk(page["root"]):
        if _is_ours_degree_badge(badge) and not _under_hide_grades_false(
            page["root"], badge
        ):
            raise SystemExit("学位课徽标未处于 hideGrades == false 分支内")


def _check_refresh_plan_state(target: Path) -> None:
    flows_path = target / "flows.json"
    if not flows_path.is_file():
        raise SystemExit(f"目标缺少 flows.json：{target}")
    flows = json.loads(flows_path.read_text(encoding="utf-8"))
    flow = flows.get("flows", {}).get("refreshPlanState")
    if not isinstance(flow, dict):
        raise SystemExit("缺少本地流程 refreshPlanState，不能接线 plan.onLoad")
    steps = flow.get("steps", [])
    ops = {step.get("op") for step in steps if isinstance(step, dict)}
    bad_ops = ops & NETWORK_OPS
    if bad_ops:
        raise SystemExit(f"refreshPlanState 含网络 op：{sorted(bad_ops)}")
    emits_has_any = any(
        isinstance(step, dict)
        and step.get("op") == "emit"
        and step.get("input") == "planPdfHasAny"
        and step.get("saveAs") == "planPdfHasAny"
        for step in steps
    )
    has_nonempty_flag = any(
        isinstance(step, dict)
        and step.get("op") == "count_list"
        and step.get("saveNonEmptyAs") == "planPdfHasAny"
        for step in steps
    )
    if not (emits_has_any and has_nonempty_flag):
        raise SystemExit(
            "refreshPlanState 未通过 count_list.saveNonEmptyAs + emit 产出 planPdfHasAny"
        )


def patch_plan(views: dict, target: Path) -> None:
    _check_refresh_plan_state(target)
    page = views["pages"]["plan"]
    page["onLoad"] = "refreshPlanState"
    actions = page.setdefault("actions", {})
    actions["refreshPlanState"] = "refreshPlanState"
    if actions.get("refreshPlan") != "loadAcademicPlan":
        actions["refreshPlan"] = "loadAcademicPlan"
    if actions.get("refreshPlanPdf") != "loadPlanPdf":
        actions["refreshPlanPdf"] = "loadPlanPdf"

    routes = page.setdefault("routes", {})
    routes["openSources"] = "auth"
    if "openSources" in actions:
        raise SystemExit("openSources 不得同时作为流程 action 与页面路由存在")

    root_children = page["root"]["children"]

    def is_guide(node: object) -> bool:
        if not isinstance(node, dict) or node.get("type") != "when":
            return False
        if node.get("var") != "planPdfHasAny" or node.get("varEquals") is not False:
            return False
        return any(
            isinstance(sub, dict) and sub.get("action") == "openSources"
            for sub in _walk(node)
        )

    root_children[:] = [n for n in root_children if not is_guide(n)]
    guide = {
        "type": "when",
        "var": "planPdfHasAny",
        "varEquals": False,
        "children": [
            {
                "type": "panel",
                "tone": "surface",
                "padding": 16,
                "gap": 10,
                "children": [
                    {
                        "type": "icon",
                        "name": "description",
                        "size": 36,
                        "tone": "neutral",
                    },
                    {
                        "type": "styledText",
                        "value": "尚未获取培养方案",
                        "style": "title",
                    },
                    {
                        "type": "styledText",
                        "value": C34_TEXT,
                        "style": "body",
                        "color": "muted",
                    },
                    {
                        "type": "button",
                        "label": "前往账号与同步",
                        "action": "openSources",
                        "tone": "accent",
                    },
                ],
            }
        ],
    }
    insert_idx = 1 if len(root_children) >= 1 else 0
    root_children.insert(insert_idx, guide)

    # C-35：流程未产出 planIssueText 时保持 0 引用，避免 varNotEquals 对 null 判真渲染残句。
    for node in list(_walk(page)):
        children = node.get("children")
        if isinstance(children, list):
            children[:] = [
                c
                for c in children
                if not (
                    isinstance(c, dict)
                    and (
                        c.get("var") == "planIssueText"
                        or "{{planIssueText}}" in str(c.get("value", ""))
                    )
                )
            ]


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    patch_academics(views)
    patch_plan(views, target)
    for key in ("academics", "plan"):
        _assert_nonempty_children(views["pages"][key], f"pages.{key}")
    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.47 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
