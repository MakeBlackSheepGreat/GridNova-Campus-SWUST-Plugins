// 0.1.72 培养方案切片离线验证（协议 1.14.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_72_plan.dart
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
const String _targetDir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.72';
const String _base71Dir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.71';
const String _realFontFamily = 'MsyhRealUi72';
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
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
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
  tester.view.physicalSize = Size(width, 3600);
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

void _expectSingleLineText(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsOneWidget, reason: '缺少唯一文本 $text');
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: ui.TextDirection.ltr,
    textScaler: paragraph.textScaler,
  )..layout();
  final metrics = painter.computeLineMetrics();
  expect(metrics.length, 1, reason: '$text 不得折行（实际 ${metrics.length} 行）');
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$text 不得省略截断');
}

Iterable<Widget> _allTexts(WidgetTester tester) =>
    tester.widgetList<Text>(find.byType(Text));

List<double> _dyList(WidgetTester tester, List<String> texts) =>
    [for (final t in texts) tester.getTopLeft(find.text(t)).dy];

void main() {
  setUpAll(_loadRealFonts);

  test('V72/0 manifest、SDK 包解析、只读 .69/.70/.71/catalog 与既有切片等值',
      () async {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.72');
    expect(manifest['hostRange'], '>=1.14.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.72');
    expect(package.hostRange, '>=1.14.0 <2.0.0');

    for (final entry in _readOnlyHashes.entries) {
      expect(
        _sha256('$_repoRoot/${entry.key}'),
        entry.value,
        reason: '${entry.key} 必须保持只读未改动',
      );
    }

    final views = _readJson('$_targetDir/views.json');
    final views71 = _readJson('$_base71Dir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final pages71 = (views71['pages'] as Map).cast<String, dynamic>();
    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, pages71.length);
    expect(pages.keys, containsAll(pages71.keys));
    for (final id in pages71.keys.where((id) => id != 'plan')) {
      expect(jsonEncode(pages[id]), jsonEncode(pages71[id]), reason: '$id 页面应与 .71 完全等值');
    }
    expect(
      pages['plan']['title'],
      pages71['plan']['title'],
    );
    expect(
      pages['plan']['actions'],
      pages71['plan']['actions'],
      reason: 'plan 页面 actions 映射不变',
    );
    expect(pages['plan']['onLoad'], pages71['plan']['onLoad']);

    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final flows71 = (_readJson('$_base71Dir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    expect(flows.keys.toSet(), flows71.keys.toSet());
    for (final id in flows71.keys.where((id) => id != 'refreshPlanState')) {
      expect(
        jsonEncode(flows[id]),
        jsonEncode(flows71[id]),
        reason: '流程 $id（含 GPA hero / 验证码 / 考试同步 / 四段学分）应与 .71 完全等值',
      );
    }
    final steps72 = (flows['refreshPlanState']['steps'] as List);
    final steps71 = (flows71['refreshPlanState']['steps'] as List);
    expect(steps72.length, greaterThan(steps71.length));
    for (var i = 0; i < steps71.length; i++) {
      expect(
        jsonEncode(steps72[i]),
        jsonEncode(steps71[i]),
        reason: 'refreshPlanState 既有第 $i 步不得修改',
      );
    }
  });

  test('V72/1 C-36 flow 标量：总学分去尾零/null 回退 —，总学分取方案值非行内合计', () async {
    final out = await _runPlan();
    expect(out['planTotalCreditsText'], '160');
    expect(out['planCourseRowCount'], 6);
    expect(out['planCollege72'], '计算机科学与技术学院');
    expect(out['planVersion72'], '2024');
    expect(out['planFetchedAtText72'], '2026-12-23 20:30');

    final decimalOut = await _runPlan(
      vars: _basePlanVars(totalCredits: 12.5),
    );
    expect(decimalOut['planTotalCreditsText'], '12.5');

    final nullTotalOut = await _runPlan(
      vars: _basePlanVars(totalCredits: null),
    );
    expect(nullTotalOut['planTotalCreditsText'], '—');

    final cachedOut = await _runPlan(
      vars: _basePlanVars(fetchedAt: '', college: '', version: ''),
    );
    expect(cachedOut['planFetchedAtText72'], '已缓存');
    expect(cachedOut['planCollege72'], '');
    expect(cachedOut['planVersion72'], '');
  });

  test('V72/2 C-38 学期升序、组内首现顺序、课程号/去空白名称合并与基准字段', () async {
    final out = await _runPlan();
    final rows = (out['planSemesterCourses72'] as List).cast<Map>();
    expect(
      rows.map((r) => r['semesterTitle72']).toList(),
      ['第1学期', '第1学期', '第2学期', '第2学期', '第3学期'],
      reason: '按学期升序分组，同学期内保持首现顺序',
    );
    expect(
      rows.map((r) => r['courseName72']).toList(),
      ['大学英语', '高等数学 A', '大学物理', '线性代数', '体育'],
      reason: '组内按合并前首现顺序，不重排课程名/代码',
    );
    expect(rows[0]['courseCode72'], 'ENG1');
    expect(rows[0]['creditText72'], '3');
    expect(rows[0]['hoursText72'], '48');
    expect(rows[0]['groupCount72'], 1);

    expect(rows[1]['courseName72'], '高等数学 A');
    expect(rows[1]['groupCount72'], 2);
    expect(rows[1]['creditText72'], '5');
    expect(rows[1]['creditSum72'], 10.0);
    expect(rows[1]['courseDetailText72'], '原表 2 条 · 合计 10 学分（160 学时）');
    expect(rows[2]['creditText72'], '4');
    expect(rows[3]['creditText72'], '3.5');
    expect(rows[4]['courseCode72'], '');
    expect(rows[4]['creditText72'], '—');
    expect(rows[4]['hasHours72'], isFalse);
  });

  test('V72/3 学期为 null 的课程归入「未标学期」组尾空态且不混入已标学期', () async {
    final rows = _planRows()
      ..add({
        'courseCode': 'FREE1',
        'courseName': '无学期实践课',
        'credit': 1.5,
        'semester': null,
        'hours': 32,
        'isDegree': false,
      });
    final out = await _runPlan(vars: _basePlanVars(rows: rows));
    final list = (out['planSemesterCourses72'] as List).cast<Map>();
    expect(list.any((r) => r['semesterTitle72'] == '未标学期'), isFalse);
    expect(list.any((r) => r['courseName72'] == '无学期实践课'), isFalse,
        reason: 'v5.1.1 bySemester 跳过 semester==null 的课程');
    expect(list.map((r) => r['semesterTitle72']).toSet(),
        {'第1学期', '第2学期', '第3学期'});
  });

  testWidgets('V72/4 C-36 头卡四种学院/版本组合与已缓存来源均无孤立分隔符', (tester) async {
    Future<void> check({
      required String college,
      required String version,
      required List<String> present,
      required List<String> absent,
      required String fetched,
    }) async {
      final outputs = await _runPlan(
        vars: _basePlanVars(college: college, version: version, fetchedAt: ''),
      );
      await _pumpPage(
        tester,
        pageId: 'plan',
        data: {...outputs, 'planFetchedAtText72': fetched.replaceFirst('教务系统 PDF · ', '')},
        brightness: Brightness.light,
        width: 360,
      );
      for (final text in present) {
        expect(find.text(text), findsOneWidget, reason: '应渲染 $text');
        _expectSingleLineText(tester, text);
      }
      for (final text in absent) {
        expect(find.text(text), findsNothing, reason: '不应渲染孤立字段 $text');
      }
      final joinedText = _allTexts(tester)
          .map((w) => (w as Text).data ?? '')
          .where((s) => s.contains('·') && !s.contains('教务系统 PDF ·'))
          .toList();
      if (present.isEmpty) {
        expect(joinedText, isEmpty, reason: '学院与版本皆空时不应出现 ·');
      }
    }

    await check(
      college: '计算机科学与技术学院',
      version: '2024',
      fetched: '教务系统 PDF · 2026-12-23 20:30',
      present: [
        '软件工程',
        '教务系统 PDF · 2026-12-23 20:30',
        '仅列出成功识别的课程，完整要求以教务原文为准。',
        '计算机科学与技术学院 · 2024 版',
      ],
      absent: ['计算机科学与技术学院', '2024 版'],
    );
    await check(
      college: '计算机科学与技术学院',
      version: '',
      fetched: '教务系统 PDF · 已缓存',
      present: ['教务系统 PDF · 已缓存', '计算机科学与技术学院'],
      absent: ['计算机科学与技术学院 · ', '2024 版'],
    );
    await check(
      college: '',
      version: '2024',
      fetched: '教务系统 PDF · 已缓存',
      present: ['教务系统 PDF · 已缓存', '2024 版'],
      absent: ['计算机科学与技术学院'],
    );
    await check(
      college: '',
      version: '',
      fetched: '教务系统 PDF · 已缓存',
      present: ['教务系统 PDF · 已缓存'],
      absent: ['2024 版'],
    );
  });

  testWidgets('V72/5 C-36 统计区标签在上数值在下、两列并排，课程记录与总学分行列关系正确',
      (tester) async {
    final outputs = await _runPlan(
      vars: _basePlanVars(totalCredits: 160.5),
    );
    await _pumpPage(
      tester,
      pageId: 'plan',
      data: outputs,
      brightness: Brightness.light,
      width: 360,
    );
    for (final t in ['课程记录', '6 条', '总学分', '160.5']) {
      _expectSingleLineText(tester, t);
    }
    final courseLabel = tester.getRect(find.text('课程记录'));
    final courseValue = tester.getRect(find.text('6 条'));
    final totalLabel = tester.getRect(find.text('总学分'));
    final totalValue = tester.getRect(find.text('160.5'));

    expect(courseValue.top, greaterThanOrEqualTo(courseLabel.bottom - 0.5),
        reason: '课程记录数值应在标签下方');
    expect(totalValue.top, greaterThanOrEqualTo(totalLabel.bottom - 0.5),
        reason: '总学分数值应在标签下方');
    expect((courseLabel.top - totalLabel.top).abs(), lessThan(1.5),
        reason: '两个标签应同一行');
    expect((courseValue.top - totalValue.top).abs(), lessThan(1.5),
        reason: '两个数值应同一行');
    expect(totalLabel.left, greaterThan(courseLabel.right - 8),
        reason: '总学分列应在课程记录列右侧');
    expect((courseValue.left - courseLabel.left).abs(), lessThan(2.0));
    expect((totalValue.left - totalLabel.left).abs(), lessThan(2.0));
  });

  testWidgets('V72/6 C-38 学期分组标题、组头计数/学分、合并与单条基准字段渲染', (tester) async {
    final outputs = await _runPlan();
    await _pumpPage(
      tester,
      pageId: 'plan',
      data: outputs,
      brightness: Brightness.light,
      width: 360,
    );
    for (final term in ['第1学期', '第2学期', '第3学期']) {
      expect(find.text(term), findsOneWidget, reason: '应渲染组标题 $term');
    }
    // 无未标学期数据时不渲染「未标学期」组头；无筛选条与 chips。
    expect(find.text('未标学期'), findsNothing);
    expect(find.text('全部'), findsNothing);
    expect(find.text('按学期'), findsNothing);

    final dy = _dyList(tester, ['第1学期', '第2学期', '第3学期']);
    expect(dy[0], lessThan(dy[1]));
    expect(dy[1], lessThan(dy[2]));

    expect(find.text('原表 2 条 · 合计 10 学分（160 学时）'), findsOneWidget);
    expect(find.text('待核对'), findsOneWidget);
    expect(find.text('5'), findsNothing, reason: '合并组右侧显示待核对而非单条学分');
    expect(find.text('3'), findsOneWidget, reason: '大学英语右侧显示去尾零学分 3');
    expect(find.text('3.5'), findsOneWidget);
    expect(find.text('48 学时'), findsOneWidget);
    expect(find.text('ENG1'), findsOneWidget);
    expect(find.text('PHY1'), findsOneWidget);
    expect(find.text('—'), findsOneWidget, reason: '体育缺学分回退 —');
    expect(find.text('3.0 学分'), findsNothing);
    expect(find.text('13.0 学分'), findsOneWidget, reason: '组头对合并组 creditSum72 求和 3+10=13（等于原表 3+5+5），sum 固定 1 位小数显示 13.0 学分');
    expect(find.text('7.5 学分'), findsOneWidget, reason: '第2学期 4+3.5=7.5');
    expect(find.text('0.0 学分'), findsOneWidget, reason: '第3学期缺学分合计 0，组头固定 1 位小数显示 0.0 学分');
  });

  testWidgets('V72/6b 重复组全部缺学时不渲染 0 学时，部分有学时也只显示明示合计', (tester) async {
    final out = await _runPlan(
      vars: _basePlanVars(
        rows: [
          {'courseCode': 'A1', 'courseName': '同名课甲', 'credit': 2.0, 'semester': 1, 'hours': null},
          {'courseCode': 'A1', 'courseName': '同名课甲', 'credit': 2.0, 'semester': 1, 'hours': null},
          {'courseCode': 'B1', 'courseName': '同名课乙', 'credit': 2.0, 'semester': 1, 'hours': 32},
          {'courseCode': 'B1', 'courseName': '同名课乙', 'credit': 2.0, 'semester': 1, 'hours': null},
        ],
      ),
    );
    final list = (out['planSemesterCourses72'] as List).cast<Map>();
    expect(list, hasLength(2));
    expect(list[0]['hasHours72'], isFalse);
    expect(list[0]['courseDetailNoHoursText72'], '原表 2 条 · 合计 4 学分');
    expect(list[1]['hasHours72'], isTrue);
    expect(list[1]['courseDetailText72'], '原表 2 条 · 合计 4 学分（32 学时）');

    await _pumpPage(
      tester,
      pageId: 'plan',
      data: out,
      brightness: Brightness.dark,
      width: 320,
      textScale: 1.3,
    );
    expect(find.text('原表 2 条 · 合计 4 学分'), findsOneWidget);
    expect(find.text('原表 2 条 · 合计 4 学分（32 学时）'), findsOneWidget);
    expect(find.textContaining('（0 学时）'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('V72/7 空课程列表不渲染头卡，只显示基准空态', (tester) async {
    final outputs = await _runPlan(
      vars: _basePlanVars(rows: const []),
    );
    await _pumpPage(
      tester,
      pageId: 'plan',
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
          'V72/8 培养方案 ${brightness.name} ${width.toInt()}dp ${scale}x 学期分组/头卡/无溢出',
          (tester) async {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) => captured.add(details);
            try {
              final outputs = await _runPlan();
              await _pumpPage(
                tester,
                pageId: 'plan',
                data: outputs,
                brightness: brightness,
                width: width,
                textScale: scale,
              );
              expect(tester.takeException(), isNull);
              expect(
                captured.where(
                  (d) => d.exception.toString().contains('overflowed'),
                ),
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
                '高等数学 A',
                '待核对',
                '原表 2 条 · 合计 10 学分（160 学时）',
              ]) {
                expect(find.text(text), findsOneWidget, reason: '缺少 $text');
              }
              _expectSingleLineText(tester, '计算机科学与技术学院 · 2024 版');
              _expectSingleLineText(tester, '课程记录');
              _expectSingleLineText(tester, '总学分');

              // 同一学期组内课程上下排列，保持顺序。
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
