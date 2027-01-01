// 0.1.63 插件请求 UA 池与按轮轮换独立验证（矩阵 A-40 / A-41 / A-42）。
//
// 覆盖：
// 1. 视图零改动：views.json 与基线逐字节一致；
// 2. 命中范围：只有 26 处 User-Agent 头被改成模板，加上各流程首部的 UA
//    读取步骤与 loginWithSms 末尾的轮换步骤；把这两类步骤剔除、头值还原成
//    基线字面量后，每个流程都必须与基线逐字段一致（证明没有顺带改别的东西）；
// 3. 池内容：轮换步骤里的两张「索引 → UA」表与 v5.1.1 user_agents.dart 的
//    13/11 条逐字一致，顺序一致；索引推进表是完整循环；
// 4. 可重放：轮换只用 storage_read / map_value / storage_write，没有随机源、
//    时钟或网络；用正式 DeclarativeFlow 执行器连跑 143 轮，断言每轮组合唯一、
//    143 轮后回到同一组合；异常索引回落到池内值；
// 5. 安全边界：读到的 UA 只进请求头模板，含 CRLF 时宿主拒绝（不静默发出）；
// 6. manifest 口径与全部流程可解析。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_63_user_agent.dart \
//     <0.1.63-dir> [baseline-dir]
//
// 只用合成数据与正式 DeclarativeFlow 执行器；0 网络、0 设备、不写产物目录。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _mobileVar = 'uaMobile';
const String _desktopVar = 'uaDesktop';
const String _mobileTemplate = '{{uaMobile}}';
const String _desktopTemplate = '{{uaDesktop}}';
const String _mobileReadId = 'w63ReadMobileUa';
const String _desktopReadId = 'w63ReadDesktopUa';
const String _mobileKey = 'ua.mobile';
const String _desktopKey = 'ua.desktop';
const String _mobileIndexKey = 'ua.mobileIndex';
const String _desktopIndexKey = 'ua.desktopIndex';
const String _rollFlow = 'loginWithSms';
const String _defaultMobile =
    'Mozilla/5.0 (Linux; Android 13; NX302J) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';
const String _defaultDesktop =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

/// v5.1.1 移动端 UA 池（13 条，顺序与 `_mobileAgents` 一致）。
const List<String> kMobilePool = <String>[
  // --- POOL:BEGIN（由 v5.1.1 lib/auth/user_agents.dart 逐字转录，勿手改）
  // Chrome/Android
  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (Linux; Android 14; NX302J) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (Linux; Android 12; V2118A) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
  'Mozilla/5.0 (Linux; Android 13; 2211133C) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/127.0.0.0 Mobile Safari/537.36',
  // Edge/Android
  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 EdgA/131.0.0.0',
  'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36 EdgA/130.0.0.0',
  // Safari/iOS
  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Mobile/15E148 Safari/604.1',
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1',
  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1',
  // Firefox/Android
  'Mozilla/5.0 (Android 14; Mobile; rv:132.0) Gecko/132.0 Firefox/132.0',
  'Mozilla/5.0 (Android 13; Mobile; rv:131.0) Gecko/131.0 Firefox/131.0',
  // MicroMessenger/Android
  'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36 XWEB/1220093 MMWEBSDK/20240404 MicroMessenger/8.0.49.2600',
  // --- POOL:END
];

/// v5.1.1 桌面端 UA 池（11 条，顺序与 `_desktopAgents` 一致）。
const List<String> kDesktopPool = <String>[
  // --- DESKTOP_POOL:BEGIN
  // Chrome/Windows
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36',
  // Edge/Windows
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0',
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0',
  // Chrome/macOS
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36',
  // Safari/macOS
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15',
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15',
  // Firefox/Windows
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0',
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:131.0) Gecko/20100101 Firefox/131.0',
  // --- DESKTOP_POOL:END
];

