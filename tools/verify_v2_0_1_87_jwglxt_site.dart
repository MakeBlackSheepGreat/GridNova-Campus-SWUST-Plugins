// 0.1.87 backend S-02 jwglxt 站点识别离线验证（纯 Dart + FakeTransport）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_87_jwglxt_site.dart
//
// 只读插件源码 JSON，用合成 jwglxt 登录页 / CAS 落地页 / 传输异常回归
// `detectJwglxtSite`：0 校园网请求、0 设备、0 正式签名、0 catalog 改动。
// 基准为 v5.1.1 `JwglxtAdapter.detect`（`git show v5.1.1:lib/fetch/jwglxt.dart:58-82`）。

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
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.87';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.86';
const String _flowId = 'detectJwglxtSite';
const String _probeUrl = 'https://jwxt.swust.edu.cn/xtgl/login_slogin.html';
const String _casUrl =
    'https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

/// 记录请求并按合成站点应答；异常场景直接抛出，用于验证 `fetch_urls` 的降级分支。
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

Future<Map<String, Object?>> _runDetect(_FakeTransport transport) async {
  final manifest = ExternalPluginManifest.parse(
    _readJson('$_targetDir/manifest.json'),
  );
  final flow = DeclarativeFlow.fromDocument(
    _readJson('$_targetDir/flows.json'),
    _flowId,
  );
  final result = await flow.run(
    broker: HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
    ),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
  );
  return result.outputs;
}

void _expectSingleProbeRequest(_FakeTransport transport) {
  expect(transport.requests, hasLength(1), reason: '单次探测，不得重试或串行多请求');
  final request = transport.requests.single;
  expect(request.method, 'GET');
  expect(request.url.toString(), _probeUrl);
  expect(request.url.scheme, 'https');
  expect(request.url.host, 'jwxt.swust.edu.cn');
  expect(request.url.path, '/xtgl/login_slogin.html');
  expect(request.formBody, isNull);
  expect(request.jsonBody, isNull);
}

