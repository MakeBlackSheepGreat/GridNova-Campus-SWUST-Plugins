#!/usr/bin/env python3
"""0.1.78 needCaptcha flow patch.

Turns the graphic-captcha dead end of the sync and SMS-login flows into a
declared state: every source probe records ``captcha_<source>`` plus a
captcha-specific ``detail_<source>``, ``refreshSources`` re-exports the flag,
and ``recoverSessionCaptcha`` clears it after a verified CAS session.

Only syncJwglxtLight, syncJwglxtFull, syncAexpLight, syncAexpFull,
syncMatrixFull, loginWithSms, refreshSources and recoverSessionCaptcha change.
Every other flow stays byte-for-byte equivalent.
"""

from __future__ import annotations

PLAIN_DETAIL = "登录状态已失效，请重新验证手机号"
CAPTCHA_DETAIL = (
    "需要验证码：统一身份认证要求图形验证码，请点「验证码恢复登录」完成认证"
)
CAPTCHA_IMG_PATTERN = (
    '<img[^>]*(?:[sS][rR][cC]|[iI][dD]|[cC][lL][aA][sS][sS])'
    '=["\'][^"\']*[cC][aA][pP][tT][cC][hH][aA]'
)
LOGIN_CAPTCHA_PATTERN = (
    "(?:请输入验证码|"
    '<img[^>]*(?:[sS][rR][cC]|[iI][dD]|[cC][lL][aA][sS][sS])'
    '=["\'][^"\']*[cC][aA][pP][tT][cC][hH][aA])'
)

SOURCES = (
    {
        "source": "jwglxt",
        "title": "Jwglxt",
        "flows": ("syncJwglxtLight", "syncJwglxtFull"),
        "probe": "probeSession",
        "probe_var": "sessionPage",
        "detail_sets": (
            "setjwglxtPreRequireSessionHostDetail",
            "setjwglxtPreRequireSessionNoLoginDetail",
        ),
        "emit": "jwglxtNeedCaptcha",
    },
    {
        "source": "aexp",
        "title": "Aexp",
        "flows": ("syncAexpLight", "syncAexpFull"),
        "probe": "aexpCas",
        "probe_var": "aexpCasPage",
        "detail_sets": ("setaexpPreAexpCasLandingDetail",),
        "emit": "aexpNeedCaptcha",
    },
    {
        "source": "matrix",
        "title": "Matrix",
        "flows": ("syncMatrixFull",),
        "probe": "matrixCas",
        "probe_var": "matrixPortalHtml",
        "detail_sets": (
            "setmatrixPreMatrixCasLandingDetail",
            "setmatrixPreMatrixNoLoginDetail",
        ),
        "emit": "matrixNeedCaptcha",
    },
)


def _template(name: str) -> str:
    return "{{" + name + "}}"


def _captcha_steps(prefix: str, probe_var: str, storage_key: str) -> list[dict]:
    token = f"{prefix}CaptchaToken"
    return [
        {
            "id": f"{prefix}CaptchaToken",
            "op": "extract",
            "input": probe_var,
            "format": "regex",
            "pattern": CAPTCHA_IMG_PATTERN,
            "group": 0,
            "optional": True,
            "default": "",
            "saveAs": token,
        },
        {
            "id": f"{prefix}CaptchaSeed",
            "op": "set",
            "value": [{"hit": _template(token)}],
            "saveAs": f"{prefix}CaptchaSeed",
        },
        {
            "id": f"{prefix}CaptchaHits",
            "op": "filter_list",
            "input": f"{prefix}CaptchaSeed",
            "field": "hit",
            "notEmpty": True,
            "saveAs": f"{prefix}CaptchaHits",
        },
        {
            "id": f"{prefix}CaptchaFlag",
            "op": "count_list",
            "input": f"{prefix}CaptchaHits",
            "saveNonEmptyAs": f"{prefix}CaptchaFlag",
        },
        {
            "id": f"{prefix}CaptchaWrite",
            "op": "storage_write",
            "key": storage_key,
            "input": f"{prefix}CaptchaFlag",
        },
        {
            "id": f"{prefix}CaptchaDetail",
            "op": "map_value",
            "input": f"{prefix}CaptchaFlag",
            "values": {"true": CAPTCHA_DETAIL, "false": PLAIN_DETAIL},
            "default": PLAIN_DETAIL,
            "saveAs": f"{prefix}CaptchaDetail",
        },
    ]


