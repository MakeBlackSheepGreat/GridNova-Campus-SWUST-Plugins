#!/usr/bin/env python3
"""0.1.75 视图补丁：考试面板按 v5.1.1 基准对齐分组行、最近卡与复习动作。

只改 ``pages.academics`` 的考试分段（``root.children[2]``），成绩分段与其余
页面保持 0.1.74 原样：

- 最近考试卡（E-12）：标题与倒计时改用 ``cardTitle``（13.5/600，14px），
  图钉图标 16→17，贴近基准 ``AppTheme.body + w700`` 的强调层级；
- 复习任务行（E-14）：由「徽标两行 + 文本/改期/删除按钮」改为基准单行
  「完成态图标 + 标题 · M/D HH:mm + 待完成 + 改期（仅考试日期变化时）+ 删除」，
  完成态图标为 ``checkCircle``/``menuBook``，改期按钮加 ``examDateChanged``
  守卫，删除按钮带 ``close`` 图标；
- 复习列表在没有任务时不再渲染「暂无复习任务」占位（基准只留「安排复习」）；
- 考试行日期块（E-24/E-33）：日期文本改 ``cardTitle`` 14px（基准 14/w700），
  面板挂 ``toneField: dateBgTone56``，已结束日期块落到 ``neutral`` 灰底；
- 考试行信息列（E-30）：考试批次由 ``tiny``+``muted`` 改为基准 ``caption``
  字号与颜色（宿主视图嵌套上限 12 层，``wrap`` 会到 13 层，因此批次仍单独
  占一行，未与时间同排）；地点行守卫改用 ``location`` 字段。
"""
from __future__ import annotations

import copy

EXAM_BINDS = ("examOngoing", "examUpcoming", "examPending", "examFinished")


def _fail(message: str) -> None:
    raise SystemExit(f"views.json 结构不符：{message}")


def _dict(node, label: str) -> dict:
    if not isinstance(node, dict):
        _fail(f"{label} 不是对象")
    return node


def _list(node, label: str) -> list:
    if not isinstance(node, list):
        _fail(f"{label} 不是数组")
    return node


def _children(node: dict, label: str) -> list:
    return _list(node.get("children"), f"{label}.children")


def _text_value(node) -> str:
    if isinstance(node, dict) and isinstance(node.get("value"), str):
        return node["value"]
    return ""


def _exam_column(document: dict) -> dict:
    page = _dict(_dict(document.get("pages"), "pages").get("academics"), "academics")
    root = _dict(page.get("root"), "academics.root")
    segment = _dict(_children(root, "academics.root")[2], "academics.root.children[2]")
    if segment.get("segment") != "gradesSegment" or segment.get("equals") != 1:
        _fail("root.children[2] 不是考试分段")
    has_exam = _dict(_children(segment, "examSegment")[1], "examSegment.children[1]")
    if has_exam.get("var") != "hasAnyExam" or has_exam.get("varEquals") is not True:
        _fail("examSegment.children[1] 不是 hasAnyExam 真值块")
    return _dict(_children(has_exam, "hasAnyExam")[0], "hasAnyExam.children[0]")


def _collection(column: dict, bind: str) -> dict:
    found = [
        child
        for child in _children(column, "examColumn")
        if isinstance(child, dict)
        and child.get("type") == "collection"
        and child.get("bind") == bind
    ]
    if len(found) != 1:
        _fail(f"{bind} 集合数为 {len(found)}")
    return found[0]


