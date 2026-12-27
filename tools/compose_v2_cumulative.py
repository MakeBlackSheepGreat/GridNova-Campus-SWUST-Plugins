#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""按顺序叠加多个 plugins-v2 分支补丁，验证能否合成一个 cumulative 版本。

0.1.75/0.1.76/0.1.77 都从 0.1.74 派生，0.1.78 起接在 0.1.77 上。直接把
``0.1.80`` 当"最新版"会缺 0.1.75/0.1.76 的切片；正确做法是先确认这些补丁能否
在同一份基线上顺序叠加，再生成新的 cumulative 版本目录。

本脚本只做内存计算与覆盖率核对，默认不写任何版本目录：

    python tools/compose_v2_cumulative.py --base 0.1.74 \
        --apply 0.1.75,0.1.76,0.1.77,0.1.78,0.1.79,0.1.80

覆盖判定：对每个参与版本，取它相对自身基线的改动键（页面或流程），逐键比较
合成结果与该版本实际产物；全部相等才算该切片被完整继承。任何缺失或冲突都
以非 0 退出码呈现，``--out`` 只在显式指定目录时才落盘。
"""
from __future__ import annotations

import argparse
import copy
import importlib.util
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
CHAIN_ID = "cn.swust.campus-v2"
VERSIONS = ROOT / "plugins-v2" / CHAIN_ID
SEMVER_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")


def die(message: str) -> None:
    raise SystemExit(message)


def load_json(version: str, name: str) -> dict:
    path = VERSIONS / version / name
    if not path.is_file():
        die(f"缺少 {path}")
    return json.loads(path.read_text(encoding="utf-8"))


def build_script(version: str) -> pathlib.Path:
    path = TOOLS / f"build_v2_{version.replace('.', '_')}.py"
    if not path.is_file():
        die(f"{version} 没有生成脚本 {path.name}")
    return path


def script_meta(path: pathlib.Path) -> dict:
    text = path.read_text(encoding="utf-8")
    src = re.search(r'EXPECTED_SRC\s*=\s*"([^"]+)"', text)
    host = re.search(r'HOST_RANGE\s*=\s*"([^"]+)"', text)
    modules = re.findall(r'_load_module\(\s*"([^"]+)"\s*,\s*"([^"]+)"', text)
    return {
        "src": src.group(1) if src else None,
        "host": host.group(1) if host else None,
        "modules": modules,
    }


def load_module(version: str, filename: str):
    path = TOOLS / filename
    if not path.is_file():
        die(f"缺少补丁脚本 {path}")
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(
        f"_compose_{version.replace('.', '_')}_{path.stem}", path
    )
    if spec is None or spec.loader is None:
        die(f"无法加载 {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def apply_patches(version: str, kind: str, document: dict) -> dict:
    """kind 为 views/flows；返回该版本模块的摘要信息。"""
    meta = script_meta(build_script(version))
    applied = []
    for module_name, filename in meta["modules"]:
        if kind == "views" and "views" not in filename:
            continue
        if kind == "flows" and "flows" not in filename:
            continue
        module = load_module(version, filename)
        summary = module.apply(document)
        applied.append({"module": module_name, "summary": summary})
    return {"applied": applied, "src": meta["src"], "host": meta["host"]}


def changed_keys(before: dict, after: dict, key: str) -> list[str]:
    old = before.get(key) or {}
    new = after.get(key) or {}
    return sorted(
        name
        for name in new
        if name not in old
        or json.dumps(old[name], sort_keys=True, ensure_ascii=False)
        != json.dumps(new[name], sort_keys=True, ensure_ascii=False)
    )


def same(left: object, right: object) -> bool:
    return json.dumps(left, sort_keys=True, ensure_ascii=False) == json.dumps(
        right, sort_keys=True, ensure_ascii=False
    )


def leaves(node: object, out: set[str]) -> None:
    if isinstance(node, dict):
        for value in node.values():
            leaves(value, out)
    elif isinstance(node, list):
        for value in node:
            leaves(value, out)
    elif isinstance(node, str):
        out.add(node)
    elif isinstance(node, (int, float, bool)):
        out.add(str(node))


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", required=True, help="合成基线版本，例如 0.1.74")
    parser.add_argument("--apply", required=True, help="按顺序叠加的版本，逗号分隔")
    parser.add_argument(
        "--patch-only",
        default=None,
        help="只应用补丁、不核对产物的版本（用于版本目录尚未落盘的在建切片），逗号分隔",
    )
    parser.add_argument("--out", default=None, help="可选：把合成结果写到该目录（非版本目录）")
    parser.add_argument("--version", default=None, help="配合 --out 使用的目标版本号")
    parser.add_argument(
        "--allow-version-dir",
        action="store_true",
        help="允许 --out 指向 plugins-v2 下的版本目录（默认禁止）",
    )
    args = parser.parse_args()

    order = [item.strip() for item in args.apply.split(",") if item.strip()]
    patch_only = [item.strip() for item in (args.patch_only or "").split(",") if item.strip()]
    if not order:
        die("--apply 为空")
    for version in [args.base, *order, *patch_only]:
        if SEMVER_RE.fullmatch(version) is None:
            die(f"非法版本号：{version}")

    composed = {
        "views": copy.deepcopy(load_json(args.base, "views.json")),
        "flows": copy.deepcopy(load_json(args.base, "flows.json")),
    }
    baseline = {
        "views": copy.deepcopy(composed["views"]),
        "flows": copy.deepcopy(composed["flows"]),
    }

    failures: list[str] = []
    for version in [*order, *patch_only]:
        is_patch_only = version in patch_only
        for kind, filename, key in (("views", "views.json", "pages"), ("flows", "flows.json", "flows")):
            try:
                result = apply_patches(version, kind, composed[kind])
            except SystemExit as exc:
                failures.append(f"{version} {filename} 应用失败：{exc}")
                continue
            except Exception as exc:  # noqa: BLE001 - 补丁断言失败统一呈现
                failures.append(f"{version} {filename} 应用异常：{type(exc).__name__}: {exc}")
                continue
            if not result["applied"]:
                continue
            print(f"APPLIED {version} {filename}" + ("（patch-only，无目录产物可核对）" if is_patch_only else ""))
            _ = key

    print("")
    print("覆盖率核对（合成结果 vs 各版本实际产物）")
    lost_total = 0
    leaf_gaps = 0
    for version in order:
        meta = script_meta(build_script(version))
        src = meta["src"]
        base_doc = {
            "views": load_json(src, "views.json") if src else baseline["views"],
            "flows": load_json(src, "flows.json") if src else baseline["flows"],
        }
        actual = {"views": load_json(version, "views.json"), "flows": load_json(version, "flows.json")}
        for kind, key, label in (("views", "pages", "页面"), ("flows", "flows", "流程")):
            expected_keys = changed_keys(base_doc[kind], actual[kind], key)
            composed_items = composed[kind].get(key) or {}
            base_items = base_doc[kind].get(key) or {}
            actual_items = actual[kind].get(key) or {}
            for name in expected_keys:
                merged = composed_items.get(name)
                if same(merged, actual_items.get(name)):
                    verdict = "OK"
                elif same(merged, base_items.get(name)):
                    verdict = "LOST"
                    lost_total += 1
                else:
                    verdict = "MERGED"
                changed_leaves: set[str] = set()
                leaves(actual_items.get(name), changed_leaves)
                base_leaves: set[str] = set()
                leaves(base_items.get(name), base_leaves)
                composed_leaves: set[str] = set()
                leaves(merged, composed_leaves)
                missing = sorted(changed_leaves - base_leaves - composed_leaves)
                leaf_gaps += len(missing)
                print(
                    f"  {verdict:6} {version} {label}:{name} "
                    f"leaf_retained={len(changed_leaves - base_leaves) - len(missing)}"
                    f"/{len(changed_leaves - base_leaves)}"
                    + (f" 丢失={', '.join(missing[:5])}" if missing else "")
                )

    if failures:
        print("")
        for message in failures:
            print(f"ERROR {message}")

    if args.out:
        target = pathlib.Path(args.out).resolve()
        if target.parent == VERSIONS.resolve() and not args.allow_version_dir:
            die("--out 指向版本链目录需显式加 --allow-version-dir")
        if target.parent == VERSIONS.resolve() and not args.version:
            die("写入版本链目录时必须提供 --version")
        target.mkdir(parents=True, exist_ok=True)
        (target / "views.json").write_text(
            json.dumps(composed["views"], ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        (target / "flows.json").write_text(
            json.dumps(composed["flows"], ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        hosts = sorted(
            {
                meta["host"]
                for version in [*order, *patch_only]
                if (meta := script_meta(build_script(version)))["host"]
            },
            key=lambda text: [int(part) for part in re.findall(r"\d+", text)[:3]],
        )
        print("")
        print(f"WROTE {target / 'views.json'}")
        print(f"WROTE {target / 'flows.json'}")
        print(f"manifest 需人工补齐：version={args.version or '<目标版本>'} hostRange={hosts[-1] if hosts else '<待定>'}")

    print("")
    if failures or lost_total:
        print(
            f"FAILED applied={len(order)} failures={len(failures)} lost_keys={lost_total} "
            f"missing_leaves={leaf_gaps}"
        )
        return 1
    if leaf_gaps:
        print(
            f"WARN 合成结果缺少 {leaf_gaps} 个来自参与版本的叶子值（多为后续补丁改写同一文案，需人工确认）"
        )
    print(f"OK cumulative composition covers {len(order)} versions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
