// 0.1.47 学位课标记（C-41）验证：真实数据形态（DataSnapshot 字段）+ 缺字段兜底。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_47_degree.dart <0.1.47-dir>
//
// 输入只用宿主会真实注入的字段：`grades[*].courseCode/courseName/semesterId/...`
// 与 `planDegreeCourses`（旧保险库 pdfPlan 的只读投影）。不使用演示夹具，
// `planDegreeCourses` 缺失时也必须安全返回全 false。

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
    throw StateError('学位课标记不应发起网络请求');
  }
}

/// 方案学位清单：旧保险库 `pdfPlan` 的只读投影形态（含 isDegree）。
const List<Map<String, Object?>> _planDegreeCourses = [
  {'courseName': '高等数学A[1]', 'courseCode': 'CS123456', 'credit': 5.0, 'isDegree': true},
  {'courseName': '数据结构', 'courseCode': '', 'credit': 3.5, 'isDegree': true},
];

/// 成绩行：覆盖 code 命中、code 不一致但同名、无 code 走名称、名称含全角空格、空名。
const List<Map<String, Object?>> _grades = [
  {
    'courseName': '高等数学A[1]',
    'courseCode': 'CS123456',
    'semesterId': '2026-2027-1',
    'credit': 5.0,
    'score': 92,
    'gradePoint': 4.2,
    'courseType': '必修',
    'passed': true,
  },
  {
    'courseName': '数据结构',
    'courseCode': 'CS999999',
    'semesterId': '2026-2027-1',
    'credit': 3.5,
    'score': 78,
    'gradePoint': 3.0,
    'courseType': '必修',
    'passed': true,
  },
  {
    'courseName': '数 据 结 构',
    'courseCode': '',
    'semesterId': '2025-2026-2',
    'credit': 3.5,
    'score': 55,
    'gradePoint': 0.5,
    'courseType': '必修',
    'passed': false,
  },
  {
    'courseName': '大学英语',
    'courseCode': 'CS223457',
    'semesterId': '2025-2026-2',
    'credit': 3.0,
    'score': 40,
    'gradePoint': 0.0,
    'courseType': '必修',
    'passed': false,
  },
  {
    'courseName': '',
    'courseCode': '',
    'semesterId': '2025-2026-2',
    'credit': 1.0,
    'score': 60,
    'gradePoint': 1.0,
    'courseType': '选修',
    'passed': true,
  },
  {
    // 名称与清单相同、但双方课程号都非空且不等：按 v5.1.1 只比代码，不回退名称。
    'courseName': '高等数学A[1]',
    'courseCode': 'CS000001',
    'semesterId': '2025-2026-2',
    'credit': 5.0,
    'score': 66,
    'gradePoint': 1.6,
    'courseType': '必修',
    'passed': true,
  },
];

const List<Map<String, Object?>> _semesters = [
  {'id': '2025-2026-2', 'name': '2025-2026学年第二学期', 'startDate': '2026-02-20'},
  {'id': '2026-2027-1', 'name': '2026-2027学年第一学期', 'startDate': '2026-08-31'},
];

