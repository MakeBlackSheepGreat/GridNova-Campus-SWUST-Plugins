// 0.1.64 学分页「未安排」过期提示与一键全量同步切片独立验证（矩阵 C-08）。
//
// 覆盖：
// 1. 视图差异只有学分页：另外八个页面与基线逐字节等价；学分页除
//    actions 追加、sourceSync.fullSync 组与首位提示节点外，原有内容全部不变；
// 2. 流程差异只有 refreshCredit：其余流程与基线逐字节等价；新增步骤只有
//    计数/阈值/三个数据源开关读取与对应 emit，原步骤顺序与内容不变；
// 3. 阈值：0 门隐藏、30 门隐藏、31 门显示、85 门显示；计划外「未安排」课程
//    不计入（inPlan=false 过滤）；
// 4. 复用边界：fullSync 组与认证页同组同序（三项，逐源按钮为零），三条全量
//    同步流程未改动且仍 emit syncSummary（失败文案经宿主 SnackBar 呈现）；
// 5. 忙碌态：提示面板内唯一按钮绑 fullSync，loadingField/disabledField 均为
//    syncBusy（宿主现有动作链路变量），本切片不自己写 syncBusy；
// 6. 无新增确认：学分页没有 dialog/captcha/写回确认节点，actions 只多出三条
//    既有同步流程绑定；
// 7. 原有学分输出不变：同一份合成 planCourses 下，基线 refreshCredit 的每个
//    输出在 0.1.64 中取值一致；
// 8. 源码计划页（plan）与其余页面保持基线内容，manifest 只换版本口径；
// 9. 0 网络、0 设备、只用合成数据与正式 DeclarativeFlow / DeclarativeViews。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_64_credit_stale.dart \
//     <0.1.64-dir> [0.1.63-baseline-dir]

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _pageId = 'credit';
const String _flowId = 'refreshCredit';
const String _tipVar = 'creditStaleVisible';
const String _countVar = 'creditStaleCount';
const String _busyVar = 'syncBusy';
const String _tipText =
    '有 {{creditStaleCount}} 门课没有建议学期。'
    '教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。';
const int _threshold = 30;
const List<String> _syncActions = [
  'syncJwglxtFull',
  'syncAexpFull',
  'syncMatrixFull',
];
const List<String> _syncSources = ['jwglxt', 'aexp', 'matrix'];
const List<String> _syncLabels = ['新教务', '实验教务', '老教务'];
const List<String> _untouchedFlows = [
  'syncJwglxtFull',
  'syncAexpFull',
  'syncMatrixFull',
];
const List<String> _stepIds = [
  'c64Unscheduled',
  'c64UnscheduledInPlan',
  'c64StaleCount',
  'c64StaleVisible',
];

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('学分页过期提示验证不应发起网络请求：${request.url}');
  }
}

Map<String, dynamic> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, dynamic>();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

/// 递归排序键后编码：与文件中的键序无关，只比较结构与取值。
Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _canonical(item)];
  }
  return value;
}

bool _same(Object? a, Object? b) =>
    jsonEncode(_canonical(a)) == jsonEncode(_canonical(b));

Object? _copy(Object? value) => jsonDecode(jsonEncode(value));

Map<String, Object?> _planRow(
  int index, {
  required bool inPlan,
  String suggested = '',
}) {
  final trimmed = suggested.trim();
  return {
    'courseName': '合成课程$index',
    'credit': 2.0,
    'planCredit': 2.0,
    'courseType': '必修',
    'category': '',
    'statusText': '未修完',
    'status': '1',
    'score': null,
    'scoreText': '',
    'semesterName': '',
    'suggestedSemester': suggested,
    'inPlan': inPlan,
    'completed': false,
    'natureGroup': '必修',
    'studyStatus': '未修',
    'semesterGroup': trimmed.isEmpty ? '未安排' : trimmed,
    'statusTag': '未修',
    'courseTypeTone': 'accent',
    'creditText': '2.0',
    'planMetaLine': trimmed.isEmpty ? '' : '建议 $trimmed',
  };
}

