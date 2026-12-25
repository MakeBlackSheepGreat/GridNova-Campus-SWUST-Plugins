#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build cn.swust.campus-v2 0.1.36 from immutable 0.1.35."""
import copy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.35"
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.36"

SOURCES = (
    ("jwglxt", "source_jwglxt_enabled", True, "新教务系统"),
    ("aexp", "source_aexp_enabled", True, "实验教务系统"),
    ("matrix", "source_matrix_enabled", False, "老教务系统"),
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
        s["id"] for s in body
        if s.get("op") == "assert"
        and any(t in str(s.get("message", "")) for t in ("登录状态已失效", "会话已失效", "登录超时"))
    }
    enabled_ids = {"requireJwglxtEnabled", "requireAexpEnabled", "requireMatrixEnabled"}

    out = [
        storage_read(f"readPrev{prefix}State", f"state_{prefix}", f"{prefix}PrevState", "none"),
    ]
    for step in body:
        sid = step.get("id")
        if sid in login_assert_ids:
            code_var = f"{prefix}Pre{sid[0].upper()}{sid[1:]}"
            out.append(set_step(f"set{code_var}", "needsLogin", code_var))
            out.append(storage_write(f"write{code_var}", f"state_{prefix}", code_var))
        out.append(step)
        if sid in enabled_ids:
            scope_var = f"{prefix}ScopePersist"
            scope_text = "full" if "Full" in original["id"] else "weekly"
            out.append(set_step(f"set{prefix}Scope", scope_text, scope_var))
            out.append(storage_write(f"write{prefix}Scope", f"scope_{prefix}", scope_var))
        elif sid in login_assert_ids:
            out.append(storage_write(f"restore{sid}", f"state_{prefix}", f"{prefix}PrevState"))
        if sid == "setSyncSummary":
            summary_var = f"{prefix}SummaryText"
            code_var = f"{prefix}SuccessCode"
            out.append(set_step(f"copy{prefix}SummaryText", step["value"], summary_var))
            out.append(set_step(f"set{code_var}", "success", code_var))
            out.append(storage_write(f"save{code_var}", f"state_{prefix}", code_var))
            out.append(storage_write(f"save{summary_var}", f"detail_{prefix}", summary_var))

    result = copy.deepcopy(original)
    result["steps"] = out
    return result


def build_refresh_sources():
    steps = []
    steps.append({
        "id": "mapHostBatchSourceResults", "op": "map_records", "input": "sourceSyncResults",
        "itemsMissingAsEmpty": True, "skipNonMapItems": True, "saveAs": "hostBatchRows",
        "fields": {
            "sourceId": {"path": "sourceId", "type": "string", "default": ""},
            "ok": {"path": "ok", "type": "bool", "default": False},
            "summary": {"path": "summary", "type": "string", "default": ""},
            "needsLogin": {"path": "needsLogin", "type": "bool", "default": False},
            "offline": {"path": "offline", "type": "bool", "default": False},
        },
    })
    for prefix, key, default, label in SOURCES:
        steps.append(storage_read(f"read{prefix}Enabled", key, f"{prefix}Enabled", default))
        steps.append(map_value(f"border{prefix}Enabled", f"{prefix}Enabled", {"true": "accent", "false": "card"}, f"{prefix}BorderTone", "card"))
        enabled_icon_tone = "success" if prefix == "aexp" else "accent"
        steps.append(map_value(f"icon{prefix}Enabled", f"{prefix}Enabled", {"true": enabled_icon_tone, "false": "neutral"}, f"{prefix}IconTone", "neutral"))
        steps.append(storage_read(f"read{prefix}State", f"state_{prefix}", f"{prefix}PersistedState", "none"))
        steps.append(map_value(f"map{prefix}Label", f"{prefix}PersistedState", CODE_LABEL, f"{prefix}PersistedLabel", "未同步"))
        steps.append(map_value(f"map{prefix}Tone", f"{prefix}PersistedState", CODE_TONE, f"{prefix}PersistedTone", "neutral"))
        steps.append(storage_read(f"read{prefix}Detail", f"detail_{prefix}", f"{prefix}PersistedDetail", {"jwglxt": "正方教务 · 尚未同步", "aexp": "正方 AEXP · 尚未同步", "matrix": "矩阵教务 · 尚未同步"}[prefix]))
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
        steps.append(emit(f"emit{prefix}CardLabel", f"{prefix}HostLabel", f"{prefix}StatusLabel"))
        steps.append(emit(f"emit{prefix}CardTone", f"{prefix}HostTone", f"{prefix}StatusTone"))
        steps.append(emit(f"emit{prefix}CardDetail", f"{prefix}PersistedDetail", f"{prefix}StatusDetail"))
        steps.append(emit(f"emit{prefix}EnabledOut", f"{prefix}Enabled", f"{prefix}Enabled"))
        steps.append(emit(f"emit{prefix}BorderToneOut", f"{prefix}BorderTone", f"{prefix}BorderTone"))
        steps.append(emit(f"emit{prefix}IconToneOut", f"{prefix}IconTone", f"{prefix}IconTone"))

    steps.append(set_step("setSourceToggleRows", [{"enabled": "{{jwglxtEnabled}}"}, {"enabled": "{{aexpEnabled}}"}, {"enabled": "{{matrixEnabled}}"}], "sourceToggleRows"))
    steps.append({"id": "filterEnabledSources", "op": "filter_list", "input": "sourceToggleRows", "field": "enabled", "matches": "^true$", "saveAs": "enabledSourceRows"})
    steps.append({"id": "countEnabledSources", "op": "count_list", "input": "enabledSourceRows", "saveAs": "enabledCountValue"})
    steps.append(set_step("setSourceCountText", "{{enabledCountValue}}", "sourceCountText"))
    steps.append(emit("emitSourceCountText", "sourceCountText", "sourceCountText"))

    detail_lists = []
    for (prefix, _, _, _), title in zip(SOURCES, ("新教务系统", "实验教务系统", "老教务系统")):
        list_var = f"{prefix}DetailList"
        steps.append({"id": f"seed{prefix}DetailList", "op": "set", "value": [{"sourceId": prefix, "title": title}], "saveAs": f"{prefix}OneSeed"})
        steps.append({
            "id": f"mapOne{prefix}DetailList", "op": "map_records",
            "input": f"{prefix}OneSeed", "itemsMissingAsEmpty": True, "skipNonMapItems": True,
            "saveAs": list_var,
            "fields": {
                "sourceId": {"path": "sourceId"},
                "title": {"path": "title"},
                "statusLabel": {"value": f"{{{{{prefix}HostLabel}}}}"},
                "statusTone": {"value": f"{{{{{prefix}HostTone}}}}"},
                "summary": {"value": f"{{{{{prefix}PersistedDetail}}}}"},
            },
        })
        detail_lists.append(list_var)
    steps.append({"id": "mergeSourceDetailRows", "op": "append_list", "inputs": detail_lists, "saveAs": "persistedDetailRows"})
    steps.append(emit("emitPersistedDetailRows", "persistedDetailRows", "sourceDetailRows"))
    return {"id": "refreshSources", "steps": steps}


