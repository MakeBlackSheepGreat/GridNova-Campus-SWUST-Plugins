// 0.1.58 成绩范围实时链路独立验证（G-58/G-59/G-60，兼修 G-51 默认序）。
//
// 目标：
// * refreshAcademics / setGradeSemester 的学期选项、失效回退、范围行、统计
//   与 gradeScope 同口径；
// * 范围行保持快照原序（含 scope 为空时的无学期记录）；
// * 实时链路 refreshAcademics -> setGradeFilters 的默认顺序仍为原序；
// * 学期切换/失效回退后 setGradeFilters 的输入跟着换；
// * 0.1.57 视图逐字节沿用，其它 flow 不变。
//
// 负向验证：传入 0.1.57 基线目录时，基线 refreshAcademics / setGradeSemester
// 必须复现 exam_overview 的课程名重排；0.1.58 必须保持原序。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_58_grade_scope.dart \
//     <0.1.58-dir> [0.1.57-baseline-dir]
//
// 只用合成数据与正式 DeclarativeFlow 执行器；0 网络、0 设备、0 output/captures。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _allLabel = '全部修读记录';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('成绩范围验证不应发起网络请求：${request.url}');
  }
}

class _RunResult {
  const _RunResult(this.outputs, this.store);

  final Map<String, Object> outputs;
  final MemoryPluginStorage store;
}

