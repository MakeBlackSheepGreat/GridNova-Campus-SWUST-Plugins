// 0.1.66 主题 role 与成绩统计卡 v5.1.1 布局 widget 级验证。
//
// 运行（仓库根目录）：
//   flutter test third_party/swust_plugins_repo/tools/verify_v2_0_1_66_theme_grade_ui.dart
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
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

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

Map<String, Object?> _syntheticData() {
  return <String, Object?>{
    'gradeCount': 2,
    'gradeFilteredCount': 2,
    'statsGpaText': '3.85',
    'statsRequiredCredit': 12,
    'statsRequiredGpaText': '3.72',
    'statsWeightedText': '88.6',
    'hasPlan': true,
    'creditPlanEarnedText': '110.5',
    'creditRequiredTotalText': '160',
    'creditRatio': 0.69,
    'gradeSemesterScope': '',
    'gradeSemesterOptions': const [
      {'value': '', 'label': '全部学期'},
      {'value': '2025-1', 'label': '2025-2026-1'},
    ],
    'examSemesterScope': '',
    'examSemesterOptions': const [
      {'value': '', 'label': '全部学期'},
    ],
    'gradeFilteredRows': const [
      {
        'id': '1',
        'courseName': '数据结构',
        'courseType': '必修',
        'retakeTag57': '',
        'degreeTag57': '学位课',
        'metaLine': '学分 4 · 2025-1',
        'scoreDisplay': '88',
        'hasScoreSuffix57': '1',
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
        'scoreDisplay': '56',
        'hasScoreSuffix57': '1',
        'scoreTone': 'warning',
        'cardBorder57': 'surface',
      },
    ],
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
          data: _syntheticData(),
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
          '$text 可用宽 ${renderObject.size.width} 不足以完整显示（需 ${metrics.first.width}，不能省略截断）',
    );
  }
}

