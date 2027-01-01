// 0.1.86 校历 L-13 节假日「休」角标与 10px 等高占位离线验证（协议 1.22.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_86_calendar_mark_labels.dart
//
// 只读插件源码 JSON，使用合成学期/节假日/日程与纯本地 DeclarativeFlow.runFlow。
// 0 网络、0 设备、0 正式签名、0 catalog 改动；保留 .85 学期下拉 maxWidth=230 与 .84 日程副行断言。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.86';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.85';
const String _schemaPath =
    'third_party/swust_plugins_repo/spec/schemas/plugin_views.schema.json';
const String _fontFamily = 'MsyhCalendar86';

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

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('校历验证不得发起网络：${request.url}');
  }
}

Future<Map<String, Object?>> _runFlow(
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

Future<void> _pumpCalendar(
  WidgetTester tester, {
  required Map<String, Object?> data,
  required Brightness brightness,
  required double width,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('calendar')!;
  tester.view.physicalSize = Size(width, 3200);
  tester.view.devicePixelRatio = 1;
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
      home: DeclarativePage(
        key: UniqueKey(),
        definition: definition,
        data: data,
      ),
    ),
  );
  await tester.pump();
}

const List<String> _expectedHolidayDates = [
  '2026-09-15',
  '2026-10-01',
  '2026-10-02',
  '2026-10-03',
  '2026-10-04',
  '2026-10-05',
  '2026-10-06',
  '2026-10-07',
  '2027-01-01',
  '2027-04-03',
  '2027-04-04',
  '2027-04-05',
  '2027-05-01',
  '2027-05-02',
  '2027-05-03',
  '2027-05-04',
  '2027-05-05',
  '2027-06-09',
  '2027-09-15',
  '2027-10-01',
  '2027-10-02',
  '2027-10-03',
  '2027-10-04',
  '2027-10-05',
  '2027-10-06',
  '2027-10-07',
  '2028-01-01',
];

