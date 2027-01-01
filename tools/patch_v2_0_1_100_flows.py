#!/usr/bin/env python3
"""0.1.100 flows 补丁：宿主 1.34.0 循环与严格候选链（由 0.1.99 冻结基线派生）。

五组独立、都带重复应用守卫的补丁：

1. S-23：AEXP 全量同步按「近 4 个学年（同号学期）」`repeat` 逐学年抓取，
   单学年 http_pages 上限收到 3 页，整轮 3 个预热请求 + 4×3 页 = 15 次，
   留在宿主页面交互预算 16 之内；任一学年会话失效或越权只跳过该学年。
2. S-10：新教务轻量同步的考试抓取改 `repeat` 遍历 `semester_terms` 产出的
   学期列表（取最近 6 个学期槽位，空槽位由 assert.onFail=continue 跳过），
   替代「只抓当前学期」的硬编码单学期枚举。
3. S-18：syncJwglxtExams 的模块号 × 学期组合改 `request.candidates`
   （N358105 / N105515 × 当前学期 / 另一学期，共 4 项），命中即停，
   `saveIndexAs` 记命中下标并折算成日志文案；原先的探测式候选链整体移除。
4. A-13：三源同步主流程的登录探测请求改 `onHttpError: continue` +
   `saveBodyAs`/`saveStatusAs`，命中「重定向到登录/验证码页」时不中断，
   并把该探测结果与页面验证码提取结果取「或」后写入 `captcha_<src>`，
   供恢复流程与源卡文案使用（未命中不写 true，也就不会弹码）。
5. C-46：培养方案 PDF 的单 URL 抓取改 `request.candidates`（最多 3 项，
   第 2/3 项为空时回落到培养方案页 URL，不制造空 URL 请求）；同源解包沿用
   `extract_links.unwrapQueryParam = "file"`（0.1.9x 已离线表达）。
"""

from __future__ import annotations

PLAN_PAGE_URL = (
    "https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html"
    "?echarts=1&gnmkdm=N105515&layout=default"
)
JWGLXT_EXAM_INDEX = (
    "https://jwxt.swust.edu.cn/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm="
)
EXAM_PRIMARY_MODULE = "N358105"
EXAM_ALT_MODULE = "N105515"
AEXP_PAGE_URL = (
    "https://sjjx.dean.swust.edu.cn/teachn/teachnAction/index.action"
    "?currTeachCourseCode=%25&currWeek=%25&currYearterm={{s23Term}}"
)
AEXP_PAGE_URL_TEMPLATE = (
    "https://sjjx.dean.swust.edu.cn/teachn/teachnAction/index.action"
    "?page.pageNum={{page}}&currTeachCourseCode=%25&currWeek=%25"
    "&currYearterm={{s23Term}}"
)
AEXP_STOP_MARKERS = ["暂无数据", "暂无记录", "没有记录", "登录超时", "越权访问"]
LOGIN_PAGE_PATTERN = "authserver|login_slogin|captcha|验证码"
CAPTCHA_PAGE_PATTERN = "captcha|验证码"
AEXP_SUMMARY = (
    "实验教务全量同步查询完成：近 {{s23YearCount}} 个学年实验课程 "
    "{{aexpCoursesCount}} 门、实验时段 {{aexpSessionsCount}} 条。"
)
EXAM_CHAIN_MESSAGE = (
    "未从新教务识别出考试安排（N358105/N105515 × 当前学期/另一学期 4 个候选"
    "均无数据），已保留原考试安排"
)
LIGHT_SUMMARY = (
    "轻量同步查询完成：课程 {{coursesCount}} 门、时段 {{sessionsCount}} 条、"
    "考试 {{examsCount}} 门（考试覆盖最近 {{s10TermCount}} 个学期）。"
)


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


def _insert_before(steps: list, anchor: str, new_steps: list) -> None:
    at = _index(steps, anchor)
    for offset, step in enumerate(new_steps):
        steps.insert(at + offset, step)


def _require_absent(steps: list, ids: tuple, label: str) -> None:
    present = [step_id for step_id in ids if any(s.get("id") == step_id for s in steps)]
    if present:
        raise SystemExit(f"{label} 已存在步骤 {present}，拒绝重复补丁")


