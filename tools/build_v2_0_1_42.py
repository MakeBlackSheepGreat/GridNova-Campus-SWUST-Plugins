#!/usr/bin/env python3
"""从不可变的 0.1.41 派生 0.1.42：培养方案课程按学期整理与展示。

- 只读 ``plugins-v2/cn.swust.campus-v2/0.1.41``，只写 ``0.1.42``；
- 不改 ``0.1.41`` 及更早版本目录、不改 ``catalog.json``、不生成签名制品；
- 重复执行结果一致（派生目录整体重写）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_42.py
"""

from __future__ import annotations

import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
SRC = VERSIONS / "0.1.41"
DST = VERSIONS / "0.1.42"

# 教务课程表列名是「建议修读学年」（1..5），不是学期；学期粒度只有培养方案 PDF 才有。
YEAR_LABELS = {str(index): f"第{index}学年" for index in range(1, 6)}
YEAR_ORDER = [YEAR_LABELS[str(index)] for index in range(1, 6)] + ["未标学年"]

# 教务学业情况页三张课程表（必修/限选/其他）共用同一套表头。
# 只声明展示需要的列，缺列按 optional 处理，不让整页因为少一列解析失败。
PLAN_TABLE_COLUMNS = {
    "courseCode": {"aliases": ["课程号", "课程代码"], "optional": False},
    "courseName": {"aliases": ["课程名称", "课程名"], "optional": False},
    "credit": {"aliases": ["学分"], "optional": True},
    "hours": {"aliases": ["学时"], "optional": True},
    "courseType": {"aliases": ["课程性质"], "optional": True},
    "category": {"aliases": ["课程类别"], "optional": True},
    "studyStatus": {"aliases": ["修读状态"], "optional": True},
    "suggestedYear": {
        "aliases": ["建议修读学年", "建议修读学期"],
        "optional": True,
    },
}


def load(name: str) -> dict:
    return json.loads((SRC / name).read_text(encoding="utf-8"))


