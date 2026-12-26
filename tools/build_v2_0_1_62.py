#!/usr/bin/env python3
"""从 0.1.61 派生 0.1.62：成绩统计空值口径切片（v5.1.1 G-14 等）。

本切片只做流程侧数据口径，视图完全继承来源目录：

* ``views.json``：从来源目录逐字节复制，生成后比对摘要，确保「视图零改动」；
* ``flows.json``：从来源复制后交给 ``tools/patch_v2_0_1_62_flows.py``，
  在 ``refreshAcademics`` 与 ``setGradeSemester`` 的 ``grade_stats`` 之后插入
  ``w62WeightedText`` 文本归一化步骤，让 ``statsWeightedText`` 在
  ``weightedAverage <= 0`` 时输出 ``--``（其余值原样透传），并把两个流程的
  同名 ``emit`` 指向归一化结果（视图绑定名不变）；
* ``manifest.json``：只改 ``version``、``description`` 与 ``features`` 末项，
  ``hostRange``、权限、``contributes`` 全部继承来源目录。

依赖：``0.1.61`` 是视图改版产物，本切片必须在它落盘后从它派生，否则 ``.62``
会丢失改版视图。因此在来源不是 ``0.1.61`` 时必须显式给出 ``--dst``（只用于
临时目录预演与验证），避免误写版本目录。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_62.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_62.py \
        --from 0.1.60 --dst <临时目录>          # 预演，不产出版本目录
    python third_party/swust_plugins_repo/tools/build_v2_0_1_62.py --check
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
EXPECTED_SRC = "0.1.61"
DST_VERSION = "0.1.62"
DESCRIPTION = (
    "0.1.62：成绩统计空值口径切片；加权平均分为 0 时输出「--」，"
    "其余流程与视图沿用 0.1.61。"
)
FEATURE_LAST = (
    "成绩筛选/洞察/明细计数、考试卡紧凑行、成绩行标签；搜索 trim+大小写不敏感；"
    "搜索框 34 高/9 圆角；加权平均分空值「--」"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_62_flows", TOOLS / "patch_v2_0_1_62_flows.py"
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_62_flows.py")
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


def patch_manifest(document: dict, source_version: str) -> None:
    document["version"] = DST_VERSION
    if not document.get("hostRange"):
        raise SystemExit("来源 manifest 缺少 hostRange")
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
    if source_version == DST_VERSION:
        raise SystemExit("来源版本不能与目标版本相同")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=EXPECTED_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写目标目录，只在临时目录重算并逐文件比较",
    )
    args = parser.parse_args()

    src = resolve_dir(args.source)
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}；0.1.61 落盘后再派生本切片")
    if args.dst is None and args.source != EXPECTED_SRC:
        raise SystemExit(
            f"来源不是 {EXPECTED_SRC}，必须用 --dst 指定临时目录，避免误产出 {DST_VERSION}"
        )
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION

    source_manifest = load(src, "manifest.json")
    source_version = source_manifest.get("version")
    if source_version != args.source:
        raise SystemExit(
            f"来源目录版本应为 {args.source}，实际 {source_version}"
        )

    manifest = source_manifest
    patch_manifest(manifest, source_version)

    flows = load(src, "flows.json")
    patch_module = _load_patch_module()
    patched = patch_module.apply(flows)
    if len(patched) != len(patch_module.TARGET_FLOWS):
        raise SystemExit(f"打补丁的流程数量异常：{len(patched)}")

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        shutil.copyfile(src / "views.json", target / "views.json")
        if sha256(src / "views.json") != sha256(target / "views.json"):
            raise SystemExit("views.json 复制后摘要不一致")
        (target / "flows.json").write_text(
            patch_module.dump_flows(flows), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v62-") as tmp:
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
        print(f"  {name} {sha256(dst / name)}")
    for item in patched:
        action = "inserted" if item["inserted"] else "reused"
        print(f"  {item['flow']}: {item['stats_step']} -> {item['emit_step']} ({action})")


if __name__ == "__main__":
    main()
