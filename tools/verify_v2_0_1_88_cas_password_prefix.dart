// 0.1.88 CAS S-54 64 位随机前缀与密码兼容分支离线验证（协议 1.23.0）。
//
// 运行（主仓根目录）：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_88_cas_password_prefix.dart
//     third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.88
//
// 只读插件源码 JSON，全部使用合成 HTML、脚本化假传输、假会话桥和假验证码；
// 0 真实网络、0 真实账号/密码、0 设备、0 签名、0 catalog 改动。
// 带盐分支通过宿主 `cryptography` 的 AES-128-CBC 真实解密，验证明文恰为 64 位字母数字前缀+密码。

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _expectedVersion = '0.1.88';
const String _baseVersion = '0.1.87';
const String _hostRange = '>=1.23.0 <2.0.0';
const String _syntheticPassword = 'SynPass!987x';
const String _syntheticUsername = 'synthetic-user-001';
const String _syntheticSalt16 = 'Ab3dEf6hJk9mNp2q';

const String _landingHtml =
    '<!doctype html><html><body>jwxt home ok</body></html>';
const String _menuHtml =
    '<html><body><script>var gnmkmc = [{xsmc:"合成菜单"}];</script></body></html>';

String _loginPageHtml({String saltJs = ''}) =>
    '''
<!doctype html><html><head><script>$saltJs</script></head><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="lm" value="usernameLogin"/>
  <input type="hidden" name="execution" value="e1s1"/>
  <input id="username" name="username" type="text"/>
  <input id="password" name="password" type="password"/>
  <img id="captchaImg" src="/authserver/captcha?ts=1780000001"/>
</form>
</body></html>
''';

class _ScriptedTransport implements NetworkTransport {
  _ScriptedTransport({required this.loginPageBody});

  final String loginPageBody;
  final List<TransportRequest> requests = [];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/authserver/login' && request.method == 'GET') {
      return TransportResponse(
        status: 200,
        body: loginPageBody,
        finalUri: request.url,
        headers: const {'content-type': 'text/html; charset=utf-8'},
      );
    }
    if (path.startsWith('/authserver/captcha')) {
      return TransportResponse(
        status: 200,
        body:
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        finalUri: request.url,
        headers: const {'content-type': 'image/png'},
      );
    }
    if (path == '/authserver/login' && request.method == 'POST') {
      return TransportResponse(
        status: 200,
        body: _landingHtml,
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-synthetic88',
        ),
        headers: const {'content-type': 'text/html; charset=utf-8'},
      );
    }
    if (path.endsWith('cxJsxsMenuList.html')) {
      return TransportResponse(
        status: 200,
        body: _menuHtml,
        finalUri: request.url,
        headers: const {'content-type': 'text/html; charset=utf-8'},
      );
    }
    return TransportResponse(
      status: 404,
      body: 'unexpected ${request.method} $path',
      finalUri: request.url,
    );
  }
}

class _FakeSession implements HostSessionBridge {
  bool active = false;

  @override
  Map<String, Object?> fieldsFor(String pluginId) => {
    'authState': active ? 'signedIn' : 'signedOut',
    'authPhoneMasked': active ? 'syn****001' : '',
  };

  @override
  Future<Map<String, Object?>> activate(
    String pluginId,
    String identifier,
  ) async {
    active = true;
    return fieldsFor(pluginId);
  }

  @override
  Future<Map<String, Object?>> verify(String pluginId) async =>
      fieldsFor(pluginId);

