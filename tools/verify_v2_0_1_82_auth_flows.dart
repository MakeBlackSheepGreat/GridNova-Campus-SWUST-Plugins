// 0.1.82 CAS 短信登录协议离线验证（对照 v5.1.1 拆分前 unified_auth.dart）。
//
// 运行（主仓根目录）：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_82_auth_flows.dart
//     third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.82
//
// 只读插件源码 JSON，全部使用合成 HTML/JSON 与假传输，0 网络、0 设备、
// 0 真实账号或凭据。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _pluginId = 'cn.swust.campus-v2';

const String _phoneMessage = '手机号格式不正确';
const String _codeMessage = '请输入短信动态码';
const String _genericLoginFailure = '登录未通过，请检查手机号与动态码';
const String _captchaMessage =
    '统一身份认证要求图形验证码，请用「验证码恢复登录」完成认证';
const String _bindMessage = '移动端短信登录已关闭，请使用电脑端登录';
const String _settingPayloadMessage = '短信登录开关返回了非预期内容';
const String _sendPayloadMessage = '短信接口返回了非预期内容';
const String _sendFailureMessage = '发送失败';

const String _settingPath = '/authserver/getMobileSmsLoginSetting';
const String _smsCodePath = '/authserver/getDynamicCode';
const String _loginPath = '/authserver/login';
const String _menuPath = '/xbsy/xbsy_cxJsxsMenuList.html';

const String _loginPageRendered = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="execution" value="e1s2"/>
  <input id="username" name="username" type="tel"/>
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
</form>
</body></html>
''';

const String _loginPagePlaceholderExecution = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="execution" value="\${flowExecutionKey}"/>
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
</form>
</body></html>
''';

const String _loginPageNoExecution = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
</form>
</body></html>
''';

const String _menuPage =
    '<html><body><script>var gnmkmc = [{xsmc:"合成"}];</script></body></html>';

const String _resultCaptchaPage = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
  <div id="msg">请输入验证码</div>
</form>
</body></html>
''';

const String _resultPasswordLoginPage = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input name="password" type="password"/>
  <input type="hidden" name="lm" value="usernameLogin"/>
  <div id="msg">动态码已过期</div>
</form>
</body></html>
''';

const String _resultFieldWithoutLm = '''
<!doctype html><html><body>
<form method="post"><input name="dynamicCode" type="text"/></form>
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

