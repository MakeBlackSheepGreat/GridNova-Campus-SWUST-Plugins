#!/usr/bin/env python3
"""0.1.107 views 补丁：数据源卡「半成功留空洞 + 错误文案重复」两处 UI 缺陷。

缺陷一（空洞）：`auth` 页三张数据源卡（新教务 `jwglxt` / 实验教务 `aexp` / 老教务
`matrix`）的正文只有四条 `when`：syncing / failed / offline / needsLogin。
`partial`（部分成功）一条都不命中，卡片只剩标题行，却仍按「标题行 + 4 条分支」的
高度撑开（宿主旧实现里未命中的 `when` 返回零尺寸占位，但仍各领一份 8dp 的 `gap`），
真机上就是副标题下方那一段没有任何节点的空白。

缺陷二（重复）：卡片副标题直接绑 `{{XStatusDetail}}`，与失败 / 离线 / 需登录提示块
里的同一个 `{{XStatusDetail}}` 同源同文案——同一句话在一张卡里出现两次。

修法（纯 views，0 步流程改动）：

1. 删掉三张卡 `switchRow` 的 `subtitle`。错误详情从此只出现在提示块里；标题行取
   而代之的是「状态徽标」。
2. 给 `none` / `success` 两个**没有提示块**的状态各加一条 `caption` 详情行，保持
   「非错误状态下卡片照旧显示这一路数据源的详情文本」，只是从标题行下方挪到卡片
   正文（间距 8、左对齐、12.5px），信息量不变。
3. 给三张卡各补一条 `partial` 提示块（`最近错误 · 部分数据未获取` + 详情），
   「部分成功」不再只有标题行。

为什么不改 `flows.json`：`refreshSources` 已有 127 步，宿主解析上限是
`steps 须为 1..128 项数组`（`lib/plugins/runtime/declarative_flow_parse_part.dart`），
再加三步以上就会把整个流程打成 FLOW_INVALID。所以副标题的「按状态置空」只能在
views 侧用状态分支表达，`flows.json` 本轮逐字节不变（由构建脚本核对）。

幂等守卫：卡片已有 `partial` 分支、或 `switchRow` 已没有 `subtitle` 时直接抛
SystemExit。
"""

from __future__ import annotations

SOURCES = (
    ("jwglxt", (6,)),
    ("aexp", (7,)),
    ("matrix", (8, 2)),
)
BLOCK_STATES = ("syncing", "failed", "offline", "needsLogin")
PARTIAL_TITLE = "最近错误 · 部分数据未获取"


def _card(root: dict, path: tuple) -> dict:
    node = root
    for step in path:
        children = node.get("children")
        if not isinstance(children, list) or step >= len(children):
            raise SystemExit("auth/root 定位失败：缺少 children[" + str(step) + "]")
        node = children[step]
    if not isinstance(node, dict) or node.get("type") != "panel":
        raise SystemExit(
            "auth/root 定位到的节点不是 panel：" + repr(node.get("type"))
        )
    return node


def _switch_row_index(card: dict, key: str) -> int:
    children = card.get("children")
    if not isinstance(children, list):
        raise SystemExit(key + " 卡缺少 children")
    for index, child in enumerate(children):
        if isinstance(child, dict) and child.get("type") == "switchRow":
            return index
    raise SystemExit(key + " 卡缺少 switchRow 标题行")


def _state_whens(card: dict, key: str) -> list:
    field = key + "EffectiveCode"
    found = []
    for child in card.get("children", []):
        if not isinstance(child, dict) or child.get("type") != "when":
            continue
        if child.get("var") == field:
            found.append(child)
    if not found:
        raise SystemExit(key + " 卡缺少 " + field + " 分支")
    return found


def _detail_when(key: str, state: str) -> dict:
    return {
        "type": "when",
        "var": key + "EffectiveCode",
        "varEquals": state,
        "children": [
            {
                "type": "styledText",
                "value": "{{" + key + "StatusDetail}}",
                "style": "caption",
                "maxLines": 2,
            }
        ],
    }


def _partial_when(key: str) -> dict:
    return {
        "type": "when",
        "var": key + "EffectiveCode",
        "varEquals": "partial",
        "children": [
            {
                "type": "panel",
                "tone": "neutral",
                "radius": 10,
                "padding": 8,
                "gap": 2,
                "children": [
                    {
                        "type": "styledText",
                        "value": PARTIAL_TITLE,
                        "style": "caption",
                        "color": "warning",
                    },
                    {
                        "type": "styledText",
                        "value": "{{" + key + "StatusDetail}}",
                        "style": "caption",
                        "maxLines": 3,
                    },
                ],
            }
        ],
    }


def apply(document: dict) -> str:
    pages = document.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    auth = pages.get("auth")
    if not isinstance(auth, dict):
        raise SystemExit("views 文档缺少 auth 页")
    root = auth.get("root")
    if not isinstance(root, dict) or root.get("type") != "column":
        raise SystemExit("auth 页 root 不是 column")
    touched = []
    for key, path in SOURCES:
        card = _card(root, path)
        row_index = _switch_row_index(card, key)
        row = card["children"][row_index]
        detail = "{{" + key + "StatusDetail}}"
        subtitle = row.get("subtitle")
        if subtitle is None:
            raise SystemExit(key + " 卡已没有 subtitle，拒绝重复补丁")
        if subtitle != detail:
            raise SystemExit(
                key + " 卡副标题不是预期的 " + detail + "，实际 " + repr(subtitle)
            )
        states = [branch.get("varEquals") for branch in _state_whens(card, key)]
        if sorted(states) != sorted(BLOCK_STATES):
            raise SystemExit(key + " 卡的分支集合不是预期形状：" + repr(states))
        # 1) 标题行不再重复详情：错误详情只在提示块里出现一次。
        row.pop("subtitle")
        # 2) 没有提示块的状态（none / success）把详情挪到正文，信息量不变。
        added = [_detail_when(key, "none"), _detail_when(key, "success")]
        card["children"][row_index + 1 : row_index + 1] = added
        # 3) 半成功补一条提示块（放组尾），卡片不再只有标题行。
        card["children"].append(_partial_when(key))
        touched.append(
            key
            + "(subtitle -"
            + detail
            + ", 正文 +none/+success 详情行, 分支 +partial)"
        )
    return "数据源卡 " + "; ".join(touched)


if __name__ == "__main__":
    raise SystemExit("本文件由 build_v2_0_1_107.py 加载，不单独运行")