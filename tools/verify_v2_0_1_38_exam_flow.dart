// 0.1.38 考试状态派生切片合成回归。
//
// 只读验证插件 flows.json 的 `exam_overview` 声明与分组派生结果：
// - 静态：`refreshAcademics.ex` 的四组/四计数输出名与 emit 步骤绑定；
// - 合成：以 `ExamPhase` 口径（examDate 为空→pending；考试日早于今天→finished；
//   start 无效/缺失→pending；now<start→upcoming；end 无效或 end<=start→pending；
//   now<end→ongoing，否则 finished）跑出四组、计数与互斥性。
//
// 生产步骤不传 `now`，由宿主取当前时刻；合成向量另外把 `now` 绑定到测试变量，
// 只注入时钟，其余步骤与插件制品逐字一致。全程不联网、不读真实数据。
//
// 用法：dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_38_exam_flow.dart <插件版本目录>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const _flowId = 'refreshAcademics';
const _examStepId = 'ex';
const _nowVar = 'examNowIso';
const _phases = ['ongoing', 'upcoming', 'pending', 'finished'];
const _phaseLabels = {
  'ongoing': '进行中',
  'upcoming': '即将开始',
  'pending': '时间待确认',
  'finished': '已结束',
};
const _groupKeys = {
  'ongoing': 'examOngoing',
  'upcoming': 'examUpcoming',
  'pending': 'examPending',
  'finished': 'examFinished',
};
const _countKeys = {
  'ongoing': 'examOngoingCount',
  'upcoming': 'examUpcomingCount',
  'pending': 'examPendingCount',
  'finished': 'examFinishedCount',
};
const _emitSteps = {
  'e108': 'examOngoing',
  'e109': 'examUpcoming',
  'e110': 'examPending',
  'e111': 'examFinished',
  'e112': 'examOngoingCount',
  'e113': 'examUpcomingCount',
  'e114': 'examPendingCount',
  'e115': 'examFinishedCount',
};

class _OfflineTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('exam flow must stay offline: ${request.url}');
  }
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

Map<String, Object?> _exam(
  String id, {
  String? examDate,
  String? startTime,
  String? endTime,
  String semesterId = '2026-2027-1',
}) => {
  'id': id,
  'semesterId': semesterId,
  'courseName': '合成课程$id',
  'examDate': examDate,
  'startTime': startTime,
  'endTime': endTime,
  'location': '合成楼$id',
  'seatNo': id,
};

Map<String, Object?> _vars(
  List<Map<String, Object?>> exams, {
  String? nowIso,
}) => {
  'exams': exams,
  'semesters': [
    {
      'id': '2026-2027-1',
      'name': '2026-2027学年第一学期',
      'startDate': '2026-08-31',
      'totalWeeks': 20,
    },
  ],
  'grades': <Object?>[],
  'planCourses': <Object?>[],
  'calendarEvents': <Object?>[],
  _nowVar: ?nowIso,
};

Future<Map<String, Object>> _runExamFlow({
  required DeclarativeFlow flow,
  required ExternalPlugin plugin,
  required Map<String, Object?> vars,
  String? storedScope,
}) async {
  final storage = MemoryPluginStorage();
  if (storedScope != null) {
    await storage.write(plugin.manifest.id, 'exam_semester_scope', storedScope);
  }
  final result = await flow.run(
    broker: HostBroker(
      transport: _OfflineTransport(),
      grants: {
        plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
      },
      storage: storage,
    ),
    pluginId: plugin.manifest.id,
    prompts: (_) async => throw StateError('$_flowId must not prompt'),
    maxRequests: 16,
    initialVars: vars,
  );
  return result.outputs;
}

List<Map> _groupRows(Map<String, Object?> out, String phase) =>
    (out[_groupKeys[phase]] as List).cast<Map>();

List<String> _ids(Map<String, Object?> out, String phase) => [
  for (final row in _groupRows(out, phase)) (row['id'] ?? '').toString(),
];