List<Map<String, Object?>> _rows({
  int unscheduledInPlan = 0,
  int unscheduledOutOfPlan = 0,
  int scheduledInPlan = 0,
  bool leadCompleted = false,
}) {
  final rows = <Map<String, Object?>>[];
  for (var i = 0; i < unscheduledInPlan; i++) {
    rows.add(_planRow(i, inPlan: true));
  }
  for (var i = 0; i < unscheduledOutOfPlan; i++) {
    rows.add(_planRow(1000 + i, inPlan: false));
  }
  for (var i = 0; i < scheduledInPlan; i++) {
    rows.add(_planRow(2000 + i, inPlan: true, suggested: '2026-2027-1'));
  }
  if (leadCompleted && rows.isNotEmpty) {
    rows[0] = {
      ...rows[0],
      'status': '4',
      'statusText': '已修完',
      'completed': true,
      'studyStatus': '已修',
      'statusTag': '',
      'score': 88.0,
      'creditText': '2.0',
    };
  }
  return rows;
}

Future<Map<String, Object>> _runCredit(
  Map<String, dynamic> flows,
  List<Map<String, Object?>> planCourses, {
  Map<String, Object?> storage = const {},
  int? expectTransportCalls,
}) async {
  final storageImpl = MemoryPluginStorage();
  for (final entry in storage.entries) {
    await storageImpl.write(_pluginId, entry.key, entry.value);
  }
  final transport = _NoTransport();
  final broker = HostBroker(
    transport: transport,
    storage: storageImpl,
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final flow = DeclarativeFlow.fromDocument(flows, _flowId);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      'planCourses': planCourses,
      'planRequirementsActive': const <Object?>[],
      'planRequirementActiveCount': 0,
    },
  );
  if (expectTransportCalls != null) {
    _expect(
      transport.calls == expectTransportCalls,
      '网络请求次数应为 $expectTransportCalls，实际 ${transport.calls}',
    );
  }
  return result.outputs;
}

Map<String, Object?> _tipNode() => {
  'type': 'when',
  'var': _tipVar,
  'varEquals': true,
  'children': [
    {
      'type': 'panel',
      'tone': 'surface',
      'radius': 12,
      'padding': 12,
      'gap': 8,
      'children': [
        {
          'type': 'row',
          'alignment': 'center',
          'gap': 10,
          'flex': [3, 1],
          'children': [
            {
              'type': 'styledText',
              'value': _tipText,
              'style': 'caption',
              'color': 'warning',
            },
            {
              'type': 'button',
              'label': '同步',
              'action': 'fullSync',
              'tone': 'accent',
              'icon': 'refresh',
              'loadingField': _busyVar,
              'disabledField': _busyVar,
              'height': 36,
            },
          ],
        },
      ],
    },
  ],
};

