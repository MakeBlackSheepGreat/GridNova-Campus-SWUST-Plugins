import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const _pluginId = 'cn.swust.campus-v2';
const _phone = '13800138000';
const _code = '123456';
const _mobileUaPart = 'Android';

class _ScenarioTransport implements NetworkTransport {
  final List<TransportRequest> requests = [];

  bool hasSmsForm = true;
  bool bind = true;
  bool sendSuccess = true;
  bool wrongCode = false;
  bool captchaOnLogin = false;
  bool sessionExpired = false;
  int loginPageCalls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    final url = request.url.toString();
    if (request.method == 'GET' && url.contains('/authserver/login')) {
      loginPageCalls++;
      final dynamicInput = hasSmsForm ? '<input name="dynamicCode">' : '';
      return TransportResponse(
        status: 200,
        body:
            '<html><form><input name="execution" '
            'value="exec-smoke-$loginPageCalls">$dynamicInput</form></html>',
        finalUri: request.url,
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'GET' &&
        url.contains('/authserver/getMobileSmsLoginSetting')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({'success': true, 'bind': bind}),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'POST' &&
        url.contains('/authserver/getDynamicCode')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({
          'success': sendSuccess,
          'msg': sendSuccess ? '动态码已发送' : '发送失败',
        }),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'POST' && url.contains('/authserver/login')) {
      if (wrongCode) {
        return TransportResponse(
          status: 200,
          body:
              '<html><form><input name="dynamicCode" '
              'value=""><input name="lm"></form></html>',
          finalUri: request.url,
          headers: const {'content-type': 'text/html'},
        );
      }
      if (captchaOnLogin) {
        return TransportResponse(
          status: 200,
          body: '<html><div>请输入验证码</div></html>',
          finalUri: request.url,
          headers: const {'content-type': 'text/html'},
        );
      }
      return TransportResponse(
        status: 200,
        body: '<html>主控菜单 gnmkdm xtgl</html>',
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/jwglxt/xtgl/index_initMenu.html',
        ),
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'GET' &&
        url.contains('jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html')) {
      return TransportResponse(
        status: 200,
        body: sessionExpired
            ? '<html><input name="login_slogin"></html>'
            : '{"data":[{"gnmkmc":"学生评价","gnmkdm":"N401605"}]}',
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'POST' && url.contains('xskbcx_cxXsKb.html')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({
          'kbList': [
            {
              'kch': 'C1',
              'kcmc': '合成课程',
              'xm': '合成教师',
              'xf': '2.0',
              'kcxzmc': '必修',
              'xqj': '1',
              'jc': '1-2',
              'zcd': '1-16周',
              'cdmc': '合成教室',
            },
          ],
        }),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'POST' &&
        url.contains('kscx_cxXsksxxIndex.html')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({
          'items': [
            {
              'kch': 'C1',
              'kcmc': '合成课程',
              'kssj': '2026-12-30 09:00-11:00',
              'cdmc': '合成考场',
              'zwh': '01',
              'ksfsmc': '闭卷',
            },
          ],
        }),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'POST' && url.contains('cjcx_cxXsgrcj.html')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({
          'items': [
            {
              'kch': 'C1',
              'kcmc': '合成课程',
              'xf': '2.0',
              'cj': '90',
              'jd': '4.0',
              'kcxzmc': '必修',
              'xnm': '2026',
              'xqm': '3',
            },
          ],
        }),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    if (request.method == 'GET' &&
        url.contains('xsxyqk_cxXsxyqkIndex.html')) {
      String table(List<String> names) {
        const header =
            '<tr><th>修读状态</th><th>成绩学年</th><th>学期</th>'
            '<th>课程号</th><th></th><th>课程名称</th><th>学时</th>'
            '<th>课程性质</th><th>学分</th><th>课程类别</th>'
            '<th>最大成绩</th><th>绩点</th><th>成绩</th><th>补考</th>'
            '<th>重修</th><th>建议修读学年</th><th>学期</th>'
            '<th>课程重要性系数</th></tr>';
        final rows = names
            .map(
              (name) =>
                  '<tr><td>未修</td><td></td><td></td><td>C1</td><td></td>'
                  '<td>$name</td><td>32</td><td>必修</td><td>2</td>'
                  '<td>通识必修</td><td></td><td></td><td></td>'
                  '<td></td><td></td><td>2026</td><td>秋</td>'
                  '<td>1</td></tr>',
            )
            .join();
        return '<table class="table text-center"><thead>$header</thead>'
            '<tbody>$rows</tbody></table>';
      }

      return TransportResponse(
        status: 200,
        body:
            '${table(['必修合成课程'])}${table(['限选合成课程'])}'
            '${table(['其他合成课程'])}',
        finalUri: request.url,
        headers: const {'content-type': 'text/html'},
      );
    }
    throw StateError('unexpected request: ${request.method} $url');
  }
}

ExternalPlugin _loadPlugin(Directory directory) {
  final manifest = jsonDecode(
    File('${directory.path}/manifest.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final flows = jsonDecode(
    File('${directory.path}/flows.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final views = jsonDecode(
    File('${directory.path}/views.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return ExternalPlugin.fromJson(
    manifestSource: jsonEncode(manifest),
    flowsSource: jsonEncode(flows),
    viewsSource: jsonEncode(views),
  );
}

/// Build a broker whose grant comes from the real manifest.
HostBroker _realBroker(
  ExternalPlugin plugin,
  _ScenarioTransport transport,
  PluginStorage storage,
) => HostBroker(
  transport: transport,
  grants: {plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest)},
  storage: storage,
);

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

Future<({Map<String, Object> outputs, HostBroker broker})> _runSms(
  ExternalPlugin plugin,
  _ScenarioTransport transport,
  PluginStorage storage, {
  List<String>? promptLog,
  bool cancelCode = false,
}) async {
  final broker = _realBroker(plugin, transport, storage);
  final outputs = await plugin.runFlow(
    'smsLogin',
    broker: broker,
    prompts: (fields) async {
      final names = fields.map((f) => f.name).toList();
      promptLog?.add(names.join(','));
      if (names.length == 1 && names.single == 'phone') {
        return {'phone': _phone};
      }
      if (names.contains('code')) {
        if (cancelCode) {
          throw const PluginFailure('FLOW_PROMPT_CANCELLED', '用户取消了输入');
        }
        if (names.length == 1 && names.single == 'code') {
          return {'code': _code};
        }
      }
      throw StateError('unexpected prompt fields: $names');
    },
  );
  return (outputs: outputs, broker: broker);
}

Future<void> _assertNoCredentialLeak(
  Map<String, Object> outputs,
  PluginStorage storage,
  _ScenarioTransport transport,
  HostBroker broker,
) async {
  final serializedOutput = jsonEncode(outputs);
  _expect(!serializedOutput.contains(_phone), 'outputs must not contain phone');
  _expect(!serializedOutput.contains(_code), 'outputs must not contain code');
  for (final key in ['authenticated']) {
    final value = await storage.read(_pluginId, key);
    _expect(value != null, 'expected storage key $key');
    _expect(!value.toString().contains(_phone), 'storage must not contain phone');
    _expect(!value.toString().contains(_code), 'storage must not contain code');
  }
  final trace = jsonEncode(broker.trace);
  _expect(trace.contains('request'), 'trace should record request metadata');
  _expect(!trace.contains(_phone), 'trace must not contain phone');
  _expect(!trace.contains(_code), 'trace must not contain code');
  _expect(transport.requests.isNotEmpty, 'transport should have requests');
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart verify_v2_0_1_32.dart <0.1.32-plugin-dir>');
    exitCode = 64;
    return;
  }
  final plugin = _loadPlugin(Directory(args.single));

  // 1) SMS login: one trigger, phone -> send code -> code -> verified session.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final prompts = <String>[];
    final result = await _runSms(
      plugin,
      transport,
      storage,
      promptLog: prompts,
    );
    final out = result.outputs;
    _expect(
      prompts.length == 2 && prompts[0] == 'phone',
      'SMS flow must prompt phone first then code/term',
    );
    _expect(prompts[1] == 'code', 'second prompt must ask code only');
    _expect(
      transport.requests.map((r) => '${r.method} ${r.url}').toList().join('\n') ==
          [
            'GET https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin',
            'GET https://cas.swust.edu.cn/authserver/getMobileSmsLoginSetting',
            'POST https://cas.swust.edu.cn/authserver/getDynamicCode',
            'GET https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin',
            'POST https://cas.swust.edu.cn/authserver/login',
            'GET https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html',
          ].join('\n'),
      'SMS login request sequence mismatch',
    );
    _expect(
      transport.requests.take(5).every(
        (r) => (r.headers['User-Agent'] ?? '').contains(_mobileUaPart),
      ),
      'CAS SMS requests must use mobile UA',
    );
    _expect(
      (transport.requests.last.headers['User-Agent'] ?? '').contains(
        'Windows NT',
      ),
      'JW service-list verification uses desktop UA',
    );
    _expect(
      transport.requests[2].formBody?['mobile'] == _phone,
      'send code must post mobile',
    );
    final loginForm = transport.requests[4].formBody!;
    _expect(
      loginForm['username'] == _phone &&
          loginForm['dynamicCode'] == _code &&
          loginForm['execution'] == 'exec-smoke-2' &&
          loginForm['lm'] == 'dynamicLogin' &&
          loginForm['_eventId'] == 'submit',
      'SMS login form contract mismatch: $loginForm',
    );
    _expect(out['authenticated'] == '1', 'login must require verified success');
    _expect(
      (out['loginSuccessText'] ?? '').toString().contains('已认证'),
      'success text only after assertions',
    );
    _expect(
      transport.requests.where((r) => r.url.path.endsWith('getDynamicCode')).length == 1,
      'one user trigger must send only one code',
    );
    await _assertNoCredentialLeak(
      out,
      storage,
      transport,
      result.broker,
    );
    final refreshed = await plugin.runFlow(
      'refreshAuth',
      broker: _realBroker(plugin, transport, storage),
      prompts: (_) async => throw StateError('refreshAuth must not prompt'),
    );
    _expect(
      refreshed['authenticated'] == '1',
      'refreshAuth must restore only non-secret auth state',
    );
    stdout.writeln(
      'OK smsLogin one-trigger flow (prompts=2, requests=6, verified=service-list)',
    );
  }

  // 2) Failure / cancellation paths never claim authenticated.
  {
    final transport = _ScenarioTransport()..wrongCode = true;
    final storage = MemoryPluginStorage();
    try {
      await _runSms(plugin, transport, storage);
      throw StateError('wrong code should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('动态码不正确'), 'wrong code message');
    }
    _expect(
      await storage.read(_pluginId, 'authenticated') == null,
      'failed login must not persist authenticated',
    );

    final cancelTransport = _ScenarioTransport();
    final cancelStorage = MemoryPluginStorage();
    try {
      await _runSms(plugin, cancelTransport, cancelStorage, cancelCode: true);
      throw StateError('cancel should fail');
    } on PluginFailure catch (e) {
      _expect(e.code == 'FLOW_PROMPT_CANCELLED', 'cancel error code');
    }
    _expect(
      await cancelStorage.read(_pluginId, 'authenticated') == null,
      'cancelled login must not persist authenticated',
    );
    // Retry after cancel succeeds without false success.
    final retryTransport = _ScenarioTransport();
    final retryResult = await _runSms(
      plugin,
      retryTransport,
      cancelStorage,
    );
    _expect(
      retryResult.outputs['authenticated'] == '1',
      'retry after cancel succeeds',
    );

    final sendFailTransport = _ScenarioTransport()..sendSuccess = false;
    final sendFailStorage = MemoryPluginStorage();
    try {
      await _runSms(plugin, sendFailTransport, sendFailStorage);
      throw StateError('send failure should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('发送失败'), 'send failure message');
    }
    _expect(
      sendFailTransport.requests
              .where((r) => r.url.path.endsWith('getDynamicCode'))
              .length ==
          1,
      'send failure should not resend within one trigger',
    );
    _expect(
      await sendFailStorage.read(_pluginId, 'authenticated') == null,
      'send failure must not authenticate',
    );

    final unbound = _ScenarioTransport()..bind = false;
    final unboundStorage = MemoryPluginStorage();
    try {
      await _runSms(plugin, unbound, unboundStorage);
      throw StateError('unbound phone should fail before sending');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('未绑定'), 'unbound message');
    }
    _expect(
      unbound.requests.every((r) => !r.url.path.endsWith('getDynamicCode')),
      'unbound phone must not send SMS',
    );

    final noForm = _ScenarioTransport()..hasSmsForm = false;
    final noFormStorage = MemoryPluginStorage();
    try {
      await _runSms(plugin, noForm, noFormStorage);
      throw StateError('missing SMS form should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('内置浏览器'), 'fallback guidance message');
    }
    stdout.writeln(
      'OK SMS failure/cancel/retry contracts (no false authenticated state)',
    );
  }

  // 3) Sync requires authentication and distinguishes light vs full requests.
  {
    final emptyStorage = MemoryPluginStorage();
    final emptyTransport = _ScenarioTransport();
    try {
      await plugin.runFlow(
        'lightSync',
        broker: _realBroker(plugin, emptyTransport, emptyStorage),
        prompts: (_) async => {},
      );
      throw StateError('unauthenticated sync should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('统一认证'), 'unauthenticated sync message');
    }
    _expect(emptyTransport.requests.isEmpty, 'no network without auth');

    Future<(_ScenarioTransport, MemoryPluginStorage)> login() async {
      final transport = _ScenarioTransport();
      final storage = MemoryPluginStorage();
      await _runSms(plugin, transport, storage);
      transport.requests.clear();
      return (transport, storage);
    }

    final (lightTransport, lightStorage) = await login();
    final lightPromptFields = <String>[];
    final light = await plugin.runFlow(
      'lightSync',
      broker: _realBroker(plugin, lightTransport, lightStorage),
      prompts: (fields) async {
        final names = fields.map((f) => f.name).toList();
        lightPromptFields.add(names.join(','));
        return {'termYear': '2026', 'termXqm': '3'};
      },
    );
    _expect(
      lightPromptFields.length == 1 &&
          lightPromptFields.single == 'termYear,termXqm',
      'light sync only asks term selection at sync time',
    );
    _expect(lightTransport.requests.length == 3, 'light sync request count');
    _expect(
      lightTransport.requests.map((r) => r.url.path).toList().join(',') ==
          '/xbsy/xbsy_cxJsxsMenuList.html,/kbcx/xskbcx_cxXsKb.html,'
              '/kwgl/kscx_cxXsksxxIndex.html',
      'light sync request scope mismatch',
    );
    _expect(
      (light['syncCourses'] as List).length == 1 &&
          (light['syncSessions'] as List).length == 1 &&
          (light['syncExams'] as List).length == 1 &&
          !light.containsKey('syncGrades'),
      'light sync outputs must stay current-term only',
    );
    _expect(
      light['syncSummary'].toString().contains('轻量同步完成（仅预览）') &&
          light['syncSummary'].toString().contains('尚未写回'),
      'light sync must declare preview-only scope',
    );
    _expect(light['syncDone'] == '1', 'light sync done flag');
    stdout.writeln('OK lightSync real current-term query (requests=3, preview)');

    final (fullTransport, fullStorage) = await login();
    final fullBroker = _realBroker(plugin, fullTransport, fullStorage);
    final Map<String, Object> full;
    final fullPromptFields = <String>[];
    try {
      full = await plugin.runFlow(
        'fullSync',
        broker: fullBroker,
        prompts: (fields) async {
          final names = fields.map((f) => f.name).toList();
          fullPromptFields.add(names.join(','));
          return {'termYear': '2026', 'termXqm': '3'};
        },
      );
    } catch (error) {
      stderr.writeln('fullSync trace: ${jsonEncode(fullBroker.trace)}');
      rethrow;
    }
    _expect(
      fullPromptFields.length == 1 &&
          fullPromptFields.single == 'termYear,termXqm',
      'full sync only asks term selection at sync time',
    );
    _expect(fullTransport.requests.length == 5, 'full sync request count');
    _expect(
      fullTransport.requests.map((r) => r.url.path).toList().join(',') ==
          '/xbsy/xbsy_cxJsxsMenuList.html,/kbcx/xskbcx_cxXsKb.html,'
              '/kwgl/kscx_cxXsksxxIndex.html,/cjcx/cjcx_cxXsgrcj.html,'
              '/xsxy/xsxyqk_cxXsxyqkIndex.html',
      'full sync request scope mismatch',
    );
    _expect(
      (full['syncGrades'] as List).length == 1 &&
          (full['syncPlanRequired'] as List).length == 1 &&
          (full['syncPlanElective'] as List).length == 1 &&
          (full['syncPlanOther'] as List).length == 1,
      'full sync outputs must include grades and plan tables',
    );
    _expect(
      full['syncSummary'].toString().contains('全量同步完成（仅预览）') &&
          full['syncSummary'].toString().contains('尚未写回'),
      'full sync must declare preview-only scope',
    );
    _expect(
      (full['syncPlanRequired'] as List).first['courseName'] == '必修合成课程',
      'full sync plan table mapping',
    );
    stdout.writeln('OK fullSync broader query (requests=5, preview, distinct flow)');

    // Expired session must fail clearly after authentication.
    final (expiredTransport, expiredStorage) = await login();
    expiredTransport.sessionExpired = true;
    try {
      await plugin.runFlow(
        'lightSync',
        broker: _realBroker(plugin, expiredTransport, expiredStorage),
        prompts: (_) async => {'termYear': '2026', 'termXqm': '3'},
      );
      throw StateError('expired session should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('重新认证'), 'expired session message');
    }
    stdout.writeln('OK expired session rejects sync and asks re-auth');
  }
}
