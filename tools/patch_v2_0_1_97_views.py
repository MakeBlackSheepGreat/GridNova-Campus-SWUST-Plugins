#!/usr/bin/env python3
"""0.1.97 views patch：把宿主 2026-12-29 能力批次写进制品声明。

五组独立、带重复应用守卫的补丁：
1. 图标名对齐基准：eventBusy(E-11)、pictureAsPdf(C-33)、ruleFolder(C-10)、
   notifications(L-19)、eventAvailable(L-20)、insightsOutlined(G-06)。
2. panel.paddingRight：G-07 hero 卡右 16、G-52 成绩行右 14、E-24 考试卡右 12。
3. styledText 排版：G-12 主绩点 36px lineHeight 1 + letterSpacing -1.2 +
   tabularFigures、G-55 分数 19px lineHeight 1.1 + tabularFigures、
   E-24 日期块 14px tabularFigures。
4. select 参数：G-08/G-17 学期胶囊（tooltip/triggerRadius/menuRadius/
   menuOffsetY/checkBold）、E-10 考试学期选择器把 label 迁成 tooltip 并转胶囊、
   G-44 课程性质 tooltip + 10 圆角。
5. segmentBar.items[].alpha：C-14 四段段序与 20% 未得段。

所有取值都来自 2026-12-29 证据文件里引用的 v5.1.1 基准代码，不引入新数值。
"""

from __future__ import annotations

SEMESTER_TOOLTIP = "切换学期"
DELETE_REVIEW_TOOLTIP = "删除复习任务"
REVIEW_DIALOG_ICON = "addTask"
TRIAL_GPA_DIALOG_ICON = "calculate"
SEMESTER_TRIGGER_RADIUS = 11
SEMESTER_MENU_RADIUS = 13
SEMESTER_MENU_OFFSET_Y = 44
SEMESTER_MAX_WIDTH = 400
COURSE_TYPE_LABEL = "课程类型"
COURSE_TYPE_TOOLTIP = "课程性质"
COURSE_TYPE_TRIGGER_RADIUS = 10

SEGMENT_ITEMS = [
    {"value": {"field": "segRate76ReqEarned"}, "tone": "accent"},
    {"value": {"field": "segRate76ReqPending"}, "tone": "accent", "alpha": 0.2},
    {"value": {"field": "segRate76EleEarned"}, "tone": "success"},
    {
        "value": {"field": "segRate76ElePending"},
        "tone": "success",
        "alpha": 0.2,
    },
]


def _pages(views_document: dict) -> dict:
    pages = views_document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    return pages


def _page(pages: dict, page_id: str) -> dict:
    page = pages.get(page_id)
    if not isinstance(page, dict):
        raise SystemExit(f"缺少页面 {page_id}")
    return page


def _walk(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from _walk(value)


def _insert_after(node: dict, anchor: str, key: str, value: object) -> None:
    if node.get(key) == value:
        return
    rebuilt: dict = {}
    placed = False
    for name, item in node.items():
        if name == key:
            continue
        rebuilt[name] = item
        if name == anchor:
            rebuilt[key] = value
            placed = True
    if not placed:
        rebuilt[key] = value
    node.clear()
    node.update(rebuilt)


def _insert_block_after(node: dict, anchor: str, block: dict) -> None:
    for key in reversed(list(block)):
        _insert_after(node, anchor, key, block[key])


def _icon(
    pages: dict,
    page_id: str,
    old_name: str,
    old_size: int,
    old_tone: str,
    new_name: str,
    new_size: int | None,
    label: str,
) -> str:
    page = _page(pages, page_id)
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "icon"
        and node.get("name") == old_name
        and node.get("size") == old_size
        and node.get("tone") == old_tone
    ]
    if len(hits) != 1:
        applied = [
            node
            for node in _walk(page)
            if node.get("type") == "icon" and node.get("name") == new_name
        ]
        if applied and not hits:
            raise SystemExit(f"{label} 图标已是 {new_name}，拒绝重复补丁")
        raise SystemExit(
            f"{label} 图标 {old_name}/{old_size}/{old_tone} 命中 {len(hits)} 个，应唯一"
        )
    node = hits[0]
    node["name"] = new_name
    if new_size is None:
        return f"{label} icon {old_name}->{new_name}"
    node["size"] = new_size
    return f"{label} icon {old_name}/{old_size}->{new_name}/{new_size}"


