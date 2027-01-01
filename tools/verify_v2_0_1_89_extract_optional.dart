// 0.1.89 backend S-02 站点探测 JSON 提取缺失回退离线验证（协议 1.24.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_89_extract_optional.dart
//
// 只读插件源码 JSON，用合成登录页、脚本化假传输与合成探测结果回归
// `detectJwglxtSite`：0 校园网请求、0 设备、0 正式签名、0 catalog 改动。
// `.88` 与 `.89` 用同一条合成输入对拍，证明改动只影响「结果对象缺字段」的不变量，
// 不改变任何已可达探测结局。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.89';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.88';
const String _flowId = 'detectJwglxtSite';
const String _probeUrl = 'https://jwxt.swust.edu.cn/xtgl/login_slogin.html';
const String _casUrl =
    'https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin';
const String _hostRange = '>=1.24.0 <2.0.0';

/// `.89` 相对 `.88` 允许变化的四个可选提取与缺省值；`s02ProbeUrl` 不在其中。
const Map<String, Object?> _optionalDefaults = {
  's02ProbeStatus': 0,
  's02ProbeOk': false,
  's02ProbeFinalUrl': '',
  's02ProbeBody': '',
};

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Map<String, dynamic> _flowDocument(String dir) => _readJson('$dir/flows.json');

class _FakeTransport implements NetworkTransport {
  _FakeTransport(this.responder);

  final Future<TransportResponse> Function(Uri url) responder;
  final List<TransportRequest> requests = <TransportRequest>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    return responder(request.url);
  }
}

String _v5LoginPage() => '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <title>统一身份认证登录</title>
  <link rel="stylesheet" href="/jwglxt/static/style/zftal-ui_v5/login.css" />
</head>
<body class="zftal-ui">
  <form id="loginForm" action="/xtgl/login_slogin.html" method="post">
    <input type="hidden" id="csrftoken" name="csrftoken" value="synthetic-token" />
    <input type="text" id="yhm" name="yhm" />
    <input type="password" id="mm" name="mm" />
  </form>
  <!-- 正方 ZFSOFT jwglxt v5 -->
</body>
</html>
''';

String _legacyLoginPage() => '''
<!DOCTYPE html>
<html>
<head><title>jwglxt 登录</title></head>
<body>
  <form action="/xtgl/login_slogin.html" method="post">
    <input type="text" name="yhm" />
    <input type="password" name="mm" />
  </form>
</body>
</html>
''';

String _casLoginPage() => '''
<!DOCTYPE html>
<html>
<head><title>统一身份认证平台</title></head>
<body>
  <form id="fm1" action="/authserver/login" method="post">
    <input type="text" name="username" />
    <input type="password" name="password" />
  </form>