def _source_panel(prefix, subtitle, icon, base_tone):
    label = {"jwglxt": "新教务系统", "aexp": "实验教务系统", "matrix": "老教务系统"}[prefix]
    action = {"jwglxt": "toggleJwglxt", "aexp": "toggleAexp", "matrix": "toggleMatrix"}[prefix]
    return {
        "type": "panel", "tone": "card", "radius": 15, "padding": 13, "gap": 6, "borderToneField": f"{prefix}BorderTone",
        "children": [
            {
                "type": "switchRow", "label": label, "subtitle": f"{{{{{prefix}StatusDetail}}}}", "icon": icon, "iconTone": base_tone,
                "iconToneField": f"{prefix}IconTone", "badge": f"{{{{{prefix}StatusLabel}}}}", "badgeTone": "neutral",
                "badgeToneField": f"{prefix}StatusTone", "valueField": f"{prefix}Enabled", "action": action,
            },
        ],
    }


def build_views(old_views):
    views = copy.deepcopy(old_views)
    auth = views["pages"]["auth"]
    card_specs = {
        "新教务系统": ("jwglxt", "正方教务 · 课表 / 考试 / 成绩", "school", "accent"),
        "实验教务系统": ("aexp", "正方 AEXP · 实践教学", "science", "success"),
        "老教务系统": ("matrix", "矩阵教务 · 历史成绩与考试", "historyEdu", "accent"),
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
                    "subtitle": "查看三张源卡的状态与摘要", "icon": "compareArrows", "trailingIcon": "chevronRight",
                    "variant": "row", "maxLines": 2,
                    "children": [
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
    return views


def build_manifest(old_manifest):
    manifest = copy.deepcopy(old_manifest)
    manifest["version"] = "0.1.36"
    manifest["description"] = (
        "外部插件运行时 v2 校务：新教务、实验教务、老教务三张源卡分别持久化并展示本源的"
        "同步状态、详情和结果；最近同步详情按数据源逐项列出短状态与摘要，状态互不串色。"
    )
    manifest["features"] = [
        "三源独立状态持久化（jwglxt/aexp/matrix 各自记录状态码与详情摘要）",
        "源卡徽章/色调/详情按数据源隔离，避免全局同步状态串色",
        "最近同步详情按数据源列表展示名称、短状态和摘要",
        "数据源页（三张真实可切换源卡/账号卡/重验退出/轻量全量按钮）",
        "新教务轻量/全量同步与全量学籍/培养方案写回（空结果保留旧值）",
        "实验教务 AEXP 当前学期有界分页同步与老教务 matrix 成绩考试同步",
        "安装启用即授权（日常同步不逐源弹确认）",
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
    header = """# 校本助手 v2（0.1.36）

- 本目录从不可变 `0.1.35` 只读派生，仅写入 `0.1.36/`，不修改历史版本和 `catalog.json`。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.36 改动

- 每张源卡的状态码保存到插件私有存储 `state_<source>`，成功摘要保存到 `detail_<source>`；卡副标题读取本源持久摘要，徽章短状态与色调由本源状态和当前批次 `sourceSyncResults` 精确匹配项共同决定，其他源或全局 `syncResultNeedsLogin` 不会串色。
- 同步流程在登录断言前短暂写入 `needsLogin` 用于中断点状态，断言通过后恢复原状态；全部请求与写回完成后写入 `success` 和 `syncSummary`。非登录失败由当前批次 `sourceSyncResults` 立即呈现为本源「同步失败」，持久状态保留上次成功态以避免把瞬时错误永久固化。
- 进入页面时 `refreshSources` 固定产出三源 `sourceDetailRows`，「最近同步详情」sheet 直接绑定该集合展示三源名称、短状态和持久摘要。显式点击同步后的详情由宿主 `sourceSyncResults` 与源卡即时状态展示。
- 移除原新教务卡下方绑定全局 `syncResultNeedsLogin` / `syncResultOffline` 的提示块，避免把其他源失败挂在新教务名下。

---

"""
    (NEW / "README.md").write_text(header + old_readme, encoding="utf-8")
    print("wrote", NEW)


if __name__ == "__main__":
    main()