Future<Map<String, Object>> _run(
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

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: verify_v2_0_1_47_degree.dart <0.1.47-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.47', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.4.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.contains('成绩列表学位课标记（课程号优先、名称回退）'),
    '缺少学位课标记能力声明',
  );
  stdout.writeln('OK 声明：版本 0.1.47、hostRange 1.4.0、能力条目已登记');

  _checkShape(flows);
  stdout.writeln(
    'OK 流程形状：两条成绩流程都走 degree_match + planDegreeCoursesSafe，'
    'failedGrades 原名带标记，未改写 planCourses',
  );
  if (args.contains('--skip-view-contract')) {
    stdout.writeln('SKIP 视图契约：调试模式跳过 onLoad/绑定断言（正式验收不要带该参数）');
  } else {
    _checkPlanRouting(flows, _readJson(dir, 'views.json'));
    stdout.writeln(
      'OK 路由：plan.onLoad 走本地 refreshPlanState（无网络），'
      'loadAcademicPlan/loadPlanPdf 仍保留为用户点击',
    );
  }

  final refresh = DeclarativeFlow.fromDocument(flows, 'refreshAcademics');
  final scopeFlow = DeclarativeFlow.fromDocument(flows, 'setGradeSemester');

  Map<String, Object?> vars({bool withPlan = true, bool withCodes = true}) => {
    'semesters': _semesters,
    'grades': [
      for (final grade in _grades)
        {
          ...grade,
          if (!withCodes) 'courseCode': '',
        },
    ],
    'exams': const <Object?>[],
    'planCourses': [
      {'courseName': '高等数学A[1]', 'credit': 5.0},
    ],
    if (withPlan) 'planDegreeCourses': _planDegreeCourses,
    'calendarEvents': const <Object?>[],
  };

  final matched = await _run(refresh, vars: vars(), storage: const {});
  final rows = (matched['gradeDegreeRows'] as List).cast<Map>();
  _expect(rows.length == _grades.length, 'gradeDegreeRows = ${rows.length}');
  // `exam_overview` 会按阶段分组重排，断言按课程名取行，不依赖顺序。
  Map find(String name, String code) => rows.firstWhere(
    (row) => row['courseName'] == name && row['courseCode'] == code,
  );
  _expect(find('高等数学A[1]', 'CS123456')['isDegree'] == true, '课程号命中应为 true');
  // 双方 code 都非空且不等：只比 code，不回退名称 → 不标学位课。
  _expect(find('高等数学A[1]', 'CS000001')['isDegree'] == false, '课程号不等不应回退名称');
  // 成绩行没有 code：回退名称，去空白后命中。
  _expect(find('数 据 结 构', '')['isDegree'] == true, '名称回退（去空白）应为 true');
  _expect(find('大学英语', 'CS223457')['isDegree'] == false, '不在清单内应为 false');
  _expect(find('', '')['isDegree'] == false, '空课程名应为 false');
  // 3 条命中：代码命中 1 条 + 名称回退 2 条（`数据结构` 清单行无代码，按名称命中）；
  // `高等数学A[1]` 的 CS000001 因双方代码都非空且不等，不回退名称。
  _expect(matched['gradeDegreeCount'] == 3, 'gradeDegreeCount = ${matched['gradeDegreeCount']}');

  final failed = (matched['failedGrades'] as List).cast<Map>();
  _expect(failed.length == 2, 'failedGrades = ${failed.length}');
  _expect(
    failed.every((row) => row.containsKey('isDegree')),
    'failedGrades 每行都要带 isDegree',
  );
  _expect(
    failed.firstWhere((row) => row['courseName'] == '数 据 结 构')['isDegree'] == true,
    '不及格但名称命中应标为学位课',
  );
  stdout.writeln('OK C-41：课程号优先、名称回退、code 不等不回退、空名排除；failedGrades 带 isDegree');

  final withoutPlan = await _run(
    refresh,
    vars: vars(withPlan: false),
    storage: const {},
  );
  final noPlanRows = (withoutPlan['gradeDegreeRows'] as List).cast<Map>();
  _expect(noPlanRows.every((row) => row['isDegree'] == false), '无方案清单时应全 false');
  _expect(withoutPlan['gradeDegreeCount'] == 0, '无方案清单计数 = ${withoutPlan['gradeDegreeCount']}');
  stdout.writeln('OK 缺字段兜底：没有 planDegreeCourses 时全 false、计数 0、流程不失败');

  final switched = await _run(
    scopeFlow,
    vars: {...vars(), 'gradeSemesterScope': '2025-2026-2'},
    storage: const {'grade_semester_scope': '2025-2026-2'},
  );
  final switchedRows = (switched['gradeDegreeRows'] as List).cast<Map>();
  _expect(switchedRows.length == 4, '切学期后行数 = ${switchedRows.length}');
  _expect(
    switchedRows.every((row) => row['semesterId'] == '2025-2026-2'),
    '切学期后应只含该学期',
  );
  _expect(
    switchedRows.firstWhere((row) => row['courseName'] == '数 据 结 构')['isDegree'] == true,
    '切学期后学位标记应与刷新流程一致',
  );
  stdout.writeln('OK 一致性与兜底：setGradeSemester 切换后标记口径相同');
}

