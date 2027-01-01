// 0.1.65 登录服务端错误文案切片独立验证（矩阵 A-38）。
//
// 覆盖：
// 1. 视图零改动：views.json 与 0.1.64 基线逐字节一致；
// 2. 流程差异只有 loginWithSms：其余流程与基线逐字段等价；loginWithSms
//    去掉 w65* 八步并把断言文案还原后，与基线逐字段等价；
// 3. 选择器优先序：主选择器 #msg 命中时压过 DOM 中更靠前的 .alert-danger；
//    主选择器未命中时取备用选择器；9 个选择器顺序固定；
// 4. 安全回退：空响应、纯空白、选择器不匹配、纯文本、坏 HTML/JSON 文本都
//    回退到同一个明确通用错误；
// 5. HTTP 错误传递：提交登录返回 500 时仍抛 FLOW_HTTP_STATUS，消息含状态码，
//    不被映射成通用错误；
// 6. 补丁幂等：对 0.1.64 的临时副本运行真实 Python patch，一次生成与
//    0.1.65 相同字节，第二次运行与 --check 都不再改动；
// 7. manifest 只换版本口径，hostRange/权限/contributes 与基线一致；
// 8. 只用合成 HTML 与正式 DeclarativeFlow 执行器；0 网络、0 设备、不读
//    output/captures、不写正式版本目录。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_65_auth_error.dart \
//     <0.1.65-dir> <0.1.64-baseline-dir>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _flowId = 'loginWithSms';
const String _submitStep = 'submitLogin';
const String _rejectStep = 'rejectLoginForm';
const String _primaryStep = 'w65ErrorRowsPrimary';
const String _lastStep = 'w65ErrorRowsLast';
const String _mergeStep = 'w65ErrorRowsAll';
const String _hitStep = 'w65ErrorHits';
const String _genericStep = 'w65GenericRows';
const String _rowsStep = 'w65ErrorRows';
const String _jsonStep = 'w65ErrorJson';
const String _safeStep = 'w65ErrorSafe';
const String _errorVar = 'smsErrorValue';
const String _genericError = '登录未通过，请检查手机号与动态码';
const List<String> _selectorsPrimary = <String>[
  '#msg',
  '.alert-danger',
  '.error',
  '#errorDiv',
  '.authError',
  '#errormsg',
  '#mobileError',
  '.auth_error',
];
const String _selectorLast = '.error-msg';
const List<String> _insertedIds = <String>[
  _primaryStep,
  _lastStep,
  _mergeStep,
  _hitStep,
  _genericStep,
  _rowsStep,
  _jsonStep,
  _safeStep,
];

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('本验证的探针流程不应发起网络请求：${request.url}');
  }
}

class _LoginTransport implements NetworkTransport {
  _LoginTransport({required this.submitStatus});

