#!/usr/bin/env python3
"""0.1.105 flows 补丁：关闭终审 R 清单里 6 条制品侧离线缺口。

对应 `build/parity/final-audit-S.md` 第 3 节的 S-02 / S-06 / S-07 / S-13 /
S-16 / S-24，落点全部在 `flows.json` 的既有流程内，不新增流程 id：

- S-02 `detectJwglxtSite`：探测由 `fetch_urls` 换成 `request` + `saveHeadersAs`，
  证据文本补第五段 `server:`——响应头 `server` 小写含 `zfsoft` 记 `ZFSOFT`。
  基准 `sources/swust-jwglxt/jwglxt.dart:69-71`。
- S-06② `syncJwglxtTimetable`：把"只抓当前学期"改成 `repeat` 逐学期抓课表，
  按学期 id 去重合并，并且**只给确有数据的学期**登记学期行。
  基准 `jwglxt.dart:172-201`（遍历全部可查学期 + `hasData ? [semester] : []`）。
- S-07 `syncJwglxtPlan`：末尾补 `request(responseType:base64)` → `pdf_text`，
  附件取不到/不是 PDF/无文本层时写 `planIssue`「教务培养方案页面读取失败，
  请稍后全量同步」，计划课程照常写回。基准 `jwglxt.dart:267-282`。
- S-13 `syncJwglxtTimetable`：补 `parse_timetable_table(#kbtable)` 网格通道，
  空表回退 `#kblist` + `parse_timetable_rows`；两路都空且 JSON 通道也空时
  给「未找到课表表格（#kbtable），页面结构可能已变化」。基准 `jwglxt.dart:781-933`。
- S-16 `syncJwglxtGrades`：JSON `items` 为空时补一次 HTML 表解析
  （表头 课程名称/成绩/学分/绩点/课程代码/课程性质/学期，跳过「合计」行），
  `items:[]` 时输出 `confirmedEmpty: true`。基准 `jwglxt.dart:1162-1239`。
- S-24 `syncAexpLight` / `syncAexpFull`：`aexpNoForbidden` 改 `onFail: continue`，
  越权时输出 `warnings`「实验课表访问失败，已保留本地记录」；学期仅在确有数据时
  登记。基准 `sources/swust-aexp/aexp.dart:210-306`。

补丁全部幂等：重复应用靠"标记步骤已存在"抛 SystemExit 守住。
"""

from __future__ import annotations

import copy

# ── S-02 ──────────────────────────────────────────────────────────────────
SITE_FLOW = "detectJwglxtSite"
SITE_PROBE_URL = "https://jwxt.swust.edu.cn/xtgl/login_slogin.html"
SITE_SERVER_TOKEN = "ZFSOFT"
SITE_HEADER_STEPS = [
    "s02HeaderServer",
    "s02HeaderServerNorm",
    "s02HeaderServerSeed",
    "s02HeaderServerHits",
    "s02HeaderServerMatched",
    "s02HeaderServerToken",
]

# ── S-06 / S-13 ───────────────────────────────────────────────────────────
TIMETABLE_FLOW = "syncJwglxtTimetable"
TIMETABLE_REPLACED = [
    "fetchTimetable",
    "prog2jwglxt",
    "saveProg2jwglxt",
    "mapCoursesRaw",
    "filterCourseId",
    "filterCourseName",
    "dedupeCourses",
    "mapSessionsRaw",
    "filterSessionCourse",
    "filterSessionCourseName",
    "filterSessionWeekday",
    "filterSessionStart",
    "filterSessionEnd",
    "filterSessionWeeks",
]
TIMETABLE_REPEAT_ID = "s06FetchTerms"
TIMETABLE_TERM_LIMIT = 32
MISSING_TABLE_TEXT = "未找到课表表格（#kbtable），页面结构可能已变化"

# ── S-07 ──────────────────────────────────────────────────────────────────
PLAN_FLOW = "syncJwglxtPlan"
PLAN_PDF_ISSUE = "教务培养方案页面读取失败，请稍后全量同步"
PLAN_PDF_STEPS = [
    "s07PlanLinks",
    "s07PdfUrl",
    "s07PdfBytes",
    "s07PdfMagic",
    "s07PdfText",
    "s07PdfTextOk",
    "s07IssueSeed",
    "s07IssuePick",
    "s07IssueText",
    "s07EmitIssue",
]

# ── S-16 ──────────────────────────────────────────────────────────────────
GRADES_FLOW = "syncJwglxtGrades"
GRADES_REQUIRE_STEP = "g93RequireGrades"
GRADES_HTML_STEPS = [
    "g96JsonGradesCount",
    "g96GradePageHtml",
    "g96GradeRows",
    "g96GradeNamed",
    "g96GradeNoTotal",
    "g96GradeMapped",
    "g96GradeSemesterOk",
    "g96GradeGated",
    "g96GradesUnion",
]
GRADES_EMPTY_STEPS = [
    "g96ItemsEmptyToken",
    "g96ItemsEmptySeed",
    "g96ItemsEmptyHits",
    "g96ConfirmedEmpty",
    "g96EmptyValue",
    "g96EmitConfirmedEmpty",
]
GRADES_WITNESS_STEPS = [
    "g96EmptyWitnessSeed",
    "g96EmptyWitness",
    "g96GradesOrEmpty",
]

# ── S-24 ──────────────────────────────────────────────────────────────────
AEXP_FORBIDDEN_TEXT = "实验课表访问失败，已保留本地记录"
AEXP_STEPS = [
    "s24HasData",
    "s24SemesterSeed",
    "s24Semesters",
    "s24ForbiddenHit",
    "s24WitnessSeed",
    "s24Witness",
    "s24AnyRows",
    "s24WarnText",
    "s24Warnings",
    "s24EmitWarnings",
]


def _steps(flow: dict, name: str) -> list:
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit("流程 " + name + " 缺少 steps 数组")
    return steps


def _index(steps: list, step_id: str) -> int:
    for index, step in enumerate(steps):
        if isinstance(step, dict) and step.get("id") == step_id:
            return index
    raise SystemExit("缺少步骤 " + step_id)


def _insert_after(steps: list, anchor_id: str, block: list) -> None:
    index = _index(steps, anchor_id)
    steps[index + 1 : index + 1] = copy.deepcopy(block)


def _insert_before(steps: list, anchor_id: str, block: list) -> None:
    index = _index(steps, anchor_id)
    steps[index:index] = copy.deepcopy(block)


