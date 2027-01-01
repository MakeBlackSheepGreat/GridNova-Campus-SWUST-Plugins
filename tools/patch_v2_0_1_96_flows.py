#!/usr/bin/env python3
"""0.1.96 flows patch：修复创新班详情一处标题误切（I-11/I-12 最小可行版）。

只处理 flows.json 里 inn10 的第 6 段：原「五、招生方式」正文在数字
「3.0，」处被当成小节标题切开，导致整句正文渲染成 accent 标题。本补丁把
该段并回上一段的 text 并删除空段；其余 18 处误切留待下一版，由验证器
逐条列出位置以证明修复集合是刻意收敛的。
"""

from __future__ import annotations

TARGET_CLASS = "inn10"
SPLIT_PREFIX = "3.0，且无不及格科目。"
PREV_TITLE = "五、招生方式"
EXPECTED_REMAINING = 18


def _innovation_step(flows_document: dict) -> dict:
    flow = (flows_document.get("flows") or {}).get("innovationData")
    if not isinstance(flow, dict):
        raise SystemExit("flows 缺少 innovationData")
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("innovationData 缺少 steps")
    step = steps[0]
    if not isinstance(step.get("value"), list) or not step["value"]:
        raise SystemExit("innovationData.steps[0].value 应为班级数组")
    return step


def _mis_split_count(classes: list) -> int:
    total = 0
    for item in classes:
        for paragraph in item.get("paragraphs") or []:
            title = paragraph.get("title") or ""
            if len(title) > 1 and title[0].isdigit() and title[1] in ".、":
                total += 1
    return total


def apply(flows_document: dict) -> str:
    classes = _innovation_step(flows_document)["value"]
    target = next(
        (item for item in classes if isinstance(item, dict) and item.get("id") == TARGET_CLASS),
        None,
    )
    if target is None:
        raise SystemExit(f"innovationData 缺少班级 {TARGET_CLASS}")
    paragraphs = target.get("paragraphs")
    if not isinstance(paragraphs, list) or not paragraphs:
        raise SystemExit(f"{TARGET_CLASS} 缺少 paragraphs")

    hits = [
        index
        for index, paragraph in enumerate(paragraphs)
        if (paragraph.get("title") or "").startswith(SPLIT_PREFIX)
    ]
    if not hits:
        merged = [
            paragraph
            for paragraph in paragraphs
            if (paragraph.get("title") or "") == PREV_TITLE
            and SPLIT_PREFIX in (paragraph.get("text") or "")
        ]
        if merged:
            raise SystemExit(f"{TARGET_CLASS} 的标题误切已修复，拒绝重复补丁")
        raise SystemExit(f"{TARGET_CLASS} 未找到以「{SPLIT_PREFIX}」开头的误切标题行")
    if len(hits) != 1:
        raise SystemExit(f"{TARGET_CLASS} 误切标题行应唯一，实际 {len(hits)}")

    index = hits[0]
    if index == 0:
        raise SystemExit("误切标题行位于首段，无法并回上一段")
    paragraph = paragraphs[index]
    previous = paragraphs[index - 1]
    if paragraph.get("text"):
        raise SystemExit("误切标题行应无正文，实际已有 text")
    if previous.get("title") != PREV_TITLE:
        raise SystemExit(
            f"误切行上一段标题应为 {PREV_TITLE}，实际 {previous.get('title')}"
        )
    previous_text = previous.get("text") or ""
    if not previous_text.endswith("不低于"):
        raise SystemExit("上一段正文结尾与基准切点不一致，停止合并")

    previous["text"] = previous_text + paragraph["title"]
    del paragraphs[index]

    if len(paragraphs) != 7:
        raise SystemExit(f"合并后 {TARGET_CLASS} 应有 7 段，实际 {len(paragraphs)}")
    remaining = _mis_split_count(classes)
    if remaining != EXPECTED_REMAINING:
        raise SystemExit(f"剩余误切标题行应为 {EXPECTED_REMAINING}，实际 {remaining}")
    return (
        f"{TARGET_CLASS} 第 {index + 1} 段标题误切并回「{PREV_TITLE}」正文"
        f"（合并后 {len(previous['text'])} 字）；剩余误切 {remaining} 处标记待修"
    )


if __name__ == "__main__":
    raise SystemExit("补丁脚本由 build_v2_0_1_96.py 调用")
