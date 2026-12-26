#!/usr/bin/env python3
"""从 0.1.67 派生 0.1.68：考试分段页标题、E-13 / E-31 / E-32 修复与 GPA 固定字号。

用法:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_68.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_68.py --check
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
EXPECTED_SRC = "0.1.67"
DST_VERSION = "0.1.68"
HOST_RANGE = ">=1.12.0 <2.0.0"
DESCRIPTION = (
    "0.1.68：考试分段补考试页标题，最近卡课程名 17px 且信息单行省略（E-13），"
    "考试行改日期块+信息列行布局并保留地点图标单行省略（E-31），"
    "待确认/已结束无空角标（E-32）；GPA 主行关闭系统字号缩放（协议 1.12.0）。"
)
FEATURE_LAST = "考试页标题、E-13 17px、E-31 行布局、E-32 无空角标与 GPA 固定字号"


def _load_module(name: str, filename: str):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, TOOLS / filename)
    if spec is None or spec.loader is None:
        raise SystemExit(f"无法加载 {filename}")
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


def patch_manifest(document: dict, source_version: str) -> None:
    if source_version == DST_VERSION:
        raise SystemExit("来源版本不能与目标版本相同")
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

    manifest = load(src, "manifest.json")
    source_version = manifest.get("version")
    if source_version != EXPECTED_SRC:
        raise SystemExit(f"来源目录版本应为 {EXPECTED_SRC}，实际 {source_version}")
    patch_manifest(manifest, source_version)

    views_module = _load_module("patch_v2_0_1_68_views", "patch_v2_0_1_68_views.py")
    flows_module = _load_module("patch_v2_0_1_68_flows", "patch_v2_0_1_68_flows.py")
    views = load(src, "views.json")
    flows = load(src, "flows.json")
    views_summary = views_module.apply(views)
    flows_summary = flows_module.apply(flows)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        (target / "flows.json").write_text(
            flows_module.dump_flows(flows), encoding="utf-8", newline="\n"
        )
        (target / "views.json").write_text(
            views_module.dump_views(views), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v68-") as tmp:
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
    print(f"  views summary: {views_summary}")
    print(f"  flows summary: {flows_summary}")


if __name__ == "__main__":
    main()
