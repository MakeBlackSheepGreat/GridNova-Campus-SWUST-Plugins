// 0.1.107 parity 验证（数据源页 UI 缺陷：半成功留空洞 + 错误文案重复）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_107_parity.dart
//
// 只读插件制品 JSON 与宿主实现源码；行为类断言一律用真实 DeclarativePage 渲染跑，
// 0 网络、0 真实账号或成绩、0 设备、0 正式签名。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.107';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.106';

/// 0.1.106 冻结基线哈希。
const Map<String, String> _baseSha256 = {
  'manifest.json':
      '145ee5ce4dd146affd058091e35839775aa8b262d28938ced2489d15a556d8f1',
  'flows.json':
      '809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510',
  'views.json':
      '4317de5750fcd772887e69bdc2cd7d771e12c3d5927a5aa3ae82460e522beb35',
};

/// 宿主流程步数上限（`steps 须为 1..128 项数组`）。
const int _flowStepLimit = 128;

/// 三张数据源卡：源 id、卡片在 `auth/root` 里的位置、卡片标题、合成详情文案。
const List<({String key, List<int> path, String label, String detail})> _cards =
    [
      (
        key: 'jwglxt',
        path: [6],
        label: '新教务系统',
        detail: 'PARSER_TABLE_NOT_FOUND：页面中未找到目标表格',
      ),
      (
        key: 'aexp',
        path: [7],
        label: '实验教务系统',
        detail: 'FLOW_RESPONSE_INVALID：分页总数格式无效',
      ),
      (
        key: 'matrix',
        path: [8, 2],
        label: '老教务系统',
        detail: 'MATRIX_PARSE_EMPTY：矩阵教务返回空表',
      ),
    ];

/// 有提示块的状态：详情只出现在提示块里。
const List<String> _blockStates = [
  'failed',
  'offline',
  'needsLogin',
  'partial',
];

/// 没有提示块、但正文有详情行的状态。
const List<String> _detailStates = ['none', 'success'];

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _hostSource(String path) => File(path).readAsStringSync();

List<String> _stepIds(Map<String, dynamic> flows, String name) =>
    (((flows['flows'] as Map)[name] as Map)['steps'] as List)
        .cast<Map>()
        .map((step) => step['id'].toString())
        .toList();

Map<String, dynamic> _cardNode(Map<String, dynamic> views, List<int> path) {
  var node = views['pages']['auth']['root'] as Map;
  for (final index in path) {
    node = (node['children'] as List)[index] as Map;
  }
  return node.cast<String, dynamic>();
}

Map<String, dynamic> _switchRow(Map<String, dynamic> card) =>
    (card['children'] as List)
        .cast<Map>()
        .firstWhere((child) => child['type'] == 'switchRow')
        .cast<String, dynamic>();

List<Map<String, dynamic>> _codeBranches(
  Map<String, dynamic> card,
  String key,
) => [
  for (final child in (card['children'] as List).cast<Map>())
    if (child['type'] == 'when' && child['var'] == key + 'EffectiveCode')
      child.cast<String, dynamic>(),
];

/// 合成页面数据：只放三张卡需要的变量，其余模板一律解析为空串。
Map<String, Object?> _authData({required String code, required String detail}) {
  final data = <String, Object?>{};
  for (final card in _cards) {
    final key = card.key;
    final active = card.key == 'jwglxt';
    data[key + 'Enabled'] = true;
    data[key + 'StatusLabel'] = '部分成功';
    data[key + 'StatusDetail'] = card.detail;
    data[key + 'StatusTone'] = 'warning';
    data[key + 'IconTone'] = 'accent';
    data[key + 'BorderTone'] = 'card';
    data[key + 'EffectiveCode'] = active ? code : 'none';
    data[key + 'ProgressValue'] = 0.4;
    data[key + 'NeedCaptcha'] = false;
  }
  data['jwglxtStatusDetail'] = detail;
  return data;
}

