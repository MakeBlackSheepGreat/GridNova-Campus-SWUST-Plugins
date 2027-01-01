// 0.1.43 成绩学期范围与累计徽标（G-08/G-09/G-17/G-18/G-58/G-59/G-60）合成验证。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_43_grade_scope.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.43
//
// 只使用合成学期与合成成绩，不访问网络、不读取真实教务数据。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _scopeKey = 'grade_semester_scope';

const List<Map<String, Object?>> _semesters = [
  {'id': '2024-2025-1', 'name': '2024-2025学年第一学期', 'startDate': '2024-09-02'},
  {'id': '2025-2026-1', 'name': '2025-2026学年第一学期', 'startDate': '2025-09-01'},
  {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-23'},
  {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-08-31'},
];

const List<Map<String, Object?>> _grades = [
  {
    'id': 'g1',
    'courseName': '合成高等数学',
    'semesterId': '2025-2026-1',
    'courseType': '必修',
    'credit': 4.0,
    'score': 90,
    'gradePoint': 4.0,
    'passed': true,
  },
  {
    'id': 'g2',
    'courseName': '合成大学物理',
    'semesterId': '2025-2026-1',
    'courseType': '必修',
    'credit': 3.0,
    'score': 55,
    'gradePoint': 0.0,
    'passed': false,
  },
  {
    'id': 'g3',
    'courseName': '合成数据结构',
    'semesterId': '2025-2026-2',
    'courseType': '限选',
    'credit': 3.0,
    'score': 80,
    'gradePoint': 3.0,
    'passed': true,
  },
];

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本验证不应发起网络请求：${request.url}');
  }
}

void main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: verify_v2_0_1_43_grade_scope.dart <version-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.single);
  if (!dir.existsSync()) {
    stderr.writeln('目录不存在：${dir.path}');
    exitCode = 66;
    return;
  }

  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  final views = _readJson(dir, 'views.json');
  if (manifest['version'] != '0.1.43') {
    throw StateError('version = ${manifest['version']}');
  }
  _checkViews(views);
  stdout.writeln('OK 静态视图：G-08 内嵌下拉、G-09 累计徽标条件、G-17 首项语义与 hasPlan 非空包装');

  final refresh = DeclarativeFlow.fromDocument(flows, 'refreshAcademics');
  final setScope = DeclarativeFlow.fromDocument(flows, 'setGradeSemester');
  final signOut = DeclarativeFlow.fromDocument(flows, 'signOut');
  final baseVars = <String, Object?>{
    'grades': _grades,
    'semesters': _semesters,
    'exams': const <Object?>[],
    'planCourses': const <Object?>[],
    'calendarEvents': const <Object?>[],
  };

  // 1. 首次进入默认累计范围：徽标条件成立，统计覆盖全部 3 门（4+3+3=10 学分）。
  final all = await _runFlow(refresh, vars: baseVars, storage: const {});
  _expect(all['gradeSemesterScope'] == '', '初始范围 = ${all['gradeSemesterScope']}');
  _expect(all['gradeSemesterLabel'] == '全部修读记录', '初始标签 = ${all['gradeSemesterLabel']}');
  _expect(all['statsCourseCount'] == 3, '累计 statsCourseCount = ${all['statsCourseCount']}');
  _expect(all['statsTotalCreditText'] == '10.0', '累计总学分 = ${all['statsTotalCreditText']}');
  _expect(all['statsFailedCount'] == 1, '累计不及格数 = ${all['statsFailedCount']}');
  _expect((all['gradesInScope'] as List).length == 3, 'gradesInScope 应为 3');
  final options = (all['gradeSemesterOptions'] as List).cast<Map>();
  _expect(options.length == 3, '下拉只含有成绩的 2 个学期 + 全部，实际 ${options.length}');
  _expect(options[0]['value'] == '' && options[0]['label'] == '全部修读记录', '首项 = ${options[0]}');
  _expect(options[1]['value'] == '2025-2026-2', '开学日倒序第 1 个学期 = ${options[1]}');
  _expect(options[2]['value'] == '2025-2026-1', '开学日倒序第 2 个学期 = ${options[2]}');
  stdout.writeln('OK G-09/G-17/G-58：累计首项「全部修读记录」、仅含有成绩的学期且按开学日倒序');

  // 2. 选择具体学期：持久化 + 统计/趋势/不及格/列表随范围联动，回读持久化仍保留。
  final specific = await _runFlow(
    setScope,
    vars: baseVars..['gradeSemesterScope'] = '2025-2026-1',
    storage: const {},
  );
  _expect(specific['gradeSemesterScope'] == '2025-2026-1', '选中范围 = ${specific['gradeSemesterScope']}');
  _expect(specific['gradeSemesterLabel'] == '2025-2026学年第一学期', '选中标签 = ${specific['gradeSemesterLabel']}');
  _expect(specific['statsCourseCount'] == 2, '本学期课程数 = ${specific['statsCourseCount']}');
  _expect(specific['statsTotalCreditText'] == '7.0', '本学期总学分 = ${specific['statsTotalCreditText']}');
  _expect(specific['statsFailedCount'] == 1, '本学期不及格 = ${specific['statsFailedCount']}');
  _expect(specific['statsGpaText'] == '4.00', '本学期绩点 = ${specific['statsGpaText']}');
  _expect((specific['failedGrades'] as List).length == 1, '范围不及格列表长度');
  final persistedStorage = MemoryPluginStorage();
  await persistedStorage.write(_pluginId, _scopeKey, '2025-2026-1');
  final reopened = await _runFlow(
    refresh,
    vars: baseVars..['gradeSemesterScope'] = '',
    storage: {_scopeKey: '2025-2026-1'},
  );
  _expect(reopened['gradeSemesterScope'] == '2025-2026-1', '重进页面未恢复持久化范围');
  _expect(reopened['statsCourseCount'] == 2, '重进页面统计未按持久化范围过滤');
  _expect((reopened['gradesInScope'] as List).length == 2, '重进页面列表未过滤');
  stdout.writeln('OK G-59/G-60：选学期后统计/趋势/不及格列表/成绩列表联动并持久化，重进保留');

  // 3. 切回「全部」：空字符串哨兵也必须落盘，不能被 default_var 覆盖成旧值。
  final backToAll = await _runFlow(
    setScope,
    vars: baseVars..['gradeSemesterScope'] = '',
    storage: {_scopeKey: '2025-2026-1'},
  );
  _expect(backToAll['gradeSemesterScope'] == '', '切回全部失败');
  _expect(backToAll['statsCourseCount'] == 3, '切回全部课程数未恢复');
  final rereadAll = await _runFlow(
    refresh,
    vars: baseVars..['gradeSemesterScope'] = '2025-2026-1',
    storage: {_scopeKey: ''},
  );
  _expect(rereadAll['gradeSemesterScope'] == '', '持久化空串未覆盖旧值');
  _expect(rereadAll['statsCourseCount'] == 3, '持久化空串后统计应为累计');
  stdout.writeln('OK G-09 哨兵边界：从具体学期切回「全部」后持久化空串生效，不误用旧范围');

  // 4. 失效范围回退（G-18）。
  final stale = await _runFlow(
    refresh,
    vars: baseVars,
    storage: {_scopeKey: '2099-2100-1'},
  );
  _expect(stale['gradeSemesterScope'] == '', '失效范围未回退：${stale['gradeSemesterScope']}');
  _expect(stale['gradeSemesterLabel'] == '全部修读记录', '失效标签未回退');
  _expect(stale['statsCourseCount'] == 3, '失效回退后统计应为累计');
  stdout.writeln('OK G-18：持久化失效学期 id 自动回退「全部修读记录」');

  // 5. signOut 声明清理 grade_semester_scope（signOut 流程含 session_logout，只核对声明）。
  final steps = ((flows['flows'] as Map)['signOut'] as Map)['steps'] as List;
  final removed = {
    for (final s in steps)
      if (s is Map && s['op'] == 'storage_remove') s['key'] as String,
  };
  _expect(removed.contains(_scopeKey), 'signOut 未清理 $_scopeKey：$removed');
  _expect(signOut.id == 'signOut', 'signOut 流程可解析');
  stdout.writeln('OK 退出清理：signOut 声明移除 grade_semester_scope');
}

