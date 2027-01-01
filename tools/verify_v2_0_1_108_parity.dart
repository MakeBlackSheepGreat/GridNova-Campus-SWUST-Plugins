// 0.1.108 parity 验证（学分进度卡分段条改由宿主 credit_summary 一遍算完）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_108_parity.dart
//
// 覆盖：
// 1. 0.1.107 冻结基线哈希、0.1.108 manifest（版本 / hostRange 抬到 1.39.0 /
//    features 尾部条目）；旧宿主 1.38.0 必须被挡住；
// 2. 全部流程与九个页面都能被宿主解释器解析，步数没顶穿 1..128；
// 3. `views.json` 逐字节保持 0.1.107（`segmentBar` 仍绑四个 `segRate76*`，
//    图例仍绑 creditRequiredEarnedText 等四个文本）；
// 4. `refreshCredit` 的差异只在预期范围：`cs` 多四个 `saveSeg*As`；10 步 c76
//    重算与 15 步 c71 旧段消失；四个 `c76EmitRate*` 必须留着（宿主只把 emit 过
//    的变量交给视图，external_plugin.dart:179）；creditCourses71 生产者必须留着；
// 5. 审计 §3 的合成夹具（20 门干净行集 + A/B 两行反例）跑真实流程，三条
//    不变量（四段和 = 1 / 前两段和 = 必修占比 / 两段已修之和 = 大字比例）全
//    PASS，并锁死干净行集的 56.48 / 24.07 / 12.04 / 7.41；
// 6. M1（credit != planCredit）、M2（courseType=选修）、M3（status=4 但布尔
//    false）三个反例各自单独一条，便于定位回归；
// 7. 真实 segmentBar 与图例节点在真实 DeclarativePage 里渲染，块宽比例与四段
//    比例一致（容差 0.055 = 宿主 value*10 取整到 1/10 档的上限）。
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
import "package:gridnova_campus/plugins/runtime/host_broker.dart";
import "package:gridnova_campus/plugins/runtime/plugin_storage.dart";

const String _pluginId = "cn.swust.campus-v2";
const String _flowId = "refreshCredit";
const String _targetDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.108";
const String _baseDir =
    "third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.107";

/// 0.1.107 冻结基线哈希。
const Map<String, String> _baseSha256 = {
  "manifest.json":
      "94a84f6c7cbcb06e9b19eb21b963a9932cf5ea5f0132253bb237ff4a135aadbd",
  "flows.json":
      "809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510",
  "views.json":
      "438b8ddfee63bd349fbeffd4939e522a8c8ed4b57bb64de3ddb38afc001beaaa",
};

/// 宿主流程步数上限（steps 须为 1..128 项数组）。
const int _flowStepLimit = 128;

/// 0.1.108 新增的四个输出键（cs 直连视图变量）。
const Map<String, String> _segSaves = {
  "saveSegReqEarnedAs": "segRate76ReqEarned",
  "saveSegReqPendingAs": "segRate76ReqPending",
  "saveSegEleEarnedAs": "segRate76EleEarned",
  "saveSegElePendingAs": "segRate76ElePending",
};

/// 必须保留的四个 emit（宿主只把 emit 过的变量交给视图）。
const List<String> _keptEmits = [
  "c76EmitRateReqEarned",
  "c76EmitRateReqPending",
  "c76EmitRateEleEarned",
  "c76EmitRateElePending",
];

/// 必须消失的 10 步 c76 重算。
const List<String> _droppedC76 = [
  "c76FilterPlanIn",
  "c76TagSegments",
  "c76MarkReqEarned",
  "c76SummaryReqEarned",
  "c76MarkReqPending",
  "c76SummaryReqPending",
  "c76MarkEleEarned",
  "c76SummaryEleEarned",
  "c76MarkElePending",
  "c76SummaryElePending",
];

/// 必须消失的 15 步 c71 旧段（Rate71 四个变量在 views.json 零引用）。
const List<String> _droppedC71 = [
  "c71PlanCoursesInPlan",
  "c71SegmentBase",
  "c71SegmentKeyed",
  "c71ReqEarnedRows",
  "c71ReqPendingRows",
  "c71EleEarnedRows",
  "c71ElePendingRows",
  "c71ReqEarnedStats",
  "c71ReqPendingStats",
  "c71EleEarnedStats",
  "c71ElePendingStats",
  "c71EmitRequiredEarnedRate71",
  "c71EmitRequiredPendingRate71",
  "c71EmitElectiveEarnedRate71",
  "c71EmitElectivePendingRate71",
];

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError("学分分段条验证不应发起网络请求：" + request.url.toString());
  }
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _hostSource(String path) => File(path).readAsStringSync();

