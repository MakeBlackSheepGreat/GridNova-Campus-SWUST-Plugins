#!/usr/bin/env python3
"""0.1.55 视图补丁：成绩明细计数对齐与 ``gradeInsights`` 试算前端衔接。

由 ``build_v2_0_1_55.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_55_views.py --target <0.1.55目录>

只修改 ``views.json`` 的 ``academics`` 页，原地幂等，不改 ``flows.json``：

- 可见与隐藏态的「成绩明细」折叠区副标题统一为「共 {{count}} 门」，
  ``countFrom='gradeFilteredRows'``（``count`` 取过滤后集合行数），
  不再出现 ``statsCourseCount`` 原始总门数或另一套计数文案；
- 试算入口动作 ``trialGpa`` 改绑到 .54 已提供的 ``gradeInsights`` flow，
  弹窗 ``seed`` 传 ``gradesInScope``（当前学期筛选后的成绩集合），
  结果区直接渲染 ``insightsProjectedLine``、可达 ``insightsReachLine``
  与不可达 ``insightsUnreachableLine``；
- ``actionReloadOnLoad`` 移除 ``trialGpa``：试算为纯本地计算，
  不再在试算后追加整页 ``onLoad``（``refreshAcademics``）重算链。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

DETAIL_BIND = "gradeFilteredRows"
TRIAL_ACTION = "trialGpa"
TRIAL_FLOW = "gradeInsights"
SEED_FIELD = "gradesInScope"
ERROR_TEXT = "请输入有效数字"
RANGE_ERROR_TEXT = "请检查目标绩点、课程学分和预计分数范围"


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _patch_detail_titles(academics: dict) -> None:
    detail_blocks = [
        node
        for node in _walk(academics)
        if node.get("type") == "collapsible"
        and node.get("title") == "成绩明细"
    ]
    if len(detail_blocks) != 2:
        raise SystemExit(
            f"academics 应有可见/隐藏两个「成绩明细」折叠区，实际 {len(detail_blocks)}"
        )
    for block in detail_blocks:
        block["subtitle"] = "共 {{count}} 门"
        block["countFrom"] = DETAIL_BIND

    visible = [
        block
        for block in detail_blocks
        if any(
            sub.get("type") == "collection" and sub.get("bind") == DETAIL_BIND
            for sub in _walk(block)
        )
    ]
    if len(visible) != 1:
        raise SystemExit(f"绑定 {DETAIL_BIND} 的可见明细折叠区应恰有 1 个，实际 {len(visible)}")


def _patch_trial(academics: dict) -> None:
    actions = academics.get("actions")
    if not isinstance(actions, dict):
        raise SystemExit("academics 缺少 actions 映射")
    actions[TRIAL_ACTION] = TRIAL_FLOW

    dialogs = [
        node
        for node in _walk(academics)
        if node.get("type") == "dialog" and node.get("title") == "绩点试算"
    ]
    if len(dialogs) != 1:
        raise SystemExit(f"academics 应恰有 1 个绩点试算弹窗，实际 {len(dialogs)}")
    dialog = dialogs[0]
    dialog["action"] = TRIAL_ACTION
    dialog["seed"] = {"grades": SEED_FIELD}

    fields = {field.get("name"): field for field in dialog.get("fields", [])}
    specs = {
        "targetGpa": ("0", "5", False),
        "projectedCredits": ("0", None, True),
        "projectedScore": ("0", "100", False),
    }
    for name, (minimum, maximum, exclusive) in specs.items():
        field = fields.get(name)
        if field is None:
            raise SystemExit(f"试算弹窗缺少字段 {name}")
        field["keyboard"] = "decimal"
        field["min"] = minimum
        if maximum is not None:
            field["max"] = maximum
        else:
            field.pop("max", None)
        field["exclusiveMin"] = exclusive
        field["errorText"] = ERROR_TEXT
        field["rangeErrorText"] = RANGE_ERROR_TEXT

    dialog["children"] = [
        {
            "type": "when",
            "var": "insightsProjectedLine",
            "varNotEquals": "",
            "children": [
                {
                    "type": "styledText",
                    "style": "body",
                    "value": "{{insightsProjectedLine}}",
                },
                {
                    "type": "when",
                    "var": "insightsReachableText",
                    "varEquals": "可达",
                    "children": [
                        {
                            "type": "styledText",
                            "style": "body",
                            "value": "{{insightsReachLine}}",
                        }
                    ],
                },
                {
                    "type": "when",
                    "var": "insightsReachableText",
                    "varEquals": "不可达",
                    "children": [
                        {
                            "type": "styledText",
                            "style": "body",
                            "value": "{{insightsUnreachableLine}}",
                        }
                    ],
                },
            ],
        }
    ]

    reload_on_load = academics.get("actionReloadOnLoad")
    if isinstance(reload_on_load, list):
        academics["actionReloadOnLoad"] = [
            item for item in reload_on_load if item != TRIAL_ACTION
        ]


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    pages = views.get("pages")
    if not isinstance(pages, dict) or "academics" not in pages:
        raise SystemExit("views.json 缺少 pages.academics")
    academics = pages["academics"]
    _patch_detail_titles(academics)
    _patch_trial(academics)
    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.55 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
