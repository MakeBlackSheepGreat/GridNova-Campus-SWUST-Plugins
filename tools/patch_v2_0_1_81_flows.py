#!/usr/bin/env python3
"""0.1.81 flow patch: merge .75/.76 flows and align grade display fields."""
from __future__ import annotations

import importlib.util
from pathlib import Path

HERE = Path(__file__).resolve().parent


def _load(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    if spec is None or spec.loader is None:
        raise SystemExit(f"cannot load {filename}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _find_step(steps: list, step_id: str) -> tuple[int, dict]:
    for i, step in enumerate(steps):
        if step.get("id") == step_id:
            return i, step
    raise SystemExit(f"missing flow step {step_id}")


def _credit_pct_steps(prefix: str) -> list[dict]:
    return [
        {
            "id": f"{prefix}PctFormat",
            "op": "format_number",
            "input": "creditRatio",
            "decimals": 0,
            "trimZeros": True,
            "multiplier": 100,
            "saveAs": "creditRatioPercentPlan",
        },
        {
            "id": f"{prefix}PctEmit",
            "op": "emit",
            "input": "creditRatioPercentPlan",
            "saveAs": "creditRatioPercentPlan",
        },
    ]


def _patch_refresh_academics(flow: dict) -> None:
    steps = flow["steps"]
    cs_idx, _ = _find_step(steps, "cs")
    if not any(s.get("id") == "c81PctFormat" for s in steps):
        steps[cs_idx + 1:cs_idx + 1] = _credit_pct_steps("c81")
    if not any(s.get("op") == "emit" and s.get("saveAs") == "w62WeightedText" for s in steps):
        steps.append({
            "id": "w62EmitWeightedText81",
            "op": "emit",
            "input": "w62WeightedText",
            "saveAs": "w62WeightedText",
        })


def _patch_set_grade_semester(flow: dict) -> None:
    steps = flow["steps"]
    if not any(s.get("op") == "emit" and s.get("saveAs") == "w62WeightedText" for s in steps):
        idx, _ = _find_step(steps, "w62WeightedText")
        steps.insert(idx + 1, {
            "id": "w62EmitWeightedText81",
            "op": "emit",
            "input": "w62WeightedText",
            "saveAs": "w62WeightedText",
        })


def _patch_set_grade_filters(flow: dict) -> None:
    steps = flow["steps"]
    _, deco = _find_step(steps, "sgfDecorate57")
    # Snapshot metaLine is "courseType · credit 学分 · 绩点 gp" (or "credit 学分 · 绩点 gp").
    # v5.1.1 row subtitle omits courseType (tags already show it).
    deco["fields"]["metaLine"] = {
        "path": "metaLine",
        "type": "string",
        "regex": r"^(?:[^·]+·\s*)?(\d+(?:\.\d+)?\s+学分(?:\s+·\s+绩点\s+.+)?)$",
        "group": 1,
        "default": "",
    }


def apply(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json missing flows")
    f75 = _load("patch_v2_0_1_75_flows_81", "patch_v2_0_1_75_flows.py")
    f76 = _load("patch_v2_0_1_76_flows_81", "patch_v2_0_1_76_flows.py")
    s75 = f75.apply(document)
    s76 = f76.apply(document)
    _patch_refresh_academics(flows["refreshAcademics"])
    _patch_set_grade_semester(flows["setGradeSemester"])
    _patch_set_grade_filters(flows["setGradeFilters"])
    return {
        "merged75": s75,
        "merged76Flows": s76["flows"],
        "metaLineTrimmed": True,
    }
