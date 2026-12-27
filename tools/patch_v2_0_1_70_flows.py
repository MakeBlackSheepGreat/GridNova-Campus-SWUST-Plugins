#!/usr/bin/env python3
"""0.1.70 流程补丁：会话失效图形验证码恢复与考试轻量同步。

新增两条流程，不改动 0.1.69 既有流程：

- ``recoverSessionCaptcha``：账号/密码 + 图形验证码的 CAS 密码通道恢复。
  取消发生在提示或验证码阶段时，流程在提交登录前中断；登录成功后只做
  一次教务菜单确认，再激活会话。
- ``syncExamsLight``：考试分段专用轻量同步。只做一次会话探测，随后抓取
  当学期考试并写回考试行，不改课表、成绩或培养方案。
"""
from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path

DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)
LOGIN_URL = (
    "https://cas.swust.edu.cn/authserver/login"
    "?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin"
)
MENU_URL = "https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html"
EXAM_URL = (
    "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html"
    "?doType=query&gnmkdm=N358105"
)

RECOVER_SESSION_CAPTCHA = {
    "id": "recoverSessionCaptcha",
    "steps": [
        {
            "id": "r70ReadDesktopUa",
            "op": "storage_read",
            "key": "ua.desktop",
            "default": DESKTOP_UA,
            "saveAs": "uaDesktop",
        },
        {
            "id": "r70PromptCredentials",
            "op": "prompt",
            "fields": [
                {
                    "name": "username",
                    "label": "统一身份认证账号",
                    "secret": False,
                    "kind": "text",
                },
                {
                    "name": "password",
                    "label": "统一身份认证密码",
                    "secret": True,
                    "kind": "text",
                },
            ],
        },
        {
            "id": "r70OpenLoginPage",
            "op": "request",
            "method": "GET",
            "url": LOGIN_URL,
            "headers": {"User-Agent": "{{uaDesktop}}"},
            "responseType": "html",
            "saveAs": "casLoginPage",
            "saveUrlAs": "casLoginUrl",
        },
        {
            "id": "r70AssertLoginForm",
            "op": "assert",
            "input": "casLoginPage",
            "contains": 'name="lm"',
            "message": "统一身份认证登录页结构异常，请稍后重试",
        },
        {
            "id": "r70AssertPasswordForm",
            "op": "assert",
            "input": "casLoginPage",
            "contains": 'name="password"',
            "message": "当前登录页未提供密码通道，无法执行验证码恢复",
        },
        {
            "id": "r70ExtractExecution",
            "op": "extract",
            "input": "casLoginPage",
            "format": "regex",
            "pattern": r'name="execution"\s+value="([^"]+)"',
            "group": 1,
            "optional": True,
            "default": "e1s1",
            "saveAs": "execution",
        },
        {
            "id": "r70AssertCaptchaPresent",
            "op": "assert",
            "input": "casLoginPage",
            "contains": "captcha",
            "message": "统一身份认证未返回图形验证码，无法执行验证码恢复",
        },
        {
            "id": "r70ExtractCaptchaPath",
            "op": "extract",
            "input": "casLoginPage",
            "format": "regex",
            "pattern": r'<img[^>]*src="(?:https?://[^/"]+)?(?:/authserver/)?([^"]*captcha[^"]*)"',
            "group": 1,
            "saveAs": "captchaPath",
        },
        {
            "id": "r70SetCaptchaUrl",
            "op": "set",
            "value": "https://cas.swust.edu.cn/authserver/{{captchaPath}}",
            "saveAs": "captchaUrl",
        },
        {
            "id": "r70FetchCaptcha",
            "op": "request",
            "method": "GET",
            "urlVar": "captchaUrl",
            "headers": {"User-Agent": "{{uaDesktop}}"},
            "responseType": "base64",
            "saveAs": "captchaImage",
        },
        {
            "id": "r70PromptCaptcha",
            "op": "captcha",
            "image": "captchaImage",
            "hint": "请输入统一身份认证的图形验证码",
            "saveAs": "captchaAnswer",
        },
        {
            "id": "r70SubmitLogin",
            "op": "request",
            "method": "POST",
            "url": "https://cas.swust.edu.cn/authserver/login",
            "headers": {
                "User-Agent": "{{uaDesktop}}",
                "Referer": LOGIN_URL,
                "Origin": "https://cas.swust.edu.cn",
            },
            "form": {
                "username": "{{username}}",
                "password": "{{password}}",
                "execution": "{{execution}}",
                "_eventId": "submit",
                "lm": "usernameLogin",
                "geolocation": "",
                "captcha": "{{captchaAnswer}}",
            },
            "responseType": "html",
            "saveAs": "casLoginResult",
            "saveStatusAs": "casLoginStatus",
            "saveUrlAs": "casFinalUrl",
        },
        {
            "id": "r70AssertLandedOnJwxt",
            "op": "assert",
            "input": "casFinalUrl",
            "contains": "jwxt.swust.edu.cn",
            "message": "统一身份认证未通过，请检查账号、密码与验证码",
        },
        {
            "id": "r70AssertNoLoginForm",
            "op": "assert",
            "input": "casLoginResult",
            "notContains": "casLoginForm",
            "message": "统一身份认证仍停留在登录页，请检查账号、密码与验证码",
        },
        {
            "id": "r70ProbeMenu",
            "op": "request",
            "method": "GET",
            "url": MENU_URL,
            "headers": {"User-Agent": "{{uaDesktop}}"},
            "responseType": "text",
            "saveAs": "sessionPage",
            "saveUrlAs": "sessionUrl",
        },
        {
            "id": "r70AssertMenuHost",
            "op": "assert",
            "input": "sessionUrl",
            "contains": "jwxt.swust.edu.cn",
            "message": "登录状态未能确认，请重试验证码恢复",
        },
        {
            "id": "r70AssertNoLogin",
            "op": "assert",
            "input": "sessionPage",
            "notContains": "login_slogin",
            "message": "登录状态未能确认，请重试验证码恢复",
        },
        {
            "id": "r70AssertMenuMarkers",
            "op": "assert",
            "input": "sessionPage",
            "contains": "gnmkmc",
            "message": "教务菜单响应格式异常，无法确认登录状态，请稍后重试",
        },
        {
            "id": "r70ActivateSession",
            "op": "session_activate",
            "input": "username",
            "saveAs": "authPhoneMasked",
        },
        {
            "id": "r70SetAuthenticated",
            "op": "set",
            "value": "1",
            "saveAs": "authenticatedValue",
        },
        {
            "id": "r70SetLoginSucceeded",
            "op": "set",
            "value": "1",
            "saveAs": "loginSucceededValue",
        },
        {
            "id": "r70SetSessionRecovered",
            "op": "set",
            "value": "1",
            "saveAs": "sessionRecoveredValue",
        },
        {
            "id": "r70SetAfterWeekly",
            "op": "set",
            "value": "lightSync",
            "saveAs": "afterLoginWeeklyValue",
        },
        {
            "id": "r70SetAfterFull",
            "op": "set",
            "value": "fullSync",
            "saveAs": "afterLoginFullValue",
        },
        {
            "id": "r70ClearInfo",
            "op": "set",
            "value": "",
            "saveAs": "recoveryInfoValue",
        },
        {
            "id": "r70ClearError",
            "op": "set",
            "value": "",
            "saveAs": "recoveryErrorValue",
        },
        {
            "id": "r70EmitAuthenticated",
            "op": "emit",
            "input": "authenticatedValue",
            "saveAs": "authenticated",
        },
        {
            "id": "r70EmitAuthPhoneMasked",
            "op": "emit",
            "input": "authPhoneMasked",
            "saveAs": "authPhoneMasked",
        },
        {
            "id": "r70EmitLoginSucceeded",
            "op": "emit",
            "input": "loginSucceededValue",
            "saveAs": "loginSucceeded",
        },
        {
            "id": "r70EmitSessionRecovered",
            "op": "emit",
            "input": "sessionRecoveredValue",
            "saveAs": "sessionRecovered",
        },
        {
            "id": "r70EmitAfterWeekly",
            "op": "emit",
            "input": "afterLoginWeeklyValue",
            "saveAs": "afterLoginWeeklyAction",
        },
        {
            "id": "r70EmitAfterFull",
            "op": "emit",
            "input": "afterLoginFullValue",
            "saveAs": "afterLoginFullAction",
        },
        {
            "id": "r70EmitInfo",
            "op": "emit",
            "input": "recoveryInfoValue",
            "saveAs": "recoveryInfo",
        },
        {
            "id": "r70EmitError",
            "op": "emit",
            "input": "recoveryErrorValue",
            "saveAs": "recoveryError",
        },
    ],
}

