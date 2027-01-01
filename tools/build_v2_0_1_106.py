#!/usr/bin/env python3
"""Build 0.1.106 from frozen 0.1.105（矩阵 S-06 最后一项：校历真值必须最后写）。

0.1.105 已把 `syncCalendarTerms` 放到 `auth` / `credit` 的 `fullSync` 首位，并让
`syncJwglxtTimetable` 用 `repeat` 逐学期抓课表。两者叠加的副作用：校历先写真实
开学日，随后逐学期抓取会给历史学期推算开学日（秋 09-01 / 春 02-23），而
`Repository.merge` 对同 id 学期是「日期不同就更新、后写者胜」，真值被推算值覆盖。

本轮只改 `views.json`：把校历条目从组首位搬到组尾，让真值最后写。`flows.json`
一字不改（逐学期课表的 hasData 闸门在 0.1.105 已就位，本轮只在生成时**核对**
它没被破坏）。不引入新的宿主能力，`hostRange` 继续保持 `>=1.38.0 <2.0.0`。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_106.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_106.py --check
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
EXPECTED_SRC = "0.1.105"
DST_VERSION = "0.1.106"
HOST_RANGE = ">=1.38.0 <2.0.0"
SRC_HOST_RANGE = ">=1.38.0 <2.0.0"
DESCRIPTION = (
    "0.1.106：继承 0.1.105，把校历同步从 auth/credit 全量同步组首位搬到组尾——"
    "逐学期抓课表按学期推算的开学日不再覆盖校历真值（Repository.merge 后写者胜）。"
    "两页组项数不变、其余项顺序不变，逐学期课表仍只在确有数据时登记学期。"
)
FEATURE_LAST = "校历移到全量同步组尾让真值最后写入；逐学期课表仅在有数据时登记学期"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "c3c7e2efae719e146ca09356844149f1671e5c3c8202f283ec4ecd7ea28fde30",
    "flows.json": "809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510",
    "views.json": "b2eaeafbe251358f6d2f3f3912b7e64f1c9b8f12b70c65e10332470e86944f99",
}

# 逐学期课表的 hasData 闸门：只给确有数据的学期登记学期行。
TIMETABLE_FLOW = "syncJwglxtTimetable"
REPEAT_ID = "s06FetchTerms"
GATE_STEP = "s06SemestersWithData"
GATE_SOURCE = "s06DataTermsAcc"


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


def check_timetable_hasdata_gate(flows: dict) -> str:
    """核对 0.1.105 落地的逐学期抓取与 hasData 闸门都没被破坏（本轮不改 flows）。"""
    flow = flows.get("flows", {}).get(TIMETABLE_FLOW)
    if not isinstance(flow, dict):
        raise SystemExit("缺少流程 " + TIMETABLE_FLOW)
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(TIMETABLE_FLOW + " 缺少 steps 数组")
    repeat = _step(steps, REPEAT_ID)
    if repeat.get("op") != "repeat" or repeat.get("over") != "termOptions":
        raise SystemExit("逐学期抓取不再是 over=termOptions 的 repeat：" + repr(repeat.get("op")))
    body = repeat.get("steps")
    if not isinstance(body, list) or not body:
        raise SystemExit("逐学期抓取缺少循环体")
    body_ids = [step.get("id") for step in body if isinstance(step, dict)]
    for required in ("s06DataWitness", GATE_SOURCE):
        if required not in body_ids:
            raise SystemExit("循环体缺少 " + required + "，学期登记闸门的证据链断了")
    acc = _step(body, GATE_SOURCE)
    if acc.get("op") != "append_list" or acc.get("uniqueBy") != "semesterId":
        raise SystemExit("有数据学期证据不再按 semesterId 去重：" + repr(acc))
    gate = _step(steps, GATE_STEP)
    expected = {
        "op": "filter_list",
        "inFieldVar": GATE_SOURCE,
        "inField": "semesterId",
        "saveAs": GATE_STEP,
        "field": "id",
    }
    for key, value in expected.items():
        if gate.get(key) != value:
            raise SystemExit(
                "学期登记闸门 " + GATE_STEP + " 的 " + key + " 变化：" + repr(gate.get(key))
            )
    derived = _step(steps, "s06SemestersDerived")
    if derived.get("op") != "append_list":
        raise SystemExit("推算学期行不再是 append_list")
    for step_id in ("s06SemestersOther", "s06SemestersActive"):
        if _step(steps, step_id).get("input") != GATE_STEP:
            raise SystemExit(step_id + " 不再从 " + GATE_STEP + " 取学期，闸门被绕过")
    if _step(steps, "s06Semesters").get("input") != "s06SemestersUnion":
        raise SystemExit("semesters 输出不再经 s06SemestersUnion 汇总")
    return (
        "S-06 逐学期抓取闸门在位："
        + REPEAT_ID
        + "(over=termOptions, 每轮 "
        + str(len(body))
        + " 步) → "
        + GATE_SOURCE
        + "(uniqueBy=semesterId) → "
        + GATE_STEP
        + " → 只给有数据的学期登记学期行"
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
        raise SystemExit("features 已包含 0.1.106 条目，拒绝重复补丁")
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
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_summary = check_timetable_hasdata_gate(flows)
    views_module = _load_module("patch_v2_0_1_106_views", "patch_v2_0_1_106_views.py")
    views_summary = views_module.apply(views)
    patch_manifest(manifest)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        dump(target, views, "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v106-") as tmp:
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
    print("  flows summary: " + flows_summary)
    print("  views summary: " + views_summary)


if __name__ == "__main__":
    main()
