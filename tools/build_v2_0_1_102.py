#!/usr/bin/env python3
"""Build 0.1.102 from frozen 0.1.101（表单反馈与列表细节对齐）。

本轮只动插件侧可声明的部分，不引入任何新宿主能力：\`hostRange\` 与 0.1.101
一致（>=1.34.0 <2.0.0）。

- A-24：\`loginWithSms\` 成功路径补 \`emit message=登录成功\`，宿主
  \`_successMessage\` 在 sheet 关闭后用它在 SnackBar 展示，替代现在的通用兜底
  「操作已完成」；失败文案沿用 A-35 已对齐的判定原文；
- G-19：成绩分析折叠卡声明 \`radius: 16\`（宿主 1.34.0 的 \`collapsible.radius\`）；
- C-11：通识选修卡图标随 \`generalAllSatisfied\` 切换、右侧「已得 / 要求」满足时
  success 着色。

A-20 / A-23 / E-08 与 G-05 的判定见本轮报告：A-20 的「动态码字段与获取按钮同排」
和 A-23 的「提交中进度条」需要宿主 \`formSheet\` 新能力，E-08 需要分段级下拉动作，
G-05 已在 0.1.101 的 E-09 补丁里一并落地（16/8/16 + bottomNavPadding）。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_102.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_102.py --check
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
EXPECTED_SRC = "0.1.101"
DST_VERSION = "0.1.102"
HOST_RANGE = ">=1.34.0 <2.0.0"
SRC_HOST_RANGE = ">=1.34.0 <2.0.0"
DESCRIPTION = (
    "0.1.102：继承 0.1.101，按 5.1.1 基准补表单反馈与列表细节——登录成功输出"
    "「登录成功」由宿主 SnackBar 展示（A-24），成绩分析折叠卡圆角 16（G-19），"
    "通识选修卡图标随全部满足切换、右侧合计满足时 success 着色（C-11）。"
    "A-20/A-23/E-08 需宿主新能力，见报告。"
)
FEATURE_LAST = "登录成功文案、成绩分析卡圆角与通识选修卡状态色按基准对齐"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "3a29689346145dc60a98a6c270fbc6ed0bde700508b7f2d6ea56d216d18b8aae",
    "flows.json": "87fa31bfbe8c66fca980c811bb09feaa38cedbb1de2896fa07344bee66278c30",
    "views.json": "2c49e2c3e5c0c7100d30c379e4d247c19c1a12445e5b2f9948745ed244b71736",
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
        raise SystemExit("features 已包含 0.1.102 条目，拒绝重复补丁")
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
    flows_module = _load_module("patch_v2_0_1_102_flows", "patch_v2_0_1_102_flows.py")
    views_module = _load_module("patch_v2_0_1_102_views", "patch_v2_0_1_102_views.py")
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
        with tempfile.TemporaryDirectory(prefix="gridnova-v102-") as tmp:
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
