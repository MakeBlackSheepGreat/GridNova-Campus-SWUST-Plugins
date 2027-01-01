// 0.1.110 parity 验证（综合页从长列表直铺改成二级菜单 + 两个二级页）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_110_parity.dart
//
// 覆盖：
// 1. 0.1.109 冻结基线哈希、0.1.110 manifest（版本 / hostRange 仍 >=1.39.0 <2.0.0 /
//    features 尾部条目）；旧宿主 1.38.0 仍必须被挡住；
// 2. 全部流程与十一个页面都能被宿主解释器解析，步数没顶穿 1..128；
// 3. `flows.json` 与 0.1.109 逐字节相同——本版仍是 views-only；
// 4. 综合页只剩两个菜单分组 / 四行菜单：每个分组是 managedSections 的一个 section，
//    每行是 tap → panel(tone:card, radius 13, padding 12) → row(center)，
//    行内 = icon + column（标题 + tiny 副标题）+ chevronRight；综合页里一个 actionRow
//    都没有（旧行不再直铺）；
// 5. 两个新页存在：`hubJwServices` 5 行、`hubJwSystems` 3 行，`routes.back` 都指回 hub；
// 6. 全部外链行的 actionRow 与 0.1.109 逐字段相同（url / badge / target / 文案一字未改）；
// 7. hub.routes 的五个映射（含新增 openJwServices / openJwSystems）与两个新页的回跳；
// 8. views 其余部分等价：另外 8 个页面、hub.root 的第 1/2/4 个子节点逐字段相同；
// 9. widget 级：真实 views 挂 ExternalPluginPage，综合页渲染 4 张可点行卡、旧行全不在；
//    点「教务服务」按宿主 route 解析 push 到 hubJwServices（4 张外链卡 + 1 张回跳卡），
//    BackButton 回到综合页；再点「常用教务系统」到 hubJwSystems（3 张外链卡）。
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
const String _targetDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.110";
const String _baseDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.109";
const String _pluginId = "cn.swust.campus-v2";

