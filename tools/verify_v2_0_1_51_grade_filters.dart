// 0.1.51 成绩筛选联动验证：不及格 → 类型 → 关键词，分布/计数/逐课说明随筛选变化。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_51_grade_filters.dart <0.1.51-dir>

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
    throw StateError('成绩筛选不应发起网络请求');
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

/// 合成 10 门：必修/限选/任选/体育齐全，含 55/45/58 三条 passed=false 与一条文字成绩。
List<Map<String, Object?>> _rows() => [
  _row('高等数学', '必修', '学科基础', 88, true, credit: 5.0, point: 4.5),
  _row('线性代数', '必修', '学科基础', 55, false, credit: 3.0, point: 0.0),
  _row('体育（一）', '必修', '通识', 75, true, credit: 1.0, point: 2.5),
  _row('大学英语', '限选', '通识', 82, true, credit: 4.0, point: 3.5),
  _row('创新实践', '任选', '素拓', 90, true, credit: 1.0, point: 4.8),
  _row('数据结构', '必修', '学科基础', 45, false, credit: 4.0, point: 0.0),
  {
    'courseName': '大学物理',
    'courseType': '必修',
    'nature': '学科基础',
    'credit': 3.0,
    'score': null,
    'scoreText': '不及格',
    'gradePoint': null,
    'passed': false,
    'isDegree': false,
  },
  _row('概率论', '必修', '学科基础', 66, true, credit: 3.0, point: 1.5),
  _row('程序设计', '任选', '素拓', 58, false, credit: 2.0, point: 0.0),
  _row('体育（二）', '必修', '通识', 60, true, credit: 1.0, point: 1.0),
  // 反例 1：课名含「必修」，但 courseType+nature 是任选 → 不能被「必修」命中。
  _row('必修导论', '选修', '任选', 80, true, credit: 2.0, point: 3.0),
  // 反例 2：courseType 是「体育」，课名不含「体育」→ 不能被「体育」命中。
  _row('篮球', '体育', '通识', 77, true, credit: 1.0, point: 2.8),
];

Map<String, Object?> _row(
  String name,
  String type,
  String nature,
  num score,
  bool passed, {
  num credit = 2.0,
  num point = 2.0,
}) => {
  'courseName': name,
  'courseType': type,
  'nature': nature,
  'credit': credit,
  'score': score,
  'gradePoint': point,
  'passed': passed,
  'isDegree': false,
};

int _sum(Map<String, Object> out) =>
    (out['anBucket90'] as int) +
    (out['anBucket80'] as int) +
    (out['anBucket70'] as int) +
    (out['anBucket60'] as int) +
    (out['anBucketFail'] as int) +
    (out['anNonNumeric'] as int);