EXAM_MAP_FIELDS = {
    "yearStart": {
        "path": "xnm",
        "regex": r"(\d{4})",
        "group": 1,
        "type": "int",
        "default": 0,
    },
    "yearEnd": {
        "path": "xnm",
        "regex": r"(\d{4})",
        "group": 1,
        "offset": 1,
        "type": "int",
        "default": 0,
    },
    "termIndex": {
        "path": "xqm",
        "type": "string",
        "map": {"3": "1", "12": "2", "16": "3"},
        "default": "1",
    },
    "semesterId": {
        "value": "{{yearStart}}-{{yearEnd}}-{{termIndex}}",
        "type": "string",
    },
    "courseName": {"path": "kcmc", "type": "string", "default": ""},
    "examDate": {
        "path": "kssj",
        "regex": r"(\d{4}-\d{2}-\d{2})",
        "group": 1,
        "type": "string",
        "default": "",
    },
    "startTime": {
        "path": "kssj",
        "regex": r"(\d{1,2}:\d{2})",
        "group": 1,
        "type": "string",
        "default": "",
    },
    "endTime": {
        "path": "kssj",
        "regex": r"\d{1,2}:\d{2}\s*[-~至]\s*(\d{1,2}:\d{2})",
        "group": 1,
        "type": "string",
        "default": "",
    },
    "location": {"path": "cdmc", "type": "string", "default": ""},
    "seatNo": {"path": "zwh", "type": "string", "default": ""},
    "examType": {"path": "ksfsmc", "type": "string", "default": ""},
    "semesterYear": {"path": "xnm", "type": "string", "default": ""},
    "semesterTerm": {"path": "xqm", "type": "string", "default": ""},
    "examBatch": {"path": "examBatch", "type": "string", "default": ""},
}

