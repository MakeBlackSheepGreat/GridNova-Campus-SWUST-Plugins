#!/usr/bin/env python3
"""从不可变的 0.1.42 派生 0.1.43：成绩页学期范围与累计徽标（G-08/G-09/G-17/G-59/G-60）。

- 只读 ``plugins-v2/cn.swust.campus-v2/0.1.42``，只写 ``0.1.43`` 的三份 JSON；
- 仅改 ``manifest.json``、成绩相关流程（``refreshAcademics``、新增 ``setGradeSemester``、
  ``signOut`` 清理成绩范围缓存）与 ``academics`` 视图；
- 培养方案、考试范围及 0.1.42 其他流程原样保留；
- 不改 ``0.1.42`` 及更早目录、不改 ``catalog.json``、不生成签名制品；
- 重复执行结果一致；若存在 README.md 则保持不动。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_43.py
"""

from __future__ import annotations

import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
SRC = VERSIONS / "0.1.42"
DST = VERSIONS / "0.1.43"
DST_VERSION = "0.1.43"
GRADE_SCOPE_KEY = "grade_semester_scope"
ALL_LABEL = "全部修读记录"


def load(name: str) -> dict:
    return json.loads((SRC / name).read_text(encoding="utf-8"))


def dump(document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (DST / name).write_text(text, encoding="utf-8", newline="\n")


def flow(document: dict, name: str) -> dict:
    return document["flows"][name]


def index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step["id"] == step_id:
            return index
    raise SystemExit(f"缺少步骤 {step_id}")


def insert_after(steps: list[dict], step_id: str, new_steps: list[dict]) -> None:
    position = index_of(steps, step_id) + 1
    known = {step["id"] for step in steps}
    for step in new_steps:
        if step["id"] in known:
            raise SystemExit(f"步骤 id 重复：{step['id']}")
    steps[position:position] = new_steps


def assert_nonempty_containers(node: object, path: str = "root") -> None:
    if isinstance(node, dict):
        if isinstance(node.get("children"), list):
            size = len(node["children"])
            if not (1 <= size <= 128):
                raise SystemExit(f"{path}.children 须为 1..128 项，实际 {size}")
        for key, value in node.items():
            assert_nonempty_containers(value, f"{path}.{key}")
    elif isinstance(node, list):
        for index, item in enumerate(node):
            assert_nonempty_containers(item, f"{path}[{index}]")


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.3.0 <2.0.0"
    document["description"] = (
        "0.1.43 在 0.1.42 基础上补齐成绩页学期范围选择：累计徽标仅累计范围显示，"
        "统计、趋势、不及格与成绩列表随学期联动并持久化范围，失效范围自动回退全部修读记录，"
        "培养方案与 0.1.42 保持一致。"
    )
    features = list(document["features"])
    merged = "成绩与考试主页（v2 重制，含学期范围选择与累计徽标 G-08/G-09/G-17）"
    if merged not in features:
        features = [
            merged if item == "成绩与考试主页（v2 重制）" else item for item in features
        ]
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项：{len(features)}")
    document["features"] = features


def scope_steps(prefix: str, source_var: str, persist: bool) -> list[dict]:
    """学期范围解析、选项整理、显示标签解析与持久化。

    `exam_overview` 负责：仅保留有成绩的学期、按开学日倒序、失效范围回退空串、
    输出过滤后的 `scoped_raw`。视图绑定 `gradeSemesterOptions` 与
    `gradeSemesterScope`，统计与列表绑定 `gradesInScope`。
    """
    scope = f"{prefix}Scope"
    candidate = f"{prefix}Candidate"
    raw_options = f"{prefix}RawOptions"
    specific_options = f"{prefix}SpecificOptions"
    all_option = f"{prefix}AllOption"
    options = f"{prefix}Options"
    selected_rows = f"{prefix}SelectedRows"
    label_var = f"{prefix}Label"
    steps: list[dict] = [
        {
            "id": f"{prefix}SeedCandidate",
            "op": "default_var",
            "input": source_var,
            "default": "",
            "saveAs": candidate,
        },
        {
            "id": f"{prefix}ExamOverview",
            "op": "exam_overview",
            "exams": "grades",
            "semesters": "semesters",
            "scope": candidate,
            "saveSemesterOptionsAs": raw_options,
            "saveSemesterScopeAs": scope,
            "saveAllAs": "gradesInScope",
        },
        {
            "id": f"{prefix}NonEmptyOptions",
            "op": "filter_list",
            "input": raw_options,
            "field": "value",
            "notEmpty": True,
            "saveAs": specific_options,
        },
        {
            "id": f"{prefix}AllOption",
            "op": "set",
            "value": [{"value": "", "label": ALL_LABEL}],
            "saveAs": all_option,
        },
        {
            "id": f"{prefix}Options",
            "op": "append_list",
            "inputs": [all_option, specific_options],
            "uniqueBy": "value",
            "saveAs": options,
        },
        {
            "id": f"{prefix}SelectedRows",
            "op": "filter_list",
            "input": options,
            "field": "value",
            "equalsVar": scope,
            "saveAs": selected_rows,
        },
        {
            "id": f"{prefix}SelectedLabel",
            "op": "extract",
            "format": "json",
            "input": selected_rows,
            "path": "0.label",
            "saveAs": label_var,
        },
    ]
    # 累计范围时 scoped_raw 已由 exam_overview 返回全量（原输入列表原样引用），
    # 这里直接持久化过滤后的 gradesInScope 并 emit，统计与列表统一消费它。
    if persist:
        steps.append(
            {
                "id": f"{prefix}SaveGradeScope",
                "op": "storage_write",
                "key": GRADE_SCOPE_KEY,
                "input": scope,
            }
        )
    steps.extend(
        [
            {
                "id": f"{prefix}EmitScope",
                "op": "emit",
                "input": scope,
                "saveAs": "gradeSemesterScope",
            },
            {
                "id": f"{prefix}EmitLabel",
                "op": "emit",
                "input": label_var,
                "saveAs": "gradeSemesterLabel",
            },
            {
                "id": f"{prefix}EmitOptions",
                "op": "emit",
                "input": options,
                "saveAs": "gradeSemesterOptions",
            },
            {
                "id": f"{prefix}EmitGrades",
                "op": "emit",
                "input": "gradesInScope",
                "saveAs": "gradesInScope",
            },
        ]
    )
    return steps


def scoped_stats_steps(prefix: str, input_var: str) -> list[dict]:
    """在范围成绩上重算统计、分布、趋势与不及格集合。"""
    return [
        {
            "id": f"{prefix}Stats",
            "op": "grade_stats",
            "input": input_var,
            "saveGpaTextAs": "statsGpaText",
            "saveWeightedAverageTextAs": "statsWeightedText",
            "saveWeightedAverageAs": "statsWeightedAverage",
            "saveRequiredGpaTextAs": "statsRequiredGpaText",
            "saveRequiredGpaAs": "statsRequiredGpa",
            "saveTotalCreditTextAs": "statsTotalCreditText",
            "saveEarnedCreditTextAs": "statsEarnedCreditText",
            "saveFailedCountAs": "statsFailedCount",
            "saveCourseCountAs": "statsCourseCount",
            "saveSimCreditsAs": "simCredits",
            "saveSimCreditsTextAs": "simCreditsText",
            "saveSimGpaAs": "simGpa",
            "saveGpaAs": "statsGpa",
            "saveTotalCreditAs": "statsTotalCredit",
            "saveEarnedCreditAs": "statsEarnedCredit",
        },
        {
            "id": f"{prefix}Analysis",
            "op": "grade_analysis",
            "input": input_var,
            "saveBucket90As": "anBucket90",
            "saveBucket80As": "anBucket80",
            "saveBucket70As": "anBucket70",
            "saveBucket60As": "anBucket60",
            "saveBucketFailAs": "anBucketFail",
            "saveNonNumericAs": "anNonNumeric",
            "saveTrendAs": "anTrend",
            "saveTrendCountAs": "anTrendCount",
        },
        {
            "id": f"{prefix}FailedGrades",
            "op": "filter_list",
            "input": input_var,
            "field": "passed",
            "equals": False,
            "saveAs": "failedGrades",
        },
    ]


def scoped_stat_emits(prefix: str) -> list[dict]:
    names = [
        "statsGpaText",
        "statsWeightedText",
        "statsRequiredGpaText",
        "statsTotalCreditText",
        "statsEarnedCreditText",
        "statsFailedCount",
        "statsCourseCount",
        "simGpa",
        "simCredits",
        "simCreditsText",
        "anBucket90",
        "anBucket80",
        "anBucket70",
        "anBucket60",
        "anBucketFail",
        "anNonNumeric",
        "anTrend",
        "anTrendCount",
        "failedGrades",
    ]
    return [
        {"id": f"{prefix}Emit{i}", "op": "emit", "input": name, "saveAs": name}
        for i, name in enumerate(names)
    ]


def patch_refresh_academics(document: dict) -> None:
    steps = flow(document, "refreshAcademics")["steps"]
    insert_after(
        steps,
        "loadExamScope",
        [
            {
                "id": "readGradeScopeStorage",
                "op": "storage_read",
                "key": GRADE_SCOPE_KEY,
                "saveAs": "gradeSemesterScope",
                "default": "",
            }
        ],
    )
    insert_after(
        steps,
        "readGradeScopeStorage",
        scope_steps("g43", "gradeSemesterScope", persist=False),
    )
    for step_id in ("st", "an", "fg"):
        target = next(s for s in steps if s["id"] == step_id)
        target["input"] = "gradesInScope"


def patch_set_grade_semester(document: dict) -> None:
    steps: list[dict] = [
        {
            "id": "sg43SeedInput",
            "op": "default_var",
            "input": "gradeSemesterScope",
            "default": "",
            "saveAs": "sg43SeedScope",
        },
        *scope_steps("sg43", "sg43SeedScope", persist=True),
        *scoped_stats_steps("sg43", "gradesInScope"),
        *scoped_stat_emits("sg43"),
    ]
    document["flows"]["setGradeSemester"] = {"id": "setGradeSemester", "steps": steps}


def patch_sign_out(document: dict) -> None:
    steps = flow(document, "signOut")["steps"]
    if not any(s.get("key") == GRADE_SCOPE_KEY for s in steps):
        insert_after(
            steps,
            "clearPlanGrade",
            [
                {
                    "id": "clearGradeSemesterScope",
                    "op": "storage_remove",
                    "key": GRADE_SCOPE_KEY,
                }
            ],
        )


def _walk_nodes(node: object):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk_nodes(value)
    elif isinstance(node, list):
        for item in node:
            yield from _walk_nodes(item)


def _when_all_badge() -> dict:
    return {
        "type": "when",
        "var": "gradeSemesterScope",
        "varEquals": "",
        "children": [{"type": "badge", "label": "累计", "tone": "accent"}],
    }


def _scope_select() -> dict:
    # 内嵌学期下拉：首项「全部修读记录」+ 各学期名，选中即触发 setGradeSemester 并回显选中项。
    return {
        "type": "select",
        "label": "切换学期",
        "bind": "gradeSemesterOptions",
        "valueField": "value",
        "labelField": "label",
        "selected": "gradeSemesterScope",
        "action": "setGradeSemester",
        "seedField": "gradeSemesterScope",
    }


def _patch_grade_collection(collection: dict) -> None:
    if collection.get("bind") == "grades":
        collection["bind"] = "gradesInScope"
    filters = collection.get("filters")
    if isinstance(filters, list):
        for f in filters:
            if f.get("label") == "体育":
                f["field"] = "courseName"
                f["value"] = "体育"
    sorts = collection.get("sorts")
    if isinstance(sorts, list):
        labels = [s.get("label") for s in sorts]
        if "默认顺序" not in labels:
            sorts.insert(0, {"label": "默认顺序", "field": "courseName", "numeric": False})
        if "按绩点" not in labels:
            sorts.append(
                {"label": "按绩点", "field": "gradePoint", "numeric": True, "descending": True}
            )


def patch_views(document: dict) -> None:
    page = document["pages"]["academics"]
    actions = page["actions"]
    actions["setGradeSemester"] = "setGradeSemester"
    page["routes"]["openCredit"] = "credit"
    page["routes"]["openAuth"] = "auth"

    root_children = page["root"]["children"]
    grades_when = next(
        (
            node
            for node in root_children
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("segment") == "gradesSegment"
            and node.get("equals") == 0
        ),
        None,
    )
    if grades_when is None:
        raise SystemExit("academics 缺少成绩分段 when")
    head_panel = grades_when["children"][0]
    if head_panel.get("type") != "panel":
        raise SystemExit("成绩统计卡不是 panel")
    panel_children = head_panel["children"]
    original_title_row = panel_children[0]
    hide_toggle = original_title_row["children"][1]

    # G-08/G-09/G-17：标题行显示当前范围名与累计徽标（仅 scope=="" 显示），
    # 下一行把学期下拉与隐藏成绩开关并排，减少纵向占用。
    title_row_new = {
        "type": "column",
        "gap": 6,
        "children": [
            {
                "type": "wrap",
                "spacing": 8,
                "runSpacing": 4,
                "children": [
                    {
                        "type": "styledText",
                        "value": "{{gradeSemesterLabel}}",
                        "color": "warm",
                        "style": "title",
                        "maxLines": 1,
                    },
                    _when_all_badge(),
                ],
            },
            {
                "type": "row",
                "alignment": "center",
                "gap": 8,
                "flex": [4, 2],
                "children": [
                    _scope_select(),
                    hide_toggle,
                ],
            },
        ],
    }
    panel_children[0] = title_row_new

    for node in _walk_nodes(head_panel):
        if node.get("type") == "metric" and node.get("label") == "平均学分绩点":
            node["value"] = "{{statsGpaText}}"
            node["caption"] = "/ 5.0"

    metrics_when = next(
        (
            node
            for node in panel_children
            if isinstance(node, dict)
            and node.get("type") == "when"
            and node.get("toggle") == "hideGrades"
            and node.get("equals") is False
        ),
        None,
    )
    if metrics_when is not None:
        metric_col = metrics_when["children"][0]
        metric_row = metric_col["children"][0]
        required_metric = metric_row["children"][2]
        metric_row["children"][2] = {
            "type": "when",
            "var": "statsRequiredGpa",
            "varNotEquals": 0,
            "children": [required_metric],
        }
        weighted_metric = metric_row["children"][1]
        metric_row["children"][1] = {
            "type": "column",
            "gap": 0,
            "children": [
                {
                    "type": "when",
                    "var": "statsWeightedAverage",
                    "varNotEquals": 0,
                    "children": [weighted_metric],
                },
                {
                    "type": "when",
                    "var": "statsWeightedAverage",
                    "varEquals": 0,
                    "children": [
                        {
                            "type": "metric",
                            "label": "加权平均分",
                            "value": "--",
                            "tone": "warm",
                        }
                    ],
                },
            ],
        }
        for idx, child in enumerate(list(metric_col["children"])):
            if isinstance(child, dict) and child.get("type") == "progress":
                metric_col["children"][idx] = {
                    "type": "when",
                    "var": "hasPlan",
                    "varEquals": True,
                    "children": [child],
                }

    for idx, child in enumerate(list(panel_children)):
        if (
            isinstance(child, dict)
            and child.get("type") == "button"
            and child.get("action") == "openCredit"
        ):
            # G-16：去掉独立通栏大按钮，改为仅在 hasPlan 时显示的可点击紧凑入口。
            panel_children[idx] = {
                "type": "when",
                "var": "hasPlan",
                "varEquals": True,
                "children": [
                    {
                        "type": "tap",
                        "action": "openCredit",
                        "radius": 10,
                        "children": [
                            {
                                "type": "row",
                                "alignment": "center",
                                "children": [
                                    {
                                        "type": "styledText",
                                        "value": "查看学分进度",
                                        "style": "caption",
                                        "color": "warm",
                                    },
                                    {
                                        "type": "styledText",
                                        "value": "›",
                                        "style": "subtitle",
                                        "align": "end",
                                        "color": "warm",
                                    },
                                ],
                            }
                        ],
                    }
                ],
            }

    for node in _walk_nodes(grades_when):
        if node.get("type") == "collapsible" and node.get("title") == "成绩分析":
            body = node["children"]
            body.append(
                {
                    "type": "styledText",
                    "style": "caption",
                    "color": "muted",
                    "value": "趋势按当前学期范围汇总有效学分课程；学分为零或缺成绩记录不计入学分加权统计。",
                }
            )
        if node.get("type") == "collapsible" and node.get("title") == "成绩明细":
            node["subtitle"] = "共 {{statsCourseCount}} 门"
            for sub in _walk_nodes(node):
                if sub.get("type") == "collection":
                    _patch_grade_collection(sub)
                    sub["emptyText"] = "这个学期暂无成绩"

    assert_nonempty_containers(page, "pages.academics")


def main() -> None:
    if not SRC.is_dir():
        raise SystemExit(f"缺少来源目录 {SRC}")

    manifest = load("manifest.json")
    patch_manifest(manifest)
    flows = load("flows.json")
    patch_refresh_academics(flows)
    patch_set_grade_semester(flows)
    patch_sign_out(flows)
    views = load("views.json")
    patch_views(views)

    # 先在内存完成全部转换与断言，确认无误后再写出，失败不会清空既有产物。
    assert_nonempty_containers(views["pages"]["academics"], "pages.academics")
    DST.mkdir(parents=True, exist_ok=True)
    dump(manifest, "manifest.json")
    dump(flows, "flows.json")
    dump(views, "views.json")

    print(f"source={SRC.name} -> {DST_VERSION} wrote {DST.relative_to(REPO)}")


if __name__ == "__main__":
    main()
