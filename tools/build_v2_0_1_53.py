#!/usr/bin/env python3
"""从 0.1.52 派生 0.1.53：新增独立成绩范围流 ``gradeScope``。

矩阵 A2 剩余的数据面（G-17/G-18/G-58/G-59/G-60，加 G-12/G-13/G-14 的展示文本）：

- 范围选项只取「本学期有成绩记录」的学期，按 ``startDate`` 倒序，首项固定
  「全部修读记录」，对应 v5.1.1 ``semestersWithGrades``；
- 选中学期已不存在时回退「全部」，并把生效值/标题一起 emit，避免界面拿旧 id
  继续过滤；
- 范围内成绩保持宿主原始行序（v5.1.1 默认排序即原列表），不再借
  ``exam_overview`` 的考试分组顺序；
- 范围内统计交给宿主 ``grade_stats``：绩点 2 位、加权均分 1 位、必修绩点
  2 位、已修/需修 1 位，外加失败数与课程数；
- 全离线，只读 ``grades`` / ``semesters`` 快照；不改 ``0.1.52``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_53.py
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
DEFAULT_SRC = "0.1.52"
DST_VERSION = "0.1.53"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_53_views.py"
)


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


def resolve_src(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.6.0 <2.0.0"
    document["description"] = (
        "0.1.53：新增成绩范围与统计流（只列有成绩的学期、失效范围回退全部、"
        "范围内保持原序并给出绩点/均分/学分文本）；培养方案、考试与成绩筛选沿用 0.1.52。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "成绩范围与统计"
    if merged not in features:
        if len(features) >= 20:
            features[-1] = f"{features[-1]}；{merged}"
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def grade_scope_steps() -> list[dict]:
    """成绩范围流：选项 → 回退 → 范围内行 → 统计。"""

    return [
        # 输入兜底：页面首次进入时这些变量可能还不存在。
        {
            "id": "gs53GradesSeed",
            "op": "append_list",
            "inputs": ["grades"],
            "saveAs": "gs53Grades",
        },
        {
            "id": "gs53SemestersSeed",
            "op": "append_list",
            "inputs": ["semesters"],
            "saveAs": "gs53Semesters",
        },
        {
            "id": "gs53ScopeSeed",
            "op": "default_var",
            "input": "gradeSemesterScope",
            "default": "",
            "saveAs": "gs53Scope",
        },
        # 只保留有成绩记录的学期 id。
        {
            "id": "gs53GradeSemesterMap",
            "op": "map_records",
            "input": "gs53Grades",
            "saveAs": "gs53GradeSemesterRows",
            "skipNonMapItems": True,
            "fields": {
                "value": {
                    "path": "semesterId",
                    "type": "string",
                    "default": "",
                }
            },
        },
        {
            "id": "gs53GradeSemesterNonEmpty",
            "op": "filter_list",
            "input": "gs53GradeSemesterRows",
            "field": "value",
            "notEmpty": True,
            "saveAs": "gs53GradeSemesterNonEmpty",
        },
        {
            "id": "gs53GradeSemesterIds",
            "op": "append_list",
            "inputs": ["gs53GradeSemesterNonEmpty"],
            "uniqueBy": "value",
            "saveAs": "gs53GradeSemesterIds",
        },
        # 学期选项：value=id、label=name、sortDate=startDate。
        {
            "id": "gs53OptionMap",
            "op": "map_records",
            "input": "gs53Semesters",
            "saveAs": "gs53OptionRows",
            "itemsMissingAsEmpty": True,
            "skipNonMapItems": True,
            "fields": {
                "value": {"path": "id", "type": "string", "default": ""},
                "label": {"path": "name", "type": "string", "default": ""},
                "sortDate": {
                    "path": "startDate",
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "gs53OptionInGrades",
            "op": "filter_list",
            "input": "gs53OptionRows",
            "field": "value",
            "inFieldVar": "gs53GradeSemesterIds",
            "inField": "value",
            "saveAs": "gs53OptionInGrades",
        },
        {
            "id": "gs53OptionsSorted",
            "op": "sort_list",
            "input": "gs53OptionInGrades",
            "keys": [
                {
                    "field": "sortDate",
                    "order": "desc",
                    "missing": "last",
                    "kind": "dateTime",
                }
            ],
            "saveAs": "gs53OptionsSorted",
        },
        {
            "id": "gs53AllOption",
            "op": "set",
            "value": [{"value": "", "label": "全部修读记录"}],
            "saveAs": "gs53AllOption",
        },
        {
            "id": "gs53Options",
            "op": "append_list",
            "inputs": ["gs53AllOption", "gs53OptionsSorted"],
            "uniqueBy": "value",
            "saveAs": "gs53Options",
        },
        # 失效范围回退：匹配项与「全部」拼接后取第 0 项，空列表也能取到「全部」。
        {
            "id": "gs53MatchOption",
            "op": "filter_list",
            "input": "gs53Options",
            "field": "value",
            "equalsVar": "gs53Scope",
            "saveAs": "gs53MatchOption",
        },
        {
            "id": "gs53MatchOrAll",
            "op": "append_list",
            "inputs": ["gs53MatchOption", "gs53AllOption"],
            "uniqueBy": "value",
            "saveAs": "gs53MatchOrAll",
        },
        {
            "id": "gs53EffectiveScope",
            "op": "extract",
            "format": "json",
            "input": "gs53MatchOrAll",
            "path": "0.value",
            "saveAs": "gs53EffectiveScope",
        },
        {
            "id": "gs53EffectiveLabel",
            "op": "extract",
            "format": "json",
            "input": "gs53MatchOrAll",
            "path": "0.label",
            "saveAs": "gs53EffectiveLabel",
        },
        # 范围内行：保持宿主原始顺序；生效范围为空时 optionalVars 让谓词中性。
        {
            "id": "gs53Rows",
            "op": "filter_list",
            "input": "gs53Grades",
            "field": "semesterId",
            "equalsVar": "gs53EffectiveScope",
            "optionalVars": True,
            "saveAs": "gs53Rows",
        },
        {
            "id": "gs53RowCount",
            "op": "count_list",
            "input": "gs53Rows",
            "saveAs": "gs53RowCount",
        },
        {
            "id": "gs53FailedRows",
            "op": "filter_list",
            "input": "gs53Rows",
            "field": "passed",
            "equals": False,
            "saveAs": "gs53FailedRows",
        },
        {
            "id": "gs53FailedCount",
            "op": "count_list",
            "input": "gs53FailedRows",
            "saveAs": "gs53FailedCount",
        },
        {
            "id": "gs53Stats",
            "op": "grade_stats",
            "input": "gs53Rows",
            "saveGpaTextAs": "gs53GpaText",
            "saveWeightedAverageTextAs": "gs53WeightedText",
            "saveRequiredGpaTextAs": "gs53RequiredGpaText",
            "saveRequiredCreditAs": "gs53RequiredCredit",
            "saveTotalCreditTextAs": "gs53TotalCreditText",
            "saveEarnedCreditTextAs": "gs53EarnedCreditText",
            "saveFailedCountAs": "gs53StatsFailedCount",
            "saveCourseCountAs": "gs53CourseCount",
        },
        {
            "id": "gs53EmitOptions",
            "op": "emit",
            "input": "gs53Options",
            "saveAs": "gradeScopeOptions",
        },
        {
            "id": "gs53EmitScope",
            "op": "emit",
            "input": "gs53EffectiveScope",
            "saveAs": "gradeScopeId",
        },
        {
            "id": "gs53EmitLabel",
            "op": "emit",
            "input": "gs53EffectiveLabel",
            "saveAs": "gradeScopeLabel",
        },
        {
            "id": "gs53EmitRows",
            "op": "emit",
            "input": "gs53Rows",
            "saveAs": "gradeScopeRows",
        },
        {
            "id": "gs53EmitCount",
            "op": "emit",
            "input": "gs53RowCount",
            "saveAs": "gradeScopeCount",
        },
        {
            "id": "gs53EmitFailedCount",
            "op": "emit",
            "input": "gs53FailedCount",
            "saveAs": "gradeScopeFailedCount",
        },
        {
            "id": "gs53EmitGpa",
            "op": "emit",
            "input": "gs53GpaText",
            "saveAs": "gradeScopeGpaText",
        },
        {
            "id": "gs53EmitWeighted",
            "op": "emit",
            "input": "gs53WeightedText",
            "saveAs": "gradeScopeWeightedText",
        },
        {
            "id": "gs53EmitRequiredGpa",
            "op": "emit",
            "input": "gs53RequiredGpaText",
            "saveAs": "gradeScopeRequiredGpaText",
        },
        {
            "id": "gs53EmitRequiredCredit",
            "op": "emit",
            "input": "gs53RequiredCredit",
            "saveAs": "gradeScopeRequiredCredit",
        },
        {
            "id": "gs53EmitTotalCredit",
            "op": "emit",
            "input": "gs53TotalCreditText",
            "saveAs": "gradeScopeTotalCreditText",
        },
        {
            "id": "gs53EmitEarnedCredit",
            "op": "emit",
            "input": "gs53EarnedCreditText",
            "saveAs": "gradeScopeEarnedCreditText",
        },
        {
            "id": "gs53EmitStatsFailed",
            "op": "emit",
            "input": "gs53StatsFailedCount",
            "saveAs": "gradeScopeStatsFailedCount",
        },
        {
            "id": "gs53EmitCourseCount",
            "op": "emit",
            "input": "gs53CourseCount",
            "saveAs": "gradeScopeCourseCount",
        },
    ]


def patch_flows(flows: dict) -> None:
    if "setGradeFilters" not in flows["flows"]:
        raise SystemExit("基线不是 0.1.52：缺少 setGradeFilters")
    if "gradeScope" in flows["flows"]:
        raise SystemExit("基线已包含 gradeScope，必须从 0.1.52 派生")
    flows["flows"]["gradeScope"] = {
        "id": "gradeScope",
        "steps": grade_scope_steps(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="可选：UI 侧视图补丁脚本（--target <0.1.53 目录>）；脚本不存在时复制基线视图",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}（0.1.52 尚未生成？）")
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
        print("note: 未找到视图补丁脚本，views.json 复制 0.1.52")
    else:
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")
    print(f"wrote {dst} from {args.source}")


if __name__ == "__main__":
    main()
