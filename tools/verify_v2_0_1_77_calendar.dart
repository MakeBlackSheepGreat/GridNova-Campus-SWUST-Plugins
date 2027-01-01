// 0.1.77 校历 L-01/L-02/L-03/L-05~L-10/L-12/L-15/L-17~L-23 离线验证。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_77_calendar.dart
//
// 只读插件源码 JSON 与 v5.1.1 归档源码，使用合成学期、节假日和日程；
// 0 网络、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/calendar_metrics.dart';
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
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.77';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.74';
const String _baselineCalendar =
    'third_party/swust_plugins_repo/sources/swust-legacy/calendar_page.dart';
const String _realFontFamily = 'MsyhRealUi77';
const Color _mistBlueSeed = Color(0xFF5D78D6);

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc');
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
    throw StateError('校历验证不得发起网络请求：${request.url}');
  }
}

HostBroker _broker(_NoTransport transport) {
  final manifest = ExternalPluginManifest.parse(
    _readJson('$_targetDir/manifest.json'),
  );
  return HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
  );
}

const List<Map<String, Object?>> _holidays = [
  {'name': '中秋节', 'start': '2026-09-15', 'end': '2026-09-15'},
  {'name': '国庆节', 'start': '2026-10-01', 'end': '2026-10-07'},
  {'name': '元旦', 'start': '2027-01-01', 'end': '2027-01-01'},
  {'name': '清明节', 'start': '2027-04-03', 'end': '2027-04-05'},
  {'name': '劳动节', 'start': '2027-05-01', 'end': '2027-05-05'},
  {'name': '端午节', 'start': '2027-06-09', 'end': '2027-06-09'},
  {'name': '中秋节', 'start': '2027-09-15', 'end': '2027-09-15'},
  {'name': '国庆节', 'start': '2027-10-01', 'end': '2027-10-07'},
  {'name': '元旦', 'start': '2028-01-01', 'end': '2028-01-01'},
];

List<Map<String, Object?>> _semesters() => [
  {
    'id': '2025-2026-2',
    'name': '2025-2026学年第二学期',
    'startDate': '2026-02-23',
    'totalWeeks': 20,
  },
  {
    'id': '2026-2027-1',
    'name': '2026-2027学年第一学期',
    'startDate': '2026-09-01',
    'totalWeeks': 20,
  },
];

Map<String, Object?> _event(
  int index, {
  required String day,
  required String start,
  required String end,
  int? reminder,
  String location = '',
}) => {
  'id': 'event-$index',
  'title': '合成日程 $index',
  'startAt': '${day}T$start:00',
  'endAt': '${day}T$end:00',
  'location': location,
  'reminderMinutes': reminder,
  'relatedExamId': '',
  'examMissing': false,
};

List<Map<String, Object?>> _events() => [
  _event(
    0,
    day: '2026-12-10',
    start: '08:00',
    end: '09:00',
    reminder: 0,
    location: '东八 101',
  ),
  _event(1, day: '2026-12-11', start: '08:00', end: '09:05', reminder: 5),
  _event(2, day: '2026-12-12', start: '08:00', end: '09:10', reminder: 30),
  _event(3, day: '2026-12-13', start: '08:00', end: '09:15', reminder: 60),
  _event(4, day: '2026-12-14', start: '08:00', end: '09:20', reminder: 90),
  _event(5, day: '2026-12-15', start: '08:00', end: '09:25', reminder: 120),
  _event(6, day: '2026-12-16', start: '08:00', end: '09:30', reminder: 1440),
  _event(7, day: '2026-12-17', start: '08:00', end: '09:35', reminder: 250),
  _event(8, day: '2026-12-18', start: '08:00', end: '09:40'),
  _event(9, day: '2026-12-19', start: '08:00', end: '09:45'),
  _event(10, day: '2026-12-20', start: '08:00', end: '09:50'),
  _event(11, day: '2026-12-21', start: '08:00', end: '09:55'),
];

Future<Map<String, Object?>> _runRefreshCalendar(
  List<Map<String, Object?>> events,
) async {
  final transport = _NoTransport();
  final flow = DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    'refreshCalendar',
  );
  final result = await flow.run(
    broker: _broker(transport),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      'semesters': _semesters(),
      'activeSemesterId': '2026-2027-1',
      'calendarEvents': events,
      'calendarMonth': '2026-12',
    },
  );
  expect(transport.calls, 0, reason: 'refreshCalendar 合成运行不得发网络');
  return result.outputs;
}

