#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static regression for cn.swust.campus-v2 0.1.33 (stdlib only)."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEW = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.33"
OLD = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.32"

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


manifest = load(NEW / "manifest.json")
flows = load(NEW / "flows.json")["flows"]
old_flows = load(OLD / "flows.json")["flows"]
views = load(NEW / "views.json")
pages = views["pages"]

check(manifest["schemaVersion"] == 2, "manifest schemaVersion must stay 2")
check(manifest["version"] == "0.1.33", "version must be 0.1.33")
settings = [c for c in manifest["contributes"] if c["slot"] == "settings.entry"]
check(len(settings) == 1 and settings[0]["view"] == "auth", "single settings entry")

check("auth" in pages, "sources page missing")
auth = pages["auth"]
check(auth["title"] == "数据源", "page title must be 数据源")
check(auth.get("onLoad") == "refreshSources", "onLoad must refreshSources")
for action in (
    "sendSmsCode",
    "loginWithSms",
    "signOut",
    "toggleJwglxt",
    "lightSync",
    "fullSync",
):
    check(action in auth["actions"], f"missing page action {action}")
check("routes" not in auth, "sources page should rely on app bar back")

# No extra web jumps on the sources page; hub keeps 0.1.32 links only.
for node in walk(auth["root"]):
    url = node.get("url", "")
    check(
        not (isinstance(url, str) and url.startswith(("http://", "https://"))),
        f"sources page must not add web jump: {url}",
    )
check(
    old_flows["refreshJwPortal"] == flows["refreshJwPortal"]
    and old_flows["loadEvaluations"] == flows["loadEvaluations"]
    and old_flows["loadSelectionStatus"] == flows["loadSelectionStatus"]
    and old_flows["loadAcademicPlan"] == flows["loadAcademicPlan"],
    "native query flows must stay unchanged",
)

# Identity states, SMS login form, logout confirm, data sources and sync UI.
auth_texts = [
    n.get("value")
    for n in walk(auth["root"])
    if n.get("type") == "styledText" and isinstance(n.get("value"), str)
]
for exact in (
    "需要校园网环境",
    "登录与同步必须连接 SWUST 校园网 WiFi，或先开启 aTrust VPN。\n"
    "在移动数据 / 校外网络下会提示登录失效或同步超时。",
    "旧系统",
    "矩阵教务是老系统，只提供部分成绩，接口也不稳定。"
    "新教务已经覆盖它的功能，除非新教务取不到数据，否则不用开。",
    "首次登录自动全量同步。若未取到数据，可点「全量」重试。",
    "轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。",
    "关于登录",
):
    check(any(exact in (t or "") for t in auth_texts), f"missing exact text: {exact}")

when_vars = [
    (n.get("var"), n.get("varEquals"))
    for n in walk(auth["root"])
    if n.get("type") == "when"
]
for state in ("signedOut", "signedIn", "reauthRequired"):
    check(("authState", state) in when_vars, f"missing authState branch {state}")
check(("recommendedFull", True) in when_vars, "missing recommendedFull tip branch")
check(("recommendedFull", False) in when_vars, "missing weekly tip branch")
check(("hasSuccessfulSync", True) in when_vars, "missing last success branch")
check(("hasSyncResult", True) in when_vars, "missing sync change branch")

form_sheets = [n for n in walk(auth["root"]) if n.get("type") == "formSheet"]
check(has_form := bool(form_sheets), "missing formSheet")
if has_form:
    for form in form_sheets:
        check(
            [f["name"] for f in form["fields"]] == ["phone", "code"],
            "login form must have only phone/code fields",
        )
        check(
            [a["action"] for a in form["actions"]] == ["sendSmsCode", "loginWithSms"],
            "login form actions",
        )
        send = form["actions"][0]
        login = form["actions"][1]
        check(
            send.get("countdownSeconds") == 60
            and send.get("countdownLabel") == "重新发送({{seconds}}s)",
            "60s countdown contract",
        )
        check(
            send.get("seedFields") == {"phone": "phone"},
            "send code seed phone",
        )
        check(
            login.get("closeOnSuccess") is True
            and login.get("seedFields") == {"phone": "phone", "code": "code"},
            "login submit seed and close",
        )
        check(
            form.get("infoTextField") == "smsInfo"
            and form.get("errorTextField") == "smsError"
            and form.get("footerText")
            == "短信由学校统一身份认证平台下发。动态码有效期通常为 5 分钟。",
            "login form feedback/footer",
        )