</body>
</html>
''';

Future<Map<String, Object?>> _runFlowDocument(
  Map<String, dynamic> flowsDocument,
  String manifestDir, {
  NetworkTransport? transport,
}) async {
  final manifest = ExternalPluginManifest.parse(
    _readJson('$manifestDir/manifest.json'),
  );
  final flow = DeclarativeFlow.fromDocument(flowsDocument, _flowId);
  final result = await flow.run(
    broker: HostBroker(
      transport:
          transport ?? _FakeTransport((url) async => throw StateError('无网络')),
      storage: MemoryPluginStorage(),
      grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
    ),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
  );
  return result.outputs;
}

Future<Map<String, Object?>> _runDetect(
  String dir,
  NetworkTransport transport,
) => _runFlowDocument(_flowDocument(dir), dir, transport: transport);

/// 把 `fetch_urls` 探测步骤替换成合成结果，直接驱动后续提取，模拟宿主返回的
/// 「结果对象缺字段」形状。其余步骤（含 `storage_read` 桌面 UA）保持原样。
Map<String, dynamic> _withSyntheticPages(
  String dir,
  List<Map<String, Object?>> pages,
) {
  final document =
      jsonDecode(jsonEncode(_flowDocument(dir))) as Map<String, dynamic>;
  final steps = ((document['flows'] as Map)[_flowId] as Map)['steps'] as List;
  final index = steps.indexWhere(
    (step) => (step as Map)['id'] == 's02ProbePages',
  );
  expect(index, isNonNegative, reason: '必须找到 s02ProbePages 步骤');
  expect((steps[index] as Map)['op'], 'fetch_urls');
  steps[index] = {
    'id': 's02ProbePages',
    'op': 'set',
    'value': pages,
    'saveAs': 'jwglxtSiteProbePages',
  };
  return document;
}

Future<Object?> _failureCode(
  Future<Map<String, Object?>> Function() run,
) async {
  try {
    await run();
  } on PluginFailure catch (failure) {
    return failure.code;
  }
  return null;
}

void main() {
  test('V89/1 manifest、hostRange 门禁与当前宿主兼容', () async {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['id'], _pluginId);
    expect(manifest['version'], '0.1.89');
    expect(manifest['hostRange'], _hostRange);
    expect(manifest['description'].toString().length, lessThanOrEqualTo(200));

    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(lessThanOrEqualTo(20)));
    expect(features.every((item) => item.length <= 80), isTrue);
    expect(features.last, contains('extract.optional'));

    final host = SemVer.parse(kHostProtocolVersion);
    final range = SemVerRange.parse(_hostRange);
    expect(
      host >= SemVer(1, 24, 0),
      isTrue,
      reason: '.89 的 hostRange 下界是 1.24.0',
    );
    expect(
      range.allows(SemVer.parse('1.24.0')),
      isTrue,
      reason: '.89 必须保留 1.24.0 宿主可用性',
    );
    expect(
      range.allows(host),
      isTrue,
      reason: '链头 hostRange 必须允许当前宿主协议 $kHostProtocolVersion',
    );
    expect(
      range.allows(SemVer.parse('1.23.0')),
      isFalse,
      reason: '1.23.0 宿主会在解析期拒绝 json extract.optional，必须挡在安装前',
    );

    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.89');
    expect(
      () => package.toExternalPlugin(hostVersion: '1.23.0'),
      throwsA(isA<PluginSdkException>()),
    );
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.89');
    expect(plugin.manifest.id, _pluginId);
  });

  test('V89/2 差异面只有四处可选提取，views 与其余 38 个 flow 逐字节等价', () {
    final flows = (_flowDocument(_targetDir)['flows'] as Map)
        .cast<String, dynamic>();
    final baseFlows = (_flowDocument(_baseDir)['flows'] as Map)
        .cast<String, dynamic>();

    expect(flows.keys.toSet(), baseFlows.keys.toSet());
    final changed = flows.keys
        .where((key) => jsonEncode(flows[key]) != jsonEncode(baseFlows[key]))
        .toList();
    expect(changed, [
      _flowId,
    ], reason: '除 detectJwglxtSite 外的 38 个 flow 必须与 .88 逐字节等价');

    expect(
      File('$_targetDir/views.json').readAsBytesSync(),
      File('$_baseDir/views.json').readAsBytesSync(),
      reason: 'S-02 属 backend 切片，不改任何视图',
    );

    final steps = ((flows[_flowId] as Map)['steps'] as List).cast<Map>();
    final baseSteps = ((baseFlows[_flowId] as Map)['steps'] as List)
        .cast<Map>();
    expect(steps, hasLength(26));
    expect(
      steps.map((step) => step['id']),
      baseSteps.map((step) => step['id']),
    );

    final changedIds = <String>[];
    for (var index = 0; index < steps.length; index++) {
      if (jsonEncode(steps[index]) != jsonEncode(baseSteps[index])) {
        changedIds.add(steps[index]['id'] as String);
      }
    }
    expect(changedIds, _optionalDefaults.keys.toList());

    for (final step in steps) {
      final id = step['id'] as String;
      if (!_optionalDefaults.containsKey(id)) continue;
      expect(step['op'], 'extract');
      expect(step['format'], 'json');
      expect(step['optional'], isTrue, reason: '$id 必须声明 optional: true');
      expect(step['default'], _optionalDefaults[id], reason: '$id 缺省值不符');
    }

    final probeUrlStep = steps.firstWhere(
      (step) => step['id'] == 's02ProbeUrl',
    );
    final baseProbeUrlStep = baseSteps.firstWhere(
      (step) => step['id'] == 's02ProbeUrl',
    );
    expect(
      jsonEncode(probeUrlStep),
      jsonEncode(baseProbeUrlStep),
      reason: 's02ProbeUrl 回显流程自声明目标，保持硬失败，不参与可选回退',
    );
  });

  test('V89/3 已可达探测结局与 .88 完全一致', () async {
    final scenarios = <String, _FakeTransport Function()>{
      'jwglxt v5 登录页': () => _FakeTransport(
        (url) async =>
            TransportResponse(status: 200, body: _v5LoginPage(), finalUri: url),
      ),
      '老版 jwglxt 登录页': () => _FakeTransport(
        (url) async => TransportResponse(
          status: 200,
          body: _legacyLoginPage(),
          finalUri: url,
        ),
      ),
      'CAS 落地页': () => _FakeTransport(
        (url) async => TransportResponse(
          status: 200,
          body: _casLoginPage(),
          finalUri: Uri.parse(_casUrl),
        ),
      ),
      '404': () => _FakeTransport(
        (url) async => TransportResponse(status: 404, body: '', finalUri: url),
      ),
      '传输异常': () =>
          _FakeTransport((url) async => throw const SocketException('合成离线')),
    };

    for (final entry in scenarios.entries) {
      final target = await _runDetect(_targetDir, entry.value());
      final base = await _runDetect(_baseDir, entry.value());
      expect(
        jsonEncode(target),
        jsonEncode(base),
        reason: '${entry.key}：.89 不得改变已可达结局',
      );
    }

    final v5 = await _runDetect(
      _targetDir,
      _FakeTransport(
        (url) async =>
            TransportResponse(status: 200, body: _v5LoginPage(), finalUri: url),
      ),
    );
    expect(v5['jwglxtSiteDetectState'], 'detected');
    expect(v5['jwglxtSiteVersion'], 'jwglxt v5');
    expect(v5['jwglxtSiteEvidence'], 'jwglxt|zftal-ui|login_slogin|ZFSOFT');
  });

  test('V89/4 合成缺字段探测结果：.88 中断，.89 回退为离线/未命中', () async {
    final shortEntry = <Map<String, Object?>>[
      {'url': _probeUrl, 'status': 200, 'ok': true},
    ];

    expect(
      await _failureCode(
        () => _runFlowDocument(
          _withSyntheticPages(_baseDir, shortEntry),
          _baseDir,
        ),
      ),
      'FLOW_EXTRACT_NOT_FOUND',
      reason: '.88 在缺 body 时以提取失败中断整段识别',
    );

    final target = await _runFlowDocument(
      _withSyntheticPages(_targetDir, shortEntry),
      _targetDir,
    );
    expect(target['jwglxtSiteProbeStatus'], 200);
    expect(target['jwglxtSiteProbeUrl'], _probeUrl);
    expect(target['jwglxtSiteProbeFinalUrl'], '');
    expect(target['jwglxtSiteMatched'], isFalse);
    expect(target['jwglxtSiteEvidenceCount'], 0);
    expect(target['jwglxtSiteEvidence'], '|||');
    expect(target['jwglxtSiteVersion'], 'jwglxt');
    expect(target['jwglxtSiteDetectState'], 'unmatched');

    final bareEntry = <Map<String, Object?>>[
      {'url': _probeUrl},
    ];
    expect(
      await _failureCode(
        () => _runFlowDocument(
          _withSyntheticPages(_baseDir, bareEntry),
          _baseDir,
        ),
      ),
      'FLOW_EXTRACT_NOT_FOUND',
    );
    final bare = await _runFlowDocument(
      _withSyntheticPages(_targetDir, bareEntry),
      _targetDir,
    );
    expect(bare['jwglxtSiteProbeStatus'], 0);
    expect(bare['jwglxtSiteProbeFinalUrl'], '');
    expect(bare['jwglxtSiteMatched'], isFalse);
    expect(bare['jwglxtSiteDetectState'], 'offline');

    expect(
      await _failureCode(
        () => _runFlowDocument(
          _withSyntheticPages(_targetDir, const []),
          _targetDir,
        ),
      ),
      'FLOW_EXTRACT_NOT_FOUND',
      reason: '结果行为空说明宿主未执行探测，s02ProbeUrl 保持硬失败',
    );
  });

  test('V89/5 builder 幂等复现与补丁重复应用守卫', () async {
    final check = await Process.run('python', [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_89.py',
      '--check',
    ]);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');
    expect(check.stdout.toString(), contains('可由 0.1.88 幂等复现'));

    final guard = await Process.run('python', [
      '-c',
      "import importlib.util,json,pathlib; "
          "p=pathlib.Path(r'${_targetDir.replaceAll('\\', '/')}'); "
          "s=importlib.util.spec_from_file_location('m', "
          "pathlib.Path('third_party/swust_plugins_repo/tools')"
          "/'patch_v2_0_1_89_flows.py'); "
          "m=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
          "doc=json.loads((p/'flows.json').read_text(encoding='utf-8'))\n"
          "try:\n"
          " m.apply(doc)\n"
          "except SystemExit:\n"
          " print('guarded')\n"
          "else:\n"
          " raise SystemExit('补丁在已应用文档上未报错')",
    ]);
    expect(guard.exitCode, 0, reason: '${guard.stdout}\n${guard.stderr}');
    expect(guard.stdout.toString(), contains('guarded'));
  });
}
