// 0.1.104 parity 验证（A-20 / A-23 / E-08 / G-04 / C-20 / E-28 / C-47）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_104_parity.dart
//
// 只读插件源码 JSON 与宿主实现源码；C-20 的分组算子用宿主真实解释器 + 合成课程表跑，
// 并与宿主 credit_metrics.groupCoursesBySemester 逐字段对拍。0 网络、0 真实账号或成绩、
// 0 设备、0 正式签名。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/credit_metrics.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.104';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.103';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '863bef329a16ae52bc1ffed15b000df09831f784865932aa2eaa46500bc650b9',
  'flows.json':
      'f9ceff59e0eb8d66d2dc2ec0e77980589c3c990ac83b910701b4287228d48b6e',
  'views.json':
      'fae3d0092dd0429886d7b93d35295ae4d2de2998bbf84d1a30418c32e4b29a21',
};

/// A-20：v5.1.1 lib/ui/sources_page.dart:880-934 的动态码按钮口径。
const String _sendAction = 'sendSmsCode';
const String _sendLoadingText = '发送中';
const int _sendButtonWidth = 116;
const int _sendButtonHeight = 52;
const int _sendCountdownSeconds = 60;

/// A-23：登录 sheet 的实时进度绑定与文案模板。
const String _progressField = 'submitProgress';
const String _progressTextField = 'submitProgressText';
const String _progressTemplate = '提交中 {{completed}}/{{total}}';

/// E-08 / G-04：分段级下拉与下拉总开关。
const String _segmentId = 'gradesSegment';
const String _gradesSyncGroup = 'gradesSync';
const String _examsSyncAction = 'syncExamsLight';
const String _pullSkipField = 'pullToRefresh';

/// C-20：按学期分组的两步与视图绑定。
const List<String> _c20StepIds = <String>[
  'c104SemesterGroups',
  'c104EmitSemesterGroups',
];
const String _c20Field = 'semesterGroup';
const String _c20Unassigned = '未安排';
const String _c20SaveAs = 'creditSemesterGroups104';
const String _c20Bind = 'creditSemesterGroups';
const String _c20ListId = 'creditSemesterGroupList';

/// C-47：PDF 空文本降级与专业名归一（宿主 1.38.0）。
const List<String> _c47AddedSteps = <String>[
  'c47PdfEmptyIssue',
  'c47PdfTextNorm104',
  'c47MajorNorm104',
];
const String _pdfEmptyIssue = 'PDF 缺少文本层，暂不支持扫描版';
const String _pdfMajorIssue = '无法确认 PDF 与当前专业匹配';

/// E-28：临近考试高亮的边框透明度。
const double _examBorderAlpha = 0.4;

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _flowSteps(
  Map<String, dynamic> flows,
  String name,
) => (((flows['flows'] as Map)[name] as Map)['steps'] as List)
    .cast<Map>()
    .map((step) => step.cast<String, dynamic>())
    .toList();

Map<String, dynamic> _flowStep(
  Map<String, dynamic> flows,
  String flowName,
  String stepId,
) {
  for (final step in _flowSteps(flows, flowName)) {
    if (step['id'] == stepId) return step;
  }
  fail(flowName + ' 缺少步骤 ' + stepId);
}

List<String> _flowIds(Map<String, dynamic> flows) =>
    (flows['flows'] as Map).keys.cast<String>().toList()..sort();

/// 深度优先收集指定 type 的节点，附带父节点，便于断言谁挂在谁下面。
List<({Map<String, dynamic> node, Map<String, dynamic>? parent})> _nodes(
  Object? root,
  String type,
) {
  final hits = <({Map<String, dynamic> node, Map<String, dynamic>? parent})>[];
  void walk(Object? current, Map<String, dynamic>? parent) {
    if (current is Map) {
      final node = current.cast<String, dynamic>();
      if (node['type'] == type) hits.add((node: node, parent: parent));
      for (final value in node.values) {
        walk(value, node);
      }
      return;
    }
    if (current is List) {
      for (final value in current) {
        walk(value, parent);
      }
    }
  }

  walk(root, null);
  return hits;
}

