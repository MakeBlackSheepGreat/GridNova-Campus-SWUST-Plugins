#!/usr/bin/env python3
"""0.1.102 flows 补丁：A-24 登录成功文案。

基准 v5.1.1 `lib/ui/sources_page.dart:802-808`：登录成功后 `text =
state.statusMessage ?? '登录成功'`，`Navigator.pop()` 关掉 sheet，再 `SnackBar(text)`。

宿主侧通道核对（`lib/ui/external_plugin_page.dart:1549-1560` 的 `_successMessage`）：
成功提示优先取表单面板声明的 `infoTextField`（`_data[smsInfo]`），其次取流程
输出的 `syncSummary` / `message` / `summary`，最后才是通用兜底「操作已完成」。
0.1.101 的 `loginWithSms` 结束在 `clearInfo`（`smsInfo` 写空），因此设备上成功
后只会看到通用兜底文案，不是基准的「登录成功」。

本轮补一条 `emit`：把「登录成功」放到流程输出的 `message` 上。选 `message`
而不是把 `smsInfo` 写成「登录成功」，是为避免 sheet 关掉后 `smsInfo` 留在页面
数据里——重开表单时会多出一行基准里没有的成功提示（基准的 `_info` 是 sheet
本地状态，重开即空）。

失败的文案分支不改：基准 `result.message ?? '登录失败'` 里的 `result.message`
就是 A-35 已对齐的那组判定文案（`lib/auth/unified_auth.dart:427-467`：
「账号或动态码不正确」「登录未通过，请检查手机号与动态码」等），`'登录失败'`
只是消息为 null 时的兜底；v2 运行时的 `PluginFailure` 必带 message，该兜底
分支不可达，故不新增中文文案（详见本轮报告）。
"""

from __future__ import annotations

SUCCESS_MESSAGE = "登录成功"
SUCCESS_VAR = "a24LoginSuccessMessage"
SUCCESS_STEP = "a24EmitLoginSuccess"
ANCHOR_STEP = "clearInfo"


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _steps(document: dict, name: str) -> list:
    flow = _flows(document).get(name)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {name}")
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit(f"流程 {name} 缺少 steps 数组")
    return steps


def _index(steps: list, step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def _patch_login_success_message(document: dict) -> str:
    steps = _steps(document, "loginWithSms")
    if any(step.get("id") in (SUCCESS_VAR, SUCCESS_STEP) for step in steps):
        raise SystemExit("A-24 登录成功文案已存在，拒绝重复补丁")
    anchor = _index(steps, ANCHOR_STEP)
    clear = steps[anchor]
    if clear.get("op") != "set" or clear.get("value") != "" or clear.get("saveAs") != "smsInfoValue":
        raise SystemExit(f"A-24 {ANCHOR_STEP} 形状变化：{clear}")
    if _index(steps, "emitInfo") < anchor:
        raise SystemExit("A-24 emitInfo 早于 clearInfo，流程尾部形状变化")
    steps[anchor + 1 : anchor + 1] = [
        {
            "id": SUCCESS_VAR,
            "op": "set",
            "value": SUCCESS_MESSAGE,
            "saveAs": SUCCESS_VAR,
        },
        {
            "id": SUCCESS_STEP,
            "op": "emit",
            "input": SUCCESS_VAR,
            "saveAs": "message",
        },
    ]
    return "A-24 登录成功输出 message=登录成功（sheet 关掉后由宿主 SnackBar 展示）"


def apply(document: dict) -> str:
    summaries = [_patch_login_success_message(document)]
    return "；".join(summaries)