def _drop(steps: list, ids: tuple) -> list:
    dropped = []
    for step_id in ids:
        for step in list(steps):
            if step.get("id") == step_id:
                steps.remove(step)
                dropped.append(step_id)
    return dropped


def _extract(
    step_id: str,
    input_var: str,
    save_as: str,
    *,
    pattern: str | None = None,
    path: str | None = None,
    group: int = 1,
    optional: bool = False,
    default: str | None = None,
) -> dict:
    step: dict = {"id": step_id, "op": "extract", "input": input_var}
    if path is not None:
        step["format"] = "json"
        step["path"] = path
    else:
        step["format"] = "regex"
        step["pattern"] = pattern
        step["group"] = group
    if optional:
        step["optional"] = True
        step["default"] = "" if default is None else default
    step["saveAs"] = save_as
    return step


def _date_math(step_id: str, input_var: str, offset_days: int, save_as: str) -> dict:
    return {
        "id": step_id,
        "op": "date_math",
        "input": input_var,
        "offsetDays": offset_days,
        "format": "isoDate",
        "saveAs": save_as,
    }


def _assert_probe(
    step_id: str,
    input_var: str,
    ok_var: str,
    pattern: str,
    message: str,
) -> dict:
    return {
        "id": step_id,
        "op": "assert",
        "input": input_var,
        "matches": pattern,
        "onFail": "continue",
        "saveOkAs": ok_var,
        "message": message,
    }


# ---------------------------------------------------------------- S-23


def _aexp_year_steps() -> list:
    """近 4 个学年（与当前学期同号）的学期 id 列表。"""
    return [
        _extract(
            "s23Year0",
            "activeSemesterId",
            "s23Year0",
            pattern=r"^(\d{4})",
        ),
        _extract(
            "s23TermIdx",
            "activeSemesterId",
            "s23TermIdx",
            pattern=r"^\d{4}-\d{4}-(\d)",
            optional=True,
            default="1",
        ),
        {"id": "s23Base", "op": "set", "value": "{{s23Year0}}-09-01", "saveAs": "s23Base"},
        _date_math("s23NextDate", "s23Base", 365, "s23NextDate"),
        _extract("s23Year0Next", "s23NextDate", "s23Year0Next", pattern=r"^(\d{4})"),
        _date_math("s23PrevDate1", "s23Base", -365, "s23PrevDate1"),
        _extract("s23Year1", "s23PrevDate1", "s23Year1", pattern=r"^(\d{4})"),
        _date_math("s23PrevDate2", "s23Base", -730, "s23PrevDate2"),
        _extract("s23Year2", "s23PrevDate2", "s23Year2", pattern=r"^(\d{4})"),
        _date_math("s23PrevDate3", "s23Base", -1095, "s23PrevDate3"),
        _extract("s23Year3", "s23PrevDate3", "s23Year3", pattern=r"^(\d{4})"),
        {
            "id": "s23Years",
            "op": "set",
            "value": [
                "{{s23Year0}}-{{s23Year0Next}}-{{s23TermIdx}}",
                "{{s23Year1}}-{{s23Year0}}-{{s23TermIdx}}",
                "{{s23Year2}}-{{s23Year1}}-{{s23TermIdx}}",
                "{{s23Year3}}-{{s23Year2}}-{{s23TermIdx}}",
            ],
            "saveAs": "s23Years",
        },
        {"id": "s23YearCount", "op": "count_list", "input": "s23Years", "saveAs": "s23YearCount"},
        {"id": "s23RowsSeed", "op": "set", "value": [], "saveAs": "s23RowsAcc"},
    ]


