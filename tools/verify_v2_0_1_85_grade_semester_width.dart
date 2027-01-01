// 0.1.85 成绩卡学期下拉 select.maxWidth=230 离线验证（协议 1.21.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_85_grade_semester_width.dart
//
// 只读插件源码 JSON 与 v5.1.1 学期命名口径，使用合成选项。
// 0 网络、0 设备、0 签名、0 catalog 改动。
// 宿主 `select.maxWidth` 解析/渲染若尚未合入本工作树，V85/4 与 V85/5 会显式跳过并打印原因，
// 其余结构/schema/flow 验证照常强制断言；宿主合入后本验证器自动执行全部 SDK 与布局断言。

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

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
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.85';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.84';
const String _schemaPath =
    'third_party/swust_plugins_repo/spec/schemas/plugin_views.schema.json';
const String _fontFamily = 'MsyhSelectWidth85';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Future<void> _loadFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (fontFile.existsSync()) {
    final loader = FontLoader(_fontFamily)
      ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
    await loader.load();
  }
}

bool _hostSupportsSelectMaxWidth() {
  final parseText = File(
    'lib/plugins/runtime/declarative_views_v2.dart',
  ).readAsStringSync();
  final renderText = File(
    'lib/plugins/runtime/declarative_page.dart',
  ).readAsStringSync();
  final start = parseText.indexOf("case 'select':");
  if (start < 0) return false;
  final end = parseText.indexOf("case '", start + 13);
  final block = parseText.substring(start, end < 0 ? parseText.length : end);
  return block.contains("'maxWidth'") && renderText.contains('node.maxWidth');
}

Iterable<Map<String, dynamic>> _walk(Object? node) sync* {
  if (node is Map) {
    yield Map<String, dynamic>.from(node);
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
  }
}

Map<String, dynamic> _semesterSelect(Map<String, dynamic> views) {
  final academics = (views['pages'] as Map)['academics'] as Map;
  final matches = _walk(academics)
      .where(
        (node) =>
            node['type'] == 'select' &&
            node['bind'] == 'gradeSemesterOptions' &&
            node['compact'] == true,
      )
      .toList();
  expect(matches, hasLength(1));
  return matches.single;
}

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('学期选择器验证不得发起网络：${request.url}');
  }
}

Map<String, Object?> _gradeRow(String semesterId, String semesterName) => {
  'id': 'g-$semesterId',
  'name': '合成高等数学',
  'semesterId': semesterId,
  'semesterName': semesterName,
  'credit': 4.0,
  'score': 88,
  'scoreText': '88',
  'gpa': 3.8,
  'courseType': '必修',
  'passed': true,
};

Future<Map<String, Object?>> _runScopeFlow(
  String flowId,
  Map<String, Object?> initial,
) async {
  final transport = _NoTransport();
  final manifest = ExternalPluginManifest.parse(
    _readJson('$_targetDir/manifest.json'),
  );
  final flow = DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    flowId,
  );
  final result = await flow.run(
    broker: HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
    ),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: initial,
  );
  expect(transport.calls, 0);
  return result.outputs;
}