/// 一行培养方案课。natureGroup 显式写出，复现快照层的派生形状。
Map<String, Object?> _course(
  String name,
  double credit,
  String type,
  String status, {
  double? planCredit,
  String? natureGroup,
  bool? completed,
  bool inPlan = true,
}) => {
  "courseName": name,
  "credit": credit,
  "planCredit": planCredit ?? credit,
  "courseType": type,
  "natureGroup": natureGroup ?? (type.contains("必修") ? "必修" : type),
  "status": status,
  "completed": completed ?? (status == "4"),
  "inPlan": inPlan,
};

/// 20 门干净行集（与宿主 test/credit_exam_metrics_test.dart 同值）：
/// 大字 37.0/54.0、图例 必修 30.5/43.5、选修 6.5/10.5。
List<Map<String, Object?>> _clean() => [
  _course("高等数学（一）", 5, "必修", "4"),
  _course("大学英语（一）", 3, "必修", "4"),
  _course("程序设计基础", 3.5, "必修", "4"),
  _course("线性代数", 2.5, "限选", "4"),
  _course("体育（一）", 1, "必修", "4"),
  _course("大学物理", 4, "必修", "4"),
  _course("军事理论", 2, "任选", "4"),
  _course("心理健康教育", 1, "任选", "4"),
  _course("数据结构", 4, "必修", "4"),
  _course("中国近现代史纲要", 3, "必修", "4"),
  _course("大学英语（二）", 3, "必修", "4"),
  _course("概率论与数理统计", 3, "必修", "4"),
  _course("体育（二）", 1, "必修", "4"),
  _course("国家安全教育", 1, "任选", "4"),
  _course("操作系统", 4, "必修", "1"),
  _course("计算机网络", 3, "必修", "1"),
  _course("软件工程", 3, "必修", "3"),
  _course("编译原理", 3, "必修", "3"),
  _course("人工智能导论", 2, "限选", "3"),
  _course("创新创业实践", 2, "任选", "3"),
];

/// 审计 §3.1 的 A 行：必修已修，但历史导入使 planCredit(4.0) != credit(2.0)。
Map<String, Object?> _fixtureA() =>
    _course("工程训练", 2, "必修", "4", planCredit: 4);

/// 审计 §3.1 的 B 行：courseType=选修 使 natureGroup 原样透传成第 5 种取值。
Map<String, Object?> _fixtureB() => _course("公选·艺术鉴赏", 1, "选修", "4");

/// M3：成绩侧 status=4，但布尔 completed 未同步。
Map<String, Object?> _fixtureC() =>
    _course("认识实习", 3, "必修", "4", completed: false);

List<double> _seg(Map<String, Object?> out) => [
  out["segRate76ReqEarned"]! as double,
  out["segRate76ReqPending"]! as double,
  out["segRate76EleEarned"]! as double,
  out["segRate76ElePending"]! as double,
];

String _pct(double value) => (value * 100).toStringAsFixed(2);

/// 三条不变量，另加大字与图例自身的自洽性。
void _expectInvariants(Map<String, Object?> out, {required String reason}) {
  final seg = _seg(out);
  final requiredTotal = double.parse(out["creditRequiredTotalText"]! as String);
  final mandatoryTotal = double.parse(
    out["creditMandatoryTotalText"]! as String,
  );
  final planEarned = double.parse(out["creditPlanEarnedText"]! as String);
  expect(
    seg.fold<double>(0, (a, b) => a + b),
    closeTo(1.0, 1e-6),
    reason: "不变量 A：四段和必须是 1（" + reason + "）",
  );
  expect(
    seg[0] + seg[1],
    closeTo(mandatoryTotal / requiredTotal, 1e-6),
    reason: "不变量 B：前两段和 = 必修合计/需修合计（" + reason + "）",
  );
  expect(
    seg[0] + seg[2],
    closeTo(planEarned / requiredTotal, 1e-6),
    reason: "不变量 C：必修已修+选修已修 = 大字「计划内已修/需修」（" + reason + "）",
  );
}

