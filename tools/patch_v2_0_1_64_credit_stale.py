#!/usr/bin/env python3
"""0.1.64 视图与流程补丁：学分页「未安排」过期提示与一键全量同步（v5.1.1 C-08）。

背景
----
v5.1.1 在「未安排」分组超过 30 门时显示一条提示与「同步」按钮：

    有 N 门课没有建议学期。教务系统其实给每门计划内课程都排了学期，
    这多半是本地数据过期——同步一次就好。

一键同步走的是已有的全量同步动作，完成后由宿主 SnackBar 展示各源结果。
0.1.63 的学分页只有 ``refreshCredit`` 一个动作、没有 ``sourceSync`` 组，
也没有任何「未安排」计数，因此本切片补两块：

* ``flows.json``：``refreshCredit`` 里用现有 ``filter_list`` / ``count_list`` /
  ``map_value`` 算出「计划内且分组键为「未安排」」的课程数，输出
  ``creditStaleCount``（整数）与 ``creditStaleVisible``（>30 为 true）；
  同时用 ``storage_read`` 读出三个数据源开关（键与默认值与
  ``refreshSources`` 完全一致），让学分页上的 ``sourceSync`` 组能独立判定
  启用状态，不依赖先访问认证页。
* ``views.json``：学分页 ``actions`` 追加三条已有全量同步流程的绑定，
  声明 ``sourceSync.fullSync``（三项，逐字节沿用认证页的组定义），并在
  根 column 首位插入一条 ``when creditStaleVisible`` 提示面板：
  一行文案 + 一个「同步」按钮（``loadingField`` / ``disabledField`` 均绑
  ``syncBusy``，忙碌态由宿主现有动作链路驱动）。

边界
----
* 只复用既有 ``fullSync`` 组与三条既有全量同步流程，不新增逐源按钮；
* 不引入任何确认步骤（无 ``dialog``、无 ``captcha``、无写回确认），
  授权仍走宿主既有的插件级授权管线；
* 宿主在 ``sourceSync`` 组结束后不会自动重跑 ``onLoad``，提示条在下次进入
  学分页时按最新快照重算；结果反馈沿用宿主既有 SnackBar；
* 只改学分页与 ``refreshCredit``；认证页、成绩页、计划页、数据源页、
  ``manifest.json`` 均不在此模块改动范围内。

幂等与安全
----------
* 重复执行字节一致：已存在同值步骤/节点视为通过，异值报错；
* 不访问网络、不读 ``captures``、不写 ``catalog.json``、不签名。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_64_credit_stale.py \
        --target <0.1.64目录>
"""

from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path

TARGET_PAGE = "credit"
SOURCE_SYNC_PAGE = "auth"
SYNC_GROUP_ACTION = "fullSync"
FLOW_ID = "refreshCredit"
ANCHOR_STEP = "c1"
UNSCHEDULED_GROUP = "未安排"
THRESHOLD = 30
TIP_VAR = "creditStaleVisible"
COUNT_VAR = "creditStaleCount"
BUSY_VAR = "syncBusy"
BUTTON_LABEL = "同步"
TIP_TEXT = (
    "有 {{creditStaleCount}} 门课没有建议学期。"
    "教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。"
)

# (动作 id, sourceId, 启用开关变量, 展示名)；三项与认证页 fullSync 组一致。
SYNC_ACTIONS = (
    ("syncJwglxtFull", "jwglxt", "jwglxtEnabled", "新教务"),
    ("syncAexpFull", "aexp", "aexpEnabled", "实验教务"),
    ("syncMatrixFull", "matrix", "matrixEnabled", "老教务"),
)

