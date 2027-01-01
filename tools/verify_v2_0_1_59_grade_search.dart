// 0.1.59 成绩搜索独立验证：G-43 的 trim + 大小写不敏感 contains。
//
// 覆盖：大小写、首尾空白、空查询/纯空白、Unicode 中文、叠加筛选、排序；
// 负向 0.1.58 大小写敏感基线；原序与学期范围链不变；views 与 0.1.58 逐字节一致。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_59_grade_search.dart \
//     <0.1.59-dir> [0.1.58-baseline-dir]
//
// 只用合成数据与正式 DeclarativeFlow 执行器；0 网络、0 设备、0 output/captures。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('成绩搜索验证不应发起网络请求：${request.url}');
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

bool _sameStrings(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameJson(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

List<String> _stepIds(Map<String, dynamic> flow) => [
  for (final step in (flow['steps'] as List).cast<Map>()) '${step['id']}',
];

Set<String> _emitTargets(Map<String, dynamic> flow) => {
  for (final step in (flow['steps'] as List).cast<Map>())
    if (step['op'] == 'emit') '${step['saveAs']}',
};

Map<String, Object?> _gradeRow(
  String id,
  String name, {
  required String semester,
  required String type,
  required String nature,
  required num credit,
  num? score,
  num? point,
  required bool passed,
}) => {
  'id': id,
  'courseName': name,
  'courseCode': '',
  'semesterId': semester,
  'score': score,
  'scoreText': '',
  'scoreDisplay': score?.toString() ?? '--',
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

/// 7 门：英文大小写混合、中文、无学期记录与不及格课。
List<Map<String, Object?>> _grades() => [
  _gradeRow(
    'a1',
    'Data Structures',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 88,
    point: 3.8,
    passed: true,
  ),
  _gradeRow(
    'a2',
    'data science',
    semester: '2026-2027-1',
    type: '限选',
    nature: '通识',
    credit: 3,
    score: 75,
    point: 2.5,
    passed: true,
  ),
  _gradeRow(
    'a3',
    '数据结构',
    semester: '2026-2027-1',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 55,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    'a4',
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
    'a5',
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
    'a6',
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
    'a7',
    '军事理论',
    semester: '',
    type: '必修',
    nature: '通识',
    credit: 1,
    score: 60,
    point: 1.0,
    passed: true,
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
    'id': '2026-2027-2',
    'name': '2026-2027学年第二学期',
    'startDate': '2027-02-22',
  },
];

Map<String, Object?> _vars({
  String scope = '',
  String query = '',
  Object? onlyFailed,
  Object? type,
  Object? sort,
}) => {
  'grades': _grades(),
  'gradeDegreeRows': _grades(),
  'semesters': _semesters(),
  'exams': const <Object?>[],
  'planCourses': const <Object?>[],
  'planDegreeCourses': const <Object?>[],
  'calendarEvents': const <Object?>[],
  'examSemesterScope': '',
  'gradeSemesterScope': scope,
  'gradeOnlyFailed': ?onlyFailed,
  'gradeType': ?type,
  'gradeQuery': query,
  'gradeSort': ?sort,
};

Future<Map<String, Object>> _filter(
  Map<String, dynamic> flows, {
  String query = '',
  Object? onlyFailed,
  Object? type,
  Object? sort,
}) async {
  final result = await _run(
    flows,
    'setGradeFilters',
    _vars(
      query: query,
      onlyFailed: onlyFailed,
      type: type,
      sort: sort,
    ),
  );
  return result.outputs;
}

void _expectNames(
  Map<String, Object> out,
  List<String> expected,
  String label,
) {
  final actual = _names(out, 'gradeFilteredRows');
  _expect(
    _sameStrings(actual, expected),
    '$label：实际 $actual，期望 $expected',
  );
  _expect(
    out['gradeFilteredCount'] == expected.length,
    '$label 计数 = ${out['gradeFilteredCount']}，期望 ${expected.length}',
  );
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_59_grade_search.dart <0.1.59-dir> [0.1.58-baseline-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  final viewsText = _readText(dir, 'views.json');

  _expect(manifest['version'] == '0.1.59', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.7.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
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
  final filterFlow = flowMap['setGradeFilters'] as Map<String, dynamic>?;
  _expect(filterFlow != null, '缺少 setGradeFilters');
  final ids = _stepIds(filterFlow!);
  for (final id in const [
    'sgfQueryTrim59',
    'sgfQueryMap59',
    'sgfQueryHits59',
    'sgfQueryHitIds59',
    'sgfQuery',
  ]) {
    _expect(ids.contains(id), '缺少步骤 $id');
  }
  _expect(
    ids.indexOf('sgfQueryTrim59') < ids.indexOf('sgfQueryMap59') &&
        ids.indexOf('sgfQueryMap59') < ids.indexOf('sgfQueryHits59') &&
        ids.indexOf('sgfQueryHits59') < ids.indexOf('sgfQueryHitIds59') &&
        ids.indexOf('sgfQueryHitIds59') < ids.indexOf('sgfQuery') &&
        ids.indexOf('sgfQuery') < ids.indexOf('sgfSortRows'),
    'G-43 搜索步骤顺序错误：$ids',
  );
  final mapStep = (filterFlow['steps'] as List)
      .cast<Map>()
      .firstWhere((step) => step['id'] == 'sgfQueryMap59');
  final searchSpec =
      ((mapStep['fields'] as Map)['searchText'] as Map).cast<String, Object?>();
  _expect(
    '${searchSpec['value']}'.contains('\u0001'),
    'searchText 缺少分隔符',
  );
  final matchStep = (filterFlow['steps'] as List)
      .cast<Map>()
      .firstWhere((step) => step['id'] == 'sgfQueryHits59');
  _expect(
    matchStep['op'] == 'match_records' &&
        matchStep['caseSensitive'] == false &&
        matchStep['itemPath'] == 'searchText',
    '命中步骤必须为大小写不敏感的 match_records：$matchStep',
  );
  final filterStep = (filterFlow['steps'] as List)
      .cast<Map>()
      .firstWhere((step) => step['id'] == 'sgfQuery');
  _expect(
    filterStep['op'] == 'filter_list' &&
        filterStep['field'] == 'id' &&
        filterStep['inFieldVar'] == 'gradeQueryHitIds59' &&
        filterStep['inField'] == 'value',
    '最终关键词过滤必须按命中 id 保留原行：$filterStep',
  );
  stdout.writeln(
    'OK 结构：版本 0.1.59、hostRange 1.7.0；关键词段为 trim→map→match_records'
    '(caseSensitive:false)→hitIds→filter_list，位置在 seed 与 sort 之间',
  );

  Directory? baseline;
  if (args.length >= 2) {
    baseline = Directory(args[1]);
    final baseManifest = _readJson(baseline, 'manifest.json');
    _expect(baseManifest['version'] == '0.1.58', '基线版本 = ${baseManifest['version']}');
    _expect(
      baseManifest['hostRange'] == '>=1.7.0 <2.0.0',
      '基线 hostRange = ${baseManifest['hostRange']}',
    );
    _expect(
      viewsText == _readText(baseline, 'views.json'),
      '0.1.59 views.json 必须与 0.1.58 逐字节一致',
    );
    _expect(
      _sameStrings(
        (baseManifest.keys.toList()..sort()),
        (manifest.keys.toList()..sort()),
      ),
      'manifest 顶层字段集合发生变化',
    );
    const allowed = {'version', 'description', 'features'};
    for (final key in baseManifest.keys) {
      if (allowed.contains(key)) continue;
      _expect(
        _sameJson(baseManifest[key], manifest[key]),
        'manifest.$key 与 0.1.58 不一致',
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
      '除末项外 features 与 0.1.58 不一致',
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
      'flow 集合发生变化',
    );
    for (final flowId in baseMap.keys) {
      if (flowId == 'setGradeFilters') continue;
      _expect(
        _sameJson(baseMap[flowId], flowMap[flowId]),
        '非目标 flow $flowId 与 0.1.58 不一致',
      );
    }
    final baseFilter = baseMap['setGradeFilters'] as Map<String, dynamic>;
    final baseIds = _stepIds(baseFilter);
    final baseQueryIndex = baseIds.indexOf('sgfQuery');
    _expect(baseQueryIndex >= 0, '基线缺少 sgfQuery');
    final baseOld = (baseFilter['steps'] as List)
        .cast<Map>()
        .firstWhere((step) => step['id'] == 'sgfQuery');
    _expect(
      baseOld['field'] == 'courseName' &&
          baseOld['containsVar'] == 'gradeQuerySafe' &&
          baseOld['trimVar'] == true &&
          baseOld['optionalVars'] == true,
      '负向基线 sgfQuery 不是预期的大小写敏感包含步骤：$baseOld',
    );
    final newKept = ids.where(
      (id) => baseIds.contains(id) && id != 'sgfQuery',
    ).toList();
    final baseKept = baseIds.where((id) => id != 'sgfQuery').toList();
    _expect(
      _sameStrings(newKept, baseKept),
      'setGradeFilters 非目标步骤被增删或重排：base=$baseKept next=$newKept',
    );
    _expect(
      _sameStrings(
        (_emitTargets(baseFilter).toList()..sort()),
        (_emitTargets(filterFlow).toList()..sort()),
      ),
      'setGradeFilters emit 输出集合发生变化',
    );
    stdout.writeln(
      'OK 非目标：views 与 0.1.58 逐字节一致；除 setGradeFilters 外所有 flow、'
      'manifest 非版本字段与 emit 输出集合不变；仅替换 sgfQuery 关键词段',
    );
  } else {
    stdout.writeln('INFO 未提供 0.1.58 基线目录，跳过逐字节/负向基线检查');
  }

  const allOrder =
      'Data Structures|data science|数据结构|高等数学|大学英语|体育（一）|军事理论';
  final empty = await _filter(flows);
  _expectNames(empty, allOrder.split('|'), '空关键词');
  _expect(empty['gradeQuery'] == '', '空关键词应回写空 gradeQuery');
  final spaces = await _filter(flows, query: '   ');
  _expectNames(spaces, allOrder.split('|'), '纯空白关键词');
  _expect(
    spaces['gradeQuery'] == '',
    '纯空白关键词应按现有 default_var 语义回写空串：${spaces['gradeQuery']}',
  );
  final spaced = await _filter(flows, query: '  daTa  ');
  _expectNames(spaced, ['Data Structures', 'data science'], '首尾空白 + 大小写');
  _expect(spaced['gradeQuery'] == '  daTa  ', '查询原文应回写 gradeQuery');
  final upper = await _filter(flows, query: 'DATA');
  _expectNames(upper, ['Data Structures', 'data science'], '全大写 DATA');
  final mixed = await _filter(flows, query: 'dAtA');
  _expectNames(mixed, ['Data Structures', 'data science'], '混合大小写 dAtA');
  final structures = await _filter(flows, query: 'STRUCTURES');
  _expectNames(structures, ['Data Structures'], '英文子串大写');
  final science = await _filter(flows, query: 'SCIENCE');
  _expectNames(science, ['data science'], '英文子串小写课程');
  final chinese = await _filter(flows, query: '数据');
  _expectNames(chinese, ['数据结构'], 'Unicode 中文「数据」');
  final math = await _filter(flows, query: '数学');
  _expectNames(math, ['高等数学'], 'Unicode 中文「数学」');
  final english = await _filter(flows, query: '大学');
  _expectNames(english, ['大学英语'], 'Unicode 中文「大学」');
  final pe = await _filter(flows, query: '体育');
  _expectNames(pe, ['体育（一）'], 'Unicode 中文「体育」');
  final miss = await _filter(flows, query: '  xyz  ');
  _expectNames(miss, const [], '无命中');
  final stacked = await _filter(
    flows,
    query: '数据',
    onlyFailed: true,
    type: '必修',
  );
  _expectNames(stacked, ['数据结构'], '不及格 + 必修 + 中文关键词');
  final caseType = await _filter(flows, query: 'DATA', type: '必修');
  _expectNames(caseType, ['Data Structures'], '大小写关键词 + 必修');
  final sorted = await _filter(flows, query: 'DATA', sort: 'score');
  _expectNames(
    sorted,
    ['Data Structures', 'data science'],
    '大小写命中 + 按成绩降序',
  );

  // 原序/范围：空关键词时 0.1.59 与 0.1.58 应逐行同序。
  if (baseline != null) {
    final baseFlows = _readJson(baseline, 'flows.json');
    final baseEmpty = await _filter(baseFlows);
    _expectNames(baseEmpty, allOrder.split('|'), '0.1.58 空关键词原序');
    final baseUpper = await _filter(baseFlows, query: 'DATA');
    _expectNames(baseUpper, const [], '负向 0.1.58 DATA 大小写敏感');
    final baseLower = await _filter(baseFlows, query: 'data');
    _expectNames(baseLower, ['data science'], '负向 0.1.58 data 只命中全小写课程');
    _expect(
      !_sameStrings(
        _names(baseLower, 'gradeFilteredRows'),
        _names(mixed, 'gradeFilteredRows'),
      ),
      '负向基线未体现大小写差异',
    );
    stdout.writeln(
      'OK 负向基线：0.1.58 对 DATA 命中 0、对 data 只命中 data science；'
      '0.1.59 对 DATA/data 都命中 Data Structures + data science',
    );
  }

  // 范围链：0.1.59 的 setGradeSemester 未改，空关键词筛选应与 0.1.58 同序。
  if (baseline != null) {
    final baseFlows = _readJson(baseline, 'flows.json');
    Future<void> compareScope(String scope) async {
      final a = await _run(
        flows,
        'setGradeSemester',
        _vars(scope: scope),
        storage: {'grade_semester_scope': scope},
      );
      final b = await _run(
        baseFlows,
        'setGradeSemester',
        _vars(scope: scope),
        storage: {'grade_semester_scope': scope},
      );
      _expect(
        _sameStrings(
          _names(a.outputs, 'gradeDegreeRows'),
          _names(b.outputs, 'gradeDegreeRows'),
        ),
        '范围 $scope 的 gradeDegreeRows 与 0.1.58 不同序',
      );
      final af = await _run(flows, 'setGradeFilters', {
        ..._vars(scope: scope),
        ...a.outputs,
      });
      final bf = await _run(baseFlows, 'setGradeFilters', {
        ..._vars(scope: scope),
        ...b.outputs,
      });
      _expect(
        _sameStrings(
          _names(af.outputs, 'gradeFilteredRows'),
          _names(bf.outputs, 'gradeFilteredRows'),
        ),
        '范围 $scope 的空关键词筛选与 0.1.58 不同序',
      );
    }

    await compareScope('2026-2027-1');
    await compareScope('2025-2026-2');
    stdout.writeln(
      'OK 原序/范围：0.1.59 与 0.1.58 的空关键词默认序、'
      '2026-2027-1 / 2025-2026-2 范围链逐行同序',
    );
  }

  stdout.writeln(
    'ALL PASS 0.1.59 成绩搜索：trim + 大小写不敏感 contains、Unicode 中文、'
    '空/空白/叠加/排序与原序范围回归通过，0.1.58 大小写敏感负向复现',
  );
}
