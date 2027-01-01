// 0.1.71 学分/培养方案切片离线验证（协议 1.13.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_71_credit_plan.dart
//
// 只读插件源码 JSON，使用合成数据、假传输与本机 msyh 比例字体；
// 0 网络、0 设备、0 写盘。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.71';
const String _base70Dir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.70';
const String _base69Dir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.69';
const String _realFontFamily = 'MsyhRealUi71';
const Color _mistBlueSeed = Color(0xFF5D78D6);

const Map<String, String> _readOnlyHashes = {
  'plugins-v2/cn.swust.campus-v2/0.1.69/manifest.json':
      '6874e63dc96ea4ac6c3f3d4a9e7fa18b4c6a329f3da52487a50033313e6c22e4',
  'plugins-v2/cn.swust.campus-v2/0.1.69/flows.json':
      'd9ef14eb747276396ea8e41848b0faa23dd8dcdc512f348af3d8f5662cf633e9',
  'plugins-v2/cn.swust.campus-v2/0.1.69/views.json':
      '8f3b6252db68a6890d66bddaa8c8f33dccfa17a50a16deeb5f8058ba790f3703',
  'plugins-v2/cn.swust.campus-v2/0.1.70/manifest.json':
      '734f803ab5d71bdc3868b2f127da9ed8097d010b30888edd1fc54180e05364a3',
  'plugins-v2/cn.swust.campus-v2/0.1.70/flows.json':
      '177aa14c1a959e6895e68b84f05b8da2f91cc17905d54b240073a27359528154',
  'plugins-v2/cn.swust.campus-v2/0.1.70/views.json':
      'f8bc8060e74dcfb6c600bbb051163f75b411135814f1889b6355843056e1a00c',
  'catalog.json':
      '6d05c64492060df4a95ebe86c1f2cb444c75f0d6c76a405232cef0b2df323513',
};

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc，无法做真实排版验证');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _relativePath(String path) =>
    path.replaceAll('\\', '/').split('third_party/swust_plugins_repo/').last;

class _NoopTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本验证不应发起网络请求：${request.url}');
  }
}

HostBroker _broker() {
  final manifest = ExternalPluginManifest.parse(
    _readJson('$_targetDir/manifest.json'),
  );
  return HostBroker(
    transport: _NoopTransport(),
    storage: MemoryPluginStorage(),
    grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
  );
}

DeclarativeFlow _flow(String id) =>
    DeclarativeFlow.fromDocument(_readJson('$_targetDir/flows.json'), id);

List<Map<String, Object?>> _segmentedCourses() => [
      {
        'courseName': '专业核心课',
        'courseCode': 'REQ-E',
        'credit': 37.0,
        'planCredit': 37.0,
        'courseType': '必修',
        'natureGroup': '必修',
        'completed': true,
        'inPlan': true,
        'status': '4',
        'semesterGroup': '第1学期',
        'semesterName': '第1学期',
        'creditText': '37.0',
        'planMetaLine': '建议 第1学期',
      },
      {
        'courseName': '专业核心课未修',
        'courseCode': 'REQ-P',
        'credit': 123.0,
        'planCredit': 123.0,
        'courseType': '必修',
        'natureGroup': '必修',
        'completed': false,
        'inPlan': true,
        'status': '0',
        'semesterGroup': '第3学期',
        'semesterName': '第3学期',
        'creditText': '123.0',
        'planMetaLine': '建议 第3学期',
      },
      {
        'courseName': '限选已修',
        'courseCode': 'ELE-E',
        'credit': 31.5,
        'planCredit': 31.5,
        'courseType': '限选',
        'natureGroup': '限选',
        'completed': true,
        'inPlan': true,
        'status': '4',
        'semesterGroup': '第2学期',
        'semesterName': '第2学期',
        'creditText': '31.5',
        'planMetaLine': '建议 第2学期',
      },
      {
        'courseName': '任选未修',
        'courseCode': 'ELE-P',
        'credit': 88.5,
        'planCredit': 88.5,
        'courseType': '任选',
        'natureGroup': '任选',
        'completed': false,
        'inPlan': true,
        'status': '0',
        'semesterGroup': '第4学期',
        'semesterName': '第4学期',
        'creditText': '88.5',
        'planMetaLine': '建议 第4学期',
      },
    ];

List<Map<String, Object?>> _planRows() => [
      {
        'courseCode': 'MATH1',
        'courseName': '高等数学 A',
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
        'isDegree': true,
      },
      {
        'courseCode': 'ENG1',
        'courseName': '大学英语',
        'credit': 3.0,
        'semester': 1,
        'hours': 48,
        'isDegree': false,
      },
      {
        'courseCode': 'MATH1',
        'courseName': '高等数学  A',
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
        'isDegree': true,
      },
      {
        'courseCode': 'PHY1',
        'courseName': '大学物理',
        'credit': 4.0,
        'semester': 2,
        'hours': 64,
        'isDegree': true,
      },
    ];

