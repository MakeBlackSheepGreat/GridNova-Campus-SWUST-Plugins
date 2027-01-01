#!/usr/bin/env python3
"""Build 0.1.110 from frozen 0.1.109（综合页改二级菜单 + 两个二级页）。

真机上综合页是一长串卡片直铺：校历 1 行、教务服务 5 行、「常用教务与校园系统」7 行、
统一认证 1 行，后面还接着特色培养 / 校园班车 / 校园电话 / 校园设施的整块内联卡片。
本版把 managedSections 收成两个二级菜单分组（校历与学业 3 行、教务数据 1 行），每行
统一成 `panel tone:card / radius 13` 的行卡，原来的教务服务 5 行与常用教务系统 3 行
原样搬进新页 `hubJwServices` / `hubJwSystems`（URL、badge、文案一字未改）。

只动 views：`flows.json` 必须与 0.1.109 逐字节相同——生成脚本里断言，字面不符即失败。
没有用到任何新宿主字段，`hostRange` 保持 `>=1.39.0 <2.0.0` 不变。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_110.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_110.py --check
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
EXPECTED_SRC = "0.1.109"
DST_VERSION = "0.1.110"
HOST_RANGE = ">=1.39.0 <2.0.0"
SRC_HOST_RANGE = ">=1.39.0 <2.0.0"
DESCRIPTION = (
    "0.1.110：继承 0.1.109，综合页从长列表直铺改成二级菜单——分组收成「校历与学业」"
    "（查看完整校历 / 教务服务 / 常用教务系统）与「教务数据」（教务数据查询（原生）），"
    "每行统一成 panel tone:card / radius 13 行卡；原教务服务 5 行与常用教务系统 3 行"
    "搬入新页 hubJwServices / hubJwSystems。只动 views。"
)
FEATURE_LAST = "综合页改二级菜单（校历与学业 / 教务数据；新增教务服务与常用教务系统两页）"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "55ea772053bc90b005daebaa3bd9aa83f092fd3725c95de7f818f23542498f3a",
    "flows.json": "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
    "views.json": "b3dc71b5c488637c65192c73c9b6762ea044538c1b905bf4edfacf77eed3d91b",
}

UNCHANGED_PAGES = (
    "academics",
    "calendar",
    "innovation",
    "innovationDetail",
    "credit",
    "auth",
    "jwPortal",
    "plan",
)

CARD_RADIUS = 13
CARD_PADDING = 12
ROW_GAP = 11
ROW_FLEX = [0, 1, 0]

STUDY_SECTION = {"id": "calendar", "title": "校历与学业", "icon": "eventNote"}
JW_SECTION = {"id": "jw", "title": "教务数据", "icon": "description"}

STUDY_ROWS = [
    {"label": "查看完整校历", "action": "openCalendar", "icon": "eventNote"},
    {"label": "教务服务", "action": "openJwServices", "icon": "school"},
    {"label": "常用教务系统", "action": "openJwSystems", "icon": "apps"},
]
JW_ROWS = [
    {"label": "教务数据查询（原生）", "action": "openJwPortal", "icon": "search"},
]

BADGE_LABEL = "需校园网 / aTrust"
BADGE_TONE = "warning"

SERVICES_URLS = [
    "https://jwxt.swust.edu.cn/jw-base/#/jw/homepage",
    "https://jwxt.swust.edu.cn/jw-base/#/05/N401605",
    "https://jwxt.swust.edu.cn/jw-base/#/03/N253512",
    "https://jwxt.swust.edu.cn/jw-base/#/04/N105515",
]
SYSTEMS_URLS = [
    "https://jwxt.swust.edu.cn/",
    "https://matrix.dean.swust.edu.cn/acadmicManager/",
    "https://sjjx.dean.swust.edu.cn/aexp/",
]
PARKED_URLS = [
    "https://soa.swust.edu.cn/",
    "https://www.swust.edu.cn/11130/list.htm",
    "https://lib.swust.edu.cn/",
    "https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin",
]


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
        raise SystemExit("features 已包含 0.1.110 条目，拒绝重复补丁")
    if len(features) >= 20:
        features[-1] = FEATURE_LAST
    else:
        features.append(FEATURE_LAST)
    if len(features) > 20 or any(len(str(item)) > 80 for item in features):
        raise SystemExit("manifest features 超限")
    document["features"] = features


def _walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from _walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from _walk(value)


def _page(views: dict, page_id: str) -> dict:
    pages = views.get("pages")
    if not isinstance(pages, dict) or page_id not in pages:
        raise SystemExit("views 缺少页面 " + page_id)
    return pages[page_id]


def _managed_sections(views: dict) -> dict:
    hits = [
        node
        for node in _walk(_page(views, "hub"))
        if node.get("type") == "managedSections"
    ]
    if len(hits) != 1:
        raise SystemExit("hub 里 managedSections 应恰好 1 个，实际 " + str(len(hits)))
    return hits[0]


def _action_rows(node) -> list:
    return [item for item in _walk(node) if item.get("type") == "actionRow"]


def check_flows_frozen(flows: dict, src: Path) -> str:
    """flows 一个字不动：本版是 views-only，生成文本必须与基线逐字节相同。"""
    expected = json.dumps(flows, ensure_ascii=False, indent=2) + "\n"
    actual = (src / "flows.json").read_text(encoding="utf-8")
    if expected != actual:
        raise SystemExit("flows 被意外改动；本版只动 views")
    return "flows 零改动：" + sha256(src / "flows.json")


def check_views_scope(views: dict, src_views: dict) -> str:
    """差异只允许落在 hub / hubJwServices / hubJwSystems：其余 8 个页面等价。"""
    before = copy.deepcopy(src_views)
    after = copy.deepcopy(views)
    before_pages = before.get("pages")
    after_pages = after.get("pages")
    if not isinstance(before_pages, dict) or not isinstance(after_pages, dict):
        raise SystemExit("views 缺少 pages")
    added = sorted(set(after_pages) - set(before_pages))
    removed = sorted(set(before_pages) - set(after_pages))
    if added != ["hubJwServices", "hubJwSystems"] or removed:
        raise SystemExit("页面集合变化超出预期：added=" + repr(added) + " removed=" + repr(removed))
    for name in UNCHANGED_PAGES:
        if json.dumps(before_pages[name], ensure_ascii=False) != json.dumps(
            after_pages[name], ensure_ascii=False
        ):
            raise SystemExit("页面 " + name + " 被动过；本版只允许改 hub 并新增两个二级页")
    base_hub = before_pages["hub"]
    new_hub = after_pages["hub"]
    for key in ("title", "actions", "background", "onLoad", "titleSize", "listPadding"):
        if json.dumps(base_hub.get(key), ensure_ascii=False) != json.dumps(
            new_hub.get(key), ensure_ascii=False
        ):
            raise SystemExit("hub." + key + " 被动过")
    base_children = base_hub["root"]["children"]
    new_children = new_hub["root"]["children"]
    if len(base_children) != len(new_children):
        raise SystemExit("hub.root.children 数量变了")
    for index in (0, 1, 3):
        if json.dumps(base_children[index], ensure_ascii=False) != json.dumps(
            new_children[index], ensure_ascii=False
        ):
            raise SystemExit("hub.root.children[" + str(index) + "] 应保持原样")
    return (
        "views 差异只在 hub.managedSections / hub.routes 与新增的 "
        + "hubJwServices / hubJwSystems；其余 "
        + str(len(UNCHANGED_PAGES))
        + " 个页面与 hub.root 的第 1/2/4 个子节点逐字段等价"
    )


def _check_route_row(node: dict, spec: dict) -> None:
    label = spec["label"]
    if node.get("type") != "tap":
        raise SystemExit("菜单行 " + label + " 应为 tap")
    if node.get("action") != spec["action"]:
        raise SystemExit("菜单行 " + label + " 的 action 应为 " + spec["action"])
    if node.get("radius") != CARD_RADIUS:
        raise SystemExit("菜单行 " + label + " 的 tap.radius 应为 " + str(CARD_RADIUS))
    children = node.get("children")
    if not isinstance(children, list) or len(children) != 1:
        raise SystemExit("菜单行 " + label + " 的 tap 应只含一个 panel")
    panel = children[0]
    if sorted(panel) != ["children", "gap", "padding", "radius", "tone", "type"]:
        raise SystemExit("菜单行 " + label + " 的 panel 键集不符：" + repr(sorted(panel)))
    if panel.get("type") != "panel" or panel.get("tone") != "card":
        raise SystemExit("菜单行 " + label + " 的 panel 应为 tone:card")
    if panel.get("radius") != CARD_RADIUS or panel.get("padding") != CARD_PADDING:
        raise SystemExit("菜单行 " + label + " 的卡片应为 radius 13 / padding 12")
    if panel.get("gap") != 0:
        raise SystemExit("菜单行 " + label + " 的单行卡片 gap 应为 0")
    rows = panel.get("children")
    if not isinstance(rows, list) or len(rows) != 1:
        raise SystemExit("菜单行 " + label + " 的卡片应只含一个 row")
    row = rows[0]
    if row.get("type") != "row" or row.get("alignment") != "center":
        raise SystemExit("菜单行 " + label + " 内层应为 alignment:center 的 row")
    if row.get("gap") != ROW_GAP or row.get("flex") != ROW_FLEX:
        raise SystemExit("菜单行 " + label + " 内层 row 的 gap/flex 不符")
    inner = row.get("children")
    if not isinstance(inner, list) or len(inner) != 3:
        raise SystemExit("菜单行 " + label + " 的 row 应有 icon + column + 尾部箭头")
    lead, column, tail = inner
    if lead.get("type") != "icon" or lead.get("name") != spec["icon"]:
        raise SystemExit("菜单行 " + label + " 的首个图标应为 " + spec["icon"])
    if column.get("type") != "column":
        raise SystemExit("菜单行 " + label + " 的中间应为 column")
    texts = column.get("children")
    if not isinstance(texts, list) or len(texts) != 2:
        raise SystemExit("菜单行 " + label + " 的 column 应有标题 + 副标题")
    title, subtitle = texts
    if title.get("type") != "styledText" or title.get("value") != label:
        raise SystemExit("菜单行标题应恰为 " + label + "，实际 " + repr(title.get("value")))
    if subtitle.get("type") != "styledText" or subtitle.get("style") != "tiny":
        raise SystemExit("菜单行 " + label + " 的副标题应为 tiny 样式")
    if tail.get("type") != "icon" or tail.get("name") != "chevronRight":
        raise SystemExit("菜单行 " + label + " 的尾部图标应为 chevronRight")


def _check_url_row(node: dict, url: str, label: str) -> dict:
    if node.get("type") != "panel":
        raise SystemExit("外链行 " + label + " 应包在 panel 里")
    if node.get("tone") != "card" or node.get("radius") != CARD_RADIUS:
        raise SystemExit("外链行 " + label + " 的卡片应为 tone:card / radius 13")
    if node.get("padding") != 0:
        raise SystemExit("外链行 " + label + " 的卡片 padding 应为 0（内边距交给 actionRow）")
    children = node.get("children")
    if not isinstance(children, list) or len(children) != 1:
        raise SystemExit("外链行 " + label + " 的卡片应只含一个 actionRow")
    row = children[0]
    if row.get("type") != "actionRow":
        raise SystemExit("外链行 " + label + " 内层应为 actionRow")
    if row.get("url") != url:
        raise SystemExit("外链行 " + label + " 的 url 变了：" + repr(row.get("url")))
    if row.get("badge") != BADGE_LABEL or row.get("badgeTone") != BADGE_TONE:
        raise SystemExit("外链行 " + label + " 的 badge 变了：" + repr(row.get("badge")))
    if row.get("target") != "builtIn":
        raise SystemExit("外链行 " + label + " 的 target 应为 builtIn")
    return row


def _baseline_rows(src_views: dict) -> dict:
    """返回 0.1.109 综合页里各行的 label / url，用于逐条对齐。"""
    managed = _managed_sections(src_views)
    by_id = {item["id"]: item for item in managed["items"]}
    services = _action_rows(by_id["jw"]["children"])
    url_rows = [row for row in services if row.get("url")]
    return {
        "services": services,
        "url_rows": url_rows,
        "sections": by_id,
    }


def check_views_shape(views: dict, src_views: dict, patch_module) -> str:
    base = _baseline_rows(src_views)
    base_urls = [row["url"] for row in base["url_rows"]]
    base_labels = [row["label"] for row in base["url_rows"]]
    if base_urls[:4] != SERVICES_URLS:
        raise SystemExit("0.1.109 的教务服务 url 与脚本常量不一致：" + repr(base_urls[:4]))
    if base_urls[4:7] != SYSTEMS_URLS:
        raise SystemExit("0.1.109 的常用教务系统 url 与脚本常量不一致：" + repr(base_urls[4:7]))

    managed = _managed_sections(views)
    items = managed.get("items")
    if not isinstance(items, list) or len(items) != 2:
        raise SystemExit("managedSections 应为 2 个分组")
    study, jw = items
    for section, spec in ((study, STUDY_SECTION), (jw, JW_SECTION)):
        if sorted(section) != ["children", "icon", "id", "title"]:
            raise SystemExit("分组键集不符：" + repr(sorted(section)))
        if section.get("id") != spec["id"] or section.get("title") != spec["title"]:
            raise SystemExit("分组应名为 " + spec["title"] + "，实际 " + repr(section.get("title")))
        if section.get("icon") != spec["icon"]:
            raise SystemExit("分组 " + spec["title"] + " 的图标应为 " + spec["icon"])
    if len(study["children"]) != len(STUDY_ROWS):
        raise SystemExit("校历与学业应有 3 行，实际 " + str(len(study["children"])))
    if len(jw["children"]) != len(JW_ROWS):
        raise SystemExit("教务数据应有 1 行，实际 " + str(len(jw["children"])))
    for node, spec in zip(study["children"], STUDY_ROWS):
        _check_route_row(node, spec)
    _check_route_row(jw["children"][0], JW_ROWS[0])

    services_page = _page(views, patch_module.SERVICES_PAGE)
    systems_page = _page(views, patch_module.SYSTEMS_PAGE)
    if services_page.get("title") != "教务服务":
        raise SystemExit("hubJwServices.title 应为 教务服务")
    if systems_page.get("title") != "常用教务系统":
        raise SystemExit("hubJwSystems.title 应为 常用教务系统")
    if services_page.get("routes", {}).get("back") != "hub":
        raise SystemExit("hubJwServices.routes.back 应指回 hub")
    if systems_page.get("routes", {}).get("back") != "hub":
        raise SystemExit("hubJwSystems.routes.back 应指回 hub")
    if services_page.get("routes", {}).get("openJwPortal") != "jwPortal":
        raise SystemExit("hubJwServices 应能直接路由到 jwPortal")

    services_rows = services_page["root"]["children"]
    if len(services_rows) != 5:
        raise SystemExit("hubJwServices 应有 5 行，实际 " + str(len(services_rows)))
    for node, url, label in zip(services_rows[:4], SERVICES_URLS, base_labels[:4]):
        row = _check_url_row(node, url, label)
        if row.get("label") != label:
            raise SystemExit("外链行文案变了：" + repr(row.get("label")) + " != " + repr(label))
        if not row.get("subtitle"):
            raise SystemExit("外链行 " + label + " 丢了副标题")
    _check_route_row(services_rows[4], JW_ROWS[0])

    systems_rows = systems_page["root"]["children"]
    if len(systems_rows) != 3:
        raise SystemExit("hubJwSystems 应有 3 行，实际 " + str(len(systems_rows)))
    for node, url, label in zip(systems_rows, SYSTEMS_URLS, base_labels[4:7]):
        row = _check_url_row(node, url, label)
        if row.get("label") != label:
            raise SystemExit("外链行文案变了：" + repr(row.get("label")) + " != " + repr(label))

    dropped_urls = [url for url in base_urls if url not in SERVICES_URLS + SYSTEMS_URLS]
    if dropped_urls != PARKED_URLS:
        raise SystemExit("被移出的外链与脚本常量不一致：" + repr(dropped_urls))
    hub_page = _page(views, "hub")
    hub_text = json.dumps(hub_page, ensure_ascii=False)
    for url in PARKED_URLS:
        if url in hub_text:
            raise SystemExit("综合页仍直铺着 " + url)
    if _action_rows(hub_page):
        raise SystemExit("综合页仍有 actionRow 直铺行")            
    parked = patch_module.parked_summary()
    titles = [item.get("title") for item in managed["items"]]
    for label in parked["section_labels"]:
        if label in titles:
            raise SystemExit("综合页仍留着分组 " + label)
    for label in parked["extra_system_labels"] + [parked["cas_label"]]:
        if ("\"value\": \"" + label + "\"") in hub_text:
            raise SystemExit("综合页仍直铺着 " + label)

    routes = _page(views, "hub")["routes"]
    for action, target in (
        ("openCalendar", "calendar"),
        ("openInnovation", "innovation"),
        ("openJwPortal", "jwPortal"),
        ("openJwServices", "hubJwServices"),
        ("openJwSystems", "hubJwSystems"),
    ):
        if routes.get(action) != target:
            raise SystemExit("hub.routes." + action + " 应指向 " + target)
    return (
        "综合页 = 2 个分组 / 4 行菜单（3 + 1），新页 5 行 + 3 行；"
        + "外链 url 与 badge 全量保留；移出页面的是 "
        + str(len(parked["sections"]))
        + " 个分组与 "
        + str(len(dropped_urls))
        + " 行（已在 parked_summary 登记）"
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
        raise SystemExit(DST_VERSION + " 没有用新宿主字段，hostRange 必须保持 " + SRC_HOST_RANGE + " 不变")
    if not all(EXPECTED_SRC_SHA256.values()):
        raise SystemExit("EXPECTED_SRC_SHA256 未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual + " != " + expected_hash)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    src_flows = json.loads((src / "flows.json").read_text(encoding="utf-8"))
    src_views = json.loads((src / "views.json").read_text(encoding="utf-8"))
    views_module = _load_module("patch_v2_0_1_110_views", "patch_v2_0_1_110_views.py")
    views_summary = views_module.apply(views)
    flows_summary = check_flows_frozen(flows, src)
    scope_summary = check_views_scope(views, src_views)
    shape_summary = check_views_shape(views, src_views, views_module)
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
        with tempfile.TemporaryDirectory(prefix="gridnova-v110-") as tmp:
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

