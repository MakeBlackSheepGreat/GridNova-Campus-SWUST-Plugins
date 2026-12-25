#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static regression for cn.swust.campus-v2 0.1.37 (stdlib only)."""
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.37"
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.35"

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
check(manifest["version"] == "0.1.37", "version must be 0.1.37")
check(manifest["id"] == "cn.swust.campus-v2", "plugin id changed")
check(old_manifest["version"] == "0.1.35", "immutable 0.1.35 changed")
check(len(list(OLD.iterdir())) >= 8, "0.1.35 signed release files missing")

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
signed_names = (
    "plugin.gnplugin",
    "plugin.sig.json",
    "publisher.json",
    "plugin.gnplugin.zip",
)
signed_present = [name for name in signed_names if (NEW / name).is_file()]
if signed_present:
    missing_signed = [name for name in signed_names if name not in signed_present]
    check(
        not missing_signed,
        f"0.1.37 signed release incomplete: missing {missing_signed}",
    )
    if not missing_signed:
        for name in signed_names:
            check((NEW / name).stat().st_size > 0, f"0.1.37 signed file empty: {name}")
        try:
            sig = load(NEW / "plugin.sig.json")
            publisher = load(NEW / "publisher.json")
            check(
                isinstance(sig.get("artifactDigest"), str)
                and len(sig["artifactDigest"]) == 64
                and all(ch in "0123456789abcdef" for ch in sig["artifactDigest"]),
                "0.1.37 signature artifactDigest invalid",
            )
            check(
                sig.get("algorithm") == "ed25519"
                and publisher.get("algorithm") == "ed25519"
                and sig.get("keyId") == publisher.get("keyId"),
                "0.1.37 signature/publisher identity mismatch",
            )
        except Exception as exc:
            check(False, f"0.1.37 signature metadata invalid: {exc}")
        try:
            with zipfile.ZipFile(NEW / "plugin.gnplugin.zip") as bundle:
                expected = {
                    "README.md",
                    "plugin.gnplugin",
                    "plugin.sig.json",
                    "publisher.json",
                }
                check(
                    set(bundle.namelist()) == expected,
                    "0.1.37 offline zip entries mismatch",
                )
                for name in expected & set(bundle.namelist()):
                    check(
                        bundle.read(name) == (NEW / name).read_bytes(),
                        f"0.1.37 offline zip differs from disk: {name}",
                    )
        except Exception as exc:
            check(False, f"0.1.37 offline zip invalid: {exc}")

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
    "restoreSession": "restoreSession",
}
for action, flow_id in required_actions.items():
    check(
        auth["actions"].get(action) == flow_id,
        f"auth action {action} must map to {flow_id}",
    )
    check(flow_id in flows, f"missing flow {flow_id}")