SYNC_EXAMS_LIGHT = {
    "id": "syncExamsLight",
    "steps": [
        {
            "id": "e70ReadDesktopUa",
            "op": "storage_read",
            "key": "ua.desktop",
            "default": DESKTOP_UA,
            "saveAs": "uaDesktop",
        },
        {
            "id": "e70ReadJwglxtEnabled",
            "op": "storage_read",
            "key": "source_jwglxt_enabled",
            "saveAs": "jwglxtEnabled",
            "default": True,
        },
        {
            "id": "e70RequireSource",
            "op": "assert",
            "input": "jwglxtEnabled",
            "equals": True,
            "message": "未启用教务数据源",
        },
        {
            "id": "e70RequireSemester",
            "op": "assert",
            "input": "activeSemesterId",
            "matches": r"^\d{4}-\d{4}-[123]$",
            "message": "当前学期不可用，请先选择学期",
        },
        {
            "id": "e70DefaultSemesterName",
            "op": "default_var",
            "input": "activeSemesterName",
            "default": "",
            "saveAs": "semesterNameSafe",
        },
        {
            "id": "e70DefaultSemesterStart",
            "op": "default_var",
            "input": "activeSemesterStartDate",
            "default": "",
            "saveAs": "semesterStartDateSafe",
        },
        {
            "id": "e70DefaultSemesterWeeks",
            "op": "default_var",
            "input": "activeSemesterTotalWeeks",
            "default": 20,
            "saveAs": "semesterTotalWeeksSafe",
        },
        {
            "id": "e70SetSemesters",
            "op": "set",
            "value": [
                {
                    "id": "{{activeSemesterId}}",
                    "name": "{{semesterNameSafe}}",
                    "startDate": "{{semesterStartDateSafe}}",
                    "totalWeeks": "{{semesterTotalWeeksSafe}}",
                }
            ],
            "saveAs": "semesters",
        },
        {
            "id": "e70ExtractYear",
            "op": "extract",
            "input": "activeSemesterId",
            "format": "regex",
            "pattern": r"^(\d{4})-",
            "group": 1,
            "saveAs": "termYear",
        },
        {
            "id": "e70ExtractTerm",
            "op": "extract",
            "input": "activeSemesterId",
            "format": "regex",
            "pattern": r"-([123])$",
            "group": 1,
            "saveAs": "termIndex",
        },
        {
            "id": "e70MapTermXqm",
            "op": "map_value",
            "input": "termIndex",
            "values": {"1": "3", "2": "12", "3": "16"},
            "saveAs": "termXqm",
        },
        {
            "id": "e70ProbeSession",
            "op": "request",
            "method": "GET",
            "url": MENU_URL,
            "headers": {"User-Agent": "{{uaDesktop}}"},
            "responseType": "text",
            "saveAs": "sessionPage",
            "saveUrlAs": "sessionUrl",
        },
        {
            "id": "e70AssertSessionHost",
            "op": "assert",
            "input": "sessionUrl",
            "contains": "jwxt.swust.edu.cn",
            "message": "登录状态已失效，请先恢复登录后再同步考试",
        },
        {
            "id": "e70AssertNoLogin",
            "op": "assert",
            "input": "sessionPage",
            "notContains": "login_slogin",
            "message": "登录状态已失效，请先恢复登录后再同步考试",
        },
        {
            "id": "e70FetchExams",
            "op": "request",
            "method": "POST",
            "url": EXAM_URL,
            "headers": {
                "User-Agent": "{{uaDesktop}}",
                "Referer": "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105",
                "X-Requested-With": "XMLHttpRequest",
                "Accept": "application/json, text/javascript, */*; q=0.01",
            },
            "form": {
                "xnm": "{{termYear}}",
                "xqm": "{{termXqm}}",
                "_search": "false",
                "nd": "1",
                "queryModel.showCount": "300",
                "queryModel.currentPage": "1",
                "queryModel.sortName": "",
                "queryModel.sortOrder": "asc",
            },
            "responseType": "json",
            "saveAs": "syncExamPage",
        },
        {
            "id": "e70MapExamsRaw",
            "op": "map_records",
            "input": "syncExamPage",
            "items": "items",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "examsRaw",
            "fields": copy.deepcopy(EXAM_MAP_FIELDS),
        },
        {
            "id": "e70FilterExamCourse",
            "op": "filter_list",
            "input": "examsRaw",
            "field": "courseName",
            "notEmpty": True,
            "saveAs": "exams1",
        },
        {
            "id": "e70FilterExamSemester",
            "op": "filter_list",
            "input": "exams1",
            "field": "semesterId",
            "matches": r"^\d{4}-\d{4}-[123]$",
            "saveAs": "exams",
        },
        {
            "id": "e70CountExams",
            "op": "count_list",
            "input": "exams",
            "saveAs": "examsCount",
        },
        {
            "id": "e70SetSyncMode",
            "op": "set",
            "value": "考试同步",
            "saveAs": "syncMode",
        },
        {
            "id": "e70SetSyncScope",
            "op": "set",
            "value": "exams",
            "saveAs": "syncScope",
        },
        {
            "id": "e70SetSyncSummary",
            "op": "set",
            "value": "考试同步完成：{{examsCount}} 场考试。",
            "saveAs": "syncSummary",
        },
        {
            "id": "e70SetSyncDone",
            "op": "set",
            "value": "1",
            "saveAs": "syncDone",
        },
        {
            "id": "e70SetWriteback",
            "op": "set",
            "value": True,
            "saveAs": "writeback",
        },
        {
            "id": "e70EmitSemesters",
            "op": "emit",
            "input": "semesters",
            "saveAs": "semesters",
        },
        {
            "id": "e70EmitExams",
            "op": "emit",
            "input": "exams",
            "saveAs": "exams",
        },
        {
            "id": "e70EmitSyncExams",
            "op": "emit",
            "input": "exams",
            "saveAs": "syncExams",
        },
        {
            "id": "e70EmitSyncMode",
            "op": "emit",
            "input": "syncMode",
            "saveAs": "syncMode",
        },
        {
            "id": "e70EmitSyncScope",
            "op": "emit",
            "input": "syncScope",
            "saveAs": "syncScope",
        },
        {
            "id": "e70EmitSyncSummary",
            "op": "emit",
            "input": "syncSummary",
            "saveAs": "syncSummary",
        },
        {
            "id": "e70EmitSyncDone",
            "op": "emit",
            "input": "syncDone",
            "saveAs": "syncDone",
        },
        {
            "id": "e70EmitWriteback",
            "op": "emit",
            "input": "writeback",
            "saveAs": "writeback",
        },
    ],
}