def _panel_right(
    pages: dict,
    page_id: str,
    predicate,
    value: float,
    expected: int,
    label: str,
) -> str:
    page = _page(pages, page_id)
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "panel" and predicate(node)
    ]
    if len(hits) != expected:
        raise SystemExit(f"{label} 命中 {len(hits)} 个面板，期望 {expected}")
    for node in hits:
        if node.get("paddingRight") == value:
            raise SystemExit(f"{label} paddingRight 已声明，拒绝重复补丁")
    for node in hits:
        _insert_after(node, "paddingLeft", "paddingRight", value)
    return f"{label} panel.paddingRight={value}（{expected} 处）"


def _text_metrics(
    pages: dict,
    page_id: str,
    predicate,
    block: dict,
    expected: int,
    label: str,
) -> str:
    page = _page(pages, page_id)
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "styledText" and predicate(node)
    ]
    if len(hits) != expected:
        raise SystemExit(f"{label} 命中 {len(hits)} 个文本节点，期望 {expected}")
    if all(
        all(node.get(key) == item for key, item in block.items()) for node in hits
    ):
        raise SystemExit(f"{label} 排版参数已声明，拒绝重复补丁")
    for node in hits:
        _insert_block_after(node, "fontSize", block)
    keys = "/".join(f"{key}={item}" for key, item in block.items())
    return f"{label} styledText 补 {keys}（{expected} 处）"


def _select(
    pages: dict,
    page_id: str,
    predicate,
    params: dict,
    expected: int,
    label: str,
    drop: tuple[str, ...] = (),
) -> str:
    page = _page(pages, page_id)
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "select" and predicate(node)
    ]
    if len(hits) != expected:
        raise SystemExit(f"{label} 命中 {len(hits)} 个 select，期望 {expected}")
    if all(
        all(node.get(key) == item for key, item in params.items()) for node in hits
    ):
        raise SystemExit(f"{label} select 参数已声明，拒绝重复补丁")
    for node in hits:
        for key in drop:
            node.pop(key, None)
        for key, item in params.items():
            node[key] = item
    keys = "/".join(f"{key}={item}" for key, item in params.items())
    dropped = f"（移除 {', '.join(drop)}）" if drop else ""
    return f"{label} select 补 {keys}{dropped}"


def _grade_empty_icon(pages: dict) -> str:
    """G-06：成绩空态图标按基准换 insights_outlined。"""
    return _icon(pages, "academics", "menuBook", 34, "neutral", "insightsOutlined", None, "G-06 成绩空态")


def _orphan_review_icon(pages: dict) -> str:
    """E-11：失效复习任务卡图标按基准换 event_busy_outlined。"""
    return _icon(pages, "academics", "event", 18, "warning", "eventBusy", None, "E-11 失效复习任务")


def _calendar_icons(pages: dict) -> str:
    """L-19/L-20：提醒铃铛与行首 event_available_rounded。"""
    row = _icon(pages, "calendar", "event", 15, "accent", "eventAvailable", None, "L-20 日程行首")
    bell = _icon(pages, "calendar", "schedule", 12, "muted", "notifications", None, "L-19 提醒铃铛")
    return f"{row}；{bell}"


def _plan_icon(pages: dict) -> str:
    """C-33：培养方案空态图标换 picture_as_pdf_outlined。

    基准给的是 48，宿主 V2IconSpec.size 的解析上限是 40（12..40），保留 40 不越界；
    这一档尺寸残差记在交付说明里，等宿主放宽 icon.size 再补。
    """
    return _icon(pages, "plan", "description", 40, "muted", "pictureAsPdf", None, "C-33 培养方案空态")


def _credit_plan_icon(pages: dict) -> str:
    """C-10 残留：教务培养方案要求面板图标换 rule_folder_outlined。"""
    return _icon(pages, "credit", "menuBook", 17, "accent", "ruleFolder", None, "C-10 培养方案要求")


