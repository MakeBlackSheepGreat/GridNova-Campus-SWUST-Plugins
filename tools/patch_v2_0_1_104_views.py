#!/usr/bin/env python3
"""0.1.104 views 补丁：A-20 字段内联动作 / A-23 提交进度 / E-08 分段下拉 / G-04 下拉总开关 / C-20 按学期汇总。

五组独立补丁，各自带重复应用守卫（已打过就拒跑，不做叠加）：

1. A-20（v5.1.1 `lib/ui/sources_page.dart:880-934`）：登录表单的动态码字段内联「发送」
   按钮。宿主协议 1.37.0 新增 `formSheet.fields[].action`（字段右侧内联按钮）与
   `actions[].width/height/loadingText`（解析期 56..240 / 32..88 / 1..24 字），
   本轮给三处登录/重申 sheet 的动态码字段指向既有的 `sendSmsCode` 动作，并按基准
   声明 116×52、发送中「发送中」；倒计时 60 秒与 `重新发送({{seconds}}s)` 沿用 .70 的既有声明。

2. A-23（`sources_page.dart:936-1041`）：登录 sheet 声明 `progressField`/
   `progressTextField`/`progressTextTemplate`，宿主 1.37.0 把 runFlow 的 onStep 实时
   写进这两个变量，面板据此渲染进度条与「提交中 x/y」。

3. E-08（`lib/ui/exams_page.dart:277-285`）：成绩页 `gradesSegment` 两段的下拉动作分开——
   「成绩」保持 `gradesSync`（`.93` 的单源成绩同步），「考试」绑既有的 `syncExamsLight`
   （`.70` 两个「同步考试」按钮用的同一流程，含登录态探测与验证码分支）。

4. G-04（`lib/ui/grades_page.dart:203-210`）：下拉受设置总开关控制。宿主 1.37.0 的插件
   上下文新增 `pullToRefresh`，声明 `pullRefreshAction`/`pullRefreshActions[].skipField`
   指向它即可在设置关闭时静默跳过（不执行动作、不弹错误、不装 RefreshIndicator）。
   分段声明优先于页面级，因此两处都写，避免「分段覆盖掉页面级跳过条件」。

5. C-20（v5.1.1 `lib/ui/credit_model.dart:114-154`）：学分页按学期汇总改由宿主
   `group_courses` 产出的分组模型供给（未安排置尾、其余倒序、带门数/学分/已修学分/
   全完成），视图侧把该模型渲染成通识/要求卡之后的「按学期汇总」列表。
   `groupedCollection` 不接受嵌套 `courses`，故汇总以独立列表呈现，见本轮报告。
"""

from __future__ import annotations

# A-20：登录 sheet 动态码字段与发送按钮（基准 sources_page.dart:880-934）。
CODE_FIELD_NAME = 'code'
SEND_ACTION = 'sendSmsCode'
SEND_BUTTON_WIDTH = 116
SEND_BUTTON_HEIGHT = 52
SEND_LOADING_TEXT = '发送中'
SEND_COUNTDOWN_SECONDS = 60

# A-23：登录 sheet 的实时进度绑定（宿主 1.37.0）。
PROGRESS_FIELD = 'submitProgress'
PROGRESS_TEXT_FIELD = 'submitProgressText'
PROGRESS_TEXT_TEMPLATE = '提交中 {{completed}}/{{total}}'

# E-08 / G-04：分段级下拉与总分开关。
ACADEMICS_PAGE = 'academics'
SEGMENT_ID = 'gradesSegment'
SEGMENT_GRADES = '成绩'
SEGMENT_EXAMS = '考试'
GRADES_SYNC_GROUP = 'gradesSync'
EXAMS_SYNC_ACTION = 'syncExamsLight'
PULL_SKIP_FIELD = 'pullToRefresh'

# E-28：临近考试高亮的边框透明度（基准 exams_page.dart:610-621）。
EXAM_BORDER_FIELD = "dayTone52"
EXAM_BORDER_ALPHA = 0.4
EXAM_CARD_RADIUS = 15

