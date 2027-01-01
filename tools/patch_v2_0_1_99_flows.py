#!/usr/bin/env python3
"""0.1.99 flows 补丁：宿主 1.33.0 条件执行 + 校历兜底（由 0.1.98 冻结基线派生）。

四组独立、都带重复应用守卫的补丁：

1. 校历兜底（L-19/L-20 设备回归）：refreshCalendar / pickMonth 在宿主快照
   `schoolCalendar` / `schoolHolidays` 为空时回落到插件内置常量表（0.1.97 的
   3 条学期 + 9 条假期搬成 flow 常量），并把「推算级」学期（按 8 月切分，秋 9/1、
   春 2/23、20 周）接在 `schoolCalendar` 之后；快照非空时快照优先（append_list
   以 id / start 去重，快照行在前）。
2. S-30/S-21：syncMatrixFull 的 `requireSemester` 改 `onFail: continue`，缺
   `activeSemesterId` 时用 date_math + extract 推算学期 id / 起始日 / 名称并补登记
   `semesters`。
3. S-18：syncJwglxtExams 的「模块号 × 学期」候选链——模块 N358105 -> N105515
   （先探测主模块考试页，探测不到考试查询表单才换备选），学期当前 -> 另一学期；
   用 `assert.onFail: continue` + `saveOkAs` 做「探测 -> 条件执行」，任一有数据即停。
4. A-13：recoverSessionCaptcha 改成「先探测登录页是否带图形验证码，命中才
   `captcha.whenVar` 弹码」，不再无条件弹窗。
"""

from __future__ import annotations

# 0.1.97 的三条学期与九条假期（本次搬成 flow 常量作为快照为空时的兜底）。
BUILTIN_TERMS = [
    {"id": "2026-2027-1", "startDate": "2026-08-31", "totalWeeks": 20},
    {"id": "2026-2027-2", "startDate": "2027-02-22", "totalWeeks": 20},
    {"id": "2027-2028-1", "startDate": "2027-08-30", "totalWeeks": 20},
]
BUILTIN_HOLIDAYS = [
    {"name": "中秋节", "start": "2026-09-15", "end": "2026-09-15"},
    {"name": "国庆节", "start": "2026-10-01", "end": "2026-10-07"},
    {"name": "元旦", "start": "2027-01-01", "end": "2027-01-01"},
    {"name": "清明节", "start": "2027-04-03", "end": "2027-04-05"},
    {"name": "劳动节", "start": "2027-05-01", "end": "2027-05-05"},
    {"name": "端午节", "start": "2027-06-09", "end": "2027-06-09"},
    {"name": "中秋节", "start": "2027-09-15", "end": "2027-09-15"},
    {"name": "国庆节", "start": "2027-10-01", "end": "2027-10-07"},
    {"name": "元旦", "start": "2028-01-01", "end": "2028-01-01"},
]

# 8 月切分：8–12 月算秋季（第一学期），1–7 月算春季（第二学期）。
MONTH_FLAVORS = {
    "01": "spring",
    "02": "spring",
    "03": "spring",
    "04": "spring",
    "05": "spring",
    "06": "spring",
    "07": "spring",
    "08": "autumn",
    "09": "autumn",
    "10": "autumn",
    "11": "autumn",
    "12": "autumn",
}

SEMESTER_PROBE_MESSAGE = "当前学期不可用，请先在应用中选择学期"
EXAM_CHAIN_MESSAGE = (
    "未从新教务识别出考试安排（N358105/N105515 × 当前学期/另一学期 均无数据），"
    "已保留原考试安排"
)
CAPTCHA_ABSENT_MESSAGE = "统一身份认证未返回图形验证码，无法执行验证码恢复"
EXAM_INDEX_URL = (
    "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm="
)
EXAM_PRIMARY_MODULE = "N358105"
EXAM_ALT_MODULE = "N105515"
EXAM_INDEX_MARKER = "kscx_cxXsksxxIndex"