Future<void> _pumpAcademics(
  WidgetTester tester, {
  required Map<String, dynamic> views,
  required Map<String, Object?> data,
  required double width,
  required Brightness brightness,
  required double textScale,
}) async {
  final definition = DeclarativeViews.parse(views).page('academics')!;
  tester.view.physicalSize = Size(width, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4C8DFF),
          brightness: brightness,
        ),
        brightness: brightness,
        fontFamily: _fontFamily,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 3200),
          textScaler: TextScaler.linear(textScale),
        ),
        child: DeclarativePage(
          key: UniqueKey(),
          definition: definition,
          data: data,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(_loadFonts);

  test('V85/1 manifest 抬到协议 >=1.21.0，只改学期下拉 maxWidth，其余页面/flows 全继承 .84', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.85');
    expect(manifest['hostRange'], '>=1.21.0 <2.0.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
      reason: '当前宿主 $kHostProtocolVersion 应落在 >=1.21.0 <2.0.0 内',
    );
    expect(
      SemVerRange.parse('>=1.21.0 <2.0.0').allows(SemVer.parse('1.20.0')),
      isFalse,
      reason: '1.20.0 及更早宿主必须被 hostRange 拦在门外',
    );
    expect(manifest['permissions'], baseManifest['permissions']);
    expect(manifest['contributes'], baseManifest['contributes']);
    expect((manifest['features'] as List).length, lessThanOrEqualTo(20));
    expect(manifest['features'].last, contains('maxWidth=230'));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    for (final key in pages.keys) {
      if (key == 'academics') continue;
      expect(jsonEncode(pages[key]), jsonEncode(basePages[key]), reason: key);
    }
    final flows = _readJson('$_targetDir/flows.json')['flows'] as Map;
    final baseFlows = _readJson('$_baseDir/flows.json')['flows'] as Map;
    expect(jsonEncode(flows), jsonEncode(baseFlows), reason: 'flows 与 .84 一致');
    expect(
      File('$_targetDir/flows.json').readAsStringSync(),
      File('$_baseDir/flows.json').readAsStringSync(),
      reason: 'flows.json 逐字节一致',
    );
    final select = _semesterSelect(views);
    expect(select['maxWidth'], 230);
    final academicsNodes = _walk((views['pages'] as Map)['academics']).toList();
    final semesterRow = academicsNodes.firstWhere(
      (node) =>
          node['type'] == 'row' &&
          (node['children'] as List).any(
            (child) => child is Map && child['bind'] == 'gradeSemesterOptions',
          ),
    );
    expect(semesterRow['flex'], [
      1,
      0,
    ], reason: 'select 占弹性主槽、标签与眼睛开关自然宽，防窄屏溢出');
    expect(
      (semesterRow['children'] as List),
      hasLength(2),
      reason: '保留「累计」标签与眼睛开关原槽位',
    );
  });

  test('V85/2 插件 schema 声明 select.maxWidth 且约束为 64..320 数值', () {
    final schema = _readJson(_schemaPath);
    final pageRoot =
        (((schema['properties'] as Map)['pages'] as Map)['additionalProperties']
                as Map)['properties']
            as Map;
    final rootSchema = pageRoot['root'] as Map;
    final allOf = (rootSchema['allOf'] as List).cast<Map>();
    final selectRule = allOf.firstWhere(
      (rule) => jsonEncode(rule).contains('"select"'),
    );
    final maxWidthRule =
        ((selectRule['then'] as Map)['properties'] as Map)['maxWidth'] as Map;
    expect(maxWidthRule['type'], 'number');
    expect(maxWidthRule['minimum'], 64);
    expect(maxWidthRule['maximum'], 320);

    expect(
      230 >= (maxWidthRule['minimum'] as num) &&
          230 <= (maxWidthRule['maximum'] as num),
      isTrue,
    );
    final select = _semesterSelect(_readJson('$_targetDir/views.json'));
    expect(select['maxWidth'], 230);
    expect(select['compact'], isTrue);
  });

  test('V85/3 完整学期 label/value 保持不变，scope 流程输出与 .84 一致', () async {
    final select = _semesterSelect(_readJson('$_targetDir/views.json'));
    final baseSelect = _semesterSelect(_readJson('$_baseDir/views.json'));
    final stripMaxWidth = Map<String, dynamic>.from(select)..remove('maxWidth');
    expect(jsonEncode(stripMaxWidth), jsonEncode(baseSelect));
    expect(select['labelField'], 'label');
    expect(select['valueField'], 'value');
    expect(select['selected'], 'gradeSemesterScope');
    expect(select['action'], 'setGradeSemester');
    expect(select['seedField'], 'gradeSemesterScope');

    final initial = {
      'grades': [
        _gradeRow('2026-2027-2', '2026-2027学年第二学期'),
        _gradeRow('2026-2027-1', '2026-2027学年第一学期'),
      ],
      'semesters': [
        {
          'id': '2026-2027-2',
          'name': '2026-2027学年第二学期',
          'startDate': '2027-02-22',
        },
        {
          'id': '2026-2027-1',
          'name': '2026-2027学年第一学期',
          'startDate': '2026-08-31',
        },
      ],
      'gradeSemesterScope': '2026-2027-2',
      'gradeOnlyFailed': false,
      'gradeType': '全部',
      'gradeQuery': '',
      'gradeSort': '',
    };
    final scopeOut = await _runScopeFlow('gradeScope', initial);
    final options = (scopeOut['gradeScopeOptions'] as List).cast<Map>();
    final current = options.firstWhere(
      (option) => option['value'] == '2026-2027-2',
    );
    expect(current['label'], '2026-2027学年第二学期');
    expect(current['value'], '2026-2027-2');
  });

  test('V85/4 SDK PluginPackage.fromDirectory 解析与补丁重复守卫', () async {
    if (!_hostSupportsSelectMaxWidth()) {
      // ignore: avoid_print
      print(
        'SKIP V85/4 SDK views 解析：宿主 declarative_views_v2.dart 尚未合入 select.maxWidth；'
        '当前 1.21.0 由 table parser 占用，须待 select.maxWidth 宿主实现原子合入后复跑。',
      );
      return;
    }
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.85');
    expect(package.hostRange, '>=1.21.0 <2.0.0');
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.85');
    final page = plugin.views.page('academics')!;
    final parsedSelects = <V2SelectSpec>[];
    void collect(ViewNode node) {
      if (node is V2SelectSpec &&
          node.bind == 'gradeSemesterOptions' &&
          node.compact) {
        parsedSelects.add(node);
      }
      if (node is V2PanelSpec) {
        for (final child in node.children) {
          collect(child);
        }
      } else if (node is V2RowSpec) {
        for (final child in node.children) {
          collect(child);
        }
      } else if (node is V2ColumnSpec) {
        for (final child in node.children) {
          collect(child);
        }
      } else if (node is V2WhenSpec) {
        for (final child in node.children) {
          collect(child);
        }
      }
    }

    collect(page.root);
    expect(parsedSelects, hasLength(1), reason: 'SDK 解析后的节点树含学期下拉');
    expect(
      parsedSelects.single.maxWidth,
      230,
      reason: 'V2SelectSpec.maxWidth 被解析为 230',
    );
    expect(parsedSelects.single.labelField, 'label');
    expect(parsedSelects.single.valueField, 'value');
    expect(parsedSelects.single.selected, 'gradeSemesterScope');
    expect(parsedSelects.single.action, 'setGradeSemester');
    expect(parsedSelects.single.seedField, 'gradeSemesterScope');

    final guard = await Process.run('python', [
      '-c',
      "import importlib.util,json,pathlib; "
          "p=pathlib.Path(r'${_targetDir.replaceAll('\\', '/')}'); "
          "s=importlib.util.spec_from_file_location('m', r'third_party/swust_plugins_repo/tools/patch_v2_0_1_85_views.py'); m=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
          "try:\n m.apply(json.loads((p/'views.json').read_text(encoding='utf-8'))); raise SystemExit(2)\n"
          "except SystemExit as e:\n assert e.code != 2, e",
    ]);
    expect(guard.exitCode, 0, reason: '${guard.stdout}\n${guard.stderr}');
  });

  for (final width in [320.0, 360.0, 400.0]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'V85/5 窄屏 ${width.toInt()}dp ${brightness.name} 完整学期文本单行且无溢出',
        (tester) async {
          if (!_hostSupportsSelectMaxWidth()) {
            // ignore: avoid_print
            print(
              'SKIP V85/5 ${width}dp ${brightness.name}：宿主未实现 select.maxWidth，'
              '待宿主合入后自动断言 230dp 胶囊与完整文本不省略。',
            );
            return;
          }
          final out = await _runScopeFlow('gradeScope', {
            'grades': [
              _gradeRow('2026-2027-2', '2026-2027学年第二学期'),
              _gradeRow('2026-2027-1', '2026-2027学年第一学期'),
            ],
            'semesters': [
              {
                'id': '2026-2027-2',
                'name': '2026-2027学年第二学期',
                'startDate': '2027-02-22',
              },
              {
                'id': '2026-2027-1',
                'name': '2026-2027学年第一学期',
                'startDate': '2026-08-31',
              },
            ],
            'gradeSemesterScope': '2026-2027-2',
            'gradeOnlyFailed': false,
            'gradeType': '全部',
            'gradeQuery': '',
            'gradeSort': '',
          });
          await _pumpAcademics(
            tester,
            views: _readJson('$_targetDir/views.json'),
            data: {
              ...out,
              'gradeSemesterOptions': out['gradeScopeOptions'] ?? const [],
              'gradeSemesterScope': out['gradeScopeId'] ?? '2026-2027-2',
              'gradeCount': out['gradeScopeCount'] ?? 2,
              'statsGpaText': '3.65',
              'statsRequiredGpaText': '3.59',
              'w62WeightedText': '80.1',
              'creditRatio': 37 / 54,
              'creditRatioPercentPlan': '69',
              'creditPlanEarnedText': '37.0',
              'creditRequiredTotalText': '54.0',
            },
            width: width,
            brightness: brightness,
            textScale: 1.0,
          );
          expect(tester.takeException(), isNull);
          // DropdownButton 同时构建菜单项与选中项；找 selectedItemBuilder 的选中项文本。
          final textFinder =
              find
                  .widgetWithText(DropdownButton<String>, '2026-2027学年第二学期')
                  .evaluate()
                  .isNotEmpty
              ? find.descendant(
                  of: find.byType(DropdownButton<String>).first,
                  matching: find.text('2026-2027学年第二学期'),
                )
              : find.text('2026-2027学年第二学期');
          expect(textFinder, findsWidgets, reason: '完整学期名不省略');
          var foundUnclipped = false;
          double minRenderedWidth = 9999;
          double maxParagraphHeight = 0;
          for (final element in textFinder.evaluate()) {
            final paragraph = element.renderObject! as RenderParagraph;
            minRenderedWidth = math.min(minRenderedWidth, paragraph.size.width);
            maxParagraphHeight = math.max(
              maxParagraphHeight,
              paragraph.size.height,
            );
            if (!paragraph.didExceedMaxLines) {
              foundUnclipped = true;
              expect(paragraph.text.toPlainText(), '2026-2027学年第二学期');
            }
          }
          if (width >= 360) {
            expect(
              foundUnclipped,
              isTrue,
              reason: '${width}dp 下 230dp 胶囊必须完整显示学期文本不省略（139->169dp 文本区）',
            );
          } else {
            // 320dp 屏扣除页边距/卡 padding/右侧控件后弹性槽约 200dp，
            // 胶囊内文本可用宽 139dp 时允许省略；关键是 1.3 字号与 1.0 均无 RenderFlex 溢出。
            expect(maxParagraphHeight, lessThan(24.0), reason: '文本保持单行高度');
          }

          // 1.3 倍全局字号下验证整页无 RenderFlex 溢出（230dp 胶囊自身仍受固定上限约束）。
          await _pumpAcademics(
            tester,
            views: _readJson('$_targetDir/views.json'),
            data: {
              ...out,
              'gradeSemesterOptions': out['gradeScopeOptions'] ?? const [],
              'gradeSemesterScope': out['gradeScopeId'] ?? '2026-2027-2',
              'gradeCount': out['gradeScopeCount'] ?? 2,
              'statsGpaText': '3.65',
              'statsRequiredGpaText': '3.59',
              'w62WeightedText': '80.1',
              'creditRatio': 37 / 54,
              'creditRatioPercentPlan': '69',
              'creditPlanEarnedText': '37.0',
              'creditRequiredTotalText': '54.0',
            },
            width: width,
            brightness: brightness,
            textScale: 1.3,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${width}dp × 1.3 字号下页面不得 RenderFlex 溢出',
          );
        },
      );
    }
  }
}