void _checkVector(
  String name,
  Map<String, Object> out, {
  required Map<String, List<String>> expected,
  required String nextId,
  required List<String> allIds,
}) {
  for (final phase in _phases) {
    final rows = _groupRows(out, phase);
    final ids = _ids(out, phase);
    final want = expected[phase] ?? const <String>[];
    _expect(
      ids.join(',') == want.join(','),
      '$name ${_groupKeys[phase]} = [${ids.join(',')}] expected [${want.join(',')}]',
    );
    _expect(
      out[_countKeys[phase]] == want.length,
      '$name ${_countKeys[phase]} = ${out[_countKeys[phase]]} expected ${want.length}',
    );
    for (final row in rows) {
      _expect(
        row['phase'] == phase,
        '$name ${row['id']} phase = ${row['phase']}',
      );
      _expect(
        row['phaseLabel'] == _phaseLabels[phase],
        '$name ${row['id']} phaseLabel = ${row['phaseLabel']}',
      );
    }
  }

  for (final row in _groupRows(out, 'ongoing')) {
    _expect(
      row['dayText'] == '进行中',
      '$name ${row['id']} 进行中角标 = ${row['dayText']}',
    );
  }

  final next = (out['nextExamId'] ?? '').toString();
  _expect(
    out['hasNextExam'] == nextId.isNotEmpty,
    '$name hasNextExam = ${out['hasNextExam']} expected ${nextId.isNotEmpty}',
  );
  _expect(next == nextId, '$name nextExamId = $next expected $nextId');

  final seen = <String>{};
  for (final phase in _phases) {
    for (final id in _ids(out, phase)) {
      _expect(seen.add(id), '$name 记录 $id 同时出现在多个分组');
    }
  }
  if (nextId.isNotEmpty) {
    _expect(seen.add(nextId), '$name 最近一场考试 $nextId 仍在分组列表内');
  }
  _expect(
    seen.length == allIds.length,
    '$name 分组记录数 ${seen.length} 与考试总数 ${allIds.length} 不一致',
  );
  for (final id in allIds) {
    _expect(seen.contains(id), '$name 记录 $id 未归入任何分组');
  }
  stdout.writeln(
    'OK $name: ongoing=${_ids(out, 'ongoing').length} '
    'upcoming=${_ids(out, 'upcoming').length} '
    'pending=${_ids(out, 'pending').length} '
    'finished=${_ids(out, 'finished').length} next=$nextId',
  );
}

Map<String, Object?> _flowDocument(PluginPackage package) =>
    (jsonDecode(package.files['flows.json']!) as Map).cast<String, Object?>();

Map<String, Object?> _examStep(Map<String, Object?> document) {
  final flows = (document['flows'] as Map).cast<String, Object?>();
  final flow = (flows[_flowId] as Map).cast<String, Object?>();
  final steps = (flow['steps'] as List).cast<Map>();
  final step = steps.firstWhere(
    (entry) => entry['id'] == _examStepId,
    orElse: () => throw StateError('$_flowId 缺少 $_examStepId 步骤'),
  );
  return step.cast<String, Object?>();
}

/// 复制插件文档，只给 `ex` 步骤补一个测试时钟输入；其余步骤保持制品原样。
Map<String, Object?> _withInjectedClock(Map<String, Object?> document) {
  final copy = (jsonDecode(jsonEncode(document)) as Map)
      .cast<String, Object?>();
  _examStep(copy)['now'] = _nowVar;
  return copy;
}