def _guard_absent(steps: list, ids: list, item: str) -> None:
    present = {step.get("id") for step in steps if isinstance(step, dict)}
    hits = [step_id for step_id in ids if step_id in present]
    if hits:
        raise SystemExit(item + " 已存在，拒绝重复补丁：" + repr(hits))


# ── S-02 ──────────────────────────────────────────────────────────────────


def patch_s02(flows: dict) -> str:
    flow = flows.get(SITE_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + SITE_FLOW)
    steps = _steps(flow, SITE_FLOW)
    _guard_absent(steps, SITE_HEADER_STEPS, "S-02")
    probe_index = _index(steps, "s02ProbePages")
    probe = steps[probe_index]
    if probe.get("op") != "fetch_urls":
        raise SystemExit("S-02 探测步骤已改造，拒绝重复补丁：" + repr(probe.get("op")))
    if probe.get("saveAs") != "jwglxtSiteProbePages":
        raise SystemExit("S-02 探测步骤形状变化：" + repr(probe.get("saveAs")))
    target_index = _index(steps, "s02ProbeTargets")
    target = steps[target_index]
    if target.get("saveAs") != "jwglxtSiteProbeTargets":
        raise SystemExit("S-02 探测目标形状变化：" + repr(target.get("saveAs")))

    # 目标从"一个元素的列表"收成单条 URL，交给 request.urlVar 引用。
    steps[target_index] = {
        "id": "s02ProbeTarget",
        "op": "set",
        "value": SITE_PROBE_URL,
        "saveAs": "s02ProbeTarget",
    }
    steps[probe_index] = {
        "id": "s02ProbePages",
        "op": "request",
        "method": "GET",
        "urlVar": "s02ProbeTarget",
        "headers": {
            "User-Agent": "{{uaDesktop}}",
            "Accept": "text/html,application/xhtml+xml",
        },
        "responseType": "text",
        "onHttpError": "continue",
        "saveAs": "s02ProbeText",
        "saveUrlAs": "s02ProbeUrlSaved",
        "saveStatusAs": "s02ProbeStatusSaved",
        "saveHeadersAs": "s02ProbeHeaders",
    }
    # 把单次响应重新拼成原先那条"探测行"列表，后续 extract 的下标路径不变。
    _insert_after(
        steps,
        "s02ProbePages",
        [
            {
                "id": "s02ProbeStatusFloor",
                "op": "set",
                "value": 200,
                "saveAs": "s02ProbeStatusFloor",
            },
            {
                "id": "s02ProbeStatusCeil",
                "op": "set",
                "value": 300,
                "saveAs": "s02ProbeStatusCeil",
            },
            {
                "id": "s02ProbeOkGuard",
                "op": "assert",
                "input": "s02ProbeStatusSaved",
                "gteVar": "s02ProbeStatusFloor",
                "ltVar": "s02ProbeStatusCeil",
                "onFail": "continue",
                "saveOkAs": "s02ProbeOkSaved",
                "message": "站点探测响应不是 2xx",
            },
            {
                "id": "s02ProbeRow",
                "op": "set",
                "value": [
                    {
                        "url": "{{s02ProbeTarget}}",
                        "status": "{{s02ProbeStatusSaved}}",
                        "ok": "{{s02ProbeOkSaved}}",
                        "finalUrl": "{{s02ProbeUrlSaved}}",
                        "body": "{{s02ProbeText}}",
                    }
                ],
                "saveAs": "jwglxtSiteProbePages",
            },
        ],
    )
    # 第五段证据：响应头 server 小写含 zfsoft。
    _insert_before(
        steps,
        "s02EvidenceText",
        [
            {
                "id": "s02HeaderServer",
                "op": "extract",
                "input": "s02ProbeHeaders",
                "format": "json",
                "path": "server",
                "optional": True,
                "default": "",
                "saveAs": "s02HeaderServer",
            },
            {
                "id": "s02HeaderServerNorm",
                "op": "normalize_text",
                "input": "s02HeaderServer",
                "stripWhitespace": True,
                "fullWidthToHalf": True,
                "lowercase": True,
                "saveAs": "s02HeaderServerNorm",
            },
            {
                "id": "s02HeaderServerSeed",
                "op": "set",
                "value": [{"server": "{{s02HeaderServerNorm}}"}],
                "saveAs": "s02HeaderServerSeed",
            },
            {
                "id": "s02HeaderServerHits",
                "op": "filter_list",
                "input": "s02HeaderServerSeed",
                "field": "server",
                "contains": "zfsoft",
                "saveAs": "s02HeaderServerHits",
            },
            {
                "id": "s02HeaderServerMatched",
                "op": "count_list",
                "input": "s02HeaderServerHits",
                "saveNonEmptyAs": "s02HeaderServerMatched",
            },
            {
                "id": "s02HeaderServerToken",
                "op": "map_value",
                "input": "s02HeaderServerMatched",
                "values": {"true": SITE_SERVER_TOKEN, "false": ""},
                "default": "",
                "saveAs": "s02HeaderServerToken",
            },
        ],
    )
    evidence = steps[_index(steps, "s02EvidenceText")]
    expected = (
        "{{jwglxtSiteTokenJwglxt}}|{{jwglxtSiteTokenZftalUi}}|"
        "{{jwglxtSiteTokenLoginSlogin}}|{{jwglxtSiteTokenZfsoft}}"
    )
    if evidence.get("value") != expected:
        raise SystemExit("S-02 证据文本形状变化：" + repr(evidence.get("value")))
    evidence["value"] = expected + "|server:{{s02HeaderServerToken}}"
    return (
        "S-02 探测改 request+saveHeadersAs（server 头小写含 zfsoft 记 "
        + SITE_SERVER_TOKEN
        + "），证据文本补 server: 段"
    )


# ── S-06 / S-13：课表逐学期抓取 + HTML 网格兜底 ────────────────────────────


