#!/usr/bin/env python3
"""0.1.65 流程补丁：登录服务端错误文案提取（v5.1.1 A-38）。

背景
----
v5.1.1 的 ``_errorText`` 按固定顺序从登录失败页取服务端文案：

    #msg / .alert-danger / .error / #errorDiv / .authError /
    #errormsg / #mobileError / .auth_error / .error-msg

当前 ``loginWithSms`` 在提交后直接用 ``rejectLoginForm`` 断言失败，文案固定为
``账号或动态码不正确``，既没有读取页面错误节点，也没有区分空响应、非 HTML
响应和选择器不匹配。

做法
----
只改 ``flows.json`` 的 ``loginWithSms``，在 ``submitLogin`` 与
``rejectLoginForm`` 之间插入八步：

1. ``w65ErrorRowsPrimary`` / ``w65ErrorRowsLast``：``parse_html_records``
   以 ``body`` 为记录根。宿主字段选择器上限是 8 项，因此前 8 个选择器放
   第一段，``.error-msg`` 单独放第二段；两段都只在命中时产生文本，不命中
   保存 ``null``。
2. ``w65ErrorRowsAll`` / ``w65ErrorHits``：合并两段后按 ``errorText``
   非空过滤，保留选择器优先序。
3. ``w65GenericRows`` / ``w65ErrorRows``：在命中记录后追加一条通用错误，
   没有命中时它就落到第一行。
4. ``w65ErrorJson`` / ``w65ErrorSafe``：从记录 ``0.errorText`` 取字符串，
   再用 ``fallback_value`` 把空值/纯空白收敛到同一个通用错误，保存为
   ``smsErrorValue``。

``rejectLoginForm`` 的断言文案改为同一个通用错误，避免继续把服务端返回的
其他失败（验证码、账号锁定、系统异常等）误报成「账号或动态码不正确」。
HTTP 非 2xx 仍由宿主 ``request`` 在解析前抛出 ``FLOW_HTTP_STATUS``，不会被
本补丁吞掉或改写成通用错误。

边界
----
* 只改 ``loginWithSms``；其他流程、``views.json``、``manifest.json`` 不动；
* 不访问网络、不读 ``captures``、不写 ``catalog.json``、不签名；
* 不改变成功路径的 emit 与 UA 轮换顺序。

幂等
----
重复执行字节一致：八个步骤已存在且逐字段相同则复用；部分存在、位置不对或
内容不同直接报错，不做猜测。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_65_auth_error.py \
        --target <0.1.65目录>
    python .../patch_v2_0_1_65_auth_error.py --target <目录> --check
"""

from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path

FLOW_ID = "loginWithSms"
SUBMIT_STEP = "submitLogin"
REJECT_STEP = "rejectLoginForm"
PRIMARY_STEP = "w65ErrorRowsPrimary"
LAST_STEP = "w65ErrorRowsLast"
MERGE_STEP = "w65ErrorRowsAll"
HIT_STEP = "w65ErrorHits"
GENERIC_STEP = "w65GenericRows"
ROWS_STEP = "w65ErrorRows"
JSON_STEP = "w65ErrorJson"
SAFE_STEP = "w65ErrorSafe"
ERROR_FIELD = "errorText"
ERROR_VAR = "smsErrorValue"
GENERIC_ERROR = "登录未通过，请检查手机号与动态码"

