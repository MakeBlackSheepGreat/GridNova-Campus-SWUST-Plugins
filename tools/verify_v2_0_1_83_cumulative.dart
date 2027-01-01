// 0.1.83 累计叶子离线验证：确认安装这一个版本就同时具备各分支切片。
//
// 运行（主仓根目录）：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_83_cumulative.dart
//     third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.83
//
// 只读插件源码 JSON，认证流程用合成 HTML/JSON 与脚本化传输，
// 0 网络、0 设备、0 真实账号或凭据、0 catalog/签名改动。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _phoneMessage = '手机号格式不正确';
const String _codeMessage = '请输入短信动态码';
const String _genericLoginFailure = '登录未通过，请检查手机号与动态码';
const String _captchaMessage =
    '统一身份认证要求图形验证码，请用「验证码恢复登录」完成认证';
const String _bindMessage = '移动端短信登录已关闭，请使用电脑端登录';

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

const String _menuPage =
    '<html><body><script>var gnmkmc = [{xsmc:"合成"}];</script></body></html>';

const String _resultCaptchaPage = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input id="dynamicCode" name="dynamicCode" type="text"/>
  <input type="hidden" name="lm" value="dynamicLogin"/>
  <input id="captcha" name="captcha" type="text"/>
  <div id="msg">请输入验证码</div>
</form>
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
  String phone = '13800138000',
  String code = '123456',
}) => {
  'authState': 'signedOut',
  'authPhoneMasked': '',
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

_ScriptedTransport _smsTransport({
  required String settingBody,
  String sendBody = '{"success":true,"msg":"动态码已发送"}',
}) {
  return _ScriptedTransport((request) async {
    final path = request.url.path;
    if (path.endsWith(_settingPath)) {
      return _text(settingBody, finalUri: request.url);
    }
    if (path.endsWith(_smsCodePath)) {
      return _text(sendBody, finalUri: request.url);
    }
    return _text('unexpected ${request.method} $path', status: 404);
  });
}

_ScriptedTransport _loginTransport({
  required String loginPage,
  required String loginResult,
  required Uri resultUri,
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
      return _text(_menuPage, finalUri: request.url);
    }
    return _text('unexpected ${request.method} $path', status: 404);
  });
}