dialogs = [n for n in walk(auth["root"]) if n.get("type") == "dialog"]
check(
    any(
        d.get("title") == "退出统一身份认证？"
        and d.get("action") == "signOut"
        and d.get("confirmLabel") == "退出"
        and d.get("closeOnConfirm") is True
        and "已同步的课表与成绩不受影响" in json.dumps(d, ensure_ascii=False)
        for d in dialogs
    ),
    "logout confirmation dialog",
)

switches = [n for n in walk(auth["root"]) if n.get("type") == "switchRow"]
check(len(switches) == 3, f"expected 3 switch rows, got {len(switches)}")
by_label = {s["label"]: s for s in switches}
check(
    set(by_label) == {"新教务系统", "实验教务系统", "老教务系统"},
    "switch row labels",
)
check(
    by_label.get("新教务系统", {}).get("valueField") == "jwglxtEnabled"
    and by_label.get("新教务系统", {}).get("action") == "toggleJwglxt",
    "jwglxt switch wiring",
)
for label in ("实验教务系统", "老教务系统"):
    row = by_label.get(label, {})
    check(
        row.get("value") is False
        and row.get("enabled") is False
        and row.get("badge") == "暂未接入",
        f"{label} must be truthfully unavailable",
    )

buttons = [n for n in walk(auth["root"]) if n.get("type") == "button"]
light = [b for b in buttons if b.get("label") == "轻量同步"]
full = [b for b in buttons if b.get("label") == "全量"]
check(
    len(light) == 1
    and light[0].get("action") == "lightSync"
    and light[0].get("icon") == "refresh"
    and light[0].get("loadingField") == "syncBusy"
    and light[0].get("disabledField") == "syncBusy"
    and light[0].get("height") == 46,
    "light sync button contract",
)
check(
    len(full) == 1
    and full[0].get("action") == "fullSync"
    and full[0].get("icon") == "cloudDownload"
    and full[0].get("disabledField") == "syncBusy"
    and full[0].get("height") == 46,
    "full sync button contract",
)

# Flows: no prompts anywhere in login/sync; no term code input.
for name in ("sendSmsCode", "loginWithSms", "signOut", "lightSync", "fullSync"):
    check(name in flows, f"missing flow {name}")
    check(
        not any(s["op"] == "prompt" for s in flows[name]["steps"]),
        f"{name} must not prompt",
    )

sms = flows["sendSmsCode"]["steps"]
code_posts = [
    s
    for s in sms
    if s["op"] == "request" and s["url"].endswith("/authserver/getDynamicCode")
]
check(len(code_posts) == 1 and code_posts[0]["method"] == "POST", "one dynamic code POST")
check(
    code_posts[0]["headers"]["User-Agent"].find("Android") >= 0,
    "send code mobile UA",
)
check("发送失败" in json.dumps(sms, ensure_ascii=False), "send failure message")

login = flows["loginWithSms"]["steps"]
login_posts = [
    s
    for s in login
    if s["op"] == "request"
    and s["method"] == "POST"
    and s["url"].endswith("/authserver/login")
]
check(len(login_posts) == 1, "one CAS login POST")
if login_posts:
    form = login_posts[0]["form"]
    check(
        form["lm"] == "dynamicLogin"
        and form["dynamicCode"] == "{{code}}"
        and form["username"] == "{{phone}}"
        and "_eventId" in form
        and "execution" in form,
        "SMS CAS login form fields",
    )
check(
    any(s["op"] == "request" and "xbsy_cxJsxsMenuList.html" in s["url"] for s in login),
    "login must verify via service-list API",
)
check(
    not any(s["op"] == "request" and "xtgl/index_initMenu.html" in s["url"] for s in login),
    "login must not rely on old homepage",
)
check(
    any(s["op"] == "session_activate" and s["input"] == "phone" for s in login),
    "login must activate host memory session",
)
login_emits = {s["saveAs"] for s in login if s["op"] == "emit"}
check(
    {"authenticated", "authPhoneMasked", "loginSucceeded"} <= login_emits
    and "afterLoginFullAction" in login_emits
    and "afterLoginWeeklyAction" in login_emits,
    "login emits session and follow-up action ids",
)
check(
    not any(s["op"] == "storage_write" for s in login),
    "login must not persist credentials/session flag in plugin storage",
)
login_text = json.dumps(login, ensure_ascii=False)
check("termYear" not in login_text and "termXqm" not in login_text, "no auth term input")
check("afterLoginFullAction" in login_text and "fullSync" in login_text, "afterLoginFullAction")
check("afterLoginWeeklyAction" in login_text and "lightSync" in login_text, "afterLoginWeeklyAction")
check(
    "fullSync" in auth["actions"] and "lightSync" in auth["actions"],
    "follow-up action ids must exist in page.actions",
)

