#!/usr/bin/env python3
"""从 0.1.54 派生 0.1.55：只换版本与 UI 补丁，后端 flows 原样链接 0.1.54。

- ``flows.json`` 逐字节复制 ``0.1.54``（本版不做后端改动）；
- ``views.json`` 默认取 ``0.1.54``，并交给
  ``tools/patch_v2_0_1_55_views.py``（--views-patch 默认值）；
  补丁不存在时直接复制来源视图；
- 两个 ``.py`` 补丁/验证文件由 UI 侧维护，本脚本不改它们。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_55.py
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
DEFAULT_SRC = "0.1.54"
DEFAULT_VIEWS_SRC = "0.1.54"
DST_VERSION = "0.1.55"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_55_views.py"
)


def resolve_tool(value: str) -> Path:
    candidate = Path(value).expanduser()
    if candidate.is_absolute():
        return candidate
    for base in (REPO.parent.parent, REPO, TOOLS, Path.cwd()):
        resolved = base / candidate
        if resolved.is_file():
            return resolved
    return TOOLS / candidate.name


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
    document["hostRange"] = ">=1.6.0 <2.0.0"
    document["description"] = (
        "0.1.55：成绩明细标题计数改为跟随筛选后的可见列表，UI 侧按 0.1.55 视图补丁更新；"
        "后端 flows 与 0.1.54 一致。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "成绩明细标题计数"
    if merged not in features:
        if len(features) >= 20:
            features[-1] = f"{features[-1]}；{merged}"
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    document["features"] = features


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-from",
        default=DEFAULT_VIEWS_SRC,
        help="视图来源版本（默认 0.1.54）",
    )
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="UI 视图补丁脚本（--target <0.1.55 目录>）；不存在时直接复制视图来源",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_dir(args.source)
    views_src = resolve_dir(args.views_from)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少流基线目录 {src}（0.1.54 尚未生成？）")
    if not views_src.is_dir():
        raise SystemExit(f"缺少视图来源目录 {views_src}")
    base_flows = load(src, "flows.json")
    if "gradeInsights" not in base_flows.get("flows", {}):
        raise SystemExit("基线不是 0.1.54：缺少 gradeInsights")

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    views = load(views_src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")

    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        print(
            "note: 未找到视图补丁脚本，"
            f"views.json 复制 {args.views_from}（等待 UI 侧补丁后重跑）"
        )
    else:
        subprocess.run(
            [sys.executable, str(patch_path), "--target", str(dst)],
            check=True,
        )
        print(f"applied views patch {patch_path.name} on {dst.name}")
    print(f"wrote {dst} (flows from {args.source}, views from {args.views_from})")


if __name__ == "__main__":
    main()