def _flows(document: dict) -> dict:
    flows = document.get("flows")
    if not isinstance(flows, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    return flows


def _steps(document: dict, name: str) -> list:
    flow = _flows(document).get(name)
    if not isinstance(flow, dict):
        raise SystemExit(f"缺少流程 {name}")
    steps = flow.get("steps")
    if not isinstance(steps, list):
        raise SystemExit(f"流程 {name} 缺少 steps 数组")
    return steps


def _index(steps: list, step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def _step(steps: list, step_id: str) -> dict:
    return steps[_index(steps, step_id)]


def _insert_after(steps: list, anchor: str, new_steps: list) -> None:
    at = _index(steps, anchor) + 1
    for offset, step in enumerate(new_steps):
        steps.insert(at + offset, step)


def _require_absent(steps: list, ids: tuple, label: str) -> None:
    present = [step_id for step_id in ids if any(s.get("id") == step_id for s in steps)]
    if present:
        raise SystemExit(f"{label} 已存在步骤 {present}，拒绝重复补丁")


def _date_math(
    step_id: str,
    save_as: str,
    *,
    input_var: str | None = None,
    offset_days: int = 0,
) -> dict:
    step = {"id": step_id, "op": "date_math"}
    if input_var is not None:
        step["input"] = input_var
    step["offsetDays"] = offset_days
    step["format"] = "isoDate"
    step["saveAs"] = save_as
    return step


def _regex_extract(step_id: str, input_var: str, pattern: str, save_as: str) -> dict:
    return {
        "id": step_id,
        "op": "extract",
        "input": input_var,
        "format": "regex",
        "pattern": pattern,
        "group": 1,
        "optional": True,
        "default": "",
        "saveAs": save_as,
    }


def _json_extract(step_id: str, input_var: str, path: str, save_as: str) -> dict:
    return {
        "id": step_id,
        "op": "extract",
        "input": input_var,
        "format": "json",
        "path": path,
        "optional": True,
        "default": "",
        "saveAs": save_as,
    }


def _guess_term_steps(prefix: str) -> list:
    """按 8 月切分推算当学期（秋 9/1、春 2/23、20 周）。

    date_math 取今天/上一年/下一年，extract 取年份与月份，两行候选按 flavor
    取一行（filter_list 的 equalsVar），再 map_records 成 semester_overview.
    builtin 可直接消费的学期行；{prefix}TermId / TermName / TermStart 供
    「先探测再取值」的候选行复用。
    """
    term = prefix + "Term"
    return [
        _date_math(prefix + "Date", prefix + "Date"),
        _regex_extract(prefix + "Year", prefix + "Date", r"^(\d{4})", prefix + "Year"),
        _regex_extract(
            prefix + "Month", prefix + "Date", r"^\d{4}-(\d{2})", prefix + "Month"
        ),
        {
            "id": prefix + "Flavor",
            "op": "map_value",
            "input": prefix + "Month",
            "values": MONTH_FLAVORS,
            "default": "autumn",
            "saveAs": prefix + "Flavor",
        },
        _date_math(
            prefix + "PrevDate",
            prefix + "PrevDate",
            input_var=prefix + "Date",
            offset_days=-365,
        ),
        _regex_extract(
            prefix + "PrevYear", prefix + "PrevDate", r"^(\d{4})", prefix + "PrevYear"
        ),
        _date_math(
            prefix + "NextDate",
            prefix + "NextDate",
            input_var=prefix + "Date",
            offset_days=365,
        ),
        _regex_extract(
            prefix + "NextYear", prefix + "NextDate", r"^(\d{4})", prefix + "NextYear"
        ),
        {
            "id": prefix + "Rows",
            "op": "set",
            "value": [
                {
                    "flavor": "spring",
                    "id": "{{" + prefix + "PrevYear}}-{{" + prefix + "Year}}-2",
                    "name": "第二学期",
                    "startDate": "{{" + prefix + "Year}}-02-23",
                },
                {
                    "flavor": "autumn",
                    "id": "{{" + prefix + "Year}}-{{" + prefix + "NextYear}}-1",
                    "name": "第一学期",
                    "startDate": "{{" + prefix + "Year}}-09-01",
                },
            ],
            "saveAs": prefix + "Rows",
        },
        {
            "id": prefix + "Pick",
            "op": "filter_list",
            "input": prefix + "Rows",
            "field": "flavor",
            "equalsVar": prefix + "Flavor",
            "saveAs": prefix + "Row",
        },
        {
            "id": term,
            "op": "map_records",
            "input": prefix + "Row",
            "skipNonMapItems": True,
            "saveAs": term,
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "name": {"path": "name", "type": "string", "default": ""},
                "startDate": {"path": "startDate", "type": "string", "default": ""},
                "totalWeeks": {"value": "20", "type": "int"},
            },
        },
        _json_extract(prefix + "TermId", term, "0.id", prefix + "TermId"),
        _json_extract(prefix + "TermName", term, "0.name", prefix + "TermName"),
        _json_extract(prefix + "TermStart", term, "0.startDate", prefix + "TermStart"),
    ]


def _calendar_fallback(document: dict) -> str:
    """校历兜底：快照为空时仍能产出 termEntries / calendarMarks。"""
    steps = _steps(document, "refreshCalendar")
    _require_absent(steps, ("s21BuiltinTerms", "s21TermsBuiltin"), "refreshCalendar")
    head = [
        {
            "id": "s21BuiltinTerms",
            "op": "set",
            "value": BUILTIN_TERMS,
            "saveAs": "s21BuiltinTerms",
        },
        {
            "id": "s21BuiltinHolidays",
            "op": "set",
            "value": BUILTIN_HOLIDAYS,
            "saveAs": "s21BuiltinHolidays",
        },
        *_guess_term_steps("s21Guess"),
        {
            "id": "s21TermsBuiltin",
            "op": "append_list",
            "inputs": ["schoolCalendar", "s21BuiltinTerms", "s21GuessTerm"],
            "uniqueBy": "id",
            "saveAs": "s21TermsBuiltin",
        },
        {
            "id": "s21Holidays",
            "op": "append_list",
            "inputs": ["schoolHolidays", "s21BuiltinHolidays"],
            "uniqueBy": "start",
            "saveAs": "s21Holidays",
        },
    ]
    for offset, step in enumerate(head):
        steps.insert(offset, step)
    overview = _step(steps, "so")
    if overview.get("op") != "semester_overview":
        raise SystemExit("refreshCalendar.so 不是 semester_overview")
    overview["builtin"] = "s21TermsBuiltin"
    holidays = _step(steps, "ho")
    if holidays.get("op") != "holiday_overview":
        raise SystemExit("refreshCalendar.ho 不是 holiday_overview")
    holidays["holidays"] = "s21Holidays"
    return "refreshCalendar 兜底：快照+内置 3 学期+推算级学期，假期快照+内置 9 条"


def _calendar_fallback_pick_month(document: dict) -> str:
    """pickMonth 是独立动作，同样要有内置假期兜底。"""
    steps = _steps(document, "pickMonth")
    _require_absent(steps, ("s21Holidays",), "pickMonth")
    head = [
        {
            "id": "s21BuiltinHolidays",
            "op": "set",
            "value": BUILTIN_HOLIDAYS,
            "saveAs": "s21BuiltinHolidays",
        },
        {
            "id": "s21Holidays",
            "op": "append_list",
            "inputs": ["schoolHolidays", "s21BuiltinHolidays"],
            "uniqueBy": "start",
            "saveAs": "s21Holidays",
        },
    ]
    for offset, step in enumerate(head):
        steps.insert(offset, step)
    holidays = _step(steps, "ho")
    holidays["holidays"] = "s21Holidays"
    return "pickMonth 换月同样回落内置假期表"


def _matrix_semester(document: dict) -> str:
    """S-30/S-21：学期门槛改条件执行，缺学期时按 8 月切分推算并补登记。"""
    steps = _steps(document, "syncMatrixFull")
    _require_absent(steps, ("s21PickMode", "s21ResolvedId"), "syncMatrixFull")
    probe = _step(steps, "requireSemester")
    if probe.get("op") != "assert":
        raise SystemExit("syncMatrixFull.requireSemester 不是 assert")
    probe["onFail"] = "continue"
    probe["saveOkAs"] = "s21HasSemester"
    probe.pop("errorKind", None)
    probe["message"] = SEMESTER_PROBE_MESSAGE
    resolved = [
        *_guess_term_steps("s21Semester"),
        {
            "id": "s21PickMode",
            "op": "map_value",
            "input": "s21HasSemester",
            "values": {"true": "real", "false": "guess"},
            "default": "guess",
            "saveAs": "s21PickMode",
        },
        {
            "id": "s21ResolvedRows",
            "op": "set",
            "value": [
                {
                    "mode": "real",
                    "id": "{{activeSemesterId}}",
                    "name": "{{semesterNameSafe}}",
                    "startDate": "{{semesterStartDateSafe}}",
                    "totalWeeks": "{{semesterTotalWeeksSafe}}",
                },
                {
                    "mode": "guess",
                    "id": "{{s21SemesterTermId}}",
                    "name": "{{s21SemesterTermName}}",
                    "startDate": "{{s21SemesterTermStart}}",
                    "totalWeeks": "20",
                },
            ],
            "saveAs": "s21ResolvedRows",
        },
        {
            "id": "s21ResolvedPick",
            "op": "filter_list",
            "input": "s21ResolvedRows",
            "field": "mode",
            "equalsVar": "s21PickMode",
            "saveAs": "s21ResolvedRow",
        },
        _json_extract("s21ResolvedId", "s21ResolvedRow", "0.id", "s21ResolvedId"),
        _json_extract("s21ResolvedName", "s21ResolvedRow", "0.name", "s21ResolvedName"),
        _json_extract(
            "s21ResolvedStart", "s21ResolvedRow", "0.startDate", "s21ResolvedStart"
        ),
        _json_extract(
            "s21ResolvedWeeks", "s21ResolvedRow", "0.totalWeeks", "s21ResolvedWeeks"
        ),
    ]
    _insert_after(steps, "defaultSemesterTotalWeeksSafe", resolved)
    semesters = _step(steps, "setSemesters")
    if semesters.get("op") != "set":
        raise SystemExit("syncMatrixFull.setSemesters 不是 set")
    semesters["value"] = [
        {
            "id": "{{s21ResolvedId}}",
            "name": "{{s21ResolvedName}}",
            "startDate": "{{s21ResolvedStart}}",
            "totalWeeks": "{{s21ResolvedWeeks}}",
        }
    ]
    for step_id in ("mapMatrixGrades", "mapMatrixExams"):
        fields = _step(steps, step_id).get("fields")
        if not isinstance(fields, dict) or "semesterId" not in fields:
            raise SystemExit("syncMatrixFull." + step_id + " 缺少 semesterId 字段")
        fields["semesterId"] = {"value": "{{s21ResolvedId}}", "type": "string"}
    return "syncMatrixFull 学期门槛改 onFail:continue + 8 月切分推算补登记"


def _exam_chain_steps(steps: list) -> list:
    """S-18 的候选链步骤（模块探测 + 当前/另一学期探测 + 取首个有数据的候选）。"""
    fetch = _step(steps, "fetchExams")
    if fetch.get("op") != "request":
        raise SystemExit("syncJwglxtExams.fetchExams 不是 request")
    form_alt = dict(fetch["form"])
    form_alt["xqm"] = "{{s18AltXqm}}"
    return [
        {
            "id": "s18AltXqm",
            "op": "map_value",
            "input": "termXqm",
            "values": {"3": "12", "12": "3", "16": "3"},
            "default": "12",
            "saveAs": "s18AltXqm",
        },
        {
            "id": "s18ModPage",
            "op": "request",
            "method": "GET",
            "url": "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?gnmkdm="
            + EXAM_PRIMARY_MODULE,
            "headers": {"User-Agent": "{{uaDesktop}}"},
            "responseType": "html",
            "saveAs": "s18ModPage",
        },
        {
            "id": "s18ModProbe",
            "op": "assert",
            "input": "s18ModPage",
            "contains": EXAM_INDEX_MARKER,
            "onFail": "continue",
            "saveOkAs": "s18PrimaryModuleOk",
            "message": "主模块考试页未返回考试查询表单",
        },
        {
            "id": "s18Module",
            "op": "map_value",
            "input": "s18PrimaryModuleOk",
            "values": {"true": EXAM_PRIMARY_MODULE},
            "default": EXAM_ALT_MODULE,
            "saveAs": "s18Module",
        },
        {
            "id": "s18CurProbe",
            "op": "assert",
            "input": "examsRaw",
            "empty": False,
            "onFail": "continue",
            "saveOkAs": "s18CurOk",
            "message": "当前学期考试为空",
        },
        {
            "id": "s18ExamPageAlt",
            "op": "request",
            "method": "POST",
            "url": "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm="
            + "{{s18Module}}",
            "headers": dict(fetch["headers"]),
            "form": form_alt,
            "responseType": "json",
            "saveAs": "s18ExamPageAlt",
        },
        {
            "id": "s18ExamsAlt",
            "op": "map_records",
            **{
                key: value
                for key, value in _step(steps, "mapExamsRaw").items()
                if key not in ("id", "input", "saveAs", "fields")
            },
            "input": "s18ExamPageAlt",
            "saveAs": "s18ExamsAlt",
            "fields": {
                **_step(steps, "mapExamsRaw")["fields"],
                "s18Rank": {"value": "2", "type": "string"},
            },
        },
        {
            "id": "s18AltProbe",
            "op": "assert",
            "input": "s18ExamsAlt",
            "empty": False,
            "onFail": "continue",
            "saveOkAs": "s18AltOk",
            "message": "另一学期考试为空",
        },
        {
            "id": "s18RankSig",
            "op": "set",
            "value": "{{s18CurOk}}|{{s18AltOk}}",
            "saveAs": "s18RankSig",
        },
        {
            "id": "s18Rank",
            "op": "map_value",
            "input": "s18RankSig",
            "values": {"true|false": "1", "true|true": "1", "false|true": "2"},
            "default": "",
            "saveAs": "s18Rank",
        },
        {
            "id": "s18ExamRows",
            "op": "append_list",
            "inputs": ["examsRaw", "s18ExamsAlt"],
            "saveAs": "s18ExamRows",
        },
    ]


def _exam_chain(document: dict) -> str:
    """S-18：模块号 × 学期候选链，任一有数据即停。"""
    steps = _steps(document, "syncJwglxtExams")
    _require_absent(steps, ("s18AltXqm", "s18Rank"), "syncJwglxtExams")
    fetch = _step(steps, "fetchExams")
    for key in ("url", "headers"):
        if key == "url":
            fetch["url"] = EXAM_INDEX_URL + "{{s18Module}}"
        else:
            fetch["headers"] = dict(fetch["headers"])
            fetch["headers"]["Referer"] = (
                "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?gnmkdm="
                "{{s18Module}}"
            )
    _insert_after(steps, "s10SemesterTerms", _exam_chain_steps(steps)[:4])
    mapped = _step(steps, "mapExamsRaw")
    fields = mapped.get("fields")
    if not isinstance(fields, dict):
        raise SystemExit("syncJwglxtExams.mapExamsRaw 缺少 fields")
    fields["s18Rank"] = {"value": "1", "type": "string"}
    _insert_after(steps, "mapExamsRaw", _exam_chain_steps(steps)[4:])
    course_filter = _step(steps, "filterExamCourse")
    if course_filter.get("input") != "examsRaw":
        raise SystemExit("syncJwglxtExams.filterExamCourse 输入已变化")
    course_filter["input"] = "s18ExamRows"
    _insert_after(
        steps,
        "filterExamCourse",
        [
            {
                "id": "s18PickRank",
                "op": "filter_list",
                "input": "exams1",
                "field": "s18Rank",
                "equalsVar": "s18Rank",
                "saveAs": "exams2",
            }
        ],
    )
    semester_filter = _step(steps, "filterExamSemester")
    if semester_filter.get("input") != "exams1":
        raise SystemExit("syncJwglxtExams.filterExamSemester 输入已变化")
    semester_filter["input"] = "exams2"
    assert_step = _step(steps, "e95RequireExams")
    assert_step["message"] = EXAM_CHAIN_MESSAGE
    return "syncJwglxtExams 模块/学期候选链（探测 -> 条件执行，首个有数据即停）"


def _captcha_conditional(document: dict) -> str:
    """A-13：先探测登录页是否带图形验证码，命中才弹码。"""
    steps = _steps(document, "recoverSessionCaptcha")
    _require_absent(steps, ("r70RequireCaptchaAnswer",), "recoverSessionCaptcha")
    probe = _step(steps, "r70AssertCaptchaPresent")
    if probe.get("op") != "assert":
        raise SystemExit("recoverSessionCaptcha.r70AssertCaptchaPresent 不是 assert")
    probe["onFail"] = "continue"
    probe["saveOkAs"] = "captchaOffered"
    probe.pop("errorKind", None)
    path = _step(steps, "r70ExtractCaptchaPath")
    path["optional"] = True
    path["default"] = ""
    prompt = _step(steps, "r70PromptCaptcha")
    if prompt.get("op") != "captcha":
        raise SystemExit("recoverSessionCaptcha.r70PromptCaptcha 不是 captcha")
    prompt["whenVar"] = "captchaOffered"
    _insert_after(
        steps,
        "r70PromptCaptcha",
        [
            {
                "id": "r70RequireCaptchaAnswer",
                "op": "assert",
                "input": "captchaAnswer",
                "empty": False,
                "message": CAPTCHA_ABSENT_MESSAGE,
            }
        ],
    )
    return "recoverSessionCaptcha 弹码改 captcha.whenVar（先探测再弹）"



def _drop_legacy_holidays_emit(document: dict) -> str:
    """删掉 refreshCalendar 尾部引用 holidays 的 emit。

    0.1.97 的 hset 产出 holidays，0.1.98 删掉常量表后没有任何步骤再写它，尾部
    的 e5 emit 会在最后一步抛 FLOW_VARIABLE_MISSING，把本轮已产出的 termEntries /
    upcomingHolidays / calendarMarks 一起丢掉——这就是设备上「学期日期为空」的
    直接原因。0.1.99 自己不再引用这个遗留变量。
    """
    steps = _steps(document, "refreshCalendar")
    legacy = [
        step
        for step in steps
        if step.get("op") == "emit" and step.get("input") == "holidays"
    ]
    for step in legacy:
        steps.remove(step)
    if not legacy:
        return "refreshCalendar 已无 holidays emit"
    return "refreshCalendar 删除 %d 个 holidays emit（遗留变量）" % len(legacy)

def apply(document: dict) -> str:
    summaries = [
        _drop_legacy_holidays_emit(document),
        _calendar_fallback(document),
        _calendar_fallback_pick_month(document),
        _matrix_semester(document),
        _exam_chain(document),
        _captcha_conditional(document),
    ]
    return "；".join(summaries)

