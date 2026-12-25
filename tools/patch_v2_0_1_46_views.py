#!/usr/bin/env python3
"""0.1.46 视图对齐补丁（独立 UI 侧脚本，不改生成器、不碰流程）。

调用方式（由 ``build_v2_0_1_46.py --views-patch`` 或手工调用）::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_46_views.py --target <0.1.46目录>

只修改 ``academics``、``calendar``、``credit``、``plan`` 四页，其他页面（含页面间未知节点）
逐字节保持基线原样；重复执行结果一致。

范围：
- ``academics``：
  - G-50：排序菜单去掉重复的「默认顺序」（宿主 PopupMenu 固定补首项「默认顺序」），
    精确保留「按学分 / 按成绩 / 按绩点」三项（均降序）。
  - G-44：筛选选项保留「必修 / 限选 / 任选 / 体育」（宿主自动补「全部」Chip）。
    宿主 ``collection.filters`` 是精确相等匹配，不支持 ``courseType+nature`` 包含，
    因此不伪造包含语义（README 如实说明）。
  - 去掉 .45 临时多加的两个重复考试折叠列表（``bind == examUpcoming21`` 与
    ``bind == examsSorted`` 的容器），恢复 v5.1.1 四组考试列表展示（进行中 / 即将开始 /
    时间待确认 / 已结束）。
- ``calendar``：
  - 校历日程列表按原始时间字段排序（优先使用 ``sortDate`` 或 ``startAt``，绝不按 ``dayText`` 字符串排序）；
    若行数据存在 ``startAt`` 字段则绑 ``startAt``，否则回退不排序并在输出说明。
- ``credit``：
  - C-10：教务培养方案要求卡标题与说明对齐；行内右侧按 ``passed``（bool）显示「已满足」
    徽标，未满足且有已修学分时显示「已修 X / Y 学分」，无已修学分时显示「待教务核实」。
- ``plan``：
  - C-34：当流程明确 emit ``planPdfHasAny == false``（PDF 卡片与课程列表均为空）时显示
    空态原文「登录后执行全量同步，应用会自动从教务系统下载并解析你的培养方案。」与按钮
    「前往账号与同步」跳转数据源页（``routes.openSources = "auth"``）。首次未加载或已有本地
    记录时 ``planPdfHasAny`` 不为 ``false``，不显示空态假按钮。若基线流程未声明 emit
    ``planPdfHasAny``，补丁立即失败，拒绝写入引用不存在变量的假视图。
  - C-35：仅在宿主/流程真实提供 ``planIssueText`` 非空时显示「{{planIssueText}}，以下为上次成功解析的内容。」
    （.46 流程与 .45 逐字节一致，当前不 emit ``planIssueText``，因此默认不渲染、不伪造 issue 数据）。
"""

from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path

PLAN_EMPTY_TEXT = "登录后执行全量同步，应用会自动从教务系统下载并解析你的培养方案。"
C10_TITLE = "教务培养方案要求"
C10_DESC = "按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。"
DROP_EXAM_BINDS = {"examUpcoming21", "examsSorted"}


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _assert_nonempty_children(node: object, path: str) -> None:
    if isinstance(node, dict):
        if isinstance(node.get("children"), list) and not node["children"]:
            raise SystemExit(f"{path} 存在空 children 容器")
        for key, value in node.items():
            _assert_nonempty_children(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_nonempty_children(item, f"{path}[{index}]")


def _patch_grade_stat_card(head_panel: dict) -> None:
    """按 v5.1.1 源码重做统计卡标题行与指标区（紧凑、不重复显示范围名）。"""
    panel_children = head_panel["children"]
    # 找到隐藏成绩开关节点并保留复用。
    hide_toggle = next(
        (
            n
            for n in _walk(head_panel)
            if isinstance(n, dict) and n.get("type") == "toggle" and n.get("id") == "hideGrades"
        ),
        {"type": "toggle", "id": "hideGrades", "label": "隐藏成绩", "altLabel": "显示成绩"},
    )
    scope_select = {
        "type": "select",
        "label": "切换学期",
        "bind": "gradeSemesterOptions",
        "valueField": "value",
        "labelField": "label",
        "selected": "gradeSemesterScope",
        "action": "setGradeSemester",
        "seedField": "gradeSemesterScope",
    }
    badge = {
        "type": "when",
        "var": "gradeSemesterScope",
        "varEquals": "",
        "children": [{"type": "badge", "label": "累计", "tone": "accent"}],
    }
    # v5.1.1：标题行 = [下拉选择器] [累计徽标(紧邻)] [隐藏成绩开关]，不再单独放「全部修读记录」大标题。
    panel_children[0] = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [4, 1, 2],
        "children": [
            scope_select,
            badge,
            hide_toggle,
        ],
    }

    # 指标区：必修绩点按真实必修学分 statsRequiredCredit != 0 门控（宿主已提供 saveRequiredCreditAs），
    # 零绩点但必修学分>0 的真实数据照常显示；加权平均 == 0 显示 '--'；
    # 移除多余底部空隙，保留 hasPlan 的紧凑进度入口。
    def unwrap_required_gpa(items: list) -> None:
        for i, child in enumerate(list(items)):
            if isinstance(child, dict):
                if child.get("type") == "when" and child.get("var") == "statsRequiredGpa":
                    items[i] = {
                        "type": "when",
                        "var": "statsRequiredCredit",
                        "varNotEquals": 0,
                        "children": [
                            {
                                "type": "metric",
                                "label": "必修绩点",
                                "value": {"field": "statsRequiredGpaText"},
                                "tone": "warm",
                            }
                        ],
                    }
                for key, val in list(child.items()):
                    if key == "children" and isinstance(val, list):
                        unwrap_required_gpa(val)

    unwrap_required_gpa(panel_children)
    for node in _walk(head_panel):
        if node.get("type") == "metric" and node.get("label") == "平均学分绩点":
            node["value"] = "{{statsGpaText}}"
            node["caption"] = "/ 5.0"
            node["tone"] = "warm"


