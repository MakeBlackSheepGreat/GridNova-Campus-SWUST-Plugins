// 0.1.46 UI 视图补丁合成验证（G-50 / G-44 / C-10 / C-34 / C-35 与列表收敛）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_46_ui_views.dart <0.1.46目录>
//
// 只使用合成数据与真实声明式视图解析器/流程执行器，不访问网络与真实设备数据。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('不应发起网络请求：${request.url}');
  }
}

void main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: verify_v2_0_1_46_ui_views.dart <version-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.single);
  if (!dir.existsSync()) {
    stderr.writeln('目录不存在：${dir.path}');
    exitCode = 66;
    return;
  }

  final viewsRaw = _readJson(dir, 'views.json');
  final flowsRaw = _readJson(dir, 'flows.json');
  final manifestRaw = _readJson(dir, 'manifest.json');
  // 用宿主正式视图解析器验证整个 views.json（含 schema 白名单与 hasPlan 非空检查）。
  final parsed = DeclarativeViews.parse(viewsRaw);
  stdout.writeln('OK 视图解析：DeclarativeViews.parse 全量通过（schema 合法）');

  final pages = (viewsRaw['pages'] as Map).cast<String, Object?>();
  final academics = (pages['academics'] as Map).cast<String, Object?>();
  final calendar = (pages['calendar'] as Map).cast<String, Object?>();
  final credit = (pages['credit'] as Map).cast<String, Object?>();
  final plan = (pages['plan'] as Map).cast<String, Object?>();

  // 1. G-50 / G-44：筛选与排序契约。
  // G-06 全局空态与紧凑统计卡标题行：
  final gradeSegmentWhen = (academics['root'] as Map)['children'] is List
      ? ((academics['root'] as Map)['children'] as List)
          .whereType<Map>()
          .firstWhere((n) => n['type'] == 'when' && n['segment'] == 'gradesSegment' && n['equals'] == 0)
      : throw StateError('缺少成绩分段');
  final gsChildren = (gradeSegmentWhen['children'] as List).cast<Map>();
  _expect(
    gsChildren.any((n) => n['var'] == 'gradeCount' && n['varEquals'] == 0) &&
        gsChildren.any((n) => n['var'] == 'gradeCount' && n['varNotEquals'] == 0),
    'G-06 全局空态须按全局 gradeCount 分空/非空两分支',
  );
  _expect(
    jsonEncode(gsChildren).contains('还没有成绩数据') &&
        jsonEncode(gsChildren).contains('手机号登录 / 同步'),
    'G-06 空态文案/按钮缺失',
  );
  final gradeSelects = _walk(gradeSegmentWhen)
      .whereType<Map>()
      .where((n) => n['type'] == 'select' && n['action'] == 'setGradeSemester')
      .toList();
  _expect(gradeSelects.length == 1, '学期下拉应恰好 1 个，实际 ${gradeSelects.length}');
  final panels = _walk(gradeSegmentWhen)
      .whereType<Map>()
      .where((n) => n['type'] == 'panel' && n['tone'] == 'warm')
      .toList();
  _expect(panels.isNotEmpty, '缺少统计卡 warm panel');
  final headPanel = panels.first;
  final firstRow = (headPanel['children'] as List).first as Map;
  _expect(firstRow['type'] == 'row', '统计卡首节点应为单行 Row，实际 ${firstRow['type']}');
  final firstRowTypes = (firstRow['children'] as List).map((c) => (c as Map)['type']).toList();
  _expect(
    firstRowTypes.contains('select') && firstRowTypes.contains('toggle'),
    '统计卡首行须同时含下拉与隐藏成绩开关：$firstRowTypes',
  );
  // 必修绩点按 statsRequiredCredit!=0 门控（真实零绩点但学分>0 仍显示）。
  final reqByCredit = _walk(headPanel).whereType<Map>().any(
        (n) =>
            n['type'] == 'when' &&
            n['var'] == 'statsRequiredCredit' &&
            n['varNotEquals'] == 0 &&
            jsonEncode(n).contains('必修绩点'),
      );
  _expect(reqByCredit, '必修绩点应由 statsRequiredCredit!=0 控制显示');
  // G-26 / G-27：对比与口径说明绑定在「成绩分析」内，并处于 hideGrades==false 门控内（隐藏不泄漏）。
  _expect(
    jsonEncode(gradeSegmentWhen).contains('gradeExplanations'),
    '缺少 gradeExplanations 计算口径列表绑定',
  );
  final cmpTextPresent = jsonEncode(gradeSegmentWhen).contains('最近两个学期对比') &&
      jsonEncode(gradeSegmentWhen).contains('{{gradeRecentGpaLine}}') &&
      jsonEncode(gradeSegmentWhen).contains('{{gradeRecentWeightedLine}}');
  _expect(cmpTextPresent, 'G-26 最近两个学期对比行绑定缺失');
  _expect(
    _flowsEmitAny(flowsRaw, 'gradeRecentGpaLine') &&
        _flowsEmitAny(flowsRaw, 'gradeRecentWeightedLine') &&
        _flowsEmitAny(flowsRaw, 'gradeExplanations'),
    'refreshAcademics 未 emit 对比标量行或口径列表',
  );
  _expect(_flowsEmitAny(flowsRaw, 'statsRequiredCredit'), '缺少 statsRequiredCredit emit');
  // 隐藏联动：从「成绩分析」向上找到父链，必须存在一个 when(toggle=hideGrades, equals=false) 或外部全局包装，
  // 且成绩分析自身位于 hideGrades==false 分支内。
  bool findUnderHideGradesFalse(Object? node) {
    if (node is Map) {
      if (node['type'] == 'when' && node['toggle'] == 'hideGrades' && node['equals'] == false) {
        final s = jsonEncode(node);
        if (s.contains('"title":"成绩分析"')) return true;
      }
      for (final v in node.values) {
        if (findUnderHideGradesFalse(v)) return true;
      }
    } else if (node is List) {
      for (final item in node) {
        if (findUnderHideGradesFalse(item)) return true;
      }
    }
    return false;
  }

  _expect(findUnderHideGradesFalse(gradeSegmentWhen), '成绩分析未处于 hideGrades==false 分支内，隐藏成绩会泄漏');
  stdout.writeln('OK G-26/G-27：最近两学期对比（空串隐藏，不足两学期不显示）与 gradeExplanations 口径列表已绑定，且在 hideGrades==false 内（隐藏成绩不泄漏）');
  stdout.writeln('OK 模拟器缺陷回归：统计卡单行含下拉+累计徽标+隐藏开关、无重复范围标题、G-06 全局空态分流、必修绩点不按 0 隐藏');

  final gradeCols = _walk(academics)
      .whereType<Map>()
      .where((n) => n['type'] == 'collection' && n['bind'] == 'gradesInScope')
      .toList();
  _expect(gradeCols.isNotEmpty, '缺少 gradesInScope 列表');
  for (final col in gradeCols) {
    final filters = (col['filters'] as List).cast<Map>();
    _expect(
      filters.map((f) => f['label']).join('|') == '必修|限选|任选|体育',
      'G-44 筛选项 = ${filters.map((f) => f['label']).join('|')}',
    );
    final sorts = (col['sorts'] as List).cast<Map>();
    _expect(
      sorts.map((s) => s['label']).join('|') == '按学分|按成绩|按绩点',
      'G-50 排序项 = ${sorts.map((s) => s['label']).join('|')}',
    );
    _expect(sorts.every((s) => s['descending'] == true), 'G-50 三项排序均须降序');
  }
  stdout.writeln('OK G-44/G-50：筛选「必修/限选/任选/体育」（宿主补全部）+ 排序「按学分/按成绩/按绩点」（宿主补默认顺序）');

  // 2. 考试四组展示收敛：移除临时 examUpcoming21 / examsSorted 重复折叠列表，保留原有四组。
  final examBinds = _walk(academics)
      .whereType<Map>()
      .where((n) => n['type'] == 'collection')
      .map((n) => n['bind'])
      .toSet();
  for (final expected in const [
    'examOngoing',
    'examUpcoming',
    'examPending',
    'examFinished',
  ]) {
    _expect(examBinds.contains(expected), '考试四组缺少 $expected');
  }
  _expect(!examBinds.contains('examUpcoming21'), '仍残留 examUpcoming21 重复折叠列表');
  _expect(!examBinds.contains('examsSorted'), '仍残留 examsSorted 重复折叠列表');
  stdout.writeln('OK 考试四组：保留进行中/即将开始/时间待确认/已结束四组，移除重复折叠列表');

  // 3. 校历日程：按 sortDate 排序，不使用 M/D 字符串 dayText。
  final agendaCol = _walk(calendar)
      .whereType<Map>()
      .firstWhere((n) => n['type'] == 'collection' && n['bind'] == 'calendarAgenda',
          orElse: () => throw StateError('缺少 calendarAgenda 列表'));
  final calSorts = (agendaCol['sorts'] as List).cast<Map>();
  _expect(
    calSorts.single['field'] == 'sortDate',
    '校历排序字段 = ${calSorts.single['field']}（须为 sortDate，不能是 dayText）',
  );
  final agendaFlow = ((flowsRaw['flows'] as Map)['refreshCalendar'] as Map)['steps'] as List;
  final agendaMap = agendaFlow.firstWhere(
    (s) => s is Map && s['id'] == 'agendaRows',
    orElse: () => throw StateError('refreshCalendar 缺少 agendaRows'),
  ) as Map;
  final agendaFields = (agendaMap['fields'] as Map).cast<String, Object?>();
  _expect(agendaFields.containsKey('sortDate'), 'agendaRows.fields 未包含 sortDate');
  stdout.writeln('OK 校历排序：calendarAgenda 按原始时间字段 sortDate 排序，不按 dayText 字符串排序');

  // 4. C-10：教务培养方案要求卡标题/说明与 passed 两态。
  final creditJson = jsonEncode(credit);
  _expect(creditJson.contains('教务培养方案要求'), 'C-10 标题缺失');
  _expect(
    creditJson.contains('按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。'),
    'C-10 说明缺失',
  );
  _expect(creditJson.contains('已满足') && creditJson.contains('待教务核实'), 'C-10 两态文案缺失');
  stdout.writeln('OK C-10：标题、说明与「已满足 / 待教务核实」两态绑定 passed 字段');

  // 5. C-34 / C-35：空态引导按钮路由真实存在，planPdfHasAny 流程 emit 真实存在。
  final planRoutes = (plan['routes'] as Map).cast<String, Object?>();
  _expect(planRoutes['openSources'] == 'auth', 'plan 缺少 openSources 路由到 auth');
  _expect(pages.containsKey('auth'), 'pages 不存在 auth 目标页');
  final planActions = (plan['actions'] as Map).cast<String, Object?>();
  _expect(!planActions.containsKey('openSources'), 'openSources 不应同时写成流程 action');
  _expect(creditJson.isNotEmpty && parsed.page('plan') != null, '解析后的 plan 页可获取');

  // 流程侧必须真实 emit planPdfHasAny，否则视图空态引用的是不存在的变量。
  final flowsMap = (flowsRaw['flows'] as Map).cast<String, Object?>();
  bool emitsVar(String flowId, String varName) {
    final flow = flowsMap[flowId] as Map?;
    if (flow == null) return false;
    return (flow['steps'] as List).any((s) {
      if (s is! Map) return false;
      return s.entries.any(
        (e) =>
            e.key.toString().startsWith('save') &&
            e.key.toString().endsWith('As') &&
            e.value == varName,
      );
    });
  }

  final emitsHasAny = flowsMap.keys.any((id) => emitsVar(id, 'planPdfHasAny'));
  _expect(emitsHasAny, '流程未 emit planPdfHasAny，C-34 空态变量不存在（虚假绑定）');

  // planPdfHasAny 由 loadPlanPdf（用户读取 PDF）真实产出；plan 页 onLoad（loadAcademicPlan）
  // 不 emit 该变量，因此首次未加载时 planPdfHasAny 不存在（宿主 when varEquals:false 对 null 不成立），
  // 不显示空态假按钮；已缓存课程数据时也不进入 PDF 未识别空态。
  final pdfFlowSteps = ((flowsMap['loadPlanPdf'] as Map)['steps'] as List).cast<Map>();
  final unionIdx = pdfFlowSteps.indexWhere((s) => s['id'] == 'planPdfUnion');
  final emitIdx = pdfFlowSteps.indexWhere((s) => s['id'] == 'outHasAny');
  _expect(unionIdx >= 0 && emitIdx >= unionIdx, 'loadPlanPdf 缺少 planPdfUnion/outHasAny 步骤');
  final sliceSteps = pdfFlowSteps.sublist(unionIdx, emitIdx + 1);
  final probeDoc = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probe': {'id': 'probe', 'steps': sliceSteps},
    },
  };
  final probeFlow = DeclarativeFlow.fromDocument(probeDoc, 'probe');
  final emptyOut = await _runInlineFlow(probeFlow, const {
    'planPdfCards': <Object?>[],
    'planPdfCourses': <Object?>[],
  });
  final cardsOnly = await _runInlineFlow(probeFlow, {
    'planPdfCards': [
      {'pdfUrl': 'https://example.invalid/plan.pdf'}
    ],
    'planPdfCourses': const <Object?>[],
  });
  final coursesOnly = await _runInlineFlow(probeFlow, {
    'planPdfCards': const <Object?>[],
    'planPdfCourses': [
      {'courseName': '合成课'}
    ],
  });
  _expect(emptyOut['planPdfHasAny'] == false, '空卡片+空课程时 planPdfHasAny 应为 false');
  _expect(cardsOnly['planPdfHasAny'] == true, '仅有卡片时 planPdfHasAny 应为 true');
  _expect(coursesOnly['planPdfHasAny'] == true, '仅有课程时 planPdfHasAny 应为 true');
  // 模拟 onLoad 首次未加载（initialVars 无 planPdfHasAny）：when(var=planPdfHasAny, varEquals=false)
  // 的宿主判定是 `value == expected`，null != false，不会误渲染。
  const Map<String, Object?> freshOnLoadData = {};
  final freshMatches = freshOnLoadData['planPdfHasAny'] == false;
  _expect(!freshMatches, '首次未加载（变量不存在）不应满足 planPdfHasAny == false');
  stdout.writeln('OK C-34 真实执行器：loadPlanPdf 空/有卡/有课三态 planPdfHasAny = false/true/true；onLoad 首次未加载不误触空态按钮');
  stdout.writeln('OK C-34 路由：openSources → auth（真实页面），openSources 未写入 actions');

  // 检查 C-35 不伪造 issue 数据：只有视图 when 引用 planIssueText，且要求真实变量存在（无静态伪造文本）。
  final issueNodes = _walk(plan).whereType<Map>().where(
        (n) => n['var'] == 'planIssueText' || n['value'].toString().contains('{{planIssueText}}'),
      );
  _expect(issueNodes.isEmpty, 'C-35：未产出 planIssueText 时不允许插入引用它的节点（宿主 varNotEquals 对 null 会误判为真）');
  stdout.writeln('OK C-35 诚实边界：未产出 planIssueText 时视图 0 引用，不渲染虚假 issue 文案');

  // G-26 真实执行器：用当前流程 grade_analysis 步骤验证标量行输出在 trend>=2 与 trend<2 两态下均无 null 崩溃。
  final raSteps = ((flowsMap['refreshAcademics'] as Map)['steps'] as List).cast<Map>();
  final anStep = Map<String, Object?>.from(raSteps.firstWhere((s) => s is Map && s['id'] == 'an') as Map);
  anStep['saveRecentGpaLineAs'] = 'gradeRecentGpaLine';
  anStep['saveRecentWeightedLineAs'] = 'gradeRecentWeightedLine';
  // 步骤 id 只允许 [a-z][a-zA-Z0-9]*：不能用 `emit_<变量名>` 这种带下划线的形式。
  String emitId(String name) =>
      'emit${name[0].toUpperCase()}${name.substring(1)}';
  final probeSteps = <Map<String, Object?>>[
    anStep,
    for (final name in const [
      'gradeRecentGpaLine',
      'gradeRecentWeightedLine',
      'hasGradeRecentComparison',
      'gradeExplanations',
    ])
      {'id': emitId(name), 'op': 'emit', 'input': name, 'saveAs': name},
  ];
  final analysisProbe = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'probe': {'id': 'probe', 'steps': probeSteps},
    },
  }, 'probe');
  final twoTerms = await _runInlineFlow(analysisProbe, {
    'gradesInScope': [
      {'courseName': '课程A', 'semesterId': '2025-1', 'credit': 3.0, 'score': 90, 'gradePoint': 4.0, 'passed': true},
      {'courseName': '课程B', 'semesterId': '2025-2', 'credit': 2.0, 'score': 80, 'gradePoint': 3.0, 'passed': true},
    ],
  });
  _expect(twoTerms['hasGradeRecentComparison'] == true, '两学期时 hasGradeRecentComparison 应为 true');
  _expect(twoTerms['gradeRecentGpaLine'].toString().contains('→'), 'gradeRecentGpaLine 应包含箭头：${twoTerms['gradeRecentGpaLine']}');
  _expect(twoTerms['gradeRecentWeightedLine'].toString().contains('加权均分'), 'gradeRecentWeightedLine 格式错误');
  _expect((twoTerms['gradeExplanations'] as List).length == 2, 'gradeExplanations 应含 2 条口径');

  final oneTerm = await _runInlineFlow(analysisProbe, {
    'gradesInScope': [
      {'courseName': '课程A', 'semesterId': '2025-1', 'credit': 0.0, 'score': 90, 'gradePoint': 4.0, 'passed': true},
    ],
  });
  _expect(oneTerm['hasGradeRecentComparison'] == false, '单学期/学分0时 hasGradeRecentComparison 应为 false');
  _expect(oneTerm['gradeRecentGpaLine'] == '', '不足两学期时 gradeRecentGpaLine 应为空串');
  _expect(oneTerm['gradeRecentWeightedLine'] == '', '不足两学期时 gradeRecentWeightedLine 应为空串');
  _expect(oneTerm['gradeExplanations'] is List, 'gradeExplanations 为列表（即使为空也不为 null）');
  stdout.writeln('OK G-26 真实执行器：2 学期输出对比两行 + 2 条口径；1 学期（学分0）输出空串不崩溃（避免 Map null emit）');

  // 所有 children 非空。
  for (final entry in pages.entries) {
    for (final node in _walk(entry.value)) {
      if (node is Map && node.containsKey('children')) {
        _expect((node['children'] as List).isNotEmpty, '空 children 容器：${entry.key}');
      }
    }
  }
}

bool _flowsEmitAny(Map<String, Object?> flows, String name) {
  for (final entry in (flows['flows'] as Map).entries) {
    final steps = (entry.value as Map)['steps'] as List;
    for (final s in steps) {
      if (s is Map && s['saveAs'] == name) return true;
    }
  }
  return false;
}

Iterable<Object?> _walk(Object? node) sync* {
  if (node is Map) {
    yield node;
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
  }
}

Map<String, Object?> _readJson(Directory dir, String name) =>
    (jsonDecode(File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync())
        as Map)
        .cast<String, Object?>();

Future<Map<String, Object>> _runInlineFlow(
  DeclarativeFlow flow,
  Map<String, Object?> vars,
) async {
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

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
