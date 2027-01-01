// 0.1.49 成绩分析口径验证：分布/逐课口径取筛选结果，趋势与最近对比取全部成绩。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_49_flows.dart <0.1.49-dir>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('成绩分析不应发起网络请求');
  }
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
  Map<String, String> storage = const {},
}) async {
  final store = MemoryPluginStorage();
  for (final entry in storage.entries) {
    await store.write(_pluginId, entry.key, entry.value);
  }
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: store,
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return result.outputs;
}

/// 15 门成绩：2026-2027-1 有 10 门，2025-2026-2 有 5 门。
///
/// 筛选学期内刻意让「分布不及格（score<60）」与「教务 passed=false」不一致：
/// 55 分 `passed=false` 计入两者；58 分 `passed=true` 只计入分布不及格档。
List<Map<String, Object?>> _grades() => [
  for (var index = 0; index < 8; index++)
    {
      'courseName': '本学期$index',
      'semesterId': '2026-2027-1',
      'credit': 2.0 + index * 0.5,
      'score': 60 + index * 4,
      'gradePoint': 1.0 + index * 0.4,
      'courseType': '必修',
      'passed': true,
    },
  {
    'courseName': '不及格记录',
    'semesterId': '2026-2027-1',
    'credit': 2.0,
    'score': 55.0,
    'gradePoint': 0.5,
    'courseType': '必修',
    'passed': false,
  },
  {
    'courseName': '文字合格低分',
    'semesterId': '2026-2027-1',
    'credit': 2.0,
    'score': 58.0,
    'gradePoint': 0.8,
    'courseType': '必修',
    'passed': true,
  },
  for (var index = 0; index < 5; index++)
    {
      'courseName': '上学年$index',
      'semesterId': '2025-2026-2',
      'credit': 3.0,
      'score': 70 + index * 3,
      'gradePoint': 2.0 + index * 0.3,
      'courseType': '必修',
      'passed': true,
    },
];