/// 26 处 UA 头：流程 / 步骤 id / 池类型，顺序与 0.1.62 一致。
const List<(String, String, String)> kUaSlots = <(String, String, String)>[
  ('loadAcademicPlan', 'academicProfile', 'desktop'),
  ('sendSmsCode', 'sendCode', 'mobile'),
  ('loginWithSms', 'openLoginPage', 'mobile'),
  ('loginWithSms', 'submitLogin', 'mobile'),
  ('loginWithSms', 'verifyMenuApi', 'desktop'),
  ('restoreSession', 'restoreProbe', 'desktop'),
  ('syncJwglxtLight', 'probeSession', 'desktop'),
  ('syncJwglxtLight', 'fetchTimetable', 'desktop'),
  ('syncJwglxtLight', 'fetchExams', 'desktop'),
  ('syncJwglxtFull', 'probeSession', 'desktop'),
  ('syncJwglxtFull', 'fetchTimetable', 'desktop'),
  ('syncJwglxtFull', 'fetchExams', 'desktop'),
  ('syncJwglxtFull', 'fetchGrades', 'desktop'),
  ('syncJwglxtFull', 'fetchPlanPage', 'desktop'),
  ('syncJwglxtFull', 'fetchProfile', 'desktop'),
  ('syncAexpLight', 'aexpCas', 'mobile'),
  ('syncAexpLight', 'aexpWarmIndex', 'desktop'),
  ('syncAexpLight', 'aexpWarmLeft', 'desktop'),
  ('syncAexpLight', 'aexpPages', 'desktop'),
  ('syncAexpFull', 'aexpCas', 'mobile'),
  ('syncAexpFull', 'aexpWarmIndex', 'desktop'),
  ('syncAexpFull', 'aexpWarmLeft', 'desktop'),
  ('syncAexpFull', 'aexpPages', 'desktop'),
  ('syncMatrixFull', 'matrixCas', 'mobile'),
  ('syncMatrixFull', 'matrixFetchLinks', 'desktop'),
  ('loadPlanPdf', 'profile', 'desktop'),
];

const List<String> kRollStepIds = <String>[
  'w63UaMobileIndexRead',
  'w63UaMobileIndexNext',
  'w63UaMobileRolled',
  'w63UaMobileCommit',
  'w63UaMobileIndexCommit',
  'w63UaDesktopIndexRead',
  'w63UaDesktopIndexNext',
  'w63UaDesktopRolled',
  'w63UaDesktopCommit',
  'w63UaDesktopIndexCommit',
];

const List<String> kUaStepOps = <String>['request', 'http_pages', 'fetch_urls'];

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('UA 验证不应发起网络请求：${request.url}');
  }
}

class _RecordingTransport implements NetworkTransport {
  _RecordingTransport({this.body = '<html></html>'});

  final List<TransportRequest> requests = <TransportRequest>[];
  final String body;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    return TransportResponse(status: 200, body: body);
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

List<int> _readBytes(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsBytesSync();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

Map<String, Map<String, dynamic>> _flowsOf(Map<String, dynamic> document) =>
    (document['flows'] as Map).cast<String, Map<String, dynamic>>();

List<Map<String, dynamic>> _stepsOf(Map<String, dynamic> flow) =>
    (flow['steps'] as List)
        .cast<Map>()
        .map((step) => step.cast<String, dynamic>())
        .toList();

Map<String, dynamic> _deepCopy(Object? value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

int _indexOfStep(List<Map<String, dynamic>> steps, String id) =>
    steps.indexWhere((step) => step['id'] == id);

Map<String, String> _stringMap(Object? raw) =>
    (raw as Map).map((key, value) => MapEntry('$key', '$value'));

HostBroker _broker(PluginStorage storage) => HostBroker(
  transport: _NoTransport(),
  storage: storage,
  grants: {
    _pluginId: PluginGrant.fromApprovedPermissions(const [
      PermissionRequest(capability: PluginCapability.storagePlugin),
      PermissionRequest(
        capability: PluginCapability.networkRequest,
        origins: ['https://cas.swust.edu.cn', 'https://jwxt.swust.edu.cn'],
      ),
    ]),
  },
);

HostBroker _recordingBroker(
  PluginStorage storage,
  _RecordingTransport transport,
) => HostBroker(
  transport: transport,
  storage: storage,
  grants: {
    _pluginId: PluginGrant.fromApprovedPermissions(const [
      PermissionRequest(capability: PluginCapability.storagePlugin),
      PermissionRequest(
        capability: PluginCapability.networkRequest,
        origins: ['https://cas.swust.edu.cn', 'https://jwxt.swust.edu.cn'],
      ),
    ]),
  },
);

Future<Map<String, Object>> _runFlow(
  HostBroker broker,
  Map<String, Object?> document,
  String flowId, {
  Map<String, Object?> vars = const {},
}) async {
  final flow = DeclarativeFlow.fromDocument(document, flowId);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return result.outputs;
}

Map<String, Object?> _probeDocument(List<Map<String, dynamic>> steps) => {
  'schemaVersion': 2,
  'flows': {
    'probe': {'id': 'probe', 'steps': steps},
  },
};

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run verify_v2_0_1_63_user_agent.dart <0.1.63-dir> [baseline-dir]',
    );
    exit(2);
  }
  final target = Directory(args[0]).absolute;
  final baseline = args.length > 1
      ? Directory(args[1]).absolute
      : Directory(
          '${target.parent.path}${Platform.pathSeparator}0.1.62',
        ).absolute;
  _expect(target.existsSync(), '目标目录不存在：${target.path}');
  _expect(baseline.existsSync(), '基线目录不存在：${baseline.path}');
  _expect(kMobilePool.length == 13, '移动端池应为 13 条，实际 ${kMobilePool.length}');
  _expect(kDesktopPool.length == 11, '桌面端池应为 11 条，实际 ${kDesktopPool.length}');