TransportResponse _text(String body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: body,
      finalUri: finalUri,
      headers: const {'content-type': 'text/plain; charset=utf-8'},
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

Map<String, Object?> _hostContext({
  String authState = 'signedOut',
  String phone = '13800138000',
  String code = '123456',
}) => {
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
  'phone': phone,
  'code': code,
};

Future<Map<String, Object>> _run(
  ExternalPlugin plugin,
  String flow,
  _ScriptedTransport transport,
  PluginStorage storage,
  HostSessionBridge session, {
  Map<String, Object?>? initialVars,
  int maxRequests = 24,
}) => plugin.runFlow(
  flow,
  broker: _broker(plugin, transport, storage, session),
  prompts: (_) async => throw StateError('flow $flow must not prompt'),
  maxRequests: maxRequests,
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

TransportResponse _jsonText(String body, {Uri? finalUri}) =>
    _text(body, finalUri: finalUri);

/// 开关接口 + 发码接口的脚本化传输。
_ScriptedTransport _smsTransport({
  required String settingBody,
  String sendBody = '{"success":true,"msg":"动态码已发送"}',
  bool settingFails = false,
}) {
  return _ScriptedTransport((request) async {
    final path = request.url.path;
    if (path.endsWith(_settingPath)) {
      if (settingFails) {
        return _text('Service Unavailable', status: 503);
      }
      return _jsonText(settingBody, finalUri: request.url);
    }
    if (path.endsWith(_smsCodePath)) {
      return _jsonText(sendBody, finalUri: request.url);
    }
    return _text('unexpected ${request.method} $path', status: 404);
  });
}

/// 登录页 + 提交 + 菜单探针。
_ScriptedTransport _loginTransport({
  required String loginPage,
  required String loginResult,
  required Uri resultUri,
  String menuBody = _menuPage,
}) {
  return _ScriptedTransport((request) async {
    final path = request.url.path;
    if (path.endsWith(_loginPath) && request.method == 'GET') {
      return _html(loginPage, finalUri: request.url);
    }
    if (path.endsWith(_loginPath) && request.method == 'POST') {
      return _html(loginResult, finalUri: resultUri);
    }
    if (path.endsWith(_menuPath)) {
      return _text(menuBody, finalUri: request.url);
    }
    return _text('unexpected ${request.method} $path', status: 404);
  });
}

TransportRequest _first(_ScriptedTransport transport, String pathSuffix) =>
    transport.requests.firstWhere(
      (request) => request.url.path.endsWith(pathSuffix),
      orElse: () => throw StateError('missing request $pathSuffix'),
    );

Future<void> _structure(String dir) async {
  final flows = _readJson(dir, 'flows.json');
  final definitions = (flows['flows'] as Map).cast<String, dynamic>();
  final sendSteps = ((definitions['sendSmsCode'] as Map)['steps'] as List)
      .cast<Map<String, dynamic>>();
  final ids = sendSteps.map((step) => step['id']).toList();
  _expect(
    ids.indexOf('w82Setting') < ids.indexOf('w82SendCode'),
    'setting probe runs before the SMS code POST',
  );
  _expect(
    ids.contains('w82SettingBindGuard') &&
        ids.contains('w82SendMessage') &&
        ids.contains('setInfo'),
    'sendSmsCode carries bind guard and msg passthrough',
  );
  final loginSteps = ((definitions['loginWithSms'] as Map)['steps'] as List)
      .cast<Map<String, dynamic>>();
  final loginIds = loginSteps.map((step) => step['id']).toList();
  _expect(
    loginIds.indexOf('w82ExecutionScraped') < loginIds.indexOf('w82Execution'),
    'execution scrape precedes the fallback',
  );
  _expect(
    loginIds.contains('w82CasStayGuard') &&
        loginIds.contains('w82LooksCombine') &&
        loginIds.contains('w82LooksGuard') &&
        loginIds.contains('w82Ticket'),
    'login flow carries CAS stay, login-page and ticket guards',
  );
  final codeStep = loginSteps.firstWhere((step) => step['id'] == 'checkCode');
  _expect(codeStep['empty'] == false, 'code guard rejects blank input only');
  _expect(codeStep['message'] == _codeMessage, 'code guard message aligned');
  final phoneStep = loginSteps.firstWhere((step) => step['id'] == 'checkPhone');
  _expect(phoneStep['message'] == _phoneMessage, 'phone guard message aligned');
  stdout.writeln('OK V82/1 flow structure (setting gate, execution, ticket)');
}

Future<void> _sendSms(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();

  final happy = _smsTransport(
    settingBody: '{"success":true,"bind":true,"msg":""}',
    sendBody: '{"success":true,"msg":"动态码已发送，5 分钟内有效"}',
  );
  final out = await _run(plugin, 'sendSmsCode', happy, storage, session);
  _expect(out['smsInfo'] == '动态码已发送，5 分钟内有效', 'msg passthrough wins');
  _expect(out['smsError'] == '', 'no error on the happy path');
  final setting = _first(happy, _settingPath);
  _expect(setting.method == 'GET', 'setting probe is a GET');
  _expect(
    (setting.headers['User-Agent'] ?? '').contains('Mobile'),
    'setting probe uses the mobile UA',
  );
  _expect(
    happy.requests.indexWhere(
          (request) => request.url.path.endsWith(_settingPath),
        ) <
        happy.requests.indexWhere(
          (request) => request.url.path.endsWith(_smsCodePath),
        ),
    'setting probe ordered before the code POST',
  );
  final code = _first(happy, _smsCodePath);
  _expect(code.method == 'POST', 'code request is a POST');
  _expect(
    code.formBody != null && code.formBody!['mobile'] == '13800138000',
    'code request posts the phone number',
  );
  _expect(happy.requests.length == 2, 'happy path issues exactly two requests');

  final defaulted = _smsTransport(
    settingBody: '{"success":true,"bind":true}',
    sendBody: '{"success":true,"msg":""}',
  );
  final defaultedOut = await _run(
    plugin,
    'sendSmsCode',
    defaulted,
    MemoryPluginStorage(),
    session,
  );
  _expect(
    defaultedOut['smsInfo'] == '动态码已发送',
    'empty msg falls back to the baseline default',
  );

  final unbound = _smsTransport(
    settingBody: '{"success":true,"bind":false}',
  );
  final unboundMessage = await _failureMessage(
    _run(plugin, 'sendSmsCode', unbound, MemoryPluginStorage(), session),
  );
  _expect(unboundMessage == _bindMessage, 'bind false is rejected');
  _expect(
    unbound.requests.every(
      (request) => !request.url.path.endsWith(_smsCodePath),
    ),
    'bind false must not send an SMS',
  );

  final brokenSetting = _smsTransport(settingBody: '<html>maintenance</html>');
  _expect(
    await _failureMessage(
      _run(
        plugin,
        'sendSmsCode',
        brokenSetting,
        MemoryPluginStorage(),
        session,
      ),
    ) ==
        _settingPayloadMessage,
    'non JSON setting payload is reported',
  );

  final brokenSend = _smsTransport(
    settingBody: '{"success":true,"bind":true}',
    sendBody: '<html>maintenance</html>',
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'sendSmsCode', brokenSend, MemoryPluginStorage(), session),
    ) ==
        _sendPayloadMessage,
    'non JSON code payload is reported',
  );

  final rejected = _smsTransport(
    settingBody: '{"success":true,"bind":true}',
    sendBody: '{"success":false,"msg":"发送过于频繁"}',
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'sendSmsCode', rejected, MemoryPluginStorage(), session),
    ) ==
        _sendFailureMessage,
    'success false maps to the baseline send failure text',
  );

  final invalid = _smsTransport(settingBody: '{"success":true,"bind":true}');
  _expect(
    await _failureMessage(
      _run(
        plugin,
        'sendSmsCode',
        invalid,
        MemoryPluginStorage(),
        session,
        initialVars: _hostContext(phone: '1380013800'),
      ),
    ) ==
        _phoneMessage,
    'invalid phone is rejected before any request',
  );
  _expect(invalid.requests.isEmpty, 'invalid phone issues no request');
  stdout.writeln('OK V82/2 sendSmsCode (setting, bind, msg, payload errors)');
}