# C-20：学分页按学期汇总列表。
CREDIT_PAGE = 'credit'
CREDIT_SEMESTER_BIND = 'creditSemesterGroups'
CREDIT_SEMESTER_LIST_ID = 'creditSemesterGroupList'
CREDIT_SEMESTER_TITLE = '按学期汇总'
CREDIT_SEMESTER_EMPTY = '暂无学期信息'
CREDIT_SEMESTER_ALL_DONE = '全部已修'


def _pages(document: dict) -> dict:
    pages = document.get("pages")
    if not isinstance(pages, dict) or not pages:
        raise SystemExit("views 文档缺少 pages")
    return pages


def _walk(node: object, visit) -> None:
    if isinstance(node, dict):
        visit(node)
        for value in node.values():
            _walk(value, visit)
    elif isinstance(node, list):
        for value in node:
            _walk(value, visit)


def _children(node: dict) -> list:
    kids = node.get("children")
    return kids if isinstance(kids, list) else []


def _auth_login_sheets(pages: dict) -> list:
    """登录/重申三处 sheet：含动态码字段且声明了 sendSmsCode 动作。"""
    auth = pages.get("auth")
    if not isinstance(auth, dict):
        raise SystemExit("缺少 auth 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") != "formSheet":
            return
        fields = node.get("fields")
        actions = node.get("actions")
        if not isinstance(fields, list) or not isinstance(actions, list):
            return
        has_code = any(
            isinstance(field, dict) and field.get("name") == CODE_FIELD_NAME
            for field in fields
        )
        has_send = any(
            isinstance(action, dict) and action.get("action") == SEND_ACTION
            for action in actions
        )
        if has_code and has_send:
            hits.append(node)

    _walk(auth, visit)
    if not hits:
        raise SystemExit("A-20 未找到登录表单")
    return hits


def _patch_login_inline_send(pages: dict) -> str:
    """A-20：动态码字段内联 116×52 发送按钮，加载态「发送中」。"""
    sheets = _auth_login_sheets(pages)
    touched = 0
    for sheet in sheets:
        actions = sheet["actions"]
        send = None
        for action in actions:
            if isinstance(action, dict) and action.get("action") == SEND_ACTION:
                send = action
                break
        if send is None:
            raise SystemExit("A-20 登录 sheet 缺少动作 " + SEND_ACTION)
        if any(key in send for key in ("width", "height", "loadingText")):
            raise SystemExit("A-20 发送动作已声明按钮尺寸，拒绝重复补丁")
        if send.get("countdownSeconds") != SEND_COUNTDOWN_SECONDS:
            raise SystemExit("A-20 倒计时口径变化：" + repr(send.get("countdownSeconds")))
        code_field = None
        for field in sheet["fields"]:
            if isinstance(field, dict) and field.get("name") == CODE_FIELD_NAME:
                code_field = field
                break
        if code_field is None:
            raise SystemExit("A-20 登录 sheet 缺少动态码字段")
        if code_field.get("action") is not None:
            raise SystemExit("A-20 动态码字段已内联动作，拒绝重复补丁")
        # 基准 sources_page.dart:880-934 的字段口径（不改，只断言）。
        if code_field.get("maxLength") != 8 or code_field.get("hint") != "6 位动态码":
            raise SystemExit("A-20 动态码字段口径变化：" + repr(code_field))
        if code_field.get("prefixIcon") != "password":
            raise SystemExit("A-20 动态码字段前缀图标变化：" + repr(code_field.get("prefixIcon")))
        code_field["action"] = SEND_ACTION
        send["width"] = SEND_BUTTON_WIDTH
        send["height"] = SEND_BUTTON_HEIGHT
        send["loadingText"] = SEND_LOADING_TEXT
        touched += 1
    return (
        "A-20 " + str(touched) + " 处登录表单的动态码字段内联 "
        + SEND_ACTION
        + "（" + str(SEND_BUTTON_WIDTH) + "×" + str(SEND_BUTTON_HEIGHT)
        + " + 「" + SEND_LOADING_TEXT + "」加载态，宿主 1.37.0）"
    )