List<Map<String, Object?>> _insertedSteps() {
  final hidden = <String, Object?>{
    for (var count = 0; count <= _threshold; count++) '$count': false,
  };
  return [
    {
      'id': 'c64Unscheduled',
      'op': 'filter_list',
      'input': 'planCourses',
      'field': 'semesterGroup',
      'equals': '未安排',
      'saveAs': 'creditUnscheduled64',
    },
    {
      'id': 'c64UnscheduledInPlan',
      'op': 'filter_list',
      'input': 'creditUnscheduled64',
      'field': 'inPlan',
      'equals': true,
      'saveAs': 'creditUnscheduledInPlan64',
    },
    {
      'id': 'c64StaleCount',
      'op': 'count_list',
      'input': 'creditUnscheduledInPlan64',
      'saveAs': _countVar,
    },
    {
      'id': 'c64StaleVisible',
      'op': 'map_value',
      'input': _countVar,
      'values': hidden,
      'default': true,
      'saveAs': _tipVar,
    },
    {
      'id': 'c64Read0JwglxtEnabled',
      'op': 'storage_read',
      'key': 'source_jwglxt_enabled',
      'saveAs': 'jwglxtEnabled',
      'default': true,
    },
    {
      'id': 'c64Read1AexpEnabled',
      'op': 'storage_read',
      'key': 'source_aexp_enabled',
      'saveAs': 'aexpEnabled',
      'default': true,
    },
    {
      'id': 'c64Read2MatrixEnabled',
      'op': 'storage_read',
      'key': 'source_matrix_enabled',
      'saveAs': 'matrixEnabled',
      'default': false,
    },
    {
      'id': 'e64StaleCount',
      'op': 'emit',
      'input': _countVar,
      'saveAs': _countVar,
    },
    {
      'id': 'e64StaleVisible',
      'op': 'emit',
      'input': _tipVar,
      'saveAs': _tipVar,
    },
    {
      'id': 'e64Flag0JwglxtEnabled',
      'op': 'emit',
      'input': 'jwglxtEnabled',
      'saveAs': 'jwglxtEnabled',
    },
    {
      'id': 'e64Flag1AexpEnabled',
      'op': 'emit',
      'input': 'aexpEnabled',
      'saveAs': 'aexpEnabled',
    },
    {
      'id': 'e64Flag2MatrixEnabled',
      'op': 'emit',
      'input': 'matrixEnabled',
      'saveAs': 'matrixEnabled',
    },
  ];
}

Iterable<ViewNode> _childrenOf(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2CollectionSpec) {
    yield* node.header;
    yield node.item;
  }
}

