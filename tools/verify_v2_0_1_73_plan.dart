// 0.1.73 培养方案 C-38 残差离线验证（协议 1.15.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_73_plan.dart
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
const String _repoRoot = 'third_party/swust_plugins_repo';
const String _targetDir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.73';
const String _base72Dir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.72';
const String _realFontFamily = 'MsyhRealUi73';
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
  'plugins-v2/cn.swust.campus-v2/0.1.71/manifest.json':
      '8b8f975ec337d47d4da75fc93140b8f3e880085408e8d324dc538980e24c0eab',
  'plugins-v2/cn.swust.campus-v2/0.1.71/flows.json':
      '0d7754c7721a25b285c600a2d0c0cb0b762c1a7876085a1517d0b9d96e5219ab',
  'plugins-v2/cn.swust.campus-v2/0.1.71/views.json':
      'cd46e47c471e6d4f53503a70a4dca3ed9be0082d47f2989e66b4f7c1b93b3c30',
  'plugins-v2/cn.swust.campus-v2/0.1.72/manifest.json':
      '777227c15bee95a2d276c0078354841abbbf2247e58ec6dc9cee324b6ddedf9e',
  'plugins-v2/cn.swust.campus-v2/0.1.72/flows.json':
      '7103b18330cc3ad805771219e67b30777259868b69ec0f387a3ef974b3e647f7',
  'plugins-v2/cn.swust.campus-v2/0.1.72/views.json':
      'a84cf936960bb86689b9b66dcd1a5c49e45ed5ffbafca29ef83c50141358bc4e',
  'catalog.json':
      '6d05c64492060df4a95ebe86c1f2cb444c75f0d6c76a405232cef0b2df323513',
};

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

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

List<Map<String, Object?>> _planRows() => [
      {
        'courseCode': 'PHY1',
        'courseName': '大学物理',
        'credit': 4.0,
        'semester': 2,
        'hours': 64,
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
        'courseCode': 'MATH2',
        'courseName': '线性代数',
        'credit': 3.5,
        'semester': 2,
        'hours': 56,
        'isDegree': false,
      },
      {
        'courseCode': 'MATH1',
        'courseName': '高等数学 A',
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
        'isDegree': true,
      },
      {
        'courseCode': 'MATH1',
        'courseName': '高等数学  A',
        'credit': 2.5,
        'semester': 1,
        'hours': 32,
        'isDegree': true,
      },
      {
        'courseCode': '',
        'courseName': '体育',
        'credit': null,
        'semester': 3,
        'hours': null,
        'isDegree': false,
      },
    ];

Map<String, Object?> _basePlanVars({
  List<Map<String, Object?>>? rows,
  String college = '计算机科学与技术学院',
  String version = '2024',
  String fetchedAt = '2026-12-23 20:30',
  Object? totalCredits = 160.0,
}) =>
    {
      'planCourses': const [
        {'courseName': '仅学分页课程', 'credit': 2.0},
      ],
      'planCourseRows': rows ?? _planRows(),
      'planTotalCredits': totalCredits,
      'planIssueText': '',
      'planFetchedAtText': fetchedAt,
      'planCollegeText': college,
      'planVersionText': version,
      'planMajorText': '软件工程',
    };

Future<Map<String, Object>> _runPlan({
  Map<String, Object?>? vars,
}) async {
  final result = await _flow('refreshPlanState').run(
    broker: _broker(),
    pluginId: _pluginId,
    prompts: (_) async => const {},
    initialVars: vars ?? _basePlanVars(),
  );
  return result.outputs;
}

Future<void> _pumpPlan(
  WidgetTester tester, {
  required Map<String, Object?> data,
  required Brightness brightness,
  required double width,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('plan')!;
  tester.view.physicalSize = Size(width, 3600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _mistBlueSeed,
          brightness: brightness,
        ),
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

void _expectSingleLineText(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsOneWidget, reason: '缺少唯一文本 $text');
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: ui.TextDirection.ltr,
    textScaler: paragraph.textScaler,
  )..layout();
  expect(painter.computeLineMetrics().length, 1, reason: '$text 不得折行');
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$text 不得省略截断');
}

Iterable<Map<String, Object?>> _walkNodes(Object? value) sync* {
  if (value is Map) {
    final map = value.map((k, v) => MapEntry(k.toString(), v));
    yield map;
    for (final child in map.values) {
      yield* _walkNodes(child);
    }
  } else if (value is List) {
    for (final child in value) {
      yield* _walkNodes(child);
    }
  }
}

