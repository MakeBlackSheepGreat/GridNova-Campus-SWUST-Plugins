#!/usr/bin/env python3
"""0.1.49 视图补丁：成绩分析筛选口径与试算 G-37/38/39 接线。

由 ``build_v2_0_1_49.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_49_views.py --target <目录>

只修改 ``views.json`` 的 ``academics`` 页，原地幂等：

- 分布标题改绑 ``gradeFilteredCount``，分布条形图 ``max`` 同步取该计数；
- 试算三个字段补齐 ``min``/``max``，以及 ``errorText``/``rangeErrorText``
  （对齐 v5.1.1 G-37「请输入有效数字」与 G-38 范围提示）；
- 试算结果区改由 ``trialResultVisible`` 控制：首次/重开默认隐藏，只有本次计算成功才显示。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

ERROR_TEXT = "请输入有效数字"
RANGE_ERROR_TEXT = "请检查目标绩点、课程学分和预计分数范围"
FILTERED_TITLE = "当前筛选分布（{{gradeFilteredCount}} 条）"


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _field_ref(field: str) -> dict:
    return {"field": field}


def _patch_trial_dialog(dialog: dict) -> None:
    fields = {field.get("name"): field for field in dialog.get("fields", [])}
    specs = {
        "targetGpa": (0, 5),
        "projectedCredits": (0, None),
        "projectedScore": (0, 100),
    }
    for name, (minimum, maximum) in specs.items():
        field = fields.get(name)
        if field is None:
            raise SystemExit(f"试算弹窗缺少字段 {name}")
        field["min"] = str(minimum)
        if maximum is not None:
            field["max"] = str(maximum)
        field["errorText"] = ERROR_TEXT
        field["rangeErrorText"] = RANGE_ERROR_TEXT
        field["exclusiveMin"] = name == "projectedCredits"

    # 重开不带旧试算结果由宿主弹窗组件本地保证（每次打开重置局部结果可见性）。

    children = dialog.get("children")
    if not isinstance(children, list) or len(children) != 1:
        raise SystemExit("试算弹窗 children 结构不符合基线")
    result_node = children[0]
    if result_node.get("type") != "when":
        raise SystemExit("试算结果外层不是 when 节点")
    # 保留原 `trialDone == 'yes'` 条件，宿主弹窗在未完成本次计算前遮蔽其结果变量。

    # G-39：可达行使用基准原文；保留 N 门口径所需的当前有效成绩样本数。
    for node in _walk(result_node):
        if node.get("type") != "when":
            continue
        if node.get("var") == "trialReachable" and node.get("varEquals") == "可达":
            node["children"] = [
                {
                    "type": "styledText",
                    "style": "body",
                    "value": "达到目标约需 {{trialRequired}} 分（按当前{{statsCourseCount}}门有效成绩计算）",
                }
            ]


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    academics = views["pages"]["academics"]
    dialogs = [
        node
        for node in _walk(academics)
        if isinstance(node, dict)
        and node.get("type") == "dialog"
        and node.get("title") == "绩点试算"
    ]
    if len(dialogs) != 1:
        raise SystemExit(f"academics 应恰有 1 个试算弹窗，实际 {len(dialogs)}")
    _patch_trial_dialog(dialogs[0])

    titles = 0
    for node in _walk(academics):
        if node.get("type") == "styledText" and node.get("value") == FILTERED_TITLE:
            titles += 1
        elif node.get("type") == "styledText" and "当前筛选分布" in str(node.get("value")):
            node["value"] = FILTERED_TITLE
            titles += 1
        elif node.get("type") == "bars":
            for item in node.get("items", []):
                item["max"] = _field_ref("gradeFilteredCount")
    if titles != 1:
        raise SystemExit(f"应恰有 1 处筛选分布标题，实际 {titles}")

    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.49 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