void _checkShape(Map<String, Object?> flows) {
  final document = (flows['flows'] as Map).cast<String, Object?>();
  for (final entry in const {
    'refreshAcademics': 'g47DegreeMatch',
    'setGradeSemester': 'sg47DegreeMatch',
  }.entries) {
    final steps = ((document[entry.key] as Map)['steps'] as List).cast<Map>();
    final match = steps.firstWhere(
      (step) => step['id'] == entry.value,
      orElse: () => throw StateError('${entry.key} 缺少 ${entry.value}'),
    );
    _expect(match['op'] == 'degree_match', '${entry.value}.op = ${match['op']}');
    _expect(
      match['degreeCourses'] == 'planDegreeCoursesSafe',
      '${entry.value}.degreeCourses = ${match['degreeCourses']}',
    );
    _expect(
      match['codeField'] == 'courseCode' && match['nameField'] == 'courseName',
      '${entry.value} 字段名不符合约定',
    );
    _expect(
      steps.any((step) => step['op'] == 'degree_match' && step['courses'] == 'failedGrades'),
      '${entry.key} 未给 failedGrades 打标',
    );
    _expect(
      steps.any((step) => step['id'].toString().endsWith('EmitRows') && step['input'] == 'gradeDegreeRows'),
      '${entry.key} 未 emit gradeDegreeRows',
    );
  }
  // 只约束 0.1.47 新增步骤：不得改写 planCourses，也不得把它当学位清单。
  for (final flowId in const ['refreshAcademics', 'setGradeSemester']) {
    final steps = ((document[flowId] as Map)['steps'] as List).cast<Map>();
    for (final step in steps) {
      final id = '${step['id']}';
      if (!id.startsWith('g47') && !id.startsWith('sg47')) continue;
      _expect(step['saveAs'] != 'planCourses', '$flowId.$id 改写了 planCourses');
      _expect(
        step['op'] != 'degree_match' || step['degreeCourses'] != 'planCourses',
        '$flowId.$id 用 planCourses 当学位清单',
      );
    }
  }
}

/// 校验培养方案页的真实路由：首次进入只跑本地动作，教务抓取保留给用户点击。
void _checkPlanRouting(
  Map<String, Object?> flows,
  Map<String, Object?> views,
) {
  final document = (flows['flows'] as Map).cast<String, Object?>();
  final localFlow = (document['refreshPlanState'] as Map?)?.cast<String, Object?>();
  _expect(localFlow != null, '缺少本地动作 refreshPlanState');
  final localSteps = (localFlow!['steps'] as List).cast<Map>();
  const networkOps = {'request', 'fetch_urls', 'http_pages', 'pdf_text', 'session_activate'};
  for (final step in localSteps) {
    _expect(
      !networkOps.contains(step['op']),
      'refreshPlanState 不应包含网络 op：${step['op']}',
    );
  }

  final plan = ((views['pages'] as Map)['plan'] as Map).cast<String, Object?>();
  final onLoad = '${plan['onLoad'] ?? ''}';
  _expect(onLoad.isNotEmpty, 'plan 页缺少 onLoad');
  final actions = (plan['actions'] as Map?)?.cast<String, Object?>() ?? const {};
  _expect(
    actions[onLoad] == 'refreshPlanState',
    'plan.onLoad($onLoad) 映射到 ${actions[onLoad]}，期望 refreshPlanState',
  );
  _expect(
    actions.values.contains('loadAcademicPlan'),
    'plan.actions 不再提供 loadAcademicPlan（用户点击入口丢失）',
  );
  _expect(
    actions.values.contains('loadPlanPdf'),
    'plan.actions 不再提供 loadPlanPdf',
  );

  final viewsText = jsonEncode(views);
  _expect(viewsText.contains('gradeDegreeRows'), '成绩视图未绑定 gradeDegreeRows');
}

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