void main() {
  test('V87/1 manifest、SDK 门禁与 hostRange 允许当前宿主协议', () async {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['id'], _pluginId);
    expect(manifest['version'], '0.1.87');
    expect(manifest['hostRange'], '>=1.22.0 <2.0.0');
    expect(manifest['description'].toString().length, lessThanOrEqualTo(200));

    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(lessThanOrEqualTo(20)));
    expect(features.every((item) => item.length <= 80), isTrue);
    expect(features.last, contains('jwglxt 站点识别'));

    final range = SemVerRange.parse(manifest['hostRange'] as String);
    expect(
      range.allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
      reason: '链头 hostRange 必须允许当前宿主协议 $kHostProtocolVersion',
    );
    expect(
      range.allows(SemVer.parse('1.21.0')),
      isFalse,
      reason: '>=1.22.0 之前的宿主不得安装 .87',
    );

    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.version, '0.1.87');
    expect(
      () => package.toExternalPlugin(hostVersion: '1.21.0'),
      throwsA(isA<PluginSdkException>()),
    );
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.87');
    expect(plugin.manifest.id, _pluginId);
  });

  test('V87/2 差异面只有新增 flow，views 与 .86 逐字节一致，探测不含 request', () {
    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final baseFlows = (_readJson('$_baseDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();

    expect(flows.keys.where((key) => !baseFlows.containsKey(key)).toSet(), {
      _flowId,
    });
    final changed = flows.keys.where(
      (key) =>
          baseFlows.containsKey(key) &&
          jsonEncode(flows[key]) != jsonEncode(baseFlows[key]),
    );
    expect(changed, isEmpty, reason: '既有 38 个 flow 必须与 .86 逐字节等价');

    expect(
      File('$_targetDir/views.json').readAsBytesSync(),
      File('$_baseDir/views.json').readAsBytesSync(),
      reason: 'S-02 属 backend 切片，不改任何视图',
    );

    final steps = ((flows[_flowId] as Map)['steps'] as List).cast<Map>();
    expect(steps, hasLength(26));
    expect(steps.map((step) => step['op']).toSet(), isNot(contains('request')));
    expect(
      const JsonEncoder().convert(flows[_flowId]),
      isNot(contains('saveHeadersAs')),
      reason: '宿主 _allowedResponseHeaders 不含 server 头，声明层不得假装能读它',
    );
    expect(
      steps.any((step) => step['op'] == 'fetch_urls'),
      isTrue,
      reason: '探测必须走可降级的 fetch_urls',
    );
  });

  test('V87/3 含 zftal-ui 的登录页判 jwglxt v5 并输出四段证据', () async {
    final transport = _FakeTransport(
      (url) async =>
          TransportResponse(status: 200, body: _v5LoginPage(), finalUri: url),
    );
    final out = await _runDetect(transport);

    expect(out['jwglxtSiteMatched'], isTrue);
    expect(out['jwglxtSiteVersion'], 'jwglxt v5');
    expect(out['jwglxtSiteDetectState'], 'detected');
    expect(out['jwglxtSiteEvidence'], 'jwglxt|zftal-ui|login_slogin|ZFSOFT');
    expect(out['jwglxtSiteEvidenceCount'], 1);
    expect(out['jwglxtSiteProbeStatus'], 200);
    expect(out['jwglxtSiteProbeUrl'], _probeUrl);
    expect(out['jwglxtSiteProbeFinalUrl'], _probeUrl);
    _expectSingleProbeRequest(transport);
  });

  test('V87/4 无 zftal-ui 的老版登录页判 jwglxt，缺证据槽位留空', () async {
    final transport = _FakeTransport(
      (url) async => TransportResponse(
        status: 200,
        body: _legacyLoginPage(),
        finalUri: url,
      ),
    );
    final out = await _runDetect(transport);

    expect(out['jwglxtSiteMatched'], isTrue);
    expect(out['jwglxtSiteVersion'], 'jwglxt');
    expect(out['jwglxtSiteDetectState'], 'detected');
    expect(out['jwglxtSiteEvidence'], 'jwglxt||login_slogin|');
    _expectSingleProbeRequest(transport);
  });

  test('V87/5 落到 CAS 登录页判未命中，404 与传输异常降级为 offline', () async {
    final redirectTransport = _FakeTransport(
      (url) async => TransportResponse(
        status: 200,
        body: _casLoginPage(),
        finalUri: Uri.parse(_casUrl),
      ),
    );
    final unmatched = await _runDetect(redirectTransport);

    expect(unmatched['jwglxtSiteMatched'], isFalse);
    expect(unmatched['jwglxtSiteVersion'], 'jwglxt');
    expect(unmatched['jwglxtSiteDetectState'], 'unmatched');
    expect(unmatched['jwglxtSiteEvidence'], '|||');
    expect(unmatched['jwglxtSiteEvidenceCount'], 0);
    expect(unmatched['jwglxtSiteProbeStatus'], 200);
    expect(unmatched['jwglxtSiteProbeFinalUrl'], _casUrl);
    _expectSingleProbeRequest(redirectTransport);

    final offlineTransport = _FakeTransport(
      (url) async => throw const SocketException('合成离线：连不上 jwxt.swust.edu.cn'),
    );
    final offline = await _runDetect(offlineTransport);

    expect(offline['jwglxtSiteMatched'], isFalse);
    expect(offline['jwglxtSiteVersion'], 'jwglxt');
    expect(offline['jwglxtSiteDetectState'], 'offline');
    expect(offline['jwglxtSiteEvidence'], '|||');
    expect(offline['jwglxtSiteProbeStatus'], 0);
    expect(offline['jwglxtSiteProbeFinalUrl'], '');
    _expectSingleProbeRequest(offlineTransport);

    final notFoundTransport = _FakeTransport(
      (url) async => TransportResponse(status: 404, body: '', finalUri: url),
    );
    final notFound = await _runDetect(notFoundTransport);

    expect(notFound['jwglxtSiteMatched'], isFalse);
    expect(notFound['jwglxtSiteVersion'], 'jwglxt');
    expect(notFound['jwglxtSiteDetectState'], 'offline');
    expect(notFound['jwglxtSiteEvidence'], '|||');
    expect(notFound['jwglxtSiteProbeStatus'], 404);
    _expectSingleProbeRequest(notFoundTransport);
  });

  test('V87/6 builder 幂等复现与补丁重复应用守卫', () async {
    final check = await Process.run('python', [
      'third_party/swust_plugins_repo/tools/build_v2_0_1_87.py',
      '--check',
    ]);
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final guard = await Process.run('python', [
      '-c',
      "import importlib.util,json,pathlib; "
          "p=pathlib.Path(r'${_targetDir.replaceAll('\\', '/')}'); "
          "s=importlib.util.spec_from_file_location('m', "
          "pathlib.Path('third_party/swust_plugins_repo/tools')"
          "/'patch_v2_0_1_87_flows.py'); "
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
