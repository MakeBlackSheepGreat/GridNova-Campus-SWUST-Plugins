// 0.1.103 parity 验证（H-26 / C-08 / C-35 / C-45 / C-47 / E-28 / G-04）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_103_parity.dart
//
// 只读插件源码 JSON 与宿主实现源码；C-47 的三条判定与 H-26 的写后回读用宿主真实
// 解释器 + 合成变量/合成存储跑，0 网络、0 真实账号或成绩或培养方案、0 设备、0 正式签名。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.103';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.102';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      'fecaed39474d1d19f893ac2eea7d8b4c337d2c96611d87d584bfa880288e538f',
  'flows.json':
      '2fb647ee94f287ce8a5200ba7417d11d1fa7bde33911f7ba0c5a1d703b1a6c34',
  'views.json':
      '51fe5caa993a6302bebda889f6363794cbc3862bd6f77ddec1c6f745b9808430',
};

/// H-26：v5.1.1 lib/ui/campus_hub_page.dart:341 的 SnackBar 原文。
const String _hubSaveMessage = '综合页设置保存失败，请重试';

/// C-08：v5.1.1 lib/ui/credit_page.dart:1138-1140 的提示正文。
const String _creditStaleText =
    '有 {{creditStaleCount}} 门课没有建议学期。'
    '教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。';

/// C-08：v5.1.1 lib/ui/credit_page.dart:1161 的按钮文案。
const String _creditSyncLabel = '同步';

/// C-35：v5.1.1 lib/ui/plan_page.dart:85 的插值模板。
const String _planIssueTemplate = '{{planIssueText}}，以下为上次成功解析的内容。';

/// C-45：v5.1.1 lib/fetch/plan_pdf.dart:25 与 :45。
const String _planMajorIssue = '未获取到学籍专业，请重新全量同步';
const String _planLinkIssue = '教务页面未提供可识别的培养方案 PDF 链接';

/// C-47：v5.1.1 lib/fetch/plan_pdf.dart:111 / :117 / :129 / :135。
const String _planPdfEmptyIssue = 'PDF 缺少文本层，暂不支持扫描版';
const String _planMajorMismatchIssue = '无法确认 PDF 与当前专业匹配';
const String _planGradeIssue = '培养方案 PDF 与当前年级不匹配';
const String _planOtherMajorIssue = '培养方案 PDF 包含其他专业，无法确定个人课程';

/// C-47 判定块（顺序即流程里的执行顺序）。
const List<String> _c47StepIds = <String>[
  'c47MajorTarget',
  'c47MajorGuard',
  'c47HeadingNames',
  'c47SelfNames',
  'c47CategoryNames',
  'c47AcceptedNames',
  'c47HeadingCount',
  'c47AcceptedCount',
  'c47OtherMajorGuard',
  'c47GradeYear',
  'c47PdfYears',
  'c47YearEqual',
  'c47YearTotal',
  'c47YearEqualCount',
  'c47GradeGuard',
];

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

/// 收集所有含指定键的映射（不区分节点类型），用于统计同一份声明出现在几处。
List<Map<String, dynamic>> _mapsWithKey(Object? root, String key) {
  final hits = <Map<String, dynamic>>[];
  void walk(Object? current) {
    if (current is Map) {
      final node = current.cast<String, dynamic>();
      if (node.containsKey(key)) hits.add(node);
      for (final value in node.values) {
        walk(value);
      }
      return;
    }
    if (current is List) {
      for (final value in current) {
        walk(value);
      }
    }
  }

  walk(root);
  return hits;
}

List<Map<String, dynamic>> _kids(Map<String, dynamic> node) =>
    ((node['children'] as List?) ?? const <Object?>[])
        .cast<Map>()
        .map((child) => child.cast<String, dynamic>())
        .toList();

List<String> _childTypes(Map<String, dynamic> node) =>
    _kids(node).map((child) => child['type'].toString()).toList();

String _hostSource(String path) => File(path).readAsStringSync();

/// 目标制品里含某段文本的节点个数。
int _countInFile(String path, String needle) => RegExp(
  RegExp.escape(needle),
).allMatches(File(path).readAsStringSync()).length;

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;
  final List<Uri> requested = <Uri>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requested.add(request.url);
    return respond(request);
  }
}

