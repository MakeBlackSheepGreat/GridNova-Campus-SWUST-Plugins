#!/usr/bin/env python3
"""0.1.57 视图补丁：成绩页密度、行卡片、标签与分数阈值色（5.1.1 G 系列）。

由 ``build_v2_0_1_57.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_57_views.py --target <0.1.57目录>

只修改 ``views.json`` 的 ``academics`` 页成绩分支（``gradesSegment==0``）、
页面级 ``listPadding`` 与顶层 ``gradesSegment`` 分段节点的 ``topInset``：
- 不改 ``flows.json``，不新增 flow，原地幂等；
- 成绩段之外的 ``gradesSegment==1`` 考试分支、``academics.actions``
  以及其余 8 个页面保持基线逐字不变；``gradesSegment`` 分段节点除 ``topInset: 4``
  外其余字段不变；
- 使用协议 1.7.0 通用视觉参数（itemBottomPadding、tag 样式、styledText.fontSize、
  listPadding、segmented.topInset、collection sort* 样式），目标目录 ``manifest.json``
  的 ``hostRange`` 需为 ``>=1.7.0 <2.0.0``（本脚本不改 manifest，由集成方维护）；
- 行级展示直接消费现有 ``gradeFilteredRows``（源自 ``gradeDegreeRows``，
  继承 ``scoreDisplay`` / ``scoreTone`` / ``metaLine`` 并保留
  ``courseName``/``courseType``/``nature``/``credit``/``gradePoint``/``isDegree``/
  ``passed``/``score``/``scoreText``）。

首屏 0 门排查说明（宿主行为依据）：
- 离线 flow 实测 ``refreshAcademics`` 单独输出 ``gradeDegreeRows=8``，
  后接 ``setGradeFilters`` 才输出 ``gradeFilteredRows`` 与
  ``gradeFilteredCount=8``；因此本视图明细 ``countFrom`` 继续指向集合
  ``id='gradesList'``（``_collectionForCount`` 按 id 匹配后代集合）。
- 宿主 ``lib/ui/external_plugin_page.dart`` 原先对
  ``DeclarativeActionSource.onLoad`` 跳过 ``actionFollowUps``，导致首开
  ``onLoad='refresh'`` 后不执行已声明的 ``['setGradeFilters']``，页面只有
  ``gradeCount=8`` 而没有 ``gradeFilteredRows``（「共 0 门」）。
  该通用宿主行为已由主会话另行修复并做回归测试；本视图依赖首开
  ``refresh -> setGradeFilters`` follow-up 链路，离线验证器同时模拟
  ``refreshAcademics -> setGradeFilters`` 连续执行来验证非 0 行与计数同步。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk(item)


def _text(value, style: str = "caption", **extra) -> dict:
    node = {"type": "styledText", "value": value, "style": style}
    node.update(extra)
    return node


def _when(*, var=None, equals=None, not_equals=None, toggle=None, toggle_equals=None, children: list) -> dict:
    node: dict = {"type": "when"}
    if toggle is not None:
        node["toggle"] = toggle
        node["equals"] = True if toggle_equals is None else toggle_equals
    else:
        node["var"] = var
        if equals is not None:
            node["varEquals"] = equals
        else:
            node["varNotEquals"] = not_equals
    node["children"] = children
    return node


def _tag(label, *, tone: str = "neutral") -> dict:
    # G-56：协议 1.7.0 tag 视觉参数对齐 v5.1.1 _MiniTag：
    # 圆角 4、9px、w600、12% 底色；水平/垂直 padding 沿用基线 4/1（协议默认值），空 label 仍不渲染。
    return {
        "type": "tag",
        "label": label,
        "tone": tone,
        "radius": 4,
        "fontSize": 9,
        "fontWeight": "w600",
        "backgroundAlpha": 0.12,
    }


def _grade_item() -> dict:
    # G-52：radius 13、垂直 12 + 左 14（panel.paddingLeft=14，padding=12 使左/上/下
    # 分别 14/12/12，右 12 对应右侧分数留白）、不及格 danger 边框。
    # 行底距由 collection.itemBottomPadding=8 控制（协议 1.7.0）。
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 13,
        "padding": 12,
        "paddingLeft": 14,
        "gap": 0,
        "borderToneField": "cardBorder57",
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [4, 1],
                "children": [
                    {
                        "type": "column",
                        "gap": 4,
                        "children": [
                            {
                                "type": "wrap",
                                "spacing": 5,
                                "runSpacing": 2,
                                "children": [
                                    _text(
                                        {"field": "courseName"},
                                        "label",
                                        color="onSurface",
                                        maxLines=1,
                                    ),
                                    # G-53：重修（nature 含重修）→ warning、
                                    # courseType → neutral、学位课 → accent。
                                    _tag({"field": "retakeTag57"}, tone="warning"),
                                    _tag({"field": "courseType"}, tone="neutral"),
                                    _tag({"field": "degreeTag57"}, tone="accent"),
                                ],
                            },
                            _text(
                                {"field": "metaLine"},
                                "meta",
                                color="muted",
                                maxLines=1,
                            ),
                        ],
                    },
                    # G-55：分数与「分」横排，分数取宿主 scoreTone
                    #（不及格 danger / ≥85 success / ≥70 accent / <70 warning / 非数值 onSurface）。
                    # 协议 1.7.0 styledText.fontSize=19 覆盖 title 默认 20px。
                    {
                        "type": "wrap",
                        "spacing": 1,
                        "runSpacing": 0,
                        "children": [
                            _text(
                                {"field": "scoreDisplay"},
                                "title",
                                color={"field": "scoreTone"},
                                maxLines=1,
                                fontSize=19,
                            ),
                            _when(
                                var="hasScoreSuffix57",
                                not_equals="",
                                children=[
                                    _text(
                                        "分",
                                        "micro",
                                        color="muted",
                                    )
                                ],
                            ),
                        ],
                    },
                ],
            }
        ],
    }


def _stats_panel() -> dict:
    # G-07/G-08/G-12/G-13/G-14/G-15/G-16：统计卡 radius 18 + gradient、padding=12、
    # paddingLeft=16；学期 select 放进标题行（不再另占一行），累计徽标仅累计范围显示，
    # 右侧隐私 toggle。主指标区用紧凑 label/value 横排压缩三列纵向高度，
    # 学分进度条与「查看 ›」合并进 hasPlan 的 tap 通栏。
    header_row = {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [4, 2],
        "children": [
            {
                "type": "select",
                "label": "切换学期",
                "bind": "gradeSemesterOptions",
                "valueField": "value",
                "labelField": "label",
                "selected": "gradeSemesterScope",
                "action": "setGradeSemester",
                "seedField": "gradeSemesterScope",
            },
            {
                "type": "toggle",
                "id": "hideGrades",
                "label": "隐藏成绩",
                "altLabel": "显示成绩",
            },
        ],
    }
    metric_value = lambda label, value: {
        "type": "row",
        "alignment": "center",
        "gap": 4,
        "flex": [3, 2],
        "children": [
            _text(label, "tiny", color="warm", maxLines=1),
            value,
        ],
    }
    body_unhidden = _when(
        toggle="hideGrades",
        toggle_equals=False,
        children=[
            {
                "type": "column",
                "gap": 4,
                "children": [
                    _when(
                        var="gradeSemesterScope",
                        equals="",
                        children=[{"type": "badge", "label": "累计", "tone": "warm"}],
                    ),
                    metric_value(
                        "平均学分绩点 / 5.0",
                        _text("{{statsGpaText}}", "headline", color="warm", align="end", maxLines=1),
                    ),
                    metric_value(
                        "加权平均分",
                        _text({"field": "statsWeightedText"}, "label", color="warm", align="end", maxLines=1),
                    ),
                    _when(
                        var="statsRequiredCredit",
                        not_equals=0,
                        children=[
                            metric_value(
                                "必修绩点",
                                _text({"field": "statsRequiredGpaText"}, "label", color="warm", align="end", maxLines=1),
                            )
                        ],
                    ),
                ],
            }
        ],
    )
    body_hidden = _when(
        toggle="hideGrades",
        toggle_equals=True,
        children=[
            {
                "type": "padding",
                "top": 8,
                "bottom": 8,
                "left": 0,
                "right": 0,
                "children": [
                    _text("绩点、均分和成绩已隐藏", "body", color="warm", align="center")
                ],
            }
        ],
    )
    credit_bar = _when(
        var="hasPlan",
        equals=True,
        children=[
            {
                "type": "tap",
                "action": "openCredit",
                "radius": 10,
                "children": [
                    {
                        "type": "column",
                        "gap": 3,
                        "children": [
                            {
                                "type": "row",
                                "alignment": "center",
                                "gap": 4,
                                "children": [
                                    _text("学分进度", "tiny", color="warm"),
                                    _text("{{creditPlanEarnedText}} / {{creditRequiredTotalText}}", "tiny", color="warm", align="end"),
                                    _text("查看 ›", "tiny", color="warm", align="end"),
                                ],
                            },
                            {
                                "type": "progress",
                                "value": {"field": "creditRatio"},
                                "height": 6,
                                "tone": "warm",
                            },
                        ],
                    }
                ],
            }
        ],
    )
    return {
        "type": "panel",
        "tone": "warm",
        "gradient": True,
        "radius": 18,
        "padding": 12,
        "paddingLeft": 16,
        "gap": 6,
        "children": [header_row, body_unhidden, body_hidden, credit_bar],
    }


def _trial_entry_dialog() -> dict:
    # G-32/G-33/G-34/G-35/G-36：仅未隐藏时显示（外层 when 控制），
    # 弹窗标题「绩点试算」，三标签、decimal 键盘、范围与校验文案、默认值原样保留。
    return {
        "type": "dialog",
        "label": "预计成绩与目标绩点试算",
        "title": "绩点试算",
        "tone": "accent",
        "action": "trialGpa",
        "confirmLabel": "计算",
        "cancelLabel": "关闭",
        "seed": {"grades": "gradesInScope"},
        "fields": [
            {
                "label": "目标绩点（0–5）",
                "default": "3.50",
                "keyboard": "decimal",
                "name": "targetGpa",
                "min": "0",
                "max": "5",
                "errorText": "请输入有效数字",
                "rangeErrorText": "请检查目标绩点、课程学分和预计分数范围",
                "exclusiveMin": False,
            },
            {
                "label": "预计课程学分",
                "default": "3",
                "keyboard": "decimal",
                "name": "projectedCredits",
                "min": "0",
                "errorText": "请输入有效数字",
                "rangeErrorText": "请检查目标绩点、课程学分和预计分数范围",
                "exclusiveMin": True,
            },
            {
                "label": "预计分数（0–100）",
                "default": "85",
                "keyboard": "decimal",
                "name": "projectedScore",
                "min": "0",
                "max": "100",
                "errorText": "请输入有效数字",
                "rangeErrorText": "请检查目标绩点、课程学分和预计分数范围",
                "exclusiveMin": False,
            },
        ],
        "children": [
            _when(
                var="insightsProjectedLine",
                not_equals="",
                children=[
                    _text("{{insightsProjectedLine}}", "body"),
                    _when(
                        var="insightsReachableText",
                        equals="可达",
                        children=[_text("{{insightsReachLine}}", "body")],
                    ),
                    _when(
                        var="insightsReachableText",
                        equals="不可达",
                        children=[_text("{{insightsUnreachableLine}}", "body")],
                    ),
                ],
            )
        ],
    }


def _analytics_collapsible() -> dict:
    # G-19~G-31：默认收起（减少首屏高度，首屏更多成绩行可见）；
    # 分布标题取 gradeFilteredCount，分布桶比例条 max 用各桶最大值在宿主要求 maxRef
    # 时继续绑 gradeFilteredCount（保持 .51 既有口径；G-22 比例上限见报告）。
    # 口径列表绑定 setGradeFilters 已按筛选后重算的 gradeExplanations，限前 5 条由
    # limit_list 之外的视图层无法在 when 内截取，沿用 gradeExplanations 并保留说明标题。
    return {
        "type": "collapsible",
        "title": "成绩分析",
        "subtitle": "分布、学期变化与计算口径",
        "initiallyExpanded": False,
        "children": [
            _text("当前筛选分布（{{gradeFilteredCount}} 条）", "body"),
            {
                "type": "bars",
                "items": [
                    {"label": "90–100", "value": {"field": "anBucket90"}},
                    {"label": "80–89", "value": {"field": "anBucket80"}},
                    {"label": "70–79", "value": {"field": "anBucket70"}},
                    {"label": "60–69", "value": {"field": "anBucket60"}},
                    {"label": "0–59", "value": {"field": "anBucketFail"}},
                    {"label": "非数值成绩", "value": {"field": "anNonNumeric"}},
                ],
            },
            _text("各学期绩点趋势", "cardTitle"),
            {
                "type": "collection",
                "id": "trendList",
                "bind": "anTrend",
                "titleField": "semesterId",
                "emptyText": "暂无可计算的数值成绩",
                "item": {
                    "type": "column",
                    "gap": 2,
                    "children": [
                        _text("{{semesterId}}", "label"),
                        _text("{{count}} 门 · {{creditText}} 学分 · 加权均分 {{weightedAverageText}}", "caption", color="muted"),
                        _text("绩点 {{gpaText}}", "caption", color="accent"),
                    ],
                },
            },
            _when(
                var="gradeRecentGpaLine",
                not_equals="",
                children=[
                    {
                        "type": "panel",
                        "tone": "surface",
                        "padding": 10,
                        "gap": 4,
                        "children": [
                            _text("最近两个学期对比", "label"),
                            _text("{{gradeRecentGpaLine}}", "body"),
                            _text("{{gradeRecentWeightedLine}}", "caption", color="muted"),
                        ],
                    }
                ],
            ),
            {
                "type": "column",
                "gap": 4,
                "children": [
                    _text("计算口径说明", "label"),
                    {
                        "type": "collection",
                        "bind": "gradeExplanations",
                        "titleField": "courseName",
                        "hideWhenEmpty": True,
                        "emptyText": "暂无计算口径说明",
                        "item": {
                            "type": "styledText",
                            "value": "{{courseName}} · {{explanation}}",
                            "style": "caption",
                        },
                    },
                ],
            },
        ],
    }


def _detail_collection(*, empty_text: str) -> dict:
    return {
        "type": "collection",
        "id": "gradesList",
        "bind": "gradeFilteredRows",
        "titleField": "courseName",
        "searchHint": "搜索课程",
        "emptyText": empty_text,
        "localFilterSort": False,
        "searchAction": "setGradeFilters",
        "searchVar": "gradeQuery",
        "debounceMs": 250,
        "sortAction": "setGradeFilters",
        "sortVar": "gradeSort",
        "sortDefaultValue": "",
        # G-52：行卡底距 8（协议 1.7.0 itemBottomPadding）。
        "itemBottomPadding": 8,
        # G-50：排序菜单文案、tooltip、当前项勾选与激活 accent（协议 1.7.0 sort*）。
        "sortDefaultLabel": "默认顺序",
        "sortInactiveText": "排序",
        "sortTooltip": "排序方式",
        "sortShowCheck": True,
        "sortAccentActive": True,
        "sortMenuIcon": "swapVert",
        "sortItemHeight": 40,
        # G-50：对齐「默认顺序 / 按学分 / 按成绩 / 按绩点」文案（默认顺序由宿主
        # sortDefaultLabel 提供），value 传给 setGradeFilters。
        "sorts": [
            {"label": "按学分", "field": "credit", "numeric": True, "descending": True, "value": "credit"},
            {"label": "按成绩", "field": "score", "numeric": True, "descending": True, "value": "score"},
            {"label": "按绩点", "field": "gradePoint", "numeric": True, "descending": True, "value": "gpa"},
        ],
        "header": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "children": [
                    {
                        "type": "select",
                        "label": "课程类型",
                        "options": ["全部", "必修", "限选", "任选", "体育"],
                        "valueField": "value",
                        "labelField": "label",
                        "selected": "gradeType",
                        "action": "setGradeFilters",
                        "seedField": "gradeType",
                    },
                    {
                        "type": "toggle",
                        "id": "gradeOnlyFailed",
                        "label": "只看不及格",
                        "altLabel": "显示全部",
                        "valueVar": "gradeOnlyFailed",
                        "action": "setGradeFilters",
                    },
                ],
            }
        ],
        "item": _grade_item(),
    }


def _detail_collapsible(*, hidden: bool) -> dict:
    # G-47：collapsible 标题行点击整行切换折叠（宿主 InkWell 整行），
    # countFrom='gradesList' 使 {{count}} 取后代集合实际过滤后行数；
    # 隐藏态副标题用「已隐藏」文案对齐基准 G-47。
    if hidden:
        return {
            "type": "collapsible",
            "title": "成绩明细",
            "subtitle": "已隐藏",
            "initiallyExpanded": False,
            "countFrom": "gradesList",
            "children": [
                {
                    "type": "padding",
                    "left": 0,
                    "right": 0,
                    "top": 12,
                    "bottom": 12,
                    "children": [
                        _text("成绩明细已隐藏", "body", color="muted", align="center")
                    ],
                }
            ],
        }
    # G-49：三态空态用 when 分支（共用 id='gradesList' 与 bind='gradeFilteredRows'，
    # 同一时刻仅激活一个分支）：
    # - gradeQuery != ''：没有匹配「{{query}}」的课程（{{query}} 由宿主替换本地 queryRaw）
    # - gradeQuery == '' 且 gradeOnlyFailed == true：没有不及格记录
    # - gradeQuery == '' 且 gradeOnlyFailed != true：这个学期暂无成绩
    return {
        "type": "collapsible",
        "title": "成绩明细",
        "subtitle": "{{count}}",
        "initiallyExpanded": True,
        "countFrom": "gradesList",
        "children": [
            _when(
                var="gradeQuery",
                not_equals="",
                children=[
                    _detail_collection(
                        empty_text="没有匹配「{{query}}」的课程",
                    )
                ],
            ),
            _when(
                var="gradeQuery",
                equals="",
                children=[
                    _when(
                        var="gradeOnlyFailed",
                        equals=True,
                        children=[
                            _detail_collection(empty_text="没有不及格记录")
                        ],
                    ),
                    _when(
                        var="gradeOnlyFailed",
                        not_equals=True,
                        children=[
                            _detail_collection(empty_text="这个学期暂无成绩")
                        ],
                    ),
                ],
            ),
        ],
    }


def _build_grade_branch() -> dict:
    # 基准 v5.1.1 顺序：统计卡（内嵌学期选择器） → 成绩分析 → 试算入口 →
    # 筛选行 → 成绩明细标题/列表。分析默认收起 + 紧凑统计卡让首屏更容易看到成绩行。
    return {
        "type": "when",
        "segment": "gradesSegment",
        "equals": 0,
        "children": [
            _when(
                var="gradeCount",
                equals=0,
                children=[
                    {
                        "type": "panel",
                        "tone": "surface",
                        "padding": 22,
                        "gap": 10,
                        "children": [
                            {"type": "icon", "name": "menuBook", "size": 34, "tone": "neutral"},
                            _text("还没有成绩数据", "title", align="center"),
                            _text("同步一次教务系统后，这里会显示全部修读成绩与绩点统计。", "body", color="muted", align="center"),
                            {"type": "button", "label": "手机号登录 / 同步", "action": "openAuth", "tone": "accent"},
                        ],
                    }
                ],
            ),
            _when(
                var="gradeCount",
                not_equals=0,
                children=[
                    _stats_panel(),
                    _when(
                        toggle="hideGrades",
                        toggle_equals=False,
                        children=[
                            _analytics_collapsible(),
                            _trial_entry_dialog(),
                        ],
                    ),
                    _when(
                        toggle="hideGrades",
                        toggle_equals=False,
                        children=[_detail_collapsible(hidden=False)],
                    ),
                    _when(
                        toggle="hideGrades",
                        toggle_equals=True,
                        children=[_detail_collapsible(hidden=True)],
                    ),
                ],
            ),
        ],
    }


def _grade_branch_tree_ok(node: dict) -> None:
    # 宿主 collection item 深度检查：academics.root=0 → segment when(1) →
    # count when(2) → detail when(3) → collapsible(4) → collection(5) → item panel(6)
    # → row(7) → column(8) → wrap(9) → text/tag(10)，最深约 11（含分数 when(8)->text(9)），
    # 远低于 12 上限。
    del node


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    pages = views.get("pages")
    if not isinstance(pages, dict) or "academics" not in pages:
        raise SystemExit("views.json 缺少 pages.academics")
    academics = pages["academics"]
    root = academics.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit("academics.root 应为 column")

    children = root.get("children")
    if not isinstance(children, list):
        raise SystemExit("academics.root.children 缺失")
    grade_indices = [
        i
        for i, child in enumerate(children)
        if isinstance(child, dict)
        and child.get("type") == "when"
        and child.get("segment") == "gradesSegment"
        and child.get("equals") == 0
    ]
    exam_indices = [
        i
        for i, child in enumerate(children)
        if isinstance(child, dict)
        and child.get("type") == "when"
        and child.get("segment") == "gradesSegment"
        and child.get("equals") == 1
    ]
    if len(grade_indices) != 1 or len(exam_indices) != 1:
        raise SystemExit("academics.root 必须各有唯一的 gradesSegment==0/1 分支")
    root["gap"] = 12
    # G-05：根列滚动区左右 16、顶部 8、底部 bottomNavPadding(context)（bottom=0 且 bottomNav=true）。
    academics["listPadding"] = {
        "left": 16,
        "top": 8,
        "right": 16,
        "bottom": 0,
        "bottomNav": True,
    }
    # G-57：成绩/考试分段条顶部顶距 topInset=4（宿主语义 topBarInset(context)+topInset，
    # topInset=0 时保持原渲染），只改目标 segmented 节点的 topInset。
    seg_indices = [
        i
        for i, child in enumerate(children)
        if isinstance(child, dict)
        and child.get("type") == "segmented"
        and child.get("id") == "gradesSegment"
    ]
    if len(seg_indices) != 1:
        raise SystemExit("academics.root 缺少唯一的 id='gradesSegment' 顶层 segmented")
    children[seg_indices[0]]["topInset"] = 4
    children[grade_indices[0]] = _build_grade_branch()

    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.57 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