Future<Map<String, Object?>> _runPickMonth() async {
  final transport = _NoTransport();
  final flow = DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    'pickMonth',
  );
  final result = await flow.run(
    broker: _broker(transport),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {'calendarMonth': '2027-01', 'holidays': _holidays},
  );
  expect(transport.calls, 0, reason: 'pickMonth 合成运行不得发网络');
  return result.outputs;
}

Future<void> _pumpCalendar(
  WidgetTester tester, {
  required Map<String, Object?> data,
  Brightness brightness = Brightness.light,
  double width = 360,
  Future<void> Function(String action, Map<String, Object?> seed)?
  onSeededAction,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('calendar')!;
  final scheme = ColorScheme.fromSeed(
    seedColor: _mistBlueSeed,
    brightness: brightness,
  );
  tester.view.physicalSize = Size(width, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme,
        brightness: brightness,
        fontFamily: _realFontFamily,
      ),
      home: DeclarativePage(
        key: UniqueKey(),
        definition: definition,
        data: data,
        onSeededAction: onSeededAction,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(_loadRealFonts);

  test('V77/1 只改 pages.calendar 与两条校历流程', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.77');
    expect(manifest['hostRange'], '>=1.16.0 <2.0.0');
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(
        SemVer.parse(kHostProtocolVersion),
      ),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
    );
    expect(
      jsonEncode(manifest['permissions']),
      jsonEncode(baseManifest['permissions']),
    );
    expect(
      jsonEncode(manifest['contributes']),
      jsonEncode(baseManifest['contributes']),
    );
    expect((manifest['features'] as List).length, 20);
    expect(manifest['features'].last, contains('校历全年节假日标记'));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pages.keys.toList(), basePages.keys.toList());
    for (final id in pages.keys) {
      if (id == 'calendar') continue;
      expect(
        jsonEncode(pages[id]),
        jsonEncode(basePages[id]),
        reason: '$id 页面不应改动',
      );
    }

    final calendar = (pages['calendar'] as Map).cast<String, dynamic>();
    expect(calendar['title'], '校历');
    expect(calendar['titleSize'], 19);
    expect(calendar['listPadding'], {
      'left': 16,
      'top': 8,
      'right': 16,
      'bottom': 32,
      'bottomNav': false,
    });
    final rootChildren = ((calendar['root'] as Map)['children'] as List)
        .cast<Map>()
        .toList();
    expect(rootChildren, hasLength(4), reason: 'L-02 四区块顺序');

    final terms = Map<String, dynamic>.from(rootChildren[0]);
    expect(terms['bind'], 'termEntries');
    expect(terms['hideWhenEmpty'], isTrue, reason: 'L-03 空学期整块隐藏');
    expect((terms['header'] as List).first['value'], '学期');
    final termItem = Map<String, dynamic>.from(terms['item'] as Map);
    expect(termItem['type'], 'tap', reason: 'L-08 整行可点');
    expect(termItem['action'], 'pickMonth');
    expect(termItem['seed'], {'calendarMonth': 'startMonth'});
    final termPanel = Map<String, dynamic>.from(
      (termItem['children'] as List).first as Map,
    );
    expect(termPanel['radius'], 12, reason: 'L-06 圆角');
    expect(termPanel['borderToneField'], 'borderTone');

    final monthSection = Map<String, dynamic>.from(rootChildren[1]);
    final monthChildren = (monthSection['children'] as List).cast<Map>();
    expect(monthChildren.first['value'], '月历', reason: 'L-10 标签');
    final calendarNode = Map<String, dynamic>.from(monthChildren.last);
    expect(calendarNode['type'], 'calendar');
    expect(calendarNode['marks'], 'calendarMarks');

    final eventSection = Map<String, dynamic>.from(rootChildren[3]);
    expect(eventSection['var'], 'hasCalendarEvents', reason: 'L-18 空态隐藏');
    final eventColumn = Map<String, dynamic>.from(
      (eventSection['children'] as List).first as Map,
    );
    final eventList = Map<String, dynamic>.from(
      (eventColumn['children'] as List).last as Map,
    );
    expect(eventList['bind'], 'calendarEventTop10');
    expect(eventList['hideWhenEmpty'], isTrue);
    final eventPanel = ((eventList['item'] as Map)['children'] as List)
        .cast<Map>();
    final eventTitleRow = (eventPanel.first['children'] as List).cast<Map>();
    final eventTimeRow = (eventTitleRow.last['children'] as List).cast<Map>();
    expect(eventTimeRow, hasLength(3), reason: 'L-20 日期与时间同一行');
    expect(eventPanel.last['children'], isA<List>(), reason: 'L-19 副行');

    final flows =
        (jsonDecode(File('$_targetDir/flows.json').readAsStringSync())
                as Map)['flows']
            as Map;
    final baseFlows =
        (jsonDecode(File('$_baseDir/flows.json').readAsStringSync())
                as Map)['flows']
            as Map;
    final changed = flows.keys
        .where((id) => jsonEncode(flows[id]) != jsonEncode(baseFlows[id]))
        .toSet();
    expect(changed, {'refreshCalendar', 'pickMonth'});
  });

  test('V77/2 学期合并、全年标记、假期上限与日程排序', () async {
    final out = await _runRefreshCalendar(_events());
    final terms = (out['termEntries'] as List).cast<Map>();
    expect(terms, hasLength(4));
    expect(terms.map((row) => row['name']), [
      '2027-2028学年第一学期',
      '2026-2027学年第二学期',
      '2026-2027学年第一学期',
      '2025-2026学年第二学期',
    ], reason: 'L-03 按开学日倒序');
    expect(terms[2]['borderTone'], 'accent', reason: 'L-06 当前学期描边');
    expect(terms[0]['borderTone'], 'neutral');
    expect(terms[0]['startMonth'], '2027-08', reason: 'L-21 内置校历');
    expect(
      terms[0]['subtitle'],
      '未同步 · 8/30 开学 · 共 20 周 · 1/16 结束',
      reason: 'L-05/L-07 日期短格式与结束日',
    );
    expect(terms[1]['startMonth'], '2027-02');
    expect(terms[1]['subtitle'], '未同步 · 2/22 开学 · 共 20 周 · 7/11 结束');
    expect(terms[2]['startMonth'], '2026-09');
    expect(terms[2]['subtitle'], '9/1 开学 · 共 20 周 · 1/18 结束');
    final invalidTerm = computeSemesterOverview(
      semesters: const [
        {'id': 'legacy-term', 'startDate': '2026-01-01'},
      ],
      builtin: const [],
      monthIn: '2026-01',
    );
    expect(
      ((invalidTerm['list'] as List).single as Map)['name'],
      'legacy-term',
      reason: 'L-04 非法学期 id 原样返回',
    );

    final marks = (out['calendarMarks'] as List).cast<Map>();
    expect(marks, hasLength(27), reason: 'L-22/23 全年闭区间日期');
    expect(marks.map((row) => row['date']).toSet(), {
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
    });
    expect(marks.every((row) => row['tone'] == 'danger'), isTrue);
    expect(
      marks.any((row) => row['date'] == '2027-01-01'),
      isTrue,
      reason: 'L-12 月份箭头切到 2027-01 时标记仍存在',
    );

    final upcoming = (out['upcomingHolidays'] as List).cast<Map>();
    expect(upcoming.length, lessThanOrEqualTo(8), reason: 'L-15 上限 8');
    for (var index = 1; index < upcoming.length; index++) {
      final previous = DateTime.parse(upcoming[index - 1]['start'] as String);
      final current = DateTime.parse(upcoming[index]['start'] as String);
      expect(previous.isAfter(current), isFalse, reason: 'L-15 按开始日升序');
    }

    final events = (out['calendarEventTop10'] as List).cast<Map>();
    expect(events, hasLength(10), reason: 'L-18 最多 10 条');
    final dates = events.map((row) => row['sortDate'] as String).toList();
    final sorted = [...dates]..sort();
    expect(dates, sorted, reason: 'L-18 按开始时间升序');
    expect(out['hasCalendarEvents'], isTrue);

    expect(events[0]['location'], '东八 101');
    expect(events[0]['dayText'], '12/10');
    expect(events[0]['startHm'], '08:00');
    expect(events[0]['endHm'], '09:00');
    expect(events[0]['reminderText'], '准时提醒');
    expect(events[1]['reminderText'], '提前 5 分钟');
    expect(events[2]['reminderText'], '提前 30 分钟');
    expect(events[3]['reminderText'], '提前 1 小时');
    expect(events[4]['reminderText'], '提前 1h30m');
    expect(events[5]['reminderText'], '提前 2 小时');
    expect(events[6]['reminderText'], '提前 24 小时');
    expect(events[7]['reminderText'], '提前 4h10m');
    expect(events[8]['reminderText'], '');
  });

  test('V77/3 空日程、月份种子与假期 8 条截断', () async {
    final empty = await _runRefreshCalendar(const []);
    expect(empty['hasCalendarEvents'], isFalse);
    expect(empty['calendarEventTop10'], isEmpty);

    final picked = await _runPickMonth();
    expect(picked['calendarMonth'], '2027-01');
    final upcoming = (picked['upcomingHolidays'] as List).cast<Map>();
    expect(upcoming.length, lessThanOrEqualTo(8));

    final nine = computeHolidayOverview(
      holidays: [
        for (var index = 0; index < 9; index++)
          {
            'name': '合成假期 $index',
            'start': '2026-01-${(index + 1).toString().padLeft(2, '0')}',
            'end': '2026-01-${(index + 1).toString().padLeft(2, '0')}',
          },
      ],
      month: '2026-01',
      now: DateTime(2026, 1, 1),
    );
    expect((nine['upcoming'] as List), hasLength(8), reason: 'L-15 上限 8');
  });

  test('V77/4 SDK、builder --check 与 v5.1.1 日期详情缺口', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.pluginId, _pluginId);
    expect(package.version, '0.1.77');
    expect(package.hostRange, '>=1.16.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(py, [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_77.py',
      '--check',
    ], stdoutEncoding: systemEncoding);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final baseline = File(_baselineCalendar).readAsStringSync();
    final dayCellStart = baseline.indexOf('class _DayCell');
    final holidayListStart = baseline.indexOf('// ── 节假日列表');
    expect(dayCellStart, greaterThanOrEqualTo(0));
    expect(holidayListStart, greaterThan(dayCellStart));
    final dayCell = baseline.substring(dayCellStart, holidayListStart);
    expect(dayCell.contains('onTap'), isFalse, reason: 'v5.1.1 日格没有日期详情交互');
    expect(dayCell.contains('GestureDetector'), isFalse);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('V77/5 校历 ${brightness.name}：标题、学期点击、日程单行', (tester) async {
      final out = await _runRefreshCalendar(_events());
      final data = {...out, 'calendarMonth': '2027-01'};
      String? tappedAction;
      Map<String, Object?>? tappedSeed;
      await _pumpCalendar(
        tester,
        data: data,
        brightness: brightness,
        onSeededAction: (action, seed) async {
          tappedAction = action;
          tappedSeed = seed;
        },
      );

      expect(find.text('校历'), findsOneWidget, reason: 'L-01 标题');
      expect(find.text('学期'), findsOneWidget);
      expect(find.text('月历'), findsOneWidget, reason: 'L-10 标签');
      expect(find.text('放假安排'), findsOneWidget);
      expect(find.text('我的日程'), findsOneWidget);
      expect(
        find.text('只列放假，不列补班——学校学生不调休，教职工的补班日学生照常放假。'),
        findsOneWidget,
        reason: 'L-16 放假说明',
      );
      expect(find.text('2027/1/1 · 1 天'), findsOneWidget, reason: 'L-17 假期行');
      expect(find.text('当前'), findsWidgets, reason: 'L-06 当前标签');
      expect(find.text('提前 1h30m'), findsOneWidget, reason: 'L-19 提醒文案');
      expect(find.text('@东八 101'), findsOneWidget, reason: 'L-19 地点');
      expect(find.text('12/10'), findsOneWidget, reason: 'L-20 日期');
      expect(find.text('08:00–09:00'), findsOneWidget, reason: 'L-20 时间段');
      expect(
        tester.getCenter(find.text('12/10')).dy,
        tester.getCenter(find.text('08:00–09:00')).dy,
        reason: 'L-20 日期与时间同一行',
      );

      final calendarView = find.byKey(const ValueKey('calendar-calendar'));
      expect(calendarView, findsOneWidget);
      expect(find.text('2027 年 1 月'), findsOneWidget);
      final dayOne = tester.widget<Text>(
        find.descendant(of: calendarView, matching: find.text('1')),
      );
      final scheme = ColorScheme.fromSeed(
        seedColor: _mistBlueSeed,
        brightness: brightness,
      );
      expect(dayOne.style?.color, scheme.error, reason: 'L-12 节假日 danger 字色');
      expect(dayOne.style?.fontWeight, FontWeight.w700, reason: 'L-12 节假日粗体');
      expect(
        find.descendant(of: calendarView, matching: find.text('休')),
        findsNothing,
        reason: 'L-13 宿主月历仍只有圆点，没有「休」角标',
      );

      await tester.tap(find.text('2027-2028学年第一学期'));
      await tester.pump();
      expect(tappedAction, 'pickMonth', reason: 'L-08 整行动作');
      expect(tappedSeed?['calendarMonth'], '2027-08');
    });
  }

  testWidgets('V77/6 空日程不渲染「我的日程」区块', (tester) async {
    final out = await _runRefreshCalendar(const []);
    await _pumpCalendar(tester, data: out);
    expect(find.text('我的日程'), findsNothing, reason: 'L-18 空态隐藏');
    expect(find.text('暂无日程数据。'), findsNothing);
  });
}
