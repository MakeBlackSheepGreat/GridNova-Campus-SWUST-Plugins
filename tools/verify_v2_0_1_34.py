#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static regression for cn.swust.campus-v2 0.1.34 (stdlib only)."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.34"
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.33"

errors = []


def check(condition, message):
    if not condition:
        errors.append(message)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def walk(node):
    if isinstance(node, list):
        for item in node:
            yield from walk(item)
    elif isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)


def emits(flow):
    return {
        step["saveAs"]: step["input"]
        for step in flow["steps"]
        if step.get("op") == "emit"
    }


def aliases(spec):
    if isinstance(spec, str):
        return [spec]
    if isinstance(spec, list):
        return spec
    if isinstance(spec, dict):
        return spec.get("aliases", [])
    return []


def request_budget(flow):
    total = 0
    for step in flow["steps"]:
        op = step.get("op")
        if op == "request":
            total += 1
        elif op == "http_pages":
            total += int(step.get("maxPages", 1))
        elif op == "fetch_urls":
            total += int(step.get("max", 8))
    return total


manifest = load(NEW / "manifest.json")
flows = load(NEW / "flows.json")["flows"]
views = load(NEW / "views.json")
old_manifest = load(OLD / "manifest.json")
old_views = load(OLD / "views.json")
auth = views["pages"]["auth"]

check(manifest["schemaVersion"] == 2, "manifest schemaVersion must stay 2")
check(manifest["version"] == "0.1.34", "version must be 0.1.34")
check(manifest["id"] == "cn.swust.campus-v2", "plugin id changed")
check(old_manifest["version"] == "0.1.33", "immutable 0.1.33 changed")
check(len(list(OLD.iterdir())) >= 7, "0.1.33 signed release files missing")

caps = {p["capability"]: p for p in manifest["permissions"]}
for cap in ("data.read", "storage.plugin", "network.request", "data.write"):
    check(cap in caps, f"missing permission {cap}")
origins = set(caps.get("network.request", {}).get("origins", []))
check(
    origins
    == {
        "https://cas.swust.edu.cn",
        "https://jwxt.swust.edu.cn",
        "https://sjjx.dean.swust.edu.cn",
        "https://matrix.dean.swust.edu.cn",
    },
    f"unexpected network origins: {sorted(origins)}",
)
check(not (NEW / "plugin.gnplugin").exists(), "0.1.34 must not be signed yet")

check(auth["title"] == "数据源", "auth page title")
check(auth.get("onLoad") == "refreshSources", "auth onLoad")
required_actions = {
    "refreshSources": "refreshSources",
    "sendSmsCode": "sendSmsCode",
    "loginWithSms": "loginWithSms",
    "signOut": "signOut",
    "toggleJwglxt": "toggleJwglxt",
    "toggleAexp": "toggleAexp",
    "toggleMatrix": "toggleMatrix",
    "lightSync": "syncJwglxtLight",
    "fullSync": "syncJwglxtFull",
    "syncJwglxtLight": "syncJwglxtLight",
    "syncJwglxtFull": "syncJwglxtFull",
    "syncAexpLight": "syncAexpLight",
    "syncAexpFull": "syncAexpFull",
    "syncMatrixFull": "syncMatrixFull",
}
for action, flow_id in required_actions.items():
    check(
        auth["actions"].get(action) == flow_id,
        f"auth action {action} must map to {flow_id}",
    )
    check(flow_id in flows, f"missing flow {flow_id}")

expected_source_sync = {
    "lightSync": [
        ("syncJwglxtLight", "jwglxt", "jwglxtEnabled"),
        ("syncAexpLight", "aexp", "aexpEnabled"),
    ],
    "fullSync": [
        ("syncJwglxtFull", "jwglxt", "jwglxtEnabled"),
        ("syncAexpFull", "aexp", "aexpEnabled"),
        ("syncMatrixFull", "matrix", "matrixEnabled"),
    ],
}
check(
    auth.get("sourceSync") == {
        group: [
            {
                "action": action,
                "sourceId": source_id,
                "enabledField": enabled_field,
            }
            for action, source_id, enabled_field in entries
        ]
        for group, entries in expected_source_sync.items()
    },
    "auth sourceSync group contract",
)
for group, entries in expected_source_sync.items():
    check(1 <= len(entries) <= 3, f"sourceSync {group} must have 1..3 entries")
    check(len({e[0] for e in entries}) == len(entries), f"{group} duplicate action")
    check(len({e[1] for e in entries}) == len(entries), f"{group} duplicate source")

