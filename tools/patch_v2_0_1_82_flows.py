#!/usr/bin/env python3
"""0.1.82 CAS 短信登录协议补丁（只改 flows.json）。

对照 v5.1.1 拆分前的 ``lib/auth/unified_auth.dart``：

- ``sendSmsCode``：补 ``getMobileSmsLoginSetting`` 开关与 ``bind`` 门禁，
  手机号文案改「手机号格式不正确」，动态码接口改按原文提取 ``msg``，
  默认「动态码已发送」。
- ``loginWithSms``：手机号/动态码文案对齐，``execution`` 用正则取值并
  在三档兜底里落回 ``e1s1``，补 ``ticket=ST-`` 提取、
  停在 CAS 判失败与 ``_looksLikeLoginPage`` 判定。

视图不变；``views.json`` 由构建脚本原样复制。
"""

from __future__ import annotations

MOBILE_UA_KEY = "w63ReadMobileUa"
LOGIN_URL = (
    "https://cas.swust.edu.cn/authserver/login"
    "?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin"
)
SETTING_URL = "https://cas.swust.edu.cn/authserver/getMobileSmsLoginSetting"

PHONE_MESSAGE = "手机号格式不正确"
CODE_MESSAGE = "请输入短信动态码"
GENERIC_LOGIN_FAILURE = "登录未通过，请检查手机号与动态码"

FLAG_PATTERN = r'"?success"?\s*:\s*(true|false)'
BIND_PATTERN = r'"?bind"?\s*:\s*(true|false)'
MSG_PATTERN = r'"?msg"?\s*:\s*"([^"]*)"'
TICKET_PATTERN = r"ticket=(ST-[^&\s\"']+)"
EXECUTION_PATTERN = r'name=["\']execution["\'][^>]*value=["\']([^"\'$]+)["\']'


def _steps(flow: dict, name: str) -> list[dict]:
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit(f"{name}.steps 缺失")
    return steps


def _index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def _mobile_ua_step() -> dict:
    return {
        "id": MOBILE_UA_KEY,
        "op": "storage_read",
        "key": "ua.mobile",
        "default": (
            "Mozilla/5.0 (Linux; Android 13; NX302J) AppleWebKit/537.36 "
            "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
        ),
        "saveAs": "uaMobile",
    }