  // 1. 视图零改动
  final viewsBytes = _readBytes(target, 'views.json');
  final baselineViewsBytes = _readBytes(baseline, 'views.json');
  _expect(
    viewsBytes.length == baselineViewsBytes.length,
    'views.json 长度应保持 ${baselineViewsBytes.length}，实际 ${viewsBytes.length}',
  );
  for (var i = 0; i < viewsBytes.length; i++) {
    if (viewsBytes[i] != baselineViewsBytes[i]) {
      _expect(false, 'views.json 第 $i 字节与基线不一致');
    }
  }
  print('OK A-40/1 views.json 与基线逐字节一致（${viewsBytes.length} 字节，视图零改动）');

  final flows = _readJson(target, 'flows.json');
  final baselineFlows = _readJson(baseline, 'flows.json');
  final targetFlows = _flowsOf(flows);
  final baseFlows = _flowsOf(baselineFlows);

  // 2. 全部流程可解析（含新增轮换步骤）
  for (final id in targetFlows.keys) {
    DeclarativeFlow.fromDocument(flows, id);
  }
  _expect(
    targetFlows.keys.toSet().containsAll(kUaSlots.map((slot) => slot.$1)),
    'UA 头涉及的流程应全部存在',
  );
  print('OK A-40/2 ${targetFlows.length} 个流程均可被正式解析器加载');

  // 3. UA 头清单与模板化
  final seen = <String>{};
  for (final (flowId, stepId, kind) in kUaSlots) {
    final flow = targetFlows[flowId];
    _expect(flow != null, '缺少流程 $flowId');
    final steps = _stepsOf(flow!);
    final index = _indexOfStep(steps, stepId);
    _expect(index >= 0, '$flowId 缺少步骤 $stepId');
    final step = steps[index];
    _expect(
      kUaStepOps.contains(step['op']),
      '$flowId.$stepId 应为带请求头的步骤，实际 ${step['op']}',
    );
    final headers = _stringMap(step['headers']);
    final expected = kind == 'mobile' ? _mobileTemplate : _desktopTemplate;
    _expect(
      headers['User-Agent'] == expected,
      '$flowId.$stepId 的 User-Agent 应为 $expected，实际 ${headers['User-Agent']}',
    );
    seen.add('$flowId/$stepId');
  }
  final uaCount = targetFlows.values.expand(_stepsOf).where((step) {
    final headers = step['headers'];
    return headers is Map && headers.containsKey('User-Agent');
  }).length;
  _expect(
    uaCount == kUaSlots.length,
    'User-Agent 头应为 ${kUaSlots.length} 处，实际 $uaCount',
  );
  _expect(seen.length == kUaSlots.length, 'UA 头清单存在重复项');
  print('OK A-40/3 26 处 User-Agent 头全部改为 {{uaMobile}} / {{uaDesktop}}');