/// V83/1：manifest、视图字节一致与各分支标记齐备。
void _structure(String dir, ExternalPlugin plugin) {
  final manifest = plugin.manifest;
  _expect(manifest.version == '0.1.83', 'version must be 0.1.83');
  _expect(
    manifest.hostRange == '>=1.19.0 <2.0.0',
    'cumulative leaf needs protocol 1.19.0 (compact filter params)',
  );
  // 宿主协议只向前加可选能力：1.19.0 下限同样接受 1.20.0 及以后，
  // 因此新增通用能力（如学校档案注册表）不需要抬升本叶子的下限。
  final hostParts = kHostProtocolVersion.split('.').map(int.parse).toList();
  _expect(
    hostParts[0] == 1 && hostParts[1] >= 19,
    'running host $kHostProtocolVersion must satisfy >=1.19.0 <2.0.0',
  );
  _expect(manifest.schemaVersion == 2, 'schemaVersion must stay 2');
  final features = manifest.features;
  _expect(features.length <= 20, 'features capped at 20');
  _expect(
    features.every((item) => item.length <= 80),
    'every feature stays within 80 characters',
  );
  _expect(
    manifest.description.length <= 200,
    'manifest description stays within 200 characters',
  );

  final base = File('$dir/../0.1.81/views.json');
  _expect(base.existsSync(), 'sibling 0.1.81 views.json must exist');
  _expect(
    _canonical(File('$dir/views.json').readAsStringSync()) ==
        _canonical(base.readAsStringSync()),
    'cumulative leaf keeps every 0.1.81 UI selector verbatim',
  );

  final viewsText = File('$dir/views.json').readAsStringSync();
  final flowsText = File('$dir/flows.json').readAsStringSync();
  const markers = {
    '0.1.75 exam panel': 'dateBgTone56',
    '0.1.76 credit view': 'creditCoursesView76',
    '0.1.76 plan groups': 'planSemesterGroups76',
    '0.1.77 calendar': 'holidayMarks77',
    '0.1.78 captcha state': 'loginNeedCaptcha',
    '0.1.79 hub warning': '入口访问说明',
    '0.1.80 review window': 'reviewEndCalc',
    '0.1.81 grade filter row': '"searchTrailing"',
    '0.1.82 setting gate': 'w82Setting',
    '0.1.82 cas guard': 'w82CasStayGuard',
  };
  markers.forEach((label, marker) {
    _expect(
      viewsText.contains(marker) || flowsText.contains(marker),
      '$label marker $marker missing',
    );
  });

  final definitions = (_readJson(dir, 'flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  for (final flow in ['loginWithSms', 'sendSmsCode', 'addReview']) {
    _expect(definitions.containsKey(flow), 'flow $flow missing');
  }
  stdout.writeln('OK V83/1 manifest, byte-identical views, branch markers');
}

String _canonical(String text) =>
    jsonEncode(jsonDecode(text)).replaceAll('\r\n', '\n');

/// V83/2：合并后认证流程仍按 0.1.82 语义运行。
Future<void> _auth(ExternalPlugin plugin) async {
  final session = _FakeSession();

  final happy = _smsTransport(
    settingBody: '{"success":true,"bind":true,"msg":""}',
    sendBody: '{"success":true,"msg":"动态码已发送，5 分钟内有效"}',
  );
  final out = await _run(
    plugin,
    'sendSmsCode',
    happy,
    MemoryPluginStorage(),
    session,
  );
  _expect(out['smsInfo'] == '动态码已发送，5 分钟内有效', 'msg passthrough');
  _expect(
    happy.requests.length == 2 &&
        happy.requests.first.url.path.endsWith(_settingPath),
    'setting probe runs first and only two requests fire',
  );

  final unbound = _smsTransport(settingBody: '{"success":true,"bind":false}');
  _expect(
    await _failureMessage(
      _run(plugin, 'sendSmsCode', unbound, MemoryPluginStorage(), session),
    ) ==
        _bindMessage,
    'bind gate survives the merge',
  );
  _expect(
    unbound.requests.every((request) => !request.url.path.endsWith(_smsCodePath)),
    'bind false must not send a code',
  );

  final invalidPhone = _smsTransport(settingBody: '{"success":true,"bind":true}');
  _expect(
    await _failureMessage(
      _run(
        plugin,
        'sendSmsCode',
        invalidPhone,
        MemoryPluginStorage(),
        session,
        initialVars: _hostContext(phone: '1380013800'),
      ),
    ) ==
        _phoneMessage,
    'phone guard text survives the merge',
  );
  _expect(invalidPhone.requests.isEmpty, 'invalid phone sends nothing');

  final login = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse(
      'https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-abc123',
    ),
  );
  final loginOut = await _run(
    plugin,
    'loginWithSms',
    login,
    MemoryPluginStorage(),
    session,
  );
  _expect(loginOut['loginTicket'] == 'ST-abc123', 'ticket extraction survives');
  final post = login.requests.firstWhere((request) => request.method == 'POST');
  _expect(post.formBody?['execution'] == 'e1s2', 'rendered execution submitted');
  _expect(post.formBody?['lm'] == 'dynamicLogin', 'lm field submitted');
  _expect(post.formBody?['_eventId'] == 'submit', '_eventId submitted');
  _expect(
    (post.headers['User-Agent'] ?? '').contains('Mobile'),
    'login POST keeps the mobile UA',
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
    'staying on CAS still fails',
  );

  final captcha = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: _resultCaptchaPage,
    resultUri: Uri.parse('https://cas.swust.edu.cn/authserver/login?service=x'),
  );
  _expect(
    await _failureMessage(
      _run(plugin, 'loginWithSms', captcha, MemoryPluginStorage(), session),
    ) ==
        _captchaMessage,
    'captcha branch keeps the recovery instruction',
  );

  final blankCode = _loginTransport(
    loginPage: _loginPageRendered,
    loginResult: '<html><body>jwxt home</body></html>',
    resultUri: Uri.parse('https://jwxt.swust.edu.cn/sso/zfiotlogin?ticket=ST-1'),
  );
  _expect(
    await _failureMessage(
      _run(
        plugin,
        'loginWithSms',
        blankCode,
        MemoryPluginStorage(),
        session,
        initialVars: _hostContext(code: '   '),
      ),
    ) ==
        _codeMessage,
    'blank code rejected with baseline text',
  );
  _expect(blankCode.requests.isEmpty, 'blank code sends nothing');

  stdout.writeln('OK V83/2 merged auth flows (bind, msg, execution, ticket)');
}