const List<Map<String, Object?>> _semesters = [
  {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-20'},
  {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-08-31'},
];

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: verify_v2_0_1_49_flows.dart <0.1.49-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  _expect(manifest['version'] == '0.1.49', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.5.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  _checkShape(flows);
  stdout.writeln('OK 流程形状：两条成绩流程都拆出 scoped 分析，趋势/对比读全部成绩');

  final refresh = DeclarativeFlow.fromDocument(flows, 'refreshAcademics');
  final scoped = await _run(
    refresh,
    vars: {
      'semesters': _semesters,
      'grades': _grades(),
      'exams': const <Object?>[],
      'planCourses': const <Object?>[],
      'planDegreeCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'gradeSemesterScope': '2026-2027-1',
    },
    storage: const {'grade_semester_scope': '2026-2027-1'},
  );
  _expect(
    scoped['gradeFilteredCount'] == 10,
    'gradeFilteredCount = ${scoped['gradeFilteredCount']}',
  );
  final bucketSum = _sum([
    scoped['anBucket90'],
    scoped['anBucket80'],
    scoped['anBucket70'],
    scoped['anBucket60'],
    scoped['anBucketFail'],
    scoped['anNonNumeric'],
  ]);
  _expect(bucketSum == 10, '分布合计 = $bucketSum（应等于筛选后 10 条）');
  // 不及格联动：分布不及格档按分数 <60，教务不及格按 passed 字段，两者口径不同
  // 但都必须只统计筛选结果。
  _expect(scoped['anBucketFail'] == 2, 'anBucketFail = ${scoped['anBucketFail']}');
  final failedGrades = (scoped['failedGrades'] as List).cast<Map>();
  _expect(
    failedGrades.length == 1,
    'failedGrades = ${failedGrades.map((row) => row['courseName']).join(',')}',
  );
  _expect(
    scoped['statsFailedCount'] == 1,
    'statsFailedCount = ${scoped['statsFailedCount']}',
  );
  _expect(
    failedGrades.length == scoped['statsFailedCount'],
    '不及格列表长度与统计门数不一致：${failedGrades.length} vs ${scoped['statsFailedCount']}',
  );
  _expect(scoped['anTrendCount'] == 2, 'anTrendCount = ${scoped['anTrendCount']}（应为全部 2 个学期）');
  _expect(
    '${scoped['gradeRecentGpaLine']}'.contains('→'),
    'gradeRecentGpaLine = ${scoped['gradeRecentGpaLine']}',
  );
  final explanations = (scoped['gradeExplanations'] as List).cast<Map>();
  _expect(explanations.length <= 5, 'gradeExplanations = ${explanations.length}');
  final scopedNames = _grades()
      .where((grade) => grade['semesterId'] == '2026-2027-1')
      .map((grade) => '${grade['courseName']}')
      .toSet();
  _expect(
    explanations.every((row) => scopedNames.contains('${row['courseName']}')),
    '逐课口径应只含筛选后的课程：${explanations.map((row) => row['courseName']).join(',')}',
  );
  _expect(
    explanations.every((row) => !'${row['courseName']}'.startsWith('上学年')),
    '逐课口径不应混入其他学期：${explanations.map((row) => row['courseName']).join(',')}',
  );
  stdout.writeln(
    'OK 筛选口径：分布合计 10、标题计数 10、逐课口径 5 条内且只含本学期；'
    '不及格档 2 门（分数口径）与统计不及格 1 门（passed 口径）各自只统计筛选结果；'
    '趋势 2 个学期且最近对比非空',
  );

  final scopeFlow = DeclarativeFlow.fromDocument(flows, 'setGradeSemester');
  final switched = await _run(
    scopeFlow,
    vars: {
      'semesters': _semesters,
      'grades': _grades(),
      'gradeSemesterScope': '2026-2027-1',
    },
    storage: const {'grade_semester_scope': '2026-2027-1'},
  );
  _expect(switched['gradeSemesterScope'] == '2026-2027-1', '切换范围 = ${switched['gradeSemesterScope']}');
  _expect(
    switched['gradeFilteredCount'] == 10,
    '切学期后计数 = ${switched['gradeFilteredCount']}',
  );
  _expect(switched['anBucketFail'] == 2, '切学期后不及格档 = ${switched['anBucketFail']}');
  _expect(
    switched['statsFailedCount'] == 1,
    '切学期后统计不及格 = ${switched['statsFailedCount']}',
  );
  _expect(switched['anTrendCount'] == 2, '切学期后趋势学期数 = ${switched['anTrendCount']}');
  stdout.writeln('OK 切学期：分布与不及格随筛选变化，趋势仍保留全部学期');
}

void _checkShape(Map<String, Object?> flows) {
  final document = (flows['flows'] as Map).cast<String, Object?>();
  for (final entry in const {
    'refreshAcademics': 'an',
    'setGradeSemester': 'sg43Analysis',
  }.entries) {
    final steps = ((document[entry.key] as Map)['steps'] as List).cast<Map>();
    final analysis = steps.firstWhere((step) => step['id'] == entry.value);
    _expect(analysis['input'] == 'grades', '${entry.value}.input = ${analysis['input']}');
    final scoped = steps.firstWhere(
      (step) => step['id'] == '${entry.value}Scoped',
      orElse: () => throw StateError('${entry.key} 缺少 ${entry.value}Scoped'),
    );
    _expect(scoped['input'] == 'gradesInScope', '${entry.value}Scoped.input = ${scoped['input']}');
    _expect(
      scoped['saveExplanationsAs'] == 'gradeExplanations',
      '逐课口径必须取筛选结果',
    );
  }

  // 分布桶 emit 必须指向 scoped 变量；stats*/sim*/failedGrades 的 emit 必须原样保留。
  const scopedEmits = {
    'refreshAcademics': {
      'e11': 'anScopedBucket90',
      'e12': 'anScopedBucket80',
      'e13': 'anScopedBucket70',
      'e14': 'anScopedBucket60',
      'e15': 'anScopedBucketFail',
      'e16': 'anScopedNonNumeric',
    },
    'setGradeSemester': {
      'sg43Emit10': 'anScopedBucket90',
      'sg43Emit11': 'anScopedBucket80',
      'sg43Emit12': 'anScopedBucket70',
      'sg43Emit13': 'anScopedBucket60',
      'sg43Emit14': 'anScopedBucketFail',
      'sg43Emit15': 'anScopedNonNumeric',
    },
  };
  const preservedEmits = {
    'refreshAcademics': {
      'e5': 'statsEarnedCreditText',
      'e6': 'statsFailedCount',
      'e7': 'statsCourseCount',
      'e8': 'simGpa',
      'e9': 'simCredits',
      'e10': 'simCreditsText',
      'e900': 'failedGrades',
    },
    'setGradeSemester': {
      'sg43Emit4': 'statsEarnedCreditText',
      'sg43Emit5': 'statsFailedCount',
      'sg43Emit6': 'statsCourseCount',
      'sg43Emit7': 'simGpa',
      'sg43Emit8': 'simCredits',
      'sg43Emit9': 'simCreditsText',
      'sg43Emit18': 'failedGrades',
    },
  };
  for (final entry in scopedEmits.entries) {
    final steps = ((document[entry.key] as Map)['steps'] as List).cast<Map>();
    for (final emit in entry.value.entries) {
      final step = steps.firstWhere(
        (item) => item['id'] == emit.key,
        orElse: () => throw StateError('${entry.key} 缺少 ${emit.key}'),
      );
      _expect(
        step['op'] == 'emit' && step['input'] == emit.value,
        '${entry.key}.${emit.key} 应 emit ${emit.value}，实际 ${step['input']}',
      );
      final saveAs = step['saveAs'];
      _expect(
        !'${saveAs}'.startsWith('anScoped'),
        '${entry.key}.${emit.key}.saveAs 不应写成中间变量 $saveAs',
      );
    }
    for (final emit in preservedEmits[entry.key]!.entries) {
      final step = steps.firstWhere(
        (item) => item['id'] == emit.key,
        orElse: () => throw StateError('${entry.key} 缺少 ${emit.key}'),
      );
      _expect(
        step['op'] == 'emit' && step['input'] == emit.value,
        '${entry.key}.${emit.key} 应保持 emit ${emit.value}，实际 ${step['input']}',
      );
    }
    // 分布桶由 scoped 分析产出后，不应再有 emit 直接读全量桶。
    for (final step in steps) {
      if (step['op'] != 'emit') continue;
      _expect(
        !const {
          'anBucket90',
          'anBucket80',
          'anBucket70',
          'anBucket60',
          'anBucketFail',
          'anNonNumeric',
        }.contains(step['input']),
        '${entry.key}.${step['id']} 仍 emit 全量分布变量 ${step['input']}',
      );
    }
  }
}

double _sum(List<Object?> values) => values.fold<double>(
  0,
  (total, value) => total + (value is num ? value.toDouble() : 0),
);

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