Future<void> _login(ExternalPlugin plugin) async {
  final storage = MemoryPluginStorage();
  final session = _FakeSession();

  final success = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse(
      'https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-abc123',
    ),
  );
  final out = await _run(plugin, 'loginWithSms', success, storage, session);
  _expect(out['loginTicket'] == 'ST-abc123', 'ticket is extracted');
  _expect(out['loginSucceeded'] == '1', 'loginSucceeded emitted');
  _expect(session.masked == '138****8000', 'session activated with mask');
  final post = success.requests.firstWhere(
    (request) => request.method == 'POST',
  );
  _expect(
    post.formBody?['execution'] == 'e1s2',
    'rendered execution value is submitted',
  );
  _expect(post.formBody?['username'] == '13800138000', 'username field');
  _expect(post.formBody?['dynamicCode'] == '123456', 'dynamicCode field');
  _expect(post.formBody?['_eventId'] == 'submit', '_eventId field');
  _expect(post.formBody?['lm'] == 'dynamicLogin', 'lm field');
  _expect(post.formBody?['geolocation'] == '', 'geolocation field');

  final placeholder = _loginTransport(
    loginPage: _loginPagePlaceholderExecution,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-1'),
  );
  await _run(plugin, 'loginWithSms', placeholder, MemoryPluginStorage(), session);
  _expect(
    placeholder.requests
            .firstWhere((request) => request.method == 'POST')
            .formBody?['execution'] ==
        'e1s1',
    r'unrendered $ placeholder falls back to e1s1',
  );

  final missing = _loginTransport(
    loginPage: _loginPageNoExecution,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-2'),
  );
  await _run(plugin, 'loginWithSms', missing, MemoryPluginStorage(), session);
  _expect(
    missing.requests
            .firstWhere((request) => request.method == 'POST')
            .formBody?['execution'] ==
        'e1s1',
    'missing execution falls back to e1s1',
  );

  final noTicket = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin'),
  );
  final noTicketOut = await _run(
    plugin,
    'loginWithSms',
    noTicket,
    MemoryPluginStorage(),
    session,
  );
  _expect(noTicketOut['loginTicket'] == '', 'landing without ticket stays empty');
  _expect(noTicketOut['loginSucceeded'] == '1', 'landing without ticket succeeds');

  final emptyCode = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-3'),
  );
  _expect(
    await _failureMessage(
      _run(
        plugin,
        'loginWithSms',
        emptyCode,
        MemoryPluginStorage(),
        session,
        initialVars: _hostContext(code: '   '),
      ),
    ) ==
        _codeMessage,
    'blank code is rejected with the baseline text',
  );
  _expect(emptyCode.requests.isEmpty, 'blank code issues no request');
  stdout.writeln('OK V82/3 loginWithSms (execution fallback, ticket, fields)');
}

