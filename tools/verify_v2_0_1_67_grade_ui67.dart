// 0.1.67 成绩 UI 切片（G-09 / G-12 / G-16 / G-55）离线验证。
//
// 运行（主仓根目录）：
//   flutter test third_party/swust_plugins_repo/tools/verify_v2_0_1_67_grade_ui67.dart
//
// 只读插件源码 JSON 与主仓 v5.1.1 源码对拍，使用合成数据，0 网络、0 设备、0 写盘。

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_data_snapshot.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/data/device_key_store.dart';
import 'package:gridnova_campus/data/models.dart';
import 'package:gridnova_campus/data/vault.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';

const String _pluginId = 'cn.swust.campus-v2';
const Color _mistBlueSeed = Color(0xFF5D78D6);
const String _realFontFamily = 'MsyhRealUi';

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc，无法做真实排版验证');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('验证不应发起网络请求：${request.url}');
  }
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

List<int> _readBytes(String path) => File(path).readAsBytesSync();

Iterable<ViewNode> _childrenOf(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
  if (node is V2CollectionSpec) {
    yield* node.header;
    yield node.item;
  }
}

Iterable<ViewNode> _walk(ViewNode node) sync* {
  yield node;
  for (final child in _childrenOf(node)) {
    yield* _walk(child);
  }
}

HostBroker _broker(_NoTransport transport) => HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
        ]),
      },
    );

Map<String, Object?> _syntheticData({
  String scope = '',
  int creditRatioPercent = 69,
  bool hasPlan = true,
  List<Map<String, Object?>>? gradeRows,
}) {
  final rows = gradeRows ??
      const [
        {
          'id': '1',
          'courseName': '数据结构',
          'courseType': '必修',
          'retakeTag57': '',
          'degreeTag57': '学位课',
          'metaLine': '学分 4 · 2025-1',
          'scoreDisplay': '88',
          'hasNumericScoreText': true,
          'scoreTone': 'accent',
          'cardBorder57': 'surface',
        },
        {
          'id': '2',
          'courseName': '高等数学',
          'courseType': '必修',
          'retakeTag57': '重修',
          'degreeTag57': '',
          'metaLine': '学分 5 · 2024-1',
          'scoreDisplay': '优秀',
          'hasNumericScoreText': false,
          'scoreTone': 'warning',
          'cardBorder57': 'surface',
        },
        {
          'id': '3',
          'courseName': '线性代数',
          'courseType': '必修',
          'retakeTag57': '',
          'degreeTag57': '',
          'metaLine': '学分 3 · 2024-1',
          'scoreDisplay': '95',
          'hasNumericScoreText': false,
          'scoreTone': 'success',
          'cardBorder57': 'surface',
        },
      ];
  return <String, Object?>{
    'gradeCount': rows.length,
    'gradeFilteredCount': rows.length,
    'statsGpaText': '3.85',
    'statsRequiredCredit': 12,
    'statsRequiredGpaText': '3.72',
    'statsWeightedText': '88.6',
    'hasPlan': hasPlan,
    'creditPlanEarnedText': '110.5',
    'creditRequiredTotalText': '160.0',
    'creditRatio': 0.69,
    'creditRatioPercent': creditRatioPercent,
    'gradeSemesterScope': scope,
    'gradeSemesterOptions': const [
      {'value': '', 'label': '全部修读记录'},
      {'value': '2025-1', 'label': '2025-2026-1'},
    ],
    'examSemesterScope': '',
    'examSemesterOptions': const [
      {'value': '', 'label': '全部学期'},
    ],
    'gradeFilteredRows': rows,
    'gradeQuery': '',
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeSort': '',
  };
}

