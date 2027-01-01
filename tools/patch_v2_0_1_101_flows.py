#!/usr/bin/env python3
"""0.1.101 flows 补丁：A-21 登录校验文案 / H-26 综合页保存失败文案。

两组独立补丁，都带重复应用守卫：

1. A-21：短信登录两道校验按 UI 层基准——手机号 `^1[3-9]\d{9}$` 不匹配给
   「请输入正确的 11 位手机号」，动态码由「非空」收紧成基准的
   `trim().length < 4`，文案「请输入短信里的动态码」。
   注意：`sendSmsCode`/`loginWithSms` 是同一份流程同时承担 UI 校验与认证适配器
   两个角色，改文案会让矩阵 A-30/A-31 引用的认证层原文不再逐字命中，见报告。
2. H-26：`saveHub` 三次 `storage_write` 之后回读 `hub_order` 并断言非空。
   宿主对 `FLOW_ASSERTION_FAILED` 是逐字展示 `message`，因此失败时用户看到的
   就是基准原句「综合页设置保存失败，请重试」，而不是错误码。
   追加回读不改变成功路径的输出（`storage_write` 失败会直接抛 STORAGE_*，那条
   走宿主新加的存储错误可读文案）。
"""

from __future__ import annotations

PHONE_MESSAGE = "请输入正确的 11 位手机号"
LEGACY_PHONE_MESSAGE = "手机号格式不正确"
CODE_MESSAGE = "请输入短信里的动态码"
LEGACY_CODE_MESSAGE = "请输入短信动态码"
CODE_PATTERN = "^.{4,}$"
CODE_TRIM_PATTERN = "^\\s*(.*?)\\s*$"
CODE_TRIM_VAR = "a21CodeTrimmed"
HUB_SAVE_MESSAGE = "综合页设置保存失败，请重试"
HUB_READBACK_VAR = "a26SavedHubOrder"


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


def _step(steps: list, step_id: str) -> dict:
    return steps[_index(steps, step_id)]


def _patch_phone_message(document: dict, flow: str, step_id: str) -> str:
    step = _step(_steps(document, flow), step_id)
    if step.get("message") == PHONE_MESSAGE:
        raise SystemExit(f"A-21 {flow}.{step_id} 已是基准文案，拒绝重复补丁")
    if step.get("message") != LEGACY_PHONE_MESSAGE:
        raise SystemExit(
            f"A-21 {flow}.{step_id} 文案非预期：{step.get('message')!r}"
        )
    step["message"] = PHONE_MESSAGE
    return f"{flow}.{step_id}"


def _patch_code_check(document: dict) -> str:
    steps = _steps(document, "loginWithSms")
    if any(step.get("id") == CODE_TRIM_VAR for step in steps):
        raise SystemExit("A-21 动态码长度校验已存在，拒绝重复补丁")
    check = _step(steps, "checkCode")
    if check.get("message") != LEGACY_CODE_MESSAGE:
        raise SystemExit(f"A-21 checkCode 文案非预期：{check.get('message')!r}")
    if "empty" not in check:
        raise SystemExit("A-21 checkCode 不再是空值断言，需重新核对")
    replacement = [
        {
            "id": CODE_TRIM_VAR,
            "op": "extract",
            "input": "code",
            "format": "regex",
            "pattern": CODE_TRIM_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": CODE_TRIM_VAR,
        },
        {
            "id": "checkCode",
            "op": "assert",
            "input": CODE_TRIM_VAR,
            "matches": CODE_PATTERN,
            "message": CODE_MESSAGE,
        },
    ]
    at = _index(steps, "checkCode")
    steps[at : at + 1] = replacement
    return "loginWithSms.checkCode 改 trim 后 >= 4 字（请输入短信里的动态码）"


def _patch_hub_save(document: dict) -> str:
    steps = _steps(document, "saveHub")
    verify_id = "a26VerifyHubOrder"
    assert_id = "a26AssertHubOrder"
    if any(step.get("id") in (verify_id, assert_id) for step in steps):
        raise SystemExit("H-26 saveHub 已含回读校验，拒绝重复补丁")
    if not steps or steps[-1].get("key") != "hub_hidden":
        raise SystemExit("H-26 saveHub 尾部步骤形状变化")
    steps.extend(
        [
            {
                "id": verify_id,
                "op": "storage_read",
                "key": "hub_order",
                "saveAs": HUB_READBACK_VAR,
            },
            {
                "id": assert_id,
                "op": "assert",
                "input": HUB_READBACK_VAR,
                "empty": False,
                "message": HUB_SAVE_MESSAGE,
            },
        ]
    )
    return "H-26 saveHub 写后回读并断言，失败提示「综合页设置保存失败，请重试」"


def apply(document: dict) -> str:
    summaries = [
        _patch_phone_message(document, "sendSmsCode", "w82CheckPhone"),
        _patch_phone_message(document, "loginWithSms", "checkPhone"),
        _patch_code_check(document),
        _patch_hub_save(document),
    ]
    return "；".join(summaries)