def dump(document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (DST / name).write_text(text, encoding="utf-8", newline="\n")


def flow(document: dict, name: str) -> dict:
    return document["flows"][name]


def index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step["id"] == step_id:
            return index
    raise SystemExit(f"0.1.41 缺少步骤 {step_id}")


def insert_after(steps: list[dict], step_id: str, new_steps: list[dict]) -> None:
    position = index_of(steps, step_id) + 1
    known = {step["id"] for step in steps}
    for step in new_steps:
        if step["id"] in known:
            raise SystemExit(f"步骤 id 重复：{step['id']}")
    steps[position:position] = new_steps


def patch_manifest(document: dict) -> None:
    document["version"] = "0.1.42"
    document["description"] = (
        "0.1.42 在 0.1.41 基础上新增培养方案页：专业/年级头卡、课程记录与总学分统计、"
        "按学期分组课程、缺学分兜底，并在全量同步保存年级。学位课标记与方案版本需要从 PDF 文本"
        "逐行识别，当前宿主缺少通用文本记录运算符，本版未启用。"
    )
    features = document["features"]
    for feature in (
        "培养方案页：专业/年级头卡、课程记录与总学分统计",
        "培养方案课程按学年分组浏览（每组课数与学分合计）",
        "教务全量同步保存年级（plan_grade）",
    ):
        if feature not in features:
            features.append(feature)


def patch_sync_full(document: dict) -> None:
    steps = flow(document, "syncJwglxtFull")["steps"]
    for step in steps:
        if step["id"] != "parseProfile":
            continue
        grade = step["fields"]["grade"]
        # 学籍页可能没有年级输入框；缺列时按空文本落库，避免 extract 因 null 直接失败。
        grade["default"] = grade.get("default", "")
    insert_after(
        steps,
        "savePlanMajor",
        [
            {
                "id": "extractPlanGrade",
                "op": "extract",
                "input": "profileRow",
                "format": "json",
                "path": "grade",
                "saveAs": "planGradeText",
            },
            {
                "id": "savePlanGrade",
                "op": "storage_write",
                "key": "plan_grade",
                "input": "planGradeText",
            },
        ],
    )


def patch_sign_out(document: dict) -> None:
    """退出登录时清掉学籍派生的 plan_major / plan_grade。

    插件存储按 pluginId 隔离，不按账号隔离；不清就会把上一位学生的专业/年级
    留给下一位使用者。宿主没有「按账号分命名空间」的能力，这里取边界动作。
    """
    steps = flow(document, "signOut")["steps"]
    insert_after(
        steps,
        "clearHostSession",
        [
            {"id": "clearPlanMajor", "op": "storage_remove", "key": "plan_major"},
            {"id": "clearPlanGrade", "op": "storage_remove", "key": "plan_grade"},
        ],
    )


def patch_plan_pdf(document: dict) -> None:
    steps = flow(document, "loadPlanPdf")["steps"]
    insert_after(
        steps,
        "majorGuard",
        [
            {
                "id": "readGrade",
                "op": "storage_read",
                "key": "plan_grade",
                "default": "",
                "saveAs": "planGradeStored",
            },
            {
                "id": "gradeText",
                "op": "default_var",
                "input": "planGradeStored",
                "default": "年级未同步",
                "saveAs": "planGradeLabel",
            },
        ],
    )
    insert_after(
        steps,
        "cards",
        [
            {
                "id": "headSource",
                "op": "set",
                "value": "教务系统培养方案 PDF",
                "saveAs": "planHeadSourceText",
            },
            {
                "id": "headNote",
                "op": "set",
                "value": "仅列出成功识别的课程，完整要求以教务原文为准。",
                "saveAs": "planHeadNoteText",
            },
            {
                "id": "emitHeadMajor",
                "op": "emit",
                "input": "planMajorStored",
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
        ],
    )


PLAN_RECORD_FIELDS = {
    "courseCode": {"path": "courseCode", "type": "string", "default": ""},
    "courseName": {"path": "courseName", "type": "string", "default": ""},
    "courseType": {"path": "courseType", "type": "string", "default": ""},
    "category": {"path": "category", "type": "string", "default": ""},
    "studyStatus": {"path": "studyStatus", "type": "string", "default": ""},
    "credit": {
        "path": "credit",
        "regex": r"([0-9]{1,3}(?:\.[0-9]{1,2})?)",
        "group": 1,
        "type": "double",
        "default": None,
    },
    "hours": {
        "path": "hours",
        "regex": r"([0-9]{1,4})",
        "group": 1,
        "type": "int",
        "default": None,
    },
    "studyYear": {
        "path": "suggestedYear",
        "regex": r"([1-9])",
        "group": 1,
        "type": "int",
        "default": None,
    },
    "studyYearLabel": {
        "path": "suggestedYear",
        "regex": r"([1-9])",
        "group": 1,
        "type": "string",
        "map": YEAR_LABELS,
        "default": "未标学年",
    },
}


def patch_academic_plan(document: dict) -> None:
    steps = flow(document, "loadAcademicPlan")["steps"]
    steps.extend(
        [
            {
                "id": "readPlanMajor",
                "op": "storage_read",
                "key": "plan_major",
                "default": "",
                "saveAs": "planMajorStored",
            },
            {
                "id": "majorLabel",
                "op": "default_var",
                "input": "planMajorStored",
                "default": "专业未同步",
                "saveAs": "planMajorLabel",
            },
            {
                "id": "readPlanGrade",
                "op": "storage_read",
                "key": "plan_grade",
                "default": "",
                "saveAs": "planGradeStored",
            },
            {
                "id": "gradeLabel",
                "op": "default_var",
                "input": "planGradeStored",
                "default": "年级未同步",
                "saveAs": "planGradeLabel",
            },
            {
                # all=true 一次收齐必修/限选/其他三张表：不依赖固定表序号，
                # 页面上少一张表不会让整条流程失败。
                "id": "planRows",
                "op": "parse_tables",
                "input": "academicPlanPage",
                "tableSelector": "table.table.text-center",
                "all": True,
                "allowEmpty": True,
                "columns": PLAN_TABLE_COLUMNS,
                "saveAs": "planCourseRows",
            },
            {
                "id": "normalizePlan",
                "op": "map_records",
                "input": "planCourseRows",
                "saveAs": "planCoursesAll",
                "skipNonMapItems": True,
                "fields": PLAN_RECORD_FIELDS,
            },
            {
                "id": "splitWithCredit",
                "op": "filter_list",
                "input": "planCoursesAll",
                "field": "credit",
                "notEmpty": True,
                "saveAs": "planCourses",
            },
            {
                "id": "splitMissingCredit",
                "op": "filter_list",
                "input": "planCoursesAll",
                "field": "credit",
                "notEmpty": False,
                "saveAs": "planCoursesIncomplete",
            },
            {
                "id": "countPlan",
                "op": "count_list",
                "input": "planCourses",
                "saveAs": "planCourseCount",
            },
            {
                "id": "countMissing",
                "op": "count_list",
                "input": "planCoursesIncomplete",
                "saveAs": "planIncompleteCount",
            },
            {
                "id": "sumPlanCredits",
                "op": "credit_summary",
                "input": "planCourses",
                "saveRequiredTotalAs": "planTotalCredits",
                "saveRequiredTotalTextAs": "planTotalCreditsText",
            },
            {
                "id": "emitPlanMajor",
                "op": "emit",
                "input": "planMajorLabel",
                "saveAs": "planMajorText",
            },
            {
                "id": "emitPlanGrade",
                "op": "emit",
                "input": "planGradeLabel",
                "saveAs": "planGradeText",
            },
            {
                "id": "emitPlanCourses",
                "op": "emit",
                "input": "planCourses",
                "saveAs": "planCourses",
            },
            {
                "id": "emitPlanIncomplete",
                "op": "emit",
                "input": "planCoursesIncomplete",
                "saveAs": "planCoursesIncomplete",
            },
            {
                "id": "emitPlanCount",
                "op": "emit",
                "input": "planCourseCount",
                "saveAs": "planCourseCount",
            },
            {
                "id": "emitPlanIncompleteCount",
                "op": "emit",
                "input": "planIncompleteCount",
                "saveAs": "planIncompleteCount",
            },
            {
                "id": "emitPlanTotal",
                "op": "emit",
                "input": "planTotalCredits",
                "saveAs": "planTotalCredits",
            },
            {
                "id": "emitPlanTotalText",
                "op": "emit",
                "input": "planTotalCreditsText",
                "saveAs": "planTotalCreditsText",
            },
        ],
    )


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
                            "value": "{{planMajorText}}",
                            "style": "headline",
                            "color": "warm",
                        },
                        {
                            "type": "styledText",
                            "value": "{{planGradeText}} · 来源：教务系统课程表",
                            "style": "caption",
                            "color": "warm",
                        },
                        {
                            "type": "row",
                            "children": [
                                {
                                    "type": "metric",
                                    "label": "课程记录",
                                    "value": "{{planCourseCount}} 条",
                                    "tone": "warm",
                                },
                                {
                                    "type": "metric",
                                    "label": "总学分",
                                    "value": "{{planTotalCreditsText}}",
                                    "tone": "warm",
                                },
                            ],
                        },
                        {
                            "type": "styledText",
                            "value": "仅列出成功识别的课程，完整要求以教务原文为准。",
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
                            "label": "读取方案课程表",
                            "action": "refreshPlan",
                            "tone": "accent",
                        },
                        {
                            "type": "button",
                            "label": "读取培养方案 PDF",
                            "action": "refreshPlanPdf",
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
                                "value": "共 {{pages}} 页 · 文本 {{chars}} 字",
                                "style": "caption",
                                "color": "muted",
                            },
                            {
                                "type": "row",
                                "gap": 8,
                                "children": [
                                    {
                                        "type": "tag",
                                        "label": "学位课标记待接入",
                                        "tone": "warning",
                                    },
                                    {
                                        "type": "tag",
                                        "label": "方案版本待接入",
                                        "tone": "warning",
                                    },
                                ],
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
                    "initialExpanded": ["第1学年", "第2学年"],
                    "countTemplate": "{{count}} 门",
                    "sumField": "credit",
                    "sumTemplate": "{{sum}} 学分",
                    "emptyText": "尚未读取培养方案课程表",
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
                    "searchHint": "搜索缺少学分字段的课程",
                    "searchFields": ["courseName", "courseCode"],
                    "emptyText": "没有缺少学分字段的课程",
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
                                "value": "{{courseCode}} · {{courseType}}",
                                "style": "caption",
                            },
                            {
                                "type": "styledText",
                                "value": "这一行教务原文没有学分，已单列，不参与总学分统计。",
                                "style": "caption",
                                "color": "muted",
                            },
                        ],
                    },
                },
                {
                    "type": "styledText",
                    "value": "本页按教务课程表的建议修读学年分组。学位课标记、方案版本"
                    "与学期粒度都需要从方案 PDF 文本逐行识别，当前底座缺少通用文本"
                    "记录运算符，本版未启用。",
                    "style": "caption",
                    "color": "muted",
                },
            ],
        },
    }