def _patch_next_card(column: dict) -> dict:
    gates = [
        child
        for child in _children(column, "examColumn")
        if isinstance(child, dict) and child.get("var") == "hasNextExam"
    ]
    if len(gates) != 1:
        _fail(f"hasNextExam 条件块数为 {len(gates)}")
    panel = _dict(_children(gates[0], "hasNextExam")[0], "hasNextExam.children[0]")
    panel_children = _children(panel, "nextCard")
    header = _dict(panel_children[0], "nextCard.children[0]")
    header_children = _children(header, "nextCard.header")
    if _text_value(header_children[1]) != "最近一场考试":
        _fail("最近卡标题不是「最近一场考试」")
    if _text_value(header_children[2]) != "{{nextExamCountdown}}":
        _fail("最近卡倒计时不是 {{nextExamCountdown}}")
    pin = _dict(header_children[0], "nextCard.pin")
    if pin.get("name") != "pushPinOutlined":
        _fail("最近卡图钉图标不是 pushPinOutlined")
    if pin.get("size") != 16:
        _fail("最近卡图钉图标基线尺寸不是 16")
    pin["size"] = 17
    for label_node in (header_children[1], header_children[2]):
        if label_node.get("style") != "body":
            _fail("最近卡标题/倒计时基线样式不是 body")
        label_node["style"] = "cardTitle"
        label_node["fontSize"] = 14

    review = _dict(panel_children[4], "nextCard.children[4]")
    if review.get("type") != "collection" or review.get("bind") != "reviewTasks":
        _fail("最近卡第 5 个节点不是 reviewTasks 集合")
    if review.get("hideWhenEmpty") not in (None, False):
        _fail("reviewTasks 基线已隐藏空态")
    review["hideWhenEmpty"] = True
    review["item"] = _review_item(_dict(review.get("item"), "reviewTasks.item"))
    return {"reviewItem": "single-row", "nextCardTitle": "cardTitle/14"}


def _review_item(original: dict) -> dict:
    children = _children(original, "reviewTasks.item")
    if original.get("type") != "column" or len(children) != 2:
        _fail("reviewTasks.item 不是两段式 column")
    row = _dict(children[1], "reviewTasks.item.children[1]")
    row_children = _children(row, "reviewTasks.item.row")
    dialog = None
    for node in row_children:
        if isinstance(node, dict) and node.get("type") == "dialog":
            dialog = node
    if dialog is None:
        _fail("reviewTasks 行缺少改期 dialog")
    if dialog.get("label") != "改期":
        _fail("reviewTasks 改期 dialog 文案不是「改期」")
    if dialog.get("successMessage") != "复习安排已更新":
        _fail("reviewTasks 改期成功提示不是「复习安排已更新」")

    return {
        "type": "row",
        "alignment": "center",
        "gap": 6,
        "flex": [0, 0, 1, 0, 0, 0],
        "children": [
            {
                "type": "when",
                "var": "completed",
                "varEquals": True,
                "children": [
                    {"type": "icon", "name": "checkCircle", "size": 16, "tone": "neutral"}
                ],
            },
            {
                "type": "when",
                "var": "completed",
                "varEquals": False,
                "children": [
                    {"type": "icon", "name": "menuBook", "size": 16, "tone": "neutral"}
                ],
            },
            {
                "type": "styledText",
                "value": "{{title}} · {{startShort}}",
                "style": "body",
            },
            {
                "type": "when",
                "var": "completed",
                "varEquals": False,
                "children": [
                    {"type": "styledText", "value": "待完成", "style": "small"}
                ],
            },
            {
                "type": "when",
                "var": "examDateChanged",
                "varEquals": True,
                "children": [copy.deepcopy(dialog)],
            },
            {
                "type": "button",
                "label": "删除",
                "action": "removeReview",
                "tone": "surface",
                "icon": "close",
                "seed": {"eventId": "id"},
            },
        ],
    }


def _patch_orphan_card(column: dict) -> None:
    collection = _collection(column, "orphanReviews")
    item = _dict(collection.get("item"), "orphanReviews.item")
    panel_children = _children(item, "orphanReviews.item")
    row = _dict(panel_children[0], "orphanReviews.item.children[0]")
    row_children = _children(row, "orphanReviews.row")
    delete = _dict(row_children[2], "orphanReviews.delete")
    if delete.get("action") != "removeReview":
        _fail("无效复习任务删除按钮未绑定 removeReview")
    if delete.get("icon") is not None:
        _fail("无效复习任务删除按钮已带图标")
    delete["icon"] = "close"