def _patch_login_submit_progress(pages: dict) -> str:
    """A-23：登录 sheet 声明实时进度字段与文案模板。"""
    sheets = _auth_login_sheets(pages)
    touched = 0
    for sheet in sheets:
        if any(key in sheet for key in ("progressField", "progressTextField", "progressTextTemplate")):
            raise SystemExit("A-23 登录 sheet 已声明进度字段，拒绝重复补丁")
        sheet["progressField"] = PROGRESS_FIELD
        sheet["progressTextField"] = PROGRESS_TEXT_FIELD
        sheet["progressTextTemplate"] = PROGRESS_TEXT_TEMPLATE
        touched += 1
    return (
        "A-23 " + str(touched) + " 处登录表单声明 progressField="
        + PROGRESS_FIELD + " / progressTextField=" + PROGRESS_TEXT_FIELD
        + " / 模板「" + PROGRESS_TEXT_TEMPLATE + "」（宿主 1.37.0）"
    )


def _patch_academics_pull(pages: dict) -> str:
    """E-08 分段级下拉 + G-04 下拉总开关。"""
    academics = pages.get(ACADEMICS_PAGE)
    if not isinstance(academics, dict):
        raise SystemExit("缺少 " + ACADEMICS_PAGE + " 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") == "segmented" and node.get("id") == SEGMENT_ID:
            hits.append(node)

    _walk(academics, visit)
    if len(hits) != 1:
        raise SystemExit("E-08 成绩页分段节点应唯一，实际 " + str(len(hits)) + " 处")
    node = hits[0]
    options = node.get("options")
    if options != [SEGMENT_GRADES, SEGMENT_EXAMS]:
        raise SystemExit("E-08 分段文案变化：" + repr(options))
    if "pullRefreshActions" in node:
        raise SystemExit("E-08 分段节点已声明下拉动作，拒绝重复补丁")
    node["pullRefreshActions"] = {
        SEGMENT_GRADES: {"action": GRADES_SYNC_GROUP, "skipField": PULL_SKIP_FIELD},
        SEGMENT_EXAMS: {"action": EXAMS_SYNC_ACTION, "skipField": PULL_SKIP_FIELD},
    }
    raw_pull = academics.get("pullRefreshAction")
    if isinstance(raw_pull, dict):
        raise SystemExit("G-04 页面级下拉已改成对象形态，拒绝重复补丁")
    if raw_pull != GRADES_SYNC_GROUP:
        raise SystemExit("G-04 页面级下拉动作变化：" + repr(raw_pull))
    academics["pullRefreshAction"] = {
        "action": GRADES_SYNC_GROUP,
        "skipField": PULL_SKIP_FIELD,
    }
    return (
        "E-08 「" + SEGMENT_EXAMS + "」分段下拉绑 " + EXAMS_SYNC_ACTION
        + "，「" + SEGMENT_GRADES + "」保持 " + GRADES_SYNC_GROUP
        + "；G-04 页面级与分段级均声明 skipField=" + PULL_SKIP_FIELD
    )


def _credit_card_column(pages: dict) -> list:
    credit = pages.get(CREDIT_PAGE)
    if not isinstance(credit, dict):
        raise SystemExit("缺少 " + CREDIT_PAGE + " 页面")
    root = credit.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit("C-20 学分页根节点非 column")
    card = _children(root)[1]
    column = _children(_children(card)[0])[3]
    if not isinstance(column, dict) or column.get("type") != "column":
        raise SystemExit("C-20 培养方案卡结构变化")
    return column