/// 跑真实 refreshCredit：宿主 DeclarativeFlow + 内存存储，0 网络。
Future<Map<String, Object?>> _runCredit(
  Map<String, dynamic> flows,
  List<Map<String, Object?>> planCourses,
) async {
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final flow = DeclarativeFlow.fromDocument(
    flows.cast<String, Object?>(),
    _flowId,
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      "planCourses": planCourses,
      "planRequirementsActive": const <Object?>[],
      "planRequirementActiveCount": 0,
    },
  );
  return result.outputs;
}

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

Map<String, dynamic> _segmentBar(Map<String, dynamic> views) {
  final page = (views["pages"] as Map)["credit"];
  for (final node in _walk(page)) {
    if (node["type"] != "segmentBar") continue;
    final items = node["items"];
    if (items is List && items.length == 4) {
      return node.cast<String, dynamic>();
    }
  }
  throw StateError("学分页缺少四段 segmentBar");
}

/// 图例文案节点（真实 views.json 的形状：row → row → styledText）。
///
/// 取 styledText 而不是外层 row：外层 row 同时含两段图例，会被两条断言各取一次，
/// 渲染后同一句话出现两遍。
Map<String, dynamic> _legendText(Map<String, dynamic> views, String needle) {
  final page = (views["pages"] as Map)["credit"];
  for (final node in _walk(page)) {
    if (node["type"] != "styledText") continue;
    final value = node["value"];
    if (value is String && value.contains(needle)) {
      return node.cast<String, dynamic>();
    }
  }
  throw StateError("学分页缺少图例文案：" + needle);
}