def _timetable_repeat_body() -> list:
    return [
        {
            "id": "s06Xnm",
            "op": "extract",
            "input": "s06Term",
            "format": "json",
            "path": "xnm",
            "saveAs": "s06Xnm",
        },
        {
            "id": "s06Xqm",
            "op": "extract",
            "input": "s06Term",
            "format": "json",
            "path": "xqm",
            "saveAs": "s06Xqm",
        },
        {
            "id": "s06SemesterId",
            "op": "extract",
            "input": "s06Term",
            "format": "json",
            "path": "semesterId",
            "saveAs": "s06SemesterId",
        },
        {
            "id": "prog2jwglxt",
            "op": "set",
            "value": "0.32",
            "saveAs": "jwglxtProg2",
        },
        {
            "id": "saveProg2jwglxt",
            "op": "storage_write",
            "key": "progress_jwglxt",
            "input": "jwglxtProg2",
        },
        {
            "id": "fetchTimetable",
            "op": "request",
            "method": "POST",
            "url": "https://jwxt.swust.edu.cn/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151",
            "headers": {
                "User-Agent": "{{uaDesktop}}",
                "Referer": "https://jwxt.swust.edu.cn/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151",
            },
            "form": {
                "xnm": "{{s06Xnm}}",
                "xqm": "{{s06Xqm}}",
                "kzlx": "ck",
            },
            "responseType": "json",
            "onHttpError": "continue",
            "saveAs": "syncSchedule",
        },
        {
            "id": "mapCoursesRaw",
            "op": "map_records",
            "input": "syncSchedule",
            "items": "kbList",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "coursesRaw",
            "fields": {
                "id": {"path": "kch", "type": "string", "default": ""},
                "semesterId": {"value": "{{s06SemesterId}}", "type": "string"},
                "name": {"path": "kcmc", "type": "string", "default": ""},
                "code": {"path": "kch", "type": "string", "default": ""},
                "teacher": {"path": "xm", "type": "string", "default": ""},
                "credit": {"path": "xf", "type": "auto", "default": None},
                "hours": {"path": "zhxs", "type": "auto", "default": None},
                "courseType": {"path": "kcxzmc", "type": "string", "default": ""},
            },
        },
        {
            "id": "filterCourseId",
            "op": "filter_list",
            "input": "coursesRaw",
            "field": "id",
            "notEmpty": True,
            "saveAs": "courses0",
        },
        {
            "id": "filterCourseName",
            "op": "filter_list",
            "input": "courses0",
            "field": "name",
            "notEmpty": True,
            "saveAs": "courses1",
        },
        {
            "id": "s06CoursesAcc",
            "op": "append_list",
            "inputs": ["s06CoursesAcc", "courses1"],
            "uniqueBy": "id",
            "saveAs": "s06CoursesAcc",
        },
        {
            "id": "mapSessionsRaw",
            "op": "map_records",
            "input": "syncSchedule",
            "items": "kbList",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "sessionsRaw",
            "fields": {
                "courseId": {"path": "kch", "type": "string", "default": ""},
                "courseName": {"path": "kcmc", "type": "string", "default": ""},
                "semesterId": {"value": "{{s06SemesterId}}", "type": "string"},
                "weekday": {
                    "path": "xqj",
                    "regex": "([0-9]+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "startSlot": {
                    "path": "jc",
                    "regex": "^(\\d+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "endSlot": {
                    "path": "jc",
                    "regex": "-(\\d+)",
                    "group": 1,
                    "type": "int",
                    "default": 0,
                },
                "weeks": {"path": "zcd", "type": "weeks", "default": "1"},
                "location": {"path": "cdmc", "type": "string", "default": ""},
                "teacher": {"path": "xm", "type": "string", "default": ""},
            },
        },
        {
            "id": "filterSessionCourse",
            "op": "filter_list",
            "input": "sessionsRaw",
            "field": "courseId",
            "notEmpty": True,
            "saveAs": "sessions0",
        },
        {
            "id": "filterSessionCourseName",
            "op": "filter_list",
            "input": "sessions0",
            "field": "courseName",
            "notEmpty": True,
            "saveAs": "sessions1",
        },
        {
            "id": "filterSessionWeekday",
            "op": "filter_list",
            "input": "sessions1",
            "field": "weekday",
            "matches": "^[1-7]$",
            "saveAs": "sessions2",
        },
        {
            "id": "filterSessionStart",
            "op": "filter_list",
            "input": "sessions2",
            "field": "startSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "sessions3",
        },
        {
            "id": "filterSessionEnd",
            "op": "filter_list",
            "input": "sessions3",
            "field": "endSlot",
            "matches": "^([1-9]|1[0-9]|2[0-4])$",
            "saveAs": "sessions4",
        },
        {
            "id": "filterSessionWeeks",
            "op": "filter_list",
            "input": "sessions4",
            "field": "weeks",
            "notEmpty": True,
            "saveAs": "sessions",
        },
        {
            "id": "s06SessionsAcc",
            "op": "append_list",
            "inputs": ["s06SessionsAcc", "sessions"],
            "uniqueBy": "id",
            "saveAs": "s06SessionsAcc",
        },
        {
            "id": "s06TermAnyRows",
            "op": "append_list",
            "inputs": ["courses1", "sessions"],
            "saveAs": "s06TermAnyRows",
        },
        {
            "id": "s06DataWitness",
            "op": "map_records",
            "input": "s06TermAnyRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "s06DataWitness",
            "fields": {
                "semesterId": {"value": "{{s06SemesterId}}", "type": "string"},
            },
        },
        {
            "id": "s06DataTermsAcc",
            "op": "append_list",
            "inputs": ["s06DataTermsAcc", "s06DataWitness"],
            "uniqueBy": "semesterId",
            "saveAs": "s06DataTermsAcc",
        },
    ]