void main() {
  setUpAll(_loadFonts);

  test('V86/1 manifest hostRange >=1.22.0 与 SDK 解析门禁、累计分支标记齐全', () async {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.86');
    expect(manifest['hostRange'], '>=1.22.0 <2.0.0');
    expect(kHostProtocolVersion, '1.22.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse('1.21.0')),
      isFalse,
      reason: '不支持 calendar.markLabels 的 1.21.0 宿主必须被拦在门外',
    );

    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.86');
    expect(
      () => package.toExternalPlugin(hostVersion: '1.21.0'),
      throwsA(isA<PluginSdkException>()),
    );
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.86');

    final viewsText = File('$_targetDir/views.json').readAsStringSync();
    final flowsText = File('$_targetDir/flows.json').readAsStringSync();
    for (final marker in [
      '"maxWidth": 230',
      'subLine84',
      'dateBgTone56',
      'creditCoursesView76',
      'planSemesterGroups76',
      'loginNeedCaptcha',
      '入口访问说明',
      'reviewEndCalc',
      'searchTrailing',
      'w82Setting',
    ]) {
      expect(
        viewsText.contains(marker) || flowsText.contains(marker),
        isTrue,
        reason: marker,
      );
    }
  });

  test('V86/2 只改月历 markLabels 与 calendarMarks label，其余页面与 flows 保持 .85 继承', () {
    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    for (final key in pages.keys) {
      if (key == 'calendar') continue;
      expect(jsonEncode(pages[key]), jsonEncode(basePages[key]), reason: key);
    }
    final calNodes = _walk(
      (pages['calendar'] as Map)['root'],
    ).where((n) => n['type'] == 'calendar').toList();
    expect(calNodes, hasLength(1));
    expect(calNodes.single['markLabels'], isTrue);
    expect(calNodes.single['marks'], 'calendarMarks');

    final flows = _readJson('$_targetDir/flows.json')['flows'] as Map;
    final baseFlows = _readJson('$_baseDir/flows.json')['flows'] as Map;
    final changed = flows.keys
        .where((k) => jsonEncode(flows[k]) != jsonEncode(baseFlows[k]))
        .toSet();
    expect(changed, {'refreshCalendar'});

    final schema = _readJson(_schemaPath);
    expect(jsonEncode(schema), contains('markLabels'));
  });

  test('V86/3 refreshCalendar 27 天全年节假日均带 label 休且 .84 日程副行保留', () async {
    final out = await _runFlow('refreshCalendar', {
      'semesters': const [],
      'activeSemesterId': '2026-2027-2',
      'calendarEvents': const [],
      'calendarMonth': '2027-01',
    });
    final marks = (out['calendarMarks'] as List).cast<Map>();
    expect(marks, hasLength(27));
    expect(marks.map((m) => m['date']).toList(), _expectedHolidayDates);
    expect(
      marks.every((m) => m['tone'] == 'danger' && m['label'] == '休'),
      isTrue,
    );

    final agendaOut = await _runFlow('refreshCalendar', {
      'semesters': const [],
      'activeSemesterId': '2026-2027-2',
      'calendarMonth': '2027-01',
      'calendarEvents': [
        {
          'id': 's1',
          'title': '合成复习',
          'startAt': '2027-01-05T19:00:00',
          'endAt': '2027-01-05T20:30:00',
          'location': '图书馆',
          'remindBeforeMinutes': 90,
          'examMissing': false,
        },
      ],
    });
    final agenda = (agendaOut['calendarEventTop10'] as List).cast<Map>();
    expect(agenda.single['subLine84'], '@图书馆 · 提前 1h30m');
    expect(agenda.single['timeRange84'], '1/5 19:00–20:30');
  });

  test('V86/4 builder --check 幂等与补丁重复应用守卫', () async {
    final check = await Process.run('python', [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_86.py',
      '--check',
    ]);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final guard = await Process.run('python', [
      '-c',
      "import importlib.util,json,pathlib; "
          "p=pathlib.Path(r'${_targetDir.replaceAll('\\', '/')}'); "
          "ok=True\n"
          "for fn,doc in [('patch_v2_0_1_86_views.py','views.json'),('patch_v2_0_1_86_flows.py','flows.json')]:\n"
          " s=importlib.util.spec_from_file_location('m', pathlib.Path(r'third_party/swust_plugins_repo/tools')/fn); m=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
          " try:\n  m.apply(json.loads((p/doc).read_text(encoding='utf-8'))); ok=False\n"
          " except SystemExit: pass\n"
          "assert ok",
    ]);
    expect(guard.exitCode, 0, reason: '${guard.stdout}\n${guard.stderr}');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [320.0, 360.0]) {
      testWidgets(
        'V86/5 校历 ${brightness.name} ${width.toInt()}dp：元旦显示「休」、普通月无「休」且全部日格等高',
        (tester) async {
          final out = await _runFlow('refreshCalendar', {
            'semesters': const [],
            'activeSemesterId': '2026-2027-2',
            'calendarEvents': const [],
            'calendarMonth': '2027-01',
          });
          await _pumpCalendar(
            tester,
            data: out,
            brightness: brightness,
            width: width,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('2027 年 1 月'), findsOneWidget);

          final calendarScope = find.byKey(const ValueKey('calendar-calendar'));
          final dayLabels = find.descendant(
            of: calendarScope,
            matching: find.text('休'),
          );
          expect(
            dayLabels,
            findsOneWidget,
            reason: '2027-01 月历日格内仅元旦一天「休」（列表 tag 另有「休」）',
          );
          final scheme = Theme.of(tester.element(calendarScope)).colorScheme;
          final rest = tester.widget<Text>(dayLabels);
          expect(rest.style?.fontSize, 8);
          expect(rest.style?.fontWeight, FontWeight.w600);
          expect(rest.style?.color, scheme.error);

          final dayOne = tester.widget<Text>(
            find.descendant(of: calendarScope, matching: find.text('1')),
          );
          expect(dayOne.style?.color, scheme.error);
          expect(dayOne.style?.fontWeight, FontWeight.w700);
          final dayTwo = tester.widget<Text>(
            find.descendant(of: calendarScope, matching: find.text('2')),
          );
          expect(dayTwo.style?.color, scheme.onSurfaceVariant);

          final heights = <double>{};
          for (var d = 1; d <= 31; d++) {
            final finder = find.descendant(
              of: calendarScope,
              matching: find.text('$d'),
            );
            final ink = find
                .ancestor(of: finder, matching: find.byType(InkWell))
                .first;
            heights.add(tester.getSize(ink).height);
          }
          expect(heights, {
            40.0,
          }, reason: '所有 31 天日格高度精确为 40（对齐 v5.1.1 _DayCell）');

          await tester.tap(find.byTooltip('下一月'));
          await tester.pump();
          expect(find.text('2027 年 2 月'), findsOneWidget);
          expect(dayLabels, findsNothing, reason: '2027-02 月历日格内无「休」');
        },
      );
    }
  }
}
