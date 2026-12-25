#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build cn.swust.campus-v2 0.1.37 from immutable 0.1.35."""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.35"
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.37"

SOURCES = (
    ("jwglxt", "source_jwglxt_enabled", True, "新教务系统", "正方教务 · 尚未同步"),
    ("aexp", "source_aexp_enabled", True, "实验教务系统", "正方 AEXP · 尚未同步"),
    ("matrix", "source_matrix_enabled", False, "老教务系统", "矩阵教务 · 尚未同步"),
)
CODE_LABEL = {
    "none": "未同步",
    "syncing": "同步中",
    "success": "同步成功",
    "needsLogin": "需要重新登录",
    "offline": "网络不可用",
    "failed": "同步失败",
}
CODE_TONE = {
    "none": "neutral",
    "syncing": "accent",
    "success": "success",
    "needsLogin": "warning",
    "offline": "warning",
    "failed": "danger",
}


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def walk(node):
    if isinstance(node, list):
        for item in node:
            yield from walk(item)
    elif isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)


def set_step(step_id, value, save_as):
    return {"id": step_id, "op": "set", "value": value, "saveAs": save_as}


def storage_write(step_id, key, input_var):
    return {"id": step_id, "op": "storage_write", "key": key, "input": input_var}


def storage_read(step_id, key, save_as, default):
    return {"id": step_id, "op": "storage_read", "key": key, "saveAs": save_as, "default": default}


def map_value(step_id, input_var, values, save_as, default):
    return {"id": step_id, "op": "map_value", "input": input_var, "values": values, "default": default, "saveAs": save_as}


def emit(step_id, input_var, output_key):
    return {"id": step_id, "op": "emit", "input": input_var, "saveAs": output_key}


def mark_source_flow(original, prefix):
    body = original["steps"]
    login_assert_ids = {
        st["id"] for st in body
        if st.get("op") == "assert"
        and any(t in str(st.get("message", "")) for t in ("登录状态已失效", "会话已失效", "登录超时"))
    }
    enabled_ids = {"requireJwglxtEnabled", "requireAexpEnabled", "requireMatrixEnabled"}
    req_ids = [
        st["id"] for st in body
        if st.get("op") in ("request", "http_pages", "fetch_urls")
    ]
    req_count = max(len(req_ids), 1)

    out = [
        storage_read(f"readPrev{prefix}State", f"state_{prefix}", f"{prefix}PrevState", "none"),
        storage_read(f"readPrev{prefix}Detail", f"detail_{prefix}", f"{prefix}PrevDetail", ""),
    ]
    done_seen = 0
    for step in body:
        sid = step.get("id")
        if sid in enabled_ids:
            scope_var = f"{prefix}ScopePersist"
            scope_text = "full" if "Full" in original["id"] else "weekly"
            out.append(set_step(f"set{prefix}Scope", scope_text, scope_var))
            out.append(storage_write(f"write{prefix}Scope", f"scope_{prefix}", scope_var))
            out.append(set_step(f"set{prefix}StartCode", "syncing", f"{prefix}StartCode"))
            out.append(storage_write(f"write{prefix}StartCode", f"state_{prefix}", f"{prefix}StartCode"))
            out.append(set_step(f"set{prefix}StartProgress", "0.05", f"{prefix}StartProgress"))
            out.append(storage_write(f"write{prefix}StartProgress", f"progress_{prefix}", f"{prefix}StartProgress"))
        if sid in login_assert_ids:
            code_var = f"{prefix}Pre{sid[0].upper()}{sid[1:]}"
            out.append(set_step(f"set{code_var}", "needsLogin", code_var))
            out.append(storage_write(f"write{code_var}", f"state_{prefix}", code_var))
            out.append(set_step(f"set{code_var}Detail", "登录状态已失效，请重新验证手机号", f"{code_var}Detail"))
            out.append(storage_write(f"write{code_var}Detail", f"detail_{prefix}", f"{code_var}Detail"))
        out.append(step)
        if sid in req_ids and done_seen < req_count:
            done_seen += 1
            pct = min(95, max(6, round(done_seen * 95 / req_count)))
            out.append(set_step(f"prog{done_seen}{prefix}", f"{pct / 100:.2f}", f"{prefix}Prog{done_seen}"))
            out.append(storage_write(f"saveProg{done_seen}{prefix}", f"progress_{prefix}", f"{prefix}Prog{done_seen}"))
        if sid in login_assert_ids:
            out.append(storage_write(f"restore{sid}", f"state_{prefix}", f"{prefix}PrevState"))
        if sid == "setSyncSummary":
            summary_var = f"{prefix}SummaryText"
            code_var = f"{prefix}SuccessCode"
            out.append(set_step(f"copy{prefix}SummaryText", step["value"], summary_var))
            out.append(set_step(f"set{code_var}", "success", code_var))
            out.append(storage_write(f"save{code_var}", f"state_{prefix}", code_var))
            out.append(storage_write(f"save{summary_var}", f"detail_{prefix}", summary_var))
            out.append(set_step(f"set{prefix}ProgDone", "1", f"{prefix}ProgDone"))
            out.append(storage_write(f"save{prefix}ProgDone", f"progress_{prefix}", f"{prefix}ProgDone"))

    result = copy.deepcopy(original)
    result["steps"] = out
    return result


