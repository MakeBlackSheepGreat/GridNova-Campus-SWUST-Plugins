#!/usr/bin/env python3
"""Build 0.1.109 from frozen 0.1.108（教务数据查询的服务清单裸行改成圆角卡）。

问题（真机截图）：`views.json` 的 `pages.jwPortal` 里，`jwServices` collection 的
item 是一条裸 `row`（badge + styledText），14 行「全出血」列表既没有卡片容器也没有
分隔线；同页 `planPdfResultCards` 却是 `panel tone:card` 卡片，两种形状并排出现。

本版只动 views：把原来的 row 原样包进 `panel tone:card / radius 13 / padding 12 /
gap 6`，内层 row 的 flex 与 badge/标题文案一个字段都不改，`itemBottomPadding` 仍是 8。
`radius` 取 13 与同页说明卡一致；培养方案卡的 12 属于另一个数据源卡，不动。

没有用到任何新宿主字段，所以 `hostRange` 保持 `>=1.39.0 <2.0.0` 不变；`flows.json`
必须与 0.1.108 逐字节相同——生成脚本里断言，字面不符即失败。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_109.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_109.py --check
"""

from __future__ import annotations

import argparse
import copy
import hashlib
import importlib.util
import json
import sys
import tempfile
from pathlib import Path


HERE = Path(__file__).resolve().parent
EXPECTED_SRC = "0.1.108"
DST_VERSION = "0.1.109"
HOST_RANGE = ">=1.39.0 <2.0.0"
SRC_HOST_RANGE = ">=1.39.0 <2.0.0"
DESCRIPTION = (
    "0.1.109：继承 0.1.108，教务数据查询页的新版教务服务清单不再是一行行全出血列表——"
    "每条包进与页内说明卡同形状的圆角卡（tone card / radius 13 / padding 12 / gap 6），"
    "内层 row、badge 与标题一字未改；本版只动 views，flows 与 0.1.108 逐字节相同，hostRange 也不变。"
)
FEATURE_LAST = "教务服务清单改为圆角卡（tone card / radius 13 / padding 12 / gap 6）"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "43346d259a6b9d41e41bd01690bcf76b8b499e8caa66d625214d19207be275c2",
    "flows.json": "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
    "views.json": "438b8ddfee63bd349fbeffd4939e522a8c8ed4b57bb64de3ddb38afc001beaaa",
}

# 卡片口径：与 views 补丁脚本同源，避免两处各写一个数。
PANEL_KEYS = {"type", "tone", "radius", "padding", "gap", "children"}
PANEL_TONE = "card"
PANEL_RADIUS = 13
PANEL_PADDING = 12
PANEL_GAP = 6
ROW_FLEX = [2, 5]
ITEM_BOTTOM_PADDING = 8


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
        raise SystemExit("缺少补丁脚本 " + str(path))
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 " + str(path))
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
        raise SystemExit("description 超过 200 字（" + str(len(DESCRIPTION)) + "）")
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    if any(item == FEATURE_LAST for item in features):
        raise SystemExit("features 已包含 0.1.109 条目，拒绝重复补丁")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20 or any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 超限")
    document["features"] = features


def check_flows_frozen(flows: dict, src: Path) -> str:
    """flows 一个字不动：本版是 views-only，生成文本必须与基线逐字节相同。"""
    expected = json.dumps(flows, ensure_ascii=False, indent=2) + "\n"
    actual = (src / "flows.json").read_text(encoding="utf-8")
    if expected != actual:
        raise SystemExit("flows 被意外改动；本版只动 views")
    return "flows 零改动：" + sha256(src / "flows.json")


def check_views_scope(views: dict, src_views: dict, patch_module) -> str:
    """差异只允许落在 jwServices.item 上：别的页面、别的 collection 一律等价。"""
    before = copy.deepcopy(src_views)
    after = copy.deepcopy(views)
    base_jw = patch_module.find_collection(before)
    new_jw = patch_module.find_collection(after)
    base_pdf = patch_module.find_collection(
        before,
        collection_id=patch_module.PLAN_PDF_COLLECTION_ID,
    )
    new_pdf = patch_module.find_collection(
        after,
        collection_id=patch_module.PLAN_PDF_COLLECTION_ID,
    )
    if json.dumps(base_pdf, ensure_ascii=False) != json.dumps(new_pdf, ensure_ascii=False):
        raise SystemExit("同页 planPdfResultCards 被动过；本版只允许改 jwServices.item")
    base_jw["item"] = None
    new_jw["item"] = None
    if json.dumps(before, ensure_ascii=False) != json.dumps(after, ensure_ascii=False):
        raise SystemExit("views 差异超出 jwServices.item")
    pages = before.get("pages")
    return (
        "views 差异只在 "
        + patch_module.PAGE_ID
        + "/"
        + patch_module.COLLECTION_ID
        + ".item；其余 "
        + str(len(pages) if isinstance(pages, dict) else 0)
        + " 个页面与 planPdfResultCards 逐字段等价"
    )


