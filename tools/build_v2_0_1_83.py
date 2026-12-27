#!/usr/bin/env python3
"""Build 0.1.83 from read-only 0.1.81 (cumulative installable leaf).

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_83.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_83.py --check

0.1.81 already carries every branch slice except the CAS SMS/auth flow patch:
0.1.75 exam panel, 0.1.76 credit/plan, 0.1.77 calendar, 0.1.78 captcha state,
0.1.79 hub/innovation/auth UI, 0.1.80 fixed 90-minute review window and the
0.1.81 grade/theme work. This builder re-applies the 0.1.82 flow patch on top so
the published artifact no longer loses any branch when installed.

``views.json`` is copied byte-for-byte; only ``flows.json`` and the version
metadata change.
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
EXPECTED_SRC = "0.1.81"
DST_VERSION = "0.1.83"
HOST_RANGE = ">=1.19.0 <2.0.0"
DESCRIPTION = (
    "0.1.83：累计可安装版本，合并考试面板、学分与培养方案、校历、验证码恢复、"
    "综合与创新班、成绩页紧凑筛选与绩点口径、复习固定 90 分钟，并在同一叶子"
    "重放短信登录开关/bind 门禁与动态码原文回显。"
)
FEATURE_LAST = "累计叶子：短信登录开关/bind 与成绩页紧凑绩点对齐（协议 1.19.0）"


def _plugin_repo() -> Path:
    if (HERE / "plugins-v2" / "cn.swust.campus-v2").is_dir():
        return HERE
    for parent in HERE.parents:
        candidate = parent / "third_party" / "swust_plugins_repo"
        if (candidate / "plugins-v2" / "cn.swust.campus-v2").is_dir():
            return candidate
        if (parent / "plugins-v2" / "cn.swust.campus-v2").is_dir():
            return parent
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
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit(f"来源目录版本应为 {EXPECTED_SRC}，实际 {manifest.get('version')}")
    if manifest.get("hostRange") != HOST_RANGE:
        raise SystemExit(
            f"{EXPECTED_SRC} hostRange 变更为 {manifest.get('hostRange')}，"
            f"请先确认新协议下限再更新 HOST_RANGE（当前 {HOST_RANGE}）"
        )
    patch_manifest(manifest)

    views = load(src, "views.json")
    flows = load(src, "flows.json")
    flows_module = _load_module("patch_v2_0_1_82_flows", "patch_v2_0_1_82_flows.py")
    flows_summary = flows_module.apply(flows)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, views, "views.json")
        dump(target, flows, "flows.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v83-") as tmp:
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
    src_views = sha256(src / "views.json")
    dst_views = sha256(dst / "views.json")
    print(f"  views byte-identical to {src.name}: {src_views == dst_views}")


if __name__ == "__main__":
    main()