def patch_views(document: dict) -> None:
    pages = document["pages"]
    portal = pages["jwPortal"]
    portal["routes"]["openPlan"] = "plan"
    children = portal["root"]["children"]
    if not any(
        isinstance(node, dict) and node.get("action") == "openPlan"
        for node in children
    ):
        target = index_of_action(children, "loadPlanCourses")
        children.insert(
            target + 1,
            {
                "type": "button",
                "label": "打开培养方案页",
                "action": "openPlan",
                "tone": "surface",
            },
        )
    pages["plan"] = plan_page()


def index_of_action(children: list, action: str) -> int:
    for index, node in enumerate(children):
        if isinstance(node, dict) and node.get("action") == action:
            return index
    raise SystemExit(f"jwPortal 缺少动作按钮 {action}")


def main() -> None:
    if not SRC.is_dir():
        raise SystemExit(f"缺少来源目录 {SRC}")
    # 只重写三份 JSON：README.md 是手写文档，不属于派生产物，不能被清掉。
    DST.mkdir(parents=True, exist_ok=True)
    for name in ("manifest.json", "flows.json", "views.json"):
        stale = DST / name
        if stale.exists():
            stale.unlink()

    manifest = load("manifest.json")
    patch_manifest(manifest)
    dump(manifest, "manifest.json")

    flows = load("flows.json")
    patch_sync_full(flows)
    patch_sign_out(flows)
    patch_plan_pdf(flows)
    patch_academic_plan(flows)
    dump(flows, "flows.json")

    views = load("views.json")
    patch_views(views)
    dump(views, "views.json")

    print(f"wrote {DST.relative_to(REPO)}")


if __name__ == "__main__":
    main()