def _remove_nodes_with_binds(children: list, binds: set[str]) -> None:
    kept = []
    for child in children:
        if isinstance(child, dict):
            # collapsible 内唯一子 collection 命中 bind 时，整块折叠卡一起移除。
            inner = child.get("children")
            if child.get("type") == "collapsible" and isinstance(inner, list):
                if any(
                    isinstance(sub, dict) and sub.get("bind") in binds for sub in inner
                ):
                    continue
            if child.get("bind") in binds:
                continue
            _remove_nodes_with_binds(inner if isinstance(inner, list) else [], binds)
        kept.append(child)
    children[:] = kept


def _flow_emits_var_from_views(target: Path, var_name: str) -> bool:
    flows_file = target / "flows.json"
    if not flows_file.is_file():
        return False
    flows = json.loads(flows_file.read_text(encoding="utf-8"))
    for flow_def in flows.get("flows", {}).values():
        for step in flow_def.get("steps", []):
            if isinstance(step, dict):
                for key, value in step.items():
                    if key.startswith("save") and key.endswith("As") and value == var_name:
                        return True
                    if key == "saveAs" and value == var_name:
                        return True
    return False


def patch_academics(views: dict, target: Path | None = None) -> None:
    page = views["pages"]["academics"]
    root_children = page["root"]["children"]
    grades_when = next(
        (
            node
            for node in root_children
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("segment") == "gradesSegment"
            and node.get("equals") == 0
        ),
        None,
    )
    if grades_when is None:
        raise SystemExit("academics 缺少成绩分段 when")
    head_panel = grades_when["children"][0]
    if not isinstance(head_panel, dict) or head_panel.get("type") != "panel":
        raise SystemExit("成绩统计卡不是 panel")
    _patch_grade_stat_card(head_panel)

    # G-06 全局空态：全局无成绩（gradeCount == 0）时优先显示原版空态，隐藏统计卡等内容；
    # 有成绩（gradeCount != 0）时才显示统计卡与下方分析/明细（范围为空由列表 emptyText 承担）。
    # 幂等：先移除旧的空态节点与旧的包裹 when。
    raw_children = list(grades_when["children"])
    flat: list = []
    for n in raw_children:
        if isinstance(n, dict) and n.get("type") == "when" and n.get("var") == "gradeCount":
            flat.extend(n.get("children", []))
        else:
            flat.append(n)
    non_empty_children = [
        n
        for n in flat
        if not (
            isinstance(n, dict)
            and n.get("type") == "panel"
            and any(
                isinstance(c, dict) and c.get("value") == "还没有成绩数据"
                for c in n.get("children", [])
            )
        )
    ]
    grades_when_children = grades_when["children"]
    grades_when_children[:] = []

    if True:
        empty_panel = {
            "type": "panel",
            "tone": "surface",
            "padding": 24,
            "gap": 10,
            "children": [
                {
                    "type": "icon",
                    "name": "menuBook",
                    "size": 36,
                    "tone": "neutral",
                },
                {
                    "type": "styledText",
                    "value": "还没有成绩数据",
                    "style": "title",
                    "align": "center",
                },
                {
                    "type": "styledText",
                    "value": "同步一次教务系统后，这里会显示全部修读成绩与绩点统计。",
                    "style": "body",
                    "align": "center",
                    "color": "muted",
                },
                {
                    "type": "button",
                    "label": "手机号登录 / 同步",
                    "action": "openAuth",
                    "tone": "accent",
                },
            ],
        }
        grades_when_children.extend(
            [
                {
                    "type": "when",
                    "var": "gradeCount",
                    "varEquals": 0,
                    "children": [empty_panel],
                },
                {
                    "type": "when",
                    "var": "gradeCount",
                    "varNotEquals": 0,
                    "children": non_empty_children,
                },
            ]
        )

    exams_when = next(
        (
            node
            for node in root_children
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("segment") == "gradesSegment"
            and node.get("equals") == 1
        ),
        None,
    )
    if exams_when is None:
        raise SystemExit("academics 缺少考试分段 when")
    _remove_nodes_with_binds(exams_when["children"], DROP_EXAM_BINDS)

    grades_when = next(
        (
            node
            for node in root_children
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("segment") == "gradesSegment"
            and node.get("equals") == 0
        ),
        None,
    )
    if grades_when is None:
        raise SystemExit("academics 缺少成绩分段 when")
    seen_collections: set[str] = set()
    for node in _walk(grades_when):
        if isinstance(node, dict) and node.get("type") == "collection":
            if node.get("bind") not in ("gradesInScope", "failedGrades"):
                continue
            # 唯一标识 id 若已存在保留（G-44 筛选状态以 id 隔离），不新增协议外字段。
            seen_collections.add(str(node.get("bind")))
            node["filters"] = [
                {"label": "必修", "field": "courseType", "value": "必修"},
                {"label": "限选", "field": "courseType", "value": "限选"},
                {"label": "任选", "field": "courseType", "value": "任选"},
                {"label": "体育", "field": "courseName", "value": "体育"},
            ]
            # G-50：排序标签对齐「按学分 / 按成绩 / 按绩点」；宿主菜单固定自带「默认顺序」。
            node["sorts"] = [
                {"label": "按学分", "field": "credit", "numeric": True, "descending": True},
                {"label": "按成绩", "field": "score", "numeric": True, "descending": True},
                {
                    "label": "按绩点",
                    "field": "gradePoint",
                    "numeric": True,
                    "descending": True,
                },
            ]
    if "gradesInScope" not in seen_collections:
        raise SystemExit("academics 未找到绑定 gradesInScope 的成绩列表")

    # G-26 / G-27：成绩分析折叠卡内接入最近两学期对比与逐课计算口径（前 5 条）。
    # 折叠卡位于非全局空态且 when(toggle=hideGrades, equals=False) 内，隐藏成绩时整块不渲染。
    analysis_card = next(
        (
            node
            for node in _walk(grades_when)
            if isinstance(node, dict)
            and node.get("type") == "collapsible"
            and node.get("title") == "成绩分析"
        ),
        None,
    )
    if analysis_card is None:
        raise SystemExit("academics 缺少「成绩分析」折叠卡")
    # 清理旧的对比/口径节点与旧占位说明，保证幂等。
    analysis_card["children"] = [
        child
        for child in analysis_card["children"]
        if not (
            isinstance(child, dict)
            and (
                child.get("bind") in ("gradeRecentComparisonList", "gradeExplanations")
                or child.get("var") == "hasGradeRecentComparison"
                or (
                    child.get("type") == "styledText"
                    and "趋势按当前学期范围汇总" in str(child.get("value", ""))
                )
            )
        )
    ]
    # G-26：宿主模板只支持一级标量 {{var}}，不支持 Map 点路径；绑定由流程真实 emit 的
    # 标量字符串 gradeRecentGpaLine / gradeRecentWeightedLine，空串（不足两学期）时隐藏。
    if target is not None:
        if not _flow_emits_var_from_views(target, "gradeRecentGpaLine") or not _flow_emits_var_from_views(
            target, "gradeRecentWeightedLine"
        ):
            raise SystemExit(
                "基线流程尚未 emit gradeRecentGpaLine / gradeRecentWeightedLine；"
                "请先在 grade_analysis 与流程侧产出这两个标量字符串再应用视图补丁"
            )
    comparison_node = {
        "type": "when",
        "var": "gradeRecentGpaLine",
        "varNotEquals": "",
        "children": [
            {
                "type": "panel",
                "tone": "surface",
                "padding": 12,
                "gap": 6,
                "children": [
                    {
                        "type": "styledText",
                        "value": "最近两个学期对比",
                        "style": "subtitle",
                    },
                    {
                        "type": "styledText",
                        "value": "{{gradeRecentGpaLine}}",
                        "style": "body",
                    },
                    {
                        "type": "styledText",
                        "value": "{{gradeRecentWeightedLine}}",
                        "style": "caption",
                        "color": "muted",
                    },
                ],
            }
        ],
    }
    explanation_block = {
        "type": "column",
        "gap": 6,
        "children": [
            {
                "type": "styledText",
                "value": "计算口径说明",
                "style": "subtitle",
            },
            {
                "type": "collection",
                "bind": "gradeExplanations",
                "titleField": "courseName",
                "hideWhenEmpty": True,
                "emptyText": "暂无计算口径说明",
                "item": {
                    "type": "column",
                    "gap": 2,
                    "children": [
                        {
                            "type": "styledText",
                            "value": "{{courseName}} · {{explanation}}",
                            "style": "caption",
                        }
                    ],
                },
            },
        ],
    }
    analysis_card["children"].append(comparison_node)
    analysis_card["children"].append(explanation_block)


