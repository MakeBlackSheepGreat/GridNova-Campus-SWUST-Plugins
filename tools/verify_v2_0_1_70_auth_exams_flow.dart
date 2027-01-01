// 0.1.70 会话失效验证码恢复与考试轻量同步流程离线验证。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_70_auth_exams_flow.dart
//
// 只读插件源码 JSON，使用合成 HTML、假传输与假会话桥，0 网络、0 设备。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.70';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.69';

const String _casLoginPage = '''
<!doctype html><html><body>
<form id="casLoginForm" method="post">
  <input type="hidden" name="execution" value="e1s1"/>
  <input id="username" name="username" type="text"/>
  <input id="password" name="password" type="password"/>
  <input id="captcha" name="captcha" type="text"/>
  <input type="hidden" name="lm" value="usernameLogin"/>
  <img id="imgCode" src="/authserver/captcha?ts=7"/>
</form>
</body></html>
''';

const String _jwxtHome = '''
<!doctype html><html><body><div id="app">教务首页</div></body></html>
''';

const String _menuPage = '''
<!doctype html><html><body>
<ul><li class="gnmkmc">学籍信息</li><li class="gnmkmc">考试信息</li></ul>
</body></html>
''';

const String _loginPage = '''
<!doctype html><html><body>
<form id="casLoginForm"><input name="execution" value="e1s1"/>
<input name="password"/><input name="lm"/></form>
<script>window.location='/authserver/login?service=x';</script>
</body></html>
''';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Object? _stripAction(Object? node, String action) {
  if (node is Map) {
    if (node['type'] == 'button' && node['action'] == action) return null;
    final out = <String, Object?>{};
    for (final entry in node.entries) {
      final value = _stripAction(entry.value, action);
      if (value != null) out[entry.key.toString()] = value;
    }
    return out;
  }
  if (node is List) {
    final out = <Object?>[];
    for (final item in node) {
      final value = _stripAction(item, action);
      if (value != null) out.add(value);
    }
    return out;
  }
  return node;
}

class _ScriptedTransport implements NetworkTransport {
  _ScriptedTransport({this.sessionExpired = false, this.loginSucceeds = true});

  final bool sessionExpired;
  final bool loginSucceeds;
  final List<TransportRequest> requests = [];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    final url = request.url.toString();
    if (request.method == 'GET' && url.contains('/authserver/login')) {
      return TransportResponse(
        status: 200,
        body: _casLoginPage,
        finalUri: request.url,
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'GET' && url.contains('/authserver/captcha')) {
      return TransportResponse(
        status: 200,
        body: '',
        bodyBytes: Uint8List.fromList(List<int>.generate(24, (i) => i + 1)),
        finalUri: request.url,
        headers: const {'content-type': 'image/png'},
      );
    }
    if (request.method == 'POST' && url.contains('/authserver/login')) {
      final form = request.formBody ?? const <String, String>{};
      if (!loginSucceeds ||
          form['captcha'] != 'Ab12' ||
          form['username'] != 'synthetic-user' ||
          form['password'] != 'synthetic-pass') {
        return TransportResponse(
          status: 200,
          body: _casLoginPage,
          finalUri: request.url,
          headers: const {'content-type': 'text/html'},
        );
      }
      return TransportResponse(
        status: 200,
        body: _jwxtHome,
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/xtgl/index_initMenu.html',
        ),
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'GET' &&
        url.contains('xbsy_cxJsxsMenuList.html')) {
      if (sessionExpired) {
        return TransportResponse(
          status: 200,
          body: _loginPage,
          finalUri: Uri.parse(
            'https://cas.swust.edu.cn/authserver/login?service=x',
          ),
          headers: const {'content-type': 'text/html'},
        );
      }
      return TransportResponse(
        status: 200,
        body: _menuPage,
        finalUri: request.url,
        headers: const {'content-type': 'text/html'},
      );
    }
    if (request.method == 'POST' &&
        url.contains('kscx_cxXsksxxIndex.html')) {
      return TransportResponse(
        status: 200,
        body: jsonEncode({
          'items': [
            {
              'xnm': '2026',
              'xqm': '12',
              'kcmc': '线性代数A',
              'kssj': '2027-01-06 09:00-11:00',
              'cdmc': '西区教学楼 305',
              'zwh': '21',
              'ksfsmc': '闭卷',
            },
            {
              'xnm': '2026',
              'xqm': '12',
              'kcmc': '大学物理（下）',
              'kssj': '2027-01-08 14:00~16:00',
              'cdmc': '',
              'zwh': '',
              'ksfsmc': '开卷',
            },
            {
              'xnm': '2026',
              'xqm': '12',
              'kcmc': '',
              'kssj': '2027-01-09 08:00-10:00',
              'cdmc': '东区 101',
              'zwh': '',
              'ksfsmc': '闭卷',
            },
          ],
        }),
        finalUri: request.url,
        headers: const {'content-type': 'application/json'},
      );
    }
    throw StateError('未脚本化的请求：${request.method} $url');
  }
}