  // 4. 命中范围：剔除新增步骤、还原头值后必须与基线逐流程一致
  final insertedIds = <String>{_mobileReadId, _desktopReadId, ...kRollStepIds};
  _expect(
    targetFlows.keys.toSet().difference(baseFlows.keys.toSet()).isEmpty &&
        baseFlows.keys.toSet().difference(targetFlows.keys.toSet()).isEmpty,
    '流程集合应与基线一致',
  );
  final touchedFlows = <String>{
    for (final slot in kUaSlots) slot.$1,
    _rollFlow,
  };
  var changedFlows = 0;
  for (final entry in baseFlows.entries) {
    final flowId = entry.key;
    final baseFlow = entry.value;
    final targetFlow = targetFlows[flowId]!;
    final normalized = _deepCopy(targetFlow);
    final steps = (normalized['steps'] as List)
        .cast<Map>()
        .map((step) => step.cast<String, dynamic>())
        .where((step) => !insertedIds.contains(step['id']))
        .toList();
    for (final step in steps) {
      final headers = step['headers'];
      if (headers is Map && headers.containsKey('User-Agent')) {
        final kind = _kindOf(flowId, '${step['id']}');
        _expect(kind != null, '$flowId.${step['id']} 不在 UA 头清单内');
        headers['User-Agent'] = kind == 'mobile'
            ? _defaultMobile
            : _defaultDesktop;
      }
    }
    normalized['steps'] = steps;
    _expect(
      jsonEncode(normalized) == jsonEncode(baseFlow),
      '$flowId 在剔除新增步骤、还原 UA 字面量后应与基线一致（命中范围越界）',
    );
    final touched = touchedFlows.contains(flowId);
    final changed = jsonEncode(targetFlow) != jsonEncode(baseFlow);
    _expect(
      changed == touched,
      touched ? '$flowId 应发生变化但字节相同' : '$flowId 不在切片范围内却被改动',
    );
    if (changed) changedFlows++;
  }
  _expect(
    changedFlows == touchedFlows.length,
    '变化流程数应为 ${touchedFlows.length}，实际 $changedFlows',
  );
  print('OK A-40/4 命中范围收敛到 ${touchedFlows.length} 个流程的 26 处请求头与轮换步骤');

  // 5. 每个用到 UA 的流程在读请求头之前先读状态
  for (final flowId in {for (final slot in kUaSlots) slot.$1}) {
    final steps = _stepsOf(targetFlows[flowId]!);
    final firstUa = steps.indexWhere((step) {
      final headers = step['headers'];
      return headers is Map && headers.containsKey('User-Agent');
    });
    final kinds = {
      for (final slot in kUaSlots)
        if (slot.$1 == flowId) slot.$3,
    };
    if (kinds.contains('mobile')) {
      final index = _indexOfStep(steps, _mobileReadId);
      _expect(index >= 0, '$flowId 缺少 $_mobileReadId');
      _expect(index < firstUa, '$flowId 的移动端 UA 读取应早于首个带 UA 的请求');
      _expect(
        jsonEncode(steps[index]) ==
            jsonEncode({
              'id': _mobileReadId,
              'op': 'storage_read',
              'key': _mobileKey,
              'default': _defaultMobile,
              'saveAs': _mobileVar,
            }),
        '$flowId.$_mobileReadId 内容不符',
      );
    }
    if (kinds.contains('desktop')) {
      final index = _indexOfStep(steps, _desktopReadId);
      _expect(index >= 0, '$flowId 缺少 $_desktopReadId');
      _expect(index < firstUa, '$flowId 的桌面端 UA 读取应早于首个带 UA 的请求');
      _expect(
        jsonEncode(steps[index]) ==
            jsonEncode({
              'id': _desktopReadId,
              'op': 'storage_read',
              'key': _desktopKey,
              'default': _defaultDesktop,
              'saveAs': _desktopVar,
            }),
        '$flowId.$_desktopReadId 内容不符',
      );
    }
  }
  print('OK A-42/1 10 个流程的 UA 状态读取均在首个带 UA 请求之前，缺省值同 0.1.62');

