// 0.1.69 成绩统计卡 UI 对齐离线验证（协议 1.13.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_69_grade_ui69.dart
//
// 只读插件源码 JSON，使用合成数据与 msyh 真实比例字体，0 网络、0 设备、0 写盘。

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const Color _mistBlueSeed = Color(0xFF5D78D6);
const String _realFontFamily = 'MsyhRealUi69';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.69';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.68';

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

Iterable<Map<String, dynamic>> _walkJson(Object? node) sync* {
  if (node is Map) {
    yield node.cast<String, dynamic>();
    for (final value in node.values) {
      yield* _walkJson(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walkJson(item);
    }
  }
}

Color _heroOn(ColorScheme scheme, double alpha) => Color.alphaBlend(
      scheme.onPrimaryContainer.withValues(alpha: alpha),
      scheme.primaryContainer,
    );

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

double _effectiveScale(WidgetTester tester, Finder finder) {
  final context = finder.evaluate().single;
  return MediaQuery.textScalerOf(context).scale(1.0);
}

Map<String, Object?> _syntheticData({int requiredCredit = 12}) => {
      'gradeCount': 2,
      'gradeFilteredCount': 2,
      'statsGpaText': '3.85',
      'statsRequiredCredit': requiredCredit,
      'statsRequiredGpaText': '3.72',
      'statsWeightedText': '88.6',
      'hasPlan': true,
      'creditPlanEarnedText': '110.5',
      'creditRequiredTotalText': '160.0',
      'creditRatio': 0.69,
      'creditRatioPercent': 69,
      'gradeSemesterScope': '',
      'gradeSemesterOptions': const [
        {'value': '', 'label': '全部修读记录'},
        {'value': '2025-1', 'label': '2025-2026-1'},
      ],
      'gradeFilteredRows': const [],
      'gradeQuery': '',
      'gradeOnlyFailed': false,
      'gradeType': '全部',
      'gradeSort': '',
      'examSemesterScope': '',
      'examSemesterOptions': const [
        {'value': '', 'label': '全部学期'},
      ],
      'reviewTasks': const [],
      'orphanReviews': const [],
    };

Future<void> _pumpGrades(
  WidgetTester tester, {
  required Brightness brightness,
  required double width,
  required double textScale,
  Map<String, Object?>? data,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('academics')!;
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
        child: DeclarativePage(
          definition: definition,
          data: data ?? _syntheticData(),
        ),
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

void _expectColor(WidgetTester tester, String text, Color expected) {
  final widget = tester.widget<Text>(find.text(text));
  expect(widget.style?.color, expected, reason: '$text 颜色不对');
}

void main() {
  setUpAll(_loadRealFonts);

  test('V69/1 manifest、只读 .68 边界与统计卡静态结构', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.69');
    expect(manifest['hostRange'], '>=1.13.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    expect(jsonEncode(manifest['permissions']),
        jsonEncode(baseManifest['permissions']));
    expect(jsonEncode(manifest['contributes']),
        jsonEncode(baseManifest['contributes']));
    expect(File('$_targetDir/flows.json').readAsBytesSync(),
        File('$_baseDir/flows.json').readAsBytesSync());

    final gitCheck = Process.runSync(
      'git',
      [
        '-C',
        'third_party/swust_plugins_repo',
        'status',
        '--porcelain',
        '--',
        'plugins-v2/cn.swust.campus-v2/0.1.68',
        'catalog.json',
      ],
      stdoutEncoding: utf8,
    );
    expect(gitCheck.exitCode, 0);
    expect((gitCheck.stdout as String).trim(), isEmpty,
        reason: '0.1.68 与 catalog.json 必须保持只读未改动');

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, 9);
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    for (final id in pages.keys.where((id) => id != 'academics')) {
      expect(jsonEncode(pages[id]), jsonEncode(basePages[id]),
          reason: '$id 不应改动');
    }

    final root = parsed.page('academics')!.root;
    final heroPanels = _walk(root)
        .whereType<V2PanelSpec>()
        .where((p) => p.tone == 'hero' && p.radius == 18)
        .toList();
    expect(heroPanels.length, 1);
    final hero = heroPanels.single;
    expect(hero.gradient, isTrue);
    expect(hero.padding, 12);
    expect(hero.paddingLeft, 16);

    final tags = _walk(hero).whereType<V2TagSpec>().toList();
    expect(tags.length, 1);
    expect(tags.single.tone, 'heroSecondary');
    expect(tags.single.radius, 5);
    expect(tags.single.fontSize, 9.5);
    expect(tags.single.fontWeight, 'w400');
    expect(tags.single.backgroundAlpha, closeTo(0.08, 1e-9));

    final dividers = _walk(hero).whereType<V2DividerSpec>().toList();
    expect(dividers.length, 1);
    expect(dividers.single.orientation, 'vertical');
    expect(dividers.single.height, 32);
    expect(dividers.single.thickness, 1);
    expect(dividers.single.tone, 'hero');
    expect(dividers.single.alpha, closeTo(0.14, 1e-9));

    final texts = _walk(hero).whereType<V2TextSpec>().toList();
    String textKey(V2TextSpec t) =>
        t.value.literal ??
        t.value.template ??
        (t.value.field != null ? '{{${t.value.field}}}' : '');

    V2TextSpec one(String value) {
      final matches = texts.where((t) => textKey(t) == value).toList();
      expect(matches.length, 1, reason: '缺少唯一文本节点 $value');
      return matches.single;
    }

    expect(one('{{statsGpaText}}').fontSize, 36);
    expect(one('{{statsGpaText}}').color, 'hero');
    expect(one('/ 5.0').color, 'heroTertiary');
    expect(one('/ 5.0').fontSize, 11);
    expect(one('平均学分绩点').color, 'heroTertiary');
    expect(one('平均学分绩点').fontSize, 10.5);
    expect(one('必修绩点').color, 'heroTertiary');
    expect(one('必修绩点').fontSize, 10.5);
    expect(one('加权平均分').color, 'heroTertiary');
    expect(one('加权平均分').fontSize, 10.5);

    // 右列两行容器与指标行关闭字号缩放。
    final rightMetricRows = _walk(hero).whereType<V2RowSpec>().where((r) {
      final directLabels = r.children
          .whereType<V2TextSpec>()
          .map((t) => t.value.template ?? t.value.literal)
          .toList();
      return directLabels.contains('必修绩点') ||
          directLabels.contains('加权平均分');
    }).toList();
    expect(rightMetricRows.length, 2);
    for (final row in rightMetricRows) {
      expect(row.disableTextScaling, isTrue);
      final values = _walk(row)
          .whereType<V2TextSpec>()
          .where((t) =>
              t.value.field != null || (t.value.template?.startsWith('{{') ?? false))
          .toList();
      expect(values.single.fontSize, 14);
      expect(values.single.color, 'hero');
    }

    // 学分进度明确两行，所有文字节点单行。
    final creditTexts = [
      '学分进度',
      '{{creditRatioPercent}}%',
      '{{creditPlanEarnedText}} / {{creditRequiredTotalText}}',
      '查看学分进度',
    ];
    for (final label in creditTexts) {
      expect(one(label).maxLines, 1);
      expect(one(label).color, anyOf('hero', 'heroSecondary'));
    }

    // column 节点不得残留非法 disableTextScaling。
    for (final node in _walkJson(views)) {
      if (node['type'] == 'column') {
        expect(node.containsKey('disableTextScaling'), isFalse);
      }
    }
    print('OK V69/1 静态结构与 .68/catalog 只读边界通过');
  });

  test('V69/2 SDK 解析、builder --check 与仓库校验', () async {
    final pkg = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(pkg.pluginId, _pluginId);
    expect(pkg.version, '0.1.69');
    expect(pkg.hostRange, '>=1.13.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(
      py,
      ['third_party/swust_plugins_repo/tools/build_v2_0_1_69.py', '--check'],
      stdoutEncoding: systemEncoding,
    );
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final repoValidate = Process.runSync(
      py,
      ['third_party/swust_plugins_repo/tools/validate_repo.py'],
      stdoutEncoding: systemEncoding,
    );
    expect(repoValidate.exitCode, 0,
        reason: '${repoValidate.stdout}\n${repoValidate.stderr}');
    print('OK V69/2 SDK + builder --check + validate_repo 通过');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
          '雾蓝 ${brightness.name} ${width.toInt()}dp ${scale}x 统计卡色彩/两行/无溢出',
          (tester) async {
            final captured = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) => captured.add(details);
            try {
              await _pumpGrades(
                tester,
                brightness: brightness,
                width: width,
                textScale: scale,
              );

              final context = tester.element(find.text('3.85'));
              final scheme = Theme.of(context).colorScheme;
              final onHero = scheme.onPrimaryContainer;
              final secondary = _heroOn(scheme, 0.72);
              final tertiary = _heroOn(scheme, 0.55);

              _expectColor(tester, '3.85', onHero);
              expect(tester.widget<Text>(find.text('3.85')).style?.fontSize, 36);
              _expectColor(tester, '/ 5.0', tertiary);
              _expectColor(tester, '平均学分绩点', tertiary);
              _expectColor(tester, '必修绩点', tertiary);
              _expectColor(tester, '加权平均分', tertiary);
              _expectColor(tester, '3.72', onHero);
              _expectColor(tester, '88.6', onHero);
              expect(tester.widget<Text>(find.text('3.72')).style?.fontSize, 14);
              expect(tester.widget<Text>(find.text('88.6')).style?.fontSize, 14);

              // 对比度检查：hero 次级/三级色在 hero 底上不撞色、可读。
              expect(_contrast(secondary, scheme.primaryContainer),
                  greaterThan(3.2));
              expect(_contrast(tertiary, scheme.primaryContainer),
                  greaterThan(2.4));

              // 累计徽标：底色 alpha .08、圆角 5、9.5 w400、左对齐自然宽不被拉宽。
              final badgeText = find.text('累计');
              final badgeWidget = tester.widget<Text>(badgeText);
              expect(badgeWidget.style?.fontSize, 9.5);
              expect(badgeWidget.style?.fontWeight, FontWeight.w400);
              expect(badgeWidget.style?.color, secondary);
              final badgeBox = tester.widget<Container>(
                find
                    .ancestor(
                      of: badgeText,
                      matching: find.byType(Container),
                    )
                    .first,
              );
              final decoration = badgeBox.decoration as BoxDecoration;
              expect(
                (decoration.color ?? Colors.black).a,
                closeTo(0.08, 1e-6),
              );
              final radius = decoration.borderRadius as BorderRadius;
              expect(radius.topLeft.x, closeTo(5, 1e-9));
              final badgeRect = tester.getRect(badgeText);
              final badgeContainerRect = tester.getRect(
                find
                    .ancestor(
                      of: badgeText,
                      matching: find.byType(Container),
                    )
                    .first,
              );
              expect(badgeContainerRect.width, lessThan(50));
              final selectRect = tester.getRect(find.byType(InputDecorator).first);
              expect(badgeContainerRect.left,
                  greaterThanOrEqualTo(selectRect.right));
              expect(badgeContainerRect.left - selectRect.right, lessThan(24),
                  reason: '累计徽标应在学期选择器右侧自然左对齐，不被推到远端');
              expect(badgeRect.width, greaterThan(0));

              // 竖线分隔存在且尺寸为 1×32。
              final verticalDividers = find.byWidgetPredicate(
                (w) => w is ColoredBox && w.color.a < 1.0,
              );
              expect(verticalDividers, findsWidgets);
              final sizedBoxes = find.byWidgetPredicate((w) =>
                  w is SizedBox && w.width == 1 && w.height == 32);
              expect(sizedBoxes, findsOneWidget, reason: '应渲染 1×32 竖向分隔线');

              // 1.3x 下所有统计排版仍固定 1.0 缩放。
              for (final label in [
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
                '查看学分进度',
              ]) {
                expect(_effectiveScale(tester, find.text(label)),
                    closeTo(1.0, 1e-9),
                    reason: '$label 在 ${scale}x 下应保持 1.0 字号缩放');
                _expectNaturalSingleLine(tester, label);
              }

              // GPA 数字与 / 5.0 同一行（底部对齐接近）。
              final gpaRect = tester.getRect(find.text('3.85'));
              final maxRect = tester.getRect(find.text('/ 5.0'));
              expect((gpaRect.bottom - maxRect.bottom).abs(), lessThan(12));

              // 统计卡内容整体不得超出 hero 面板左右边界。
              final heroRect = tester.getRect(
                find
                    .ancestor(
                      of: find.text('3.85'),
                      matching: find.byType(Container),
                    )
                    .last,
              );
              for (final label in ['3.85', '/ 5.0', '3.72', '88.6', '110.5 / 160.0']) {
                final r = tester.getRect(find.text(label));
                expect(r.left, greaterThanOrEqualTo(0));
                expect(r.right, lessThanOrEqualTo(width));
              }
              expect(heroRect.width, lessThanOrEqualTo(width));

              expect(tester.takeException(), isNull);
              expect(captured, isEmpty,
                  reason: captured.map((e) => e.exceptionAsString()).join('\n'));
            } finally {
              FlutterError.onError = prevOnError;
            }
          },
        );
      }
    }
  }

  testWidgets('雾蓝 320dp requiredCredit==0 时只渲染加权平均分且无溢出', (tester) async {
    await _pumpGrades(
      tester,
      brightness: Brightness.light,
      width: 320,
      textScale: 1.3,
      data: _syntheticData(requiredCredit: 0),
    );
    expect(find.text('必修绩点'), findsNothing);
    expect(find.text('加权平均分'), findsOneWidget);
    _expectNaturalSingleLine(tester, '加权平均分');
    _expectNaturalSingleLine(tester, '88.6');
    expect(tester.takeException(), isNull);
  });
}
