// 0.1.111 parity 验证（把 0.1.110 收二级菜单时漏掉的内容原样补回）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_111_parity.dart
//
// 覆盖：
// 1. 0.1.110 / 0.1.109 两套冻结基线哈希、0.1.111 manifest（版本 / hostRange 仍
//    >=1.39.0 <2.0.0 / features 尾部条目）；旧宿主 1.38.0 仍必须被挡住；
// 2. 全部流程与十二个页面都能被宿主解释器解析，步数没顶穿 1..128；
// 3. `flows.json` 与 0.1.110 逐字节相同——本版仍是 views-only；
// 4. 综合页仍是 2 个分组 / 6 行菜单（校历与学业 5 行 + 教务数据 1 行），每行形状不变；
//    新增两行分别指向 innovation / hubCampusLife；
// 5. 新页 hubCampusLife 的三个小标题与三块内容与 0.1.109 逐字段相同（班车 2 张 sheet、
//    电话 4 行 tel、服务 4 块内联说明）；
// 6. hubJwServices 13 块：补回 3 个组标题 + 一站式 / 校历 / 图书馆 / 统一认证 4 行 +
//    末尾说明，原有 5 块只整体后移一位；
// 7. 「0.1.109 综合页全量文案 ⊆ 0.1.111 四个页面文案」——只有特色培养行合并的两段
//    允许以子串形式出现；15 条外链 / 电话行整节点逐字段相同；
// 8. 「管理综合页」只列实际存在的 2 个分节、routes 六个映射、其余 9 个页面等价；
// 9. widget 级：真实 views 渲染综合页 6 张菜单行卡；点「校园与生活」进二级页看到
//    班车 / 电话 / 服务三块并 BackButton 返回；点「教务服务」进 13 块页面、7 条 badge。
//
// 只读插件制品 JSON 与宿主实现源码；0 网络、0 真实账号或成绩、0 设备、0 签名。

import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:gridnova_campus/plugins/contracts/plugin_manifest.dart";
import "package:gridnova_campus/plugins/runtime/declarative_flow.dart";
import "package:gridnova_campus/plugins/runtime/declarative_views.dart";
import "package:gridnova_campus/plugins/runtime/external_plugin.dart";
import "package:gridnova_campus/plugins/runtime/plugin_storage.dart";
import "package:gridnova_campus/ui/external_plugin_page.dart";
import "package:gridnova_campus/ui/state/app_state.dart";
import "package:provider/provider.dart";

const String _pageId = "hub";
const String _servicesPageId = "hubJwServices";
const String _systemsPageId = "hubJwSystems";
const String _campusPageId = "hubCampusLife";
const String _targetDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.111";
const String _baseDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.110";
const String _restoreDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.109";
const String _pluginId = "cn.swust.campus-v2";

/// 0.1.110 冻结基线哈希（本版的来源）。
const Map<String, String> _baseSha256 = {
  "manifest.json":
      "ff1d5568bdf77cd93701dec60bf74044b588de7af418917d2114bb8d2419a46d",
  "flows.json":
      "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
  "views.json":
      "1e8ca1c57745d755582e3fa4f10fec2d4fcf7a4c17bc0ac18026f465d6ec5ce2",
};

/// 0.1.109 冻结基线哈希（补回内容的来源）。
const Map<String, String> _restoreSha256 = {
  "manifest.json":
      "55ea772053bc90b005daebaa3bd9aa83f092fd3725c95de7f818f23542498f3a",
  "flows.json":
      "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
  "views.json":
      "b3dc71b5c488637c65192c73c9b6762ea044538c1b905bf4edfacf77eed3d91b",
};

/// 宿主流程步数上限（steps 须为 1..128 项数组）。
const int _flowStepLimit = 128;

/// 菜单行卡片口径。
const double _cardRadius = 13;
const num _cardPadding = 12;
const num _rowGap = 11;
const List<int> _rowFlex = [0, 1, 0];
const int _columnGap = 3;

/// 0.1.111 里一个字段都不许动的九个页面。
const List<String> _frozenPages = [
  "academics",
  "calendar",
  "innovation",
  "innovationDetail",
  "credit",
  "auth",
  "jwPortal",
  "plan",
  "hubJwSystems",
];