def _timetable_semester_block() -> list:
    """按学期登记学期行：有数据的学期才登记，当期学期优先用宿主给的开学日。"""
    derived = {
        "path": "index",
        "type": "string",
        "map": {"1": "第一", "2": "第二", "3": "第三"},
        "default": "第一",
    }
    fields = {
        "id": {"path": "semesterId", "type": "string", "default": ""},
        "year": {
            "path": "xnm",
            "regex": "^(\\d{4})",
            "group": 1,
            "type": "string",
            "default": "",
        },
        "yearNext": {
            "path": "xnm",
            "regex": "^(\\d{4})",
            "group": 1,
            "offset": 1,
            "type": "string",
            "default": "",
        },
        "index": {"path": "index", "type": "string", "default": "1"},
        "indexCn": dict(derived),
        "name": {
            "value": "{{year}}-{{yearNext}}学年{{indexCn}}学期",
            "type": "string",
        },
    }
    autumn = {
        "id": "s06SemestersAutumn",
        "op": "map_records",
        "input": "termOptions",
        "itemsMissingAsEmpty": True,
        "skipNonMapItems": True,
        "saveAs": "s06SemestersAutumn",
        "fields": {
            **copy.deepcopy(fields),
            "startDate": {"value": "{{year}}-09-01", "type": "string"},
            "totalWeeks": {"value": "20", "type": "auto"},
        },
    }
    spring = {
        "id": "s06SemestersSpring",
        "op": "map_records",
        "input": "termOptions",
        "itemsMissingAsEmpty": True,
        "skipNonMapItems": True,
        "saveAs": "s06SemestersSpring",
        "fields": {
            **copy.deepcopy(fields),
            "startDate": {"value": "{{yearNext}}-02-23", "type": "string"},
            "totalWeeks": {"value": "20", "type": "auto"},
        },
    }
    return [
        {
            "id": "s06JsonCoursesCount",
            "op": "count_list",
            "input": "s06CoursesAcc",
            "saveAs": "s06CoursesCount",
            "saveNonEmptyAs": "s06HasJsonCourses",
        },
        autumn,
        spring,
        {
            "id": "s06SemestersAutumnPick",
            "op": "filter_list",
            "input": "s06SemestersAutumn",
            "field": "index",
            "equals": "1",
            "saveAs": "s06SemestersAutumnPick",
        },
        {
            "id": "s06SemestersSpringPick",
            "op": "filter_list",
            "input": "s06SemestersSpring",
            "field": "index",
            "notEquals": "1",
            "saveAs": "s06SemestersSpringPick",
        },
        {
            "id": "s06SemestersDerived",
            "op": "append_list",
            "inputs": ["s06SemestersAutumnPick", "s06SemestersSpringPick"],
            "saveAs": "s06SemestersDerived",
        },
        {
            "id": "s06SemestersWithData",
            "op": "filter_list",
            "input": "s06SemestersDerived",
            "field": "id",
            "inFieldVar": "s06DataTermsAcc",
            "inField": "semesterId",
            "saveAs": "s06SemestersWithData",
        },
        {
            "id": "s06SemestersOther",
            "op": "filter_list",
            "input": "s06SemestersWithData",
            "field": "id",
            "notEqualsVar": "activeSemesterId",
            "saveAs": "s06SemestersOther",
        },
        {
            "id": "s06SemestersActive",
            "op": "filter_list",
            "input": "s06SemestersWithData",
            "field": "id",
            "equalsVar": "activeSemesterId",
            "saveAs": "s06SemestersActive",
        },
        {
            "id": "s06ActiveStartOk",
            "op": "assert",
            "input": "semesterStartDateSafe",
            "empty": False,
            "onFail": "continue",
            "saveOkAs": "s06ActiveStartOk",
            "message": "缺少当前学期开学日，学期行按推算值登记",
        },
        {
            "id": "s06SemestersActiveHost",
            "op": "map_records",
            "input": "s06SemestersActive",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "s06SemestersActiveHost",
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "name": {"path": "name", "type": "string", "default": ""},
                "startDate": {
                    "value": "{{semesterStartDateSafe}}",
                    "type": "string",
                },
                "totalWeeks": {
                    "value": "{{semesterTotalWeeksSafe}}",
                    "type": "auto",
                },
                "keep": {"value": "{{s06ActiveStartOk}}", "type": "bool"},
            },
        },
        {
            "id": "s06SemestersActiveKept",
            "op": "filter_list",
            "input": "s06SemestersActiveHost",
            "field": "keep",
            "equals": True,
            "saveAs": "s06SemestersActiveKept",
        },
        {
            "id": "s06SemestersActiveFallback",
            "op": "filter_list",
            "input": "s06SemestersActiveHost",
            "field": "keep",
            "equals": False,
            "saveAs": "s06SemestersActiveFallback",
        },
        {
            "id": "s06SemestersUnion",
            "op": "append_list",
            "inputs": [
                "s06SemestersOther",
                "s06SemestersActiveKept",
                "s06SemestersActiveFallback",
            ],
            "uniqueBy": "id",
            "saveAs": "s06SemestersUnion",
        },
        {
            "id": "s06Semesters",
            "op": "map_records",
            "input": "s06SemestersUnion",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "semesters",
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "name": {"path": "name", "type": "string", "default": ""},
                "startDate": {
                    "path": "startDate",
                    "type": "string",
                    "default": "",
                },
                "totalWeeks": {"path": "totalWeeks", "type": "auto", "default": 20},
            },
        },
    ]