Future<void> _loginFailures(ExternalPlugin plugin) async {
  final session = _FakeSession();

  final captcha = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: _resultCaptchaPage,
    resultUri: Uri.parse(
      'https://cas.swust.edu.cn/authserver/login?service=x',
    ),
  );
  final captchaMessage = await _failureMessage(
    _run(plugin, 'loginWithSms', captcha, MemoryPluginStorage(), session),
  );
  _expect(
    captchaMessage == _captchaMessage,
    'captcha result keeps the recovery instruction',
  );

  final passwordPage = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: _resultPasswordLoginPage,
    resultUri: Uri.parse(
      'https://cas.swust.edu.cn/authserver/login?service=x',
    ),
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'loginWithSms', passwordPage, MemoryPluginStorage(), session),
    ) ==
        _genericLoginFailure,
    'password form + lm is treated as a login page',
  );

  final dynamicPage = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: _loginPageRendered,
    resultUri: Uri.parse(
      'https://cas.swust.edu.cn/authserver/login?service=x',
    ),
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'loginWithSms', dynamicPage, MemoryPluginStorage(), session),
    ) ==
        _genericLoginFailure,
    'dynamicCode form + lm is treated as a login page',
  );

  final stuckOnCas = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>ticket accepted</body></html>',
    resultUri: Uri.parse('https://cas.swust.edu.cn/authserver/login?service=x'),
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'loginWithSms', stuckOnCas, MemoryPluginStorage(), session),
    ) ==
        _genericLoginFailure,
    'staying on CAS counts as failure even without a login form',
  );

  final fieldWithoutLm = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: _resultFieldWithoutLm,
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-9'),
  );
  final out = await _run(
    plugin,
    'loginWithSms',
    fieldWithoutLm,
    MemoryPluginStorage(),
    session,
  );
  _expect(
    out['loginSucceeded'] == '1',
    'a form field without name="lm" is not a CAS login page',
  );
  stdout.writeln('OK V82/4 login failure branches (captcha, CAS stay, login form)');
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart verify_v2_0_1_82_auth_flows.dart <0.1.82-dir>');
    exitCode = 64;
    return;
  }
  final dir = args.single;
  final package = await PluginPackage.fromDirectory(Directory(dir));
  final plugin = package.toExternalPlugin();
  _expect(plugin.manifest.version == '0.1.82', 'canonical 0.1.82 package');
  _expect(
    plugin.manifest.hostRange == '>=1.18.0 <2.0.0',
    'host range unchanged',
  );

  await _structure(dir);
  await _sendSms(plugin);
  await _login(plugin);
  await _loginFailures(plugin);
  stdout.writeln('ALL PASS 0.1.82 auth protocol slice');
}
