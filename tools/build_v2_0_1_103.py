#!/usr/bin/env python3
"""Build 0.1.103 from frozen 0.1.102（保存失败文案、过期提示同步与方案 PDF 校验）。

本轮用到宿主 1.36.0 的 manage.failureText，因此 hostRange 下限抬到 1.36.0；
除该字段外不引入任何新宿主能力（其余各项只用已有的 assert / filter_list /
match_records / count_list / append_list 与既有视图节点）。

- H-26：综合页管理弹窗声明 failureText「综合页设置保存失败，请重试」（宿主 1.36.0
  的 manage.failureText），0.1.101 那条「写后回读 + 断言文案」的制品断言保留作双保险；
- C-08：学分页「未安排」过期提示条补「同步」按钮（指向既有 sourceSync.fullSync 组，
  忙碌态绑 syncBusy，结果提示沿用组结束时的宿主 SnackBar）；
- C-35：已缓存方案且 planIssueText 非空时，正文最上方显示方案 issue 提示；
- C-47：培养方案 PDF 文本校验补专业名命中、年级不符、含其他专业三条判定；
- E-28 / G-04：判定见本轮报告（边框透明度与下拉总开关都在宿主侧，插件不绕过）。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_103.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_103.py --check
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
EXPECTED_SRC = "0.1.102"
DST_VERSION = "0.1.103"
HOST_RANGE = ">=1.36.0 <2.0.0"
SRC_HOST_RANGE = ">=1.34.0 <2.0.0"
DESCRIPTION = (
    "0.1.103：继承 0.1.102，按 5.1.1 基准补四处——综合页管理弹窗保存失败由宿主逐字展示"
    "「综合页设置保存失败，请重试」（H-26），学分页过期提示补「同步」按钮与忙碌态"
    "（C-08），已缓存方案且有 issue 时显示提示（C-35），培养方案 PDF 文本校验补专业名、"
    "年级与其他专业判定（C-47）。E-28/G-04 需宿主能力，见报告。"
)
FEATURE_LAST = "综合页保存失败文案、学分页过期提示「同步」与方案 PDF 校验按基准对齐"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "fecaed39474d1d19f893ac2eea7d8b4c337d2c96611d87d584bfa880288e538f",
    "flows.json": "2fb647ee94f287ce8a5200ba7417d11d1fa7bde33911f7ba0c5a1d703b1a6c34",
    "views.json": "51fe5caa993a6302bebda889f6363794cbc3862bd6f77ddec1c6f745b9808430",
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
        raise SystemExit("features 已包含 0.1.103 条目，拒绝重复补丁")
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
        raise SystemExit(DST_VERSION + " 本轮需要抬 hostRange 下限到 1.36.0")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_103_flows", "patch_v2_0_1_103_flows.py")
    views_module = _load_module("patch_v2_0_1_103_views", "patch_v2_0_1_103_views.py")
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
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v103-") as tmp:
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
