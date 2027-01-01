// 0.1.93 成绩页下拉触发显式 grades 同步验证（协议 1.27.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_93_grades_pull.dart
//
// 只读插件源码 JSON；用合成会话页/成绩 JSON 和脚本化假传输，
// 0 真实网络、0 真实账号或成绩、0 设备、0 签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';
import 'package:gridnova_campus/ui/external_plugin_page.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';
import 'package:provider/provider.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.93';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.92';
const String _pluginId = 'cn.swust.campus-v2';
const String _flowId = 'syncJwglxtGrades';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '54876f9a9bc5050f628de43ddd4048ff627ac5c7bd999591e96d6997f5a4a7b2',
  'flows.json':
      '12a0f186179f30b571b57c72dd28791d4a1353ba883a3ee7199ae584513aa0ac',
  'views.json':
      '7823ff012a12ead1017ec0efc2e07cae4caaa697ae865d8d7d893e6233f31683',
};

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

Map<String, Object?> _hostContext({String semesterId = '2026-2027-1'}) => {
  'authState': 'signedIn',
  'authPhoneMasked': '138****8000',
  'authLastAtText': '刚刚',
  'authLastAtIso': '2026-12-28T10:00:00.000',
  'needsReauth': false,
  'sessionRestorePending': false,
  'authenticated': '1',
  'activeSemesterId': semesterId,
  'activeSemesterName': '2026-2027学年第一学期',
  'activeSemesterStartDate': '2026-08-31',
  'activeSemesterTotalWeeks': 20,
  'recommendedFull': true,
  'hasSuccessfulSync': false,
  'lastSuccessfulSyncText': '暂无成功同步记录',
  'lastSuccessfulSyncAt': '',
};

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

TransportResponse _response(
  String body, {
  Uri? finalUri,
  int status = 200,
  String contentType = 'text/html; charset=utf-8',
}) => TransportResponse(
  status: status,
  body: body,
  finalUri: finalUri,
  headers: {'content-type': contentType},
);

ExternalPlugin _loadPlugin(String dir) => ExternalPlugin.fromJson(
  manifestSource: File('$dir/manifest.json').readAsStringSync(),
  flowsSource: File('$dir/flows.json').readAsStringSync(),
  viewsSource: File('$dir/views.json').readAsStringSync(),
);

const String _sessionPage = '''
<html><body><div class="session-ok">成绩查询</div></body></html>
''';

const String _casLoginPage = '''
<html><body><form id="login_slogin" action="/cas/login"></form></body></html>
''';

String _gradeJson(List<Map<String, Object?>> items) =>
    jsonEncode({'items': items, 'totalResult': items.length});

Map<String, Object?> _gradeRow({
  required String semesterYear,
  required String semesterTerm,
  required String courseName,
  required String courseCode,
  required String credit,
  required String score,
  required String gradePoint,
}) => {
  'xnm': semesterYear,
  'xqm': semesterTerm,
  'kcmc': courseName,
  'kch': courseCode,
  'xf': credit,
  'cj': score,
  'jd': gradePoint,
  'kcxzmc': '专业必修',
  'kcbj': '正常考试',
  'khfsmc': '考试',
};

final Uri _sessionUri = Uri.parse(
  'https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html',
);

_ScriptedTransport _gradesTransport({
  String sessionBody = _sessionPage,
  Uri? sessionUri,
  String? gradeBody,
  Object? failure,
}) => _ScriptedTransport((request) async {
  if (failure != null) throw failure;
  if (request.url.host == 'jwxt.swust.edu.cn' &&
      request.url.path.contains('xbsy_cxJsxsMenuList')) {
    return _response(sessionBody, finalUri: sessionUri ?? _sessionUri);
  }
  if (request.url.host == 'jwxt.swust.edu.cn' &&
      request.url.path.contains('cjcx_cxXsgrcj')) {
    return _response(
      gradeBody ??
          _gradeJson([
            _gradeRow(
              semesterYear: '2025-2026',
              semesterTerm: '3',
              courseName: '高等数学A',
              courseCode: 'MATH1001',
              credit: '5.0',
              score: '92',
              gradePoint: '4.2',
            ),
            _gradeRow(
              semesterYear: '2025-2026',
              semesterTerm: '12',
              courseName: '大学物理',
              courseCode: 'PHYS1002',
              credit: '3.0',
              score: '优秀',
              gradePoint: '4.5',
            ),
            // xqm=99 不在 3/12/16 映射内，默认落到学期 1 且仍满足 ^\d{4}-\d{4}-[123]$
            _gradeRow(
              semesterYear: '2024-2025',
              semesterTerm: '99',
              courseName: '通识选修',
              courseCode: 'GEN1003',
              credit: '1.0',
              score: '85',
              gradePoint: '3.5',
            ),
            // 课程名为空：应被 filterGradeCourse 丢弃
            _gradeRow(
              semesterYear: '2025-2026',
              semesterTerm: '3',
              courseName: '',
              courseCode: 'EMPTY000',
              credit: '2.0',
              score: '80',
              gradePoint: '3.0',
            ),
          ]),
      finalUri: request.url,
      contentType: 'application/json; charset=utf-8',
    );
  }
  throw StateError('unexpected request: ${request.method} ${request.url}');
});

