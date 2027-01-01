import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const _pluginId = 'cn.swust.campus-v2';
const _phone = '13800138000';
const _masked = '138****8000';
const _code = '123456';

class _FakeSessionBridge implements HostSessionBridge {
  String? masked;
  DateTime? activatedAt;

  bool get signedIn => masked != null;

  @override
  Map<String, Object?> fieldsFor(String pluginId) => {
    'authState': signedIn ? 'signedIn' : 'signedOut',
    'authPhoneMasked': masked ?? '',
    'authLastAtText': signedIn ? '刚刚' : '',
    'authLastAtIso': activatedAt?.toIso8601String() ?? '',
    'needsReauth': false,
    'authenticated': signedIn ? '1' : '',
  };

  @override
  Map<String, Object?> activate(String pluginId, String identifier) {
    final digits = identifier.replaceAll(RegExp(r'[^0-9]'), '');
    masked = digits.length >= 7
        ? '${digits.substring(0, 3)}****'
              '${digits.substring(digits.length - 4)}'
        : '***';
    activatedAt = DateTime.now();
    return fieldsFor(pluginId);
  }

  @override
  Future<Map<String, Object?>> logout(String pluginId) async {
    masked = null;
    activatedAt = null;
    return fieldsFor(pluginId);
  }
}

class _ScenarioTransport implements NetworkTransport {
  final List<TransportRequest> requests = [];

  bool sendSuccess = true;
  bool wrongCode = false;
  bool captchaOnLogin = false;
  bool hasSmsForm = true;
  bool sessionExpired = false;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    final url = request.url.toString();
    if (request.method == 'GET' && url.contains('/authserver/login')) {
      return TransportResponse(
        status: 200,
        body: hasSmsForm
            ? '<html><form><input name="execution" value="exec-1">'
                  '<input name="dynamicCode"></form></html>'
            : '<html><form>账号密码登录</form></html>',
        finalUri: request.url,
        headers: const {'content-type': 'text/html'},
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
    if (request.method == 'POST' && url.endsWith('/authserver/login')) {
      if (wrongCode) {
        return TransportResponse(
          status: 200,
          body:
              '<html><form><input name="dynamicCode">'
              '<input name="lm"></form></html>',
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
        body: '<html>主控菜单 gnmkdm</html>',
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/jwglxt/xtgl/index_initMenu.html',
        ),
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'GET' &&
        url.contains('xbsy_cxJsxsMenuList.html')) {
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
              'zhxs': '32',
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
              'xnm': '2026',
              'xqm': '3',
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
              'xnm': '2026',
              'xqm': '3',
              'xf': '2.0',
              'cj': '90',
              'jd': '4.0',
              'kcxzmc': '必修',
              'kcbj': '通识必修',
              'khfsmc': '考试',
            },
            {
              'kch': 'C2',
              'kcmc': '历史课程',
              'xnm': '2025',
              'xqm': '12',
              'xf': '3.0',
              'cj': '优秀',
              'jd': '4.5',
              'kcxzmc': '限选',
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
  return ExternalPlugin.fromJson(
    manifestSource: File('${directory.path}/manifest.json').readAsStringSync(),
    flowsSource: File('${directory.path}/flows.json').readAsStringSync(),
    viewsSource: File('${directory.path}/views.json').readAsStringSync(),
  );
}

Map<String, Object?> _hostContext({
  bool recommendedFull = true,
  bool hasSuccess = false,
  bool hasSyncResult = false,
  bool needsLogin = false,
  bool offline = false,
  String? syncResultStatus,
  String activeSemesterId = '2026-2027-1',
  String authState = 'signedOut',
}) => {
  'authState': authState,
  'authPhoneMasked': authState == 'signedOut' ? '' : _masked,
  'authLastAtText': authState == 'signedOut' ? '' : '刚刚',
  'authLastAtIso': authState == 'signedOut' ? '' : '2026-12-24T10:00:00.000',
  'needsReauth': false,
  'authenticated': authState == 'signedOut' ? '' : '1',
  'activeSemesterId': activeSemesterId,
  'activeSemesterName': activeSemesterId == '2026-2027-1'
      ? '2026-2027学年第一学期'
      : '',
  'activeSemesterStartDate': activeSemesterId == '2026-2027-1'
      ? '2026-08-31'
      : '',
  'activeSemesterTotalWeeks': 20,
  'recommendedFull': recommendedFull,
  'hasSuccessfulSync': hasSuccess,
  'lastSuccessfulSyncText': hasSuccess
      ? '上次同步成功 2026-12-24 10:00'
      : '暂无成功同步记录',
  'lastSuccessfulSyncAt': hasSuccess ? '2026-12-24T10:00:00.000' : '',
  'syncBusy': false,
  'hasSyncResult': hasSyncResult,
  'syncResultSummary': hasSyncResult ? '已写回：课程 +1' : '',
  'syncResultChanges': hasSyncResult ? '课程 +1 · 时段 +1 · 成绩 +2 · 考试 +1 · 更新 0' : '',
  'syncResultNeedsLogin': needsLogin,
  'syncResultOffline': offline,
  'syncResultStatus':
      syncResultStatus ??
      (hasSyncResult ? (needsLogin || offline ? 'failed' : 'success') : ''),
};

HostBroker _broker(
  ExternalPlugin plugin,
  _ScenarioTransport transport,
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

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

Future<Map<String, Object>> _run(
  ExternalPlugin plugin,
  String flow,
  _ScenarioTransport transport,
  PluginStorage storage,
  HostSessionBridge session, {
  Map<String, Object?> initialVars = const {},
}) => plugin.runFlow(
  flow,
  broker: _broker(plugin, transport, storage, session),
  prompts: (_) async => throw StateError('flow $flow must not prompt'),
  initialVars: initialVars,
);

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart verify_v2_0_1_33.dart <0.1.33-plugin-dir>');
    exitCode = 64;
    return;
  }
  final plugin = _loadPlugin(Directory(args.single));

  // 1) refreshSources derives source state/count/status from host context.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final initial = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(),
    );
    _expect(initial['jwglxtEnabled'] == true, 'default jwglxt enabled');
    _expect(initial['jwglxtEnabledCount'] == '1', 'enabled count 1');
    _expect(initial['jwglxtBorderTone'] == 'accent', 'enabled border tone');
    _expect(initial['jwglxtStatusLabel'] == '未同步', 'initial status');
    _expect(initial['jwglxtStatusTone'] == 'neutral', 'initial status tone');

    final reauth = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(hasSyncResult: true, needsLogin: true),
    );
    _expect(reauth['jwglxtStatusLabel'] == '需要重新登录', 'reauth status');
    _expect(reauth['jwglxtStatusTone'] == 'warning', 'reauth tone');

    final offline = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(hasSyncResult: true, offline: true),
    );
    _expect(offline['jwglxtStatusLabel'] == '同步失败', 'offline status');
    _expect(offline['jwglxtStatusTone'] == 'danger', 'offline tone');

