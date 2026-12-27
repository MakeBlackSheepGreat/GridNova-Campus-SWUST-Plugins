#!/usr/bin/env python3
"""0.1.88 flows patch: CAS 64-char random prefix password compatibility branch (S-54).

只改 `recoverSessionCaptcha` 的密码准备与提交段，其余全部 flows（含 `.87`
新增的 `detectJwglxtSite`）原样继承。

基准依据（v5.1.1 `lib/net/rsa.dart:147-172` `CasPasswordCipher`）：
- SWUST CAS 登录页不含 `pwdDefaultEncryptSalt`，实测走明文 POST；
- 部分金智部署带 `pwdDefaultEncryptSalt` 时，用 AES-128-CBC（key=iv=16 字符盐、
  PKCS7、base64 密文）加密 `buildPlain(password)`，其中 `buildPlain` 为 64 位
  安全字母数字随机前缀 + 原始密码明文。

声明式 flow 没有条件跳转，使用「候选表 + 条件过滤 + 首行 JSON 取值」实现纯线性分支：
- 仅当提取到恰好 16 字节 ASCII 的盐时才选中 AES 密文行，否则选中原文密码行。
  非 16 字节盐不会进入 AES（`flowAes128CbcEncrypt` 要求 key/iv 严格 16 字节）。
- 即使无盐，分支合并也保证 `submittedPassword88` 与 `password` 完全一致（逐字节）。
- 随机盐与拼接结果不通过 `emit` 导出，也不写入 trace（`random_string` 只记录长度）。
"""

from __future__ import annotations


def _branch_select_steps() -> list[dict]:
    # 使用 map_value 将布尔 hasCasSalt16 直接映射成 aes / plain 文本，再用
    # filter_list(equalsVar) 从 Aes/Plain 两条候选行中选出唯一一行，JSON extract 取值。
    return [
        {
            "id": "casSaltExtract88",
            "op": "extract",
            "input": "casLoginPage",
            "format": "regex",
            "pattern": r"""pwdDefaultEncryptSalt\s*=\s*["']([^"']+)["']""",
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "casPwdSaltRaw88",
        },
        {
            "id": "casSalt16Exact88",
            "op": "extract",
            "input": "casPwdSaltRaw88",
            "format": "regex",
            "pattern": r"^([A-Za-z0-9]{16})$",
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "casPwdSalt16",
        },
        {
            "id": "casSaltFlagRows88",
            "op": "set",
            "value": [{"v": "{{casPwdSalt16}}"}],
            "saveAs": "casSaltFlagRows88",
        },
        {
            "id": "casSaltFlagFilter88",
            "op": "filter_list",
            "input": "casSaltFlagRows88",
            "field": "v",
            "notEmpty": True,
            "saveAs": "casSaltNonEmptyRows88",
        },
        {
            "id": "casSaltFlagCount88",
            "op": "count_list",
            "input": "casSaltNonEmptyRows88",
            "saveNonEmptyAs": "hasCasSalt16",
        },
        {
            "id": "casRandSalt88",
            "op": "random_string",
            "length": 64,
            "saveAs": "casRandPrefix64",
        },
        {
            "id": "casBuildPlain88",
            "op": "set",
            "value": "{{casRandPrefix64}}{{password}}",
            "saveAs": "casBuildPlain88",
        },
        {
            # 无盐时给 crypto 一个 16 字节哑 key，避免 key 长度错误；其输出不会被选入提交值。
            "id": "casAesKeyPickRaw88",
            "op": "set",
            "value": [{"salt": "{{casPwdSalt16}}"}],
            "saveAs": "casAesKeyRawRows88",
        },
        {
            "id": "casAesKeyPickNonEmpty88",
            "op": "filter_list",
            "input": "casAesKeyRawRows88",
            "field": "salt",
            "notEmpty": True,
            "saveAs": "casAesKeyFiltered88",
        },
        {
            "id": "casAesKeyMerged88",
            "op": "map_records",
            "input": "casAesKeyFiltered88",
            "itemsMissingAsEmpty": True,
            "saveAs": "casAesKeyPresent88",
            "fields": {
                "salt": {"path": "salt", "type": "string", "default": ""}
            },
        },
        {
            "id": "casAesKeyDummyRow88",
            "op": "set",
            "value": [{"salt": "0000000000000000"}],
            "saveAs": "casAesKeyDummyRow88",
        },
        {
            "id": "casAesKeyFinalList88",
            "op": "append_list",
            "inputs": ["casAesKeyPresent88", "casAesKeyDummyRow88"],
            "saveAs": "casAesKeyFinalList88",
        },
        {
            "id": "casAesKeyFirst88",
            "op": "extract",
            "input": "casAesKeyFinalList88",
            "format": "json",
            "path": "0.salt",
            "saveAs": "casAesKey88",
        },
        {
            "id": "casAesCipher88",
            "op": "crypto",
            "algorithm": "aes_128_cbc_pkcs7",
            "input": "{{casBuildPlain88}}",
            "key": "{{casAesKey88}}",
            "iv": "{{casAesKey88}}",
            "encoding": "base64",
            "saveAs": "casAesCipher88",
        },
        {
            "id": "casModeSelect88",
            "op": "map_value",
            "input": "hasCasSalt16",
            "values": {"true": "aes", "false": "plain"},
            "saveAs": "casPasswordMode88",
        },
        {
            "id": "casCandidatePlainSet88",
            "op": "set",
            "value": [
                {"mode": "plain", "value": "{{password}}"},
                {"mode": "aes", "value": "{{casAesCipher88}}"},
            ],
            "saveAs": "casCandidates88",
        },
        {
            "id": "casCandidateFilter88",
            "op": "filter_list",
            "input": "casCandidates88",
            "field": "mode",
            "equalsVar": "casPasswordMode88",
            "saveAs": "casChosenRow88",
        },
        {
            "id": "casPasswordExtract88",
            "op": "extract",
            "input": "casChosenRow88",
            "format": "json",
            "path": "0.value",
            "saveAs": "submittedPassword88",
        },
    ]


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict) or not isinstance(
        definitions.get("recoverSessionCaptcha"), dict
    ):
        raise SystemExit("缺少 recoverSessionCaptcha")
    steps = definitions["recoverSessionCaptcha"].get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("recoverSessionCaptcha.steps 缺失")
    if any(str(s.get("id", "")).endswith("88") for s in steps):
        raise SystemExit("recoverSessionCaptcha 已应用 0.1.88 补丁")

    submit = next(
        (
            s
            for s in steps
            if s.get("id") == "r70SubmitLogin" and s.get("op") == "request"
        ),
        None,
    )
    if submit is None or submit.get("form", {}).get("password") != "{{password}}":
        raise SystemExit("r70SubmitLogin.password 契约已变化")
    submit["form"]["password"] = "{{submittedPassword88}}"

    # 提取盐位置紧跟 r70ExtractExecution 之后（登录表单 HTML 已在手、尚未 POST）。
    exec_step = next(
        (
            s
            for s in steps
            if s.get("id") == "r70ExtractExecution"
        ),
        None,
    )
    if exec_step is None:
        raise SystemExit("缺少 r70ExtractExecution")
    index = steps.index(exec_step) + 1
    steps[index:index] = _branch_select_steps()
    return "recoverSessionCaptcha: random_string(64)+buildPlain AES branch, plain default"