auth_nodes = list(walk(auth["root"]))
check(
    not any(
        node.get("type") == "styledText" and node.get("value") == ""
        for node in auth_nodes
    ),
    "auth page must not keep empty placeholder text nodes",
)
check(
    "暂未接入" not in json.dumps(auth["root"], ensure_ascii=False),
    "auth page must not claim AEXP/matrix are unavailable",
)
for node in auth_nodes:
    url = node.get("url", "")
    check(
        not (isinstance(url, str) and url.startswith(("http://", "https://"))),
        f"auth page must not add web jumps: {url}",
    )

switches = {
    node.get("label"): node
    for node in auth_nodes
    if node.get("type") == "switchRow"
}
check(
    set(switches) == {"新教务系统", "实验教务系统", "老教务系统"},
    "three switchable source cards",
)
for label, value_field, action in (
    ("新教务系统", "jwglxtEnabled", "toggleJwglxt"),
    ("实验教务系统", "aexpEnabled", "toggleAexp"),
    ("老教务系统", "matrixEnabled", "toggleMatrix"),
):
    row = switches.get(label, {})
    check(row.get("valueField") == value_field, f"{label} valueField")
    check(row.get("action") == action, f"{label} action")
    check("value" not in row and "enabled" not in row, f"{label} must be switchable")

for name in ("syncJwglxtLight", "syncJwglxtFull", "syncAexpLight",
             "syncAexpFull", "syncMatrixFull"):
    steps = flows[name]["steps"]
    check(not any(step.get("op") == "prompt" for step in steps), f"{name} must not prompt")
    check(request_budget(flows[name]) <= 16, f"{name} exceeds 16-request budget")
    check(
        any(step.get("op") == "set" and step.get("saveAs") == "writeback"
            and step.get("value") is True for step in steps)
        and any(step.get("op") == "emit" and step.get("saveAs") == "writeback"
                for step in steps),
        f"{name} writeback marker",
    )

for name in ("syncJwglxtLight", "syncJwglxtFull"):
    flow = flows[name]
    steps = flow["steps"]
    check(
        any(step.get("op") == "storage_read"
            and step.get("key") == "source_jwglxt_enabled"
            and step.get("default") is True for step in steps),
        f"{name} default-enabled source guard",
    )
    check(
        "没有启用的数据源" in json.dumps(flow, ensure_ascii=False),
        f"{name} disabled wording",
    )
    check(
        "sourceId" not in emits(flow),
        f"{name} keeps plugin-scoped sourceId (no extra sourceId)",
    )
    for map_id in ("mapCoursesRaw", "mapSessionsRaw", "mapExamsRaw"):
        if name == "syncJwglxtLight" or map_id != "mapGradesRaw":
            mapping = next(step for step in steps if step.get("id") == map_id)
            check(mapping.get("itemsMissingAsEmpty") is True, f"{name} {map_id} empty items")
            check(mapping.get("skipNonMapItems") is True, f"{name} {map_id} skip non-map")
    exam_map = next(step for step in steps if step.get("id") == "mapExamsRaw")["fields"]
    for field in ("yearStart", "yearEnd", "termIndex", "semesterId"):
        check(field in exam_map, f"{name} exam map missing {field}")
    check(
        exam_map["semesterId"]["value"] == "{{yearStart}}-{{yearEnd}}-{{termIndex}}",
        f"{name} exam semester template",
    )
    check(
        "gnmkmc" not in json.dumps(steps, ensure_ascii=False),
        f"{name} service-list format must not masquerade as expired auth",
    )
    check(
        not any(step.get("op") == "request"
                and "xbsy_cxJsxsMenuList.html" in step.get("url", "")
                and step.get("id") != "probeSession" for step in steps),
        f"{name} only probes login by URL/login marker",
    )
    check(
        any(step.get("id") == "probeSession"
            and "xbsy_cxJsxsMenuList.html" in step.get("url", "")
            and step.get("saveUrlAs") == "sessionUrl" for step in steps),
        f"{name} probe must save final URL",
    )
    check(
        any(step.get("op") == "assert" and step.get("id") == "requireSessionHost"
            and step.get("contains") == "jwxt.swust.edu.cn" for step in steps)
        and any(step.get("op") == "assert" and step.get("id") == "requireSessionNoLogin"
                and step.get("notContains") == "login_slogin" for step in steps),
        f"{name} auth expiry predicate",
    )