def build_refresh_sources():
    steps = [{
        "id": "mapHostBatchSourceResults", "op": "map_records", "input": "sourceSyncResults",
        "itemsMissingAsEmpty": True, "skipNonMapItems": True, "saveAs": "hostBatchRows",
        "fields": {
            "sourceId": {"path": "sourceId", "type": "string", "default": ""},
            "ok": {"path": "ok", "type": "bool", "default": False},
            "summary": {"path": "summary", "type": "string", "default": ""},
            "needsLogin": {"path": "needsLogin", "type": "bool", "default": False},
            "offline": {"path": "offline", "type": "bool", "default": False},
        },
    }]
    for prefix, key, default, label, default_detail in SOURCES:
        steps.append(storage_read(f"read{prefix}Enabled", key, f"{prefix}Enabled", default))
        steps.append(map_value(f"border{prefix}Enabled", f"{prefix}Enabled", {"true": "accent", "false": "card"}, f"{prefix}BorderTone", "card"))
        enabled_icon_tone = "success" if prefix == "aexp" else "accent"
        steps.append(map_value(f"icon{prefix}Enabled", f"{prefix}Enabled", {"true": enabled_icon_tone, "false": "neutral"}, f"{prefix}IconTone", "neutral"))
        steps.append(storage_read(f"read{prefix}State", f"state_{prefix}", f"{prefix}PersistedState", "none"))
        steps.append(storage_read(f"read{prefix}Progress", f"progress_{prefix}", f"{prefix}PersistedProgress", "0"))
        steps.append(storage_read(f"read{prefix}Detail", f"detail_{prefix}", f"{prefix}PersistedDetail", default_detail))
        steps.append({"id": f"f{prefix}HostMatch", "op": "filter_list", "input": "hostBatchRows", "field": "sourceId", "equals": prefix, "saveAs": f"{prefix}HostMatch"})
        steps.append({"id": f"has{prefix}Host", "op": "count_list", "input": f"{prefix}HostMatch", "saveNonEmptyAs": f"{prefix}HasHost"})
        steps.append({"id": f"ok{prefix}Cnt", "op": "filter_list", "input": f"{prefix}HostMatch", "field": "ok", "equals": True, "saveAs": f"{prefix}OkRows"})
        steps.append({"id": f"cok{prefix}", "op": "count_list", "input": f"{prefix}OkRows", "saveNonEmptyAs": f"{prefix}HostOkFlag"})
        steps.append({"id": f"lg{prefix}Cnt", "op": "filter_list", "input": f"{prefix}HostMatch", "field": "needsLogin", "equals": True, "saveAs": f"{prefix}LoginRows"})
        steps.append({"id": f"clg{prefix}", "op": "count_list", "input": f"{prefix}LoginRows", "saveNonEmptyAs": f"{prefix}HostLoginFlag"})
        steps.append({"id": f"of{prefix}Cnt", "op": "filter_list", "input": f"{prefix}HostMatch", "field": "offline", "equals": True, "saveAs": f"{prefix}OfflineRows"})
        steps.append({"id": f"cof{prefix}", "op": "count_list", "input": f"{prefix}OfflineRows", "saveNonEmptyAs": f"{prefix}HostOfflineFlag"})
        steps.append(set_step(f"key{prefix}HostState", f"{{{{{prefix}HasHost}}}}-{{{{{prefix}HostOkFlag}}}}-{{{{{prefix}HostLoginFlag}}}}-{{{{{prefix}HostOfflineFlag}}}}", f"{prefix}HostStateKey"))
        host_codes = {
            "true-true-false-false": "success", "true-true-true-false": "success", "true-true-false-true": "success",
            "true-false-true-false": "needsLogin", "true-false-true-true": "needsLogin",
            "true-false-false-true": "offline", "true-false-false-false": "failed",
        }
        combined_codes = {}
        for persisted_code in CODE_LABEL:
            combined_codes[f"false-false-false-false|{persisted_code}"] = persisted_code
            for host_key, host_code in host_codes.items():
                combined_codes[f"{host_key}|{persisted_code}"] = host_code
        steps.append(set_step(f"key{prefix}Effective", f"{{{{{prefix}HostStateKey}}}}|{{{{{prefix}PersistedState}}}}", f"{prefix}EffectiveKey"))
        steps.append(map_value(f"map{prefix}EffectiveCode", f"{prefix}EffectiveKey", combined_codes, f"{prefix}EffectiveCode", "none"))
        steps.append(map_value(f"map{prefix}HostLabel", f"{prefix}EffectiveCode", CODE_LABEL, f"{prefix}HostLabel", "未同步"))
        steps.append(map_value(f"map{prefix}HostTone", f"{prefix}EffectiveCode", CODE_TONE, f"{prefix}HostTone", "neutral"))

        # Progress percent text from persisted progress or syncing state
        steps.append(map_value(f"map{prefix}ProgressTone", f"{prefix}EffectiveCode", {
            "syncing": "accent", "failed": "danger", "needsLogin": "warning", "offline": "warning", "success": "success",
        }, f"{prefix}ProgressTone", "accent"))

        # Choose effective detail: host batch non-empty summary first, else persisted detail fallback.
        steps.append({"id": f"flt{prefix}SummaryNonEmpty", "op": "filter_list", "input": f"{prefix}HostMatch", "field": "summary", "notEmpty": True, "saveAs": f"{prefix}SummaryNonEmptyRows"})
        steps.append({"id": f"seed{prefix}FallbackDetail", "op": "set", "value": [{"summary": f"{{{{{prefix}PersistedDetail}}}}"}], "saveAs": f"{prefix}FallbackDetailSeed"})
        steps.append({"id": f"mer{prefix}DetailRows", "op": "append_list", "inputs": [f"{prefix}SummaryNonEmptyRows", f"{prefix}FallbackDetailSeed"], "saveAs": f"{prefix}DetailCandidateRows"})
        steps.append({"id": f"ext{prefix}EffectiveDetail", "op": "extract", "input": f"{prefix}DetailCandidateRows", "format": "json", "path": "0.summary", "saveAs": f"{prefix}EffectiveDetail"})

        steps.append(emit(f"emit{prefix}CardLabel", f"{prefix}HostLabel", f"{prefix}StatusLabel"))
        steps.append(emit(f"emit{prefix}CardTone", f"{prefix}HostTone", f"{prefix}StatusTone"))
        steps.append(emit(f"emit{prefix}CardDetail", f"{prefix}EffectiveDetail", f"{prefix}StatusDetail"))
        steps.append(emit(f"emit{prefix}EffectiveCodeOut", f"{prefix}EffectiveCode", f"{prefix}EffectiveCode"))
        steps.append(emit(f"emit{prefix}ProgressOut", f"{prefix}PersistedProgress", f"{prefix}ProgressValue"))
        steps.append(emit(f"emit{prefix}ProgressToneOut", f"{prefix}ProgressTone", f"{prefix}ProgressTone"))
        steps.append(emit(f"emit{prefix}EnabledOut", f"{prefix}Enabled", f"{prefix}Enabled"))
        steps.append(emit(f"emit{prefix}BorderToneOut", f"{prefix}BorderTone", f"{prefix}BorderTone"))
        steps.append(emit(f"emit{prefix}IconToneOut", f"{prefix}IconTone", f"{prefix}IconTone"))

    steps.append(set_step("setSourceToggleRows", [{"enabled": "{{jwglxtEnabled}}"}, {"enabled": "{{aexpEnabled}}"}, {"enabled": "{{matrixEnabled}}"}], "sourceToggleRows"))
    steps.append({"id": "filterEnabledSources", "op": "filter_list", "input": "sourceToggleRows", "field": "enabled", "matches": "^true$", "saveAs": "enabledSourceRows"})
    steps.append({"id": "countEnabledSources", "op": "count_list", "input": "enabledSourceRows", "saveAs": "enabledCountValue"})
    steps.append(set_step("setSourceCountText", "{{enabledCountValue}}", "sourceCountText"))
    steps.append(emit("emitSourceCountText", "sourceCountText", "sourceCountText"))

    # Structured per-source rows for the detail sheet; map_records value templates resolve flow vars.
    steps.append({"id": "seedJwDetail", "op": "set", "value": [{"seed": "1"}], "saveAs": "seedJw"})
    steps.append({
        "id": "mapJwDetail", "op": "map_records", "input": "seedJw", "itemsMissingAsEmpty": True, "skipNonMapItems": True, "saveAs": "jwDetailRows",
        "fields": {
            "sourceId": {"value": "jwglxt"}, "title": {"value": "新教务系统"},
            "statusLabel": {"value": "{{jwglxtHostLabel}}"}, "statusTone": {"value": "{{jwglxtHostTone}}"},
            "summary": {"value": "{{jwglxtEffectiveDetail}}"}, "code": {"value": "{{jwglxtEffectiveCode}}"},
        },
    })
    steps.append({"id": "seedAeDetail", "op": "set", "value": [{"seed": "1"}], "saveAs": "seedAe"})
    steps.append({
        "id": "mapAeDetail", "op": "map_records", "input": "seedAe", "itemsMissingAsEmpty": True, "skipNonMapItems": True, "saveAs": "aeDetailRows",
        "fields": {
            "sourceId": {"value": "aexp"}, "title": {"value": "实验教务系统"},
            "statusLabel": {"value": "{{aexpHostLabel}}"}, "statusTone": {"value": "{{aexpHostTone}}"},
            "summary": {"value": "{{aexpEffectiveDetail}}"}, "code": {"value": "{{aexpEffectiveCode}}"},
        },
    })
    steps.append({"id": "seedMxDetail", "op": "set", "value": [{"seed": "1"}], "saveAs": "seedMx"})
    steps.append({
        "id": "mapMxDetail", "op": "map_records", "input": "seedMx", "itemsMissingAsEmpty": True, "skipNonMapItems": True, "saveAs": "mxDetailRows",
        "fields": {
            "sourceId": {"value": "matrix"}, "title": {"value": "老教务系统"},
            "statusLabel": {"value": "{{matrixHostLabel}}"}, "statusTone": {"value": "{{matrixHostTone}}"},
            "summary": {"value": "{{matrixEffectiveDetail}}"}, "code": {"value": "{{matrixEffectiveCode}}"},
        },
    })
    steps.append({"id": "mergeSourceDetailRows", "op": "append_list", "inputs": ["jwDetailRows", "aeDetailRows", "mxDetailRows"], "saveAs": "sourceDetailRows"})
    steps.append(emit("emitSourceDetailRows", "sourceDetailRows", "sourceDetailRows"))
    return {"id": "refreshSources", "steps": steps}