/// 只读存储：write 静默丢弃、read 永远读不到东西。用来让 H-26 的回读断言必然
/// 失败，从而验证失败文案来自制品声明而不是宿主兜底。
class _DropWriteStorage implements PluginStorage {
  @override
  Future<Object?> read(String pluginId, String key) async => null;

  @override
  Future<void> write(String pluginId, String key, Object? value) async {}

  @override
  Future<void> remove(String pluginId, String key) async {}
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify103',
  'name': '0.1.103 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.36.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {'capability': 'storage.plugin', 'origins': <Object?>[]},
    {
      'capability': 'network.request',
      'origins': ['https://cas.swust.edu.cn'],
    },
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

Future<Map<String, Object?>> _runSynthetic(
  List<Map<String, dynamic>> steps, {
  Map<String, Object?>? initialVars,
  PluginStorage? storage,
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
    hostVersion: '1.36.0',
  );
  final broker = HostBroker(
    transport: _Transport(
      (request) => const TransportResponse(status: 200, body: '{"ok":true}'),
    ),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
    storage: storage ?? MemoryPluginStorage(),
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
}

/// 学分页「未安排」过期提示行：正文含基准原句的唯一 row。
Map<String, dynamic> _creditStaleRow(Map<String, dynamic> views) {
  final rows = _nodes(_page(views, 'credit'), 'row').where((hit) {
    return _kids(hit.node).any((child) => child['value'] == _creditStaleText);
  }).toList();
  expect(rows, hasLength(1), reason: '过期提示行应唯一');
  return rows.single.node;
}

/// 培养方案页「已缓存方案」分支：根为 column 的那一个 when(planPdfHasAny=true)。
Map<String, dynamic> _planCachedBranch(Map<String, dynamic> views) {
  final hits = _nodes(_page(views, 'plan'), 'when').where((hit) {
    if (hit.node['var'] != 'planPdfHasAny' || hit.node['varEquals'] != true) {
      return false;
    }
    final kids = _kids(hit.node);
    return kids.isNotEmpty && kids.first['type'] == 'column';
  }).toList();
  expect(hits, hasLength(1), reason: '已缓存方案分支应唯一');
  return hits.single.node;
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );

  group('0.1.103 结构与基线', () {
    test('V103/1 继承 0.1.102 冻结基线：页面/flow 集合一致，改动只落在 4 处', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.102/' + entry.key,
        );
      }
      expect(
        DeclarativeViews.parse(views).pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮只动 hub（H-26）、credit（C-08）与 plan（C-35）三页。
      const touchedPages = {'hub', 'credit', 'plan'};
      final basePages = baseViews['pages'] as Map;
      final pages = views['pages'] as Map;
      for (final id in basePages.keys) {
        expect(
          jsonEncode(basePages[id]) == jsonEncode(pages[id]),
          touchedPages.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      // flows 只动 loadPlanPdf（C-47 插入 15 步）。
      const touchedFlows = {'loadPlanPdf'};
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
        _flowSteps(flows, 'loadPlanPdf').length,
        _flowSteps(baseFlows, 'loadPlanPdf').length + _c47StepIds.length,
      );
    });

    test('V103/2 manifest：版本 0.1.103、hostRange 抬到 1.36.0 与 features 尾部条目', () {
      expect(manifest['version'], '0.1.103');
      expect(manifest['hostRange'], '>=1.36.0 <2.0.0');
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      // 0.1.102 的 hostRange 仍是 1.34.0；本轮用到 manage.failureText 才抬下限。
      expect(baseManifest['hostRange'], '>=1.34.0 <2.0.0');
      expect(manifest['hostRange'], isNot(baseManifest['hostRange']));
      final hostVersion = _hostSource(
        'lib/plugins/contracts/host_version.dart',
      );
      expect(RegExp(r"kHostProtocolVersion = '(1\.[3-9][0-9]*\.0|[2-9]\.[0-9]+\.[0-9]+)'").hasMatch(hostVersion), isTrue);
      expect(hostVersion, contains('manage.failureText'));
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('基准'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.103'));
      expect(artifact.manifest.version, '0.1.103');
      expect(artifact.manifest.hostRange, '>=1.36.0 <2.0.0');
    });

    test('V103/3 全部 flow 与九个页面都能被宿主解释器解析', () {
      for (final flowId in _flowIds(flows)) {
        final document = flows.cast<String, Object?>();
        expect(
          () => DeclarativeFlow.fromDocument(document, flowId),
          returnsNormally,
          reason: flowId,
        );
      }
      expect(DeclarativeViews.parse(views).pageIds, hasLength(9));
    });
  });

  group('H-26 综合页管理保存失败文案', () {
    test('V103/4 manage 声明 failureText，宿主 1.36.0 解析并逐字展示', () {
      final manages = _nodes(_page(views, 'hub'), 'manage');
      expect(manages, hasLength(1));
      final manage = manages.single.node;
      expect(manage['action'], 'saveHub');
      expect(manage['failureText'], _hubSaveMessage);
      // 0.1.102 未声明该字段，说明逐字文案是本轮新增。
      final baseManage = _nodes(_page(baseViews, 'hub'), 'manage').single.node;
      expect(baseManage.containsKey('failureText'), isFalse);
      expect(manage['items'], baseManage['items']);
      // 解析期：failureText 是 1..80 字的文本字段。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2, contains("'failureText'"));
      expect(v2, contains("textField('failureText', 80)"));
      expect(v2, contains('final String? failureText;'));
      // 渲染期：保存失败时优先展示制品声明的那一句。
      final pageSource = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(pageSource, contains('_showManageSaveFailure(spec.failureText)'));
      expect(pageSource, contains('if (!saved && mounted)'));
      // 视图侧这句原文只在 hub 的管理节点声明一次。
      expect(_countInFile(_targetDir + '/views.json', _hubSaveMessage), 1);
    });

    test('V103/5 双保险：saveHub 写后回读仍断言同一句逐字文案', () async {
      final steps = _flowSteps(flows, 'saveHub');
      expect(
        steps.map((step) => step['id']),
        containsAll(<String>['a26VerifyHubOrder', 'a26AssertHubOrder']),
      );
      final assertion = _flowStep(flows, 'saveHub', 'a26AssertHubOrder');
      expect(assertion['op'], 'assert');
      expect(assertion['empty'], isFalse);
      expect(assertion['message'], _hubSaveMessage);
      // 与 0.1.102 逐字节一致（本轮不改这条链路）。
      expect(
        jsonEncode(_flowStep(baseFlows, 'saveHub', 'a26AssertHubOrder')),
        jsonEncode(assertion),
      );
      final vars = <String, Object?>{
        'hubOrder': ['calendar', 'jw'],
        'hubPinned': <String>[],
        'hubHidden': <String>[],
      };
      // 正常存储：写入后回读能取到刚写的排序，流程走完不抛。
      final outputs = await _runSynthetic(steps, initialVars: vars);
      expect(outputs, isNotNull);
      // 写入被静默丢弃：回读断言失败，宿主逐字展示制品声明的文案。
      ({String code, String message})? failure;
      try {
        await _runSynthetic(
          steps,
          initialVars: vars,
          storage: _DropWriteStorage(),
        );
      } on PluginFailure catch (error) {
        failure = (code: error.code, message: error.message);
      }
      expect(failure, isNotNull);
      if (failure == null) fail('丢弃写入时应触发回读断言失败');
      expect(failure.code, 'FLOW_ASSERTION_FAILED');
      expect(failure.message, _hubSaveMessage);
    });
  });
  group('C-08 学分页过期提示的「同步」按钮', () {
    test('V103/6 提示条补「同步」按钮，指向 sourceSync.fullSync 并绑 syncBusy', () {
      final row = _creditStaleRow(views);
      expect(_childTypes(row), <String>['icon', 'styledText', 'button']);
      expect(row['flex'], <int>[0, 1, 0]);
      final kids = _kids(row);
      expect(kids[0]['name'], 'info');
      expect(kids[0]['tone'], 'warning');
      expect(kids[1]['value'], _creditStaleText);
      expect(kids[1]['fontSize'], 10.5);
      final button = kids[2];
      expect(button['label'], _creditSyncLabel);
      expect(button['action'], 'fullSync');
      expect(button['tone'], 'surface');
      expect(button['height'], 32);
      expect(button['loadingField'], 'syncBusy');
      expect(button['disabledField'], 'syncBusy');
      // 0.1.102 的提示行只有图标与正文，说明按钮是本轮补的。
      expect(_childTypes(_creditStaleRow(baseViews)), <String>[
        'icon',
        'styledText',
      ]);
      // 全量同步仍是三源七项（新教务五个数据集 + 实验教务 + 老教务）。
      final credit = _page(views, 'credit');
      final group = ((credit['sourceSync'] as Map)['fullSync'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      expect(group, hasLength(7));
      expect(group.map((entry) => entry['sourceId']).toSet(), <String>{
        'jwglxt',
        'aexp',
        'matrix',
      });
      expect(
        group.map((entry) => entry['action']),
        containsAll(<String>[
          'syncJwglxtTimetable',
          'syncJwglxtExams',
          'syncJwglxtPlan',
          'syncJwglxtProfile',
          'syncJwglxtGrades',
          'syncAexpFull',
          'syncMatrixFull',
        ]),
      );
      for (final entry in group) {
        expect(
          _flowIds(flows),
          contains(entry['action']),
          reason: 'sourceSync 组引用的流程须存在：' + entry['action'].toString(),
        );
        expect(entry['enabledField'], endsWith('Enabled'));
      }
      // 按钮走的是数据源组而不是页面动作：actions 里没有 fullSync。
      expect((credit['actions'] as Map).containsKey('fullSync'), isFalse);
    });

    test('V103/7 宿主侧：组动作先于 actions 解析、忙碌态与结果 SnackBar 沿用既有链路', () {
      final pageSource = _hostSource('lib/ui/external_plugin_page.dart');
      expect(
        pageSource,
        contains('final groupEntries = page.sourceSync[action];'),
      );
      expect(
        pageSource,
        contains('final flowId = flowIdOverride ?? page.actions[action];'),
      );
      expect(
        pageSource.indexOf('final groupEntries = page.sourceSync[action];'),
        lessThan(
          pageSource.indexOf(
            'final flowId = flowIdOverride ?? page.actions[action];',
          ),
        ),
      );
      // 忙碌态：组内进入时写 syncBusy=true，结束/异常都写回 false。
      expect(pageSource, contains("'syncBusy': true"));
      expect(pageSource, contains("'syncBusy': false"));
      // 结果反馈：组结束时走既有 _showSyncFeedback（SnackBar）。
      expect(pageSource, contains('_showSyncFeedback('));
      // 按钮的 loadingField 由宿主渲染成加载圈并自动禁用。
      final declarative = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(declarative, contains('_resolveBoolField(node.loadingField'));
      expect(declarative, contains('_resolveBoolField(node.disabledField'));
    });
  });

  group('C-35 已缓存方案的 issue 提示', () {
    test('V103/8 planIssueText 非空时在正文最上方渲染基准原句', () {
      final branch = _planCachedBranch(views);
      final column = _kids(branch).first;
      final first = _kids(column).first;
      expect(first['type'], 'when');
      expect(first['var'], 'planIssueText');
      expect(first['varNotEquals'], '');
      final text = _kids(first).single;
      expect(text['type'], 'styledText');
      expect(text['value'], _planIssueTemplate);
      expect(text['align'], 'start');
      // 提示条之后的第一个节点仍是专业头卡（顺序没被顶掉）。
      expect(_childTypes(column)[1], 'panel');
      // 空态分支保持原样：只显示单句 issue，不拼「以下为上次成功解析的内容」。
      final emptyBranches = _nodes(_page(views, 'plan'), 'when')
          .where(
            (hit) =>
                hit.node['var'] == 'planIssueText' &&
                hit.node['varEquals'] == '',
          )
          .toList();
      expect(emptyBranches, hasLength(1));
      expect(_kids(emptyBranches.single.node).single['value'], '尚未获取培养方案 PDF');
      // 0.1.102 的已缓存分支没有任何 planIssueText 提示。
      final baseColumn = _kids(_planCachedBranch(baseViews)).first;
      expect(
        _kids(baseColumn).any((child) => child['var'] == 'planIssueText'),
        isFalse,
      );
      expect(_countInFile(_baseDir + '/views.json', _planIssueTemplate), 0);
      expect(_countInFile(_targetDir + '/views.json', _planIssueTemplate), 1);
    });
  });

  group('C-45 培养方案缺专业 issue', () {
    test('V103/9 缺专业与无候选两条原文早于页面请求', () {
      final ids = _flowSteps(
        flows,
        'loadPlanPdf',
      ).map((step) => step['id']).toList();
      final majorGuard = _flowStep(flows, 'loadPlanPdf', 'majorGuard');
      expect(majorGuard['op'], 'assert');
      expect(majorGuard['input'], 'planMajorText');
      expect(majorGuard['empty'], isFalse);
      expect(majorGuard['message'], _planMajorIssue);
      final linksGuard = _flowStep(flows, 'loadPlanPdf', 'linksGuard');
      expect(linksGuard['op'], 'assert');
      expect(linksGuard['input'], 'planCandidates');
      expect(linksGuard['empty'], isFalse);
      expect(linksGuard['message'], _planLinkIssue);
      // 缺专业在第一次网络请求之前就返回，不白跑一趟教务。
      expect(ids.indexOf('majorGuard'), lessThan(ids.indexOf('page')));
      // 这两条文案 0.1.102 已就位，本轮不改。
      expect(
        _flowStep(baseFlows, 'loadPlanPdf', 'majorGuard')['message'],
        _planMajorIssue,
      );
      expect(
        _flowStep(baseFlows, 'loadPlanPdf', 'linksGuard')['message'],
        _planLinkIssue,
      );
    });
  });
  group('C-47 培养方案 PDF 文本校验', () {
    test('V103/10 判定块 15 步按顺序紧跟 planGuard，三条 issue 取基准原文', () {
      final ids = _flowSteps(
        flows,
        'loadPlanPdf',
      ).map((step) => step['id'].toString()).toList();
      final start = ids.indexOf('planGuard');
      expect(start, greaterThanOrEqualTo(0));
      expect(
        ids.sublist(start + 1, start + 1 + _c47StepIds.length),
        _c47StepIds,
      );
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47MajorGuard')['message'],
        _planMajorMismatchIssue,
      );
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47OtherMajorGuard')['message'],
        _planOtherMajorIssue,
      );
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47GradeGuard')['message'],
        _planGradeIssue,
      );
      // 专业名断言与 planGuard 同句（基准两条条件共用一个 issue）。
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47MajorGuard')['message'],
        _flowStep(flows, 'loadPlanPdf', 'planGuard')['message'],
      );
      // 年级判定用计数比较（总数 <= 与学籍年级一致的数量），空年级时筛选中性化。
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47YearEqual')['optionalVars'],
        isTrue,
      );
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47YearEqual')['equalsVar'],
        'c47GradeYear',
      );
      expect(
        _flowStep(flows, 'loadPlanPdf', 'c47GradeGuard')['lteVar'],
        'c47YearEqualCount',
      );
      // 0.1.102 没有这些步骤。
      final baseIds = _flowSteps(baseFlows, 'loadPlanPdf')
          .map((step) => step['id'].toString())
          .where((id) => id.startsWith('c47'));
      expect(baseIds, isEmpty);
    });

    test('V103/11 合成实跑：专业名命中 / 其他专业 / 大类放行 / 年级不符 / 年级为空', () async {
      final steps = _flowSteps(
        flows,
        'loadPlanPdf',
      ).where((step) => step['id'].toString().startsWith('c47')).toList();
      expect(steps, hasLength(_c47StepIds.length));

      Future<({String code, String message})?> run({
        required String major,
        required String grade,
        required String text,
        required List<String> pages,
      }) async {
        try {
          await _runSynthetic(
            steps,
            initialVars: <String, Object?>{
              'planMajorText': major,
              'planGradeTextRaw': grade,
              'planPdfText': text,
              'planPdfPages': [
                for (final page in pages) {'text': page},
              ],
            },
          );
          return null;
        } on PluginFailure catch (error) {
          return (code: error.code, message: error.message);
        }
      }

      // 1) 专业名带括号说明与空格：去掉括号说明后仍能在明文里命中。
      expect(
        await run(
          major: '材料科学与工程（卓越工程师班）',
          grade: '2023级',
          text: '培养方案正文：材料科学与工程',
          pages: <String>['2023级材料科学与工程专业本科人才培养方案'],
        ),
        isNull,
      );
      // 2) 明文里没有本专业名 →「无法确认 PDF 与当前专业匹配」。
      final mismatch = await run(
        major: '材料科学与工程',
        grade: '2023级',
        text: '培养方案正文：计算机科学与技术',
        pages: <String>['2023级计算机科学与技术专业本科人才培养方案'],
      );
      expect(mismatch, isNotNull);
      if (mismatch == null) fail('专业名不匹配时应抛出断言失败');
      expect(mismatch.code, 'FLOW_ASSERTION_FAILED');
      expect(mismatch.message, _planMajorMismatchIssue);
      // 3) 合订本里出现别的专业标题 →「包含其他专业」。
      final other = await run(
        major: '材料科学与工程',
        grade: '2023级',
        text: '培养方案正文：材料科学与工程',
        pages: <String>['2023级计算机科学与技术专业本科人才培养方案'],
      );
      expect(other, isNotNull);
      if (other == null) fail('含其他专业标题时应抛出断言失败');
      expect(other.code, 'FLOW_ASSERTION_FAILED');
      expect(other.message, _planOtherMajorIssue);
      // 4) 大类公共课标题按基准放行。
      expect(
        await run(
          major: '材料科学与工程',
          grade: '2023级',
          text: '培养方案正文：材料科学与工程',
          pages: <String>['2023级材料科学与工程专业本科人才培养方案', '2023级电子信息大类专业本科人才培养方案'],
        ),
        isNull,
      );
      // 5) 年级不符 →「与当前年级不匹配」。
      final grade = await run(
        major: '材料科学与工程',
        grade: '2023级',
        text: '培养方案正文：材料科学与工程',
        pages: <String>['2021级材料科学与工程专业本科人才培养方案'],
      );
      expect(grade, isNotNull);
      if (grade == null) fail('年级不符时应抛出断言失败');
      expect(grade.code, 'FLOW_ASSERTION_FAILED');
      expect(grade.message, _planGradeIssue);
      // 6) 学籍年级为空时按基准跳过年级判定，不误判。
      expect(
        await run(
          major: '材料科学与工程',
          grade: '',
          text: '培养方案正文：材料科学与工程',
          pages: <String>['2021级材料科学与工程专业本科人才培养方案'],
        ),
        isNull,
      );
      // 7) 完全没有小标题（拿不到专业名与年级）时不误判。
      expect(
        await run(
          major: '材料科学与工程',
          grade: '2023级',
          text: '培养方案正文：材料科学与工程',
          pages: <String>['课程设置与学分要求'],
        ),
        isNull,
      );
    });

    test('V103/12 空文本 issue 由宿主 pdf_text 逐字抛出（插件侧无法重述）', () {
      final pdfText = _hostSource('lib/plugins/runtime/pdf_text.dart');
      expect(pdfText, contains('PDF_TEXT_EMPTY'));
      expect(pdfText, contains(_planPdfEmptyIssue));
      // 宿主抛错即中断本轮，插件拿不到「空文本」这个分支去做 issue 降级；
      // 这是宿主缺口（步骤级容错），本轮不绕过：制品里没有第二份同名文案。
      expect(_countInFile(_targetDir + '/flows.json', _planPdfEmptyIssue), 0);
    });
  });

  group('E-28 临近考试高亮', () {
    test('V103/13 4 张考试卡片边框绑 dayTone52，进行中与 0..3 天为 warning', () {
      final panels = _nodes(
        _page(views, 'academics'),
        'panel',
      ).where((hit) => hit.node['borderToneField'] == 'dayTone52').toList();
      expect(panels, hasLength(4));
      for (final hit in panels) {
        expect(hit.node['radius'], 15);
      }
      final tones = _mapsWithKey(flows, 'dayTone52');
      expect(tones, hasLength(4));
      for (final fields in tones) {
        final spec = (fields['dayTone52'] as Map).cast<String, dynamic>();
        expect(spec['value'], '{{dayText}}');
        expect(spec['default'], 'neutral');
        final map = (spec['map'] as Map).cast<String, dynamic>();
        expect(map, containsPair('进行中', 'warning'));
        expect(map, containsPair('今天', 'warning'));
        expect(map, containsPair('1 天后', 'warning'));
        expect(map, containsPair('2 天后', 'warning'));
        expect(map, containsPair('3 天后', 'warning'));
        // 4 天及以后不给 warning（基准 days <= 3）。
        expect(map.containsKey('4 天后'), isFalse);
      }
      // 宿主只在 进行中/未开始 且有计划日期时给 dayText；已结束留空 → neutral；
      // 边框退回普通 outline，等价于基准的 !muted 条件。
      final metrics = _hostSource('lib/plugins/runtime/exam_metrics.dart');
      expect(
        metrics,
        contains(
          "if ((phase == 'ongoing' || phase == 'upcoming') && date != null)",
        ),
      );
      expect(metrics, contains("dayText = '进行中'"));
      expect(metrics, contains(r"dayText = days == 0 ? '今天' : '$days 天后'"));
    });

    test('V103/14 边框透明度仍是宿主固定 26%/45%，基准 40% —— 记为宿主缺口', () {
      // 基准 v5.1.1 lib/ui/exams_page.dart:619 是 warning.withValues(alpha: 0.4)，
      // 宿主把边框透明度写死在 26%（浅色）/45%（深色），且不接受声明。
      final declarative = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      expect(declarative, contains('borderAlpha'));
      // 宿主 1.38.0 起认 borderAlpha；本制品未声明，故渲染仍走旧兜底。
      final v2 = _hostSource('lib/plugins/runtime/declarative_views_v2.dart');
      expect(v2.contains('borderAlpha'), isTrue);
      expect(_countInFile(_targetDir + '/views.json', 'borderAlpha'), 0);
    });
  });

  group('G-04 成绩页下拉刷新', () {
    test('V103/15 下拉绑 gradesSync 单源新教务，流程含登录态探测与验证码分支', () {
      final academics = _page(views, 'academics');
      expect(academics['pullRefreshAction'], 'gradesSync');
      final group = ((academics['sourceSync'] as Map)['gradesSync'] as List)
          .cast<Map>()
          .map((entry) => entry.cast<String, dynamic>())
          .toList();
      expect(group, hasLength(1));
      final entry = group.single;
      expect(entry['action'], 'syncJwglxtGrades');
      expect(entry['sourceId'], 'jwglxt');
      expect(entry['enabledField'], 'jwglxtEnabled');
      expect(entry['needsLoginAction'], 'restoreSession');
      expect(_flowIds(flows), contains('syncJwglxtGrades'));
      final ids = _flowSteps(
        flows,
        'syncJwglxtGrades',
      ).map((step) => step['id'].toString()).toList();
      expect(ids, contains('probeSession'));
      expect(ids, contains('w78JwglxtCaptchaFlag'));
      expect(ids, contains('w78JwglxtCaptchaWrite'));
      // 进页面与 60 秒轮询仍是本地重算，不因下拉声明而发网络请求。
      expect(academics['onLoad'], 'refresh');
      expect(academics['onTick'], 'refresh');
      expect(academics['tickSeconds'], 60);
    });

    test('V103/16 下拉总开关：宿主插件页面未接 pullToRefresh —— 记为宿主缺口', () {
      final pageSource = _hostSource('lib/ui/external_plugin_page.dart');
      expect(pageSource.contains('pullToRefresh'), isFalse);
      final declarative = _hostSource(
        'lib/plugins/runtime/declarative_page.dart',
      );
      // 下拉确实装上了（RefreshIndicator 由宿主统一安装），但启用条件只看
      // 插件声明的动作与跳过字段，不读 AppSettings.pullToRefresh。
      expect(declarative, contains('RefreshIndicator('));
      expect(declarative, contains('_resolvePullRefresh()'));
      expect(declarative, contains('_pullRefreshSkipped('));
      expect(declarative.contains('pullToRefresh'), isFalse);
      // 设置项本身仍在（交互页开关 + AppState getter），缺口只落在插件页面这一侧：
      // 基准 lib/ui/grades_page.dart:205 的 if (!state.pullToRefresh) return; 在 v2
      // 插件页没有对应实现，插件侧也读不到该设置，故不绕过。
      final settings = _hostSource(
        'lib/ui/state/app_state_ui_getters_part.dart',
      );
      expect(settings, contains('bool get pullToRefresh'));
      expect(_countInFile(_targetDir + '/views.json', 'pullToRefresh'), 0);
    });
  });
}