full_steps = flows["syncJwglxtFull"]["steps"]
grade_map = next(step for step in full_steps if step.get("id") == "mapGradesRaw")
check(grade_map.get("itemsMissingAsEmpty") is True, "full grade map missing items")
check(grade_map.get("skipNonMapItems") is True, "full grade map non-map rows")
for field in ("yearStart", "yearEnd", "termIndex", "semesterId", "scoreText", "gradePoint"):
    check(field in grade_map["fields"], f"grade map missing {field}")
check(
    grade_map["fields"]["termIndex"].get("map") == {"3": "1", "12": "2", "16": "3"},
    "grade term map",
)
check(
    grade_map["fields"]["yearEnd"].get("offset") == 1,
    "grade year offset",
)
check(
    {"semesters", "courses", "sessions", "exams", "grades",
     "syncCourses", "syncSessions", "syncExams", "syncGrades"}
    <= set(emits(flows["syncJwglxtFull"])),
    "full standard + preview emits",
)
check(
    any(step.get("op") == "parse_table" for step in full_steps),
    "full plan previews stay parse_table",
)

for name, expected in (
    ("syncAexpLight", "weekly"),
    ("syncAexpFull", "full"),
):
    flow = flows[name]
    steps = flow["steps"]
    check(
        any(step.get("op") == "storage_read"
            and step.get("key") == "source_aexp_enabled"
            and step.get("default") is True for step in steps),
        f"{name} default-enabled read",
    )
    check(
        "实验教务系统未启用" in json.dumps(flow, ensure_ascii=False),
        f"{name} disabled wording",
    )
    cas = next(step for step in steps if step.get("id") == "aexpCas")
    check(
        "sjjx.dean.swust.edu.cn" in cas["url"],
        f"{name} AEXP CAS service",
    )
    check(
        any(step.get("id") == "aexpWarmIndex" for step in steps)
        and any(step.get("id") == "aexpWarmLeft" for step in steps),
        f"{name} AEXP warm-up chain",
    )
    pages = next(step for step in steps if step.get("op") == "http_pages")
    check(pages["maxPages"] <= 12, f"{name} page bound")
    check(pages["pageStart"] == 2, f"{name} page starts at 2")
    check("page.pageNum" not in pages["firstUrl"], f"{name} page 1 has no pageNum")
    check("page.pageNum={{page}}" in pages["nextUrlTemplate"], f"{name} next page param")
    check(
        "currYearterm={{activeSemesterId}}" in pages["firstUrl"]
        and "currYearterm={{activeSemesterId}}" in pages["nextUrlTemplate"],
        f"{name} semester-scoped URL",
    )
    check("共\\s*(\\d+)\\s*页" == pages["totalPattern"], f"{name} total pattern")
    check(
        pages.get("savePagesAs") == "aexpPageBodies"
        and pages.get("saveCountAs") == "aexpPageCount",
        f"{name} page outputs",
    )
    parsed = next(step for step in steps if step.get("op") == "parse_tables")
    check(parsed["tableSelector"] == "table.tablelist", f"{name} AEXP table selector")
    check(parsed["all"] is True and parsed["allowEmpty"] is True, f"{name} AEXP table mode")
    expected_headers = {
        "courseName": {"课程名称", "课程"},
        "project": {"项目名称", "项目"},
        "timeText": {"上课时间", "时间"},
        "place": {"上课地点", "地点"},
        "teacher": {"指导老师", "教师"},
    }
    for field, wanted in expected_headers.items():
        check(
            set(aliases(parsed["columns"].get(field, ""))) == wanted,
            f"{name} AEXP column aliases {field}",
        )
    emitted = emits(flow)
    check(
        emitted.get("courses") == "aexpCourses"
        and emitted.get("sessions") == "aexpSessions"
        and emitted.get("syncCourses") == "aexpCourses"
        and emitted.get("syncSessions") == "aexpSessions",
        f"{name} AEXP course/session emits",
    )
    check(emitted.get("sourceId") == "sourceIdValue", f"{name} sourceId emit")
    check(
        any(step.get("op") == "set" and step.get("saveAs") == "sourceIdValue"
            and step.get("value") == "aexp" for step in steps),
        f"{name} sourceId aexp",
    )
    check(
        any(step.get("op") == "set" and step.get("saveAs") == "syncScope"
            and step.get("value") == expected for step in steps),
        f"{name} syncScope",
    )
    check(
        any(step.get("op") == "assert" and step.get("id") == "requireAexpData"
            and step.get("empty") is False for step in steps),
        f"{name} empty data guard",
    )
    check(
        any(step.get("op") == "assert" and step.get("input") == "aexpHtml"
            and step.get("notContains") == "登录超时" for step in steps)
        and any(step.get("op") == "assert" and step.get("input") == "aexpHtml"
                and step.get("notContains") == "越权访问" for step in steps),
        f"{name} timeout/forbidden checks",
    )
    if expected == "full":
        check(
            "历史学期未覆盖" in json.dumps(flow, ensure_ascii=False),
            "AEXP full must state unsupported historical terms",
        )

