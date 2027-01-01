// 0.1.90 成绩顶部卡片对齐验证（协议 1.24.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_90_grade_ui90.dart
//
// 只用合成成绩/学分数据，0 网络、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.90';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.89';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Iterable<Map<String, dynamic>> _walk(Object? node) sync* {
  if (node is Map) {
    yield node.cast<String, dynamic>();
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
  }
}

Future<void> _loadFont() async {
  final font = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!font.existsSync()) return;
  await (FontLoader('MsyhV90')
        ..addFont(Future.value(ByteData.view(font.readAsBytesSync().buffer))))
      .load();
}

void main() {
  setUpAll(_loadFont);
  test('V90/1 manifest 链头、hostRange 与 .89 继承关系正确', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.90');
    expect(manifest['hostRange'], '>=1.24.0 <2.0.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
    );
    expect(manifest['permissions'], baseManifest['permissions']);
    expect(manifest['contributes'], baseManifest['contributes']);
    expect(
      File('$_targetDir/flows.json').readAsStringSync(),
      File('$_baseDir/flows.json').readAsStringSync(),
    );

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    for (final page in (views['pages'] as Map).keys) {
      if (page == 'academics') continue;
      expect(views['pages'][page], baseViews['pages'][page], reason: page);
    }
  });

  test('V90/2 统计卡为左 36 主指标 + 竖线 + 右列双指标，学期 maxWidth=400', () {
    final views = _readJson('$_targetDir/views.json');
    final academics = (views['pages'] as Map)['academics'] as Map;
    final nodes = _walk(academics).toList();
    final select = nodes.singleWhere(
      (n) => n['type'] == 'select' && n['bind'] == 'gradeSemesterOptions',
    );
    expect(select['maxWidth'], 400);
    expect(select['action'], 'setGradeSemester');
    expect(select['seedField'], 'gradeSemesterScope');

    final metricRows = nodes.where((n) {
      if (n['type'] != 'row' || n['alignment'] != 'end') return false;
      final types = (n['children'] as List)
          .whereType<Map>()
          .map((child) => child['type'])
          .toList();
      return types.join(',') == 'column,divider,column';
    }).toList();
    expect(metricRows, hasLength(1));
    final values = nodes.map((n) => n['value']).whereType<String>().toList();
    expect(
      values,
      containsAll(['{{statsGpaText}}', '/ 5.0', '平均学分绩点', '必修绩点', '加权平均分']),
    );
  });

  test('SDK PluginPackage 解析与 toExternalPlugin 通过', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.90');
    expect(plugin.manifest.hostRange, '>=1.24.0 <2.0.0');
  });

  for (final width in [320.0, 360.0, 400.0]) {
    testWidgets('V90 widget ${width.toInt()}dp 渲染无溢出', (tester) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF4C8DFF));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: scheme, fontFamily: 'MsyhV90'),
          home: DeclarativePage(
            definition: DeclarativeViews.parse(
              _readJson('$_targetDir/views.json'),
            ).page('academics')!,
            data: const {
              'gradeCount': 8,
              'hasPlan': true,
              'gradeSemesterScope': '',
              'gradeSemesterOptions': [
                {'value': '', 'label': '全部修读记录'},
                {'value': '2026-2027-1', 'label': '2026-2027学年第一学期'},
              ],
              'statsGpaText': '3.65',
              'statsRequiredGpaText': '3.59',
              'statsRequiredCredit': 9,
              'w62WeightedText': '80.1',
              'creditRatio': 37 / 54,
              'creditRatioPercentPlan': '69',
              'creditPlanEarnedText': '37.0',
              'creditRequiredTotalText': '54.0',
              'gradeFilteredCount': 0,
              'gradeDetailCountText': '0 门',
              'gradeFilteredRows': <Object?>[],
              'anBucket90': 0,
              'anBucket80': 0,
              'anBucket70': 0,
              'anBucket60': 0,
              'anBucketFail': 0,
              'anNonNumeric': 0,
              'anTrend': <Object?>[],
              'gradeExplanations': <Object?>[],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('平均学分绩点'), findsOneWidget);
      expect(find.text('必修绩点'), findsOneWidget);
      expect(find.text('加权平均分'), findsOneWidget);
    });
  }
}