def _count_requests(flow: dict) -> int:
    return sum(1 for step in flow["steps"] if step.get("op") == "request")


def apply(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows.json 缺少 flows 对象")
    for flow in (RECOVER_SESSION_CAPTCHA, SYNC_EXAMS_LIGHT):
        flow_id = flow["id"]
        if flow_id in flows:
            if flows[flow_id] != flow:
                raise SystemExit(f"{flow_id} 已存在且与 0.1.70 定义不同")
            continue
        flows[flow_id] = copy.deepcopy(flow)
    return {
        "addedFlows": ["recoverSessionCaptcha", "syncExamsLight"],
        "recoverRequests": _count_requests(RECOVER_SESSION_CAPTCHA),
        "examRequests": _count_requests(SYNC_EXAMS_LIGHT),
    }


def dump_flows(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    path = Path(args.target).resolve() / "flows.json"
    original = path.read_text(encoding="utf-8")
    document = json.loads(original)
    summary = apply(document)
    text = dump_flows(document)
    if args.check:
        if original != text:
            raise SystemExit(f"{path} 与重算结果不一致")
        print(f"check ok: {path} {summary}")
    else:
        path.write_text(text, encoding="utf-8", newline="\n")
        print(f"patched: {path} {summary}")


if __name__ == "__main__":
    main()
