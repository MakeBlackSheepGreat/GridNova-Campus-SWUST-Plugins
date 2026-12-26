#!/usr/bin/env python3
"""从 0.1.47 派生 0.1.48：校历上限、方案要求视图数据与同学期课程合并。

- 基线 ``0.1.47``（digest 前缀 ``ef28c08a``），只写 ``0.1.48``。
- 只用宿主已落地的通用算子：``limit_list`` / ``group_rows`` / ``format_number``
  与快照真实字段（``planRequirements`` / ``planPdfCourses`` / ``calendarEvents``）。
- ``views.json`` 默认必须应用 ``patch_v2_0_1_48_views.py``，缺脚本即失败。
- 不伪造字段：拿不到的数据（如 `issue` 文本）不 emit。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_48.py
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
DEFAULT_SRC = "0.1.47"
DST_VERSION = "0.1.48"
EXPECTED_BASELINE_DIGEST = "ef28c08a"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_48_views.py"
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
    # 本版读 `planCourseRows` / `planRequirementsActive` 等只读快照字段，
    # 这些字段随宿主协议 1.5.0 提供，下限必须写 1.5.0。
    document["hostRange"] = ">=1.5.0 <2.0.0"
    document["description"] = (
        "0.1.48：校历放假卡与日程列表按上限收敛，日程按开始时间升序；"
        "培养方案要求提供可展示的学分与状态字段；方案课程按学期合并重复行。"
    )
    features = document.get("features")
    if not isinstance(features, list):
        raise SystemExit("manifest 缺少 features 数组")
    # 0.1.47 已用满 20 条：把「学位课标记」这条扩写成本版合并表述，不新增条目。
    legacy_claim = "成绩列表学位课标记（课程号优先、名称回退）"
    merged_claim = (
        "成绩与培养方案：学位课标记（课程号优先、名称回退）、"
        "要求节点学分状态、同学期重复课程合并；校历日程最多 10 条"
    )
    replaced = False
    for index, feature in enumerate(features):
        if feature == legacy_claim:
            features[index] = merged_claim
            replaced = True
            break
    if not replaced and merged_claim not in features:
        raise SystemExit(f"基线 features 缺少待合并条目：{legacy_claim}")
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def patch_calendar_limits(flows: dict) -> None:
    steps = steps_of(flows, "refreshCalendar")
    # 放假卡：宿主 holiday_overview 已过滤并按开始日升序、取前 8 条；
    # 这里补「是否有未来假期」给视图做整块隐藏（本版不再重复截断）。
    insert_after(
        steps,
        "ho",
        [
            {
                "id": "holidayCount48",
                "op": "count_list",
                "input": "upcomingHolidays",
                "saveNonEmptyAs": "hasUpcomingHolidays",
            },
            {
                "id": "e48HolidayFlag",
                "op": "emit",
                "input": "hasUpcomingHolidays",
                "saveAs": "hasUpcomingHolidays",
            },
        ],
    )
    # 我的日程：按开始时间升序后取前 10 条，并给出非空布尔。
    insert_after(
        steps,
        "agendaRows",
        [
            {
                "id": "agendaSort48",
                "op": "sort_list",
                "input": "calendarAgenda",
                "keys": [
                    {
                        "field": "sortDate",
                        "order": "asc",
                        "missing": "last",
                        "kind": "dateTime",
                    }
                ],
                "saveAs": "calendarAgendaSorted",
            },
            {
                "id": "agendaLimit48",
                "op": "limit_list",
                "input": "calendarAgendaSorted",
                "max": 10,
                "saveAs": "calendarEventTop10",
            },
            {
                "id": "agendaFlag48",
                "op": "count_list",
                "input": "calendarEvents",
                "saveNonEmptyAs": "hasCalendarEvents",
            },
            {
                "id": "e48AgendaTop",
                "op": "emit",
                "input": "calendarEventTop10",
                "saveAs": "calendarEventTop10",
            },
            {
                "id": "e48AgendaFlag",
                "op": "emit",
                "input": "hasCalendarEvents",
                "saveAs": "hasCalendarEvents",
            },
        ],
    )


def patch_requirements_view(flows: dict) -> None:
    """培养方案要求：只读快照已过滤的 `planRequirementsActive`（requiredCredit>0）。"""

    steps = steps_of(flows, "refreshCredit")
    insert_after(
        steps,
        "gr",
        [
            {
                "id": "reqActiveSeed48",
                "op": "append_list",
                "inputs": ["planRequirementsActive"],
                "saveAs": "planRequirementsActiveSafe",
            },
            {
                "id": "reqView48",
                "op": "map_records",
                "input": "planRequirementsActiveSafe",
                "skipNonMapItems": True,
                "saveAs": "planRequirementsView",
                "fields": {
                    "name": {"path": "name", "type": "string", "default": ""},
                    "status48": {"path": "status", "type": "string", "default": ""},
                    "requiredCredit48": {
                        "path": "requiredCredit",
                        "type": "double",
                        "default": 0,
                    },
                    "requiredCreditText48": {
                        "path": "requiredCredit",
                        "type": "string",
                        "default": "",
                    },
                    "earnedCreditText48": {
                        "path": "earnedCredit",
                        "type": "string",
                        "default": "",
                    },
                    "passed48": {"path": "passed", "type": "bool", "default": False},
                },
            },
            {
                "id": "e48ReqView",
                "op": "emit",
                "input": "planRequirementsView",
                "saveAs": "planRequirementsView",
            },
            {
                "id": "e48ReqCount",
                "op": "emit",
                "input": "planRequirementActiveCount",
                "saveAs": "planRequirementActiveCount",
            },
        ],
    )


def patch_plan_groups(flows: dict) -> None:
    """方案课程：同学期同名课程合并且给出条数/学分合计（C-38 数据层）。"""

    steps = steps_of(flows, "loadPlanPdf")
    insert_after(
        steps,
        "normalize",
        [
            {
                "id": "planGroups48",
                "op": "group_rows",
                "input": "planPdfCourses",
                # C-38：同学期同课程号同名称合并；任一为空时按剩余键合并。
                "keyFields": ["semester", "courseCode", "courseName"],
                "nameField": "courseName",
                "ignoreWhitespace": True,
                "unifyHyphens": True,
                "countAs": "groupCount",
                "sumFields": {"credit": "creditSum"},
                "firstRowAs": "row",
                "saveAs": "planGroupsRaw",
            },
            {
                "id": "planGroupsFlat48",
                "op": "map_records",
                "input": "planGroupsRaw",
                "skipNonMapItems": True,
                "saveAs": "planGroupedCourses",
                "fields": {
                    "semesterSort48": {
                        "path": "semester",
                        "type": "int",
                        "default": 0,
                    },
                    "semesterTitle48": {
                        "path": "row.semesterLabel",
                        "type": "string",
                        "default": "未标学期",
                    },
                    "courseName48": {
                        "path": "courseName",
                        "type": "string",
                        "default": "",
                    },
                    "creditText48": {
                        "path": "row.credit",
                        "type": "string",
                        "default": "",
                    },
                    "hoursText48": {
                        "path": "row.hours",
                        "type": "string",
                        "default": "",
                    },
                    "groupCountRaw48": {
                        "path": "groupCount",
                        "type": "int",
                        "default": 1,
                    },
                    "groupCount48": {
                        "path": "groupCount",
                        "type": "int",
                        "default": 1,
                    },
                    "creditSum48": {"path": "creditSum", "type": "double", "default": None},
                    "isDegree48": {"path": "row.isDegree", "type": "bool", "default": False},
                    "rawCountText48": {
                        "value": "原表 {{groupCountRaw48}} 条",
                        "type": "string",
                        "default": "",
                    },
                },
            },
            {
                "id": "planGroupsSort48",
                "op": "sort_list",
                "input": "planGroupedCourses",
                "keys": [
                    {"field": "semesterSort48", "order": "asc", "kind": "number"},
                    {"field": "courseName48", "order": "asc", "kind": "string"},
                ],
                "saveAs": "planGroupedCoursesSorted",
            },
            {
                "id": "planGroupsCount48",
                "op": "count_list",
                "input": "planGroupedCoursesSorted",
                "saveAs": "planGroupedCount",
            },
            {
                "id": "planTotalText48",
                "op": "format_number",
                "input": "planPdfTotalCredits",
                "decimals": 2,
                "trimZeros": True,
                "nullText": "—",
                "saveAs": "planTotalCreditsText",
            },
            {
                "id": "e48Groups",
                "op": "emit",
                "input": "planGroupedCoursesSorted",
                "saveAs": "planGroupedCourses",
            },
            {
                "id": "e48GroupCount",
                "op": "emit",
                "input": "planGroupedCount",
                "saveAs": "planGroupedCount",
            },
            {
                "id": "e48TotalText",
                "op": "emit",
                "input": "planTotalCreditsText",
                "saveAs": "planTotalCreditsText",
            },
        ],
    )


def patch_flows(flows: dict) -> None:
    patch_calendar_limits(flows)
    patch_requirements_view(flows)
    patch_plan_groups(flows)
    patch_plan_header(flows)


def patch_plan_header(flows: dict) -> None:
    """首次进入（本地、无网络）给出旧库方案的分组、总数与头卡标量。

    只读快照 `planCourseRows` / `planMajorText` / `planVersionText` 等；
    不发起请求、不清缓存、不改写 `planCourses`。
    """

    steps = steps_of(flows, "refreshPlanState")
    insert_after(
        steps,
        "planCourseCount",
        [
            {
                "id": "p48RowsSeed",
                "op": "append_list",
                "inputs": ["planCourseRows"],
                "saveAs": "planCourseRowsSafe",
            },
            {
                "id": "p48RowsCount",
                "op": "count_list",
                "input": "planCourseRowsSafe",
                "saveAs": "planCourseRowsCount",
            },
            {
                "id": "p48RowsHasAny",
                "op": "count_list",
                "input": "planCourseRowsSafe",
                "saveNonEmptyAs": "planPdfHasAny",
            },
            {
                "id": "p48RowsKeyed",
                "op": "map_records",
                "input": "planCourseRowsSafe",
                "skipNonMapItems": True,
                "saveAs": "planCourseRowsKeyed",
                "fields": {
                    "allKey": {"value": "全部", "type": "string", "default": ""},
                    "courseCode": {"path": "courseCode", "type": "string", "default": ""},
                    "courseName": {"path": "courseName", "type": "string", "default": ""},
                    "credit": {"path": "credit", "type": "double", "default": None},
                    "semester": {"path": "semester", "type": "int", "default": None},
                    "hours": {"path": "hours", "type": "int", "default": None},
                    "isDegree": {"path": "isDegree", "type": "bool", "default": False},
                },
            },
            # 总学分以宿主快照 `planTotalCredits`（旧库 totalCredits）为准：
            # 不能拿行内 credit 求和替代（夹具里两者并不相等）。
            {
                "id": "p48TotalSeed",
                "op": "default_var",
                "input": "planTotalCredits",
                "default": None,
                "saveAs": "planTotalCreditsSafe",
            },
            {
                "id": "p48TotalText",
                "op": "format_number",
                "input": "planTotalCreditsSafe",
                "decimals": 2,
                "trimZeros": True,
                "nullText": "—",
                "saveAs": "planCachedTotalCreditsText",
            },
            {
                "id": "p48Groups",
                "op": "group_rows",
                "input": "planCourseRowsKeyed",
                "keyFields": ["semester", "courseCode", "courseName"],
                "nameField": "courseName",
                "ignoreWhitespace": True,
                "unifyHyphens": True,
                "countAs": "groupCount",
                "sumFields": {"credit": "creditSum", "hours": "hoursSum"},
                "firstRowAs": "row",
                "saveAs": "planCachedGroupsRaw",
            },
            {
                "id": "p48GroupsFlat",
                "op": "map_records",
                "input": "planCachedGroupsRaw",
                "skipNonMapItems": True,
                "saveAs": "planCachedGroups",
                "fields": {
                    "semesterSort48": {"path": "semester", "type": "int", "default": 0},
                    "semesterTitle48": {
                        "path": "semester",
                        "type": "string",
                        "map": {
                            "1": "第1学期",
                            "2": "第2学期",
                            "3": "第3学期",
                            "4": "第4学期",
                            "5": "第5学期",
                            "6": "第6学期",
                            "7": "第7学期",
                            "8": "第8学期",
                            "9": "第9学期",
                            "10": "第10学期",
                            "11": "第11学期",
                            "12": "第12学期",
                        },
                        "default": "未标学期",
                    },
                    "courseName48": {"path": "courseName", "type": "string", "default": ""},
                    "courseCode48": {"path": "courseCode", "type": "string", "default": ""},
                    # 两个字段都读 group_rows 的 groupCount：groupCountRaw48 供
                    # 「原表 N 条」文案，groupCount48 供列表角标与合并判定。
                    # 写成 path=groupCountRaw48 会自引用，取值永远是 default 1。
                    "groupCountRaw48": {"path": "groupCount", "type": "int", "default": 1},
                    "groupCount48": {"path": "groupCount", "type": "int", "default": 1},
                    "creditSum48": {"path": "creditSum", "type": "double", "default": None},
                    "hoursSum48": {"path": "hoursSum", "type": "double", "default": None},
                    "isDegree48": {"path": "row.isDegree", "type": "bool", "default": False},
                    "rawCountText48": {
                        "value": "原表 {{groupCountRaw48}} 条",
                        "type": "string",
                        "default": "",
                    },
                },
            },
            {
                "id": "p48GroupsSort",
                "op": "sort_list",
                "input": "planCachedGroups",
                "keys": [
                    {"field": "semesterSort48", "order": "asc", "kind": "number"},
                    {"field": "courseName48", "order": "asc", "kind": "string"},
                ],
                "saveAs": "planCachedGroupsSorted",
            },
            {
                "id": "p48groupCount",
                "op": "count_list",
                "input": "planCachedGroupsSorted",
                "saveAs": "planCachedGroupCount",
            },
            {
                "id": "e48CachedGroups",
                "op": "emit",
                "input": "planCachedGroupsSorted",
                "saveAs": "planGroupedCourses",
            },
            {
                "id": "e48CachedGroupCount",
                "op": "emit",
                "input": "planCachedGroupCount",
                "saveAs": "planGroupedCount",
            },
            {
                "id": "e48RowsCount",
                "op": "emit",
                "input": "planCourseRowsCount",
                "saveAs": "planCourseRowCount",
            },
            {
                "id": "e48CachedTotal",
                "op": "emit",
                "input": "planCachedTotalCreditsText",
                "saveAs": "planTotalCreditsText",
            },
            {
                "id": "e48PlanIssue",
                "op": "emit",
                "input": "planIssueText",
                "saveAs": "planIssueText",
            },
            {
                "id": "e48PlanFetched",
                "op": "emit",
                "input": "planFetchedAtText",
                "saveAs": "planFetchedAtText",
            },
            {
                "id": "e48PlanCollege",
                "op": "emit",
                "input": "planCollegeText",
                "saveAs": "planCollegeText",
            },
            {
                "id": "e48PlanVersion",
                "op": "emit",
                "input": "planVersionText",
                "saveAs": "planVersionText",
            },
            {
                "id": "e48PlanMajor",
                "op": "emit",
                "input": "planMajorText",
                "saveAs": "planMajorText",
            },
        ],
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--views-patch", default=DEFAULT_VIEWS_PATCH)
    parser.add_argument("--dst", default=None, help="调试输出目录")
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")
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
    patch_flows(flows)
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
