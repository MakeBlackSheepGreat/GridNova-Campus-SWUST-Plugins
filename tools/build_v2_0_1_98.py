#!/usr/bin/env python3
"""Build 0.1.98 from frozen 0.1.97（宿主 1.32.0 可选能力声明 + 剩余 flows 缺口）。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_98.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_98.py --check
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
EXPECTED_SRC = "0.1.97"
DST_VERSION = "0.1.98"
HOST_RANGE = ">=1.32.0 <2.0.0"
DESCRIPTION = (
    "0.1.98：继承 0.1.97，按宿主 1.32.0 声明学校档案校历/假期快照、页面与源级"
    "重新登录入口、培养方案 PDF 24 MiB 字节上限与不跟随重定向；校历与日程改用档案"
    "快照、老教务空结果走 warning 通道、考试字段剔除占位词、实验教务分页上限 20。"
)
FEATURE_LAST = (
    "宿主 1.32.0 能力声明（校历/假期快照、重新登录入口、PDF 上限与不跟随重定向）"
    "+ 老教务空数据改 warning 通道"
)
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "c46d984db2281b2ab559b9878c844b21e1b6d8bc606de174a7049197683aed6e",
    "flows.json": "45735cef01bb1fccaef6d98999d7fb6cc8177f238e3fd47098572458062a0e05",
    "views.json": "8f9f4b78375ae90c76e5ebbe537dccf78674b7299ce02cae384f8f162ad69e90",
}

# 学校档案：字段全部来自插件，宿主只做格式与范围校验（无内置学校值）。
# 校历 3 条学期与 9 条假期就是 0.1.97 flows.json 里 hset/bset 两份 set 常量，
# 原样搬进档案贡献，再由宿主快照回灌成 schoolCalendar / schoolHolidays。
SCHOOL_PROFILE = {
    "id": "swust",
    "name": "西南科技大学",
    "shortName": "SWUST",
    "tagline": "校本教务、实验教务与老教务三源只读查询",
    "calendar": {
        "2026-2027-1": {"year": 2026, "month": 8, "day": 31, "weeks": 20},
        "2026-2027-2": {"year": 2027, "month": 2, "day": 22, "weeks": 20},
        "2027-2028-1": {"year": 2027, "month": 8, "day": 30, "weeks": 20},
    },
    "holidays": [
        {"name": "中秋节", "start": "2026-09-15", "end": "2026-09-15"},
        {"name": "国庆节", "start": "2026-10-01", "end": "2026-10-07"},
        {"name": "元旦", "start": "2027-01-01", "end": "2027-01-01"},
        {"name": "清明节", "start": "2027-04-03", "end": "2027-04-05"},
        {"name": "劳动节", "start": "2027-05-01", "end": "2027-05-05"},
        {"name": "端午节", "start": "2027-06-09", "end": "2027-06-09"},
        {"name": "中秋节", "start": "2027-09-15", "end": "2027-09-15"},
        {"name": "国庆节", "start": "2027-10-01", "end": "2027-10-07"},
        {"name": "元旦", "start": "2028-01-01", "end": "2028-01-01"},
    ],
}
SCHOOL_PROFILE_SLOT = "school.profile"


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
        raise SystemExit(f"缺少补丁脚本 {path}")
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"无法加载 {path}")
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
        raise SystemExit(f"description 超过 200 字（{len(DESCRIPTION)}）")
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    if any(item == FEATURE_LAST for item in features):
        raise SystemExit("features 已包含 0.1.98 条目，拒绝重复补丁")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20 or any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 超限")
    document["features"] = features

    contributes = document.get("contributes")
    if not isinstance(contributes, list) or not contributes:
        raise SystemExit("manifest 缺少 contributes 数组")
    if any(
        isinstance(item, dict) and item.get("slot") == SCHOOL_PROFILE_SLOT
        for item in contributes
    ):
        raise SystemExit("manifest 已声明 school.profile，拒绝重复补丁")
    contributes.append({"slot": SCHOOL_PROFILE_SLOT, "profile": SCHOOL_PROFILE})


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=EXPECTED_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--print-src-hashes", action="store_true")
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

    if args.print_src_hashes:
        for name in ("manifest.json", "flows.json", "views.json"):
            print(f'    "{name}": "{sha256(src / name)}",')
        return

    manifest = load(src, "manifest.json")
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit(f"来源目录版本应为 {EXPECTED_SRC}，实际 {manifest.get('version')}")
    if manifest.get("hostRange") != ">=1.31.0 <2.0.0":
        raise SystemExit(f"{EXPECTED_SRC} hostRange 变更：{manifest.get('hostRange')}")
    if HOST_RANGE != ">=1.32.0 <2.0.0":
        raise SystemExit(f"{DST_VERSION} hostRange 应为 >=1.32.0 <2.0.0：{HOST_RANGE}")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(f"冻结基线 {src.name}/{name} 哈希漂移：{actual} != {expected_hash}")

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_98_flows", "patch_v2_0_1_98_flows.py")
    views_module = _load_module("patch_v2_0_1_98_views", "patch_v2_0_1_98_views.py")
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
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v98-") as tmp:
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
    print(f"  flows summary: {flows_summary}")
    print(f"  views summary: {views_summary}")


if __name__ == "__main__":
    main()