def _timetable_grid_block() -> list:
    """S-13：#kbtable 网格 + #kblist 列表兜底，两路都空且 JSON 也空时给缺表文案。"""
    return [
        {
            "id": "s13KbPage",
            "op": "request",
            "method": "GET",
            "url": "https://jwxt.swust.edu.cn/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151",
            "headers": {
                "User-Agent": "{{uaDesktop}}",
                "Referer": "https://jwxt.swust.edu.cn/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151",
            },
            "responseType": "html",
            "onHttpError": "continue",
            "saveAs": "s13KbPage",
        },
        {
            "id": "s13Kbtable",
            "op": "parse_timetable_table",
            "input": "s13KbPage",
            "tableSelector": "#kbtable",
            "semesterId": "{{activeSemesterId}}",
            "allowEmpty": True,
            "saveAs": "s13Kbtable",
        },
        {
            "id": "s13KbtableCourses",
            "op": "extract",
            "input": "s13Kbtable",
            "format": "json",
            "path": "courses",
            "saveAs": "s13KbtableCourses",
        },
        {
            "id": "s13KbtableSessions",
            "op": "extract",
            "input": "s13Kbtable",
            "format": "json",
            "path": "sessions",
            "saveAs": "s13KbtableSessions",
        },
        {
            "id": "s13KblistRows",
            "op": "parse_tables",
            "input": "s13KbPage",
            "tableSelector": "#kblist",
            "columns": {
                "name": ["课程名称", "课程"],
                "teacher": ["教师", "老师", "指导老师"],
                "location": ["地点", "上课地点", "教室"],
                "slots": ["节次", "上课节次"],
                "weeks": ["周次", "上课周次"],
                "weekday": ["星期", "上课星期"],
            },
            "all": True,
            "allowEmpty": True,
            "saveAs": "s13KblistRows",
        },
        {
            "id": "s13KblistParsed",
            "op": "parse_timetable_rows",
            "input": "s13KblistRows",
            "semesterId": "{{activeSemesterId}}",
            "allowEmpty": True,
            "saveAs": "s13KblistParsed",
        },
        {
            "id": "s13KblistCourses",
            "op": "extract",
            "input": "s13KblistParsed",
            "format": "json",
            "path": "courses",
            "saveAs": "s13KblistCourses",
        },
        {
            "id": "s13KblistSessions",
            "op": "extract",
            "input": "s13KblistParsed",
            "format": "json",
            "path": "sessions",
            "saveAs": "s13KblistSessions",
        },
        {
            "id": "s13HtmlCourses",
            "op": "append_list",
            "inputs": ["s13KbtableCourses", "s13KblistCourses"],
            "uniqueBy": "id",
            "saveAs": "s13HtmlCourses",
        },
        {
            "id": "s13HtmlSessions",
            "op": "append_list",
            "inputs": ["s13KbtableSessions", "s13KblistSessions"],
            "uniqueBy": "id",
            "saveAs": "s13HtmlSessions",
        },
        {
            "id": "s13HtmlCount",
            "op": "count_list",
            "input": "s13HtmlCourses",
            "saveAs": "s13HtmlCoursesCount",
            "saveNonEmptyAs": "s13HasHtmlCourses",
        },
        {
            "id": "s13CourseGate",
            "op": "map_records",
            "input": "s13HtmlCourses",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "s13CourseGate",
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "semesterId": {
                    "path": "semesterId",
                    "type": "string",
                    "default": "",
                },
                "name": {"path": "name", "type": "string", "default": ""},
                "code": {"path": "code", "type": "string", "default": ""},
                "teacher": {"path": "teacher", "type": "string", "default": ""},
                "credit": {"path": "credit", "type": "auto", "default": None},
                "hours": {"path": "hours", "type": "auto", "default": None},
                "courseType": {
                    "path": "courseType",
                    "type": "string",
                    "default": "",
                },
                "jsonHasCourses": {
                    "value": "{{s06HasJsonCourses}}",
                    "type": "bool",
                },
            },
        },
        {
            "id": "s13CoursesGated",
            "op": "filter_list",
            "input": "s13CourseGate",
            "field": "jsonHasCourses",
            "equals": False,
            "saveAs": "s13CoursesGated",
        },
        {
            "id": "s13SessionGate",
            "op": "map_records",
            "input": "s13HtmlSessions",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "s13SessionGate",
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "courseId": {"path": "courseId", "type": "string", "default": ""},
                "semesterId": {
                    "path": "semesterId",
                    "type": "string",
                    "default": "",
                },
                "weekday": {"path": "weekday", "type": "auto", "default": 0},
                "startSlot": {"path": "startSlot", "type": "auto", "default": 0},
                "endSlot": {"path": "endSlot", "type": "auto", "default": 0},
                "weeks": {"path": "weeks", "type": "auto", "default": []},
                "location": {"path": "location", "type": "string", "default": ""},
                "teacher": {"path": "teacher", "type": "string", "default": ""},
                "jsonHasCourses": {
                    "value": "{{s06HasJsonCourses}}",
                    "type": "bool",
                },
            },
        },
        {
            "id": "s13SessionsGated",
            "op": "filter_list",
            "input": "s13SessionGate",
            "field": "jsonHasCourses",
            "equals": False,
            "saveAs": "s13SessionsGated",
        },
        {
            "id": "s13IssueSeed",
            "op": "set",
            "value": [
                {
                    "gate": "{{s06HasJsonCourses}}{{s13HasHtmlCourses}}",
                    "text": MISSING_TABLE_TEXT,
                }
            ],
            "saveAs": "s13IssueSeed",
        },
        {
            "id": "s13IssuePick",
            "op": "filter_list",
            "input": "s13IssueSeed",
            "field": "gate",
            "equals": "falsefalse",
            "saveAs": "s13IssuePick",
        },
        {
            "id": "s13IssueCount",
            "op": "count_list",
            "input": "s13IssuePick",
            "saveNonEmptyAs": "s13BothChannelsEmpty",
        },
        {
            "id": "s13IssueText",
            "op": "map_value",
            "input": "s13BothChannelsEmpty",
            "values": {"true": MISSING_TABLE_TEXT, "false": ""},
            "default": "",
            "saveAs": "s13IssueText",
        },
        {
            "id": "s13Warnings",
            "op": "set",
            "value": ["{{s13IssueText}}"],
            "saveAs": "s13Warnings",
        },
        {
            "id": "s13EmitWarnings",
            "op": "emit",
            "input": "s13Warnings",
            "saveAs": "warnings",
        },
        {
            "id": "s06AllCourses",
            "op": "append_list",
            "inputs": ["s06CoursesAcc", "s13CoursesGated"],
            "uniqueBy": "id",
            "saveAs": "courses",
        },
        {
            "id": "s06AllSessions",
            "op": "append_list",
            "inputs": ["s06SessionsAcc", "s13SessionsGated"],
            "uniqueBy": "id",
            "saveAs": "sessions",
        },
    ]


def _patch_timetable_require(steps: list) -> None:
    """缺表文案要能被用户看到：空课表不再硬失败，交给 warnings + 保留旧数据。"""
    require = steps[_index(steps, "t95RequireTimetable")]
    if require.get("op") != "assert" or require.get("empty") is not False:
        raise SystemExit("S-13 课表空结果断言形状变化：" + repr(require))
    if "onFail" in require:
        raise SystemExit("S-13 课表空结果断言已降级，拒绝重复补丁")
    require["onFail"] = "continue"
    require["saveOkAs"] = "t95HasTimetable"