def _progress_block(prefix):
    return [
        {
            "type": "when", "var": f"{prefix}EffectiveCode", "varEquals": "syncing",
            "children": [
                {
                    "type": "progress", "value": f"{{{{{prefix}ProgressValue}}}}",
                    "label": "同步进度", "trailing": "正在同步", "tone": "accent", "height": 4,
                },
            ],
        },
    ]


def _error_block(prefix):
    return [
        {
            "type": "when", "var": f"{prefix}EffectiveCode", "varEquals": "failed",
            "children": [
                {
                    "type": "panel", "tone": "danger", "radius": 10, "padding": 10, "gap": 4,
                    "children": [
                        {"type": "styledText", "value": "最近错误 · 同步未完成", "style": "caption", "color": "danger"},
                        {"type": "styledText", "value": f"{{{{{prefix}StatusDetail}}}}", "style": "caption", "maxLines": 3},
                    ],
                },
            ],
        },
        {
            "type": "when", "var": f"{prefix}EffectiveCode", "varEquals": "offline",
            "children": [
                {
                    "type": "panel", "tone": "warning", "radius": 10, "padding": 10, "gap": 4,
                    "children": [
                        {"type": "styledText", "value": "最近错误 · 网络不可用", "style": "caption", "color": "warning"},
                        {"type": "styledText", "value": f"{{{{{prefix}StatusDetail}}}}", "style": "caption", "maxLines": 3},
                    ],
                },
            ],
        },
        {
            "type": "when", "var": f"{prefix}EffectiveCode", "varEquals": "needsLogin",
            "children": [
                {
                    "type": "panel", "tone": "warning", "radius": 10, "padding": 10, "gap": 6,
                    "children": [
                        {"type": "styledText", "value": "最近错误 · 需要重新登录", "style": "caption", "color": "warning"},
                        {"type": "styledText", "value": f"{{{{{prefix}StatusDetail}}}}", "style": "caption", "maxLines": 3},
                    ],
                },
            ],
        },
    ]