def _index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def _patch_sync_flow(flow: dict, spec: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{spec['flows']} 步骤缺失")
    prefix = f"w78{spec['title']}"
    if any(str(step.get("id", "")).startswith(prefix) for step in steps):
        raise SystemExit(f"{spec['flows']} 已应用 0.1.78 补丁")

    probe_index = _index_of(steps, spec["probe"])
    steps[probe_index + 1 : probe_index + 1] = _captcha_steps(
        prefix,
        spec["probe_var"],
        f"captcha_{spec['source']}",
    )

    detail_template = _template(f"{prefix}CaptchaDetail")
    for step_id in spec["detail_sets"]:
        step = steps[_index_of(steps, step_id)]
        if step.get("op") != "set" or step.get("value") != PLAIN_DETAIL:
            raise SystemExit(f"{spec['flows']} 的 {step_id} 不是预期的 pre-require detail")
        step["value"] = detail_template

    steps.append(
        {
            "id": f"{prefix}CaptchaEmit",
            "op": "emit",
            "input": f"{prefix}CaptchaFlag",
            "saveAs": spec["emit"],
        }
    )


def _patch_login(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("loginWithSms.steps 缺失")
    if any(str(step.get("id", "")).startswith("w78") for step in steps):
        raise SystemExit("loginWithSms 已应用 0.1.78 补丁")

    page_token = "w78LoginPageCaptchaToken"
    result_token = "w78LoginResultCaptchaToken"
    detection = [
        {
            "id": page_token,
            "op": "extract",
            "input": "loginPage",
            "format": "regex",
            "pattern": CAPTCHA_IMG_PATTERN,
            "group": 0,
            "optional": True,
            "default": "",
            "saveAs": page_token,
        },
        {
            "id": result_token,
            "op": "extract",
            "input": "loginResult",
            "format": "regex",
            "pattern": LOGIN_CAPTCHA_PATTERN,
            "group": 0,
            "optional": True,
            "default": "",
            "saveAs": result_token,
        },
        {
            "id": "w78LoginCaptchaSeed",
            "op": "set",
            "value": [
                {"hit": _template(page_token)},
                {"hit": _template(result_token)},
            ],
            "saveAs": "w78LoginCaptchaSeed",
        },
        {
            "id": "w78LoginCaptchaHits",
            "op": "filter_list",
            "input": "w78LoginCaptchaSeed",
            "field": "hit",
            "notEmpty": True,
            "saveAs": "w78LoginCaptchaHits",
        },
        {
            "id": "w78LoginCaptchaFlag",
            "op": "count_list",
            "input": "w78LoginCaptchaHits",
            "saveNonEmptyAs": "w78LoginCaptchaFlag",
        },
        {
            "id": "w78LoginCaptchaWrite",
            "op": "storage_write",
            "key": "login_need_captcha",
            "input": "w78LoginCaptchaFlag",
        },
    ]
    submit_index = _index_of(steps, "submitLogin")
    steps[submit_index + 1 : submit_index + 1] = detection

    captcha_assert = next(
        (step for step in steps if step.get("id") == "rejectCaptcha"),
        None,
    )
    if captcha_assert is None:
        raise SystemExit("loginWithSms 缺少 rejectCaptcha")
    captcha_assert["message"] = (
        "统一身份认证要求图形验证码，请用「验证码恢复登录」完成认证"
    )

    steps.append(
        {
            "id": "w78LoginCaptchaEmit",
            "op": "emit",
            "input": "w78LoginCaptchaFlag",
            "saveAs": "loginNeedCaptcha",
        }
    )


def _patch_refresh(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("refreshSources.steps 缺失")
    if any(str(step.get("id", "")).startswith("w78") for step in steps):
        raise SystemExit("refreshSources 已应用 0.1.78 补丁")

    for spec in SOURCES:
        source = spec["source"]
        title = spec["title"]
        read_id = f"read{source}Detail"
        emit_id = f"emit{source}CardDetail"
        steps.insert(
            _index_of(steps, read_id) + 1,
            {
                "id": f"w78Read{title}Captcha",
                "op": "storage_read",
                "key": f"captcha_{source}",
                "saveAs": f"w78{title}CaptchaFlag",
                "default": False,
            },
        )
        steps.insert(
            _index_of(steps, emit_id) + 1,
            {
                "id": f"w78Emit{title}Captcha",
                "op": "emit",
                "input": f"w78{title}CaptchaFlag",
                "saveAs": spec["emit"],
            },
        )

    steps.insert(
        _index_of(steps, "mapHostBatchSourceResults") + 1,
        {
            "id": "w78ReadLoginCaptcha",
            "op": "storage_read",
            "key": "login_need_captcha",
            "saveAs": "w78LoginCaptchaFlag",
            "default": False,
        },
    )
    steps.append(
        {
            "id": "w78EmitLoginCaptcha",
            "op": "emit",
            "input": "w78LoginCaptchaFlag",
            "saveAs": "loginNeedCaptcha",
        }
    )


def _patch_recovery(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("recoverSessionCaptcha.steps 缺失")
    if any(str(step.get("id", "")).startswith("w78") for step in steps):
        raise SystemExit("recoverSessionCaptcha 已应用 0.1.78 补丁")

    cleared = "w78CaptchaCleared"
    additions: list[dict] = [
        {"id": cleared, "op": "set", "value": False, "saveAs": cleared}
    ]
    for spec in SOURCES:
        additions.append(
            {
                "id": f"w78Clear{spec['title']}Captcha",
                "op": "storage_write",
                "key": f"captcha_{spec['source']}",
                "input": cleared,
            }
        )
    additions.append(
        {
            "id": "w78ClearLoginCaptcha",
            "op": "storage_write",
            "key": "login_need_captcha",
            "input": cleared,
        }
    )
    for spec in SOURCES:
        additions.append(
            {
                "id": f"w78EmitCleared{spec['title']}Captcha",
                "op": "emit",
                "input": cleared,
                "saveAs": spec["emit"],
            }
        )
    additions.append(
        {
            "id": "w78EmitClearedLoginCaptcha",
            "op": "emit",
            "input": cleared,
            "saveAs": "loginNeedCaptcha",
        }
    )

    marker = _index_of(steps, "r70AssertMenuMarkers")
    steps[marker + 1 : marker + 1] = additions


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")

    changed: list[str] = []
    for spec in SOURCES:
        for name in spec["flows"]:
            flow = definitions.get(name)
            if not isinstance(flow, dict):
                raise SystemExit(f"缺少流程 {name}")
            _patch_sync_flow(flow, spec)
            changed.append(name)

    for name, patch in (
        ("loginWithSms", _patch_login),
        ("refreshSources", _patch_refresh),
        ("recoverSessionCaptcha", _patch_recovery),
    ):
        flow = definitions.get(name)
        if not isinstance(flow, dict):
            raise SystemExit(f"缺少流程 {name}")
        patch(flow)
        changed.append(name)

    return f"needCaptcha: {', '.join(changed)}"
