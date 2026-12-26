#!/usr/bin/env python3
"""从 0.1.65 派生 0.1.66：主题 role 统一与成绩统计卡 v5.1.1 布局对齐。

只改 ``views.json`` 与 ``manifest.json`` 的版本/描述/features 末项；
``flows.json`` 从来源目录逐字节复制（保留 0.1.65 登录服务端错误文案修复）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_66.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_66.py --check
    python third_party/swust_plugins_repo/tools/build_v2_0_1_66.py \
        --from build/tmp/0.1.65 --dst build/tmp/0.1.66
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import shutil
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
EXPECTED_SRC = "0.1.65"
DST_VERSION = "0.1.66"
DESCRIPTION = (
    "0.1.66：统一全页 surface 背景与 hero 主题角色配色；成绩统计卡按 v5.1.1 重排为"
    "标题行内嵌学期选择、左侧绩点与满绩同行、右侧必修绩点与加权均分两行、学分进度通栏，"
    "筛选控件单行且数值标签不折行。"
)
FEATURE_LAST = (
    "成绩统计卡对齐 v5.1.1（左 GPA/5.0、右必修绩点与加权两行、学分通栏），"
    "主题 surface/hero 角色统一、筛选单行"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_66_views",
        TOOLS / "patch_v2_0_1_66_views.py",
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_66_views.py")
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
    if not document.get("hostRange"):
        raise SystemExit("来源 manifest 缺少 hostRange")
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
    source_host_range = manifest.get("hostRange")
    patch_manifest(manifest, source_version)
    if manifest.get("hostRange") != source_host_range or manifest["hostRange"] != ">=1.9.0 <2.0.0":
        raise SystemExit("hostRange 应继承 0.1.65（>=1.9.0 <2.0.0）")

    patch_module = _load_patch_module()
    views = load(src, "views.json")
    summary = patch_module.apply(views)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        shutil.copyfile(src / "flows.json", target / "flows.json")
        if sha256(src / "flows.json") != sha256(target / "flows.json"):
            raise SystemExit("flows.json 复制后摘要不一致")
        (target / "views.json").write_text(
            patch_module.dump_views(views), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v66-") as tmp:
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
    print(f"  patch summary: {summary}")


if __name__ == "__main__":
    main()