List<Map<String, dynamic>> _kids(Map<String, dynamic> node) =>
    ((node['children'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((child) => child.cast<String, dynamic>())
        .toList();

String _hostSource(String path) => File(path).readAsStringSync();

/// 制品里含某段文本的出现次数。
int _countInFile(String path, String needle) => RegExp(
  RegExp.escape(needle),
).allMatches(File(path).readAsStringSync()).length;

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      respond(request);
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify104',
  'name': '0.1.104 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.38.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {'capability': 'storage.plugin', 'origins': <Object?>[]},
  ],
  'dependencies': const <Object?>[],
  'entry': {'flows': 'flows.json', 'views': 'views.json'},
  'contributes': [
    {'slot': 'ui.page', 'flow': 'probe', 'view': 'home'},
  ],
};

Map<String, Object?> _syntheticViews() => <String, Object?>{
  'schemaVersion': 1,
  'pages': {
    'home': {
      'title': '结果',
      'root': {'type': 'text', 'value': 'ok'},
    },
  },
};

/// 用宿主真实解释器跑一段合成步骤，返回 emit 出来的输出。
Future<Map<String, Object?>> _runSynthetic(
  List<Map<String, dynamic>> steps, {
  Map<String, Object?>? initialVars,
}) async {
  final flowsDocument = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probe': {
        'id': 'probe',
        'steps': [for (final step in steps) step.cast<String, Object?>()],
      },
    },
  };
  final plugin = ExternalPlugin.fromJson(
    manifestSource: jsonEncode(_syntheticManifest()),
    flowsSource: jsonEncode(flowsDocument),
    viewsSource: jsonEncode(_syntheticViews()),
    hostVersion: '1.38.0',
  );
  final broker = HostBroker(
    transport: _Transport(
      (request) => const TransportResponse(status: 200, body: '{"ok":true}'),
    ),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
    storage: MemoryPluginStorage(),
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
}