def _patch_exam_item(item: dict, bind: str) -> None:
    children = _children(item, f"{bind}.item")
    if item.get("type") != "column" or len(children) != 2:
        _fail(f"{bind}.item 不是两段式 column")
    compact = _dict(children[0], f"{bind}.compact")
    if compact.get("var") != "dateShort" or compact.get("varEquals") != "":
        _fail(f"{bind} 紧凑行守卫不是 dateShort==''")
    normal = _dict(children[1], f"{bind}.normal")
    if normal.get("var") != "dateShort" or normal.get("varNotEquals") != "":
        _fail(f"{bind} 常规行守卫不是 dateShort!=''")
    panel = _dict(_children(normal, f"{bind}.normal")[0], f"{bind}.panel")
    if panel.get("borderToneField") != "dayTone52":
        _fail(f"{bind} 边框色调字段不是 dayTone52")
    if panel.get("toneField") is not None:
        _fail(f"{bind} 面板已带 toneField")

    panel_children = _children(panel, f"{bind}.panel")
    for gate in panel_children:
        if isinstance(gate, dict) and gate.get("var") == "dayText":
            row = _dict(_children(gate, f"{bind}.dayText")[0], f"{bind}.row")
            _patch_exam_row(row, bind)
    location_gate = [
        gate
        for gate in panel_children
        if isinstance(gate, dict) and gate.get("var") in ("locationText52", "location")
    ]
    if len(location_gate) != 1:
        _fail(f"{bind} 地点行守卫数为 {len(location_gate)}")
    location_gate[0]["var"] = "location"


def _patch_exam_row(row: dict, bind: str) -> None:
    row_children = _children(row, f"{bind}.row")
    date_panel = _dict(row_children[0], f"{bind}.datePanel")
    date_children = _children(date_panel, f"{bind}.datePanel")
    date_text = _dict(date_children[0], f"{bind}.dateText")
    if date_text.get("value") != "{{dateShort}}":
        _fail(f"{bind} 日期块首行不是 {{dateShort}}")
    if date_text.get("style") != "label" or date_text.get("fontSize") != 13:
        _fail(f"{bind} 日期文本基线不是 label/13")
    date_text["style"] = "cardTitle"
    date_text["fontSize"] = 14
    if date_panel.get("radius") != 10 or date_panel.get("tone") != "surface":
        _fail(f"{bind} 日期块基线不是 surface/radius10")
    if date_panel.get("toneField") is not None:
        _fail(f"{bind} 日期块已带 toneField")
    date_panel["toneField"] = "dateBgTone56"

    info = _dict(row_children[1], f"{bind}.infoColumn")
    info_children = _children(info, f"{bind}.infoColumn")
    course = _dict(info_children[0], f"{bind}.course")
    if course.get("value") != {"field": "courseName"}:
        _fail(f"{bind} 信息列首行不是课程名")
    if course.get("style") != "label" or course.get("fontSize") != 14.5:
        _fail(f"{bind} 课程名基线不是 label/14.5")
    course["style"] = "cardTitle"
    time_nodes = info_children[1:]
    if [node.get("var") for node in time_nodes] != [
        "startMark52",
        "endMark52",
        "startOnlyMark68",
        "examBatchText52",
    ]:
        _fail(f"{bind} 时间与批次节点顺序不是 start/end/startOnly/batch")
    batch = _dict(time_nodes[-1], f"{bind}.batch")
    batch_text = _dict(_children(batch, f"{bind}.batch")[0], f"{bind}.batchText")
    if batch_text.get("style") != "tiny":
        _fail(f"{bind} 批次文本基线不是 tiny")
    batch_text["style"] = "caption"
    batch_text.pop("color", None)


def apply(views: dict) -> dict:
    column = _exam_column(views)
    summary = _patch_next_card(column)
    _patch_orphan_card(column)
    for bind in EXAM_BINDS:
        collection = _collection(column, bind)
        _patch_exam_item(
            _dict(collection.get("item"), f"{bind}.item"),
            bind,
        )
    summary["examBinds"] = list(EXAM_BINDS)
    return summary