  // 6. 轮换步骤位置与能力面
  final loginSteps = _stepsOf(targetFlows[_rollFlow]!);
  final rollStart = loginSteps.length - kRollStepIds.length;
  _expect(rollStart > 0, '$_rollFlow 步数不足以容纳轮换步骤');
  for (var i = 0; i < kRollStepIds.length; i++) {
    _expect(
      loginSteps[rollStart + i]['id'] == kRollStepIds[i],
      '轮换步骤第 $i 项应为 ${kRollStepIds[i]}，实际 ${loginSteps[rollStart + i]['id']}',
    );
  }
  final lastAssert = loginSteps.lastIndexWhere(
    (step) => step['op'] == 'assert',
  );
  _expect(lastAssert >= 0, '$_rollFlow 缺少断言步骤');
  _expect(rollStart > lastAssert, '轮换步骤应在全部断言之后（只有登录成功才推进一轮）');
  final rollSteps = loginSteps.sublist(rollStart);
  for (final step in rollSteps) {
    _expect(
      const {'storage_read', 'map_value', 'storage_write'}.contains(step['op']),
      '轮换步骤 ${step['id']} 使用了能力面外的 op：${step['op']}',
    );
    final encoded = jsonEncode(step);
    _expect(
      !encoded.contains('random') && !encoded.contains('now'),
      '轮换步骤 ${step['id']} 出现随机/时钟痕迹',
    );
  }
  print('OK A-42/2 轮换由 10 个确定性步骤组成（storage_read/map_value/storage_write）');

  // 7. 池内容与索引推进表
  final mobileIndexMap = _stringMap(
    rollSteps.firstWhere(
      (step) => step['id'] == 'w63UaMobileIndexNext',
    )['values'],
  );
  final desktopIndexMap = _stringMap(
    rollSteps.firstWhere(
      (step) => step['id'] == 'w63UaDesktopIndexNext',
    )['values'],
  );
  final mobileAgentMap = _stringMap(
    rollSteps.firstWhere((step) => step['id'] == 'w63UaMobileRolled')['values'],
  );
  final desktopAgentMap = _stringMap(
    rollSteps.firstWhere(
      (step) => step['id'] == 'w63UaDesktopRolled',
    )['values'],
  );
  void checkCycle(Map<String, String> cycle, int count, String label) {
    _expect(cycle.length == count, '$label 推进表应有 $count 项');
    final keys = cycle.keys.map(int.tryParse).toList();
    _expect(!keys.contains(null), '$label 推进表键须为整数索引');
    for (var i = 0; i < count; i++) {
      _expect(cycle['$i'] == '${(i + 1) % count}', '$label 推进表第 $i 项不循环');
    }
    _expect(cycle.values.toSet().length == count, '$label 推进表应覆盖全部索引');
  }

  checkCycle(mobileIndexMap, kMobilePool.length, '移动端索引');
  checkCycle(desktopIndexMap, kDesktopPool.length, '桌面端索引');
  _expect(
    jsonEncode(mobileAgentMap) ==
        jsonEncode({
          for (var i = 0; i < kMobilePool.length; i++) '$i': kMobilePool[i],
        }),
    '移动端池表与 v5.1.1 13 条不一致',
  );
  _expect(
    jsonEncode(desktopAgentMap) ==
        jsonEncode({
          for (var i = 0; i < kDesktopPool.length; i++) '$i': kDesktopPool[i],
        }),
    '桌面端池表与 v5.1.1 11 条不一致',
  );
  _expect(
    rollSteps.firstWhere(
          (step) => step['id'] == 'w63UaMobileRolled',
        )['default'] ==
        _defaultMobile,
    '移动端池表缺省值应为 0.1.62 字面量',
  );
  _expect(
    rollSteps.firstWhere(
          (step) => step['id'] == 'w63UaDesktopRolled',
        )['default'] ==
        _defaultDesktop,
    '桌面端池表缺省值应为 0.1.62 字面量',
  );
  _expect(kMobilePool.toSet().length == 13, '移动端池存在重复 UA');
  _expect(kDesktopPool.toSet().length == 11, '桌面端池存在重复 UA');
  print('OK A-40/5 移动端 13 条、桌面端 11 条与 v5.1.1 逐字一致（A-41 同）');