void _checkDeclaration(Map<String, Object?> document) {
  final step = _examStep(document);
  _expect(
    step['op'] == 'exam_overview',
    '$_examStepId op = ${step['op']} expected exam_overview',
  );
  const expectedSaves = {
    'saveOngoingAs': 'examOngoing',
    'saveUpcomingAs': 'examUpcoming',
    'savePendingAs': 'examPending',
    'saveFinishedAs': 'examFinished',
    'saveOngoingCountAs': 'examOngoingCount',
    'saveUpcomingCountAs': 'examUpcomingCount',
    'savePendingCountAs': 'examPendingCount',
    'saveFinishedCountAs': 'examFinishedCount',
  };
  for (final entry in expectedSaves.entries) {
    _expect(
      step[entry.key] == entry.value,
      '$_examStepId.${entry.key} = ${step[entry.key]} expected ${entry.value}',
    );
  }
  _expect(step['now'] == null, '$_examStepId 不得声明 now，生产时钟由宿主提供');
  final flows = (document['flows'] as Map).cast<String, Object?>();
  final steps = (((flows[_flowId] as Map)['steps'] as List))
      .cast<Map>()
      .toList();
  for (final entry in _emitSteps.entries) {
    final emit = steps.firstWhere(
      (item) => item['id'] == entry.key,
      orElse: () => throw StateError('$_flowId 缺少 emit 步骤 ${entry.key}'),
    );
    _expect(emit['op'] == 'emit', '${entry.key} op = ${emit['op']}');
    _expect(
      emit['saveAs'] == entry.value,
      '${entry.key} saveAs = ${emit['saveAs']} expected ${entry.value}',
    );
    _expect(
      emit['input'] == entry.value,
      '${entry.key} input = ${emit['input']} expected ${entry.value}',
    );
  }
  stdout.writeln('OK 声明: examOngoing/examOngoingCount 等四组四计数与 emit 绑定');
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: dart verify_v2_0_1_38_exam_flow.dart <plugin-version-dir>',
    );
    exitCode = 64;
    return;
  }
  final pluginDir = Directory(args.single);
  final package = await PluginPackage.fromDirectory(pluginDir);
  final plugin = package.toExternalPlugin();
  final dirName = pluginDir.absolute.path
      .replaceAll('\\', '/')
      .split('/')
      .lastWhere((segment) => segment.isNotEmpty);
  _expect(
    plugin.manifest.version == dirName,
    'manifest version ${plugin.manifest.version} 与目录 $dirName 不一致',
  );

  final document = _flowDocument(package);
  _checkDeclaration(document);
  final productionFlow = DeclarativeFlow.fromDocument(document, _flowId);
  final clockedFlow = DeclarativeFlow.fromDocument(
    _withInjectedClock(document),
    _flowId,
  );

  // 1) 真实制品、真实时钟：只取与当前时刻无关的稳定边界。
  final stable = [
    _exam(
      'future',
      examDate: '2035-06-01',
      startTime: '09:00',
      endTime: '10:40',
    ),
    _exam('past', examDate: '2001-01-02', startTime: '09:00', endTime: '10:40'),
    _exam('pastNoTime', examDate: '2001-01-03'),
    _exam('noDate', startTime: '09:00', endTime: '10:40'),
  ];
  final stableOut = await _runExamFlow(
    flow: productionFlow,
    plugin: plugin,
    vars: _vars(stable),
  );
  _checkVector(
    '真实时钟稳定边界',
    stableOut,
    expected: {
      'ongoing': [],
      'upcoming': [],
      'pending': ['noDate'],
      'finished': ['pastNoTime', 'past'],
    },
    nextId: 'future',
    allIds: ['future', 'past', 'pastNoTime', 'noDate'],
  );

  // 2) 四组齐全：前/中/后、缺时间、无效时间、缺日期，并检查组内顺序。
  const nowText = '2026-12-25T14:00:00';
  final matrix = [
    _exam('A', examDate: '2026-12-25', startTime: '09:00', endTime: '10:40'),
    _exam('B', examDate: '2026-12-25', startTime: '13:30', endTime: '15:10'),
    _exam('C', examDate: '2026-12-25', startTime: '16:00', endTime: '17:40'),
    _exam('D', examDate: '2026-12-26', startTime: '09:00', endTime: '10:40'),
    _exam('E', examDate: '2026-12-25'),
    _exam('F', examDate: '2026-12-25', startTime: '12:00', endTime: '11:00'),
    _exam('G', examDate: '2026-12-25', startTime: '13:00', endTime: ''),
    _exam('H', examDate: '2026-12-27', startTime: '25:00', endTime: '26:00'),
    _exam('I', startTime: '10:00', endTime: '11:40'),
    _exam('J', examDate: '2026-12-24', startTime: '19:00', endTime: '20:40'),
    _exam('K', examDate: '2026-12-24'),
  ];
  final matrixOut = await _runExamFlow(
    flow: clockedFlow,
    plugin: plugin,
    vars: _vars(matrix, nowIso: nowText),
  );
  _checkVector(
    '四组派生与组内顺序',
    matrixOut,
    expected: {
      'ongoing': ['B'],
      'upcoming': ['D'],
      'pending': ['E', 'F', 'G', 'H', 'I'],
      'finished': ['A', 'J', 'K'],
    },
    nextId: 'C',
    allIds: ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K'],
  );
  final matrixUpcoming = _groupRows(matrixOut, 'upcoming').first;
  _expect(
    matrixUpcoming['dayText'] == '1 天后',
    '明天考试角标 = ${matrixUpcoming['dayText']}',
  );
  _expect(
    (matrixOut['nextExamCourse'] ?? '') == '合成课程C',
    'nextExamCourse = ${matrixOut['nextExamCourse']}',
  );
  _expect(
    (matrixOut['nextExamCountdown'] ?? '') == '还有 2 小时',
    'nextExamCountdown = ${matrixOut['nextExamCountdown']}',
  );
  _expect(
    (matrixOut['nextExamStartsAt'] ?? '') == '2026-12-25T16:00:00.000',
    'nextExamStartsAt = ${matrixOut['nextExamStartsAt']}',
  );
  stdout.writeln('OK 最近一场考试: 仅 upcoming 组、按 startsAt 最早，并从组内移除');

  // 3) 边界：now==start、now==end、end<=start、缺 end、秒级/1 位小时时刻、跨自然日。
  final boundary = [
    _exam('P', examDate: '2026-12-25', startTime: '13:50', endTime: '15:00'),
    _exam('Q', examDate: '2026-12-25', startTime: '13:00', endTime: '14:00'),
    _exam('R', examDate: '2026-12-25', startTime: '14:00', endTime: '14:00'),
    _exam('S', examDate: '2026-12-25', startTime: '13:55', endTime: ''),
    _exam(
      'T',
      examDate: '2026-12-25',
      startTime: '14:00:30',
      endTime: '15:00:00',
    ),
    _exam('U', examDate: '2026-12-25', startTime: '9:05', endTime: '9:50'),
    _exam('V', examDate: '2026-12-24', startTime: '23:59', endTime: ''),
    _exam('W', examDate: '2026-12-26', startTime: '08:00', endTime: '09:40'),
    _exam('X', examDate: '2026-12-27', startTime: '08:00', endTime: '09:40'),
  ];
  final boundaryOut = await _runExamFlow(
    flow: clockedFlow,
    plugin: plugin,
    vars: _vars(boundary, nowIso: nowText),
  );
  _checkVector(
    '开始/结束边界',
    boundaryOut,
    expected: {
      'ongoing': ['P', 'T'],
      'upcoming': ['X'],
      'pending': ['S', 'R'],
      'finished': ['Q', 'U', 'V'],
    },
    nextId: 'W',
    allIds: ['P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X'],
  );
  stdout.writeln(
    'OK 边界: 起点含入 ongoing、终点不含入 ongoing、end<=start 归 pending、'
    '时刻只取时分（秒被忽略，与 ExamPhase 正则一致）',
  );

  // 4) 空与单组：空考试不产生任何记录，空分组仍输出空数组与 0 计数。
  final emptyOut = await _runExamFlow(
    flow: clockedFlow,
    plugin: plugin,
    vars: _vars(const [], nowIso: nowText),
  );
  _checkVector(
    '空考试',
    emptyOut,
    expected: const {},
    nextId: '',
    allIds: const [],
  );
  _expect(emptyOut['hasAnyExam'] == false, '空考试 hasAnyExam 应为 false');
  _expect(emptyOut['examOngoing'] is List, '空考试 examOngoing 应为数组');
  _expect(emptyOut['examOngoingCount'] == 0, '空考试 examOngoingCount 应为 0');
  stdout.writeln('OK 空考试: 四组均为空数组且计数为 0');

  final onlyUpcomingOut = await _runExamFlow(
    flow: clockedFlow,
    plugin: plugin,
    vars: _vars([
      _exam('X1', examDate: '2026-12-26', startTime: '09:00', endTime: '10:40'),
      _exam('X2', examDate: '2026-12-27', startTime: '09:00', endTime: '10:40'),
    ], nowIso: nowText),
  );
  _checkVector(
    '仅即将开始',
    onlyUpcomingOut,
    expected: {
      'ongoing': [],
      'upcoming': ['X2'],
      'pending': [],
      'finished': [],
    },
    nextId: 'X1',
    allIds: ['X1', 'X2'],
  );

  // 5) 学期范围隔离：范围过滤后仍按同一套状态分组，计数与列表一致。
  final scoped = await _runExamFlow(
    flow: clockedFlow,
    plugin: plugin,
    storedScope: '2025-2026-2',
    vars: {
      ..._vars([
        _exam(
          'S1',
          examDate: '2026-12-25',
          startTime: '13:30',
          endTime: '15:10',
        ),
        _exam(
          'S2',
          examDate: '2026-12-26',
          startTime: '09:00',
          endTime: '10:40',
          semesterId: '2025-2026-2',
        ),
        _exam(
          'S3',
          examDate: '2026-12-28',
          startTime: '09:00',
          endTime: '10:40',
          semesterId: '2025-2026-2',
        ),
      ], nowIso: nowText),
      'semesters': [
        {
          'id': '2026-2027-1',
          'name': '2026-2027学年第一学期',
          'startDate': '2026-08-31',
          'totalWeeks': 20,
        },
        {
          'id': '2025-2026-2',
          'name': '2025-2026学年第二学期',
          'startDate': '2026-02-23',
          'totalWeeks': 20,
        },
      ],
    },
  );
  _expect(
    (scoped['examSemesterOptions'] as List).length == 3,
    '学期范围选项应为「全部考试」+2 个学期',
  );
  _expect(
    (scoped['examSemesterScope'] ?? '') == '2025-2026-2',
    '学期范围应保留已存储范围，实际 ${scoped['examSemesterScope']}',
  );
  _checkVector(
    '学期范围',
    scoped,
    expected: {
      'ongoing': [],
      'upcoming': ['S3'],
      'pending': [],
      'finished': [],
    },
    nextId: 'S2',
    allIds: ['S2', 'S3'],
  );

  stdout.writeln('OK verify_v2_0_1_38_exam_flow');
}
