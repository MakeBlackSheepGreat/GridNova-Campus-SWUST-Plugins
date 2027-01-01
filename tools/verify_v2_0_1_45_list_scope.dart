// 0.1.45 学期范围与考试日期窗口的静态 + 合成验证。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_45_list_scope.dart <插件版本目录>
//
// 只使用合成学期、合成成绩与合成考试，不访问网络、不读取真实教务数据。
//
// 覆盖：
//   1. 清单：版本、hostRange 1.3.0、新增能力声明
//   2. 流程形状：E-34/E-37 只用 sort_list 与 filter_list 日期窗口；
//      学期范围回退与「有数据的学期倒序」仍由 exam_overview 承担，不重复实现
//   3. 真实执行器：G-18 失效范围回退、G-58 选项顺序、E-34 升序与 null 落位、
//      E-36 全局非空、E-37 21 天窗口（严格边界 + 进行中并入）

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _refreshFlowId = 'refreshAcademics';
const String _gradeScopeFlowId = 'setGradeSemester';

/// 失效范围：不在任何学期的 id 里。
const String _staleScope = '2024-2025-9';

const List<Map<String, Object?>> _semesters = [
  {'id': '2025-2026-1', 'name': '2025-2026学年第一学期', 'startDate': '2025-09-01'},
  {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-20'},
  {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-08-31'},
];

/// 只有后两个学期有成绩，`2025-2026-1` 必须从下拉里消失。
const List<Map<String, Object?>> _grades = [
  {
    'courseName': '合成课程甲',
    'credit': 3.0,
    'score': 88,
    'courseType': '必修',
    'semesterId': '2026-2027-1',
  },
  {
    'courseName': '合成课程乙',
    'credit': 2.0,
    'score': 76,
    'courseType': '选修',
    'semesterId': '2025-2026-2',
  },
];

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本轮验证不应发起网络请求');
  }
}

String _isoDate(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

Map<String, Object?> _exam({
  required String courseName,
  required DateTime date,
  String startTime = '09:00',
  String endTime = '10:00',
  String semesterId = '2026-2027-1',
}) => {
  'courseName': courseName,
  'examDate': _isoDate(date),
  'startTime': startTime,
  'endTime': endTime,
  'location': '合成考场',
  'seatNo': '',
  'examType': '闭卷',
  'semesterId': semesterId,
};

/// 相对「今天」生成考试，覆盖窗口内、窗口外、进行中与时间待定。
List<Map<String, Object?>> _exams() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return [
    _exam(courseName: '窗口内一天', date: today.add(const Duration(days: 1))),
    _exam(courseName: '窗口内二十天', date: today.add(const Duration(days: 20))),
    _exam(courseName: '窗口外二十二天', date: today.add(const Duration(days: 22))),
    _exam(
      courseName: '进行中',
      date: today,
      startTime: '00:00',
      endTime: '23:59',
    ),
    _exam(courseName: '已结束', date: today.subtract(const Duration(days: 5))),
    {
      'courseName': '时间待定',
      'examDate': '',
      'startTime': '',
      'endTime': '',
      'location': '',
      'seatNo': '',
      'examType': '',
      'semesterId': '2026-2027-1',
    },
  ];
}

Map<String, Object?> _initialVars({bool withExams = true}) => {
  'semesters': _semesters,
  'grades': _grades,
  'exams': withExams ? _exams() : const <Object?>[],
  'planCourses': const <Object?>[],
  'calendarEvents': const <Object?>[],
};

