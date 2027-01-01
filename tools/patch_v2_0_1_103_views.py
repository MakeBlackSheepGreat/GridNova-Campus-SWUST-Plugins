#!/usr/bin/env python3
"""0.1.103 views 补丁：H-26 保存失败文案 / C-08 过期提示「同步」按钮 / C-35 缓存 issue 提示。

三组独立补丁，各自带重复应用守卫（已打过就拒跑，不做叠加）：

1. H-26（v5.1.1 `lib/ui/campus_hub_page.dart:336-343`）：管理弹窗保存失败时基准给
   「综合页设置保存失败，请重试」。宿主协议 1.36.0 新增 `manage.failureText`
   （`lib/plugins/runtime/declarative_views_v2.dart:577`、渲染期
   `declarative_page.dart:1057`），制品声明后由宿主逐字展示；0.1.101 那条「保存链路写后
   回读 + 断言文案」的制品断言保留，两条通道并存作为双保险。

2. C-08（v5.1.1 `lib/ui/credit_page.dart:1094-1167`）：基准的过期提示条除文案外还有
   「同步」文本按钮，忙碌态转圈、结果由 SnackBar 展示。0.1.64 曾声明过该按钮，`.76`
   重排学分页时被去掉；本轮把按钮补回提示条内，动作直接指向学分页既有的
   `sourceSync.fullSync` 组（`.64` 起就有的三源全量，`.95` 扩到 12 项），忙碌态复用
   宿主在数据源组前后写的 `syncBusy`，结果提示沿用组结束时宿主的 `_showSyncFeedback`。

3. C-35（v5.1.1 `lib/ui/plan_page.dart:82-86`）：已缓存方案但 `issue` 非空时，基准在
   正文最上方显示「$issue，以下为上次成功解析的内容。」。0.1.102 只把 `planIssueText`
   用在「没有方案」的空态里，有方案时完全不渲染该提示；本轮补一条 `when` 分支。
"""

from __future__ import annotations

# H-26：基准 `campus_hub_page.dart:339` 的 SnackBar 文案。
HUB_FAILURE_TEXT = "综合页设置保存失败，请重试"

# C-08：基准 `credit_page.dart:1145-1148` 的提示正文（模板变量由 refreshCredit 提供）。
CREDIT_STALE_TEXT = (
    "有 {{creditStaleCount}} 门课没有建议学期。"
    "教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。"
)
CREDIT_SYNC_GROUP = "fullSync"
CREDIT_SYNC_LABEL = "同步"
SYNC_BUSY_VAR = "syncBusy"
SYNC_BUTTON_HEIGHT = 32

# C-35：基准 `plan_page.dart:84` 的插值模板。
PLAN_ISSUE_TEMPLATE = "{{planIssueText}}，以下为上次成功解析的内容。"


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


def _patch_hub_failure_text(pages: dict) -> str:
    hub = pages.get("hub")
    if not isinstance(hub, dict):
        raise SystemExit("缺少 hub 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") == "manage":
            hits.append(node)

    _walk(hub, visit)
    if len(hits) != 1:
        raise SystemExit("H-26 综合页管理节点应唯一，实际 " + str(len(hits)) + " 处")
    node = hits[0]
    if node.get("action") != "saveHub":
        raise SystemExit("H-26 管理节点动作非 saveHub：" + repr(node.get("action")))
    if "failureText" in node:
        raise SystemExit("H-26 管理节点已声明 failureText，拒绝重复补丁")
    node["failureText"] = HUB_FAILURE_TEXT
    return "H-26 管理弹窗保存失败声明 failureText=「" + HUB_FAILURE_TEXT + "」（宿主 1.36.0）"


def _build_sync_button() -> dict:
    return {
        "type": "button",
        "label": CREDIT_SYNC_LABEL,
        "action": CREDIT_SYNC_GROUP,
        "tone": "surface",
        "height": SYNC_BUTTON_HEIGHT,
        "loadingField": SYNC_BUSY_VAR,
        "disabledField": SYNC_BUSY_VAR,
    }


def _patch_credit_stale_sync(pages: dict) -> str:
    credit = pages.get("credit")
    if not isinstance(credit, dict):
        raise SystemExit("缺少 credit 页面")
    groups = credit.get("sourceSync")
    if not isinstance(groups, dict) or not isinstance(groups.get(CREDIT_SYNC_GROUP), list):
        raise SystemExit("C-08 学分页缺少 sourceSync." + CREDIT_SYNC_GROUP)
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") != "row":
            return
        for child in _children(node):
            if isinstance(child, dict) and child.get("value") == CREDIT_STALE_TEXT:
                hits.append(node)
                return

    _walk(credit, visit)
    if len(hits) != 1:
        raise SystemExit("C-08 过期提示行应唯一，实际 " + str(len(hits)) + " 处")
    row = hits[0]
    kids = _children(row)
    if len(kids) != 2:
        raise SystemExit("C-08 过期提示行形状变化（已打过补丁？）")
    if not isinstance(kids[0], dict) or kids[0].get("type") != "icon":
        raise SystemExit("C-08 提示行首个子节点不再是 icon：" + repr(kids[0]))
    if not isinstance(kids[1], dict) or kids[1].get("value") != CREDIT_STALE_TEXT:
        raise SystemExit("C-08 提示正文位置变化：" + repr(kids[1]))
    if row.get("flex") != [0, 1]:
        raise SystemExit("C-08 提示行 flex 非预期：" + repr(row.get("flex")))
    row["children"].append(_build_sync_button())
    row["flex"] = [0, 1, 0]
    return "C-08 过期提示条补「同步」按钮（sourceSync." + CREDIT_SYNC_GROUP + " + syncBusy 忙碌态）"


def _patch_plan_cached_issue(pages: dict) -> str:
    plan = pages.get("plan")
    if not isinstance(plan, dict):
        raise SystemExit("缺少 plan 页面")
    hits: list = []

    def visit(node: dict) -> None:
        if node.get("type") != "when":
            return
        if node.get("var") != "planPdfHasAny" or node.get("varEquals") is not True:
            return
        # 已缓存方案分支的根是 column（空态分支的根是 padding）；卡片内部还有
        # 一处同条件的小分支，按根节点类型把它排除在候选之外。
        kids = _children(node)
        if not kids or not isinstance(kids[0], dict):
            return
        if kids[0].get("type") != "column":
            return
        hits.append(node)

    _walk(plan, visit)
    if len(hits) != 1:
        raise SystemExit("C-35 已缓存方案分支应唯一，实际 " + str(len(hits)) + " 处")
    holder = hits[0]
    column = _children(holder)[0]
    inner = _children(column)
    if not inner:
        raise SystemExit("C-35 已缓存方案分支为空")
    for child in inner:
        if isinstance(child, dict) and child.get("var") == "planIssueText":
            raise SystemExit("C-35 已存在 planIssueText 提示节点，拒绝重复补丁")
    column["children"].insert(
        0,
        {
            "type": "when",
            "var": "planIssueText",
            "varNotEquals": "",
            "children": [
                {
                    "type": "styledText",
                    "value": PLAN_ISSUE_TEMPLATE,
                    "style": "body",
                    "align": "start",
                }
            ],
        },
    )
    return "C-35 已缓存方案且 planIssueText 非空时，正文最上方显示「{{planIssueText}}，以下为上次成功解析的内容。」"


def apply(document: dict) -> str:
    pages = _pages(document)
    summaries = [
        _patch_hub_failure_text(pages),
        _patch_credit_stale_sync(pages),
        _patch_plan_cached_issue(pages),
    ]
    return "；".join(summaries)
