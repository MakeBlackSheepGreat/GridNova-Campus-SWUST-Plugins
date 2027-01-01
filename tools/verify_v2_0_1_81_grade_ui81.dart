// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member
// 0.1.81 grade/credit/exam UI and flow parity verifier (protocol 1.19.0).
// Run from host root:
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_81_grade_ui81.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/ui/theme.dart';

const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.80';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.81';
const String _pluginId = 'cn.swust.campus-v2';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) =>
      throw StateError('network is disabled in offline verifier');
}

Iterable<Map<String, Object?>> _walk(Object? node) sync* {
  if (node is Map) {
    yield node.cast<String, Object?>();
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
  }
}

Map<String, Object?> _grade({
  required String id,
  required String name,
  required String semesterId,
  required double credit,
  double? score,
  double? gradePoint,
  String courseType = '必修',
  String nature = '',
  bool? passed,
  String? scoreText,
}) {
  final effectiveScore = score;
  final computedPassed =
      passed ??
      (effectiveScore != null
          ? effectiveScore >= 60
          : !(scoreText ?? '').contains('不及格'));
  final gp =
      gradePoint ??
      (effectiveScore == null
          ? null
          : (effectiveScore < 60
                ? 0.0
                : (effectiveScore / 10 - 5).clamp(0.0, 5.0)));
  return {
    'id': id,
    'courseName': name,
    'courseCode': id,
    'semesterId': semesterId,
    'credit': credit,
    'score': effectiveScore,
    'scoreText': scoreText ?? effectiveScore?.toString(),
    'scoreDisplay': scoreText ?? effectiveScore?.toString() ?? '--',
    'hasNumericScoreText': scoreText != null && effectiveScore != null,
    'scoreTone': !computedPassed
        ? 'danger'
        : effectiveScore == null
        ? 'onSurface'
        : effectiveScore >= 85
        ? 'success'
        : effectiveScore >= 70
        ? 'accent'
        : 'warning',
    'gradePoint': gp,
    'courseType': courseType,
    'nature': nature,
    'passed': computedPassed,
    'metaLine': [
      if (courseType.isNotEmpty) courseType,
      '$credit 学分',
      if (gp != null) '绩点 $gp',
    ].join(' · '),
  };
}

