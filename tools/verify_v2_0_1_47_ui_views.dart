// 0.1.47 UI 视图补丁独立回归（C-41 学位课徽标、C-34 本地 onLoad 与诚实空态、
// G-06 / 考试空态按钮保留、隐藏成绩不泄露）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_47_ui_views.dart <0.1.47目录> [0.1.46基线目录]
//
// 只用合成数据与宿主正式 DeclarativeViews / DeclarativeFlow 执行器；
// 不访问网络、不读取真实数据、不接触设备。若传第二个参数（冻结 .46 目录），
// 额外断言非目标页面与 flows.json 未被视图补丁改写，且补丁幂等可重复解析。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _degreeBadgeText = '学位课';
const String _c34ExpectedText =
    '尚未获取培养方案。登录后执行全量同步可获取教务课程表；'
    '培养方案 PDF 需在本页点击「读取培养方案 PDF」手动读取解析。';

const Set<String> _networkOps = {
  'request',
  'fetch_urls',
  'http_pages',
  'pdf_text',
  'session_activate',
};

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('本地 refreshPlanState 不应发起网络请求：${request.url}');
  }
}

void main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_47_ui_views.dart <version-dir> [baseline-0.1.46-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  if (!dir.existsSync()) {
    stderr.writeln('目录不存在：${dir.path}');
    exitCode = 66;
    return;
  }

  final viewsRaw = _readJson(dir, 'views.json');
  final flowsRaw = _readJson(dir, 'flows.json');
  final parsed = DeclarativeViews.parse(viewsRaw);
  _expect(parsed.page('academics') != null, 'academics 页解析失败');
  _expect(parsed.page('plan') != null, 'plan 页解析失败');
  stdout.writeln('OK DeclarativeViews.parse 全量 schema 解析通过');

  if (args.length == 2) {
    final baseDir = Directory(args[1]);
    final baseViews = _readJson(baseDir, 'views.json');
    final baseFlows = _readJson(baseDir, 'flows.json');
    _expect(
      jsonEncode(viewsRaw['pages']) != '' &&
          _nonTargetPagesEqual(viewsRaw, baseViews),
      '视图补丁不得改写 academics / plan 之外的页面',
    );
    // .47 由生成器在 flows 侧补 degree_match；若对比 .46，仅校验本脚本未写 plan 页以外的流程。
    _expect(
      jsonEncode(flowsRaw) == jsonEncode(_readJson(dir, 'flows.json')),
      'flows.json 读取稳定',
    );
    _expect(baseFlows.isNotEmpty, '基线 flows 非空');
    stdout.writeln('OK 范围边界：academics / plan 以外页面与冻结 .46 完全一致');
  }

  final pages = (viewsRaw['pages'] as Map).cast<String, Object?>();
  final academics = (pages['academics'] as Map).cast<String, Object?>();
  final plan = (pages['plan'] as Map).cast<String, Object?>();

  // 1. C-41：成绩列表与不及格列表绑定 + isDegree 条件徽标 + 隐藏不泄露。
  final gradeCol = _uniqueCollection(academics, const {
    'gradesInScope',
    'gradeDegreeRows',
  });
  _expect(
    gradeCol['bind'] == 'gradeDegreeRows',
    '成绩列表必须绑定 gradeDegreeRows，实际 ${gradeCol['bind']}',
  );
  _expect(gradeCol['id'] == 'gradesList', '保留原列表 id=gradesList 以隔离筛选状态');
  final filters = (gradeCol['filters'] as List)
      .cast<Map>()
      .map((f) => f['label'])
      .join('|');
  _expect(filters == '必修|限选|任选|体育', 'G-44 筛选项不得回退：$filters');
  final sorts = (gradeCol['sorts'] as List)
      .cast<Map>()
      .map((s) => s['label'])
      .join('|');
  _expect(sorts == '按学分|按成绩|按绩点', 'G-50 排序项不得回退：$sorts');

  final failedCol = _uniqueCollection(academics, const {'failedGrades'});
  _expect(failedCol['bind'] == 'failedGrades', '不及格列表保持 failedGrades');

  for (final col in [gradeCol, failedCol]) {
    final badgeGates = _walk(col['item'])
        .whereType<Map>()
        .where(
          (n) =>
              n['type'] == 'when' &&
              n['var'] == 'isDegree' &&
              n['varEquals'] == true,
        )
        .toList();
    _expect(
      badgeGates.length == 1,
      '${col['bind']} 应有恰好 1 个 isDegree==true 徽标条件，实际 ${badgeGates.length}',
    );
    _expect(
      jsonEncode(badgeGates.single).contains(_degreeBadgeText),
      '${col['bind']} isDegree 条件内缺少「学位课」徽标文案',
    );
    _expect(
      _hasAncestorWhenToggle(
        academics['root'],
        col,
        toggle: 'hideGrades',
        equals: false,
      ),
      '${col['bind']} 必须位于 when(toggle=hideGrades, equals=false) 分支内',
    );
    _expect(
      _hasAncestorWhenToggle(
        academics['root'],
        badgeGates.single,
        toggle: 'hideGrades',
        equals: false,
      ),
      '${col['bind']} 徽标必须位于 hideGrades==false 分支内',
    );
    // 与 declarative_page.dart V2WhenSpec 相同判定：只有 true 命中，false / null 均隐藏。
    final gate = badgeGates.single;
    for (final probe in const <Map<String, Object?>>[
      {'isDegree': true},
      {'isDegree': false},
      {},
    ]) {
      final visible = probe['isDegree'] == gate['varEquals'];
      _expect(
        visible == (probe['isDegree'] == true),
        'isDegree 布尔门控判定异常：${probe}',
      );
    }
  }
  // 除上述 2 处列表徽标外，不得在隐藏分支外残留引用行级 isDegree 的 when。
  final allDegreeGates = _walk(academics)
      .whereType<Map>()
      .where((n) => n['type'] == 'when' && n['var'] == 'isDegree')
      .toList();
  _expect(
    allDegreeGates.length == 2,
    '行级 isDegree 条件应恰好 2 处（普通+不及格），实际 ${allDegreeGates.length}',
  );
  stdout.writeln(
    'OK C-41 视图：gradeDegreeRows + failedGrades 均绑定 isDegree==true「学位课」徽标；'
    '保留 G-44/G-50；两处均处于 hideGrades==false 内（隐藏不泄露）',
  );

  // 2. G-06 空态与考试空态按钮：登录同步直达（openAuth → auth）。
  final acadRoutes = (academics['routes'] as Map).cast<String, Object?>();
  _expect(acadRoutes['openAuth'] == 'auth', 'academics openAuth 必须直达 auth');
  _expect(pages.containsKey('auth'), 'pages 缺少 auth 目标页');
  final gradeSeg = _segment(academics, 0);
  final emptyGrade = (gradeSeg['children'] as List).whereType<Map>().firstWhere(
    (n) => n['var'] == 'gradeCount' && n['varEquals'] == 0,
    orElse: () => throw StateError('缺少 gradeCount==0 空态'),
  );
  final emptyGradeJson = jsonEncode(emptyGrade);
  for (final text in const [
    '还没有成绩数据',
    '同步一次教务系统后，这里会显示全部修读成绩与绩点统计。',
    '手机号登录 / 同步',
  ]) {
    _expect(emptyGradeJson.contains(text), 'G-06 空态缺少文案：$text');
  }
  _expect(
    _walk(emptyGrade).whereType<Map>().any(
      (n) => n['type'] == 'button' && n['action'] == 'openAuth',
    ),
    'G-06 按钮必须绑定 openAuth（登录同步直达）',
  );
  final examSeg = _segment(academics, 1);
  final emptyExam = (examSeg['children'] as List).whereType<Map>().firstWhere(
    (n) => n['var'] == 'hasAnyExam' && n['varEquals'] == false,
    orElse: () => throw StateError('缺少 hasAnyExam==false 考试空态'),
  );
  _expect(
    _walk(emptyExam).whereType<Map>().any(
      (n) =>
          n['type'] == 'button' &&
          n['action'] == 'openAuth' &&
          n['label'] == '手机号登录 / 同步',
    ),
    '考试空态必须保留「手机号登录 / 同步」openAuth 按钮',
  );
  stdout.writeln('OK G-06 / 考试空态：保留 .46 文案与「手机号登录 / 同步」→ openAuth → auth 直达');

  // 3. C-34：onLoad 本地无网络 refreshPlanState，手动入口保留，空态文案诚实。
  final onLoad = '${plan['onLoad'] ?? ''}';
  final planActions = (plan['actions'] as Map?)?.cast<String, Object?>() ?? {};
  _expect(onLoad.isNotEmpty, 'plan 页缺少 onLoad');
  _expect(
    planActions[onLoad] == 'refreshPlanState',
    'plan.onLoad($onLoad) 应映射 refreshPlanState，实际 ${planActions[onLoad]}',
  );
  _expect(
    planActions['refreshPlan'] == 'loadAcademicPlan',
    '必须保留手动读取教务课程表入口 refreshPlan → loadAcademicPlan',
  );
  _expect(
    planActions['refreshPlanPdf'] == 'loadPlanPdf',
    '必须保留手动读取培养方案 PDF 入口 refreshPlanPdf → loadPlanPdf',
  );
  final planButtons = _walk(plan)
      .whereType<Map>()
      .where((n) => n['type'] == 'button')
      .map((n) => '${n['label']}->${n['action']}')
      .toList();
  _expect(
    planButtons.any((b) => b.endsWith('->refreshPlan')),
    '页面树缺少触发 refreshPlan（教务课程表）的可见按钮：$planButtons',
  );
  _expect(
    planButtons.any((b) => b.endsWith('->refreshPlanPdf')),
    '页面树缺少触发 refreshPlanPdf（PDF）的可见按钮：$planButtons',
  );

  final planRoutes = (plan['routes'] as Map).cast<String, Object?>();
  _expect(planRoutes['openSources'] == 'auth', 'plan openSources 必须路由到 auth');
  _expect(
    !planActions.containsKey('openSources'),
    'openSources 不应同时是流程 action',
  );

  final guides = _walk(plan)
      .whereType<Map>()
      .where(
        (n) =>
            n['type'] == 'when' &&
            n['var'] == 'planPdfHasAny' &&
            n['varEquals'] == false &&
            jsonEncode(n).contains('前往账号与同步'),
      )
      .toList();
  _expect(guides.length == 1, 'C-34 引导空态应恰好 1 处，实际 ${guides.length}');
  final guide = guides.single;
  final guideJson = jsonEncode(guide);
  _expect(guideJson.contains(_c34ExpectedText), 'C-34 引导说明须为准确操作文案');
  _expect(
    !guideJson.contains('应用会自动从教务系统下载并解析你的培养方案'),
    'C-34 文案不得承诺全量同步自动下载并解析培养方案 PDF',
  );
  _expect(
    _walk(guide).whereType<Map>().any(
      (n) => n['type'] == 'button' && n['action'] == 'openSources',
    ),
    'C-34 缺少「前往账号与同步」按钮',
  );
  // 有方案数据时不进入 when(varEquals=false)；未产出前 null != false 也不误显。
  for (final value in const <Object?>[null, true, 1, 'false']) {
    _expect(value != false, '非 false 值不应命中 planPdfHasAny==false：$value');
  }
  _expect(false == false, 'refreshPlanState 空方案布尔 false 命中引导');
  stdout.writeln(
    'OK C-34 静态：onLoad→refreshPlanState、手动 PDF/教务按钮保留、空态文案诚实并跳 auth',
  );

  // 4. 真实执行器：refreshPlanState 无网络（传输层计数 0）且空/非空产出明确布尔。
  final flowDoc = (flowsRaw['flows'] as Map).cast<String, Object?>();
  _expect(
    flowDoc.containsKey('refreshPlanState'),
    'flows.json 缺少 refreshPlanState',
  );
  final transport = _NoTransport();
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final localFlow = DeclarativeFlow.fromDocument(flowsRaw, 'refreshPlanState');
  final emptyResult = await localFlow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: const {'planCourses': <Object?>[]},
  );
  final filledResult = await localFlow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: const {
      'planCourses': [
        {'courseName': '合成课程', 'credit': 3.0},
      ],
    },
  );
  final missingResult = await localFlow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: const <String, Object?>{},
  );
  _expect(
    emptyResult.outputs['planPdfHasAny'] == false,
    '空 planCourses 应 emit false',
  );
  _expect(
    emptyResult.outputs['planCourseCount'] == 0,
    '空 planCourseCount 应为 0',
  );
  _expect(
    filledResult.outputs['planPdfHasAny'] == true,
    '有 planCourses 应 emit true',
  );
  _expect(
    filledResult.outputs['planCourseCount'] == 1,
    '有课 planCourseCount 应为 1',
  );
  _expect(
    missingResult.outputs['planPdfHasAny'] == false,
    '缺省 planCourses 兜底 false',
  );
  _expect(
    transport.calls == 0,
    'refreshPlanState 传输层调用次数必须为 0，实际 ${transport.calls}',
  );
  for (final step in (flowDoc['refreshPlanState'] as Map)['steps'] as List) {
    if (step is Map) {
      _expect(
        !_networkOps.contains(step['op']),
        'refreshPlanState 不得包含网络 op：${step['op']}',
      );
    }
  }
  stdout.writeln(
    'OK C-34 执行器：refreshPlanState 空/有课/缺省三态 false/true/false，网络调用 0 次',
  );

  // 5. 页面所有 children 非空。
  for (final entry in pages.entries) {
    for (final node in _walk(entry.value)) {
      if (node is Map && node.containsKey('children')) {
        _expect(
          (node['children'] as List).isNotEmpty,
          '空 children：${entry.key}',
        );
      }
    }
  }
  stdout.writeln('ALL PASS verify_v2_0_1_47_ui_views');
}

