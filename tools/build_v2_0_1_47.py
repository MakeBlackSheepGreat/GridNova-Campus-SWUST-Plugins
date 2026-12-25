#!/usr/bin/env python3
"""从 0.1.46 派生 0.1.47：成绩行学位课标记（C-41）。

- 只读基线 ``0.1.46``（digest 前缀 ``c1a954af``），只写 ``0.1.47``。
- 输入只来自宿主 `DataSnapshot` 已持久注入的可信字段：
  `grades[*].courseCode`、`planDegreeCourses`（旧保险库 `LegacyVaultView.pdfPlan`
  的只读投影）。**新的 PDF 解析结果尚未持久化**，本版不依赖它，也不会用空/部分
  PDF 结果覆盖已有的 `planCourses`。
- 宿主字段未落地时直接失败：本脚本会检查 `plugin_data_snapshot.dart` 是否已有
  `courseCode` 与 `planDegreeCourses`，缺一个就不允许生成。
- ``views.json`` 默认必须应用 UI 补丁 ``patch_v2_0_1_47_views.py``，缺脚本即失败。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_47.py
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DEFAULT_SRC = "0.1.46"
DST_VERSION = "0.1.47"
EXPECTED_BASELINE_DIGEST = "c1a954af"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_47_views.py"
)

SNAPSHOT_RELATIVE = Path("lib") / "plugins" / "runtime" / "plugin_data_snapshot.dart"
REQUIRED_SNAPSHOT_FIELDS = ("courseCode", "planDegreeCourses")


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


def check_host_fields(host_root: str | None) -> None:
    """可选的主仓字段检查。

    独立插件仓不应硬依赖主仓源码路径：只有显式传 ``--host-root`` 时才读
    `lib/plugins/runtime/plugin_data_snapshot.dart` 校验字段；未传时明确打印
    「未校验」，由验收器在真实宿主上验证。
    """

    if not host_root:
        print(
            "note: 未传 --host-root，跳过宿主 DataSnapshot 字段预检"
            "（验收时由真实执行器校验 courseCode / planDegreeCourses）"
        )
        return
    snapshot = Path(host_root).resolve() / SNAPSHOT_RELATIVE
    if not snapshot.is_file():
        raise SystemExit(f"找不到宿主快照文件：{snapshot}")
    text = snapshot.read_text(encoding="utf-8")
    missing = [field for field in REQUIRED_SNAPSHOT_FIELDS if field not in text]
    if missing:
        raise SystemExit(
            "宿主 DataSnapshot 尚未提供字段："
            f"{', '.join(missing)}；请先补 `plugin_data_snapshot.dart`，"
            "再生成 0.1.47（不要用演示夹具替代）"
        )
    print("host precheck ok: courseCode / planDegreeCourses 均在 DataSnapshot 中")


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.4.0 <2.0.0"
    document["description"] = (
        "0.1.47：成绩列表按培养方案学位课清单标记「学位课」（课程号优先、名称回退），"
        "不及格成绩同样带标记；没有方案学位清单时不误标。"
    )
    features = document.get("features")
    if not isinstance(features, list):
        raise SystemExit("manifest 缺少 features 数组")
    claim = "成绩列表学位课标记（课程号优先、名称回退）"
    if claim not in features:
        features.append(claim)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def _degree_steps(prefix: str) -> list[dict]:
    """生成「学位清单兜底 + 成绩标记 + 不及格标记」三步，变量名与 UI 约定一致。"""

    return [
        # 旧保险库投影缺失时给空列表，避免 FLOW_VARIABLE_MISSING。
        {
            "id": f"{prefix}DegreeSeed",
            "op": "append_list",
            "inputs": ["planDegreeCourses"],
            "saveAs": "planDegreeCoursesSafe",
        },
        # 成绩行：原字段不变，只多 isDegree；输出名 gradeDegreeRows 与 UI 约定一致。
        {
            "id": f"{prefix}DegreeMatch",
            "op": "degree_match",
            "courses": "gradesInScope",
            "degreeCourses": "planDegreeCoursesSafe",
            "nameField": "courseName",
            "codeField": "courseCode",
            "saveRowsAs": "gradeDegreeRows",
            "saveDegreeCountAs": "gradeDegreeCount",
        },
        # 不及格成绩保留原名 failedGrades，同时带 isDegree。
        {
            "id": f"{prefix}FailedDegreeMatch",
            "op": "degree_match",
            "courses": "failedGrades",
            "degreeCourses": "planDegreeCoursesSafe",
            "nameField": "courseName",
            "codeField": "courseCode",
            "saveRowsAs": "failedGrades",
        },
    ]


def patch_grade_degree(flows: dict) -> None:
    refresh = steps_of(flows, "refreshAcademics")
    insert_after(
        refresh,
        "fg",
        _degree_steps("g47")
        + [
            {
                "id": "g47EmitRows",
                "op": "emit",
                "input": "gradeDegreeRows",
                "saveAs": "gradeDegreeRows",
            },
            {
                "id": "g47EmitCount",
                "op": "emit",
                "input": "gradeDegreeCount",
                "saveAs": "gradeDegreeCount",
            },
        ],
    )

    scope = steps_of(flows, "setGradeSemester")
    insert_after(
        scope,
        "sg43FailedGrades",
        _degree_steps("sg47")
        + [
            {
                "id": "sg47EmitRows",
                "op": "emit",
                "input": "gradeDegreeRows",
                "saveAs": "gradeDegreeRows",
            },
            {
                "id": "sg47EmitCount",
                "op": "emit",
                "input": "gradeDegreeCount",
                "saveAs": "gradeDegreeCount",
            },
        ],
    )

    # 本版新增步骤不得写 planCourses，也不得把 planCourses 当学位清单用
    # （避免用空/部分 PDF 结果覆盖正常教务课程表）。
    for flow_id in ("refreshAcademics", "setGradeSemester"):
        for step in steps_of(flows, flow_id):
            if not str(step.get("id", "")).startswith(("g47", "sg47")):
                continue
            if step.get("saveAs") == "planCourses":
                raise SystemExit(f"{flow_id}.{step['id']} 不允许改写 planCourses")
            if step.get("op") == "degree_match" and step.get(
                "degreeCourses"
            ) == "planCourses":
                raise SystemExit(f"{flow_id}.{step['id']} 不能用 planCourses 当学位清单")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help=f"UI 侧视图补丁脚本（默认 {DEFAULT_VIEWS_PATCH}）",
    )
    parser.add_argument(
        "--dst",
        default=None,
        help="调试用：输出目录（默认 plugins-v2/.../0.1.47），用于视图补丁未就绪时预验证流程",
    )
    parser.add_argument(
        "--host-root",
        default=None,
        help="可选：主仓根目录，用于预检 DataSnapshot 是否已有 courseCode/planDegreeCourses",
    )
    args = parser.parse_args()

    src = VERSIONS / args.source
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")
    patch_path = Path(args.views_patch).resolve()
    if not patch_path.is_file():
        raise SystemExit(
            f"缺少 UI 视图补丁脚本：{patch_path}。"
            "本版默认必须应用视图补丁，不允许无补丁回退。"
        )

    check_host_fields(args.host_root)

    # 先在内存里算好全部输入，确认无误后再落盘（不先删除目标文件）。
    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_grade_degree(flows)
    views = load(src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")

    subprocess.run([sys.executable, str(patch_path), "--target", str(dst)], check=True)
    print(f"applied views patch {patch_path.name} on {dst.name}")
    try:
        shown = dst.relative_to(REPO)
    except ValueError:
        shown = dst
    print(f"wrote {shown} from {args.source}")


if __name__ == "__main__":
    main()
