// 0.1.49 UI 视图补丁独立回归（真实 DeclarativeFlow 输出 + 类型化 ViewNode 渲染模拟）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_49_ui_views.dart <0.1.49目录> [0.1.48基线目录]

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _errorText = '请输入有效数字';
const String _rangeErrorText = '请检查目标绩点、课程学分和预计分数范围';
const Set<String> _networkOps = {
  'request',
  'fetch_urls',
  'http_pages',
  'pdf_text',
  'session_activate',
};

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本验证流程不应发起网络请求：${request.url}');
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_49_ui_views.dart <0.1.49-dir> [0.1.48-baseline-dir]',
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
  final academics = parsed.page('academics');
  _expect(academics != null, 'academics 页解析失败');

  if (args.length == 2) {
    final baseViews = _readJson(Directory(args[1]), 'views.json');
    final basePages = (baseViews['pages'] as Map).cast<String, Object?>();
    final pages = (viewsRaw['pages'] as Map).cast<String, Object?>();
    for (final key in basePages.keys) {
      if (key == 'academics') continue;
      _expect(
        jsonEncode(pages[key]) == jsonEncode(basePages[key]),
        '非目标页面 $key 不得被改写',
      );
    }
  }

  final tmp = Directory.systemTemp.createTempSync('gn49_views_idem_');
  try {
    for (final name in ['views.json', 'flows.json']) {
      File('${tmp.path}${Platform.pathSeparator}$name').writeAsStringSync(
        File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync(),
        flush: true,
      );
    }
    final once = File(
      '${tmp.path}${Platform.pathSeparator}views.json',
    ).readAsStringSync();
    final py = Platform.isWindows ? 'python' : 'python3';
    final script = File(
      Platform.script.toFilePath(),
    ).parent.uri.resolve('patch_v2_0_1_49_views.py');
    final proc = await Process.run(py, [
      script.toFilePath(),
      '--target',
      tmp.path,
    ]);
    _expect(proc.exitCode == 0, '幂等复跑补丁失败：${proc.stderr}');
    final twice = File(
      '${tmp.path}${Platform.pathSeparator}views.json',
    ).readAsStringSync();
    _expect(once == twice, '补丁必须原地幂等');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('OK 视图 schema 解析、页面边界、补丁原地幂等通过');

  final page = academics!;
  for (final row in _nodesOfType<V2RowSpec>(page.root)) {
    _expect(
      row.flex.isEmpty || row.flex.length == row.children.length,
      'academics 存在 flex 长度与 children 不等的 Row',
    );
  }
  final dialogs = _nodesOfType<V2DialogSpec>(
    page.root,
  ).where((d) => d.title != null).toList();
  final trialDialog = dialogs.firstWhere(
    (d) => d.fields.any((f) => f.name == 'targetGpa'),
  );
  final rawDialog = jsonEncode(_findRawDialog(viewsRaw));
  _expect(rawDialog.contains(_errorText), '试算缺少 errorText=$_errorText');
  _expect(
    rawDialog.contains(_rangeErrorText),
    '试算缺少 rangeErrorText=$_rangeErrorText',
  );
  final targetField = trialDialog.fields.firstWhere(
    (f) => f.name == 'targetGpa',
  );
  final creditsField = trialDialog.fields.firstWhere(
    (f) => f.name == 'projectedCredits',
  );
  final scoreField = trialDialog.fields.firstWhere(
    (f) => f.name == 'projectedScore',
  );
  _expect(targetField.min != null && targetField.max != null, 'targetGpa 缺区间');
  _expect(creditsField.min != null, 'projectedCredits 缺下限');
  _expect(
    scoreField.min != null && scoreField.max != null,
    'projectedScore 缺区间',
  );
  final whenVars = <String>[];
  void collectWhen(Object? node) {
    if (node is Map) {
      if (node['type'] == 'when' && node['var'] is String) {
        whenVars.add(node['var'] as String);
      }
      for (final value in node.values) {
        collectWhen(value);
      }
    } else if (node is List) {
      for (final item in node) {
        collectWhen(item);
      }
    }
  }

  collectWhen(jsonDecode(rawDialog)['children']);
  _expect(
    whenVars.contains('trialDone'),
    '试算结果外层应以 trialDone 条件控制（宿主弹窗据此在打开/失败时隐藏旧结果），实际 $whenVars',
  );
  stdout.writeln('OK 试算字段 min/max、errorText/rangeErrorText 与结果可见性绑定通过');

  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
        PermissionRequest(capability: PluginCapability.dataRead),
      ]),
    },
  );
  Future<Map<String, Object>> runFlow(
    String flowId,
    Map<String, Object?> vars,
  ) async {
    final storage = MemoryPluginStorage();
    if (vars['gradeSemesterScope'] != null) {
      await storage.write(
        _pluginId,
        'grade_semester_scope',
        '${vars['gradeSemesterScope']}',
      );
    }
    final scopedBroker = HostBroker(
      transport: _NoTransport(),
      storage: storage,
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
          PermissionRequest(capability: PluginCapability.dataRead),
        ]),
      },
    );
    final flow = DeclarativeFlow.fromDocument(flowsRaw, flowId);
    final result = await flow.run(
      broker: scopedBroker,
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: vars,
    );
    return result.outputs;
  }

  final grades = <Map<String, Object?>>[
    for (var i = 0; i < 10; i++)
      {
        'courseName': '本学期$i',
        'semesterId': '2026-2027-1',
        'credit': 2.0,
        'score': i == 0 ? 45.0 : (i == 1 ? null : 70.0 + i * 2),
        if (i == 1)
          'gradePoint': null
        else
          'gradePoint': (70.0 + i * 2) / 10 - 5,
        'passed': i != 0,
      },
    for (var i = 0; i < 4; i++)
      {
        'courseName': '上学期$i',
        'semesterId': '2025-2026-2',
        'credit': 3.0,
        'score': 85.0,
        'gradePoint': 3.5,
        'passed': true,
      },
  ];
  final semesters = const <Map<String, Object?>>[
    {'id': '2025-2026-2', 'name': '上学期', 'startDate': '2026-02-20'},
    {'id': '2026-2027-1', 'name': '本学期', 'startDate': '2026-08-31'},
  ];
  final refresh = await runFlow('refreshAcademics', {
    'semesters': semesters,
    'grades': grades,
    'exams': const <Object?>[],
    'planCourses': const <Object?>[],
    'planDegreeCourses': const <Object?>[],
    'calendarEvents': const <Object?>[],
    'gradeSemesterScope': '2026-2027-1',
  });
  _expect(refresh['gradeFilteredCount'] == 10, '筛选计数应为 10');
  _expect(refresh['anTrendCount'] == 2, '趋势必须保留全部 2 个学期');

  final bars = _nodesOfType<V2BarsSpec>(
    page.root,
  ).where((b) => b.items.length == 6).toList();
  _expect(bars.length == 1, '应恰有一个六档分布图');
  final bar = bars.single;
  final barValues = [for (final item in bar.items) item.value.field];
  _expect(
    jsonEncode(barValues) ==
        jsonEncode([
          'anBucket90',
          'anBucket80',
          'anBucket70',
          'anBucket60',
          'anBucketFail',
          'anNonNumeric',
        ]),
    '分布图必须绑定分布桶：$barValues',
  );
  for (final item in bar.items) {
    _expect(
      item.max?.field == 'gradeFilteredCount',
      '分布条 max 应绑定筛选计数 gradeFilteredCount，实际 ${item.max?.field}',
    );
  }
  final titleText = _nodesOfType<V2TextSpec>(page.root)
      .map((t) => t.value.template ?? t.value.literal ?? '')
      .where((t) => t.contains('当前筛选分布'));
  _expect(titleText.length == 1, '应有一个筛选分布标题');
  _expect(
    titleText.single.contains('gradeFilteredCount') &&
        !titleText.single.contains('{{gradeCount}}'),
    '筛选分布标题必须使用 gradeFilteredCount，实际 $titleText',
  );
  final trendCollections = _nodesOfType<V2CollectionSpec>(
    page.root,
  ).where((c) => c.bind == 'anTrend').toList();
  _expect(trendCollections.length == 1, '趋势列表应绑定 anTrend');

  final switched = await runFlow('setGradeSemester', {
    'semesters': semesters,
    'grades': grades,
    'gradeSemesterScope': '2025-2026-2',
  });
  _expect(switched['gradeFilteredCount'] == 4, '切换后筛选计数应为 4');
  _expect(switched['anTrendCount'] == 2, '切换后趋势仍为 2 个学期');
  final switchedBucketSum = _bucketSum(switched);
  _expect(switchedBucketSum == 4, '切换后分布桶合计应为 4，实际 $switchedBucketSum');
  stdout.writeln('OK 分布计数/标题随筛选变化（10→4），分布桶合计一致，趋势恒为全量 2 学期');

  // 验证 G-37/38 对应的 gpaTrial 后端：合法边界可算，非数字与越界都失败。
  final validTrial = await runFlow('gpaTrial', {
    'simGpa': 3.0,
    'simCredits': 20.0,
    'targetGpa': '3.5',
    'projectedCredits': '3',
    'projectedScore': '85',
  });
  _expect(validTrial['trialDone'] == 'yes', '合法试算应产出 trialDone=yes');
  _expect('${validTrial['trialProjected']}'.contains('.'), '试算绩点应格式化');
  for (final bad in [
    {'targetGpa': 'abc', 'projectedCredits': '3', 'projectedScore': '85'},
    {'targetGpa': 'NaN', 'projectedCredits': '3', 'projectedScore': '85'},
    {'targetGpa': 'Infinity', 'projectedCredits': '3', 'projectedScore': '85'},
    {'targetGpa': '5.5', 'projectedCredits': '3', 'projectedScore': '85'},
    {'targetGpa': '3.5', 'projectedCredits': '0', 'projectedScore': '85'},
    {'targetGpa': '3.5', 'projectedCredits': '3', 'projectedScore': '101'},
  ]) {
    var failed = false;
    try {
      await runFlow('gpaTrial', {'simGpa': 3.0, 'simCredits': 20.0, ...bad});
    } on PluginFailure catch (error) {
      failed = error.code == 'FLOW_INPUT_INVALID';
    }
    _expect(failed, '非法试算输入必须被后端拒绝：$bad');
  }
  stdout.writeln(
    'OK gpaTrial 合法输入成功，非数字/NaN/Infinity/越界输入均抛 FLOW_INPUT_INVALID',
  );
}

int _bucketSum(Map<String, Object> out) => [
  out['anBucket90'],
  out['anBucket80'],
  out['anBucket70'],
  out['anBucket60'],
  out['anBucketFail'],
  out['anNonNumeric'],
].fold<int>(0, (sum, value) => sum + (value is num ? value.round() : 0));

Map<String, Object?> _findRawDialog(Map<String, Object?> views) {
  Object? found;
  void walk(Object? node) {
    if (found != null) return;
    if (node is Map) {
      if (node['type'] == 'dialog' && node['title'] == '绩点试算') {
        found = node;
        return;
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final item in node) {
        walk(item);
      }
    }
  }

  walk(views);
  return (found as Map).cast<String, Object?>();
}

Iterable<T> _nodesOfType<T extends ViewNode>(ViewNode root) sync* {
  if (root is T) yield root;
  for (final child in _childNodes(root)) {
    yield* _nodesOfType<T>(child);
  }
}

Iterable<ViewNode> _childNodes(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
}

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map)
      .cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