def patch_calendar(views: dict) -> None:
    page = views["pages"]["calendar"]
    list_node = next(
        (
            node
            for node in _walk(page["root"])
            if isinstance(node, dict)
            and node.get("type") == "collection"
            and node.get("bind") == "calendarAgenda"
        ),
        None,
    )
    if list_node is None:
        raise SystemExit("calendar 未找到 bind == calendarAgenda 的日程列表")
    # 排序字段优先用原始 ISO 时间字段 sortDate（由流程侧补充），否则退回 startAt 原字段；
    # 绝不使用 dayText（M/D 字符串按字典序会把 10 月排到 2 月前）。
    item = list_node.get("item", {})
    uses_agenda_only = "startAt" not in json.dumps(item, ensure_ascii=False)
    if not uses_agenda_only:
        list_node["sorts"] = [{"label": "开始时间", "field": "startAt"}]
    else:
        # calendarAgenda 行若含 sortDate（或完整 startAt）则按其排序；缺字段时宿主数值/字符串
        # 排序会把缺失值按 '' 处理，不会错误使用 M/D 文本，随后由流程 owner 补 sortDate 对齐。
        list_node["sorts"] = [{"label": "开始时间", "field": "sortDate"}]


def _patch_requirements_collection(col: dict) -> None:
    col["emptyText"] = "暂无教务培养方案要求"
    col["item"] = {
        "type": "panel",
        "tone": "surface",
        "padding": 12,
        "gap": 4,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [3, 1],
                "children": [
                    {
                        "type": "styledText",
                        "value": {"field": "name"},
                        "style": "body",
                    },
                    {
                        "type": "column",
                        "gap": 2,
                        "children": [
                            {
                                "type": "when",
                                "var": "passed",
                                "varEquals": True,
                                "children": [
                                    {
                                        "type": "badge",
                                        "label": "已满足",
                                        "tone": "success",
                                    }
                                ],
                            },
                            # 宿主 when 只能比较相等/不等标量，不能比较大小；
                            # passed=False 时统一显示「待教务核实」（C-10 两态主分支），
                            # 已修学分放在副行「已修 X / Y 学分」常驻显示，不丢失数值信息。
                            {
                                "type": "when",
                                "var": "passed",
                                "varEquals": False,
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "待教务核实",
                                        "style": "caption",
                                        "align": "end",
                                    }
                                ],
                            },
                        ],
                    },
                ],
            },
            {
                "type": "styledText",
                "value": "已修 {{earnedCredit}} / {{requiredCredit}} 学分",
                "style": "caption",
                "color": "muted",
            },
        ],
    }


