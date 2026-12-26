#!/usr/bin/env python3
"""从 0.1.57 派生 0.1.58：成绩范围实时链路收敛（G-58/G-59/G-60，兼修 G-51 默认序）。

0.1.57 的 ``refreshAcademics`` 与 ``setGradeSemester`` 仍用 ``exam_overview``
把成绩行当作“没有考试日期的考试”处理。``exam_overview`` 的 ``all`` 输出会按
考试阶段分组，并在日期为空时按课程名排序，导致：

* 成绩页默认顺序不是 v5.1.1 的仓库原序（G-51/G-60）；
* 选中学期后的行序也不是该学期在快照中的原序（G-60）；
* 学期选项/统计/范围行继续依赖考试算子，``gradeScope`` 虽已实现但不在实时链路。

本脚本只改这两条 flow 的成绩范围段，改为与 ``gradeScope`` 同口径的成绩原生步骤：

1. 从成绩行的 ``semesterId`` 去空、去重，得到“真的有成绩”的学期 id；
2. 用这些 id 过滤 ``semesters``，按 ``startDate`` 倒序，首项补「全部修读记录」；
3. 选中 id 失效时回退「全部修读记录」，并把生效 id/标题一起 emit；
4. 按生效范围过滤原始成绩行，保持宿主快照原序（范围为空时包含无学期记录）；
5. 后续既有 ``grade_stats`` / ``grade_analysis`` / ``degree_match`` / emit
   继续消费 ``gradesInScope``，因此统计、分析、学位课与默认排序一起收敛。

派生与幂等：

* 输入固定为 ``0.1.57``；重复执行对同一输入生成相同的 ``manifest.json``、
  ``flows.json``、``views.json`` 字节（views 为原字节复制，flows 按固定步骤模板
  替换两条目标 flow）；
* ``--check`` 不写目标目录，只在临时目录重算并逐文件比较，用于确认 ``0.1.58``
  仍可由 ``0.1.57`` 复现；
* 生成后 ``0.1.57`` 与 ``0.1.58`` 的 views 应逐字节一致；flows 仅
  ``refreshAcademics`` / ``setGradeSemester`` 两条不同，其它 flow 与顶层字段不变。
* ``0.1.57`` 的视图已使用协议 1.7.0 字段（listPadding、G-57 顶距、tag 样式、
  styledText.fontSize、G-50 sort* 等），因此 ``0.1.58`` 的 ``hostRange``
  同步为 ``>=1.7.0 <2.0.0``；基线 hostRange 不匹配时脚本直接失败。

非目标：

* 不改 ``views.json``，逐字节复制 0.1.57（避免与 UI/G-57 代理冲突）；
* 不改其它 flow、权限、contributes、插件名称；
* 不处理 G-50 宿主排序菜单样式、G-43 大小写搜索、G-52~G-56 行卡细节；
* 不访问网络、设备、output/、captures 或真实账号数据。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_58.py
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DEFAULT_SRC = "0.1.57"
DST_VERSION = "0.1.58"

REFRESH_FLOW = "refreshAcademics"
SEMESTER_FLOW = "setGradeSemester"

REFRESH_REMOVE_IDS = (
    "g43ExamOverview",
    "g43NonEmptyOptions",
    "g43AllOption",
    "g43Options",
    "g43SelectedRows",
    "g43SelectedLabel",
)
SEMESTER_REMOVE_IDS = (
    "sg43ExamOverview",
    "sg43NonEmptyOptions",
    "sg43AllOption",
    "sg43Options",
    "sg43SelectedRows",
    "sg43SelectedLabel",
)


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def resolve_dir(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def grade_scope_steps(
    *,
    prefix: str,
    candidate_var: str,
    options_var: str,
    scope_var: str,
    label_var: str,
) -> list[dict]:
    """生成成绩原生范围步骤；输出变量名与 0.1.57 视图契约保持一致。"""

    def step(step_id: str, op: str, **fields: object) -> dict:
        return {"id": f"{prefix}{step_id}", "op": op, **fields}

    return [
        # 快照缺变量时也不能抛：append_list 会把缺失输入当作空列表。
        step("GradesSeed", "append_list", inputs=["grades"], saveAs=f"{prefix}Grades"),
        step(
            "SemestersSeed",
            "append_list",
            inputs=["semesters"],
            saveAs=f"{prefix}Semesters",
        ),
        # 只从成绩行收集非空 semesterId，再 uniqueBy 去重。
        step(
            "GradeSemesterMap",
            "map_records",
            input=f"{prefix}Grades",
            saveAs=f"{prefix}GradeSemesterRows",
            skipNonMapItems=True,
            fields={
                "value": {
                    "path": "semesterId",
                    "type": "string",
                    "default": "",
                }
            },
        ),
        step(
            "GradeSemesterNonEmpty",
            "filter_list",
            input=f"{prefix}GradeSemesterRows",
            field="value",
            notEmpty=True,
            saveAs=f"{prefix}GradeSemesterNonEmpty",
        ),
        step(
            "GradeSemesterIds",
            "append_list",
            inputs=[f"{prefix}GradeSemesterNonEmpty"],
            uniqueBy="value",
            saveAs=f"{prefix}GradeSemesterIds",
        ),
        # 学期行投影：value=id、label=name、sortDate=startDate。
        step(
            "OptionMap",
            "map_records",
            input=f"{prefix}Semesters",
            saveAs=f"{prefix}OptionRows",
            itemsMissingAsEmpty=True,
            skipNonMapItems=True,
            fields={
                "value": {"path": "id", "type": "string", "default": ""},
                "label": {"path": "name", "type": "string", "default": ""},
                "sortDate": {
                    "path": "startDate",
                    "type": "string",
                    "default": "",
                },
            },
        ),
        step(
            "OptionInGrades",
            "filter_list",
            input=f"{prefix}OptionRows",
            field="value",
            inFieldVar=f"{prefix}GradeSemesterIds",
            inField="value",
            saveAs=f"{prefix}OptionInGrades",
        ),
        step(
            "OptionsSorted",
            "sort_list",
            input=f"{prefix}OptionInGrades",
            keys=[
                {
                    "field": "sortDate",
                    "order": "desc",
                    "missing": "last",
                    "kind": "dateTime",
                }
            ],
            saveAs=f"{prefix}OptionsSorted",
        ),
        step(
            "AllOption",
            "set",
            value=[{"value": "", "label": "全部修读记录"}],
            saveAs=f"{prefix}AllOption",
        ),
        # uniqueBy 保证首项只有一份「全部修读记录」。
        step(
            "Options",
            "append_list",
            inputs=[f"{prefix}AllOption", f"{prefix}OptionsSorted"],
            uniqueBy="value",
            saveAs=options_var,
        ),
        # 候选 id 有效则命中；失效/未知/空串只命中「全部」，随后取第 0 项。
        step(
            "MatchOption",
            "filter_list",
            input=options_var,
            field="value",
            equalsVar=candidate_var,
            saveAs=f"{prefix}MatchOption",
        ),
        step(
            "MatchOrAll",
            "append_list",
            inputs=[f"{prefix}MatchOption", f"{prefix}AllOption"],
            uniqueBy="value",
            saveAs=f"{prefix}MatchOrAll",
        ),
        step(
            "EffectiveScope",
            "extract",
            format="json",
            input=f"{prefix}MatchOrAll",
            path="0.value",
            saveAs=scope_var,
        ),
        step(
            "EffectiveLabel",
            "extract",
            format="json",
            input=f"{prefix}MatchOrAll",
            path="0.label",
            saveAs=label_var,
        ),
        # 范围为空时 optionalVars 让谓词中性化，保留全部成绩（含无学期记录）与原序。
        step(
            "Rows",
            "filter_list",
            input=f"{prefix}Grades",
            field="semesterId",
            equalsVar=scope_var,
            optionalVars=True,
            saveAs="gradesInScope",
        ),
    ]


def replace_steps(flow: dict, remove_ids: tuple[str, ...], new_steps: list[dict]) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{flow.get('id')} 缺少 steps")
    ids = [step.get("id") for step in steps]
    indexes = []
    for step_id in remove_ids:
        if step_id not in ids:
            raise SystemExit(f"{flow.get('id')} 缺少基线步骤 {step_id}")
        indexes.append(ids.index(step_id))
    if indexes != list(range(indexes[0], indexes[0] + len(indexes))):
        raise SystemExit(f"{flow.get('id')} 待替换步骤不连续：{remove_ids}")
    start = indexes[0]
    end = indexes[-1] + 1
    steps[start:end] = new_steps
    flow["steps"] = steps


def assert_no_grade_exam_overview(flow: dict) -> None:
    for step in flow.get("steps", []):
        if step.get("op") == "exam_overview" and step.get("exams") == "grades":
            raise SystemExit(f"{flow.get('id')} 仍把成绩交给 exam_overview")


def assert_emits_preserved(before: dict, after: dict) -> None:
    def emits(flow: dict) -> set[str]:
        return {
            str(step.get("saveAs"))
            for step in flow.get("steps", [])
            if step.get("op") == "emit"
        }

    missing = emits(before) - emits(after)
    if missing:
        raise SystemExit(f"{before.get('id')} 丢失 emit 输出：{sorted(missing)}")


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.7.0 <2.0.0"
    document["description"] = (
        "0.1.58：成绩范围实时链路切片；refreshAcademics/setGradeSemester "
        "改为按成绩行生成学期选项、失效回退与范围行，统计与默认原序随范围重算；"
        "视图沿用 0.1.57。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = (
        "成绩筛选/洞察/明细计数、考试卡紧凑行与 muted 高亮；"
        "成绩行标签、边框与分数后缀；成绩范围选项/统计/默认原序走实时链路"
    )
    if merged not in features:
        if len(features) >= 20:
            features[-1] = merged
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    if any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 存在超过 80 字的条目")
    document["features"] = features


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写目标目录，只在临时目录重算并逐文件比较",
    )
    args = parser.parse_args()

    src = resolve_dir(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")
    if (src / "manifest.json").is_file():
        source_manifest = load(src, "manifest.json")
        source_version = source_manifest.get("version")
        if source_version != DEFAULT_SRC:
            raise SystemExit(f"基线版本应为 {DEFAULT_SRC}，实际 {source_version}")
        if source_manifest.get("hostRange") != ">=1.7.0 <2.0.0":
            raise SystemExit(
                "基线 hostRange 应为 >=1.7.0 <2.0.0，"
                f"实际 {source_manifest.get('hostRange')}"
            )
    else:
        raise SystemExit(f"基线缺少 manifest.json：{src}")

    manifest = load(src, "manifest.json")
    flows = load(src, "flows.json")
    for flow_id in (REFRESH_FLOW, SEMESTER_FLOW):
        if flow_id not in flows.get("flows", {}):
            raise SystemExit(f"基线缺少 {flow_id}")
    if "gradeScope" not in flows["flows"]:
        raise SystemExit("基线不是 0.1.57：缺少 gradeScope")

    patch_manifest(manifest)

    refresh_before = json.loads(json.dumps(flows["flows"][REFRESH_FLOW]))
    semester_before = json.loads(json.dumps(flows["flows"][SEMESTER_FLOW]))

    refresh_steps = grade_scope_steps(
        prefix="r58",
        candidate_var="g43Candidate",
        options_var="g43Options",
        scope_var="g43Scope",
        label_var="g43Label",
    )
    replace_steps(flows["flows"][REFRESH_FLOW], REFRESH_REMOVE_IDS, refresh_steps)
    assert_no_grade_exam_overview(flows["flows"][REFRESH_FLOW])
    assert_emits_preserved(refresh_before, flows["flows"][REFRESH_FLOW])

    semester_steps = grade_scope_steps(
        prefix="s58",
        candidate_var="sg43Candidate",
        options_var="sg43Options",
        scope_var="sg43Scope",
        label_var="sg43Label",
    )
    replace_steps(flows["flows"][SEMESTER_FLOW], SEMESTER_REMOVE_IDS, semester_steps)
    assert_no_grade_exam_overview(flows["flows"][SEMESTER_FLOW])
    assert_emits_preserved(semester_before, flows["flows"][SEMESTER_FLOW])

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        # 视图逐字节沿用 0.1.57：不改 UI、不与 G-57 代理冲突。
        shutil.copyfile(src / "views.json", target / "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v58-") as tmp:
            candidate = Path(tmp)
            write_output(candidate)
            for name in ("manifest.json", "flows.json", "views.json"):
                expected = (dst / name).read_bytes()
                actual = (candidate / name).read_bytes()
                if expected != actual:
                    raise SystemExit(f"{name} 与从 0.1.57 重算结果不一致")
        print(f"check ok: {dst} 可由 {src.name} 幂等复现")
        return

    write_output(dst)
    print(f"built {dst}")


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        sys.exit(0)
