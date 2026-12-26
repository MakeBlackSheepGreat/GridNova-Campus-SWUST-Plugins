#!/usr/bin/env python3
"""从 0.1.60 派生 0.1.61：全页宿主主题一致性与空间密度切片（协议 1.9.0）。"""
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
DEFAULT_SRC = "0.1.60"
DST_VERSION = "0.1.61"
SOURCE_HOST_RANGE = ">=1.8.0 <2.0.0"
TARGET_HOST_RANGE = ">=1.9.0 <2.0.0"
DESCRIPTION = (
    "0.1.61：全页主题一致性与空间密度切片；全部页面 background=surface，"
    "统计/学分 hero 卡与强调色改用协议 1.9.0 hero（随宿主 preset/custom seed 与深浅色），"
    "保留统计卡内嵌学期选择器，认证页校园网与错误提示降噪、卡片与圆角间距统一。"
)
FEATURE_LAST = (
    "全页 surface 主题背景与 hero 主题色统计卡（1.9.0）；学期选择内嵌统计卡；"
    "数据源提示降噪与卡片圆角间距统一"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_61_views", TOOLS / "patch_v2_0_1_61_views.py"
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_61_views.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def resolve_dir(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = TARGET_HOST_RANGE
    document["description"] = DESCRIPTION
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    if any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 存在超过 80 字的条目")
    document["features"] = features


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    src = resolve_dir(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")

    manifest = load(src, "manifest.json")
    if manifest.get("version") != DEFAULT_SRC:
        raise SystemExit(f"基线版本应为 {DEFAULT_SRC}，实际 {manifest.get('version')}")
    if manifest.get("hostRange") != SOURCE_HOST_RANGE:
        raise SystemExit(f"基线 hostRange 应为 {SOURCE_HOST_RANGE}，实际 {manifest.get('hostRange')}")
    patch_manifest(manifest)

    views_document = load(src, "views.json")
    patch_module = _load_patch_module()
    patched_paths = patch_module.apply(views_document)
    if not patched_paths:
        raise SystemExit("视图补丁未产生任何改动")

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        shutil.copyfile(src / "flows.json", target / "flows.json")
        if sha256(src / "flows.json") != sha256(target / "flows.json"):
            raise SystemExit("flows.json 复制后摘要不一致")
        (target / "views.json").write_text(
            patch_module.dump_views(views_document), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v61-") as tmp:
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
    print(f"  patched groups: {len(patched_paths)}")


if __name__ == "__main__":
    main()