logout = flows["signOut"]["steps"]
check(any(s["op"] == "session_logout" for s in logout), "signOut calls session_logout")
check(
    {s["saveAs"] for s in logout if s["op"] == "emit"}
    >= {"authenticated", "authPhoneMasked", "loginSucceeded"},
    "signOut emits signed-out values",
)

for name, expected_requests in (("lightSync", 3), ("fullSync", 5)):
    steps = flows[name]["steps"]
    requests = [s for s in steps if s["op"] == "request"]
    urls = [s["url"] for s in requests]
    check(len(requests) == expected_requests, f"{name} requests {expected_requests}")
    check("activeSemesterId" in json.dumps(steps, ensure_ascii=False), f"{name} uses activeSemesterId")
    check(
        "currentTermYear" not in json.dumps(steps, ensure_ascii=False)
        and "termPrompt" not in json.dumps(steps, ensure_ascii=False),
        f"{name} must not ask term code",
    )
    check(
        any(s["op"] == "map_value" and s.get("values") == {"1": "3", "2": "12", "3": "16"} for s in steps),
        f"{name} term mapping",
    )
    check(
        any(s["op"] == "set" and s["saveAs"] == "writeback" and s["value"] is True for s in steps)
        and any(s["op"] == "emit" and s["saveAs"] == "writeback" for s in steps),
        f"{name} writeback=true output",
    )
    emits = {s["saveAs"] for s in steps if s["op"] == "emit"}
    check(
        {"semesters", "courses", "sessions", "exams", "syncCourses", "syncSessions", "syncExams"}
        <= emits,
        f"{name} standard + preview outputs",
    )
    check("gnmkmc" in json.dumps(steps, ensure_ascii=False), f"{name} service-list proof")
    check(
        "没有启用的数据源" in json.dumps(steps, ensure_ascii=False),
        f"{name} disabled source guard",
    )
    check(
        any(s["op"] == "storage_read" and s.get("key") == "source_jwglxt_enabled" for s in steps),
        f"{name} reads source switch",
    )
    if name == "fullSync":
        check("grades" in emits and "syncGrades" in emits, "full grades standard + preview")
        check("syncPlanRequired" in steps[-1] or any(
            s.get("saveAs") == "syncPlanRequired" for s in steps
        ), "full plan preview")

full_steps = flows["fullSync"]["steps"]
grade_map = next(s for s in full_steps if s["id"] == "mapGrades")["fields"]
check(
    grade_map["termIndex"].get("map") == {"3": "1", "12": "2", "16": "3"}
    and grade_map["yearEnd"].get("offset") == 1
    and grade_map["semesterId"].get("value") == "{{yearStart}}-{{yearEnd}}-{{termIndex}}",
    "grade row semester mapping contract",
)
exam_map = next(s for s in full_steps if s["id"] == "mapExams")["fields"]
check(
    exam_map["semesterId"].get("value") == "{{yearStart}}-{{yearEnd}}-{{termIndex}}"
    and exam_map["examDate"].get("regex") is not None
    and exam_map["startTime"].get("regex") is not None
    and exam_map["endTime"].get("regex") is not None,
    "exam row date/time/semester mapping",
)

refresh = flows["refreshSources"]["steps"]
check(
    any(s["op"] == "map_value" and s["input"] == "jwglxtEnabled" for s in refresh),
    "refreshSources maps bool input",
)
check(
    any(
        s["op"] == "set"
        and s["saveAs"] == "sourceStatusKey"
        and "syncResultNeedsLogin" in s["value"]
        for s in refresh
    ),
    "refreshSources status key",
)
check(
    any(s["op"] == "storage_write" and s.get("key") == "source_jwglxt_enabled" for s in flows["toggleJwglxt"]["steps"]),
    "toggleJwglxt storage key",
)
for name in ("toggleAexp", "toggleMatrix"):
    check("暂未接入" in json.dumps(flows[name], ensure_ascii=False), f"{name} truthful notice")

gen = (ROOT / "tools" / "build_v2_0_1_33.py").read_text(encoding="utf-8")
check("0.1.32" in gen and "0.1.33" in gen, "generator versions")
check(
    "signing-key" not in gen and "private-key" not in gen,
    "generator must not reference keys",
)

if errors:
    for item in errors:
        print("ERROR", item)
    print(f"FAILED {len(errors)} error(s)")
    sys.exit(1)
print("OK v2 0.1.33 static regression")
