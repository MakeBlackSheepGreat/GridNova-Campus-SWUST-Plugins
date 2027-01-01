// 0.1.76 学分进度与培养方案 UI 专项离线验证（协议 1.16.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_76_credit_plan_ui.dart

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
import 'package:gridnova_campus/ui/theme.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _repoRoot = 'third_party/swust_plugins_repo';
const String _targetDir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.76';
const String _base74Dir = '$_repoRoot/plugins-v2/cn.swust.campus-v2/0.1.74';
const String _realFontFamily = 'MsyhRealUi76';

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
  'plugins-v2/cn.swust.campus-v2/0.1.73/manifest.json':
      '035fdda8111edb3f7e7e958224ffd279fa2fa34349f694713b08047b7cfc1b84',
  'plugins-v2/cn.swust.campus-v2/0.1.73/flows.json':
      '0e403b24d68ed063ad865cb43219ded9f0d77614b497e8a4ddd97f1518fed812',
  'plugins-v2/cn.swust.campus-v2/0.1.73/views.json':
      '3a7ab850bbaa7d7e8489eb70e761c30ab13c7a7f6aa77d6806b8a3254a3c1e30',
  'plugins-v2/cn.swust.campus-v2/0.1.74/manifest.json':
      '39c93604accd9e8256a86396be67a33d2c6b185efcfe9d072b0dd1b16777705a',
  'plugins-v2/cn.swust.campus-v2/0.1.74/flows.json':
      '0e403b24d68ed063ad865cb43219ded9f0d77614b497e8a4ddd97f1518fed812',
  'plugins-v2/cn.swust.campus-v2/0.1.74/views.json':
      '15d8f2201ccb97529d045f445ddc3762c6ec9944273153cc9fea9369a212217b',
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

Future<Map<String, Object>> _runFlow(
  String id,
  Map<String, Object?> vars,
) async {
  final result = await DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    id,
  ).run(
    broker: _broker(),
    pluginId: _pluginId,
    prompts: (_) async => const {},
    initialVars: vars,
  );
  return result.outputs;
}

List<Map<String, Object?>> _creditCourses() => [
      {
        'courseName': '高等数学（一）', 'credit': 5.0, 'planCredit': 5.0,
        'courseType': '必修', 'category': '公共课', 'completed': true, 'status': '4',
        'inPlan': true, 'natureGroup': '必修', 'studyStatus': '已修',
        'semesterGroup': '2026-2027-1', 'scoreText': '92', 'courseTypeTone': 'accent',
        'statusTag': '', 'planMetaLine': '建议 2026-2027-1 · 公共课',
      },
      {
        'courseName': '大学英语（一）', 'credit': 25.5, 'planCredit': 25.5,
        'courseType': '必修', 'category': '公共课', 'completed': true, 'status': '4',
        'inPlan': true, 'natureGroup': '必修', 'studyStatus': '已修',
        'semesterGroup': '2026-2027-1', 'scoreText': '85', 'courseTypeTone': 'accent',
        'statusTag': '', 'planMetaLine': '建议 2026-2027-1 · 公共课',
      },
      {
        'courseName': '专业核心选修包', 'credit': 6.5, 'planCredit': 6.5,
        'courseType': '限选', 'category': '专业课', 'completed': true, 'status': '4',
        'inPlan': true, 'natureGroup': '限选', 'studyStatus': '已修',
        'semesterGroup': '2025-2026-2', 'scoreText': '88', 'courseTypeTone': 'success',
        'statusTag': '', 'planMetaLine': '建议 2025-2026-2 · 专业课',
      },
      {
        'courseName': '美育通识实践', 'credit': 7.0, 'planCredit': 7.0,
        'courseType': '任选', 'category': '通识课', 'completed': false, 'status': '1',
        'inPlan': true, 'natureGroup': '任选', 'studyStatus': '在修',
        'semesterGroup': '2026-2027-2', 'scoreText': '', 'courseTypeTone': 'success',
        'statusTag': '在修', 'planMetaLine': '建议 2026-2027-2 · 通识课',
      },
      {
        'courseName': '程序设计进阶', 'credit': 10.0, 'planCredit': 10.0,
        'courseType': '必修', 'category': '专业课', 'completed': false, 'status': '0',
        'inPlan': true, 'natureGroup': '必修', 'studyStatus': '未修',
        'semesterGroup': '2026-2027-2', 'scoreText': '', 'courseTypeTone': 'accent',
        'statusTag': '未修', 'planMetaLine': '建议 2026-2027-2 · 专业课',
      },
    ];

