#!/usr/bin/env python3
"""0.1.68 流程补丁：给四个考试行重映射步骤追加 ``startOnlyMark68`` 哨兵字段。

``startOnlyMark68`` 仅在「有开始时刻、无有效结束时间」时非空，供 E-29 第三分支
「开始时刻 开始 · 结束待定」单层 ``when`` 渲染，避免视图深层嵌套超过 12 层。
字段数由 ``.67`` 的 31 增至 32（达到 ``map_records`` 上限，不再增加其他字段）。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

EXAM_STEP_IDS = (
    "examBadge52Ongoing",
    "examBadge52Upcoming",
    "examBadge52Pending",
    "examBadge52Finished",
)
START_ONLY_SPEC = {
    "value": "{{startMark52}}|{{endRaw52}}",
    "regex": r"^([^|]+)\|$",
    "group": 1,
    "type": "string",
    "default": "",
}


def apply(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict) or "refreshAcademics" not in flows:
        raise SystemExit("flows.json 缺少 refreshAcademics")
    steps = flows["refreshAcademics"].get("steps", [])
    by_id = {step.get("id"): step for step in steps}
    patched = 0
    for step_id in EXAM_STEP_IDS:
        step = by_id.get(step_id)
        if not step or step.get("op") != "map_records":
            raise SystemExit(f"缺少考试重映射步骤 {step_id}")
        fields = step.get("fields")
        if not isinstance(fields, dict):
            raise SystemExit(f"{step_id} 缺少 fields")
        if "startOnlyMark68" not in fields:
            if len(fields) + 1 > 32:
                raise SystemExit(f"{step_id} 字段数超限：{len(fields) + 1}")
            fields["startOnlyMark68"] = dict(START_ONLY_SPEC)
        patched += 1
    ex = by_id.get("ex")
    if not ex or ex.get("saveNextSemesterLineAs") != "nextExamSemesterLine":
        raise SystemExit("exam_overview 缺少 nextExamSemesterLine 输出")
    return {"patchedExamSteps": patched, "startOnlyMark68Fields": 32}


def dump_flows(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    path = Path(args.target).resolve() / "flows.json"
    original = path.read_text(encoding="utf-8")
    document = json.loads(original)
    summary = apply(document)
    text = dump_flows(document)
    if args.check:
        if original != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        print(f"check ok: {path} {summary}")
    else:
        path.write_text(text, encoding="utf-8", newline="\n")
        print(f"patched: {path} {summary}")


if __name__ == "__main__":
    main()
