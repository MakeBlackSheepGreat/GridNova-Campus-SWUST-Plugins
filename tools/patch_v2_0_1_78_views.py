#!/usr/bin/env python3
"""0.1.78 needCaptcha view patch.

Only the ``auth`` page changes: each source card gets a captcha block inside
its existing ``needsLogin`` panel, and both credential cards get a hint that
the previous SMS attempt was stopped by a graphic captcha.
"""

from __future__ import annotations

SOURCES = ("jwglxt", "aexp", "matrix")
AUTH_STATES = ("signedOut", "reauthRequired")


def _captcha_block(var: str) -> dict:
    return {
        "type": "when",
        "var": var,
        "varEquals": True,
        "children": [
            {"type": "badge", "label": "需要验证码", "tone": "warning"},
            {
                "type": "styledText",
                "value": "统一身份认证要求图形验证码，通过验证码后可继续同步。",
                "style": "caption",
                "color": "warning",
            },
            {
                "type": "button",
                "label": "验证码恢复登录",
                "action": "recoverSessionCaptcha",
                "tone": "accent",
                "icon": "login",
                "height": 36,
            },
        ],
    }


def _login_hint_block() -> dict:
    return {
        "type": "when",
        "var": "loginNeedCaptcha",
        "varEquals": True,
        "children": [
            {
                "type": "styledText",
                "value": "短信登录被统一身份认证的图形验证码拦下，请用下方「验证码恢复登录」完成认证。",
                "style": "caption",
                "color": "warning",
            }
        ],
    }


def _iter_nodes(node):
    yield node
    if isinstance(node, dict):
        for value in node.values():
            yield from _iter_nodes(value)
    elif isinstance(node, list):
        for item in node:
            yield from _iter_nodes(item)


def _find_when(root, var: str, equals) -> dict:
    for node in _iter_nodes(root):
        if (
            isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("var") == var
            and node.get("varEquals") == equals
        ):
            return node
    raise SystemExit(f"未找到 when {var} == {equals!r}")


def _insert_before_recovery_button(node) -> int:
    if isinstance(node, dict):
        children = node.get("children")
        if isinstance(children, list):
            for index, child in enumerate(children):
                if (
                    isinstance(child, dict)
                    and child.get("type") == "button"
                    and child.get("action") == "recoverSessionCaptcha"
                ):
                    children.insert(index, _login_hint_block())
                    return 1
        return sum(
            _insert_before_recovery_button(value) for value in node.values()
        )
    if isinstance(node, list):
        return sum(_insert_before_recovery_button(item) for item in node)
    return 0


def _has_captcha_block(node) -> bool:
    for candidate in _iter_nodes(node):
        if (
            isinstance(candidate, dict)
            and candidate.get("type") == "when"
            and str(candidate.get("var", "")).endswith("NeedCaptcha")
        ):
            return True
    return False


def apply(views: dict) -> str:
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views.json 缺少 pages")
    auth = pages.get("auth")
    if not isinstance(auth, dict):
        raise SystemExit("缺少 auth 页面")
    root = auth.get("root")
    if not isinstance(root, dict):
        raise SystemExit("auth.root 缺失")
    if _has_captcha_block(root):
        raise SystemExit("auth 页面已应用 0.1.78 补丁")

    for source in SOURCES:
        panel = _find_when(root, f"{source}EffectiveCode", "needsLogin")
        children = panel.get("children")
        if not isinstance(children, list):
            raise SystemExit(f"{source} needsLogin 面板缺少 children")
        children.append(_captcha_block(f"{source}NeedCaptcha"))

    hints = 0
    for state in AUTH_STATES:
        block = _find_when(root, "authState", state)
        hints += _insert_before_recovery_button(block)
    if hints != len(AUTH_STATES):
        raise SystemExit(f"登录提示插入位置异常（{hints}）")

    return f"auth: {len(SOURCES)} source captcha blocks + {hints} login hints"
