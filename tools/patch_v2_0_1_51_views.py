#!/usr/bin/env python3
"""0.1.51 视图与本地联动补丁（按 0.1.51/UI_CONTRACT.md 接线成绩筛选）。

由 ``build_v2_0_1_51.py`` 在流程补丁之后自动调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_51_views.py --target <0.1.51目录>

范围与约束：

- 只改 ``academics`` 页的明细筛选区、学期 select 的动作衔接，以及页面
  ``actions`` / ``actionFollowUps`` / ``actionReloadOnLoad``；其余页面不动；
- ``flows.json`` 只在 ``setGradeFilters`` 末尾补 4 个只写回页面状态的 ``emit``
  （``gradeOnlyFailed`` / ``gradeType`` / ``gradeQuery`` / ``gradeSort``），
  供 ``_data`` 与下次流程 ``initialVars`` 持久保留；若补丁重跑已存在则跳过；
- 明细只保留一个 ``gradesList``，绑定 ``gradeFilteredRows``，删除原来按
  ``onlyFailed`` 切换 ``gradeDegreeRows`` / ``failedGrades`` 的双 collection；
- 「只看不及格」toggle 写 ``gradeOnlyFailed`` 并触发 ``setGradeFilters``；
  类型下拉写 ``gradeType`` 并触发 ``setGradeFilters``；
  collection 搜索写 ``gradeQuery``（250ms debounce）并触发 ``setGradeFilters``；
  collection 排序写 ``gradeSort``（``""``/``credit``/``score``/``gpa``）并触发
  ``setGradeFilters``；关闭 collection 本地筛选/排序，避免二次筛选；
- 学期下拉 ``setGradeSemester`` 与 ``onLoad``（``refreshAcademics``）完成后
  自动串行执行 ``setGradeFilters``（``actionFollowUps``），保证先换学期范围、
  拿到新 ``gradeDegreeRows`` 后再筛选；学期切换与手动刷新仍重载页面其余指标，
  纯筛选动作不再触发 ``onLoad`` 覆盖筛选结果。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

FILTER_ACTION = "setGradeFilters"
SEMESTER_ACTION = "setGradeSemester"
GRADE_LIST_ID = "gradesList"
GRADE_COLLECTION_BIND = "gradeFilteredRows"

GRADE_TYPE_OPTIONS = ["全部", "必修", "限选", "任选", "体育"]

GRADE_SORTS = [
    {
        "label": "按学分",
        "field": "credit",
        "numeric": True,
        "descending": True,
        "value": "credit",
    },
    {
        "label": "按成绩",
        "field": "score",
        "numeric": True,
        "descending": True,
        "value": "score",
    },
    {
        "label": "按绩点",
        "field": "gradePoint",
        "numeric": True,
        "descending": True,
        "value": "gpa",
    },
]

FILTER_STATE_EMITS = [
    ("sgfEmitFilterOnlyFailedState", "gradeOnlyFailedSafe", "gradeOnlyFailed"),
    ("sgfEmitFilterTypeState", "gradeTypeSafe", "gradeType"),
    ("sgfEmitFilterQueryState", "gradeQuerySafe", "gradeQuery"),
    ("sgfEmitFilterSortState", "gradeSortSafe", "gradeSort"),
]


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _patch_filter_state_emits(target: Path) -> None:
    flows_path = target / "flows.json"
    if not flows_path.is_file():
        return
    flows = json.loads(flows_path.read_text(encoding="utf-8"))
    flow = (flows.get("flows") or {}).get(FILTER_ACTION)
    if not isinstance(flow, dict) or not isinstance(flow.get("steps"), list):
        return
    steps = flow["steps"]
    ids = {step.get("id") for step in steps if isinstance(step, dict)}
    added = 0
    for step_id, source, dest in FILTER_STATE_EMITS:
        if step_id in ids:
            continue
        steps.append(
            {"id": step_id, "op": "emit", "input": source, "saveAs": dest}
        )
        added += 1
    if added:
        flows_path.write_text(
            json.dumps(flows, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )


def _detail_collapsible() -> dict:
    item_panel = {
        "type": "panel",
        "tone": "surface",
        "padding": 12,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "children": [
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            {
                                "type": "wrap",
                                "spacing": 6,
                                "runSpacing": 2,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": {"field": "courseName"},
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "when",
                                        "var": "isDegree",
                                        "varEquals": True,
                                        "children": [
                                            {
                                                "type": "tag",
                                                "label": "学位课",
                                                "tone": "accent",
                                            }
                                        ],
                                    },
                                ],
                            },
                            {
                                "type": "styledText",
                                "value": {"field": "metaLine"},
                                "style": "caption",
                            },
                        ],
                    },
                    {
                        "type": "styledText",
                        "value": {"field": "scoreDisplay"},
                        "align": "end",
                        "style": "title",
                        "color": {"field": "scoreTone"},
                    },
                ],
            }
        ],
    }
    return {
        "type": "collapsible",
        "title": "成绩明细",
        "subtitle": "筛选后 {{gradeFilteredCount}} 门",
        "initiallyExpanded": True,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 10,
                "flex": [1, 2],
                "children": [
                    {
                        "type": "toggle",
                        "id": "onlyFailed",
                        "label": "只看不及格",
                        "altLabel": "显示全部",
                        "valueVar": "gradeOnlyFailed",
                        "action": FILTER_ACTION,
                    },
                    {
                        "type": "select",
                        "label": "课程类型",
                        "options": list(GRADE_TYPE_OPTIONS),
                        "valueField": "value",
                        "labelField": "label",
                        "selected": "gradeType",
                        "action": FILTER_ACTION,
                        "seedField": "gradeType",
                    },
                ],
            },
            {
                "type": "collection",
                "id": GRADE_LIST_ID,
                "bind": GRADE_COLLECTION_BIND,
                "titleField": "courseName",
                "searchHint": "搜索课程",
                "emptyText": "当前筛选条件下暂无成绩",
                "localFilterSort": False,
                "searchAction": FILTER_ACTION,
                "searchVar": "gradeQuery",
                "debounceMs": 250,
                "sortAction": FILTER_ACTION,
                "sortVar": "gradeSort",
                "sortDefaultValue": "",
                "sorts": [dict(s) for s in GRADE_SORTS],
                "item": item_panel,
            },
        ],
    }


def _is_detail_collapsible(node: object) -> bool:
    if not isinstance(node, dict):
        return False
    if node.get("type") == "collapsible" and node.get("title") == "成绩明细":
        return True
    # 兼容已被拆散但仍含 gradesList / gradesListFailed 的残余容器。
    ids = {
        sub.get("id")
        for sub in _walk(node)
        if isinstance(sub, dict) and sub.get("type") == "collection"
    }
    return bool(ids & {GRADE_LIST_ID, "gradesListFailed"})


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    academics = views["pages"]["academics"]

    segments = [
        node
        for node in academics["root"]["children"]
        if isinstance(node, dict)
        and node.get("type") == "when"
        and node.get("segment") == "gradesSegment"
        and node.get("equals") == 0
    ]
    if len(segments) != 1:
        raise SystemExit(f"academics 应恰有 1 个成绩分段，实际 {len(segments)}")
    segment = segments[0]
    non_empty_blocks = [
        node
        for node in segment["children"]
        if isinstance(node, dict)
        and node.get("type") == "when"
        and node.get("var") == "gradeCount"
        and node.get("varNotEquals") == 0
    ]
    if len(non_empty_blocks) != 1:
        raise SystemExit(
            f"academics 成绩非空分支 gradeCount!=0 应恰有 1 个，实际 {len(non_empty_blocks)}"
        )
    non_empty = non_empty_blocks[0]
    root_children = non_empty["children"]
    rebuilt_root = []
    detail_inserted = False
    for node in root_children:
        # 去掉 hideGrades==false 下原「成绩明细」外层 when 包装（内部已含双 collection），
        # 换成单个 hideGrades==false 门控的新明细区；hideGrades==true 占位保持原样。
        if (
            isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("toggle") == "hideGrades"
            and node.get("equals") is False
            and _is_detail_collapsible(node)
        ):
            if not detail_inserted:
                rebuilt_root.append(
                    {
                        "type": "when",
                        "toggle": "hideGrades",
                        "equals": False,
                        "children": [_detail_collapsible()],
                    }
                )
                detail_inserted = True
            continue
        if _is_detail_collapsible(node):
            if not detail_inserted:
                rebuilt_root.append(_detail_collapsible())
                detail_inserted = True
            continue
        rebuilt_root.append(node)
    if not detail_inserted:
        raise SystemExit("academics 未找到成绩明细容器")
    non_empty["children"] = rebuilt_root

    # 学期下拉动作保留 setGradeSemester；改由页面 actionFollowUps 在它完成后跑 setGradeFilters。
    actions = academics.setdefault("actions", {})
    actions[SEMESTER_ACTION] = "setGradeSemester"
    actions[FILTER_ACTION] = "setGradeFilters"

    follow_ups = academics.setdefault("actionFollowUps", {})
    follow_ups[SEMESTER_ACTION] = [FILTER_ACTION]
    # refreshAcademics 是 onLoad；若它本身不在 actions 键里则以动作键 refresh 对齐。
    on_load_action = academics.get("onLoad")
    if isinstance(on_load_action, str) and on_load_action:
        follow_ups[on_load_action] = [FILTER_ACTION]

    academics["actionReloadOnLoad"] = [
        action
        for action in actions
        if action not in (FILTER_ACTION, SEMESTER_ACTION)
    ]

    _patch_filter_state_emits(target)

    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.51 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
