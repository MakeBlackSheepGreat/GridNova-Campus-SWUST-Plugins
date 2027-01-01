// 0.1.109 parity 验证（教务数据查询页的新版教务服务清单由裸行改成圆角卡）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_109_parity.dart
//
// 覆盖：
// 1. 0.1.108 冻结基线哈希、0.1.109 manifest（版本 / hostRange 保持 1.39.0 不变 /
//    features 尾部条目）；旧宿主 1.38.0 仍必须被挡住；
// 2. 全部流程与九个页面都能被宿主解释器解析，步数没顶穿 1..128；
// 3. `flows.json` 与 0.1.108 逐字节相同——本版是 views-only；
// 4. `jwServices.item` 形如 `panel tone:card / radius 13 / padding 12 / gap 6`，内层
//    row 的 `flex` 与 badge/标题两个子节点一字未改，`itemBottomPadding` 仍是 8；
// 5. 同页 `planPdfResultCards.item`（以及整个节点）一个字段都没被动过；
// 6. views 其余部分等价：把两端 `jwServices.item` 摘掉后整份文档逐字段相同（键顺序
//    也算，因为 jsonEncode 保序）；
// 7. widget 级：真实 views 的 `jwServices` 节点挂真实 `DeclarativePage`，绑两条数据后
//    渲染出 2 个 radius 13 的圆角卡（badge 文案与标题都在）；同一节点换回 0.1.108 的
//    裸行 item 则一个卡都没有——「变卡」来自这次改动本身，不是别的容器凑数。
//
// 只读插件制品 JSON 与宿主实现源码；0 网络、0 真实账号或成绩、0 设备、0 签名。

import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:gridnova_campus/plugins/contracts/plugin_manifest.dart";
import "package:gridnova_campus/plugins/runtime/declarative_flow.dart";
import "package:gridnova_campus/plugins/runtime/declarative_page.dart";
import "package:gridnova_campus/plugins/runtime/declarative_views.dart";
import "package:gridnova_campus/plugins/runtime/external_plugin.dart";

const String _pageId = "jwPortal";
const String _collectionId = "jwServices";
const String _planPdfCollectionId = "planPdfResultCards";
const String _targetDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.109";
const String _baseDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.108";

/// 0.1.108 冻结基线哈希。
const Map<String, String> _baseSha256 = {
  "manifest.json":
      "43346d259a6b9d41e41bd01690bcf76b8b499e8caa66d625214d19207be275c2",
  "flows.json":
      "676e91cc9846e8d94338a1a8cc11e5dd79d39104346ef65f9161c0eecdd92ebf",
  "views.json":
      "438b8ddfee63bd349fbeffd4939e522a8c8ed4b57bb64de3ddb38afc001beaaa",
};

/// 宿主流程步数上限（steps 须为 1..128 项数组）。
const int _flowStepLimit = 128;

/// 本次改动的卡片口径。
const double _cardRadius = 13;
const num _cardPadding = 12;
const num _cardGap = 6;
const int _itemBottomPadding = 8;
const List<int> _rowFlex = [2, 5];