/// 综合页六行菜单（按顺序）。
const List<Map<String, String>> _hubRows = [
  {
    "label": "查看完整校历",
    "subtitle": "月历 · 放假安排 · 我的日程",
    "icon": "eventNote",
    "action": "openCalendar",
  },
  {
    "label": "教务服务",
    "subtitle": "培养方案 · 成绩 · 选课 · 教学评价",
    "icon": "school",
    "action": "openJwServices",
  },
  {
    "label": "常用教务系统",
    "subtitle": "新教务 / 老教务 / 实验教务",
    "icon": "apps",
    "action": "openJwSystems",
  },
  {
    "label": "特色培养",
    "subtitle": "2026 年创新实践班 · 25 个班 · 负责人、师资、培养模式",
    "icon": "autoAwesome",
    "action": "openInnovation",
  },
  {
    "label": "校园与生活",
    "subtitle": "班车时刻 · 常用电话 · 校园服务",
    "icon": "locationOn",
    "action": "openCampusLife",
  },
  {
    "label": "教务数据查询（原生）",
    "subtitle": "服务清单、评价计数、选课状态、培养方案三表",
    "icon": "search",
    "action": "openJwPortal",
  },
];

const List<Map<String, String>> _hubSections = [
  {"id": "calendar", "title": "校历与学业", "icon": "eventNote"},
  {"id": "jw", "title": "教务数据", "icon": "description"},
];

const String _badgeLabel = "需校园网 / aTrust";

const List<String> _servicesUrls = [
  "https://jwxt.swust.edu.cn/jw-base/#/jw/homepage",
  "https://jwxt.swust.edu.cn/jw-base/#/05/N401605",
  "https://jwxt.swust.edu.cn/jw-base/#/03/N253512",
  "https://jwxt.swust.edu.cn/jw-base/#/04/N105515",
];
const List<String> _systemsUrls = [
  "https://jwxt.swust.edu.cn/",
  "https://matrix.dean.swust.edu.cn/acadmicManager/",
  "https://sjjx.dean.swust.edu.cn/aexp/",
];
const List<String> _restoredSystemUrls = [
  "https://soa.swust.edu.cn/",
  "https://www.swust.edu.cn/11130/list.htm",
  "https://lib.swust.edu.cn/",
];
const String _casUrl =
    "https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn"
    "%2Fsso%2Fzfiotlogin";
const List<String> _telUrls = [
  "tel:0816-2419120",
  "tel:0816-6332173",
  "tel:0816-6089286",
  "tel:0816-6089289",
];

const List<String> _campusHeaders = ["校园班车", "校园电话", "校园服务"];
const List<String> _jwHeaders = [
  "新版教务（jw-base）",
  "常用教务与校园系统",
  "官方统一认证（内置浏览器兜底）",
];
const String _jwTailNote =
    "该入口仅在系统内置浏览器中打开官方网页，由你手动填写；插件不会读取、保存或把其中的"
    "登录结果当作本插件已认证。";

/// 参与「文案集合」比对的字段：节点上真正给人看的字，加上 url 与 badge。
const List<String> _copyKeys = [
  "value",
  "label",
  "subtitle",
  "title",
  "trailingText",
  "badge",
  "url",
];

/// 0.1.109「特色培养」分组那一行被合并进菜单行副标题的两段文案。
const List<String> _mergedFragments = [
  "2026 年创新实践班",
  "25 个班 · 负责人、师资、培养模式",
];

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Iterable<Map> _walk(Object? node) sync* {
  if (node is Map) {
    yield node;
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final value in node) {
      yield* _walk(value);
    }
  }
}

Map<String, dynamic> _page(Map<String, dynamic> views, String pageId) {
  final pages = views["pages"];
  if (pages is! Map) throw StateError("views 文档缺少 pages 映射");
  final page = pages[pageId];
  if (page is! Map) throw StateError("views 缺少页面 " + pageId);
  return page.cast<String, dynamic>();
}

Map<String, dynamic> _managedSections(Map<String, dynamic> views) {
  final hits = [
    for (final node in _walk(_page(views, _pageId)))
      if (node["type"] == "managedSections") node,
  ];
  if (hits.length != 1) {
    throw StateError("综合页 managedSections 应恰好 1 个");
  }
  return hits.single.cast<String, dynamic>();
}