  @override
  Future<Map<String, Object?>> logout(String pluginId) async {
    active = false;
    return fieldsFor(pluginId);
  }
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Future<Map<String, Object>> _runRecover(
  ExternalPlugin plugin, {
  required String saltJs,
}) async {
  final transport = _ScriptedTransport(
    loginPageBody: _loginPageHtml(saltJs: saltJs),
  );
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    session: _FakeSession(),
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  final outputs = await plugin.runFlow(
    'recoverSessionCaptcha',
    broker: broker,
    prompts: (_) async => {
      'username': _syntheticUsername,
      'password': _syntheticPassword,
    },
    captcha: (_) async => 'Ab12',
    maxRequests: 16,
  );
  final post = transport.requests.firstWhere(
    (r) => r.method == 'POST' && r.url.path == '/authserver/login',
  );
  final form = post.formBody ?? const <String, String>{};
  _expect(form['username'] == _syntheticUsername, 'username form passthrough');
  _expect(form['captcha'] == 'Ab12', 'captcha form passthrough');

  final outText = jsonEncode(outputs);
  final traceText = jsonEncode(broker.trace);
  _expect(!outText.contains(_syntheticPassword), 'outputs 不得泄露合成密码');
  _expect(!traceText.contains(_syntheticPassword), 'trace 不得泄露合成密码');
  final randSteps = broker.trace
      .where((t) => t['type'] == 'random_string')
      .toList();
  _expect(
    randSteps.length == 1,
    'random_string 恰执行 1 次，实际 ${randSteps.length}',
  );
  _expect(randSteps.single['length'] == 64, 'random_string 长度须为 64');
  _expect(
    !traceText.contains(form['password'] ?? '___') ||
        (form['password'] ?? '').isEmpty,
    'trace 不得包含最终密码字段值',
  );

  return <String, Object>{
    ...outputs,
    '_submittedPassword': form['password'] ?? '',
  };
}

Future<void> _verifySubmittedPassword({
  required ExternalPlugin plugin,
  required String saltJs,
  required bool expectAes,
}) async {
  final out = await _runRecover(plugin, saltJs: saltJs);
  final submitted = out['_submittedPassword']! as String;
  if (!expectAes) {
    _expect(
      submitted == _syntheticPassword,
      'SWUST 默认无盐路径必须逐字节提交原始密码，实际 $submitted',
    );
    stdout.writeln('OK plain branch: byte-identical password POST');
    return;
  }

  _expect(submitted != _syntheticPassword, '带盐分支不得直接提交明文');
  final algorithm = AesCbc.with128bits(macAlgorithm: MacAlgorithm.empty);
  Future<String> decryptOnce(String value) async {
    final clear = await algorithm.decrypt(
      SecretBox(
        base64Decode(value),
        nonce: utf8.encode(_syntheticSalt16),
        mac: Mac.empty,
      ),
      secretKey: SecretKey(utf8.encode(_syntheticSalt16)),
    );
    return utf8.decode(clear);
  }

  final plain = await decryptOnce(submitted);
  _expect(plain.endsWith(_syntheticPassword), '解密后后缀须等于原始密码');
  final prefix = plain.substring(0, plain.length - _syntheticPassword.length);
  _expect(prefix.length == 64, '前缀长度须精确为 64，实际 ${prefix.length}');
  _expect(RegExp(r'^[A-Za-z0-9]{64}$').hasMatch(prefix), '前缀须全部为 ASCII 字母数字');

  final second = await _runRecover(plugin, saltJs: saltJs);
  final plain2 = await decryptOnce(second['_submittedPassword']! as String);
  _expect(plain2.endsWith(_syntheticPassword), '第二次后缀仍为原密码');
  _expect(plain2 != plain, '两次运行生成的随机前缀应不同');
  stdout.writeln(
    'OK AES branch: 64-char alnum prefix + password verified by decrypt',
  );
}

class _SiteProbeTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    return TransportResponse(
      status: 200,
      body:
          '<html><head><title>登录</title></head><body>zftal-ui jwglxt login_slogin</body></html>',
      finalUri: request.url,
      headers: const {'content-type': 'text/html'},
    );
  }
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: dart run verify_v2_0_1_88_cas_password_prefix.dart <0.1.88-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = args.single;
  final parentDir =
      '${Directory(dir).parent.path}${Platform.pathSeparator}$_baseVersion';
  _expect(Directory(parentDir).existsSync(), '父版本目录缺失：$parentDir');

  final manifest = _readJson('$dir/manifest.json');
  _expect(manifest['version'] == _expectedVersion, 'version 须为 0.1.88');
  _expect(manifest['hostRange'] == _hostRange, 'hostRange 须为 >=1.23.0 <2.0.0');
  _expect(
    SemVerRange.parse(
      manifest['hostRange'] as String,
    ).allows(SemVer.parse(kHostProtocolVersion)),
    '当前宿主 $kHostProtocolVersion 须落在 $_hostRange 内',
  );

  final baseFlows = _readJson('$parentDir/flows.json')['flows'] as Map;
  final targetFlows = _readJson('$dir/flows.json')['flows'] as Map;
  _expect(
    targetFlows.containsKey('detectJwglxtSite'),
    '必须保留 .87 新增的 detectJwglxtSite',
  );
  for (final key in baseFlows.keys) {
    if (key == 'recoverSessionCaptcha') continue;
    _expect(
      jsonEncode(targetFlows[key]) == jsonEncode(baseFlows[key]),
      'flow $key 必须与 .87 保持一致',
    );
  }
  _expect(
    File('$dir/views.json').readAsStringSync() ==
        File('$parentDir/views.json').readAsStringSync(),
    'views.json 必须与 .87 逐字节一致',
  );

  final check = await Process.run('python', [
    'third_party/swust_plugins_repo/tools/build_v2_0_1_88.py',
    '--check',
  ]);
  _expect(
    check.exitCode == 0,
    'builder --check 失败：${check.stdout} ${check.stderr}',
  );
  stdout.writeln('OK structure, frozen .87 inheritance and builder --check');

  final package = await PluginPackage.fromDirectory(Directory(dir));
  _expect(package.version == _expectedVersion, 'SDK package version');
  final plugin = package.toExternalPlugin();
  _expect(
    plugin.manifest.version == _expectedVersion,
    'toExternalPlugin version',
  );
  stdout.writeln('OK SDK PluginPackage.fromDirectory / toExternalPlugin');

  await _verifySubmittedPassword(plugin: plugin, saltJs: '', expectAes: false);
  await _verifySubmittedPassword(
    plugin: plugin,
    saltJs: 'var pwdDefaultEncryptSalt = "shortSalt";',
    expectAes: false,
  );
  await _verifySubmittedPassword(
    plugin: plugin,
    saltJs: r'var pwdDefaultEncryptSalt = "Ab3d!fGhJkLmNp2q";',
    expectAes: false,
  );
  await _verifySubmittedPassword(
    plugin: plugin,
    saltJs: 'var pwdDefaultEncryptSalt = "$_syntheticSalt16";',
    expectAes: true,
  );

  final broker = HostBroker(
    transport: _SiteProbeTransport(),
    storage: MemoryPluginStorage(),
    session: _FakeSession(),
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  final s02Flow = DeclarativeFlow.fromDocument(
    _readJson('$dir/flows.json'),
    'detectJwglxtSite',
  );
  final s02Result = await s02Flow.run(
    broker: broker,
    pluginId: plugin.manifest.id,
    prompts: (_) async => const {},
    maxRequests: 8,
  );
  _expect(s02Result.outputs.isNotEmpty, 'detectJwglxtSite 在 .88 可运行');
  stdout.writeln('OK .87 detectJwglxtSite still executable inside .88');

  stdout.writeln(
    'ALL PASS 0.1.88 CAS 64-char random prefix compatibility slice',
  );
}
