// 0.1.74 成绩卡层级与紧凑筛选行离线验证（协议 1.15.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_74_grade_ui.dart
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
import 'package:gridnova_campus/ui/theme.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.74';
const String _base73Dir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.73';
const String _realFontFamily = 'MsyhRealUi74';
const Color _mistBlueSeed = Color(0xFF5D78D6);

const Map<String, String> _readOnlyHashes = {
  'plugins-v2/cn.swust.campus-v2/0.1.73/manifest.json':
      '035fdda8111edb3f7e7e958224ffd279fa2fa34349f694713b08047b7cfc1b84',
  'plugins-v2/cn.swust.campus-v2/0.1.73/flows.json':
      '0e403b24d68ed063ad865cb43219ded9f0d77614b497e8a4ddd97f1518fed812',
  'plugins-v2/cn.swust.campus-v2/0.1.73/views.json':
      '3a7ab850bbaa7d7e8489eb70e761c30ab13c7a7f6aa77d6806b8a3254a3c1e30',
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

/// 与 5.1.1 对拍向量同形：5 门必修（含 1 门不及格）+ 限选/体育/任选 + 1 门文字成绩。
List<Map<String, Object?>> _grades() => [
  {
    'id': 'g1',
    'courseName': '高等数学（一）',
    'courseCode': 'MATH101',
    'semesterId': '2025-2026-2',
    'credit': 5.0,
    'score': 92.0,
    'gradePoint': 4.2,
    'courseType': '必修',
    'nature': '必修',
    'passed': true,
  },
  {
    'id': 'g2',
    'courseName': '大学英语（一）',
    'courseCode': 'ENG101',
    'semesterId': '2025-2026-2',
    'credit': 3.0,
    'score': 85.0,
    'gradePoint': 3.5,
    'courseType': '必修',
    'nature': '必修',
    'passed': true,
  },
  {
    'id': 'g3',
    'courseName': '程序设计基础',
    'courseCode': 'CS101',
    'semesterId': '2025-2026-2',
    'credit': 3.5,
    'score': 78.0,
    'gradePoint': 2.8,
    'courseType': '必修',
    'nature': '必修',
    'passed': true,
  },
  {
    'id': 'g4',
    'courseName': '大学物理',
    'courseCode': 'PHY101',
    'semesterId': '2025-2026-2',
    'credit': 4.0,
    'score': 56.0,
    'gradePoint': null,
    'courseType': '必修',
    'nature': '必修',
    'passed': false,
  },
  {
    'id': 'g5',
    'courseName': '专业导论',
    'courseCode': 'CS110',
    'semesterId': '2026-2027-1',
    'credit': 2.0,
    'score': 88.0,
    'gradePoint': 3.8,
    'courseType': '限选',
    'nature': '限选',
    'passed': true,
  },
  {
    'id': 'g6',
    'courseName': '体育（一）',
    'courseCode': 'PE101',
    'semesterId': '2026-2027-1',
    'credit': 1.0,
    'score': 81.0,
    'gradePoint': 3.1,
    'courseType': '体育',
    'nature': '必修',
    'passed': true,
  },
  {
    'id': 'g7',
    'courseName': '军事理论',
    'courseCode': 'MIL101',
    'semesterId': '2026-2027-1',
    'credit': 2.0,
    'score': null,
    'gradePoint': null,
    'scoreText': '优秀',
    'courseType': '必修',
    'nature': '必修',
    'passed': true,
  },
  {
    'id': 'g8',
    'courseName': '创新创业实践',
    'courseCode': 'GEN201',
    'semesterId': '2026-2027-1',
    'credit': 1.0,
    'score': 76.0,
    'gradePoint': 2.6,
    'courseType': '任选',
    'nature': '任选',
    'passed': true,
  },
];

List<Map<String, Object?>> _gradeRows() => [
  for (final grade in _grades())
    {
      ...grade,
      'scoreDisplay': grade['score'] == null
          ? (grade['scoreText'] ?? '')
          : '${grade['score']}',
      'scoreTone': grade['passed'] == true ? 'onSurface' : 'danger',
      'metaLine': '${grade['credit']} 学分',
      'hasNumericScoreText': grade['score'] != null,
    },
];

Map<String, Object?> _pageData({String semesterScope = ''}) => {
  'gradesSegment': 0,
  'gradeCount': 8,
  'hideGrades': false,
  'gradeSemesterScope': semesterScope,
  'gradeSemesterOptions': [
    {'value': '', 'label': '全部修读记录'},
    {'value': '2026-2027-1', 'label': '2026-2027学年第一学期'},
  ],
  'statsGpaText': '3.65',
  'statsRequiredCredit': 12.0,
  'statsRequiredGpaText': '3.59',
  'statsWeightedText': '80.1',
  'hasPlan': true,
  'creditRatio': 0.69,
  'creditRatioPercent': 69,
  'creditPlanEarnedText': '37.0',
  'creditRequiredTotalText': '54.0',
  'gradeFilteredRows': _gradeRows(),
  'gradeFilteredCount': 8,
  'gradeQuery': '',
  'gradeType': '全部',
  'gradeOnlyFailed': false,
  'gradeSort': '',
  'anBucket90': 1,
  'anBucket80': 3,
  'anBucket70': 2,
  'anBucket60': 0,
  'anBucketFail': 1,
  'anNonNumeric': 1,
  'anTrend': const <Map<String, Object?>>[],
  'gradeRecentGpaLine': '',
  'gradeRecentWeightedLine': '',
  'gradeExplanations': const <Map<String, Object?>>[],
  'hasAnyExam': false,
};

Md3Scheme _md3(Brightness brightness) =>
    Md3Scheme.fromSeed(_mistBlueSeed, dark: brightness == Brightness.dark);

ThemeData _theme(Brightness brightness) {
  final md3 = _md3(brightness);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: _mistBlueSeed,
        brightness: brightness,
      ).copyWith(
        primary: md3.primary,
        onPrimary: md3.onPrimary,
        primaryContainer: md3.primaryContainer,
        onPrimaryContainer: md3.onPrimaryContainer,
        surface: md3.surface,
        onSurface: md3.onSurface,
        outline: md3.outline,
        onSurfaceVariant: md3.onSurfaceVariant,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: _realFontFamily,
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required Map<String, Object?> data,
  required Brightness brightness,
  required double width,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('academics')!;
  tester.view.physicalSize = Size(width, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(brightness),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: DeclarativePage(definition: definition, data: data),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void _expectSingleLine(
  WidgetTester tester,
  String text, {
  bool requireFullWidth = true,
}) {
  final finder = find.text(text);
  expect(finder, findsWidgets, reason: '缺少文本 $text');
  final paragraph = tester.renderObject<RenderParagraph>(finder.first);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: ui.TextDirection.ltr,
    textScaler: paragraph.textScaler,
  )..layout();
  final lines = painter.computeLineMetrics();
  expect(lines.length, 1, reason: '$text 不得折行（实际 ${lines.length} 行）');
  if (!requireFullWidth) return;
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$text 不得被省略截断');
  expect(
    paragraph.size.width + 1.0,
    greaterThanOrEqualTo(lines.first.width),
    reason: '$text 可用宽 ${paragraph.size.width} 小于自然宽 ${lines.first.width}',
  );
}

Map<String, dynamic> _views() => _readJson('$_targetDir/views.json');

Map<String, dynamic> _page(String pageId) =>
    ((_views()['pages'] as Map)[pageId] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _heroPanels() {
  final found = <Map<String, dynamic>>[];
  void walk(Object? node) {
    if (node is Map) {
      if (node['type'] == 'panel' &&
          node['tone'] == 'hero' &&
          node['gradient'] == true &&
          jsonEncode(node).contains('gradeSemesterScope')) {
        found.add(node.cast<String, dynamic>());
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final value in node) {
        walk(value);
      }
    }
  }

  walk(_page('academics'));
  return found;
}

List<Map<String, dynamic>> _gradeCollections() {
  final found = <Map<String, dynamic>>[];
  void walk(Object? node) {
    if (node is Map) {
      if (node['type'] == 'collection' && node['bind'] == 'gradeFilteredRows') {
        found.add(node.cast<String, dynamic>());
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final value in node) {
        walk(value);
      }
    }
  }

  walk(_page('academics'));
  return found;
}

void main() {
  setUpAll(_loadRealFonts);

  test('V74/0 manifest、协议 1.16.0 与 .73 只读继承', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.74');
    expect(manifest['hostRange'], '>=1.16.0 <2.0.0');
    expect((manifest['description'] as String).length, lessThanOrEqualTo(200));
    final features = (manifest['features'] as List).cast<String>();
    expect(features.length, lessThanOrEqualTo(20));
    expect(features.last, contains('成绩卡'));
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
    final flows73 = (_readJson('$_base73Dir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    expect(jsonEncode(flows), jsonEncode(flows73), reason: '成绩卡切片不改流程');

    final pages = (_views()['pages'] as Map).cast<String, dynamic>();
    final pages73 =
        (_readJson('$_base73Dir/views.json')['pages'] as Map)
            .cast<String, dynamic>();
    expect(DeclarativeViews.parse(_views()).pageIds.length, 9);
    for (final id in pages73.keys) {
      if (id == 'academics') continue;
      expect(
        jsonEncode(pages[id]),
        jsonEncode(pages73[id]),
        reason: '$id 不应改动',
      );
    }
  });

  test('V74/1 统计卡：学期与眼睛同排、主次指标比例、紧凑学分条', () {
    final hero = _heroPanels();
    expect(hero.length, 1, reason: '成绩统计卡应唯一');
    final children = (hero.single['children'] as List).cast<Map>();

    final headRow = children[0];
    expect(headRow['type'], 'row');
    expect(headRow['flex'], [1, 0], reason: '学期吃剩余宽度，累计/眼睛取自然宽');
    final headChildren = (headRow['children'] as List).cast<Map>();
    final select = headChildren[0];
    expect(select['type'], 'select');
    expect(select['selected'], 'gradeSemesterScope');
    expect(select['label'], isNull, reason: '学期下拉不得带浮动标签');
    final side = headChildren[1];
    expect(side['type'], 'row');
    expect(side['flex'], [0, 0]);
    final sideChildren = (side['children'] as List).cast<Map>();
    expect(sideChildren[0]['var'], 'gradeSemesterScope');
    expect(sideChildren[0]['children'].toString(), contains('累计'));
    final toggle = sideChildren[1];
    expect(toggle['id'], 'hideGrades');
    expect(toggle['iconOnly'], isTrue, reason: '隐藏成绩用图标按钮，避免文字占宽');

    final metric = (children[1]['children'] as List).first as Map;
    expect(metric['flex'], [6, 1, 5]);
    final metricChildren = (metric['children'] as List).cast<Map>();
    expect(metricChildren[0]['type'], 'column');
    expect(metricChildren[1]['type'], 'divider');
    expect(metricChildren[1]['height'], 32);
    final gpaRow = (metricChildren[0]['children'] as List).first as Map;
    final gpaText = (gpaRow['children'] as List).first as Map;
    expect(gpaText['value'], '{{statsGpaText}}');
    expect(gpaText['fontSize'], 36);
    final rightChildren = (metricChildren[2]['children'] as List).cast<Map>();
    expect(rightChildren[0]['var'], 'statsRequiredCredit');
    expect(rightChildren[0]['children'].toString(), contains('必修绩点'));
    expect(rightChildren[1]['children'].toString(), contains('加权平均分'));
    final secondary = rightChildren[1];
    expect(
      secondary['flex'],
      [0, 1],
      reason: '标签取自然宽，数值吃剩余宽度，避免「加权平均分」被截断',
    );

    final heroJson = jsonEncode(hero.single);
    expect(heroJson.contains('{{creditRatioPercent}}%'), isTrue);
    expect(
      heroJson.contains('{{creditPlanEarnedText}} / {{creditRequiredTotalText}}'),
      isTrue,
    );
    expect(heroJson.contains('"查看"'), isTrue);
    expect(heroJson.contains('"查看学分进度"'), isFalse, reason: '查看入口压回同一行');
    expect(heroJson.contains('"flex":[5,5]'), isTrue);
    expect(heroJson.contains('"flex":[0,0,0]'), isTrue);
    expect(heroJson.contains('"warm"'), isFalse, reason: '统计卡不得使用固定暖色');
  });

  test('V74/2 三个筛选分片都是单行紧凑排布', () {
    final collections = _gradeCollections();
    expect(collections.length, 3);
    for (final collection in collections) {
      final header = (collection['header'] as List).cast<Map>();
      expect(header.length, 1);
      final padding = header.first;
      expect(padding['type'], 'padding');
      expect(padding['top'], 10, reason: '浮动标签与上方排序 chip 需要间距');
      final row = (padding['children'] as List).first as Map;
      expect(row['type'], 'row');
      expect(row['flex'], [1, 0]);
      final children = (row['children'] as List).cast<Map>();
      expect(children.length, 2);
      expect(children[0]['type'], 'select');
      expect(children[0]['label'], '课程类型');
      expect(children[1]['type'], 'toggle');
      expect(children[1]['label'], '只看不及格');
    }
  });

  test('V74/3 试算弹窗仍以学期范围成绩为输入', () {
    final json = jsonEncode(_page('academics'));
    expect(json.contains('"action":"trialGpa"'), isTrue);
    expect(json.contains('"seed":{"grades":"gradesInScope"}'), isTrue);
    expect(json.contains('请输入有效数字'), isTrue);
    expect(json.contains('请检查目标绩点、课程学分和预计分数范围'), isTrue);
  });

  testWidgets('V74/4 320/360dp × light/dark 不折行、不溢出、层级正确', (tester) async {
    for (final width in [320.0, 360.0]) {
      for (final brightness in Brightness.values) {
        await _pumpPage(
          tester,
          data: _pageData(),
          brightness: brightness,
          width: width,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '$width/$brightness 渲染异常',
        );
        _expectSingleLine(tester, '全部修读记录');
        _expectSingleLine(tester, '平均学分绩点');
        _expectSingleLine(tester, '必修绩点');
        _expectSingleLine(tester, '加权平均分');
        _expectSingleLine(tester, '只看不及格');
        _expectSingleLine(tester, '37.0 / 54.0');
        _expectSingleLine(tester, '查看');

        final gpa = tester.getTopLeft(find.text('3.65').first);
        final full = tester.getTopLeft(find.text('/ 5.0').first);
        final required = tester.getTopLeft(find.text('必修绩点').first);
        final weighted = tester.getTopLeft(find.text('加权平均分').first);
        expect(gpa.dx, lessThan(full.dx), reason: '主指标与满绩后缀同行左起');
        expect(full.dx, lessThan(required.dx), reason: '竖线右侧才是次指标');
        expect(required.dy, lessThan(weighted.dy), reason: '右列必修绩点在上');

        final credit = tester.getTopLeft(find.text('学分进度').first);
        final amount = tester.getTopLeft(find.text('37.0 / 54.0').first);
        final link = tester.getTopLeft(find.text('查看').first);
        expect(credit.dx, lessThan(amount.dx));
        expect((amount.dy - link.dy).abs(), lessThan(6), reason: '学分量与查看同一行');
        final bar = tester.getTopLeft(
          find.byType(LinearProgressIndicator).first,
        );
        expect(bar.dy, greaterThan(amount.dy), reason: '进度条压在紧凑条下方');

        final eye = tester.getCenter(find.byTooltip('隐藏成绩'));
        final selectBox = tester.getRect(find.text('全部修读记录').first);
        expect(eye.dy, closeTo(selectBox.center.dy, 18), reason: '眼睛与学期同一排');
      }
    }
  });

  testWidgets('V74/5 长学期名与 1.3 倍字号仍为单行', (tester) async {
    for (final brightness in Brightness.values) {
      await _pumpPage(
        tester,
        data: _pageData(semesterScope: '2026-2027-1'),
        brightness: brightness,
        width: 360,
      );
      expect(tester.takeException(), isNull);
      _expectSingleLine(tester, '2026-2027学年第一学期');

      await _pumpPage(
        tester,
        data: _pageData(semesterScope: '2026-2027-1'),
        brightness: brightness,
        width: 320,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      _expectSingleLine(tester, '2026-2027学年第一学期', requireFullWidth: false);
      _expectSingleLine(tester, '只看不及格', requireFullWidth: false);
      _expectSingleLine(tester, '必修绩点', requireFullWidth: false);
      final gpa = tester.widget<Text>(find.text('3.65').first);
      expect(gpa.style?.fontSize, 36, reason: '主指标关闭全局字号缩放');
    }
  });

  testWidgets('V74/6 统计卡取雾蓝主题容器色，主指标用 onPrimaryContainer', (tester) async {
    await _pumpPage(
      tester,
      data: _pageData(),
      brightness: Brightness.light,
      width: 360,
    );
    final md3 = _md3(Brightness.light);
    final hero = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere((item) {
          final decoration = item.decoration;
          if (decoration is! BoxDecoration) return false;
          final gradient = decoration.gradient;
          return gradient is LinearGradient &&
              gradient.colors.isNotEmpty &&
              gradient.colors.first == md3.primaryContainer;
        });
    final fill =
        ((hero.decoration as BoxDecoration).gradient as LinearGradient)
            .colors
            .first;
    expect(HSLColor.fromColor(fill).hue, closeTo(226.6, 12));
    expect(
      fill,
      isNot(const Color(0xFFFFF5E6)),
      reason: '不得回退到旧版固定暖米色',
    );
    expect(
      tester.widget<Text>(find.text('3.65').first).style?.color,
      md3.onPrimaryContainer,
    );
  });

  test('V74/7 筛选联动：不及格/关键词/类型重算数量、分布与口径', () async {
    Future<FlowResult> run(Map<String, Object?> vars) =>
        _flow('setGradeFilters').run(
          broker: _broker(),
          pluginId: _pluginId,
          prompts: (_) async => const <String, String>{},
          initialVars: {
            'gradeDegreeRows': _grades(),
            'gradeOnlyFailed': false,
            'gradeType': '全部',
            'gradeQuery': '',
            'gradeSort': '',
            ...vars,
          },
        );

    final failed = await run({'gradeOnlyFailed': true});
    expect(failed.outputs['gradeFilteredCount'], 1);
    final failedRows = failed.outputs['gradeFilteredRows'] as List;
    expect(failedRows.length, 1);
    expect((failedRows.single as Map)['courseName'], '大学物理');
    expect(failed.outputs['anBucketFail'], 1);
    expect(failed.outputs['anBucket90'], 0);
    expect(failed.outputs['anNonNumeric'], 0);
    final failedWhy = failed.outputs['gradeExplanations'] as List;
    expect(failedWhy.length, 1);
    expect(
      (failedWhy.single as Map)['explanation'].toString(),
      contains('低于 60'),
    );

    final all = await run({});
    expect(all.outputs['gradeFilteredCount'], 8);
    expect(all.outputs['anBucket90'], 1);
    expect(all.outputs['anBucket80'], 3);
    expect(all.outputs['anBucket70'], 2);
    expect(all.outputs['anBucketFail'], 1);
    expect(all.outputs['anNonNumeric'], 1);
    expect((all.outputs['gradeExplanations'] as List).length, 5);

    final keyword = await run({'gradeQuery': '大学'});
    expect(keyword.outputs['gradeFilteredCount'], 2);
    expect(keyword.outputs['anBucketFail'], 1);
    expect(keyword.outputs['anBucket80'], 1);

    final required = await run({'gradeType': '必修'});
    expect(required.outputs['gradeFilteredCount'], 6);
    final names = [
      for (final row in required.outputs['gradeFilteredRows'] as List)
        (row as Map)['courseName'],
    ];
    expect(names, contains('高等数学（一）'));
    expect(names, contains('体育（一）'));
    expect(names, isNot(contains('专业导论')));
  });

  test('V74/8 绩点试算 3.50/3/85 保持五分制口径', () async {
    final result = await _flow('gradeInsights').run(
      broker: _broker(),
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: {
        'grades': [
          {
            'courseName': '线性代数',
            'credit': 3.0,
            'score': 85.0,
            'gradePoint': 3.5,
            'passed': true,
          },
        ],
        'targetGpa': '3.50',
        'projectedCredits': '3',
        'projectedScore': '85',
      },
    );
    expect(result.outputs['insightsProjectedLine'], '试算后绩点 3.50');
    expect(result.outputs['insightsReachableText'], '可达');
    expect(
      result.outputs['insightsReachLine'],
      '达到目标约需 85.0 分（按当前1门有效成绩计算）',
    );
  });
}
