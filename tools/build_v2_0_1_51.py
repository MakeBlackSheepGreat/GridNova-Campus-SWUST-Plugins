#!/usr/bin/env python3
"""从 0.1.50 派生 0.1.51：成绩筛选管线与分布联动（G-44 / G-45 / G-46）。

- 基线 ``0.1.50``（培养方案 PDF 魔数校验已在其内），只写 ``0.1.51``；
- 新增通用流程 ``setGradeFilters``：把「只看不及格 → 类型 → 关键词」三段筛选
  串成一条管线，输出 ``gradeFilteredRows`` / ``gradeFilteredCount`` /
  ``anScopedBucket*`` / ``gradeExplanations``；
- 只用宿主 1.5.1 的通用能力：``filter_list.fields``（多字段拼接后匹配）与
  ``filter_list.optionalVars``（引用变量缺失/空白时不生效）。不含任何校本
  词表或校名：类型选项「全部/必修/限选/任选/体育」由本插件声明；
- 趋势与最近对比仍由 ``refreshAcademics``/``setGradeSemester`` 按全量
  ``grades`` 计算，本流程不写 ``anTrend*``/``anCompare*``，避免筛选把趋势抹掉；
- ``views.json`` 逐字节复制基线：绑定的变量名沿用 ``anBucket*`` 等既有名字，
  视图不需要改动；实践意义上的「排序」仍由视图 collection 本地完成；
- 不改 ``.48``/``.49``/``.50``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_51.py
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
DEFAULT_SRC = "0.1.50"
DST_VERSION = "0.1.51"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_51_views.py"
)

# 类型选项与 v5.1.1 `grades_page.dart` 一致；匹配规则见 `_matchType`：
# 必修/限选/任选只看 `courseType+nature`，体育只看 `courseName`。两套 token
# 互斥，配合两个 optionalVars 谓词实现「或」：选体育时类型谓词中性，选其余时
# 课程名谓词中性。
TYPE_KIND_TOKENS = {
    "全部": "",
    "必修": "必修",
    "限选": "限选",
    "任选": "任选",
    "体育": "",
}
TYPE_NAME_TOKENS = {
    "体育": "体育",
}


def resolve_tool(value: str) -> Path:
    """补丁脚本路径：绝对路径、仓根相对路径、工具目录相对名或裸文件名都可。"""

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


def steps_of(flows: dict, flow_id: str) -> list[dict]:
    return flows["flows"][flow_id]["steps"]


def index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"基线缺少步骤 {step_id}")


def insert_after(steps: list[dict], step_id: str, new_steps: list[dict]) -> None:
    position = index_of(steps, step_id) + 1
    known = {step.get("id") for step in steps}
    for step in new_steps:
        if step.get("id") in known:
            raise SystemExit(f"步骤 id 重复：{step['id']}")
    steps[position:position] = new_steps


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    # 依赖 filter_list.fields / optionalVars（宿主协议 1.5.1）。
    # 视图依赖 1.6.0 的控件变量绑定/静态 options/debounce/actionFollowUps。
    document["hostRange"] = ">=1.6.0 <2.0.0"
    document["description"] = (
        "0.1.51：成绩列表筛选（只看不及格/类型/关键词）与分布、逐课口径联动，"
        "趋势仍按全部成绩统计；培养方案 PDF 魔数校验沿用 0.1.50。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    # manifest.features 每项限 1..80 字：这里只补一个短标签，
    # 细节写在 description 与版本文档里。
    merged = "成绩筛选与分布联动"
    if merged not in features:
        if len(features) >= 20:
            features[-1] = f"{features[-1]}；{merged}"
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def grade_filter_steps() -> list[dict]:
    """筛选管线：不及格 → 类型 → 关键词 → 分布/计数/逐课说明。"""

    return [
        # 入参兜底：页面可能还没写过这些变量。
        {
            "id": "sgfSeedOnlyFailed",
            "op": "default_var",
            "input": "gradeOnlyFailed",
            "default": False,
            "saveAs": "gradeOnlyFailedSafe",
        },
        {
            # 开关关闭时给 null → optionalVars 让 `passed == false` 这条谓词失效。
            "id": "sgfFailValue",
            "op": "map_value",
            "input": "gradeOnlyFailedSafe",
            "values": {"true": False, "false": None},
            "default": None,
            "saveAs": "gradeFailValue",
        },
        {
            "id": "sgfSeedType",
            "op": "default_var",
            "input": "gradeType",
            "default": "全部",
            "saveAs": "gradeTypeSafe",
        },
        {
            "id": "sgfTypeKindToken",
            "op": "map_value",
            "input": "gradeTypeSafe",
            "values": TYPE_KIND_TOKENS,
            "default": "",
            "saveAs": "gradeTypeKindToken",
        },
        {
            "id": "sgfTypeNameToken",
            "op": "map_value",
            "input": "gradeTypeSafe",
            "values": TYPE_NAME_TOKENS,
            "default": "",
            "saveAs": "gradeTypeNameToken",
        },
        {
            "id": "sgfSeedQuery",
            "op": "default_var",
            "input": "gradeQuery",
            "default": "",
            "saveAs": "gradeQuerySafe",
        },
        {
            "id": "sgfRowsSeed",
            "op": "append_list",
            "inputs": ["gradeDegreeRows"],
            "saveAs": "gradeFilterRowsSafe",
        },
        {
            "id": "sgfFailed",
            "op": "filter_list",
            "input": "gradeFilterRowsSafe",
            "field": "passed",
            "equalsVar": "gradeFailValue",
            "optionalVars": True,
            "saveAs": "gradeRowsFailed",
        },
        {
            # v5.1.1 `_matchType`：必修/限选/任选只拼 courseType+nature。
            "id": "sgfTypeKind",
            "op": "filter_list",
            "input": "gradeRowsFailed",
            "fields": ["courseType", "nature"],
            "containsVar": "gradeTypeKindToken",
            "optionalVars": True,
            "saveAs": "gradeRowsKind",
        },
        {
            # 体育只看课程名；选其余类型时 gradeTypeNameToken 为空 → 该谓词中性。
            "id": "sgfTypeName",
            "op": "filter_list",
            "input": "gradeRowsKind",
            "field": "courseName",
            "containsVar": "gradeTypeNameToken",
            "optionalVars": True,
            "saveAs": "gradeRowsTyped",
        },
        {
            "id": "sgfQuery",
            "op": "filter_list",
            "input": "gradeRowsTyped",
            "field": "courseName",
            "containsVar": "gradeQuerySafe",
            # v5.1.1 先 trim 再按小写包含匹配；大小写对中文无影响，空白必须去掉。
            "trimVar": True,
            "optionalVars": True,
            "saveAs": "gradeFilteredRows",
        },
        # v5.1.1 的逐课口径取的是排序后的 `shown`（`filteredGrades.take(5)`），
        # 所以排序必须发生在 analysis 之前，且列表与分析共用同一个有序变量。
        {
            "id": "sgfSeedSort",
            "op": "default_var",
            "input": "gradeSort",
            "default": "",
            "saveAs": "gradeSortSafe",
        },
        {
            # 默认排序 → 空字段名 → sort_list 跳过该键（稳定排序，保持原顺序）。
            "id": "sgfSortField",
            "op": "map_value",
            "input": "gradeSortSafe",
            "values": {
                "credit": "credit",
                "score": "score",
                "gpa": "gradePoint",
            },
            "default": "",
            "saveAs": "gradeSortField",
        },
        {
            "id": "sgfSortRows",
            "op": "sort_list",
            "input": "gradeFilteredRows",
            "keys": [
                {
                    "fieldVar": "gradeSortField",
                    "order": "desc",
                    "missing": "last",
                    "kind": "number",
                }
            ],
            "saveAs": "gradeFilteredRowsSorted",
        },
        {
            "id": "sgfAnalysis",
            "op": "grade_analysis",
            "input": "gradeFilteredRowsSorted",
            "saveBucket90As": "anScopedBucket90",
            "saveBucket80As": "anScopedBucket80",
            "saveBucket70As": "anScopedBucket70",
            "saveBucket60As": "anScopedBucket60",
            "saveBucketFailAs": "anScopedBucketFail",
            "saveNonNumericAs": "anScopedNonNumeric",
            "saveExplanationsAs": "gradeExplanations",
        },
        {
            "id": "sgfCount",
            "op": "count_list",
            "input": "gradeFilteredRowsSorted",
            "saveAs": "gradeFilteredCount",
        },
        # 绑定名与 0.1.49 视图一致：bars 读 anBucket*，标题读 gradeFilteredCount。
        {
            "id": "sgfEmit90",
            "op": "emit",
            "input": "anScopedBucket90",
            "saveAs": "anBucket90",
        },
        {
            "id": "sgfEmit80",
            "op": "emit",
            "input": "anScopedBucket80",
            "saveAs": "anBucket80",
        },
        {
            "id": "sgfEmit70",
            "op": "emit",
            "input": "anScopedBucket70",
            "saveAs": "anBucket70",
        },
        {
            "id": "sgfEmit60",
            "op": "emit",
            "input": "anScopedBucket60",
            "saveAs": "anBucket60",
        },
        {
            "id": "sgfEmitFail",
            "op": "emit",
            "input": "anScopedBucketFail",
            "saveAs": "anBucketFail",
        },
        {
            "id": "sgfEmitNonNumeric",
            "op": "emit",
            "input": "anScopedNonNumeric",
            "saveAs": "anNonNumeric",
        },
        {
            "id": "sgfEmitCount",
            "op": "emit",
            "input": "gradeFilteredCount",
            "saveAs": "gradeFilteredCount",
        },
        {
            "id": "sgfEmitRows",
            "op": "emit",
            "input": "gradeFilteredRowsSorted",
            "saveAs": "gradeFilteredRows",
        },
        {
            "id": "sgfEmitExplanations",
            "op": "emit",
            "input": "gradeExplanations",
            "saveAs": "gradeExplanations",
        },
    ]


def patch_flows(flows: dict) -> None:
    if "setGradeFilters" in flows["flows"]:
        raise SystemExit("基线已包含 setGradeFilters，0.1.51 必须从 0.1.50 派生")
    # 基线守卫：魔数校验与分布口径拆分都必须已在基线里。
    magic_ids = {step.get("id") for step in steps_of(flows, "loadPlanPdf")}
    if "pdfMagicGuard" not in magic_ids:
        raise SystemExit("基线不是 0.1.50：loadPlanPdf 缺少 pdfMagicGuard")
    scoped_ids = {step.get("id") for step in steps_of(flows, "setGradeSemester")}
    if "sg43AnalysisScoped" not in scoped_ids:
        raise SystemExit("基线不是 0.1.50：setGradeSemester 缺少 sg43AnalysisScoped")
    flows["flows"]["setGradeFilters"] = {
        "id": "setGradeFilters",
        "steps": grade_filter_steps(),
    }


def resolve_src(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="可选：UI 侧视图补丁脚本（--target <0.1.51 目录>）；脚本不存在时复制基线视图",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}（0.1.50 尚未生成？）")
    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        patch_path = None

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_flows(flows)
    views = load(src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")
    if patch_path is None:
        print("note: 未找到视图补丁脚本，views.json 逐字节复制基线")
    else:
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")
    print(f"wrote {dst} from {args.source}")


if __name__ == "__main__":
    main()