  // 8. manifest
  final manifest = _readJson(target, 'manifest.json');
  final baseManifest = _readJson(baseline, 'manifest.json');
  _expect(
    manifest['version'] == '0.1.63',
    '版本应为 0.1.63，实际 ${manifest['version']}',
  );
  _expect(
    manifest['hostRange'] == baseManifest['hostRange'],
    'hostRange 应继承基线（${baseManifest['hostRange']}）',
  );
  _expect(
    jsonEncode(manifest['permissions']) ==
        jsonEncode(baseManifest['permissions']),
    '权限声明不应变化',
  );
  _expect(
    jsonEncode(manifest['contributes']) ==
        jsonEncode(baseManifest['contributes']),
    'contributes 不应变化',
  );
  final description = '${manifest['description']}';
  _expect(description.contains('UA'), 'description 应说明 UA 切片');
  _expect(description.length <= 200, 'description 超过 200 字');
  final features = (manifest['features'] as List)
      .map((item) => '$item')
      .toList();
  final baseFeatures = (baseManifest['features'] as List)
      .map((item) => '$item')
      .toList();
  _expect(features.length <= 20, 'features 超过 20 项');
  for (final item in features) {
    _expect(item.isNotEmpty && item.length <= 80, 'features 条目长度越界：$item');
  }
  _expect(
    jsonEncode(features.sublist(0, features.length - 1)) ==
        jsonEncode(baseFeatures.sublist(0, baseFeatures.length - 1)),
    'features 除末项外应与基线一致',
  );
  _expect(features.last.contains('UA'), 'features 末项应写明 UA 轮换');
  print('OK A-42/3 manifest 0.1.63，hostRange/权限/contributes 继承基线');

  // 9. 行为探针：正式执行器连跑 143 轮
  final mobileRead = _deepCopy(
    loginSteps.firstWhere((step) => step['id'] == _mobileReadId),
  );
  final desktopRead = _deepCopy(
    loginSteps.firstWhere((step) => step['id'] == _desktopReadId),
  );
  final probeSteps = <Map<String, dynamic>>[
    mobileRead,
    desktopRead,
    ...rollSteps.map(_deepCopy),
    {
      'id': 'probeEmitMobile',
      'op': 'emit',
      'input': _mobileVar,
      'saveAs': 'probeMobile',
    },
    {
      'id': 'probeEmitDesktop',
      'op': 'emit',
      'input': _desktopVar,
      'saveAs': 'probeDesktop',
    },
    {
      'id': 'probeEmitMobileNext',
      'op': 'emit',
      'input': 'uaMobileNext',
      'saveAs': 'probeMobileNext',
    },
    {
      'id': 'probeEmitDesktopNext',
      'op': 'emit',
      'input': 'uaDesktopNext',
      'saveAs': 'probeDesktopNext',
    },
  ];
  final mobileInterval = kMobilePool.length;
  final desktopInterval = kDesktopPool.length;
  final period = mobileInterval * desktopInterval;
  final storage = MemoryPluginStorage();
  final broker = _broker(storage);
  final probe = _probeDocument(probeSteps);
  final pairs = <String>{};
  Map<String, Object>? first;
  for (var round = 0; round < period + 1; round++) {
    final out = await _runFlow(broker, probe, 'probe');
    final currentMobile = '${out['probeMobile']}';
    final currentDesktop = '${out['probeDesktop']}';
    final nextMobile = '${out['probeMobileNext']}';
    final nextDesktop = '${out['probeDesktopNext']}';
    _expect(
      currentMobile ==
          (round == 0 ? _defaultMobile : _poolAt(kMobilePool, round)),
      '第 $round 轮当前移动端 UA 不符：$currentMobile',
    );
    _expect(
      currentDesktop ==
          (round == 0 ? _defaultDesktop : _poolAt(kDesktopPool, round)),
      '第 $round 轮当前桌面端 UA 不符：$currentDesktop',
    );
    _expect(
      nextMobile == _poolAt(kMobilePool, round + 1),
      '第 $round 轮推进后的移动端 UA 不符：$nextMobile',
    );
    _expect(
      nextDesktop == _poolAt(kDesktopPool, round + 1),
      '第 $round 轮推进后的桌面端 UA 不符：$nextDesktop',
    );
    if (round < period) {
      _expect(
        pairs.add('$nextMobile|$nextDesktop'),
        '第 $round 轮组合重复：$nextMobile|$nextDesktop',
      );
    } else {
      _expect(
        first?['probeMobileNext'] == out['probeMobileNext'] &&
            first?['probeDesktopNext'] == out['probeDesktopNext'],
        '$period 轮后应回到同一组合',
      );
    }
    first ??= out;
  }
  _expect(pairs.length == period, '应有 $period 组不同组合，实际 ${pairs.length}');
  print('OK A-42/4 连跑 $period 轮：每组组合唯一，第 ${period + 1} 轮回到首组');