def _send_sms_steps() -> list[dict]:
    return [
        _mobile_ua_step(),
        {
            "id": "w82CheckPhone",
            "op": "assert",
            "input": "phone",
            "matches": r"^1[3-9]\d{9}$",
            "message": PHONE_MESSAGE,
        },
        {
            "id": "w82Setting",
            "op": "request",
            "method": "GET",
            "url": SETTING_URL,
            "headers": {
                "User-Agent": "{{uaMobile}}",
                "Referer": LOGIN_URL,
                "Origin": "https://cas.swust.edu.cn",
            },
            "responseType": "text",
            "saveAs": "w82SettingRaw",
        },
        {
            "id": "w82SettingPayload",
            "op": "extract",
            "input": "w82SettingRaw",
            "format": "regex",
            "pattern": FLAG_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "w82SettingSuccessText",
        },
        {
            "id": "w82SettingPayloadGuard",
            "op": "assert",
            "input": "w82SettingSuccessText",
            "notEquals": "",
            "message": "短信登录开关返回了非预期内容",
        },
        {
            "id": "w82SettingEnabledGuard",
            "op": "assert",
            "input": "w82SettingSuccessText",
            "equals": "true",
            "message": "短信登录开关查询失败，请稍后重试",
        },
        {
            "id": "w82SettingBind",
            "op": "extract",
            "input": "w82SettingRaw",
            "format": "regex",
            "pattern": BIND_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "w82SettingBindText",
        },
        {
            "id": "w82SettingBindGuard",
            "op": "assert",
            "input": "w82SettingBindText",
            "equals": "true",
            "message": "移动端短信登录已关闭，请使用电脑端登录",
        },
        {
            "id": "w82SendCode",
            "op": "request",
            "method": "POST",
            "url": "https://cas.swust.edu.cn/authserver/getDynamicCode",
            "headers": {
                "User-Agent": "{{uaMobile}}",
                "Referer": LOGIN_URL,
                "Origin": "https://cas.swust.edu.cn",
            },
            "form": {"mobile": "{{phone}}"},
            "responseType": "text",
            "saveAs": "w82SendRaw",
        },
        {
            "id": "w82SendSuccess",
            "op": "extract",
            "input": "w82SendRaw",
            "format": "regex",
            "pattern": FLAG_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "w82SendSuccessText",
        },
        {
            "id": "w82SendPayloadGuard",
            "op": "assert",
            "input": "w82SendSuccessText",
            "notEquals": "",
            "message": "短信接口返回了非预期内容",
        },
        {
            "id": "w82SendSuccessGuard",
            "op": "assert",
            "input": "w82SendSuccessText",
            "equals": "true",
            "message": "发送失败",
        },
        {
            "id": "w82SendMessage",
            "op": "extract",
            "input": "w82SendRaw",
            "format": "regex",
            "pattern": MSG_PATTERN,
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "w82SendMessageText",
        },
        {
            "id": "setInfo",
            "op": "default_var",
            "input": "w82SendMessageText",
            "default": "动态码已发送",
            "saveAs": "smsInfoValue",
        },
        {"id": "setError", "op": "set", "value": "", "saveAs": "smsErrorValue"},
        {
            "id": "emitInfo",
            "op": "emit",
            "input": "smsInfoValue",
            "saveAs": "smsInfo",
        },
        {
            "id": "emitError",
            "op": "emit",
            "input": "smsErrorValue",
            "saveAs": "smsError",
        },
    ]


def _patch_send_sms_code(flow: dict) -> None:
    flow["steps"] = _send_sms_steps()


def _optional_regex(step_id: str, pattern: str, save_as: str, group: int = 1) -> dict:
    return {
        "id": step_id,
        "op": "extract",
        "input": "loginPage",
        "format": "regex",
        "pattern": pattern,
        "group": group,
        "optional": True,
        "default": "",
        "saveAs": save_as,
    }


def _looks_like_login_steps() -> list[dict]:
    steps: list[dict] = [
        _optional_regex("w82DynamicToken", "dynamicCode", "w82DynamicToken", group=0),
        _optional_regex(
            "w82PasswordToken", r'name=["\']password["\']', "w82PasswordToken", group=0
        ),
        _optional_regex("w82LmToken", r'name=["\']lm["\']', "w82LmToken", group=0),
        {
            "id": "w82FieldSeed",
            "op": "set",
            "value": [
                {"hit": "{{w82DynamicToken}}"},
                {"hit": "{{w82PasswordToken}}"},
            ],
            "saveAs": "w82FieldSeed",
        },
        {
            "id": "w82FieldHits",
            "op": "filter_list",
            "input": "w82FieldSeed",
            "field": "hit",
            "notEmpty": True,
            "saveAs": "w82FieldHits",
        },
        {
            "id": "w82FieldFlag",
            "op": "count_list",
            "input": "w82FieldHits",
            "saveNonEmptyAs": "w82LoginFieldFlag",
        },
        {
            "id": "w82LmSeed",
            "op": "set",
            "value": [{"hit": "{{w82LmToken}}"}],
            "saveAs": "w82LmSeed",
        },
        {
            "id": "w82LmHits",
            "op": "filter_list",
            "input": "w82LmSeed",
            "field": "hit",
            "notEmpty": True,
            "saveAs": "w82LmHits",
        },
        {
            "id": "w82LmFlag",
            "op": "count_list",
            "input": "w82LmHits",
            "saveNonEmptyAs": "w82LoginLmFlag",
        },
        {
            "id": "w82LooksKey",
            "op": "set",
            "value": "{{w82LoginFieldFlag}}|{{w82LoginLmFlag}}",
            "saveAs": "w82LooksKey",
        },
        {
            "id": "w82LooksCombine",
            "op": "map_value",
            "input": "w82LooksKey",
            "values": {"true|true": True},
            "default": False,
            "saveAs": "w82LooksLikeLogin",
        },
        {
            "id": "w82LooksGuard",
            "op": "assert",
            "input": "w82LooksLikeLogin",
            "equals": False,
            "message": GENERIC_LOGIN_FAILURE,
        },
    ]
    # 结果页的字段判定要读登录结果，而不是登录页。
    for step in steps:
        if step["op"] == "extract":
            step["input"] = "loginResult"
    return steps


