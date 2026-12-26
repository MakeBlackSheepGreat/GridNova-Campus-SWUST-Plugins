#!/usr/bin/env python3
"""0.1.62 流程补丁：加权平均分空值口径（v5.1.1 G-14）。

背景
----
v5.1.1 的统计卡对加权平均分有明确兜底：``weightedAverage <= 0`` 时显示
``--``（``lib/ui/grades_page.dart:846-852``）。宿主 ``grade_stats``
（``lib/plugins/runtime/grade_metrics.dart:103``）直接输出
``weightedAverage.toStringAsFixed(1)``，没有兜底，因此当范围内只有文字成绩
或空成绩时，插件页面会显示 ``0.0``。

``grade_stats`` 是宿主能力，本切片不改宿主：插件在流程侧补一个文本归一步骤，
用现有 ``extract`` 的正则 + ``optional``/``default`` 能力把 ``0``/``0.0`` 归到
``--``，其余值原样透传：

* 命中 ``^(?!0(?:\\.0+)?$)([\\s\\S]+)$`` 时取第 1 组（原文本）；
* ``0`` / ``0.0`` / ``0.00`` 因负向先行断言不匹配，走 ``default: "--"``。

影响范围
--------
只改两个会向视图输出 ``statsWeightedText`` 的流程，每个流程两处：

1. 在 ``grade_stats`` 步骤之后插入 ``w62WeightedText`` 归一化步骤；
2. 把对应的 ``emit`` 步骤 ``input`` 改为 ``w62WeightedText``，
   ``saveAs`` 仍是 ``statsWeightedText``（视图绑定名不变）。

``gradeScope`` 的 ``gs53WeightedText`` 与 ``gradeInsights`` 的
``gi54WeightedText`` 当前没有任何视图绑定，本切片不动它们，避免扩大改动面。

幂等与安全
----------
* 重复执行字节一致；已存在同值步骤视为通过，异值报错；
* 不改 ``views.json``、不改 ``manifest.json``、不访问网络、不读 ``captures``；
* 只接受 ``grade_stats`` + ``emit`` 结构完全符合预期的流程，否则报错退出。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_62_flows.py --target <0.1.62目录>
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

TARGET_FLOWS = ("refreshAcademics", "setGradeSemester")
STATS_OP = "grade_stats"
TEXT_VAR = "statsWeightedText"
STEP_ID = "w62WeightedText"
PATTERN = "^(?!0(?:\\.0+)?$)([\\s\\S]+)$"
DEFAULT_TEXT = "--"


def load_flows(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_flows(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def transform_step() -> dict:
    return {
        "id": STEP_ID,
        "op": "extract",
        "input": TEXT_VAR,
        "format": "regex",
        "pattern": PATTERN,
        "group": 1,
        "optional": True,
        "default": DEFAULT_TEXT,
        "saveAs": STEP_ID,
    }


def _patch_flow(name: str, flow: dict) -> dict:
    """返回该流程的补丁结果描述；结构不符时抛 SystemExit。"""

    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{name} 缺少 steps")
    ids = [step.get("id") for step in steps]

    stats_index = None
    for index, step in enumerate(steps):
        if step.get("op") == STATS_OP:
            if stats_index is not None:
                raise SystemExit(f"{name} 出现多个 {STATS_OP}，拒绝推断")
            if step.get("saveWeightedAverageTextAs") != TEXT_VAR:
                raise SystemExit(
                    f"{name}.{step.get('id')} 的 saveWeightedAverageTextAs 不是 {TEXT_VAR}"
                )
            stats_index = index
    if stats_index is None:
        raise SystemExit(f"{name} 缺少 {STATS_OP} 步骤")

    emit_indexes = [
        index
        for index, step in enumerate(steps)
        if step.get("op") == "emit" and step.get("saveAs") == TEXT_VAR
    ]
    if len(emit_indexes) != 1:
        raise SystemExit(f"{name} 中 {TEXT_VAR} 的 emit 步骤应恰好 1 个")
    emit_index = emit_indexes[0]
    if emit_index < stats_index:
        raise SystemExit(f"{name} 中 {TEXT_VAR} 的 emit 位于 {STATS_OP} 之前")

    emit_step = steps[emit_index]
    if emit_step.get("input") not in (TEXT_VAR, STEP_ID):
        raise SystemExit(
            f"{name}.{emit_step.get('id')} 的 input 既不是 {TEXT_VAR} 也不是 {STEP_ID}"
        )

    existing = [index for index, step in enumerate(steps) if step.get("id") == STEP_ID]
    if existing:
        if len(existing) != 1:
            raise SystemExit(f"{name} 中 {STEP_ID} 出现多次")
        current = steps[existing[0]]
        if current != transform_step():
            raise SystemExit(f"{name}.{STEP_ID} 已存在且内容不同：{current}")
        if existing[0] != stats_index + 1:
            raise SystemExit(f"{name}.{STEP_ID} 不在 {STATS_OP} 之后")
    else:
        steps.insert(stats_index + 1, transform_step())
        if emit_index > stats_index:
            emit_index += 1

    emit_step = steps[emit_index]
    emit_step["input"] = STEP_ID

    # 结构复核：归一化步骤紧跟在 grade_stats 之后，emit 读归一化结果。
    expected = steps[stats_index + 1]
    if expected.get("id") != STEP_ID:
        raise SystemExit(f"{name} 补丁后 {STEP_ID} 位置不正确")
    if steps[emit_index].get("saveAs") != TEXT_VAR:
        raise SystemExit(f"{name} 补丁后 emit 的 saveAs 不再是 {TEXT_VAR}")
    if sum(1 for step in steps if step.get("id") == STEP_ID) != 1:
        raise SystemExit(f"{name} 中 {STEP_ID} 步骤数量异常")
    return {
        "flow": name,
        "stats_step": steps[stats_index].get("id"),
        "emit_step": steps[emit_index].get("id"),
        "inserted": not existing,
    }


def apply(document: dict) -> list[dict]:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json 缺少 flows 对象")
    results = []
    for name in TARGET_FLOWS:
        flow = flows.get(name)
        if not isinstance(flow, dict):
            raise SystemExit(f"缺少流程 {name}")
        results.append(_patch_flow(name, flow))
    return results


def patch_file(target: Path, *, check: bool) -> list[dict]:
    path = target / "flows.json"
    if not path.is_file():
        raise SystemExit(f"缺少 {path}")
    document = load_flows(path)
    results = apply(document)
    text = dump_flows(document)
    if check:
        if path.read_text(encoding="utf-8") != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        return results
    if path.read_text(encoding="utf-8") != text:
        path.write_text(text, encoding="utf-8", newline="\n")
    return results


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.62 版本目录")
    parser.add_argument("--check", action="store_true", help="只比较，不写目标目录")
    args = parser.parse_args()
    target = Path(args.target).resolve()
    results = patch_file(target, check=args.check)
    print(("check ok" if args.check else "patched") + f": {target}")
    for item in results:
        action = "inserted" if item["inserted"] else "reused"
        print(
            f"  {item['flow']}: {item['stats_step']} -> {STEP_ID} -> {item['emit_step']} ({action})"
        )


if __name__ == "__main__":
    main()