def _aexp_repeat_step(steps: list) -> dict:
    page = _step(steps, "aexpPages")
    columns = _step(steps, "parseAexpRows")["columns"]
    time_pattern = _step(steps, "filterAexpTime")["matches"]
    return {
        "id": "s23FetchYears",
        "op": "repeat",
        "over": "s23Years",
        "as": "s23Term",
        "indexAs": "s23Idx",
        "maxIterations": 4,
        "steps": [
            {
                "id": "s23Pages",
                "op": "http_pages",
                "firstUrl": AEXP_PAGE_URL,
                "nextUrlTemplate": AEXP_PAGE_URL_TEMPLATE,
                "pageStart": 2,
                "maxPages": 3,
                "totalPattern": page["totalPattern"],
                "stopIfContainsAny": list(AEXP_STOP_MARKERS),
                "headers": dict(page["headers"]),
                "responseType": "html",
                "savePagesAs": "s23PageBodies",
                "saveHtmlAs": "s23Html",
                "saveCountAs": "s23PageCount",
            },
            {
                "id": "s23SessionOk",
                "op": "assert",
                "input": "s23Html",
                "notContains": "登录超时",
                "onFail": "continue",
                "saveOkAs": "s23SessionOk",
                "message": "该学年实验教务会话已失效，跳过该学年",
            },
            {
                "id": "s23NoForbidden",
                "op": "assert",
                "input": "s23Html",
                "notContains": "越权访问",
                "onFail": "continue",
                "saveOkAs": "s23NoForbidden",
                "message": "该学年实验教务返回越权访问，跳过该学年",
            },
            {
                "id": "s23RowsRaw",
                "op": "parse_tables",
                "input": "s23PageBodies",
                "tableSelector": "table.tablelist",
                "columns": columns,
                "all": True,
                "allowEmpty": True,
                "saveAs": "s23RowsRaw",
            },
            {
                "id": "s23RowsTime",
                "op": "filter_list",
                "input": "s23RowsRaw",
                "field": "timeText",
                "matches": time_pattern,
                "saveAs": "s23Rows1",
            },
            {
                "id": "s23RowsCourse",
                "op": "filter_list",
                "input": "s23Rows1",
                "field": "courseName",
                "notEmpty": True,
                "saveAs": "s23Rows",
            },
            {
                "id": "s23RowsAcc",
                "op": "append_list",
                "inputs": ["s23RowsAcc", "s23Rows"],
                "saveAs": "s23RowsAcc",
            },
        ],
    }


def _aexp_year_loop(document: dict) -> str:
    """S-23：AEXP 全量同步按 4 个学年循环抓取。"""
    steps = _steps(document, "syncAexpFull")
    _require_absent(steps, ("s23Years", "s23FetchYears"), "syncAexpFull")
    repeat = _aexp_repeat_step(steps)
    _insert_before(steps, "aexpPages", _aexp_year_steps() + [repeat])
    dropped = _drop(
        steps,
        (
            "aexpPages",
            "aexpNoLoginTimeout",
            "aexpNoForbidden",
            "parseAexpRows",
            "filterAexpTime",
            "filterAexpCourse",
        ),
    )
    _insert_after(
        steps,
        "s23FetchYears",
        [
            {
                "id": "s23RowsJoin",
                "op": "append_list",
                "inputs": ["s23RowsAcc"],
                "saveAs": "aexpRows",
            }
        ],
    )
    for step_id in ("setSyncSummary", "copyaexpSummaryText"):
        _step(steps, step_id)["value"] = AEXP_SUMMARY
    return "syncAexpFull 按 4 学年 repeat 抓取，移除 " + "/".join(dropped)


# ---------------------------------------------------------------- S-10


def _light_term_slots() -> list:
    steps = [
        _extract(
            "s10Term%d" % slot,
            "termOptions",
            "s10Term%d" % slot,
            path="%d.semesterId" % slot,
            optional=True,
        )
        for slot in range(6)
    ]
    steps.append(
        {
            "id": "s10TermList",
            "op": "set",
            "value": ["{{s10Term%d}}" % slot for slot in range(6)],
            "saveAs": "s10TermList",
        }
    )
    # 槽位里可能有空串（学期列表比 6 短），计数要按非空项算，否则摘要会把
    # 「最近 6 个学期」写成 6 而不论实际覆盖了几个。
    steps.append(
        {
            "id": "s10TermRows",
            "op": "set",
            "value": [{"t": "{{s10Term%d}}" % slot} for slot in range(6)],
            "saveAs": "s10TermRows",
        }
    )
    steps.append(
        {
            "id": "s10TermHits",
            "op": "filter_list",
            "input": "s10TermRows",
            "field": "t",
            "notEmpty": True,
            "saveAs": "s10TermHits",
        }
    )
    steps.append(
        {
            "id": "s10TermCount",
            "op": "count_list",
            "input": "s10TermHits",
            "saveAs": "s10TermCount",
        }
    )
    steps.append({"id": "s10ExamsSeed", "op": "set", "value": [], "saveAs": "s10ExamsAcc"})
    return steps