Map<String, Object?> _creditVars() => {
      'planCourses': _creditCourses(),
      'planRequirementsActive': const [
        {
          'name': '毕业总学分', 'requiredCredit': 160.0, 'earnedCredit': 37.0,
          'passed': false, 'status': 'progress',
        },
        {
          'name': '必修课程', 'requiredCredit': 120.0, 'earnedCredit': 31.5,
          'passed': false, 'status': 'progress',
        },
        {
          'name': '实践专项', 'requiredCredit': 10.0, 'earnedCredit': 10.0,
          'passed': true, 'status': 'satisfied',
        },
      ],
      'planRequirementActiveCount': 3,
    };

List<Map<String, Object?>> _planRows() => const [
      {
        'courseCode': 'CS101', 'courseName': '高等数学（一）', 'credit': 5.0,
        'semester': 1, 'hours': 80, 'isDegree': true,
      },
      {
        'courseCode': 'CS102', 'courseName': '大学英语（一）', 'credit': 3.0,
        'semester': 1, 'hours': 48, 'isDegree': false,
      },
      {
        'courseCode': 'CS103', 'courseName': '程序设计基础', 'credit': 3.5,
        'semester': 1, 'hours': 56, 'isDegree': true,
      },
      {
        'courseCode': 'CS104', 'courseName': '线性代数', 'credit': 2.5,
        'semester': 1, 'hours': 40, 'isDegree': true,
      },
      {
        'courseCode': 'CS201', 'courseName': '数据结构', 'credit': 4.0,
        'semester': 2, 'hours': 64, 'isDegree': true,
      },
      {
        'courseCode': 'CS202', 'courseName': '大学物理', 'credit': 4.0,
        'semester': 2, 'hours': 64, 'isDegree': true,
      },
    ];

Map<String, Object?> _planVars() => {
      'planCourses': _planRows(),
      'planCourseRows': _planRows(),
      'planTotalCredits': 160.0,
      'planIssueText': '',
      'planFetchedAtText': '2026-12-23 20:30',
      'planCollegeText': '计算机科学与技术学院',
      'planVersionText': '2024',
      'planMajorText': '软件工程',
    };

Future<Map<String, Object?>> _creditData({
  bool hasPlan = true,
  List<Map<String, Object?>>? courses,
}) async {
  final vars = _creditVars();
  if (courses != null) vars['planCourses'] = courses;
  final out = await _runFlow('refreshCredit', vars);
  return {...out, 'hasPlan': hasPlan};
}

