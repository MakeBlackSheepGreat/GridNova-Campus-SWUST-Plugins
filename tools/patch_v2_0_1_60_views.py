#!/usr/bin/env python3
"""0.1.60 视图补丁：G-42 成绩搜索框「34 高 / 9 圆角」（协议 1.8.0）。

背景
----
``0.1.59`` 的成绩页搜索框沿用宿主 1.7.0 的固定外观：高度 38、圆角 10。
hint「搜索课程」、前缀搜索图标与非空时的清除按钮由宿主在
``searchHint != null`` 时渲染，插件侧无需声明。

v5.1.1 成绩页搜索框为高 34、圆角 9（``lib/ui/grades_page.dart:263-326``），
与创新实践班的 38/10（矩阵 ``I-02``）本就不同，因此宿主 1.8.0 只新增两个
可选覆盖字段：

* ``collection.searchHeight``：0..80，缺省 38；
* ``collection.searchRadius``：0..24，缺省 10。

未声明时渲染与 1.7.0 完全一致，不存在全量密度变化。

本脚本只给 ``views.json`` 的三个成绩集合节点追加：

* ``searchHeight``：34
* ``searchRadius``：9

三个节点按 ``type=collection`` + ``searchHint="搜索课程"`` +
``searchAction="setGradeFilters"`` + ``searchVar="gradeQuery"`` 唯一识别
（创新实践班与新版教务页的搜索集合 hint 不同，且不带 ``searchAction``）；
命中数必须恰好为 3，否则报错退出且不写入，避免误改其它集合。

约束
----
* 只改目标节点；其余键顺序、缩进与文件其余字节保持一致
  （``json.dumps(ensure_ascii=False, indent=2)`` + 末尾换行与 ``0.1.59`` 的
  写法逐字节兼容，``0.1.59`` 可原样往返）；
* 幂等：重复执行得到相同字节；同值已存在视为通过，异值报错；
* 不改 ``flows.json``、不改 ``manifest.json``、不访问网络、不读 ``captures``。

用法::

    python third_party/swust_plugins_repo/tools/patch_v2_0_1_60_views.py --target <0.1.60目录>
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SEARCH_HINT = "搜索课程"
SEARCH_ACTION = "setGradeFilters"
SEARCH_VAR = "gradeQuery"
EXPECTED_TARGETS = 3

HEIGHT_KEY = "searchHeight"
RADIUS_KEY = "searchRadius"
SEARCH_HEIGHT = 34
SEARCH_RADIUS = 9
ANCHOR_KEY = "debounceMs"
NEW_KEYS = (HEIGHT_KEY, RADIUS_KEY)


def load_views(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def dump_views(document: dict) -> str:
    return json.dumps(document, ensure_ascii=False, indent=2) + "\n"


def _is_grade_search(node: dict) -> bool:
    return (
        node.get("type") == "collection"
        and node.get("searchHint") == SEARCH_HINT
        and node.get("searchAction") == SEARCH_ACTION
        and node.get("searchVar") == SEARCH_VAR
    )


def _check_existing(node: dict, path: str) -> None:
    for key, expected in ((HEIGHT_KEY, SEARCH_HEIGHT), (RADIUS_KEY, SEARCH_RADIUS)):
        if key not in node:
            continue
        value = node[key]
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise SystemExit(f"{path}.{key} 已存在且不是数字：{value!r}")
        if float(value) != float(expected):
            raise SystemExit(
                f"{path}.{key} 已存在且为 {value!r}，与目标 {expected} 不一致"
            )


def _rewrite(node: dict, path: str) -> None:
    """原地重建节点，把两个搜索视觉字段插到 debounceMs 之后。"""

    if ANCHOR_KEY not in node:
        raise SystemExit(f"{path} 缺少 {ANCHOR_KEY}，无法定位插入位置")
    items = list(node.items())
    node.clear()
    for key, value in items:
        if key in NEW_KEYS:
            continue
        node[key] = value
        if key == ANCHOR_KEY:
            node[HEIGHT_KEY] = SEARCH_HEIGHT
            node[RADIUS_KEY] = SEARCH_RADIUS


def apply(document: dict) -> list[str]:
    """给三个成绩搜索集合补 searchHeight/searchRadius，返回命中节点路径。"""

    patched: list[str] = []
    hits = 0

    def visit(container: object, path: str) -> None:
        nonlocal hits
        if isinstance(container, dict):
            if container.get("type") == "collection" and _is_grade_search(container):
                hits += 1
                _check_existing(container, path)
                _rewrite(container, path)
                patched.append(path)
            for key in list(container.keys()):
                visit(container[key], f"{path}.{key}")
        elif isinstance(container, list):
            for index, item in enumerate(container):
                visit(item, f"{path}[{index}]")

    visit(document, "views")
    if hits != EXPECTED_TARGETS:
        raise SystemExit(
            f"成绩搜索集合命中 {hits} 个，应为 {EXPECTED_TARGETS} 个；未写入"
        )
    return patched


def count_declared(document: object) -> int:
    """统计整份视图里声明了任一搜索视觉字段的 collection 数量。"""

    total = 0

    def visit(container: object) -> None:
        nonlocal total
        if isinstance(container, dict):
            if container.get("type") == "collection" and any(
                key in container for key in NEW_KEYS
            ):
                total += 1
            for value in container.values():
                visit(value)
        elif isinstance(container, list):
            for item in container:
                visit(item)

    visit(document)
    return total


def patch_file(target: Path, *, check: bool) -> list[str]:
    views = target / "views.json"
    if not views.is_file():
        raise SystemExit(f"缺少 {views}")
    document = load_views(views)
    patched = apply(document)
    if count_declared(document) != EXPECTED_TARGETS:
        raise SystemExit("补丁后声明搜索视觉字段的集合数量不为 3")
    text = dump_views(document)
    if check:
        if views.read_text(encoding="utf-8") != text:
            raise SystemExit(f"{views} 与重算结果不一致")
        return patched
    if views.read_text(encoding="utf-8") != text:
        views.write_text(text, encoding="utf-8", newline="\n")
    return patched


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True, help="0.1.60 版本目录")
    parser.add_argument(
        "--check",
        action="store_true",
        help="只比较，不写目标目录",
    )
    args = parser.parse_args()
    target = Path(args.target).resolve()
    patched = patch_file(target, check=args.check)
    action = "check ok" if args.check else "patched"
    print(f"{action}: {target} ({len(patched)} 个成绩搜索节点)")
    for path in patched:
        print(f"  {path}")
    if not patched:
        sys.exit(0)


if __name__ == "__main__":
    main()
