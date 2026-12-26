#!/usr/bin/env python3
"""从 0.1.58 派生 0.1.59：G-43 成绩搜索 trim + 大小写不敏感 contains。

v5.1.1 的成绩搜索口径是 ``courseName.toLowerCase().contains(query.trim().toLowerCase())``；
0.1.58 的 ``setGradeFilters.sgfQuery`` 仍用宿主 ``filter_list.containsVar``，
只做原样包含（``trimVar`` 只修参考值），因此英文课程名大小写不同会漏匹配。

本脚本只替换 ``setGradeFilters`` 的关键词段，使用现有协议能力拼出等价语义：

1. ``sgfQueryTrim59``：用 ``extract`` 正则 ``^\\s*([\\s\\S]*?)\\s*$`` 取 trim 后的查询；
2. ``sgfQueryMap59``：把每行映射成 ``id\\u0001query\\u0001courseName``；
3. ``sgfQueryHits59``：``match_records(caseSensitive:false)`` 用静态正则和命名组
   反向引用判断 courseName 是否包含 query（大小写不敏感，含 Unicode 中文原样匹配）；
4. ``sgfQueryHitIds59``：从命中记录提取 id；
5. ``sgfQuery``：按 id 集合过滤原始行，保持原序。

空查询/纯空白查询会得到空 query，静态正则退化为“匹配所有行”，与 v5.1.1 的中性态一致。
其余 flow、views、manifest 非版本字段、权限、contributes 均沿用 0.1.58。

派生与幂等：

* 输入固定为 ``0.1.58``；重复执行生成相同 ``manifest.json`` / ``flows.json`` /
  ``views.json`` 字节（views 原字节复制，flows 仅替换固定关键词段）；
* ``--check`` 不写目标目录，只在临时目录重算并逐文件比较；
* ``0.1.58`` 与 ``0.1.59`` 的 views 逐字节一致；flows 仅 ``setGradeFilters`` 不同。

非目标：不改 ``refreshAcademics`` / ``setGradeSemester`` / 其它 flow、不改视图、
不改 0.1.57/0.1.58、不访问网络或真实数据。

用法::

    python third_party/swust_plugins_repo/tools/build_v2_0_1_59.py
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
VERSIONS = REPO / "plugins-v2" / "cn.swust.campus-v2"
DEFAULT_SRC = "0.1.58"
DST_VERSION = "0.1.59"

GRADE_FILTER_FLOW = "setGradeFilters"
QUERY_STEP = "sgfQuery"
QUERY_SEED_STEP = "sgfSeedQuery"
SORT_STEP = "sgfSortRows"

# 控制字符作为 id/query/courseName 的分隔符；用户搜索词几乎不会包含它。
SEP = "\u0001"


def load(src: Path, name: str) -> dict:
    return json.loads((src / name).read_text(encoding="utf-8"))


def dump(dst: Path, document: dict, name: str) -> None:
    text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
    (dst / name).write_text(text, encoding="utf-8", newline="\n")


def resolve_dir(value: str) -> Path:
    candidate = Path(value).expanduser()
    return candidate if candidate.is_dir() else VERSIONS / value


def query_steps() -> list[dict]:
    """用现有 flow 能力实现 trim + case-insensitive contains。"""

    pattern = (
        "^(?<id>[^\\u0001]*)\\u0001(?<q>[\\s\\S]*?)\\u0001"
        "(?:(?!\\u0001)[\\s\\S])*?\\k<q>(?:(?!\\u0001)[\\s\\S])*$"
    )
    return [
        {
            "id": "sgfQueryTrim59",
            "op": "extract",
            "input": "gradeQuerySafe",
            "format": "regex",
            "pattern": "^\\s*([\\s\\S]*?)\\s*$",
            "group": 1,
            "optional": True,
            "default": "",
            "saveAs": "gradeQueryTrim59",
        },
        {
            "id": "sgfQueryMap59",
            "op": "map_records",
            "input": "gradeRowsTyped",
            "saveAs": "gradeQueryMap59",
            "skipNonMapItems": True,
            "fields": {
                "id": {"path": "id", "type": "string", "default": ""},
                "courseName": {
                    "path": "courseName",
                    "type": "string",
                    "default": "",
                },
                "searchText": {
                    "value": (
                        "{{id}}" + SEP + "{{gradeQueryTrim59}}" + SEP + "{{courseName}}"
                    ),
                    "type": "string",
                    "default": "",
                },
            },
        },
        {
            "id": "sgfQueryHits59",
            "op": "match_records",
            "input": "gradeQueryMap59",
            "itemPath": "searchText",
            "pattern": pattern,
            "caseSensitive": False,
            "multiLine": False,
            "max": 2000,
            "allowEmpty": True,
            "saveAs": "gradeQueryHits59",
        },
        {
            "id": "sgfQueryHitIds59",
            "op": "map_records",
            "input": "gradeQueryHits59",
            "saveAs": "gradeQueryHitIds59",
            "skipNonMapItems": True,
            "fields": {
                "value": {"path": "id", "type": "string", "default": ""}
            },
        },
        {
            "id": QUERY_STEP,
            "op": "filter_list",
            "input": "gradeRowsTyped",
            "field": "id",
            "inFieldVar": "gradeQueryHitIds59",
            "inField": "value",
            "saveAs": "gradeFilteredRows",
        },
    ]


def patch_manifest(document: dict) -> None:
    document["version"] = DST_VERSION
    document["hostRange"] = ">=1.7.0 <2.0.0"
    document["description"] = (
        "0.1.59：成绩搜索切片；setGradeFilters 的关键词匹配改为 trim + "
        "大小写不敏感 contains，其余流程与视图沿用 0.1.58。"
    )
    features = document.get("features")
    if not isinstance(features, list) or not features:
        raise SystemExit("manifest 缺少 features 数组")
    merged = (
        "成绩筛选/洞察/明细计数、考试卡紧凑行、成绩行标签；"
        "范围/默认原序实时链路；搜索 trim+大小写不敏感"
    )
    if len(features) >= 20:
        features[-1] = merged
    else:
        features.append(merged)
    if len(features) > 20:
        raise SystemExit(f"features 超过 20 项（{len(features)}）")
    if any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 存在超过 80 字的条目")
    document["features"] = features


def patch_flow(flow: dict) -> None:
    steps = flow.get("steps")
    if not isinstance(steps, list) or not steps:
        raise SystemExit(f"{GRADE_FILTER_FLOW} 缺少 steps")
    ids = [step.get("id") for step in steps]
    if QUERY_STEP not in ids:
        raise SystemExit(f"{GRADE_FILTER_FLOW} 缺少 {QUERY_STEP}")
    if ids.count(QUERY_STEP) != 1:
        raise SystemExit(f"{GRADE_FILTER_FLOW} 的 {QUERY_STEP} 不唯一")
    if QUERY_SEED_STEP not in ids or SORT_STEP not in ids:
        raise SystemExit(f"{GRADE_FILTER_FLOW} 缺少查询种子或排序步骤")
    index = ids.index(QUERY_STEP)
    old = steps[index]
    if (
        old.get("field") != "courseName"
        or old.get("containsVar") != "gradeQuerySafe"
        or old.get("trimVar") is not True
        or old.get("optionalVars") is not True
        or old.get("saveAs") != "gradeFilteredRows"
    ):
        raise SystemExit(f"{QUERY_STEP} 结构与 0.1.58 基线不一致：{old}")
    if ids.index(QUERY_SEED_STEP) > index or ids.index(SORT_STEP) < index:
        raise SystemExit("关键词段位置不在 seed 与 sort 之间")
    steps[index : index + 1] = query_steps()
    flow["steps"] = steps


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from", dest="source", default=DEFAULT_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument(
        "--check",
        action="store_true",
        help="不写目标目录，只在临时目录重算并逐文件比较",
    )
    args = parser.parse_args()

    src = resolve_dir(args.source)
    dst = Path(args.dst).resolve() if args.dst else VERSIONS / DST_VERSION
    if not src.is_dir():
        raise SystemExit(f"缺少基线目录 {src}")
    source_manifest = load(src, "manifest.json")
    if source_manifest.get("version") != DEFAULT_SRC:
        raise SystemExit(
            f"基线版本应为 {DEFAULT_SRC}，实际 {source_manifest.get('version')}"
        )
    if source_manifest.get("hostRange") != ">=1.7.0 <2.0.0":
        raise SystemExit(
            "基线 hostRange 应为 >=1.7.0 <2.0.0，"
            f"实际 {source_manifest.get('hostRange')}"
        )

    manifest = load(src, "manifest.json")
    flows = load(src, "flows.json")
    flow_map = flows.get("flows")
    if not isinstance(flow_map, dict) or GRADE_FILTER_FLOW not in flow_map:
        raise SystemExit(f"基线缺少 {GRADE_FILTER_FLOW}")
    patch_manifest(manifest)
    patch_flow(flow_map[GRADE_FILTER_FLOW])

    def write_output(target: Path) -> None:
        target.mkdir(parents=True, exist_ok=True)
        dump(target, manifest, "manifest.json")
        dump(target, flows, "flows.json")
        shutil.copyfile(src / "views.json", target / "views.json")

    if args.check:
        if not dst.is_dir():
            raise SystemExit(f"--check 目标不存在：{dst}")
        with tempfile.TemporaryDirectory(prefix="gridnova-v59-") as tmp:
            candidate = Path(tmp)
            write_output(candidate)
            for name in ("manifest.json", "flows.json", "views.json"):
                if (dst / name).read_bytes() != (candidate / name).read_bytes():
                    raise SystemExit(f"{name} 与从 {src.name} 重算结果不一致")
        print(f"check ok: {dst} 可由 {src.name} 幂等复现")
        return

    write_output(dst)
    print(f"built {dst}")


if __name__ == "__main__":
    main()