void main() {
  setUpAll(_loadRealFonts);

  test('V73/0 manifest、协议 1.15、builder --check 与只读 .72/历史/catalog', () async {
    for (final entry in _readOnlyHashes.entries) {
      expect(
        _sha256('$_repoRoot/${entry.key}'),
        entry.value,
        reason: '${entry.key} 必须保持只读未改动',
      );
    }
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.73');
    expect(manifest['hostRange'], '>=1.15.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.73');
    expect(package.hostRange, '>=1.15.0 <2.0.0');

    final builder = Process.runSync(
      'python',
      [
        'third_party/swust_plugins_repo/tools/build_v2_0_1_73.py',
        '--check',
      ],
      runInShell: true,
    );
    expect(builder.exitCode, 0, reason: '${builder.stdout}\n${builder.stderr}');

    final views = _readJson('$_targetDir/views.json');
    final views72 = _readJson('$_base72Dir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final pages72 = (views72['pages'] as Map).cast<String, dynamic>();
    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, pages72.length);
    for (final id in pages72.keys.where((id) => id != 'plan')) {
      expect(jsonEncode(pages[id]), jsonEncode(pages72[id]), reason: '$id 应与 .72 等值');
    }
    expect(pages['plan']['title'], pages72['plan']['title']);
    expect(pages['plan']['actions'], pages72['plan']['actions']);
    expect(pages['plan']['onLoad'], pages72['plan']['onLoad']);

    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final flows72 = (_readJson('$_base72Dir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    expect(flows.keys.toSet(), flows72.keys.toSet());
    for (final id in flows72.keys.where((id) => id != 'refreshPlanState')) {
      expect(jsonEncode(flows[id]), jsonEncode(flows72[id]), reason: '$id 应与 .72 等值');
    }
    final steps73 = (flows['refreshPlanState']['steps'] as List);
    final steps72 = (flows72['refreshPlanState']['steps'] as List);
    expect(steps73.length, steps72.length + 6);
    for (var i = 0; i < steps72.length; i++) {
      expect(jsonEncode(steps73[i]), jsonEncode(steps72[i]), reason: '第 $i 步不变');
    }
  });

  test('V73/1 视图静态结构：group_rows 1.15 字段、summaryTemplate 与头卡 radius 16', () {
    final views = _readJson('$_targetDir/views.json');
    final nodes = _walkNodes(views['pages']['plan']).toList();
    final collection = nodes.firstWhere(
      (n) => n['type'] == 'groupedCollection',
    );
    expect(collection['id'], 'planSemesterGroups73');
    expect(collection['bind'], 'planSemesterCourses73');
    expect(collection['sumField'], 'creditSum73');
    expect(collection['sumDecimals'], 1);
    expect(collection['sumTrimZeros'], isTrue);
    expect(collection['summaryTemplate'], '{{sumOf.rawCount}} 条 · {{sum}} 学分');
    expect(collection['showControls'], isFalse);
    final itemJson = jsonEncode(collection['item']);
    expect(itemJson, contains('{{detailText}}'));
    expect(itemJson, contains('{{groupCount73}}'));
    expect(itemJson, isNot(contains('courseDetailText72')));

    final headerPanel = nodes.firstWhere(
      (n) =>
          n['type'] == 'panel' &&
          n['tone'] == 'surface' &&
          n['children'] is List &&
          jsonEncode(n['children']).contains('{{planMajorText}}'),
    );
    expect(headerPanel['radius'], 16);

    final steps = ((_readJson('$_targetDir/flows.json')['flows']
            as Map)['refreshPlanState']['steps'] as List)
        .cast<Map>();
    final groupStep = steps.firstWhere(
      (s) => s['id'] == 'p73GroupCourseDetails',
    );
    expect(groupStep['op'], 'group_rows');
    expect(groupStep['countAs'], 'rawCount');
    expect(groupStep['detailField'], 'detailText73');
    expect(groupStep['detailAs'], 'detailText');
    expect(groupStep['detailSeparator'], '、');
    expect(groupStep['skipEmpty'], isTrue);
  });

  test('V73/2 flow：学期升序、首现顺序、rawCount 源行计数与保序逐条预格式化明细', () async {
    final out = await _runPlan();
    expect(out['planCourseRowCount'], 6);
    expect(out['planTotalCreditsText'], '160');
    final rows = (out['planSemesterCourses73'] as List).cast<Map>();
    expect(
      rows.map((r) => r['semesterTitle73']).toList(),
      ['第1学期', '第1学期', '第2学期', '第2学期', '第3学期'],
    );
    expect(
      rows.map((r) => r['courseName73']).toList(),
      ['大学英语', '高等数学 A', '大学物理', '线性代数', '体育'],
    );
    final reversedOut = await _runPlan(
      vars: _basePlanVars(rows: _planRows().reversed.toList()),
    );
    final reversedList =
        (reversedOut['planSemesterCourses73'] as List).cast<Map>();
    expect(reversedList.first['courseName73'], '高等数学  A');
    expect(reversedList[1]['courseName73'], '大学英语');

    expect(rows[1]['groupCount73'], 2);
    expect(rows[1]['rawCount'], 2);
    expect(rows[1]['creditSum73'], 7.5);
    expect(rows[1]['detailText'], '5学分（80学时）、2.5学分（32学时）');
    expect(rows[0]['creditText73'], '3');
    expect(rows[0]['hoursText73'], '48');
    expect(rows[4]['creditText73'], '—');
    expect(rows[4]['hasHours73'], isFalse);
    expect(rows[4]['detailText'], '');
  });

  test('V73/3 留白缺 credit/hour 组合：缺学分、缺学时、皆缺、0 值均不产生 0', () async {
    final out = await _runPlan(
      vars: _basePlanVars(
        rows: [
          {'courseCode': 'A', 'courseName': '无学时重复课', 'credit': 2.0, 'semester': 1, 'hours': null},
          {'courseCode': 'A', 'courseName': '无学时重复课', 'credit': 2.5, 'semester': 1, 'hours': 0},
          {'courseCode': 'B', 'courseName': '无学分有学时课', 'credit': null, 'semester': 1, 'hours': 32},
          {'courseCode': 'B', 'courseName': '无学分有学时课', 'credit': null, 'semester': 1, 'hours': 48},
          {'courseCode': 'C', 'courseName': '皆缺甲', 'credit': null, 'semester': 2, 'hours': null},
          {'courseCode': 'C', 'courseName': '皆缺甲', 'credit': null, 'semester': 2, 'hours': null},
          {'courseCode': 'D', 'courseName': '混排课', 'credit': 1.5, 'semester': 3, 'hours': null},
          {'courseCode': 'D', 'courseName': '混排课', 'credit': null, 'semester': 3, 'hours': 16},
          {'courseCode': 'D', 'courseName': '混排课', 'credit': null, 'semester': 3, 'hours': null},
        ],
      ),
    );
    final list = (out['planSemesterCourses73'] as List).cast<Map>();
    expect(list, hasLength(4));
    expect(list[0]['detailText'], '2学分、2.5学分');
    expect(list[0]['creditSum73'], 4.5);
    expect(list[0]['rawCount'], 2);
    expect(list[1]['detailText'], '32学时、48学时');
    expect(list[1]['rawCount'], 2);
    expect(list[2]['detailText'], '');
    expect(list[2]['rawCount'], 2);
    expect(list[3]['detailText'], '1.5学分、16学时');
    expect(list[3]['rawCount'], 3);
    for (final row in list) {
      final text = row['detailText'] as String;
      expect(text.contains('0学时'), isFalse);
      expect(text.contains('0学分'), isFalse);
      expect(text.contains('（）'), isFalse);
    }
  });

  test('V73/4 空课程列表与 null 学期过滤保持 .72 口径', () async {
    final emptyOut = await _runPlan(vars: _basePlanVars(rows: const []));
    expect((emptyOut['planSemesterCourses73'] as List), isEmpty);
    expect(emptyOut['planCourseRowCount'], 0);

    final out = await _runPlan(
      vars: _basePlanVars(
        rows: [
          {'courseCode': 'FREE', 'courseName': '无学期课', 'credit': 1.0, 'semester': null, 'hours': 16},
          {'courseCode': 'S13', 'courseName': '十三学期异常值', 'credit': 1.0, 'semester': 13, 'hours': 16},
          {'courseCode': 'S1', 'courseName': '正常课', 'credit': 1.0, 'semester': 1, 'hours': 16},
        ],
      ),
    );
    final list = (out['planSemesterCourses73'] as List).cast<Map>();
    expect(list, hasLength(1));
    expect(list.single['courseName73'], '正常课');
  });

  testWidgets('V73/5 组头同行 summary 去尾零、rawCount 源行计数、detailText 与 16dp 头卡渲染', (tester) async {
    final outputs = await _runPlan();
    await _pumpPlan(
      tester,
      data: outputs,
      brightness: Brightness.light,
      width: 360,
    );
    for (final summary in ['3 条 · 10.5 学分', '2 条 · 7.5 学分', '1 条 · 0 学分']) {
      _expectSingleLineText(tester, summary);
    }
    expect(find.text('3 条'), findsNothing, reason: '不再单独渲染 countTemplate 文本');
    expect(find.text('3.0 学分'), findsNothing);
    expect(find.text('10.5 学分'), findsNothing);
    expect(find.text('原表 2 条 · 5学分（80学时）、2.5学分（32学时）'), findsOneWidget);
    expect(find.text('待核对'), findsOneWidget);
    expect(find.text('ENG1'), findsOneWidget);
    expect(find.text('48 学时'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('0 学时'), findsNothing);
    expect(find.text('全部'), findsNothing);
    expect(find.text('按学期'), findsNothing);

    final majorTextFinder = find.text('软件工程');
    final panelFinder = find.ancestor(
      of: majorTextFinder,
      matching: find.byType(Container),
    ).first;
    final panel = tester.widget<Container>(panelFinder);
    final decoration = panel.decoration as BoxDecoration?;
    expect(decoration?.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('V73/6 重复明细留白组合在 dark/320dp/1.3x 下无溢出且不渲染 0', (tester) async {
    final out = await _runPlan(
      vars: _basePlanVars(
        rows: [
          {'courseCode': 'A', 'courseName': '同名无学时', 'credit': 2.0, 'semester': 1, 'hours': null},
          {'courseCode': 'A', 'courseName': '同名无学时', 'credit': 2.0, 'semester': 1, 'hours': null},
          {'courseCode': 'B', 'courseName': '同名无学分', 'credit': null, 'semester': 1, 'hours': 32},
          {'courseCode': 'B', 'courseName': '同名无学分', 'credit': null, 'semester': 1, 'hours': null},
          {'courseCode': 'C', 'courseName': '同名全空', 'credit': null, 'semester': 1, 'hours': null},
          {'courseCode': 'C', 'courseName': '同名全空', 'credit': null, 'semester': 1, 'hours': null},
        ],
      ),
    );
    await _pumpPlan(
      tester,
      data: out,
      brightness: Brightness.dark,
      width: 320,
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('6 条 · 4 学分'), findsOneWidget);
    expect(find.text('原表 2 条 · 2学分、2学分'), findsOneWidget);
    expect(find.text('原表 2 条 · 32学时'), findsOneWidget);
    expect(find.text('原表 2 条'), findsOneWidget, reason: '全缺明细组不残留悬空分隔符');
    expect(find.textContaining('0 学时'), findsNothing);
    expect(find.textContaining('0学时'), findsNothing);
    expect(find.textContaining('0学分'), findsNothing);
  });

  testWidgets('V73/7 空课程列表渲染基准空态、不渲染头卡与分组', (tester) async {
    final outputs = await _runPlan(vars: _basePlanVars(rows: const []));
    await _pumpPlan(
      tester,
      data: {...outputs, 'planPdfHasAny': false},
      brightness: Brightness.light,
      width: 360,
    );
    expect(find.text('尚未获取培养方案 PDF'), findsOneWidget);
    expect(find.text('课程记录'), findsNothing);
    expect(find.text('第1学期'), findsNothing);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [320.0, 360.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          'V73/8 培养方案 ${brightness.name} ${width.toInt()}dp ${scale}x 无溢出与留白断言',
          (tester) async {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) => captured.add(details);
            try {
              final outputs = await _runPlan();
              await _pumpPlan(
                tester,
                data: outputs,
                brightness: brightness,
                width: width,
                textScale: scale,
              );
              expect(tester.takeException(), isNull);
              expect(
                captured.where((d) => d.exception.toString().contains('overflowed')),
                isEmpty,
                reason: '不得出现 RenderFlex 溢出：$captured',
              );
              expect(captured, isEmpty, reason: '渲染异常：$captured');
              for (final text in [
                '软件工程',
                '教务系统 PDF · 2026-12-23 20:30',
                '课程记录',
                '总学分',
                '第1学期',
                '第2学期',
                '第3学期',
                '大学英语',
                '高等数学 A',
                '3 条 · 10.5 学分',
                '2 条 · 7.5 学分',
                '1 条 · 0 学分',
              ]) {
                expect(find.text(text), findsOneWidget, reason: '缺少 $text');
              }
              expect(
                find.text('原表 2 条 · 5学分（80学时）、2.5学分（32学时）'),
                findsOneWidget,
              );
              final engTop = tester.getTopLeft(find.text('大学英语')).dy;
              final mathTop = tester.getTopLeft(find.text('高等数学 A')).dy;
              expect(mathTop, greaterThan(engTop));
            } finally {
              FlutterError.onError = prevOnError;
            }
          },
        );
      }
    }
  }
}