Future<void> _pump(
  WidgetTester tester,
  Map<String, Object?> data, {
  required List<Map<String, dynamic>> nodes,
}) async {
  final page = DeclarativeViews.parse({
    "schemaVersion": 2,
    "pages": {
      "credit": {
        "title": "学分修读进度",
        "root": {"type": "column", "children": nodes},
      },
    },
  }).page("credit")!;
  tester.view.physicalSize = const Size(1000, 700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DeclarativePage(definition: page, data: data),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<double> _barRatios(WidgetTester tester) {
  final widths = [
    for (var index = 0; index < 4; index++)
      tester
          .getSize(find.byKey(ValueKey("segmentBar-" + index.toString())))
          .width,
  ];
  final total = widths.reduce((a, b) => a + b);
  expect(total, greaterThan(0));
  return widths.map((width) => width / total).toList();
}

void main() {
  final manifest = _readJson(_targetDir + "/manifest.json");
  final flows = _readJson(_targetDir + "/flows.json");
  final views = _readJson(_targetDir + "/views.json");
  final baseViews = _readJson(_baseDir + "/views.json");
  final baseFlows = _readJson(_baseDir + "/flows.json");

  group("0.1.108 结构与基线", () {
    test("V108/1 继承 0.1.107 冻结基线，hostRange 抬到 1.39.0 且旧宿主被挡住", () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + "/" + entry.key),
          entry.value,
          reason: "0.1.107/" + entry.key,
        );
      }
      expect(manifest["version"], "0.1.108");
      expect(manifest["hostRange"], ">=1.39.0 <2.0.0");
      expect(
        (_readJson(_baseDir + "/manifest.json"))["hostRange"],
        ">=1.38.0 <2.0.0",
        reason: "0.1.107 的基线协议",
      );
      final featureList = (manifest["features"] as List).cast<String>();
      expect(featureList.length, lessThanOrEqualTo(20));
      expect(featureList.last, contains("分段条"));
      final description = manifest["description"] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains("0.1.108"));
      final artifact = ExternalPlugin.fromJson(
        hostVersion: "1.39.0",
        manifestSource: File(_targetDir + "/manifest.json").readAsStringSync(),
        flowsSource: File(_targetDir + "/flows.json").readAsStringSync(),
        viewsSource: File(_targetDir + "/views.json").readAsStringSync(),
      );
      expect(artifact.manifest.version, "0.1.108");
      // 旧宿主必须拒绝：saveSeg*As 在 1.38.0 的解析器里是未知字段。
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

    test("V108/2 全部流程与九个页面都能被宿主解释器解析", () {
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
      final ids = [
        for (final step
            in ((flows["flows"] as Map)[_flowId] as Map)["steps"] as List)
          (step as Map)["id"] as String,
      ];
      expect(ids.length, lessThanOrEqualTo(_flowStepLimit));
      final parser = _hostSource("lib/plugins/runtime/declarative_flow.dart");
      expect(parser, contains("steps 须为 1..128 项数组"));
    });

    test("V108/3 views 逐字节保持 0.1.107：分段条与图例绑定一个字没动", () {
      expect(_sha256(_targetDir + "/views.json"), _baseSha256["views.json"]);
      expect(
        File(_targetDir + "/views.json").readAsBytesSync(),
        File(_baseDir + "/views.json").readAsBytesSync(),
      );
      final bound = [
        for (final item in _segmentBar(views)["items"] as List)
          ((item as Map)["value"] as Map)["field"],
      ];
      expect(bound, _segSaves.values.toList());
      expect(
        jsonEncode(_segmentBar(baseViews)["items"]),
        jsonEncode(_segmentBar(views)["items"]),
      );
      final legend = jsonEncode((views["pages"] as Map)["credit"]);
      for (final field in [
        "creditRequiredEarnedText",
        "creditMandatoryTotalText",
        "creditElectiveEarnedText",
        "creditElectiveTotalText",
      ]) {
        expect(legend, contains(field));
      }
      // 图例与大字绑的还是 credit_summary 的老变量：本版没换绑定。
      expect(legend, contains("creditPlanEarnedText"));
      expect(legend, contains("creditRequiredTotalText"));
      expect(legend, contains("creditRatioText"));
    });

    test("V108/4 refreshCredit 差异只在预期范围：cs 加四键、旧段删除、emit 保留", () {
      final steps = [
        for (final step
            in ((flows["flows"] as Map)[_flowId] as Map)["steps"] as List)
          (step as Map).cast<String, dynamic>(),
      ];
      final ids = [for (final step in steps) step["id"] as String];
      final cs = steps.firstWhere((step) => step["id"] == "cs");
      expect(cs["op"], "credit_summary");
      expect(cs["input"], "planCourses");
      for (final entry in _segSaves.entries) {
        expect(cs[entry.key], entry.value, reason: entry.key);
      }
      for (final dropped in [..._droppedC76, ..._droppedC71]) {
        expect(ids.contains(dropped), isFalse, reason: dropped + " 应已删除");
      }
      for (final kept in _keptEmits) {
        expect(ids.contains(kept), isTrue, reason: kept + " 必须保留（视图数据源）");
      }
      expect(ids.contains("c71CreditCourses"), isTrue);
      expect(
        ids.contains("c71EmitCreditCourses"),
        isTrue,
        reason: "creditCourses71 是课程列表来源",
      );
      expect(ids.length, 53);
      // 其余流程零改动，且没有别的流程用上新键。
      for (final entry in (flows["flows"] as Map).entries) {
        if (entry.key == _flowId) continue;
        expect(
          jsonEncode((entry.value as Map).cast<String, dynamic>()),
          jsonEncode(
            ((baseFlows["flows"] as Map)[entry.key] as Map)
                .cast<String, dynamic>(),
          ),
          reason: entry.key.toString() + " 本轮不该变",
        );
        expect(jsonEncode(entry.value), isNot(contains("saveSeg")));
      }
    });
  });

  group("0.1.108 分段条与图例同源", () {
    test("V108/5 干净行集：四段锁定 56.48/24.07/12.04/7.41，三条不变量全 PASS", () async {
      final out = await _runCredit(flows, _clean());
      final seg = _seg(out);
      expect(seg.map(_pct).toList(), ["56.48", "24.07", "12.04", "7.41"]);
      expect(seg[0], closeTo(30.5 / 54, 1e-6));
      expect(seg[1], closeTo(13.0 / 54, 1e-6));
      expect(seg[2], closeTo(6.5 / 54, 1e-6));
      expect(seg[3], closeTo(4.0 / 54, 1e-6));
      _expectInvariants(out, reason: "干净行集");
      expect(out["creditRequiredEarnedText"], "30.5");
      expect(out["creditMandatoryTotalText"], "43.5");
      expect(out["creditElectiveEarnedText"], "6.5");
      expect(out["creditElectiveTotalText"], "10.5");
      expect(out["creditPlanEarnedText"], "37.0");
      expect(out["creditRequiredTotalText"], "54.0");
      expect(out["creditRatioText"], "68.5%");
    });

    test("V108/6 审计 §3 的 A 行（credit != planCredit）：权重只剩一处定义", () async {
      final out = await _runCredit(flows, [..._clean(), _fixtureA()]);
      final seg = _seg(out);
      expect(out["creditRequiredTotalText"], "56.0");
      expect(out["creditMandatoryTotalText"], "45.5");
      expect(out["creditRequiredEarnedText"], "32.5");
      expect(seg[0], closeTo(32.5 / 56, 1e-6));
      // 旧实现（planCredit 当权重、分母 Σ planCredit=59）的形状必须消失。
      expect(seg[0], isNot(closeTo(34.5 / 59, 1e-6)));
      _expectInvariants(out, reason: "A 行 M1");
    });

    test("V108/7 审计 §3 的 B 行（courseType=选修）：分类只剩 contains(必修)", () async {
      final out = await _runCredit(flows, [..._clean(), _fixtureB()]);
      final seg = _seg(out);
      expect(out["creditElectiveEarnedText"], "7.5");
      expect(out["creditElectiveTotalText"], "11.5");
      expect(out["creditRequiredTotalText"], "55.0");
      expect(seg[2], closeTo(7.5 / 55, 1e-6));
      // 旧实现把它落到 default: elePending（6.5/56）的形状必须消失。
      expect(seg[2], isNot(closeTo(6.5 / 56, 1e-6)));
      _expectInvariants(out, reason: "B 行 M2");
    });

    test("V108/8 审计 22 门夹具：三条不变量全 PASS，旧口径两处 FAIL 值已排除", () async {
      final out = await _runCredit(flows, [
        ..._clean(),
        _fixtureA(),
        _fixtureB(),
      ]);
      final seg = _seg(out);
      expect(out["creditRequiredTotalText"], "57.0");
      expect(out["creditMandatoryTotalText"], "45.5");
      expect(out["creditRequiredEarnedText"], "32.5");
      expect(out["creditElectiveEarnedText"], "7.5");
      expect(out["creditElectiveTotalText"], "11.5");
      expect(out["creditPlanEarnedText"], "40.0");
      expect(seg.map(_pct).toList(), ["57.02", "22.81", "13.16", "7.02"]);
      _expectInvariants(out, reason: "22 门夹具");
      // 旧实现在不变量 B、C 上的读数（80.51% / 69.49%）必须不再出现。
      expect(seg[0] + seg[1], isNot(closeTo(47.5 / 59, 1e-6)));
      expect(seg[0] + seg[2], isNot(closeTo(41.0 / 59, 1e-6)));
    });

    test("V108/9 M3（status=4 但布尔 completed=false）也计入已修", () async {
      final out = await _runCredit(flows, [
        _fixtureC(),
        _course("待修课", 2, "必修", "3"),
      ]);
      final seg = _seg(out);
      expect(out["creditRequiredEarnedText"], "3.0");
      expect(seg[0], closeTo(3.0 / 5.0, 1e-6));
      expect(seg[1], closeTo(2.0 / 5.0, 1e-6));
      _expectInvariants(out, reason: "M3");
    });

    test("V108/10 空方案四段为 0，不出现 NaN", () async {
      final out = await _runCredit(flows, const []);
      expect(_seg(out), [0.0, 0.0, 0.0, 0.0]);
      expect(out["creditRatioText"], "");
    });

    testWidgets("V108/11 真实 segmentBar 与图例节点渲染：块宽比例 == 四段比例", (tester) async {
      final out = await _runCredit(flows, [
        ..._clean(),
        _fixtureA(),
        _fixtureB(),
      ]);
      final seg = _seg(out);
      await _pump(
        tester,
        out,
        nodes: [
          _segmentBar(views),
          _legendText(views, "必修 {{creditRequiredEarnedText}}"),
          _legendText(views, "选修 {{creditElectiveEarnedText}}"),
        ],
      );
      final rendered = _barRatios(tester);
      for (var index = 0; index < 4; index++) {
        expect(
          rendered[index],
          closeTo(seg[index], 0.055),
          reason:
              "第 " +
              (index + 1).toString() +
              " 段块宽比例应等于四段比例（0.055 = 宿主 value*10 取整到 1/10 档的上限）",
        );
      }
      // 块宽与图例同源：前两段和 = 必修合计/需修合计。
      expect(
        rendered[0] + rendered[1],
        closeTo(45.5 / 57.0, 0.055),
        reason: "必修块宽 == 图例必修合计/需修合计",
      );
      expect(rendered[0] + rendered[2], closeTo(40.0 / 57.0, 0.055));
      expect(find.text("必修 32.5/45.5"), findsOneWidget);
      expect(find.text("选修 7.5/11.5"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
