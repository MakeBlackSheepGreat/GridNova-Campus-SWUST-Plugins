// 0.1.57 成绩页 API 契约校验（独立 validator，不改 .56 生成物与 UI 验证器）：
// 复用 0.1.56 flows 的 setGradeFilters / gradeScope / gradeInsights / refreshCredit，
// 确认成绩 UI 需要的筛选计数、空结果、排序、范围选项/回退/统计、试算文案与 N 门
// 口径、要求行文本都可直接消费；并校验 setGradeFilters 追加的 7 个成绩行派生字段
// （retakeTag57/courseTypeTag57/degreeTag57/cardBorder57/scoreRaw57/
// scoreTextRaw57/hasScoreSuffix57）与原有展示字段（scoreDisplay/scoreTone/metaLine）
// 共存。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_57_grade_api.dart <0.1.57-dir>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

const List<String> _baseRowKeys = [
  'id',
  'courseName',
  'courseCode',
  'semesterId',
  'score',
  'scoreText',
  'scoreDisplay',
  'scoreTone',
  'metaLine',
  'credit',
  'gradePoint',
  'courseType',
  'nature',
  'passed',
  'isDegree',
];

const List<String> _derivedRowKeys = [
  'retakeTag57',
  'courseTypeTag57',
  'degreeTag57',
  'cardBorder57',
  'scoreRaw57',
  'scoreTextRaw57',
  'hasScoreSuffix57',
];

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('成绩 API 校验不应发起网络请求');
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
  final text = File(
    '${dir.path}${Platform.pathSeparator}$name',
  ).readAsStringSync();
  return jsonDecode(text) as Map<String, dynamic>;
}

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

Map<String, Object?> _row(
  String name, {
  required String type,
  required num credit,
  num? score,
  num? point,
  required bool passed,
  String semester = '',
  String? nature,
  String? scoreText,
}) => {
  'id': '$name-$semester',
  'courseName': name,
  'courseCode': '',
  'courseType': type,
  'nature': nature ?? type,
  'credit': credit,
  'score': score,
  'scoreText': scoreText,
  // 与宿主 plugin_data_snapshot._grade 同口径的展示字段。
  'scoreDisplay': scoreText ?? score?.toString() ?? '--',
  'scoreTone': !passed
      ? 'danger'
      : score == null
      ? 'onSurface'
      : score >= 85
      ? 'success'
      : score >= 70
      ? 'accent'
      : 'warning',
  'metaLine': [
    if (type.isNotEmpty) type,
    '${credit.toDouble() == credit.toInt() ? credit.toInt() : credit} 学分',
    if (point != null) '绩点 $point',
  ].join(' · '),
  'gradePoint': point,
  'passed': passed,
  'isDegree': false,
  'semesterId': semester,
};

/// 8 门：必修 6、限选 1、任选 1；不及格 4 门（含大学物理 56）。
List<Map<String, Object?>> _grades() => [
  _row(
    '高等数学',
    type: '必修',
    credit: 5,
    score: 92,
    point: 4.2,
    passed: true,
    semester: '2026-2027-1',
  ),
  _row(
    '线性代数',
    type: '必修',
    credit: 3,
    score: 55,
    point: 0,
    passed: false,
    semester: '2026-2027-1',
  ),
  _row(
    '大学英语',
    type: '限选',
    credit: 4,
    score: 84,
    point: 3.4,
    passed: true,
    semester: '2025-2026-2',
  ),
  _row(
    '大学物理',
    type: '必修',
    credit: 3,
    score: 56,
    point: 0,
    passed: false,
    semester: '2026-2027-1',
  ),
  _row(
    '数据结构',
    type: '必修',
    credit: 4,
    score: 45,
    point: 0,
    passed: false,
    semester: '2026-2027-1',
  ),
  _row(
    '体育（一）',
    type: '必修',
    credit: 1,
    score: 77,
    point: 2.7,
    passed: true,
    semester: '2025-2026-2',
  ),
  _row(
    '概率论',
    type: '必修',
    credit: 3,
    score: 66,
    point: 1.6,
    passed: true,
    semester: '2025-2026-2',
  ),
  _row('程序设计', type: '任选', credit: 2, score: 58, point: 0, passed: false),
];