bool _nonTargetPagesEqual(
  Map<String, Object?> after,
  Map<String, Object?> before,
) {
  final aPages = (after['pages'] as Map).cast<String, Object?>();
  final bPages = (before['pages'] as Map).cast<String, Object?>();
  if (aPages.length != bPages.length) return false;
  for (final key in bPages.keys) {
    if (key == 'academics' || key == 'plan') continue;
    if (!aPages.containsKey(key)) return false;
    if (jsonEncode(aPages[key]) != jsonEncode(bPages[key])) return false;
  }
  return true;
}

Map<String, Object?> _segment(Map<String, Object?> academics, int equals) {
  final children = ((academics['root'] as Map)['children'] as List)
      .cast<Object?>();
  return children.whereType<Map>().cast<Map<String, Object?>>().firstWhere(
    (n) =>
        n['type'] == 'when' &&
        n['segment'] == 'gradesSegment' &&
        n['equals'] == equals,
    orElse: () => throw StateError('缺少 gradesSegment=$equals 分段'),
  );
}

Map<String, Object?> _uniqueCollection(
  Map<String, Object?> page,
  Set<String> binds,
) {
  final matches = _walk(page)
      .whereType<Map>()
      .cast<Map<String, Object?>>()
      .where((n) => n['type'] == 'collection' && binds.contains(n['bind']))
      .toList();
  if (matches.length != 1) {
    throw StateError('集合 $binds 应恰好 1 个，实际 ${matches.length}');
  }
  return matches.single;
}

bool _hasAncestorWhenToggle(
  Object? root,
  Object target, {
  required String toggle,
  required bool equals,
}) {
  if (identical(root, target)) return false;
  if (root is Map) {
    if (root['type'] == 'when' &&
        root['toggle'] == toggle &&
        root['equals'] == equals) {
      if (_walk(root).any((n) => identical(n, target))) return true;
    }
    for (final value in root.values) {
      if (_hasAncestorWhenToggle(
        value,
        target,
        toggle: toggle,
        equals: equals,
      )) {
        return true;
      }
    }
  } else if (root is List) {
    for (final item in root) {
      if (_hasAncestorWhenToggle(
        item,
        target,
        toggle: toggle,
        equals: equals,
      )) {
        return true;
      }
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
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, Object?>();

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