# (存储键, 页面变量, 缺省值)：与 refreshSources 的读取口径逐项一致。
SOURCE_FLAGS = (
    ("source_jwglxt_enabled", "jwglxtEnabled", True),
    ("source_aexp_enabled", "aexpEnabled", True),
    ("source_matrix_enabled", "matrixEnabled", False),
)


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_json(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def build_flow_steps() -> list[dict]:
    """refreshCredit 追加步骤：计数、阈值、三个数据源开关，随后逐项 emit。"""

    hidden_values = {str(count): False for count in range(0, THRESHOLD + 1)}
    steps: list[dict] = [
        {
            "id": "c64Unscheduled",
            "op": "filter_list",
            "input": "planCourses",
            "field": "semesterGroup",
            "equals": UNSCHEDULED_GROUP,
            "saveAs": "creditUnscheduled64",
        },
        {
            "id": "c64UnscheduledInPlan",
            "op": "filter_list",
            "input": "creditUnscheduled64",
            "field": "inPlan",
            "equals": True,
            "saveAs": "creditUnscheduledInPlan64",
        },
        {
            "id": "c64StaleCount",
            "op": "count_list",
            "input": "creditUnscheduledInPlan64",
            "saveAs": COUNT_VAR,
        },
        {
            "id": "c64StaleVisible",
            "op": "map_value",
            "input": COUNT_VAR,
            "values": hidden_values,
            "default": True,
            "saveAs": TIP_VAR,
        },
    ]
    for index, (key, variable, default) in enumerate(SOURCE_FLAGS):
        steps.append(
            {
                "id": f"c64Read{index}{variable[0].upper()}{variable[1:]}",
                "op": "storage_read",
                "key": key,
                "saveAs": variable,
                "default": default,
            }
        )
    steps.append(
        {"id": "e64StaleCount", "op": "emit", "input": COUNT_VAR, "saveAs": COUNT_VAR}
    )
    steps.append(
        {"id": "e64StaleVisible", "op": "emit", "input": TIP_VAR, "saveAs": TIP_VAR}
    )
    for index, (_, variable, _) in enumerate(SOURCE_FLAGS):
        steps.append(
            {
                "id": f"e64Flag{index}{variable[0].upper()}{variable[1:]}",
                "op": "emit",
                "input": variable,
                "saveAs": variable,
            }
        )
    return steps


def build_tip_node() -> dict:
    return {
        "type": "when",
        "var": TIP_VAR,
        "varEquals": True,
        "children": [
            {
                "type": "panel",
                "tone": "surface",
                "radius": 12,
                "padding": 12,
                "gap": 8,
                "children": [
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 10,
                        "flex": [3, 1],
                        "children": [
                            {
                                "type": "styledText",
                                "value": TIP_TEXT,
                                "style": "caption",
                                "color": "warning",
                            },
                            {
                                "type": "button",
                                "label": BUTTON_LABEL,
                                "action": SYNC_GROUP_ACTION,
                                "tone": "accent",
                                "icon": "refresh",
                                "loadingField": BUSY_VAR,
                                "disabledField": BUSY_VAR,
                                "height": 36,
                            },
                        ],
                    }
                ],
            }
        ],
    }


def build_sync_entries(views: dict) -> list[dict]:
    """逐项复制认证页已声明的 fullSync 组，保证两页口径一致。"""

    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.pages 缺失")
    auth = pages.get(SOURCE_SYNC_PAGE)
    if not isinstance(auth, dict):
        raise SystemExit(f"缺少来源页面 {SOURCE_SYNC_PAGE}")
    groups = auth.get("sourceSync")
    if not isinstance(groups, dict) or not isinstance(
        groups.get(SYNC_GROUP_ACTION), list
    ):
        raise SystemExit(f"{SOURCE_SYNC_PAGE} 页面缺少 sourceSync.{SYNC_GROUP_ACTION}")
    entries = copy.deepcopy(groups[SYNC_GROUP_ACTION])
    expected = [
        {
            "action": action,
            "sourceId": source_id,
            "enabledField": enabled_field,
            "label": label,
        }
        for action, source_id, enabled_field, label in SYNC_ACTIONS
    ]
    if entries != expected:
        raise SystemExit(
            f"{SOURCE_SYNC_PAGE} 的 fullSync 组与预期不一致：{json.dumps(entries, ensure_ascii=False)}"
        )
    return entries