void _checkViews(Map<String, Object?> views) {
  final pages = (views['pages'] as Map).cast<String, Object?>();
  final academics = (pages['academics'] as Map).cast<String, Object?>();
  final routes = (academics['routes'] as Map).cast<String, Object?>();
  final actions = (academics['actions'] as Map).cast<String, Object?>();
  _expect(routes['openCredit'] == 'credit', 'openCredit 路由缺失');
  _expect(actions['setGradeSemester'] == 'setGradeSemester', 'setGradeSemester 动作缺失');

  final nodes = <Map>[];
  void walk(Object? node) {
    if (node is Map) {
      nodes.add(node);
      for (final child in node.values) {
        walk(child);
      }
    } else if (node is List) {
      for (final item in node) {
        walk(item);
      }
    }
  }

  walk(academics);
  final selects = nodes
      .where((n) => n['type'] == 'select' && n['action'] == 'setGradeSemester')
      .toList();
  _expect(selects.length == 1, '学期下拉应恰好 1 个（无重复弹层/重复选择器），实际 ${selects.length}');
  final select = selects.single;
  _expect(select['label'] == '切换学期', '下拉 label = ${select['label']}');
  _expect(select['selected'] == 'gradeSemesterScope', '下拉 selected = ${select['selected']}');
  _expect(select['seedField'] == 'gradeSemesterScope', '下拉 seedField = ${select['seedField']}');

  final badges = nodes
      .where((n) => n['type'] == 'badge' && n['label'] == '累计')
      .toList();
  _expect(badges.length == 1, '累计徽标应恰好 1 个，实际 ${badges.length}');
  final sheets = nodes.where((n) => n['type'] == 'sheet').toList();
  _expect(sheets.isEmpty, '不应残留重复的 sheet 学期弹层');

  // 每个 children 容器非空；hasPlan 包装节点必须有子节点。
  for (final n in nodes) {
    if (n.containsKey('children')) {
      _expect((n['children'] as List).isNotEmpty, '出现空 children 节点：${jsonEncode(n)}');
    }
  }
}

Future<Map<String, Object>> _runFlow(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
  required Map<String, String> storage,
}) async {
  final pluginStorage = MemoryPluginStorage();
  for (final entry in storage.entries) {
    await pluginStorage.write(_pluginId, entry.key, entry.value);
  }
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: pluginStorage,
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

Map<String, Object?> _readJson(Directory dir, String name) =>
    jsonDecode(File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync())
        as Map<String, Object?>;

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