def patch_s06_s13(flows: dict) -> str:
    flow = flows.get(TIMETABLE_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + TIMETABLE_FLOW)
    steps = _steps(flow, TIMETABLE_FLOW)
    _guard_absent(
        steps,
        [TIMETABLE_REPEAT_ID, "s13Kbtable", "s06Semesters"],
        "S-06/S-13",
    )
    first = _index(steps, TIMETABLE_REPLACED[0])
    last = _index(steps, TIMETABLE_REPLACED[-1])
    if last < first:
        raise SystemExit("S-06 课表抓取块顺序异常")
    present = [step.get("id") for step in steps[first : last + 1]]
    if present != TIMETABLE_REPLACED:
        raise SystemExit("S-06 课表抓取块形状变化：" + repr(present))
    if steps[_index(steps, "s10SemesterTerms")].get("saveTermsAs") != "termOptions":
        raise SystemExit("S-06 学期枚举步骤形状变化，termOptions 不再是学期列表")

    repeat = {
        "id": TIMETABLE_REPEAT_ID,
        "op": "repeat",
        "over": "termOptions",
        "as": "s06Term",
        "indexAs": "s06Idx",
        "maxIterations": TIMETABLE_TERM_LIMIT,
        "steps": _timetable_repeat_body(),
    }
    block = [repeat] + _timetable_semester_block() + _timetable_grid_block()
    steps[first : last + 1] = copy.deepcopy(block)
    _patch_timetable_require(steps)
    return (
        "S-06 课表改 repeat 逐学期抓取（over=termOptions，"
        + str(len(repeat["steps"]))
        + " 步/轮、上限 "
        + str(TIMETABLE_TERM_LIMIT)
        + " 轮），按学期 id 去重合并、只给有数据的学期登记学期行；"
        + "S-13 补 parse_timetable_table(#kbtable) 与 #kblist + parse_timetable_rows 兜底，"
        + "两路都空时给「"
        + MISSING_TABLE_TEXT
        + "」"
    )


# ── S-07 ──────────────────────────────────────────────────────────────────


def patch_s07(flows: dict) -> str:
    flow = flows.get(PLAN_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + PLAN_FLOW)
    steps = _steps(flow, PLAN_FLOW)
    _guard_absent(steps, PLAN_PDF_STEPS, "S-07")
    block = [
        {
            "id": "s07PlanLinks",
            "op": "extract_links",
            "input": "syncPlanPage",
            "baseUrl": "https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default",
            "sources": ["a", "area", "iframe", "frame", "embed", "object"],
            "labelFields": ["text", "title", "ariaLabel", "alt", "download"],
            "matchAny": ["培养方案", "培养计划", "curriculum"],
            "pdfSignal": "requireOrDownload",
            "unwrapQueryParam": "file",
            "downloadMarkers": [
                "getfile",
                "filedown",
                "downfile",
                "xiazai",
                "attach",
            ],
            "max": 3,
            "saveAs": "s07PlanLinks",
        },
        {
            "id": "s07PdfUrl",
            "op": "extract",
            "input": "s07PlanLinks",
            "format": "json",
            "path": "0.url",
            "optional": True,
            "default": "https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default",
            "saveAs": "s07PdfUrl",
        },
        {
            "id": "s07PdfBytes",
            "op": "request",
            "method": "GET",
            "headers": {"Accept": "application/pdf"},
            "responseType": "base64",
            "maxBytes": 25165824,
            "followRedirects": False,
            "onHttpError": "continue",
            "candidates": [{"urlVar": "s07PdfUrl"}],
            "saveAs": "s07PdfBase64",
            "saveStatusAs": "s07PdfStatus",
            "saveIndexAs": "s07PdfHitIndex",
        },
        {
            "id": "s07PdfMagic",
            "op": "assert",
            "input": "s07PdfBase64",
            "matches": "^JVBERi0",
            "onFail": "continue",
            "saveOkAs": "s07PdfIsPdf",
            "message": "培养方案附件不是 PDF",
        },
        {
            "id": "s07PdfText",
            "op": "pdf_text",
            "input": "s07PdfBase64",
            "maxPages": 150,
            "maxChars": 400000,
            "saveAs": "s07PdfResult",
            "onFail": "continue",
            "saveErrorAs": "s07PdfFailure",
        },
        {
            "id": "s07PdfTextOk",
            "op": "assert",
            "input": "s07PdfResult",
            "empty": False,
            "onFail": "continue",
            "saveOkAs": "s07PdfTextOk",
            "message": "培养方案 PDF 无可用文本层",
        },
        {
            "id": "s07IssueSeed",
            "op": "set",
            "value": [
                {
                    "gate": "{{s07PdfIsPdf}}{{s07PdfTextOk}}",
                    "text": PLAN_PDF_ISSUE,
                }
            ],
            "saveAs": "s07IssueSeed",
        },
        {
            "id": "s07IssuePick",
            "op": "filter_list",
            "input": "s07IssueSeed",
            "field": "gate",
            "notEquals": "truetrue",
            "saveAs": "s07IssuePick",
        },
        {
            "id": "s07IssueText",
            "op": "map_records",
            "input": "s07IssuePick",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "saveAs": "s07IssueRows",
            "fields": {"text": {"path": "text", "type": "string", "default": ""}},
        },
        {
            "id": "s07IssueValue",
            "op": "extract",
            "input": "s07IssueRows",
            "format": "json",
            "path": "0.text",
            "optional": True,
            "default": "",
            "saveAs": "s07Issue",
        },
        {
            "id": "s07EmitIssue",
            "op": "emit",
            "input": "s07Issue",
            "saveAs": "planIssue",
        },
    ]
    # 放在方案课程/学分要求都已判定之后、写入成功状态之前。
    _insert_after(steps, "p95RequirePlan", block)
    return (
        "S-07 培养方案末尾补 request(base64) → pdf_text，附件缺失/非 PDF/无文本层时"
        "写 planIssue「" + PLAN_PDF_ISSUE + "」，计划课程照常写回"
    )


# ── S-16 ──────────────────────────────────────────────────────────────────