/// 0.1.109 冻结基线哈希。
const Map<String, String> _baseSha256 = {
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

/// 八个在 0.1.110 里一个字段都不许动的页面。
const List<String> _frozenPages = [
  "academics",
  "calendar",
  "innovation",
  "innovationDetail",
  "credit",
  "auth",
  "jwPortal",
  "plan",
];

/// 综合页四行菜单（按顺序）。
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

/// 0.1.110 的两个新页里应保留的外链（顺序即页面顺序）。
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

/// 本版不再直铺在综合页上的标题（旧行）。
const List<String> _retiredHubTexts = [
  "特色培养",
  "校园班车",
  "校园电话",
  "校园设施",
  "一站式服务大厅",
  "图书馆",
  "打开官方统一认证",
  "校医院急诊",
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

List<Map<String, dynamic>> _actionRows(Object? node) => [
  for (final item in _walk(node))
    if (item["type"] == "actionRow") item.cast<String, dynamic>(),
];

/// 0.1.109 综合页里的外链行（用作「url 与 badge 一字未改」的比对基准）。
List<Map<String, dynamic>> _baseUrlRows(Map<String, dynamic> baseViews) => [
  for (final row in _actionRows(_managedSections(baseViews)["items"]))
    // tel: 电话行不属于「教务外链」，本版只比对 http(s) 行。
    if (row["url"] is String && (row["url"] as String).startsWith("http")) row,
];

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
  expect(row["badge"], _badgeLabel, reason: url);
  expect(row["badgeTone"], "warning", reason: url);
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

Future<void> _pumpHub(WidgetTester tester, ExternalPlugin plugin) async {
  tester.view.physicalSize = const Size(1000, 1800);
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

  group("0.1.110 结构与基线", () {
    test("V110/1 继承 0.1.109 冻结基线，hostRange 保持不变", () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + "/" + entry.key),
          entry.value,
          reason: "0.1.109/" + entry.key,
        );
      }
      expect(manifest["version"], "0.1.110");
      expect(baseManifest["version"], "0.1.109");
      expect(manifest["hostRange"], ">=1.39.0 <2.0.0");
      expect(manifest["hostRange"], baseManifest["hostRange"]);
      final featureList = (manifest["features"] as List).cast<String>();
      expect(featureList.length, lessThanOrEqualTo(20));
      expect(featureList.last, contains("二级菜单"));
      final description = manifest["description"] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains("0.1.110"));
      expect(description, contains("views"));
      expect(_plugin().manifest.version, "0.1.110");
      expect(
        () => ExternalPlugin.fromJson(
          hostVersion: "1.38.0",
          manifestSource: File(
            _targetDir + "/manifest.json",
          ).readAsStringSync(),
          flowsSource: File(
            _targetDir + "/flows.json",
          ).readAsStringSync(),
          viewsSource: File(
            _targetDir + "/views.json",
          ).readAsStringSync(),
        ),
        throwsA(isA<PluginFailure>()),
        reason: "flows 仍带 saveSeg*As（1.39.0 才有），旧宿主必须继续被挡住",
      );
    });

    test("V110/2 全部流程与十一个页面都能被宿主解释器解析", () {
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
      expect(parsed.pageIds, hasLength(11));
      for (final pageId in [_pageId, _servicesPageId, _systemsPageId]) {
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

    test("V110/3 flows.json 与 0.1.109 逐字节相同", () {
      expect(_sha256(_targetDir + "/flows.json"), _baseSha256["flows.json"]);
      expect(
        File(_targetDir + "/flows.json").readAsBytesSync(),
        File(_baseDir + "/flows.json").readAsBytesSync(),
      );
    });

    test("V110/4 综合页只剩两个分组 / 四行菜单，旧行不再直铺", () {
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
      expect(studyRows, hasLength(3), reason: "校历与学业应有 3 行");
      expect(jwRows, hasLength(1), reason: "教务数据应有 1 行");
      _expectMenuRow(studyRows[0].cast<String, dynamic>(), _hubRows[0]);
      _expectMenuRow(studyRows[1].cast<String, dynamic>(), _hubRows[1]);
      _expectMenuRow(studyRows[2].cast<String, dynamic>(), _hubRows[2]);
      _expectMenuRow(jwRows[0].cast<String, dynamic>(), _hubRows[3]);
      expect(_actionRows(_page(views, _pageId)), isEmpty, reason: "综合页不该再有直铺的 actionRow");
      final hubText = jsonEncode(_page(views, _pageId));
      for (final text in _retiredHubTexts) {
        expect(hubText.contains("\"value\": \"" + text + "\""), isFalse, reason: text);
      }
    });

    test("V110/5 两个新页存在且分别 5 行 / 3 行，back 都指回综合页", () {
      final services = _page(views, _servicesPageId);
      final systems = _page(views, _systemsPageId);
      expect(services["title"], "教务服务");
      expect(systems["title"], "常用教务系统");
      expect((services["routes"] as Map)["back"], _pageId);
      expect((systems["routes"] as Map)["back"], _pageId);
      expect((services["routes"] as Map)["openJwPortal"], "jwPortal");
      final serviceRows = (services["root"]["children"] as List).cast<Map>();
      final systemRows = (systems["root"]["children"] as List).cast<Map>();
      expect(serviceRows, hasLength(5), reason: "教务服务页应有 5 行");
      expect(systemRows, hasLength(3), reason: "常用教务系统页应有 3 行");
      // 第 5 行是回跳综合页「教务数据」的原生查询入口，不再是外链。
      _expectMenuRow(serviceRows[4].cast<String, dynamic>(), _hubRows[3]);
    });

    test("V110/6 外链行的 url 与 badge 与 0.1.109 逐字段相同", () {
      final baseRows = _baseUrlRows(baseViews);
      expect(
        baseRows,
        hasLength(11),
        reason: "0.1.109 教务服务 4 行 + 常用系统 6 行 + 统一认证 1 行外链",
      );
      final baseByUrl = {for (final row in baseRows) row["url"] as String: row};
      final serviceRows = (_page(views, _servicesPageId)["root"]["children"] as List)
          .cast<Map>();
      final systemRows = (_page(views, _systemsPageId)["root"]["children"] as List)
          .cast<Map>();
      for (var i = 0; i < _servicesUrls.length; i++) {
        final url = _servicesUrls[i];
        _expectUrlRow(
          serviceRows[i].cast<String, dynamic>(),
          url,
          baseByUrl[url]!,
        );
      }
      for (var i = 0; i < _systemsUrls.length; i++) {
        final url = _systemsUrls[i];
        _expectUrlRow(
          systemRows[i].cast<String, dynamic>(),
          url,
          baseByUrl[url]!,
        );
      }
      // 两个新页把所有保留的外链写全了，且没有多出别的 url。
      final keptUrls = [..._servicesUrls, ..._systemsUrls];
      for (final url in keptUrls) {
        expect(baseByUrl.containsKey(url), isTrue, reason: url);
      }
      final renderedUrls = [
        for (final row in [...serviceRows, ...systemRows])
          if (row["type"] == "panel") (row["children"] as List).single["url"],
      ];
      expect(renderedUrls, keptUrls);
    });

    test("V110/7 routes 五个映射与两个新页回跳都按宿主规则可解析", () {
      final routes = (_page(views, _pageId)["routes"] as Map).cast<String, dynamic>();
      expect(routes, {
        "openCalendar": "calendar",
        "openInnovation": "innovation",
        "openJwPortal": "jwPortal",
        "openJwServices": _servicesPageId,
        "openJwSystems": _systemsPageId,
      });
      final pages = (views["pages"] as Map);
      for (final target in routes.values) {
        expect(pages.containsKey(target), isTrue, reason: target as String);
      }
      // 菜单行的 action 必须真的能在本页 routes 里找到目标页。
      final managed = _managedSections(views);
      for (final section in (managed["items"] as List).cast<Map>()) {
        for (final row in (section["children"] as List).cast<Map>()) {
          expect(
            routes.containsKey(row["action"]),
            isTrue,
            reason: row["action"] as String,
          );
        }
      }
      expect((_page(views, _servicesPageId)["routes"] as Map)["back"], _pageId);
      expect((_page(views, _systemsPageId)["routes"] as Map)["back"], _pageId);
    });

    test("V110/8 views 其余部分与 0.1.109 逐字段等价", () {
      final pages = (views["pages"] as Map).cast<String, dynamic>();
      final basePages = (baseViews["pages"] as Map).cast<String, dynamic>();
      expect(pages.keys.toSet(), {...basePages.keys, _servicesPageId, _systemsPageId});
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
      for (final index in [0, 1, 3]) {
        expect(_encode(children[index]), _encode(baseChildren[index]), reason: "$index");
      }
    });
  });

  group("0.1.110 综合页实际渲染", () {
    testWidgets("V110/9 真实 views 渲染 4 张菜单行卡，旧行全不在", (tester) async {
      await _pumpHub(tester, _plugin());
      expect(
        _menuRowFinder(),
        findsNWidgets(4),
        reason: "综合页只该有 4 行可点菜单",
      );
      for (final row in _hubRows) {
        expect(find.text(row["label"]!), findsOneWidget, reason: row["label"]);
        expect(find.text(row["subtitle"]!), findsOneWidget, reason: row["subtitle"]);
      }
      for (final section in _hubSections) {
        expect(find.text(section["title"]!), findsOneWidget, reason: section["title"]);
      }
      for (final text in _retiredHubTexts) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.text(_badgeLabel), findsNothing, reason: "综合页不该再有外链 badge");
      expect(tester.takeException(), isNull);
    });

    testWidgets("V110/10 点「教务服务」按宿主 route 推到 hubJwServices，返回后还在综合页", (
      tester,
    ) async {
      await _pumpHub(tester, _plugin());
      await tester.tap(find.text("教务服务"));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(AppBar, "教务服务"),
        findsOneWidget,
        reason: "应推到 hubJwServices 页",
      );
      expect(find.text("教学管理信息服务平台"), findsOneWidget);
      expect(find.text("学业情况 / 培养方案"), findsOneWidget);
      expect(find.text(_badgeLabel), findsNWidgets(4), reason: "4 条外链行都还带 badge");
      expect(
        _menuRowFinder(),
        findsOneWidget,
        reason: "第 5 行是回跳原生查询的菜单行",
      );
      expect(find.text("教务数据查询（原生）"), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text("校历与学业"), findsOneWidget, reason: "BackButton 应回到综合页");
      expect(_menuRowFinder(), findsNWidgets(4));

      await tester.tap(find.text("常用教务系统"));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, "常用教务系统"), findsOneWidget);
      expect(find.text("新教务系统"), findsOneWidget);
      expect(find.text("老教务系统"), findsOneWidget);
      expect(find.text("实验教务系统"), findsOneWidget);
      expect(find.text(_badgeLabel), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });
}