  // 10. 异常索引与 CRLF 边界
  await broker.storageWrite(_pluginId, _mobileIndexKey, '99');
  final recovered = await _runFlow(broker, probe, 'probe');
  _expect(
    kMobilePool.contains('${recovered['probeMobileNext']}'),
    '异常索引回落后仍须是池内 UA，实际 ${recovered['probeMobileNext']}',
  );
  _expect(
    await broker.storageRead(_pluginId, _mobileIndexKey) == '0',
    '异常索引应回落到 0',
  );
  await broker.storageWrite(_pluginId, _desktopIndexKey, '桌面端异常');
  final recoveredDesktop = await _runFlow(broker, probe, 'probe');
  _expect(
    kDesktopPool.contains('${recoveredDesktop['probeDesktopNext']}'),
    '桌面端异常索引回落后仍须是池内 UA，实际 ${recoveredDesktop['probeDesktopNext']}',
  );
  _expect(
    await broker.storageRead(_pluginId, _desktopIndexKey) == '0',
    '桌面端异常索引应回落到 0',
  );
  print('OK A-42/5 异常索引回落到池内值，不把任意字符串带进请求头');

  final injectStorage = MemoryPluginStorage();
  final injectBroker = _broker(injectStorage);
  await injectBroker.storageWrite(_pluginId, _mobileKey, 'evil\r\nX-Inject: 1');
  final injectProbe = _probeDocument([
    _deepCopy(mobileRead),
    {
      'id': 'probeRequest',
      'op': 'request',
      'method': 'GET',
      'url': 'https://cas.swust.edu.cn/authserver/login',
      'headers': {'User-Agent': _mobileTemplate},
      'responseType': 'html',
      'saveAs': 'probeBody',
    },
    {
      'id': 'probeEmit',
      'op': 'emit',
      'input': 'probeBody',
      'saveAs': 'probeOut',
    },
  ]);
  Object? failure;
  try {
    await _runFlow(injectBroker, injectProbe, 'probe');
  } catch (error) {
    failure = error;
  }
  _expect(failure is PluginFailure, '含 CRLF 的 UA 应被宿主拒绝，实际 $failure');
  _expect(
    (failure as PluginFailure).code == 'FLOW_TEMPLATE_INVALID',
    '含 CRLF 的 UA 失败码应为 FLOW_TEMPLATE_INVALID，实际 ${failure.code}',
  );
  print('OK A-40/6 UA 模板沿用宿主 CRLF 拒绝，注入值不会写进请求头');

  // 11. 读到的 UA 真的进了请求头：request 与 fetch_urls 两种载体
  final mobileStorage = MemoryPluginStorage();
  final mobileTransport = _RecordingTransport();
  final mobileBroker = _recordingBroker(mobileStorage, mobileTransport);
  final requestProbe = _probeDocument([
    _deepCopy(mobileRead),
    {
      'id': 'probeRequest',
      'op': 'request',
      'method': 'GET',
      'url': 'https://cas.swust.edu.cn/authserver/login',
      'headers': {'User-Agent': _mobileTemplate},
      'responseType': 'html',
      'saveAs': 'probeBody',
    },
    {
      'id': 'probeEmitBody',
      'op': 'emit',
      'input': 'probeBody',
      'saveAs': 'probeOut',
    },
  ]);
  await _runFlow(mobileBroker, requestProbe, 'probe');
  _expect(
    mobileTransport.requests.single.headers['User-Agent'] == _defaultMobile,
    '未登录时的移动端 UA 应等于 0.1.62 字面量，实际 '
    '${mobileTransport.requests.single.headers['User-Agent']}',
  );
  _expect(mobileTransport.requests.single.headers.length == 1, '不应额外附加请求头');
  await mobileBroker.storageWrite(_pluginId, _mobileKey, kMobilePool[7]);
  await _runFlow(mobileBroker, requestProbe, 'probe');
  _expect(
    mobileTransport.requests.last.headers['User-Agent'] == kMobilePool[7],
    '落盘后的移动端 UA 应原样进入请求头，实际 '
    '${mobileTransport.requests.last.headers['User-Agent']}',
  );