def _patch_login_with_sms(flow: dict) -> None:
    steps = _steps(flow, "loginWithSms")
    for step in steps:
        if step.get("id") == "checkPhone":
            step["message"] = PHONE_MESSAGE
        elif step.get("id") == "checkCode":
            step.pop("matches", None)
            step["empty"] = False
            step["message"] = CODE_MESSAGE
        elif step.get("id") == "extractExecution":
            if step.get("format") != "html":
                raise SystemExit("loginWithSms.extractExecution 结构已变化")
            step.clear()
            step.update(
                {
                    "id": "w82ExecutionScraped",
                    "op": "extract",
                    "input": "loginPage",
                    "format": "regex",
                    "pattern": EXECUTION_PATTERN,
                    "group": 1,
                    "optional": True,
                    "default": "",
                    "saveAs": "w82ExecutionScraped",
                }
            )
            index = _index_of(steps, "w82ExecutionScraped")
            steps.insert(
                index + 1,
                {
                    "id": "w82Execution",
                    "op": "fallback_value",
                    "input": "w82ExecutionScraped",
                    "fallback": "e1s1",
                    "saveAs": "execution",
                },
            )
        elif step.get("id") == "rejectLoginForm":
            steps.remove(step)
            insert_at = _index_of(steps, "rejectCaptcha") + 1
            inserted = _looks_like_login_steps() + [
                {
                    "id": "w82CasStayGuard",
                    "op": "assert",
                    "input": "finalUrl",
                    "notContains": "cas.swust.edu.cn",
                    "message": GENERIC_LOGIN_FAILURE,
                },
                {
                    "id": "w82Ticket",
                    "op": "extract",
                    "input": "finalUrl",
                    "format": "regex",
                    "pattern": TICKET_PATTERN,
                    "group": 1,
                    "optional": True,
                    "default": "",
                    "saveAs": "w82TicketText",
                },
                {
                    "id": "w82TicketEmit",
                    "op": "emit",
                    "input": "w82TicketText",
                    "saveAs": "loginTicket",
                },
            ]
            steps[insert_at:insert_at] = inserted
            return
    raise SystemExit("loginWithSms 未找到 rejectLoginForm，补丁未应用")


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")
    send_sms = definitions.get("sendSmsCode")
    login = definitions.get("loginWithSms")
    if not isinstance(send_sms, dict) or not isinstance(login, dict):
        raise SystemExit("缺少 sendSmsCode 或 loginWithSms 流程")
    send_steps = _steps(send_sms, "sendSmsCode")
    if any(step.get("id") == "w82CheckPhone" for step in send_steps):
        raise SystemExit("sendSmsCode 已应用 0.1.82 补丁")
    if any(step.get("id") == "w82CasStayGuard" for step in _steps(login, "loginWithSms")):
        raise SystemExit("loginWithSms 已应用 0.1.82 补丁")

    _patch_send_sms_code(send_sms)
    _patch_login_with_sms(login)
    return "sendSmsCode 重写（开关/bind/msg）；loginWithSms 补 execution 兜底、ticket、CAS 停留与登录页判定"