Future<Map<String, Object>> _runFlow(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
  Map<String, String> storage = const {},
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

void main(List<String> args) async {
  final versionIndex = args.indexOf('--expect-version');
  final expectedVersion = versionIndex >= 0 && versionIndex + 1 < args.length
      ? args[versionIndex + 1]
      : '0.1.45';
  final positional = <String>[];
  for (var index = 0; index < args.length; index++) {
    final arg = args[index];
    if (arg == '--expect-version') {
      index++;
      continue;
    }
    if (arg.startsWith('--')) continue;
    positional.add(arg);
  }
  if (positional.length != 1) {
    stderr.writeln(
      'usage: verify_v2_0_1_45_list_scope.dart <version-dir> '
      '[--expect-version 0.1.45]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(positional.single);
  if (!dir.existsSync()) {
    stderr.writeln('目录不存在：${dir.path}');
    exitCode = 66;
    return;
  }

  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');
  _checkManifest(manifest, expectedVersion);
  _checkFlowShape(flows);
  if (expectedVersion == '0.1.46') {
    await _checkGradeInsights(flows);
  }

  final refresh = DeclarativeFlow.fromDocument(flows, _refreshFlowId);
  final gradeScope = DeclarativeFlow.fromDocument(flows, _gradeScopeFlowId);

  // G-18 + G-58：失效范围回退到「全部」，下拉只剩有数据的学期且按开学日倒序。
  final stale = await _runFlow(
    refresh,
    vars: _initialVars(),
    storage: {
      'exam_semester_scope': _staleScope,
      'grade_semester_scope': _staleScope,
    },
  );
  _expect(stale['gradeSemesterScope'] == '', 'gradeSemesterScope = ${stale['gradeSemesterScope']}');
  _expect(stale['examSemesterScope'] == '', 'examSemesterScope = ${stale['examSemesterScope']}');
  final options = (stale['gradeSemesterOptions'] as List).cast<Map>();
  _expect(options.length == 3, 'gradeSemesterOptions = ${options.length}');
  _expect(options.first['value'] == '', '全部项 value = ${options.first['value']}');
  _expect(options.first['label'] == '全部修读记录', '全部项 label = ${options.first['label']}');
  _expect(options[1]['value'] == '2026-2027-1', '第 1 个学期 = ${options[1]['value']}');
  _expect(options[2]['value'] == '2025-2026-2', '第 2 个学期 = ${options[2]['value']}');
  stdout.writeln(
    'OK G-18/G-58：失效范围回退「全部」，下拉只含有成绩的学期并按开学日倒序',
  );

  // E-34：完整列表按开始时间升序，时间待定排最后。
  final sorted = (stale['examsSorted'] as List).cast<Map>();
  _expect(
    sorted.map((row) => row['courseName']).join('|') ==
        '已结束|进行中|窗口内一天|窗口内二十天|窗口外二十二天|时间待定',
    'examsSorted = ${sorted.map((row) => row['courseName']).join('|')}',
  );
  stdout.writeln('OK E-34：考试按开始时间升序，时间待定排最后');

  // E-37：严格晚于 now 且严格早于 now+21 天，另并入进行中。
  final window = (stale['examUpcoming21'] as List).cast<Map>();
  _expect(
    window.map((row) => row['courseName']).join('|') ==
        '进行中|窗口内一天|窗口内二十天',
    'examUpcoming21 = ${window.map((row) => row['courseName']).join('|')}',
  );
  _expect(stale['examUpcoming21Count'] == 3, 'examUpcoming21Count = ${stale['examUpcoming21Count']}');
  stdout.writeln(
    'OK E-37：21 天窗口按严格边界（22 天外与时间待定被排除），进行中并入后升序',
  );

  // E-36：全局非空布尔。
  _expect(stale['hasAnyExam'] == true, 'hasAnyExam = ${stale['hasAnyExam']}');
  final empty = await _runFlow(
    refresh,
    vars: _initialVars(withExams: false),
    storage: const {},
  );
  _expect(empty['hasAnyExam'] == false, 'hasAnyExam(空) = ${empty['hasAnyExam']}');
  _expect((empty['examUpcoming21'] as List).isEmpty, '空数据窗口应为空');
  _expect(empty['examUpcoming21Count'] == 0, '空数据窗口计数 = ${empty['examUpcoming21Count']}');
  stdout.writeln('OK E-36：hasAnyExam 与 21 天窗口在无考试时均为空/假');

  // 有效范围保留；成绩只保留该学期。
  final kept = await _runFlow(
    gradeScope,
    vars: _initialVars()..['gradeSemesterScope'] = '2025-2026-2',
    storage: {
      'grade_semester_scope': '2025-2026-2',
    },
  );
  _expect(kept['gradeSemesterScope'] == '2025-2026-2', '有效范围 = ${kept['gradeSemesterScope']}');
  final scoped = (kept['gradesInScope'] as List).cast<Map>();
  _expect(scoped.length == 1, 'gradesInScope = ${scoped.length}');
  _expect(scoped.single['semesterId'] == '2025-2026-2', 'gradesInScope 学期 = ${scoped.single['semesterId']}');
  final staleScope = await _runFlow(
    gradeScope,
    vars: _initialVars(),
    storage: {'grade_semester_scope': _staleScope},
  );
  _expect(
    staleScope['gradeSemesterScope'] == '',
    'setGradeSemester 失效范围 = ${staleScope['gradeSemesterScope']}',
  );
  _expect(
    (staleScope['gradesInScope'] as List).length == _grades.length,
    'setGradeSemester 失效范围应回退全部成绩',
  );
  stdout.writeln('OK G-18：setGradeSemester 有效范围保留、失效范围回退全部');

  // 校历日程：ISO 原文拆成展示口径，视图不再显示 `2026-12-06T09:00:00.000`。
  final calendar = DeclarativeFlow.fromDocument(flows, 'refreshCalendar');
  final agenda = await _runFlow(
    calendar,
    vars: {
      'semesters': _semesters,
      'calendarEvents': [
        {
          'id': 'evt-1',
          'title': '合成日程',
          'startAt': '2026-12-06T09:00:00.000',
          'endAt': '2026-12-06T10:30:00.000',
          'location': '合成地点',
          'reminderMinutes': 30,
          'examMissing': false,
        },
        {
          'id': 'evt-2',
          'title': '无结束时间',
          'startAt': '2027-01-16T14:05:00.000',
          'endAt': '',
          'location': '',
          'reminderMinutes': 0,
          'examMissing': true,
          'relatedExamId': 'exam-1',
        },
      ],
    },
  );
  final rows = (agenda['calendarAgenda'] as List).cast<Map>();
  _expect(rows.length == 2, 'calendarAgenda = ${rows.length}');
  _expect(rows[0]['dayText'] == '12/6', 'dayText = ${rows[0]['dayText']}');
  _expect(rows[0]['startHm'] == '09:00', 'startHm = ${rows[0]['startHm']}');
  _expect(rows[0]['endHm'] == '10:30', 'endHm = ${rows[0]['endHm']}');
  _expect(rows[0]['location'] == '合成地点', 'location = ${rows[0]['location']}');
  _expect(rows[0]['reminderMinutes'] == 30, 'reminderMinutes = ${rows[0]['reminderMinutes']}');
  _expect(
    rows[0]['sortDate'] == '2026-12-06T09:00:00.000',
    'sortDate = ${rows[0]['sortDate']}',
  );
  _expect(
    '${rows[1]['sortDate']}'.startsWith('2027-01-16T'),
    'sortDate(2) = ${rows[1]['sortDate']}',
  );
  _expect(rows[1]['dayText'] == '1/16', 'dayText(2) = ${rows[1]['dayText']}');
  _expect(rows[1]['endHm'] == '', 'endHm(2) = ${rows[1]['endHm']}');
  _expect(rows[1]['examMissing'] == true, 'examMissing = ${rows[1]['examMissing']}');
  _expect(rows[1]['relatedExamId'] == 'exam-1', 'relatedExamId = ${rows[1]['relatedExamId']}');
  stdout.writeln('OK 校历日程：ISO 时间拆成 dayText/startHm/endHm，视图无需再解析原文');

  // E-16/E-17/E-25/E-26/E-29/E-30：考试展示字段（宿主 exam_overview 产出 + 场次透传）。
  final display = await _runFlow(
    refresh,
    vars: {
      'semesters': _semesters,
      'grades': _grades,
      'planCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'exams': [
        {
          'courseName': '固定日期考试',
          'examDate': '2027-01-16',
          'startTime': '09:00',
          'endTime': '10:30',
          'location': '合成考场',
          'seatNo': '',
          'examType': '闭卷',
          'examBatch': '第一场',
          'semesterId': '2026-2027-1',
        },
        {
          'courseName': '只有开始时间',
          'examDate': '2027-01-17',
          'startTime': '14:00',
          'endTime': '',
          'location': '',
          'seatNo': '',
          'examType': '',
          'examBatch': '',
          'semesterId': '2026-2027-1',
        },
      ],
    },
    storage: const {},
  );
  final displayRows = (display['examsSorted'] as List).cast<Map>();
  final fixed = displayRows.firstWhere((row) => row['courseName'] == '固定日期考试');
  _expect(fixed['weekdayName'] == '周六', 'weekdayName = ${fixed['weekdayName']}');
  _expect(fixed['dateFull'] == '1月16日', 'dateFull = ${fixed['dateFull']}');
  _expect(fixed['dateShort'] == '1/16', 'dateShort = ${fixed['dateShort']}');
  _expect('${fixed['weekText'] ?? ''}'.startsWith('第'), 'weekText = ${fixed['weekText']}');
  _expect(fixed['examBatch'] == '第一场', 'examBatch = ${fixed['examBatch']}');
  _expect(fixed['startTime'] == '09:00', 'startTime = ${fixed['startTime']}');
  _expect(fixed['endTime'] == '10:30', 'endTime = ${fixed['endTime']}');
  final countdown = '${fixed['countdownText'] ?? ''}';
  _expect(
    RegExp(r'^还有 \d+ (天|小时|分钟)$').hasMatch(countdown) || countdown.isEmpty,
    'countdownText = $countdown',
  );
  final startOnly = displayRows.firstWhere((row) => row['courseName'] == '只有开始时间');
  _expect(startOnly['endTime'] == '', 'endTime(只有开始) = ${startOnly['endTime']}');
  _expect(
    startOnly['startsAtIso'] != '',
    '只有开始时间时 startsAtIso 仍应有值（E-29 第一分支）',
  );
  final tomorrow = displayRows.firstWhere(
    (row) => row['courseName'] == '窗口内一天',
    orElse: () => const {},
  );
  if (tomorrow.isNotEmpty) {
    _expect(tomorrow['dayText'] == '1 天后', 'dayText(明天) = ${tomorrow['dayText']}');
  }
  stdout.writeln(
    'OK E-16/E-17/E-25/E-26/E-29/E-30：'
    '倒计时/「M月D日」/「周六」/自然日差与场次、起止时间字段齐备',
  );
}

Map<String, Object?> _readJson(Directory dir, String name) =>
    (jsonDecode(File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync()))
        as Map<String, Object?>;

void _checkManifest(Map<String, Object?> manifest, String expectedVersion) {
  _expect(manifest['version'] == expectedVersion, 'version = ${manifest['version']}');
  // 版本与协议必须一一对应：0.1.45 只接受 1.3.0，0.1.46 只接受 1.4.0。
  final expectedHostRange = switch (expectedVersion) {
    '0.1.45' => '>=1.3.0 <2.0.0',
    '0.1.46' => '>=1.4.0 <2.0.0',
    _ => throw StateError('不支持的目标版本 $expectedVersion'),
  };
  _expect(
    manifest['hostRange'] == expectedHostRange,
    'hostRange = ${manifest['hostRange']}，期望 $expectedHostRange',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(
    features.any((feature) => feature.startsWith('成绩与考试主页')),
    '缺少成绩与考试主页能力声明',
  );
  if (expectedVersion == '0.1.45') {
    _expect(
      features.contains('考试页：未来 21 天与进行中窗口（含计数）'),
      '缺少 21 天窗口能力声明',
    );
  }
  stdout.writeln('OK 声明：版本 $expectedVersion、hostRange 1.3.0、三项能力已登记');
}

void _checkFlowShape(Map<String, Object?> flows) {
  final document = flows['flows'] as Map;
  final refresh = ((document[_refreshFlowId] as Map)['steps'] as List)
      .cast<Map>();
  final ids = {for (final step in refresh) step['id']};
  for (final expected in const [
    'examSorted',
    'examWindowInRange',
    'examWindowOngoing',
    'examWindow',
    'examWindowCount',
    'e920',
    'e921',
    'e922',
  ]) {
    _expect(ids.contains(expected), 'refreshAcademics 缺少步骤 $expected');
  }
  final examStep = refresh.firstWhere((step) => step['id'] == 'ex');
  _expect(examStep['saveAllAs'] == 'examsInScope', 'ex.saveAllAs = ${examStep['saveAllAs']}');
  final window = refresh.firstWhere((step) => step['id'] == 'examWindowInRange');
  _expect(window['op'] == 'filter_list', 'examWindowInRange.op = ${window['op']}');
  _expect(window['inclusive'] == false, 'examWindowInRange.inclusive = ${window['inclusive']}');
  final sorted = refresh.firstWhere((step) => step['id'] == 'examSorted');
  _expect(sorted['op'] == 'sort_list', 'examSorted.op = ${sorted['op']}');
  _expect(
    ((sorted['keys'] as List).single as Map)['missing'] == 'last',
    'examSorted.missing = ${(sorted['keys'] as List).single}',
  );
  // 学期范围回退与倒序选项由 exam_overview 负责：本轮不引入 fallback_value，
  // 也不额外排序成绩学期选项，避免同一语义两处实现。
  for (final entry in document.entries) {
    final steps = ((entry.value as Map)['steps'] as List).cast<Map>();
    _expect(
      steps.every((step) => step['op'] != 'fallback_value'),
      '${entry.key} 出现重复的 fallback_value',
    );
  }
  // E-30：考试归一化（map_records 含 examDate）必须声明 examBatch，否则同步时会被丢掉。
  var examNormalizers = 0;
  for (final entry in document.entries) {
    final flowSteps = ((entry.value as Map)['steps'] as List).cast<Map>();
    for (final step in flowSteps) {
      if (step['op'] != 'map_records') continue;
      final fields = step['fields'];
      if (fields is! Map || !fields.containsKey('examDate')) continue;
      examNormalizers++;
      _expect(
        fields.containsKey('examBatch'),
        '${entry.key}.${step['id']} 缺少 examBatch 字段',
      );
    }
  }
  _expect(examNormalizers >= 3, '考试归一化步骤数 = $examNormalizers');
  stdout.writeln('OK 流程形状：E-34/E-37 用 sort_list + 日期窗口，范围回退仍由 exam_overview 承担');
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

/// 0.1.46 成绩分析：0/1/2 学期与切换学期后的对比行口径。
Future<void> _checkGradeInsights(Map<String, Object?> flows) async {
  final refresh = DeclarativeFlow.fromDocument(flows, _refreshFlowId);
  final scopeFlow = DeclarativeFlow.fromDocument(flows, _gradeScopeFlowId);

  const twoTerms = [
    {
      'courseName': '合成课程甲',
      'credit': 3.0,
      'score': 90,
      'gradePoint': 4.0,
      'courseType': '必修',
      'semesterId': '2025-2026-1',
    },
    {
      'courseName': '合成课程乙',
      'credit': 2.0,
      'score': 80,
      'gradePoint': 3.0,
      'courseType': '必修',
      'semesterId': '2025-2026-2',
    },
  ];
  const oneTerm = [
    {
      'courseName': '合成课程甲',
      'credit': 3.0,
      'score': 90,
      'gradePoint': 4.0,
      'courseType': '必修',
      'semesterId': '2025-2026-1',
    },
  ];

  Future<Map<String, Object>> run(List<Map<String, Object?>> grades) => _runFlow(
    refresh,
    vars: {
      'semesters': _semesters,
      'grades': grades,
      'exams': const <Object?>[],
      'planCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
    },
    storage: const {},
  );

  for (final (label, grades) in [
    ('0 学期', const <Map<String, Object?>>[]),
    ('1 学期', oneTerm),
  ]) {
    final result = await run(grades);
    _expect(
      result['hasGradeRecentComparison'] == false,
      '$label hasGradeRecentComparison = ${result['hasGradeRecentComparison']}',
    );
    _expect(result['gradeRecentGpaLine'] == '', '$label gpaLine = ${result['gradeRecentGpaLine']}');
    _expect(
      result['gradeRecentWeightedLine'] == '',
      '$label weightedLine = ${result['gradeRecentWeightedLine']}',
    );
    _expect(result['gradeExplanations'] is List, '$label explanations 类型 = ${result['gradeExplanations']}');
    _expect(result['statsRequiredCredit'] is num, '$label statsRequiredCredit = ${result['statsRequiredCredit']}');
  }

  final both = await run(twoTerms);
  _expect(both['hasGradeRecentComparison'] == true, '两学期应产生对比');
  _expect(
    '${both['gradeRecentGpaLine']}'.contains('→'),
    '两学期 gpaLine = ${both['gradeRecentGpaLine']}',
  );
  _expect(
    '${both['gradeRecentWeightedLine']}'.startsWith('加权均分'),
    '两学期 weightedLine = ${both['gradeRecentWeightedLine']}',
  );
  _expect((both['gradeExplanations'] as List).isNotEmpty, '两学期应有计算口径条目');
  _expect(
    (both['statsRequiredCredit'] as num) > 0,
    '两学期 statsRequiredCredit = ${both['statsRequiredCredit']}',
  );

  // 切换到单学期：对比行必须回到空串、布尔回到 false，不能残留上一次的值。
  final switched = await _runFlow(
    scopeFlow,
    vars: {
      'semesters': _semesters,
      'grades': twoTerms,
      'gradeSemesterScope': '2025-2026-1',
    },
    storage: const {'grade_semester_scope': '2025-2026-1'},
  );
  _expect(switched['gradeSemesterScope'] == '2025-2026-1', '切学期范围 = ${switched['gradeSemesterScope']}');
  _expect(
    switched['hasGradeRecentComparison'] == false,
    '切到单学期后 hasGradeRecentComparison = ${switched['hasGradeRecentComparison']}',
  );
  _expect(
    switched['gradeRecentGpaLine'] == '',
    '切到单学期后 gpaLine = ${switched['gradeRecentGpaLine']}',
  );

  // 首次进入：本地无网络动作必须给出明确 false，且不依赖 loadPlanPdf 成功。
  final planState = DeclarativeFlow.fromDocument(flows, 'refreshPlanState');
  final emptyPlan = await _runFlow(
    planState,
    vars: const {'planCourses': <Object?>[]},
    storage: const {},
  );
  _expect(emptyPlan['planPdfHasAny'] == false, '空计划 planPdfHasAny = ${emptyPlan['planPdfHasAny']}');
  _expect(emptyPlan['planCourseCount'] == 0, '空计划 planCourseCount = ${emptyPlan['planCourseCount']}');
  final filledPlan = await _runFlow(
    planState,
    vars: {
      'planCourses': [
        {'courseName': '合成课程', 'credit': 3.0},
      ],
    },
    storage: const {},
  );
  _expect(filledPlan['planPdfHasAny'] == true, '有课程 planPdfHasAny = ${filledPlan['planPdfHasAny']}');
  _expect(filledPlan['planCourseCount'] == 1, '有课程 planCourseCount = ${filledPlan['planCourseCount']}');

  stdout.writeln(
    'OK 0.1.46 成绩分析：0/1 学期空对比、2 学期有对比、切学期后对比行归零；'
    'gradeExplanations 与 statsRequiredCredit 均有值',
  );
  stdout.writeln('OK 0.1.46 首次进入：refreshPlanState 在无本地课程时给出 planPdfHasAny=false');
}