matrix = flows["syncMatrixFull"]
matrix_steps = matrix["steps"]
check(
    any(step.get("op") == "storage_read"
        and step.get("key") == "source_matrix_enabled"
        and step.get("default") is False for step in matrix_steps),
    "matrix default-disabled read",
)
check(
    "老教务系统未启用" in json.dumps(matrix, ensure_ascii=False),
    "matrix disabled wording",
)
check(
    any(step.get("op") == "request" and step.get("id") == "matrixCas"
        and "matrix.dean.swust.edu.cn" in step["url"]
        and "studentPortal%3ADEFAULT_EVENT" in step["url"]
        for step in matrix_steps),
    "matrix CAS service gateway",
)
check(
    any(step.get("op") == "assert" and step.get("id") == "matrixNoLogin"
        and step.get("notContains") == 'name="password"' for step in matrix_steps),
    "matrix login form guard",
)
links = next(step for step in matrix_steps if step.get("op") == "extract_links")
check(links["selector"] == "a[href]", "matrix link selector")
check(links["max"] == 8, "matrix link cap")
check(
    {"课表", "课程表", "成绩", "考试", "安排", "查询", "学生课表", "学期"}
    <= set(links["includeTextAny"]),
    "matrix link keywords",
)
check(
    {"logout", "javascript:"} <= set(links["excludeUrlContains"]),
    "matrix link excludes",
)
fetch = next(step for step in matrix_steps if step.get("op") == "fetch_urls")
check(fetch["input"] == "matrixLinks" and fetch["max"] == 8, "matrix bounded fetch")
matrix_parse = [s for s in matrix_steps if s.get("op") == "parse_tables"]
check(len(matrix_parse) == 4, "matrix parses portal+pages for grades/exams")
grade_parse = matrix_parse[0]
exam_parse = matrix_parse[2]
for field in ("courseName", "scoreText"):
    spec = grade_parse["columns"][field]
    check(
        not (isinstance(spec, dict) and spec.get("optional") is True),
        f"matrix grade required column {field}",
    )
for field in ("courseCode", "credit", "gradePoint", "courseType", "examType"):
    spec = grade_parse["columns"][field]
    check(
        isinstance(spec, dict) and spec.get("optional") is True
        and bool(spec.get("aliases")),
        f"matrix grade optional column {field}",
    )
