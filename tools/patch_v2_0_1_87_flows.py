#!/usr/bin/env python3
"""0.1.87 flows patch: add detectJwglxtSite (S-02 jwglxt site/version detection).

对齐 v5.1.1 `JwglxtAdapter.detect`（`lib/fetch/jwglxt.dart:58-82`）：

* GET `/xtgl/login_slogin.html`（同一 origin，走已声明 `network.request` 源）；
* 页面体证据 `jwglxt` / `zftal-ui` / `login_slogin` / `ZFSOFT`；
* 含 `zftal-ui` 判 `jwglxt v5`，否则判 `jwglxt`；
* 无任何证据即未命中，探测失败按离线降级，不抛出。

探测步用 `fetch_urls`（失败落 `ok=false` 行）而非 `request`
（`request` 在非 2xx 与传输异常时抛错），这样基线的 try/catch 降级语义
能在声明层表达。
"""

from __future__ import annotations

FLOW_ID = "detectJwglxtSite"
PROBE_URL = "https://jwxt.swust.edu.cn/xtgl/login_slogin.html"
DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)

# 与 v5.1.1 detect 的证据顺序一致：页面体四项 + 标题 server 头一项。
BODY_MARKERS = (
    ("s02TokJwglxt", "jwglxt", "jwglxtSiteTokenJwglxt"),
    ("s02TokZftalUi", "zftal-ui", "jwglxtSiteTokenZftalUi"),
    ("s02TokLoginSlogin", "login_slogin", "jwglxtSiteTokenLoginSlogin"),
    ("s02TokZfsoft", "ZFSOFT", "jwglxtSiteTokenZfsoft"),
)


def _marker_steps() -> list[dict]:
    steps: list[dict] = []
    for step_id, marker, save_as in BODY_MARKERS:
        steps.append(
            {
                "id": step_id,
                "op": "extract",
                "input": "jwglxtSiteBody",
                "format": "regex",
                "pattern": "(%s)" % marker,
                "group": 1,
                "optional": True,
                "default": "",
                "saveAs": save_as,
            }
        )
    return steps


def _steps() -> list[dict]:
    steps: list[dict] = [
        {
            "id": "s02ReadDesktopUa",
            "op": "storage_read",
            "key": "ua.desktop",
            "default": DESKTOP_UA,
            "saveAs": "uaDesktop",
        },
        {
            "id": "s02ProbeTargets",
            "op": "set",
            "value": [{"label": "jwglxt 登录页", "url": PROBE_URL}],
            "saveAs": "jwglxtSiteProbeTargets",
        },
        {
            "id": "s02ProbePages",
            "op": "fetch_urls",
            "input": "jwglxtSiteProbeTargets",
            "headers": {
                "User-Agent": "{{uaDesktop}}",
                "Accept": "text/html,application/xhtml+xml",
            },
            "responseType": "text",
            "max": 1,
            "saveAs": "jwglxtSiteProbePages",
        },
        {
            "id": "s02ProbeStatus",
            "op": "extract",
            "input": "jwglxtSiteProbePages",
            "format": "json",
            "path": "0.status",
            "saveAs": "jwglxtSiteProbeStatus",
        },
        {
            "id": "s02ProbeOk",
            "op": "extract",
            "input": "jwglxtSiteProbePages",
            "format": "json",
            "path": "0.ok",
            "saveAs": "jwglxtSiteProbeOk",
        },
        {
            "id": "s02ProbeUrl",
            "op": "extract",
            "input": "jwglxtSiteProbePages",
            "format": "json",
            "path": "0.url",
            "saveAs": "jwglxtSiteProbeUrl",
        },
        {
            "id": "s02ProbeFinalUrl",
            "op": "extract",
            "input": "jwglxtSiteProbePages",
            "format": "json",
            "path": "0.finalUrl",
            "saveAs": "jwglxtSiteProbeFinalUrl",
        },
        {
            "id": "s02ProbeBody",
            "op": "extract",
            "input": "jwglxtSiteProbePages",
            "format": "json",
            "path": "0.body",
            "saveAs": "jwglxtSiteBody",
        },
        {
            "id": "s02EvidenceRows",
            "op": "filter_list",
            "input": "jwglxtSiteProbePages",
            "field": "body",
            "matches": "jwglxt|zftal-ui|login_slogin|ZFSOFT",
            "saveAs": "jwglxtSiteEvidenceRows",
        },
        {
            "id": "s02EvidenceCount",
            "op": "count_list",
            "input": "jwglxtSiteEvidenceRows",
            "saveAs": "jwglxtSiteEvidenceCount",
            "saveNonEmptyAs": "jwglxtSiteMatched",
        },
    ]
    steps.extend(_marker_steps())
    steps.extend(
        [
            {
                "id": "s02EvidenceText",
                "op": "set",
                "value": (
                    "{{jwglxtSiteTokenJwglxt}}|"
                    "{{jwglxtSiteTokenZftalUi}}|"
                    "{{jwglxtSiteTokenLoginSlogin}}|"
                    "{{jwglxtSiteTokenZfsoft}}"
                ),
                "saveAs": "jwglxtSiteEvidence",
            },
            {
                "id": "s02Version",
                "op": "map_value",
                "input": "jwglxtSiteTokenZftalUi",
                "values": {"zftal-ui": "jwglxt v5"},
                "default": "jwglxt",
                "saveAs": "jwglxtSiteVersion",
            },
            {
                "id": "s02StateKey",
                "op": "set",
                "value": "{{jwglxtSiteProbeOk}}|{{jwglxtSiteMatched}}",
                "saveAs": "jwglxtSiteStateKey",
            },
            {
                "id": "s02State",
                "op": "map_value",
                "input": "jwglxtSiteStateKey",
                "values": {
                    "true|true": "detected",
                    "true|false": "unmatched",
                    "false|true": "detected",
                    "false|false": "offline",
                },
                "default": "offline",
                "saveAs": "jwglxtSiteDetectState",
            },
        ]
    )
    for name in (
        "jwglxtSiteMatched",
        "jwglxtSiteVersion",
        "jwglxtSiteDetectState",
        "jwglxtSiteEvidence",
        "jwglxtSiteEvidenceCount",
        "jwglxtSiteProbeStatus",
        "jwglxtSiteProbeUrl",
        "jwglxtSiteProbeFinalUrl",
    ):
        steps.append(
            {
                "id": "emit" + name[0].upper() + name[1:],
                "op": "emit",
                "input": name,
                "saveAs": name,
            }
        )
    return steps


def apply(flows: dict) -> str:
    definitions = flows.get("flows")
    if not isinstance(definitions, dict):
        raise SystemExit("flows.json 缺少 flows")
    if FLOW_ID in definitions:
        raise SystemExit(f"{FLOW_ID} 已存在（补丁重复应用）")
    steps = _steps()
    if len(steps) > 40:
        raise SystemExit(f"{FLOW_ID} 步骤过多（{len(steps)}）")
    definitions[FLOW_ID] = {"id": FLOW_ID, "steps": steps}
    return f"{FLOW_ID} steps={len(steps)}"