Future<_RunResult> _run(
  Map<String, dynamic> flows,
  String flowId,
  Map<String, Object?> vars, {
  Map<String, Object?> storage = const {},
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
  final flow = DeclarativeFlow.fromDocument(flows, flowId);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return _RunResult(result.outputs, store);
}

Map<String, dynamic> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, dynamic>();

String _readText(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

List<Map<String, Object?>> _rowsOf(Map<String, Object> out, String key) => [
  for (final row in (out[key] as List? ?? const []).cast<Map>())
    row.cast<String, Object?>(),
];

List<String> _names(Map<String, Object> out, String key) => [
  for (final row in _rowsOf(out, key)) '${row['courseName']}',
];

List<String> _optionValues(Map<String, Object> out, String key) => [
  for (final row in _rowsOf(out, key)) '${row['value']}',
];

List<String> _optionLabels(Map<String, Object> out, String key) => [
  for (final row in _rowsOf(out, key)) '${row['label']}',
];

String _joinedNames(Map<String, Object> out, String key) =>
    _names(out, key).join('|');

bool _sameStrings(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameJson(Object? a, Object? b) =>
    jsonEncode(a) == jsonEncode(b);

Map<String, Object?> _gradeRow(
  String name, {
  required String semester,
  required String type,
  required String nature,
  required num credit,
  num? score,
  String? scoreText,
  num? point,
  required bool passed,
}) => {
  'id': '$name-$semester',
  'courseName': name,
  'courseCode': '',
  'semesterId': semester,
  'score': score,
  'scoreText': scoreText,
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
  'credit': credit,
  'gradePoint': point,
  'courseType': type,
  'nature': nature,
  'passed': passed,
};

/// 8 门，故意不按课程名排序；含无学期记录与缺失绩点。
List<Map<String, Object?>> _grades() => [
  _gradeRow(
    '线性代数',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 3,
    score: 55,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    '高等数学',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 5,
    score: 92,
    point: 4.2,
    passed: true,
  ),
  _gradeRow(
    '体育（一）',
    semester: '2025-2026-2',
    type: '必修',
    nature: '通识',
    credit: 1,
    score: 77,
    point: 2.7,
    passed: true,
  ),
  _gradeRow(
    '大学物理',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 3,
    score: 56,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    '军训',
    semester: '',
    type: '',
    nature: '',
    credit: 1,
    scoreText: '通过',
    passed: true,
  ),
  _gradeRow(
    '大学英语',
    semester: '2025-2026-2',
    type: '限选',
    nature: '通识',
    credit: 4,
    score: 84,
    point: 3.4,
    passed: true,
  ),
  _gradeRow(
    '数据结构',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 45,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    '程序设计',
    semester: '',
    type: '任选',
    nature: '素拓',
    credit: 2,
    score: 58,
    point: 0,
    passed: false,
  ),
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
    // 没有成绩记录，不应进入下拉。
    'id': '2026-2027-2',
    'name': '2026-2027学年第二学期',
    'startDate': '2027-02-22',
  },
];

Map<String, Object?> _vars({String scope = ''}) => {
  'grades': _grades(),
  'exams': const <Object?>[],
  'semesters': _semesters(),
  'planCourses': const <Object?>[],
  'planDegreeCourses': const [
    {'courseName': '高等数学', 'courseCode': ''},
    {'courseName': '线性代数', 'courseCode': 'Cg2'},
  ],
  'calendarEvents': const <Object?>[],
  'examSemesterScope': '',
  'gradeSemesterScope': scope,
  'gradeOnlyFailed': false,
  'gradeType': '全部',
  'gradeQuery': '',
  'gradeSort': '',
};

Set<String> _emitTargets(Map<String, dynamic> flow) => {
  for (final step in (flow['steps'] as List).cast<Map>())
    if (step['op'] == 'emit') '${step['saveAs']}',
};

bool _hasStep(Map<String, dynamic> flow, bool Function(Map step) test) =>
    (flow['steps'] as List).cast<Map>().any(test);

List<String> _stepIds(Map<String, dynamic> flow) => [
  for (final step in (flow['steps'] as List).cast<Map>()) '${step['id']}',
];

const Set<String> _refreshRemoved = {
  'g43ExamOverview',
  'g43NonEmptyOptions',
  'g43AllOption',
  'g43Options',
  'g43SelectedRows',
  'g43SelectedLabel',
};

const Set<String> _semesterRemoved = {
  'sg43ExamOverview',
  'sg43NonEmptyOptions',
  'sg43AllOption',
  'sg43Options',
  'sg43SelectedRows',
  'sg43SelectedLabel',
};

void _assertOnlyGradeScopeSegmentChanged(
  Map<String, dynamic> base,
  Map<String, dynamic> next,
  Set<String> removed,
  String flowId,
) {
  final baseIds = _stepIds(base);
  final nextIds = _stepIds(next);
  _expect(
    nextIds.length == nextIds.toSet().length,
    '$flowId 存在重复步骤 id：$nextIds',
  );
  _expect(
    !nextIds.any(removed.contains),
    '$flowId 仍保留被替换的基线步骤：${nextIds.where(removed.contains)}',
  );
  final kept = baseIds.where((id) => !removed.contains(id)).toList();
  final nextKept = nextIds.where(baseIds.contains).toList();
  _expect(
    _sameStrings(nextKept, kept),
    '$flowId 非目标步骤被增删或重排：base=$kept next=$nextKept',
  );
  for (final id in kept) {
    _expect(nextIds.contains(id), '$flowId 丢失非目标步骤 $id');
  }
}

void _expectLiveMatchesScope(
  Map<String, Object> live,
  Map<String, Object> scopeOut,
  String prefix,
) {
  _expect(
    _sameJson(live['gradeSemesterOptions'], scopeOut['gradeScopeOptions']),
    '$prefix 学期选项与 gradeScope 不一致：'
    '${live['gradeSemesterOptions']} vs ${scopeOut['gradeScopeOptions']}',
  );
  _expect(
    live['gradeSemesterScope'] == scopeOut['gradeScopeId'],
    '$prefix 生效范围 = ${live['gradeSemesterScope']} vs ${scopeOut['gradeScopeId']}',
  );
  _expect(
    live['gradeSemesterLabel'] == scopeOut['gradeScopeLabel'],
    '$prefix 范围标题 = ${live['gradeSemesterLabel']} vs ${scopeOut['gradeScopeLabel']}',
  );
  _expect(
    _sameStrings(
      _names(live, 'gradesInScope'),
      _names(scopeOut, 'gradeScopeRows'),
    ),
    '$prefix 范围行序 = ${_names(live, 'gradesInScope')} vs '
    '${_names(scopeOut, 'gradeScopeRows')}',
  );
  _expect(
    live['gradeFilteredCount'] == scopeOut['gradeScopeCount'],
    '$prefix 范围计数 = ${live['gradeFilteredCount']} vs '
    '${scopeOut['gradeScopeCount']}',
  );
  for (final pair in const [
    ('statsGpaText', 'gradeScopeGpaText'),
    ('statsWeightedText', 'gradeScopeWeightedText'),
    ('statsRequiredGpaText', 'gradeScopeRequiredGpaText'),
    ('statsRequiredCredit', 'gradeScopeRequiredCredit'),
    ('statsTotalCreditText', 'gradeScopeTotalCreditText'),
    ('statsEarnedCreditText', 'gradeScopeEarnedCreditText'),
    ('statsFailedCount', 'gradeScopeStatsFailedCount'),
    ('statsCourseCount', 'gradeScopeCourseCount'),
  ]) {
    _expect(
      live[pair.$1] == scopeOut[pair.$2],
      '$prefix ${pair.$1} = ${live[pair.$1]} vs ${scopeOut[pair.$2]}',
    );
  }
  _expect(
    _rowsOf(live, 'failedGrades').length == scopeOut['gradeScopeFailedCount'],
    '$prefix failedGrades = ${_rowsOf(live, 'failedGrades').length} vs '
    '${scopeOut['gradeScopeFailedCount']}',
  );
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_58_grade_scope.dart <0.1.58-dir> [0.1.57-baseline-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  final viewsText = _readText(dir, 'views.json');

  _expect(manifest['version'] == '0.1.58', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.7.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  for (final marker in const ['listPadding', 'itemBottomPadding', 'backgroundAlpha']) {
    _expect(
      viewsText.contains(marker),
      'views.json 缺少 1.7.0 视图字段 $marker',
    );
  }
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.every((feature) => feature.length <= 80),
    'features 存在超过 80 字的条目',
  );

  final flowMap = (flows['flows'] as Map).cast<String, dynamic>();
  for (final flowId in flowMap.keys) {
    DeclarativeFlow.fromDocument(flows, flowId);
  }
  _expect(flowMap.length >= 36, '流程数 = ${flowMap.length}');
  for (final flowId in const ['refreshAcademics', 'setGradeSemester', 'gradeScope']) {
    _expect(flowMap.containsKey(flowId), '缺少 flow $flowId');
  }
  for (final flowId in const ['refreshAcademics', 'setGradeSemester']) {
    final flow = flowMap[flowId] as Map<String, dynamic>;
    _expect(
      !_hasStep(
        flow,
        (step) => step['op'] == 'exam_overview' && step['exams'] == 'grades',
      ),
      '$flowId 仍把成绩交给 exam_overview',
    );
    _expect(
      _hasStep(flow, (step) => step['op'] == 'filter_list' && step['inFieldVar'] != null),
      '$flowId 缺少按有成绩学期过滤的 filter_list',
    );
    _expect(
      _hasStep(flow, (step) => step['op'] == 'sort_list'),
      '$flowId 缺少 startDate 倒序的 sort_list',
    );
  }
  stdout.writeln(
    'OK 声明/结构：版本 0.1.58、hostRange 1.7.0、${flowMap.length} 条 flow 可解析；'
    'refreshAcademics/setGradeSemester 已无成绩 exam_overview，改为成绩原生过滤与排序',
  );

  // ── 基线链：视图逐字节沿用，除两条 flow 外其余 flow 不变 ──
  Directory? baseline;
  if (args.length >= 2) {
    baseline = Directory(args[1]);
    final baseManifest = _readJson(baseline, 'manifest.json');
    _expect(baseManifest['version'] == '0.1.57', '基线版本 = ${baseManifest['version']}');
    _expect(
      baseManifest['hostRange'] == '>=1.7.0 <2.0.0',
      '基线 hostRange = ${baseManifest['hostRange']}',
    );
    _expect(
      viewsText == _readText(baseline, 'views.json'),
      '0.1.58 views.json 必须与 0.1.57 逐字节一致',
    );
    _expect(
      _sameStrings(
        (baseManifest.keys.toList()..sort()),
        (manifest.keys.toList()..sort()),
      ),
      'manifest 顶层字段集合发生变化',
    );
    const allowedManifestChanges = {'version', 'description', 'features'};
    for (final key in baseManifest.keys) {
      if (allowedManifestChanges.contains(key)) continue;
      _expect(
        _sameJson(baseManifest[key], manifest[key]),
        'manifest.$key 与 0.1.57 不一致',
      );
    }
    final baseFeatures = (baseManifest['features'] as List).cast<String>();
    _expect(
      features.length == baseFeatures.length,
      'features 数量 = ${features.length} vs ${baseFeatures.length}',
    );
    _expect(
      _sameStrings(
        features.sublist(0, features.length - 1),
        baseFeatures.sublist(0, baseFeatures.length - 1),
      ),
      '除末项外 features 与 0.1.57 不一致',
    );
    final baseFlows = _readJson(baseline, 'flows.json');
    _expect(
      _sameStrings(
        (baseFlows.keys.toList()..sort()),
        (flows.keys.toList()..sort()),
      ),
      'flows.json 顶层字段集合发生变化',
    );
    final baseMap = (baseFlows['flows'] as Map).cast<String, dynamic>();
    _expect(
      _sameStrings(
        (baseMap.keys.toList()..sort()),
        (flowMap.keys.toList()..sort()),
      ),
      'flow 集合发生变化：base=${baseMap.keys} next=${flowMap.keys}',
    );
    _expect(
      baseMap.length == flowMap.length,
      'flow 数量 = ${flowMap.length} vs ${baseMap.length}',
    );
    for (final flowId in baseMap.keys) {
      if (flowId == 'refreshAcademics' || flowId == 'setGradeSemester') continue;
      _expect(
        _sameJson(baseMap[flowId], flowMap[flowId]),
        '非目标 flow $flowId 与 0.1.57 不一致',
      );
    }
    _assertOnlyGradeScopeSegmentChanged(
      baseMap['refreshAcademics'] as Map<String, dynamic>,
      flowMap['refreshAcademics'] as Map<String, dynamic>,
      _refreshRemoved,
      'refreshAcademics',
    );
    _assertOnlyGradeScopeSegmentChanged(
      baseMap['setGradeSemester'] as Map<String, dynamic>,
      flowMap['setGradeSemester'] as Map<String, dynamic>,
      _semesterRemoved,
      'setGradeSemester',
    );
    _expect(
      _hasStep(
        flowMap['refreshAcademics'] as Map<String, dynamic>,
        (step) => step['id'] == 'ex' &&
            step['op'] == 'exam_overview' &&
            step['exams'] == 'exams',
      ),
      'refreshAcademics 的正式考试 exam_overview(ex) 被误删',
    );
    _expect(
      _sameStrings(
        ((baseMap['refreshAcademics'] as Map)['steps'] as List)
            .cast<Map>()
            .where((step) => step['op'] == 'emit')
            .map((step) => '${step['saveAs']}')
            .toList()
            .cast<String>()
          ..sort(),
        (_emitTargets(flowMap['refreshAcademics'] as Map<String, dynamic>).toList()
              ..sort()),
      ),
      'refreshAcademics emit 输出集合发生变化',
    );
    _expect(
      _sameStrings(
        ((baseMap['setGradeSemester'] as Map)['steps'] as List)
            .cast<Map>()
            .where((step) => step['op'] == 'emit')
            .map((step) => '${step['saveAs']}')
            .toList()
            .cast<String>()
          ..sort(),
        (_emitTargets(flowMap['setGradeSemester'] as Map<String, dynamic>).toList()
              ..sort()),
      ),
      'setGradeSemester emit 输出集合发生变化',
    );
    stdout.writeln(
      'OK 非目标：views.json 与 0.1.57 逐字节一致；flow 集合/数量、manifest '
      '非版本字段与顶层 flows 字段不变；refreshAcademics/setGradeSemester '
      '仅替换成绩范围段，非目标步骤顺序与 emit 输出集合保留，正式考试 '
      'exam_overview(ex) 仍在',
    );
  } else {
    stdout.writeln('INFO 未提供 0.1.57 基线目录，跳过逐字节/负向基线检查');
  }

  // ── 默认范围：refreshAcademics 与 gradeScope 同口径，原序保留 ──
  final scopeFlow = await _run(flows, 'gradeScope', _vars());
  final refresh = await _run(flows, 'refreshAcademics', _vars());
  final all = refresh.outputs;
  _expectLiveMatchesScope(all, scopeFlow.outputs, 'refresh(default)');

  _expect(
    _optionValues(all, 'gradeSemesterOptions').join('|') ==
        '|2026-2027-1|2025-2026-2',
    '默认选项（只含有成绩学期、开学日倒序）= '
    '${_optionValues(all, 'gradeSemesterOptions')}',
  );
  _expect(
    _optionLabels(all, 'gradeSemesterOptions').first == _allLabel,
    '首项文案 = ${_optionLabels(all, 'gradeSemesterOptions').first}',
  );
  const allOrder =
      '线性代数|高等数学|体育（一）|大学物理|军训|大学英语|数据结构|程序设计';
  _expect(
    _joinedNames(all, 'gradesInScope') == allOrder,
    'refresh 全部范围行序 = ${_joinedNames(all, 'gradesInScope')}',
  );
  _expect(
    _joinedNames(all, 'gradeDegreeRows') == allOrder,
    'refresh gradeDegreeRows 原序 = ${_joinedNames(all, 'gradeDegreeRows')}',
  );
  _expect(all['gradeDegreeCount'] == 2, '学位课数量 = ${all['gradeDegreeCount']}');
  final degreeRows = _rowsOf(all, 'gradeDegreeRows');
  _expect(
    degreeRows.firstWhere((row) => row['courseName'] == '高等数学')['isDegree'] ==
        true &&
        degreeRows.firstWhere((row) => row['courseName'] == '线性代数')['isDegree'] ==
            true &&
        degreeRows.firstWhere((row) => row['courseName'] == '大学物理')['isDegree'] ==
            false,
    'degree_match 学位标记不正确',
  );
  _expect(all['statsGpaText'] == '3.73', '全部绩点 = ${all['statsGpaText']}');
  _expect(
    all['statsWeightedText'] == '68.3',
    '全部加权 = ${all['statsWeightedText']}',
  );
  _expect(
    all['statsRequiredGpaText'] == '3.95',
    '全部必修绩点 = ${all['statsRequiredGpaText']}',
  );
  _expect(
    all['statsRequiredCredit'] == 6.0,
    '全部必修学分 = ${all['statsRequiredCredit']}',
  );
  _expect(all['statsTotalCreditText'] == '23.0', '全部需修 = ${all['statsTotalCreditText']}');
  _expect(all['statsEarnedCreditText'] == '11.0', '全部已修 = ${all['statsEarnedCreditText']}');
  _expect(all['statsFailedCount'] == 4, '全部不及格 = ${all['statsFailedCount']}');
  _expect(all['statsCourseCount'] == 8, '全部课程数 = ${all['statsCourseCount']}');
  for (final pair in const [
    ('anBucket90', 1),
    ('anBucket80', 1),
    ('anBucket70', 1),
    ('anBucket60', 0),
    ('anBucketFail', 4),
    ('anNonNumeric', 1),
  ]) {
    _expect(all[pair.$1] == pair.$2, '${pair.$1} = ${all[pair.$1]}');
  }
  stdout.writeln(
    'OK G-58/G-59/G-60：默认选项只含 2 个有成绩学期且首项「全部修读记录」；'
    '8 行原序（含军训/程序设计无学期记录）、绩点 3.73/加权 68.3、'
    '必修 3.95（6 学分）、需修 23.0/已修 11.0、失败 4；学位课 2 门',
  );

  // ── 实时链：refreshAcademics -> setGradeFilters，默认序仍为原序 ──
  final afterRefresh = <String, Object?>{..._vars(), ...all};
  Future<Map<String, Object>> filter({
    Object? onlyFailed,
    Object? type,
    Object? query,
    Object? sort,
  }) async {
    final result = await _run(flows, 'setGradeFilters', {
      ...afterRefresh,
      'gradeOnlyFailed': ?onlyFailed,
      'gradeType': ?type,
      'gradeQuery': ?query,
      'gradeSort': ?sort,
    });
    return result.outputs;
  }

  final defaultRows = await filter();
  _expect(
    _joinedNames(defaultRows, 'gradeFilteredRows') == allOrder,
    'refresh→setGradeFilters 默认序 = ${_joinedNames(defaultRows, 'gradeFilteredRows')}',
  );
  _expect(defaultRows['gradeFilteredCount'] == 8, '默认计数 = ${defaultRows['gradeFilteredCount']}');

  final failed = await filter(onlyFailed: true);
  _expect(
    _joinedNames(failed, 'gradeFilteredRows') ==
        '线性代数|大学物理|数据结构|程序设计',
    '只看不及格序 = ${_joinedNames(failed, 'gradeFilteredRows')}',
  );
  final required = await filter(type: '必修');
  _expect(
    _joinedNames(required, 'gradeFilteredRows') ==
        '线性代数|高等数学|体育（一）|大学物理|数据结构',
    '必修序 = ${_joinedNames(required, 'gradeFilteredRows')}',
  );
  final pe = await filter(type: '体育');
  _expect(
    _joinedNames(pe, 'gradeFilteredRows') == '体育（一）',
    '体育序 = ${_joinedNames(pe, 'gradeFilteredRows')}',
  );
  final query = await filter(query: ' 大学 ');
  _expect(
    _joinedNames(query, 'gradeFilteredRows') == '大学物理|大学英语',
    '关键词序 = ${_joinedNames(query, 'gradeFilteredRows')}',
  );
  final stacked = await filter(onlyFailed: true, type: '必修', query: '大学');
  _expect(
    _joinedNames(stacked, 'gradeFilteredRows') == '大学物理',
    '叠加序 = ${_joinedNames(stacked, 'gradeFilteredRows')}',
  );
  final byScore = await filter(sort: 'score');
  _expect(
    _joinedNames(byScore, 'gradeFilteredRows') ==
        '高等数学|大学英语|体育（一）|程序设计|大学物理|线性代数|数据结构|军训',
    '按成绩序 = ${_joinedNames(byScore, 'gradeFilteredRows')}',
  );
  final byCredit = await filter(sort: 'credit');
  _expect(
    _joinedNames(byCredit, 'gradeFilteredRows') ==
        '高等数学|大学英语|数据结构|线性代数|大学物理|程序设计|体育（一）|军训',
    '按学分序 = ${_joinedNames(byCredit, 'gradeFilteredRows')}',
  );
  final byGpa = await filter(sort: 'gpa');
  _expect(
    _joinedNames(byGpa, 'gradeFilteredRows') ==
        '高等数学|大学英语|体育（一）|线性代数|大学物理|数据结构|程序设计|军训',
    '按绩点序 = ${_joinedNames(byGpa, 'gradeFilteredRows')}',
  );
  stdout.writeln(
    'OK G-46/G-49/G-51 链：默认 8 行原序→不及格 4→必修 5→体育 1→'
    '关键词「大学」2→叠加 1；按成绩/学分/绩点降序，缺绩点军训落最后，'
    '同分/同学分保持原序',
  );

  // ── 指定学期：setGradeSemester 与 gradeScope 同口径，原序过滤 ──
  Future<void> checkSemester(
    String scope, {
    required String expectedOrder,
    required String gpa,
    required String weighted,
    required String requiredGpa,
    required double requiredCredit,
    required String totalCredit,
    required String earnedCredit,
    required int failedCount,
    required int courseCount,
    required int degreeCount,
  }) async {
    final scopeOut = await _run(flows, 'gradeScope', _vars(scope: scope));
    final semester = await _run(
      flows,
      'setGradeSemester',
      _vars(scope: scope),
      storage: {'grade_semester_scope': scope},
    );
    final out = semester.outputs;
    _expectLiveMatchesScope(out, scopeOut.outputs, 'setGradeSemester($scope)');
    _expect(
      _joinedNames(out, 'gradesInScope') == expectedOrder,
      'setGradeSemester($scope) 范围行序 = ${_joinedNames(out, 'gradesInScope')}',
    );
    _expect(
      _joinedNames(out, 'gradeDegreeRows') == expectedOrder,
      'setGradeSemester($scope) gradeDegreeRows 原序 = '
      '${_joinedNames(out, 'gradeDegreeRows')}',
    );
    _expect(out['gradeDegreeCount'] == degreeCount, '学位课数量 = ${out['gradeDegreeCount']}');
    _expect(out['statsGpaText'] == gpa, '绩点 = ${out['statsGpaText']}');
    _expect(out['statsWeightedText'] == weighted, '加权 = ${out['statsWeightedText']}');
    _expect(
      out['statsRequiredGpaText'] == requiredGpa,
      '必修绩点 = ${out['statsRequiredGpaText']}',
    );
    _expect(
      out['statsRequiredCredit'] == requiredCredit,
      '必修学分 = ${out['statsRequiredCredit']}',
    );
    _expect(out['statsTotalCreditText'] == totalCredit, '需修 = ${out['statsTotalCreditText']}');
    _expect(
      out['statsEarnedCreditText'] == earnedCredit,
      '已修 = ${out['statsEarnedCreditText']}',
    );
    _expect(out['statsFailedCount'] == failedCount, '失败 = ${out['statsFailedCount']}');
    _expect(out['statsCourseCount'] == courseCount, '课程数 = ${out['statsCourseCount']}');
    final stored = await semester.store.read(_pluginId, 'grade_semester_scope');
    _expect(stored == scope, '持久化范围 = $stored');

    // 切学期后 setGradeFilters 只吃新范围，且默认序仍是该范围原序。
    final filtered = await _run(flows, 'setGradeFilters', {
      ..._vars(scope: scope),
      ...out,
    });
    _expect(
      _joinedNames(filtered.outputs, 'gradeFilteredRows') == expectedOrder,
      '切学期后默认筛序 = ${_joinedNames(filtered.outputs, 'gradeFilteredRows')}',
    );
  }

  await checkSemester(
    '2026-2027-1',
    expectedOrder: '线性代数|高等数学|大学物理|数据结构',
    gpa: '4.20',
    weighted: '64.9',
    requiredGpa: '4.20',
    requiredCredit: 5.0,
    totalCredit: '15.0',
    earnedCredit: '5.0',
    failedCount: 3,
    courseCount: 4,
    degreeCount: 2,
  );
  await checkSemester(
    '2025-2026-2',
    expectedOrder: '体育（一）|大学英语',
    gpa: '3.26',
    weighted: '82.6',
    requiredGpa: '2.70',
    requiredCredit: 1.0,
    totalCredit: '5.0',
    earnedCredit: '5.0',
    failedCount: 0,
    courseCount: 2,
    degreeCount: 0,
  );
  stdout.writeln(
    'OK G-59/G-60：第一学期 4 行原序（绩点 4.20/加权 64.9）、'
    '第二学期 2 行原序（绩点 3.26/加权 82.6），统计与 gradeScope 一致，'
    '持久化范围随选择回写',
  );

  // ── 失效范围/空快照 ──
  final stale = await _run(
    flows,
    'setGradeSemester',
    _vars(scope: '2026-2027-2'),
    storage: {'grade_semester_scope': '2026-2027-2'},
  );
  _expect(stale.outputs['gradeSemesterScope'] == '', '无成绩学期应回退全部');
  _expect(
    stale.outputs['gradeSemesterLabel'] == _allLabel,
    '回退标题 = ${stale.outputs['gradeSemesterLabel']}',
  );
  _expect(
    _joinedNames(stale.outputs, 'gradesInScope') == allOrder,
    '回退范围行序 = ${_joinedNames(stale.outputs, 'gradesInScope')}',
  );
  _expect(
    await stale.store.read(_pluginId, 'grade_semester_scope') == '',
    '失效范围应持久化为空串',
  );
  final unknown = await _run(flows, 'setGradeSemester', _vars(scope: 'not-a-semester'));
  _expect(unknown.outputs['gradeSemesterScope'] == '', '未知范围应回退全部');
  _expect(
    _joinedNames(unknown.outputs, 'gradesInScope') == allOrder,
    '未知范围行序 = ${_joinedNames(unknown.outputs, 'gradesInScope')}',
  );

  final emptyRefresh = await _run(flows, 'refreshAcademics', {
    ..._vars(),
    'grades': const <Object?>[],
    'semesters': const <Object?>[],
  });
  _expect(
    (emptyRefresh.outputs['gradeSemesterOptions'] as List).length == 1,
    '空快照选项 = ${emptyRefresh.outputs['gradeSemesterOptions']}',
  );
  _expect(emptyRefresh.outputs['gradeSemesterScope'] == '', '空快照范围应回退全部');
  _expect((emptyRefresh.outputs['gradeDegreeRows'] as List).isEmpty, '空快照应无成绩行');
  _expect(emptyRefresh.outputs['gradeFilteredCount'] == 0, '空快照计数 = ${emptyRefresh.outputs['gradeFilteredCount']}');
  _expect(emptyRefresh.outputs['statsGpaText'] == '0.00', '空快照绩点 = ${emptyRefresh.outputs['statsGpaText']}');
  stdout.writeln(
    'OK 失效/空快照：无成绩学期与未知 id 回退「全部修读记录」并持久化空串；'
    '空 grades/semesters 只留首项、0 行、绩点 0.00，不发网络',
  );

  // ── 负向基线：0.1.57 的 exam_overview 必须复现重排 ──
  if (baseline != null) {
    final baseFlows = _readJson(baseline, 'flows.json');
    final baseRefresh = await _run(baseFlows, 'refreshAcademics', _vars());
    final baseOrder = _joinedNames(baseRefresh.outputs, 'gradeDegreeRows');
    _expect(
      baseOrder != allOrder,
      '负向基线失败：0.1.57 竟然保持了原序 $baseOrder',
    );
    final baseScope = await _run(
      baseFlows,
      'setGradeSemester',
      _vars(scope: '2026-2027-1'),
      storage: {'grade_semester_scope': '2026-2027-1'},
    );
    final baseScopeOrder = _joinedNames(baseScope.outputs, 'gradeDegreeRows');
    _expect(
      baseScopeOrder != '线性代数|高等数学|大学物理|数据结构',
      '负向基线失败：0.1.57 指定学期竟然保持了原序 $baseScopeOrder',
    );
    stdout.writeln(
      'OK 负向基线：0.1.57 默认序为「$baseOrder」、第一学期为「$baseScopeOrder」，'
      '与快照原序不同；0.1.58 已收敛',
    );
  }

  stdout.writeln(
    'ALL PASS 0.1.58 成绩范围实时链路：选项/回退/原序/统计与 gradeScope 一致，'
    '默认筛选序保持快照原序，0.1.57 基线负向复现',
  );
}