Future<Map<String, Object>> _runGrades(
  ExternalPlugin plugin,
  _ScriptedTransport transport, {
  Map<String, Object?> storageSeed = const {'source_jwglxt_enabled': true},
}) async {
  final storage = MemoryPluginStorage();
  for (final entry in storageSeed.entries) {
    await storage.write(_pluginId, entry.key, entry.value);
  }
  final broker = HostBroker(
    transport: transport,
    storage: storage,
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  return plugin.runFlow(
    _flowId,
    broker: broker,
    prompts: (_) async => throw StateError('grades sync must not prompt'),
    maxRequests: 8,
    initialVars: _hostContext(),
  );
}

Future<void> _expectFailure(
  ExternalPlugin plugin,
  _ScriptedTransport transport,
  String expectedMessage, {
  Map<String, Object?> storageSeed = const {'source_jwglxt_enabled': true},
}) async {
  try {
    await _runGrades(plugin, transport, storageSeed: storageSeed);
    throw StateError('$_flowId should fail');
  } on PluginFailure catch (failure) {
    expect(failure.message, contains(expectedMessage));
  }
}

Map<String, dynamic> _step(List<dynamic> steps, String id) =>
    (steps.firstWhere((step) => (step as Map)['id'] == id) as Map)
        .cast<String, dynamic>();

/// 成绩页下拉验收用的合成传输：只认登录态探测与成绩接口。
class _AcademicsTransport implements NetworkTransport {
  final List<TransportRequest> requests = [];
  int gradeRequests = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    if (request.url.path.contains('xbsy_cxJsxsMenuList')) {
      return _response(_sessionPage, finalUri: _sessionUri);
    }
    if (request.url.path.contains('cjcx_cxXsgrcj')) {
      gradeRequests++;
      return _response(
        _gradeJson([
          _gradeRow(
            semesterYear: '2026-2027',
            semesterTerm: '3',
            courseName: '合成课程A',
            courseCode: 'SYN0001',
            credit: '4.0',
            score: '91',
            gradePoint: '4.1',
          ),
        ]),
        finalUri: request.url,
        contentType: 'application/json; charset=utf-8',
      );
    }
    throw StateError('unexpected ${request.method} ${request.url}');
  }
}

_AcademicsTransport _academicsTransport() => _AcademicsTransport();

/// 只记录写回调用的 AppState 替身：dryRun 与提交各记一次。
class _GradesPullState extends AppState {
  final List<bool> dryRuns = [];

  @override
  Future<DeclarativeWritebackResult> applyDeclarativeImport({
    required String sourceId,
    required Map<String, Object?> outputs,
    bool dryRun = true,
  }) async {
    dryRuns.add(dryRun);
    return DeclarativeWritebackResult(
      addedCourses: 0,
      addedSessions: 0,
      addedGrades: 1,
      addedExams: 0,
      updated: 0,
      dryRun: dryRun,
      saved: !dryRun,
    );
  }
}