def patch_s16(flows: dict) -> str:
    flow = flows.get(GRADES_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + GRADES_FLOW)
    steps = _steps(flow, GRADES_FLOW)
    _guard_absent(steps, GRADES_HTML_STEPS + GRADES_EMPTY_STEPS + GRADES_WITNESS_STEPS, "S-16")
    fetch = steps[_index(steps, "fetchGrades")]
    if fetch.get("saveAs") != "syncGradePage":
        raise SystemExit("S-16 成绩请求形状变化：" + repr(fetch.get("saveAs")))
    if "saveBodyAs" in fetch:
        raise SystemExit("S-16 成绩请求已声明 saveBodyAs，拒绝重复补丁")
    fetch["saveBodyAs"] = "g96GradeRawBody"

    _insert_after(
        steps,
        "filterGradeSemester",
        [
            {
                "id": "g96JsonGradesCount",
                "op": "count_list",
                "input": "grades",
                "saveAs": "g96JsonGradesCount",
                "saveNonEmptyAs": "g96HasJsonGrades",
            },
            {
                "id": "g96GradePageHtml",
                "op": "request",
                "method": "GET",
                "url": "https://jwxt.swust.edu.cn/cjcx/cjcx_cxXsgrcj.html?gnmkdm=N305005",
                "headers": {
                    "User-Agent": "{{uaDesktop}}",
                    "Referer": "https://jwxt.swust.edu.cn/cjcx/cjcx_cxXsgrcj.html?gnmkdm=N305005",
                },
                "responseType": "html",
                "onHttpError": "continue",
                "saveAs": "g96GradePageHtml",
            },
            {
                "id": "g96GradeRows",
                "op": "parse_tables",
                "input": "g96GradePageHtml",
                "tableSelector": "table",
                "columns": {
                    "courseName": ["课程名称", "课程名"],
                    "scoreText": ["成绩", "总成绩"],
                    "credit": ["学分"],
                    "gradePoint": ["绩点"],
                    "courseCode": ["课程代码", "课程号", "课程编号"],
                    "courseType": ["课程性质", "课程属性"],
                    "semester": ["学期", "学年学期"],
                },
                "all": True,
                "allowEmpty": True,
                "saveAs": "g96GradeRows",
            },
            {
                "id": "g96GradeNamed",
                "op": "filter_list",
                "input": "g96GradeRows",
                "field": "courseName",
                "notEmpty": True,
                "saveAs": "g96GradeNamed",
            },
            {
                "id": "g96GradeNoTotal",
                "op": "filter_list",
                "input": "g96GradeNamed",
                "field": "courseName",
                "matches": "^(?!.*合计)",
                "saveAs": "g96GradeNoTotal",
            },
            {
                "id": "g96GradeMapped",
                "op": "map_records",
                "input": "g96GradeNoTotal",
                "itemsMissingAsEmpty": True,
                "skipNonMapItems": True,
                "saveAs": "g96GradeMapped",
                "fields": {
                    "semesterId": {
                        "path": "semester",
                        "regex": "(\\d{4}-\\d{4}-[123])",
                        "group": 1,
                        "type": "string",
                        "default": "",
                    },
                    "courseName": {
                        "path": "courseName",
                        "type": "string",
                        "default": "",
                    },
                    "courseCode": {
                        "path": "courseCode",
                        "type": "string",
                        "default": "",
                    },
                    "credit": {"path": "credit", "type": "auto", "default": None},
                    "scoreText": {
                        "path": "scoreText",
                        "type": "string",
                        "default": "",
                    },
                    "score": {"path": "scoreText", "type": "auto", "default": None},
                    "gradePoint": {
                        "path": "gradePoint",
                        "type": "auto",
                        "default": None,
                    },
                    "courseType": {
                        "path": "courseType",
                        "type": "string",
                        "default": "",
                    },
                    "id": {
                        "value": "g-{{semesterId}}-{{courseName}}",
                        "type": "string",
                    },
                    "jsonHasGrades": {
                        "value": "{{g96HasJsonGrades}}",
                        "type": "bool",
                    },
                },
            },
            {
                "id": "g96GradeSemesterOk",
                "op": "filter_list",
                "input": "g96GradeMapped",
                "field": "semesterId",
                "matches": "^\\d{4}-\\d{4}-[123]$",
                "saveAs": "g96GradeSemesterOk",
            },
            {
                "id": "g96GradeGated",
                "op": "filter_list",
                "input": "g96GradeSemesterOk",
                "field": "jsonHasGrades",
                "equals": False,
                "saveAs": "g96GradeGated",
            },
            {
                "id": "g96GradesUnion",
                "op": "append_list",
                "inputs": ["grades", "g96GradeGated"],
                "uniqueBy": "id",
                "saveAs": "grades",
            },
            {
                "id": "g96ItemsEmptyToken",
                "op": "extract",
                "input": "g96GradeRawBody",
                "format": "regex",
                "pattern": "\"items\"\\s*:\\s*\\[\\s*\\]",
                "group": 0,
                "optional": True,
                "default": "",
                "saveAs": "g96ItemsEmptyToken",
            },
            {
                "id": "g96ItemsEmptySeed",
                "op": "set",
                "value": [{"hit": "{{g96ItemsEmptyToken?}}"}],
                "saveAs": "g96ItemsEmptySeed",
            },
            {
                "id": "g96ItemsEmptyHits",
                "op": "filter_list",
                "input": "g96ItemsEmptySeed",
                "field": "hit",
                "notEmpty": True,
                "saveAs": "g96ItemsEmptyHits",
            },
            {
                "id": "g96ConfirmedEmpty",
                "op": "count_list",
                "input": "g96ItemsEmptyHits",
                "saveNonEmptyAs": "g96ConfirmedEmpty",
            },
            {
                "id": "g96EmptyValue",
                "op": "map_value",
                "input": "g96ConfirmedEmpty",
                "values": {"true": True, "false": False},
                "default": False,
                "saveAs": "confirmedEmpty",
            },
            {
                "id": "g96EmitConfirmedEmpty",
                "op": "emit",
                "input": "confirmedEmpty",
                "saveAs": "confirmedEmpty",
            },
            {
                "id": "g96EmptyWitnessSeed",
                "op": "set",
                "value": [{"confirmed": "{{g96ConfirmedEmpty}}"}],
                "saveAs": "g96EmptyWitnessSeed",
            },
            {
                "id": "g96EmptyWitness",
                "op": "filter_list",
                "input": "g96EmptyWitnessSeed",
                "field": "confirmed",
                "equals": True,
                "saveAs": "g96EmptyWitness",
            },
            {
                "id": "g96GradesOrEmpty",
                "op": "append_list",
                "inputs": ["grades", "g96EmptyWitness"],
                "saveAs": "g96GradesOrEmpty",
            },
        ],
    )
    require = steps[_index(steps, GRADES_REQUIRE_STEP)]
    if require.get("input") != "grades":
        raise SystemExit("S-16 空结果断言形状变化：" + repr(require.get("input")))
    require["input"] = "g96GradesOrEmpty"
    return (
        "S-16 成绩 JSON items 为空时补 HTML 表解析（跳过「合计」行）并与 JSON 结果按 id "
        "合并；items:[] 时输出 confirmedEmpty=true，空结果不再被硬断言拦下"
    )


# ── S-24 ──────────────────────────────────────────────────────────────────