class _FakeSession implements HostSessionBridge {
  int activateCalls = 0;
  int verifyCalls = 0;

  @override
  Map<String, Object?> fieldsFor(String pluginId) => const {};

  @override
  Future<Map<String, Object?>> activate(
    String pluginId,
    String identifier,
  ) async {
    activateCalls++;
    return {
      'authState': 'signedIn',
      'authPhoneMasked': '138****8000',
      'identifier': identifier,
    };
  }

  @override
  Future<Map<String, Object?>> verify(String pluginId) async {
    verifyCalls++;
    return const {'authState': 'signedIn', 'authPhoneMasked': '138****8000'};
  }

  @override
  Future<Map<String, Object?>> logout(String pluginId) async {
    return const {'authState': 'signedOut'};
  }
}

ExternalPluginManifest _manifest() =>
    ExternalPluginManifest.parse(_readJson('$_targetDir/manifest.json'));

HostBroker _broker(
  NetworkTransport transport, {
  _FakeSession? session,
  PluginStorage? storage,
}) {
  final manifest = _manifest();
  return HostBroker(
    transport: transport,
    storage: storage ?? MemoryPluginStorage(),
    session: session,
    grants: {_pluginId: PluginGrant.fromManifestApproved(manifest)},
  );
}

Map<String, Object?> _examSeedVars() => {
  'activeSemesterId': '2026-2027-2',
  'activeSemesterName': '2026-2027学年第二学期',
  'activeSemesterStartDate': '2027-02-22',
  'activeSemesterTotalWeeks': 20,
};

DeclarativeFlow _flow(String id) =>
    DeclarativeFlow.fromDocument(_readJson('$_targetDir/flows.json'), id);

Future<FlowResult> _runRecovery({
  required _ScriptedTransport transport,
  required _FakeSession session,
  required Future<Map<String, String>> Function(List<PromptFieldSpec>) prompts,
  required Future<String?> Function(FlowCaptchaChallenge) captcha,
}) {
  return _flow('recoverSessionCaptcha').run(
    broker: _broker(transport, session: session),
    pluginId: _pluginId,
    prompts: prompts,
    captcha: captcha,
    maxRequests: 16,
  );
}

