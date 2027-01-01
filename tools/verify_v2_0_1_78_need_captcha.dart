// 0.1.78 图形验证码需要状态（needCaptcha）离线验证。
//
// 运行（主仓根目录）：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_78_need_captcha.dart
//     third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.78
//
// 只读插件源码 JSON 与 0.1.77 基线，全部使用合成 HTML/JSON、假传输与假会话桥，
// 0 网络、0 设备、0 真实账号与凭据。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.77';

const String _captchaDetail =
    '需要验证码：统一身份认证要求图形验证码，请点「验证码恢复登录」完成认证';
const String _plainDetail = '登录状态已失效，请重新验证手机号';
const String _loginCaptchaMessage =
    '统一身份认证要求图形验证码，请用「验证码恢复登录」完成认证';

const String _casSmsFormWithCaptcha = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="execution" value="e1s1"/>
  <input id="username" name="username" type="text"/>
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input id="captcha" name="captcha" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
  <img id="captchaImg" src="/authserver/captcha?ts=1780000000"/>
</form>
</body></html>
''';

const String _casSmsFormPlain = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="execution" value="e1s1"/>
  <input id="username" name="username" type="text"/>
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
</form>
</body></html>
''';

const String _casResultCaptchaError = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input name="password" type="password"/>
  <input type="hidden" name="lm" value="usernameLogin"/>
