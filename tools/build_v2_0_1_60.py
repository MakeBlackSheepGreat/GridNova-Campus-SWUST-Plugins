#!/usr/bin/env python3
"""从 0.1.59 派生 0.1.60：G-42 成绩搜索框外观切片（协议 1.8.0）。

本切片只做视图侧外观对齐，不改任何流程语义：

* ``flows.json``：从 ``0.1.59`` 逐字节复制，生成后再次比对摘要，确保
  「flow 仅继承 .59、无改动」；
* ``views.json``：从 ``0.1.59`` 逐字节复制后交给
  ``tools/patch_v2_0_1_60_views.py``，只给三个成绩搜索集合节点追加
  ``searchHeight: 34`` 与 ``searchRadius: 9``；其余节点、键顺序与缩进不变；
* ``manifest.json``：``version`` 升 ``0.1.60``、``hostRange`` 升
  ``>=1.8.0 <2.0.0``（消费 1.8.0 的 ``collection.searchHeight`` /
  ``searchRadius``），``description`` 与 ``features`` 末项按切片更新，
  ``features`` 仍限 20 项、每项不超过 80 字。

协议依据（宿主 1.8.0，``lib/plugins/runtime/declarative_views_v2.dart``）：
``searchHeight`` 取值 0..80、缺省 38；``searchRadius`` 取值 0..24、缺省 10。
创新实践班与新版教务页的搜索集合不声明这两个键，仍渲染 38 高 / 10 圆角，
因此不存在全量密度变化。

派生与幂等：

* 输入固定为 ``0.1.59``；重复执行生成相同 ``manifest.json`` / ``flows.json`` /
  ``views.json`` 字节；
* ``--check`` 不写目标目录，只在临时目录重算并逐文件比较；
* 不访问网络、不读 ``captures``、不签名、不写 ``catalog.json``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_60.py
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
DEFAULT_SRC = "0.1.59"
DST_VERSION = "0.1.60"
SOURCE_HOST_RANGE = ">=1.7.0 <2.0.0"
TARGET_HOST_RANGE = ">=1.8.0 <2.0.0"
DESCRIPTION = (
    "0.1.60：成绩搜索框切片；成绩页三个搜索集合声明 searchHeight 34 / "
    "searchRadius 9（协议 1.8.0），其余流程与视图沿用 0.1.59。"
)
FEATURE_LAST = (
    "成绩筛选/洞察/明细计数、考试卡紧凑行、成绩行标签；范围/默认原序实时链路；"
    "搜索 trim+大小写不敏感；搜索框 34 高/9 圆角"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_60_views", TOOLS / "patch_v2_0_1_60_views.py"
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_60_views.py")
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
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写目标目录，只在临时目录重算并逐文件比较",
    )
    args = parser.parse_args()

    src = resolve_dir(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")

    source_manifest = load(src, "manifest.json")
    if source_manifest.get("version") != DEFAULT_SRC:
        raise SystemExit(
            f"基线版本应为 {DEFAULT_SRC}，实际 {source_manifest.get('version')}"
        )
    if source_manifest.get("hostRange") != SOURCE_HOST_RANGE:
        raise SystemExit(
            f"基线 hostRange 应为 {SOURCE_HOST_RANGE}，"
            f"实际 {source_manifest.get('hostRange')}"
        )

    manifest = source_manifest
    patch_manifest(manifest)

    views_document = load(src, "views.json")
    patch_module = _load_patch_module()
    patched_paths = patch_module.apply(views_document)
    if len(patched_paths) != patch_module.EXPECTED_TARGETS:
        raise SystemExit(f"成绩搜索节点数量异常：{len(patched_paths)}")
    if patch_module.count_declared(views_document) != patch_module.EXPECTED_TARGETS:
        raise SystemExit("补丁后声明搜索视觉字段的集合数量不为 3")

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        shutil.copyfile(src / "flows.json", target / "flows.json")
        if sha256(src / "flows.json") != sha256(target / "flows.json"):
            raise SystemExit("flows.json 复制后摘要不一致")
        (target / "views.json").write_text(
            patch_module.dump_views(views_document),
            encoding="utf-8",
            newline="\n",
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v60-") as tmp:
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
    print(f"  patched: {len(patched_paths)} 个成绩搜索节点")


if __name__ == "__main__":
    main()