def _review_delete_tooltip(pages: dict) -> str:
    """E-11：失效复习任务的删除按钮补基准 tooltip。"""
    page = _page(pages, "academics")
    hits = [
        node
        for node in _walk(page)
        if node.get("type") == "button"
        and node.get("label") == "删除"
        and node.get("action") == "removeReview"
    ]
    if len(hits) != 2:
        raise SystemExit(f"E-11 删除复习任务按钮命中 {len(hits)} 个，期望 2（失效卡 + 待完成行）")
    for node in hits:
        if node.get("tooltip") == DELETE_REVIEW_TOOLTIP:
            raise SystemExit("E-11 删除按钮 tooltip 已声明，拒绝重复补丁")
        if "tooltip" in node:
            raise SystemExit(f"E-11 删除按钮 tooltip 已被占用：{node.get('tooltip')}")
    for node in hits:
        node["tooltip"] = DELETE_REVIEW_TOOLTIP
    return f"E-11/E-14 删除按钮 tooltip={DELETE_REVIEW_TOOLTIP}（2 处）"


def _dialog_icons(pages: dict) -> str:
    """E-15/G-32：两个对话框入口补基准图标（add_task / calculate）。"""
    page = _page(pages, "academics")
    dialogs = {
        "addReview": ("E-15 安排复习", REVIEW_DIALOG_ICON),
        "trialGpa": ("G-32 绩点试算", TRIAL_GPA_DIALOG_ICON),
    }
    done = []
    for action, (label, icon) in dialogs.items():
        hits = [
            node
            for node in _walk(page)
            if node.get("type") == "dialog" and node.get("action") == action
        ]
        if len(hits) != 1:
            raise SystemExit(f"{label} 对话框命中 {len(hits)} 个，应唯一")
        node = hits[0]
        if node.get("icon") == icon:
            raise SystemExit(f"{label} 图标已声明，拒绝重复补丁")
        if "icon" in node:
            raise SystemExit(f"{label} 图标已被占用：{node.get('icon')}")
        node["icon"] = icon
        done.append(f"{label} icon={icon}")
    return "；".join(done)


def _hero_right_padding(pages: dict) -> str:
    """G-07：hero 卡基准 fromLTRB(16,12,16,12)。"""
    return _panel_right(
        pages,
        "academics",
        lambda node: node.get("tone") == "hero"
        and node.get("radius") == 18
        and node.get("padding") == 12
        and node.get("paddingLeft") == 16,
        16,
        1,
        "G-07 hero 卡",
    )


def _grade_row_right_padding(pages: dict) -> str:
    """G-52：成绩行卡基准 symmetric(horizontal 14, vertical 12)。"""
    return _panel_right(
        pages,
        "academics",
        lambda node: node.get("radius") == 13
        and node.get("padding") == 12
        and node.get("paddingLeft") == 14
        and node.get("borderToneField") == "cardBorder57",
        14,
        1,
        "G-52 成绩行卡",
    )


def _exam_card_right_padding(pages: dict) -> str:
    """E-24：考试卡基准 fromLTRB(14,12,12,12)。"""
    return _panel_right(
        pages,
        "academics",
        lambda node: node.get("radius") == 15
        and node.get("padding") == 10
        and node.get("paddingLeft") == 12
        and node.get("borderToneField") == "dayTone52",
        12,
        4,
        "E-24 考试卡",
    )


def _gpa_metrics(pages: dict) -> str:
    """G-12：36px 主绩点 height 1、letterSpacing -1.2、等宽数字。"""
    return _text_metrics(
        pages,
        "academics",
        lambda node: node.get("value") == "{{statsGpaText}}"
        and node.get("fontSize") == 36,
        {"letterSpacing": -1.2, "lineHeight": 1, "tabularFigures": True},
        1,
        "G-12 主绩点",
    )


def _score_metrics(pages: dict) -> str:
    """G-55：19px 分数 height 1.1 + 等宽数字。"""
    return _text_metrics(
        pages,
        "academics",
        lambda node: node.get("value") == {"field": "scoreDisplay"}
        and node.get("fontSize") == 19,
        {"lineHeight": 1.1, "tabularFigures": True},
        1,
        "G-55 成绩分数",
    )