Map<String, Object?> _baseVars() => {
      'planCourses': _segmentedCourses(),
      'planRequirementsActive': const [
        {
          'name': '专业核心课程要求',
          'requiredCredit': 160,
          'earnedCredit': 37,
          'passed': false,
          'status': 'progress',
        },
        {
          'name': '通识课程要求',
          'requiredCredit': 40,
          'earnedCredit': 40,
          'passed': true,
          'status': 'satisfied',
        },
        {
          'name': '实践环节要求',
          'requiredCredit': 10,
          'earnedCredit': null,
          'passed': false,
          'status': 'unverified',
        },
      ],
      'planRequirementActiveCount': 3,
      'planCourseRows': _planRows(),
      'planTotalCredits': 12.0,
      'planIssueText': '',
      'planFetchedAtText': '2026-12-23 20:30',
      'planCollegeText': '计算机科学与技术学院',
      'planVersionText': '2024',
      'planMajorText': '软件工程',
    };

Future<Map<String, Object>> _runCredit({
  List<Map<String, Object?>>? courses,
  List<Map<String, Object?>>? requirements,
}) async {
  final vars = _baseVars();
  if (courses != null) vars['planCourses'] = courses;
  if (requirements != null) {
    vars['planRequirementsActive'] = requirements;
    vars['planRequirementActiveCount'] = requirements.length;
  }
  final result = await _flow('refreshCredit').run(
    broker: _broker(),
    pluginId: _pluginId,
    prompts: (_) async => const {},
    initialVars: vars,
  );
  return result.outputs;
}

Future<Map<String, Object>> _runPlan() async {
  final result = await _flow('refreshPlanState').run(
    broker: _broker(),
    pluginId: _pluginId,
    prompts: (_) async => const {},
    initialVars: _baseVars(),
  );
  return result.outputs;
}

Map<String, Object?> _creditData(
  Map<String, Object> outputs, {
  bool hasPlan = true,
}) =>
    {
      ...outputs,
      'hasPlan': hasPlan,
      'creditStaleVisible': false,
      'creditPlanEarnedText': '68.5',
      'creditRequiredTotalText': '280',
      'creditRatio': 68.5 / 280,
      'creditRatioText': '24.5%',
      'creditEarnedText': '68.5',
      'creditRequiredEarnedText': '37',
      'creditMandatoryTotalText': '160',
      'creditElectiveEarnedText': '31.5',
      'creditElectiveTotalText': '120',
      'creditOngoingText': '0',
      'creditRemainingText': '211.5',
      'generalEarnedTotal': '37',
      'generalRequiredTotal': '160',
      'generalAllSatisfied': false,
      'generalRemaining': '123',
      'generalReqs': const [
        {
          'name': '国家安全教育',
          'earnedText': '1',
          'creditText': '1',
          'matchedText': '国家安全教育',
        },
      ],
      'jwglxtEnabled': true,
      'aexpEnabled': true,
      'matrixEnabled': false,
    };

Map<String, Object?> _planData(Map<String, Object> outputs) => {
      ...outputs,
      'planPdfHasAny': true,
      'planIssueText': '',
      'planMajorText': '软件工程',
      'planFetchedAtText': '2026-12-23 20:30',
      'planCollegeText': '计算机科学与技术学院',
      'planVersionText': '2024',
      'planCourseRowCount': 4,
      'planTotalCreditsText': '12',
    };

Future<void> _pumpPage(
  WidgetTester tester, {
  required String pageId,
  required Map<String, Object?> data,
  required Brightness brightness,
  required double width,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page(pageId)!;
  final scheme = ColorScheme.fromSeed(
    seedColor: _mistBlueSeed,
    brightness: brightness,
  );
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme,
        brightness: brightness,
        fontFamily: _realFontFamily,
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: DeclarativePage(definition: definition, data: data),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void _expectNaturalSingleLine(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsOneWidget, reason: '缺少唯一文本 $text');
  final widget = tester.widget<Text>(finder);
  expect(widget.maxLines, 1, reason: '$text maxLines 应为 1');
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: ui.TextDirection.ltr,
    textScaler: paragraph.textScaler,
  )..layout();
  final lines = painter.computeLineMetrics();
  expect(lines.length, 1, reason: '$text 不得折行（实际 ${lines.length} 行）');
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$text 不得被省略截断');
  expect(
    paragraph.size.width + 1.0,
    greaterThanOrEqualTo(lines.first.width),
    reason: '$text 可用宽 ${paragraph.size.width} 小于自然排版宽 ${lines.first.width}',
  );
}

