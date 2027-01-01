#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""校验 plugins-v2 版本链的完整性、可复现性与 manifest 契约（stdlib only）。

与 ``validate_repo.py`` 的分工：

- ``validate_repo.py`` 只校验 ``catalog.json`` 与 ``plugins/<id>/<version>/`` 这类
  已签名上架制品；
- 本脚本只校验 ``plugins-v2/<id>/<version>/`` 这类纯源码声明式版本链：目录结构、
  manifest 与宿主解析契约、生成脚本可复现、补丁脚本幂等、验证器齐备，以及后一版
  是否丢掉了前一分支已产出的切片。

用法：

    python tools/validate_v2_chain.py
    python tools/validate_v2_chain.py --from 0.1.69 --to 0.1.80
    python tools/validate_v2_chain.py --skip-build --allow-regression

退出码：0 全部通过；1 存在 ERROR（或非 ``--allow-regression`` 时的 REGRESSION）。
"""
from __future__ import annotations

import argparse
import copy
import importlib.util
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
PLUGINS_V2 = ROOT / "plugins-v2"
CHAIN_ID = "cn.swust.campus-v2"
VERSIONS = PLUGINS_V2 / CHAIN_ID
DEFAULT_HOST_FILE = ROOT.parent.parent / "lib" / "plugins" / "contracts" / "host_version.dart"

SEMVER_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
MANIFEST_KEYS = {
    "schemaVersion",
    "id",
    "name",
    "description",
    "functionType",
    "category",
    "version",
    "hostRange",
    "license",
    "permissions",
    "dependencies",
    "entry",
    "contributes",
    "features",
}
# 宿主 PluginManifest 自 0.3.x 起支持 requestBudget（1..200，缺省 16），
# 这里随宿主实现补齐；spec/schemas/plugin_manifest.schema.json 同步。
MANIFEST_KEYS.add("requestBudget")
NETWORK_CAPS = {"network.request", "browser.session"}
ENTRY_RE = re.compile(r"^[a-z0-9][a-z0-9._-]*\.json$")


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.regressions: list[str] = []
        self.warnings: list[str] = []
        self.notes: list[str] = []
        self.current_version: str | None = None
        self.frozen_versions: set[str] = set()

    def error(self, message: str) -> None:
        if self.current_version in self.frozen_versions:
            self.warnings.append(
                f"{message}（{self.current_version} 为已提交的历史版本，目录冻结不能原地修复；"
                "需要可用须以新版本重发）"
            )
        else:
            self.errors.append(message)

    def regression(self, message: str) -> None:
        self.regressions.append(message)

    def warn(self, message: str) -> None:
        self.warnings.append(message)

    def note(self, message: str) -> None:
        self.notes.append(message)


def parse_semver(text: str) -> tuple[int, int, int] | None:
    match = SEMVER_RE.fullmatch(str(text))
    if match is None:
        return None
    return (int(match[1]), int(match[2]), int(match[3]))


def semver_key(version: str) -> tuple[int, int, int]:
    parsed = parse_semver(version)
    if parsed is None:
        raise SystemExit(f"非法版本号：{version}")
    return parsed


def range_allows(host_range: str, version: tuple[int, int, int]) -> bool | None:
    """按宿主 SemVerRange 语义判定；范围非法时返回 None。"""
    text = host_range.strip()
    if not text:
        return None
    tests = []
    if text[0] in "^~":
        base = parse_semver(text[1:])
        if base is None:
            return None
        tests.append(lambda v, b=base: v >= b)
        if text[0] == "^":
            if base[0] > 0:
                upper = (base[0] + 1, 0, 0)
            elif base[1] > 0:
                upper = (0, base[1] + 1, 0)
            else:
                upper = (0, 0, base[2] + 1)
        else:
            upper = (base[0], base[1] + 1, 0)
        tests.append(lambda v, u=upper: v < u)
    else:
        for part in re.split(r"\s+", text):
            match = re.fullmatch(r"(>=|<=|>|<|=)?(.+)", part)
            if match is None:
                return None
            base = parse_semver(match.group(2))
            if base is None:
                return None
            operator = match.group(1) or "="
            if operator == ">=":
                tests.append(lambda v, b=base: v >= b)
            elif operator == "<=":
                tests.append(lambda v, b=base: v <= b)
            elif operator == ">":
                tests.append(lambda v, b=base: v > b)
            elif operator == "<":
                tests.append(lambda v, b=base: v < b)
            else:
                tests.append(lambda v, b=base: v == b)
    return all(test(version) for test in tests)


def schema_type_ok(value: object, expected: str) -> bool:
    if expected == "object":
        return isinstance(value, dict)
    if expected == "array":
        return isinstance(value, list)
    if expected == "string":
        return isinstance(value, str)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if expected == "null":
        return value is None
    return True


def check_schema(schema: dict, value: object, path: str, report: Report) -> None:
    """JSON Schema 子集校验：仅覆盖仓库 spec/schemas 实际用到的关键字。"""
    expected = schema.get("type")
    if isinstance(expected, str) and not schema_type_ok(value, expected):
        report.error(f"{path} 类型应为 {expected}")
        return
    if isinstance(expected, list) and not any(schema_type_ok(value, item) for item in expected):
        report.error(f"{path} 类型应为 {'/'.join(expected)}")
        return
    if "const" in schema and value != schema["const"]:
        report.error(f"{path} 必须为 {schema['const']!r}")
    if "enum" in schema and value not in schema["enum"]:
        report.error(f"{path}={value!r} 不在枚举 {schema['enum']} 内")
    if isinstance(value, str):
        if "pattern" in schema and re.fullmatch(schema["pattern"], value) is None:
            report.error(f"{path}={value!r} 不匹配 {schema['pattern']}")
        if "maxLength" in schema and len(value) > schema["maxLength"]:
            report.error(f"{path} 长度 {len(value)} 超过 {schema['maxLength']}")
        if "minLength" in schema and len(value) < schema["minLength"]:
            report.error(f"{path} 长度 {len(value)} 小于 {schema['minLength']}")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            report.error(f"{path}={value} 小于 {schema['minimum']}")
        if "maximum" in schema and value > schema["maximum"]:
            report.error(f"{path}={value} 大于 {schema['maximum']}")
    if isinstance(value, list):
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            report.error(f"{path} 项数 {len(value)} 超过 {schema['maxItems']}")
        if "minItems" in schema and len(value) < schema["minItems"]:
            report.error(f"{path} 项数 {len(value)} 小于 {schema['minItems']}")
        if schema.get("uniqueItems"):
            encoded = [json.dumps(item, ensure_ascii=False, sort_keys=True) for item in value]
            if len(set(encoded)) != len(encoded):
                report.error(f"{path} 存在重复项")
        item_schema = schema.get("items")
        if isinstance(item_schema, dict):
            for index, item in enumerate(value):
                check_schema(item_schema, item, f"{path}[{index}]", report)
    if isinstance(value, dict):
        for key in schema.get("required", []):
            if key not in value:
                report.error(f"{path} 缺少必填字段 {key}")
        properties = schema.get("properties", {})
        if properties:
            for key, item in value.items():
                if key in properties:
                    check_schema(properties[key], item, f"{path}.{key}", report)
        extra = schema.get("additionalProperties", True)
        if extra is False:
            unknown = sorted(set(value) - set(properties))
            if unknown:
                report.error(f"{path} 含未声明字段：{', '.join(unknown)}")
        elif isinstance(extra, dict):
            for key, item in value.items():
                if key not in properties:
                    check_schema(extra, item, f"{path}.{key}", report)


def read_json(path: pathlib.Path, report: Report, label: str) -> dict | None:
    if not path.is_file():
        report.error(f"{label} 缺失：{path.relative_to(ROOT)}")
        return None
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001 - 直接呈现解析错误
        report.error(f"{label} 不是合法 JSON：{exc}")
        return None
    if not isinstance(document, dict):
        report.error(f"{label} 顶层须为对象")
        return None
    return document


def build_scripts() -> dict[str, dict]:
    scripts: dict[str, dict] = {}
    for path in sorted(TOOLS.glob("build_v2_*.py")):
        text = path.read_text(encoding="utf-8")
        dst = re.search(r'DST_VERSION\s*=\s*"([^"]+)"', text)
        src = re.search(r'EXPECTED_SRC\s*=\s*"([^"]+)"', text)
        host = re.search(r'HOST_RANGE\s*=\s*"([^"]+)"', text)
        if dst is None or src is None:
            continue
        modules = re.findall(r'_load_module\(\s*"([^"]+)"\s*,\s*"([^"]+)"', text)
        scripts[dst.group(1)] = {
            "path": path,
            "src": src.group(1),
            "host": host.group(1) if host else None,
            "modules": modules,
        }
    return scripts


def version_dirs(lo: tuple[int, int, int] | None, hi: tuple[int, int, int] | None) -> list[str]:
    versions = []
    for path in VERSIONS.iterdir():
        if not path.is_dir():
            continue
        parsed = parse_semver(path.name)
        if parsed is None:
            continue
        if lo is not None and parsed < lo:
            continue
        if hi is not None and parsed > hi:
            continue
        versions.append(path.name)
    return sorted(versions, key=semver_key)


def load_document(version: str, name: str) -> dict | None:
    path = VERSIONS / version / name
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:  # noqa: BLE001 - 由主流程报告
        return None


def check_manifest(
    version: str,
    manifest: dict,
    schema: dict | None,
    report: Report,
) -> None:
    label = f"{CHAIN_ID}@{version} manifest"
    if manifest.get("id") != CHAIN_ID:
        report.error(f"{label} id 应为 {CHAIN_ID}，实际 {manifest.get('id')!r}")
    if manifest.get("version") != version:
        report.error(f"{label} version 应为 {version}，实际 {manifest.get('version')!r}")
    unknown = sorted(set(manifest) - MANIFEST_KEYS)
    if unknown:
        report.error(f"{label} 含宿主不认识的字段：{', '.join(unknown)}")
    if schema is not None:
        check_schema(schema, manifest, f"manifest[{version}]", report)

    permissions = manifest.get("permissions")
    if isinstance(permissions, list):
        for index, permission in enumerate(permissions):
            if not isinstance(permission, dict):
                continue
            capability = permission.get("capability")
            origins = permission.get("origins") or []
            if capability in NETWORK_CAPS and not origins:
                report.error(f"{label} permissions[{index}] {capability} 必须声明 HTTPS 源")
            if capability not in NETWORK_CAPS and origins:
                report.error(f"{label} permissions[{index}] {capability} 不得声明网络源")

    contributes = manifest.get("contributes")
    if isinstance(contributes, list):
        if not contributes:
            report.error(f"{label} contributes 不得为空数组")
        seen: set[str] = set()
        school_profiles = 0
        for index, item in enumerate(contributes):
            if not isinstance(item, dict):
                continue
            slot = item.get("slot")
            if isinstance(slot, str) and re.fullmatch(r"[a-z][a-zA-Z0-9]*(\.[a-z][a-zA-Z0-9]*)+", slot) is None:
                report.error(f"{label} contributes[{index}].slot 格式无效：{slot!r}")
            if slot == "school.profile":
                school_profiles += 1
                if school_profiles > 1:
                    report.error(f"{label} 只能声明一份 school.profile")
                if "profile" not in item:
                    report.error(f"{label} contributes[{index}] school.profile 缺少 profile")
                if "flow" in item or "view" in item:
                    report.error(f"{label} contributes[{index}] school.profile 不接受 flow/view")
            else:
                if "flow" not in item or "view" not in item:
                    report.error(f"{label} contributes[{index}] 缺少 flow/view")
                if "profile" in item:
                    report.error(f"{label} contributes[{index}].profile 仅 school.profile 支持")
            contribution_id = item.get("id")
            if isinstance(contribution_id, str):
                if not re.fullmatch(r"[a-z][a-zA-Z0-9_.-]{0,63}", contribution_id):
                    report.error(f"{label} contributes[{index}].id 格式无效：{contribution_id!r}")
                if contribution_id in seen:
                    report.error(f"{label} contributes id 重复：{contribution_id}")
                seen.add(contribution_id)

    for entry_key in ("flows", "views"):
        entry = (manifest.get("entry") or {}).get(entry_key)
        if not isinstance(entry, str) or ENTRY_RE.fullmatch(entry) is None:
            report.error(f"{label} entry.{entry_key} 须为包内相对 JSON 文件")
        elif not (VERSIONS / version / entry).is_file():
            report.error(f"{label} entry.{entry_key} 指向的文件不存在：{entry}")

    host_range = manifest.get("hostRange")
    if isinstance(host_range, str) and range_allows(host_range, (0, 0, 0)) is None:
        report.error(f"{label} hostRange 无法按宿主语法解析：{host_range!r}")


def host_protocol_version(path: pathlib.Path, report: Report) -> str | None:
    if not path.is_file():
        report.note(f"未找到宿主协议文件 {path}，跳过协议兼容判定")
        return None
    match = re.search(r"kHostProtocolVersion\s*=\s*'([^']+)'", path.read_text(encoding="utf-8"))
    if match is None:
        report.warn(f"{path} 中未找到 kHostProtocolVersion")
        return None
    return match.group(1)


def host_flow_operations(path: pathlib.Path, report: Report) -> set[str] | None:
    if not path.is_file():
        report.note(f"未找到宿主 flow 运行时 {path}，跳过 op 白名单校验")
        return None
    text = path.read_text(encoding="utf-8")
    operations: set[str] = set()
    for constant in ("kFlowOperationsV1", "kFlowOperationsV2"):
        match = re.search(rf"{constant}\s*=\s*\{{(.*?)\}};", text, re.S)
        if match is not None:
            operations |= set(re.findall(r"'([a-z_]+)'", match.group(1)))
    if not operations:
        report.warn(f"{path} 中未解析出 flow op 集合")
        return None
    return operations


def host_view_types(path: pathlib.Path, report: Report) -> set[str] | None:
    if not path.is_file():
        report.note(f"未找到宿主视图运行时 {path}，跳过节点类型校验")
        return None
    types = set(re.findall(r"case '([a-zA-Z]+)':", path.read_text(encoding="utf-8")))
    if not types:
        report.warn(f"{path} 中未解析出视图节点类型")
        return None
    return types | {"text", "list", "card", "menu"}


def check_flows(version: str, document: dict, operations: set[str] | None, report: Report) -> None:
    label = f"{CHAIN_ID}@{version} flows.json"
    if document.get("schemaVersion") not in (1, 2):
        report.error(f"{label} schemaVersion 须为 1 或 2")
    unknown_keys = sorted(set(document) - {"schemaVersion", "flows"})
    if unknown_keys:
        report.error(f"{label} 顶层含未知字段：{', '.join(unknown_keys)}")
    flows = document.get("flows")
    if not isinstance(flows, dict) or not flows:
        report.error(f"{label} flows 须为非空对象")
        return
    for name, flow in flows.items():
        if not isinstance(flow, dict):
            report.error(f"{label} flows.{name} 须为对象")
            continue
        steps = flow.get("steps")
        if not isinstance(steps, list) or not steps:
            report.error(f"{label} flows.{name}.steps 须为非空数组")
            continue
        seen: set[str] = set()
        for index, step in enumerate(steps):
            if not isinstance(step, dict):
                report.error(f"{label} flows.{name}.steps[{index}] 须为对象")
                continue
            step_id = step.get("id")
            if not isinstance(step_id, str) or not step_id:
                report.error(f"{label} flows.{name}.steps[{index}] 缺少 id")
            elif step_id in seen:
                report.error(f"{label} flows.{name} 步骤 id 重复：{step_id}")
            else:
                seen.add(step_id)
            operation = step.get("op")
            if not isinstance(operation, str) or not operation:
                report.error(f"{label} flows.{name}.steps[{index}] 缺少 op")
            elif operations is not None and operation not in operations:
                report.error(
                    f"{label} flows.{name}.steps[{index}] op={operation} 不在宿主支持的 op 集合内"
                )


def check_views(version: str, document: dict, node_types: set[str] | None, report: Report) -> None:
    label = f"{CHAIN_ID}@{version} views.json"
    if document.get("schemaVersion") not in (1, 2):
        report.error(f"{label} schemaVersion 须为 1 或 2")
    unknown_keys = sorted(set(document) - {"schemaVersion", "pages"})
    if unknown_keys:
        report.error(f"{label} 顶层含未知字段：{', '.join(unknown_keys)}")
    pages = document.get("pages")
    if not isinstance(pages, dict) or not pages:
        report.error(f"{label} pages 须为非空对象")
        return
    for name, page in pages.items():
        if not isinstance(page, dict):
            report.error(f"{label} pages.{name} 须为对象")
            continue
        if "title" not in page or not isinstance(page.get("title"), (str, dict)):
            report.error(f"{label} pages.{name}.title 须为文本或值引用对象")
        root = page.get("root")
        if not isinstance(root, dict) or not isinstance(root.get("type"), str):
            report.error(f"{label} pages.{name}.root 须为带 type 的对象")
            continue
        if node_types is not None and root["type"] not in node_types:
            report.error(f"{label} pages.{name}.root.type={root['type']} 不在宿主节点类型内")


def check_build(
    version: str,
    entry: dict | None,
    host: str | None,
    manifest: dict,
    report: Report,
    run_build: bool,
    toolchain_start: tuple[int, int, int] | None,
) -> None:
    label = f"{CHAIN_ID}@{version}"
    if entry is None:
        if toolchain_start is not None and semver_key(version) < toolchain_start:
            report.note(
                f"{label} 早于可审计生成链起点 {'.'.join(map(str, toolchain_start))}，不要求生成脚本"
            )
        else:
            report.error(f"{label} 缺少生成脚本 tools/build_v2_{version.replace('.', '_')}.py")
        return
    script = entry["path"]
    if entry["src"] != VERSIONS.name and not (VERSIONS / entry["src"]).is_dir():
        report.error(f"{label} 生成脚本来版本目录不存在：{entry['src']}")
    declared = manifest.get("hostRange")
    if entry["host"] and declared and entry["host"] != declared:
        report.error(
            f"{label} hostRange 与生成脚本不一致：manifest={declared!r} script={entry['host']!r}"
        )
    for _, filename in entry["modules"]:
        if not (TOOLS / filename).is_file():
            report.error(f"{label} 引用的补丁脚本缺失：{filename}")
    if not run_build:
        return
    result = subprocess.run(
        [sys.executable, str(script), "--check"],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode != 0:
        tail = (result.stdout + result.stderr).strip().splitlines()[-3:]
        report.error(f"{label} 无法由 {entry['src']} 幂等复现：{' / '.join(tail)}")


def load_module(name: str, path: pathlib.Path):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"无法加载 {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_patch_idempotency(version: str, entry: dict, report: Report) -> None:
    label = f"{CHAIN_ID}@{version}"
    for module_name, filename in entry["modules"]:
        path = TOOLS / filename
        if not path.is_file():
            continue
        target_name = "views.json" if "views" in filename else "flows.json" if "flows" in filename else None
        if target_name is None:
            continue
        document = load_document(version, target_name)
        if document is None:
            report.error(f"{label} 无 {target_name}，无法验证补丁 {filename} 的幂等性")
            continue
        try:
            module = load_module(f"_idem_{version.replace('.', '_')}_{module_name}", path)
            once = copy.deepcopy(document)
            module.apply(once)
        except SystemExit:
            continue
        except Exception as exc:  # noqa: BLE001 - 补丁异常即失败
            report.error(f"{label} 补丁 {filename} 在原始文档上抛错：{exc}")
            continue
        try:
            twice = copy.deepcopy(once)
            module.apply(twice)
        except SystemExit:
            continue
        except Exception:  # noqa: BLE001 - 二次应用抛任意异常视为有守卫
            continue
        if json.dumps(once, sort_keys=True, ensure_ascii=False) == json.dumps(
            twice, sort_keys=True, ensure_ascii=False
        ):
            report.warn(f"{label} 补丁 {filename} 无重复应用守卫（二次应用未报错，但输出不变）")
        else:
            report.error(f"{label} 补丁 {filename} 非幂等：二次应用改变了输出")


def check_chain_regressions(
    versions: list[str],
    scripts: dict[str, dict],
    report: Report,
) -> None:
    parents = {version: scripts[version]["src"] for version in versions if version in scripts}
    if not versions:
        return

    def ancestry(version: str) -> list[str]:
        chain = []
        cursor = version
        guard = set()
        while cursor in parents and cursor not in guard:
            guard.add(cursor)
            cursor = parents[cursor]
            chain.append(cursor)
        return chain

    heads = [
        version
        for version in versions
        if not any(parents.get(other) == version for other in versions)
    ]
    for version in versions:
        siblings = [other for other in versions if parents.get(other) == parents.get(version) and other != version]
        if siblings:
            report.note(
                f"{CHAIN_ID}@{version} 与 {', '.join(siblings)} 共用基线 "
                f"{parents.get(version, '（早于生成链）')}（分支生成）"
            )
        parent = parents.get(version)
        older = [other for other in versions if semver_key(other) < semver_key(version)]
        if parent is not None and older and parent != older[-1]:
            report.warn(
                f"{CHAIN_ID}@{version} 由 {parent} 派生，而链上紧邻的旧版本是 {older[-1]}；"
                f"{parent} 之后的切片不会自动进入 {version}"
            )

    for slave in versions:
        parent = parents.get(slave)
        if parent is None:
            continue
        ancestor_versions = set(ancestry(slave))
        if parent in ancestor_versions:
            ancestor_versions.discard(parent)
        lost_for_head: dict[str, list[str]] = {}
        for head in heads:
            if semver_key(head) <= semver_key(slave):
                continue
            if head == slave or head in ancestry(slave):
                continue
            if slave in ancestry(head):
                continue
            for kind, filename, key in (
                ("页面", "views.json", "pages"),
                ("流程", "flows.json", "flows"),
            ):
                changed = load_document(slave, filename)
                base = load_document(parent, filename)
                target = load_document(head, filename)
                if not changed or not base or not target:
                    continue
                changed_items = changed.get(key) or {}
                base_items = base.get(key) or {}
                target_items = target.get(key) or {}
                for name, value in changed_items.items():
                    if name not in base_items or name not in target_items:
                        continue
                    if json.dumps(value, sort_keys=True, ensure_ascii=False) == json.dumps(
                        base_items[name], sort_keys=True, ensure_ascii=False
                    ):
                        continue
                    if json.dumps(target_items[name], sort_keys=True, ensure_ascii=False) == json.dumps(
                        base_items[name], sort_keys=True, ensure_ascii=False
                    ):
                        lost_for_head.setdefault(head, []).append(f"{kind}:{name}")
        for head, lost in lost_for_head.items():
            report.regression(
                f"{CHAIN_ID}@{slave} 相对 {parent} 改动的 {', '.join(sorted(lost))} "
                f"在 {head} 中回退为 {parent} 的内容（{head} 不经 {slave} 派生）"
            )


def check_verifiers(
    versions: list[str],
    report: Report,
    toolchain_start: tuple[int, int, int] | None,
) -> None:
    for version in versions:
        if toolchain_start is not None and semver_key(version) < toolchain_start:
            continue
        major, minor, patch = version.split(".")
        prefix = f"verify_v2_{major}_{minor}_{patch}"
        matches = sorted(TOOLS.glob(f"{prefix}*.dart")) + sorted(TOOLS.glob(f"{prefix}*.py"))
        if not matches:
            report.error(f"{CHAIN_ID}@{version} 缺少验证器 tools/{prefix}*.dart")
            continue
        text = "\n".join(path.read_text(encoding="utf-8", errors="replace") for path in matches)
        referenced = set(
            re.findall(
                r"plugins-v2/cn\.swust\.campus-v2/(\d+\.\d+\.\d+)",
                text.replace("\\\\", "/").replace("\\", "/"),
            )
        )
        for target in sorted(referenced):
            if not (VERSIONS / target).is_dir():
                report.error(
                    f"{CHAIN_ID}@{version} 验证器引用了不存在的版本目录 {target}"
                )


def check_verifier_modes(
    versions: list[str],
    report: Report,
    toolchain_start: tuple[int, int, int] | None,
) -> None:
    """验证器有两种合法形态：flutter test 文件，或 dart run 且带目标目录参数。"""
    checked: set[str] = set()
    skipped = 0
    for version in versions:
        if toolchain_start is not None and semver_key(version) < toolchain_start:
            continue
        if version in report.frozen_versions:
            skipped += 1
            continue
        checked.add(f"verify_v2_{version.replace('.', '_')}")
    if skipped:
        report.note(f"{skipped} 个已提交历史版本的验证器入口形态未复查（目录冻结）")
    for path in sorted(TOOLS.glob("verify_v2_*.dart")):
        if not any(path.name.startswith(prefix) for prefix in checked):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        header = "\n".join(text.splitlines()[:12])
        script_mode = re.search(r"Future<void>\s+main\(List<String>", text) is not None
        test_mode = re.search(r"^void main\(\)", text, re.M) is not None
        if script_mode == test_mode:
            report.error(
                f"{path.name} 入口形态不明确（脚本式={script_mode} 测试式={test_mode}），"
                "须为 flutter test 的 void main() 或 dart run 的 main(List<String>)"
            )
            continue
        if script_mode:
            if "dart run" not in header:
                report.error(
                    f"{path.name} 是脚本式验证器，头部未写明 `dart run ... <plugin-dir>` 调用方式"
                )
            if "flutter_test" in text:
                report.error(f"{path.name} 是脚本式验证器但引用了 flutter_test，dart run 下无法加载")
        else:
            if "flutter test" not in header:
                report.warn(f"{path.name} 头部未写明 `flutter test` 调用方式")
            if "flutter_test" not in text:
                report.error(f"{path.name} 是测试式验证器但未引用 flutter_test")


def check_repo_hygiene(report: Report) -> None:
    catalog_path = ROOT / "catalog.json"
    if catalog_path.is_file():
        try:
            catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            report.error(f"catalog.json 不是合法 JSON：{exc}")
            catalog = {}
        for plugin in catalog.get("plugins", []):
            if plugin.get("id") == CHAIN_ID:
                version = str(plugin.get("version", ""))
                published = PLUGINS_V2 / CHAIN_ID / version
                missing = [
                    name
                    for name in ("plugin.gnplugin", "plugin.sig.json", "publisher.json")
                    if not (published / name).is_file()
                ]
                if missing:
                    report.error(
                        f"catalog.json 收录 {CHAIN_ID}@{version}，但目录缺 {', '.join(missing)}；"
                        "未签名版本不得进入目录"
                    )
    for path in sorted(PLUGINS_V2.rglob("signing-key.json")):
        report.error(f"私钥材料不得入库：{path.relative_to(ROOT)}")


def check_frozen_history(versions: list[str], report: Report) -> None:
    """历史版本目录一经提交即冻结：改动会改变 digest 与已签包的对应关系。"""
    if not versions:
        return
    head = versions[-1]
    try:
        result = subprocess.run(
            ["git", "-C", str(ROOT), "status", "--porcelain", "--", "plugins-v2"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
    except FileNotFoundError:
        report.note("未找到 git，跳过历史目录冻结检查")
        return
    if result.returncode != 0:
        report.note("当前不是 git 工作区，跳过历史目录冻结检查")
        return
    pattern = re.compile(r"plugins-v2/[^/]+/(\d+\.\d+\.\d+)/")
    for line in result.stdout.splitlines():
        code = line[:2]
        status = code.strip()
        path = line[3:].strip()
        if status in ("", "??"):
            continue
        if "A" in code or not any(flag in code for flag in ("M", "D", "R", "T")):
            continue
        match = pattern.search(path)
        if match is None:
            continue
        version = match.group(1)
        if version == head:
            continue
        report.error(
            f"{CHAIN_ID}@{version} 属历史版本却被改动（{status} {path}）；"
            "历史目录必须冻结，改动会改变 digest 并让已签包失效"
        )


def tracked_versions() -> set[str]:
    """返回已提交进 git 的版本目录，用于区分冻结历史与在建切片。"""
    try:
        result = subprocess.run(
            ["git", "-C", str(ROOT), "ls-files", "plugins-v2"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
    except FileNotFoundError:
        return set()
    if result.returncode != 0:
        return set()
    pattern = re.compile(r"plugins-v2/[^/]+/(\d+\.\d+\.\d+)/")
    return {match.group(1) for line in result.stdout.splitlines() if (match := pattern.search(line))}


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--from", dest="lo", default=None, help="起始版本，含")
    parser.add_argument("--to", dest="hi", default=None, help="结束版本，含")
    parser.add_argument("--skip-build", action="store_true", help="跳过生成脚本 --check 复现")
    parser.add_argument("--allow-regression", action="store_true", help="分支回退只报告不失败")
    parser.add_argument("--no-git", action="store_true", help="跳过历史版本目录冻结检查")
    parser.add_argument("--host-file", default=str(DEFAULT_HOST_FILE), help="宿主协议版本文件")
    parser.add_argument(
        "--verifiers-from",
        dest="verifiers_from",
        default="0.5.0",
        help=("验证器覆盖起点（含）：早期版本在发布时已各自验收，历史目录不再为"
              "每个版本补验证器，缺验证器只在该起点之后算错误"),
    )
    args = parser.parse_args()

    if not VERSIONS.is_dir():
        print(f"ERROR 找不到版本链目录 {VERSIONS}")
        return 1
    lo = semver_key(args.lo) if args.lo else None
    hi = semver_key(args.hi) if args.hi else None
    versions = version_dirs(lo, hi)
    if not versions:
        print("ERROR 指定范围内没有版本目录")
        return 1

    report = Report()
    scripts = build_scripts()
    toolchain_start = min((semver_key(version) for version in scripts), default=None)
    if not args.no_git:
        report.frozen_versions = tracked_versions() - {versions[-1]}
    schema_path = ROOT / "spec" / "schemas" / "plugin_manifest.schema.json"
    schema = None
    if schema_path.is_file():
        try:
            schema = json.loads(schema_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            report.error(f"plugin_manifest.schema.json 不是合法 JSON：{exc}")
    else:
        report.warn("缺少 spec/schemas/plugin_manifest.schema.json，跳过 schema 校验")

    host = host_protocol_version(pathlib.Path(args.host_file), report)
    host_semver = parse_semver(host) if host else None
    # host_file 指到 lib/plugins/contracts/host_version.dart，而 flow/views 运行时在
    # lib/plugins/runtime/ 下：两者必须解耦，否则 op 白名单与节点类型两道门会退化成
    # 「找不到 → 跳过」，只剩最弱的协议门在生效（且只打 NOTE 不报错）。
    runtime_dir = pathlib.Path(args.host_file).parent.parent / "runtime"
    operations = host_flow_operations(runtime_dir / "declarative_flow.dart", report)
    node_types = host_view_types(runtime_dir / "declarative_views_v2.dart", report)
    for version in versions:
        report.current_version = version
        directory = VERSIONS / version
        for name in ("manifest.json", "flows.json", "views.json"):
            if not (directory / name).is_file():
                report.error(f"{CHAIN_ID}@{version} 缺少 {name}")
        manifest = read_json(directory / "manifest.json", report, f"{CHAIN_ID}@{version} manifest")
        flows = read_json(directory / "flows.json", report, f"{CHAIN_ID}@{version} flows")
        views = read_json(directory / "views.json", report, f"{CHAIN_ID}@{version} views")
        if flows is not None:
            check_flows(version, flows, operations, report)
        if views is not None:
            check_views(version, views, node_types, report)
        if manifest is None:
            continue
        check_manifest(version, manifest, schema, report)
        entry = scripts.get(version)
        if entry is not None:
            check_build(
                version,
                entry,
                host,
                manifest,
                report,
                run_build=not args.skip_build,
                toolchain_start=toolchain_start,
            )
            check_patch_idempotency(version, entry, report)
        else:
            check_build(
                version,
                None,
                host,
                manifest,
                report,
                run_build=False,
                toolchain_start=toolchain_start,
            )
        if host_semver is not None:
            declared = manifest.get("hostRange")
            if isinstance(declared, str):
                allowed = range_allows(declared, host_semver)
                if allowed is False:
                    if version == versions[-1]:
                        report.error(
                            f"{CHAIN_ID}@{version} 是链头，hostRange {declared!r} 不含当前宿主协议 "
                            f"{host}，制品无法在当前宿主安装"
                        )
                    else:
                        report.note(
                            f"{CHAIN_ID}@{version} hostRange {declared!r} 不含当前宿主协议 {host}；"
                            "历史版本按其生成时的协议声明冻结，不作为链头安装门禁"
                        )

    report.current_version = None
    check_chain_regressions(versions, scripts, report)
    verifiers_cutoff = semver_key(args.verifiers_from) if args.verifiers_from else None
    check_verifiers(
        versions,
        report,
        verifiers_cutoff
        if toolchain_start is None
        else max(toolchain_start, verifiers_cutoff or (0, 0, 0)),
    )
    check_verifier_modes(versions, report, toolchain_start)
    check_repo_hygiene(report)
    if not args.no_git:
        check_frozen_history(versions, report)

    for message in report.notes:
        print(f"NOTE {message}")
    for message in report.warnings:
        print(f"WARN {message}")
    for message in report.regressions:
        print(f"REGRESSION {message}")
    for message in report.errors:
        print(f"ERROR {message}")
    print(
        f"v2 chain {versions[0]}..{versions[-1]} versions={len(versions)} "
        f"errors={len(report.errors)} regressions={len(report.regressions)} warnings={len(report.warnings)}"
    )
    if report.errors:
        print("FAILED")
        return 1
    if report.regressions and not args.allow_regression:
        print("FAILED（分支回退，确认为预期后加 --allow-regression）")
        return 1
    print("OK v2 chain validated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