Map<String, dynamic> _manageNode(Map<String, dynamic> views) {
  final hits = [
    for (final node in _walk(_page(views, _pageId)))
      if (node["type"] == "manage") node,
  ];
  if (hits.length != 1) throw StateError("综合页 manage 应恰好 1 个");
  return hits.single.cast<String, dynamic>();
}

List<Map<String, dynamic>> _actionRows(Object? node) => [
  for (final item in _walk(node))
    if (item["type"] == "actionRow") item.cast<String, dynamic>(),
];

List<Map<String, dynamic>> _urlRows(Object? node) => [
  for (final row in _actionRows(node))
    if (row["url"] is String && (row["url"] as String).isNotEmpty) row,
];

/// 去掉「管理综合页」（items 是本版明确收敛的对象）与分节的 id/title/icon。
Object? _prune(Object? node) {
  if (node is Map) {
    if (node["type"] == "manage") return null;
    final out = <String, dynamic>{};
    for (final entry in node.entries) {
      final key = entry.key.toString();
      if (node["type"] == "managedSections" && key == "items") {
        out[key] = [
          for (final item in (entry.value as List))
            {
              for (final field in (item as Map).entries)
                if (!["id", "title", "icon"].contains(field.key))
                  field.key.toString(): field.value,
            },
        ];
        continue;
      }
      final pruned = _prune(entry.value);
      if (pruned != null || entry.value is! Map) out[key] = pruned;
    }
    return out;
  }
  if (node is List) {
    final out = <Object?>[];
    for (final value in node) {
      final pruned = _prune(value);
      if (pruned != null) out.add(pruned);
    }
    return out;
  }
  return node;
}

Set<String> _strings(Object? node) {
  final out = <String>{};
  for (final item in _walk(node)) {
    for (final key in _copyKeys) {
      final value = item[key];
      if (value is String && value.isNotEmpty) out.add(value);
    }
    final chips = item["items"];
    if (chips is List) {
      for (final entry in chips) {
        if (entry is String && entry.isNotEmpty) out.add(entry);
      }
    }
  }
  return out;
}

/// 0.1.109 综合页里被 0.1.110 漏掉的节点（补回内容的比对基准）。
Map<String, dynamic> _restoredOf(Map<String, dynamic> baseViews) {
  final managed = _managedSections(baseViews);
  final byId = <String, Map>{
    for (final item in (managed["items"] as List))
      (item as Map)["id"] as String: item,
  };
  final jwChildren = (byId["jw"]!["children"] as List).cast<Map>();
  final headers = [
    for (final node in jwChildren)
      if (node["type"] == "styledText") node,
  ];
  final panels = [
    for (final node in jwChildren)
      if (node["type"] == "panel") node,
  ];
  expect(headers, hasLength(4), reason: "0.1.109 教务分组应有 4 段说明文字");
  expect(panels, hasLength(3), reason: "0.1.109 教务分组应有 3 张内联卡");
  final systemsRows = _actionRows(panels[1]);
  final casRows = _actionRows(panels[2]);
  expect(systemsRows, hasLength(6), reason: "常用教务与校园系统 6 行");
  expect(casRows, hasLength(1), reason: "官方统一认证 1 行");
  return {
    "shuttle_panel": byId["shuttle"]!["children"][0],
    "contacts_panel": byId["contacts"]!["children"][0],
    "facilities_panel": byId["facilities"]!["children"][0],
    "system_rows": systemsRows.sublist(3, 6),
    "cas_row": casRows.single,
    "headers": [for (final node in headers.take(3)) node["value"]],
    "tail_note": headers[3],
  };
}

String _encode(Object? value) => jsonEncode(value);

