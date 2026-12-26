#!/usr/bin/env python3
"""从 0.1.63 派生 0.1.64：学分页「未安排」过期提示与一键全量同步（C-08）。

本切片同时改视图与流程，全部改动由
``tools/patch_v2_0_1_64_credit_stale.py`` 生成：

* ``views.json``：学分页 ``actions`` 追加三条既有全量同步动作的绑定、
  声明 ``sourceSync.fullSync``（与认证页同组同序），根 column 首位插入
  ``when creditStaleVisible`` 提示面板（一行文案 + 一个「同步」按钮）；
  其余页面不改；
* ``flows.json``：``refreshCredit`` 在首个 emit 之前插入计数/阈值/开关读取
  步骤与对应 emit，其他流程不改；
* ``manifest.json``：只改 ``version``、``description`` 与 ``features`` 末项，
  ``hostRange``、权限、``contributes`` 全部继承来源目录——本切片只用到
  1.0.0 起就有的 ``when`` / ``panel`` / ``row`` / ``styledText`` / ``button``
  与 ``filter_list`` / ``count_list`` / ``map_value`` / ``storage_read``。

依赖与防误写
------------
来源目录的 ``manifest.json`` 版本必须是 ``0.1.63``；``.62``/``.63`` 尚未落盘时
只能显式给出 ``--dst`` 指向版本目录以外的临时目录做链路预演，任何其他情况
（来源不是官方 ``0.1.63`` 而又没给 ``--dst``、``--dst`` 指向别的版本目录）都
直接报错，避免把一个阶段性产物写成正式版本目录。

幂等：重复执行生成相同字节；``--check`` 只在临时目录重算并逐文件比较。
不访问网络、不读 ``captures``、不签名、不写 ``catalog.json``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_64.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_64.py \
        --from build/rehearsal/0.1.63 --dst build/rehearsal/0.1.64
    python third_party/swust_plugins_repo/tools/build_v2_0_1_64.py --check
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
EXPECTED_SRC = "0.1.63"
DST_VERSION = "0.1.64"
DESCRIPTION = (
    "0.1.64：学分页「未安排」过期提示切片；计划内未安排超过 30 门时显示一条"
    "完整提示与「同步」按钮，直接触发既有 fullSync 数据源组，其余流程与视图沿用 0.1.63。"
)
FEATURE_LAST = (
    "学分页未安排>30 门提示与一键全量同步（复用 fullSync 组）；"
    "加权平均分空值「--」；UA 按登录轮换"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_64_credit_stale",
        TOOLS / "patch_v2_0_1_64_credit_stale.py",
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_64_credit_stale.py")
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
    if len(DESCRIPTION) > 200:
        raise SystemExit(f"description 超过 200 字（{len(DESCRIPTION)}）")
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
        raise SystemExit(f"缺少基线目录 {src}；0.1.63 落盘后再派生本切片")
    canonical_src = (VERSIONS / EXPECTED_SRC).resolve()
    canonical_dst = (VERSIONS / DST_VERSION).resolve()
    if args.dst is None and src.resolve() != canonical_src:
        raise SystemExit(
            f"来源不是官方 {EXPECTED_SRC} 目录，必须用 --dst 指定版本目录以外的临时目录，"
            f"避免误产出 {DST_VERSION}"
        )
    dst = Path(args.dst).resolve() if args.dst else canonical_dst
    if dst == canonical_dst and src.resolve() != canonical_src:
        raise SystemExit(f"只有官方 {EXPECTED_SRC} 目录才能写入正式 {DST_VERSION} 目录")
    if dst.parent == VERSIONS.resolve() and dst != canonical_dst:
        raise SystemExit(f"--dst 不能指向其他版本目录：{dst}")

    source_manifest = load(src, "manifest.json")
    source_version = source_manifest.get("version")
    if source_version != EXPECTED_SRC:
        raise SystemExit(
            f"来源目录版本应为 {EXPECTED_SRC}，实际 {source_version}"
        )
    if re.fullmatch(r"\d+\.\d+\.\d+", args.source) and source_version != args.source:
        raise SystemExit(f"来源目录版本应为 {args.source}，实际 {source_version}")
    source_host_range = source_manifest.get("hostRange")

    manifest = source_manifest
    patch_manifest(manifest, source_version)
    if manifest.get("hostRange") != source_host_range:
        raise SystemExit("hostRange 应继承来源目录")

    views = load(src, "views.json")
    flows = load(src, "flows.json")
    patch_module = _load_patch_module()
    summary = patch_module.apply(views, flows)
    if summary["added_tip"] or summary["steps_inserted"]:
        if summary["added_tip"] != (summary["steps_inserted"] > 0):
            raise SystemExit("视图与流程补丁状态不一致")

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        (target / "views.json").write_text(
            patch_module.dump_json(views), encoding="utf-8", newline="\n"
        )
        (target / "flows.json").write_text(
            patch_module.dump_json(flows), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v64-") as tmp:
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
    print(
        "  学分页：新增动作 {actions} 个 / 数据源组 {entries} 项（新增 {group}）/ "
        "提示节点新增 {tip} / refreshCredit 步骤新增 {steps}（emit {emits}、"
        "storage_read {reads}）".format(
            actions=summary["added_actions"],
            entries=summary["entries"],
            group=summary["added_group"],
            tip=summary["added_tip"],
            steps=summary["steps_inserted"],
            emits=summary["emits"],
            reads=summary["reads"],
        )
    )


if __name__ == "__main__":
    main()