def _exam_date_metrics(pages: dict) -> str:
    """E-24：日期块 14px 数字等宽，M/D 不再随字形抖动。"""
    return _text_metrics(
        pages,
        "academics",
        lambda node: node.get("value") == "{{dateShort}}"
        and node.get("fontSize") == 14,
        {"tabularFigures": True},
        8,
        "E-24 考试日期块",
    )


def _grade_semester_select(pages: dict) -> str:
    """G-08/G-17：成绩页学期胶囊的 tooltip、11/13 圆角、44 偏移与勾选加粗。"""
    return _select(
        pages,
        "academics",
        lambda node: node.get("bind") == "gradeSemesterOptions"
        and node.get("compact") is True,
        {
            "tooltip": SEMESTER_TOOLTIP,
            "triggerRadius": SEMESTER_TRIGGER_RADIUS,
            "menuRadius": SEMESTER_MENU_RADIUS,
            "menuOffsetY": SEMESTER_MENU_OFFSET_Y,
            "checkBold": True,
        },
        1,
        "G-08/G-17 成绩学期",
    )


def _exam_semester_select(pages: dict) -> str:
    """E-10：考试页学期选择器把浮动 label 迁成 tooltip，并转成成绩页同款胶囊。"""
    return _select(
        pages,
        "academics",
        lambda node: node.get("label") == SEMESTER_TOOLTIP
        and node.get("bind") == "examSemesterOptions",
        {
            "compact": True,
            "icon": "event",
            "tooltip": SEMESTER_TOOLTIP,
            "triggerRadius": SEMESTER_TRIGGER_RADIUS,
            "menuRadius": SEMESTER_MENU_RADIUS,
            "menuOffsetY": SEMESTER_MENU_OFFSET_Y,
            "checkBold": True,
            "maxWidth": SEMESTER_MAX_WIDTH,
        },
        1,
        "E-10 考试学期",
        drop=("label",),
    )


def _course_type_select(pages: dict) -> str:
    """G-44：课程性质 tooltip 与基准 10 圆角（保留 label 供激活态配色）。"""
    return _select(
        pages,
        "academics",
        lambda node: node.get("label") == COURSE_TYPE_LABEL,
        {
            "tooltip": COURSE_TYPE_TOOLTIP,
            "triggerRadius": COURSE_TYPE_TRIGGER_RADIUS,
        },
        1,
        "G-44 课程性质",
    )


def _credit_segment_bar(pages: dict) -> str:
    """C-14：四段改为必修已得/必修未得/选修已得/选修未得，未得段 20% 透明。"""
    page = _page(pages, "credit")
    bars = [
        node
        for node in _walk(page)
        if node.get("type") == "segmentBar" and node.get("height") == 7
    ]
    if len(bars) != 1:
        raise SystemExit(f"C-14 学分四段进度条命中 {len(bars)} 个，应唯一")
    bar = bars[0]
    if bar.get("items") == SEGMENT_ITEMS:
        raise SystemExit("C-14 四段段序已对齐，拒绝重复补丁")
    bar["items"] = [dict(item) for item in SEGMENT_ITEMS]
    return (
        "C-14 四段段序 必修已得(accent)/必修未得(accent@0.2)/"
        "选修已得(success)/选修未得(success@0.2)"
    )


def apply(views_document: dict) -> str:
    pages = _pages(views_document)
    summaries = [
        _grade_empty_icon(pages),
        _orphan_review_icon(pages),
        _calendar_icons(pages),
        _plan_icon(pages),
        _credit_plan_icon(pages),
        _review_delete_tooltip(pages),
        _dialog_icons(pages),
        _hero_right_padding(pages),
        _grade_row_right_padding(pages),
        _exam_card_right_padding(pages),
        _gpa_metrics(pages),
        _score_metrics(pages),
        _exam_date_metrics(pages),
        _grade_semester_select(pages),
        _exam_semester_select(pages),
        _course_type_select(pages),
        _credit_segment_bar(pages),
    ]
    return "; ".join(summaries)


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_97.py 调用")