/// tap → panel(tone:card, radius 13, padding 12) → row(center) 的一级菜单行。
void _expectMenuRow(Map<String, dynamic> node, Map<String, String> spec) {
  final label = spec["label"]!;
  expect(node["type"], "tap", reason: label);
  expect(node["action"], spec["action"], reason: label);
  expect(node["radius"], _cardRadius, reason: label);
  final children = (node["children"] as List).cast<Map>();
  expect(children, hasLength(1), reason: label);
  final panel = children.single.cast<String, dynamic>();
  expect(panel.keys.toList()..sort(), [
    "children",
    "gap",
    "padding",
    "radius",
    "tone",
    "type",
  ], reason: label);
  expect(panel["type"], "panel", reason: label);
  expect(panel["tone"], "card", reason: label);
  expect(panel["radius"], _cardRadius, reason: label);
  expect(panel["padding"], _cardPadding, reason: label);
  expect(panel["gap"], 0, reason: label);
  final rows = (panel["children"] as List).cast<Map>();
  expect(rows, hasLength(1), reason: label);
  final row = rows.single.cast<String, dynamic>();
  expect(row["type"], "row", reason: label);
  expect(row["alignment"], "center", reason: label);
  expect(row["gap"], _rowGap, reason: label);
  expect(row["flex"], _rowFlex, reason: label);
  final inner = (row["children"] as List).cast<Map>();
  expect(inner, hasLength(3), reason: label);
  final icon = inner[0].cast<String, dynamic>();
  expect(icon["type"], "icon", reason: label);
  expect(icon["name"], spec["icon"], reason: label);
  final column = inner[1].cast<String, dynamic>();
  expect(column["type"], "column", reason: label);
  expect(column["gap"], _columnGap, reason: label);
  final texts = (column["children"] as List).cast<Map>();
  expect(texts, hasLength(2), reason: label);
  expect(texts[0]["value"], spec["label"], reason: label);
  expect(texts[0]["style"], "body", reason: label);
  expect(texts[1]["value"], spec["subtitle"], reason: label);
  expect(texts[1]["style"], "tiny", reason: label);
  expect(texts[1]["color"], "muted", reason: label);
  final tail = inner[2].cast<String, dynamic>();
  expect(tail["type"], "icon", reason: label);
  expect(tail["name"], "chevronRight", reason: label);
}

/// 外链行：同形状卡片包住原封不动的 actionRow。
Map<String, dynamic> _expectUrlRow(
  Map<String, dynamic> node,
  String url,
  Map<String, dynamic> baseRow,
) {
  expect(node["type"], "panel", reason: url);
  expect(node["tone"], "card", reason: url);
  expect(node["radius"], _cardRadius, reason: url);
  expect(node["padding"], 0, reason: url);
  final children = (node["children"] as List).cast<Map>();
  expect(children, hasLength(1), reason: url);
  final row = children.single.cast<String, dynamic>();
  expect(row["type"], "actionRow", reason: url);
  expect(row["url"], url, reason: url);
  // 整行与 0.1.109 逐字段相同：文案 / 图标 / badge / url / target 都没有重写。
  expect(_encode(row), _encode(baseRow), reason: url);
  return row;
}

/// 综合页的一级菜单行热区：tap 渲染成 borderRadius 13 的 InkWell。
Finder _menuRowFinder() => find.byWidgetPredicate(
  (widget) =>
      widget is InkWell &&
      widget.borderRadius == BorderRadius.circular(_cardRadius),
  description: "radius 13 的菜单行热区",
);

ExternalPlugin _plugin() => ExternalPlugin.fromJson(
  hostVersion: "1.39.0",
  manifestSource: File(_targetDir + "/manifest.json").readAsStringSync(),
  flowsSource: File(_targetDir + "/flows.json").readAsStringSync(),
  viewsSource: File(_targetDir + "/views.json").readAsStringSync(),
);