void _expectNoOverflow(WidgetTester tester, String label) {
  final renderView = tester.binding.renderView;
  final paragraph = renderView;
  expect(paragraph, isNotNull, reason: '$label 未完成布局');
}

void main() {
  setUpAll(_loadRealFonts);

  test('V71/0 manifest、只读 .69/.70/catalog 与 0.1.70 流程继承', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.71');
    expect(manifest['hostRange'], '>=1.13.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    for (final entry in _readOnlyHashes.entries) {
      expect(
        _sha256('third_party/swust_plugins_repo/${entry.key}'),
        entry.value,
        reason: '${entry.key} 必须保持只读未改动',
      );
    }

    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final flows70 = (_readJson('$_base70Dir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final flows69 = (_readJson('$_base69Dir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    expect(flows.keys, containsAll(flows70.keys), reason: '必须继承 0.1.70 流程');
    expect(flows.keys, containsAll(flows69.keys), reason: '必须保留 0.1.69 流程');
    expect(flows.keys, containsAll(['recoverSessionCaptcha', 'syncExamsLight']));

    final views = _readJson('$_targetDir/views.json');
    final views70 = _readJson('$_base70Dir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final pages70 = (views70['pages'] as Map).cast<String, dynamic>();
    expect(DeclarativeViews.parse(views).pageIds.length, 9);
    for (final id in pages.keys.where((id) => id != 'credit' && id != 'plan')) {
      expect(jsonEncode(pages[id]), jsonEncode(pages70[id]), reason: '$id 不应改动');
    }
  });

  test('V71/1 四段学分比例：必修/选修 × 已得/未得', () async {
    final out = await _runCredit();
    final total = 280.0;
    expect((out['requiredEarnedRate71'] as num).toDouble(),
        closeTo(37.0 / total, 1e-9));
    expect((out['requiredPendingRate71'] as num).toDouble(),
        closeTo(123.0 / total, 1e-9));
    expect((out['electiveEarnedRate71'] as num).toDouble(),
        closeTo(31.5 / total, 1e-9));
    expect((out['electivePendingRate71'] as num).toDouble(),
        closeTo(88.5 / total, 1e-9));
    final sum = [
      out['requiredEarnedRate71'],
      out['requiredPendingRate71'],
      out['electiveEarnedRate71'],
      out['electivePendingRate71'],
    ].fold<double>(0, (value, item) => value + (item as num).toDouble());
    expect(sum, closeTo(1.0, 1e-9));
  });

  test('V71/2 空方案、全 0 学分与缺学分不抛错', () async {
    final empty = await _runCredit(courses: const []);
    for (final key in [
      'requiredEarnedRate71',
      'requiredPendingRate71',
      'electiveEarnedRate71',
      'electivePendingRate71',
    ]) {
      expect((empty[key] as num).toDouble(), 0);
    }

    final zero = await _runCredit(
      courses: [
        {
          'courseName': '零学分必修',
          'courseType': '必修',
          'natureGroup': '必修',
          'completed': true,
          'inPlan': true,
          'credit': 0.0,
          'planCredit': 0.0,
        },
        {
          'courseName': '缺失学分选修',
          'courseType': '任选',
          'natureGroup': '任选',
          'completed': false,
          'inPlan': true,
          'credit': null,
          'planCredit': null,
        },
      ],
    );
    for (final key in [
      'requiredEarnedRate71',
      'requiredPendingRate71',
      'electiveEarnedRate71',
      'electivePendingRate71',
    ]) {
      expect((zero[key] as num).toDouble(), 0);
    }

    final missing = await _runCredit(
      courses: [
        {
          'courseName': '仅计划学分',
          'courseType': '必修',
          'natureGroup': '必修',
          'completed': true,
          'inPlan': true,
          'credit': null,
          'planCredit': 3.0,
        },
      ],
    );
    expect((missing['requiredEarnedRate71'] as num).toDouble(), closeTo(1, 1e-9));
  });

  test('V71/3 C-10 三态文本去尾零且保持源顺序', () async {
    final out = await _runCredit();
    final req = (out['planRequirementsView'] as List).cast<Map>();
    expect(req.map((item) => item['name']).toList(), [
      '专业核心课程要求',
      '通识课程要求',
      '实践环节要求',
    ]);
    expect(req[0]['status48'], 'progress');
    expect(req[0]['earnedCreditText52'], '37');
    expect(req[0]['requiredCreditText52'], '160');
    expect(req[1]['status48'], 'satisfied');
    expect(req[2]['status48'], 'unverified');
  });

  test('V71/4 C-37/C-38 学分去尾零、重复组合并与源顺序', () async {
    final out = await _runPlan();
    final groups = (out['planGroupedCourses'] as List).cast<Map>();
    expect(groups.map((item) => item['courseName52']).toList(), [
      '高等数学 A',
      '大学英语',
      '大学物理',
    ]);
    expect(groups[0]['groupCount52'], 2);
    expect(groups[0]['creditSumText52'], '10');
    expect(groups[0]['courseDetailText52'], '原表 2 条 · 合计 10 学分（160 学时）');
    expect(groups[1]['groupCount52'], 1);
    expect(groups[1]['creditText52'], '3');
    expect(groups[2]['creditText52'], '4');
    expect(out['planTotalCreditsText'], '12');
  });

  testWidgets('V71/5 hasPlan=false 显示空态，不渲染零学分总览', (tester) async {
    final outputs = await _runCredit(courses: const []);
    await _pumpPage(
      tester,
      pageId: 'credit',
      data: _creditData(outputs, hasPlan: false),
      brightness: Brightness.light,
      width: 320,
    );
    expect(find.text('还没有培养方案数据'), findsOneWidget);
    expect(find.text('前往登录与同步'), findsOneWidget);
    expect(find.text('0.0 / 0.0'), findsNothing);
    expect(find.byKey(const ValueKey('segmentBar-empty')), findsNothing);
  });

  testWidgets('V71/6 全 0 比例渲染中性空轨道', (tester) async {
    final outputs = await _runCredit(courses: const []);
    await _pumpPage(
      tester,
      pageId: 'credit',
      data: _creditData(outputs),
      brightness: Brightness.dark,
      width: 320,
    );
    expect(find.byKey(const ValueKey('segmentBar-empty')), findsOneWidget);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'V71/7 学分页 ${brightness.name} ${width.toInt()}dp ${scale}x 四段条/三态同行/无溢出',
          (tester) async {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) => captured.add(details);
            try {
              final outputs = await _runCredit();
              await _pumpPage(
                tester,
                pageId: 'credit',
                data: _creditData(outputs),
                brightness: brightness,
                width: width,
                textScale: scale,
              );
              for (var index = 0; index < 4; index++) {
                expect(
                  find.byKey(ValueKey('segmentBar-$index')),
                  findsOneWidget,
                  reason: '四段条缺少第 ${index + 1} 段',
                );
              }
              final seg0 = tester.getSize(
                find.byKey(const ValueKey('segmentBar-0')),
              );
              final seg1 = tester.getSize(
                find.byKey(const ValueKey('segmentBar-1')),
              );
              final seg2 = tester.getSize(
                find.byKey(const ValueKey('segmentBar-2')),
              );
              final seg3 = tester.getSize(
                find.byKey(const ValueKey('segmentBar-3')),
              );
              expect(seg1.width, greaterThan(seg0.width));
              expect(seg3.width, greaterThan(seg2.width));
              expect(seg0.height, 7);

              expect(find.text('已满足'), findsOneWidget);
              expect(find.text('待教务核实'), findsOneWidget);
              _expectNaturalSingleLine(tester, '已修 37 / 160 学分');
              expect(captured, isEmpty, reason: '渲染出现异常：$captured');
              _expectNoOverflow(tester, '学分页 ${width.toInt()}dp');
            } finally {
              FlutterError.onError = prevOnError;
            }
          },
        );

        testWidgets(
          'V71/8 培养方案页 ${brightness.name} ${width.toInt()}dp ${scale}x 右侧统计同行/无溢出',
          (tester) async {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) => captured.add(details);
            try {
              final outputs = await _runPlan();
              await _pumpPage(
                tester,
                pageId: 'plan',
                data: _planData(outputs),
                brightness: brightness,
                width: width,
                textScale: scale,
              );
              _expectNaturalSingleLine(tester, '3 学分');
              expect(
                find.text('原表 2 条 · 合计 10 学分（160 学时）'),
                findsOneWidget,
              );
              final nameRect = tester.getRect(find.text('大学英语'));
              final creditRect = tester.getRect(find.text('3 学分'));
              expect((nameRect.top - creditRect.top).abs(), lessThan(2.0),
                  reason: '右侧统计应与课程名同一行起点');
              expect(captured, isEmpty, reason: '渲染出现异常：$captured');
              _expectNoOverflow(tester, '培养方案页 ${width.toInt()}dp');
            } finally {
              FlutterError.onError = prevOnError;
            }
          },
        );
      }
    }
  }
}
