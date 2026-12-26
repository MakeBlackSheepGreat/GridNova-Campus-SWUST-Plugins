#!/usr/bin/env python3
"""从 0.1.64 派生 0.1.65：登录服务端错误文案提取（v5.1.1 A-38）。

本切片只改流程侧：

* ``views.json``：从来源目录逐字节复制，生成后比对摘要，保证视图零改动；
* ``flows.json``：交给 ``tools/patch_v2_0_1_65_auth_error.py``，在
  ``loginWithSms`` 的 ``submitLogin`` 与 ``rejectLoginForm`` 之间插入
  ``parse_html_records`` / ``append_list`` / ``filter_list`` / ``set`` /
  ``extract`` / ``fallback_value`` 八步，按
  ``#msg`` → ``.alert-danger`` → 其余备用选择器的优先序取服务端错误文本；
  空响应、非 HTML、选择器不匹配时回退到明确通用错误；
* ``manifest.json``：只改 ``version``、``description`` 与 ``features`` 末项，
  ``hostRange``、权限、``contributes`` 全部继承来源目录。

依赖：``0.1.64`` 的 builder 已落盘但正式目录可能尚未生成。只有在官方
``0.1.64`` 目录上派生时才允许直接写正式 ``0.1.65`` 目录；临时来源必须显式
给出 ``--dst``，用于只读预演与验证，避免误写正式目录。

幂等：重复执行生成相同字节；``--check`` 只在临时目录重算并逐文件比较。
不访问网络、不读 ``captures``、不签名、不写 ``catalog.json``。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_65.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_65.py \
        --from build/rehearsal/a38_v65/0.1.64 \
        --dst build/rehearsal/a38_v65/0.1.65
    python third_party/swust_plugins_repo/tools/build_v2_0_1_65.py --check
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
EXPECTED_SRC = "0.1.64"
DST_VERSION = "0.1.65"
DESCRIPTION = (
    "0.1.65：登录服务端错误文案切片；短信登录失败时按固定选择器顺序读取"
    "统一身份认证返回的错误文本，空响应或非 HTML 回退到明确通用错误，"
    "其余流程与视图沿用 0.1.64。"
)
FEATURE_LAST = (
    "登录失败按 #msg→备用选择器读取服务端错误文本，空/非 HTML 回退通用错误；"
    "学分页未安排过期提示"
)


def _load_patch_module():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        "patch_v2_0_1_65_auth_error",
        TOOLS / "patch_v2_0_1_65_auth_error.py",
    )
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 patch_v2_0_1_65_auth_error.py")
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
        raise SystemExit(f"缺少基线目录 {src}；0.1.64 落盘后再派生本切片")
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
        raise SystemExit(f"来源目录版本应为 {EXPECTED_SRC}，实际 {source_version}")
    source_host_range = source_manifest.get("hostRange")

    manifest = source_manifest
    patch_manifest(manifest, source_version)
    if manifest.get("hostRange") != source_host_range:
        raise SystemExit("hostRange 应继承来源目录")

    flows = load(src, "flows.json")
    patch_module = _load_patch_module()
    summary = patch_module.apply(flows)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        shutil.copyfile(src / "views.json", target / "views.json")
        if sha256(src / "views.json") != sha256(target / "views.json"):
            raise SystemExit("views.json 复制后摘要不一致")
        (target / "flows.json").write_text(
            patch_module.dump_json(flows), encoding="utf-8", newline="\n"
        )

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v65-") as tmp:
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
        "  {flow}: {action} {count} 步 / {selectors} 个选择器 / 通用错误：{generic}".format(
            flow=summary["flow"],
            action="inserted" if summary["inserted"] else "reused",
            count=len(summary["steps"]),
            selectors=summary["selectors"],
            generic=summary["generic"],
        )
    )


if __name__ == "__main__":
    main()