def _source_panel(prefix, icon, base_tone):
    label = {"jwglxt": "新教务系统", "aexp": "实验教务系统", "matrix": "老教务系统"}[prefix]
    action = {"jwglxt": "toggleJwglxt", "aexp": "toggleAexp", "matrix": "toggleMatrix"}[prefix]
    return {
        "type": "panel", "tone": "card", "radius": 15, "padding": 13, "gap": 8, "borderToneField": f"{prefix}BorderTone",
        "children": [
            {
                "type": "switchRow", "label": label, "subtitle": f"{{{{{prefix}StatusDetail}}}}", "icon": icon, "iconTone": base_tone,
                "iconToneField": f"{prefix}IconTone", "badge": f"{{{{{prefix}StatusLabel}}}}", "badgeTone": "neutral",
                "badgeToneField": f"{prefix}StatusTone", "valueField": f"{prefix}Enabled", "action": action,
            },
            *_progress_block(prefix),
            *_error_block(prefix),
        ],
    }


def build_views(old_views):
    views = copy.deepcopy(old_views)
    auth = views["pages"]["auth"]
    card_specs = {
        "新教务系统": ("jwglxt", "school", "accent"),
        "实验教务系统": ("aexp", "science", "success"),
        "老教务系统": ("matrix", "historyEdu", "accent"),
    }
    rebuilt = []
    for child in auth["root"]["children"]:
        children = child.get("children", []) if isinstance(child, dict) else []
        switch_labels = [c.get("label") for c in children if isinstance(c, dict) and c.get("type") == "switchRow"]
        if "新教务系统" in switch_labels:
            rebuilt.append(_source_panel(*card_specs["新教务系统"]))
            continue
        if child.get("type") == "when" and child.get("var") in ("syncResultNeedsLogin", "syncResultOffline", "hasSuccessfulSync"):
            continue
        if child.get("type") == "panel" and any(l in switch_labels for l in ("实验教务系统", "老教务系统")):
            src_label = next(l for l in switch_labels if l in card_specs)
            rebuilt.append(_source_panel(*card_specs[src_label]))
            continue
        if child.get("type") == "wrap" and "旧系统" in str(child):
            continue
        if child.get("type") == "styledText" and str(child.get("value", "")).startswith("矩阵教务是老系统"):
            continue
        rebuilt.append(child)
    auth["root"]["children"] = rebuilt

    for node in walk(auth["root"]):
        if node.get("type") == "when" and node.get("var") == "hasSyncResult":
            node["children"] = [
                {
                    "type": "sheet", "label": "最近同步详情", "title": "各数据源最近同步详情",
                    "subtitle": "查看三张源卡的短状态、进度与最近详情", "icon": "compareArrows", "trailingIcon": "chevronRight",
                    "variant": "row", "maxLines": 2,
                    "children": [
                        {
                            "type": "collection", "bind": "sourceSyncResults", "id": "liveBatchSourceSyncList",
                            "emptyText": "当前会话尚无宿主批次记录，下方显示各源最近持久状态", "hideWhenEmpty": False, "titleField": "sourceId",
                            "item": {
                                "type": "panel", "tone": "card", "radius": 12, "padding": 12, "gap": 6,
                                "children": [
                                    {"type": "styledText", "value": "本批次 {{sourceId}}", "style": "subtitle"},
                                    {"type": "styledText", "value": "{{summary}}", "style": "caption", "color": "muted"},
                                ],
                            },
                        },
                        {
                            "type": "collection", "bind": "sourceDetailRows", "id": "sourceDetailList",
                            "emptyText": "尚无数据源记录", "hideWhenEmpty": False, "titleField": "title",
                            "item": {
                                "type": "panel", "tone": "card", "radius": 12, "padding": 12, "gap": 6,
                                "children": [
                                    {"type": "styledText", "value": "{{title}}", "style": "subtitle"},
                                    {"type": "badge", "label": {"field": "statusLabel"}, "toneField": "statusTone"},
                                    {"type": "styledText", "value": "{{summary}}", "style": "caption", "color": "muted"},
                                ],
                            },
                        },
                    ],
                }
            ]
        if node.get("type") == "styledText" and node.get("value") == "轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。":
            node["value"] = "轻量同步只更新本学期课表、考试和已启用的实验课。已安装并启用的数据源直接写回，同步结果汇总展示。"
    return views