  final int submitStatus;
  int gets = 0;
  int posts = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    if (request.method == 'GET') {
      gets++;
      return TransportResponse(
        status: 200,
        body:
            '<html><body>'
            '<form><input name="execution" value="exec-65">'
            '<input name="dynamicCode"></form>'
            '</body></html>',
        finalUri: request.url,
      );
    }
    posts++;
    return TransportResponse(
      status: submitStatus,
      body: '<html><body><div id="msg">服务端错误</div></body></html>',
      finalUri: request.url,
    );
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

Map<String, dynamic> _expectedPrimaryStep() => <String, dynamic>{
  'id': _primaryStep,
  'op': 'parse_html_records',
  'input': 'loginResult',
  'itemSelector': <String>['body'],
  'allowEmpty': true,
  'saveAs': 'w65LoginErrorRowsPrimary',
  'fields': <String, dynamic>{
    'errorText': <String, dynamic>{
      'selectors': _selectorsPrimary,
      'textFallback': true,
      'optional': true,
    },
  },
};

Map<String, dynamic> _expectedLastStep() => <String, dynamic>{
  'id': _lastStep,
  'op': 'parse_html_records',
  'input': 'loginResult',
  'itemSelector': <String>['body'],
  'allowEmpty': true,
  'saveAs': 'w65LoginErrorRowsLast',
  'fields': <String, dynamic>{
    'errorText': <String, dynamic>{
      'selectors': <String>[_selectorLast],
      'textFallback': true,
      'optional': true,
    },
  },
};

Map<String, dynamic> _expectedMergeStep() => <String, dynamic>{
  'id': _mergeStep,
  'op': 'append_list',
  'inputs': <String>['w65LoginErrorRowsPrimary', 'w65LoginErrorRowsLast'],
  'saveAs': 'w65LoginErrorRowsAll',
};

Map<String, dynamic> _expectedHitStep() => <String, dynamic>{
  'id': _hitStep,
  'op': 'filter_list',
  'input': 'w65LoginErrorRowsAll',
  'field': 'errorText',
  'notEmpty': true,
  'saveAs': 'w65LoginErrorHits',
};

Map<String, dynamic> _expectedGenericStep() => <String, dynamic>{
  'id': _genericStep,
  'op': 'set',
  'value': <Map<String, String>>[
    <String, String>{'errorText': _genericError},
  ],
  'saveAs': 'w65LoginGenericRows',
};

Map<String, dynamic> _expectedRowsStep() => <String, dynamic>{
  'id': _rowsStep,
  'op': 'append_list',
  'inputs': <String>['w65LoginErrorHits', 'w65LoginGenericRows'],
  'saveAs': 'w65LoginErrorRows',
};

Map<String, dynamic> _expectedJsonStep() => <String, dynamic>{
  'id': _jsonStep,
  'op': 'extract',
  'input': 'w65LoginErrorRows',
  'format': 'json',
  'path': '0.errorText',
  'saveAs': 'w65LoginErrorText',
};

Map<String, dynamic> _expectedSafeStep() => <String, dynamic>{
  'id': _safeStep,
  'op': 'fallback_value',
  'input': 'w65LoginErrorText',
  'fallback': _genericError,
  'saveAs': _errorVar,
};

List<Map<String, dynamic>> _probeSteps(Map<String, dynamic> flow) {
  final steps = (flow['steps'] as List).cast<Map<String, dynamic>>();
  final selected = steps
      .where((step) => _insertedIds.contains(step['id']))
      .map((step) => (_copy(step) as Map).cast<String, dynamic>())
      .toList();
  selected.add(<String, dynamic>{
    'id': 'probeEmit',
    'op': 'emit',
    'input': _errorVar,
    'saveAs': _errorVar,
  });
  return selected;
}

Map<String, dynamic> _probeDocument(Map<String, dynamic> flow) =>
    <String, dynamic>{
      'schemaVersion': 2,
      'flows': <String, dynamic>{
        'probe': <String, dynamic>{'id': 'probe', 'steps': _probeSteps(flow)},
      },
    };

Future<Map<String, Object>> _runProbe(
  Map<String, dynamic> document,
  String html,
) async {
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: const <String, PluginGrant>{},
  );
  final flow = DeclarativeFlow.fromDocument(document, 'probe');
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: <String, Object?>{'loginResult': html},
  );
  return result.outputs;
}

Future<void> _expectProbe(
  Map<String, dynamic> document,
  String name,
  String html,
  String expected,
) async {
  final out = await _runProbe(document, html);
  _expect(
    out[_errorVar] == expected,
    '$name：期望「$expected」，实际「${out[_errorVar]}」',
  );
}

Future<void> _expectHttpStatus(Map<String, dynamic> flows) async {
  final transport = _LoginTransport(submitStatus: 500);
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: <String, PluginGrant>{
      _pluginId: PluginGrant.fromApprovedPermissions(const <PermissionRequest>[
        PermissionRequest(capability: PluginCapability.storagePlugin),
        PermissionRequest(
          capability: PluginCapability.networkRequest,
          origins: <String>[
            'https://cas.swust.edu.cn',
            'https://jwxt.swust.edu.cn',
          ],
        ),
      ]),
    },
  );
  final flow = DeclarativeFlow.fromDocument(flows, _flowId);
  Object? failure;
  try {
    await flow.run(
      broker: broker,
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: <String, Object?>{'phone': '13800138000', 'code': '123456'},
    );
  } catch (error) {
    failure = error;
  }
  _expect(failure is PluginFailure, 'HTTP 500 应以 PluginFailure 结束');
  final pluginFailure = failure! as PluginFailure;
  _expect(
    pluginFailure.code == 'FLOW_HTTP_STATUS',
    'HTTP 500 错误码应为 FLOW_HTTP_STATUS，实际 '
    '${pluginFailure.code}：${pluginFailure.message}',
  );
  _expect(
    pluginFailure.message.contains('500'),
    'HTTP 500 消息应保留状态码，实际「${pluginFailure.message}」',
  );
  _expect(transport.gets == 1, '登录页 GET 应恰好 1 次，实际 ${transport.gets}');
  _expect(transport.posts == 1, '提交登录 POST 应恰好 1 次，实际 ${transport.posts}');
}

