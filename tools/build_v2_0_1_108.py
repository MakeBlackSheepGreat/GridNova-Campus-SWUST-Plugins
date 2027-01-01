#!/usr/bin/env python3
"""Build 0.1.108 from frozen 0.1.107（学分卡分段条改由宿主一遍算完）。

问题（`build/parity/credit-bar-audit.md`）：同一张卡上「分段条」是图例的第二套
实现——插件用 14 步重算分类（`natureGroup` 等值白名单 + `default: elePending`）、
权重（恒用 `planCredit`）、完成判定（只认布尔 `completed`），与宿主
`credit_summary` 的三处口径都不同，于是出现「块宽与图例一致、块内切分错位」。

本版：宿主 `credit_summary` 新增 `segReqEarned/segReqPending/segEleEarned/
segElePending` 四个比例（与图例同一遍聚合），`cs` 用四个 `saveSeg*As` 直接写
`segRate76*`；插件侧删掉 14 步重算与已无视图引用的 c71 旧段。
`views.json` 逐字节不变（`segmentBar` 绑定的还是那四个 `segRate76*`）。

因为用到了 1.39.0 新增的 `saveSeg*As` 键，`hostRange` 下限抬到 `1.39.0`：
旧宿主会在解析期以未知字段拒绝，装上即坏，必须挡住。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_108.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_108.py --check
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
EXPECTED_SRC = "0.1.107"
DST_VERSION = "0.1.108"
HOST_RANGE = ">=1.39.0 <2.0.0"
SRC_HOST_RANGE = ">=1.38.0 <2.0.0"
DESCRIPTION = (
    "0.1.108：继承 0.1.107，学分进度卡的分段条不再自己重算——四段比例改由宿主 "
    "credit_summary 与图例同一遍聚合给出（分类/权重/完成判定各只剩一处定义），"
    "删掉插件内 14 步重算与失效的 c71 旧段；分段条与图例/大字此后同源。"
)
FEATURE_LAST = "分段条四段改由宿主 credit_summary 一遍算完，删掉插件内 14 步重算"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "94a84f6c7cbcb06e9b19eb21b963a9932cf5ea5f0132253bb237ff4a135aadbd",
    "flows.json": "809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510",
    "views.json": "438b8ddfee63bd349fbeffd4939e522a8c8ed4b57bb64de3ddb38afc001beaaa",
}

# 宿主解析上限：`steps 须为 1..128 项数组`。
FLOW_STEP_LIMIT = 128
FLOW = "refreshCredit"
CS_ID = "cs"
SEG_SAVES = {
    "saveSegReqEarnedAs": "segRate76ReqEarned",
    "saveSegReqPendingAs": "segRate76ReqPending",
    "saveSegEleEarnedAs": "segRate76EleEarned",
    "saveSegElePendingAs": "segRate76ElePending",
}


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


def check_views_frozen(views: dict, src: Path) -> str:
    """`segmentBar` / 图例绑定一个字都不动：views 必须逐字节保持 0.1.107。"""
    expected = json.dumps(views, ensure_ascii=False, indent=2) + "\n"
    actual = (src / "views.json").read_text(encoding="utf-8")
    if expected != actual:
        raise SystemExit("views 被意外改动；本版只动 flows")
    pages = views.get("pages")
    if not isinstance(pages, dict):
        raise SystemExit("views 文档缺少 pages 映射")
    bar = _find_segment_bar(pages)
    bound = [item.get("value", {}).get("field") for item in bar["items"]]
    if bound != list(SEG_SAVES.values()):
        raise SystemExit("学分卡分段条绑定变化：" + repr(bound))
    return "views 零改动：分段条仍绑 " + " / ".join(bound)


def _find_segment_bar(pages: dict) -> dict:
    for page in pages.values():
        if not isinstance(page, dict):
            continue
        stack = [page.get("root")]
        while stack:
            node = stack.pop()
            if isinstance(node, dict):
                if node.get("type") == "segmentBar":
                    items = node.get("items")
                    if isinstance(items, list) and len(items) == 4:
                        return node
                for value in node.values():
                    stack.append(value)
            elif isinstance(node, list):
                stack.extend(node)
    raise SystemExit("views 里找不到四段 segmentBar")


def check_flow_scope(flows: dict, src_flows: dict, dropped_ids: set) -> str:
    """只有 refreshCredit 变化，且变化只允许「cs 加四个 save + 删旧段」。"""
    before = flows.get("flows")
    after = src_flows.get("flows")
    if not isinstance(before, dict) or not isinstance(after, dict):
        raise SystemExit("flows 文档缺少 flows 映射")
    if set(before) != set(after):
        raise SystemExit("流程集合变化：" + repr(sorted(set(before) ^ set(after))))
    for name, flow in before.items():
        if name == FLOW:
            continue
        if json.dumps(flow, sort_keys=True) != json.dumps(after[name], sort_keys=True):
            raise SystemExit("本轮只允许改 " + FLOW + "，" + name + " 也变了")
        text = json.dumps(flow, ensure_ascii=False)
        if "saveSeg" in text:
            raise SystemExit(name + " 不该使用 saveSeg*As")

    new_steps = before[FLOW]["steps"]
    old_steps = after[FLOW]["steps"]
    cs = _step(new_steps, CS_ID)
    for key, value in SEG_SAVES.items():
        if cs.get(key) != value:
            raise SystemExit("cs." + key + " 应为 " + value)
    old_cs = _step(old_steps, CS_ID)
    if any(key in old_cs for key in SEG_SAVES):
        raise SystemExit(EXPECTED_SRC + " 的 cs 已声明 saveSeg*As，基线选错了")
    added = set(cs) - set(old_cs)
    if added != set(SEG_SAVES):
        raise SystemExit("cs 新增键不止四个 saveSeg*As：" + repr(sorted(added)))
    for key, value in old_cs.items():
        if cs.get(key) != value:
            raise SystemExit("cs." + key + " 取值变化：" + repr(cs.get(key)))

    old_ids = [step.get("id") for step in old_steps if isinstance(step, dict)]
    new_ids = [step.get("id") for step in new_steps if isinstance(step, dict)]
    removed = [step_id for step_id in old_ids if step_id not in new_ids]
    kept_order = [step_id for step_id in old_ids if step_id in new_ids]
    if kept_order != new_ids:
        raise SystemExit("保留步骤的相对顺序变了")
    if set(removed) != dropped_ids:
        raise SystemExit(
            "删除清单与补丁脚本不一致：多删 "
            + repr(sorted(set(removed) - dropped_ids))
            + " 少删 "
            + repr(sorted(dropped_ids - set(removed)))
        )
    new_text = json.dumps(new_steps, ensure_ascii=False)
    for stale in ("requiredEarnedRate71", "requiredPendingRate71", "electiveEarnedRate71", "electivePendingRate71"):
        if stale in new_text:
            raise SystemExit("c71 旧段变量还在：" + stale)
    if "creditCourses71" not in new_text:
        raise SystemExit("课程列表来源 creditCourses71 被误删")
    return (
        "flows 差异只在 "
        + FLOW
        + "：删 "
        + str(len(removed))
        + " 步（c76 重算 10 + c71 旧段 15；四个 c76Emit* 保留），cs 加 4 个 saveSeg*As；步数 "
        + str(len(old_ids))
        + " → "
        + str(len(new_ids))
    )


def check_flow_protocol_reason(flows: dict) -> str:
    """hostRange 抬升的依据必须真实存在：插件确实用上了 1.39.0 的新键。"""
    cs = _step(flows["flows"][FLOW]["steps"], CS_ID)
    used = [key for key in SEG_SAVES if key in cs]
    if len(used) != 4:
        raise SystemExit("saveSeg*As 未全部落地，hostRange 不该抬到 " + HOST_RANGE)
    return "hostRange " + SRC_HOST_RANGE + " → " + HOST_RANGE + "（依据：cs 使用 4 个 saveSeg*As）"


def check_flow_step_budget(flows: dict) -> str:
    entries = flows.get("flows")
    if not isinstance(entries, dict) or not entries:
        raise SystemExit("flows 文档缺少 flows 映射")
    for name, flow in entries.items():
        steps = flow.get("steps") if isinstance(flow, dict) else None
        if not isinstance(steps, list) or not steps:
            raise SystemExit("流程 " + name + " 缺少 steps")
        if len(steps) > FLOW_STEP_LIMIT:
            raise SystemExit(
                name + " 步数 " + str(len(steps)) + " 超过宿主解析上限 " + str(FLOW_STEP_LIMIT)
            )
    count = len(entries[FLOW]["steps"])
    return "步数上限：" + FLOW + " " + str(count) + "/" + str(FLOW_STEP_LIMIT)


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
        raise SystemExit("features 已包含 0.1.108 条目，拒绝重复补丁")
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
    if HOST_RANGE == SRC_HOST_RANGE:
        raise SystemExit(
            DST_VERSION + " 用到了新增的 saveSeg*As 键，hostRange 下限必须高于 " + EXPECTED_SRC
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
    src_flows = json.loads((src / "flows.json").read_text(encoding="utf-8"))
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_108_flows", "patch_v2_0_1_108_flows.py")
    flows_summary = flows_module.apply(flows)
    views_summary = check_views_frozen(views, src)
    scope_summary = check_flow_scope(
        flows, src_flows, set(flows_module.DROP_IDS)
    )
    protocol_summary = check_flow_protocol_reason(flows)
    budget_summary = check_flow_step_budget(flows)
    patch_manifest(manifest)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        dump(target, views, "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v108-") as tmp:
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
    print("  flows: " + flows_summary)
    print("  flow scope: " + scope_summary)
    print("  views: " + views_summary)
    print("  protocol: " + protocol_summary)
    print("  budget: " + budget_summary)


if __name__ == "__main__":
    main()
