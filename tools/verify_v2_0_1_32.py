#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static regression for cn.swust.campus-v2 0.1.32 (stdlib only)."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_DIR = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.32"
OLD_DIR = ROOT / "plugins-v2" / "cn.swust.campus-v2" / "0.1.31"

errors = []


def check(condition, message):
    if not condition:
        errors.append(message)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


manifest = load(VERSION_DIR / "manifest.json")
flows_doc = load(VERSION_DIR / "flows.json")
views_doc = load(VERSION_DIR / "views.json")
flows = flows_doc["flows"]
pages = views_doc["pages"]

check(manifest["schemaVersion"] == 2, "manifest must stay schemaVersion 2")
check(manifest["version"] == "0.1.32", "manifest version must be 0.1.32")
check(
    manifest["hostRange"] == ">=1.0.0 <2.0.0",
    "hostRange must stay compatible",
)
settings = [c for c in manifest["contributes"] if c["slot"] == "settings.entry"]
check(len(settings) == 1, "only one settings.entry contribution is allowed")
check(
    settings and settings[0].get("view") == "auth" and settings[0].get("label") == "登录与同步",
    "settings contribution must be 登录与同步 -> auth",
)
check(
    all(c.get("id") != "v2-jw-portal" for c in manifest["contributes"]),
    "old 新版教务 settings entry must be removed",
)

stale_pages = {"oldJw", "labJw", "hall", "bus"}
check(not (set(pages) & stale_pages), f"stale pages remain: {set(pages) & stale_pages}")
for required_page in (
    "academics",
    "hub",
    "calendar",
    "innovation",
    "innovationDetail",
    "credit",
    "auth",
    "jwPortal",
):
    check(required_page in pages, f"missing page {required_page}")


def walk(node):
    if isinstance(node, list):
        for item in node:
            yield from walk(item)
    elif isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)


web_nodes = []
for page_id, page in pages.items():
    for node in walk(page.get("root")):
        url = node.get("url", "")
        if isinstance(url, str) and url.startswith(("http://", "https://")):
            web_nodes.append((page_id, node))

check(bool(web_nodes), "hub must expose web entries")
for page_id, node in web_nodes:
    check(page_id == "hub", f"web jump must live on hub, found on {page_id}: {node.get('label')}")
    check(node.get("target") == "builtIn", f"web jump must use builtIn: {node.get('label')}")
check(
    all(node.get("type") != "link" for node in walk(views_doc)),
    "all web links should be hub actionRows with target builtIn",
)

hub = pages["hub"]
hub_routes = hub.get("routes", {})
check(hub_routes.get("openJwPortal") == "jwPortal", "hub must route to native query page")
for stale_route in ("openOldJw", "openLabJw", "openHall", "openBus"):
    check(stale_route not in hub_routes, f"stale hub route remains: {stale_route}")
managed = next(
    n for n in walk(hub["root"]) if n.get("type") == "managedSections"
)
section_ids = [item["id"] for item in managed["items"]]
check("jw" in section_ids, "hub must group 教务服务 section")
check(section_ids[0] == "calendar", "learning section should stay first")
jw_section = next(item for item in managed["items"] if item["id"] == "jw")
jw_urls = []
for node in walk(jw_section["children"]):
    url = node.get("url", "")
    if isinstance(url, str) and url.startswith("http"):
        jw_urls.append(url)
for must in (
    "https://jwxt.swust.edu.cn/jw-base/#/jw/homepage",
    "https://jwxt.swust.edu.cn/jw-base/#/05/N401605",
    "https://jwxt.swust.edu.cn/jw-base/#/03/N253512",
    "https://jwxt.swust.edu.cn/jw-base/#/04/N105515",
    "https://cas.swust.edu.cn/authserver/login",
):
    check(any(must in url for url in jw_urls), f"hub jw group missing {must}")
