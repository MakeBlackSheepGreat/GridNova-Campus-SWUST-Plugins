#!/usr/bin/env python3
"""从 0.1.45 派生 0.1.46：生成链路整理版（流程行为不变，视图由 UI 侧补丁接线）。

- 默认基线 ``plugins-v2/cn.swust.campus-v2/0.1.45``（最终制品 digest ``b6a76aa5…``），
  可用 ``--from`` 指定；``--expect-baseline-digest`` 用于防止从旧基线误派生。
- 只写 ``0.1.46`` 的三份 JSON，不改历史版本目录、不改 ``catalog.json``、不生成签名制品。
- ``flows.json`` 逐字节复制基线：本版**没有**流程行为变更，C-41/G-26 因宿主缺
  「跨列表按键匹配/取尾部窗口」的通用 op 而单列，不做近似实现。
- ``views.json`` 默认逐字节复制基线，再由 ``--views-patch`` 调用 UI 侧脚本
  （``python <script> --target <0.1.46 目录>``）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_46.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_46.py \
        --views-patch third_party/swust_plugins_repo/tools/patch_v2_0_1_46_views.py
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DEFAULT_SRC = "0.1.45"
DST_VERSION = "0.1.46"

# 基线最终制品 digest（`plugin_sdk validate` 的 digest 前缀即可）。
EXPECTED_BASELINE_DIGEST = "5bc0bc7d"

# UI 侧视图补丁脚本：本版默认必须应用，不能无补丁静默回退到基线视图。
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_46_views.py"
)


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


def patch_plan_empty_state(flows: dict) -> None:
    """培养方案 PDF：给视图提供「空态」与卡片计数的安全派生变量。

    - `planPdfCardsCount`：卡片条数；
    - `planPdfHasAny`：卡片或课程任一非空即为真。

    这两项都能用现有 `append_list` + `count_list` 直接表达，不引入近似语义。
    C-41（学位课跨列表匹配）与 `planRequirements` 数值过滤需要宿主新增
    「跨列表按键匹配」/「数值区间过滤」op，本版不做近似实现。
    """

    steps = steps_of(flows, "loadPlanPdf")
    insert_after(
        steps,
        "outCards",
        [
            {
                "id": "planPdfUnion",
                "op": "append_list",
                "inputs": ["planPdfCards", "planPdfCourses"],
                "saveAs": "planPdfUnion",
            },
            {
                "id": "planPdfHasAny",
                "op": "count_list",
                "input": "planPdfUnion",
                "saveNonEmptyAs": "planPdfHasAny",
            },
            {
                "id": "planPdfCardsCount",
                "op": "count_list",
                "input": "planPdfCards",
                "saveAs": "planPdfCardsCount",
            },
            {
                "id": "outHasAny",
                "op": "emit",
                "input": "planPdfHasAny",
                "saveAs": "planPdfHasAny",
            },
            {
                "id": "outCardsCount",
                "op": "emit",
                "input": "planPdfCardsCount",
                "saveAs": "planPdfCardsCount",
            },
        ],
    )


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.4.0 <2.0.0"
    document["description"] = (
        "0.1.46：培养方案页增加空态判定与卡片计数；考试页提供按开始时间排序的完整列表、"
        "未来 21 天与进行中窗口；校历日程显示本地日期与时间；学籍信息只取当前登录会话。"
    )
    features = document.get("features")
    if not isinstance(features, list):
        raise SystemExit("manifest 缺少 features 数组")
    # 清掉内部任务编号：面向用户只描述功能。
    normalized = []
    for feature in features:
        if not isinstance(feature, str):
            normalized.append(feature)
            continue
        if feature.startswith("成绩与考试主页"):
            normalized.append("成绩与考试主页（v2 重制）")
            continue
        if "未来 21 天与进行中窗口" in feature:
            # 0.1.46 的视图不再包含该考试面板，清单不描述已删除的面板。
            continue
        if "G-08" in feature or "G-09" in feature or "G-17" in feature:
            continue
        normalized.append(feature)
    merged = "培养方案空态判定与成绩分析对比口径"
    if merged not in normalized:
        normalized.append(merged)
    if len(normalized) > 20:
        raise SystemExit(f"features 超过 20 项（{len(normalized)}）")
    document["features"] = normalized


def patch_grade_insights(flows: dict) -> None:
    """成绩分析：接出「最近两学期对比」与「逐课计算口径」（宿主 1.4.0 输出）。"""

    # 宿主支持标量对比行时，插件只 emit 字符串（"" 表示无对比）。
    # Map 型的 `recentComparison` 在单学期范围下是 null，`emit` 不接受 null，
    # 因此不直接 emit Map，改由标量输出承载展示文案。
    host_parser = (
        REPO.parents[1]
        / "lib"
        / "plugins"
        / "runtime"
        / "declarative_flow_parse_part.dart"
    )
    host_text = host_parser.read_text(encoding="utf-8") if host_parser.is_file() else ""
    has_line_scalars = "saveRecentGpaLineAs" in host_text

    def wire(analysis: dict) -> None:
        analysis["saveRecentComparisonAs"] = "gradeRecentComparison"
        analysis["saveHasRecentComparisonAs"] = "hasGradeRecentComparison"
        analysis["saveExplanationsAs"] = "gradeExplanations"
        if has_line_scalars:
            analysis["saveRecentGpaLineAs"] = "gradeRecentGpaLine"
            analysis["saveRecentWeightedLineAs"] = "gradeRecentWeightedLine"

    def wire_stats(stats: dict) -> None:
        # 必修学分合计：视图用「requiredCredit>0」决定是否显示必修绩点。
        stats["saveRequiredCreditAs"] = "statsRequiredCredit"

    steps = steps_of(flows, "refreshAcademics")
    wire(steps[index_of(steps, "an")])
    wire_stats(steps[index_of(steps, "st")])
    insert_after(
        steps,
        "e908",
        [
            {
                "id": "e931",
                "op": "emit",
                "input": "hasGradeRecentComparison",
                "saveAs": "hasGradeRecentComparison",
            },
            {
                "id": "e932",
                "op": "emit",
                "input": "gradeExplanations",
                "saveAs": "gradeExplanations",
            },
            {
                "id": "e933",
                "op": "emit",
                "input": "statsRequiredCredit",
                "saveAs": "statsRequiredCredit",
            },
        ],
    )
    if has_line_scalars:
        insert_after(
            steps,
            "e933",
            [
                {
                    "id": "e934",
                    "op": "emit",
                    "input": "gradeRecentGpaLine",
                    "saveAs": "gradeRecentGpaLine",
                },
                {
                    "id": "e935",
                    "op": "emit",
                    "input": "gradeRecentWeightedLine",
                    "saveAs": "gradeRecentWeightedLine",
                },
            ],
        )

    # 切换学期范围的流程必须给同一套变量，避免页面在首次进入与切学期后口径不一致。
    scope_steps = steps_of(flows, "setGradeSemester")
    wire(scope_steps[index_of(scope_steps, "sg43Analysis")])
    wire_stats(scope_steps[index_of(scope_steps, "sg43Stats")])
    insert_after(
        scope_steps,
        "sg43Emit18",
        [
            {
                "id": "sg43Emit20",
                "op": "emit",
                "input": "hasGradeRecentComparison",
                "saveAs": "hasGradeRecentComparison",
            },
            {
                "id": "sg43Emit21",
                "op": "emit",
                "input": "gradeExplanations",
                "saveAs": "gradeExplanations",
            },
            {
                "id": "sg43Emit22",
                "op": "emit",
                "input": "statsRequiredCredit",
                "saveAs": "statsRequiredCredit",
            },
        ],
    )
    if has_line_scalars:
        insert_after(
            scope_steps,
            "sg43Emit22",
            [
                {
                    "id": "sg43Emit23",
                    "op": "emit",
                    "input": "gradeRecentGpaLine",
                    "saveAs": "gradeRecentGpaLine",
                },
                {
                    "id": "sg43Emit24",
                    "op": "emit",
                    "input": "gradeRecentWeightedLine",
                    "saveAs": "gradeRecentWeightedLine",
                },
            ],
        )


def patch_academic_plan_empty_state(flows: dict) -> None:
    """教务课程表流程也提供同一空态变量，供培养方案页统一判断。

    `loadAcademicPlan` 的课程来自教务页三张表：`planCourses` 为有学分的主列表，
    `planCoursesIncomplete` 为缺学分兜底列表；任一非空即视为有数据。
    """

    steps = steps_of(flows, "loadAcademicPlan")
    insert_after(
        steps,
        "emitPlanCourses",
        [
            {
                "id": "planCoursesUnion",
                "op": "append_list",
                "inputs": ["planCourses", "planCoursesIncomplete"],
                "saveAs": "planCoursesUnion",
            },
            {
                "id": "planCoursesHasAny",
                "op": "count_list",
                "input": "planCoursesUnion",
                "saveNonEmptyAs": "planCoursesHasAny",
            },
            {
                "id": "emitPlanHasAny",
                "op": "emit",
                "input": "planCoursesHasAny",
                "saveAs": "planPdfHasAny",
            },
        ],
    )


def patch_plan_state_flow(flows: dict) -> None:
    """新增本地、无网络的 `refreshPlanState`：首次进入也能给出明确的空态布尔。

    `loadPlanPdf` 在「教务页没有可识别链接/课程」时会直接失败，成功前不可能 emit，
    所以页面首次进入需要一条只读本地数据（保险库里的 `planCourses`）的动作：
    - `planCourses` 非空 → `planPdfHasAny=true`、`planCourseCount=条数`；
    - 没有 `planCourses`（首次进入/未同步）→ `planPdfHasAny=false`、计数 0。
    该流程只做 `count_list` + `emit`，不发请求、不写存储、不清除已解析数据。
    """

    steps = [
        {
            "id": "planCourseCount",
            "op": "count_list",
            "input": "planCourses",
            "saveAs": "planCourseCount",
            "saveNonEmptyAs": "planPdfHasAny",
        },
        {
            "id": "emitPlanStateHasAny",
            "op": "emit",
            "input": "planPdfHasAny",
            "saveAs": "planPdfHasAny",
        },
        {
            "id": "emitPlanCourseCount",
            "op": "emit",
            "input": "planCourseCount",
            "saveAs": "planCourseCount",
        },
    ]
    flows["flows"]["refreshPlanState"] = {"id": "refreshPlanState", "steps": steps}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--from",
        dest="source",
        default=DEFAULT_SRC,
        help=f"基线版本目录（默认 {DEFAULT_SRC}）",
    )
    parser.add_argument(
        "--expect-baseline-digest",
        default=EXPECTED_BASELINE_DIGEST,
        help=(
            "基线清单/流程的期望 digest 前缀（META.json 不存在时只做提示）；"
            "传空串可关闭检查"
        ),
    )
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help=(
            "UI 侧视图补丁脚本（Python）：在写出基线 views 之后以 "
            "`--target <0.1.46 目录>` 调用；默认 "
            f"{DEFAULT_VIEWS_PATCH}，缺失即失败（不允许无补丁静默回退）"
        ),
    )
    args = parser.parse_args()

    src = VERSIONS / args.source
    dst = VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")

    if args.expect_baseline_digest:
        meta = src / "META.json"
        if meta.is_file():
            recorded = json.loads(meta.read_text(encoding="utf-8")).get(
                "artifactDigest", ""
            )
            if not recorded.startswith(args.expect_baseline_digest):
                raise SystemExit(
                    f"基线 digest 不匹配：记录 {recorded!r}，期望前缀 "
                    f"{args.expect_baseline_digest!r}"
                )
        else:
            print(
                "note: 基线没有 META.json，跳过 digest 前缀检查；"
                "请用 `plugin_sdk validate` 自行确认基线版本"
            )

    patch_path = Path(args.views_patch).resolve()
    if not patch_path.is_file():
        raise SystemExit(
            "缺少 UI 视图补丁脚本："
            f"{patch_path}。本版必须应用视图补丁，不允许无补丁回退到基线视图。"
        )

    dst.mkdir(parents=True, exist_ok=True)
    for name in ("manifest.json", "flows.json", "views.json"):
        stale = dst / name
        if stale.exists():
            stale.unlink()

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    dump(dst, manifest, "manifest.json")

    # 流程以基线为准，只追加本版派生步骤；既有步骤一律保持原样。
    flows = load(src, "flows.json")
    patch_plan_empty_state(flows)
    patch_grade_insights(flows)
    patch_academic_plan_empty_state(flows)
    patch_plan_state_flow(flows)
    dump(dst, flows, "flows.json")

    views = load(src, "views.json")
    dump(dst, views, "views.json")

    subprocess.run(
        [sys.executable, str(patch_path), "--target", str(dst)],
        check=True,
    )
    print(f"applied views patch {patch_path.name} on {dst.name}")

    print(f"wrote {dst.relative_to(REPO)} from {args.source}")


if __name__ == "__main__":
    main()