/// V83/3：复习时长推导与成绩/培养方案流程仍在同一叶子。
void _flowsMerged(String dir) {
  final definitions = (_readJson(dir, 'flows.json')['flows'] as Map)
      .cast<String, dynamic>();

  final reviewSteps =
      ((definitions['addReview'] as Map)['steps'] as List)
          .cast<Map<String, dynamic>>();
  final calc = reviewSteps.firstWhere(
    (step) => step['op'] == 'date_calc',
    orElse: () => throw StateError('addReview lost its date_calc step'),
  );
  _expect(
    calc['offsetMinutes'] == 90,
    'addReview keeps the fixed 90-minute window',
  );
  _expect(
    reviewSteps.every((step) => step['id'] != 'reviewEndAuto'),
    'manual end-time step stays removed',
  );

  for (final flow in ['refreshCredit', 'refreshPlanState', 'refreshCalendar']) {
    _expect(definitions.containsKey(flow), 'flow $flow missing');
  }
  final flowsText = jsonEncode(definitions);
  _expect(
    flowsText.contains('c81PctFormat') &&
        flowsText.contains('creditRatioPercentPlan'),
    'credit percentage step from 0.1.81 survives the merge',
  );
  stdout.writeln('OK V83/3 review window and plan/calendar flows merged');
}

/// V83/4：0.1.81 的紧凑筛选协议参数与成绩分析数据链仍在同一叶子。
void _gradeUi81(String dir) {
  final views = _readJson(dir, 'views.json');
  final pages = (views['pages'] as Map).cast<String, dynamic>();
  final academics = (pages['academics'] as Map).cast<String, dynamic>();
  final raw = jsonEncode(academics);

  _expect(raw.contains('"event"'), 'semester pill keeps its calendar icon');
  _expect(
    raw.contains('gradeSemesterScope'),
    'semester pill still binds the grade scope variable',
  );
  _expect(
    raw.contains('"compact": true') || raw.contains('"compact":true'),
    'grade filters keep select.compact',
  );
  _expect(
    raw.contains('"icon"') && raw.contains('errorOutline'),
    'only-failed toggle keeps its errorOutline icon',
  );
  _expect(
    raw.contains('"searchTrailing"'),
    'search row keeps collection.searchTrailing',
  );
  _expect(
    raw.contains('"iconOnly"'),
    'hide-grades toggle keeps iconOnly',
  );

  final definitions = (_readJson(dir, 'flows.json')['flows'] as Map)
      .cast<String, dynamic>();
  for (final flow in ['gradeInsights', 'gradeScope', 'setGradeFilters']) {
    _expect(definitions.containsKey(flow), 'grade analysis flow $flow missing');
  }
  final academicsFlow = jsonEncode(definitions['refreshAcademics']);
  _expect(
    academicsFlow.contains('w62WeightedText'),
    'weighted average text still reaches the summary card',
  );
  stdout.writeln('OK V83/4 compact filter API and grade analysis flows');
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: dart verify_v2_0_1_83_cumulative.dart <0.1.83-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = args.single;
  final package = await PluginPackage.fromDirectory(Directory(dir));
  final plugin = package.toExternalPlugin();

  _structure(dir, plugin);
  _gradeUi81(dir);
  await _auth(plugin);
  _flowsMerged(dir);
  stdout.writeln('ALL PASS 0.1.83 cumulative leaf');
}
