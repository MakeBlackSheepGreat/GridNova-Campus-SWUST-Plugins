#!/usr/bin/env python3
"""从 0.1.48 派生 0.1.49：成绩分析的「筛选口径 vs 全量口径」拆分。

- 分布与逐课计算口径（前 5 条）取**当前筛选结果**（`gradesInScope`）；
- 学期趋势与最近两学期对比取**全部成绩**（`grades`），切学期后不再丢其他学期；
- 新增 `gradeFilteredCount` 供「当前筛选分布（N 条）」标题使用；
- 只读本地数据、无网络、无存储写入；不改写 `planCourses`。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_49.py

``--views-patch`` 默认值写成仓根相对路径，但解析时依次尝试「仓根、插件仓、
``tools/``、当前目录」，从插件仓目录或任意 cwd 运行都能找到脚本；
``--from`` 同时接受版本号与已存在的目录（先在临时目录做合成回归时用）。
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
DEFAULT_SRC = "0.1.48"
DST_VERSION = "0.1.49"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_49_views.py"
)

SCOPED_BUCKETS = (
    "anBucket90",
    "anBucket80",
    "anBucket70",
    "anBucket60",
    "anBucketFail",
    "anNonNumeric",
)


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


def resolve_src(value: str) -> Path:
    """基线：可写版本号，也可写已有目录（便于先在临时目录跑合成回归）。"""

    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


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
    document["hostRange"] = ">=1.5.0 <2.0.0"
    document["description"] = (
        "0.1.49：成绩分布与逐课口径按当前筛选结果统计，学期趋势与最近两学期对比使用全部成绩；"
        "筛选分布标题显示筛选后的条数。"
    )


def patch_analysis_scope(flows: dict) -> None:
    """两个成绩入口都要把「筛选口径」与「全量口径」拆开。"""

    for flow_id, analysis_id, emit_map in (
        (
            "refreshAcademics",
            "an",
            {
                "e11": "anBucket90",
                "e12": "anBucket80",
                "e13": "anBucket70",
                "e14": "anBucket60",
                "e15": "anBucketFail",
                "e16": "anNonNumeric",
            },
        ),
        (
            "setGradeSemester",
            "sg43Analysis",
            {
                # `sg43Emit0`~`sg43Emit9` 依次是 stats*/sim* 标量，
                # 分布桶从 `sg43Emit10` 起，误写成 Emit5 会把这几个标量 emit
                # 改指到分布变量（statsFailedCount 首当其冲）。
                "sg43Emit10": "anBucket90",
                "sg43Emit11": "anBucket80",
                "sg43Emit12": "anBucket70",
                "sg43Emit13": "anBucket60",
                "sg43Emit14": "anBucketFail",
                "sg43Emit15": "anNonNumeric",
            },
        ),
    ):
        steps = steps_of(flows, flow_id)
        analysis = steps[index_of(steps, analysis_id)]
        # 全量口径：趋势与最近对比取 `grades`（不再依赖学期范围）。
        analysis["input"] = "grades"
        analysis.pop("saveExplanationsAs", None)

        scoped = {
            "id": f"{analysis_id}Scoped",
            "op": "grade_analysis",
            "input": "gradesInScope",
            "saveBucket90As": "anScopedBucket90",
            "saveBucket80As": "anScopedBucket80",
            "saveBucket70As": "anScopedBucket70",
            "saveBucket60As": "anScopedBucket60",
            "saveBucketFailAs": "anScopedBucketFail",
            "saveNonNumericAs": "anScopedNonNumeric",
            "saveExplanationsAs": "gradeExplanations",
        }
        insert_after(steps, analysis_id, [scoped])
        # 分布类 emit 改指 scoped 变量；趋势/对比 emit 保持指向全量变量。
        scoped_targets = {
            "anBucket90": "anScopedBucket90",
            "anBucket80": "anScopedBucket80",
            "anBucket70": "anScopedBucket70",
            "anBucket60": "anScopedBucket60",
            "anBucketFail": "anScopedBucketFail",
            "anNonNumeric": "anScopedNonNumeric",
        }
        for emit_id, target in emit_map.items():
            step = steps[index_of(steps, emit_id)]
            if step.get("op") != "emit" or step.get("input") != target:
                raise SystemExit(
                    f"{flow_id}.{emit_id} 期望指向 {target}，"
                    f"实际 op={step.get('op')} input={step.get('input')}"
                    f"（基线分布 emit 下标错位）"
                )
            step["input"] = scoped_targets[target]

        # 防回归：分布变量改由 scoped 分析产出后，不应再有 emit 指向全量桶。
        for step in steps:
            if step.get("op") != "emit":
                continue
            if step.get("input") in scoped_targets:
                raise SystemExit(
                    f"{flow_id}.{step.get('id')} 仍 emit 全量分布变量 "
                    f"{step.get('input')}（应为 anScoped*）"
                )

        # 筛选后条数：分布标题「当前筛选分布（N 条）」。
        insert_after(
            steps,
            f"{analysis_id}Scoped",
            [
                {
                    "id": f"{analysis_id}ScopedCount",
                    "op": "count_list",
                    "input": "gradesInScope",
                    "saveAs": "gradeFilteredCount",
                },
                {
                    "id": f"{analysis_id}EmitFilteredCount",
                    "op": "emit",
                    "input": "gradeFilteredCount",
                    "saveAs": "gradeFilteredCount",
                },
            ],
        )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--views-patch", default=DEFAULT_VIEWS_PATCH)
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}（0.1.48 尚未生成？）")
    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        raise SystemExit(
            f"缺少 UI 视图补丁脚本：{patch_path}"
            f"（本版默认必须应用视图补丁；可用 --views-patch 指定，"
            f"或从仓根运行本脚本）"
        )

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_analysis_scope(flows)
    views = load(src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")
    subprocess.run([sys.executable, str(patch_path), "--target", str(dst)], check=True)
    print(f"applied views patch {patch_path.name} on {dst.name}")
    print(f"wrote {dst} from {args.source}")


if __name__ == "__main__":
    main()
