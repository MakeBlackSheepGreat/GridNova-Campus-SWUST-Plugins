// 0.1.53 后端验证：成绩范围流（只列有成绩的学期、失效回退、范围内原序、
// 绩点/均分/学分文本、失败数与课程数），全离线。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_53_flows.dart <0.1.53-dir>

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
    throw StateError('0.1.53 成绩范围流不应发起网络请求');
  }
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
}) async {
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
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

Map<String, dynamic> _readJson(Directory dir, String name) {
  final text = File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync();
  return jsonDecode(text) as Map<String, dynamic>;
}

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

/// 三个学期：两个有成绩、一个没有；另有一条无学期记录（军训）。
List<Map<String, Object?>> _grades() => [
  {
    'courseName': '高等数学',
    'semesterId': '2026-2027-1',
    'credit': 5.0,
    'score': 88,
    'gradePoint': 3.8,
    'passed': true,
    'courseType': '必修',
    'nature': '必修',
  },
  {
    'courseName': '线性代数',
    'semesterId': '2026-2027-1',
    'credit': 3.0,
    'score': 55,
    'gradePoint': 0.0,
    'passed': false,
    'courseType': '必修',
    'nature': '必修',
  },
  {
    'courseName': '大学英语',
    'semesterId': '2025-2026-2',
    'credit': 4.0,
    'score': 82,
    'passed': true,
    'courseType': '限选',
    'nature': '限选',
  },
  {
    'courseName': '体育（一）',
    'semesterId': '2025-2026-2',
    'credit': 1.0,
    'score': 75,
    'passed': true,
    'courseType': '必修',
    'nature': '必修',
  },
  {
    'courseName': '军训',
    'semesterId': '',
    'credit': 1.0,
    'score': null,
    'scoreText': '通过',
    'passed': true,
  },
];

List<Map<String, Object?>> _semesters() => [
  {
    'id': '2026-2027-1',
    'name': '2026-2027学年第一学期',
    'startDate': '2026-09-01',
  },
  {
    'id': '2025-2026-2',
    'name': '2025-2026学年第二学期',
    'startDate': '2026-02-22',
  },
  {
    // 没有成绩记录：不应出现在范围选项里。
    'id': '2026-2027-2',
    'name': '2026-2027学年第二学期',
    'startDate': '2027-02-22',
  },
];

Map<String, Object?> _vars({String scope = ''}) => {
  'grades': _grades(),
  'semesters': _semesters(),
  'gradeSemesterScope': scope,
};

List<String> _rowNames(Map<String, Object> out) => [
  for (final row in (out['gradeScopeRows'] as List).cast<Map>())
    '${row['courseName']}',
];

List<String> _optionValues(Map<String, Object> out) => [
  for (final row in (out['gradeScopeOptions'] as List).cast<Map>())
    '${row['value']}',
];

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_53_flows.dart <0.1.53-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.53', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.any((feature) => feature.contains('成绩范围与统计')),
    'features 缺少本轮标签：$features',
  );

  final flowIds = [for (final key in (flows['flows'] as Map).keys) '$key'];
  for (final flowId in flowIds) {
    DeclarativeFlow.fromDocument(flows, flowId);
  }
  _expect(flowIds.contains('gradeScope'), '缺少 gradeScope 流程');
  _expect(flowIds.length >= 35, '流程数 = ${flowIds.length}');
  stdout.writeln(
    'OK 声明：版本 0.1.53、hostRange 1.6.0、${flowIds.length} 条 flow 全部可解析',
  );

  // 链式基线：传入第二个参数（0.1.52 目录）时，除新增 gradeScope 外必须逐字节同源。
  if (args.length >= 2) {
    final baseFlows = _readJson(Directory(args[1]), 'flows.json');
    final base = (baseFlows['flows'] as Map).cast<String, dynamic>();
    final current = (flows['flows'] as Map).cast<String, dynamic>();
    final added = current.keys.toSet().difference(base.keys.toSet());
    _expect(added.length == 1 && added.single == 'gradeScope', '新增 flow = $added');
    for (final entry in base.entries) {
      _expect(
        jsonEncode(entry.value) == jsonEncode(current[entry.key]),
        '${entry.key} 与 0.1.52 不一致',
      );
    }
    stdout.writeln('OK 链式基线：34 条既有 flow 与 0.1.52 完全一致，仅新增 gradeScope');
  }

  final flow = DeclarativeFlow.fromDocument(flows, 'gradeScope');

  // ── 默认范围：全部，行序保持宿主原序，含无学期记录 ──
  final all = await _run(flow, vars: _vars());
  final options = _optionValues(all);
  _expect(
    options.join('|') == '|2026-2027-1|2025-2026-2',
    '范围选项（只含有成绩的学期、开学日倒序）= $options',
  );
  final labels = [
    for (final row in (all['gradeScopeOptions'] as List).cast<Map>())
      '${row['label']}',
  ];
  _expect(labels.first == '全部修读记录', '首项文案 = ${labels.first}');
  _expect(
    labels[1] == '2026-2027学年第一学期',
    '学期标题 = ${labels[1]}',
  );
  _expect(all['gradeScopeId'] == '', '默认范围 id = ${all['gradeScopeId']}');
  _expect(all['gradeScopeLabel'] == '全部修读记录', '默认范围标题 = ${all['gradeScopeLabel']}');
  _expect(
    _rowNames(all).join('|') == '高等数学|线性代数|大学英语|体育（一）|军训',
    '全部范围行序 = ${_rowNames(all)}',
  );
  _expect(all['gradeScopeCount'] == 5, '全部条数 = ${all['gradeScopeCount']}');
  _expect(all['gradeScopeFailedCount'] == 1, '全部不及格数 = ${all['gradeScopeFailedCount']}');
  stdout.writeln(
    'OK 默认范围：选项只含 2 个有成绩学期（开学日倒序）、首项「全部修读记录」、'
    '5 行保持原序（含无学期记录）',
  );

  // ── 失效范围：回退全部，不能拿旧 id 继续过滤 ──
  final stale = await _run(flow, vars: _vars(scope: '2026-2027-2'));
  _expect(stale['gradeScopeId'] == '', '失效范围 id = ${stale['gradeScopeId']}');
  _expect(stale['gradeScopeLabel'] == '全部修读记录', '失效范围标题 = ${stale['gradeScopeLabel']}');
  _expect(stale['gradeScopeCount'] == 5, '失效范围条数 = ${stale['gradeScopeCount']}');
  final bogus = await _run(flow, vars: _vars(scope: 'not-a-semester'));
  _expect(bogus['gradeScopeId'] == '', '未知范围 id = ${bogus['gradeScopeId']}');
  _expect(bogus['gradeScopeRows'] is List, '未知范围行 = ${bogus['gradeScopeRows']}');
  stdout.writeln('OK 失效范围：无成绩学期与未知 id 都回退「全部修读记录」');

  // ── 指定学期：原序、统计文本、失败数与课程数 ──
  final first = await _run(flow, vars: _vars(scope: '2026-2027-1'));
  _expect(first['gradeScopeId'] == '2026-2027-1', '范围 id = ${first['gradeScopeId']}');
  _expect(
    first['gradeScopeLabel'] == '2026-2027学年第一学期',
    '范围标题 = ${first['gradeScopeLabel']}',
  );
  _expect(
    _rowNames(first).join('|') == '高等数学|线性代数',
    '学期范围行序 = ${_rowNames(first)}',
  );
  _expect(first['gradeScopeCount'] == 2, '学期条数 = ${first['gradeScopeCount']}');
  _expect(first['gradeScopeFailedCount'] == 1, '学期不及格数 = ${first['gradeScopeFailedCount']}');
  // 高数 88→3.8×5，线代 55→0 不计入学分绩点：19/5 = 3.8。
  _expect(first['gradeScopeGpaText'] == '3.80', '绩点 = ${first['gradeScopeGpaText']}');
  // (88×5 + 55×3) / 8 = 75.625 → 75.6。
  _expect(
    first['gradeScopeWeightedText'] == '75.6',
    '加权均分 = ${first['gradeScopeWeightedText']}',
  );
  _expect(
    first['gradeScopeRequiredGpaText'] == '3.80',
    '必修绩点 = ${first['gradeScopeRequiredGpaText']}',
  );
  _expect(
    first['gradeScopeRequiredCredit'] == 5.0,
    '必修学分 = ${first['gradeScopeRequiredCredit']}',
  );
  _expect(first['gradeScopeTotalCreditText'] == '8.0', '需修 = ${first['gradeScopeTotalCreditText']}');
  _expect(first['gradeScopeEarnedCreditText'] == '5.0', '已修 = ${first['gradeScopeEarnedCreditText']}');
  _expect(first['gradeScopeStatsFailedCount'] == 1, '统计失败数 = ${first['gradeScopeStatsFailedCount']}');
  _expect(first['gradeScopeCourseCount'] == 2, '统计课程数 = ${first['gradeScopeCourseCount']}');
  stdout.writeln(
    'OK 指定学期：2 行原序、绩点 3.80 / 加权 75.6 / 必修 3.80、'
    '需修 8.0 / 已修 5.0、失败 1 门、课程 2 门',
  );

  final second = await _run(flow, vars: _vars(scope: '2025-2026-2'));
  _expect(
    _rowNames(second).join('|') == '大学英语|体育（一）',
    '第二学期行序 = ${_rowNames(second)}',
  );
  _expect(second['gradeScopeCount'] == 2, '第二学期条数 = ${second['gradeScopeCount']}');
  _expect(second['gradeScopeFailedCount'] == 0, '第二学期不及格 = ${second['gradeScopeFailedCount']}');
  _expect(second['gradeScopeGpaText'] == '3.06', '第二学期绩点 = ${second['gradeScopeGpaText']}');
  _expect(second['gradeScopeWeightedText'] == '80.6', '第二学期均分 = ${second['gradeScopeWeightedText']}');
  _expect(second['gradeScopeEarnedCreditText'] == '5.0', '第二学期已修 = ${second['gradeScopeEarnedCreditText']}');
  stdout.writeln('OK 第二学期：2 行原序、绩点 3.06 / 加权 80.6、不及格 0');

  // ── 空快照：不抛错，给空选项与 0 文本 ──
  final empty = await _run(flow, vars: const {
    'grades': <Object?>[],
    'semesters': <Object?>[],
    'gradeSemesterScope': '2026-2027-1',
  });
  _expect((empty['gradeScopeOptions'] as List).length == 1, '空快照选项 = ${empty['gradeScopeOptions']}');
  _expect(empty['gradeScopeId'] == '', '空快照范围 = ${empty['gradeScopeId']}');
  _expect(empty['gradeScopeCount'] == 0, '空快照条数 = ${empty['gradeScopeCount']}');
  _expect(empty['gradeScopeGpaText'] == '0.00', '空快照绩点 = ${empty['gradeScopeGpaText']}');
  stdout.writeln('OK 空快照：只有「全部修读记录」，条数 0、绩点 0.00，不发网络');

  // 缺变量时也不能抛：append_list/default_var 已兜底。
  final missing = await _run(flow, vars: const {});
  _expect(missing['gradeScopeCount'] == 0, '缺变量条数 = ${missing['gradeScopeCount']}');
  _expect(missing['gradeScopeOptions'] is List, '缺变量选项 = ${missing['gradeScopeOptions']}');
  stdout.writeln('OK 缺变量：grades/semesters/scope 全缺时仍返回空结果');

  stdout.writeln(
    'ALL PASS 0.1.53 后端：成绩范围选项（只含有成绩学期）/ 失效回退 / 原序 / 统计文本',
  );
}