def build_manifest(old_manifest):
    manifest = copy.deepcopy(old_manifest)
    manifest["version"] = "0.1.37"
    manifest["description"] = (
        "外部插件运行时 v2 校务：新教务、实验教务、老教务源卡状态、进度、短状态与最近错误详情按源对齐；"
        "批次结果优先且互不串色，轻量/全量同步直接写回并统一汇总。"
    )
    manifest["features"] = [
        "三源独立状态与进度持久化（state/progress/detail 各自记录）",
        "源卡短状态、色调、进度与结构化最近错误详情按源对齐，批次结果优先",
        "最近同步详情按数据源列出短状态、色调与对应详情",
        "数据源页（三张真实可切换源卡/账号卡/重验退出/轻量全量按钮）",
        "新教务轻量/全量同步与全量学籍/培养方案写回（空结果保留旧值）",
        "实验教务 AEXP 当前学期有界分页同步与老教务 matrix 成绩考试同步",
        "安装启用即授权（日常同步直接写回、统一汇总反馈）",
        "会话恢复（session_activate.verifyExisting 复核后提升为已登录）",
        "统一身份认证短信登录（手机号/动态码/60 秒倒计时）",
        "综合主页分组与内置浏览器入口",
        "新版教务原生只读查询（服务清单/评价/选课/培养方案）",
        "成绩与考试主页（v2 重制）",
        "创新实践班 25 班分组、搜索与详情",
        "学分页三维度分组筛选",
    ]
    return manifest