Iterable<ViewNode> _walk(ViewNode node) sync* {
  yield node;
  for (final child in _childrenOf(node)) {
    yield* _walk(child);
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      '用法：dart run tools/verify_v2_0_1_64_credit_stale.dart <0.1.64目录> [0.1.63基线目录]',
    );
    exit(2);
  }
  final target = Directory(args[0]);
  final baseline = Directory(
    args.length > 1
        ? args[1]
        : '${target.parent.path}${Platform.pathSeparator}0.1.63',
  );
  for (final dir in [target, baseline]) {
    _expect(dir.existsSync(), '目录不存在：${dir.path}');
  }

  final manifest = _readJson(target, 'manifest.json');
  final views = _readJson(target, 'views.json');
  final flows = _readJson(target, 'flows.json');
  final baseManifest = _readJson(baseline, 'manifest.json');
  final baseViews = _readJson(baseline, 'views.json');
  final baseFlows = _readJson(baseline, 'flows.json');

  // 1. manifest：只换版本口径，hostRange 与权限继承。
  _expect(
    manifest['id'] == 'cn.swust.campus-v2',
    '插件 id 应保持 cn.swust.campus-v2',
  );
  _expect(
    manifest['version'] == '0.1.64',
    '版本应为 0.1.64，实际 ${manifest['version']}',
  );
  _expect(
    baseManifest['version'] == '0.1.63',
    '基线版本应为 0.1.63，实际 ${baseManifest['version']}',
  );
  _expect(
    manifest['hostRange'] == baseManifest['hostRange'],
    'hostRange 应继承 0.1.63：${baseManifest['hostRange']}',
  );
  _expect(
    manifest['permissions'].toString() ==
        baseManifest['permissions'].toString(),
    '权限应继承 0.1.63',
  );
  _expect(
    manifest['contributes'].toString() ==
        baseManifest['contributes'].toString(),
    'contributes 应继承 0.1.63',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features 不得超过 20 项');
  _expect(features.every((item) => item.length <= 80), 'features 单条不得超过 80 字');
  _expect(
    features.last.contains('未安排') && features.last.contains('同步'),
    'features 末项应描述学分页未安排提示与同步',
  );
  print('OK 1/9 manifest 0.1.64、hostRange 继承 ${manifest['hostRange']}');

  // 2. 视图：除学分页外逐页等价；学分页可用「基线 + 三处新增」完全复现。
  _expect(views['schemaVersion'] == 2, 'views.schemaVersion 应为 2');
  final pages = (views['pages'] as Map).cast<String, dynamic>();
  final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
  _expect(
    _same(pages.keys.toList()..sort(), basePages.keys.toList()..sort()),
    '页面集合应与 0.1.63 一致',
  );
  for (final pageId in basePages.keys) {
    if (pageId == _pageId) continue;
    _expect(_same(pages[pageId], basePages[pageId]), '页面 $pageId 不应被本切片改动');
  }
  final planPage = pages['plan'] as Map;
  _expect(_same(planPage, basePages['plan']), '源码计划页 plan 必须保持 0.1.63 内容');

  final credit = (pages[_pageId] as Map).cast<String, dynamic>();
  final expectedCredit = (_copy(basePages[_pageId]) as Map)
      .cast<String, dynamic>();
  final expectedActions = (expectedCredit['actions'] as Map)
      .cast<String, dynamic>();
  for (final action in _syncActions) {
    expectedActions[action] = action;
  }
  final authGroup =
      ((basePages['auth'] as Map)['sourceSync'] as Map)['fullSync'];
  expectedCredit['sourceSync'] = {'fullSync': _copy(authGroup)};
  final expectedChildren = ((expectedCredit['root'] as Map)['children'] as List)
      .toList();
  expectedChildren.insert(0, _copy(_tipNode()));
  (expectedCredit['root'] as Map)['children'] = expectedChildren;
  _expect(
    _same(credit, expectedCredit),
    '学分页除 actions/sourceSync/首位提示外不应有其他改动',
  );
  _expect(
    _same(
      ((credit['actions'] as Map).keys.toList()..sort()),
      (['refreshCredit', ..._syncActions]..sort()),
    ),
    '学分页 actions 应只多出三条既有同步流程绑定',
  );
  _expect(
    _same((credit['sourceSync'] as Map)['fullSync'], authGroup),
    'sourceSync.fullSync 应与认证页同组同序',
  );
  final creditText = jsonEncode(_canonical(credit));
  _expect(!creditText.contains('syncResultSummary'), '学分页不应自建同步结果面板');
  _expect(!creditText.contains('sourceSyncResults'), '学分页不应展开逐源结果');
  _expect(!creditText.contains('"type":"dialog"'), '学分页不应新增对话框确认');
  _expect(!creditText.contains('captcha'), '学分页不应新增验证码步骤');
  print('OK 2/9 视图差异仅学分页，auth/plan 等 8 页逐字节等价');

  // 3. 流程：除 refreshCredit 外逐流程等价；refreshCredit 只在首个 emit 前插入块。
  _expect(flows['schemaVersion'] == 2, 'flows.schemaVersion 应为 2');
  final flowDocs = (flows['flows'] as Map).cast<String, dynamic>();
  final baseFlowDocs = (baseFlows['flows'] as Map).cast<String, dynamic>();
  _expect(
    _same(flowDocs.keys.toList()..sort(), baseFlowDocs.keys.toList()..sort()),
    '流程集合应与 0.1.63 一致',
  );
  for (final flowId in baseFlowDocs.keys) {
    if (flowId == _flowId) continue;
    _expect(
      _same(flowDocs[flowId], baseFlowDocs[flowId]),
      '流程 $flowId 不应被本切片改动',
    );
  }
  for (final flowId in _untouchedFlows) {
    final flow = flowDocs[flowId] as Map;
    final emitted = (flow['steps'] as List).whereType<Map>().any(
      (step) => step['op'] == 'emit' && step['saveAs'] == 'syncSummary',
    );
    _expect(emitted, '流程 $flowId 仍应 emit syncSummary（失败文案来源）');
  }

  final expectedFlows = (_copy(baseFlows) as Map).cast<String, dynamic>();
  final expectedFlowDocs = (expectedFlows['flows'] as Map)
      .cast<String, dynamic>();
  final expectedCreditFlow = (expectedFlowDocs[_flowId] as Map)
      .cast<String, dynamic>();
  final expectedSteps = (expectedCreditFlow['steps'] as List).toList();
  final baseSteps = ((baseFlowDocs[_flowId] as Map)['steps'] as List).toList();
  final anchor = baseSteps.indexWhere((step) => (step as Map)['id'] == 'c1');
  _expect(anchor > 0, '基线 refreshCredit 应存在锚点步骤 c1');
  expectedSteps.insertAll(anchor, _copy(_insertedSteps()) as List);
  expectedCreditFlow['steps'] = expectedSteps;
  _expect(_same(flowDocs[_flowId], expectedCreditFlow), 'refreshCredit 期望重建失败');
  _expect(
    _same(flows, expectedFlows),
    'flows.json 除 refreshCredit 插入块外不应有其他改动',
  );

  final creditSteps = ((flowDocs[_flowId] as Map)['steps'] as List)
      .cast<Map<String, dynamic>>();
  final inserted = creditSteps.slice(anchor, _insertedSteps().length);
  _expect(_same(inserted, _insertedSteps()), 'refreshCredit 插入块内容与阈值口径不符');
  final mapStep = inserted[3];
  _expect(
    mapStep['op'] == 'map_value' && mapStep['default'] == true,
    '阈值步骤应为 map_value 且默认显示',
  );
  final values = (mapStep['values'] as Map).cast<String, Object?>();
  _expect(values.length == 31, '阈值表应覆盖 0..30 共 31 个隐藏值，实际 ${values.length}');
  _expect(values['30'] == false && values['0'] == false, '0..30 门均应隐藏');
  _expect(!values.containsKey('31'), '31 不应出现在隐藏表（落到 default=true）');
  _expect(
    inserted.where((step) => step['op'] == 'storage_write').isEmpty,
    '本切片不应写回插件存储',
  );
  _expect(
    inserted.where((step) => step['op'] == 'captcha').isEmpty,
    '本切片不应新增验证码步骤',
  );
  print('OK 3/9 流程差异仅 refreshCredit，其余 ${flowDocs.length - 1} 个流程等价');

  // 4. 阈值与计划内过滤（真实 DeclarativeFlow 执行）。
  final cases =
      <String, ({List<Map<String, Object?>> rows, int count, bool visible})>{
        '0 门': (rows: _rows(), count: 0, visible: false),
        '30 门': (rows: _rows(unscheduledInPlan: 30), count: 30, visible: false),
        '31 门': (rows: _rows(unscheduledInPlan: 31), count: 31, visible: true),
        '85 门': (rows: _rows(unscheduledInPlan: 85), count: 85, visible: true),
        '31 门含 5 门计划外': (
          rows: _rows(unscheduledInPlan: 31, unscheduledOutOfPlan: 5),
          count: 31,
          visible: true,
        ),
        '仅计划外 40 门': (
          rows: _rows(unscheduledOutOfPlan: 40),
          count: 0,
          visible: false,
        ),
        '已安排 40 门': (
          rows: _rows(scheduledInPlan: 40),
          count: 0,
          visible: false,
        ),
      };
  for (final entry in cases.entries) {
    final outputs = await _runCredit(flows, entry.value.rows);
    final count = outputs[_countVar];
    final visible = outputs[_tipVar];
    _expect(count is int, '${entry.key} 的 $_countVar 应为整数，实际 $count');
    _expect(
      count == entry.value.count,
      '${entry.key} 计数应为 ${entry.value.count}，实际 $count',
    );
    _expect(visible is bool, '${entry.key} 的 $_tipVar 应为布尔，实际 $visible');
    _expect(
      visible == entry.value.visible,
      '${entry.key} 可见性应为 ${entry.value.visible}，实际 $visible',
    );
  }
  print('OK 4/9 阈值边界 0/30 隐藏、31/85 显示，计划外「未安排」不计入');

  // 5. 原有学分输出不变：基线流程同一输入下逐项一致。
  final sample = _rows(
    unscheduledInPlan: 33,
    scheduledInPlan: 12,
    leadCompleted: true,
  );
  final baseOutputs = await _runCredit(baseFlows, sample);
  final newOutputs = await _runCredit(flows, sample);
  for (final key in baseOutputs.keys) {
    _expect(_same(baseOutputs[key], newOutputs[key]), '原有输出 $key 不应变化');
  }
  print('OK 5/9 基线 ${baseOutputs.length} 个 refreshCredit 输出逐项保持一致');

  // 6. 数据源开关：复用 refreshSources 的存储键与缺省值。
  final custom = await _runCredit(
    flows,
    _rows(unscheduledInPlan: 31),
    storage: const {
      'source_jwglxt_enabled': false,
      'source_matrix_enabled': true,
    },
    expectTransportCalls: 0,
  );
  _expect(custom['jwglxtEnabled'] == false, '应读出 source_jwglxt_enabled=false');
  _expect(custom['aexpEnabled'] == true, 'source_aexp_enabled 缺省应为 true');
  _expect(custom['matrixEnabled'] == true, '应读出 source_matrix_enabled=true');
  final fallback = await _runCredit(flows, _rows());
  _expect(fallback['jwglxtEnabled'] == true, 'jwglxt 缺省应为 true');
  _expect(fallback['aexpEnabled'] == true, 'aexp 缺省应为 true');
  _expect(
    fallback['matrixEnabled'] == false,
    'matrix 缺省应为 false（与 refreshSources 一致）',
  );
  print('OK 6/9 数据源开关沿用 refreshSources 键与默认值，0 网络');

  // 7. 视图解析：提示结构、按钮忙碌态与唯一性。
  final parsed = DeclarativeViews.parse(views);
  final creditPage = parsed.page(_pageId);
  _expect(creditPage != null, '学分页应可解析');
  final group = creditPage!.sourceSync['fullSync'];
  _expect(group != null && group.length == 3, 'sourceSync.fullSync 应解析为 3 项');
  _expect(
    group!.map((entry) => entry.action).join(',') == _syncActions.join(','),
    'fullSync 动作顺序应为 ${_syncActions.join(",")}',
  );
  _expect(
    group.map((entry) => entry.sourceId).join(',') == _syncSources.join(','),
    'fullSync sourceId 顺序应与认证页一致',
  );
  for (var i = 0; i < 3; i++) {
    _expect(
      creditPage.actions[group[i].action] == group[i].action,
      '学分页应绑定 ${group[i].action} 到同名流程',
    );
    _expect(
      group[i].label == _syncLabels[i],
      'fullSync[${i}] 展示名应为 ${_syncLabels[i]}',
    );
  }
  _expect(creditPage.onLoad == _flowId, '学分页 onLoad 应保持 refreshCredit');

  final root = creditPage.root;
  _expect(root is V2ColumnSpec, '学分页根应为 column');
  final rootChildren = (root as V2ColumnSpec).children;
  final when = rootChildren.first;
  _expect(when is V2WhenSpec, '提示节点应为 when');
  _expect((when as V2WhenSpec).varName == _tipVar, '提示节点变量应为 $_tipVar');
  _expect(when.varEquals == true, '提示节点应在 $_tipVar=true 时显示');
  _expect(when.children.length == 1, '提示节点应只含一个面板');
  final panel = when.children.single;
  _expect(panel is V2PanelSpec, '提示内容应为 panel');
  _expect((panel as V2PanelSpec).tone == 'surface', '提示面板 tone 应为 surface');
  _expect(panel.radius <= 13 && panel.padding <= 14, '提示面板应保持紧凑内距');
  final row = panel.children.single;
  _expect(row is V2RowSpec, '提示面板应只含一行');
  final rowChildren = (row as V2RowSpec).children;
  _expect(
    row.flex.length == 2 && row.flex[0] == 3 && row.flex[1] == 1,
    '提示行应为 3:1 文本/按钮',
  );
  _expect(rowChildren.length == 2, '提示行应只有文案与按钮两个元素');
  final text = rowChildren[0];
  _expect(text is V2TextSpec, '提示文案应为 styledText');
  final textSpec = text as V2TextSpec;
  _expect(textSpec.style == 'caption', '提示文案字号预设应为 caption');
  _expect(textSpec.color == 'warning', '提示文案颜色应为 warning');
  _expect(textSpec.maxLines == null, '提示文案不得截断（maxLines 应为空）');
  _expect(
    textSpec.value.resolve({_countVar: 85}) ==
        '有 85 门课没有建议学期。教务系统其实给每门计划内课程都排了学期，这多半是本地数据过期——同步一次就好。',
    '85 门时文案应逐字匹配 C-08',
  );
  _expect(
    textSpec.value.resolve({_countVar: 31}).startsWith('有 31 门课没有建议学期。'),
    '31 门时文案应带实际计数',
  );
  final button = rowChildren[1];
  _expect(button is V2ButtonSpec, '提示行尾部应为 button');
  final buttonSpec = button as V2ButtonSpec;
  _expect(buttonSpec.label.resolve() == '同步', '按钮文案应为「同步」');
  _expect(buttonSpec.action == 'fullSync', '按钮应触发既有 fullSync 组');
  _expect(buttonSpec.loadingField == _busyVar, '按钮 loadingField 应为 $_busyVar');
  _expect(
    buttonSpec.disabledField == _busyVar,
    '按钮 disabledField 应为 $_busyVar',
  );
  _expect(!buttonSpec.loading && buttonSpec.enabled, '按钮默认不应是静态忙碌/禁用');
  _expect(buttonSpec.seed.isEmpty, '按钮不应携带写回种子');
  _expect(buttonSpec.icon == 'refresh', '按钮图标应为 refresh');
  _expect((buttonSpec.height ?? 0) <= 40, '按钮高度应保持紧凑');

  final buttons = _walk(creditPage.root).whereType<V2ButtonSpec>().toList();
  _expect(buttons.length == 1, '学分页应只有一个按钮，实际 ${buttons.length}');
  _expect(
    _walk(creditPage.root).whereType<V2DialogSpec>().isEmpty,
    '学分页不应有对话框',
  );
  _expect(
    !jsonEncode(_canonical(creditPage.actions)).contains('captcha'),
    '学分页动作不应引用验证码流程',
  );
  print('OK 7/9 视图解析：单按钮 + syncBusy 忙碌态 + 85/31 文案逐字匹配');

  // 8. 幂等与无副作用：同输入重复执行输出一致，且不写回存储。
  final first = await _runCredit(flows, sample);
  final second = await _runCredit(flows, sample);
  _expect(_same(first, second), '重复执行 refreshCredit 应得到相同输出');
  _expect(
    _same(first[_countVar], newOutputs[_countVar]) &&
        _same(first[_tipVar], newOutputs[_tipVar]),
    '计数与可见性应可重复复现',
  );
  print('OK 8/9 重复执行输出一致，refreshCredit 无 storage_write');

  print('OK 9/9 0 网络、0 设备、合成数据 ${sample.length} 行');
  print('ALL PASS 0.1.64 学分页过期提示与一键全量同步切片（C-08）');
}

extension on List<Map<String, dynamic>> {
  List<Map<String, dynamic>> slice(int start, int length) {
    final end = start + length;
    if (start < 0 || end > this.length) {
      return const [];
    }
    return sublist(start, end);
  }
}