/// widget 级夹具：两条服务清单行（合成数据，非真实账号内容）。
const List<Map<String, Object?>> _rows = [
  {"group": "教学服务", "name": "课表查询"},
  {"group": "成绩服务", "name": "成绩查询"},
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

Map<String, dynamic> _collectionNode(
  Map<String, dynamic> views,
  String pageId,
  String collectionId,
) {
  final pages = views["pages"];
  if (pages is! Map) {
    throw StateError("views 文档缺少 pages 映射");
  }
  final page = pages[pageId];
  if (page is! Map) {
    throw StateError("views 缺少页面 " + pageId);
  }
  final hits = [
    for (final node in _walk(page))
      if (node["type"] == "collection" && node["id"] == collectionId) node,
  ];
  if (hits.length != 1) {
    throw StateError(
      pageId + " 里 " + collectionId + " 应恰好 1 个，实际 " + hits.length.toString(),
    );
  }
  return hits.single.cast<String, dynamic>();
}

Map<String, dynamic> _item(
  Map<String, dynamic> views,
  String pageId,
  String collectionId,
) {
  final item = _collectionNode(views, pageId, collectionId)["item"];
  if (item is! Map) {
    throw StateError(collectionId + ".item 不是对象");
  }
  return item.cast<String, dynamic>();
}

/// 把某一端的 `jwServices.item` 整个摘掉，用来判定「其余部分是否逐字段等价」。
Map<String, dynamic> _withoutItem(
  Map<String, dynamic> views,
  String pageId,
  String collectionId,
) {
  final copy =
      (jsonDecode(jsonEncode(views)) as Map).cast<String, dynamic>();
  _collectionNode(copy, pageId, collectionId).remove("item");
  return copy;
}

/// radius 13 且带描边的圆角容器 = 这次加上的卡片（badge 用的是 G20，不会混进来）。
Finder _cardFinder() => find.byWidgetPredicate((widget) {
  if (widget is! Container) return false;
  final decoration = widget.decoration;
  return decoration is BoxDecoration &&
      decoration.borderRadius == BorderRadius.circular(_cardRadius) &&
      decoration.border != null;
}, description: "radius " + _cardRadius.toStringAsFixed(0) + " 圆角卡");

Future<void> _pumpJwServices(
  WidgetTester tester,
  Map<String, dynamic> views,
) async {
  final node = <String, dynamic>{
    ..._collectionNode(views, _pageId, _collectionId),
  };
  final page = DeclarativeViews.parse({
    "schemaVersion": 2,
    "pages": {
      _pageId: {
        "title": "教务数据查询",
        "root": {
          "type": "column",
          "children": [node],
        },
      },
    },
  }).page(_pageId)!;
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DeclarativePage(
          definition: page,
          data: const <String, Object?>{"jwServices": _rows},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final manifest = _readJson(_targetDir + "/manifest.json");
  final flows = _readJson(_targetDir + "/flows.json");
  final views = _readJson(_targetDir + "/views.json");
  final baseManifest = _readJson(_baseDir + "/manifest.json");
  final baseViews = _readJson(_baseDir + "/views.json");

  group("0.1.109 结构与基线", () {
    test("V109/1 继承 0.1.108 冻结基线，hostRange 保持不变", () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + "/" + entry.key),
          entry.value,
          reason: "0.1.108/" + entry.key,
        );
      }
      expect(manifest["version"], "0.1.109");
      expect(baseManifest["version"], "0.1.108");
      // 本版没有用任何新宿主字段：下限一个字都不许抬。
      expect(manifest["hostRange"], ">=1.39.0 <2.0.0");
      expect(manifest["hostRange"], baseManifest["hostRange"]);
      final featureList = (manifest["features"] as List).cast<String>();
      expect(featureList.length, lessThanOrEqualTo(20));
      expect(featureList.last, contains("圆角卡"));
      final description = manifest["description"] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains("0.1.109"));
      expect(description, contains("views"));
      final artifact = ExternalPlugin.fromJson(
        hostVersion: "1.39.0",
        manifestSource: File(_targetDir + "/manifest.json").readAsStringSync(),
        flowsSource: File(_targetDir + "/flows.json").readAsStringSync(),
        viewsSource: File(_targetDir + "/views.json").readAsStringSync(),
      );
      expect(artifact.manifest.version, "0.1.109");
      // flows 仍带 saveSeg*As（1.39.0 才有）：旧宿主必须继续被挡住。
      expect(
        () => ExternalPlugin.fromJson(
          hostVersion: "1.38.0",
          manifestSource: File(
            _targetDir + "/manifest.json",
          ).readAsStringSync(),
          flowsSource: File(_targetDir + "/flows.json").readAsStringSync(),
          viewsSource: File(_targetDir + "/views.json").readAsStringSync(),
        ),
        throwsA(isA<PluginFailure>()),
      );
    });

    test("V109/2 全部流程与九个页面都能被宿主解释器解析", () {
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
      expect(DeclarativeViews.parse(views).pageIds, hasLength(9));
      expect(
        DeclarativeViews.parse(views).page(_pageId),
        isNotNull,
        reason: "教务数据查询页必须还在",
      );
      for (final flow in (flows["flows"] as Map).values) {
        final steps = (flow as Map)["steps"] as List;
        expect(steps.length, lessThanOrEqualTo(_flowStepLimit));
      }
      final parser = File("lib/plugins/runtime/declarative_flow.dart")
          .readAsStringSync();
      expect(parser, contains("steps 须为 1..128 项数组"));
    });

    test("V109/3 flows.json 与 0.1.108 逐字节相同", () {
      expect(_sha256(_targetDir + "/flows.json"), _baseSha256["flows.json"]);
      expect(
        File(_targetDir + "/flows.json").readAsBytesSync(),
        File(_baseDir + "/flows.json").readAsBytesSync(),
      );
    });

    test("V109/4 jwServices.item 变成 panel 卡，内层 row 与两个子节点未变", () {
      final collection = _collectionNode(views, _pageId, _collectionId);
      final item = _item(views, _pageId, _collectionId);
      expect(item.keys.toList(), [
        "type",
        "tone",
        "radius",
        "padding",
        "gap",
        "children",
      ]);
      expect(item["type"], "panel");
      expect(item["tone"], "card");
      expect(item["radius"], _cardRadius);
      expect(item["padding"], _cardPadding);
      expect(item["gap"], _cardGap);
      final children = (item["children"] as List).cast<Map>();
      expect(children, hasLength(1));
      final row = children.single.cast<String, dynamic>();
      expect(row["type"], "row");
      expect(row["alignment"], "center");
      expect(row["flex"], _rowFlex);
      final inner = (row["children"] as List).cast<Map>();
      expect(inner, hasLength(2));
      final badge = inner[0].cast<String, dynamic>();
      expect(badge["type"], "badge");
      expect(badge["label"], "{{group}}");
      expect(badge["tone"], "accent");
      final text = inner[1].cast<String, dynamic>();
      expect(text["type"], "styledText");
      expect(text["value"], "{{name}}");
      expect(text["style"], "body");
      expect(collection["itemBottomPadding"], _itemBottomPadding);
      // 新卡里那一层 row 就是基线 item 本身：逐字段相同，只换了父节点。
      expect(
        jsonEncode(row),
        jsonEncode(_item(baseViews, _pageId, _collectionId)),
      );
    });

    test("V109/5 planPdfResultCards 的卡片形状没被动过", () {
      final item = _item(views, _pageId, _planPdfCollectionId);
      final baseItem = _item(baseViews, _pageId, _planPdfCollectionId);
      expect(jsonEncode(item), jsonEncode(baseItem));
      expect(
        jsonEncode(_collectionNode(views, _pageId, _planPdfCollectionId)),
        jsonEncode(_collectionNode(baseViews, _pageId, _planPdfCollectionId)),
      );
      expect(item["type"], "panel");
      expect(item["radius"], 12, reason: "培养方案卡仍是 12，本版不动它");
    });

    test("V109/6 views 其余部分与 0.1.108 逐字段等价", () {
      expect(
        jsonEncode(_withoutItem(views, _pageId, _collectionId)),
        jsonEncode(_withoutItem(baseViews, _pageId, _collectionId)),
      );
      final pages = (views["pages"] as Map).keys.toSet();
      expect(pages, (baseViews["pages"] as Map).keys.toSet());
      expect(pages, hasLength(9));
    });
  });

  group("0.1.109 服务清单实际渲染", () {
    testWidgets("V109/7 真实 jwServices 渲染 2 张圆角卡；基线裸行一张都没有", (
      tester,
    ) async {
      await _pumpJwServices(tester, views);
      expect(
        _cardFinder(),
        findsNWidgets(2),
        reason: "两条数据应各自渲染成一张 radius 13 的圆角卡",
      );
      for (final row in _rows) {
        expect(find.text(row["group"]! as String), findsOneWidget);
        expect(find.text(row["name"]! as String), findsOneWidget);
      }
      final first = _cardFinder().at(0);
      expect(
        find.descendant(of: first, matching: find.text("教学服务")),
        findsOneWidget,
        reason: "第一张卡里应包含自己的 badge 文案",
      );
      expect(
        find.descendant(of: first, matching: find.text("课表查询")),
        findsOneWidget,
        reason: "第一张卡里应包含自己的标题",
      );
      expect(tester.getSize(first).width, greaterThan(200));
      expect(tester.takeException(), isNull);

      // 同一个节点换回 0.1.108 的裸行 item：文本还在，但没有任何卡片容器。
      await _pumpJwServices(tester, baseViews);
      expect(
        _cardFinder(),
        findsNothing,
        reason: "基线是全出血裸行，不该冒出卡片容器",
      );
      expect(find.text("课表查询"), findsOneWidget, reason: "裸行仍渲染文本");
      expect(find.text("教学服务"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
