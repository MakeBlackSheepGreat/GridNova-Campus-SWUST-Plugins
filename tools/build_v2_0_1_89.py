#!/usr/bin/env python3
"""Build 0.1.89 from frozen 0.1.88 (S-02 JSON 提取缺失回退切片).

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_89.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_89.py --check

`extract.optional` 对 `format: json` 开放需要宿主协议 1.24.0（已落盘
`lib/plugins/runtime/host_version.dart`），因此 `.89` 的 `hostRange` 下限从
`.88` 的 `>=1.23.0` 抬到 `>=1.24.0`：1.23.0 宿主会在解析期以 `FLOW_INVALID`
拒绝这四个可选提取，必须靠安装期门禁挡住。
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
EXPECTED_SRC = "0.1.88"
DST_VERSION = "0.1.89"
HOST_RANGE = ">=1.24.0 <2.0.0"
DESCRIPTION = (
    "0.1.89：继承 0.1.88 全部累计能力，jwglxt 站点识别的四个证据提取改为可选提取，"
    "探测结果缺字段时回退中性缺省并输出离线/未命中结论，不再整段以提取失败中断。"
)
FEATURE_LAST = "jwglxt 站点识别 JSON 提取缺失回退（extract.optional，1.24.0）"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "0cc3f3108e766d485235639cb209f0d6adb8f2b518a3f5754da72a188f0e2cc6",
    "flows.json": "8b8d7468d60d0121019d3d06a9c11a3da8592f65021b7327047bd7c61bf5f255",
    "views.json": "2eaf7681e9f3074a506f42971c53ed6e733d04e2660a2548a132fb82d9c66587",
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
    # 基线 `.88` 的 hostRange 固定为 `>=1.23.0 <2.0.0`；这里内联字面量而不是
    # 另设 HOST_RANGE 常量，避免链验证脚本把第一个 `HOST_RANGE = "..."` 误当成
    # 本版本的生成下限。
    if manifest.get("hostRange") != ">=1.23.0 <2.0.0":
        raise SystemExit(
            f"{EXPECTED_SRC} hostRange 变更：{manifest.get('hostRange')}"
        )
    if HOST_RANGE != ">=1.24.0 <2.0.0":
        raise SystemExit(f"{DST_VERSION} hostRange 应为 >=1.24.0 <2.0.0：{HOST_RANGE}")
    if not EXPECTED_SRC_SHA256:
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(f"冻结基线 {src.name}/{name} 哈希漂移：{actual} != {expected_hash}")
    patch_manifest(manifest)

    views = load(src, "views.json")
    flows = load(src, "flows.json")
    flows_module = _load_module("patch_v2_0_1_89_flows", "patch_v2_0_1_89_flows.py")
    flows_summary = flows_module.apply(flows)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, views, "views.json")
        dump(target, flows, "flows.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v89-") as tmp:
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
    print(
        f"  views byte-identical to {src.name}: "
        f"{sha256(src / 'views.json') == sha256(dst / 'views.json')}"
    )


if __name__ == "__main__":
    main()