/// 行派生字段夹具：重修 + 学位课 + 非数值成绩、以及不及格数字成绩各一条。
List<Map<String, Object?>> _decorRows() => [
  {
    ..._row(
      '重修课程',
      type: '必修',
      credit: 2,
      score: null,
      passed: true,
      nature: '重修',
      scoreText: '优',
    ),
    'isDegree': true,
  },
  _row('普通课程', type: '限选', credit: 3, score: 45, passed: false, nature: '正常修读'),
  // 只有主键的极简行：验证 path 缺省走 default，不抛 FLOW_EXTRACT_NOT_FOUND。
  {'courseName': '极简行', 'passed': true},
];

List<String> _names(Map<String, Object> out) => [
  for (final row in (out['gradeFilteredRows'] as List).cast<Map>())
    '${row['courseName']}',
];

int _bucketSum(Map<String, Object> out) =>
    (out['anBucket90'] as int) +
    (out['anBucket80'] as int) +
    (out['anBucket70'] as int) +
    (out['anBucket60'] as int) +
    (out['anBucketFail'] as int) +
    (out['anNonNumeric'] as int);

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: verify_v2_0_1_57_grade_api.dart <0.1.57-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  _expect(manifest['version'] == '0.1.57', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.7.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final flowIds = [for (final key in (flows['flows'] as Map).keys) '$key'];
  for (final flowId in flowIds) {
    DeclarativeFlow.fromDocument(flows, flowId);
  }
  _expect(flowIds.length >= 36, '流程数 = ${flowIds.length}');
  stdout.writeln(
    'OK 声明：版本 0.1.57、hostRange 1.7.0、${flowIds.length} 条 flow 可解析',
  );

  // ── 构建结构：sgfDecorate57 的位置、输入输出与字段清单 ──
  final features = (manifest['features'] as List).cast<String>();
  _expect(
    features.isNotEmpty && features.length <= 20,
    'features 数量 = ${features.length}',
  );
  _expect(
    features.every((item) => item.isNotEmpty && item.length <= 80),
    'features 存在空项或超过 80 字',
  );
  _expect(
    features.any((item) => item.contains('成绩行标签、边框与分数后缀')),
    'features 缺少 0.1.57 成绩行条目',
  );
  final setGradeSteps =
      (((flows['flows'] as Map)['setGradeFilters'] as Map)['steps'] as List)
          .cast<Map>();
  final decorateIndices = [
    for (var i = 0; i < setGradeSteps.length; i++)
      if (setGradeSteps[i]['id'] == 'sgfDecorate57') i,
  ];
  final sortIndices = [
    for (var i = 0; i < setGradeSteps.length; i++)
      if (setGradeSteps[i]['id'] == 'sgfSortRows') i,
  ];
  final analysisIndices = [
    for (var i = 0; i < setGradeSteps.length; i++)
      if (setGradeSteps[i]['id'] == 'sgfAnalysis') i,
  ];
  final emitIndices = [
    for (var i = 0; i < setGradeSteps.length; i++)
      if (setGradeSteps[i]['id'] == 'sgfEmitRows') i,
  ];
  _expect(
    decorateIndices.length == 1,
    'sgfDecorate57 数量 = ${decorateIndices.length}',
  );
  _expect(sortIndices.length == 1, 'sgfSortRows 数量 = ${sortIndices.length}');
  _expect(
    analysisIndices.length == 1,
    'sgfAnalysis 数量 = ${analysisIndices.length}',
  );
  _expect(emitIndices.length == 1, 'sgfEmitRows 数量 = ${emitIndices.length}');
  final decorateIndex = decorateIndices.single;
  _expect(
    decorateIndex == sortIndices.single + 1 &&
        decorateIndex < analysisIndices.single &&
        decorateIndex < emitIndices.single,
    'sgfDecorate57 应紧跟 sgfSortRows 并位于 sgfAnalysis/sgfEmitRows 之前',
  );
  final decorateStep = setGradeSteps[decorateIndex];
  _expect(
    decorateStep['op'] == 'map_records' &&
        decorateStep['input'] == 'gradeFilteredRowsSorted' &&
        decorateStep['saveAs'] == 'gradeFilteredRows57',
    'sgfDecorate57 的 op/input/saveAs 不符合契约',
  );
  final emitStep = setGradeSteps[emitIndices.single];
  _expect(
    emitStep['input'] == 'gradeFilteredRows57',
    'sgfEmitRows 未消费 gradeFilteredRows57：${emitStep['input']}',
  );
  final decorateFields = (decorateStep['fields'] as Map)
      .cast<String, Object?>();
  for (final key in [..._baseRowKeys, ..._derivedRowKeys]) {
    _expect(decorateFields.containsKey(key), 'sgfDecorate57 缺少字段 $key');
  }
  _expect(
    decorateFields.length == _baseRowKeys.length + _derivedRowKeys.length,
    'sgfDecorate57 字段数 = ${decorateFields.length}',
  );
  stdout.writeln(
    'OK 构建结构：manifest features 合规、sgfDecorate57 紧跟 sgfSortRows、'
    '保留 15 个原字段并追加 7 个派生字段、sgfEmitRows 消费 gradeFilteredRows57',
  );

  // ── setGradeFilters：筛选/计数/空结果/排序 ──
  final filters = DeclarativeFlow.fromDocument(flows, 'setGradeFilters');
  Future<Map<String, Object>> filter({
    Object? onlyFailed,
    Object? type,
    Object? query,
    Object? sort,
  }) => _run(
    filters,
    vars: {
      'gradeDegreeRows': _grades(),
      if (onlyFailed != null) 'gradeOnlyFailed': onlyFailed,
      if (type != null) 'gradeType': type,
      if (query != null) 'gradeQuery': query,
      if (sort != null) 'gradeSort': sort,
    },
  );

  final all = await filter();
  _expect(
    all['gradeFilteredCount'] == 8,
    '默认计数 = ${all['gradeFilteredCount']}',
  );
  _expect(_bucketSum(all) == 8, '默认分布合计 = ${_bucketSum(all)}');

  final failed = await filter(onlyFailed: true);
  _expect(
    failed['gradeFilteredCount'] == 4,
    '不及格计数 = ${failed['gradeFilteredCount']}',
  );
  _expect(
    _names(failed).join('|') == '线性代数|大学物理|数据结构|程序设计',
    '不及格行序 = ${_names(failed)}',
  );

  final required = await filter(type: '必修');
  _expect(
    required['gradeFilteredCount'] == 6,
    '必修计数 = ${required['gradeFilteredCount']}',
  );

  final query = await filter(query: ' 大学 ');
  _expect(
    query['gradeFilteredCount'] == 2,
    '关键词计数 = ${query['gradeFilteredCount']}',
  );
  _expect(_names(query).join('|') == '大学英语|大学物理', '关键词行 = ${_names(query)}');

  final stacked = await filter(onlyFailed: true, type: '必修');
  _expect(
    stacked['gradeFilteredCount'] == 3,
    '叠加计数 = ${stacked['gradeFilteredCount']}',
  );

  final empty = await filter(onlyFailed: true, type: '体育');
  _expect(
    empty['gradeFilteredCount'] == 0,
    '空结果计数 = ${empty['gradeFilteredCount']}',
  );
  _expect(_bucketSum(empty) == 0, '空结果分布 = ${_bucketSum(empty)}');
  _expect((empty['gradeFilteredRows'] as List).isEmpty, '空结果应无行');

  final byScore = await filter(sort: 'score');
  _expect(_names(byScore).first == '高等数学', '按分数首行 = ${_names(byScore).first}');
  final byCredit = await filter(sort: 'credit');
  _expect(
    _names(byCredit).first == '高等数学',
    '按学分首行 = ${_names(byCredit).first}',
  );
  stdout.writeln(
    'OK setGradeFilters：8 门→不及格 4（大学物理在内）→必修 6→关键词「大学」2→'
    '叠加 3→空结果 0 且分布归零；按分数/学分降序首行高数',
  );

  // ── setGradeFilters 行派生字段：0.1.57 成绩行契约 ──
  Map<String, Object?> rowOf(Map<String, Object> out, String name) {
    for (final row in (out['gradeFilteredRows'] as List).cast<Map>()) {
      if ('${row['courseName']}' == name) {
        return Map<String, Object?>.from(row);
      }
    }
    _expect(false, '缺少成绩行 $name');
    return const <String, Object?>{};
  }

  for (final row in (all['gradeFilteredRows'] as List).cast<Map>()) {
    final missing = [
      for (final key in [..._baseRowKeys, ..._derivedRowKeys])
        if (!row.containsKey(key)) key,
    ];
    _expect(missing.isEmpty, '成绩行缺字段：$missing');
  }

  final math = rowOf(all, '高等数学');
  _expect(math['retakeTag57'] == '', '高数重修标签 = ${math['retakeTag57']}');
  _expect(
    math['courseTypeTag57'] == '必修',
    '高数类型标签 = ${math['courseTypeTag57']}',
  );
  _expect(math['degreeTag57'] == '', '高数学位标签 = ${math['degreeTag57']}');
  _expect(math['cardBorder57'] == 'surface', '高数边框 = ${math['cardBorder57']}');
  _expect(math['scoreRaw57'] == 92, '高数原始分 = ${math['scoreRaw57']}');
  _expect(math['scoreTextRaw57'] == '', '高数原始文本 = ${math['scoreTextRaw57']}');
  _expect(
    math['hasScoreSuffix57'] == '1',
    '高数后缀 = ${math['hasScoreSuffix57']}',
  );
  _expect(math['scoreDisplay'] == '92', '高数展示分 = ${math['scoreDisplay']}');
  _expect(math['scoreTone'] == 'success', '高数色调 = ${math['scoreTone']}');
  _expect(
    math['metaLine'] is String && '${math['metaLine']}'.startsWith('必修'),
    '高数信息行',
  );

  final failedRow = rowOf(all, '大学物理');
  _expect(
    failedRow['cardBorder57'] == 'danger',
    '不及格边框 = ${failedRow['cardBorder57']}',
  );
  _expect(
    failedRow['hasScoreSuffix57'] == '1',
    '不及格后缀 = ${failedRow['hasScoreSuffix57']}',
  );
  _expect(
    failedRow['scoreDisplay'] == '56',
    '不及格展示分 = ${failedRow['scoreDisplay']}',
  );
  _expect(rowOf(all, '线性代数')['retakeTag57'] == '', '正常修读无重修标签');

  final decorated = await _run(
    filters,
    vars: {'gradeDegreeRows': _decorRows()},
  );
  final retake = rowOf(decorated, '重修课程');
  _expect(retake['retakeTag57'] == '重修', '重修标签 = ${retake['retakeTag57']}');
  _expect(retake['degreeTag57'] == '学位课', '学位课标签 = ${retake['degreeTag57']}');
  _expect(
    retake['courseTypeTag57'] == '必修',
    '重修类型标签 = ${retake['courseTypeTag57']}',
  );
  _expect(
    retake['cardBorder57'] == 'surface',
    '通过行边框 = ${retake['cardBorder57']}',
  );
  _expect(retake['scoreRaw57'] == null, '非数值原始分 = ${retake['scoreRaw57']}');
  _expect(
    retake['scoreTextRaw57'] == '优',
    '非数值原始文本 = ${retake['scoreTextRaw57']}',
  );
  _expect(
    retake['hasScoreSuffix57'] == '',
    '非数值无后缀 = ${retake['hasScoreSuffix57']}',
  );
  _expect(retake['scoreDisplay'] == '优', '非数值展示 = ${retake['scoreDisplay']}');
  _expect(retake['scoreTone'] == 'onSurface', '非数值色调 = ${retake['scoreTone']}');

  final plain = rowOf(decorated, '普通课程');
  _expect(plain['retakeTag57'] == '', '普通课程无重修标签 = ${plain['retakeTag57']}');
  _expect(plain['degreeTag57'] == '', '普通课程非学位 = ${plain['degreeTag57']}');
  _expect(
    plain['cardBorder57'] == 'danger',
    '普通课程边框 = ${plain['cardBorder57']}',
  );
  _expect(
    plain['hasScoreSuffix57'] == '1',
    '普通课程后缀 = ${plain['hasScoreSuffix57']}',
  );
  _expect(plain['scoreRaw57'] == 45, '普通课程原始分 = ${plain['scoreRaw57']}');
  _expect(
    plain['scoreTextRaw57'] == '',
    '普通课程原始文本 = ${plain['scoreTextRaw57']}',
  );

  final minimal = rowOf(decorated, '极简行');
  _expect(minimal['retakeTag57'] == '', '极简行重修标签 = ${minimal['retakeTag57']}');
  _expect(
    minimal['courseTypeTag57'] == '',
    '极简行类型标签 = ${minimal['courseTypeTag57']}',
  );
  _expect(minimal['degreeTag57'] == '', '极简行学位标签 = ${minimal['degreeTag57']}');
  _expect(
    minimal['cardBorder57'] == 'surface',
    '极简行边框 = ${minimal['cardBorder57']}',
  );
  _expect(minimal['scoreRaw57'] == null, '极简行原始分 = ${minimal['scoreRaw57']}');
  _expect(
    minimal['scoreTextRaw57'] == '',
    '极简行原始文本 = ${minimal['scoreTextRaw57']}',
  );
  _expect(
    minimal['hasScoreSuffix57'] == '',
    '极简行后缀 = ${minimal['hasScoreSuffix57']}',
  );
  _expect(
    minimal['scoreDisplay'] == '',
    '极简行展示兜底 = ${minimal['scoreDisplay']}',
  );
  stdout.writeln(
    'OK setGradeFilters 行字段：重修/学位/类型标签、不及格 danger 边框、'
    '数字成绩后缀 1 与非数值成绩空后缀并存、极简行缺键走默认，展示字段原样保留',
  );

  // ── gradeScope：只含有成绩学期、失效回退、范围内原序与统计 ──
  final scopeFlow = DeclarativeFlow.fromDocument(flows, 'gradeScope');
  final semesters = [
    {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-09-01'},
    {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-22'},
    {'id': '2026-2027-2', 'name': '2026-2027学年第二学期', 'startDate': '2027-02-22'},
  ];
  final scopeDefault = await _run(
    scopeFlow,
    vars: {
      'grades': _grades(),
      'semesters': semesters,
      'gradeSemesterScope': '',
    },
  );
  final optionValues = [
    for (final row in (scopeDefault['gradeScopeOptions'] as List).cast<Map>())
      '${row['value']}',
  ];
  _expect(
    optionValues.join('|') == '|2026-2027-1|2025-2026-2',
    '范围选项 = $optionValues',
  );
  _expect(
    scopeDefault['gradeScopeCount'] == 8,
    '全部条数 = ${scopeDefault['gradeScopeCount']}',
  );

  final stale = await _run(
    scopeFlow,
    vars: {
      'grades': _grades(),
      'semesters': semesters,
      'gradeSemesterScope': '2026-2027-2',
    },
  );
  _expect(stale['gradeScopeId'] == '', '失效范围回退 = ${stale['gradeScopeId']}');
  _expect(
    stale['gradeScopeCount'] == 8,
    '失效范围条数 = ${stale['gradeScopeCount']}',
  );

  final scoped = await _run(
    scopeFlow,
    vars: {
      'grades': _grades(),
      'semesters': semesters,
      'gradeSemesterScope': '2026-2027-1',
    },
  );
  _expect(
    [
          for (final row in (scoped['gradeScopeRows'] as List).cast<Map>())
            '${row['courseName']}',
        ].join('|') ==
        '高等数学|线性代数|大学物理|数据结构',
    '范围内原序 = ${scoped['gradeScopeRows']}',
  );
  _expect(
    scoped['gradeScopeCount'] == 4,
    '学期条数 = ${scoped['gradeScopeCount']}',
  );
  _expect(
    scoped['gradeScopeFailedCount'] == 3,
    '学期不及格 = ${scoped['gradeScopeFailedCount']}',
  );
  _expect(scoped['gradeScopeGpaText'] is String, '绩点文本类型');
  _expect(
    scoped['gradeScopeTotalCreditText'] == '15.0',
    '需修 = ${scoped['gradeScopeTotalCreditText']}',
  );
  stdout.writeln(
    'OK gradeScope：选项排除无成绩学期、首项全部修读记录、失效回退、'
    '范围内 4 行原序（不及格 3）、需修 15.0',
  );

  // ── gradeInsights：试算文案 + 有效 N 门口径 ──
  final insights = DeclarativeFlow.fromDocument(flows, 'gradeInsights');
  final trial = await _run(
    insights,
    vars: {
      'grades': _grades(),
      'targetGpa': '3.5',
      'projectedCredits': '2',
      'projectedScore': '90',
    },
  );
  _expect(
    trial['insightsProjectedLine'] is String &&
        '${trial['insightsProjectedLine']}'.startsWith('试算后绩点 '),
    '试算文案 = ${trial['insightsProjectedLine']}',
  );
  _expect(
    '${trial['insightsReachLine']}'.contains('门有效成绩计算'),
    '约需分文案 = ${trial['insightsReachLine']}',
  );
  _expect(
    trial['insightsSampleCount'] == 8,
    '有效门数 = ${trial['insightsSampleCount']}',
  );
  _expect(
    trial['insightsUnreachableLine'] == '按输入学分计算，目标超过五分制上限',
    '不可达原文 = ${trial['insightsUnreachableLine']}',
  );
  // 夹具含一条无学期记录（程序设计），趋势按 semesterId 分组为 3 组。
  _expect(
    trial['insightsTrendCount'] == 3,
    '趋势学期数 = ${trial['insightsTrendCount']}',
  );
  final explanations = (trial['insightsExplanations'] as List).cast<Map>();
  _expect(explanations.isNotEmpty, '逐课口径为空');
  stdout.writeln('OK gradeInsights：试算两行原文、有效 8 门、不可达原文、两学期趋势与逐课口径');

  // ── refreshCredit：通识满足与要求行文本 ──
  final credit = DeclarativeFlow.fromDocument(flows, 'refreshCredit');
  final creditOut = await _run(
    credit,
    vars: {
      'planCourses': [
        {'courseName': '国家安全教育', 'credit': 1.0, 'completed': true},
        {'courseName': '美育鉴赏', 'credit': 2.0, 'completed': true},
        {'courseName': '通识导论', 'credit': 2.0, 'completed': true},
      ],
      'planMajorText': '',
      'planGradeLabel': '',
      'planPdfTotalCredits': 0.0,
      'planRequirementActiveCount': 2,
      'planRequirementsActive': [
        {
          'id': 'r1',
          'name': '通识课',
          'requiredCredit': 4.0,
          'earnedCredit': 3.0,
          'status': 'progress',
          'passed': false,
        },
        {
          'id': 'r2',
          'name': '专业核心',
          'requiredCredit': 12.0,
          'earnedCredit': null,
          'status': 'unverified',
          'passed': false,
        },
      ],
    },
  );
  _expect(
    creditOut['generalAllSatisfied'] == true,
    '通识满足 = ${creditOut['generalAllSatisfied']}',
  );
  _expect(
    creditOut['generalUnmetCount'] == 0,
    '未满足数 = ${creditOut['generalUnmetCount']}',
  );
  final reqRows = (creditOut['planRequirementsView'] as List).cast<Map>();
  _expect(
    reqRows[0]['earnedCreditText52'] == '3',
    '要求行已修 = ${reqRows[0]['earnedCreditText52']}',
  );
  _expect(
    reqRows[1]['requiredCreditText52'] == '12',
    '要求行要求 = ${reqRows[1]['requiredCreditText52']}',
  );
  _expect(
    reqRows[1]['status48'] == 'unverified',
    '待核实状态 = ${reqRows[1]['status48']}',
  );
  stdout.writeln('OK refreshCredit：通识全部满足、要求行 3/4 与 12 文本、待核实状态');

  stdout.writeln(
    'ALL PASS 0.1.57 成绩 API：setGradeFilters 计数/空结果/排序、'
    '行派生字段（标签/边框/原始分/后缀）、'
    'gradeScope 选项/回退/原序/统计、gradeInsights 试算文案与 N 门、'
    'refreshCredit 通识满足与要求行',
  );
}