Future<void> _pumpAcademics(
  WidgetTester tester, {
  required Map<String, dynamic> views,
  required Brightness brightness,
  required double width,
  Map<String, Object?>? data,
  void Function(String)? onAction,
  Future<void> Function(String)? onPullRefresh,
}) async {
  final parsed = DeclarativeViews.parse(views);
  final definition = parsed.page('academics')!;
  final scheme = ColorScheme.fromSeed(
    seedColor: _mistBlueSeed,
    brightness: brightness,
  );
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme,
        brightness: brightness,
        fontFamily: _realFontFamily,
      ),
      home: RepaintBoundary(
        key: const ValueKey('captureRoot'),
        child: DeclarativePage(
          definition: definition,
          data: data ?? _syntheticData(),
          onAction: onAction == null ? null : (action) => onAction(action),
          onPullRefresh: onPullRefresh,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void _expectTextSingleLineUnclipped(WidgetTester tester, String text) {
  final finder = find.text(text);
  expect(finder, findsWidgets, reason: '缺少文本 $text');
  for (final element in finder.evaluate()) {
    final widget = element.widget;
    final renderObject = element.renderObject;
    if (widget is! Text || renderObject is! RenderParagraph) continue;
    final painter = TextPainter(
      text: renderObject.text,
      textDirection: ui.TextDirection.ltr,
    )..layout();
    final metrics = painter.computeLineMetrics();
    expect(metrics.length, 1, reason: '$text 自然排版不得折行');
    if (widget.maxLines != null) {
      expect(widget.maxLines, 1, reason: '$text maxLines 应为 1');
    }
    expect(
      renderObject.size.width + 1.0,
      greaterThanOrEqualTo(metrics.first.width),
      reason:
          '$text 可用宽 ${renderObject.size.width} 不足以完整显示（需 ${metrics.first.width}）',
    );
  }
}

void main() {
  const targetDir =
      'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.67';
  const baseDir =
      'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.66';
  setUpAll(_loadRealFonts);

  test('V67/1 manifest 继承与 G-09/G-12/G-16/G-55 静态结构', () {
    final manifest = _readJson('$targetDir/manifest.json');
    final baseManifest = _readJson('$baseDir/manifest.json');
    final views = _readJson('$targetDir/views.json');
    expect(manifest['version'], '0.1.67');
    expect(manifest['hostRange'], '>=1.10.0 <2.0.0');
    expect(jsonEncode(manifest['permissions']), jsonEncode(baseManifest['permissions']));
    expect(jsonEncode(manifest['contributes']), jsonEncode(baseManifest['contributes']));
    expect(_readBytes('$targetDir/manifest.json'), isNot(_readBytes('$baseDir/manifest.json')));

    final gitV511 = Process.runSync(
      'git',
      ['show', 'v5.1.1:lib/ui/grades_page.dart'],
      stdoutEncoding: utf8,
    );
    expect(gitV511.exitCode, 0);
    final v511Text = gitV511.stdout as String;
    expect(v511Text, contains('fontSize: 36'));
    expect(v511Text, contains('grade.score != null && grade.scoreText != null'));

    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, 9);
    for (final pageId in parsed.pageIds) {
      expect(parsed.page(pageId)!.background, 'surface', reason: pageId);
      for (final node in _walk(parsed.page(pageId)!.root)) {
        if (node is V2PanelSpec) expect(node.tone, isNot('warm'));
        if (node is V2TextSpec) expect(node.color, isNot('warm'));
      }
    }

    final root = (views['pages'] as Map)['academics']['root'] as Map;
    final academicsPage = (views['pages'] as Map)['academics'] as Map;
    expect(academicsPage['pullRefreshAction'], 'refresh');
    expect((academicsPage['actions'] as Map)['refresh'], 'refreshAcademics');
    expect(
      jsonEncode(academicsPage['actionFollowUps']),
      jsonEncode({
        'setGradeSemester': ['setGradeFilters'],
        'refresh': ['setGradeFilters'],
      }),
    );
    final segWhen = (root['children'] as List)[1] as Map;
    final nonEmpty = (segWhen['children'] as List)[1] as Map;
    final heroJson = nonEmpty['children'][0] as Map;
    final heroChildren = heroJson['children'] as List;

    final topRow = heroChildren[0] as Map;
    final topChildren = topRow['children'] as List;
    expect(topChildren.length, 3);
    expect(topChildren[0]['type'], 'select');
    expect(topChildren[1]['type'], 'when');
    expect(topChildren[1]['var'], 'gradeSemesterScope');
    expect(topChildren[1]['varEquals'], '');
    expect(jsonEncode(topChildren[1]['children']), contains('"label":"累计"'));
    expect(topChildren[2]['type'], 'toggle');

    final visibleRow = (heroChildren[1]['children'] as List).single as Map;
    final leftCol = (visibleRow['children'] as List)[0] as Map;
    final gpaRow = (leftCol['children'] as List)[0] as Map;
    final gpaTexts = gpaRow['children'] as List;
    expect(gpaTexts[0]['value'], '{{statsGpaText}}');
    expect(gpaTexts[0]['fontSize'], 36);
    expect(gpaTexts[0]['maxLines'], 1);
    expect(gpaTexts[1]['value'], '/ 5.0');
    expect(gpaTexts[1]['maxLines'], 1);

    final creditWhen = heroChildren[3] as Map;
    expect(creditWhen['var'], 'hasPlan');
    final creditTap = (creditWhen['children'] as List).single as Map;
    expect(creditTap['type'], 'tap');
    expect(creditTap['action'], 'openCredit');
    final creditCol = (creditTap['children'] as List).single as Map;
    final creditRow = (creditCol['children'] as List).first as Map;
    final creditNodes = creditRow['children'] as List;
    expect(creditNodes.map((n) => n['type']).toList(),
        ['styledText', 'styledText', 'styledText', 'styledText', 'icon']);
    expect(creditNodes[1]['value'], '{{creditRatioPercent}}%');
    expect(creditNodes[3]['value'], '查看');
    expect(creditNodes[4]['name'], 'chevronRight');

    for (final node in _walk(parsed.page('academics')!.root)) {
      if (node is V2CollectionSpec && node.bind == 'gradeFilteredRows') {
        final item = node.item;
        expect(item, isA<V2PanelSpec>());
        final outerRow = (item as V2PanelSpec).children.single as V2RowSpec;
        final scoreRow = outerRow.children[1] as V2RowSpec;
        final gate = scoreRow.children[1] as V2WhenSpec;
        expect(gate.varName, 'hasNumericScoreText');
        expect(gate.varEquals, true);
      }
    }
    print('OK V67/1 静态结构（G-09/G-12/G-16/G-55）通过');
  });

  test('V67/2 flows 与 SDK 验证：G-55 后缀派生透传、学分整数百分比、setGradeFilters 0 网络', () async {
    final sdkPackage = await PluginPackage.fromDirectory(Directory(targetDir));
    expect(sdkPackage.version, '0.1.67');
    final flows = _readJson('$targetDir/flows.json');
    final transport = _NoTransport();
    final broker = _broker(transport);

    final filterFlow = DeclarativeFlow.fromDocument(flows, 'setGradeFilters');
    final result = await filterFlow.run(
      broker: broker,
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: {
        'gradeDegreeRows': [
          {
            'courseName': 'Data Structures',
            'courseType': '必修',
            'nature': '必修',
            'credit': 4,
            'score': 88,
            'scoreText': '88',
            'scoreDisplay': '88',
            'hasNumericScoreText': true,
            'gradePoint': 3.8,
            'passed': true,
            'id': '1',
          },
          {
            'courseName': 'Data Science',
            'courseType': '限选',
            'nature': '限选',
            'credit': 3,
            'score': null,
            'scoreText': '优秀',
            'scoreDisplay': '优秀',
            'hasNumericScoreText': false,
            'gradePoint': 0.0,
            'passed': true,
            'id': '2',
          },
          {
            'courseName': 'Math',
            'courseType': '必修',
            'nature': '必修',
            'credit': 5,
            'score': 95,
            'scoreText': null,
            'scoreDisplay': '95',
            'hasNumericScoreText': false,
            'gradePoint': 4.0,
            'passed': true,
            'id': '3',
          },
        ],
        'gradeQuery': 'DATA',
        'gradeOnlyFailed': false,
        'gradeType': '',
        'gradeSort': '',
      },
    );
    expect(result.outputs['gradeFilteredCount'], 2);
    final filteredRows = (result.outputs['gradeFilteredRows'] as List).cast<Map>();
    expect(filteredRows.map((r) => r['hasNumericScoreText']).toList(), [true, false]);
    expect(transport.calls, 0);

    // refreshAcademics 经 storage_read + 本地算子运行，0 prompt、0 验证码、0 网络、无 creditRatioPercent 覆盖。
    final refreshSteps =
        (flows['flows'] as Map)['refreshAcademics']['steps'] as List;
    expect(
      refreshSteps.where(
        (s) => s is Map && (s['op'] == 'request' || s['op'] == 'prompt' || s['op'] == 'captcha'),
      ),
      isEmpty,
    );
    final refreshResult = await DeclarativeFlow.fromDocument(flows, 'refreshAcademics').run(
      broker: _broker(transport),
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: const {
        'grades': [],
        'semesters': [],
        'exams': [],
        'planCourses': [],
        'calendarEvents': [],
      },
    );
    expect(refreshResult.outputs.containsKey('creditRatioPercent'), isFalse);
    expect(transport.calls, 0);

    // 快照 creditRatioPercent：37/54 -> 69，40/40 -> 100，计划总学分 0 -> 0。
    final temp = await Directory.systemTemp.createTemp('v67-snapshot-');
    final state = AppState(
      vault: Vault(directory: temp, keyStore: InMemoryKeyStore()),
    );
    addTearDown(() async {
      state.dispose();
      await temp.delete(recursive: true);
    });
    await state.init();
    await state.createVault();

    int snapshotPercent(List<PlanCourse> courses) {
      state.repository!.document.planCourses
        ..clear()
        ..addAll(courses);
      final snapshot = buildPluginDataSnapshot(state);
      final value = snapshot['creditRatioPercent'];
      expect(value, isA<int>());
      return value! as int;
    }

    expect(
      snapshotPercent(const [
        PlanCourse(courseName: '已完成课', credit: 37, planCredit: 37, status: '4'),
        PlanCourse(courseName: '未完成课', credit: 17, planCredit: 17, status: '0'),
      ]),
      69,
    );
    expect(
      snapshotPercent(const [
        PlanCourse(courseName: '已完成课A', credit: 20, planCredit: 20, status: '4'),
        PlanCourse(courseName: '已完成课B', credit: 20, planCredit: 20, status: '4'),
      ]),
      100,
    );
    expect(
      snapshotPercent(const [
        PlanCourse(courseName: '计划外课', credit: 10, status: '4', inPlan: false),
      ]),
      0,
    );
    print('OK V67/2 SDK 解析、G-55 后缀字段透传、快照百分比四舍五入与 refresh 无验证码/0 网络通过');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      testWidgets(
        '雾蓝 seed ${brightness.name} ${width.toInt()}dp：徽标/GPA 36px/百分比/chevron/分数后缀渲染与可达性',
        (tester) async {
          final views = _readJson('$targetDir/views.json');
          final captured = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            captured.add(details);
          };
          final actions = <String>[];
          try {
            await _pumpAcademics(
              tester,
              views: views,
              brightness: brightness,
              width: width,
              onAction: actions.add,
            );
          } finally {
            FlutterError.onError = prevOnError;
          }

          final scheme = ColorScheme.fromSeed(
            seedColor: _mistBlueSeed,
            brightness: brightness,
          );

          // G-09：scope 为空时显示「累计」，切到非空 scope 后隐藏。
          expect(find.text('累计'), findsOneWidget);
          final badgeRect = tester.getRect(find.text('累计'));
          final selectRect =
              tester.getRect(find.byType(DropdownButton<String>).first);
          final toggleRect = tester.getRect(find.text('隐藏成绩'));
          expect(badgeRect.left, greaterThanOrEqualTo(selectRect.right - 1));
          expect(badgeRect.right, lessThanOrEqualTo(toggleRect.left + 1));
          expect(
            (badgeRect.center.dy - toggleRect.center.dy).abs(),
            lessThan(16),
          );

          // G-12：GPA 36px、与 / 5.0 同一行且有足够宽度。
          final gpaFinder = find.text('3.85');
          final maxGpaFinder = find.text('/ 5.0');
          expect(tester.widget<Text>(gpaFinder).style?.fontSize, 36.0);
          final gpaRect = tester.getRect(gpaFinder);
          final maxGpaRect = tester.getRect(maxGpaFinder);
          expect(gpaRect.width, greaterThan(60));
          expect(
            (gpaRect.center.dy - maxGpaRect.center.dy).abs(),
            lessThan(22),
          );
          expect(maxGpaRect.left, greaterThanOrEqualTo(gpaRect.right - 1));

          // G-16：百分比整数、已修/需修、「查看」+ chevron 图标可达，整条点击触发 openCredit。
          for (final label in const [
            '3.85',
            '/ 5.0',
            '平均学分绩点',
            '必修绩点',
            '3.72',
            '加权平均分',
            '88.6',
            '学分进度',
            '69%',
            '110.5 / 160.0',
            '查看',
            '只看不及格',
          ]) {
            _expectTextSingleLineUnclipped(tester, label);
          }
          final pctRect = tester.getRect(find.text('69%'));
          final earnedRect = tester.getRect(find.text('110.5 / 160.0'));
          final viewRect = tester.getRect(find.text('查看'));
          final labelRect = tester.getRect(find.text('学分进度'));
          expect((pctRect.center.dy - labelRect.center.dy).abs(), lessThan(4));
          expect((earnedRect.center.dy - labelRect.center.dy).abs(), lessThan(4));
          expect((viewRect.center.dy - labelRect.center.dy).abs(), lessThan(4));
          expect(pctRect.left, greaterThanOrEqualTo(labelRect.right));
          expect(earnedRect.left, greaterThanOrEqualTo(pctRect.right));
          expect(viewRect.left, greaterThanOrEqualTo(earnedRect.right));
          expect(earnedRect.width + viewRect.width, greaterThan(0));

          final chevronFinder = find.byWidgetPredicate(
            (w) => w is Icon && w.icon == Icons.chevron_right_rounded,
          );
          expect(chevronFinder, findsOneWidget);
          final chevronRect = tester.getRect(chevronFinder);
          expect(chevronRect.left, greaterThanOrEqualTo(viewRect.right - 1));
          expect((chevronRect.center.dy - viewRect.center.dy).abs(), lessThan(4));

          await tester.tap(find.text('查看'));
          await tester.pump();
          expect(actions, contains('openCredit'));

          // G-04：声明 pullRefreshAction 后页面挂载 RefreshIndicator，触发下拉回调携带 'refresh'。
          final pullCalls = <String>[];
          await _pumpAcademics(
            tester,
            views: views,
            brightness: brightness,
            width: width,
            onPullRefresh: (action) async => pullCalls.add(action),
          );
          expect(
            find.byType(RefreshIndicator),
            findsOneWidget,
            reason: 'pullRefreshAction 生效应挂载 RefreshIndicator',
          );
          await tester.fling(
            find.descendant(
              of: find.byType(SingleChildScrollView).first,
              matching: find.text('平均学分绩点'),
            ),
            const Offset(0, 400),
            1000,
          );
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 500));
          expect(pullCalls, ['refresh'], reason: '下拉刷新应调用 refresh 动作');

          // G-55：只有 scoreText 与数值 score 同时存在时显示「分」。
          expect(find.text('88'), findsOneWidget);
          expect(find.text('优秀'), findsOneWidget);
          expect(find.text('95'), findsOneWidget);
          expect(find.text('分'), findsOneWidget);
          final score88Rect = tester.getRect(find.text('88'));
          final unitRect = tester.getRect(find.text('分'));
          expect(unitRect.left, greaterThanOrEqualTo(score88Rect.right - 1));
          expect((unitRect.center.dy - score88Rect.center.dy).abs(), lessThan(14));

          final overflowErrors = captured
              .map((e) => e.exceptionAsString())
              .where((s) => s.contains('overflowed'))
              .toList();
          expect(overflowErrors, isEmpty, reason: '渲染溢出: $overflowErrors');

          // scope 非空时徽标消失且无回归溢出。
          await _pumpAcademics(
            tester,
            views: views,
            brightness: brightness,
            width: width,
            data: _syntheticData(scope: '2025-1'),
          );
          expect(find.text('累计'), findsNothing);
          final scopedErrors = tester.takeException();
          expect(scopedErrors, isNull, reason: '$scopedErrors');
          expect(
            tester.widget<Text>(gpaFinder).style?.fontSize,
            36.0,
            reason: '$scheme GPA 字号仍须保持 36px',
          );

          print('OK V67/widget 雾蓝 ${brightness.name} ${width.toInt()}dp 实测通过');
        },
      );
    }
  }
}