def _light_repeat_step(steps: list) -> dict:
    exam_form = _step(steps, "fetchExams")["form"]
    exam_headers = _step(steps, "fetchExams")["headers"]
    map_exams = _step(steps, "mapExamsRaw")
    candidate_headers = {
        "Referer": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE,
    }
    alt_headers = {"Referer": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE}
    form_current = dict(exam_form)
    form_current["xnm"] = "{{s10Xnm}}"
    form_current["xqm"] = "{{s10Xqm}}"
    return {
        "id": "s10FetchTerms",
        "op": "repeat",
        "over": "s10TermList",
        "as": "s10Term",
        "indexAs": "s10Idx",
        "maxIterations": 6,
        "steps": [
            {
                "id": "s10TermGuard",
                "op": "assert",
                "input": "s10Term",
                "matches": "^\\d{4}-\\d{4}-[123]$",
                "onFail": "continue",
                "saveOkAs": "s10TermOk",
                "message": "学期槽位为空，跳过",
            },
            _extract("s10Xnm", "s10Term", "s10Xnm", pattern=r"^(\d{4})"),
            _extract(
                "s10XqmIdx",
                "s10Term",
                "s10XqmIdx",
                pattern=r"^\d{4}-\d{4}-(\d)",
            ),
            {
                "id": "s10Xqm",
                "op": "map_value",
                "input": "s10XqmIdx",
                "values": {"1": "3", "2": "12", "3": "16"},
                "default": "3",
                "saveAs": "s10Xqm",
            },
            {
                "id": "s10FetchExams",
                "op": "request",
                "method": "POST",
                "headers": dict(exam_headers),
                "candidates": [
                    {
                        "url": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE,
                        "headers": candidate_headers,
                        "form": form_current,
                    },
                    {
                        "url": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE,
                        "headers": alt_headers,
                        "form": form_current,
                    },
                ],
                "responseType": "json",
                "saveAs": "s10ExamPage",
                "saveIndexAs": "s10HitIndex",
                "onHttpError": "continue",
            },
            {
                "id": "s10HitGuard",
                "op": "assert",
                "input": "s10HitIndex",
                "matches": "^(0|1)$",
                "onFail": "continue",
                "saveOkAs": "s10HitOk",
                "message": "该学期两个考试模块均未返回数据，跳过该学期",
            },
            {
                "id": "s10MapExams",
                **{
                    key: value
                    for key, value in map_exams.items()
                    if key not in ("id", "input", "saveAs")
                },
                "input": "s10ExamPage",
                "saveAs": "s10Exams",
            },
            {
                "id": "s10ExamsAcc",
                "op": "append_list",
                "inputs": ["s10ExamsAcc", "s10Exams"],
                "saveAs": "s10ExamsAcc",
            },
        ],
    }


def _light_multiterm(document: dict) -> str:
    """S-10：轻量同步的考试抓取改遍历 semester_terms 学期列表。"""
    steps = _steps(document, "syncJwglxtLight")
    _require_absent(steps, ("s10TermList", "s10FetchTerms"), "syncJwglxtLight")
    repeat = _light_repeat_step(steps)
    _insert_before(steps, "fetchExams", _light_term_slots() + [repeat])
    _drop(steps, ("fetchExams", "mapExamsRaw"))
    _insert_after(
        steps,
        "s10FetchTerms",
        [
            {
                "id": "s10ExamsJoin",
                "op": "append_list",
                "inputs": ["s10ExamsAcc"],
                "saveAs": "examsRaw",
            }
        ],
    )
    for step_id in ("setSyncSummary", "copyjwglxtSummaryText"):
        _step(steps, step_id)["value"] = LIGHT_SUMMARY
    return "syncJwglxtLight 考试抓取改 repeat 遍历 6 个学期槽位"


# ---------------------------------------------------------------- S-18