check(
    any(
        n.get("action") == "openJwPortal"
        for n in walk(jw_section["children"])
        if n.get("type") == "actionRow"
    ),
    "hub jw group must link to native query page",
)
manage = next(n for n in walk(hub["root"]) if n.get("type") == "manage")
check("jw" in [i["id"] for i in manage["items"]], "manage dialog must include jw")
check(
    "calendar,jw,innovation,shuttle,contacts,facilities"
    == flows["refreshHub"]["steps"][0]["default"],
    "refreshHub default order must include jw",
)

portal = pages["jwPortal"]
check(portal["actions"].get("loadEvaluations") == "loadEvaluations", "native eval query kept")
check(portal["actions"].get("loadSelection") == "loadSelectionStatus", "native selection query kept")
check(portal["actions"].get("loadPlan") == "loadAcademicPlan", "native plan query kept")
check("loginDirect" not in portal["actions"], "direct login experiment removed from portal")
check(not any(n.get("type") == "link" for n in walk(portal["root"])), "portal has no web jumps")
for flow_name in ("refreshJwPortal", "loadEvaluations", "loadSelectionStatus", "loadAcademicPlan"):
    check(flow_name in flows, f"missing native flow {flow_name}")
old_flows = load(OLD_DIR / "flows.json")["flows"]
for flow_name in ("refreshJwPortal", "loadEvaluations", "loadSelectionStatus", "loadAcademicPlan"):
    check(flows[flow_name] == old_flows[flow_name], f"native flow changed: {flow_name}")

auth = pages["auth"]
check(auth["actions"].get("login") == "smsLogin", "auth login must bind smsLogin")
check(auth.get("onLoad") == "refreshAuth", "auth page onLoad refreshAuth")
check(auth["actions"].get("syncLight") == "lightSync", "light sync binding")
check(auth["actions"].get("syncFull") == "fullSync", "full sync binding")
check(flows["lightSync"] != flows["fullSync"], "light/full must be distinct flows")
when_nodes = [n for n in walk(auth["root"]) if n.get("type") == "when"]
check(
    any(n.get("var") == "authenticated" and n.get("varEquals") == "" for n in when_nodes),
    "auth page needs unauthenticated branch",
)
check(
    any(n.get("var") == "authenticated" and n.get("varEquals") == "1" for n in when_nodes),
    "auth page needs authenticated branch",
)
auth_buttons = [n for n in walk(auth["root"]) if n.get("type") == "button"]
check(
    any(n.get("label") == "统一认证短信登录" and n.get("action") == "login" for n in auth_buttons),
    "unauthenticated SMS login trigger missing",
)
check(
    any(n.get("label") == "轻量同步" and n.get("action") == "syncLight" for n in auth_buttons),
    "light sync button missing",
)
check(
    any(n.get("label") == "全量同步" and n.get("action") == "syncFull" for n in auth_buttons),
    "full sync button missing",
)

sms_steps = flows["smsLogin"]["steps"]
prompts = [s for s in sms_steps if s["op"] == "prompt"]
check(len(prompts) == 2, "smsLogin must have exactly two prompt steps")
check(
    [f["name"] for f in prompts[0]["fields"]] == ["phone"]
    and prompts[0]["fields"][0]["kind"] == "phone",
    "first SMS prompt must be phone only",
)
check(
    [f["name"] for f in prompts[1]["fields"]] == ["code"]
    and prompts[1]["fields"][0]["kind"] == "otp"
    and prompts[1]["fields"][0]["secret"] is True,
    "second SMS prompt must be secret code only",
)
send_steps = [
    s for s in sms_steps
    if s["op"] == "request" and s["url"].endswith("/authserver/getDynamicCode")
]
check(len(send_steps) == 1, "one user trigger sends one dynamic code")
check(
    any(
        s["op"] == "request" and "xbsy_cxJsxsMenuList.html" in s["url"]
        for s in sms_steps
    ),
    "smsLogin must verify via JW service-list API",
)
check(
    not any(
        s["op"] == "request" and "xtgl/index_initMenu.html" in s.get("url", "")
        for s in sms_steps
    ),
    "smsLogin must not rely on old homepage gnmkdm text",
)
emit_users = []
for step in sms_steps:
    if step["op"] == "storage_write":
        check(step["key"] == "authenticated", f"unexpected storage key {step['key']}")
    if step["op"] == "emit":
        check(
            not any(x in step["saveAs"].lower() for x in ("phone", "code", "term")),
            f"credential/term emit must not exist: {step['saveAs']}",
        )
        emit_users.append(step["input"])
    if step["op"] == "prompt":
        for field in step["fields"]:
            check(
                field["name"] in ("phone", "code"),
                f"auth prompt must not ask {field['name']}",
            )