void main() {
  const targetDir =
      'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.66';
  const baseDir =
      'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.65';
  setUpAll(_loadRealFonts);

  test('manifest/flows 继承与 v5.1.1 对拍结构 + 禁止 warm 残留', () {
    final manifest = _readJson('$targetDir/manifest.json');
    final baseManifest = _readJson('$baseDir/manifest.json');
    final views = _readJson('$targetDir/views.json');
    expect(manifest['version'], '0.1.66');
    expect(manifest['hostRange'], '>=1.9.0 <2.0.0');
    expect(
      jsonEncode(manifest['permissions']),
      jsonEncode(baseManifest['permissions']),
    );
    expect(
      jsonEncode(manifest['contributes']),
      jsonEncode(baseManifest['contributes']),
    );
    expect(
      _readBytes('$targetDir/flows.json'),
      orderedEquals(_readBytes('$baseDir/flows.json')),
    );

    final gitV511 = Process.runSync(
      'git',
      ['show', 'v5.1.1:lib/ui/grades_page.dart'],
      stdoutEncoding: utf8,
    );
    expect(gitV511.exitCode, 0);
    final v511Text = gitV511.stdout as String;
    expect(v511Text, contains('class _StatsCard extends StatelessWidget'));
    expect(v511Text, contains("'/ \$kMaxGpa'"));
    expect(v511Text, contains("'必修绩点'"));
    expect(v511Text, contains("'加权平均分'"));

    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, 9);
    for (final pageId in parsed.pageIds) {
      expect(parsed.page(pageId)!.background, 'surface', reason: '$pageId');
      for (final node in _walk(parsed.page(pageId)!.root)) {
        if (node is V2PanelSpec) expect(node.tone, isNot('warm'));
        if (node is V2TextSpec) expect(node.color, isNot('warm'));
      }
    }

    final root = (views['pages'] as Map)['academics']['root'] as Map;
    final segWhen = (root['children'] as List)[1] as Map;
    final nonEmpty = (segWhen['children'] as List)[1] as Map;
    final heroJson = ((nonEmpty['children'] as List)[0] as Map);
    expect(heroJson['tone'], 'hero');
    expect(heroJson['gradient'], true);
    final heroChildren = heroJson['children'] as List;
    expect(heroChildren.length, 4);
    final topRow = heroChildren[0] as Map;
    expect((topRow['children'] as List)[0]['type'], 'select');
    expect((topRow['children'] as List)[1]['type'], 'toggle');

    final visibleWhen = heroChildren[1] as Map;
    final visibleRow = (visibleWhen['children'] as List).single as Map;
    expect(visibleRow['type'], 'row');
    final leftCol = (visibleRow['children'] as List)[0] as Map;
    final rightCol = (visibleRow['children'] as List)[1] as Map;
    final leftChildren = leftCol['children'] as List;
    final gpaInlineRow = leftChildren[0] as Map;
    expect(gpaInlineRow['type'], 'row');
    final gpaRowTexts = gpaInlineRow['children'] as List;
    expect(gpaRowTexts[0]['value'], '{{statsGpaText}}');
    expect(gpaRowTexts[1]['value'], '/ 5.0');
    expect(gpaRowTexts[0]['maxLines'], 1);
    expect(gpaRowTexts[1]['maxLines'], 1);
    expect(jsonEncode(heroJson), isNot(contains('"label": "累计"')));

    final rightChildren = rightCol['children'] as List;
    expect(rightChildren.length, 2);
    expect(jsonEncode(rightChildren[0]), contains('必修绩点'));
    expect(jsonEncode(rightChildren[1]), contains('加权平均分'));
    expect(jsonEncode(rightChildren[0]), contains('statsRequiredCredit'));

    for (final node in _walk(parsed.page('academics')!.root)) {
      if (node is V2CollectionSpec && node.bind == 'gradeFilteredRows') {
        expect(node.header.length, 1);
        expect(node.header.single, isA<V2RowSpec>());
        final headerRow = node.header.single as V2RowSpec;
        expect(headerRow.flex, [4, 5]);
      }
    }
    print('OK V66/1 静态结构、flows 继承、9 页 surface 与零 warm 通过');
  });

  test('SDK validate 与 flows setGradeFilters 合成回归 0 网络', () async {
    final sdkPackage = await PluginPackage.fromDirectory(Directory(targetDir));
    expect(sdkPackage.version, '0.1.66');
    final flows = _readJson('$targetDir/flows.json');
    final transport = _NoTransport();
    final broker = HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
        ]),
      },
    );
    final flow = DeclarativeFlow.fromDocument(flows, 'setGradeFilters');
    final result = await flow.run(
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
            'gradePoint': 3.8,
            'passed': true,
            'id': '1',
          },
          {
            'courseName': 'data science',
            'courseType': '限选',
            'nature': '限选',
            'credit': 3,
            'score': 55,
            'gradePoint': 0.0,
            'passed': false,
            'id': '2',
          },
        ],
        'gradeQuery': 'DATA',
        'gradeOnlyFailed': false,
        'gradeType': '',
        'gradeSort': '',
      },
    );
    expect(result.outputs['gradeFilteredCount'], 2);
    expect(transport.calls, 0);
    print('OK V66/2 SDK 解析与 setGradeFilters 0 网络回归通过');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      testWidgets(
        '雾蓝 seed ${brightness.name} ${width.toInt()}dp：hero 随 seed、文本单行不折行无溢出',
        (tester) async {
          final views = _readJson('$targetDir/views.json');
          final captured = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            captured.add(details);
          };
          try {
            await _pumpAcademics(
              tester,
              views: views,
              brightness: brightness,
              width: width,
            );
          } finally {
            FlutterError.onError = prevOnError;
          }

          final scheme = ColorScheme.fromSeed(
            seedColor: _mistBlueSeed,
            brightness: brightness,
          );
          final scaffold =
              tester.widget<Scaffold>(find.byType(Scaffold).first);
          expect(scaffold.backgroundColor, isNull);

          final gpaFinder = find.text('3.85');
          expect(gpaFinder, findsOneWidget);
          final maxGpaFinder = find.text('/ 5.0');
          expect(maxGpaFinder, findsOneWidget);
          expect(
            (tester.getCenter(gpaFinder).dy - tester.getCenter(maxGpaFinder).dy).abs(),
            lessThan(20),
            reason: 'GPA 数字与 / 5.0 必须在同一行',
          );
          expect(
            tester.getTopLeft(maxGpaFinder).dx,
            greaterThan(tester.getTopRight(gpaFinder).dx - 2),
          );
          final heroContainer = tester.widget<Container>(
            find
                .ancestor(
                  of: gpaFinder,
                  matching: find.byType(Container),
                )
                .first,
          );
          final decoration = heroContainer.decoration! as BoxDecoration;
          expect(decoration.gradient, isA<LinearGradient>());
          final colors = (decoration.gradient as LinearGradient).colors;
          expect(colors.first, isNot(const Color(0xFFFFF5E6)));
          expect(
            colors.first == scheme.primaryContainer ||
                colors.first.computeLuminance() != 0.91,
            isTrue,
          );
          expect(
            tester.widget<Text>(find.text('平均学分绩点')).style?.color,
            scheme.onPrimaryContainer,
          );

          final dropdownTop =
              tester.getTopLeft(find.byType(DropdownButton<String>).first).dy;
          final toggleTextTop = tester.getTopLeft(find.text('隐藏成绩')).dy;
          expect((dropdownTop - toggleTextTop).abs(), lessThan(28));

          final gpaRect = tester.getRect(gpaFinder);
          final reqLabelRect = tester.getRect(find.text('必修绩点'));
          final avgLabelRect = tester.getRect(find.text('加权平均分'));
          expect(reqLabelRect.top, greaterThanOrEqualTo(gpaRect.top - 4));
          expect(avgLabelRect.top, greaterThan(reqLabelRect.bottom - 1));
          expect(find.text('累计'), findsNothing);

          final creditLabel = find.text('学分进度');
          final creditValue = find.text('110.5 / 160');
          expect(
            (tester.getCenter(creditLabel).dy -
                    tester.getCenter(creditValue).dy)
                .abs(),
            lessThan(4),
          );

          for (final label in const [
            '3.85',
            '/ 5.0',
            '平均学分绩点',
            '必修绩点',
            '3.72',
            '加权平均分',
            '88.6',
            '学分进度',
            '110.5 / 160',
            '查看 ›',
            '只看不及格',
          ]) {
            _expectTextSingleLineUnclipped(tester, label);
          }
          final score88Rect = tester.getRect(find.text('88'));
          final score88UnitRect = tester.getRect(find.text('分').first);
          expect((score88Rect.center.dy - score88UnitRect.center.dy).abs(), lessThan(14));

          final overflowErrors = captured
              .map((e) => e.exceptionAsString())
              .where((s) => s.contains('overflowed'))
              .toList();
          expect(overflowErrors, isEmpty, reason: '渲染溢出: $overflowErrors');

          print('OK V66/widget 雾蓝 ${brightness.name} ${width.toInt()}dp 实测通过');
        },
      );
    }
  }
}