List<String> _names(Map<String, Object> out) => [
  for (final row in (out['gradeFilteredRows'] as List).cast<Map>())
    '${row['courseName']}',
];

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_51_grade_filters.dart <0.1.51-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.51', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  _expect(
    (manifest['features'] as List).length <= 20,
    'features = ${(manifest['features'] as List).length}',
  );
  stdout.writeln('OK 声明：版本 0.1.51、hostRange 1.6.0、features ≤ 20');

  final flowDoc = (flows['flows'] as Map)['setGradeFilters'] as Map?;
  _expect(flowDoc != null, 'flows.json 缺少 setGradeFilters');
  final steps = (flowDoc!['steps'] as List).cast<Map>();
  final ids = [for (final step in steps) step['id']];
  for (final id in const [
    'sgfFailed',
    'sgfTypeKind',
    'sgfTypeName',
    'sgfQuery',
    'sgfAnalysis',
    'sgfCount',
  ]) {
    _expect(ids.contains(id), '缺少步骤 $id');
  }
  _expect(
    ids.indexOf('sgfFailed') < ids.indexOf('sgfTypeKind') &&
        ids.indexOf('sgfTypeKind') < ids.indexOf('sgfTypeName') &&
        ids.indexOf('sgfTypeName') < ids.indexOf('sgfQuery') &&
        ids.indexOf('sgfQuery') < ids.indexOf('sgfAnalysis'),
    '筛选顺序必须为 不及格 → 类型 → 关键词 → 分析：$ids',
  );
  final failed = steps.firstWhere((step) => step['id'] == 'sgfFailed');
  _expect(failed['field'] == 'passed', 'sgfFailed.field = ${failed['field']}');
  _expect(
    failed['equalsVar'] == 'gradeFailValue' && failed['optionalVars'] == true,
    'sgfFailed 必须用 equalsVar + optionalVars 做「全部」中性态',
  );
  final typeKind = steps.firstWhere((step) => step['id'] == 'sgfTypeKind');
  final typeFields = (typeKind['fields'] as List).cast<String>();
  _expect(
    typeFields.length == 2 &&
        typeFields.contains('courseType') &&
        typeFields.contains('nature') &&
        !typeFields.contains('courseName'),
    'sgfType.fields = $typeFields',
  );
  _expect(
    typeKind['containsVar'] == 'gradeTypeKindToken' &&
        typeKind['optionalVars'] == true,
    'sgfTypeKind 必须用 containsVar + optionalVars',
  );
  final typeName = steps.firstWhere((step) => step['id'] == 'sgfTypeName');
  _expect(
    typeName['field'] == 'courseName' &&
        typeName['containsVar'] == 'gradeTypeNameToken' &&
        typeName['optionalVars'] == true,
    'sgfTypeName 必须是 courseName + containsVar + optionalVars',
  );
  final query = steps.firstWhere((step) => step['id'] == 'sgfQuery');
  _expect(
    query['field'] == 'courseName' &&
        query['containsVar'] == 'gradeQuerySafe' &&
        query['trimVar'] == true &&
        query['optionalVars'] == true,
    'sgfQuery 必须是 courseName 包含关键词且去掉首尾空白',
  );
  _expect(
    !ids.any((id) => '${id}'.contains('Trend')),
    '本流程不应写趋势变量：$ids',
  );
  _expect(ids.contains('sgfSortRows'), '缺少排序步骤 sgfSortRows');
  _expect(
    ids.indexOf('sgfQuery') < ids.indexOf('sgfSortRows') &&
        ids.indexOf('sgfSortRows') < ids.indexOf('sgfAnalysis'),
    '排序必须夹在关键词之后、分析之前（v5.1.1 的 take(5) 取排序后的前 5 条）：$ids',
  );
  final sortStep = steps.firstWhere((step) => step['id'] == 'sgfSortRows');
  final sortKey = (sortStep['keys'] as List).single as Map;
  _expect(
    sortKey['fieldVar'] == 'gradeSortField' &&
        sortKey['order'] == 'desc' &&
        sortKey['kind'] == 'number',
    'sgfSortRows 键 = $sortKey',
  );
  final analysis = steps.firstWhere((step) => step['id'] == 'sgfAnalysis');
  _expect(
    analysis['input'] == 'gradeFilteredRowsSorted',
    'sgfAnalysis.input = ${analysis['input']}（必须取排序后的筛选结果）',
  );
  stdout.writeln(
    'OK 形状：不及格→类型（courseType+nature / 课程名两个互斥可选谓词）→关键词→排序→分析；'
    '全部/空关键词用 optionalVars 中性化；排序键由 gradeSort 变量给出；不碰趋势变量',
  );

  final flow = DeclarativeFlow.fromDocument(flows, 'setGradeFilters');
  final rows = _rows();

  Future<Map<String, Object>> run({
    Object? onlyFailed,
    Object? type,
    Object? query,
    Object? sort,
  }) => _run(
    flow,
    vars: {
      'gradeDegreeRows': rows,
      if (onlyFailed != null) 'gradeOnlyFailed': onlyFailed,
      if (type != null) 'gradeType': type,
      if (query != null) 'gradeQuery': query,
      if (sort != null) 'gradeSort': sort,
    },
  );

  // ── 默认态：三个条件都没给，等价「全部」 ──
  final all = await run();
  _expect(all['gradeFilteredCount'] == 12, '默认 count = ${all['gradeFilteredCount']}');
  _expect(_sum(all) == 12, '默认分布合计 = ${_sum(all)}');
  _expect((all['gradeExplanations'] as List).isNotEmpty, '默认应有逐课说明');
  stdout.writeln('OK 中性态：不传筛选变量时 12 门全保留，分布合计 12');

  // ── 只看不及格（G-45） ──
  final failedOnly = await run(onlyFailed: true);
  _expect(
    _names(failedOnly).toSet().containsAll(['线性代数', '数据结构', '大学物理', '程序设计']),
    '不及格集合 = ${_names(failedOnly)}',
  );
  _expect(failedOnly['gradeFilteredCount'] == 4, '不及格 count = ${failedOnly['gradeFilteredCount']}');
  _expect(_sum(failedOnly) == 4, '不及格分布合计 = ${_sum(failedOnly)}');
  _expect(
    !_names(failedOnly).contains('高等数学'),
    '不及格模式不应包含通过课程',
  );
  stdout.writeln(
    'OK G-45：只看不及格保留 4 门（分数/文字两条口径都在内），分布合计同步为 4',
  );

  // ── 类型（G-44）：体育看课程名，其余看 courseType+nature ──
  final pe = await run(type: '体育');
  _expect(
    _names(pe).toSet().containsAll(['体育（一）', '体育（二）']) &&
        _names(pe).length == 2,
    '体育 = ${_names(pe)}',
  );
  // 反例 2：courseType=体育、课名不含体育的「篮球」不能被「体育」命中。
  _expect(!_names(pe).contains('篮球'), '体育不应按 courseType 命中：${_names(pe)}');
  final required = await run(type: '必修');
  // v5.1.1 的「必修」只看 courseType+nature：体育课在教务里也是必修，
  // 所以这里会命中共 7 门（含两门体育），与基准一致。
  _expect(
    _names(required).length == 7 && _names(required).contains('概率论'),
    '必修 = ${_names(required)}',
  );
  // 反例 1：课名含「必修」但 nature 是任选，不能被「必修」命中。
  _expect(
    !_names(required).contains('必修导论'),
    '必修不应匹配课名里的「必修」字样：${_names(required)}',
  );
  final elective = await run(type: '任选');
  _expect(
    _names(elective).toSet().containsAll(['创新实践', '程序设计', '必修导论']) &&
        _names(elective).length == 3,
    '任选 = ${_names(elective)}',
  );
  final limited = await run(type: '限选');
  _expect(_names(limited).join(',') == '大学英语', '限选 = ${_names(limited)}');
  stdout.writeln(
    'OK G-44：体育按课程名（2 门）、必修 7 门（含教务标必修的体育）、'
    '限选 1 门、任选 3 门；课名含「必修」的任选课、courseType=体育但课名不含体育的课'
    '都不会误命中',
  );

  // ── 关键词（G-46 第三段） ──
  final math = await run(query: '数学');
  _expect(_names(math).join(',') == '高等数学', '关键词 = ${_names(math)}');
  final spaced = await run(query: ' 体育 ');
  _expect(_names(spaced).length == 2, '带空白关键词 = ${_names(spaced)}');
  stdout.writeln('OK 关键词：课程名包含匹配，首尾空白不影响结果');

  // ── 叠加：不及格 → 必修 → 关键词 ──
  final stacked = await run(onlyFailed: true, type: '必修', query: '数据');
  _expect(_names(stacked).join(',') == '数据结构', '叠加结果 = ${_names(stacked)}');
  final stacked2 = await run(onlyFailed: true, type: '必修');
  _expect(
    _names(stacked2).length == 3,
    '不及格+必修 = ${_names(stacked2)}',
  );
  _expect(_sum(stacked2) == 3, '叠加分布合计 = ${_sum(stacked2)}');
  stdout.writeln('OK G-46：三段叠加按 不及格→类型→关键词 顺序执行，分布与计数同步');

  // ── 空结果：体育 + 只看不及格 ──
  final empty = await run(onlyFailed: true, type: '体育');
  _expect(empty['gradeFilteredCount'] == 0, '空结果 count = ${empty['gradeFilteredCount']}');
  _expect(_sum(empty) == 0, '空结果分布合计 = ${_sum(empty)}');
  _expect((empty['gradeExplanations'] as List).isEmpty, '空结果不应有逐课说明');
  stdout.writeln('OK 空结果：体育+只看不及格给出 0 条，分布与逐课说明一起归零');

  // ── 逐课说明只取筛选后前 5 条 ──
  final explanations = (all['gradeExplanations'] as List).cast<Map>();
  _expect(explanations.length <= 5, '逐课说明 = ${explanations.length}');
  final explained = [for (final row in explanations) '${row['courseName']}'];
  _expect(
    explained.every(_names(all).contains),
    '逐课说明只能来自筛选结果：$explained',
  );
  stdout.writeln('OK 逐课口径：说明最多 5 条且全部来自当前筛选结果');

  // ── 排序：列表与「前 5 条」逐课说明必须用同一个有序序列，分布不受排序影响 ──
  List<num> numbers(Map<String, Object> out, String field) => [
    for (final row in (out['gradeFilteredRows'] as List).cast<Map>())
      (row[field] as num?) ?? -1,
  ];
  bool nonIncreasing(List<num> values) {
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[i - 1]) return false;
    }
    return true;
  }

  final unsorted = await run();
  _expect(
    _names(unsorted).first == '高等数学',
    '默认排序应保持原顺序：${_names(unsorted)}',
  );
  final byScore = await run(sort: 'score');
  _expect(nonIncreasing(numbers(byScore, 'score')), '按成绩排序 = ${numbers(byScore, 'score')}');
  _expect(_names(byScore).first == '创新实践', '成绩最高应排第一：${_names(byScore)}');
  final byCredit = await run(sort: 'credit');
  _expect(nonIncreasing(numbers(byCredit, 'credit')), '按学分排序 = ${numbers(byCredit, 'credit')}');
  _expect(_names(byCredit).first == '高等数学', '学分最高应排第一：${_names(byCredit)}');
  final byGpa = await run(sort: 'gpa');
  _expect(nonIncreasing(numbers(byGpa, 'gradePoint')), '按绩点排序 = ${numbers(byGpa, 'gradePoint')}');
  _expect(_names(byGpa).first == '创新实践', '绩点最高应排第一：${_names(byGpa)}');

  final sortedExplanations = (byScore['gradeExplanations'] as List).cast<Map>();
  _expect(
    '${sortedExplanations.first['courseName']}' == _names(byScore).first,
    '逐课说明第一条必须等于排序后的第一条：'
    '${sortedExplanations.first['courseName']} vs ${_names(byScore).first}',
  );
  for (final bucket in const [
    'anBucket90',
    'anBucket80',
    'anBucket70',
    'anBucket60',
    'anBucketFail',
    'anNonNumeric',
  ]) {
    _expect(
      byScore[bucket] == unsorted[bucket] && byGpa[bucket] == unsorted[bucket],
      '分布不应受排序影响：$bucket ${byScore[bucket]}/${byGpa[bucket]}/${unsorted[bucket]}',
    );
  }
  stdout.writeln(
    'OK 排序：默认保持原序，学分/成绩/绩点均降序；逐课说明第一条跟随排序后的首条，'
    '六个分布桶与排序无关',
  );

  // ── 重算输入必须是最新学期：先跑 setGradeSemester，再把它的 gradeDegreeRows 交给筛选 ──
  final scopeSteps = ((flows['flows'] as Map)['setGradeSemester'] as Map)['steps']
      as List;
  final scopeIds = [for (final step in scopeSteps.cast<Map>()) '${step['id']}'];
  _expect(
    scopeIds.indexOf('sg47DegreeMatch') < scopeIds.indexOf('sg47EmitRows'),
    'setGradeSemester 必须先 degree_match 再 emit gradeDegreeRows：$scopeIds',
  );
  final scopeFlow = DeclarativeFlow.fromDocument(flows, 'setGradeSemester');
  Future<Map<String, Object>> switchTo(String scope) => _run(
    scopeFlow,
    vars: {
      'semesters': const [
        {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-20'},
        {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-08-31'},
      ],
      'grades': _twoSemesterGrades(),
      'exams': const <Object?>[],
      'planCourses': const <Object?>[],
      'planDegreeCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'gradeSemesterScope': scope,
    },
    storage: {'grade_semester_scope': scope},
  );

  final latest = await switchTo('2026-2027-1');
  final latestRows = (latest['gradeDegreeRows'] as List).cast<Map>();
  _expect(latestRows.length == 3, '最新学期行数 = ${latestRows.length}');
  final latestFiltered = await _run(
    flow,
    vars: {
      'gradeDegreeRows': latestRows,
      'gradeOnlyFailed': true,
      'gradeType': '全部',
      'gradeQuery': '',
    },
  );
  _expect(
    latestFiltered['gradeFilteredCount'] == 2,
    '最新学期不及格计数 = ${latestFiltered['gradeFilteredCount']}',
  );
  _expect(
    _names(latestFiltered).toSet().containsAll(['最新学期低分一', '最新学期低分二']),
    '最新学期不及格明细 = ${_names(latestFiltered)}',
  );
  _expect(
    !_names(latestFiltered).any((name) => name.startsWith('旧学期')),
    '筛选不能串到旧学期：${_names(latestFiltered)}',
  );
  _expect(
    latestFiltered['gradeFilteredCount'] != latest['gradeFilteredCount'],
    '联动后计数应等于筛选结果，而不是学期范围计数',
  );

  final older = await switchTo('2025-2026-2');
  final olderFiltered = await _run(
    flow,
    vars: {
      'gradeDegreeRows': older['gradeDegreeRows'],
      'gradeOnlyFailed': true,
    },
  );
  _expect(
    olderFiltered['gradeFilteredCount'] == 1 &&
        _names(olderFiltered).join(',') == '旧学期低分',
    '切回旧学期后筛选 = ${_names(olderFiltered)}',
  );
  stdout.writeln(
    'OK 重算输入：setGradeSemester 先 degree_match 再 emit，'
    'setGradeFilters 只吃最新学期的 gradeDegreeRows；切学期后计数/明细同步换范围',
  );

  stdout.writeln('ALL PASS verify_v2_0_1_51_grade_filters');
}

/// 两个学期各 3/2 门的合成成绩，用于验证「切学期后筛选输入跟着换」。
List<Map<String, Object?>> _twoSemesterGrades() => [
  _semesterRow('最新学期正常', '2026-2027-1', 88, true),
  _semesterRow('最新学期低分一', '2026-2027-1', 55, false),
  _semesterRow('最新学期低分二', '2026-2027-1', 45, false),
  _semesterRow('旧学期正常', '2025-2026-2', 70, true),
  _semesterRow('旧学期低分', '2025-2026-2', 50, false),
];

Map<String, Object?> _semesterRow(
  String name,
  String semesterId,
  num score,
  bool passed,
) => {
  'courseName': name,
  'semesterId': semesterId,
  'courseType': '必修',
  'nature': '学科基础',
  'credit': 2.0,
  'score': score,
  'gradePoint': score >= 60 ? 2.0 : 0.0,
  'passed': passed,
};

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