/// 登录/重申 sheet：含动态码字段且声明了发送动作的那几处。
List<Map<String, dynamic>> _loginSheets(Map<String, dynamic> views) {
  final hits = <Map<String, dynamic>>[];
  for (final hit in _nodes(_page(views, 'auth'), 'formSheet')) {
    final fields = ((hit.node['fields'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((field) => field.cast<String, dynamic>())
        .toList();
    final actions = ((hit.node['actions'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((action) => action.cast<String, dynamic>())
        .toList();
    final hasCode = fields.any((field) => field['name'] == 'code');
    final hasSend = actions.any((action) => action['action'] == _sendAction);
    if (hasCode && hasSend) hits.add(hit.node);
  }
  return hits;
}

/// 学分页「培养方案卡」的列：按学期汇总与三维度分组都挂在这里。
Map<String, dynamic> _creditCardColumn(Map<String, dynamic> views) {
  final root = _page(views, 'credit')['root'];
  final card = _kids(root as Map<String, dynamic>)[1];
  return _kids(_kids(card).first)[3];
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  // 按制品声明的 1.38.0 装载：协议常量此刻仍是 1.37.0（负责人统一 bump），
  // 若按常量装载会先被 MANIFEST_HOST_INCOMPATIBLE 挡掉，测不到制品本身。
  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    hostVersion: '1.38.0',
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );
  final parsed = DeclarativeViews.parse(views);

  group('0.1.104 结构与基线', () {
    test('V104/1 继承 0.1.103 冻结基线：页面/流程集合一致，改动只落在 3 页与 2 个流程', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.103/' + entry.key,
        );
      }
      expect(
        parsed.pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮动 auth（A-20/A-23）、academics（E-08/G-04）与 credit（C-20）三页。
      const touchedPages = {'auth', 'academics', 'credit'};
      final basePages = baseViews['pages'] as Map;
      final pages = views['pages'] as Map;
      for (final id in basePages.keys) {
        expect(
          jsonEncode(basePages[id]) == jsonEncode(pages[id]),
          touchedPages.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      // flows 动 refreshCredit（C-20 插入 2 步）与 loadPlanPdf（C-47 插入 3 步）。
      const touchedFlows = {'refreshCredit', 'loadPlanPdf'};
      final baseFlowMap = baseFlows['flows'] as Map;
      final flowMap = flows['flows'] as Map;
      for (final id in baseFlowMap.keys) {
        expect(
          jsonEncode(baseFlowMap[id]) == jsonEncode(flowMap[id]),
          touchedFlows.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      expect(
        _flowSteps(flows, 'refreshCredit').length,
        _flowSteps(baseFlows, 'refreshCredit').length + _c20StepIds.length,
      );
      expect(
        _flowSteps(flows, 'loadPlanPdf').length,
        _flowSteps(baseFlows, 'loadPlanPdf').length + _c47AddedSteps.length,
      );
    });

    test('V104/2 manifest：版本 0.1.104、hostRange 抬到 1.38.0 与 features 尾部条目', () {
      expect(manifest['version'], '0.1.104');
      expect(manifest['hostRange'], '>=1.38.0 <2.0.0');
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      // 0.1.103 的 hostRange 仍是 1.36.0；本轮用上 1.38.0 的能力才抬下限。
      expect(baseManifest['hostRange'], '>=1.36.0 <2.0.0');
      expect(manifest['hostRange'], isNot(baseManifest['hostRange']));
      final hostVersion = _hostSource(
        'lib/plugins/contracts/host_version.dart',
      );
      expect(hostVersion, contains('kHostProtocolVersion'));
      expect(hostVersion, contains('formSheet.fields[].action'));
      expect(hostVersion, contains('pullRefreshActions'));
      expect(hostVersion, contains('group_courses'));
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('按学期分组'));
      expect(features.last, contains('PDF 空文本降级'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.104'));
      expect(artifact.manifest.version, '0.1.104');
      expect(artifact.manifest.hostRange, '>=1.38.0 <2.0.0');
    });

    test('V104/3 全部 flow 与九个页面都能被宿主解释器解析', () {
      for (final flowId in _flowIds(flows)) {
        final document = flows.cast<String, Object?>();
        expect(
          () => DeclarativeFlow.fromDocument(document, flowId),
          returnsNormally,
          reason: flowId,
        );
      }
      expect(parsed.pageIds, hasLength(9));
    });
  });

  group('A-20 登录动态码内联发送按钮', () {
    test('V104/4 三处登录 sheet 的动态码字段内联 sendSmsCode，按钮 116×52 与「发送中」', () {
      final sheets = _loginSheets(views);
      expect(sheets, hasLength(3));
      for (final sheet in sheets) {
        final fields = (sheet['fields'] as List)
            .cast<Map>()
            .map((field) => field.cast<String, dynamic>())
            .toList();
        final actions = (sheet['actions'] as List)
            .cast<Map>()
            .map((action) => action.cast<String, dynamic>())
            .toList();
        final code = fields.firstWhere((field) => field['name'] == 'code');
        expect(code['action'], _sendAction);
        // 基准 sources_page.dart:880-934 的字段口径保持不变。
        expect(code['maxLength'], 8);
        expect(code['hint'], '6 位动态码');
        expect(code['prefixIcon'], 'password');
        final send = actions.firstWhere(
          (action) => action['action'] == _sendAction,
        );
        expect(send['width'], _sendButtonWidth);
        expect(send['height'], _sendButtonHeight);
        expect(send['loadingText'], _sendLoadingText);
        // 倒计时口径沿用既有声明（基准「重新发送(${s}s)」）。
        expect(send['countdownSeconds'], _sendCountdownSeconds);
        expect(send['countdownLabel'], '重新发送({{seconds}}s)');
      }
      // 0.1.103 的同一批 sheet 完全没有字段内联动作与按钮尺寸。
      final baseSheets = _loginSheets(baseViews);
      expect(baseSheets, hasLength(3));
      for (final sheet in baseSheets) {
        final fields = (sheet['fields'] as List)
            .cast<Map>()
            .map((field) => field.cast<String, dynamic>())
            .toList();
        expect(fields.every((field) => field['action'] == null), isTrue);
        final actions = (sheet['actions'] as List)
            .cast<Map>()
            .map((action) => action.cast<String, dynamic>())
            .toList();
        expect(actions.every((action) => action['width'] == null), isTrue);
      }
      expect(_countInFile(_baseDir + '/views.json', _sendLoadingText), 0);
      expect(_countInFile(_targetDir + '/views.json', _sendLoadingText), 3);
      // 宿主解析期：字段动作必须引用本面板已声明动作、且不能被两个字段共用。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains("field['action']"));
      expect(v2, contains('内联了同一个动作'));
      expect(v2, contains('min: 56, max: 240'));
      expect(v2, contains('min: 32, max: 88'));
      expect(v2, contains(r'$actionPath.loadingText 须为 1..24 字'));
    });
  });

  group('A-23 登录表单提交进度', () {
    test('V104/5 三处 sheet 声明 progressField/progressTextField 与「提交中 x/y」模板', () {
      final sheets = _loginSheets(views);
      expect(sheets, hasLength(3));
      for (final sheet in sheets) {
        expect(sheet['progressField'], _progressField);
        expect(sheet['progressTextField'], _progressTextField);
        expect(sheet['progressTextTemplate'], _progressTemplate);
      }
      for (final sheet in _loginSheets(baseViews)) {
        expect(sheet.containsKey('progressField'), isFalse);
        expect(sheet.containsKey('progressTextField'), isFalse);
        expect(sheet.containsKey('progressTextTemplate'), isFalse);
      }
      // 宿主 1.37.0：onStep 把 completed/total 写进这两个变量，面板据此渲染进度。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains("'progressField'"));
      expect(v2, contains("'progressTextField'"));
      expect(v2, contains("'progressTextTemplate'"));
      expect(v2, contains("'{{completed}}/{{total}}'"));
      final pageSource = _hostSource('lib/ui/external_plugin_page.dart');
      expect(pageSource, contains('fields[progressField] = ratio;'));
      expect(pageSource, contains('progressTextTemplate'));
    });
  });

  group('E-08 考试分段下拉', () {
    test('V104/6 「考试」分段绑 syncExamsLight，「成绩」分段保持 gradesSync', () {
      V2SegmentedSpec? segment;
      for (final node in viewNodesOf(parsed.page('academics')!.root)) {
        if (node is V2SegmentedSpec && node.id == _segmentId) {
          segment = node;
        }
      }
      expect(segment, isNotNull);
      final spec = segment;
      if (spec == null) fail('成绩页分段节点缺失');
      expect(spec.options, <String>['成绩', '考试']);
      expect(spec.pullRefreshActions.keys.toSet(), <String>{'成绩', '考试'});
      expect(spec.pullRefreshActions['考试']!.action, _examsSyncAction);
      expect(spec.pullRefreshActions['成绩']!.action, _gradesSyncGroup);
      expect(spec.pullRefreshActions['考试']!.skipField, _pullSkipField);
      expect(spec.pullRefreshActions['成绩']!.skipField, _pullSkipField);
      // 两个动作都必须是已绑定的：考试走页面动作，成绩走数据源组。
      final academics = parsed.page('academics')!;
      expect(academics.actions['syncExamsLight'], _examsSyncAction);
      expect(academics.sourceSync.containsKey(_gradesSyncGroup), isTrue);
      expect(_flowIds(flows), contains(_examsSyncAction));
      // 0.1.103 的分段节点没有分段级下拉。
      final baseSegment = _nodes(_page(baseViews, 'academics'), 'segmented');
      expect(baseSegment, hasLength(1));
      expect(
        baseSegment.single.node.containsKey('pullRefreshActions'),
        isFalse,
      );
      expect(_countInFile(_targetDir + '/views.json', 'pullRefreshActions'), 1);
    });
  });

  group('G-04 下拉总开关', () {
    test('V104/7 页面级与分段级下拉都声明 skipField=pullToRefresh', () {
      final academics = parsed.page('academics')!;
      expect(academics.pullRefreshAction, _gradesSyncGroup);
      expect(academics.pullRefreshSkipField, _pullSkipField);
      final raw = _page(views, 'academics')['pullRefreshAction'];
      expect(raw, isA<Map>());
      final obj = (raw as Map).cast<String, dynamic>();
      expect(obj['action'], _gradesSyncGroup);
      expect(obj['skipField'], _pullSkipField);
      // 分段声明优先于页面级，因此分段条目各自也要带跳过条件。
      V2SegmentedSpec? segment;
      for (final node in viewNodesOf(academics.root)) {
        if (node is V2SegmentedSpec && node.id == _segmentId) {
          segment = node;
        }
      }
      final spec = segment;
      if (spec == null) fail('分数段节点缺失');
      for (final entry in spec.pullRefreshActions.entries) {
        expect(entry.value.skipField, _pullSkipField, reason: entry.key);
      }
      // 宿主侧：跳过条件解析期接受、渲染期优先按分段取。
      final pageSource = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(pageSource, contains('_pullRefreshSkipped(spec.skipField)'));
      expect(pageSource, contains('widget.definition.pullRefreshSkipField'));
      expect(pageSource, contains('RefreshIndicator('));
      // 开关值来自插件上下文（设置项 -> AppState getter -> pluginHostContext）。
      final context = _hostSource(
        'lib/ui/state/app_state_plugin_session_part.dart',
      );
      expect(context, contains("'pullToRefresh': pullToRefresh,"));
      final settings = _hostSource(
        'lib/ui/state/app_state_ui_getters_part.dart',
      );
      expect(settings, contains('bool get pullToRefresh'));
      // 0.1.103 只有字符串形态的页面级下拉，没有跳过条件。
      expect(
        _page(baseViews, 'academics')['pullRefreshAction'],
        _gradesSyncGroup,
      );
      expect(_countInFile(_baseDir + '/views.json', 'skipField'), 0);
    });
  });

  group('C-20 按学期分组', () {
    test(
      'V104/8 refreshCredit 声明 group_courses，输出与宿主 groupCoursesBySemester 逐字段一致',
      () async {
        final ids = _flowSteps(
          flows,
          'refreshCredit',
        ).map((step) => step['id'].toString()).toList();
        final start = ids.indexOf('cs');
        expect(start, greaterThanOrEqualTo(0));
        expect(
          ids.sublist(start + 1, start + 1 + _c20StepIds.length),
          _c20StepIds,
        );
        final group = _flowStep(flows, 'refreshCredit', 'c104SemesterGroups');
        expect(group['op'], 'group_courses');
        expect(group['courses'], 'planCourses');
        expect(group['field'], _c20Field);
        expect(group['unassignedLabel'], _c20Unassigned);
        expect(group['saveAs'], _c20SaveAs);
        final emit = _flowStep(
          flows,
          'refreshCredit',
          'c104EmitSemesterGroups',
        );
        expect(emit['op'], 'emit');
        expect(emit['input'], _c20SaveAs);
        expect(emit['saveAs'], _c20Bind);
        // 0.1.103 里没有任何 group_courses 声明。
        expect(
          _flowSteps(baseFlows, 'refreshCredit')
              .map((step) => step['id'].toString())
              .where((id) => id.startsWith('c104')),
          isEmpty,
        );
        expect(_countInFile(_baseDir + '/flows.json', 'group_courses'), 0);
        // 宿主实现：基准 groupBySemester 的口径（未安排置尾、其余倒序、带汇总字段）。
        final metrics = _hostSource('lib/plugins/runtime/credit_metrics.dart');
        expect(metrics, contains("'completedCredit': completedCredit"));
        expect(metrics, contains("'allCompleted': list.every(_completed)"));
        final flowRuntime = _hostSource(
          'lib/plugins/runtime/declarative_flow.dart',
        );
        expect(flowRuntime, contains('groupCoursesBySemester('));

        // 合成课程表：两门已修、一门在修、一门没有学期。
        final rows = <Map<String, Object?>>[
          <String, Object?>{
            'courseName': '高等数学',
            'credit': 4.0,
            'semesterGroup': '2024-2025-2',
            'completed': true,
          },
          <String, Object?>{
            'courseName': '线性代数',
            'credit': 3.0,
            'semesterGroup': '2024-2025-1',
            'completed': true,
          },
          <String, Object?>{
            'courseName': '大学物理',
            'credit': 2.5,
            'semesterGroup': '2024-2025-2',
            'completed': false,
          },
          <String, Object?>{
            'courseName': '体育',
            'credit': 1.0,
            'semesterGroup': '',
            'completed': false,
          },
        ];
        final outputs = await _runSynthetic(
          <Map<String, dynamic>>[group, emit],
          initialVars: <String, Object?>{'planCourses': rows},
        );
        final actual = outputs[_c20Bind];
        expect(actual, isNotNull);
        final expected = groupCoursesBySemester(
          rows,
          field: _c20Field,
          unassignedLabel: _c20Unassigned,
        );
        expect(jsonEncode(actual), jsonEncode(expected));
        final groups = (actual as List).cast<Map>();
        final labels = groups
            .map((entry) => entry['semester'].toString())
            .toList();
        // 学期倒序，未安排永远最后。
        expect(labels, <String>['2024-2025-2', '2024-2025-1', '未安排']);
        final second = groups.firstWhere(
          (entry) => entry['semester'] == '2024-2025-2',
        );
        expect(second['count'], 2);
        expect(second['credit'], 6.5);
        expect(second['creditText'], '6.5');
        expect(second['completedCredit'], 4.0);
        expect(second['completedCreditText'], '4');
        expect(second['allCompleted'], isFalse);
        final unscheduled = groups.last;
        expect(unscheduled['count'], 1);
        expect(unscheduled['allCompleted'], isFalse);
        final first = groups.firstWhere(
          (entry) => entry['semester'] == '2024-2025-1',
        );
        expect(first['allCompleted'], isTrue);
      },
    );

    test('V104/9 学分页「按学期汇总」列表绑定分组模型并排在三维度分组之前', () {
      final hits = _nodes(
        _page(views, 'credit'),
        'collection',
      ).where((hit) => hit.node['bind'] == _c20Bind).toList();
      expect(hits, hasLength(1));
      final node = hits.single.node;
      expect(node['id'], _c20ListId);
      expect(node['titleField'], 'semester');
      expect(node['hideWhenEmpty'], isTrue);
      final item = (node['item'] as Map).cast<String, dynamic>();
      expect(item['type'], 'row');
      final kids = _kids(item);
      expect(kids, hasLength(3));
      expect((kids[0]['value'] as Map)['field'], 'semester');
      expect(kids[1]['type'], 'when');
      expect(kids[1]['var'], 'allCompleted');
      expect(_kids(kids[1]).single['value'], '全部已修');
      expect(kids[2]['value'], '{{count}} 门 · {{creditText}} 学分');
      // 位置：紧贴在三维度分组列表之前（要求卡之后）。
      final column = _creditCardColumn(views);
      final groupIndex = _kids(
        column,
      ).indexWhere((child) => child['id'] == 'creditGroups');
      expect(groupIndex, greaterThan(0));
      final panel = _kids(column)[groupIndex - 1];
      expect(panel['type'], 'panel');
      expect(_kids(panel).length, 3);
      expect(_kids(panel)[2]['bind'], _c20Bind);
      // 0.1.103 没有这条绑定。
      expect(_countInFile(_baseDir + '/views.json', _c20Bind), 0);
      expect(_countInFile(_targetDir + '/views.json', _c20Bind), 1);
    });
  });

  group('E-28 临近考试高亮边框', () {
    test('V104/10 4 张考试卡声明 borderAlpha=0.4，宿主 1.38.0 按声明值渲染', () {
      final panels = _nodes(
        _page(views, 'academics'),
        'panel',
      ).where((hit) => hit.node['borderToneField'] == 'dayTone52').toList();
      expect(panels, hasLength(4));
      for (final hit in panels) {
        expect(hit.node['borderAlpha'], _examBorderAlpha);
        // 0.1.103 已就位的部分不动：圆角 15 + dayTone52 条件色调。
        expect(hit.node['radius'], 15);
      }
      // 宿主 1.38.0：解析期 0..1，渲染期声明值优先、未声明沿用主题写死的两级。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains('this.borderAlpha,'));
      expect(v2, contains("'borderAlpha'"));
      expect(v2, contains("\$path.borderAlpha"));
      final declarative = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(
        declarative,
        contains('alpha: node.borderAlpha ?? (dark ? 0.45 : 0.26)'),
      );
      // 0.1.103 的 4 张卡没有这个字段。
      expect(_countInFile(_baseDir + '/views.json', 'borderAlpha'), 0);
      expect(_countInFile(_targetDir + '/views.json', 'borderAlpha'), 4);
    });
  });

  group('C-47 培养方案 PDF 校验', () {
    test('V104/11 空文本降级：pdf_text 声明 onFail/continue，失败时逐字给 issue', () async {
      final text = _flowStep(flows, 'loadPlanPdf', 'text');
      expect(text['op'], 'pdf_text');
      expect(text['onFail'], 'continue');
      expect(text['saveErrorAs'], 'c47PdfTextFailure');
      // 紧跟在 pdf_text 之后：降级时 planPdfResult 为 null，这条断言先于其它 extract 命中。
      final ids = _flowSteps(
        flows,
        'loadPlanPdf',
      ).map((step) => step['id'].toString()).toList();
      expect(ids.indexOf('c47PdfEmptyIssue'), ids.indexOf('text') + 1);
      final guard = _flowStep(flows, 'loadPlanPdf', 'c47PdfEmptyIssue');
      expect(guard['op'], 'assert');
      expect(guard['input'], 'planPdfResult');
      expect(guard['empty'], isFalse);
      expect(guard['message'], _pdfEmptyIssue);
      // 宿主侧：pdf_text 只对「内容不可用」三类降级，PDF_TEXT_EMPTY 在名单内。
      final runtime = _hostSource('lib/plugins/runtime/declarative_flow.dart');
      expect(runtime, contains('kPdfTextContinuableCodes'));
      expect(runtime, contains("'PDF_TEXT_EMPTY'"));
      expect(runtime, contains('vars[step.saveAs] = null;'));
      // 合成实跑：null（降级）与空映射都判为 issue，正常解析出的结果放行。
      Future<({String code, String message})?> run(Object? planResult) async {
        try {
          await _runSynthetic(
            <Map<String, dynamic>>[guard],
            initialVars: <String, Object?>{'planPdfResult': planResult},
          );
          return null;
        } on PluginFailure catch (error) {
          return (code: error.code, message: error.message);
        }
      }

      final degraded = await run(null);
      expect(degraded, isNotNull);
      if (degraded == null) fail('降级为空时应给出空文本 issue');
      expect(degraded.code, 'FLOW_ASSERTION_FAILED');
      expect(degraded.message, _pdfEmptyIssue);
      expect(await run(<String, Object?>{}), isNotNull);
      expect(
        await run(<String, Object?>{'pageCount': 12, 'text': '培养方案'}),
        isNull,
      );
      // 0.1.103 的 pdf_text 没有 onFail，空文本直接抛宿主错误。
      expect(
        _flowStep(baseFlows, 'loadPlanPdf', 'text').containsKey('onFail'),
        isFalse,
      );
      expect(_countInFile(_baseDir + '/flows.json', _pdfEmptyIssue), 0);
      expect(_countInFile(_targetDir + '/flows.json', _pdfEmptyIssue), 1);
    });

    test('V104/12 专业名比较两侧都过 normalize_text，带空白的 PDF 明文也能命中', () async {
      final ids = _flowSteps(
        flows,
        'loadPlanPdf',
      ).map((step) => step['id'].toString()).toList();
      expect(
        ids.indexOf('c47PdfTextNorm104'),
        greaterThan(ids.indexOf('planGuard')),
      );
      expect(
        ids.indexOf('c47MajorNorm104'),
        greaterThan(ids.indexOf('c47MajorTarget')),
      );
      final pdfNorm = _flowStep(flows, 'loadPlanPdf', 'c47PdfTextNorm104');
      expect(pdfNorm['op'], 'normalize_text');
      expect(pdfNorm['input'], 'planPdfText');
      expect(pdfNorm['stripWhitespace'], isTrue);
      expect(pdfNorm['fullWidthToHalf'], isTrue);
      final majorNorm = _flowStep(flows, 'loadPlanPdf', 'c47MajorNorm104');
      expect(majorNorm['op'], 'normalize_text');
      expect(majorNorm['input'], 'c47MajorTarget');
      final guard = _flowStep(flows, 'loadPlanPdf', 'c47MajorGuard');
      expect(guard['input'], 'c47PdfTextNorm104');
      expect(guard['containsVar'], 'c47MajorNorm104');
      expect(guard['message'], _pdfMajorIssue);
      // 宿主 op 白名单与实现。
      final runtime = _hostSource('lib/plugins/runtime/declarative_flow.dart');
      expect(runtime, contains("'normalize_text'"));
      final helpers = _hostSource(
        'lib/plugins/runtime/declarative_flow_helpers.dart',
      );
      expect(helpers, contains('String normalizeFlowText('));
      final steps = <Map<String, dynamic>>[
        pdfNorm,
        _flowStep(flows, 'loadPlanPdf', 'c47MajorTarget'),
        majorNorm,
        guard,
      ];

      Future<({String code, String message})?> run({
        required String major,
        required String text,
      }) async {
        try {
          await _runSynthetic(
            steps,
            initialVars: <String, Object?>{
              'planMajorText': major,
              'planPdfText': text,
            },
          );
          return null;
        } on PluginFailure catch (error) {
          return (code: error.code, message: error.message);
        }
      }

      // PDF 明文被抽成「计算机 科学 与 技术」时，归一化后仍能命中专业名。
      expect(await run(major: '计算机科学与技术', text: '培养方案：计算机 科学 与 技术'), isNull);
      // 全角括号说明与空格混合的专业名同样收敛。
      expect(
        await run(major: '材料科学与工程（卓越工程师班）', text: '培养方案：材料 科学 与 工程'),
        isNull,
      );
      // 真不匹配时仍是基准那句 issue。
      final mismatch = await run(major: '计算机科学与技术', text: '培养方案：电子 信息 工程');
      expect(mismatch, isNotNull);
      if (mismatch == null) fail('专业名不匹配时应抛出断言失败');
      expect(mismatch.code, 'FLOW_ASSERTION_FAILED');
      expect(mismatch.message, _pdfMajorIssue);
      // 0.1.103 是原文直接 containsVar：同一份带空白的明文会误判成不匹配。
      final baseSteps = <Map<String, dynamic>>[
        _flowStep(baseFlows, 'loadPlanPdf', 'c47MajorTarget'),
        _flowStep(baseFlows, 'loadPlanPdf', 'c47MajorGuard'),
      ];
      ({String code, String message})? baseFailure;
      try {
        await _runSynthetic(
          baseSteps,
          initialVars: <String, Object?>{
            'planMajorText': '计算机科学与技术',
            'planPdfText': '培养方案：计算机 科学 与 技术',
          },
        );
      } on PluginFailure catch (error) {
        baseFailure = (code: error.code, message: error.message);
      }
      expect(baseFailure, isNotNull);
      if (baseFailure == null) fail('0.1.103 的原文比较应把带空白的明文判成不匹配');
      expect(baseFailure.message, _pdfMajorIssue);
      expect(_countInFile(_baseDir + '/flows.json', 'normalize_text'), 0);
    });

    test('V104/13 宿主 1.38.0 能力已落地，协议常量仍待负责人统一 bump', () {
      final hostVersion = _hostSource(
        'lib/plugins/contracts/host_version.dart',
      );
      final match = RegExp(
        r"kHostProtocolVersion = '([^']+)'",
      ).firstMatch(hostVersion);
      expect(match, isNotNull);
      final constant = match!.group(1)!;
      // 三项 1.38.0 能力的代码先于协议常量落地（本轮 grep 过 lib/ 才声明）；
      // 常量到 1.38.0 后本断言依然成立，届时 validate_v2_chain 的链头门禁自动放行。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains('borderAlpha'));
      final flowParser = _hostSource(
        'lib/plugins/runtime/declarative_flow_parse_part.dart',
      );
      expect(flowParser, contains("'normalize_text'"));
      expect(flowParser, contains('parseOnFail'));
      expect(
        constant == '1.37.0' || constant.startsWith('1.38.'),
        isTrue,
        reason: 'hostRange 声明 1.38.0，协议常量应停在 1.37.0（待 bump）或已到 1.38.x',
      );
    });
  });
}
