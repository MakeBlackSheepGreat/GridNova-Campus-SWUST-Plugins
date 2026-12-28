#!/usr/bin/env python3
"""Build 0.1.95 from frozen 0.1.94（全量同步按数据项拆分，部分成功可写回）。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_95.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_95.py --check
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
EXPECTED_SRC = "0.1.94"
DST_VERSION = "0.1.95"
HOST_RANGE = ">=1.31.0 <2.0.0"
DESCRIPTION = (
    "0.1.95：继承 0.1.94，新教务全量按数据项拆分（课表/考试/培养方案/学籍，"
    "成绩复用既有流程）：逐项校验并独立写回，空结果或单项失败保留原有数据；"
    "登录页与学分页全量组按 jwglxt 单源多条编排，旧整条全量流程删除；成绩补"
    "稳定行 id 与 300 条上限保护；批次按 1.31.0 源级聚合+数据集明细显示，"
    "部分成功单独成状态；成绩页下拉写回后立即重算派生字段。"
)
FEATURE_LAST = "按数据项独立写回与批次明细；成绩保留重修记录并防单页截断"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "679fed6a09a990788cbf2c8c9e1802c7789e2da092cdc7c69ce11f1323ff9f00",
    "flows.json": "36f558a19d14f5410fc297328bb5f36e588f3d1e9590897eece8b7cc3319714c",
    "views.json": "763a3433fb3149bbcc6c4952650454ee71a0a566a07f05d04b84aa54edfd1b73",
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
        raise SystemExit(f"缺少补丁脚本 {path}")
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"无法加载 {path}")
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


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = HOST_RANGE
    document["description"] = DESCRIPTION
    if len(DESCRIPTION) > 200:
        raise SystemExit(f"description 超过 200 字（{len(DESCRIPTION)}）")
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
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
        raise SystemExit(f"缺少基线目录 {src}")
    canonical_src = (VERSIONS / EXPECTED_SRC).resolve()
    canonical_dst = (VERSIONS / DST_VERSION).resolve()
    if args.dst is None and src.resolve() != canonical_src:
        raise SystemExit(f"非官方 {EXPECTED_SRC} 来源必须用 --dst 指定临时目录")
    dst = Path(args.dst).resolve() if args.dst else canonical_dst
    if dst == canonical_dst and src.resolve() != canonical_src:
        raise SystemExit(f"只有官方 {EXPECTED_SRC} 目录才能写入正式 {DST_VERSION} 目录")
    if dst.parent == VERSIONS.resolve() and dst != canonical_dst:
        raise SystemExit(f"--dst 不能指向其他版本目录：{dst}")

    if args.print_src_hashes:
        for name in ("manifest.json", "flows.json", "views.json"):
            print(f'    "{name}": "{sha256(src / name)}",')
        return

    manifest = load(src, "manifest.json")
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit(f"来源目录版本应为 {EXPECTED_SRC}，实际 {manifest.get('version')}")
    if manifest.get("hostRange") != ">=1.28.0 <2.0.0":
        raise SystemExit(f"{EXPECTED_SRC} hostRange 变更：{manifest.get('hostRange')}")
    if HOST_RANGE != ">=1.31.0 <2.0.0":
        raise SystemExit(f"{DST_VERSION} hostRange 应为 >=1.31.0 <2.0.0：{HOST_RANGE}")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(f"冻结基线 {src.name}/{name} 哈希漂移：{actual} != {expected_hash}")

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_95_flows", "patch_v2_0_1_95_flows.py")
    views_module = _load_module("patch_v2_0_1_95_views", "patch_v2_0_1_95_views.py")
    flows_summary = flows_module.apply(flows)
    views_summary = views_module.apply(views)
    patch_manifest(manifest)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        dump(target, views, "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v95-") as tmp:
            candidate = Path(tmp)
            write_output(candidate)
            for name in ("manifest.json", "flows.json", "views.json"):
                if (dst / name).read_bytes() != (candidate / name).read_bytes():
                    raise SystemExit(f"{name} 与从 {src.name} 重算结果不一致")
        print(f"check ok: {dst} 可由 {src.name} 幂等复现")
    else:
        write_output(dst)
        print(f"built {dst}")

    for name in ("manifest.json", "flows.json", "views.json"):
        print(f"  {name} sha256={sha256(dst / name)} bytes={(dst / name).stat().st_size}")
    print(f"  flows summary: {flows_summary}")
    print(f"  views summary: {views_summary}")


if __name__ == "__main__":
    main()