void main() {
  final flows = _readJson('$_targetDir/flows.json');
  final baseFlows = _readJson('$_baseDir/flows.json');
  final views = _readJson('$_targetDir/views.json');
  final baseViews = _readJson('$_baseDir/views.json');
  final manifest = _readJson('$_targetDir/manifest.json');
  final baseManifest = _readJson('$_baseDir/manifest.json');
  final plugin = _loadPlugin(_targetDir);

  final targetSteps =
      ((flows['flows'] as Map)[_flowId] as Map)['steps'] as List<dynamic>;
  final baseSteps =
      ((baseFlows['flows'] as Map)['syncJwglxtFull'] as Map)['steps']
          as List<dynamic>;

  test('V93/1 manifest 链头、1.27.0 门禁与冻结 .92 未改动', () {
    expect(manifest['version'], '0.1.93');
    expect(manifest['hostRange'], '>=1.27.0 <2.0.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
    );
    // 宿主协议会向后兼容地继续升级（当前已到 1.28.0），这里只要求宿主
    // 不低于该插件依赖的 1.27.0，范围允许由上面的 SemVerRange 断言保证。
    expect(
      SemVer.parse(kHostProtocolVersion) >= SemVer.parse('1.27.0'),
      isTrue,
      reason: '宿主协议 $kHostProtocolVersion 应不低于 1.27.0',
    );
    expect(manifest['permissions'], baseManifest['permissions']);
    expect(manifest['contributes'], baseManifest['contributes']);
    expect(manifest['entry'], baseManifest['entry']);
    expect(manifest['functionType'], baseManifest['functionType']);
    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(20));
    expect(features.last, contains('成绩'));
    expect(features.last, contains('1.27.0'));
    expect(
      features.sublist(0, 19),
      (baseManifest['features'] as List).cast<String>().sublist(0, 19),
    );

    for (final entry in _baseSha256.entries) {
      expect(
        _sha256('$_baseDir/${entry.key}'),
        entry.value,
        reason: '.92/${entry.key} 必须保持冻结',
      );
    }
  });

  test('V93/2 只新增 syncJwglxtGrades，refreshAcademics 仅追加开关字段', () {
    final flowsTarget = (flows['flows'] as Map).cast<String, dynamic>();
    final flowsBase = (baseFlows['flows'] as Map).cast<String, dynamic>();
    expect(flowsTarget.keys.toSet().difference(flowsBase.keys.toSet()), {
      _flowId,
    });
    expect(
      flowsBase.keys.toSet().difference(flowsTarget.keys.toSet()),
      isEmpty,
    );
    final changed = [
      for (final key in flowsBase.keys)
        if (jsonEncode(flowsBase[key]) != jsonEncode(flowsTarget[key])) key,
    ];
    expect(changed, ['refreshAcademics']);

    final refreshSteps =
        (flowsTarget['refreshAcademics'] as Map)['steps'] as List<dynamic>;
    final refreshBaseSteps =
        (flowsBase['refreshAcademics'] as Map)['steps'] as List<dynamic>;
    expect(refreshSteps.length, refreshBaseSteps.length + 2);
    expect(
      jsonEncode(refreshSteps.sublist(0, refreshBaseSteps.length)),
      jsonEncode(refreshBaseSteps),
    );
    expect(
      (refreshSteps[refreshSteps.length - 2] as Map)['id'],
      'g93ReadJwglxtEnabled',
    );
    expect((refreshSteps.last as Map)['id'], 'g93EmitJwglxtEnabled');

    final pagesTarget = (views['pages'] as Map).cast<String, dynamic>();
    final pagesBase = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pagesTarget.keys, pagesBase.keys);
    final changedPages = [
      for (final key in pagesBase.keys)
        if (jsonEncode(pagesBase[key]) != jsonEncode(pagesTarget[key])) key,
    ];
    expect(changedPages, ['academics']);
  });

  test('V93/3 组流程逐步骤复用 syncJwglxtFull 的门禁与成绩逻辑', () {
    const guardIds = [
      'w63ReadDesktopUa',
      'readPrevjwglxtState',
      'readPrevjwglxtDetail',
      'readJwglxtEnabled',
      'requireAnySource',
      'probeSession',
      'w78JwglxtCaptchaToken',
      'w78JwglxtCaptchaSeed',
      'w78JwglxtCaptchaHits',
      'w78JwglxtCaptchaFlag',
      'w78JwglxtCaptchaWrite',
      'w78JwglxtCaptchaDetail',
      'setjwglxtPreRequireSessionHost',
      'writejwglxtPreRequireSessionHost',
      'setjwglxtPreRequireSessionHostDetail',
      'writejwglxtPreRequireSessionHostDetail',
      'requireSessionHost',
      'restorerequireSessionHost',
      'setjwglxtPreRequireSessionNoLogin',
      'writejwglxtPreRequireSessionNoLogin',
      'setjwglxtPreRequireSessionNoLoginDetail',
      'writejwglxtPreRequireSessionNoLoginDetail',
      'requireSessionNoLogin',
      'restorerequireSessionNoLogin',
    ];
    const gradeIds = [
      'fetchGrades',
      'mapGradesRaw',
      'filterGradeCourse',
      'filterGradeSemester',
      'countGrades',
    ];
    final ids = [for (final step in targetSteps) (step as Map)['id']];
    expect(ids.take(guardIds.length).toList(), guardIds);
    expect(ids.skip(guardIds.length).take(gradeIds.length).toList(), gradeIds);
    for (final id in [...guardIds, ...gradeIds]) {
      expect(
        jsonEncode(_step(targetSteps, id)),
        jsonEncode(_step(baseSteps, id)),
        reason: '$id 必须与 syncJwglxtFull 逐字节一致',
      );
    }

    // 复用步骤的变量契约：抓取 → 映射 → 过滤 → 计数必须真串起来。
    expect(_step(targetSteps, 'fetchGrades')['saveAs'], 'syncGradePage');
    expect(_step(targetSteps, 'mapGradesRaw')['input'], 'syncGradePage');
    expect(_step(targetSteps, 'mapGradesRaw')['saveAs'], 'gradesRaw');
    expect(_step(targetSteps, 'filterGradeCourse')['input'], 'gradesRaw');
    expect(_step(targetSteps, 'filterGradeCourse')['saveAs'], 'grades1');
    expect(_step(targetSteps, 'filterGradeSemester')['input'], 'grades1');
    expect(_step(targetSteps, 'filterGradeSemester')['saveAs'], 'grades');
    expect(_step(targetSteps, 'countGrades')['input'], 'grades');
    expect(_step(targetSteps, 'g93RequireGrades')['input'], 'grades');

    // 没有任何 prompt 步骤：普通过场不弹输入框。
    for (final step in targetSteps) {
      expect((step as Map)['op'], isNot('prompt'));
    }
    expect(_step(targetSteps, 'setWriteback')['value'], isTrue);
    final emits = {
      for (final step in targetSteps)
        if ((step as Map)['op'] == 'emit') step['saveAs'] as String,
    };
    expect(
      emits,
      containsAll(<String>[
        'grades',
        'syncGrades',
        'syncMode',
        'syncScope',
        'syncSummary',
        'syncDone',
        'writeback',
        'jwglxtNeedCaptcha',
      ]),
    );
    expect(_step(targetSteps, 'setSyncScope')['value'], 'grades');
  });

  test('V93/4 合成成功：成绩映射、学期口径、写回与摘要', () async {
    final transport = _gradesTransport();
    final out = await _runGrades(plugin, transport);
    final grades = (out['grades'] as List).cast<Map>();
    expect(grades, hasLength(3));
    expect(grades.map((row) => row['courseName']), ['高等数学A', '大学物理', '通识选修']);
    expect(grades.first['semesterId'], '2025-2026-1');
    expect(grades[1]['semesterId'], '2025-2026-2');
    expect(grades[2]['semesterId'], '2024-2025-1');
    expect(grades.first['courseCode'], 'MATH1001');
    // mapGradesRaw 的 credit/score 是 `auto` 透传，保留原始字符串，
    // 数值化由宿主 DeclarativeImportMapper 在写回时完成（与 .92 全量同步一致）。
    expect(grades.first['credit'], '5.0');
    expect(grades.first['score'], '92');
    expect(grades.first['gradePoint'], '4.2');
    expect(grades[1]['scoreText'], '优秀');
    expect(out['writeback'], isTrue);
    expect(out['syncScope'], 'grades');
    expect(out['syncMode'], '成绩同步');
    expect(out['syncSummary'], '成绩同步查询完成：成绩 3 条。');
    expect(out['syncDone'], '1');
    expect(out['jwglxtNeedCaptcha'], isFalse);
    expect(transport.requests, hasLength(2));
    expect(transport.requests.first.method, 'GET');
    expect(transport.requests.last.url.path, contains('cjcx_cxXsgrcj'));
    expect(transport.requests.last.formBody?['queryModel.showCount'], '300');
  });

  test('V93/5 登录失效、源停用与空成绩的失败口径', () async {
    await _expectFailure(
      plugin,
      _gradesTransport(
        sessionBody: _casLoginPage,
        sessionUri: Uri.parse('https://cas.swust.edu.cn/authserver/login'),
      ),
      '登录状态已失效',
    );
    await _expectFailure(
      plugin,
      _gradesTransport(),
      '没有启用的数据源',
      storageSeed: const {'source_jwglxt_enabled': false},
    );
    await _expectFailure(
      plugin,
      _gradesTransport(gradeBody: _gradeJson(const [])),
      '未获取到可写回的成绩',
    );

    final storage = MemoryPluginStorage();
    await storage.write(_pluginId, 'source_jwglxt_enabled', true);
    final broker = HostBroker(
      transport: _gradesTransport(
        sessionBody: _casLoginPage,
        sessionUri: Uri.parse('https://cas.swust.edu.cn/authserver/login'),
      ),
      storage: storage,
      grants: {
        plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
      },
    );
    await expectLater(
      plugin.runFlow(
        _flowId,
        broker: broker,
        prompts: (_) async => throw StateError('grades sync must not prompt'),
        maxRequests: 8,
        initialVars: _hostContext(),
      ),
      throwsA(isA<PluginFailure>()),
    );
    expect(await storage.read(_pluginId, 'state_jwglxt'), 'needsLogin');
  });

  test('V93/6 网络失败：不写成功状态，错误原样抛出', () async {
    final storage = MemoryPluginStorage();
    await storage.write(_pluginId, 'source_jwglxt_enabled', true);
    await storage.write(_pluginId, 'state_jwglxt', 'previous');
    final transport = _gradesTransport(
      failure: const PluginFailure('SESSION_TRANSPORT_NETWORK', '网络不可用'),
    );
    final broker = HostBroker(
      transport: transport,
      storage: storage,
      grants: {
        plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
      },
    );
    await expectLater(
      plugin.runFlow(
        _flowId,
        broker: broker,
        prompts: (_) async => throw StateError('grades sync must not prompt'),
        maxRequests: 8,
        initialVars: _hostContext(),
      ),
      throwsA(
        isA<PluginFailure>().having(
          (failure) => failure.code,
          'code',
          'SESSION_TRANSPORT_NETWORK',
        ),
      ),
    );
    expect(await storage.read(_pluginId, 'state_jwglxt'), 'previous');
  });

  test('V93/7 refreshAcademics 本地重算不变，并补 jwglxtEnabled', () async {
    Future<Map<String, Object>> run(String dir, bool enabled) async {
      final target = _loadPlugin(dir);
      final storage = MemoryPluginStorage();
      await storage.write(_pluginId, 'source_jwglxt_enabled', enabled);
      final broker = HostBroker(
        transport: _ScriptedTransport(
          (request) async =>
              throw StateError('refreshAcademics must stay offline'),
        ),
        storage: storage,
        grants: {
          target.manifest.id: PluginGrant.fromManifestApproved(target.manifest),
        },
      );
      return target.runFlow(
        'refreshAcademics',
        broker: broker,
        prompts: (_) async =>
            throw StateError('refreshAcademics must not prompt'),
        initialVars: {
          ..._hostContext(),
          'grades': const <Object?>[],
          'exams': const <Object?>[],
          'courses': const <Object?>[],
          'sessions': const <Object?>[],
          'semesters': const <Object?>[],
          'calendarEvents': const <Object?>[],
          'planCourses': const <Object?>[],
          'planRequirements': const <Object?>[],
          'planDegreeCourses': const <Object?>[],
          'planCourseRows': const <Object?>[],
        },
      );
    }

    final base = await run(_baseDir, true);
    final target = await run(_targetDir, false);
    expect(target['jwglxtEnabled'], isFalse);
    for (final key in base.keys) {
      expect(
        jsonEncode(target[key]),
        jsonEncode(base[key]),
        reason: 'refreshAcademics 既有输出 $key 必须与 .92 一致',
      );
    }
    expect(target.keys.toSet().difference(base.keys.toSet()), {
      'jwglxtEnabled',
    });
  });

  test('V93/8 成绩页下拉、单源映射与跟随动作的声明契约', () {
    final page = ((views['pages'] as Map)['academics'] as Map);
    expect(page['pullRefreshAction'], 'gradesSync');
    expect(page['onLoad'], 'refresh');
    expect(page['onTick'], 'refresh');
    final group = (page['sourceSync'] as Map)['gradesSync'] as List;
    expect(group, hasLength(1));
    final entry = group.single as Map;
    expect(entry['action'], _flowId);
    expect(entry['sourceId'], 'jwglxt');
    expect(entry['enabledField'], 'jwglxtEnabled');
    expect(entry['label'], '新教务');
    expect((page['actions'] as Map).containsKey('gradesSync'), isFalse);
    expect((page['actionFollowUps'] as Map)['gradesSync'], ['setGradeFilters']);
    expect((page['actionFollowUps'] as Map)['refresh'], ['setGradeFilters']);
    // 组内动作只经 sourceSync 引用：不做 actions 兜底，验证器才能证明
    // 宿主确实把 sourceSync 的 action 注册为可执行流程。
    expect((page['actions'] as Map).containsKey(_flowId), isFalse);

    // enabledField 必须真的由页面动作产出，否则组会一直判为「没有启用的数据源」。
    final refreshSteps =
        ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps']
            as List<dynamic>;
    final enabledEmits = [
      for (final step in refreshSteps)
        if ((step as Map)['op'] == 'emit' && step['saveAs'] == 'jwglxtEnabled')
          step,
    ];
    expect(enabledEmits, hasLength(1));
    expect(enabledEmits.single['input'], 'jwglxtEnabled');
  });

  test('V93/9 SDK 包解析与宿主协议放行', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    final sdkPlugin = package.toExternalPlugin();
    expect(sdkPlugin.manifest.version, '0.1.93');
    expect(sdkPlugin.manifest.hostRange, '>=1.27.0 <2.0.0');
    expect(
      SemVerRange.parse(
        sdkPlugin.manifest.hostRange,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
    );
    final academics = sdkPlugin.views.page('academics')!;
    expect(academics.pullRefreshAction, 'gradesSync');
    expect(academics.sourceSync['gradesSync']!.single.action, _flowId);
    expect(academics.sourceSync['gradesSync']!.single.sourceId, 'jwglxt');
    expect(
      sdkPlugin.views
          .page('auth')!
          .sourceSync['fullSync']!
          .firstWhere((entry) => entry.sourceId == 'jwglxt')
          .action,
      'syncJwglxtFull',
    );
  });

  testWidgets('V93/10 成绩页下拉经 sourceSync 组跑通成绩同步，且无确认弹窗', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final state = _GradesPullState();
    addTearDown(state.dispose);
    final storage = MemoryPluginStorage();
    await storage.write(_pluginId, 'source_jwglxt_enabled', true);
    final transport = _academicsTransport();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          home: ExternalPluginPage(
            key: UniqueKey(),
            pluginId: _pluginId,
            viewId: 'academics',
            pluginOverride: plugin,
            grantOverride: PluginGrant.fromManifestApproved(plugin.manifest),
            storageOverride: storage,
            // 本文件由 `flutter test` 直接运行，等同测试上下文；
            // 需要注入合成传输才能离线验收下拉链路。
            // ignore: invalid_use_of_visible_for_testing_member
            transportOverride: transport,
          ),
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    final page = tester.widget<DeclarativePage>(find.byType(DeclarativePage));
    expect(
      page.data['jwglxtEnabled'],
      isTrue,
      reason: 'refreshAcademics 必须先把数据源开关放进页面数据，组才会执行',
    );
    expect(find.byType(RefreshIndicator), findsOneWidget);

    await tester.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 340),
      1200,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final after = tester.widget<DeclarativePage>(find.byType(DeclarativePage));
    final results = (after.data['sourceSyncResults'] as List?)?.cast<Map>();
    expect(results, isNotNull, reason: '下拉必须走 sourceSync 组；为空说明组内动作未被宿主注册或未执行');
    expect(results, hasLength(1));
    expect(results!.single['sourceId'], 'jwglxt');
    expect(results.single['action'], _flowId);
    expect(
      results.single['ok'],
      isTrue,
      reason: '组内动作未写回：${results.single['summary']}',
    );
    expect(after.data['jwglxtStatusLabel'], '同步成功');
    expect(state.dryRuns, [true, false], reason: '用户主动下拉：先 dryRun 预览再事务写回');
    // 组成功后宿主执行 actionFollowUps（gradesSync → setGradeFilters）；
    // 该链本身由宿主 test/external_plugin_source_sync_flow_test.dart 断言，
    // 这里只确认下拉后筛选态仍然是可渲染的完整状态。
    expect(after.data['gradeFilteredRows'], isA<List<Object?>>());
    expect(after.data['gradeType'], '全部');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(transport.gradeRequests, 1);
  });
}