def check_views_shape(views: dict, patch_module) -> str:
    """新形状锁死：panel/card/13/12/6 + 原 row（flex 与两个子节点）。"""
    collection = patch_module.find_collection(views)
    item = collection.get("item")
    if not isinstance(item, dict):
        raise SystemExit("jwServices.item 不是对象")
    if set(item) != PANEL_KEYS:
        raise SystemExit("jwServices.item 键集应恰为 " + repr(sorted(PANEL_KEYS)))
    if item.get("type") != "panel":
        raise SystemExit("jwServices.item.type 应为 panel")
    if item.get("tone") != PANEL_TONE:
        raise SystemExit("jwServices.item.tone 应为 " + PANEL_TONE)
    if item.get("radius") != PANEL_RADIUS:
        raise SystemExit("jwServices.item.radius 应为 " + str(PANEL_RADIUS))
    if item.get("padding") != PANEL_PADDING:
        raise SystemExit("jwServices.item.padding 应为 " + str(PANEL_PADDING))
    if item.get("gap") != PANEL_GAP:
        raise SystemExit("jwServices.item.gap 应为 " + str(PANEL_GAP))
    children = item.get("children")
    if not isinstance(children, list) or len(children) != 1:
        raise SystemExit("jwServices.item.children 应只含原 row 一个节点")
    row = children[0]
    if not isinstance(row, dict) or row.get("type") != "row":
        raise SystemExit("jwServices.item 内层应为 row")
    if row.get("flex") != ROW_FLEX:
        raise SystemExit("内层 row 的 flex 变了：" + repr(row.get("flex")))
    inner = row.get("children")
    if not isinstance(inner, list) or len(inner) != 2:
        raise SystemExit("内层 row 应保留原来的两个子节点")
    badge, text = inner
    if (
        badge.get("type") != "badge"
        or badge.get("label") != patch_module.BADGE_LABEL
        or badge.get("tone") != patch_module.BADGE_TONE
    ):
        raise SystemExit("badge 子节点变了：" + repr(badge))
    if text.get("type") != "styledText" or text.get("value") != patch_module.TEXT_VALUE:
        raise SystemExit("标题子节点变了：" + repr(text))
    if collection.get("itemBottomPadding") != ITEM_BOTTOM_PADDING:
        raise SystemExit("jwServices.itemBottomPadding 应保持 " + str(ITEM_BOTTOM_PADDING))
    return (
        "jwServices.item = panel("
        + PANEL_TONE
        + ", radius "
        + str(PANEL_RADIUS)
        + ", padding "
        + str(PANEL_PADDING)
        + ", gap "
        + str(PANEL_GAP)
        + ") / row flex "
        + repr(ROW_FLEX)
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=EXPECTED_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--print-src-hashes", action="store_true")
    args = parser.parse_args()

    src = resolve_dir(args.source)
    if not src.is_dir():
        raise SystemExit("缺少基线目录 " + str(src))
    canonical_src = (VERSIONS / EXPECTED_SRC).resolve()
    canonical_dst = (VERSIONS / DST_VERSION).resolve()
    if args.dst is None and src.resolve() != canonical_src:
        raise SystemExit("非官方 " + EXPECTED_SRC + " 来源必须用 --dst 指定临时目录")
    dst = Path(args.dst).resolve() if args.dst else canonical_dst
    if dst == canonical_dst and src.resolve() != canonical_src:
        raise SystemExit("只有官方 " + EXPECTED_SRC + " 目录才能写入正式 " + DST_VERSION + " 目录")
    if dst.parent == VERSIONS.resolve() and dst != canonical_dst:
        raise SystemExit("--dst 不能指向其他版本目录：" + str(dst))

    if args.print_src_hashes:
        for name in ("manifest.json", "flows.json", "views.json"):
            print('    "%s": "%s",' % (name, sha256(src / name)))
        return

    manifest = load(src, "manifest.json")
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit("来源目录版本应为 " + EXPECTED_SRC + "，实际 " + str(manifest.get("version")))
    if manifest.get("hostRange") != SRC_HOST_RANGE:
        raise SystemExit(EXPECTED_SRC + " hostRange 变更：" + str(manifest.get("hostRange")))
    if HOST_RANGE != SRC_HOST_RANGE:
        raise SystemExit(
            DST_VERSION
            + " 没有用新宿主字段，hostRange 必须保持 "
            + SRC_HOST_RANGE
            + " 不变"
        )
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit(
                "冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash
            )

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    src_flows = json.loads((src / "flows.json").read_text(encoding="utf-8"))
    src_views = json.loads((src / "views.json").read_text(encoding="utf-8"))
    views_module = _load_module("patch_v2_0_1_109_views", "patch_v2_0_1_109_views.py")
    views_summary = views_module.apply(views)
    flows_summary = check_flows_frozen(flows, src)
    scope_summary = check_views_scope(views, src_views, views_module)
    shape_summary = check_views_shape(views, views_module)
    if json.dumps(flows, ensure_ascii=False) != json.dumps(src_flows, ensure_ascii=False):
        raise SystemExit("flows 文档对象被改动；本版只动 views")
    patch_manifest(manifest)

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        dump(target, views, "views.json")
        if (target / "flows.json").read_bytes() != (src / "flows.json").read_bytes():
            raise SystemExit("flows.json 未与 " + src.name + " 保持逐字节相同")

    if args.check:
        if not dst.is_dir():
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v109-") as tmp:
            candidate = Path(tmp)
            write_output(candidate)
            for name in ("manifest.json", "flows.json", "views.json"):
                if (dst / name).read_bytes() != (candidate / name).read_bytes():
                    raise SystemExit(name + " 与从 " + src.name + " 重算结果不一致")
        print("check ok: " + str(dst) + " 可由 " + src.name + " 幂等复现")
    else:
        write_output(dst)
        print("built " + str(dst))

    for name in ("manifest.json", "flows.json", "views.json"):
        print("  " + name + " sha256=" + sha256(dst / name) + " bytes=" + str((dst / name).stat().st_size))
    print("  views: " + views_summary)
    print("  shape: " + shape_summary)
    print("  views scope: " + scope_summary)
    print("  flows: " + flows_summary)
    print("  protocol: hostRange 保持 " + HOST_RANGE + "（无新宿主字段）")


if __name__ == "__main__":
    main()