ERROR_SELECTORS_PRIMARY = (
    "#msg",
    ".alert-danger",
    ".error",
    "#errorDiv",
    ".authError",
    "#errormsg",
    "#mobileError",
    ".auth_error",
)
ERROR_SELECTOR_LAST = ".error-msg"
ERROR_SELECTORS = ERROR_SELECTORS_PRIMARY + (ERROR_SELECTOR_LAST,)


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_json(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def build_steps() -> list[dict]:
    return [
        {
            "id": PRIMARY_STEP,
            "op": "parse_html_records",
            "input": "loginResult",
            "itemSelector": ["body"],
            "allowEmpty": True,
            "saveAs": "w65LoginErrorRowsPrimary",
            "fields": {
                ERROR_FIELD: {
                    "selectors": list(ERROR_SELECTORS_PRIMARY),
                    "textFallback": True,
                    "optional": True,
                }
            },
        },
        {
            "id": LAST_STEP,
            "op": "parse_html_records",
            "input": "loginResult",
            "itemSelector": ["body"],
            "allowEmpty": True,
            "saveAs": "w65LoginErrorRowsLast",
            "fields": {
                ERROR_FIELD: {
                    "selectors": [ERROR_SELECTOR_LAST],
                    "textFallback": True,
                    "optional": True,
                }
            },
        },
        {
            "id": MERGE_STEP,
            "op": "append_list",
            "inputs": ["w65LoginErrorRowsPrimary", "w65LoginErrorRowsLast"],
            "saveAs": "w65LoginErrorRowsAll",
        },
        {
            "id": HIT_STEP,
            "op": "filter_list",
            "input": "w65LoginErrorRowsAll",
            "field": ERROR_FIELD,
            "notEmpty": True,
            "saveAs": "w65LoginErrorHits",
        },
        {
            "id": GENERIC_STEP,
            "op": "set",
            "value": [{ERROR_FIELD: GENERIC_ERROR}],
            "saveAs": "w65LoginGenericRows",
        },
        {
            "id": ROWS_STEP,
            "op": "append_list",
            "inputs": ["w65LoginErrorHits", "w65LoginGenericRows"],
            "saveAs": "w65LoginErrorRows",
        },
        {
            "id": JSON_STEP,
            "op": "extract",
            "input": "w65LoginErrorRows",
            "format": "json",
            "path": f"0.{ERROR_FIELD}",
            "saveAs": "w65LoginErrorText",
        },
        {
            "id": SAFE_STEP,
            "op": "fallback_value",
            "input": "w65LoginErrorText",
            "fallback": GENERIC_ERROR,
            "saveAs": ERROR_VAR,
        },
    ]


def _find_once(steps: list[dict], step_id: str, flow_name: str) -> int:
    found = [index for index, step in enumerate(steps) if step.get("id") == step_id]
    if len(found) != 1:
        raise SystemExit(f"{flow_name}.{step_id} 应恰好出现 1 次，实际 {len(found)} 次")
    return found[0]


def _patch_flow(flow: dict) -> dict:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{FLOW_ID} 缺少 steps")

    submit_index = _find_once(steps, SUBMIT_STEP, FLOW_ID)
    reject_index = _find_once(steps, REJECT_STEP, FLOW_ID)
    if reject_index <= submit_index:
        raise SystemExit(f"{FLOW_ID}.{REJECT_STEP} 必须位于 {SUBMIT_STEP} 之后")

    expected = build_steps()
    expected_ids = [step["id"] for step in expected]
    existing = [
        index for index, step in enumerate(steps) if step.get("id") in expected_ids
    ]

    if existing:
        if len(existing) != len(expected):
            raise SystemExit(f"{FLOW_ID} 中 A-38 步骤只存在一部分，拒绝补齐")
        actual = [steps[index] for index in existing]
        if actual != expected:
            raise SystemExit(f"{FLOW_ID} 中 A-38 步骤已存在但内容不同")
        start = submit_index + 1
        if existing != list(range(start, start + len(expected))):
            raise SystemExit(f"{FLOW_ID} 中 A-38 步骤位置不正确")
        inserted = False
    else:
        steps[submit_index + 1 : submit_index + 1] = copy.deepcopy(expected)
        reject_index += len(expected)
        inserted = True

    reject = steps[reject_index]
    if reject.get("op") != "assert":
        raise SystemExit(f"{FLOW_ID}.{REJECT_STEP} 不是 assert")
    if reject.get("input") != "loginResult":
        raise SystemExit(f"{FLOW_ID}.{REJECT_STEP}.input 不是 loginResult")
    if reject.get("notContains") != "dynamicCode":
        raise SystemExit(f"{FLOW_ID}.{REJECT_STEP}.notContains 不是 dynamicCode")
    old_message = reject.get("message")
    if old_message not in (None, "账号或动态码不正确", GENERIC_ERROR):
        raise SystemExit(f"{FLOW_ID}.{REJECT_STEP}.message 非预期：{old_message}")
    reject["message"] = GENERIC_ERROR

    after = [steps[submit_index + 1 + offset] for offset in range(len(expected))]
    if after != expected:
        raise SystemExit(f"{FLOW_ID} 补丁后 A-38 步骤顺序异常")
    if steps[reject_index] is not reject:
        raise SystemExit(f"{FLOW_ID} 补丁后断言位置异常")
    if sum(1 for step in steps if step.get("id") in expected_ids) != len(expected):
        raise SystemExit(f"{FLOW_ID} 补丁后 A-38 步骤数量异常")

    return {
        "flow": FLOW_ID,
        "inserted": inserted,
        "submit": SUBMIT_STEP,
        "reject": REJECT_STEP,
        "steps": expected_ids,
        "selectors": len(ERROR_SELECTORS),
        "generic": GENERIC_ERROR,
    }


def apply(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json 缺少 flows 对象")
    flow = flows.get(FLOW_ID)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {FLOW_ID}")
    return _patch_flow(flow)


def patch_file(target: Path, *, check: bool) -> dict:
    path = target / "flows.json"
    if not path.is_file():
        raise SystemExit(f"缺少 {path}")
    document = load_json(path)
    summary = apply(document)
    text = dump_json(document)
    if check:
        if path.read_text(encoding="utf-8") != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        return summary
    if path.read_text(encoding="utf-8") != text:
        path.write_text(text, encoding="utf-8", newline="\n")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.65 版本目录")
    parser.add_argument("--check", action="store_true", help="只比较，不写目标目录")
    args = parser.parse_args()
    summary = patch_file(Path(args.target), check=args.check)
    action = "reused" if not summary["inserted"] else "inserted"
    print(
        f"{summary['flow']}: {action} {len(summary['steps'])} steps, "
        f"{summary['selectors']} selectors, generic={summary['generic']}"
    )


if __name__ == "__main__":
    main()