for field in ("courseName", "examTime"):
    spec = exam_parse["columns"][field]
    check(
        not (isinstance(spec, dict) and spec.get("optional") is True),
        f"matrix exam required column {field}",
    )
emitted = emits(matrix)
check(
    {"semesters", "grades", "exams", "syncGrades", "syncExams"} <= set(emitted),
    "matrix standard + preview emits",
)
check(emitted.get("sourceId") == "sourceIdValue", "matrix sourceId emit")
check(
    any(step.get("op") == "set" and step.get("saveAs") == "sourceIdValue"
        and step.get("value") == "matrix" for step in matrix_steps),
    "matrix sourceId value",
)
check(
    any(step.get("op") == "assert" and step.get("id") == "requireMatrixData"
        and step.get("empty") is False for step in matrix_steps),
    "matrix empty data guard",
)

refresh = flows["refreshSources"]["steps"]
for key, default in (
    ("source_jwglxt_enabled", True),
    ("source_aexp_enabled", True),
    ("source_matrix_enabled", False),
):
    check(
        any(step.get("op") == "storage_read" and step.get("key") == key
            and step.get("default") is default for step in refresh),
        f"refresh defaults for {key}",
    )
check(
    any(step.get("id") == "sourceCountText"
        and step.get("saveAs") == "sourceCountText" for step in refresh),
    "refresh sourceCountText",
)
for prefix in ("jwglxt", "aexp", "matrix"):
    check(
        any(step.get("saveAs") == f"{prefix}BorderTone" for step in refresh)
        and any(step.get("saveAs") == f"{prefix}IconTone" for step in refresh)
        and any(step.get("saveAs") == f"{prefix}StatusLabel" for step in refresh)
        and any(step.get("saveAs") == f"{prefix}StatusTone" for step in refresh),
        f"refresh {prefix} tones/status",
    )
refresh_emits = emits(flows["refreshSources"])
for key in ("jwglxtEnabled", "aexpEnabled", "matrixEnabled", "sourceCountText",
            "jwglxtBorderTone", "aexpBorderTone", "matrixBorderTone",
            "jwglxtStatusLabel", "aexpStatusLabel", "matrixStatusLabel"):
    check(key in refresh_emits or key == "sourceCountText", f"refresh emit {key}")

for name, key, var in (
    ("toggleJwglxt", "source_jwglxt_enabled", "jwglxtEnabled"),
    ("toggleAexp", "source_aexp_enabled", "aexpEnabled"),
    ("toggleMatrix", "source_matrix_enabled", "matrixEnabled"),
):
    steps = flows[name]["steps"]
    check(
        any(step.get("op") == "storage_write" and step.get("key") == key
            for step in steps),
        f"{name} storage key",
    )
    check(emits(flows[name]).get(var) == "value", f"{name} emits switch value")

login = flows["loginWithSms"]["steps"]
check(
    any(step.get("id") == "verifyMenuHost"
        and step.get("op") == "assert"
        and step.get("input") == "menuUrl"
        and step.get("contains") == "jwxt.swust.edu.cn" for step in login),
    "login must separate final URL auth check",
)
login_marker = next(step for step in login if step.get("id") == "verifyMenuMarkers")
check(
    login_marker.get("message") == "教务服务列表响应格式异常，无法确认登录状态，请稍后重试",
    "login menu-format failure must not claim expired login",
)
check(
    any(step.get("op") == "request" and step.get("url", "").endswith("xbsy_cxJsxsMenuList.html")
        and step.get("saveUrlAs") == "menuUrl" for step in login),
    "login records menu final URL",
)

generator = (ROOT / "tools" / "build_v2_0_1_34.py").read_text(encoding="utf-8")
check("0.1.33" in generator and "0.1.34" in generator, "generator versions")
check("signing-key" not in generator and "private-key" not in generator,
      "generator must not reference keys")
check(
    json.loads((OLD / "views.json").read_text(encoding="utf-8")) == old_views,
    "0.1.33 views changed",
)

if errors:
    for item in errors:
        print("ERROR", item)
    print(f"FAILED {len(errors)} error(s)")
    sys.exit(1)
print("OK v2 0.1.34 static regression")