Future<void> _pumpAuth(
  WidgetTester tester,
  PageDefinition page,
  Map<String, Object?> data,
) async {
  tester.view.physicalSize = const Size(400, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5D78D6)),
      ),
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 1800),
          textScaler: TextScaler.linear(1.0),
        ),
        child: Scaffold(
          body: DeclarativePage(definition: page, data: data),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _cardFinder(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(Container)).first;

/// 卡片内部最靠下的可见内容底边（文字与进度条）。
double _contentBottom(WidgetTester tester, Finder card) {
  var bottom = 0.0;
  for (final finder in [
    find.descendant(of: card, matching: find.byType(Text)),
    find.descendant(of: card, matching: find.byType(LinearProgressIndicator)),
  ]) {
    for (final element in finder.evaluate()) {
      final rect = tester.getRect(
        find.byElementPredicate((candidate) => candidate == element),
      );
      if (rect.bottom > bottom) bottom = rect.bottom;
    }
  }
  return bottom;
}

/// 卡片底部到最后一个可见内容的期望距离：卡片内距 12 + 提示块内距 + 两侧边框。
double _expectedBottomGap(String state) {
  switch (state) {
    case 'failed':
      return 12 + 10 + 2;
    case 'offline':
    case 'needsLogin':
    case 'partial':
      return 12 + 8 + 2;
    default:
      return 12 + 1;
  }
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    hostVersion: '1.38.0',
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );
  final parsed = DeclarativeViews.parse(views);
  final authPage = DeclarativeViews.parse({
    'schemaVersion': 2,
    'pages': {'auth': (views['pages'] as Map)['auth']},
  }).page('auth')!;

  group('0.1.107 结构与基线', () {
    test('V107/1 继承 0.1.106 冻结基线：页面与流程集合不变', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.106/' + entry.key,
        );
      }
      expect(
        parsed.pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(artifact.manifest.version, '0.1.107');
    });

    test('V107/2 manifest：版本 0.1.107、hostRange 不抬、features 尾部条目', () {
      expect(manifest['version'], '0.1.107');
      expect(manifest['hostRange'], '>=1.38.0 <2.0.0');
      expect(
        manifest['hostRange'],
        (_readJson(_baseDir + '/manifest.json'))['hostRange'],
      );
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('提示块'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.107'));
      expect(artifact.manifest.hostRange, '>=1.38.0 <2.0.0');
    });

    test('V107/3 全部 flow 与九个页面都能被宿主解释器解析', () {
      for (final flowId in (flows['flows'] as Map).keys) {
        expect(
          () => DeclarativeFlow.fromDocument(
            flows.cast<String, Object?>(),
            '$flowId',
          ),
          returnsNormally,
          reason: '$flowId',
        );
      }
      expect(parsed.pageIds, hasLength(9));
    });

    test('V107/4 flows 逐字节保持 0.1.106，且 refreshSources 只剩 1 步余量', () {
      expect(_sha256(_targetDir + '/flows.json'), _baseSha256['flows.json']);
      expect(
        File(_targetDir + '/flows.json').readAsBytesSync(),
        File(_baseDir + '/flows.json').readAsBytesSync(),
      );
      final ids = _stepIds(flows, 'refreshSources');
      expect(ids.length, lessThanOrEqualTo(_flowStepLimit));
      expect(
        _flowStepLimit - ids.length,
        lessThanOrEqualTo(1),
        reason: '副标题「按状态置空」若走流程要 ≥3 步，会顶穿 1..128 的上限——所以本版只能落在 views',
      );
      // 上限确实是宿主解析器的硬约束。
      final parser = _hostSource('lib/plugins/runtime/declarative_flow.dart');
      expect(parser, contains('rawSteps.length > 128'));
      expect(parser, contains('steps 须为 1..128 项数组'));
    });
  });

  group('0.1.107 卡片正文补分支', () {
    test('V107/5 三张卡删掉副标题详情、补 none/success 详情行与 partial 提示块', () {
      for (final card in _cards) {
        final node = _cardNode(views, card.path);
        expect(node['type'], 'panel', reason: card.key);
        final row = _switchRow(node);
        expect(
          row.containsKey('subtitle'),
          isFalse,
          reason: card.key + ' 副标题会与提示块同源同文案，本版直接删掉',
        );
        // 0.1.106 的副标题确实绑着同一个 detail：这是被修掉的那一处。
        expect(
          _switchRow(_cardNode(baseViews, card.path))['subtitle'],
          '{{' + card.key + 'StatusDetail}}',
          reason: card.key,
        );
        final states = [
          for (final branch in _codeBranches(node, card.key))
            branch['varEquals'],
        ];
        expect(states, [
          'none',
          'success',
          'syncing',
          'failed',
          'offline',
          'needsLogin',
          'partial',
        ], reason: card.key);
        final baseStates = [
          for (final branch in _codeBranches(
            _cardNode(baseViews, card.path),
            card.key,
          ))
            branch['varEquals'],
        ];
        expect(baseStates, ['syncing', 'failed', 'offline', 'needsLogin']);
      }
    });

    test('V107/6 none/success 详情行与 partial 提示块的形状', () {
      for (final card in _cards) {
        final node = _cardNode(views, card.path);
        for (final state in _detailStates) {
          final branch = _codeBranches(
            node,
            card.key,
          ).firstWhere((item) => item['varEquals'] == state);
          final text = ((branch['children'] as List).single as Map)
              .cast<String, dynamic>();
          expect(text['type'], 'styledText', reason: card.key + '/' + state);
          expect(
            text['value'],
            '{{' + card.key + 'StatusDetail}}',
            reason: card.key + '/' + state,
          );
          expect(text['style'], 'caption', reason: card.key + '/' + state);
          expect(text['maxLines'], 2, reason: card.key + '/' + state);
        }
        final partial = _codeBranches(
          node,
          card.key,
        ).firstWhere((item) => item['varEquals'] == 'partial');
        final block = ((partial['children'] as List).single as Map)
            .cast<String, dynamic>();
        expect(block['type'], 'panel', reason: card.key);
        expect(block['tone'], 'neutral', reason: card.key);
        expect(block['radius'], 10, reason: card.key);
        expect(block['padding'], 8, reason: card.key);
        expect(block['gap'], 2, reason: card.key);
        final texts = (block['children'] as List).cast<Map>();
        expect(texts, hasLength(2), reason: card.key);
        expect(texts[0]['value'], contains('部分数据未获取'), reason: card.key);
        expect(texts[0]['color'], 'warning', reason: card.key);
        expect(
          texts[1]['value'],
          '{{' + card.key + 'StatusDetail}}',
          reason: card.key,
        );
        expect(texts[1]['maxLines'], 3, reason: card.key);
      }
    });
  });

  group('0.1.107 真机缺陷在真实渲染里消失', () {
    testWidgets('V107/7 每个状态卡片都贴合内容，副标题下方不再有空洞', (tester) async {
      for (final state in [..._blockStates, ..._detailStates, 'syncing']) {
        final detail = _cards.first.detail;
        await _pumpAuth(
          tester,
          authPage,
          _authData(code: state, detail: detail),
        );
        final card = _cardFinder(_cards.first.label);
        final rect = tester.getRect(card);
        final content = _contentBottom(tester, card);
        // 卡片底部到最后一个可见内容 = 卡片内距 12 + 提示块内距（有块时 8/10）
        // + 两侧 1dp 边框。四条约 8dp 的空分支会再多出 32dp —— 那正是真机上那段空白。
        expect(
          rect.bottom - content,
          closeTo(_expectedBottomGap(state), 1.5),
          reason: state + '：卡片下内距之外不该再有空白',
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('V107/8 partial 状态有正文，不再是只有标题行的空卡', (tester) async {
      final detail = _cards.first.detail;
      await _pumpAuth(
        tester,
        authPage,
        _authData(code: 'partial', detail: detail),
      );
      expect(find.text('最近错误 · 部分数据未获取'), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      final card = _cardFinder(_cards.first.label);
      expect(
        tester.getSize(card).height,
        greaterThan(tester.getSize(_cardFinder(_cards.last.label)).height),
        reason: 'partial 卡应当比「无正文」的卡更高——因为它有提示块',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('V107/9 同一句详情在卡里只出现一次（七个状态全覆盖）', (tester) async {
      for (final state in [..._blockStates, ..._detailStates, 'syncing']) {
        final detail = _cards.first.detail;
        await _pumpAuth(
          tester,
          authPage,
          _authData(code: state, detail: detail),
        );
        final withinCard = find.descendant(
          of: _cardFinder(_cards.first.label),
          matching: find.text(detail),
        );
        if (state == 'syncing') {
          expect(withinCard.evaluate().length, 0, reason: '同步中只有进度条，不重复详情');
        } else {
          expect(withinCard.evaluate().length, 1, reason: state);
          expect(
            find
                .descendant(
                  of: _cardFinder(_cards.first.label),
                  matching: find.textContaining(detail.substring(0, 8)),
                )
                .evaluate()
                .length,
            1,
            reason: state + '：截断前缀也不得重复出现',
          );
        }
        // 另外两张卡（实验教务 / 老教务）同一口径。
        for (final card in _cards.skip(1)) {
          expect(
            find
                .descendant(
                  of: _cardFinder(card.label),
                  matching: find.text(card.detail),
                )
                .evaluate()
                .length,
            lessThanOrEqualTo(1),
            reason: card.key,
          );
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('V107/10 三张卡口径一致：都是「有块无副标题、无块有详情行」', (tester) async {
      await _pumpAuth(
        tester,
        authPage,
        _authData(code: 'failed', detail: _cards.first.detail),
      );
      for (final card in _cards) {
        final panel = _cardFinder(card.label);
        expect(
          find
              .descendant(of: panel, matching: find.text(card.detail))
              .evaluate()
              .length,
          1,
          reason: card.key,
        );
        expect(
          find.text(card.detail).evaluate().length,
          1,
          reason: card.key + '：整页也只该有一处',
        );
      }
      expect(tester.takeException(), isNull);
    });

    test('V107/11 宿主保护在位：空内容不画空框、不吃间隙', () {
      final page = _hostSource('lib/plugins/runtime/declarative_page.dart');
      expect(page, contains('_isBlankViewWidget'));
      expect(
        page,
        contains('if (visible.isEmpty) return const SizedBox.shrink();'),
      );
      expect(
        page,
        contains('if (content.isEmpty) return const SizedBox.shrink();'),
      );
      final hostTest = _hostSource(
        'test/declarative_v2_panel_blank_content_test.dart',
      );
      expect(hostTest, contains('未命中的 when 不占面板间隙'));
      expect(hostTest, contains('子节点全空的面板整块不渲染'));
    });
  });
}