def _build_semester_summary() -> dict:
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 14,
        "padding": 14,
        "gap": 6,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [0, 1],
                "children": [
                    {"type": "icon", "name": "schedule", "size": 17, "tone": "accent"},
                    {"type": "styledText", "value": CREDIT_SEMESTER_TITLE, "style": "subtitle", "align": "start", "fontSize": 14},
                ],
            },
            {
                "type": "styledText",
                "value": "按培养方案建议学期归组，未安排学期的课程排在最后。",
                "style": "caption",
                "align": "start",
                "color": "muted",
                "fontSize": 10.5,
            },
            {
                "type": "collection",
                "id": CREDIT_SEMESTER_LIST_ID,
                "bind": CREDIT_SEMESTER_BIND,
                "titleField": "semester",
                "emptyText": CREDIT_SEMESTER_EMPTY,
                "hideWhenEmpty": True,
                "itemBottomPadding": 8,
                "listPaddingLeft": 0,
                "listPaddingTop": 4,
                "listPaddingRight": 0,
                "listPaddingBottom": 0,
                "item": {
                    "type": "row",
                    "alignment": "center",
                    "gap": 8,
                    "flex": [1, 0, 0],
                    "children": [
                        {
                            "type": "styledText",
                            "value": {"field": "semester"},
                            "style": "body",
                            "align": "start",
                            "fontSize": 12.5,
                            "maxLines": 1,
                        },
                        {
                            "type": "when",
                            "var": "allCompleted",
                            "varEquals": True,
                            "children": [
                                {
                                    "type": "styledText",
                                    "value": CREDIT_SEMESTER_ALL_DONE,
                                    "style": "caption",
                                    "align": "end",
                                    "color": "success",
                                    "fontSize": 10.5,
                                    "maxLines": 1,
                                }
                            ],
                        },
                        {
                            "type": "styledText",
                            "value": "{{count}} 门 · {{creditText}} 学分",
                            "style": "caption",
                            "align": "end",
                            "color": "muted",
                            "fontSize": 10.5,
                            "maxLines": 1,
                        },
                    ],
                },
            },
        ],
    }


def _patch_credit_semester_summary(pages: dict) -> str:
    """C-20：学分页把 group_courses 的分组模型渲染成按学期汇总列表。"""
    column = _credit_card_column(pages)
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("bind") == CREDIT_SEMESTER_BIND or node.get("id") == CREDIT_SEMESTER_LIST_ID:
            hits.append(node)

    _walk(pages[CREDIT_PAGE], visit)
    if hits:
        raise SystemExit("C-20 按学期汇总已存在，拒绝重复补丁")
    kids = _children(column)
    index = None
    for position, child in enumerate(kids):
        if isinstance(child, dict) and child.get("type") == "groupedCollection":
            index = position
            break
    if index is None:
        raise SystemExit("C-20 未找到学分页三维度分组列表")
    kids.insert(index, _build_semester_summary())
    return (
        "C-20 学分页在三维度分组之前补「" + CREDIT_SEMESTER_TITLE + "」列表"
        + "（bind=" + CREDIT_SEMESTER_BIND + "，未安排置尾/学期倒序/门数·学分·已修汇总）"
    )


def _patch_exam_border_alpha(pages: dict) -> str:
    """E-28：4 张考试卡的边框透明度按基准声明 0.4（宿主 1.38.0 的 panel.borderAlpha）。"""
    academics = pages.get(ACADEMICS_PAGE)
    if not isinstance(academics, dict):
        raise SystemExit("缺少 " + ACADEMICS_PAGE + " 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") == "panel" and node.get("borderToneField") == EXAM_BORDER_FIELD:
            hits.append(node)

    _walk(academics, visit)
    if len(hits) != 4:
        raise SystemExit("E-28 考试卡片应 4 张，实际 " + str(len(hits)) + " 张")
    for node in hits:
        if "borderAlpha" in node:
            raise SystemExit("E-28 考试卡已声明 borderAlpha，拒绝重复补丁")
        if node.get("radius") != EXAM_CARD_RADIUS:
            raise SystemExit("E-28 考试卡圆角变化：" + repr(node.get("radius")))
        node["borderAlpha"] = EXAM_BORDER_ALPHA
    return (
        "E-28 4 张考试卡声明 borderAlpha=" + str(EXAM_BORDER_ALPHA)
        + "（基准 exams_page.dart:619 的 warning.withValues(alpha: 0.4)，宿主 1.38.0）"
    )


def apply(document: dict) -> str:
    pages = _pages(document)
    summaries = [
        _patch_login_inline_send(pages),
        _patch_login_submit_progress(pages),
        _patch_academics_pull(pages),
        _patch_credit_semester_summary(pages),
        _patch_exam_border_alpha(pages),
    ]
    return "；".join(summaries)