def _aexp_gate_block() -> list:
    return [
        {
            "id": "s24HasData",
            "op": "count_list",
            "input": "aexpAnyRows",
            "saveAs": "s24RowsCount",
            "saveNonEmptyAs": "s24HasData",
        },
        {
            "id": "s24SemesterSeed",
            "op": "set",
            "value": [
                {
                    "id": "{{activeSemesterId}}",
                    "name": "{{semesterNameSafe}}",
                    "startDate": "{{semesterStartDateSafe}}",
                    "totalWeeks": "{{semesterTotalWeeksSafe}}",
                    "hasData": "{{s24HasData}}",
                }
            ],
            "saveAs": "s24SemesterSeed",
        },
        {
            "id": "s24Semesters",
            "op": "filter_list",
            "input": "s24SemesterSeed",
            "field": "hasData",
            "equals": True,
            "saveAs": "semesters",
        },
        {
            "id": "s24WitnessSeed",
            "op": "set",
            "value": [{"forbidden": "{{s24ForbiddenHit}}"}],
            "saveAs": "s24WitnessSeed",
        },
        {
            "id": "s24Witness",
            "op": "filter_list",
            "input": "s24WitnessSeed",
            "field": "forbidden",
            "equals": True,
            "saveAs": "s24Witness",
        },
        {
            "id": "s24AnyRows",
            "op": "append_list",
            "inputs": ["aexpAnyRows", "s24Witness"],
            "saveAs": "s24AnyRows",
        },
        {
            "id": "s24WarnText",
            "op": "map_value",
            "input": "s24ForbiddenHit",
            "values": {"true": AEXP_FORBIDDEN_TEXT, "false": ""},
            "default": "",
            "saveAs": "s24WarnText",
        },
        {
            "id": "s24Warnings",
            "op": "set",
            "value": ["{{s24WarnText}}"],
            "saveAs": "s24Warnings",
        },
        {
            "id": "s24EmitWarnings",
            "op": "emit",
            "input": "s24Warnings",
            "saveAs": "warnings",
        },
    ]


def _patch_aexp_light(steps: list) -> None:
    forbidden = steps[_index(steps, "aexpNoForbidden")]
    if forbidden.get("notContains") != "越权访问":
        raise SystemExit("S-24 越权断言形状变化：" + repr(forbidden))
    if "onFail" in forbidden:
        raise SystemExit("S-24 越权断言已降级，拒绝重复补丁")
    forbidden["onFail"] = "continue"
    forbidden["saveOkAs"] = "aexpForbiddenOk"
    _insert_after(
        steps,
        "aexpNoForbidden",
        [
            {
                "id": "s24ForbiddenHit",
                "op": "map_value",
                "input": "aexpForbiddenOk",
                "values": {"true": False, "false": True},
                "default": True,
                "saveAs": "s24ForbiddenHit",
            }
        ],
    )


def _patch_aexp_full(steps: list) -> None:
    repeat = None
    for step in steps:
        if isinstance(step, dict) and step.get("id") == "s23FetchYears":
            repeat = step
            break
    if repeat is None:
        raise SystemExit("S-24 缺少迭代抓取步骤 s23FetchYears")
    body = repeat.get("steps")
    if not isinstance(body, list):
        raise SystemExit("S-24 s23FetchYears 缺少 steps")
    ids = [step.get("id") for step in body if isinstance(step, dict)]
    if "s24ForbiddenSeed" in ids:
        raise SystemExit("S-24 越权聚合已存在，拒绝重复补丁")
    position = ids.index("s23NoForbidden")
    body[position + 1 : position + 1] = [
        {
            "id": "s24ForbiddenSeed",
            "op": "set",
            "value": [{"clean": "{{s23NoForbidden}}"}],
            "saveAs": "s24ForbiddenSeed",
        },
        {
            "id": "s24ForbiddenHits",
            "op": "filter_list",
            "input": "s24ForbiddenSeed",
            "field": "clean",
            "equals": False,
            "saveAs": "s24ForbiddenHits",
        },
        {
            "id": "s24ForbiddenAcc",
            "op": "append_list",
            "inputs": ["s24ForbiddenAcc", "s24ForbiddenHits"],
            "saveAs": "s24ForbiddenAcc",
        },
    ]
    _insert_after(
        steps,
        "s23FetchYears",
        [
            {
                "id": "s24ForbiddenHit",
                "op": "count_list",
                "input": "s24ForbiddenAcc",
                "saveAs": "s24ForbiddenYears",
                "saveNonEmptyAs": "s24ForbiddenHit",
            }
        ],
    )


def patch_s24(flows: dict) -> str:
    light = flows.get("syncAexpLight")
    if not isinstance(light, dict):
        raise SystemExit("缺少流程 syncAexpLight")
    light_steps = _steps(light, "syncAexpLight")
    _guard_absent(light_steps, AEXP_STEPS, "S-24 light")
    _patch_aexp_light(light_steps)
    _insert_after(light_steps, "appendAexpAnyRows", _aexp_gate_block())
    require = light_steps[_index(light_steps, "requireAexpData")]
    if require.get("input") != "aexpAnyRows":
        raise SystemExit("S-24 空数据断言形状变化：" + repr(require.get("input")))
    require["input"] = "s24AnyRows"

    full = flows.get("syncAexpFull")
    if not isinstance(full, dict):
        raise SystemExit("缺少流程 syncAexpFull")
    full_steps = _steps(full, "syncAexpFull")
    _guard_absent(full_steps, AEXP_STEPS + ["s24ForbiddenSeed"], "S-24 full")
    _patch_aexp_full(full_steps)
    _insert_after(full_steps, "appendAexpAnyRows", _aexp_gate_block())
    require_full = full_steps[_index(full_steps, "requireAexpData")]
    if require_full.get("input") != "aexpAnyRows":
        raise SystemExit("S-24 全量空数据断言形状变化：" + repr(require_full.get("input")))
    require_full["input"] = "s24AnyRows"
    return (
        "S-24 实验教务越权断言改 onFail=continue 并输出 warnings「"
        + AEXP_FORBIDDEN_TEXT
        + "」；学期仅在确有数据时登记（轻量/全量两处）"
    )


def apply(document: dict) -> str:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return "；".join(
        [
            patch_s02(flows),
            patch_s06_s13(flows),
            patch_s07(flows),
            patch_s16(flows),
            patch_s24(flows),
        ]
    )


if __name__ == "__main__":
    raise SystemExit("本文件由 build_v2_0_1_105.py 加载，不单独运行")
