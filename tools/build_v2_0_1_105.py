#!/usr/bin/env python3
"""Build 0.1.105 from frozen 0.1.104（终审 R 清单六处离线缺口）。

本轮只补制品侧行为缺口，不引入新的宿主能力，因此 `hostRange` 保持
`>=1.38.0 <2.0.0` 不变（上一轮已抬到 1.38.0）。协议常量仍由负责人统一 bump。

- S-02：`detectJwglxtSite` 探测由 `fetch_urls` 换成 `request` + `saveHeadersAs`，
  证据文本补第五段 `server:`（响应头 `server` 小写含 `zfsoft` 记 `ZFSOFT`）；
- S-06①：`syncCalendarTerms` 插到 `auth`/`credit` 的 `fullSync` 首位；
- S-06②：`syncJwglxtTimetable` 用 `repeat` 逐学期抓课表，按学期 id 去重合并，
  只给确有数据的学期登记学期行；
- S-07：`syncJwglxtPlan` 末尾补 `request(responseType:base64)` → `pdf_text`，
  附件不可用时写 `planIssue`「教务培养方案页面读取失败，请稍后全量同步」；
- S-13：补 `parse_timetable_table(#kbtable)` 与 `#kblist` + `parse_timetable_rows`
  兜底，两路都空且 JSON 通道也空时给「未找到课表表格（#kbtable），页面结构可能已变化」；
- S-16：成绩 `items` 为空时补 HTML 表解析（跳过「合计」行），`items:[]` 输出
  `confirmedEmpty: true`；
- S-24：实验教务越权断言改 `onFail: continue` 并输出 `warnings`，学期仅在确有
  数据时登记。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_105.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_105.py --check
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
EXPECTED_SRC = "0.1.104"
DST_VERSION = "0.1.105"
HOST_RANGE = ">=1.38.0 <2.0.0"
SRC_HOST_RANGE = ">=1.38.0 <2.0.0"
DESCRIPTION = (
    "0.1.105：继承 0.1.104，按终审 R 清单补六处离线缺口——站点证据补 server 头（S-02）、"
    "校历进全量组首位并逐学期抓课表（S-06）、培养方案补 PDF 与 planIssue（S-07）、"
    "课表网格 #kbtable 与 #kblist 回退（S-13）、成绩空结果补 HTML 表解析并确认空（S-16）、"
    "实验教务越权降级为 warning（S-24）。"
)
FEATURE_LAST = "站点 server 证据、逐学期课表、培养方案 PDF issue、课表网格与列表回退、成绩确认空、实验教务越权降级"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "6dd08afaafc38c0c643587b2634d62eb77133ff97bd3d26645bd3845449e8ed4",
    "flows.json": "b2a9aeed26f41fef8bccef837323ac3a2b87573238264952721f0354548a1748",
    "views.json": "db96bcf388a42f4fdf61201741eda0f6e5b89719426f4767634cdda4ec65c070",
}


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
        raise SystemExit("features 已包含 0.1.105 条目，拒绝重复补丁")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20 or any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 超限")
    document["features"] = features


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
            DST_VERSION + " 本轮不引入新宿主能力，hostRange 应与 " + EXPECTED_SRC + " 保持一致"
        )
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_105_flows", "patch_v2_0_1_105_flows.py")
    views_module = _load_module("patch_v2_0_1_105_views", "patch_v2_0_1_105_views.py")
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
            raise SystemExit("--check 目标不存在：" + str(dst))
        with tempfile.TemporaryDirectory(prefix="gridnova-v105-") as tmp:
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
    print("  flows summary: " + flows_summary)
    print("  views summary: " + views_summary)


if __name__ == "__main__":
    main()