Future<Map<String, Object?>> _planData({bool hasAny = true}) async {
  final out = await _runFlow('refreshPlanState', _planVars());
  return {...out, 'planPdfHasAny': hasAny};
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required String pageId,
  required Map<String, Object?> data,
  Brightness brightness = Brightness.light,
  double width = 360,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page(pageId)!;
  tester.view.physicalSize = Size(width, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final baseTheme = brightness == Brightness.light ? AppTheme.light() : AppTheme.dark();
  final theme = baseTheme.copyWith(
    textTheme: baseTheme.textTheme.apply(fontFamily: _realFontFamily),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: DeclarativePage(
          definition: definition,
          data: data,
          onAction: (_) {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

Iterable<Map<String, Object?>> _walk(Object? value) sync* {
  if (value is Map) {
    final map = value.map((k, v) => MapEntry(k.toString(), v));
    yield map;
    for (final child in map.values) {
      yield* _walk(child);
    }
  } else if (value is List) {
    for (final child in value) {
      yield* _walk(child);
    }
  }
}

void _expectSingleLine(WidgetTester tester, String text) {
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

void main() {
  setUpAll(_loadRealFonts);

  test('V76/0 版本、协议、builder --check、只读历史/.74/catalog 与 .75 零交叉', () async {
    for (final entry in _readOnlyHashes.entries) {
      expect(_sha256('$_repoRoot/${entry.key}'), entry.value, reason: '${entry.key} 不得改动');
    }
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.76');
    expect(manifest['hostRange'], '>=1.16.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    final pkg = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(pkg.version, '0.1.76');

    final views76 = _readJson('$_targetDir/views.json');
    final views74 = _readJson('$_base74Dir/views.json');
    for (final pageId in (views74['pages'] as Map).keys) {
      if (pageId == 'credit' || pageId == 'plan') continue;
      expect(jsonEncode(views76['pages'][pageId]), jsonEncode(views74['pages'][pageId]),
          reason: '$pageId（含 .74 成绩卡）必须与 .74 完全等值');
    }
    final flows76 = _readJson('$_targetDir/flows.json')['flows'] as Map;
    final flows74 = _readJson('$_base74Dir/flows.json')['flows'] as Map;
    expect(flows76.keys.toSet(), flows74.keys.toSet());
    for (final id in flows74.keys) {
      if (id == 'refreshCredit' || id == 'refreshPlanState') continue;
      expect(jsonEncode(flows76[id]), jsonEncode(flows74[id]), reason: '流程 $id 与 .74 等值');
    }
    for (final id in ['refreshCredit', 'refreshPlanState']) {
      final a = flows74[id]['steps'] as List;
      final b = flows76[id]['steps'] as List;
      expect(b.length, greaterThan(a.length));
      expect(b.length, lessThanOrEqualTo(128));
      for (var i = 0; i < a.length; i++) {
        expect(jsonEncode(b[i]), jsonEncode(a[i]), reason: '$id 第 $i 步不变');
      }
    }
    final builder = Process.runSync(
      'python',
      ['third_party/swust_plugins_repo/tools/build_v2_0_1_76.py', '--check'],
      runInShell: true,
    );
    expect(builder.exitCode, 0, reason: '${builder.stdout}\n${builder.stderr}');
  });

  test('V76/1 视图结构：总览非 hero 蓝面板、四段顺序、要求无嵌套卡、培养方案无筛选栏', () {
    final views = _readJson('$_targetDir/views.json');
    final creditNodes = _walk(views['pages']['credit']).toList();
    final creditOverview = creditNodes.firstWhere(
      (n) => jsonEncode(n).contains('segRate76ReqEarned') && n.containsKey('radius'),
    );
    expect(creditOverview['tone'], 'surface');
    expect(creditOverview['radius'], 16);
    final segBar = creditNodes.firstWhere(
      (n) => n['type'] == 'segmentBar' && jsonEncode(n).contains('segRate76'),
    );
    expect(
      (segBar['items'] as List).map((e) => e['value']['field']).toList(),
      ['segRate76ReqEarned', 'segRate76EleEarned', 'segRate76ElePending', 'segRate76ReqPending'],
    );
    final reqCollection = creditNodes.firstWhere(
      (n) => n['type'] == 'collection' && n['bind'] == 'planRequirementsView76',
    );
    expect((reqCollection['item'] as Map)['type'], 'row');
    expect(creditNodes.any((n) => n['bind'] == 'creditCoursesView76'), isTrue);

    final planNodes = _walk(views['pages']['plan']).toList();
    final planGroup = planNodes.firstWhere((n) => n['type'] == 'groupedCollection');
    expect(planGroup['bind'], 'planSemesterCourses76');
    expect(planGroup['showControls'], isFalse);
    expect(planGroup['summaryTemplate'], '{{count}} 条 · {{sum}} 学分');
    expect(planGroup['sumTrimZeros'], isTrue);
  });

  test('V76/2 学分四段精确比例总和为 1，顺序为必修已得/选修已得/选修未得/必修未得', () async {
    final out = await _runFlow('refreshCredit', _creditVars());
    final r = (out['segRate76ReqEarned'] as num).toDouble();
    final re = (out['segRate76EleEarned'] as num).toDouble();
    final ep = (out['segRate76ElePending'] as num).toDouble();
    final rp = (out['segRate76ReqPending'] as num).toDouble();
    expect(r, closeTo(30.5 / 54, 1e-9));
    expect(re, closeTo(6.5 / 54, 1e-9));
    expect(ep, closeTo(7.0 / 54, 1e-9));
    expect(rp, closeTo(10.0 / 54, 1e-9));
    expect(r + re + ep + rp, closeTo(1.0, 1e-9));
  });

  test('V76/3 通识与教务要求展示字段（1 位小数、满足配色）', () async {
    final out = await _runFlow('refreshCredit', _creditVars());
    final reqs = (out['planRequirementsView76'] as List).cast<Map>();
    expect(reqs.map((e) => e['progressLabel']).toList(), [
      '已修 37.0 / 160.0 学分',
      '已修 31.5 / 120.0 学分',
      '已修 10.0 / 10.0 学分',
    ]);
    final general = (out['generalReqsView76'] as List).cast<Map>();
    expect(general, hasLength(3));
    expect(general[0]['dotPrefix'], '○');
  });

  test('V76/4 通识满足态与纯同名自证过滤', () async {
    final vars = _creditVars();
    vars['planCourses'] = [
      ..._creditCourses(),
      {
        'courseName': '国家安全教育', 'credit': 1.0, 'planCredit': 1.0,
        'courseType': '任选', 'completed': true, 'status': '4', 'inPlan': false,
      },
    ];
    final out = await _runFlow('refreshCredit', vars);
    final general = (out['generalReqsView76'] as List).cast<Map>();
    expect(general[0]['valueColor'], 'success');
    expect(general[0]['ratioLabel'], '1 / 1');
    expect(general[0]['evidenceText'], '', reason: '仅课程名与要求同名时不重复显示证据行');
  });

  test('V76/5 培养方案流：学期带空格、合并行与学分校验', () async {
    final out = await _runFlow('refreshPlanState', _planVars());
    final items = (out['planSemesterCourses76'] as List).cast<Map>();
    expect(items.map((e) => e['semesterGroup76']).toList(), [
      '第 1 学期', '第 1 学期', '第 1 学期', '第 1 学期',
      '第 2 学期', '第 2 学期',
    ]);
    expect(items.map((e) => e['courseName']).toList(), [
      '高等数学（一）', '大学英语（一）', '程序设计基础', '线性代数', '数据结构', '大学物理',
    ]);
    expect(items.map((e) => e['creditText']).toList(), ['5', '3', '3.5', '2.5', '4', '4']);
    expect(out['planTotalCreditsText'], '160');
  });

  testWidgets('V76/6 学分页渲染：浅底 30px 主数字、四段条、彩点图例、C-10 单行右侧文本', (tester) async {
    final data = await _creditData();
    await _pumpPage(tester, pageId: 'credit', data: data, width: 360);
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('segmentBar-$i')), findsOneWidget);
    }
    _expectSingleLine(tester, '已修 37.0 / 160.0 学分');
    _expectSingleLine(tester, '已修 31.5 / 120.0 学分');
    expect(find.text('通识选修'), findsOneWidget);
    expect(find.text('教务培养方案要求'), findsOneWidget);
    expect(find.text('按性质'), findsOneWidget);
  });

  testWidgets('V76/7 培养方案渲染：逐门平铺课程名与学分，不再出现整组折叠为大灰卡', (tester) async {
    final data = await _planData();
    await _pumpPage(tester, pageId: 'plan', data: data, width: 360);
    expect(tester.takeException(), isNull);
    for (final name in ['高等数学（一）', '大学英语（一）', '程序设计基础', '线性代数', '数据结构', '大学物理']) {
      expect(find.text(name), findsOneWidget, reason: '每门课程应独立平铺显示：$name');
    }
    expect(find.text('第 1 学期'), findsOneWidget);
    expect(find.text('第 2 学期'), findsOneWidget);
    expect(find.text('4 条 · 14 学分'), findsOneWidget);
    expect(find.text('2 条 · 8 学分'), findsOneWidget);
    expect(find.text('5.0'), findsNothing);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('全部'), findsNothing);
    expect(find.text('按学期'), findsNothing);
  });

  testWidgets('V76/8 两页空态去掉外层大灰卡与多余按钮，保留基准文案与图标', (tester) async {
    final creditData = await _creditData(hasPlan: false, courses: const []);
    await _pumpPage(tester, pageId: 'credit', data: creditData, width: 360);
    expect(find.text('还没有培养方案数据'), findsOneWidget);
    expect(find.text('前往登录与同步'), findsNothing);
    expect(find.textContaining('计划内已修 / 需修学分'), findsNothing);

    final planData = await _planData(hasAny: false);
    await _pumpPage(tester, pageId: 'plan', data: planData, width: 360);
    expect(find.text('尚未获取培养方案 PDF'), findsOneWidget);
    expect(find.text('前往账号与同步'), findsOneWidget);
    expect(find.text('手动读取与解析'), findsNothing);
  });

  for (final pageId in ['credit', 'plan']) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final width in [320.0, 360.0]) {
        for (final scale in [1.0, 1.3]) {
          testWidgets(
            'V76/9 $pageId ${brightness.name} ${width.toInt()}dp ${scale}x 无 RenderFlex 溢出',
            (tester) async {
              final errors = <FlutterErrorDetails>[];
              final prev = FlutterError.onError;
              FlutterError.onError = (d) => errors.add(d);
              try {
                final data = pageId == 'credit' ? await _creditData() : await _planData();
                await _pumpPage(
                  tester,
                  pageId: pageId,
                  data: data,
                  brightness: brightness,
                  width: width,
                  textScale: scale,
                );
                expect(tester.takeException(), isNull);
                expect(
                  errors.where((d) => d.exception.toString().contains('overflowed')),
                  isEmpty,
                  reason: '不得出现 RenderFlex 溢出：$errors',
                );
                expect(errors, isEmpty, reason: 'Flutter 异常：$errors');
              } finally {
                FlutterError.onError = prev;
              }
            },
          );
        }
      }
    }
  }
}
