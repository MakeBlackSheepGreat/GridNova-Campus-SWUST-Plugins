#!/usr/bin/env python3
"""Build 0.1.101 from frozen 0.1.100（5.1.1 清尾：文案与样式细节对齐）。

本轮只对齐用户可见的文案与间距样式，不引入任何新宿主能力：`hostRange` 与
0.1.100 一致（>=1.34.0 <2.0.0），改动全部落在既有声明式能力之内——

- A-05：宿主 `_maskSessionIdentifier`/`_formatRelativeSessionTime` 补「校园账号」、
  「N 天前」与「尚未」，插件侧不另写一套相对时间；
- A-15：关于登录卡正文按 v5.1.1 基准原文替换；
- A-21：登录校验文案改「请输入正确的 11 位手机号」「请输入短信里的动态码」，
  动态码校验由「非空」收紧到「trim 后 >= 4 字」（基准 `trim().length < 4`）；
- E-09：考试列表底部内边距去掉多出的 8（底栏避让交给 bottomNav）；
- L-06：学期行图标色按当前学期 accent、其余 neutral（基准 textSecondary）；
- S-22：实验教务源卡显示 `detectAexpSite` 的三态识别结果（中性文案，基准原句待补）；
- H-26：`saveHub` 写完后回读校验，失败给「综合页设置保存失败，请重试」。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_101.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_101.py --check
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
EXPECTED_SRC = "0.1.100"
DST_VERSION = "0.1.101"
HOST_RANGE = ">=1.34.0 <2.0.0"
SRC_HOST_RANGE = ">=1.34.0 <2.0.0"
DESCRIPTION = (
    "0.1.101：继承 0.1.100，按 5.1.1 基准清尾文案与样式——会话脱敏补「校园账号」与"
    "「N 天前」，关于登录卡正文回基准原文，登录校验改「请输入正确的 11 位手机号」与"
    "「请输入短信里的动态码」，考试列表去掉多出的 8 底部内边距，学期行当前学期用 "
    "accent 图标，实验教务源卡显示站点识别三态，综合页保存失败给可读文案。"
)
FEATURE_LAST = "会话脱敏与相对时间、登录校验、考试内边距、学期行图标与实验教务站点识别按基准对齐"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "1c798653e6409d1b6e8105da17ad87c6dfa84f23d1528a3b807053a3d0b5d876",
    "flows.json": "dca02f8dbad8d4d2b587b825b87b3c5a6fc78e487db29207696528acb5775b58",
    "views.json": "04fc0f50826ef5a9d18479a5c2d6bf4ae2582cd8459f51f9b97b1529b8992f13",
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
    if any(item == FEATURE_LAST for item in features):
        raise SystemExit("features 已包含 0.1.101 条目，拒绝重复补丁")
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
    if manifest.get("hostRange") != SRC_HOST_RANGE:
        raise SystemExit(f"{EXPECTED_SRC} hostRange 变更：{manifest.get('hostRange')}")
    if HOST_RANGE != SRC_HOST_RANGE:
        raise SystemExit(f"{DST_VERSION} 本轮不改 hostRange：{HOST_RANGE} != {SRC_HOST_RANGE}")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(f"冻结基线 {src.name}/{name} 哈希漂移：{actual} != {expected_hash}")

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_101_flows", "patch_v2_0_1_101_flows.py")
    views_module = _load_module("patch_v2_0_1_101_views", "patch_v2_0_1_101_views.py")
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
        with tempfile.TemporaryDirectory(prefix="gridnova-v101-") as tmp:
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