def _exam_candidate_steps(steps: list) -> list:
    form = dict(_step(steps, "fetchExams").get("form") or {})
    form_current = dict(form)
    form_current["xqm"] = "{{termXqm}}"
    form_alt = dict(form)
    form_alt["xqm"] = "{{s18AltXqm}}"
    return [
        {
            "id": "s18HitModule",
            "op": "map_value",
            "input": "s18HitIndex",
            "values": {
                "0": EXAM_PRIMARY_MODULE,
                "1": EXAM_ALT_MODULE,
                "2": EXAM_PRIMARY_MODULE,
                "3": EXAM_ALT_MODULE,
            },
            "default": "",
            "saveAs": "s18HitModule",
        },
        {
            "id": "s18HitTerm",
            "op": "map_value",
            "input": "s18HitIndex",
            "values": {"0": "当前学期", "1": "当前学期", "2": "另一学期", "3": "另一学期"},
            "default": "",
            "saveAs": "s18HitTerm",
        },
        {
            "id": "s18HitProbe",
            "op": "assert",
            "input": "s18HitIndex",
            "matches": "^(0|1|2|3)$",
            "onFail": "continue",
            "saveOkAs": "s18HitOk",
            "message": EXAM_CHAIN_MESSAGE,
        },
    ], form_current, form_alt


def _exam_candidates(document: dict) -> str:
    """S-18：模块号 × 学期组合改严格候选链（4 项，命中即停）。"""
    steps = _steps(document, "syncJwglxtExams")
    _require_absent(steps, ("s18HitIndex", "s18HitProbe"), "syncJwglxtExams")
    extra, form_current, form_alt = _exam_candidate_steps(steps)
    fetch = _step(steps, "fetchExams")
    headers = {
        key: value for key, value in fetch["headers"].items() if key != "Referer"
    }
    fetch.pop("url", None)
    fetch["headers"] = headers
    fetch["candidates"] = [
        {
            "url": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE,
            "headers": {"Referer": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE},
            "form": form_current,
        },
        {
            "url": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE,
            "headers": {"Referer": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE},
            "form": form_current,
        },
        {
            "url": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE,
            "headers": {"Referer": JWGLXT_EXAM_INDEX + EXAM_PRIMARY_MODULE},
            "form": form_alt,
        },
        {
            "url": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE,
            "headers": {"Referer": JWGLXT_EXAM_INDEX + EXAM_ALT_MODULE},
            "form": form_alt,
        },
    ]
    fetch["saveIndexAs"] = "s18HitIndex"
    dropped = _drop(
        steps,
        (
            "s18ModPage",
            "s18ModProbe",
            "s18Module",
            "s18CurProbe",
            "s18ExamPageAlt",
            "s18ExamsAlt",
            "s18AltProbe",
            "s18RankSig",
            "s18Rank",
            "s18ExamRows",
            "s18PickRank",
        ),
    )
    _insert_after(steps, "fetchExams", extra)
    course_filter = _step(steps, "filterExamCourse")
    course_filter["input"] = "examsRaw"
    semester_filter = _step(steps, "filterExamSemester")
    semester_filter["input"] = "exams1"
    _step(steps, "e95RequireExams")["message"] = EXAM_CHAIN_MESSAGE
    return "syncJwglxtExams 考试候选链改 candidates(4)，移除 " + "/".join(dropped)


# ---------------------------------------------------------------- A-13


_SOURCES = {
    "syncJwglxtLight": (
        "s13Jwglxt",
        "probeSession",
        "w78JwglxtCaptcha",
        "captcha_jwglxt",
        "w78JwglxtCaptchaEmit",
    ),
    "syncJwglxtExams": (
        "s13Jwglxt",
        "probeSession",
        "w78JwglxtCaptcha",
        "captcha_jwglxt",
        "e95EmitCaptcha",
    ),
    "syncAexpFull": ("s13Aexp", "aexpCas", "w78AexpCaptcha", "captcha_aexp", "w78AexpCaptchaEmit"),
    "syncMatrixFull": (
        "s13Matrix",
        "matrixCas",
        "w78MatrixCaptcha",
        "captcha_matrix",
        "w78MatrixCaptchaEmit",
    ),
}