void main() {
  test('V70/1 manifest、flows 增量、恢复步骤与考试轻量同步结构', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    expect(manifest['version'], '0.1.70');
    expect(manifest['hostRange'], '>=1.13.0 <2.0.0');
    expect((manifest['description'] as String).length, lessThanOrEqualTo(200));
    final features = (manifest['features'] as List).cast<String>();
    expect(features.length, lessThanOrEqualTo(20));
    expect(features.last, contains('验证码恢复'));

    final baseFlows = (_readJson('$_baseDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    for (final entry in baseFlows.entries) {
      expect(
        jsonEncode(flows[entry.key]),
        jsonEncode(entry.value),
        reason: '0.1.69 既有流程 ${entry.key} 不得改动',
      );
    }
    final added = flows.keys.toSet().difference(baseFlows.keys.toSet());
    expect(added, {'recoverSessionCaptcha', 'syncExamsLight'});

    final basePages =
        ((_readJson('$_baseDir/views.json')['pages'] as Map))
            .cast<String, dynamic>();
    final targetPages =
        ((_readJson('$_targetDir/views.json')['pages'] as Map))
            .cast<String, dynamic>();
    for (final pageId in basePages.keys) {
      if (pageId == 'academics' || pageId == 'auth') continue;
      expect(
        jsonEncode(targetPages[pageId]),
        jsonEncode(basePages[pageId]),
        reason: '0.1.69 页面 $pageId 不得改动',
      );
    }
    final baseAcademics = basePages['academics'] as Map;
    final targetAcademics = targetPages['academics'] as Map;
    final baseRootChildren = (baseAcademics['root'] as Map)['children'] as List;
    final targetRootChildren =
        (targetAcademics['root'] as Map)['children'] as List;
    expect(
      jsonEncode(targetRootChildren[0]),
      jsonEncode(baseRootChildren[0]),
      reason: '0.1.69 成绩分段选择器不得改动',
    );
    expect(
      jsonEncode(targetRootChildren[1]),
      jsonEncode(baseRootChildren[1]),
      reason: '0.1.69 成绩统计卡与成绩分段不得改动',
    );
    final strippedAuth = _stripAction(
      jsonDecode(jsonEncode(targetPages['auth'])),
      'recoverSessionCaptcha',
    ) as Map;
    (strippedAuth['actions'] as Map).remove('recoverSessionCaptcha');
    expect(
      jsonEncode(strippedAuth),
      jsonEncode(basePages['auth']),
      reason: '认证页只允许新增验证码恢复入口',
    );

    final recovery = (flows['recoverSessionCaptcha'] as Map)['steps'] as List;
    final ops = recovery.map((step) => (step as Map)['op']).toList();
    expect(ops.where((op) => op == 'prompt').length, 1);
    expect(ops.where((op) => op == 'captcha').length, 1);
    expect(ops.where((op) => op == 'request').length, 4);
    expect(ops.where((op) => op == 'session_activate').length, 1);

    final prompt = recovery.firstWhere((step) => (step as Map)['op'] == 'prompt')
        as Map;
    final fields = (prompt['fields'] as List).cast<Map>();
    expect(fields.map((f) => f['name']), ['username', 'password']);
    expect(fields.last['secret'], isTrue);

    final ids = recovery.map((step) => (step as Map)['id']).toList();
    expect(
      ids,
      containsAllInOrder([
        'r70PromptCredentials',
        'r70OpenLoginPage',
        'r70ExtractExecution',
        'r70ExtractCaptchaPath',
        'r70FetchCaptcha',
        'r70PromptCaptcha',
        'r70SubmitLogin',
        'r70ProbeMenu',
        'r70ActivateSession',
      ]),
    );
    final captchaStep = recovery.firstWhere(
      (step) => (step as Map)['op'] == 'captcha',
    ) as Map;
    expect(captchaStep['image'], 'captchaImage');
    expect(captchaStep['hint'], '请输入统一身份认证的图形验证码');
    expect(captchaStep['saveAs'], 'captchaAnswer');
    final login = recovery.firstWhere(
      (step) => (step as Map)['id'] == 'r70SubmitLogin',
    ) as Map;
    expect((login['form'] as Map)['lm'], 'usernameLogin');
    expect((login['form'] as Map)['captcha'], '{{captchaAnswer}}');
    expect((login['form'] as Map)['password'], '{{password}}');
    final activate = recovery.firstWhere(
      (step) => (step as Map)['op'] == 'session_activate',
    ) as Map;
    expect(activate.containsKey('verifyExisting'), isFalse);

    final examSteps =
        (flows['syncExamsLight'] as Map)['steps'] as List;
    final examOps = examSteps.map((step) => (step as Map)['op']).toList();
    expect(examOps.where((op) => op == 'request').length, 2);
    expect(examOps.where((op) => op == 'captcha').length, 0);
    expect(examOps.where((op) => op == 'session_activate').length, 0);
    final mapStep = examSteps.firstWhere(
      (step) => (step as Map)['id'] == 'e70MapExamsRaw',
    ) as Map;
    expect((mapStep['fields'] as Map).length, 14);
    expect(mapStep['saveAs'], 'examsRaw');
    final writeback = examSteps.firstWhere(
      (step) => (step as Map)['id'] == 'e70EmitWriteback',
    ) as Map;
    expect(writeback['saveAs'], 'writeback');

    final views = _readJson('$_targetDir/views.json');
    final parsedViews = DeclarativeViews.parse(views);
    expect(parsedViews.pageIds, containsAll(['academics', 'auth']));
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final academics = pages['academics'] as Map;
    expect((academics['actions'] as Map)['syncExamsLight'], 'syncExamsLight');
    expect(
      (academics['actionReloadOnLoad'] as List),
      contains('syncExamsLight'),
    );
    expect(academics['pullRefreshAction'], 'refresh');
    expect(
      jsonEncode(academics),
      isNot(contains('pullRefreshAction":"syncExamsLight')),
      reason: '宿主 1.13 只有整页下拉动作，不得伪造分段绑定',
    );
    final auth = pages['auth'] as Map;
    expect((auth['actions'] as Map)['recoverSessionCaptcha'],
        'recoverSessionCaptcha');
    final authTree = jsonEncode(auth);
    expect(RegExp('"action":"recoverSessionCaptcha"').allMatches(authTree).length,
        2);
    expect(
      RegExp('"action":"syncExamsLight"').allMatches(jsonEncode(academics)).length,
      2,
    );

    final allFlows = flows.keys.toSet();
    for (final page in pages.entries) {
      final actions = (page.value as Map)['actions'];
      if (actions is Map) {
        for (final value in actions.values) {
          expect(allFlows, contains(value), reason: '${page.key} 动作 $value 未定义');
        }
      }
      final routes = (page.value as Map)['routes'];
      final sourceSync = (page.value as Map)['sourceSync'];
      void walk(Object? node) {
        if (node is Map) {
          if (node['type'] == 'button' && node['action'] is String) {
            final action = node['action'] as String;
            final bound =
                (actions is Map && actions.containsKey(action)) ||
                (routes is Map && routes.containsKey(action)) ||
                (sourceSync is Map && sourceSync.containsKey(action));
            expect(
              bound,
              isTrue,
              reason: '${page.key} 按钮动作 $action 未绑定',
            );
          }
          for (final value in node.values) {
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            walk(value);
          }
        }
      }

      walk(page.value);
    }
  });

  test('V70/2 SDK 解析与 builder --check', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(package.pluginId, _pluginId);
    expect(package.version, '0.1.70');
    expect(package.hostRange, '>=1.13.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(
      py,
      ['third_party/swust_plugins_repo/tools/build_v2_0_1_70.py', '--check'],
      stdoutEncoding: systemEncoding,
    );
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');
  });

  test('V70/3 验证码恢复成功路径：单次探测与单次会话激活', () async {
    final transport = _ScriptedTransport();
    final session = _FakeSession();
    final result = await _runRecovery(
      transport: transport,
      session: session,
      prompts: (_) async =>
          {'username': 'synthetic-user', 'password': 'synthetic-pass'},
      captcha: (challenge) async {
        expect(challenge.imageBytes, isNotEmpty);
        expect(challenge.hint, '请输入统一身份认证的图形验证码');
        return ' Ab12 ';
      },
    );

    expect(
      transport.requests.map((r) => '${r.method} ${r.url.path}').toList(),
      [
        'GET /authserver/login',
        'GET /authserver/captcha',
        'POST /authserver/login',
        'GET /xbsy/xbsy_cxJsxsMenuList.html',
      ],
    );
    final login = transport.requests[2];
    expect(login.formBody?['captcha'], 'Ab12');
    expect(login.formBody?['execution'], 'e1s1');
    expect(login.formBody?['lm'], 'usernameLogin');
    expect(session.activateCalls, 1);
    expect(session.verifyCalls, 0);

    final out = result.outputs;
    expect(out['authenticated'], '1');
    expect(out['loginSucceeded'], '1');
    expect(out['sessionRecovered'], '1');
    expect(out['authPhoneMasked'], '138****8000');
    expect(out['afterLoginWeeklyAction'], 'lightSync');
    expect(out['recoveryError'], '');
    expect(out.containsKey('captchaAnswer'), isFalse);
    expect(out.containsKey('password'), isFalse);
  });

  test('V70/4 取消语义：提示取消 0 请求，验证码取消不提交登录', () async {
    final promptTransport = _ScriptedTransport();
    await expectLater(
      _runRecovery(
        transport: promptTransport,
        session: _FakeSession(),
        prompts: (_) async =>
            throw const PluginFailure('FLOW_PROMPT_CANCELLED', '用户取消了输入'),
        captcha: (_) async => 'Ab12',
      ),
      throwsA(
        isA<PluginFailure>().having(
          (failure) => failure.code,
          'code',
          'FLOW_PROMPT_CANCELLED',
        ),
      ),
    );
    expect(promptTransport.requests, isEmpty);

    final captchaTransport = _ScriptedTransport();
    final session = _FakeSession();
    await expectLater(
      _runRecovery(
        transport: captchaTransport,
        session: session,
        prompts: (_) async =>
            {'username': 'synthetic-user', 'password': 'synthetic-pass'},
        captcha: (_) async => null,
      ),
      throwsA(
        isA<PluginFailure>().having(
          (failure) => failure.code,
          'code',
          'FLOW_CAPTCHA_CANCELLED',
        ),
      ),
    );
    expect(
      captchaTransport.requests.map((r) => r.url.path).toList(),
      ['/authserver/login', '/authserver/captcha'],
    );
    expect(
      captchaTransport.requests.any((r) => r.method == 'POST'),
      isFalse,
    );
    expect(session.activateCalls, 0);
  });

  test('V70/5 验证码错误停在登录页，不激活会话', () async {
    final transport = _ScriptedTransport(loginSucceeds: false);
    final session = _FakeSession();
    await expectLater(
      _runRecovery(
        transport: transport,
        session: session,
        prompts: (_) async =>
            {'username': 'synthetic-user', 'password': 'synthetic-pass'},
        captcha: (_) async => 'Ab12',
      ),
      throwsA(
        isA<PluginFailure>().having(
          (failure) => failure.message,
          'message',
          contains('统一身份认证未通过'),
        ),
      ),
    );
    expect(transport.requests.length, 3);
    expect(session.activateCalls, 0);
  });

  test('V70/6 考试轻量同步：2 请求、考试写回、0 验证码', () async {
    final transport = _ScriptedTransport();
    var captchaCalls = 0;
    final result = await _flow('syncExamsLight').run(
      broker: _broker(transport),
      pluginId: _pluginId,
      prompts: (_) async => const {},
      captcha: (_) async {
        captchaCalls++;
        return 'nope';
      },
      maxRequests: 16,
      initialVars: _examSeedVars(),
    );

    expect(
      transport.requests.map((r) => '${r.method} ${r.url.path}').toList(),
      ['GET /xbsy/xbsy_cxJsxsMenuList.html', 'POST /kwgl/kscx_cxXsksxxIndex.html'],
    );
    expect(captchaCalls, 0);
    final out = result.outputs;
    final exams = (out['exams'] as List).cast<Map>();
    expect(exams.length, 2);
    expect(exams.first['courseName'], '线性代数A');
    expect(exams.first['semesterId'], '2026-2027-2');
    expect(exams.first['startTime'], '09:00');
    expect(exams.first['endTime'], '11:00');
    expect(exams.last['startTime'], '14:00');
    expect(exams.last['endTime'], '16:00');
    expect(out['writeback'], isTrue);
    expect(out['syncScope'], 'exams');
    expect(out['syncMode'], '考试同步');
    expect((out['syncSummary'] as String), contains('2 场考试'));
    expect((out['semesters'] as List).single['id'], '2026-2027-2');
    expect((out['syncExams'] as List).length, 2);
  });

  test('V70/7 会话失效时考试同步只探测一次且不抓考试', () async {
    final transport = _ScriptedTransport(sessionExpired: true);
    await expectLater(
      _flow('syncExamsLight').run(
        broker: _broker(transport),
        pluginId: _pluginId,
        prompts: (_) async => const {},
        maxRequests: 16,
        initialVars: _examSeedVars(),
      ),
      throwsA(
        isA<PluginFailure>().having(
          (failure) => failure.message,
          'message',
          contains('登录状态已失效'),
        ),
      ),
    );
    expect(transport.requests.map((r) => r.url.path).toList(),
        ['/xbsy/xbsy_cxJsxsMenuList.html']);
  });

  test('V70/8 流请求上限与链式预算', () {
    final flows = (_readJson('$_targetDir/flows.json')['flows'] as Map)
        .cast<String, dynamic>();
    int requests(String id) =>
        ((flows[id] as Map)['steps'] as List)
            .where((step) => (step as Map)['op'] == 'request')
            .length;
    final recovery = requests('recoverSessionCaptcha');
    final exams = requests('syncExamsLight');
    final light = requests('syncJwglxtLight');
    const hostCap = 16;
    expect(recovery, 4);
    expect(exams, 2);
    expect(light, 3);
    expect(recovery, lessThanOrEqualTo(hostCap));
    expect(exams, lessThanOrEqualTo(hostCap));
    expect(recovery + light, lessThanOrEqualTo(hostCap));
    print(
      '流请求上限：宿主单流程 $hostCap；recover=$recovery，syncExams=$exams，'
      '恢复→轻量同步链=${recovery + light}',
    );
  });
}