  final desktopStorage = MemoryPluginStorage();
  await desktopStorage.write(_pluginId, _desktopKey, kDesktopPool[4]);
  final desktopTransport = _RecordingTransport();
  final desktopBroker = _recordingBroker(desktopStorage, desktopTransport);
  final fetchProbe = _probeDocument([
    _deepCopy(desktopRead),
    {
      'id': 'probeSetUrls',
      'op': 'set',
      'value': ['https://jwxt.swust.edu.cn/xtgl/index_initMenu.html'],
      'saveAs': 'probeUrls',
    },
    {
      'id': 'probeFetch',
      'op': 'fetch_urls',
      'input': 'probeUrls',
      'headers': {'User-Agent': _desktopTemplate},
      'responseType': 'html',
      'max': 1,
      'saveAs': 'probePages',
    },
    {
      'id': 'probeEmitPages',
      'op': 'emit',
      'input': 'probePages',
      'saveAs': 'probePages',
    },
  ]);
  await _runFlow(desktopBroker, fetchProbe, 'probe');
  _expect(
    desktopTransport.requests.single.headers['User-Agent'] == kDesktopPool[4],
    'fetch_urls 的桌面端 UA 应取状态值，实际 '
    '${desktopTransport.requests.single.headers['User-Agent']}',
  );
  print('OK A-41/1 request 与 fetch_urls 两种载体都按状态值发送 UA');

  // 12. 真实流程回归：sendSmsCode 插桩后仍按原语义跑通，UA 取自状态
  final smsStorage = MemoryPluginStorage();
  final smsTransport = _RecordingTransport(body: '{"success": true}');
  final smsBroker = _recordingBroker(smsStorage, smsTransport);
  final smsVars = <String, Object?>{'phone': '13800000000'};
  final smsFirst = await _runFlow(
    smsBroker,
    flows,
    'sendSmsCode',
    vars: smsVars,
  );
  _expect('${smsFirst['smsInfo']}'.isNotEmpty, 'sendSmsCode 应正常完成并回填提示');
  final smsRequest = smsTransport.requests.single;
  _expect(
    smsRequest.headers['User-Agent'] == _defaultMobile,
    '未登录时 sendSmsCode 的 CAS UA 应等于 0.1.62 字面量',
  );
  _expect(
    smsRequest.headers['Origin'] == 'https://cas.swust.edu.cn' &&
        smsRequest.headers['Referer'] != null,
    'Origin/Referer 应保持原样',
  );
  await smsBroker.storageWrite(_pluginId, _mobileKey, kMobilePool[3]);
  await _runFlow(smsBroker, flows, 'sendSmsCode', vars: smsVars);
  _expect(
    smsTransport.requests.last.headers['User-Agent'] == kMobilePool[3],
    '登录后的 sendSmsCode CAS UA 应取状态值，实际 '
    '${smsTransport.requests.last.headers['User-Agent']}',
  );
  print('OK A-40/7 真实 sendSmsCode 流程跑通，CAS UA 随状态切换且其它头不变');

  print('ALL PASS 0.1.63 请求 UA 池与轮换切片（合成数据，0 网络，0 设备）');
}

String? _kindOf(String flowId, String stepId) {
  for (final slot in kUaSlots) {
    if (slot.$1 == flowId && slot.$2 == stepId) return slot.$3;
  }
  return null;
}

String _poolAt(List<String> pool, int round) => pool[round % pool.length];