def main():
    old_manifest = load(OLD / "manifest.json")
    old_flows = load(OLD / "flows.json")
    old_views = load(OLD / "views.json")
    NEW.mkdir(parents=True, exist_ok=True)

    flows_doc = copy.deepcopy(old_flows)
    body = flows_doc["flows"]
    body["refreshSources"] = build_refresh_sources()
    for flow_id, prefix in (
        ("syncJwglxtLight", "jwglxt"), ("syncJwglxtFull", "jwglxt"),
        ("syncAexpLight", "aexp"), ("syncAexpFull", "aexp"), ("syncMatrixFull", "matrix"),
    ):
        body[flow_id] = mark_source_flow(body[flow_id], prefix)

    save(NEW / "manifest.json", build_manifest(old_manifest))
    save(NEW / "flows.json", flows_doc)
    save(NEW / "views.json", build_views(old_views))

    old_readme = (OLD / "README.md").read_text(encoding="utf-8")
    header = """# 校本助手 v2（0.1.37）

- 本目录从不可变 `0.1.35` 只读派生，仅写入 `0.1.37/`，不修改 `0.1.36` 及历史版本和 `catalog.json`。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.37 改动

- 源卡状态、色调、副标题摘要、进度和最近错误详情统一由本源有效状态（当前批次 `sourceSyncResults` 精确匹配项 > 本源持久 `state_<source>`）派生，消除 0.1.36 批次失败时徽章变红但副标题仍显示旧成功摘要的错位。
- 每张源卡持久化 `progress_<source>` 并在 `progress` 组件展示同步进度；`failed`/`offline`/`needsLogin` 分别渲染带分类标题和详情文本的结构化最近错误块。
- 同步流程在各网络步骤后写入进度值，登录断言失败时写入 `needsLogin` 与原因详情，成功时写入 `success`、写回摘要和 `1.0` 进度。
- 「最近同步详情」sheet 绑定 `sourceDetailRows`，逐项展示三张源卡一致的有效短状态、色调与详情。
- 轻量/全量按钮保持 `sourceSync` 组动作（`lightSync`/`fullSync`），写回不弹逐源确认，整批结束后由宿主统一 SnackBar 与详情反馈。

---

"""
    (NEW / "README.md").write_text(header + old_readme, encoding="utf-8")
    print("wrote", NEW)


if __name__ == "__main__":
    main()
