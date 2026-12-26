#!/usr/bin/env python3
"""从 0.1.55 派生 0.1.56：考试卡片补 muted 语义色字段（E-24/E-33）。

- ``flows.json`` 复制 ``0.1.55``，只给 ``refreshAcademics`` 的四个考试重映射步骤
  追加两个行字段（29 → 31，仍低于 32 上限）：
  * ``titleTone56``：``phase == "finished"`` → ``"muted"``，否则 ``"onSurface"``；
  * ``dateTone56``：``phase == "finished"`` → ``"muted"``，否则 ``"accent"``；
- ``views.json`` 默认取 ``0.1.55``，并交给
  ``tools/patch_v2_0_1_56_views.py``（UI 侧维护，本脚本不改它）；
- ``tools/verify_v2_0_1_56_exams_api.dart`` 为独立 API validator。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_56.py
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
DEFAULT_SRC = "0.1.55"
DEFAULT_VIEWS_SRC = "0.1.55"
DST_VERSION = "0.1.56"
DEFAULT_VIEWS_PATCH = (
    "third_party/swust_plugins_repo/tools/patch_v2_0_1_56_views.py"
)
EXAM_STEP_IDS = (
    "examBadge52Ongoing",
    "examBadge52Upcoming",
    "examBadge52Pending",
    "examBadge52Finished",
)
MUTED_TONES = {
    "titleTone56": {"path": "phase", "map": {"finished": "muted"}, "default": "onSurface"},
    "dateTone56": {"path": "phase", "map": {"finished": "muted"}, "default": "accent"},
}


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
        "0.1.56：考试卡片补 titleTone56/dateTone56，已结束标题与日期块可按 muted "
        "渲染；其余数据与 0.1.55 一致。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = "考试紧凑卡与 muted 色"
    if merged not in features:
        if len(features) >= 20:
            # 宿主 manifest 要求每项 feature 为 1..80 字；0.1.55 第 20 项
            # 已累计到 103 字，这里收敛为短清单再拼上本批特性。
            summary = "成绩筛选/洞察/明细计数、考试卡紧凑行与 muted 高亮"
            features[-1] = f"{summary}；{merged}" if merged not in summary else summary
        else:
            features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    if any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 存在超过 80 字的条目")
    document["features"] = features


def patch_exam_rows(flows: dict) -> None:
    steps = flows["flows"]["refreshAcademics"]["steps"]
    patched = 0
    for step in steps:
        if step.get("id") not in EXAM_STEP_IDS:
            continue
        fields = step.get("fields")
        if not isinstance(fields, dict):
            raise SystemExit(f"{step['id']} 缺少 fields")
        if "titleTone56" in fields or "dateTone56" in fields:
            raise SystemExit("基线已包含 0.1.56 语义色字段")
        if len(fields) + len(MUTED_TONES) > 32:
            raise SystemExit(f"{step['id']} 字段超过 32 项（{len(fields)}）")
        for name, spec in MUTED_TONES.items():
            fields[name] = {
                "value": "{{phase}}",
                "type": "string",
                "map": dict(spec["map"]),
                "default": spec["default"],
            }
        patched += 1
    if patched != len(EXAM_STEP_IDS):
        raise SystemExit(f"考试重映射步骤数量异常：{patched}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--views-from", default=DEFAULT_VIEWS_SRC)
    parser.add_argument(
        "--views-patch",
        default=DEFAULT_VIEWS_PATCH,
        help="UI 视图补丁脚本（--target <0.1.56 目录>）；不存在时直接复制视图来源",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_dir(args.source)
    views_src = resolve_dir(args.views_from)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少流基线目录 {src}（0.1.55 尚未生成？）")
    if not views_src.is_dir():
        raise SystemExit(f"缺少视图来源目录 {views_src}")

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    patch_exam_rows(flows)
    views = load(views_src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")

    patch_path = resolve_tool(args.views_patch)
    if not patch_path.is_file():
        print(
            "note: 未找到视图补丁脚本，"
            f"views.json 复制 {args.views_from}（等待 UI 补丁后重跑）"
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