void _expectStructure(
  Map<String, dynamic> patchedFlows,
  Map<String, dynamic> baselineFlows,
) {
  final patched = (patchedFlows['flows'] as Map).cast<String, dynamic>();
  final baseline = (baselineFlows['flows'] as Map).cast<String, dynamic>();
  for (final name in baseline.keys) {
    if (name == _flowId) continue;
    _expect(_same(patched[name], baseline[name]), '流程 $name 不应被 A-38 切片修改');
  }
  _expect(
    patched.length == baseline.length,
    '流程数量不应变化：${baseline.length} -> ${patched.length}',
  );

  final flow = (patched[_flowId] as Map).cast<String, dynamic>();
  final steps = (flow['steps'] as List).cast<Map<String, dynamic>>();
  final ids = steps.map((step) => step['id']).toList();
  final submitIndex = ids.indexOf(_submitStep);
  final rejectIndex = ids.indexOf(_rejectStep);
  _expect(submitIndex >= 0, '缺少 $_submitStep');
  _expect(rejectIndex == submitIndex + 9, 'A-38 八步应紧跟 $_submitStep');
  _expect(
    _same(steps[submitIndex + 1], _expectedPrimaryStep()),
    '$_primaryStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 2], _expectedLastStep()),
    '$_lastStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 3], _expectedMergeStep()),
    '$_mergeStep 结构不符',
  );
  _expect(_same(steps[submitIndex + 4], _expectedHitStep()), '$_hitStep 结构不符');
  _expect(
    _same(steps[submitIndex + 5], _expectedGenericStep()),
    '$_genericStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 6], _expectedRowsStep()),
    '$_rowsStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 7], _expectedJsonStep()),
    '$_jsonStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 8], _expectedSafeStep()),
    '$_safeStep 结构不符',
  );
  _expect(
    _same(steps[submitIndex + 8]['saveAs'], _errorVar),
    '错误变量应保存为 $_errorVar',
  );
  final primarySelectors =
      (steps[submitIndex + 1]['fields']['errorText']['selectors'] as List)
          .cast<String>();
  _expect(_same(primarySelectors, _selectorsPrimary), '主选择器顺序不符');
  final lastSelectors =
      (steps[submitIndex + 2]['fields']['errorText']['selectors'] as List)
          .cast<String>();
  _expect(_same(lastSelectors, <String>[_selectorLast]), '末尾选择器不符');

  final reject = steps[rejectIndex];
  _expect(reject['op'] == 'assert', '$_rejectStep 应为 assert');
  _expect(reject['input'] == 'loginResult', '$_rejectStep 输入应为 loginResult');
  _expect(
    reject['notContains'] == 'dynamicCode',
    '$_rejectStep 应继续判断 dynamicCode',
  );
  _expect(reject['message'] == _genericError, '$_rejectStep 文案应为明确通用错误');

  final baselineFlow = (baseline[_flowId] as Map).cast<String, dynamic>();
  final stripped = (_copy(flow) as Map).cast<String, dynamic>();
  final strippedSteps = (stripped['steps'] as List)
      .cast<Map<String, dynamic>>();
  strippedSteps.removeWhere((step) => _insertedIds.contains(step['id']));
  for (final step in strippedSteps) {
    if (step['id'] == _rejectStep) {
      step['message'] = (baselineFlow['steps'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((item) => item['id'] == _rejectStep)['message'];
    }
  }
  _expect(_same(stripped, baselineFlow), 'loginWithSms 除 A-38 八步和断言文案外不应有其他变化');
}

void _expectManifest(
  Map<String, dynamic> patched,
  Map<String, dynamic> baseline,
) {
  _expect(patched['version'] == '0.1.65', 'manifest.version 应为 0.1.65');
  for (final key in <String>[
    'id',
    'name',
    'hostRange',
    'permissions',
    'contributes',
    'entry',
  ]) {
    if (!baseline.containsKey(key)) continue;
    _expect(_same(patched[key], baseline[key]), 'manifest.$key 应继承基线');
  }
}

void _expectIdempotentPatch(Directory patchedDir, Directory baselineDir) {
  final script = File.fromUri(Platform.script).parent;
  final patch = File(
    '${script.path}${Platform.pathSeparator}patch_v2_0_1_65_auth_error.py',
  );
  _expect(patch.existsSync(), '找不到 Python 补丁：${patch.path}');

  final temp = Directory.systemTemp.createTempSync('gridnova-v65-verify-');
  try {
    final target = Directory('${temp.path}${Platform.pathSeparator}plugin')
      ..createSync(recursive: true);
    final baselineFlows = File(
      '${baselineDir.path}${Platform.pathSeparator}flows.json',
    );
    File(
      '${target.path}${Platform.pathSeparator}flows.json',
    ).writeAsBytesSync(baselineFlows.readAsBytesSync());

    ProcessResult runPatch(List<String> extra) => Process.runSync(
      'python',
      <String>[patch.path, '--target', target.path, ...extra],
      runInShell: true,
    );

    final first = runPatch(const <String>[]);
    _expect(
      first.exitCode == 0,
      '首次 patch 失败：${first.stdout}\n${first.stderr}',
    );
    final generated = File(
      '${target.path}${Platform.pathSeparator}flows.json',
    ).readAsBytesSync();
    final expected = File(
      '${patchedDir.path}${Platform.pathSeparator}flows.json',
    ).readAsBytesSync();
    _expect(
      _same(base64Encode(generated), base64Encode(expected)),
      'patch 从 0.1.64 生成的 flows.json 与 0.1.65 不一致',
    );

    final second = runPatch(const <String>[]);
    _expect(
      second.exitCode == 0,
      '第二次 patch 失败：${second.stdout}\n${second.stderr}',
    );
    final secondBytes = File(
      '${target.path}${Platform.pathSeparator}flows.json',
    ).readAsBytesSync();
    _expect(
      _same(base64Encode(generated), base64Encode(secondBytes)),
      '第二次 patch 不应改变字节',
    );
    final check = runPatch(const <String>['--check']);
    _expect(
      check.exitCode == 0,
      'patch --check 失败：${check.stdout}\n${check.stderr}',
    );
  } finally {
    temp.deleteSync(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  _expect(
    args.length == 2,
    '用法：verify_v2_0_1_65_auth_error.dart <0.1.65-dir> <0.1.64-dir>',
  );
  final patchedDir = Directory(args[0]);
  final baselineDir = Directory(args[1]);

  final patchedFlows = _readJson(patchedDir, 'flows.json');
  final baselineFlows = _readJson(baselineDir, 'flows.json');
  final patchedManifest = _readJson(patchedDir, 'manifest.json');
  final baselineManifest = _readJson(baselineDir, 'manifest.json');
  final patchedViews = File(
    '${patchedDir.path}${Platform.pathSeparator}views.json',
  ).readAsBytesSync();
  final baselineViews = File(
    '${baselineDir.path}${Platform.pathSeparator}views.json',
  ).readAsBytesSync();

  _expect(
    _same(base64Encode(patchedViews), base64Encode(baselineViews)),
    'views.json 应与 0.1.64 逐字节一致',
  );
  _expectStructure(patchedFlows, baselineFlows);
  _expectManifest(patchedManifest, baselineManifest);

  final flow = ((patchedFlows['flows'] as Map)[_flowId] as Map)
      .cast<String, dynamic>();
  final probe = _probeDocument(flow);
  await _expectProbe(
    probe,
    '主选择器优先',
    '<div class="alert-danger">备用错误</div><div id="msg">动态码已失效</div>',
    '动态码已失效',
  );
  await _expectProbe(
    probe,
    '备用选择器命中',
    '<div class="alert-danger">手机号不存在</div>',
    '手机号不存在',
  );
  await _expectProbe(
    probe,
    '末尾备用选择器命中',
    '<div class="error-msg">验证码已失效</div>',
    '验证码已失效',
  );
  await _expectProbe(probe, '空响应', '', _genericError);
  await _expectProbe(probe, '纯空白响应', '   \n\t ', _genericError);
  await _expectProbe(
    probe,
    '选择器不匹配',
    '<div id="other">动态码错误</div>',
    _genericError,
  );
  await _expectProbe(probe, '纯文本响应', '动态码错误', _genericError);
  await _expectProbe(probe, '坏 HTML', '<div', _genericError);
  await _expectProbe(probe, 'JSON 文本', '{"error":"bad"}', _genericError);

  await _expectHttpStatus(patchedFlows);
  _expectIdempotentPatch(patchedDir, baselineDir);

  stdout.writeln('ok: A-38 登录错误映射、HTTP 传递、流程边界与补丁幂等均通过');
}
