#!/usr/bin/env python3
"""Build 0.1.111 from frozen 0.1.110（把 0.1.110 收二级菜单时漏掉的内容原样补回）。

0.1.110 把综合页改成二级菜单时丢了四块内容：特色培养 / 校园班车 / 校园电话 / 校园
服务四个分组整组从页面上消失，教务组里的「一站式服务大厅 / 校历 / 图书馆」与「官方
统一认证」4 行也没进任何新页。本版在 0.1.110 的行卡形状上只做加法：

  1. 「校历与学业」3 行 → 5 行：+ 特色培养（openInnovation）、+ 校园与生活
     （openCampusLife）；「教务数据」1 行不变；
  2. 新页 hubCampusLife：校园班车 2 张 sheet、校园电话 4 行 tel、校园服务 4 块
     内联说明，逐字段取自 0.1.109；
  3. hubJwServices 原 5 行不动，补回 3 个组标题 + 4 行 + 末尾说明；
  4. 「管理综合页」items 从 6 个 id 收敛成实际存在的 2 个分节（calendar / jw，
     id 与冻结的 refreshHub 默认顺序一致，只改标签）。

只动 views：`flows.json` 必须与 0.1.110 逐字节相同——生成脚本里断言，字面不符即
失败。没有用到任何新宿主字段，`hostRange` 保持 `>=1.39.0 <2.0.0` 不变。

本脚本除了冻结 0.1.110 的哈希，还冻结 0.1.109 并重新抽取被补回的节点，与
`patch_v2_0_1_111_views.py` 里 RESTORED 的字面逐字段比对：谁改了字面就失败。
然后再断言「0.1.109 综合页的全量文案集合 ⊆ 0.1.111 四个页面的文案集合」，
只有特色培养行合并的那两段允许以子串形式出现。

Usage from the host repository root:

    python third_party/swust_plugins_repo/tools/build_v2_0_1_111.py
    python third_party/swust_plugins_repo/tools/build_v2_0_1_111.py --check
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
EXPECTED_SRC = "0.1.110"
DST_VERSION = "0.1.111"
HOST_RANGE = ">=1.39.0 <2.0.0"
SRC_HOST_RANGE = ">=1.39.0 <2.0.0"
RESTORE_SRC = "0.1.109"
DESCRIPTION = (
    "0.1.111：继承 0.1.110，综合页行卡形状不变，补回 0.1.110 收菜单漏掉的内容——"
    "校历与学业加「特色培养 / 校园与生活」两行，新增二级页 hubCampusLife"
    "（班车 2 张 sheet、电话 4 行、服务 4 块），hubJwServices 补回一站式服务大厅 /"
    "校历 / 图书馆 / 统一认证 4 行与三个组标题；「管理综合页」收敛为 2 个真实分节。"
    "只动 views。"
)
FEATURE_LAST = "综合页补回特色培养 / 校园与生活两行与校园班车 / 校园电话 / 校园服务三块内容"
EXPECTED_SRC_SHA256: dict[str, str] = {
    "manifest.json": "ff1d5568bdf77cd93701dec60bf74044b588de7af418917d2114bb8d2419a46d",
    "flows.json": "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
    "views.json": "1e8ca1c57745d755582e3fa4f10fec2d4fcf7a4c17bc0ac18026f465d6ec5ce2",
}
RESTORE_SHA256: dict[str, str] = {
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
    "hubJwSystems",
)

CAMPUS_PAGE = "hubCampusLife"
CAMPUS_PAGES = ("hub", "hubJwServices", "hubJwSystems", CAMPUS_PAGE)

CARD_RADIUS = 13
CARD_PADDING = 12
ROW_GAP = 11
ROW_FLEX = [0, 1, 0]
COLUMN_GAP = 3

STUDY_SECTION = {"id": "calendar", "title": "校历与学业", "icon": "eventNote"}
JW_SECTION = {"id": "jw", "title": "教务数据", "icon": "description"}

STUDY_ROWS = [
    {"label": "查看完整校历", "action": "openCalendar", "icon": "eventNote"},
    {"label": "教务服务", "action": "openJwServices", "icon": "school"},
    {"label": "常用教务系统", "action": "openJwSystems", "icon": "apps"},
    {"label": "特色培养", "action": "openInnovation", "icon": "autoAwesome"},
    {"label": "校园与生活", "action": "openCampusLife", "icon": "locationOn"},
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
RESTORED_SYSTEM_URLS = [
    "https://soa.swust.edu.cn/",
    "https://www.swust.edu.cn/11130/list.htm",
    "https://lib.swust.edu.cn/",
]
CAS_URL = (
    "https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn"
    "%2Fsso%2Fzfiotlogin"
)
TEL_URLS = [
    "tel:0816-2419120",
    "tel:0816-6332173",
    "tel:0816-6089286",
    "tel:0816-6089289",
]
CAMPUS_HEADERS = ["校园班车", "校园电话", "校园服务"]
JW_HEADERS = ["新版教务（jw-base）", "常用教务与校园系统", "官方统一认证（内置浏览器兜底）"]
JW_TAIL_NOTE = (
    "该入口仅在系统内置浏览器中打开官方网页，由你手动填写；插件不会读取、保存或把其中的"
    "登录结果当作本插件已认证。"
)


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


def _leading_manage(views: dict) -> dict:
    hits = [node for node in _walk(_page(views, "hub")) if node.get("type") == "manage"]
    if len(hits) != 1:
        raise SystemExit("hub 里 manage 应恰好 1 个，实际 " + str(len(hits)))
    return hits[0]


def _action_rows(node) -> list:
    return [item for item in _walk(node) if item.get("type") == "actionRow"]


def _url_rows(node) -> list:
    rows = []
    for row in _action_rows(node):
        url = row.get("url")
        if isinstance(url, str) and url:
            rows.append(row)
    return rows


def _extract_restored(restore_views: dict) -> dict:
    """从 0.1.109 综合页重新抽出被 0.1.110 漏掉的节点（与补丁里的 RESTORED 对拍）。"""
    managed = _managed_sections(restore_views)
    by_id = {item["id"]: item for item in managed["items"]}
    for key in ("shuttle", "contacts", "facilities"):
        if key not in by_id:
            raise SystemExit("0.1.109 综合页缺少分组 " + key)
    jw_children = by_id["jw"]["children"]
    headers = [node for node in jw_children if node.get("type") == "styledText"]
    panels = [node for node in jw_children if node.get("type") == "panel"]
    if len(headers) != 4 or len(panels) != 3:
        raise SystemExit(
            "0.1.109 的教务分组形状变了：styledText=" + str(len(headers)) + " panel=" + str(len(panels))
        )
    systems_rows = _action_rows(panels[1])
    cas_rows = _action_rows(panels[2])
    if len(systems_rows) != 6 or len(cas_rows) != 1:
        raise SystemExit(
            "0.1.109 的常用系统 / 统一认证行数变了："
            + str(len(systems_rows))
            + " / "
            + str(len(cas_rows))
        )
    return {
        "shuttle_panel": by_id["shuttle"]["children"][0],
        "contacts_panel": by_id["contacts"]["children"][0],
        "facilities_panel": by_id["facilities"]["children"][0],
        "system_rows": systems_rows[3:6],
        "cas_row": cas_rows[0],
        "headers": [node["value"] for node in headers[:3]],
        "tail_note": headers[3],
    }


def check_restore_literals(views_module, restore_views: dict) -> str:
    """RESTORED 的字面必须与从 0.1.109 重新抽取的结果逐字段相同。"""
    expected = _extract_restored(restore_views)
    actual = views_module.restored_nodes()
    if sorted(expected) != sorted(actual):
        raise SystemExit("RESTORED 的键集不符：" + repr(sorted(actual)))
    for key in ("shuttle_panel", "contacts_panel", "facilities_panel", "cas_row", "tail_note"):
        if json.dumps(expected[key], ensure_ascii=False, sort_keys=True) != json.dumps(
            actual[key], ensure_ascii=False, sort_keys=True
        ):
            raise SystemExit("RESTORED[" + key + "] 与 " + RESTORE_SRC + " 不一致")
    if json.dumps(expected["system_rows"], ensure_ascii=False, sort_keys=True) != json.dumps(
        actual["system_rows"], ensure_ascii=False, sort_keys=True
    ):
        raise SystemExit("RESTORED[system_rows] 与 " + RESTORE_SRC + " 不一致")
    if expected["headers"] != actual["headers"]:
        raise SystemExit("RESTORED[headers] 与 " + RESTORE_SRC + " 不一致：" + repr(actual["headers"]))
    if expected["headers"] != JW_HEADERS:
        raise SystemExit("0.1.109 的三个组标题与脚本常量不一致：" + repr(expected["headers"]))
    if expected["tail_note"].get("value") != JW_TAIL_NOTE:
        raise SystemExit("0.1.109 的末尾说明与脚本常量不一致")
    urls = [row["url"] for row in actual["system_rows"]]
    if urls != RESTORED_SYSTEM_URLS:
        raise SystemExit("补回的系统行 url 与脚本常量不一致：" + repr(urls))
    if actual["cas_row"].get("url") != CAS_URL:
        raise SystemExit("补回的统一认证行 url 不一致")
    tel_rows = _url_rows(actual["contacts_panel"])
    if [row["url"] for row in tel_rows] != TEL_URLS:
        raise SystemExit("补回的电话行 url 与脚本常量不一致：" + repr([row["url"] for row in tel_rows]))
    sheets = [node for node in _walk(actual["shuttle_panel"]) if node.get("type") == "sheet"]
    if len(sheets) != 2:
        raise SystemExit("校园班车应有 2 张 sheet，实际 " + str(len(sheets)))
    return (
        "RESTORED = 0.1.109 原样节点：3 张内联卡（班车 2 张 sheet / 电话 4 行 / 服务 4 块）"
        " + 3 行系统 + 1 行统一认证 + 3 个组标题 + 末尾说明，逐字段相同"
    )


def check_flows_frozen(flows: dict, src: Path) -> str:
    """flows 一个字不动：本版是 views-only，生成文本必须与 0.1.110 逐字节相同。"""
    expected = json.dumps(flows, ensure_ascii=False, indent=2) + "\n"
    actual = (src / "flows.json").read_text(encoding="utf-8")
    if expected != actual:
        raise SystemExit("flows 被意外改动；本版只动 views")
    return "flows 零改动：" + sha256(src / "flows.json")


def check_views_scope(views: dict, src_views: dict) -> str:
    """差异只允许落在 hub / hubJwServices，并新增 hubCampusLife。"""
    before_pages = src_views.get("pages")
    after_pages = views.get("pages")
    if not isinstance(before_pages, dict) or not isinstance(after_pages, dict):
        raise SystemExit("views 缺少 pages")
    added = sorted(set(after_pages) - set(before_pages))
    removed = sorted(set(before_pages) - set(after_pages))
    if added != [CAMPUS_PAGE] or removed:
        raise SystemExit("页面集合变化超出预期：added=" + repr(added) + " removed=" + repr(removed))
    for name in UNCHANGED_PAGES:
        if json.dumps(before_pages[name], ensure_ascii=False) != json.dumps(
            after_pages[name], ensure_ascii=False
        ):
            raise SystemExit("页面 " + name + " 被动过；本版只允许补 hub / hubJwServices 并新增二级页")

    base_hub = before_pages["hub"]
    new_hub = after_pages["hub"]
    for key in ("title", "actions", "background", "onLoad", "titleSize", "listPadding"):
        if json.dumps(base_hub.get(key), ensure_ascii=False) != json.dumps(
            new_hub.get(key), ensure_ascii=False
        ):
            raise SystemExit("hub." + key + " 被动过")
    base_children = base_hub["root"]["children"]
    new_children = new_hub["root"]["children"]
    if len(base_children) != 4 or len(new_children) != 4:
        raise SystemExit("hub.root.children 数量变了")
    for index in (1, 3):
        if json.dumps(base_children[index], ensure_ascii=False) != json.dumps(
            new_children[index], ensure_ascii=False
        ):
            raise SystemExit("hub.root.children[" + str(index) + "] 应保持原样")

    base_manage = _leading_manage(src_views)
    new_manage = _leading_manage(views)
    for key in (
        "label",
        "title",
        "hint",
        "action",
        "orderField",
        "pinnedField",
        "hiddenField",
        "failureText",
    ):
        if json.dumps(base_manage.get(key), ensure_ascii=False) != json.dumps(
            new_manage.get(key), ensure_ascii=False
        ):
            raise SystemExit("manage." + key + " 被动过")
    base_head = copy.deepcopy(base_children[0])
    new_head = copy.deepcopy(new_children[0])
    for subtree in (base_head, new_head):
        for node in _walk(subtree):
            if node.get("type") == "manage":
                node["items"] = []
    if json.dumps(base_head, ensure_ascii=False) != json.dumps(new_head, ensure_ascii=False):
        raise SystemExit("「管理综合页」除了 items 之外被改动")

    base_items = _managed_sections(src_views)["items"]
    new_items = _managed_sections(views)["items"]
    if json.dumps(base_items[1], ensure_ascii=False) != json.dumps(
        new_items[1], ensure_ascii=False
    ):
        raise SystemExit("「教务数据」分组被动过")
    for index in range(3):
        if json.dumps(base_items[0]["children"][index], ensure_ascii=False) != json.dumps(
            new_items[0]["children"][index], ensure_ascii=False
        ):
            raise SystemExit("「校历与学业」第 " + str(index + 1) + " 行被重写")

    base_services = before_pages["hubJwServices"]
    new_services = after_pages["hubJwServices"]
    for key in ("title", "routes", "background", "titleSize", "listPadding"):
        if json.dumps(base_services.get(key), ensure_ascii=False) != json.dumps(
            new_services.get(key), ensure_ascii=False
        ):
            raise SystemExit("hubJwServices." + key + " 被动过")
    base_rows = base_services["root"]["children"]
    new_rows = new_services["root"]["children"]
    # 补回的组标题插在原有 5 块前面，原有 5 块整体后移一位，内容必须一字不改。
    for index in range(len(base_rows)):
        if json.dumps(base_rows[index], ensure_ascii=False) != json.dumps(
            new_rows[index + 1], ensure_ascii=False
        ):
            raise SystemExit(
                "hubJwServices 原有第 " + str(index + 1) + " 块被重写；本版只补回内容"
            )

    return (
        "views 差异只在 hub.managedSections 的第 4/5 行与 manage.items、hubJwServices 追加的"
        " 8 块（3 个组标题 + 4 行 + 1 段说明，原有 " + str(len(base_rows)) + " 块只整体后移），"
        "以及新增的 " + CAMPUS_PAGE + "；其余 " + str(len(UNCHANGED_PAGES)) + " 个页面、"
        "hub.root 的第 2/4 个子节点逐字段等价"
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
    if column.get("type") != "column" or column.get("gap") != COLUMN_GAP:
        raise SystemExit("菜单行 " + label + " 的中间应为 column")
    texts = column.get("children")
    if not isinstance(texts, list) or len(texts) != 2:
        raise SystemExit("菜单行 " + label + " 的 column 应有标题 + 副标题")
    title, subtitle = texts
    if title.get("type") != "styledText" or title.get("value") != label:
        raise SystemExit("菜单行标题应恰为 " + label + "，实际 " + repr(title.get("value")))
    if subtitle.get("type") != "styledText" or subtitle.get("style") != "tiny":
        raise SystemExit("菜单行 " + label + " 的副标题应为 tiny 样式")
    if spec.get("subtitle") is not None and subtitle.get("value") != spec["subtitle"]:
        raise SystemExit("菜单行 " + label + " 的副标题不符：" + repr(subtitle.get("value")))
    if tail.get("type") != "icon" or tail.get("name") != "chevronRight":
        raise SystemExit("菜单行 " + label + " 的尾部图标应为 chevronRight")


def _check_url_row(node: dict, url: str, label: str, badge: bool = True) -> dict:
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
    if badge:
        if row.get("badge") != BADGE_LABEL or row.get("badgeTone") != BADGE_TONE:
            raise SystemExit("外链行 " + label + " 的 badge 变了：" + repr(row.get("badge")))
    elif row.get("badge") is not None:
        raise SystemExit("外链行 " + label + " 本不带 badge，现在多了 " + repr(row.get("badge")))
    if not row.get("label") or not row.get("subtitle"):
        raise SystemExit("外链行 " + label + " 丢了标题或副标题")
    return row


def _prune(node):
    """去掉「管理综合页」（items 是本版明确收敛的对象）与分节的 id/title/icon。"""
    if isinstance(node, dict):
        if node.get("type") == "manage":
            return None
        out = {}
        for key, value in node.items():
            if node.get("type") == "managedSections" and key == "items":
                out[key] = [
                    {field: item for field, item in entry.items() if field not in ("id", "title", "icon")}
                    for entry in value
                ]
                continue
            pruned = _prune(value)
            if pruned is not None or not isinstance(value, dict):
                out[key] = pruned
        return out
    if isinstance(node, list):
        return [item for item in (_prune(value) for value in node) if item is not None]
    return node


# 参与「文案集合」比对的字段：节点上真正给人看的字，加上 url 与 badge。
# 图标名 / 色调 / 样式 / action 这类枚举不属于文案，改它们由行级形状检查负责。
COPY_KEYS = ("value", "label", "subtitle", "title", "trailingText", "badge", "url")


def _strings(node) -> set:
    out = set()
    for item in _walk(node):
        for key in COPY_KEYS:
            value = item.get(key)
            if isinstance(value, str) and value:
                out.add(value)
        chips = item.get("items")
        if isinstance(chips, list):
            for entry in chips:
                if isinstance(entry, str) and entry:
                    out.add(entry)
    return out


def check_parity(views: dict, restore_views: dict, views_module) -> str:
    """0.1.109 综合页的文案与外链行必须全量落在 0.1.111 的四个页面里。"""
    exempt = views_module.parity_exemptions()
    merged = exempt.get("merged_into")
    fragments = list(exempt.get("fragments") or [])
    if fragments != ["2026 年创新实践班", "25 个班 · 负责人、师资、培养模式"]:
        raise SystemExit("parity 例外清单被改动：" + repr(fragments))
    for fragment in fragments:
        if not isinstance(merged, str) or fragment not in merged:
            raise SystemExit("例外文案没有落进合并后的副标题：" + fragment)
    study_rows = _managed_sections(views)["items"][0]["children"]
    innovation_row = study_rows[3]["children"][0]["children"][0]["children"][1]["children"][1]
    if innovation_row.get("value") != merged:
        raise SystemExit("「特色培养」行的副标题应为合并后的那段文案")

    base_hub = _page(restore_views, "hub")
    base_strings = _strings(_prune(base_hub))
    after_strings = set()
    for name in CAMPUS_PAGES:
        after_strings |= _strings(_page(views, name))
    missing = sorted(
        text
        for text in base_strings
        if text not in after_strings and not (text in fragments and text in merged)
    )
    if missing:
        raise SystemExit(
            RESTORE_SRC
            + " 综合页有 "
            + str(len(missing))
            + " 段文案没有落到 "
            + DST_VERSION
            + " 的四个页面："
            + repr(missing[:8])
        )

    base_rows = _url_rows(base_hub)
    after_rows = set()
    for name in CAMPUS_PAGES:
        for row in _url_rows(_page(views, name)):
            after_rows.add(json.dumps(row, ensure_ascii=False, sort_keys=True))
    lost = [
        row.get("url")
        for row in base_rows
        if json.dumps(row, ensure_ascii=False, sort_keys=True) not in after_rows
    ]
    if lost:
        raise SystemExit("这些外链 / 电话行没有原样出现在 0.1.111：" + repr(lost))
    return (
        RESTORE_SRC
        + " 综合页的 "
        + str(len(base_strings))
        + " 段文案全部落在 "
        + DST_VERSION
        + " 的四个页面（其中 "
        + str(len(fragments))
        + " 段以子串合并进「特色培养」行副标题）；"
        + str(len(base_rows))
        + " 条外链 / 电话行的 url、badge 与文案逐字段相同"
    )


def check_views_shape(views: dict, restore_views: dict, views_module) -> str:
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
        raise SystemExit("校历与学业应有 5 行，实际 " + str(len(study["children"])))
    if len(jw["children"]) != len(JW_ROWS):
        raise SystemExit("教务数据应有 1 行，实际 " + str(len(jw["children"])))
    for node, spec in zip(study["children"], STUDY_ROWS):
        _check_route_row(node, spec)
    _check_route_row(jw["children"][0], JW_ROWS[0])

    restored = views_module.restored_nodes()
    campus = _page(views, CAMPUS_PAGE)
    if campus.get("title") != "校园与生活":
        raise SystemExit("hubCampusLife.title 应为 校园与生活")
    if (campus.get("routes") or {}).get("back") != "hub":
        raise SystemExit("hubCampusLife.routes.back 应指回 hub")
    campus_rows = campus["root"]["children"]
    if len(campus_rows) != 6:
        raise SystemExit("hubCampusLife 应为 3 个小标题 + 3 块内容，实际 " + str(len(campus_rows)))
    for index, label in ((0, CAMPUS_HEADERS[0]), (2, CAMPUS_HEADERS[1]), (4, CAMPUS_HEADERS[2])):
        header = campus_rows[index]
        if (
            header.get("type") != "styledText"
            or header.get("style") != "subtitle"
            or header.get("value") != label
        ):
            raise SystemExit("hubCampusLife 的小标题 " + label + " 不符：" + repr(header))
    for index, key in ((1, "shuttle_panel"), (3, "contacts_panel"), (5, "facilities_panel")):
        if json.dumps(campus_rows[index], ensure_ascii=False, sort_keys=True) != json.dumps(
            restored[key], ensure_ascii=False, sort_keys=True
        ):
            raise SystemExit("hubCampusLife 第 " + str(index + 1) + " 块与 RESTORED[" + key + "] 不一致")
    sheets = [node for node in _walk(campus_rows[1]) if node.get("type") == "sheet"]
    if len(sheets) != 2:
        raise SystemExit("校园班车应有 2 张 sheet，实际 " + str(len(sheets)))
    tel_rows = _url_rows(campus_rows[3])
    if [row["url"] for row in tel_rows] != TEL_URLS:
        raise SystemExit("校园电话 4 行的号码变了：" + repr([row["url"] for row in tel_rows]))
    for row in tel_rows:
        if not row.get("trailingText"):
            raise SystemExit("电话行 " + str(row.get("label")) + " 丢了 trailingText")
    blocks = [node for node in _walk(campus_rows[5]) if node.get("type") == "padding"]
    if len(blocks) != 4:
        raise SystemExit("校园服务内联说明应为 4 块，实际 " + str(len(blocks)))

    services = _page(views, "hubJwServices")
    service_rows = services["root"]["children"]
    if len(service_rows) != 13:
        raise SystemExit(
            "hubJwServices 应为 13 块（3 个组标题 + 8 张外链卡 + 1 张回跳卡 + 1 段说明），实际 "
            + str(len(service_rows))
        )
    for index, label in ((0, JW_HEADERS[0]), (6, JW_HEADERS[1]), (10, JW_HEADERS[2])):
        header = service_rows[index]
        if (
            header.get("type") != "styledText"
            or header.get("style") != "subtitle"
            or header.get("value") != label
        ):
            raise SystemExit("hubJwServices 的组标题 " + label + " 不符")
    if json.dumps(service_rows[12], ensure_ascii=False, sort_keys=True) != json.dumps(
        restored["tail_note"], ensure_ascii=False, sort_keys=True
    ):
        raise SystemExit("hubJwServices 末尾说明与 0.1.109 不一致")
    if service_rows[5].get("action") != "openJwPortal":
        raise SystemExit("hubJwServices 的回跳卡应指向 openJwPortal")
    panel_indexes = (1, 2, 3, 4, 7, 8, 9, 11)
    expected_urls = SERVICES_URLS + RESTORED_SYSTEM_URLS + [CAS_URL]
    got_urls = [service_rows[index]["children"][0]["url"] for index in panel_indexes]
    if got_urls != expected_urls:
        raise SystemExit("hubJwServices 的外链顺序变了：" + repr(got_urls))
    for index, url, badge in zip(
        panel_indexes,
        expected_urls,
        (True, True, True, True, True, False, True, True),
    ):
        row = _check_url_row(service_rows[index], url, url, badge=badge)
        if row.get("target") not in ("builtIn", "external"):
            raise SystemExit("外链行 " + url + " 的 target 不符：" + repr(row.get("target")))

    systems = _page(views, "hubJwSystems")
    systems_urls = [
        row["children"][0]["url"] for row in systems["root"]["children"] if row.get("type") == "panel"
    ]
    if systems_urls != SYSTEMS_URLS:
        raise SystemExit("hubJwSystems 的 3 行被改动了：" + repr(systems_urls))

    manage = _leading_manage(views)
    manage_items = manage.get("items")
    if not isinstance(manage_items, list) or len(manage_items) != 2:
        raise SystemExit("「管理综合页」应只列实际存在的 2 个分节")
    if [item.get("id") for item in manage_items] != ["calendar", "jw"]:
        raise SystemExit("「管理综合页」的 id 应为 calendar / jw：" + repr(manage_items))
    if [item.get("label") for item in manage_items] != ["校历与学业", "教务数据"]:
        raise SystemExit("「管理综合页」的标签应同步成新标题：" + repr(manage_items))

    routes = _page(views, "hub").get("routes")
    expected_routes = {
        "openCalendar": "calendar",
        "openInnovation": "innovation",
        "openJwPortal": "jwPortal",
        "openJwServices": "hubJwServices",
        "openJwSystems": "hubJwSystems",
        "openCampusLife": CAMPUS_PAGE,
    }
    if routes != expected_routes:
        raise SystemExit("hub.routes 应为 " + repr(expected_routes) + "，实际 " + repr(routes))
    pages = views["pages"]
    for target in routes.values():
        if target not in pages:
            raise SystemExit("hub.routes 指向不存在的页面 " + target)
    for section in items:
        for node in section["children"]:
            if node.get("action") not in routes:
                raise SystemExit("菜单行的 action " + repr(node.get("action")) + " 不在 hub.routes 里")
    if _action_rows(_page(views, "hub")):
        raise SystemExit("综合页仍有 actionRow 直铺行")
    hub_text = json.dumps(_page(views, "hub"), ensure_ascii=False)
    for text in ("校医院急诊", "青义校区（油库）", "师生综合服务大厅"):
        if text in hub_text:
            raise SystemExit("综合页仍直铺着 " + text)

    parity = check_parity(views, restore_views, views_module)
    return (
        "综合页 = 2 个分组 / 6 行菜单（5 + 1）；hubCampusLife = 3 个小标题 + 3 块原样内容；"
        "hubJwServices = 13 块（8 张外链卡 + 1 张回跳卡 + 3 个组标题 + 1 段说明）；"
        "manage items = 2；" + parity
    )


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
        raise SystemExit("features 已包含 0.1.111 条目，拒绝重复补丁")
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
    parser.add_argument("--restore", default=RESTORE_SRC)
    parser.add_argument("--dst", default=None)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--print-src-hashes", action="store_true")
    args = parser.parse_args()

    src = resolve_dir(args.source)
    if not src.is_dir():
        raise SystemExit("缺少基线目录 " + str(src))
    restore = resolve_dir(args.restore)
    if not restore.is_dir():
        raise SystemExit("缺少补回基线目录 " + str(restore))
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
        for label, directory in ((EXPECTED_SRC, src), (RESTORE_SRC, restore)):
            print("# " + label)
            for name in ("manifest.json", "flows.json", "views.json"):
                print('    "%s": "%s",' % (name, sha256(directory / name)))
        return

    manifest = load(src, "manifest.json")
    if manifest.get("version") != EXPECTED_SRC:
        raise SystemExit("来源目录版本应为 " + EXPECTED_SRC + "，实际 " + str(manifest.get("version")))
    if manifest.get("hostRange") != SRC_HOST_RANGE:
        raise SystemExit(EXPECTED_SRC + " hostRange 变更：" + str(manifest.get("hostRange")))
    if HOST_RANGE != SRC_HOST_RANGE:
        raise SystemExit(DST_VERSION + " 没有用新宿主字段，hostRange 必须保持 " + SRC_HOST_RANGE + " 不变")
    if not all(EXPECTED_SRC_SHA256.values()) or not all(RESTORE_SHA256.values()):
        raise SystemExit("冻结哈希未填充；先运行 --print-src-hashes 固定基线")
    for name, expected_hash in EXPECTED_SRC_SHA256.items():
        actual = sha256(src / name)
        if actual != expected_hash:
            raise SystemExit("冻结基线 " + src.name + "/" + name + " 哈希漂移：" + actual)
    for name, expected_hash in RESTORE_SHA256.items():
        actual = sha256(restore / name)
        if actual != expected_hash:
            raise SystemExit("补回基线 " + restore.name + "/" + name + " 哈希漂移：" + actual)

    flows = load(src, "flows.json")
    views = load(src, "views.json")
    src_flows = json.loads((src / "flows.json").read_text(encoding="utf-8"))
    src_views = json.loads((src / "views.json").read_text(encoding="utf-8"))
    restore_views = load(restore, "views.json")
    views_module = _load_module("patch_v2_0_1_111_views", "patch_v2_0_1_111_views.py")
    views_summary = views_module.apply(views)
    flows_summary = check_flows_frozen(flows, src)
    scope_summary = check_views_scope(views, src_views)
    restore_summary = check_restore_literals(views_module, restore_views)
    shape_summary = check_views_shape(views, restore_views, views_module)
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
        with tempfile.TemporaryDirectory(prefix="gridnova-v111-") as tmp:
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
    print("  restore: " + restore_summary)
    print("  views scope: " + scope_summary)
    print("  flows: " + flows_summary)
    print("  protocol: hostRange 保持 " + HOST_RANGE + "（无新宿主字段）")


if __name__ == "__main__":
    main()