expected_source_sync = {
    "lightSync": [
        ("syncJwglxtLight", "jwglxt", "jwglxtEnabled", "新教务"),
        ("syncAexpLight", "aexp", "aexpEnabled", "实验教务"),
    ],
    "fullSync": [
        ("syncJwglxtFull", "jwglxt", "jwglxtEnabled", "新教务"),
        ("syncAexpFull", "aexp", "aexpEnabled", "实验教务"),
        ("syncMatrixFull", "matrix", "matrixEnabled", "老教务"),
    ],
}
check(
    auth.get("sourceSync") == {
        group: [
            {
                "action": action,
                "sourceId": source_id,
                "enabledField": enabled_field,
                "label": label,
            }
            for action, source_id, enabled_field, label in entries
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
views_text = json.dumps(views, ensure_ascii=False)
for stale in (
    "当前运行期间隔离保存在内存中",
    "仅内存",
    "等待确认",
    "同步到本机？",
):
    check(stale not in views_text, f"stale sync/session wording in views: {stale}")
check(
    "安装启用即授权" in json.dumps(manifest["features"], ensure_ascii=False),
    "manifest must state install/enable authorization",
)
restore_buttons = [
    node
    for node in auth_nodes
    if node.get("type") == "button"
    and node.get("action") == "restoreSession"
    and node.get("label") == "恢复登录"
]
restore_when = [
    node
    for node in auth_nodes
    if node.get("type") == "when"
    and node.get("var") == "sessionRestorePending"
    and node.get("varEquals") is True
]
check(
    len(restore_buttons) == 1
    and len(restore_when) == 1
    and any(child in restore_when[0].get("children", []) for child in restore_buttons),
    "pending session restore must expose reachable restore button",
)
check(
    "会话由应用隔离保存" in views_text
    and "服务端明确设置有效期的 Cookie" in views_text,
    "login about text must reflect persistent-cookie verification",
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
    all(
        next(step for step in full_steps if step.get("id") == step_id).get("op")
        == "parse_tables"
        and next(
            step for step in full_steps if step.get("id") == step_id
        ).get("allowEmpty")
        is True
        for step_id in ("parsePlanRequired", "parsePlanElective", "parsePlanOther")
    ),
    "full plan previews allow empty rows",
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
check("sourceCountText" in emits(flows["refreshSources"]), "refresh sourceCountText emitted")
for prefix in ("jwglxt", "aexp", "matrix"):
    check(
        any(step.get("saveAs") == f"{prefix}BorderTone" for step in refresh)
        and any(step.get("saveAs") == f"{prefix}IconTone" for step in refresh),
        f"refresh {prefix} tones",
    )
refresh_emits = emits(flows["refreshSources"])
for key in ("jwglxtEnabled", "aexpEnabled", "matrixEnabled", "sourceCountText",
            "jwglxtStatusLabel", "aexpStatusLabel", "matrixStatusLabel"):
    check(key in refresh_emits, f"refresh emit {key}")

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

full = flows["syncJwglxtFull"]
full_steps = full["steps"]
full_emits = emits(full)
check(
    any(
        step.get("op") == "request"
        and step.get("id") == "fetchProfile"
        and "jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsgrxx.html" in step.get("url", "")
        and "gnmkdm=N100801" in step.get("url", "")
        and step.get("responseType") == "html"
        and step.get("saveAs") == "profileHtml"
        for step in full_steps
    ),
    "full sync profile request contract",
)
profile_parse = next(
    step for step in full_steps if step.get("id") == "parseProfile"
)
check(
    profile_parse.get("op") == "parse_html_records"
    and profile_parse.get("input") == "profileHtml"
    and profile_parse.get("saveAs") == "profileRows"
    and profile_parse.get("allowEmpty") is True
    and "itemSelector" not in profile_parse,
    "profile parse_html_records mode",
)
profile_fields = profile_parse.get("fields", {})
for field, expected_ids in {
    "studentNo": {"#xh_id", "#xh"},
    "name": {"#xm"},
    "college": {"#dwmc", "#jg_id"},
    "major": {"#zymc", "#zy_id"},
    "className": {"#bjmc", "#bj_id"},
    "grade": {"#nj", "#dqxnd"},
    "education": {"#pycc", "#xz"},
}.items():
    spec = profile_fields.get(field, {})
    selectors = set(spec.get("selectors", []))
    check(
        expected_ids <= selectors
        and spec.get("attributes") == ["value"]
        and spec.get("textFallback") is True
        and spec.get("optional") is True,
        f"profile field selectors/fallback {field}",
    )
check(
    "enrollmentDate" not in profile_fields and "updatedAt" not in profile_fields,
    "profile must not invent unconfirmed enrollment/updated fields",
)
check(
    any(
        step.get("op") == "extract"
        and step.get("id") == "extractProfile"
        and step.get("input") == "profileRows"
        and step.get("format") == "json"
        and step.get("path") == "0"
        and step.get("saveAs") == "profileRow"
        for step in full_steps
    ),
    "profile single record extraction",
)

req_parse = next(
    step for step in full_steps if step.get("id") == "parsePlanRequirements"
)
check(
    req_parse.get("op") == "parse_html_records"
    and req_parse.get("input") == "syncPlanPage"
    and req_parse.get("itemSelector") == "[xfyqjd_id]"
    and req_parse.get("allowEmpty") is True
    and req_parse.get("saveAs") == "planRequirementsRaw",
    "plan requirements parse_html_records contract",
)
req_fields = req_parse.get("fields", {})
check(
    req_fields.get("id", {}).get("attributes") == ["xfyqjd_id"]
    and req_fields.get("earnedCredit", {}).get("selectors") == ["p"]
    and req_fields.get("earnedCredit", {}).get("attributes") == ["yxxf"]
    and req_fields.get("requiredCredit", {}).get("attributes") == ["yqzdxf"]
    and req_fields.get("passed", {}).get("attributes") == ["sftg"]
    and req_fields.get("name", {}).get("optional") is True,
    "plan requirements field/attr contract",
)
plan_parse = next(
    step for step in full_steps if step.get("id") == "parsePlanCourseTables"
)
check(
    plan_parse.get("op") == "parse_tables"
    and plan_parse.get("input") == "syncPlanPage"
    and plan_parse.get("tableSelector") == "table.table.text-center"
    and plan_parse.get("all") is True
    and plan_parse.get("allowEmpty") is True,
    "plan courses three-table aggregation",
)
plan_columns = plan_parse.get("columns", {})
check(
    aliases(plan_columns.get("actualTerm")) == ["学期"]
    and aliases(plan_columns.get("suggestedTerm")) == ["学期"]
    and list(plan_columns).index("actualTerm")
    < list(plan_columns).index("suggestedTerm")
    and "statusRaw" in plan_columns
    and "courseName" in plan_columns,
    "plan courses canonical column order and headers",
)
plan_map = next(step for step in full_steps if step.get("id") == "mapPlanCourses")
plan_fields = plan_map.get("fields", {})
check(
    plan_map.get("op") == "map_records"
    and plan_map.get("input") == "planCourseRows"
    and plan_map.get("itemsMissingAsEmpty") is True
    and plan_map.get("skipNonMapItems") is True,
    "plan course row mapping options",
)
status_map = plan_fields.get("status", {}).get("map", {})
check(
    status_map.get("4") == "4"
    and status_map.get("已修完") == "4"
    and status_map.get("未修") == "1"
    and status_map.get("在修") == "3"
    and set(status_map.values()) <= {"1", "3", "4"},
    "plan statuses normalize to 1/3/4",
)
check(
    plan_fields.get("semesterName", {}).get("value")
    == "{{actualYear?}}-{{actualTerm?}}"
    and plan_fields.get("suggestedSemester", {}).get("value")
    == "{{suggestedYear?}}-{{suggestedTerm?}}"
    and plan_fields.get("inPlan", {}).get("type") == "bool",
    "plan semester optional templates and inPlan",
)
check(
    {"planCourses", "planRequirements", "profile"} <= set(full_emits)
    and full_emits.get("planCourses") == "planCourses"
    and full_emits.get("planRequirements") == "planRequirements"
    and full_emits.get("profile") == "profileRow",
    "plan/profile emitted only by full owner flow",
)
check(
    "sourceId" not in full_emits
    and "pdfPlan" not in full_emits
    and "pdfPlanIssue" not in full_emits,
    "full owner keeps plugin source and omits PDF fields",
)
check(
    {"planCourses", "planRequirements", "profile"}.isdisjoint(emits(flows["syncAexpFull"]))
    and {"planCourses", "planRequirements", "profile"}.isdisjoint(emits(flows["syncMatrixFull"]))
    and {"planCourses", "planRequirements", "profile"}.isdisjoint(emits(flows["syncJwglxtLight"])),
    "non-owner sources omit plan/profile outputs",
)
check(
    any(
        step.get("op") == "filter_list"
        and step.get("id") == "filterPlanCourseName"
        and step.get("notEmpty") is True
        for step in full_steps
    )
    and any(
        step.get("op") == "filter_list"
        and step.get("id") == "filterPlanRequirementId"
        and step.get("notEmpty") is True
        for step in full_steps
    ),
    "empty plan rows filtered",
)
check(
    "等待确认写回" not in json.dumps(flows, ensure_ascii=False),
    "sync summaries must not report waiting confirmation",
)

restore = flows["restoreSession"]
restore_steps = restore["steps"]
check(
    any(
        step.get("op") == "request"
        and step.get("id") == "restoreProbe"
        and "xbsy_cxJsxsMenuList.html" in step.get("url", "")
        and step.get("saveUrlAs") == "restoreUrl"
        for step in restore_steps
    ),
    "restore session probe",
)
check(
    any(
        step.get("op") == "session_activate"
        and step.get("verifyExisting") is True
        and "input" not in step
        and step.get("saveAs") == "authPhoneMasked"
        for step in restore_steps
    ),
    "restore uses verifyExisting without raw phone",
)
restore_emits = emits(restore)
check(
    {"authenticated", "authPhoneMasked", "authState", "needsReauth",
     "sessionRestorePending"} <= set(restore_emits),
    "restore emits verified session state",
)
check(
    "session_logout" not in json.dumps(restore, ensure_ascii=False)
    and "phone" not in json.dumps(restore, ensure_ascii=False),
    "restore does not log out before verification or accept phone input",
)

generator = (ROOT / "tools" / "build_v2_0_1_37.py").read_text(encoding="utf-8")
check("0.1.37" in generator and "0.1.35" in generator, "generator versions")
check("signing-key" not in generator and "private-key" not in generator,
      "generator must not reference keys")
check(
    json.loads((OLD / "views.json").read_text(encoding="utf-8")) == old_views,
    "0.1.35 views changed",
)


# 0.1.37 specific assertions
check("afterAction" not in auth, "no unsupported afterAction page field")
for name in ("syncJwglxtLight", "syncJwglxtFull", "syncAexpLight", "syncAexpFull", "syncMatrixFull"):
    st = flows[name]["steps"]
    check(len(st) <= 128, f"{name} step count <= 128")
    prefix = "jwglxt" if name.startswith("syncJwglxt") else ("aexp" if name.startswith("syncAexp") else "matrix")
    writes = [s["key"] for s in st if s.get("op") == "storage_write"]
    check(f"state_{prefix}" in writes and f"detail_{prefix}" in writes and f"progress_{prefix}" in writes, f"{name} persists own state/detail/progress")
    scoped = [k for k in writes if k.startswith(("state_", "detail_", "scope_", "progress_"))]
    check(all(k in (f"state_{prefix}", f"detail_{prefix}", f"scope_{prefix}", f"progress_{prefix}") for k in scoped), f"{name} never writes other source keys")

check(len(refresh) <= 128, "refreshSources step count <= 128")
for label, prefix in (("新教务系统", "jwglxt"), ("实验教务系统", "aexp"), ("老教务系统", "matrix")):
    row = switches.get(label, {})
    check(row.get("badge") == "{{" + prefix + "StatusLabel}}", f"{label} badge own field")
    check(row.get("badgeToneField") == prefix + "StatusTone", f"{label} tone own field")
    check(row.get("subtitle") == "{{" + prefix + "StatusDetail}}", f"{label} subtitle own effective detail")
check("syncResultNeedsLogin" not in [n.get("var") for n in auth_nodes if n.get("type") == "when"], "no global needsLogin banner inside cards")
check(
    sum(1 for n in auth_nodes if n.get("type") == "progress" and n.get("value") == "{{jwglxtProgressValue}}") == 1
    and sum(1 for n in auth_nodes if n.get("type") == "progress" and n.get("value") == "{{aexpProgressValue}}") == 1
    and sum(1 for n in auth_nodes if n.get("type") == "progress" and n.get("value") == "{{matrixProgressValue}}") == 1,
    "three per-source progress bars bound to own progress value",
)
for prefix in ("jwglxt", "aexp", "matrix"):
    for code in ("syncing", "failed", "offline", "needsLogin"):
        check(
            any(n.get("type") == "when" and n.get("var") == f"{prefix}EffectiveCode" and n.get("varEquals") == code for n in auth_nodes),
            f"{prefix} structured block for {code}",
        )
check(
    next(s for s in refresh if s.get("id") == "mergeSourceDetailRows")["inputs"] == ["jwDetailRows", "aeDetailRows", "mxDetailRows"],
    "sourceDetailRows covers three sources in fixed order",
)
views_text = json.dumps(views, ensure_ascii=False)
check("已安装并启用的数据源直接写回，同步结果汇总展示" in views_text, "sync feedback summary wording")
check("等待确认写回" not in json.dumps(flows, ensure_ascii=False), "no waiting-confirmation text")

if errors:
    for item in errors:
        print("ERROR", item)
    print(f"FAILED {len(errors)} error(s)")
    sys.exit(1)
print("OK v2 0.1.37 static regression")
