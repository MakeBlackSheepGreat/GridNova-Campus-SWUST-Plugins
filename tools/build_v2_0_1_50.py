#!/usr/bin/env python3
"""从 0.1.49 派生 0.1.50：培养方案 PDF 字节校验（C-46 魔数）补齐。

- 基线 ``0.1.49``（成绩分析口径拆分已在其内），只写 ``0.1.50``；
- 只加一个通用断言：`bytes` 之后、`pdf_text` 之前校验 base64 前 5 字节是
  ``%PDF-``——写成 ``^JVBERi0``：`JVBE`=`%PD`、`Ri`=`F`+第 5 字节高 4 位
  `0010`、第 7 字符 `0` 把低 4 位锁定为 `1101`=`-`。旧的 ``^JVBERi`` 只锁到
  第 5 字节高 4 位，``%PDF ``（空格）/``%PDFX`` 这类文件会漏过；
  失败文案对齐 v5.1.1「无法获取培养方案 PDF」；
- 不改 `.48`/`.49`、不改传输层大小上限，5..24 MB 差异在 README 记录；
- ``views.json`` 默认逐字节复制基线；若 UI 侧确有改动，用 ``--views-patch``
  指向补丁脚本（默认值按仓根/插件仓/``tools/``/当前目录依次解析）。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_50.py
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
DEFAULT_SRC = "0.1.49"
DST_VERSION = "0.1.50"


def resolve_tool(value: str) -> Path:
    """补丁脚本路径：绝对路径、仓根相对路径、工具目录相对名或裸文件名都可。"""

    candidate = Path(value).expanduser()
    if candidate.is_absolute():
        return candidate
    for base in (REPO.parent.parent, REPO, TOOLS, Path.cwd()):
        resolved = base / candidate
        if resolved.is_file():
            return resolved
    return TOOLS / candidate.name


def resolve_src(value: str) -> Path:
    """基线：可写版本号，也可写已有目录（便于先在临时目录跑合成回归）。"""

    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def steps_of(flows: dict, flow_id: str) -> list[dict]:
    return flows["flows"][flow_id]["steps"]


def index_of(steps: list[dict], step_id: str) -> int:
    for index, step in enumerate(steps):
        if step.get("id") == step_id:
            return index
    raise SystemExit(f"基线缺少步骤 {step_id}")


def insert_after(steps: list[dict], step_id: str, new_steps: list[dict]) -> None:
    position = index_of(steps, step_id) + 1
    known = {step.get("id") for step in steps}
    for step in new_steps:
        if step.get("id") in known:
            raise SystemExit(f"步骤 id 重复：{step['id']}")
    steps[position:position] = new_steps


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    # 继承 .49 的成绩分析口径拆分与 1.5.0 只读快照字段依赖。
    document["hostRange"] = ">=1.5.0 <2.0.0"
    document["description"] = (
        "0.1.50：培养方案 PDF 下载后先校验文件头（%PDF-），"
        "非 PDF 内容直接按「无法获取培养方案 PDF」失败，不再进入文本解析。"
    )


def patch_plan_pdf_magic(flows: dict) -> None:
    steps = steps_of(flows, "loadPlanPdf")
    insert_after(
        steps,
        "bytes",
        [
            {
                "id": "pdfMagicGuard",
                "op": "assert",
                "input": "planPdfBase64",
                # `JVBERi0` 锁定到第 5 字节：`JVBERi` 只到高 4 位（`%PDF ` 也过）。
                "matches": "^JVBERi0",
                "message": "无法获取培养方案 PDF",
            }
        ],
    )


# C-55 通用词：v5.1.1 的 `_genericMajorTokens` 含「培养方案/培养计划/教学计划」等，
# 插件 `.48` 的 `notMajorTokens` 少了它们，导致「培养方案.pdf」「培养方案下载」这类
# 标签被当成「其他专业」而误删。这里按通用词补齐（不含任何校名/域名）。
GENERIC_MAJOR_TOKENS = [
    "培养方案",
    "培养计划",
    "教学计划",
    "方案",
    "计划",
    "专业",
    "年级",
    "年度",
    "届",
    "级",
    "年",
    "版",
    "下载",
    "查看",
    "预览",
    "附件",
    "文件",
    "文档",
    "链接",
    "详情",
]


def patch_major_filter_tokens(flows: dict) -> None:
    patched = 0
    for flow in flows["flows"].values():
        for step in flow.get("steps", []):
            if step.get("op") != "extract_links":
                continue
            major = step.get("majorFilter")
            if not isinstance(major, dict):
                continue
            tokens = major.get("notMajorTokens")
            if not isinstance(tokens, list):
                tokens = []
            merged = list(tokens)
            for token in GENERIC_MAJOR_TOKENS:
                if token not in merged:
                    merged.append(token)
            major["notMajorTokens"] = merged
            patched += 1
    if patched == 0:
        raise SystemExit("基线中没有带 majorFilter 的 extract_links 步骤")
    print(f"extended notMajorTokens on {patched} extract_links step(s)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument(
        "--views-patch",
        default=None,
        help="可选：UI 侧视图补丁脚本（--target <0.1.50 目录>）；不传即复制基线视图",
    )
    parser.add_argument("--dst", default=None)
    args = parser.parse_args()

    src = resolve_src(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}（0.1.49 尚未生成？）")

    patch_path: Path | None = None
    if args.views_patch:
        patch_path = resolve_tool(args.views_patch)
        if not patch_path.is_file():
            raise SystemExit(f"视图补丁脚本不存在：{patch_path}")

    manifest = load(src, "manifest.json")
    patch_manifest(manifest)
    flows = load(src, "flows.json")
    baseline_ids = {step.get("id") for step in steps_of(flows, "setGradeSemester")}
    if "sg43AnalysisScoped" not in baseline_ids:
        raise SystemExit(
            "基线不是 0.1.49：setGradeSemester 缺少 sg43AnalysisScoped"
            "（0.1.50 必须从 .49 派生，否则会丢成绩分布口径拆分）"
        )
    patch_plan_pdf_magic(flows)
    patch_major_filter_tokens(flows)
    views = load(src, "views.json")

    dst.mkdir(parents=True, exist_ok=True)
    dump(dst, manifest, "manifest.json")
    dump(dst, flows, "flows.json")
    dump(dst, views, "views.json")
    if patch_path is not None:
        subprocess.run([sys.executable, str(patch_path), "--target", str(dst)], check=True)
        print(f"applied views patch {patch_path.name} on {dst.name}")
    else:
        print("note: 未提供 --views-patch，views.json 逐字节复制基线（本版无视图改动）")
    print(f"wrote {dst} from {args.source}")


if __name__ == "__main__":
    main()
