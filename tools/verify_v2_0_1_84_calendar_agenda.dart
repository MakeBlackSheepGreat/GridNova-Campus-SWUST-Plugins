// 0.1.84 校历「我的日程」两行密度与提醒副行离线验证（L-19/L-20）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_84_calendar_agenda.dart
//
// 只读插件源码 JSON 与 v5.1.1 归档源码，使用合成日程；0 网络、0 设备、
// 0 真实账号/凭据、0 正式签名、0 catalog 改动。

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

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.84';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.83';
const String _baselineCalendar =
    'third_party/swust_plugins_repo/sources/swust-legacy/calendar_page.dart';
const String _fontFamily = 'MsyhCalendar84';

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

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('校历验证不得发起网络请求：${request.url}');
  }
}

HostBroker _broker(_NoTransport transport, ExternalPluginManifest manifest) {
  return HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
  );
}

Map<String, Object?> _event(
  int index, {
  required String start,
  required String end,
  Object? remindBeforeMinutes,
  String location = '',
}) {
  final day = '2027-01-${(10 + index).toString().padLeft(2, '0')}';
  return {
    'id': 'synthetic-$index',
    'title': '合成日程标题 $index（用于单行省略回归）',
    'startAt': '${day}T$start:00',
    'endAt': '${day}T$end:00',
    'location': location,
    'remindBeforeMinutes': remindBeforeMinutes,
    'relatedExamId': '',
    'examMissing': false,
  };
}

List<Map<String, Object?>> _events() => [
  _event(
    0,
    start: '09:30',
    end: '11:00',
    remindBeforeMinutes: 90,
    location: '东八 101',
  ),
  _event(1, start: '08:00', end: '09:00', remindBeforeMinutes: 0),
  _event(
    2,
    start: '14:00',
    end: '15:30',
    remindBeforeMinutes: 5,
    location: '图书馆',
  ),
  _event(3, start: '16:00', end: '17:20', remindBeforeMinutes: 60),
  _event(4, start: '18:00', end: '19:30', remindBeforeMinutes: 120),
  _event(5, start: '20:00', end: '21:30', remindBeforeMinutes: 1440),
  _event(6, start: '21:00', end: '22:00', remindBeforeMinutes: null),
];

Future<Map<String, Object?>> _runRefreshCalendar(
  List<Map<String, Object?>> events,
) async {
  final transport = _NoTransport();
  final manifest = ExternalPluginManifest.parse(
    _readJson('$_targetDir/manifest.json'),
  );
  final flow = DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    'refreshCalendar',
  );
  final result = await flow.run(
    broker: _broker(transport, manifest),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      'semesters': const <Object?>[],
      'activeSemesterId': '2026-2027-2',
      'calendarEvents': events,
      'calendarMonth': '2027-01',
    },
  );
  expect(transport.calls, 0, reason: 'refreshCalendar 不得发起网络');
  return result.outputs;
}