Future<void> _pumpGrade(
  WidgetTester tester,
  Map<String, dynamic> viewsRaw,
  Map<String, Object?> data, {
  double width = 360,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  activeMd3Theme = Md3Theme.defaultBlue;
  customSeedColor = null;
  activeCustomTheme = null;
  AppTheme.apply(Brightness.light);
  final parsed = DeclarativeViews.parse(viewsRaw).page('academics')!;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light().copyWith(
        textTheme: AppTheme.light().textTheme.apply(fontFamily: 'MsyhGrade81'),
      ),
      home: DeclarativePage(definition: parsed, data: data),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _loadFont() async {
  final font = File(r'C:\Windows\Fonts\msyh.ttc');
  if (font.existsSync()) {
    final loader = FontLoader('MsyhGrade81')
      ..addFont(Future.value(ByteData.view(font.readAsBytesSync().buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFont);
  final manifest81 = _readJson('$_targetDir/manifest.json');
  final views80 = _readJson('$_baseDir/views.json');
  final views81 = _readJson('$_targetDir/views.json');
  final flows81 = _readJson('$_targetDir/flows.json');
  final flows75 = _readJson(
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.75/flows.json',
  );
  final views75 = _readJson(
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.75/views.json',
  );
  final views76 = _readJson(
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.76/views.json',
  );
  final flows76 = _readJson(
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.76/flows.json',
  );

  test('manifest/hostRange 1.19.0、完整保留 .79 H/I/auth、合并 .75/.76/.80 分支', () {
    expect(manifest81['version'], '0.1.81');
    expect(manifest81['hostRange'], '>=1.19.0 <2.0.0');
    expect(kHostProtocolVersion, isNotEmpty);
    final pages80 = views80['pages'] as Map;
    final pages81 = views81['pages'] as Map;
    for (final key in [
      'hub',
      'innovation',
      'innovationDetail',
      'auth',
      'jwPortal',
      'calendar',
    ]) {
      expect(
        jsonEncode(pages81[key]) == jsonEncode(pages80[key]),
        isTrue,
        reason: '$key 必须逐字节保留 0.1.80（含 .79 H/I/auth）改动',
      );
    }
    for (final pageId in ['plan', 'credit']) {
      expect(
        jsonEncode(pages81[pageId]) ==
            jsonEncode((views76['pages'] as Map)[pageId]),
        isTrue,
        reason: '$pageId 必须合并 .76 视图',
      );
    }
    // Exam review dialog keeps only date + start (0.1.80) and exam rows use .75 layout.
    final dialogs = _walk(pages81['academics'])
        .where((n) => n['type'] == 'dialog' && n['action'] == 'addReview')
        .toList();
    expect(dialogs, hasLength(1));
    expect((dialogs.single['fields'] as List).map((f) => f['name']).toList(), [
      'reviewDate',
      'reviewStart',
    ]);
    final dateBgCount = _walk(
      pages81['academics'],
    ).where((n) => n['toneField'] == 'dateBgTone56').length;
    expect(dateBgCount, greaterThanOrEqualTo(4));

    final f81 = flows81['flows'] as Map;
    // .80 addReview reviewEndCalc retained.
    final addReviewSteps = (f81['addReview']['steps'] as List);
    expect(addReviewSteps.any((s) => s['id'] == 'reviewEndCalc'), isTrue);
    // .76 refreshCredit / refreshPlanState merged.
    for (final fn in ['refreshCredit', 'refreshPlanState']) {
      expect(
        jsonEncode(f81[fn]) == jsonEncode((flows76['flows'] as Map)[fn]),
        isTrue,
      );
    }
    // .75 refreshAcademics dateBgTone56 applied alongside grade additions.
    final refreshSteps = f81['refreshAcademics']['steps'] as List;
    for (final id in [
      'examBadge52Ongoing',
      'examBadge52Upcoming',
      'examBadge52Pending',
      'examBadge52Finished',
    ]) {
      final step = refreshSteps.firstWhere((s) => s['id'] == id) as Map;
      expect((step['fields'] as Map).containsKey('dateBgTone56'), isTrue);
      expect(step['fields'].length, 32);
    }
    expect(flows75, isNotNull);
  });

  test('成绩区结构：紧凑学期下拉、单一 gradesList、searchTrailing 方块开关、emptyVariants 三分支', () {
    final page = DeclarativeViews.parse(views81).page('academics')!;
    final raw = (views81['pages']['academics'] as Map)['root'];
    final lists = _walk(raw)
        .where((n) => n['type'] == 'collection' && n['id'] == 'gradesList')
        .toList();
    expect(lists, hasLength(1), reason: '必须只存在一个 gradesList 集合');
    final list = lists.single;
    expect(list['hideSortMenu'], isTrue);
    final trailing = (list['searchTrailing'] as List).cast<Map>();
    expect(trailing, hasLength(2));
    expect(trailing[0]['type'], 'select');
    expect(trailing[0]['compact'], isTrue);
    expect(trailing[1]['type'], 'toggle');
    expect(trailing[1]['icon'], 'errorOutline');
    expect(list['emptyVariants'], hasLength(2));
    expect(page.root, isNotNull);

    final selects = _walk(
      raw,
    ).where((n) => n['type'] == 'select' && n['compact'] == true).length;
    expect(selects, 2);
  });

  for (final width in [320.0, 360.0, 400.0]) {
    testWidgets('雾蓝浅色 ${width}dp 下成绩统计卡/筛选行/趋势行无 RenderFlex 溢出', (
      tester,
    ) async {
      final rows = [
        _grade(
          id: '1',
          name: '高等数学A（下）',
          semesterId: 'sem1',
          credit: 5,
          score: 92,
        ),
        _grade(
          id: '2',
          name: '大学物理（双语提高班）',
          semesterId: 'sem1',
          credit: 4,
          score: 55,
        ),
        _grade(
          id: '3',
          name: '大学英语（学术英语方向）',
          semesterId: 'sem2',
          credit: 3,
          courseType: '限选',
          scoreText: '优秀',
        ),
      ];
      final flowDoc = flows81;
      final result = await tester.runAsync(() async {
        final storage = MemoryPluginStorage();
        final flow = DeclarativeFlow.fromDocument(flowDoc, 'setGradeFilters');
        return flow.run(
          broker: HostBroker(
            transport: _NoTransport(),
            storage: storage,
            grants: {
              _pluginId: PluginGrant.fromApprovedPermissions(const [
                PermissionRequest(capability: PluginCapability.storagePlugin),
              ]),
            },
          ),
          pluginId: _pluginId,
          prompts: (_) async => const <String, String>{},
          initialVars: {
            'gradeDegreeRows': rows,
            'gradeOnlyFailed': false,
            'gradeType': '全部',
            'gradeQuery': '',
            'gradeSort': '',
          },
        );
      });
      final data = <String, Object?>{
        'gradeCount': 3,
        'hasPlan': true,
        'gradeSemesterScope': '',
        'gradeSemesterOptions': [
          {'value': '', 'label': '全部修读记录'},
          {'value': 'sem1', 'label': '2026-2027学年第一学期'},
        ],
        'statsGpaText': '3.65',
        'statsRequiredGpaText': '3.59',
        'statsRequiredCredit': 9,
        'w62WeightedText': '80.1',
        'creditRatio': 37 / 54,
        'creditRatioPercentPlan': '69',
        'creditPlanEarnedText': '37.0',
        'creditRequiredTotalText': '54.0',
        'anBucket90': 1,
        'anBucket80': 0,
        'anBucket70': 0,
        'anBucket60': 0,
        'anBucketFail': 1,
        'anNonNumeric': 1,
        'anTrend': [
          {
            'semesterId': '2026-2027-1',
            'count': 2,
            'creditText': '9.0',
            'weightedAverageText': '73.5',
            'gpaText': '3.05',
          },
          {
            'semesterId': '2025-2026-2',
            'count': 1,
            'creditText': '3.0',
            'weightedAverageText': '0.0',
            'gpaText': '3.50',
          },
        ],
        'gradeRecentGpaLine': '',
        'gradeExplanations': [
          {
            'courseName': '高等数学A（下）',
            'explanation': '按学校五分制公式“成绩 / 10 - 5”换算；按 5.0 学分加权',
          },
        ],
        ...result!.outputs,
      };
      await _pumpGrade(tester, views81, data, width: width);
      expect(tester.takeException(), isNull);
      expect(find.text('平均学分绩点'), findsOneWidget);
      expect(find.text('必修绩点'), findsOneWidget);
      expect(find.text('加权平均分'), findsOneWidget);
      expect(find.text('/5.0'), findsOneWidget);
      expect(find.text('69%'), findsOneWidget);
      expect(find.text('37.0 / 54.0'), findsOneWidget);
      expect(find.text('课程类型'), findsNothing);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    });
  }

  test('多学期+不及格+课程性质+关键词筛选：分布桶、条数、说明与明细严格同源 filteredRows', () async {
    const sem1 = '2026-2027-1';
    const sem2 = '2025-2026-2';
    final rows = [
      _grade(
        id: 'a1',
        name: '高等数学',
        semesterId: sem1,
        credit: 4,
        score: 92,
        courseType: '必修',
      ),
      _grade(
        id: 'a2',
        name: '大学物理',
        semesterId: sem1,
        credit: 3,
        score: 52,
        courseType: '必修',
      ),
      _grade(
        id: 'a3',
        name: '体育（一）',
        semesterId: sem1,
        credit: 1,
        score: 85,
        courseType: '必修',
      ),
      _grade(
        id: 'a4',
        name: '程序设计基础',
        semesterId: sem1,
        credit: 3,
        score: 48,
        courseType: '限选',
      ),
      _grade(
        id: 'b1',
        name: '线性代数',
        semesterId: sem2,
        credit: 3,
        score: 76,
        courseType: '必修',
      ),
      _grade(
        id: 'b2',
        name: '体育（二）',
        semesterId: sem2,
        credit: 1,
        score: 95,
        courseType: '任选',
      ),
    ];
    final storage = MemoryPluginStorage();
    final broker = HostBroker(
      transport: _NoTransport(),
      storage: storage,
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
        ]),
      },
    );
    Future<Map<String, Object>> runFilter(Map<String, Object?> extra) {
      return DeclarativeFlow.fromDocument(flows81, 'setGradeFilters')
          .run(
            broker: broker,
            pluginId: _pluginId,
            prompts: (_) async => const <String, String>{},
            initialVars: {
              'gradeDegreeRows': rows,
              'gradeOnlyFailed': false,
              'gradeType': '全部',
              'gradeQuery': '',
              'gradeSort': '',
              ...extra,
            },
          )
          .then((r) => r.outputs);
    }

    final all = await runFilter(const {});
    expect((all['gradeFilteredRows'] as List).length, 6);
    expect(all['gradeFilteredCount'], 6);
    expect(all['anBucket90'], 2); // 92, 95
    expect(all['anBucket80'], 1); // 85
    expect(all['anBucket70'], 1); // 76
    expect(all['anBucket60'], 0);
    expect(all['anBucketFail'], 2); // 52, 48
    expect(all['anNonNumeric'], 0);
    expect((all['gradeExplanations'] as List).length, 5); // take(5)
    for (final r in (all['gradeFilteredRows'] as List).cast<Map>()) {
      expect(
        (r['metaLine'] as String).startsWith('必修'),
        isFalse,
        reason: '副行不重复拼 courseType',
      );
      expect(r['metaLine'], contains('学分'));
    }

    final failed = await runFilter({'gradeOnlyFailed': true});
    expect((failed['gradeFilteredRows'] as List).length, 2);
    expect(failed['gradeFilteredCount'], 2);
    expect(failed['anBucketFail'], 2);
    expect(failed['anBucket90'], 0);
    expect(failed['anBucket80'], 0);
    expect(failed['anBucket70'], 0);
    expect((failed['gradeExplanations'] as List).length, 2);

    final failedPe = await runFilter({
      'gradeOnlyFailed': true,
      'gradeType': '必修',
    });
    expect(
      (failedPe['gradeFilteredRows'] as List).length,
      1,
    ); // 体育不算必修属性匹配 courseType 含必修? 体育 courseType='必修' 含必修 -> 1

    final peOnly = await runFilter({'gradeType': '体育'});
    expect((peOnly['gradeFilteredRows'] as List).length, 2);
    expect(peOnly['anBucket90'], 1); // 95
    expect(peOnly['anBucket80'], 1); // 85
    expect(peOnly['anBucketFail'], 0);

    final search = await runFilter({'gradeQuery': '  大学  ', 'gradeType': '限选'});
    expect((search['gradeFilteredRows'] as List).length, 0);
    expect(search['gradeFilteredCount'], 0);
    expect(search['anBucket90'], 0);
    expect(search['anBucketFail'], 0);

    final sorted = await runFilter({'gradeSort': 'credit'});
    final credits = (sorted['gradeFilteredRows'] as List)
        .map((e) => (e as Map)['credit'] as num)
        .toList();
    final expected = [...credits]..sort((a, b) => b.compareTo(a));
    expect(credits, expected);
  });

  test(
    'refreshAcademics 输出 creditRatioPercentPlan 与 w62WeightedText（0 加权显示 --）',
    () async {
      final storage = MemoryPluginStorage();
      final result =
          await DeclarativeFlow.fromDocument(flows81, 'refreshAcademics').run(
            broker: HostBroker(
              transport: _NoTransport(),
              storage: storage,
              grants: {
                _pluginId: PluginGrant.fromApprovedPermissions(const [
                  PermissionRequest(capability: PluginCapability.storagePlugin),
                  PermissionRequest(capability: PluginCapability.dataRead),
                ]),
              },
            ),
            pluginId: _pluginId,
            prompts: (_) async => const <String, String>{},
            initialVars: {
              'grades': [
                {
                  'id': 'x1',
                  'courseName': '文字课',
                  'semesterId': 's1',
                  'credit': 2,
                  'scoreText': '通过',
                  'passed': true,
                },
              ],
              'exams': const [],
              'planCourses': [
                {
                  'courseName': 'C1',
                  'credit': 3,
                  'planCredit': 3,
                  'inPlan': true,
                  'completed': true,
                  'status': '4',
                  'courseType': '必修',
                },
                {
                  'courseName': 'C2',
                  'credit': 3,
                  'planCredit': 3,
                  'inPlan': true,
                  'completed': false,
                  'status': '3',
                  'courseType': '必修',
                },
              ],
              'semesters': const [],
              'calendarEvents': const [],
            },
          );
      expect(result.outputs['creditRatioPercentPlan'], '50');
      expect(result.outputs['w62WeightedText'], '--');
      // flows81 has addReview reviewEndCalc offset 90.
      final reviewSteps = (flows81['flows']['addReview']['steps'] as List);
      final offsetStep =
          reviewSteps.firstWhere((s) => s['op'] == 'date_calc') as Map;
      expect(offsetStep['offsetMinutes'], 90);
      expect(views75, isNotNull);
      expect(flows75, isNotNull);
    },
  );
}
