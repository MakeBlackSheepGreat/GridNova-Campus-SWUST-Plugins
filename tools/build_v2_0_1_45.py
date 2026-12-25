#!/usr/bin/env python3
"""从基线版本派生 0.1.45：成绩/考试学期范围与日期窗口改用宿主协议 1.3.0。

- 默认基线 ``plugins-v2/cn.swust.campus-v2/0.1.44``，可用 ``--from 0.1.44`` 指定；
- 只写 ``0.1.45`` 的三份 JSON，不改历史版本目录、不改 ``catalog.json``、不生成签名制品；
- ``views.json`` 原样复制：视图由 UI 侧用单独补丁工具维护，本脚本不重画页面；
- 重复执行结果一致（派生目录整体重写，``README.md`` 不属于派生产物）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_45.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_45.py --from 0.1.44
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DEFAULT_SRC = "0.1.44"
DST_VERSION = "0.1.45"

# 清单 features 上限 20 项：把「成绩与考试主页」那一条改写成本版语义，再补一条窗口。
# 基线文案会随 ``.43``/``.44`` 重生成而变（例如追加「含学期范围选择与累计徽标 G-08/…」），
# 因此按前缀匹配改写，而不是精确匹配整句——否则新基线会漏改，``.45`` 的能力声明就会缺项。
FEATURE_PREFIX_REWRITES = [
    (
        "成绩与考试主页",
        "成绩与考试主页（v2 重制：学期范围失效回退、有数据学期按开学日倒序、"
        "考试按开始时间升序且时间待定排最后）",
    ),
]
REQUIRED_FEATURES = [
    "成绩与考试主页（v2 重制：学期范围失效回退、有数据学期按开学日倒序、"
    "考试按开始时间升序且时间待定排最后）",
    "考试页：未来 21 天与进行中窗口（含计数）",
]
NEW_FEATURES = [
    "考试页：未来 21 天与进行中窗口（含计数）",
]
MAX_FEATURES = 20

# 一定会产出列表的运算符：它们的 `saveAs` 可以被 `append_list` 直接复制。
LIST_OPS = {
    "append_list",
    "filter_list",
    "map_records",
    "extract_links",
    "fetch_urls",
    "parse_tables",
    "parse_html_records",
    "match_records",
}
# `exam_overview` 的列表型输出键。
EXAM_LIST_KEYS = (
    "saveAllAs",
    "saveOngoingAs",
    "saveUpcomingAs",
    "savePendingAs",
    "saveFinishedAs",
    "saveSemesterOptionsAs",
)
_EXACT_PLACEHOLDER = re.compile(r"^\{\{([A-Za-z][A-Za-z0-9]*)\}\}$")


def _src_dir(name: str) -> Path:
    return VERSIONS / name


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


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
    document["hostRange"] = ">=1.3.0 <2.0.0"
    document["description"] = (
        "0.1.45 在 0.1.44 基础上，把成绩与考试的学期范围、考试排序与 21 天窗口"
        "改用宿主协议 1.3.0 的通用列表能力（sort_list / filter_list 成员与日期窗口 / "
        "fallback_value 口径的失效回退）。"
    )
    features = document.get("features")
    if not isinstance(features, list):
        raise SystemExit("manifest 缺少 features 数组")
    for prefix, replacement in FEATURE_PREFIX_REWRITES:
        hits = [
            index
            for index, feature in enumerate(features)
            if isinstance(feature, str) and feature.startswith(prefix)
        ]
        if len(hits) != 1:
            raise SystemExit(
                f"基线 features 中匹配「{prefix}」的条目数为 {len(hits)}，期望 1"
            )
        features[hits[0]] = replacement
    for feature in NEW_FEATURES:
        if feature not in features:
            features.append(feature)
    if len(features) > MAX_FEATURES:
        raise SystemExit(
            f"features 超过 {MAX_FEATURES} 项（{len(features)}），请先合并旧条目"
        )
    missing = [item for item in REQUIRED_FEATURES if item not in features]
    if missing:
        raise SystemExit(f"features 缺少必需条目：{missing}")


def patch_refresh_academics(flows: dict) -> None:
    """考试列表排序与 21 天窗口；学期范围回退仍由 exam_overview 负责，不重复实现。"""

    steps = steps_of(flows, "refreshAcademics")
    exam_step = steps[index_of(steps, "ex")]
    exam_step["saveAllAs"] = "examsInScope"

    insert_after(
        steps,
        "ex",
        [
            # E-34：完整列表按开始时间升序，时间待定（startsAtIso 为空）排最后。
            {
                "id": "examSorted",
                "op": "sort_list",
                "input": "examsInScope",
                "keys": [
                    {
                        "field": "startsAtIso",
                        "order": "asc",
                        "missing": "last",
                        "kind": "dateTime",
                    }
                ],
                "saveAs": "examsSorted",
            },
            # E-37：v5.1.1 upcomingExamsAt 用「严格晚于 now、严格早于 now+21 天」，
            # 另外并入进行中的考试，两者按开始时间升序合并。
            {
                "id": "examWindowNow",
                "op": "date_math",
                "format": "isoDateTime",
                "saveAs": "examWindowNow",
            },
            {
                "id": "examWindowLimit",
                "op": "date_math",
                "input": "examWindowNow",
                "offsetDays": 21,
                "format": "isoDateTime",
                "saveAs": "examWindowLimit",
            },
            {
                "id": "examWindowInRange",
                "op": "filter_list",
                "input": "examsInScope",
                "field": "startsAtIso",
                "afterVar": "examWindowNow",
                "beforeVar": "examWindowLimit",
                "inclusive": False,
                "saveAs": "examWindowInRange",
            },
            {
                "id": "examWindowOngoing",
                "op": "filter_list",
                "input": "examsInScope",
                "field": "phase",
                "equals": "ongoing",
                "saveAs": "examWindowOngoing",
            },
            {
                "id": "examWindowMerged",
                "op": "append_list",
                "inputs": ["examWindowOngoing", "examWindowInRange"],
                "saveAs": "examWindowMerged",
            },
            {
                "id": "examWindow",
                "op": "sort_list",
                "input": "examWindowMerged",
                "keys": [
                    {
                        "field": "startsAtIso",
                        "order": "asc",
                        "missing": "last",
                        "kind": "dateTime",
                    }
                ],
                "saveAs": "examUpcoming21",
            },
            {
                "id": "examWindowCount",
                "op": "count_list",
                "input": "examUpcoming21",
                "saveAs": "examUpcoming21Count",
            },
        ],
    )

    insert_after(
        steps,
        "e908",
        [
            {
                "id": "e920",
                "op": "emit",
                "input": "examsSorted",
                "saveAs": "examsSorted",
            },
            {
                "id": "e921",
                "op": "emit",
                "input": "examUpcoming21",
                "saveAs": "examUpcoming21",
            },
            {
                "id": "e922",
                "op": "emit",
                "input": "examUpcoming21Count",
                "saveAs": "examUpcoming21Count",
            },
        ],
    )


def patch_flows(flows: dict) -> None:
    patch_refresh_academics(flows)
    patch_refresh_calendar(flows)
    patch_exam_batch_passthrough(flows)
    patch_set_list_aliases(flows)


def patch_exam_batch_passthrough(flows: dict) -> None:
    """考试同步：把 ``examBatch``（场次，如「第一场」）纳入归一化字段。

    宿主写回映射（`declarative_import.dart`）与模型都已有 `examBatch`，但插件侧的
    `map_records` 只输出声明过的字段，不声明就会在同步时被丢掉（E-30）。
    """

    patched = 0
    for flow in flows["flows"].values():
        for step in flow.get("steps", []):
            if step.get("op") != "map_records":
                continue
            fields = step.get("fields")
            if not isinstance(fields, dict) or "examDate" not in fields:
                continue
            if "examBatch" in fields:
                continue
            fields["examBatch"] = {
                "path": "examBatch",
                "type": "string",
                "default": "",
            }
            patched += 1
    if patched == 0:
        raise SystemExit("基线缺少考试归一化步骤（map_records 含 examDate）")


def patch_set_list_aliases(flows: dict) -> None:
    """`set` 只接受标量：把「`set` 复制列表变量」改写成等价的 `append_list`。

    新版 `.43`/`.44` 用 ``{"op":"set","value":"{{g43ScopedRaw}}"}`` 给列表起别名，
    宿主 `_resolveV2` 会以 `FLOW_TEMPLATE_TYPE` 拒绝（`set` 的模板只允许标量）。
    `append_list` 单输入复制语义完全等价，且保留原步骤 id 与输出变量名。
    """

    rewritten = 0
    for flow in flows["flows"].values():
        steps = flow.get("steps", [])
        list_vars = {
            step["saveAs"]
            for step in steps
            if step.get("op") in LIST_OPS and isinstance(step.get("saveAs"), str)
        }
        for step in steps:
            if step.get("op") != "exam_overview":
                continue
            for key in EXAM_LIST_KEYS:
                if isinstance(step.get(key), str):
                    list_vars.add(step[key])

        for index, step in enumerate(steps):
            if step.get("op") != "set":
                continue
            value = step.get("value")
            if not isinstance(value, str):
                continue
            match = _EXACT_PLACEHOLDER.match(value)
            if match is None or match.group(1) not in list_vars:
                continue
            save_as = step.get("saveAs")
            if not isinstance(save_as, str):
                raise SystemExit(f"set 步骤 {step.get('id')} 缺少 saveAs")
            steps[index] = {
                "id": step["id"],
                "op": "append_list",
                "inputs": [match.group(1)],
                "saveAs": save_as,
            }
            rewritten += 1
    if rewritten:
        print(f"rewrote {rewritten} list alias set-step(s) to append_list")


def patch_refresh_calendar(flows: dict) -> None:
    """校历日程：把 ISO 原始时间拆成展示口径字段，供视图直接绑定。

    视图仍绑定 `calendarEvents` 时不回退；新增 `calendarAgenda` 只是并行输出，
    避免 UI 侧再解析 ISO 字符串。
    """

    steps = steps_of(flows, "refreshCalendar")
    insert_after(
        steps,
        "ho",
        [
            {
                "id": "agendaRows",
                "op": "map_records",
                "input": "calendarEvents",
                "skipNonMapItems": True,
                "saveAs": "calendarAgenda",
                "fields": {
                    "id": {"path": "id", "type": "string", "default": ""},
                    "title": {"path": "title", "type": "string", "default": ""},
                    "month": {
                        "path": "startAt",
                        "regex": "^\\d{4}-0?(\\d{1,2})",
                        "group": 1,
                        "type": "string",
                        "default": "",
                    },
                    "day": {
                        "path": "startAt",
                        "regex": "^\\d{4}-\\d{1,2}-0?(\\d{1,2})",
                        "group": 1,
                        "type": "string",
                        "default": "",
                    },
                    "startHm": {
                        "path": "startAt",
                        "regex": "T(\\d{1,2}:\\d{2})",
                        "group": 1,
                        "type": "string",
                        "default": "",
                    },
                    "endHm": {
                        "path": "endAt",
                        "regex": "T(\\d{1,2}:\\d{2})",
                        "group": 1,
                        "type": "string",
                        "default": "",
                    },
                    "dayText": {
                        "value": "{{month}}/{{day}}",
                        "type": "string",
                        "default": "",
                    },
                    "location": {
                        "path": "location",
                        "type": "string",
                        "default": "",
                    },
                    # 视图排序键：保持完整 ISO 时间，避免按 M/D 字符串排序出错。
                    "sortDate": {
                        "path": "startAt",
                        "type": "string",
                        "default": "",
                    },
                    "reminderMinutes": {
                        "path": "reminderMinutes",
                        "type": "int",
                        "default": None,
                    },
                    "relatedExamId": {
                        "path": "relatedExamId",
                        "type": "string",
                        "default": "",
                    },
                    "examMissing": {
                        "path": "examMissing",
                        "type": "bool",
                        "default": False,
                    },
                },
            }
        ],
    )
    insert_after(
        steps,
        "e5",
        [
            {
                "id": "e6",
                "op": "emit",
                "input": "calendarAgenda",
                "saveAs": "calendarAgenda",
            }
        ],
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--from",
        dest="source",
        default=DEFAULT_SRC,
        help=f"基线版本目录（默认 {DEFAULT_SRC}）",
    )
    parser.add_argument(
        "--views-patch",
        default=None,
        help=(
            "UI 侧视图补丁脚本（Python）：在写出基线 views 之后以 "
            "`--target <0.1.45 目录>` 调用，用于自动应用视图改动"
        ),
    )
    args = parser.parse_args()

    src = _src_dir(args.source)
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")
    dst = _src_dir(DST_VERSION)

    # 视图归 UI 侧维护：如果目标目录的 views 已被补丁脚本改过，又没给 --views-patch，
    # 重跑会把它覆盖回基线。这里直接拒绝，避免悄悄覆盖 UI owner 的成果。
    baseline_views = src / "views.json"
    target_views = dst / "views.json"
    if (
        args.views_patch is None
        and target_views.is_file()
        and baseline_views.is_file()
        and _sha256(target_views) != _sha256(baseline_views)
    ):
        raise SystemExit(
            "目标 views.json 已不是基线版本，但未提供 --views-patch；"
            "为免覆盖 UI 侧补丁，请带上 `--views-patch <脚本>` 或手工确认后删除目标 views.json"
        )

    # 只重写三份 JSON：README.md 是手写文档，不属于派生产物。
    dst.mkdir(parents=True, exist_ok=True)
    for name in ("manifest.json", "flows.json", "views.json"):
        stale = dst / name
        if stale.exists():
            stale.unlink()

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    dump(dst, manifest, "manifest.json")

    flows = load(src, "flows.json")
    patch_flows(flows)
    dump(dst, flows, "flows.json")

    # 视图由 UI 侧用单独补丁工具维护；这里只做逐字节复制。
    views = load(src, "views.json")
    dump(dst, views, "views.json")

    if args.views_patch:
        patch_path = Path(args.views_patch)
        if not patch_path.is_file():
            raise SystemExit(f"视图补丁脚本不存在：{patch_path}")
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")

    print(f"wrote {dst.relative_to(REPO)} from {args.source}")


if __name__ == "__main__":
    main()
