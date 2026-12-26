#!/usr/bin/env python3
"""0.1.67 流程补丁：把宿主通用 ``hasNumericScoreText`` 透传到筛选结果行。

整数百分比 ``creditRatioPercent`` 直接消费宿主快照字段（rounded，切学期不 stale），
本补丁不再从 ``creditRatioText`` 用正则截断百分比。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path


def _steps(flows: dict, flow_id: str) -> list[dict]:
    flow = flows.get(flow_id)
    if not isinstance(flow, dict) or not isinstance(flow.get("steps"), list):
        raise SystemExit(f"缺少流程 {flow_id}")
    return flow["steps"]


def _insert_before_id(steps: list[dict], target_id: str, new_steps: list[dict]) -> None:
    indexes = [i for i, step in enumerate(steps) if step.get("id") == target_id]
    if len(indexes) != 1:
        raise SystemExit(f"步骤 {target_id} 应唯一存在，实际 {len(indexes)}")
    idx = indexes[0]
    steps[idx:idx] = new_steps


def apply(flows_document: dict) -> dict:
    flows = flows_document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json 缺少 flows 对象")

    filter_steps = _steps(flows, "setGradeFilters")
    decorate = next((s for s in filter_steps if s.get("id") == "sgfDecorate57"), None)
    if decorate is None or decorate.get("op") != "map_records":
        raise SystemExit("缺少 sgfDecorate57 map_records 步骤")
    fields = decorate.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("sgfDecorate57 缺少 fields")
    # map_records 只输出 fields 声明的列，这里把宿主快照行上的通用 hasNumericScoreText 保留到
    # gradeFilteredRows，避免筛选后字段丢失导致「分」后缀整列消失。
    fields["hasNumericScoreText"] = {
        "path": "hasNumericScoreText",
        "type": "auto",
        "default": False,
    }
    return {
        "creditRatioPercentFromSnapshot": True,
        "passthroughHasNumericScoreText": True,
    }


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
