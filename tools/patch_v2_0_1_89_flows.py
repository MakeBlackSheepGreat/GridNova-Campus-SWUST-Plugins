#!/usr/bin/env python3
"""0.1.89 flows patch: S-02 站点探测的 JSON 提取缺失回退（`extract.optional`）。

只改 `detectJwglxtSite` 的四个证据提取步骤，其余 38 个 flows（含 `.87` 的
`detectJwglxtSite` 其余步骤、`.88` 的 CAS 口令分支）原样继承。

基准依据（v5.1.1 `lib/fetch/jwglxt.dart:58-82` `JwglxtAdapter.detect`）：探测
结果只有「拿到页面」和「拿不到页面」两种结局，识别本身不应因为结果对象少字段
而整体失败。宿主 `fetch_urls` 目前总是写全 `label/url/status/body/finalUrl/ok/error`
七个键，但这条七键形状是宿主契约、不是插件可校验的不变量；插件若在解析期依赖
某个键必然存在，一旦宿主收窄字段或页面条目来源变化，整个识别流程会以
`FLOW_EXTRACT_NOT_FOUND` 中断，连「离线」这个结论都输出不了。

因此本切片把这四个提取显式声明为可选，并给出与「无探测结果」一致的中性缺省：

- `s02ProbeStatus` → `0`
- `s02ProbeOk` → `false`
- `s02ProbeFinalUrl` → `""`
- `s02ProbeBody` → `""`

`s02ProbeUrl` 刻意不改成可选：它回显的是流程自己在 `s02ProbeTargets` 里声明的
目标地址，缺失代表入参本身被改坏，保持硬失败更容易定位问题。

缺省值与 `fetch_urls` 在传输失败/URL 非法时自己写的中性行一致，所以「页面缺失」
和「探测失败」在 `s02StateKey` 里落到同一个状态（`false|false` → `offline`），
不会出现新的可视化状态。依赖 `extract.optional` + `format: json` 的插件
`hostRange` 下限需要宿主协议 1.24.0。
"""

from __future__ import annotations

import copy

FLOW_ID = "detectJwglxtSite"

# 步骤 id → 缺失时的缺省值；顺序即补丁顺序，便于报告稳定复现。
EXTRACT_DEFAULTS: dict[str, object] = {
    "s02ProbeStatus": 0,
    "s02ProbeOk": False,
    "s02ProbeFinalUrl": "",
    "s02ProbeBody": "",
}


def _patched_step(step: dict, default: object) -> dict:
    if step.get("op") != "extract":
        raise SystemExit(f"{step.get('id')} 不是 extract 步骤：{step.get('op')}")
    if step.get("format") != "json":
        raise SystemExit(f"{step.get('id')} 不是 json 提取：{step.get('format')}")
    if "path" not in step:
        raise SystemExit(f"{step.get('id')} 缺少 path")
    if "optional" in step or "default" in step:
        raise SystemExit(f"{step.get('id')} 已应用 extract.optional 补丁")
    if "saveAs" not in step:
        raise SystemExit(f"{step.get('id')} 缺少 saveAs")
    rebuilt: dict = {}
    for key, value in step.items():
        rebuilt[key] = value
        if key == "path":
            rebuilt["optional"] = True
            rebuilt["default"] = default
    return rebuilt


def apply(flows_document: dict) -> str:
    flows = flows_document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    flow = flows.get(FLOW_ID)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {FLOW_ID}")
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit(f"{FLOW_ID} 缺少 steps")

    by_id = {step.get("id"): step for step in steps if isinstance(step, dict)}
    missing = [key for key in EXTRACT_DEFAULTS if key not in by_id]
    if missing:
        raise SystemExit(f"{FLOW_ID} 缺少待补丁步骤：{', '.join(missing)}")

    before = copy.deepcopy(steps)
    for step_id, default in EXTRACT_DEFAULTS.items():
        target = by_id[step_id]
        patched = _patched_step(target, default)
        index = steps.index(target)
        steps[index] = patched
        by_id[step_id] = patched

    changed = [
        step.get("id")
        for step, original in zip(steps, before)
        if step != original
    ]
    if changed != list(EXTRACT_DEFAULTS):
        raise SystemExit(f"补丁影响面超出预期：{changed}")
    if len(steps) != len(before):
        raise SystemExit("补丁改变了步骤数量")

    return f"{FLOW_ID} extract.optional={len(EXTRACT_DEFAULTS)} steps={len(steps)}"
