#!/usr/bin/env python3
"""幂等修补 0.1.45 ``views.json``（由 ``build_v2_0_1_45.py --views-patch`` 调用）。

只修改 ``academics`` 与 ``calendar`` 两个页面：

- ``calendar``：
  - 移除页内重复的返回按钮（``routes.back`` 已由宿主 AppBar 返回键承担）；
  - 我的日程列表 ``bind`` 改为流程输出的 ``calendarAgenda``，时间行显示
    ``dayText`` / ``startHm`` / ``endHm``，不再展示 ``startAt`` ISO 原始时间。
- ``academics``：
  - 校验已继承 0.1.43 的 ``setGradeSemester`` 下拉（若基线未含则明确报错，提示先重建 .44）；
  - 在考试分段内接入 ``examsSorted``（按开始时间升序、时间待定排最后）与
    ``examUpcoming21`` / ``examUpcoming21Count``（未来 21 天 + 进行中窗口）；
  - 保留 ``plan`` 页及所有其他页面/未知节点原样不动。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_45_views.py --target <0.1.45目录>
"""

from __future__ import annotations

import argparse
import copy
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


def _assert_nonempty_children(node: object, path: str) -> None:
    if isinstance(node, dict):
        if isinstance(node.get("children"), list) and not node["children"]:
            raise SystemExit(f"{path} 存在空 children 容器")
        for key, value in node.items():
            _assert_nonempty_children(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            _assert_nonempty_children(item, f"{path}[{index}]")


def patch_calendar(views: dict) -> None:
    page = views["pages"]["calendar"]
    root_children = page["root"]["children"]
    # 页内 action == 'back' 按钮与 AppBar 返回按钮重复，移除；routes.back 保留。
    page["root"]["children"] = [
        child
        for child in root_children
        if not (isinstance(child, dict) and child.get("action") == "back")
    ]
    if not page["root"]["children"]:
        raise SystemExit("calendar.root.children 移除返回按钮后为空")

    list_node = next(
        (
            node
            for node in _walk(page["root"])
            if isinstance(node, dict) and node.get("id") == "calendarEventsList"
        ),
        None,
    )
    if list_node is None:
        raise SystemExit("calendar 缺少 calendarEventsList 列表")

    list_node["bind"] = "calendarAgenda"
    list_node["emptyText"] = "暂无日程数据。"
    list_node["searchFields"] = ["title", "location"]
    list_node["sorts"] = [{"label": "日期", "field": "dayText"}]
    list_node["item"] = {
        "type": "panel",
        "tone": "surface",
        "padding": 12,
        "gap": 4,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "flex": [4, 1],
                "children": [
                    {
                        "type": "styledText",
                        "value": {"field": "title"},
                        "style": "subtitle",
                        "maxLines": 1,
                    },
                    {
                        "type": "badge",
                        "label": "{{dayText}}",
                        "tone": "warm",
                    },
                ],
            },
            {
                "type": "row",
                "alignment": "center",
                "gap": 6,
                "children": [
                    {
                        "type": "styledText",
                        "value": "{{startHm}}",
                        "style": "caption",
                        "color": "accent",
                    },
                    {
                        "type": "when",
                        "var": "endHm",
                        "varNotEquals": "",
                        "children": [
                            {
                                "type": "styledText",
                                "value": "至 {{endHm}}",
                                "style": "caption",
                                "color": "muted",
                            }
                        ],
                    },
                ],
            },
            {
                "type": "when",
                "var": "location",
                "varNotEquals": "",
                "children": [
                    {
                        "type": "styledText",
                        "value": {"field": "location"},
                        "style": "body",
                    }
                ],
            },
            {
                "type": "when",
                "var": "examMissing",
                "varEquals": True,
                "children": [
                    {
                        "type": "tag",
                        "label": "关联考试已变更，请核对时间",
                        "tone": "warning",
                    }
                ],
            },
        ],
    }
    # 确保列表项里不再引用 ISO startAt / endAt 字段。
    item_json = json.dumps(list_node["item"], ensure_ascii=False)
    for forbidden in ("startAt", "endAt"):
        if forbidden in item_json:
            raise SystemExit(f"calendarAgenda item 仍引用原始字段 {forbidden}")


