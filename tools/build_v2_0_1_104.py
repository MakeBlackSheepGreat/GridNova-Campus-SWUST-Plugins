#!/usr/bin/env python3
"""Build 0.1.104 from frozen 0.1.103（字段内联动作、提交进度、分段下拉与按学期分组）。

本轮既用到宿主 1.37.0 的四项能力（`formSheet.fields[].action` +`
`actions[].width/height/loadingText`、`runFlow` 进度接进面板、`segmented.`
`pullRefreshActions`/`pullRefreshAction.skipField` + 插件上下文 `pullToRefresh`、
新 op `group_courses`），也用到「按本轮 `grep lib/` 确认已落地」的 1.38.0 三项
（`panel.borderAlpha`、`pdf_text.onFail/saveErrorAs`、`normalize_text`），因此
hostRange 下限抬到 1.38.0。协议常量仍由负责人统一 bump。

- A-20：三处登录/重申 sheet 的动态码字段内联既有 `sendSmsCode` 动作，按钮 116×52、
  加载态「发送中」，倒计时沿用既有的 60 秒与「重新发送({{seconds}}s)」；
- A-23：同一批 sheet 声明 `submitProgress`/`submitProgressText` 与
  「提交中 {{completed}}/{{total}}」模板，宿主把 runFlow 的 onStep 实时写进去；
- E-08：成绩页 `gradesSegment` 的「考试」分段下拉绑既有 `syncExamsLight`，
  「成绩」分段保持 `gradesSync`；
- G-04：页面级与分段级下拉都声明 `skipField: pullToRefresh`，设置关掉下拉时静默跳过；
- C-20：学分页按学期分组改用 `group_courses`（未安排置尾、学期倒序、带汇总字段），
  并把分组模型绑定到「按学期汇总」列表；
- E-28：4 张考试卡的边框透明度按基准 0.4 声明（宿主 1.38.0 的 `panel.borderAlpha`）；
- C-47：`pdf_text` 声明 `onFail: continue` + `saveErrorAs`，空文本/损坏附件降级成
  「PDF 缺少文本层，暂不支持扫描版」这条 issue 而不是中断整轮；专业名比较两侧各过一遍
  `normalize_text`（去空白 + 全角折半角）后再做字面包含。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_104.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_104.py --check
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
EXPECTED_SRC = "0.1.103"
DST_VERSION = "0.1.104"
HOST_RANGE = ">=1.38.0 <2.0.0"
SRC_HOST_RANGE = ">=1.36.0 <2.0.0"
DESCRIPTION = (
    "0.1.104：继承 0.1.103，按 5.1.1 基准补七处——动态码字段内联发送按钮（A-20）、"
    "登录表单实时提交进度（A-23）、「考试」分段下拉绑 syncExamsLight（E-08）、"
    "下拉受设置总开关静默跳过（G-04）、按学期分组改用 group_courses（C-20）、"
    "考试卡边框透明度 0.4（E-28）、PDF 空文本降级为 issue 且专业名去空白比较（C-47）。"
)
FEATURE_LAST = "登录内联发送与提交进度、分段下拉、按学期分组与 PDF 空文本降级"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "863bef329a16ae52bc1ffed15b000df09831f784865932aa2eaa46500bc650b9",
    "flows.json": "f9ceff59e0eb8d66d2dc2ec0e77980589c3c990ac83b910701b4287228d48b6e",
    "views.json": "fae3d0092dd0429886d7b93d35295ae4d2de2998bbf84d1a30418c32e4b29a21",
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
        raise SystemExit("features 已包含 0.1.104 条目，拒绝重复补丁")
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
    if HOST_RANGE == SRC_HOST_RANGE:
        raise SystemExit(DST_VERSION + " 本轮需要抬 hostRange 下限到 1.37.0")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    flows_module = _load_module("patch_v2_0_1_104_flows", "patch_v2_0_1_104_flows.py")
    views_module = _load_module("patch_v2_0_1_104_views", "patch_v2_0_1_104_views.py")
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
        with tempfile.TemporaryDirectory(prefix="gridnova-v104-") as tmp:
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

