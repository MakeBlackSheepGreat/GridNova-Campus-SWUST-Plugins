#!/usr/bin/env python3
"""从 0.1.56 派生 0.1.57：成绩页视图切片的后端支撑。

- ``flows.json`` 复制 ``0.1.56``，只在 ``setGradeFilters`` 末尾插一个
  ``map_records`` 步骤（``sgfDecorate57``），给 ``gradeFilteredRows`` 的行补 7 个
  视图要用的派生字段（原有 15 个字段原样保留）：
  * ``retakeTag57``：``nature`` 含「重修」时标签「重修」，否则空串；
  * ``courseTypeTag57``：``courseType`` 去空白文本，缺失为空串；
  * ``degreeTag57``：``isDegree`` 为真时「学位课」，否则空串；
  * ``cardBorder57``：``passed`` 为假时 ``danger``，否则 ``surface``（普通边框）；
  * ``scoreRaw57``：``score`` 原值（数字或 null，不做格式化）；
  * ``scoreTextRaw57``：``scoreText`` 原值（无文本为空串）；
  * ``hasScoreSuffix57``：``score`` 以数字开头时 ``"1"``，否则空串
    （视图按 ``not_equals ""`` 显示「分」）。
- ``views.json`` 默认取 ``0.1.56``，并交给
  ``tools/patch_v2_0_1_57_views.py``（UI 侧维护，本脚本不改它）；
- ``hostRange`` 更新为 ``>=1.7.0 <2.0.0``（消费协议 1.7.0 通用视觉参数）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_57.py
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
DEFAULT_SRC = "0.1.56"
DEFAULT_VIEWS_SRC = "0.1.56"
DST_VERSION = "0.1.57"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_57_views.py"
)

GRADE_FILTER_FLOW = "setGradeFilters"
GRADE_SORT_STEP = "sgfSortRows"
GRADE_EMIT_STEP = "sgfEmitRows"
GRADE_ROW_STEP = "sgfDecorate57"
GRADE_ROW_VAR = "gradeFilteredRows57"

# 成绩行原有字段：宿主 ``plugin_data_snapshot._grade`` 的 14 项加
# ``degree_match`` 追加的 ``isDegree``。``map_records`` 只输出声明过的字段，
# 因此必须逐项重列，否则视图会用不到 ``scoreDisplay``/``scoreTone``/``metaLine``。
GRADE_BASE_FIELDS = {
    "id": {"path": "id", "type": "string", "default": ""},
    "courseName": {"path": "courseName", "type": "string", "default": ""},
    "courseCode": {"path": "courseCode", "type": "string", "default": ""},
    "semesterId": {"path": "semesterId", "type": "string", "default": ""},
    "score": {"path": "score", "type": "auto", "default": None},
    "scoreText": {"path": "scoreText", "type": "string", "default": ""},
    "scoreDisplay": {"path": "scoreDisplay", "type": "string", "default": ""},
    "scoreTone": {"path": "scoreTone", "type": "string", "default": "onSurface"},
    "metaLine": {"path": "metaLine", "type": "string", "default": ""},
    "credit": {"path": "credit", "type": "auto", "default": None},
    "gradePoint": {"path": "gradePoint", "type": "auto", "default": None},
    "courseType": {"path": "courseType", "type": "string", "default": ""},
    "nature": {"path": "nature", "type": "string", "default": ""},
    "passed": {"path": "passed", "type": "bool", "default": False},
    "isDegree": {"path": "isDegree", "type": "bool", "default": False},
}


def _grade_derived_fields() -> dict:
    """视图消费的 7 个派生字段；取值口径见模块 docstring。"""

    return {
        "retakeTag57": {
            "path": "nature",
            "regex": "^.*(重修).*$",
            "group": 1,
            "type": "string",
            "default": "",
        },
        "courseTypeTag57": {
            "path": "courseType",
            "type": "string",
            "default": "",
        },
        "degreeTag57": {
            "value": "{{isDegree}}",
            "type": "string",
            "map": {"true": "学位课"},
            "default": "",
        },
        "cardBorder57": {
            "value": "{{passed}}",
            "type": "string",
            "map": {"true": "surface", "false": "danger"},
            "default": "surface",
        },
        "scoreRaw57": {"path": "score", "type": "auto", "default": None},
        "scoreTextRaw57": {"path": "scoreText", "type": "string", "default": ""},
        "hasScoreSuffix57": {
            "path": "score",
            "regex": "^-?([0-9])",
            "group": 1,
            "map": {str(digit): "1" for digit in range(10)},
            "type": "string",
            "default": "",
        },
    }


def _grade_row_step(fields: dict) -> dict:
    return {
        "id": GRADE_ROW_STEP,
        "op": "map_records",
        "input": "gradeFilteredRowsSorted",
        "saveAs": GRADE_ROW_VAR,
        "itemsMissingAsEmpty": False,
        "skipNonMapItems": False,
        "fields": fields,
    }


def resolve_tool(value: str) -> Path:
    candidate = Path(value).expanduser()
    if candidate.is_absolute():
        return candidate
    for base in (REPO.parent.parent, REPO, TOOLS, Path.cwd()):
        resolved = base / candidate
        if resolved.is_file():
            return resolved
    return TOOLS / candidate.name


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def resolve_dir(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.7.0 <2.0.0"
    document["description"] = (
        "0.1.57：成绩页视图切片；setGradeFilters 追加 7 个成绩行派生字段，"
        "视图由 0.1.57 补丁更新。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "成绩行标签、边框与分数后缀"
    if not any(isinstance(item, str) and merged in item for item in features):
        if len(features) >= 20:
            candidate = f"{features[-1]}；{merged}"
            if len(candidate) > 80:
                candidate = (
                    "成绩筛选/洞察/明细计数、考试卡紧凑行与 muted 高亮；" + merged
                )
            features[-1] = candidate
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    if any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 存在超过 80 字的条目")
    document["features"] = features


def patch_flows(flows: dict) -> None:
    """给 ``setGradeFilters`` 的成绩行补 7 个视图字段。"""

    if "gradeInsights" not in flows.get("flows", {}):
        raise SystemExit("基线不是 0.1.56：缺少 gradeInsights")
    if "gradeScope" not in flows["flows"]:
        raise SystemExit("基线不是 0.1.56：缺少 gradeScope")
    if GRADE_FILTER_FLOW not in flows["flows"]:
        raise SystemExit("基线不是 0.1.56：缺少 setGradeFilters")
    steps = flows["flows"][GRADE_FILTER_FLOW].get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit("setGradeFilters 缺少 steps")

    sort_index = next(
        (index for index, step in enumerate(steps) if step.get("id") == GRADE_SORT_STEP),
        None,
    )
    if sort_index is None:
        raise SystemExit(f"setGradeFilters 缺少 {GRADE_SORT_STEP}")
    emit = next(
        (step for step in steps if step.get("id") == GRADE_EMIT_STEP),
        None,
    )
    if emit is None:
        raise SystemExit(f"setGradeFilters 缺少 {GRADE_EMIT_STEP}")

    fields = dict(GRADE_BASE_FIELDS)
    fields.update(_grade_derived_fields())
    if len(fields) > 32:
        raise SystemExit(f"成绩行字段超过 32 项（{len(fields)}）")

    expected_step = _grade_row_step(fields)
    decorate_indices = [
        index for index, step in enumerate(steps) if step.get("id") == GRADE_ROW_STEP
    ]
    if len(decorate_indices) > 1:
        raise SystemExit("setGradeFilters 包含多个 sgfDecorate57")
    if decorate_indices:
        decorate_index = decorate_indices[0]
        if decorate_index != sort_index + 1:
            raise SystemExit("sgfDecorate57 未紧跟 sgfSortRows")
        if steps[decorate_index] != expected_step:
            raise SystemExit("已存在的 sgfDecorate57 与当前补丁不一致")
        if emit.get("input") != GRADE_ROW_VAR:
            raise SystemExit(f"{GRADE_EMIT_STEP} 未消费 {GRADE_ROW_VAR}")
        return

    if emit.get("input") != "gradeFilteredRowsSorted":
        raise SystemExit(f"{GRADE_EMIT_STEP} 结构与 0.1.56 基线不一致")
    steps.insert(sort_index + 1, expected_step)
    emit["input"] = GRADE_ROW_VAR


def verify_output(dst: Path, *, check_views_patch: bool) -> None:
    manifest = load(dst, "manifest.json")
    flows = load(dst, "flows.json")
    if manifest.get("version") != DST_VERSION:
        raise SystemExit(f"输出 manifest.version 错误：{manifest.get('version')}")
    if manifest.get("hostRange") != ">=1.7.0 <2.0.0":
        raise SystemExit(f"输出 hostRange 错误：{manifest.get('hostRange')}")
    features = manifest.get("features")
    if (
        not isinstance(features, list)
        or not features
        or len(features) > 20
        or any(not isinstance(item, str) or not 1 <= len(item) <= 80 for item in features)
    ):
        raise SystemExit("输出 manifest.features 不符合 1..20 项、每项 1..80 字约束")
    merged = "成绩行标签、边框与分数后缀"
    if not any(merged in item for item in features):
        raise SystemExit("输出 manifest.features 缺少 0.1.57 特性")

    steps = flows["flows"][GRADE_FILTER_FLOW]["steps"]
    decorate_indices = [
        index for index, step in enumerate(steps) if step.get("id") == GRADE_ROW_STEP
    ]
    sort_indices = [
        index for index, step in enumerate(steps) if step.get("id") == GRADE_SORT_STEP
    ]
    if len(decorate_indices) != 1 or len(sort_indices) != 1:
        raise SystemExit("输出 setGradeFilters 必须恰好包含一个 sgfSortRows 与一个 sgfDecorate57")
    decorate_index = decorate_indices[0]
    if decorate_index != sort_indices[0] + 1:
        raise SystemExit("输出 sgfDecorate57 顺序错误")
    expected_fields = dict(GRADE_BASE_FIELDS)
    expected_fields.update(_grade_derived_fields())
    if steps[decorate_index] != _grade_row_step(expected_fields):
        raise SystemExit("输出 sgfDecorate57 字段与当前补丁不一致")
    emit = next(
        (step for step in steps if step.get("id") == GRADE_EMIT_STEP),
        None,
    )
    if emit is None or emit.get("input") != GRADE_ROW_VAR:
        raise SystemExit("输出 sgfEmitRows 未消费 sgfDecorate57")

    if check_views_patch:
        views_text = json.dumps(load(dst, "views.json"), ensure_ascii=False)
        for marker in ("cardBorder57", "hasScoreSuffix57"):
            if marker not in views_text:
                raise SystemExit(f"输出 views.json 缺少视图补丁标记 {marker}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--views-from", default=DEFAULT_VIEWS_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="UI 视图补丁脚本（--target <0.1.57 目录>）；不存在时直接复制视图来源",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_dir(args.source)
    views_src = resolve_dir(args.views_from)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少流基线目录 {src}（0.1.56 尚未生成？）")
    if not views_src.is_dir():
        raise SystemExit(f"缺少视图来源目录 {views_src}")

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_flows(flows)
    views = load(views_src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")

    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        print(
            "note: 未找到视图补丁脚本，"
            f"views.json 复制 {args.views_from}（等待 UI 补丁后重跑）"
        )
        views_patch_applied = False
    else:
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")
        views_patch_applied = True
    verify_output(dst, check_views_patch=views_patch_applied)
    print(f"wrote {dst} (flows from {args.source}, views from {args.views_from})")


if __name__ == "__main__":
    main()