check(
    all(
        flows["smsLogin"]["steps"].index(
            next(s for s in sms_steps if s["op"] == "request" and "xbsy_cxJsxsMenuList.html" in s["url"])
        )
        < flows["smsLogin"]["steps"].index(s)
        for s in sms_steps
        if s["op"] == "storage_write" or s["op"] == "emit"
    ),
    "auth success state must be written only after service-list verification",
)

for flow_name in ("lightSync", "fullSync"):
    steps = flows[flow_name]["steps"]
    sync_prompts = [s for s in steps if s["op"] == "prompt"]
    check(len(sync_prompts) == 1, f"{flow_name} must prompt term only at sync time")
    check(
        [f["name"] for f in sync_prompts[0]["fields"]] == ["termYear", "termXqm"],
        f"{flow_name} sync prompt must be term selection",
    )
    requests = [s for s in steps if s["op"] == "request"]
    urls = [s["url"] for s in requests]
    check(
        any("xbsy_cxJsxsMenuList.html" in u for u in urls),
        f"{flow_name} must verify via service-list API",
    )
    check(
        not any("xtgl/index_initMenu.html" in u for u in urls),
        f"{flow_name} must not rely on old homepage",
    )
    summaries = [
        s["value"]
        for s in steps
        if s.get("op") == "set" and s.get("saveAs") == "syncSummary"
    ]
    check(
        summaries
        and "仅预览" in summaries[0]
        and "尚未写回" in summaries[0],
        f"{flow_name} must disclose preview-only scope",
    )
check(len([s for s in flows["lightSync"]["steps"] if s["op"] == "request"]) == 3, "light sync requests")
check(len([s for s in flows["fullSync"]["steps"] if s["op"] == "request"]) == 5, "full sync requests")
check(
    any("cjcx_cxXsgrcj.html" in s["url"] for s in flows["fullSync"]["steps"] if s["op"] == "request")
    and not any(
        "cjcx_cxXsgrcj.html" in s["url"]
        for s in flows["lightSync"]["steps"]
        if s["op"] == "request"
    ),
    "full sync grades query must differ from light sync",
)
check(
    any("xsxyqk_cxXsxyqkIndex.html" in s["url"] for s in flows["fullSync"]["steps"] if s["op"] == "request"),
    "full sync plan query missing",
)
check(
    not any(
        "xsxyqk_cxXsxyqkIndex.html" in s["url"]
        for s in flows["lightSync"]["steps"]
        if s["op"] == "request"
    ),
    "light sync must not query plan",
)

build_script = (ROOT / "tools" / "build_v2_0_1_32.py").read_text(encoding="utf-8")
check("0.1.31" in build_script and "0.1.32" in build_script, "generator versions")
check(
    not re.search(r"signing-key|private-key|password|getDynamicCode[^\n]*print", build_script),
    "generator must not reference secret material or print credentials",
)

if errors:
    for item in errors:
        print("ERROR", item)
    print(f"FAILED {len(errors)} error(s)")
    sys.exit(1)
print("OK v2 0.1.32 static regression")
