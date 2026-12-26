#!/usr/bin/env python3
"""从 0.1.53 派生 0.1.54：新增独立成绩洞察流 ``gradeInsights``。

矩阵 A2 剩余的数据面（G-39/G-41 为主，复用宿主已具备的 G-12/G-13/G-14、
G-21/G-22、G-25/G-26/G-28、G-27/G-29/G-30/G-31）：

- ``grade_stats`` 给累计绩点/加权均分/必修绩点/已修需修/失败数；
- ``grade_analysis`` 给五档分布、非数值数、学期趋势（每学期绩点与加权均分）、
  最近两学期对比行与逐课口径；
- ``gpa_projection`` 给试算绩点（2 位）与所需分数（1 位或「不可达」）；
- 有效成绩门数按基准口径现算：``credit > 0`` 且 ``score``/``gradePoint``
  至少一项存在，供「按当前 N 门有效成绩计算」原文使用；
- ``flows`` 从 ``0.1.53`` 链式派生；``views.json`` 默认取 ``0.1.52``，
  这样后续补齐的 .52 UI 补丁会随重跑一起继承（本版不改任何前端文件）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_54.py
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
DEFAULT_SRC = "0.1.53"
DEFAULT_VIEWS_SRC = "0.1.52"
DST_VERSION = "0.1.54"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_54_views.py"
)

# credit > 0 的文本判定：宿主把 double 转成文本后匹配，"0" 与 "0.0" 都不算。
POSITIVE_CREDIT = r"^(?!0(?:\.0+)?$).+"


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
    document["hostRange"] = ">=1.6.0 <2.0.0"
    document["description"] = (
        "0.1.54：新增成绩洞察流（试算文案与有效成绩门数、累计/必修统计、"
        "五档分布、学期趋势与最近对比、逐课口径）；成绩范围、培养方案与考试沿用 0.1.53。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "成绩洞察与试算"
    if merged not in features:
        if len(features) >= 20:
            features[-1] = f"{features[-1]}；{merged}"
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def grade_insights_steps() -> list[dict]:
    """成绩洞察：统计 → 分布/趋势 → 有效门数 → 试算 → 文案。"""

    return [
        {
            "id": "gi54GradesSeed",
            "op": "append_list",
            "inputs": ["grades"],
            "saveAs": "gi54Grades",
        },
        # 试算默认值与 v5.1.1 弹窗一致：3.50 / 3 / 85。
        {
            "id": "gi54TargetSeed",
            "op": "default_var",
            "input": "targetGpa",
            "default": "3.50",
            "saveAs": "gi54Target",
        },
        {
            "id": "gi54CreditsSeed",
            "op": "default_var",
            "input": "projectedCredits",
            "default": "3",
            "saveAs": "gi54Credits",
        },
        {
            "id": "gi54ScoreSeed",
            "op": "default_var",
            "input": "projectedScore",
            "default": "85",
            "saveAs": "gi54Score",
        },
        # 累计与必修口径（G-12/G-13/G-14）。
        {
            "id": "gi54Stats",
            "op": "grade_stats",
            "input": "gi54Grades",
            "saveGpaTextAs": "gi54GpaText",
            "saveWeightedAverageTextAs": "gi54WeightedText",
            "saveRequiredGpaTextAs": "gi54RequiredGpaText",
            "saveRequiredCreditAs": "gi54RequiredCredit",
            "saveTotalCreditTextAs": "gi54TotalCreditText",
            "saveEarnedCreditTextAs": "gi54EarnedCreditText",
            "saveFailedCountAs": "gi54FailedCount",
            "saveCourseCountAs": "gi54CourseCount",
            "saveSimGpaAs": "gi54SimGpa",
            "saveSimCreditsAs": "gi54SimCredits",
            "saveSimCreditsTextAs": "gi54SimCreditsText",
        },
        # 分布、趋势与逐课口径（G-21/G-22、G-25/G-26/G-28、G-27/G-29/G-30/G-31）。
        {
            "id": "gi54Analysis",
            "op": "grade_analysis",
            "input": "gi54Grades",
            "saveBucket90As": "gi54Bucket90",
            "saveBucket80As": "gi54Bucket80",
            "saveBucket70As": "gi54Bucket70",
            "saveBucket60As": "gi54Bucket60",
            "saveBucketFailAs": "gi54BucketFail",
            "saveNonNumericAs": "gi54NonNumeric",
            "saveTrendAs": "gi54Trend",
            "saveTrendCountAs": "gi54TrendCount",
            "saveRecentComparisonAs": "gi54Recent",
            "saveHasRecentComparisonAs": "gi54HasRecent",
            "saveRecentGpaLineAs": "gi54RecentGpaLine",
            "saveRecentWeightedLineAs": "gi54RecentWeightedLine",
            "saveExplanationsAs": "gi54Explanations",
        },
        # 有效成绩门数：credit > 0 且（有分数或有教务绩点）。
        {
            "id": "gi54PositiveCredit",
            "op": "filter_list",
            "input": "gi54Grades",
            "field": "credit",
            "matches": POSITIVE_CREDIT,
            "saveAs": "gi54PositiveCredit",
        },
        {
            "id": "gi54ValidRows",
            "op": "filter_list",
            "input": "gi54PositiveCredit",
            "fields": ["score", "gradePoint"],
            "notEmpty": True,
            "saveAs": "gi54ValidRows",
        },
        {
            "id": "gi54SampleCount",
            "op": "count_list",
            "input": "gi54ValidRows",
            "saveAs": "gi54SampleCount",
        },
        # 试算：基点与学分取「有效成绩」口径，与基准 simulateGpa 一致。
        {
            "id": "gi54Projection",
            "op": "gpa_projection",
            "currentGpa": "gi54SimGpa",
            "currentCredits": "gi54SimCredits",
            "targetGpa": "gi54Target",
            "projectedCredits": "gi54Credits",
            "projectedScore": "gi54Score",
            "saveProjectedAs": "gi54Projected",
            "saveRequiredAs": "gi54Required",
            "saveReachableAs": "gi54Reachable",
        },
        {
            "id": "gi54ProjectedLine",
            "op": "set",
            "value": "试算后绩点 {{gi54Projected}}",
            "saveAs": "gi54ProjectedLine",
        },
        {
            "id": "gi54ReachLine",
            "op": "set",
            "value": (
                "达到目标约需 {{gi54Required}} 分"
                "（按当前{{gi54SampleCount}}门有效成绩计算）"
            ),
            "saveAs": "gi54ReachLine",
        },
        {
            "id": "gi54UnreachableLine",
            "op": "set",
            "value": "按输入学分计算，目标超过五分制上限",
            "saveAs": "gi54UnreachableLine",
        },
        # 输出：统计。
        {
            "id": "gi54EmitGpa",
            "op": "emit",
            "input": "gi54GpaText",
            "saveAs": "insightsGpaText",
        },
        {
            "id": "gi54EmitWeighted",
            "op": "emit",
            "input": "gi54WeightedText",
            "saveAs": "insightsWeightedText",
        },
        {
            "id": "gi54EmitRequiredGpa",
            "op": "emit",
            "input": "gi54RequiredGpaText",
            "saveAs": "insightsRequiredGpaText",
        },
        {
            "id": "gi54EmitRequiredCredit",
            "op": "emit",
            "input": "gi54RequiredCredit",
            "saveAs": "insightsRequiredCredit",
        },
        {
            "id": "gi54EmitTotalCredit",
            "op": "emit",
            "input": "gi54TotalCreditText",
            "saveAs": "insightsTotalCreditText",
        },
        {
            "id": "gi54EmitEarnedCredit",
            "op": "emit",
            "input": "gi54EarnedCreditText",
            "saveAs": "insightsEarnedCreditText",
        },
        {
            "id": "gi54EmitFailed",
            "op": "emit",
            "input": "gi54FailedCount",
            "saveAs": "insightsFailedCount",
        },
        {
            "id": "gi54EmitCourseCount",
            "op": "emit",
            "input": "gi54CourseCount",
            "saveAs": "insightsCourseCount",
        },
        # 输出：分布。
        {
            "id": "gi54EmitBucket90",
            "op": "emit",
            "input": "gi54Bucket90",
            "saveAs": "insightsBucket90",
        },
        {
            "id": "gi54EmitBucket80",
            "op": "emit",
            "input": "gi54Bucket80",
            "saveAs": "insightsBucket80",
        },
        {
            "id": "gi54EmitBucket70",
            "op": "emit",
            "input": "gi54Bucket70",
            "saveAs": "insightsBucket70",
        },
        {
            "id": "gi54EmitBucket60",
            "op": "emit",
            "input": "gi54Bucket60",
            "saveAs": "insightsBucket60",
        },
        {
            "id": "gi54EmitBucketFail",
            "op": "emit",
            "input": "gi54BucketFail",
            "saveAs": "insightsBucketFail",
        },
        {
            "id": "gi54EmitNonNumeric",
            "op": "emit",
            "input": "gi54NonNumeric",
            "saveAs": "insightsNonNumeric",
        },
        # 输出：趋势与最近对比。
        {
            "id": "gi54EmitTrend",
            "op": "emit",
            "input": "gi54Trend",
            "saveAs": "insightsTrend",
        },
        {
            "id": "gi54EmitTrendCount",
            "op": "emit",
            "input": "gi54TrendCount",
            "saveAs": "insightsTrendCount",
        },
        {
            "id": "gi54EmitHasRecent",
            "op": "emit",
            "input": "gi54HasRecent",
            "saveAs": "insightsHasRecentComparison",
        },
        {
            "id": "gi54EmitRecentGpa",
            "op": "emit",
            "input": "gi54RecentGpaLine",
            "saveAs": "insightsRecentGpaLine",
        },
        {
            "id": "gi54EmitRecentWeighted",
            "op": "emit",
            "input": "gi54RecentWeightedLine",
            "saveAs": "insightsRecentWeightedLine",
        },
        {
            "id": "gi54EmitExplanations",
            "op": "emit",
            "input": "gi54Explanations",
            "saveAs": "insightsExplanations",
        },
        # 输出：试算。
        {
            "id": "gi54EmitProjected",
            "op": "emit",
            "input": "gi54Projected",
            "saveAs": "insightsProjectedGpaText",
        },
        {
            "id": "gi54EmitRequired",
            "op": "emit",
            "input": "gi54Required",
            "saveAs": "insightsRequiredScoreText",
        },
        {
            "id": "gi54EmitReachable",
            "op": "emit",
            "input": "gi54Reachable",
            "saveAs": "insightsReachableText",
        },
        {
            "id": "gi54EmitSampleCount",
            "op": "emit",
            "input": "gi54SampleCount",
            "saveAs": "insightsSampleCount",
        },
        {
            "id": "gi54EmitProjectedLine",
            "op": "emit",
            "input": "gi54ProjectedLine",
            "saveAs": "insightsProjectedLine",
        },
        {
            "id": "gi54EmitReachLine",
            "op": "emit",
            "input": "gi54ReachLine",
            "saveAs": "insightsReachLine",
        },
        {
            "id": "gi54EmitUnreachableLine",
            "op": "emit",
            "input": "gi54UnreachableLine",
            "saveAs": "insightsUnreachableLine",
        },
    ]


def patch_flows(flows: dict) -> None:
    if "gradeScope" not in flows["flows"]:
        raise SystemExit("基线不是 0.1.53：缺少 gradeScope")
    if "gradeInsights" in flows["flows"]:
        raise SystemExit("基线已包含 gradeInsights，必须从 0.1.53 派生")
    flows["flows"]["gradeInsights"] = {
        "id": "gradeInsights",
        "steps": grade_insights_steps(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-from",
        default=DEFAULT_VIEWS_SRC,
        help="视图来源版本（默认 0.1.52，继承后续补齐的 .52 UI）",
    )
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="可选：UI 侧视图补丁脚本（--target <0.1.54 目录>）；不存在时直接复制视图来源",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_dir(args.source)
    views_src = resolve_dir(args.views_from)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少流基线目录 {src}（0.1.53 尚未生成？）")
    if not views_src.is_dir():
        raise SystemExit(f"缺少视图来源目录 {views_src}（0.1.52 尚未生成？）")
    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        patch_path = None

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_flows(flows)
    views = load(views_src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")
    if patch_path is None:
        print(f"note: 未找到视图补丁脚本，views.json 复制 {args.views_from}")
    else:
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")
    print(f"wrote {dst} (flows from {args.source}, views from {args.views_from})")


if __name__ == "__main__":
    main()
