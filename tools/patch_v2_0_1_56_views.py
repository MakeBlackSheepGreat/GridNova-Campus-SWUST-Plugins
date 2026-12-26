#!/usr/bin/env python3
"""0.1.56 视图补丁：考试卡紧凑密度、无日期单行、临考高亮与 muted。

由 ``build_v2_0_1_56.py`` 默认调用，也可单独执行::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_56_views.py --target <0.1.56目录>

只修改 ``views.json`` 的 ``academics`` 页（gradesSegment==1 考试区与最近考试卡），
不改 ``flows.json``，原地幂等；成绩段、其余 8 个页面及 .52/.55 既有成果原样保留。

字段契约（``.55`` 已有 + ``.56`` ``examBadge52*`` 重映射输出）：
- ``dateShort``（无日期为 ``""``）、``weekdayName``、``weekText``；
- ``startMark52`` / ``endMark52`` / ``startTime`` / ``timeRange`` /
  ``examBatchText52`` 负责 E-29/E-30 时间三分支与批次；
- ``locationText52`` / ``placeLineText52`` 负责 E-31 地点行守卫与拼接
  （E-31 独立地点行在 .52 已接入，本版保留并压紧行距）；
- ``dayText`` / ``dayTone52`` 负责 E-32 状态角标（进行中/今天/1..3 天为
  ``warning``，>3 天为 ``neutral``；pending/finished 的 ``dayText`` 为空）；
- ``phase``、``titleTone56`` / ``dateTone56``（finished → ``muted``，其余 →
  ``onSurface`` / ``accent``）负责 E-33 已结束灰字；
- ``dayTone52`` 同时接 ``panel.borderToneField``（E-28）：宿主对非
  ``neutral`` 的 border tone 使用 warning 半透明描边，finished/pending 的
  ``dayTone52`` 恒为 ``neutral``，因此已结束与待确认不会触发预警边框。

宿主渲染约束（已核对 ``declarative_views_v2.dart`` / ``declarative_page.dart``）：
- 节点深度上限 12（``academics.root``=0，考试 collection=6，item=7）；
- ``row`` 的非 ``icon`` 子节点一律包 ``Expanded``（隐藏的 ``when`` 也会占位），
  所以 ``row`` 内不放条件 ``when``，只在 ``column``/``wrap`` 内放 ``when``；
- ``badge`` 不隐藏空 label，而 ``tag`` 在 label 为空时直接返回
  ``SizedBox.shrink``；本版角标用带 ``dayTone52`` 的 ``tag``，零空壳且高度更小；
- ``styledText`` 动态颜色必须写 ``color: {"field": "titleTone56"}``（解析为
  ``colorField``），不接受 ``"colorField"`` 裸键。
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

EXAM_COLLECTION_SPECS = {
    "examOngoingList": ("examOngoing", "暂无进行中的考试"),
    "examUpcomingList": ("examUpcoming", "暂无即将开始的考试"),
    "examPendingList": ("examPending", "暂无时间待确认的考试"),
    "examFinishedList": ("examFinished", "暂无已结束的考试"),
}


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


def _when(var: str, *, equals=None, not_equals=None, children: list) -> dict:
    node: dict = {"type": "when", "var": var}
    if equals is not None:
        node["varEquals"] = equals
    elif not_equals is not None:
        node["varNotEquals"] = not_equals
    else:
        raise ValueError("when 必须指定 equals 或 not_equals")
    node["children"] = children
    return node


def _compact_item_panel() -> dict:
    # E-27：无日期紧凑单行（圆角 11、schedule 图标、课程名单行省略、右侧「时间待定」）。
    # item(7) -> when(8) -> panel(9) -> row(10) -> icon/text(11)。
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 11,
        "padding": 8,
        "gap": 0,
        "children": [
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [1, 4, 1],
                "children": [
                    {
                        "type": "icon",
                        "name": "schedule",
                        "size": 14,
                        "tone": "neutral",
                    },
                    _text(
                        {"field": "courseName"},
                        "label",
                        color="muted",
                        maxLines=1,
                    ),
                    _text("时间待定", "tiny", color="muted", align="end"),
                ],
            }
        ],
    }


def _dated_item_panel() -> dict:
    # item(7) -> when(8) -> panel(9) -> 直接子节点(10) -> text/嵌套when(11) -> text(12)。
    # 时间三分支的三个 when 互斥且直接挂在卡片 panel 下，避开 wrap 多一层导致超深。
    return {
        "type": "panel",
        "tone": "surface",
        "radius": 15,
        "padding": 10,
        "gap": 3,
        "borderToneField": "dayTone52",
        "children": [
            {
                "type": "wrap",
                "spacing": 6,
                "runSpacing": 2,
                "children": [
                    _text(
                        {"field": "courseName"},
                        "label",
                        color={"field": "titleTone56"},
                        maxLines=1,
                    ),
                    {
                        "type": "tag",
                        "label": {"field": "dayText"},
                        "tone": "neutral",
                        "toneField": "dayTone52",
                    },
                ],
            },
            {
                "type": "wrap",
                "spacing": 6,
                "runSpacing": 1,
                "children": [
                    _text(
                        "{{dateShort}}",
                        "label",
                        color={"field": "dateTone56"},
                    ),
                    _text("{{weekdayName}}", "caption", color="muted"),
                    _when(
                        "weekText",
                        not_equals="",
                        children=[
                            _text(
                                "{{weekText}}",
                                "micro",
                                color={"field": "dateTone56"},
                            )
                        ],
                    ),
                    _when(
                        "examBatchText52",
                        not_equals="",
                        children=[
                            _text(
                                "{{examBatchText52}}",
                                "micro",
                                color="muted",
                            )
                        ],
                    ),
                ],
            },
            _when(
                "startMark52",
                equals="",
                children=[_text("时间待定", "caption", color="muted")],
            ),
            _when(
                "endMark52",
                not_equals="",
                children=[_text("{{timeRange}}", "caption")],
            ),
            _when(
                "startMark52",
                not_equals="",
                children=[
                    _when(
                        "endMark52",
                        equals="",
                        children=[
                            _text(
                                "{{startTime}} 开始 · 结束待定",
                                "caption",
                            )
                        ],
                    )
                ],
            ),
            _when(
                "locationText52",
                not_equals="",
                children=[
                    {
                        "type": "row",
                        "alignment": "center",
                        "gap": 4,
                        "children": [
                            {
                                "type": "icon",
                                "name": "place",
                                "size": 12,
                                "tone": "neutral",
                            },
                            _text(
                                {"field": "placeLineText52"},
                                "meta",
                                color="muted",
                                maxLines=1,
                            ),
                        ],
                    }
                ],
            ),
        ],
    }


def _exam_item() -> dict:
    return {
        "type": "column",
        "gap": 0,
        "children": [
            _when("dateShort", equals="", children=[_compact_item_panel()]),
            _when("dateShort", not_equals="", children=[_dated_item_panel()]),
        ],
    }


def _patch_scope_selector(exam_column: dict) -> None:
    selects = [
        node
        for node in _walk(exam_column)
        if node.get("type") == "select" and node.get("action") == "setExamSemester"
    ]
    if len(selects) != 1:
        raise SystemExit(
            f"考试区应有 1 个 setExamSemester 选择器，实际 {len(selects)}"
        )
    select = selects[0]
    select["label"] = "切换学期"
    select["bind"] = "examSemesterOptions"
    select.pop("options", None)
    select["valueField"] = "value"
    select["labelField"] = "label"
    select["selected"] = "examSemesterScope"
    select["seedField"] = "examSemesterScope"
    select["action"] = "setExamSemester"


def _find_exam_segment(academics: dict) -> dict:
    matches = [
        node
        for node in _walk(academics["root"])
        if node.get("type") == "when"
        and node.get("segment") == "gradesSegment"
        and node.get("equals") == 1
    ]
    if len(matches) != 1 or not matches[0].get("children"):
        raise SystemExit("academics 缺少唯一的 gradesSegment==1 考试分支")
    return matches[0]


def _patch_next_exam_card(exam_column: dict) -> None:
    # E-12/E-13：宿主 ``primary`` 面板填充 scheme.primaryContainer（对应基准
    # primaryContainer 底色），补 pushPinOutlined 图钉图标，保留倒计时、课程名、
    # nextExamDetail 与 nextExamSemesterLine 拼接顺序。
    panels = [
        node
        for node in _walk(exam_column)
        if node.get("type") == "panel"
        and any(
            child.get("type") == "row"
            and any(
                sub.get("value") == "最近一场考试"
                for sub in child.get("children", [])
            )
            for child in node.get("children", [])
        )
    ]
    if len(panels) != 1:
        raise SystemExit(f"最近一场考试卡应恰有 1 个，实际 {len(panels)}")
    panel = panels[0]
    panel["tone"] = "primary"
    header_row = panel["children"][0]
    if not any(
        child.get("type") == "icon" and child.get("name") == "pushPinOutlined"
        for child in header_row["children"]
    ):
        header_row["children"].insert(
            0,
            {
                "type": "icon",
                "name": "pushPinOutlined",
                "size": 16,
                "tone": "accent",
            },
        )
    for node in _walk(panel):
        if node.get("type") == "styledText" and node.get("color") == "warm":
            node["color"] = "onSurface"


def apply(target: Path) -> None:
    views_path = target / "views.json"
    views = json.loads(views_path.read_text(encoding="utf-8"))
    pages = views.get("pages")
    if not isinstance(pages, dict) or "academics" not in pages:
        raise SystemExit("views.json 缺少 pages.academics")
    academics = pages["academics"]

    exam_column = _find_exam_segment(academics)
    _patch_scope_selector(exam_column)
    _patch_next_exam_card(exam_column)

    matched: set[str] = set()
    for node in _walk(exam_column):
        if node.get("type") != "collection":
            continue
        cid = node.get("id")
        if cid in EXAM_COLLECTION_SPECS:
            bind, empty_text = EXAM_COLLECTION_SPECS[cid]
            if node.get("bind") != bind:
                raise SystemExit(f"{cid} 绑定异常：{node.get('bind')}")
            node["emptyText"] = empty_text
            node["hideWhenEmpty"] = True
            node["titleField"] = "courseName"
            node["item"] = _exam_item()
            matched.add(cid)
    missing = set(EXAM_COLLECTION_SPECS) - matched
    if missing:
        raise SystemExit(f"考试区缺少考试列表：{sorted(missing)}")

    views_path.write_text(
        json.dumps(views, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.56 插件目录路径")
    args = parser.parse_args()
    target = Path(args.target)
    if not (target / "views.json").is_file():
        raise SystemExit(f"目标缺少 views.json：{target}")
    apply(target)
    print(f"patched views: {target}")


if __name__ == "__main__":
    main()
