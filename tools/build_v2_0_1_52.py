#!/usr/bin/env python3
"""从 0.1.51 派生 0.1.52：培养方案原序、学分去尾零、重复组明细与考试角标。

- 基线 ``0.1.51``（成绩筛选管线已在其内），只写 ``0.1.52``；
- 培养方案（``refreshPlanState`` / ``loadPlanPdf``）：
  * ``planGroupedCourses`` 只按 ``semesterSort52`` 升序稳定排序，同学期保持
    PDF / 快照原始行序（基准 ``plan_page.dart`` 的 ``groups`` 按插入序输出）；
  * 新增去尾零文本 ``creditText52`` / ``creditSumText52`` / ``hoursSumText52``
    与 ``hasHours52``（宿主 ``group_rows`` 只给数值，视图直接渲染会出「3.0」）；
  * 新增重复组口径 ``groupCount52`` / ``needsReview52`` / ``reviewText52`` /
    ``rawCountText52`` / ``courseDetailText52`` / ``courseDetailNoHoursText52``；
    宿主没有字符串 join 算子，重复组只能给「原表 N 条 · 合计 X 学分（Y 学时）」，
    逐条「A、B」清单要改宿主 ``row_metrics.group_rows``，本版不做；
  * 头卡 ``planIssueText`` / ``planFetchedAtText`` / ``planCollegeText`` /
    ``planVersionText`` 先 ``default_var`` 兜成恒 String，视图用
    ``varNotEquals ""`` 就能不渲染空壳（宿主 ``map_value`` 不接受空串键，
    无法把「空/非空」直接映射成 bool）；
- 考试（``refreshAcademics``）：四个分组经 ``map_records`` 补齐
  ``examBatchText52`` / ``locationText52`` / ``placeLineText52`` /
  ``dayTone52`` / ``startMark52`` / ``endMark52``，再按原变量名 emit，
  让「待确认 / 已结束」空角标能靠 ``dayText`` 为空隐藏，3 天内可着色；
- 学分（``refreshCredit``）：补 ``generalAllSatisfied`` / ``generalUnmetCount``
  与要求行的 ``earnedCreditText52`` / ``requiredCreditText52``；
- ``views.json`` 逐字节复制基线，找到视图补丁脚本时交给它改；不改
  ``.48``/``.49``/``.50``/``.51``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_52.py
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
DEFAULT_SRC = "0.1.51"
DST_VERSION = "0.1.52"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_52_views.py"
)

# 基准 `_credit`：`toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')`。
# 宿主给的是 double，这里在 map_records 内用正则等价去掉尾零。
CREDIT_TRIM_REGEX = r"^(\d+(?:\.\d*[1-9])?)"
SEMESTER_TITLES = {str(index): f"第{index}学期" for index in range(1, 13)}

# v5.1.1 `_daysUntil`：0 天「今天」、1..3 天 warning、>3 天普通。
DAY_TONES = {
    "进行中": "warning",
    "今天": "warning",
    "1 天后": "warning",
    "2 天后": "warning",
    "3 天后": "warning",
}

# 「有效开始日期时间 + 合法结束 HH:mm」：开始为空时整串变成「 HH:mm」而不匹配。
END_TIME_REGEX_WITH_START = (
    r"^\S+ ([01]?[0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?$"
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


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def resolve_src(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def steps_of(flows: dict, flow_id: str) -> list[dict]:
    return flows["flows"][flow_id]["steps"]


def step_by_id(steps: list[dict], step_id: str) -> dict:
    for step in steps:
        if step.get("id") == step_id:
            return step
    raise SystemExit(f"基线缺少步骤 {step_id}")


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
    document["hostRange"] = ">=1.6.0 <2.0.0"
    document["description"] = (
        "0.1.52：培养方案按学期保留原表顺序、学分去尾零、重复组给原表条数与合计"
        "学分学时并标待核对，考试卡补角标数据；成绩筛选与 PDF 魔数校验沿用 0.1.51。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "培养方案原序与考试角标"
    if merged not in features:
        if len(features) >= 20:
            features[-1] = f"{features[-1]}；{merged}"
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def plan_shared_fields() -> dict:
    """两个方案流程共用的 0.1.52 行字段（都不依赖行内条件拼接）。"""

    return {
        "groupCount52": {"path": "groupCount", "type": "int", "default": 1},
        "needsReview52": {
            "path": "groupCount",
            "type": "bool",
            "map": {"1": False},
            "default": True,
        },
        "reviewText52": {"value": "待核对", "type": "string", "default": ""},
        "creditText52": {
            "path": "row.credit",
            "regex": CREDIT_TRIM_REGEX,
            "group": 1,
            "type": "string",
            "default": "—",
        },
        "creditSumText52": {
            "path": "creditSum",
            "regex": CREDIT_TRIM_REGEX,
            "group": 1,
            "type": "string",
            "default": "—",
        },
        "hoursSum52": {"path": "hoursSum", "type": "double", "default": None},
        "hoursSumText52": {
            "path": "hoursSum",
            "regex": CREDIT_TRIM_REGEX,
            "group": 1,
            "type": "string",
            "default": "—",
        },
        "hasHours52": {
            "value": "{{hoursSumText52}}",
            "type": "bool",
            "map": {"0": False, "—": False},
            "default": True,
        },
        "rawCountText52": {
            "value": "原表 {{groupCount52}} 条",
            "type": "string",
            "default": "",
        },
        "courseDetailText52": {
            "value": (
                "原表 {{groupCount52}} 条 · {{creditSumText52}} 学分"
                "（{{hoursSumText52}} 学时）"
            ),
            "type": "string",
            "default": "",
        },
        "courseDetailNoHoursText52": {
            "value": "原表 {{groupCount52}} 条 · {{creditSumText52}} 学分",
            "type": "string",
            "default": "",
        },
        "isDegree52": {"path": "row.isDegree", "type": "bool", "default": False},
    }


def patch_plan_state(flows: dict) -> None:
    steps = steps_of(flows, "refreshPlanState")
    flat = step_by_id(steps, "p48GroupsFlat")
    fields = flat["fields"]
    if "creditSumText52" in fields:
        raise SystemExit("基线已包含 0.1.52 方案字段，必须从 0.1.51 派生")
    fields.update(
        {
            "semesterSort52": {"path": "semester", "type": "int", "default": 0},
            "semesterTitle52": {
                "path": "semester",
                "type": "string",
                "map": SEMESTER_TITLES,
                "default": "未标学期",
            },
            "courseCode52": {"path": "courseCode", "type": "string", "default": ""},
            "courseName52": {"path": "courseName", "type": "string", "default": ""},
        }
    )
    fields.update(plan_shared_fields())

    # 基准 `_SemesterBlock` 的 groups 是插入序：只按学期排序，同学期保持原序。
    sort_step = step_by_id(steps, "p48GroupsSort")
    sort_step["keys"] = [
        {"field": "semesterSort52", "order": "asc", "kind": "number"}
    ]

    # 头卡标量兜成字符串，避免 `varNotEquals: ""` 时渲染空壳。
    seed_steps = [
        {
            "id": "p52IssueSeed",
            "op": "default_var",
            "input": "planIssueText",
            "default": "",
            "saveAs": "planIssueTextSafe52",
        },
        {
            "id": "p52FetchedSeed",
            "op": "default_var",
            "input": "planFetchedAtText",
            "default": "",
            "saveAs": "planFetchedAtTextSafe52",
        },
        {
            "id": "p52CollegeSeed",
            "op": "default_var",
            "input": "planCollegeText",
            "default": "",
            "saveAs": "planCollegeTextSafe52",
        },
        {
            "id": "p52VersionSeed",
            "op": "default_var",
            "input": "planVersionText",
            "default": "",
            "saveAs": "planVersionTextSafe52",
        },
    ]
    insert_after(steps, "p48groupCount", seed_steps)

    step_by_id(steps, "e48PlanIssue")["input"] = "planIssueTextSafe52"
    step_by_id(steps, "e48PlanFetched")["input"] = "planFetchedAtTextSafe52"
    step_by_id(steps, "e48PlanCollege")["input"] = "planCollegeTextSafe52"
    step_by_id(steps, "e48PlanVersion")["input"] = "planVersionTextSafe52"

def patch_plan_pdf(flows: dict) -> None:
    steps = steps_of(flows, "loadPlanPdf")
    group = step_by_id(steps, "planGroups48")
    sums = group.setdefault("sumFields", {})
    sums.setdefault("hours", "hoursSum")

    flat = step_by_id(steps, "planGroupsFlat48")
    fields = flat["fields"]
    if "creditSumText52" in fields:
        raise SystemExit("基线已包含 0.1.52 方案字段，必须从 0.1.51 派生")
    fields.update(
        {
            "semesterSort52": {"path": "semester", "type": "int", "default": 0},
            "semesterTitle52": {
                "path": "row.semesterLabel",
                "type": "string",
                "default": "未标学期",
            },
            "courseCode52": {"path": "courseCode", "type": "string", "default": ""},
            "courseName52": {"path": "courseName", "type": "string", "default": ""},
        }
    )
    fields.update(plan_shared_fields())

    sort_step = step_by_id(steps, "planGroupsSort48")
    sort_step["keys"] = [
        {"field": "semesterSort52", "order": "asc", "kind": "number"}
    ]


def exam_field_specs() -> dict:
    """考试行重映射：保留视图要用的标量，再补角标/文案守卫字段（30 项 ≤ 32）。"""

    fields: dict = {
        name: {"path": name, "type": "string", "default": ""}
        for name in (
            "courseName",
            "dateShort",
            "dateFull",
            "dateIso",
            "weekdayName",
            "weekText",
            "semesterName",
            "semesterId",
            "id",
            "startTime",
            "endTime",
            "examBatch",
            "location",
            "seatNo",
            "phase",
            "phaseLabel",
            "timeRange",
            "locationLine",
            "dayText",
            "countdownText",
            "startsAtIso",
        )
    }
    fields["isNext"] = {"path": "isNext", "type": "bool", "default": False}
    fields.update(
        {
            "examBatchText52": {
                "value": "{{examBatch}}",
                "type": "string",
                "default": "",
            },
            "locationText52": {"path": "location", "type": "string", "default": ""},
            "placeLineText52": {
                "value": "{{locationLine}}",
                "type": "string",
                "default": "",
            },
            "dayTone52": {
                "value": "{{dayText}}",
                "type": "string",
                "map": DAY_TONES,
                "default": "neutral",
            },
            # 「非空即真」哨兵：宿主 map_value/map 不接受空字符串键，无法把
            # 空/非空直接映射成 bool，视图用 varNotEquals "" 判断。
            "startMark52": {
                "path": "startsAtIso",
                "regex": r"^(.+)$",
                "group": 1,
                "type": "string",
                "default": "",
            },
            # 只有「开始时间有效 + 结束时间有效」才非空，与 v5.1.1
            # `endsAt != null && endsAt.isAfter(startsAt)` 的三分支互斥。
            "endRaw52": {"path": "endTime", "type": "string", "default": ""},
            "endMark52": {
                "value": "{{startMark52}} {{endRaw52}}",
                "regex": END_TIME_REGEX_WITH_START,
                "group": 0,
                "type": "string",
                "default": "",
            },
        }
    )
    if len(fields) > 32:
        raise SystemExit(f"考试行字段超过 32 项（{len(fields)}）")
    return fields


def patch_exams(flows: dict) -> None:
    steps = steps_of(flows, "refreshAcademics")
    if step_by_id(steps, "ex").get("op") != "exam_overview":
        raise SystemExit("基线考试流程不是 exam_overview")
    specs = exam_field_specs()
    insert_after(
        steps,
        "ex",
        [
            {
                "id": "examBadge52Ongoing",
                "op": "map_records",
                "input": "examOngoing",
                "saveAs": "examOngoing52",
                "skipNonMapItems": True,
                "itemsMissingAsEmpty": True,
                "fields": specs,
            },
            {
                "id": "examBadge52Upcoming",
                "op": "map_records",
                "input": "examUpcoming",
                "saveAs": "examUpcoming52",
                "skipNonMapItems": True,
                "itemsMissingAsEmpty": True,
                "fields": specs,
            },
            {
                "id": "examBadge52Pending",
                "op": "map_records",
                "input": "examPending",
                "saveAs": "examPending52",
                "skipNonMapItems": True,
                "itemsMissingAsEmpty": True,
                "fields": specs,
            },
            {
                "id": "examBadge52Finished",
                "op": "map_records",
                "input": "examFinished",
                "saveAs": "examFinished52",
                "skipNonMapItems": True,
                "itemsMissingAsEmpty": True,
                "fields": specs,
            },
        ],
    )
    for step_id, source in (
        ("e108", "examOngoing52"),
        ("e109", "examUpcoming52"),
        ("e110", "examPending52"),
        ("e111", "examFinished52"),
    ):
        step_by_id(steps, step_id)["input"] = source


def patch_credit(flows: dict) -> None:
    steps = steps_of(flows, "refreshCredit")
    view = step_by_id(steps, "reqView48")
    fields = view["fields"]
    if "earnedCreditText52" in fields:
        raise SystemExit("基线已包含 0.1.52 要求行字段")
    fields.update(
        {
            "earnedCreditText52": {
                "path": "earnedCredit",
                "regex": CREDIT_TRIM_REGEX,
                "group": 1,
                "type": "string",
                "default": "—",
            },
            "requiredCreditText52": {
                "path": "requiredCredit",
                "regex": CREDIT_TRIM_REGEX,
                "group": 1,
                "type": "string",
                "default": "—",
            },
        }
    )
    insert_after(
        steps,
        "c13",
        [
            {
                "id": "c52GeneralUnmet",
                "op": "filter_list",
                "input": "generalReqs",
                "field": "satisfied",
                "equals": False,
                "saveAs": "generalUnmet52",
            },
            {
                "id": "c52GeneralUnmetCount",
                "op": "count_list",
                "input": "generalUnmet52",
                "saveAs": "generalUnmetCount52",
            },
            {
                "id": "c52GeneralAllSatisfied",
                "op": "map_value",
                "input": "generalUnmetCount52",
                "values": {"0": True},
                "default": False,
                "saveAs": "generalAllSatisfied",
            },
            {
                "id": "e52GeneralAllSatisfied",
                "op": "emit",
                "input": "generalAllSatisfied",
                "saveAs": "generalAllSatisfied",
            },
            {
                "id": "e52GeneralUnmetCount",
                "op": "emit",
                "input": "generalUnmetCount52",
                "saveAs": "generalUnmetCount",
            },
        ],
    )


def patch_flows(flows: dict) -> None:
    # 基线守卫：0.1.51 的成绩筛选管线与 PDF 魔数校验必须已在基线里。
    if "setGradeFilters" not in flows["flows"]:
        raise SystemExit("基线不是 0.1.51：缺少 setGradeFilters")
    if "pdfMagicGuard" not in {step.get("id") for step in steps_of(flows, "loadPlanPdf")}:
        raise SystemExit("基线不是 0.1.51：loadPlanPdf 缺少 pdfMagicGuard")
    patch_plan_state(flows)
    patch_plan_pdf(flows)
    patch_exams(flows)
    patch_credit(flows)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="可选：UI 侧视图补丁脚本（--target <0.1.52 目录>）；脚本不存在时复制基线视图",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}（0.1.51 尚未生成？）")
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