Future<void> _pumpCalendar(
  WidgetTester tester, {
  required Map<String, Object?> data,
  required Brightness brightness,
  required double width,
  required double textScale,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('calendar')!;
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

  test('V84/1 继承 0.1.83 全部分支且只改校历日程视图与 refreshCalendar', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.84');
    expect(manifest['hostRange'], '>=1.19.0 <2.0.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
    );
    expect((manifest['features'] as List).length, lessThanOrEqualTo(20));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    for (final key in pages.keys) {
      if (key == 'calendar') continue;
      expect(jsonEncode(pages[key]), jsonEncode(basePages[key]), reason: key);
    }
    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map);
    final baseFlows = (_readJson('$_baseDir/flows.json')['flows'] as Map);
    final changedFlows = flows.keys.where(
      (key) => jsonEncode(flows[key]) != jsonEncode(baseFlows[key]),
    );
    expect(changedFlows.toSet(), {'refreshCalendar'});

    // L-13 留给宿主 calendar 节点通用角标能力，本片不伪造日格角标。
    final calendarRoot =
        ((pages['calendar'] as Map)['root'] as Map)['children'] as List;
    expect(
      jsonEncode(calendarRoot[1]),
      jsonEncode(
        (((baseViews['pages'] as Map)['calendar'] as Map)['root']
            as Map)['children'][1],
      ),
    );
    for (final marker in [
      'dateBgTone56',
      'creditCoursesView76',
      'planSemesterGroups76',
      'holidayMarks77',
      'loginNeedCaptcha',
      '入口访问说明',
      'reviewEndCalc',
      'searchTrailing',
      'w82Setting',
    ]) {
      expect(
        File('$_targetDir/views.json').readAsStringSync().contains(marker) ||
            File('$_targetDir/flows.json').readAsStringSync().contains(marker),
        isTrue,
        reason: '累计标记丢失：$marker',
      );
    }
  });

  test('V84/2 remindBeforeMinutes 四分支与 subLine84/timeRange84 精确拼接', () async {
    final out = await _runRefreshCalendar(_events());
    final rows = (out['calendarEventTop10'] as List).cast<Map>();
    expect(rows, hasLength(7));
    expect(rows[0]['subLine84'], '@东八 101 · 提前 1h30m');
    expect(rows[0]['timeRange84'], '1/10 09:30–11:00');
    expect(rows[1]['subLine84'], '准时提醒');
    expect(rows[1]['timeRange84'], '1/11 08:00–09:00');
    expect(rows[2]['subLine84'], '@图书馆 · 提前 5 分钟');
    expect(rows[3]['subLine84'], '提前 1 小时');
    expect(rows[4]['subLine84'], '提前 2 小时');
    expect(rows[5]['subLine84'], '提前 24 小时');
    expect(rows[6]['subLine84'], '', reason: '无地点且无提醒不渲染副行');
    expect(rows[0]['location'], '东八 101');
    expect(rows[0]['reminderText'], '提前 1h30m');
  });

  test('V84/3 空日程隐藏、排序上限 10 与 v5.1.1 _subLine 规则对拍', () async {
    final empty = await _runRefreshCalendar(const []);
    expect(empty['hasCalendarEvents'], isFalse);
    expect(empty['calendarEventTop10'], isEmpty);

    final many = await _runRefreshCalendar([
      for (var i = 0; i < 14; i++)
        _event(
          13 - i,
          start: '08:00',
          end: '09:00',
          remindBeforeMinutes: 30,
          location: '合成地点',
        ),
    ]);
    expect(many['calendarEventTop10'], hasLength(10));
    final sorted = (many['calendarEventTop10'] as List)
        .map((row) => (row as Map)['sortDate'] as String)
        .toList();
    expect(sorted, [...sorted]..sort());

    final baseline = File(_baselineCalendar).readAsStringSync();
    expect(baseline, contains("parts.join(' · ')"));
    expect(baseline, contains("'准时提醒'"));
    expect(baseline, contains("'提前 \${m ~/ 60}h\${m % 60}m'"));
  });

  test('V84/4 SDK 包解析、builder --check 与补丁重复应用守卫', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.84');

    final check = await Process.run('python', [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_84.py',
      '--check',
    ]);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final guard = await Process.run('python', [
      '-c',
      "import importlib.util,json,pathlib; "
          "p=pathlib.Path(r'${_targetDir.replaceAll('\\', '/')}'); "
          "ok=True\n"
          "for fn,doc in [('patch_v2_0_1_84_views.py','views.json'),('patch_v2_0_1_84_flows.py','flows.json')]:\n"
          " s=importlib.util.spec_from_file_location('m', pathlib.Path(r'third_party/swust_plugins_repo/tools')/fn); m=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
          " try:\n  m.apply(json.loads((p/doc).read_text(encoding='utf-8'))); ok=False\n"
          " except SystemExit: pass\n"
          "assert ok",
    ]);
    expect(guard.exitCode, 0, reason: '${guard.stdout}\n${guard.stderr}');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [320.0, 360.0]) {
      for (final textScale in [1.0, 1.3]) {
        testWidgets(
          'V84/5 ${brightness.name} ${width.toInt()}dp x$textScale 日程两行可读无溢出',
          (tester) async {
            final out = await _runRefreshCalendar(_events());
            await _pumpCalendar(
              tester,
              data: out,
              brightness: brightness,
              width: width,
              textScale: textScale,
            );
            expect(tester.takeException(), isNull);
            expect(find.text('我的日程'), findsOneWidget);
            expect(find.text('@东八 101 · 提前 1h30m'), findsOneWidget);
            expect(find.text('1/10 09:30–11:00'), findsOneWidget);
            expect(find.text('准时提醒'), findsOneWidget);
            expect(find.text('提前 1 小时'), findsOneWidget);
            expect(find.text('提前 24 小时'), findsOneWidget);

            final title = find.text('合成日程标题 0（用于单行省略回归）');
            final time = find.text('1/10 09:30–11:00');
            final sub = find.text('@东八 101 · 提前 1h30m');
            expect(tester.widget<Text>(title).maxLines, 1);
            expect(tester.widget<Text>(time).maxLines, 1);
            expect(tester.widget<Text>(sub).maxLines, 1);
            expect(
              tester.getTopLeft(sub).dy,
              greaterThan(tester.getTopLeft(title).dy),
              reason: '副行位于标题下方',
            );
            expect(
              (tester.getCenter(time).dy - tester.getCenter(title).dy).abs(),
              lessThan(24.0),
              reason: '右侧时段与首行/标题行保持紧凑两行卡内对齐',
            );
            final timeText = tester.widget<Text>(time);
            expect(timeText.style?.fontSize, 10.5);
          },
        );
      }
    }
  }
}