    final success = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(hasSyncResult: true),
    );
    _expect(success['jwglxtStatusLabel'] == '同步成功', 'success status');
    _expect(success['jwglxtStatusTone'] == 'success', 'success tone');

    final cancelled = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(
        hasSyncResult: true,
        syncResultStatus: 'cancelled',
      ),
    );
    _expect(cancelled['jwglxtStatusLabel'] == '未同步', 'cancelled not success');
    _expect(cancelled['jwglxtStatusTone'] == 'neutral', 'cancelled tone neutral');

    final failed = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(
        hasSyncResult: true,
        syncResultStatus: 'failed',
      ),
    );
    _expect(failed['jwglxtStatusLabel'] == '同步失败', 'failed status');
    _expect(failed['jwglxtStatusTone'] == 'danger', 'failed tone');
    stdout.writeln(
      'OK refreshSources (defaults, count, success/cancel/fail/auth/offline status)',
    );
  }

  // 2) toggleJwglxt persists bool and refresh recomputes count/tone.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final off = await _run(
      plugin,
      'toggleJwglxt',
      transport,
      storage,
      session,
      initialVars: {'value': false},
    );
    _expect(off['jwglxtEnabled'] == false, 'toggle emits false');
    _expect(
      await storage.read(_pluginId, 'source_jwglxt_enabled') == false,
      'storage stores false',
    );
    final refreshed = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(),
    );
    _expect(refreshed['jwglxtEnabled'] == false, 'refresh reads false');
    _expect(refreshed['jwglxtEnabledCount'] == '0', 'count 0');
    _expect(refreshed['jwglxtBorderTone'] == 'card', 'disabled border tone');
    final on = await _run(
      plugin,
      'toggleJwglxt',
      transport,
      storage,
      session,
      initialVars: {'value': true},
    );
    _expect(on['jwglxtEnabled'] == true, 'toggle back true');
    stdout.writeln('OK toggleJwglxt persistence and refresh');
  }

  // 3) Unavailable sources emit truthful notices and never touch network.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final aexp = await _run(
      plugin,
      'toggleAexp',
      transport,
      storage,
      session,
    );
    final matrix = await _run(
      plugin,
      'toggleMatrix',
      transport,
      storage,
      session,
    );
    _expect(
      aexp['sourceNotice'].toString().contains('暂未接入实验教务系统'),
      'aexp unavailable notice',
    );
    _expect(
      matrix['sourceNotice'].toString().contains('暂未接入老教务系统'),
      'matrix unavailable notice',
    );
    _expect(transport.requests.isEmpty, 'unavailable sources no network');
    stdout.writeln('OK unavailable legacy/experimental sources are truthful');
  }

  // 4) sendSmsCode: explicit code request, validation and failure retry.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final ok = await _run(
      plugin,
      'sendSmsCode',
      transport,
      storage,
      session,
      initialVars: {'phone': _phone},
    );
    _expect(ok['smsInfo'] == '动态码已发送，请查收短信', 'send info');
    _expect(ok['smsError'] == '', 'send clears error');
    _expect(transport.requests.length == 1, 'one request to send code');
    final req = transport.requests.single;
    _expect(
      req.method == 'POST' && req.url.path.endsWith('/authserver/getDynamicCode'),
      'send code endpoint',
    );
    _expect(req.formBody?['mobile'] == _phone, 'send code mobile');
    _expect(
      (req.headers['User-Agent'] ?? '').contains('Android'),
      'send code mobile UA',
    );
    _expect(
      !jsonEncode(ok).contains(_phone),
      'send outputs must not leak phone',
    );

    final badPhoneTransport = _ScenarioTransport();
    try {
      await _run(
        plugin,
        'sendSmsCode',
        badPhoneTransport,
        storage,
        session,
        initialVars: {'phone': '12345'},
      );
      throw StateError('bad phone should fail');
    } on PluginFailure catch (e) {
      _expect(e.message == '请输入正确的 11 位手机号', 'bad phone message');
    }
    _expect(badPhoneTransport.requests.isEmpty, 'bad phone no network');

    final failTransport = _ScenarioTransport()..sendSuccess = false;
    try {
      await _run(
        plugin,
        'sendSmsCode',
        failTransport,
        storage,
        session,
        initialVars: {'phone': _phone},
      );
      throw StateError('send failure should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('发送失败'), 'send failure message');
    }
    stdout.writeln(
      'OK sendSmsCode (one mobile request, validation, failure retry path)',
    );
  }

  // 5) loginWithSms: execution submit, menu proof, session_activate, follow-up.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final broker = _broker(plugin, transport, storage, session);
    final out = await plugin.runFlow(
      'loginWithSms',
      broker: broker,
      prompts: (_) async => throw StateError('login flow must not prompt'),
      initialVars: {'phone': _phone, 'code': _code},
    );
    _expect(transport.requests.length == 3, 'login uses 3 requests');
    _expect(
      transport.requests.map((r) => '${r.method} ${r.url.path}').join('\n') ==
          [
            'GET /authserver/login',
            'POST /authserver/login',
            'GET /xbsy/xbsy_cxJsxsMenuList.html',
          ].join('\n'),
      'login request sequence',
    );
    final submit = transport.requests[1];
    _expect(
      submit.formBody?['username'] == _phone &&
          submit.formBody?['dynamicCode'] == _code &&
          submit.formBody?['execution'] == 'exec-1' &&
          submit.formBody?['_eventId'] == 'submit' &&
          submit.formBody?['lm'] == 'dynamicLogin',
      'login form contract',
    );
    _expect(
      (submit.headers['User-Agent'] ?? '').contains('Android') &&
          (transport.requests.last.headers['User-Agent'] ?? '').contains(
            'Windows NT',
          ),
      'CAS mobile UA and menu desktop UA',
    );
    _expect(out['authenticated'] == '1', 'authenticated emitted');
    _expect(out['loginSucceeded'] == '1', 'loginSucceeded emitted');
    _expect(out['authPhoneMasked'] == _masked, 'masked phone emitted');
    _expect(
      out['afterLoginFullAction'] == 'fullSync' &&
          out['afterLoginWeeklyAction'] == 'lightSync',
      'post-login follow-up actions must match page.actions keys',
    );
    _expect(session.signedIn && session.masked == _masked, 'session activated');
    _expect(
      await storage.read(_pluginId, 'authenticated') == null,
      'auth flag not persisted by plugin',
    );
    _expect(!jsonEncode(out).contains(_phone), 'outputs no raw phone');
    _expect(!jsonEncode(out).contains(_code), 'outputs no raw code');
    final brokerTrace = jsonEncode(broker.trace);
    _expect(brokerTrace.contains('session_activate'), 'trace records activation');
    _expect(!brokerTrace.contains(_phone), 'trace no raw phone');
    _expect(!brokerTrace.contains(_code), 'trace no raw code');

    // Wrong code keeps unauthenticated and allows retry.
    final wrongTransport = _ScenarioTransport()..wrongCode = true;
    final wrongSession = _FakeSessionBridge();
    try {
      await _run(
        plugin,
        'loginWithSms',
        wrongTransport,
        storage,
        wrongSession,
        initialVars: {'phone': _phone, 'code': _code},
      );
      throw StateError('wrong code should fail');
    } on PluginFailure catch (e) {
      _expect(e.message == '账号或动态码不正确', 'wrong code message');
    }
    _expect(!wrongSession.signedIn, 'wrong code no session');

    final captchaTransport = _ScenarioTransport()..captchaOnLogin = true;
    final captchaSession = _FakeSessionBridge();
    try {
      await _run(
        plugin,
        'loginWithSms',
        captchaTransport,
        storage,
        captchaSession,
        initialVars: {'phone': _phone, 'code': _code},
      );
      throw StateError('captcha should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('图形验证码'), 'captcha message');
    }
    _expect(!captchaSession.signedIn, 'captcha no session');

    final noFormTransport = _ScenarioTransport()..hasSmsForm = false;
    final noFormSession = _FakeSessionBridge();
    try {
      await _run(
        plugin,
        'loginWithSms',
        noFormTransport,
        storage,
        noFormSession,
        initialVars: {'phone': _phone, 'code': _code},
      );
      throw StateError('missing SMS form should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('短信登录暂不可用'), 'missing form message');
    }
    _expect(noFormTransport.requests.length == 1, 'missing form stops early');
    stdout.writeln(
      'OK loginWithSms (execution, menu proof, session activate, follow-up, failures)',
    );
  }

  // 6) signOut clears host session and emits signed-out values.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    await _run(
      plugin,
      'loginWithSms',
      transport,
      storage,
      session,
      initialVars: {'phone': _phone, 'code': _code},
    );
    _expect(session.signedIn, 'logged in before signout');
    final out = await _run(
      plugin,
      'signOut',
      transport,
      storage,
      session,
    );
    _expect(!session.signedIn, 'signout clears host session');
    _expect(
      out['authenticated'] == '' &&
          out['authPhoneMasked'] == '' &&
          out['loginSucceeded'] == '',
      'signout outputs signed-out values',
    );
    stdout.writeln('OK signOut clears host memory session and emits signed-out');
  }

  // 7) lightSync: real 3-request query, term derivation, standard keys.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final out = await _run(
      plugin,
      'lightSync',
      transport,
      storage,
      session,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 3, 'light requests');
    _expect(
      transport.requests.map((r) => r.url.path).join(',') ==
          '/xbsy/xbsy_cxJsxsMenuList.html,/kbcx/xskbcx_cxXsKb.html,'
              '/kwgl/kscx_cxXsksxxIndex.html',
      'light request scope',
    );
    final timetable = transport.requests[1];
    _expect(
      timetable.formBody?['xnm'] == '2026' &&
          timetable.formBody?['xqm'] == '3' &&
          timetable.formBody?['kzlx'] == 'ck',
      'derived term form for timetable',
    );
    _expect(out['writeback'] == true, 'light writeback marker');
    _expect(out['syncScope'] == 'weekly', 'light scope');
    _expect(out['syncMode'] == '轻量同步', 'light mode');
    _expect(out['syncDone'] == '1', 'light done');
    _expect((out['courses'] as List).length == 1, 'light courses');
    _expect((out['sessions'] as List).length == 1, 'light sessions');
    _expect((out['exams'] as List).length == 1, 'light exams');
    _expect(!out.containsKey('grades'), 'light has no grades');
    final course = (out['courses'] as List).first as Map;
    _expect(
      course['semesterId'] == '2026-2027-1' && course['name'] == '合成课程',
      'course standard mapping',
    );
    final exam = (out['exams'] as List).first as Map;
    _expect(
      exam['semesterId'] == '2026-2027-1' &&
          exam['examDate'] == '2026-12-30' &&
          exam['startTime'] == '09:00' &&
          exam['endTime'] == '11:00',
      'exam standard mapping/date split',
    );
    final semesters = out['semesters'] as List;
    _expect(
      semesters.length == 1 &&
          (semesters.first as Map)['id'] == '2026-2027-1' &&
          (semesters.first as Map)['startDate'] == '2026-08-31',
      'semesters metadata',
    );
    _expect((out['syncCourses'] as List).length == 1, 'light preview alias');
    final mapped = DeclarativeImportMapper.fromOutputs(
      out,
      sourceId: _pluginId,
    );
    _expect(
      mapped.courses.length == 1 &&
          mapped.sessions.length == 1 &&
          mapped.exams.length == 1 &&
          mapped.grades.isEmpty,
      'light outputs map to neutral FetchBundle',
    );
    stdout.writeln(
      'OK lightSync (3 requests, term mapping, standard writeback bundle)',
    );
  }

  // 8) fullSync: 5 requests, grades semester mapping, plan previews only.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final out = await _run(
      plugin,
      'fullSync',
      transport,
      storage,
      session,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 5, 'full requests');
    _expect(
      transport.requests.map((r) => r.url.path).join(',') ==
          '/xbsy/xbsy_cxJsxsMenuList.html,/kbcx/xskbcx_cxXsKb.html,'
              '/kwgl/kscx_cxXsksxxIndex.html,/cjcx/cjcx_cxXsgrcj.html,'
              '/xsxy/xsxyqk_cxXsxyqkIndex.html',
      'full request scope',
    );
    _expect(out['syncScope'] == 'full', 'full scope');
    _expect(out['syncMode'] == '全量同步', 'full mode');
    _expect(out['writeback'] == true, 'full writeback marker');
    final grades = out['grades'] as List;
    _expect(grades.length == 2, 'full grades mapped');
    final first = grades.first as Map;
    final second = grades[1] as Map;
    _expect(
      first['semesterId'] == '2026-2027-1' &&
          first['courseName'] == '合成课程' &&
          first['scoreText'] == '90',
      'grade semester/year mapping',
    );
    _expect(
      second['semesterId'] == '2025-2026-2' &&
          second['scoreText'] == '优秀' &&
          second['score'] == '优秀',
      'historical grade mapping and text score preserved',
    );
    _expect((out['syncGrades'] as List).length == 2, 'full preview alias');
    _expect((out['syncPlanRequired'] as List).length == 1, 'plan preview required');
    _expect((out['syncPlanElective'] as List).length == 1, 'plan preview elective');
    _expect((out['syncPlanOther'] as List).length == 1, 'plan preview other');
    final mapped = DeclarativeImportMapper.fromOutputs(
      out,
      sourceId: _pluginId,
    );
    _expect(
      mapped.courses.length == 1 &&
          mapped.sessions.length == 1 &&
          mapped.exams.length == 1 &&
          mapped.grades.length == 2,
      'full outputs map to neutral FetchBundle',
    );
    stdout.writeln(
      'OK fullSync (5 requests, historical grade semesters, plan preview only)',
    );
  }

  // 9) Source disabled, bad semester, expired session fail before writeback.
  {
    final transport = _ScenarioTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    await storage.write(_pluginId, 'source_jwglxt_enabled', false);
    try {
      await _run(
        plugin,
        'lightSync',
        transport,
        storage,
        session,
        initialVars: _hostContext(authState: 'signedIn'),
      );
      throw StateError('disabled source should fail');
    } on PluginFailure catch (e) {
      _expect(e.message == '没有启用的数据源', 'disabled source message');
    }
    _expect(transport.requests.isEmpty, 'disabled source no request');

    await storage.write(_pluginId, 'source_jwglxt_enabled', true);
    try {
      await _run(
        plugin,
        'lightSync',
        transport,
        storage,
        session,
        initialVars: _hostContext(
          authState: 'signedIn',
          activeSemesterId: 'bad-id',
        ),
      );
      throw StateError('bad semester should fail');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('当前学期不可用'), 'bad semester message');
    }
    _expect(transport.requests.isEmpty, 'bad semester no request');

    final expiredTransport = _ScenarioTransport()..sessionExpired = true;
    try {
      await _run(
        plugin,
        'lightSync',
        expiredTransport,
        storage,
        session,
        initialVars: _hostContext(authState: 'signedIn'),
      );
      throw StateError('expired session should fail');
    } on PluginFailure catch (e) {
      _expect(
        e.message == '登录状态已失效，请重新验证手机号',
        'expired session message',
      );
    }
    _expect(expiredTransport.requests.length == 1, 'expired stops after probe');
    stdout.writeln(
      'OK sync guards (disabled source, invalid semester, expired session)',
    );
  }
}
