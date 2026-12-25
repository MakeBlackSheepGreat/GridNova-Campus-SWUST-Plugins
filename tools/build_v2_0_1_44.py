#!/usr/bin/env python3
"""派生 0.1.44：培养方案 PDF 真实解析（C-45~C-55）与换号隔离。

- 只读基线版本目录（默认优先 ``0.1.43``，不存在时用 ``0.1.42`` 离线调试），只写 ``0.1.44``；
- 培养方案相关的两条流程（``loadPlanPdf`` / ``loadAcademicPlan``）与 ``plan`` 页面由本脚本
  全量重建，其余页面与流程（含成绩 UI）原样继承基线；
- 不改历史版本目录、不改 ``catalog.json``、不生成签名制品。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_44.py            # 自动选基线
    python third_party/swust_plugins_repo/tools/build_v2_0_1_44.py --from 0.1.43
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DST_VERSION = "0.1.44"
AUTO_SOURCE_ORDER = ("0.1.43", "0.1.42")

PLAN_PAGE_URL = (
    "https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html"
    "?echarts=1&gnmkdm=N105515&layout=default"
)

PROFILE_URL = (
    "https://jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801"
)
PROFILE_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)

LOGIN_REQUIRED = "未登录教务，请先完成统一身份认证"
MAJOR_MISSING = "未获取到学籍专业，请重新全量同步"
GRADE_MISSING = "年级未同步"
VERSION_MISSING = "版本未标注"
NO_CANDIDATE = "教务页面未提供可识别的培养方案 PDF 链接"
TOO_MANY_PAGES = "培养方案页数过多，无法自动识别个人方案"
MAJOR_MISMATCH = "无法确认 PDF 与当前专业匹配"
NO_COURSE_TABLE = "未识别到 PDF 中的课程表，请核对教务原文"
HEAD_SOURCE = "教务系统培养方案 PDF"
HEAD_NOTE = "仅列出成功识别的课程，完整要求以教务原文为准。"

SEMESTER_LABELS = {str(index): f"第{index}学期" for index in range(1, 13)}
SEMESTER_ORDER = [SEMESTER_LABELS[str(index)] for index in range(1, 13)] + [
    "未标学期",
]
YEAR_LABELS = {str(index): f"第{index}学年" for index in range(1, 6)}
YEAR_ORDER = [YEAR_LABELS[str(index)] for index in range(1, 6)] + ["未标学年"]

# 课程号 → 课程名（含汉字、≤65）→ 学分 → 总学时 → 理论 → 实践 → 学期 → 可选学位标记。
# 中文约束与长度约束必须写在正则里：运算符只做匹配，不做语义过滤。
RECORD_PATTERN = (
    r"(?<code>\b[A-Z]{2,4}\d{5,7}\b)"
    r"(?<name>(?=[^\n]{0,64}[\u4e00-\u9fff])[^\n]{0,64}?)"
    r"(?<credit>[0-9]{1,2}(?:\.[0-9]{1,2})?)\s+"
    r"(?<hours>[0-9]{1,3})\s+"
    r"(?<theory>[0-9]{1,3})\s+"
    r"(?<practice>[0-9]{1,3})\s+"
    r"(?<semester>1[0-2]|[1-9])"
    r"(?:[ \t]*(?<degree>★|√|是))?[ \t]*(?:\n|$)"
)

PLAN_RECORD_FIELDS = {
    "courseCode": {"path": "code", "type": "string", "default": ""},
    "courseName": {"path": "name", "type": "string", "default": ""},
    "credit": {"path": "credit", "type": "double", "default": None},
    "hours": {"path": "hours", "type": "int", "default": None},
    "semester": {"path": "semester", "type": "int", "default": None},
    "semesterLabel": {
        "path": "semester",
        "regex": r"([0-9]{1,2})",
        "group": 1,
        "type": "string",
        "map": SEMESTER_LABELS,
        "default": "未标学期",
    },
    "isDegree": {"path": "isDegree", "type": "bool", "default": False},
    "page": {"path": "_item", "type": "int", "default": 0},
}

MAJOR_FILTER = {
    "major": "{{planMajorText}}",
    "majorSuffix": "专业",
    "planKeywords": ["培养方案", "培养计划"],
    "notMajorTokens": ["本科", "全日制", "全校", "各专业", "下载", "查看", "附件"],
    "orgSuffixes": ["学院", "学部", "系", "中心"],
    "stripSuffixes": [
        "培养方案",
        "培养计划",
        "专业",
        "年级",
        "级",
        "版",
        "下载",
        "查看",
        "附件",
    ],
    "stripPrefixes": ["查看", "点击", "下载", "全校", "各专业", "附件"],
}

# 学籍身份字段：专业、年级只从「当前会话」取。
# 缓存只有在写入时记下的账号（打码手机号，宿主每步都提供）与当前账号一致时才算数，
# 因此换号后旧专业/年级不会被当成当前会话的学籍。
PROFILE_FIELDS = {
    "major": {
        "selectors": ["#zymc", "#zy_id", "input[name=\"zymc\"]", "input[name=\"zy_id\"]"],
        "attributes": ["value"],
        "textFallback": True,
        "optional": True,
        "default": "",
    },
    "grade": {
        "selectors": ["#nj", "#dqxnd", "input[name=\"nj\"]", "input[name=\"dqxnd\"]"],
        "attributes": ["value"],
        "textFallback": True,
        "optional": True,
        "default": "",
    },
}

EMPTY_IDENTITY_ROW = {"major": "", "grade": "", "account": ""}


def resolve_source(explicit: str | None) -> Path:
    if explicit:
        source = VERSIONS / explicit
        if not source.is_dir():
            raise SystemExit(f"基线目录不存在：{source}")
        return source
    for version in AUTO_SOURCE_ORDER:
        candidate = VERSIONS / version
        if candidate.is_dir():
            return candidate
    raise SystemExit(f"缺少基线目录：{AUTO_SOURCE_ORDER}")


def load(source: Path, name: str) -> dict:
    return json.loads((source / name).read_text(encoding="utf-8"))


def dump(document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (VERSIONS / DST_VERSION / name).write_text(
        text,
        encoding="utf-8",
        newline="\n",
    )


def insert_after(steps: list[dict], step_id: str, new_steps: list[dict]) -> None:
    known = {step["id"] for step in steps}
    for step in new_steps:
        if step["id"] in known:
            raise SystemExit(f"步骤 id 重复：{step['id']}")
    for index, step in enumerate(steps):
        if step["id"] == step_id:
            steps[index + 1 : index + 1] = new_steps
            return
    raise SystemExit(f"基线流程缺少步骤 {step_id}")


def ensure_guard(steps: list[dict], step_id: str, guard: dict) -> None:
    """幂等插入登录前置：基线已有时保持基线版本。"""
    if any(step["id"] == step_id for step in steps):
        return
    steps.insert(0, guard)


def login_guard() -> dict:
    return {
        "id": "requireLogin",
        "op": "assert",
        "input": "authenticated",
        "equals": "1",
        "message": LOGIN_REQUIRED,
    }


def plan_pdf_steps() -> list[dict]:
    return [
        {
            "id": "requireLogin",
            "op": "assert",
            "input": "authenticated",
            "equals": "1",
            "message": LOGIN_REQUIRED,
        },
        {
            # 学籍身份只取当前会话：直接问学籍页。
            # 打码手机号可能为空或与他人相同，不能当账号唯一标识，
            # 因此这里既不落盘也不读取任何缓存学籍值。
            "id": "profile",
            "op": "request",
            "method": "GET",
            "url": PROFILE_URL,
            "headers": {"User-Agent": PROFILE_UA},
            "responseType": "html",
            "saveAs": "planProfileHtml",
            "saveUrlAs": "planProfileUrl",
        },
        {
            "id": "profileRows",
            "op": "parse_html_records",
            "input": "planProfileHtml",
            "allowEmpty": True,
            "saveAs": "planProfileRows",
            "fields": PROFILE_FIELDS,
        },
        {
            "id": "liveRows",
            "op": "filter_list",
            "input": "planProfileRows",
            "field": "major",
            "notEmpty": True,
            "saveAs": "planLiveIdentity",
        },
        {
            "id": "sentinel",
            "op": "set",
            "value": [EMPTY_IDENTITY_ROW],
            "saveAs": "planSentinelRow",
        },
        {
            "id": "identity",
            "op": "append_list",
            "inputs": ["planLiveIdentity", "planSentinelRow"],
            "saveAs": "planIdentityRows",
        },
        {
            "id": "identityMajor",
            "op": "extract",
            "input": "planIdentityRows",
            "format": "json",
            "path": "0.major",
            "saveAs": "planMajorText",
        },
        {
            "id": "identityGrade",
            "op": "extract",
            "input": "planIdentityRows",
            "format": "json",
            "path": "0.grade",
            "saveAs": "planGradeTextRaw",
        },
        {
            "id": "gradeText",
            "op": "default_var",
            "input": "planGradeTextRaw",
            "default": GRADE_MISSING,
            "saveAs": "planGradeLabel",
        },
        {
            "id": "majorGuard",
            "op": "assert",
            "input": "planMajorText",
            "empty": False,
            "message": MAJOR_MISSING,
        },
        {
            "id": "page",
            "op": "request",
            "method": "GET",
            "url": PLAN_PAGE_URL,
            "responseType": "html",
            "saveAs": "planPage",
        },
        {
            # 首选层：同一套校本词表 + 专业过滤，命中当前专业的候选排到最前，
            # 避免页面上同时挂着多个专业方案时取到别人的。
            "id": "linksPreferred",
            "op": "extract_links",
            "input": "planPage",
            "baseUrl": PLAN_PAGE_URL,
            "sources": [
                "a",
                "area",
                "iframe",
                "frame",
                "embed",
                "object",
                "objectParam",
            ],
            "labelFields": ["text", "title", "ariaLabel", "alt", "download"],
            "matchAny": ["培养方案", "培养计划", "curriculum"],
            "excludeTextAny": [
                "通知",
                "公告",
                "新闻",
                "成绩",
                "课表",
                "考试",
                "名单",
                "公示",
                "安排",
            ],
            "pdfSignal": "requireOrDownload",
            "unwrapQueryParam": "file",
            "downloadMarkers": [
                "getfile",
                "filedown",
                "downfile",
                "xiazai",
                "attach",
            ],
            "excludeExtensions": ["csv", "txt"],
            "majorFilter": MAJOR_FILTER,
            "max": 4,
            "saveAs": "planPreferredLinks",
        },
        {
            # 兜底层：同一套词表但不做专业过滤。教务附件的标签经常不带专业名，
            # 只靠专业过滤会把候选全砍掉，因此这里保留通用发现能力。
            "id": "linksAttachment",
            "op": "extract_links",
            "input": "planPage",
            "baseUrl": PLAN_PAGE_URL,
            "sources": [
                "a",
                "area",
                "iframe",
                "frame",
                "embed",
                "object",
                "objectParam",
            ],
            "labelFields": ["text", "title", "ariaLabel", "alt", "download"],
            "matchAny": ["培养方案", "培养计划", "curriculum"],
            "excludeTextAny": [
                "通知",
                "公告",
                "新闻",
                "成绩",
                "课表",
                "考试",
                "名单",
                "公示",
                "安排",
            ],
            "pdfSignal": "requireOrDownload",
            "unwrapQueryParam": "file",
            "downloadMarkers": [
                "getfile",
                "filedown",
                "downfile",
                "xiazai",
                "attach",
            ],
            "excludeExtensions": ["csv", "txt"],
            "max": 4,
            "saveAs": "planAttachmentLinks",
        },
        {
            "id": "linksDetail",
            "op": "extract_links",
            "input": "planPage",
            "baseUrl": PLAN_PAGE_URL,
            "sources": ["a", "area", "iframe", "object"],
            "labelFields": ["text", "title", "ariaLabel", "alt"],
            "matchAny": ["培养方案", "培养计划"],
            "excludeTextAny": ["通知", "公告", "新闻", "成绩", "课表"],
            "pdfSignal": "exclude",
            "labelPattern": (
                "^(?:查看|我的|个人|专业|学生|本科|人才)*"
                "(?:培养方案|培养计划)(?:查看|查询|详情|预览)?$"
            ),
            "max": 2,
            "saveAs": "planDetailLinks",
        },
        {
            "id": "countPreferred",
            "op": "count_list",
            "input": "planPreferredLinks",
            "saveAs": "planPreferredCount",
        },
        {
            "id": "candidates",
            "op": "append_list",
            "inputs": [
                "planPreferredLinks",
                "planAttachmentLinks",
                "planDetailLinks",
            ],
            "uniqueBy": "url",
            "saveAs": "planCandidates",
        },
        {
            "id": "linksGuard",
            "op": "assert",
            "input": "planCandidates",
            "empty": False,
            "message": NO_CANDIDATE,
        },
        {
            "id": "firstLink",
            "op": "extract",
            "input": "planCandidates",
            "format": "json",
            "path": "0.url",
            "saveAs": "planPdfUrl",
        },
        {
            "id": "bytes",
            "op": "request",
            "method": "GET",
            "urlVar": "planPdfUrl",
            "headers": {"Accept": "application/pdf"},
            "responseType": "base64",
            "saveAs": "planPdfBase64",
            "saveStatusAs": "planPdfStatus",
        },
        {
            "id": "text",
            "op": "pdf_text",
            "input": "planPdfBase64",
            "maxPages": 150,
            "maxChars": 400000,
            "saveAs": "planPdfResult",
        },
        {
            "id": "count",
            "op": "extract",
            "input": "planPdfResult",
            "format": "json",
            "path": "pageCount",
            "saveAs": "planPdfPageCount",
        },
        {
            "id": "pageLimit",
            "op": "set",
            "value": 150,
            "saveAs": "planPageLimit",
        },
        {
            "id": "pageGuard",
            "op": "assert",
            "input": "planPdfPageCount",
            "lteVar": "planPageLimit",
            "message": TOO_MANY_PAGES,
        },
        {
            "id": "body",
            "op": "extract",
            "input": "planPdfResult",
            "format": "json",
            "path": "text",
            "saveAs": "planPdfText",
        },
        {
            # 分页文本交给 match_records 逐页匹配：页级「学位课」门控靠这个形状。
            "id": "pages",
            "op": "extract",
            "input": "planPdfResult",
            "format": "json",
            "path": "pages",
            "saveAs": "planPdfPages",
        },
        {
            "id": "planGuard",
            "op": "assert",
            "input": "planPdfText",
            "matches": r"培\s*养\s*(?:方\s*案|计\s*划)",
            "message": MAJOR_MISMATCH,
        },
        {
            "id": "records",
            "op": "match_records",
            "input": "planPdfPages",
            "itemPath": "text",
            "pattern": RECORD_PATTERN,
            "where": [
                {
                    "groupSum": {
                        "target": "hours",
                        "parts": ["theory", "practice"],
                    },
                },
                {"groupNotEmpty": "name"},
            ],
            "flags": {
                "isDegree": {
                    "all": [
                        {"itemMatches": "学位课"},
                        {"groupNotEmpty": "degree"},
                    ],
                },
            },
            "dedupeBy": ["code", "semester", "name"],
            "max": 400,
            "allowEmpty": True,
            "saveAs": "planPdfRecords",
        },
        {
            "id": "normalize",
            "op": "map_records",
            "input": "planPdfRecords",
            "saveAs": "planPdfCourses",
            "skipNonMapItems": True,
            "fields": PLAN_RECORD_FIELDS,
        },
        {
            "id": "courseGuard",
            "op": "assert",
            "input": "planPdfCourses",
            "empty": False,
            "message": NO_COURSE_TABLE,
        },
        {
            "id": "degreeList",
            "op": "filter_list",
            "input": "planPdfCourses",
            "field": "isDegree",
            "equals": True,
            "saveAs": "planDegreeCourses",
        },
        {
            "id": "countCourses",
            "op": "count_list",
            "input": "planPdfCourses",
            "saveAs": "planPdfCourseCount",
        },
        {
            "id": "countDegree",
            "op": "count_list",
            "input": "planDegreeCourses",
            "saveAs": "planDegreeCount",
        },
        {
            "id": "sumCredits",
            "op": "credit_summary",
            "input": "planPdfCourses",
            "saveRequiredTotalAs": "planPdfTotalCredits",
            "saveRequiredTotalTextAs": "planPdfTotalCreditsText",
        },
        {
            "id": "chars",
            "op": "extract",
            "input": "planPdfResult",
            "format": "json",
            "path": "chars",
            "saveAs": "planPdfChars",
        },
        {
            "id": "truncated",
            "op": "extract",
            "input": "planPdfResult",
            "format": "json",
            "path": "truncated",
            "saveAs": "planPdfTruncated",
        },
        {
            # 方案版本是可缺字段：optional 未命中写默认值，不再中断整条链路。
            "id": "version",
            "op": "extract",
            "input": "planPdfText",
            "format": "regex",
            "pattern": r"(20\d{2})\s*版",
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "planPdfVersionRaw",
        },
        {
            "id": "versionLabel",
            "op": "default_var",
            "input": "planPdfVersionRaw",
            "default": VERSION_MISSING,
            "saveAs": "planPdfVersion",
        },
        {
            "id": "cards",
            "op": "set",
            "value": [
                {
                    "pdfUrl": "{{planPdfUrl}}",
                    "pages": "{{planPdfPageCount}}",
                    "chars": "{{planPdfChars}}",
                    "version": "{{planPdfVersion}}",
                    "courses": "{{planPdfCourseCount}}",
                    "degreeCourses": "{{planDegreeCount}}",
                }
            ],
            "saveAs": "planPdfCards",
        },
        {
            "id": "headSource",
            "op": "set",
            "value": HEAD_SOURCE,
            "saveAs": "planHeadSourceText",
        },
        {
            "id": "headNote",
            "op": "set",
            "value": HEAD_NOTE,
            "saveAs": "planHeadNoteText",
        },
        {
            "id": "emitHeadMajor",
            "op": "emit",
            "input": "planMajorText",
            "saveAs": "planHeadMajor",
        },
        {
            "id": "emitHeadGrade",
            "op": "emit",
            "input": "planGradeLabel",
            "saveAs": "planHeadGrade",
        },
        {
            "id": "emitHeadSource",
            "op": "emit",
            "input": "planHeadSourceText",
            "saveAs": "planHeadSource",
        },
        {
            "id": "emitHeadNote",
            "op": "emit",
            "input": "planHeadNoteText",
            "saveAs": "planHeadNote",
        },
        {
            "id": "emitVersion",
            "op": "emit",
            "input": "planPdfVersion",
            "saveAs": "planPdfVersionLabel",
        },
        {
            "id": "emitCourses",
            "op": "emit",
            "input": "planPdfCourses",
            "saveAs": "planPdfCourses",
        },
        {
            "id": "emitDegree",
            "op": "emit",
            "input": "planDegreeCourses",
            "saveAs": "planDegreeCourses",
        },
        {
            "id": "emitPreferredCount",
            "op": "emit",
            "input": "planPreferredCount",
            "saveAs": "planPreferredCount",
        },
        {
            "id": "emitCourseCount",
            "op": "emit",
            "input": "planPdfCourseCount",
            "saveAs": "planPdfCourseCount",
        },
        {
            "id": "emitDegreeCount",
            "op": "emit",
            "input": "planDegreeCount",
            "saveAs": "planDegreeCount",
        },
        {
            "id": "emitTotal",
            "op": "emit",
            "input": "planPdfTotalCredits",
            "saveAs": "planPdfTotalCredits",
        },
        {
            "id": "emitTotalText",
            "op": "emit",
            "input": "planPdfTotalCreditsText",
            "saveAs": "planPdfTotalCreditsText",
        },
        {
            "id": "outLink",
            "op": "emit",
            "input": "planPdfUrl",
            "saveAs": "planPdfLink",
        },
        {
            "id": "outText",
            "op": "emit",
            "input": "planPdfText",
            "saveAs": "planPdfText",
        },
        {
            "id": "outCount",
            "op": "emit",
            "input": "planPdfPageCount",
            "saveAs": "planPdfPageCount",
        },
        {
            "id": "outChars",
            "op": "emit",
            "input": "planPdfChars",
            "saveAs": "planPdfChars",
        },
        {
            "id": "outTruncated",
            "op": "emit",
            "input": "planPdfTruncated",
            "saveAs": "planPdfTruncated",
        },
        {
            "id": "outCards",
            "op": "emit",
            "input": "planPdfCards",
            "saveAs": "planPdfCards",
        },
    ]


def identity_steps(prefix: str) -> list[dict]:
    """当前会话学籍身份：只取学籍页返回值，不读任何缓存、不落盘。

    打码手机号可能为空或重复，不能当账号唯一标识；没有可信身份时，
    宁可用当前会话的实时值或直接失败，也不复用别人的缓存。
    """
    return [
        {
            "id": f"{prefix}Profile",
            "op": "request",
            "method": "GET",
            "url": PROFILE_URL,
            "headers": {"User-Agent": PROFILE_UA},
            "responseType": "html",
            "saveAs": f"{prefix}ProfileHtml",
            "saveUrlAs": f"{prefix}ProfileUrl",
        },
        {
            "id": f"{prefix}ProfileRows",
            "op": "parse_html_records",
            "input": f"{prefix}ProfileHtml",
            "allowEmpty": True,
            "saveAs": f"{prefix}ProfileRows",
            "fields": PROFILE_FIELDS,
        },
        {
            "id": f"{prefix}LiveRows",
            "op": "filter_list",
            "input": f"{prefix}ProfileRows",
            "field": "major",
            "notEmpty": True,
            "saveAs": f"{prefix}LiveIdentity",
        },
        {
            "id": f"{prefix}Sentinel",
            "op": "set",
            "value": [EMPTY_IDENTITY_ROW],
            "saveAs": f"{prefix}SentinelRow",
        },
        {
            "id": f"{prefix}Identity",
            "op": "append_list",
            "inputs": [f"{prefix}LiveIdentity", f"{prefix}SentinelRow"],
            "saveAs": f"{prefix}IdentityRows",
        },
        {
            "id": f"{prefix}Major",
            "op": "extract",
            "input": f"{prefix}IdentityRows",
            "format": "json",
            "path": "0.major",
            "saveAs": "planIdentityMajor",
        },
        {
            "id": f"{prefix}Grade",
            "op": "extract",
            "input": f"{prefix}IdentityRows",
            "format": "json",
            "path": "0.grade",
            "saveAs": "planIdentityGrade",
        },
    ]


def patch_flows(document: dict) -> None:
    flows = document["flows"]
    flows["loadPlanPdf"] = {"id": "loadPlanPdf", "steps": plan_pdf_steps()}

    academic = flows["loadAcademicPlan"]["steps"]
    ensure_guard(academic, "requireLogin", login_guard())
    replace_identity(academic)

    login = flows["loginWithSms"]["steps"]
    if not any(step["id"] == "clearPlanMajorOnLogin" for step in login):
        insert_after(
            login,
            "activateSession",
            [
                {
                    "id": "clearPlanMajorOnLogin",
                    "op": "storage_remove",
                    "key": "plan_major",
                },
                {
                    "id": "clearPlanGradeOnLogin",
                    "op": "storage_remove",
                    "key": "plan_grade",
                },
            ],
        )

    sync = flows["syncJwglxtFull"]["steps"]
    drop_ids = {
        "extractPlanMajor",
        "savePlanMajor",
        "extractPlanGrade",
        "savePlanGrade",
        "syncAccountText",
        "savePlanAccount",
    }
    sync[:] = [step for step in sync if step["id"] not in drop_ids]

    sign_out = flows["signOut"]["steps"]
    ids = {step["id"] for step in sign_out}
    for step_id, key in (
        ("clearPlanMajor", "plan_major"),
        ("clearPlanGrade", "plan_grade"),
    ):
        if step_id in ids:
            continue
        insert_after(
            sign_out,
            "clearHostSession" if step_id == "clearPlanMajor" else "clearPlanGrade",
            [{"id": step_id, "op": "storage_remove", "key": key}],
        )


def replace_identity(steps: list[dict]) -> None:
    """把基线的学籍缓存读取块换成「只取当前会话」的身份块。"""
    keep = {"readPlanMajor", "majorLabel", "readPlanGrade", "gradeLabel"}
    stale_ids = keep | {
        "readPlanAccount",
        "storedRow",
        "currentStored",
        "sentinel",
        "identity",
        "identityMajor",
        "identityGrade",
        "academicProfile",
        "academicProfileRows",
        "academicLiveRows",
        "academicLiveBound",
        "academicStoredRow",
        "academicCurrentStored",
        "academicSentinel",
        "academicIdentity",
        "academicMajor",
        "academicGrade",
    }
    start = next(
        (index for index, step in enumerate(steps) if step["id"] == "readPlanMajor"),
        None,
    )
    if start is None:
        return
    end = start
    while end < len(steps) and steps[end]["id"] in stale_ids:
        end += 1
    steps[start:end] = [
        *identity_steps("academic"),
        {
            "id": "majorLabel",
            "op": "default_var",
            "input": "planIdentityMajor",
            "default": "专业未同步",
            "saveAs": "planMajorLabel",
        },
        {
            "id": "gradeLabel",
            "op": "default_var",
            "input": "planIdentityGrade",
            "default": GRADE_MISSING,
            "saveAs": "planGradeLabel",
        },
    ]


def plan_page() -> dict:
    return {
        "title": "培养方案",
        "actions": {
            "refreshPlan": "loadAcademicPlan",
            "refreshPlanPdf": "loadPlanPdf",
        },
        "routes": {"back": "jwPortal"},
        "background": "warm",
        "onLoad": "refreshPlan",
        "titleSize": 19,
        "root": {
            "type": "column",
            "gap": 12,
            "children": [
                {
                    "type": "panel",
                    "tone": "warm",
                    "padding": 16,
                    "gap": 8,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "培养方案",
                            "style": "title",
                            "color": "warm",
                        },
                        {
                            "type": "styledText",
                            "value": "{{planHeadMajor}}",
                            "style": "headline",
                            "color": "warm",
                        },
                        {
                            "type": "styledText",
                            "value": "{{planHeadGrade}} · {{planPdfVersionLabel}}",
                            "style": "caption",
                            "color": "warm",
                        },
                        {
                            "type": "row",
                            "children": [
                                {
                                    "type": "metric",
                                    "label": "课程记录",
                                    "value": "{{planPdfCourseCount}} 门",
                                    "tone": "warm",
                                },
                                {
                                    "type": "metric",
                                    "label": "学位课",
                                    "value": "{{planDegreeCount}} 门",
                                    "tone": "warm",
                                },
                                {
                                    "type": "metric",
                                    "label": "总学分",
                                    "value": "{{planPdfTotalCreditsText}}",
                                    "tone": "warm",
                                },
                            ],
                        },
                        {
                            "type": "styledText",
                            "value": "{{planHeadSource}} · {{planHeadNote}}",
                            "style": "caption",
                            "color": "warm",
                        },
                    ],
                },
                {
                    "type": "row",
                    "gap": 8,
                    "children": [
                        {
                            "type": "button",
                            "label": "读取培养方案 PDF",
                            "action": "refreshPlanPdf",
                            "tone": "accent",
                        },
                        {
                            "type": "button",
                            "label": "读取教务课程表",
                            "action": "refreshPlan",
                            "tone": "surface",
                        },
                    ],
                },
                {
                    "type": "collection",
                    "id": "planPdfCardList",
                    "bind": "planPdfCards",
                    "hideWhenEmpty": True,
                    "titleField": "pdfUrl",
                    "emptyText": "尚未读取培养方案 PDF",
                    "item": {
                        "type": "panel",
                        "tone": "card",
                        "radius": 12,
                        "padding": 12,
                        "gap": 6,
                        "children": [
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 8,
                                "children": [
                                    {
                                        "type": "icon",
                                        "name": "description",
                                        "size": 16,
                                        "tone": "accent",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "培养方案 PDF 已解析",
                                        "style": "subtitle",
                                    },
                                ],
                            },
                            {
                                "type": "styledText",
                                "value": "共 {{pages}} 页 · 文本 {{chars}} 字 · 版本 {{version}}",
                                "style": "caption",
                                "color": "muted",
                            },
                            {
                                "type": "styledText",
                                "value": "识别课程 {{courses}} 门 · 学位课 {{degreeCourses}} 门",
                                "style": "caption",
                                "color": "muted",
                            },
                            {
                                "type": "link",
                                "label": "打开培养方案 PDF",
                                "url": {"field": "pdfUrl"},
                                "target": "builtIn",
                                "icon": "openInNew",
                            },
                        ],
                    },
                },
                {
                    "type": "when",
                    "var": "planPreferredCount",
                    "varEquals": 0,
                    "children": [
                        {
                            "type": "tag",
                            "label": "附件未按专业匹配，请核对原文",
                            "tone": "warning",
                        },
                    ],
                },
                {
                    "type": "groupedCollection",
                    "id": "planPdfSemesters",
                    "bind": "planPdfCourses",
                    "dimensions": [
                        {
                            "label": "学期",
                            "field": "semesterLabel",
                            "order": SEMESTER_ORDER,
                            "tones": {"未标学期": "warning"},
                        }
                    ],
                    "defaultDimension": 0,
                    "initialExpanded": ["第1学期", "第2学期"],
                    "countTemplate": "{{count}} 门",
                    "sumField": "credit",
                    "sumTemplate": "{{sum}} 学分",
                    "emptyText": "尚未解析培养方案 PDF 课程表",
                    "filterAllLabel": "全部学期",
                    "item": {
                        "type": "panel",
                        "tone": "surface",
                        "padding": 12,
                        "gap": 4,
                        "children": [
                            {
                                "type": "styledText",
                                "value": "{{courseName}}",
                                "style": "subtitle",
                            },
                            {
                                "type": "styledText",
                                "value": "{{courseCode}} · {{credit}} 学分 · {{hours}} 学时",
                                "style": "caption",
                            },
                        ],
                    },
                },
                {
                    "type": "collection",
                    "id": "planDegreeList",
                    "bind": "planDegreeCourses",
                    "hideWhenEmpty": True,
                    "titleField": "courseName",
                    "searchHint": "搜索学位课",
                    "searchFields": ["courseName", "courseCode"],
                    "emptyText": "方案原文没有标注学位课",
                    "item": {
                        "type": "panel",
                        "tone": "surface",
                        "padding": 12,
                        "gap": 4,
                        "children": [
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 8,
                                "children": [
                                    {
                                        "type": "tag",
                                        "label": "学位课",
                                        "tone": "accent",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{courseName}}",
                                        "style": "subtitle",
                                    },
                                ],
                            },
                            {
                                "type": "styledText",
                                "value": "{{courseCode}} · {{semesterLabel}} · {{credit}} 学分 · {{hours}} 学时",
                                "style": "caption",
                            },
                        ],
                    },
                },
                {
                    "type": "collapsible",
                    "title": "教务课程表（学年口径）",
                    "subtitle": "教务页面没有学期列，按建议修读学年分组",
                    "initiallyExpanded": False,
                    "children": [
                        {
                            "type": "groupedCollection",
                            "id": "planSemesterGroups",
                            "bind": "planCourses",
                            "dimensions": [
                                {
                                    "label": "学年",
                                    "field": "studyYearLabel",
                                    "order": YEAR_ORDER,
                                    "tones": {"未标学年": "warning"},
                                }
                            ],
                            "defaultDimension": 0,
                            "initialExpanded": ["第1学年"],
                            "countTemplate": "{{count}} 门",
                            "sumField": "credit",
                            "sumTemplate": "{{sum}} 学分",
                            "emptyText": "尚未读取教务课程表",
                            "filterAllLabel": "全部学年",
                            "item": {
                                "type": "panel",
                                "tone": "surface",
                                "padding": 12,
                                "gap": 4,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "{{courseName}}",
                                        "style": "subtitle",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{courseCode}} · {{courseType}} · {{credit}} 学分 · {{hours}} 学时",
                                        "style": "caption",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "{{studyStatus}} · {{category}}",
                                        "style": "caption",
                                    },
                                ],
                            },
                        },
                        {
                            "type": "collection",
                            "id": "planIncompleteList",
                            "bind": "planCoursesIncomplete",
                            "hideWhenEmpty": True,
                            "titleField": "courseName",
                            "emptyText": "没有缺少学分字段的课程",
                            "item": {
                                "type": "styledText",
                                "value": "{{courseName}} · {{courseCode}}（教务原文没有学分，未计入总学分）",
                                "style": "caption",
                            },
                        },
                    ],
                },
                {
                    "type": "styledText",
                    "value": "课程与学位课标记来自培养方案 PDF 原文；教务课程表只作学年口径校对。"
                    "未登录教务时本页不沿用缓存的专业与年级。",
                    "style": "caption",
                    "color": "muted",
                },
            ],
        },
    }


def patch_views(document: dict) -> None:
    pages = document["pages"]
    pages["plan"] = plan_page()
    portal = pages["jwPortal"]
    portal.setdefault("routes", {})["openPlan"] = "plan"
    children = portal["root"]["children"]
    if not any(
        isinstance(node, dict) and node.get("action") == "openPlan"
        for node in children
    ):
        for index, node in enumerate(children):
            if isinstance(node, dict) and node.get("action") == "loadPlan":
                children.insert(
                    index + 1,
                    {
                        "type": "button",
                        "label": "打开培养方案页",
                        "action": "openPlan",
                        "tone": "surface",
                    },
                )
                break
        else:
            children.append(
                {
                    "type": "button",
                    "label": "打开培养方案页",
                    "action": "openPlan",
                    "tone": "surface",
                }
            )


def patch_manifest(document: dict, source_version: str) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.2.0 <2.0.0"
    document["description"] = (
        "0.1.44 把培养方案 PDF 文本解析成按学期课程记录：链接发现（多来源、预览页解包、"
        "专业过滤）、学位课标记、方案版本与总学分，并在未登录时不沿用缓存学籍。"
        "需要宿主协议 1.2.0。"
    )
    # 只替换本版本重建的培养方案条目，其余（含「新版教务原生查询」等）原样继承。
    stale = ("培养方案 PDF", "培养方案页", "培养方案课程按", "plan_grade")
    features = [
        feature
        for feature in document["features"]
        if not any(token in feature for token in stale)
    ]
    for feature in (
        "培养方案 PDF 课程表逐行解析（课程号/学分/学时/学期/学位课标记）",
        "培养方案附件发现：多来源链接、预览页解包与专业过滤",
        "培养方案按学期分组、学位课单列与总学分统计",
        "未登录不沿用缓存学籍；退出与新登录清理 plan_major/plan_grade",
    ):
        features.append(feature)
    if len(features) > 20:
        raise SystemExit(f"manifest features 超过 20 项：{len(features)}")
    document["features"] = features
    document["description"] = (
        f"{document['description']}（基线 {source_version}）"
    )[:200]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--from", dest="source", default=None)
    args = parser.parse_args()

    source = resolve_source(args.source)
    source_version = source.name
    target = VERSIONS / DST_VERSION
    # 只重写三份 JSON；README.md 是手写文档，不属于派生产物。
    target.mkdir(parents=True, exist_ok=True)
    for name in ("manifest.json", "flows.json", "views.json"):
        stale = target / name
        if stale.exists():
            stale.unlink()

    manifest = load(source, "manifest.json")
    patch_manifest(manifest, source_version)
    dump(manifest, "manifest.json")

    flows = load(source, "flows.json")
    patch_flows(flows)
    dump(flows, "flows.json")

    views = load(source, "views.json")
    patch_views(views)
    dump(views, "views.json")

    print(f"source={source_version} -> {DST_VERSION}")


if __name__ == "__main__":
    main()