def _captcha_probe(document: dict, flow_name: str) -> str:
    prefix, probe_id, flag_prefix, storage_key, emit_id = _SOURCES[flow_name]
    steps = _steps(document, flow_name)
    _require_absent(steps, (prefix + "LoginProbe", prefix + "FlagOr"), flow_name)
    probe = _step(steps, probe_id)
    if probe.get("op") != "request":
        raise SystemExit(f"{flow_name}.{probe_id} 不是 request")
    probe["onHttpError"] = "continue"
    probe["saveBodyAs"] = prefix + "ProbeBody"
    probe["saveStatusAs"] = prefix + "ProbeStatus"
    _insert_after(
        steps,
        probe_id,
        [
            _assert_probe(
                prefix + "LoginProbe",
                prefix + "ProbeBody",
                prefix + "LoginDetected",
                LOGIN_PAGE_PATTERN,
                "未命中登录/验证码页",
            ),
            _assert_probe(
                prefix + "CaptchaProbe",
                prefix + "ProbeBody",
                prefix + "CaptchaProbed",
                CAPTCHA_PAGE_PATTERN,
                "未命中验证码页",
            ),
        ],
    )
    flag_id = flag_prefix + "Flag"
    write_id = flag_prefix + "Write"
    detail_id = flag_prefix + "Detail"
    combined = prefix + "FlagOr"
    _insert_after(
        steps,
        flag_id,
        [
            {
                "id": prefix + "FlagRows",
                "op": "set",
                "value": [
                    {"v": "{{" + flag_id + "}}"},
                    {"v": "{{" + prefix + "CaptchaProbed}}"},
                ],
                "saveAs": prefix + "FlagRows",
            },
            {
                "id": prefix + "FlagHits",
                "op": "filter_list",
                "input": prefix + "FlagRows",
                "field": "v",
                "equals": "true",
                "saveAs": prefix + "FlagHits",
            },
            {
                "id": combined,
                "op": "count_list",
                "input": prefix + "FlagHits",
                "saveNonEmptyAs": combined,
            },
        ],
    )
    _step(steps, write_id)["input"] = combined
    _step(steps, write_id)["key"] = storage_key
    _step(steps, detail_id)["input"] = combined
    _step(steps, emit_id)["input"] = combined
    return f"{flow_name} 登录探测改 onHttpError=continue + saveBodyAs，验证码标志取或"


# ---------------------------------------------------------------- C-46


def _plan_pdf_candidates(document: dict) -> str:
    steps = _steps(document, "loadPlanPdf")
    _require_absent(steps, ("c46Url1", "c46Url2"), "loadPlanPdf")
    _insert_after(
        steps,
        "firstLink",
        [
            _extract(
                "c46Url1Raw",
                "planCandidates",
                "c46Url1Raw",
                path="1.url",
                optional=True,
            ),
            _extract(
                "c46Url2Raw",
                "planCandidates",
                "c46Url2Raw",
                path="2.url",
                optional=True,
            ),
            {
                "id": "c46Url1",
                "op": "fallback_value",
                "input": "c46Url1Raw",
                "fallback": PLAN_PAGE_URL,
                "saveAs": "c46Url1",
            },
            {
                "id": "c46Url2",
                "op": "fallback_value",
                "input": "c46Url2Raw",
                "fallback": PLAN_PAGE_URL,
                "saveAs": "c46Url2",
            },
        ],
    )
    fetch = _step(steps, "bytes")
    fetch.pop("urlVar", None)
    fetch["candidates"] = [
        {"urlVar": "planPdfUrl"},
        {"urlVar": "c46Url1"},
        {"urlVar": "c46Url2"},
    ]
    fetch["saveIndexAs"] = "c46HitIndex"
    return "loadPlanPdf PDF 抓取改 candidates(3)，命中下标写 c46HitIndex"


def apply(document: dict) -> str:
    summaries = [
        _aexp_year_loop(document),
        _light_multiterm(document),
        _exam_candidates(document),
        _captcha_probe(document, "syncJwglxtLight"),
        _captcha_probe(document, "syncJwglxtExams"),
        _captcha_probe(document, "syncAexpFull"),
        _captcha_probe(document, "syncMatrixFull"),
        _plan_pdf_candidates(document),
    ]
    return "；".join(summaries)