</form>
<div id="msg">请输入验证码</div>
</body></html>
''';

const String _jwxtMenuPage = '''
<!doctype html><html><body>
<ul><li class="gnmkmc">学籍信息</li><li class="gnmkmc">考试信息</li></ul>
</body></html>
''';

const String _jwxtLoginExpiredPage = '''
<!doctype html><html><body>
<form id="casLoginForm"><input name="execution" value="e1s1"/>
<input name="password"/><input name="lm"/></form>
</body></html>
''';

const String _jwxtLoginExpiredCaptchaPage = '''
<!doctype html><html><body>
<form id="casLoginForm"><input name="execution" value="e1s1"/>
<input name="password"/><input name="lm"/>
<img id="captchaImg" src="/authserver/captcha?ts=1780000001"/></form>
</body></html>
''';

const String _casLoginExpiredCaptchaPage = '''
<!doctype html><html><body>
<form id="casLoginForm"><input name="execution" value="e1s1"/>
<input name="username"/><input name="password"/><input name="lm"/>
<img class="captchaImage" src="/authserver/getCaptcha.htl"/></form>
</body></html>
''';

const String _casLoginExpiredPlainPage = '''
<!doctype html><html><body>
<form id="casLoginForm"><input name="execution" value="e1s1"/>
<input name="username"/><input name="password"/><input name="lm"/></form>
</body></html>
''';

class _ScriptedTransport implements NetworkTransport {
  _ScriptedTransport(this.handler);

  final Future<TransportResponse> Function(TransportRequest request) handler;
  final List<TransportRequest> requests = [];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    return handler(request);
  }
}

class _FakeSession implements HostSessionBridge {
  String? masked;

  @override
  Map<String, Object?> fieldsFor(String pluginId) => {
    'authState': masked == null ? 'signedOut' : 'signedIn',
    'authPhoneMasked': masked ?? '',
  };

  @override
  Future<Map<String, Object?>> activate(
    String pluginId,
    String identifier,
  ) async {
    final digits = identifier.replaceAll(RegExp(r'[^0-9]'), '');
    masked = digits.length >= 7
        ? '${digits.substring(0, 3)}****'
              '${digits.substring(digits.length - 4)}'
        : '***';
    return fieldsFor(pluginId);
  }

  @override
  Future<Map<String, Object?>> verify(String pluginId) async =>
      fieldsFor(pluginId);

  @override
  Future<Map<String, Object?>> logout(String pluginId) async {
    masked = null;
    return fieldsFor(pluginId);
  }
}

TransportResponse _html(String body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: body,
      finalUri: finalUri,
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );

TransportResponse _json(Object body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: jsonEncode(body),
      finalUri: finalUri,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

Map<String, dynamic> _readJson(String dir, String name) =>
    (jsonDecode(File('$dir/$name').readAsStringSync()) as Map)
        .cast<String, dynamic>();

HostBroker _broker(
  ExternalPlugin plugin,
  NetworkTransport transport,
  PluginStorage storage,
  HostSessionBridge session,
) => HostBroker(
  transport: transport,
  grants: {
    plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
  },
  storage: storage,
  session: session,
);

Map<String, Object?> _hostContext({String authState = 'signedIn'}) => {
  'authState': authState,
  'authPhoneMasked': authState == 'signedIn' ? '138****8000' : '',
  'activeSemesterId': '2026-2027-2',
  'activeSemesterName': '2026-2027学年第二学期',
  'activeSemesterStartDate': '2027-02-22',
  'activeSemesterTotalWeeks': 20,
  'recommendedFull': false,
  'hasSyncResult': false,
  'syncBusy': false,
  'sourceSyncResults': const <Object?>[],
};

Future<Map<String, Object>> _run(
  ExternalPlugin plugin,
  String flow,
  _ScriptedTransport transport,
  PluginStorage storage,
  HostSessionBridge session, {
  Map<String, Object?>? initialVars,
  CaptchaHandler? captcha,
  PromptHandler? prompts,
}) => plugin.runFlow(
  flow,
  broker: _broker(plugin, transport, storage, session),
  prompts:
      prompts ?? (_) async => throw StateError('flow $flow must not prompt'),
  captcha: captcha,
  maxRequests: 24,
  initialVars: initialVars ?? _hostContext(),
);

Future<String> _failureMessage(Future<Map<String, Object>> run) async {
  try {
    await run;
  } on PluginFailure catch (failure) {
    return failure.message;
  }
  throw StateError('expected a PluginFailure');
}

Future<Object?> _read(PluginStorage storage, String key) =>
    storage.read(_pluginId, key);

_ScriptedTransport _jwglxtTransport({
  required String probeBody,
  Uri? probeUri,
}) {
  return _ScriptedTransport((request) async {
    final path = request.url.path;
    if (path.endsWith('/xbsy/xbsy_cxJsxsMenuList.html')) {
      return _html(probeBody, finalUri: probeUri ?? request.url);
    }
    if (path.endsWith('/xskbcx_cxXsKb.html')) {
      return _json({
        'kbList': [
          {
            'kch': 'C1',
            'kcmc': '合成课程',
            'xm': '合成教师',
            'xf': '2.0',
            'zhxs': '32',
            'kcxzmc': '必修',
            'xqj': '1',
            'jc': '1-2',
            'zcd': '1-16周',
            'cdmc': '合成教室',
          },
        ],
      }, finalUri: request.url);
    }
    if (path.endsWith('/kwgl/kscx_cxXsksxxIndex.html')) {
      return _json({
        'items': [
          {
            'xnm': '2026',
            'xqm': '12',
            'kcmc': '合成考试',
            'kssj': '2027-01-06 09:00-11:00',
            'cdmc': '西区 305',
            'zwh': '21',
            'ksfsmc': '闭卷',
          },
        ],
      }, finalUri: request.url);
    }
    throw StateError('未脚本化的请求：${request.method} ${request.url}');
  });
}

_ScriptedTransport _casProbeTransport(String body) =>
    _ScriptedTransport((request) async {
      if (request.url.path.contains('/authserver/login')) {
        return _html(
          body,
          finalUri: Uri.parse('https://cas.swust.edu.cn/authserver/login'),
        );
      }
      throw StateError('未脚本化的请求：${request.method} ${request.url}');
    });

_ScriptedTransport _noNetwork() => _ScriptedTransport((request) async {
  throw StateError('该流程不得发起网络请求：${request.url}');
});

bool _captchaBlockInsidePanel(Object? root, String source) {
  var found = false;
  void walk(Object? node, bool inPanel) {
    if (found) return;
    if (node is Map) {
      final isPanel =
          inPanel ||
          (node['type'] == 'when' &&
              node['var'] == '${source}EffectiveCode' &&
              node['varEquals'] == 'needsLogin');
      if (isPanel &&
          node['type'] == 'when' &&
          node['var'] == '${source}NeedCaptcha') {
        found = true;
        return;
      }
      for (final value in node.values) {
        walk(value, isPanel);
      }
      return;
    }
    if (node is List) {
      for (final item in node) {
        walk(item, inPanel);
      }
    }
  }

  walk(root, false);
  return found;
}

void _structure(String dir, ExternalPlugin plugin) {
  final manifest = _readJson(dir, 'manifest.json');
  _expect(manifest['version'] == '0.1.78', 'manifest version 0.1.78');
  _expect(
    manifest['hostRange'] == '>=1.16.0 <2.0.0',
    'hostRange stays >=1.16.0 <2.0.0',
  );
  _expect(
    (manifest['description'] as String).length <= 200,
    'description <= 200',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features <= 20');
  _expect(features.last.contains('验证码'), 'features last covers captcha');

  final baseFlows = (_readJson(_baseDir, 'flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  final flows = (_readJson(dir, 'flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  _expect(
    flows.keys.toSet().containsAll(baseFlows.keys) &&
        flows.keys.length == baseFlows.keys.length,
    'flow id set unchanged versus 0.1.77',
  );
  final changed = baseFlows.keys
      .where((key) => jsonEncode(baseFlows[key]) != jsonEncode(flows[key]))
      .toSet();
  _expect(
    changed.length == 8 &&
        changed.containsAll(const {
          'loginWithSms',
          'syncJwglxtLight',
          'syncJwglxtFull',
          'syncAexpLight',
          'syncAexpFull',
          'syncMatrixFull',
          'refreshSources',
          'recoverSessionCaptcha',
        }),
    'only the eight captcha carriers change: $changed',
  );

  final basePages = (_readJson(_baseDir, 'views.json')['pages'] as Map)
      .cast<String, dynamic>();
  final pages = (_readJson(dir, 'views.json')['pages'] as Map)
      .cast<String, dynamic>();
  final changedPages = basePages.keys
      .where((key) => jsonEncode(basePages[key]) != jsonEncode(pages[key]))
      .toSet();
  _expect(
    changedPages.length == 1 && changedPages.contains('auth'),
    'only the auth page changes: $changedPages',
  );

  final auth = plugin.views.page('auth')!;
  _expect(
    auth.sourceSync['lightSync']!
            .map((entry) => entry.action)
            .join(',') ==
        'syncJwglxtLight,syncAexpLight',
    'lightSync scheduling group unchanged',
  );
  _expect(
    auth.sourceSync['fullSync']!
            .map((entry) => entry.action)
            .join(',') ==
        'syncJwglxtFull,syncAexpFull,syncMatrixFull',
    'fullSync scheduling group unchanged',
  );
  _expect(
    auth.actions['recoverSessionCaptcha'] == 'recoverSessionCaptcha',
    'recoverSessionCaptcha stays bound on auth',
  );
  stdout.writeln('OK V78/1 manifest + single-domain delta (auth page only)');
}

void _views(String dir) {
  final pages = (_readJson(dir, 'views.json')['pages'] as Map)
      .cast<String, dynamic>();
  final root = pages['auth']['root'] as Map;
  final blocks = <String, Map>{};
  var loginHints = 0;
  void walk(Object? node) {
    if (node is Map) {
      if (node['type'] == 'when') {
        final name = node['var'];
        if (name == 'jwglxtNeedCaptcha' ||
            name == 'aexpNeedCaptcha' ||
            name == 'matrixNeedCaptcha') {
          blocks[name as String] = node;
        }
        if (name == 'loginNeedCaptcha') loginHints++;
      }
      for (final value in node.values) {
        walk(value);
      }
      return;
    }
    if (node is List) {
      for (final item in node) {
        walk(item);
      }
    }
  }

  walk(root);
  _expect(blocks.length == 3, 'three per-source captcha blocks');
  for (final entry in blocks.entries) {
    final source = entry.key.replaceAll('NeedCaptcha', '');
    final body = jsonEncode(entry.value);
    _expect(entry.value['varEquals'] == true, '${entry.key} equals true');
    _expect(body.contains('需要验证码'), '${entry.key} carries the badge');
    _expect(
      body.contains('recoverSessionCaptcha'),
      '${entry.key} offers the recovery action',
    );
    _expect(
      _captchaBlockInsidePanel(root, source),
      '$source captcha block sits inside its needsLogin panel',
    );
  }
  _expect(loginHints == 2, 'login captcha hint on both credential cards');
  _expect(
    jsonEncode(root).contains('短信登录被统一身份认证的图形验证码拦下'),
    'login hint text present',
  );
  stdout.writeln('OK V78/2 auth view branches (3 source blocks + 2 hints)');
}

Future<void> _jwglxtSync(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();

  final captchaTransport = _jwglxtTransport(
    probeBody: _jwxtLoginExpiredCaptchaPage,
    probeUri: Uri.parse('https://cas.swust.edu.cn/authserver/login?service=x'),
  );
  final captchaMessage = await _failureMessage(
    _run(
      plugin,
      'syncJwglxtLight',
      captchaTransport,
      storage,
      session,
    ),
  );
  _expect(
    captchaMessage == _plainDetail,
    'captcha sync keeps the baseline failure message',
  );
  _expect(
    await _read(storage, 'captcha_jwglxt') == true,
    'captcha_jwglxt recorded true',
  );
  _expect(
    await _read(storage, 'state_jwglxt') == 'needsLogin',
    'state_jwglxt still needsLogin',
  );
  _expect(
    await _read(storage, 'detail_jwglxt') == _captchaDetail,
    'detail_jwglxt carries the captcha instruction',
  );

  final plainTransport = _jwglxtTransport(
    probeBody: _jwxtLoginExpiredPage,
    probeUri: Uri.parse('https://cas.swust.edu.cn/authserver/login?service=x'),
  );
  await _failureMessage(
    _run(plugin, 'syncJwglxtLight', plainTransport, storage, session),
  );
  _expect(
    await _read(storage, 'captcha_jwglxt') == false,
    'expired session without captcha records false',
  );
  _expect(
    await _read(storage, 'detail_jwglxt') == _plainDetail,
    'plain expiry keeps the baseline detail',
  );

  final okTransport = _jwglxtTransport(probeBody: _jwxtMenuPage);
  final ok = await _run(
    plugin,
    'syncJwglxtLight',
    okTransport,
    storage,
    session,
  );
  _expect(await _read(storage, 'captcha_jwglxt') == false, 'success clears flag');
  _expect(
    await _read(storage, 'state_jwglxt') == 'success',
    'success keeps the persisted success state',
  );
  _expect(
    ok['jwglxtNeedCaptcha'] == false,
    'successful sync exports jwglxtNeedCaptcha false',
  );
  _expect(
    okTransport.requests.length == 3,
    'captcha detection adds no extra request on the happy path',
  );
  stdout.writeln('OK V78/3 syncJwglxtLight captcha flag, detail and reset');
}

Future<void> _aexpAndMatrixSync(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();

  final aexpTransport = _casProbeTransport(_casLoginExpiredCaptchaPage);
  await _failureMessage(
    _run(plugin, 'syncAexpLight', aexpTransport, storage, session),
  );
  _expect(
    await _read(storage, 'captcha_aexp') == true,
    'captcha_aexp recorded true from the CAS landing page',
  );
  _expect(
    await _read(storage, 'detail_aexp') == _captchaDetail,
    'detail_aexp carries the captcha instruction',
  );
  _expect(aexpTransport.requests.length == 1, 'aexp stops after the CAS probe');

  final plainAexp = _casProbeTransport(_casLoginExpiredPlainPage);
  await _failureMessage(
    _run(plugin, 'syncAexpLight', plainAexp, storage, session),
  );
  _expect(
    await _read(storage, 'captcha_aexp') == false,
    'plain aexp expiry records false',
  );
  _expect(
    await _read(storage, 'detail_aexp') == _plainDetail,
    'plain aexp expiry keeps the baseline detail',
  );

  await storage.write(_pluginId, 'source_matrix_enabled', true);
  final matrixTransport = _casProbeTransport(_casLoginExpiredCaptchaPage);
  await _failureMessage(
    _run(plugin, 'syncMatrixFull', matrixTransport, storage, session),
  );
  _expect(
    await _read(storage, 'captcha_matrix') == true,
    'captcha_matrix recorded true',
  );
  _expect(
    await _read(storage, 'detail_matrix') == _captchaDetail,
    'detail_matrix carries the captcha instruction',
  );
  _expect(
    matrixTransport.requests.length == 1,
    'matrix stops after the CAS probe',
  );
  stdout.writeln('OK V78/4 syncAexpLight/syncMatrixFull captcha flags');
}

Future<void> _login(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();
  const credentials = {'phone': '13800138000', 'code': '123456'};

  _ScriptedTransport transport(String formPage, String resultPage) =>
      _ScriptedTransport((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path.contains('/authserver/login')) {
          return _html(formPage, finalUri: request.url);
        }
        if (request.method == 'POST' && path.contains('/authserver/login')) {
          return _html(
            resultPage,
            finalUri: Uri.parse(
              'https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-1',
            ),
          );
        }
        if (path.endsWith('/xbsy/xbsy_cxJsxsMenuList.html')) {
          return _html(_jwxtMenuPage, finalUri: request.url);
        }
        throw StateError('未脚本化的请求：${request.method} ${request.url}');
      });

  final okTransport = transport(_casSmsFormPlain, _jwxtMenuPage);
  final ok = await _run(
    plugin,
    'loginWithSms',
    okTransport,
    storage,
    session,
    initialVars: {..._hostContext(authState: 'signedOut'), ...credentials},
  );
  _expect(ok['loginSucceeded'] == '1', 'plain SMS login still succeeds');
  _expect(
    await _read(storage, 'login_need_captcha') == false,
    'plain SMS login records login_need_captcha false',
  );
  _expect(
    ok['loginNeedCaptcha'] == false,
    'plain SMS login exports loginNeedCaptcha false',
  );

  final captchaFormTransport = transport(
    _casSmsFormWithCaptcha,
    _casResultCaptchaError,
  );
  final formMessage = await _failureMessage(
    _run(
      plugin,
      'loginWithSms',
      captchaFormTransport,
      storage,
      session,
      initialVars: {..._hostContext(authState: 'signedOut'), ...credentials},
    ),
  );
  _expect(
    formMessage == _loginCaptchaMessage,
    'captcha-gated SMS form reports the recovery route',
  );
  _expect(
    await _read(storage, 'login_need_captcha') == true,
    'captcha-gated SMS form records login_need_captcha true',
  );

  await storage.write(_pluginId, 'login_need_captcha', false);
  final captchaResultTransport = transport(
    _casSmsFormPlain,
    _casResultCaptchaError,
  );
  final resultMessage = await _failureMessage(
    _run(
      plugin,
      'loginWithSms',
      captchaResultTransport,
      storage,
      session,
      initialVars: {..._hostContext(authState: 'signedOut'), ...credentials},
    ),
  );
  _expect(
    resultMessage == _loginCaptchaMessage,
    'captcha error page reports the recovery route',
  );
  _expect(
    await _read(storage, 'login_need_captcha') == true,
    'captcha error page records login_need_captcha true',
  );
  stdout.writeln('OK V78/5 loginWithSms captcha flag on form and error page');
}

Future<void> _refresh(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();
  await storage.write(_pluginId, 'state_jwglxt', 'needsLogin');
  await storage.write(_pluginId, 'detail_jwglxt', _captchaDetail);
  await storage.write(_pluginId, 'captcha_jwglxt', true);
  await storage.write(_pluginId, 'captcha_aexp', false);
  await storage.write(_pluginId, 'captcha_matrix', true);
  await storage.write(_pluginId, 'login_need_captcha', true);

  final out = await _run(
    plugin,
    'refreshSources',
    _noNetwork(),
    storage,
    session,
  );
  _expect(out['jwglxtNeedCaptcha'] == true, 'refreshSources exports jwglxt flag');
  _expect(out['aexpNeedCaptcha'] == false, 'refreshSources exports aexp flag');
  _expect(out['matrixNeedCaptcha'] == true, 'refreshSources exports matrix flag');
  _expect(out['loginNeedCaptcha'] == true, 'refreshSources exports login flag');
  _expect(
    out['jwglxtEffectiveCode'] == 'needsLogin',
    'captcha flag does not replace the source code',
  );
  _expect(
    out['jwglxtStatusDetail'] == _captchaDetail,
    'card detail shows the captcha instruction',
  );
  stdout.writeln('OK V78/6 refreshSources re-exports the four captcha flags');
}

Future<void> _recovery(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();
  for (final key in const [
    'captcha_jwglxt',
    'captcha_aexp',
    'captcha_matrix',
    'login_need_captcha',
  ]) {
    await storage.write(_pluginId, key, true);
  }

  var captchaCalls = 0;
  final transport = _ScriptedTransport((request) async {
    final path = request.url.path;
    if (request.method == 'GET' && path.contains('/authserver/login')) {
      return _html(_jwxtLoginExpiredCaptchaPage, finalUri: request.url);
    }
    if (request.method == 'GET' && path.contains('/authserver/captcha')) {
      return TransportResponse(
        status: 200,
        body: '',
        bodyBytes: Uint8List.fromList(List<int>.generate(16, (i) => i + 1)),
        finalUri: request.url,
        headers: const {'content-type': 'image/png'},
      );
    }
    if (request.method == 'POST' && path.contains('/authserver/login')) {
      return _html(
        '<html><body><div id="app">教务首页</div></body></html>',
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-2',
        ),
      );
    }
    if (path.endsWith('/xbsy/xbsy_cxJsxsMenuList.html')) {
      return _html(_jwxtMenuPage, finalUri: request.url);
    }
    throw StateError('未脚本化的请求：${request.method} ${request.url}');
  });

  final out = await _run(
    plugin,
    'recoverSessionCaptcha',
    transport,
    storage,
    session,
    captcha: (challenge) async {
      captchaCalls++;
      return 'Ab12';
    },
    prompts: (fields) async => {
      for (final field in fields) field.name: 'synthetic-${field.name}',
    },
  );
  _expect(captchaCalls == 1, 'recovery prompts the captcha exactly once');
  _expect(out['sessionRecovered'] == '1', 'recovery marks the session recovered');
  for (final key in const [
    'captcha_jwglxt',
    'captcha_aexp',
    'captcha_matrix',
    'login_need_captcha',
  ]) {
    _expect(await _read(storage, key) == false, '$key cleared after recovery');
  }
  _expect(out['jwglxtNeedCaptcha'] == false, 'recovery exports jwglxt flag false');
  _expect(out['loginNeedCaptcha'] == false, 'recovery exports login flag false');
  stdout.writeln('OK V78/7 recoverSessionCaptcha clears all four flags');
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: dart verify_v2_0_1_78_need_captcha.dart <0.1.78-plugin-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = args.single;
  final package = await PluginPackage.fromDirectory(Directory(dir));
  final plugin = package.toExternalPlugin();
  _expect(plugin.manifest.version == '0.1.78', 'canonical 0.1.78 package');

  _structure(dir, plugin);
  _views(dir);
  await _jwglxtSync(plugin);
  await _aexpAndMatrixSync(plugin);
  await _login(plugin);
  await _refresh(plugin);
  await _recovery(plugin);
  stdout.writeln('ALL PASS 0.1.78 needCaptcha slice');
}