Future<void> _pump(WidgetTester tester, ExternalPlugin plugin) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final state = AppState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        home: ExternalPluginPage(
          pluginId: _pluginId,
          viewId: _pageId,
          pluginOverride: plugin,
          grantOverride: PluginGrant.fromManifestApproved(plugin.manifest),
          storageOverride: MemoryPluginStorage(),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pumpAndSettle();
}
void main() {
  final manifest = _readJson(_targetDir + "/manifest.json");
  final flows = _readJson(_targetDir + "/flows.json");
  final views = _readJson(_targetDir + "/views.json");
  final baseManifest = _readJson(_baseDir + "/manifest.json");
  final baseViews = _readJson(_baseDir + "/views.json");
  final restoreViews = _readJson(_restoreDir + "/views.json");

  group("0.1.111 结构与基线", () {
    test("V111/1 继承 0.1.110 / 0.1.109 冻结基线，hostRange 保持不变", () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + "/" + entry.key),
          entry.value,
          reason: "0.1.110/" + entry.key,
        );
      }
      for (final entry in _restoreSha256.entries) {
        expect(
          _sha256(_restoreDir + "/" + entry.key),
          entry.value,
          reason: "0.1.109/" + entry.key,
        );
      }
      expect(manifest["version"], "0.1.111");
      expect(baseManifest["version"], "0.1.110");
      expect(manifest["hostRange"], ">=1.39.0 <2.0.0");
      expect(manifest["hostRange"], baseManifest["hostRange"]);
      final featureList = (manifest["features"] as List).cast<String>();
      expect(featureList.length, lessThanOrEqualTo(20));
      expect(featureList.last, contains("补回"));
      final description = manifest["description"] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains("0.1.111"));
      expect(description, contains("hubCampusLife"));
      expect(_plugin().manifest.version, "0.1.111");
      expect(
        () => ExternalPlugin.fromJson(
          hostVersion: "1.38.0",
          manifestSource: File(_targetDir + "/manifest.json").readAsStringSync(),
          flowsSource: File(_targetDir + "/flows.json").readAsStringSync(),
          viewsSource: File(_targetDir + "/views.json").readAsStringSync(),
        ),
        throwsA(isA<PluginFailure>()),
        reason: "flows 仍带 saveSeg*As（1.39.0 才有），旧宿主必须继续被挡住",
      );
    });

    test("V111/2 全部流程与十二个页面都能被宿主解释器解析", () {
      for (final flowId in (flows["flows"] as Map).keys) {
        expect(
          () => DeclarativeFlow.fromDocument(
            flows.cast<String, Object?>(),
            flowId as String,
          ),
          returnsNormally,
          reason: flowId as String,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      expect(parsed.pageIds, hasLength(12));
      for (final pageId in [
        _pageId,
        _servicesPageId,
        _systemsPageId,
        _campusPageId,
      ]) {
        expect(parsed.page(pageId), isNotNull, reason: pageId);
      }
      for (final flow in (flows["flows"] as Map).values) {
        final steps = (flow as Map)["steps"] as List;
        expect(steps.length, lessThanOrEqualTo(_flowStepLimit));
      }
      final parser = File(
        "lib/plugins/runtime/declarative_flow.dart",
      ).readAsStringSync();
      expect(parser, contains("steps 须为 1..128 项数组"));
    });

    test("V111/3 flows.json 与 0.1.110 逐字节相同", () {
      expect(_sha256(_targetDir + "/flows.json"), _baseSha256["flows.json"]);
      expect(
        File(_targetDir + "/flows.json").readAsBytesSync(),
        File(_baseDir + "/flows.json").readAsBytesSync(),
      );
    });

    test("V111/4 综合页仍是两个分组 / 六行菜单，行卡形状不变", () {
      final managed = _managedSections(views);
      final items = (managed["items"] as List).cast<Map>();
      expect(items, hasLength(2));
      for (var i = 0; i < _hubSections.length; i++) {
        final section = items[i].cast<String, dynamic>();
        final spec = _hubSections[i];
        expect(section.keys.toList()..sort(), [
          "children",
          "icon",
          "id",
          "title",
        ]);
        expect(section["id"], spec["id"]);
        expect(section["title"], spec["title"]);
        expect(section["icon"], spec["icon"]);
      }
      final studyRows = (items[0]["children"] as List).cast<Map>();
      final jwRows = (items[1]["children"] as List).cast<Map>();
      expect(studyRows, hasLength(5), reason: "校历与学业应为 5 行");
      expect(jwRows, hasLength(1), reason: "教务数据应为 1 行");
      for (var i = 0; i < 5; i++) {
        _expectMenuRow(studyRows[i].cast<String, dynamic>(), _hubRows[i]);
      }
      _expectMenuRow(jwRows[0].cast<String, dynamic>(), _hubRows[5]);
      expect(_actionRows(_page(views, _pageId)), isEmpty, reason: "综合页不该再有直铺的 actionRow");
      final hubText = jsonEncode(_page(views, _pageId));
      for (final text in ["校医院急诊", "青义校区（油库）", "师生综合服务大厅"]) {
        expect(hubText.contains(text), isFalse, reason: text);
      }
    });

    test("V111/5 hubCampusLife 的三块内容与 0.1.109 逐字段相同", () {
      final restored = _restoredOf(restoreViews);
      final campus = _page(views, _campusPageId);
      expect(campus["title"], "校园与生活");
      expect((campus["routes"] as Map)["back"], _pageId);
      final rows = (campus["root"]["children"] as List).cast<Map>();
      expect(rows, hasLength(6), reason: "3 个小标题 + 3 块内容");
      for (var i = 0; i < _campusHeaders.length; i++) {
        final header = rows[i * 2].cast<String, dynamic>();
        expect(header["type"], "styledText", reason: _campusHeaders[i]);
        expect(header["style"], "subtitle", reason: _campusHeaders[i]);
        expect(header["value"], _campusHeaders[i], reason: _campusHeaders[i]);
      }
      expect(_encode(rows[1]), _encode(restored["shuttle_panel"]));
      expect(_encode(rows[3]), _encode(restored["contacts_panel"]));
      expect(_encode(rows[5]), _encode(restored["facilities_panel"]));

      final sheets = [
        for (final node in _walk(rows[1]))
          if (node["type"] == "sheet") node,
      ];
      expect(sheets, hasLength(2), reason: "校园班车应有 2 张 sheet");
      final firstChips = (sheets[0]["children"] as List).first as Map;
      expect(firstChips["type"], "chips");
      expect(firstChips["items"], [
        "7:20",
        "8:00",
        "9:20",
        "10:00",
        "12:00",
        "13:20",
        "16:00",
      ]);
      final secondChips = (sheets[1]["children"] as List).first as Map;
      expect(secondChips["items"], [
        "7:20",
        "8:00",
        "9:20",
        "10:00",
        "12:00",
        "13:20",
        "17:50",
        "20:30",
      ]);

      final telRows = _urlRows(rows[3]);
      expect([for (final row in telRows) row["url"]], _telUrls);
      expect([for (final row in telRows) row["trailingText"]], [
        "0816-2419120",
        "0816-6332173",
        "0816-6089286",
        "0816-6089289",
      ]);
      for (final row in telRows) {
        expect(row["badge"], isNull, reason: row["label"] as String);
      }

      final blocks = [
        for (final node in _walk(rows[5]))
          if (node["type"] == "padding") node,
      ];
      expect(blocks, hasLength(4), reason: "校园服务应有 4 块内联说明");
      final blockTitles = <String>[];
      for (final block in blocks) {
        final column = (block["children"] as List).first as Map;
        final row = (column["children"] as List).first as Map;
        blockTitles.add(((row["children"] as List).first as Map)["value"] as String);
      }
      expect(blockTitles, ["图书馆", "学生食堂", "游泳池", "师生综合服务大厅"]);
    });

    test("V111/6 hubJwServices 补回三个组标题与四行，原有五块只后移一位", () {
      final restored = _restoredOf(restoreViews);
      final services = _page(views, _servicesPageId);
      final blocks = (services["root"]["children"] as List).cast<Map>();
      expect(blocks, hasLength(13), reason: "3 个组标题 + 8 张外链卡 + 1 张回跳卡 + 1 段说明");
      for (final entry in {
        0: _jwHeaders[0],
        6: _jwHeaders[1],
        10: _jwHeaders[2],
      }.entries) {
        final header = blocks[entry.key].cast<String, dynamic>();
        expect(header["type"], "styledText", reason: entry.value);
        expect(header["style"], "subtitle", reason: entry.value);
        expect(header["value"], entry.value, reason: entry.value);
      }
      expect(_encode(blocks[12]), _encode(restored["tail_note"]));
      expect((blocks[12] as Map)["value"], _jwTailNote);

      final baseBlocks = (_page(baseViews, _servicesPageId)["root"]["children"] as List)
          .cast<Map>();
      expect(baseBlocks, hasLength(5), reason: "0.1.110 的教务服务页原有 5 块");
      for (var i = 0; i < baseBlocks.length; i++) {
        expect(_encode(blocks[i + 1]), _encode(baseBlocks[i]), reason: "原有第 ${i + 1} 块");
      }
      expect((blocks[5] as Map)["action"], "openJwPortal");

      final baseRows = {
        for (final row in _urlRows(_managedSections(restoreViews)))
          row["url"] as String: row,
      };
      for (var i = 0; i < _restoredSystemUrls.length; i++) {
        _expectUrlRow(
          blocks[7 + i].cast<String, dynamic>(),
          _restoredSystemUrls[i],
          baseRows[_restoredSystemUrls[i]]!,
        );
      }
      _expectUrlRow(blocks[11].cast<String, dynamic>(), _casUrl, baseRows[_casUrl]!);
      final calendarRow = ((blocks[8] as Map)["children"] as List).single as Map;
      expect(calendarRow["url"], _restoredSystemUrls[1]);
      expect(calendarRow["badge"], isNull, reason: "校历那一行本来就不带 badge");
      expect(calendarRow["target"], "external");

      final systems = _page(views, _systemsPageId);
      expect([
        for (final row in (systems["root"]["children"] as List).cast<Map>())
          if (row["type"] == "panel") (row["children"] as List).single["url"],
      ], _systemsUrls);
    });

    test("V111/7 0.1.109 全量文案与外链行全量落在 0.1.111 的四个页面", () {
      final baseHub = _page(restoreViews, _pageId);
      final baseStrings = _strings(_prune(baseHub));
      final afterStrings = <String>{};
      for (final name in [_pageId, _servicesPageId, _systemsPageId, _campusPageId]) {
        afterStrings.addAll(_strings(_page(views, name)));
      }
      final merged = _hubRows[3]["subtitle"]!;
      for (final fragment in _mergedFragments) {
        expect(merged.contains(fragment), isTrue, reason: fragment);
        afterStrings.add(merged);
      }
      final missing = [
        for (final text in baseStrings)
          if (!afterStrings.contains(text) &&
              !_mergedFragments.any((fragment) => fragment == text && merged.contains(fragment)))
            text,
      ];
      expect(missing, isEmpty, reason: "0.1.109 综合页的文案一段都不许丢");
      expect(
        baseStrings.length,
        90,
        reason: "0.1.109 综合页应抽出 90 段文案（含 url 与 badge），少于这个数说明提取退化了",
      );

      final baseRows = _urlRows(baseHub);
      expect(baseRows, hasLength(15), reason: "11 条教务外链 + 4 条校园电话");
      final afterRows = <String>{};
      for (final name in [_pageId, _servicesPageId, _systemsPageId, _campusPageId]) {
        for (final row in _urlRows(_page(views, name))) {
          afterRows.add(_encode(row));
        }
      }
      for (final row in baseRows) {
        expect(
          afterRows.contains(_encode(row)),
          isTrue,
          reason: "外链 / 电话行没有原样出现：" + (row["url"] as String),
        );
      }
    });

    test("V111/8 管理入口只列真实分节，routes 与其余页面等价", () {
      final manage = _manageNode(views);
      final items = (manage["items"] as List).cast<Map>();
      expect(items, hasLength(2), reason: "只列实际存在的 2 个分节");
      expect([for (final item in items) item["id"]], ["calendar", "jw"]);
      expect([for (final item in items) item["label"]], ["校历与学业", "教务数据"]);
      final baseManage = _manageNode(baseViews);
      for (final key in [
        "label",
        "title",
        "hint",
        "action",
        "orderField",
        "pinnedField",
        "hiddenField",
        "failureText",
      ]) {
        expect(manage[key], baseManage[key], reason: key);
      }

      final routes = (_page(views, _pageId)["routes"] as Map).cast<String, dynamic>();
      expect(routes, {
        "openCalendar": "calendar",
        "openInnovation": "innovation",
        "openJwPortal": "jwPortal",
        "openJwServices": _servicesPageId,
        "openJwSystems": _systemsPageId,
        "openCampusLife": _campusPageId,
      });
      final pages = views["pages"] as Map;
      for (final target in routes.values) {
        expect(pages.containsKey(target), isTrue, reason: target as String);
      }
      for (final section in (_managedSections(views)["items"] as List).cast<Map>()) {
        for (final row in (section["children"] as List).cast<Map>()) {
          expect(routes.containsKey(row["action"]), isTrue, reason: row["action"] as String);
        }
      }

      final basePages = (baseViews["pages"] as Map).cast<String, dynamic>();
      expect(pages.keys.toSet(), {...basePages.keys, _campusPageId});
      for (final name in _frozenPages) {
        expect(_encode(pages[name]), _encode(basePages[name]), reason: name);
      }
      final hub = _page(views, _pageId);
      final baseHub = _page(baseViews, _pageId);
      for (final key in [
        "title",
        "actions",
        "background",
        "onLoad",
        "titleSize",
        "listPadding",
      ]) {
        expect(_encode(hub[key]), _encode(baseHub[key]), reason: key);
      }
      final children = (hub["root"]["children"] as List);
      final baseChildren = (baseHub["root"]["children"] as List);
      expect(children, hasLength(4));
      for (final index in [1, 3]) {
        expect(_encode(children[index]), _encode(baseChildren[index]), reason: "$index");
      }
    });
  });

  group("0.1.111 综合页与二级页实际渲染", () {
    testWidgets("V111/9 真实 views 渲染 6 张菜单行卡（含补回的两行）", (tester) async {
      await _pump(tester, _plugin());
      expect(_menuRowFinder(), findsNWidgets(6), reason: "综合页应有 6 行可点菜单");
      for (final row in _hubRows) {
        expect(find.text(row["label"]!), findsOneWidget, reason: row["label"]!);
        expect(find.text(row["subtitle"]!), findsOneWidget, reason: row["subtitle"]!);
      }
      for (final section in _hubSections) {
        expect(find.text(section["title"]!), findsOneWidget, reason: section["title"]!);
      }
      expect(find.text(_badgeLabel), findsNothing, reason: "综合页不该再有外链 badge");
      expect(find.text("校医院急诊"), findsNothing, reason: "电话行应在二级页");
      expect(tester.takeException(), isNull);
    });

    testWidgets("V111/10 两个二级页都能进得去、内容在位、BackButton 回得来", (tester) async {
      await _pump(tester, _plugin());

      await tester.tap(find.text("校园与生活"));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, "校园与生活"), findsOneWidget);
      for (final header in _campusHeaders) {
        expect(find.text(header), findsOneWidget, reason: header);
      }
      expect(find.text("青义校区（油库） → 西山校区（行政楼）"), findsOneWidget);
      expect(find.text("西山校区（子云路） → 青义校区（油库）"), findsOneWidget);
      expect(find.text("校医院急诊"), findsOneWidget);
      expect(find.text("网络与信息化处"), findsOneWidget);
      expect(find.text("图书馆"), findsOneWidget);
      expect(find.text("师生综合服务大厅"), findsOneWidget);
      expect(find.text("首班 7:20 · 末班 16:00 · 共 7 班"), findsOneWidget);
      expect(find.text("首班 7:20 · 末班 20:30 · 共 8 班"), findsOneWidget);
      expect(find.text(_badgeLabel), findsNothing, reason: "电话行不带 badge");
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text("校历与学业"), findsOneWidget, reason: "BackButton 应回到综合页");
      expect(_menuRowFinder(), findsNWidgets(6));

      await tester.tap(find.text("教务服务"));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, "教务服务"), findsOneWidget);
      for (final header in _jwHeaders) {
        expect(find.text(header), findsOneWidget, reason: header);
      }
      expect(find.text("一站式服务大厅"), findsOneWidget);
      expect(find.text("图书馆"), findsOneWidget);
      expect(find.text("打开官方统一认证"), findsOneWidget);
      expect(find.text("教务数据查询（原生）"), findsOneWidget);
      expect(
        find.text(_badgeLabel),
        findsNWidgets(7),
        reason: "4 条教务服务 + 一站式 + 图书馆 + 统一认证（校历不带 badge）",
      );
      expect(tester.takeException(), isNull);
    });
  });
}