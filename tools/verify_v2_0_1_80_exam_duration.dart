// 0.1.80 复习任务固定 90 分钟离线验证（协议 1.18.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_80_exam_duration.dart
//
// 只读插件源码 JSON 与 0.1.79 基线，使用合成考试、内存日历与假传输。
// 0 网络、0 设备、0 真实账号、0 真实数据。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.80';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.79';

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本验证不应发起网络请求：${request.url}');
  }
}

class _FakeCalendar implements HostCalendarBridge {
  bool addOk = true;
  final List<Map<String, Object?>> added = [];
  final List<Map<String, Object?>> updated = [];
  final List<String> removed = [];

  @override
  Future<Map<String, Object?>> addEvent(Map<String, Object?> args) async {
    added.add(args);
    return {'ok': addOk};
  }

  @override
  Future<Map<String, Object?>> updateEvent(Map<String, Object?> args) async {
    updated.add(args);
    return {'ok': args['existingId'] == 'c1'};
  }

  @override
  Future<bool> removeEvent(String id) async {
    removed.add(id);
    return true;
  }
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Future<ExternalPlugin> _loadPlugin() async =>
    (await PluginPackage.fromDirectory(
      Directory(_targetDir),
    )).toExternalPlugin();

HostBroker _broker(ExternalPlugin plugin, _FakeCalendar calendar) => HostBroker(
  transport: _NoTransport(),
  calendar: calendar,
  grants: {
    plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
  },
);

String _ymd(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime _futureDay([int days = 7]) {
  final value = DateTime.now().add(Duration(days: days));
  return DateTime(value.year, value.month, value.day);
}

Future<Map<String, Object>> _runReview(
  ExternalPlugin plugin,
  _FakeCalendar calendar, {
  required DateTime day,
  String start = '23:30',
  List<Object?> events = const [],
}) => plugin.runFlow(
  'addReview',
  broker: _broker(plugin, calendar),
  prompts: (_) async => const {},
  initialVars: {
    'nextExamCourse': '合成高数',
    'nextExamId': 'e80',
    'nextExamStartsAt':
        '${_ymd(day.add(const Duration(days: 1)))}T09:00:00.000',
    'reviewDate': _ymd(day),
    'reviewStart': start,
    'calendarEvents': events,
  },
);

Future<String> _failureMessage(Future<Map<String, Object>> run) async {
  try {
    await run;
  } on PluginFailure catch (failure) {
    return failure.message;
  }
  throw StateError('expected a PluginFailure');
}

void _expectStructure() {
  final manifest = _readJson('$_targetDir/manifest.json');
  expect(manifest['version'], '0.1.80');
  expect(manifest['hostRange'], '>=1.18.0 <2.0.0');
  expect((manifest['description'] as String).length, lessThanOrEqualTo(200));
  final features = (manifest['features'] as List).cast<String>();
  expect(features.length, lessThanOrEqualTo(20));
  expect(features.last, contains('90'));
  expect(
    SemVerRange.parse(manifest['hostRange'] as String).allows(
      SemVer.parse(kHostProtocolVersion),
    ),
    isTrue,
    reason: '宿主 $kHostProtocolVersion 不在 ${manifest['hostRange']} 内',
  );

  final baseFlows = (_readJson('$_baseDir/flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  expect(flows.keys.toSet(), baseFlows.keys.toSet());
  final changedFlows = baseFlows.keys
      .where((key) => jsonEncode(baseFlows[key]) != jsonEncode(flows[key]))
      .toList();
  expect(changedFlows, ['addReview']);
  expect(
    jsonEncode(flows['rescheduleReview']),
    jsonEncode(baseFlows['rescheduleReview']),
  );

  final steps = (flows['addReview']['steps'] as List).cast<Map>();
  final dateCalc = steps.where((step) => step['op'] == 'date_calc').toList();
  expect(dateCalc, hasLength(1));
  expect(dateCalc.single, {
    'id': 'reviewEndCalc',
    'op': 'date_calc',
    'input': 'reviewStartAt',
    'offsetMinutes': 90,
    'saveDateTimeAs': 'reviewEndAt',
  });
  expect(steps.where((step) => step['id'] == 'e'), isEmpty);
  expect(steps.where((step) => step['id'] == 'validDuration'), isEmpty);
  expect(
    steps.where(
      (step) => step['saveAs'] == 'reviewEndAt' && step['op'] == 'set',
    ),
    isEmpty,
  );
  expect(steps.any((step) => step['message'] == '这场考试当天已有待完成的复习任务'), isTrue);
  expect(steps.any((step) => step['message'] == '保存失败，请检查所选时间'), isTrue);

  final basePages = (_readJson('$_baseDir/views.json')['pages'] as Map)
      .cast<String, dynamic>();
  final pages = (_readJson('$_targetDir/views.json')['pages'] as Map)
      .cast<String, dynamic>();
  expect(pages.keys.toSet(), basePages.keys.toSet());
  final changedPages = basePages.keys
      .where((key) => jsonEncode(basePages[key]) != jsonEncode(pages[key]))
      .toList();
  expect(changedPages, ['academics']);

  final dialogs = <Map>[];
  void walk(Object? node) {
    if (node is Map) {
      if (node['type'] == 'dialog' && node['action'] == 'addReview') {
        dialogs.add(node);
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

  walk(pages['academics']);
  expect(dialogs, hasLength(1));
  final fields = (dialogs.single['fields'] as List).cast<Map>();
  expect(fields.map((field) => field['name']).toList(), [
    'reviewDate',
    'reviewStart',
  ]);
  expect(jsonEncode(pages['academics']), isNot(contains('reviewEnd')));
}

void main() {
  test('V80/1 manifest、1.18.0 协议与仅 addReview/academics 差异', () {
    _expectStructure();
  });

  test('V80/2 addReview 从 23:30 跨午夜生成次日 01:00 结束时刻', () async {
    final plugin = await _loadPlugin();
    final calendar = _FakeCalendar();
    final day = _futureDay();
    final out = await _runReview(plugin, calendar, day: day);
    expect(out['reviewAdded'], isTrue);
    expect(calendar.added, hasLength(1));
    final args = calendar.added.single;
    final start = DateTime(day.year, day.month, day.day, 23, 30);
    final end = start.add(const Duration(minutes: 90));
    expect(end.day, isNot(day.day), reason: '结束时间必须跨到次日');
    expect(args['title'], '合成高数复习');
    expect(args['startAt'], '${_ymd(day)}T23:30:00');
    expect(args['endAt'], end.toIso8601String());
    expect(args['endAt'], endsWith('01:00:00.000'));
    expect(args['relatedExamId'], 'e80');
    expect(args['relatedExamAt'], isNotEmpty);
  });

  test('V80/3 同一考试同日未完成记录仍拦截，写入失败仍给原文案', () async {
    final plugin = await _loadPlugin();
    final day = _futureDay();
    final duplicateCalendar = _FakeCalendar();
    final duplicateMessage = await _failureMessage(
      _runReview(
        plugin,
        duplicateCalendar,
        day: day,
        events: [
          {
            'id': 'old',
            'relatedExamId': 'e80',
            'startAt': '${_ymd(day)}T08:00:00.000',
            'completed': false,
          },
        ],
      ),
    );
    expect(duplicateMessage, '这场考试当天已有待完成的复习任务');
    expect(duplicateCalendar.added, isEmpty);

    final failedCalendar = _FakeCalendar()..addOk = false;
    final failedMessage = await _failureMessage(
      _runReview(plugin, failedCalendar, day: day),
    );
    expect(failedMessage, '保存失败，请检查所选时间');
    expect(failedCalendar.added, hasLength(1));
  });

  test('V80/4 rescheduleReview 仍只更新开始时刻且不带结束时间', () async {
    final plugin = await _loadPlugin();
    final calendar = _FakeCalendar();
    final day = _futureDay(8);
    final out = await plugin.runFlow(
      'rescheduleReview',
      broker: _broker(plugin, calendar),
      prompts: (_) async => const {},
      initialVars: {
        'eventId': 'c1',
        'rescheduleDate': _ymd(day),
        'rescheduleStart': '20:00',
      },
    );
    expect(out['reviewUpdated'], isTrue);
    expect(calendar.updated, hasLength(1));
    expect(calendar.updated.single, {
      'existingId': 'c1',
      'startAt': '${_ymd(day)}T20:00:00',
    });
    expect(calendar.updated.single.containsKey('endAt'), isFalse);
  });

  test('V80/5 SDK 解析、builder --check 与仓库校验', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.pluginId, 'cn.swust.campus-v2');
    expect(package.version, '0.1.80');
    expect(package.hostRange, '>=1.18.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(py, [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_80.py',
      '--check',
    ], stdoutEncoding: systemEncoding);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');
    final repoValidate = Process.runSync(py, [
      'third_party/swust_plugins_repo/tools/validate_repo.py',
    ], stdoutEncoding: systemEncoding);
    expect(
      repoValidate.exitCode,
      0,
      reason: '${repoValidate.stdout}\n${repoValidate.stderr}',
    );
  });
}