def patch_views(views: dict) -> dict:
    if views.get("schemaVersion") != 2:
        raise SystemExit("views.schemaVersion 应为 2")
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.pages 缺失")
    page = pages.get(TARGET_PAGE)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {TARGET_PAGE}")
    root = page.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit(f"{TARGET_PAGE} 页面根必须是 column")
    children = root.get("children")
    if not isinstance(children, list):
        raise SystemExit(f"{TARGET_PAGE} 页面根缺少 children")

    actions = page.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit(f"{TARGET_PAGE} 页面缺少 actions")
    if actions.get("refreshCredit") != FLOW_ID:
        raise SystemExit("学分页 refreshCredit 绑定与预期不符")
    added_actions = 0
    for action, *_ in SYNC_ACTIONS:
        current = actions.get(action)
        if current is None:
            actions[action] = action
            added_actions += 1
        elif current != action:
            raise SystemExit(f"学分页动作 {action} 已绑定到 {current}")

    entries = build_sync_entries(views)
    groups = page.get("sourceSync")
    added_group = False
    if groups is None:
        page["sourceSync"] = {SYNC_GROUP_ACTION: entries}
        added_group = True
    elif not isinstance(groups, dict):
        raise SystemExit(f"{TARGET_PAGE}.sourceSync 须为对象")
    elif SYNC_GROUP_ACTION not in groups:
        groups[SYNC_GROUP_ACTION] = entries
        added_group = True
    elif groups[SYNC_GROUP_ACTION] != entries:
        raise SystemExit(f"{TARGET_PAGE}.sourceSync.fullSync 与认证页口径不一致")

    tip = build_tip_node()
    existing_index = None
    for index, child in enumerate(children):
        if isinstance(child, dict) and child.get("var") == TIP_VAR:
            existing_index = index
            break
    added_tip = False
    if existing_index is None:
        children.insert(0, tip)
        added_tip = True
    elif children[existing_index] != tip:
        raise SystemExit("学分页已存在同变量但内容不同的提示节点")
    elif existing_index != 0:
        raise SystemExit("学分页提示节点位置应为首位")

    return {
        "added_actions": added_actions,
        "added_group": added_group,
        "added_tip": added_tip,
        "entries": len(entries),
    }


def patch_flows(flows: dict) -> dict:
    if flows.get("schemaVersion") != 2:
        raise SystemExit("flows.schemaVersion 应为 2")
    documents = flows.get("flows")
    if not isinstance(documents, dict):
        raise SystemExit("flows.flows 缺失")
    flow = documents.get(FLOW_ID)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {FLOW_ID}")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{FLOW_ID} 缺少步骤")
    if not any(
        isinstance(step, dict)
        and step.get("op") == "credit_summary"
        and step.get("input") == "planCourses"
        for step in steps
    ):
        raise SystemExit(f"{FLOW_ID} 未在 planCourses 上计算学分汇总")
    anchor_index = None
    for index, step in enumerate(steps):
        if isinstance(step, dict) and step.get("id") == ANCHOR_STEP:
            anchor_index = index
            break
    if anchor_index is None:
        raise SystemExit(f"{FLOW_ID} 缺少锚点步骤 {ANCHOR_STEP}")
    if steps[anchor_index].get("op") != "emit":
        raise SystemExit(f"{FLOW_ID} 锚点步骤 {ANCHOR_STEP} 不是 emit")

    block = build_flow_steps()
    block_ids = [step["id"] for step in block]
    present = [step.get("id") for step in steps if isinstance(step, dict)]
    existing = [step_id for step_id in block_ids if step_id in present]
    if existing and len(existing) != len(block_ids):
        raise SystemExit(f"{FLOW_ID} 存在部分 0.1.64 步骤：{existing}")
    if existing:
        start = present.index(block_ids[0])
        actual = steps[start : start + len(block_ids)]
        if actual != block:
            raise SystemExit("已有 0.1.64 步骤内容与预期不一致")
        return {"steps_inserted": 0, "reused": True, "emits": 0, "reads": 0}

    steps[anchor_index:anchor_index] = copy.deepcopy(block)
    return {
        "steps_inserted": len(block),
        "reused": False,
        "emits": sum(1 for step in block if step["op"] == "emit"),
        "reads": sum(1 for step in block if step["op"] == "storage_read"),
    }


def apply(views: dict, flows: dict) -> dict:
    view_summary = patch_views(views)
    flow_summary = patch_flows(flows)
    return {
        "page": TARGET_PAGE,
        "flow": FLOW_ID,
        "sync_group": SYNC_GROUP_ACTION,
        "threshold": THRESHOLD,
        **view_summary,
        **flow_summary,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    args = parser.parse_args()

    target = Path(args.target).expanduser()
    if not target.is_dir():
        raise SystemExit(f"缺少目标目录 {target}")
    views_path = target / "views.json"
    flows_path = target / "flows.json"
    for path in (views_path, flows_path):
        if not path.is_file():
            raise SystemExit(f"缺少文件 {path}")

    views = load_json(views_path)
    flows = load_json(flows_path)
    summary = apply(views, flows)
    views_path.write_text(dump_json(views), encoding="utf-8", newline="\n")
    flows_path.write_text(dump_json(flows), encoding="utf-8", newline="\n")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
