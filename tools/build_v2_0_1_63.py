#!/usr/bin/env python3
"""从 0.1.62 派生 0.1.63：插件请求 UA 池与按轮轮换（v5.1.1 A-40/A-41/A-42）。

本切片只改流程侧请求头与轮换状态，视图完全继承来源目录：

* ``views.json``：从来源目录逐字节复制，生成后比对摘要，确保「视图零改动」；
* ``flows.json``：从来源复制后交给 ``tools/patch_v2_0_1_63_user_agent.py``：
  26 处 ``User-Agent`` 头改为 ``{{uaMobile}}`` / ``{{uaDesktop}}``，用到 UA 的
  流程首步插入对应的 ``storage_read``（缺省值仍是 0.1.62 的两条字面量），
  ``loginWithSms`` 末尾追加确定性的索引推进与落盘步骤；
* ``manifest.json``：只改 ``version``、``description`` 与 ``features`` 末项，
  ``hostRange``、权限、``contributes`` 全部继承来源目录（只用到 0.1.62 已经
  支持的 ``request.headers`` 模板、``storage_read``/``storage_write``/``map_value``，
  不新增宿主能力下限）。

依赖：``0.1.62`` 是成绩统计口径切片，本切片在它落盘后派生，避免丢失那个
修改。只有在官方 ``0.1.62`` 目录上派生时才允许直接写版本目录；任何临时
来源都必须显式给出 ``--dst``（只用于预演与验证），防止误写版本目录。

幂等：重复执行生成相同字节；``--check`` 不写目标目录，只在临时目录重算并
逐文件比较。不访问网络、不读 ``captures``、不签名、不写 ``catalog.json``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_63.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_63.py \
        --from 0.1.60 --dst <临时目录>          # 预演，不产出版本目录
    python third_party/swust_plugins_repo/tools/build_v2_0_1_63.py --check
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
TOOLS = REPO / "tools"
EXPECTED_SRC = "0.1.62"
DST_VERSION = "0.1.63"
DESCRIPTION = (
    "0.1.63：请求 UA 池切片；移动端 13 条、桌面端 11 条按登录轮换并整轮复用"
    "（v5.1.1 A-40~A-42），流程与视图其余部分沿用 0.1.62。"
)
FEATURE_LAST = (
    "成绩搜索/筛选/洞察/明细计数、加权平均分空值「--」；"
    "请求 UA 移动端 13/桌面端 11 条按登录轮换复用"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_63_user_agent", TOOLS / "patch_v2_0_1_63_user_agent.py"
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_63_user_agent.py")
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
        raise SystemExit(f"缺少基线目录 {src}；0.1.62 落盘后再派生本切片")
    canonical_src = (VERSIONS / EXPECTED_SRC).resolve()
    if args.dst is None and src.resolve() != canonical_src:
        raise SystemExit(
            f"来源不是官方 {EXPECTED_SRC} 目录，必须用 --dst 指定临时目录，"
            f"避免误产出 {DST_VERSION}"
        )
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION

    source_manifest = load(src, "manifest.json")
    source_version = source_manifest.get("version")
    if source_version == DST_VERSION:
        raise SystemExit("来源目录已是 0.1.63，拒绝自我派生")
    if re.fullmatch(r"\d+\.\d+\.\d+", args.source) and source_version != args.source:
        raise SystemExit(f"来源目录版本应为 {args.source}，实际 {source_version}")
    source_host_range = source_manifest.get("hostRange")

    manifest = source_manifest
    patch_manifest(manifest, source_version)
    if manifest.get("hostRange") != source_host_range:
        raise SystemExit("hostRange 应继承来源目录")

    flows = load(src, "flows.json")
    patch_module = _load_patch_module()
    summary = patch_module.apply(flows)
    if summary["rewritten_headers"] not in (0, len(patch_module.UA_SLOTS)):
        raise SystemExit(f"UA 头改写数量异常：{summary['rewritten_headers']}")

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
        with tempfile.TemporaryDirectory(prefix="gridnova-v63-") as tmp:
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
    print(
        "  UA 头 {headers} 处 / 读取步骤 {reads} 个 / 轮换步骤 {roll} 个 / 流程 {flows} 个".format(
            headers=len(patch_module.UA_SLOTS),
            reads=summary["inserted_reads"],
            roll=summary["roll_steps_inserted"],
            flows=len(summary["flows"]),
        )
    )


if __name__ == "__main__":
    main()