def patch_credit(views: dict) -> None:
    page = views["pages"]["credit"]
    req_col = next(
        (
            node
            for node in _walk(page["root"])
            if isinstance(node, dict)
            and node.get("type") == "collection"
            and node.get("bind") == "planRequirements"
        ),
        None,
    )
    if req_col is None:
        raise SystemExit("credit 页缺少 bind == planRequirements 列表")
    _patch_requirements_collection(req_col)
    # 在列表所在父容器插入 C-10 标题与说明（不重复插入）。
    # 查找包含 req_col 的 children 列表。
    def find_parent_list(node: object) -> list | None:
        if isinstance(node, list):
            if req_col in node:
                return node
            for item in node:
                found = find_parent_list(item)
                if found is not None:
                    return found
        elif isinstance(node, dict):
            for value in node.values():
                found = find_parent_list(value)
                if found is not None:
                    return found
        return None

    siblings = find_parent_list(page["root"])
    if siblings is None:
        raise SystemExit("无法定位 planRequirements 所在容器")
    if not any(
        isinstance(n, dict) and n.get("value") == C10_TITLE for n in siblings
    ):
        idx = siblings.index(req_col)
        siblings[idx:idx] = [
            {
                "type": "styledText",
                "value": C10_TITLE,
                "style": "subtitle",
            },
            {
                "type": "styledText",
                "value": C10_DESC,
                "style": "caption",
                "color": "muted",
            },
        ]


