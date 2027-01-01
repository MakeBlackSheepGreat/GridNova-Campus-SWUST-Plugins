#!/usr/bin/env python3
"""Build 0.1.107 from frozen 0.1.106（数据源页 UI 缺陷：半成功留空洞 + 错误文案重复）。

用户真机截图圈出两处：

1. 新教务卡在 `partial`（部分成功）状态下**副标题下方一大段空白**。定位结论：
   三张源卡的正文只有 syncing / failed / offline / needsLogin 四条 `when`，
   `partial` 一条都不命中；宿主旧实现里未命中的 `when` 虽返回零尺寸占位，却仍各
   领一份 8dp 的 `gap`，于是「只有标题行」的卡仍被撑成「标题行 + 4 条分支」的高度。
   本版：views 给三张卡都补 `partial` 提示块（详情有地方放、卡片贴合内容）；宿主
   侧同一轮加了「空内容不渲染 / 不吃间隙」的最小保护（另见宿主提交）。
2. 实验教务卡**同一句错误文案出现两次**（副标题 + danger 块各一次）。本版：删掉
   三张卡的副标题（`switchRow.subtitle`），错误详情只留在提示块里；没有提示块的
   none / success 两个状态另加一条正文详情行，信息量不变。三张卡口径一致。

`flows.json` **逐字节不变**：`refreshSources` 已有 127 步，宿主解析上限是
`steps 须为 1..128 项数组`，任何「按状态置空」的流程写法（≥3 步）都会把整个流程
打成 FLOW_INVALID，所以本版只能落在 views 分支上。`hostRange` 继续保持
`>=1.38.0 <2.0.0`。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_107.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_107.py --check
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import sys
import tempfile
from pathlib import Path


HERE = Path(__file__).resolve().parent
EXPECTED_SRC = "0.1.106"
DST_VERSION = "0.1.107"
HOST_RANGE = ">=1.38.0 <2.0.0"
SRC_HOST_RANGE = ">=1.38.0 <2.0.0"
DESCRIPTION = (
    "0.1.107：继承 0.1.106，修数据源页三张源卡的两处 UI 缺陷——半成功（partial）"

    "不再是只有标题行的空卡（补提示块），卡片也不再在正文空白处留出一段高度；"

    "副标题不再与错误块重复同一句文案，错误详情只出现一次。"
)
FEATURE_LAST = "三源卡半成功补提示块；删掉与错误块重复的副标题，详情只出现一次"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "145ee5ce4dd146affd058091e35839775aa8b262d28938ced2489d15a556d8f1",
    "flows.json": "809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510",
    "views.json": "4317de5750fcd772887e69bdc2cd7d771e12c3d5927a5aa3ae82460e522beb35",
}

# 0.1.106 的 S-06 结论（校历真值最后写）本轮不得回退。
CALENDAR_ACTION = "syncCalendarTerms"
CALENDAR_PAGES = ("auth", "credit")
# 0.1.105 落地的逐学期抓取 hasData 闸门本轮不得回退。
TIMETABLE_FLOW = "syncJwglxtTimetable"
REPEAT_ID = "s06FetchTerms"
GATE_STEP = "s06SemestersWithData"
GATE_SOURCE = "s06DataTermsAcc"
# 宿主解析上限：`steps 须为 1..128 项数组`。
FLOW_STEP_LIMIT = 128
FLOW = "refreshSources"


def _plugin_repo() -> Path:
    if (HERE / "plugins-v2" / "cn.swust.campus-v2").is_dir():
        return HERE
    for parent in HERE.parents:
        candidate = parent / "third_party" / "swust_plugins_repo"
        if (candidate / "plugins-v2" / "cn.swust.campus-v2").is_dir():
            return candidate
    raise SystemExit("找不到 third_party/swust_plugins_repo 插件仓库")


REPO = _plugin_repo()
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"


def _load_module(name: str, filename: str):
    local = HERE / filename
    canonical = TOOLS / filename
    path = local if local.is_file() else canonical
    if not path.is_file():
        raise SystemExit("缺少补丁脚本 " + str(path))
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 " + str(path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def resolve_dir(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def _step(steps: list, step_id: str) -> dict:
    for step in steps:
        if isinstance(step, dict) and step.get("id") == step_id:
            return step
    raise SystemExit("缺少步骤 " + step_id)


def check_s06_calendar_last(views: dict) -> str:
    """核对 0.1.106 的「校历真值最后写」没有被本轮的 views 补丁碰坏。"""
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    summary = []
    for page_id in CALENDAR_PAGES:
        page = pages.get(page_id)
        if not isinstance(page, dict):
            raise SystemExit("缺少页面 " + page_id)
        full = page.get("sourceSync", {}).get("fullSync")
        if not isinstance(full, list) or not full:
            raise SystemExit("页面 " + page_id + " 缺少 fullSync 组")
        if full[-1].get("action") != CALENDAR_ACTION:
            raise SystemExit(page_id + " 的 fullSync 组尾不再是 " + CALENDAR_ACTION)
        hits = [entry for entry in full if entry.get("action") == CALENDAR_ACTION]
        if len(hits) != 1:
            raise SystemExit(page_id + " 的 fullSync 含多个 " + CALENDAR_ACTION)
        summary.append(page_id + "(" + str(len(full)) + " 项, 校历在组尾)")
    return "S-06 不回退：" + "; ".join(summary)


def check_timetable_hasdata_gate(flows: dict) -> str:
    """核对逐学期抓取的 hasData 闸门没有被本轮 flows 补丁碰坏。"""
    flow = flows.get("flows", {}).get(TIMETABLE_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + TIMETABLE_FLOW)
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(TIMETABLE_FLOW + " 缺少 steps 数组")
    repeat = _step(steps, REPEAT_ID)
    if repeat.get("op") != "repeat" or repeat.get("over") != "termOptions":
        raise SystemExit("逐学期抓取不再是 over=termOptions 的 repeat")
    body = repeat.get("steps")
    if not isinstance(body, list) or not body:
        raise SystemExit("逐学期抓取缺少循环体")
    body_ids = [step.get("id") for step in body if isinstance(step, dict)]
    if GATE_SOURCE not in body_ids:
        raise SystemExit("循环体缺少 " + GATE_SOURCE + "，学期登记闸门的证据链断了")
    gate = _step(steps, GATE_STEP)
    if gate.get("op") != "filter_list" or gate.get("inFieldVar") != GATE_SOURCE:
        raise SystemExit("学期登记闸门 " + GATE_STEP + " 形状变化")
    return "S-06 逐学期抓取闸门在位：" + GATE_SOURCE + " → " + GATE_STEP


def check_flow_step_budget(flows: dict, src: Path) -> str:
    """本轮不改 flows：核对步数没顶穿宿主上限，且 flows.json 逐字节保持基线。"""
    entries = flows.get("flows")
    if not isinstance(entries, dict) or not entries:
        raise SystemExit("flows 文档缺少 flows 映射")
    for name, flow in entries.items():
        steps = flow.get("steps") if isinstance(flow, dict) else None
        if not isinstance(steps, list) or not steps:
            raise SystemExit("流程 " + name + " 缺少 steps")
        if len(steps) > FLOW_STEP_LIMIT:
            raise SystemExit(
                name
                + " 步数 "
                + str(len(steps))
                + " 超过宿主解析上限 "
                + str(FLOW_STEP_LIMIT)
            )
    headroom = FLOW_STEP_LIMIT - len(entries[FLOW]["steps"])
    # 逐字节复现基线：本轮只在 views 侧动手。
    expected = json.dumps(flows, ensure_ascii=False, indent=2) + "\n"
    actual = (src / "flows.json").read_text(encoding="utf-8")
    if expected != actual:
        raise SystemExit("flows 被意外改动；本轮只允许改 views")
    return (
        "flows 零改动："
        + FLOW
        + " "
        + str(len(entries[FLOW]["steps"]))
        + "/"
        + str(FLOW_STEP_LIMIT)
        + " 步（余量 "
        + str(headroom)
        + " 步，副标题置空只能落在 views 分支上）"
    )


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = HOST_RANGE
    document["description"] = DESCRIPTION
    if len(DESCRIPTION) > 200:
        raise SystemExit("description 超过 200 字（" + str(len(DESCRIPTION)) + "）")
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    if any(item == FEATURE_LAST for item in features):
        raise SystemExit("features 已包含 0.1.107 条目，拒绝重复补丁")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20 or any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 超限")
    document["features"] = features


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=EXPECTED_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--print-src-hashes", action="store_true")
    args = parser.parse_args()

    src = resolve_dir(args.source)
    if not src.is_dir():
        raise SystemExit("缺少基线目录 " + str(src))
    canonical_src = (VERSIONS / EXPECTED_SRC).resolve()
    canonical_dst = (VERSIONS / DST_VERSION).resolve()
    if args.dst is None and src.resolve() != canonical_src:
        raise SystemExit("非官方 " + EXPECTED_SRC + " 来源必须用 --dst 指定临时目录")
    dst = Path(args.dst).resolve() if args.dst else canonical_dst
    if dst == canonical_dst and src.resolve() != canonical_src:
        raise SystemExit("只有官方 " + EXPECTED_SRC + " 目录才能写入正式 " + DST_VERSION + " 目录")
    if dst.parent == VERSIONS.resolve() and dst != canonical_dst:
        raise SystemExit("--dst 不能指向其他版本目录：" + str(dst))

    if args.print_src_hashes:
        for name in ("manifest.json", "flows.json", "views.json"):
            print('    "%s": "%s",' % (name, sha256(src / name)))
        return

    manifest = load(src, "manifest.json")
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit("来源目录版本应为 " + EXPECTED_SRC + "，实际 " + str(manifest.get("version")))
    if manifest.get("hostRange") != SRC_HOST_RANGE:
        raise SystemExit(EXPECTED_SRC + " hostRange 变更：" + str(manifest.get("hostRange")))
    if HOST_RANGE != SRC_HOST_RANGE:
        raise SystemExit(
            DST_VERSION + " 本轮不引入新宿主能力，hostRange 应与 " + EXPECTED_SRC + " 保持一致"
        )
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(
                "冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash
            )

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    views_module = _load_module("patch_v2_0_1_107_views", "patch_v2_0_1_107_views.py")
    views_summary = views_module.apply(views)
    calendar_summary = check_s06_calendar_last(views)
    timetable_summary = check_timetable_hasdata_gate(flows)
    step_budget_summary = check_flow_step_budget(flows, src)
    patch_manifest(manifest)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        dump(target, views, "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v107-") as tmp:
            candidate = Path(tmp)
            write_output(candidate)
            for name in ("manifest.json", "flows.json", "views.json"):
                if (dst / name).read_bytes() != (candidate / name).read_bytes():
                    raise SystemExit(name + " 与从 " + src.name + " 重算结果不一致")
        print("check ok: " + str(dst) + " 可由 " + src.name + " 幂等复现")
    else:
        write_output(dst)
        print("built " + str(dst))

    for name in ("manifest.json", "flows.json", "views.json"):
        print("  " + name + " sha256=" + sha256(dst / name) + " bytes=" + str((dst / name).stat().st_size))
    print("  flows: " + step_budget_summary)
    print("  views summary: " + views_summary)
    print("  calendar: " + calendar_summary)
    print("  timetable: " + timetable_summary)


if __name__ == "__main__":
    main()