def patch_academics(views: dict) -> None:
    page = views["pages"]["academics"]
    actions = page.get("actions") or {}
    if actions.get("setGradeSemester") != "setGradeSemester":
        raise SystemExit(
            "0.1.45 基线尚未包含 0.1.43 的 setGradeSemester；请先用最终 0.1.43 重建 0.1.44 与 0.1.45"
        )
    selects = [
        node
        for node in _walk(page["root"])
        if isinstance(node, dict)
        and node.get("type") == "select"
        and node.get("action") == "setGradeSemester"
    ]
    if len(selects) != 1:
        raise SystemExit(f"成绩页学期下拉数量异常：{len(selects)}")

    exams_when = next(
        (
            node
            for node in page["root"]["children"]
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("segment") == "gradesSegment"
            and node.get("equals") == 1
        ),
        None,
    )
    if exams_when is None:
        raise SystemExit("academics 缺少考试分段 when")

    # 找到 hasAnyExam == true 的容器列。
    exam_body = None
    for node in exams_when["children"]:
        if (
            isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("var") == "hasAnyExam"
            and node.get("varEquals") is True
        ):
            exam_body = node["children"][0]
            break
    if not isinstance(exam_body, dict) or exam_body.get("type") != "column":
        raise SystemExit("academics 未找到考试内容 column")

    # 模板取现有 examUpcomingList 的 item，保证 exam_overview 字段全部可用。
    template_item = next(
        (
            copy.deepcopy(node["item"])
            for node in _walk(exam_body)
            if isinstance(node, dict) and node.get("id") == "examUpcomingList"
        ),
        None,
    )
    if template_item is None:
        raise SystemExit("academics 缺少 examUpcomingList 作为卡片模板")

    # 21 天窗口卡片（collapsible 协议不支持 id 键，幂等按 title 判断；collection 用 bind 定位）。
    for node in _walk(exam_body):
        if (
            isinstance(node, dict)
            and node.get("type") == "collapsible"
            and node.get("title") in ("未来 21 天与进行中", "全部考试（按时间升序）")
        ):
            node.pop("id", None)
        if (
            isinstance(node, dict)
            and node.get("type") == "collection"
            and node.get("bind") in ("examUpcoming21", "examsSorted")
        ):
            node.pop("id", None)
    if not any(
        isinstance(node, dict) and node.get("bind") == "examUpcoming21"
        for node in _walk(exam_body)
    ):
        panel = {
            "type": "collapsible",
            "title": "未来 21 天与进行中",
            "subtitle": "共 {{examUpcoming21Count}} 场",
            "initiallyExpanded": True,
            "children": [
                {
                    "type": "collection",
                    "bind": "examUpcoming21",
                    "titleField": "courseName",
                    "emptyText": "未来 21 天暂无考试",
                    "item": template_item,
                }
            ],
        }
        # 插在学期下拉之后、无效复习任务列表之前。
        insert_at = 1 if exam_body["children"] else 0
        exam_body["children"].insert(insert_at, panel)

    # 完整升序列表（E-34：按 startsAtIso 升序，时间待定排最后）放进折叠卡，避免与四分组重复铺屏。
    if not any(
        isinstance(node, dict) and node.get("bind") == "examsSorted"
        for node in _walk(exam_body)
    ):
        sorted_panel = {
            "type": "collapsible",
            "title": "全部考试（按时间升序）",
            "subtitle": "时间待定排最后",
            "initiallyExpanded": False,
            "children": [
                {
                    "type": "collection",
                    "bind": "examsSorted",
                    "titleField": "courseName",
                    "searchHint": "搜索考试课程",
                    "searchFields": ["courseName", "location"],
                    "emptyText": "暂无考试记录",
                    "item": template_item,
                }
            ],
        }
        exam_body["children"].append(sorted_panel)

    _assert_nonempty_children(page, "pages.academics")


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    patch_calendar(views)
    patch_academics(views)
    _assert_nonempty_children(views["pages"]["calendar"], "pages.calendar")
    text = json.dumps(views, ensure_ascii=False, indent=2) + "\n"
    views_path.write_text(text, encoding="utf-8", newline="\n")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.45 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