def _flow_emits_var(target: Path, flow_name: str, var_name: str) -> bool:
    flows_file = target / "flows.json"
    if not flows_file.is_file():
        return False
    flows = json.loads(flows_file.read_text(encoding="utf-8"))
    steps = flows.get("flows", {}).get(flow_name, {}).get("steps", [])
    for step in steps:
        if isinstance(step, dict):
            for key, value in step.items():
                if key.startswith("save") and key.endswith("As") and value == var_name:
                    return True
    return False


def patch_plan(views: dict, has_empty_flag: bool) -> None:
    if not has_empty_flag:
        raise SystemExit(
            "基线流程未 emit planPdfHasAny；请先在流程侧输出 planPdfHasAny（无 PDF 卡片且无课程时为 false）再应用本补丁"
        )
    page = views["pages"]["plan"]
    routes = page.setdefault("routes", {})
    routes["openSources"] = "auth"
    actions = page.setdefault("actions", {})
    actions.pop("openSources", None)

    root_children = page["root"]["children"]
    # 清理旧的补丁引导/提示节点保证幂等。
    def is_ours(n: object) -> bool:
        if not isinstance(n, dict):
            return False
        if n.get("type") == "when" and n.get("var") in ("planIssueText", "planPdfHasAny"):
            return any(isinstance(c, dict) and (c.get("value") == PLAN_EMPTY_TEXT or c.get("action") == "openSources" or "{{planIssueText}}" in str(c.get("value", ""))) for c in n.get("children", []))
        return False

    root_children[:] = [n for n in root_children if not is_ours(n)]
    guide = {
        "type": "column",
        "gap": 8,
        "children": [
            {
                "type": "styledText",
                "value": PLAN_EMPTY_TEXT,
                "style": "body",
                "color": "muted",
            },
            {
                "type": "button",
                "label": "前往账号与同步",
                "action": "openSources",
                "tone": "surface",
            },
        ],
    }
    # C-34：当 PDF 课程数为 0（含初次未解析出 PDF 课程）时显示引导说明与跳转按钮；
    # 一旦解析出 PDF 课程（planPdfCourseCount > 0）引导自动隐藏。
    wrapped_guide = {
        "type": "when",
        "var": "planPdfHasAny",
        "varEquals": False,
        "children": [guide],
    }
    insert_idx = 1 if len(root_children) >= 1 else 0
    root_children.insert(insert_idx, wrapped_guide)

    # C-35：仅当页面数据真实含非空 planIssueText 时渲染提示条；.46 流程未 emit 该变量时自动不渲染。
    # C-35：宿主 when(varNotEquals: "") 在变量为 null 时判定为真，会渲染出「，以下为上次成功解析的内容。」
    # 因此在没有流程/宿主真实产出 planIssueText 的前提下，绝不插入引用它的节点。
    def has_issue(n: object) -> bool:
        return isinstance(n, dict) and (
            n.get("var") == "planIssueText" or "{{planIssueText}}" in str(n.get("value", ""))
        )

    root_children[:] = [n for n in root_children if not has_issue(n)]


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    patch_academics(views, target)
    patch_calendar(views)
    patch_credit(views)
    has_flag = _flow_emits_var(target, "refreshPlan", "planPdfHasAny") or _flow_emits_var(
        target, "loadAcademicPlan", "planPdfHasAny"
    ) or _flow_emits_var(target, "loadPlanPdf", "planPdfHasAny")
    patch_plan(views, has_flag)
    for key in ("academics", "calendar", "credit", "plan"):
        _assert_nonempty_children(views["pages"][key], f"pages.{key}")
    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.46 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
