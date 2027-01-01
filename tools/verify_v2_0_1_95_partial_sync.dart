// 0.1.95 新教务全量按数据项拆分验证（部分成功可写回）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_95_partial_sync.dart
//
// 只读插件源码 JSON；用合成会话页/课表/考试/成绩/培养方案/学籍页面和脚本化
// 假传输，0 真实网络、0 真实账号或成绩、0 设备、0 签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.94';
const String _pluginId = 'cn.swust.campus-v2';

const Map<String, String> _baseSha256 = {
  'manifest.json': '679fed6a09a990788cbf2c8c9e1802c7789e2da092cdc7c69ce11f1323ff9f00',
  'flows.json': '36f558a19d14f5410fc297328bb5f36e588f3d1e9590897eece8b7cc3319714c',
  'views.json': '763a3433fb3149bbcc6c4952650454ee71a0a566a07f05d04b84aa54edfd1b73',
};

const String _timetableFlow = 'syncJwglxtTimetable';
const String _examsFlow = 'syncJwglxtExams';
const String _gradesFlow = 'syncJwglxtGrades';
const String _planFlow = 'syncJwglxtPlan';
const String _profileFlow = 'syncJwglxtProfile';
const String _legacyFullFlow = 'syncJwglxtFull';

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
  'studentId': '2026123456',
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

final Uri _sessionUri = Uri.parse(
  'https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html',
);
final Uri _casLoginUri = Uri.parse(
  'https://cas.swust.edu.cn/authserver/login?service=jwxt',
);

const String _sessionPage = '''
<html><body><div class="menu">成绩查询 课表查询 考试查询</div></body></html>
''';

const String _loginPage = '''
<html><body><form id="login_slogin" action="/authserver/login"></form></body></html>
''';

String _scheduleJson() => jsonEncode({
  'kbList': [
    {
      'kch': 'CS101',
      'kcmc': '程序设计基础',
      'xm': '陈老师',
      'xf': '3.0',
      'zhxs': '48',
      'kcxzmc': '专业必修',
      'xqj': '1',
      'jc': '1-2',
      'zcd': '1-16周',
      'cdmc': '东2-402',
    },
    {
      'kch': 'MA102',
      'kcmc': '高等数学A',
      'xm': '张老师',
      'xf': '4.0',
      'zhxs': '64',
      'kcxzmc': '公共必修',
      'xqj': '3',
      'jc': '3-4',
      'zcd': '1-8周',
      'cdmc': '东1-101',
    },
  ],
});

String _examsJson() => jsonEncode({
  'items': [
    {
      'xnm': '2026',
      'xqm': '3',
      'kcmc': '高等数学A',
      'kssj': '2027-01-15 14:00-15:40',
      'cdmc': '西2-305',
      'zwh': '08',
      'ksfsmc': '闭卷',
    },
  ],
  'totalResult': 1,
});

String _gradesJson() => jsonEncode({
  'items': [
    {
      'xnm': '2025',
      'xqm': '12',
      'kcmc': '大学物理',
      'kch': 'PH100',
      'xf': '3.0',
      'cj': '88',
      'jd': '3.8',
      'kcxzmc': '专业必修',
    },
    {
      'xnm': '2026',
      'xqm': '3',
      'kcmc': '程序设计基础',
      'kch': 'CS101',
      'xf': '3.0',
      'cj': '91',
      'jd': '4.1',
      'kcxzmc': '专业必修',
    },
  ],
  'totalResult': 2,
});

String _retakeGradesJson() => jsonEncode({
  'items': [
    {
      'xnm': '2026',
      'xqm': '3',
      'kcmc': '大学物理',
      'kch': 'PH100',
      'xf': '3.0',
      'cj': '52',
      'jd': '0.0',
      'kcxzmc': '专业必修',
      'kcbj': '正常考试',
      'khfsmc': '考试',
    },
    {
      'xnm': '2026',
      'xqm': '3',
      'kcmc': '大学物理',
      'kch': 'PH100',
      'xf': '3.0',
      'cj': '78',
      'jd': '2.8',
      'kcxzmc': '专业必修',
      'kcbj': '补考',
      'khfsmc': '补考',
    },
  ],
  'totalResult': 2,
});

String _gradesJsonWithTotal(int total, {int rows = 2}) => jsonEncode({
  'items': [
    for (var index = 0; index < rows; index++)
      {
        'xnm': '2026',
        'xqm': '3',
        'kcmc': '课程$index',
        'kch': 'C$index',
        'xf': '2.0',
        'cj': '80',
        'jd': '3.0',
        'kcxzmc': '专业必修',
      },
  ],
  'totalResult': total,
});

String _gradesJsonNoTotal({int rows = 2}) => jsonEncode({
  'items': [
    for (var index = 0; index < rows; index++)
      {
        'xnm': '2026',
        'xqm': '3',
        'kcmc': '课程$index',
        'kch': 'C$index',
        'xf': '2.0',
        'cj': '80',
        'jd': '3.0',
        'kcxzmc': '专业必修',
      },
  ],
});

const String _planPage = '''
<html><body>
<div xfyqjd_id="1" data-content="公共基础课">
  <p yxxf="12.5" yqzdxf="40" sftg="false"></p>
</div>
<div xfyqjd_id="2" data-content="专业必修课">
  <p yxxf="8" yqzdxf="30" sftg="false"></p>
</div>
<table class="table text-center">
  <thead><tr>
    <th>修读状态</th><th>课程名称</th><th>课程性质</th><th>学分</th>
    <th>课程类别</th><th>成绩</th><th>绩点</th><th>建议修读学年</th>
  </tr></thead>
  <tbody>
    <tr>
      <td>已修完</td><td>高等数学A</td><td>公共必修</td><td>4.0</td>
      <td>公共基础</td><td>92</td><td>4.2</td><td>2026-2027</td>
    </tr>
    <tr>
      <td>在修</td><td>程序设计基础</td><td>专业必修</td><td>3.0</td>
      <td>专业核心</td><td></td><td></td><td>2026-2027</td>
    </tr>
  </tbody>
</table>
<table class="table text-center">
  <thead><tr>
    <th>修读状态</th><th>课程名称</th><th>课程性质</th><th>学分</th>
    <th>课程类别</th><th>成绩</th><th>绩点</th><th>建议修读学年</th>
  </tr></thead>
  <tbody>
    <tr>
      <td>未修</td><td>大学英语（三）</td><td>公共选修</td><td>2.0</td>
      <td>外语</td><td></td><td></td><td>2027-2028</td>
    </tr>
  </tbody>
</table>
<table class="table text-center">
  <thead><tr>
    <th>修读状态</th><th>课程名称</th><th>课程性质</th><th>学分</th>
    <th>课程类别</th><th>成绩</th><th>绩点</th><th>建议修读学年</th>
  </tr></thead>
  <tbody></tbody>
</table>
</body></html>
''';

const String _profilePage = '''
<html><body>
<input id="xh_id" value="2026123456">
<input id="xm" value="合成学生">
<input id="dwmc" value="计算机科学与技术学院">
<input id="zymc" value="软件工程">
<input id="bjmc" value="软件2601">
<input id="nj" value="2026">
<input id="pycc" value="本科">
</body></html>
''';

_ScriptedTransport _jwxtTransport({
  String sessionBody = _sessionPage,
  Uri? sessionFinalUri,
  String? scheduleBody,
  String? examsBody,
  String? gradesBody,
  String planBody = _planPage,
  Uri? planFinalUri,
  String profileBody = _profilePage,
  Uri? profileFinalUri,
}) {
  return _ScriptedTransport((request) async {
    final host = request.url.host;
    if (host == 'jwxt.swust.edu.cn') {
      final path = request.url.path;
      if (path.contains('xbsy_cxJsxsMenuList')) {
        return _response(sessionBody, finalUri: sessionFinalUri ?? _sessionUri);
      }
      if (path.contains('xskbcx_cxXsKb')) {
        return _response(
          scheduleBody ?? _scheduleJson(),
          finalUri: request.url,
          contentType: 'application/json',
        );
      }
      if (path.contains('kscx_cxXsksxxIndex')) {
        return _response(
          examsBody ?? _examsJson(),
          finalUri: request.url,
          contentType: 'application/json',
        );
      }
      if (path.contains('cjcx_cxXsgrcj')) {
        return _response(
          gradesBody ?? _gradesJson(),
          finalUri: request.url,
          contentType: 'application/json',
        );
      }
      if (path.contains('xsxyqk_cxXsxyqkIndex')) {
        return _response(planBody, finalUri: planFinalUri ?? request.url);
      }
      if (path.contains('xsgrxxwh_cxXsgrxx')) {
        return _response(
          profileBody,
          finalUri: profileFinalUri ?? request.url,
        );
      }
    }
    throw StateError('unexpected request: ${request.method} ${request.url}');
  });
}

Future<Map<String, Object>> _runFlow(
  ExternalPlugin plugin,
  String flowId,
  _ScriptedTransport transport,
) => _runFlowWithVars(
  plugin,
  flowId,
  transport,
  const <String, Object?>{},
);

Future<Map<String, Object>> _runFlowWithVars(
  ExternalPlugin plugin,
  String flowId,
  _ScriptedTransport transport,
  Map<String, Object?> extraVars,
) async {
  final storage = MemoryPluginStorage();
  await storage.write(_pluginId, 'source_jwglxt_enabled', true);
  final broker = HostBroker(
    transport: transport,
    storage: storage,
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  return plugin.runFlow(
    flowId,
    broker: broker,
    prompts: (_) async => throw StateError('sync must not prompt'),
    maxRequests: 16,
    initialVars: {..._hostContext(), ...extraVars},
  );
}

Future<Map<String, Object>> _runFlowRaw(
  ExternalPlugin plugin,
  String flowId,
  _ScriptedTransport transport,
  Map<String, Object?> vars,
) async {
  final storage = MemoryPluginStorage();
  await storage.write(_pluginId, 'source_jwglxt_enabled', true);
  final broker = HostBroker(
    transport: transport,
    storage: storage,
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  return plugin.runFlow(
    flowId,
    broker: broker,
    prompts: (_) async => throw StateError('sync must not prompt'),
    maxRequests: 16,
    initialVars: vars,
  );
}

List<String> _names(Map<String, Object> out, String key) => (out[key] as List)
    .cast<Map>()
    .map((row) => row['name'] ?? row['courseName'] ?? '')
    .cast<String>()
    .toList();

Map<String, Object?> _stepOf(List<dynamic> steps, String id) =>
    (steps.cast<Map>().firstWhere((step) => step['id'] == id))
        .cast<String, Object?>();

void main() {
  final target = _readJson('$_targetDir/flows.json');
  final views = _readJson('$_targetDir/views.json');
  final flows = (target['flows'] as Map).cast<String, dynamic>();

  group('0.1.95 结构', () {
    test('继承 0.1.94 冻结基线', () {
      for (final entry in _baseSha256.entries) {
        expect(_sha256('$_baseDir/${entry.key}'), entry.value);
      }
    });

    test('四个数据项流程独立存在，成绩复用既有流程，旧整条流程已删除', () {
      for (final flowId in [_timetableFlow, _examsFlow, _planFlow, _profileFlow]) {
        expect(flows.containsKey(flowId), isTrue, reason: flowId);
      }
      expect(flows.containsKey(_gradesFlow), isTrue);
      expect(flows.containsKey(_legacyFullFlow), isFalse);
    });

    test('每个数据项流程先校验非空、再置 writeback', () {
      final expectations = {
        _timetableFlow: ('t95RequireTimetable', 'timetable'),
        _examsFlow: ('e95RequireExams', 'exams'),
        _gradesFlow: ('g93RequireGrades', 'grades'),
        _planFlow: ('p95RequirePlan', 'plan'),
        _profileFlow: ('s95RequireProfile', 'profile'),
      };
      expectations.forEach((flowId, expected) {
        final steps = (flows[flowId]['steps'] as List).cast<Map>();
        final ids = steps.map((step) => step['id']).toList();
        final guardIndex = ids.indexOf(expected.$1);
        final writebackIndex = ids.indexOf(
          steps.firstWhere((step) => step['saveAs'] == 'writeback')['id'],
        );
        expect(guardIndex, greaterThanOrEqualTo(0), reason: '$flowId 缺少非空校验');
        expect(
          writebackIndex,
          greaterThan(guardIndex),
          reason: '$flowId 必须先校验再写回',
        );
        final scope = steps.firstWhere((step) => step['saveAs'] == 'syncScope');
        expect(scope['value'], expected.$2, reason: '$flowId syncScope');
      });
    });

    test('断言文案不含未插值占位符', () {
      for (final flowId in [
        _timetableFlow,
        _examsFlow,
        _gradesFlow,
        _planFlow,
        _profileFlow,
      ]) {
        final steps = (flows[flowId]['steps'] as List).cast<Map>();
        for (final step in steps.where((step) => step['op'] == 'assert')) {
          final message = (step['message'] as String?) ?? '';
          expect(message.contains('{{'), isFalse, reason: '$flowId/${step['id']}');
        }
      }
    });

    test('培养方案与学籍流程不依赖当前学期', () {
      for (final flowId in [_planFlow, _profileFlow]) {
        final steps = (flows[flowId]['steps'] as List).cast<Map>();
        final ids = steps.map((step) => step['id']).toSet();
        for (final banned in [
          'requireSemester',
          'setSemesters',
          's10SemesterTerms',
          'defaultSemesterNameSafe',
        ]) {
          expect(ids.contains(banned), isFalse, reason: '$flowId/$banned');
        }
        for (final required in [
          'probeSession',
          'requireSessionHost',
          'requireSessionNoLogin',
        ]) {
          expect(ids.contains(required), isTrue, reason: '$flowId/$required');
        }
      }
      final timetableIds = (flows[_timetableFlow]['steps'] as List)
          .cast<Map>()
          .map((step) => step['id'])
          .toSet();
      expect(timetableIds.contains('s10SemesterTerms'), isTrue);
    });

    test('每条数据项流程的请求数不超过宿主上限', () {
      for (final flowId in [
        _timetableFlow,
        _examsFlow,
        _gradesFlow,
        _planFlow,
        _profileFlow,
      ]) {
        final steps = (flows[flowId]['steps'] as List).cast<Map>();
        final requests = steps
            .where((step) => step['op'] == 'request' || step['op'] == 'http_pages')
            .length;
        expect(requests, lessThanOrEqualTo(16), reason: flowId);
      }
    });

    test('登录页与学分页的全量组都按数据项排列，且无旧流程残留', () {
      final pages = (views['pages'] as Map).cast<String, dynamic>();
      for (final pageId in ['auth', 'credit']) {
        final page = pages[pageId] as Map;
        final sourceSync = page['sourceSync'] as Map;
        final full = (sourceSync['fullSync'] as List).cast<Map>();
        final jwglxtActions = full
            .where((entry) => entry['sourceId'] == 'jwglxt')
            .map((entry) => entry['action'])
            .toList();
        expect(jwglxtActions, [
          _timetableFlow,
          _examsFlow,
          _planFlow,
          _profileFlow,
          _gradesFlow,
        ], reason: pageId);
        expect(full.where((entry) => entry['sourceId'] != 'jwglxt').length, 2);
        for (final entry in full) {
          expect((entry['label'] as String).trim(), isNotEmpty);
        }
        final actions = (page['actions'] as Map).cast<String, dynamic>();
        expect(actions.values.contains(_legacyFullFlow), isFalse, reason: pageId);
        for (final flowId in [
          _timetableFlow,
          _examsFlow,
          _planFlow,
          _profileFlow,
          _gradesFlow,
        ]) {
          expect(actions[flowId], flowId, reason: '$pageId/$flowId');
        }
      }
      final light =
          ((pages['auth'] as Map)['sourceSync'] as Map)['lightSync'] as List;
      expect(light.cast<Map>().map((entry) => entry['action']).toList(), [
        'syncJwglxtLight',
        'syncAexpLight',
      ]);
    });

    test('成绩流程带稳定行 id 与单页上限保护', () {
      final steps = (flows[_gradesFlow]['steps'] as List).cast<Map>();
      final mapStep = steps.firstWhere((step) => step['id'] == 'mapGradesRaw');
      final idField = (mapStep['fields'] as Map)['id'] as Map;
      expect(idField['value'], contains('courseCode'));
      expect(idField['value'], contains('nature'));
      expect(idField['value'], contains('scoreText'));
      for (final guardId in [
        'g95GradeTotalResultGuard',
        'g95GradeTotalCountGuard',
        'g95GradePageLimitGuard',
      ]) {
        expect(steps.any((step) => step['id'] == guardId), isTrue, reason: guardId);
      }
    });

    test('宿主协议下限与批次契约对齐 1.31.0', () {
      final manifest = _readJson('$_targetDir/manifest.json');
      expect(manifest['hostRange'], '>=1.31.0 <2.0.0');
      final refresh = (flows['refreshSources']['steps'] as List).cast<Map>();
      final hostMap = refresh.firstWhere(
        (step) => step['id'] == 'mapHostBatchSourceResults',
      );
      final fields = (hostMap['fields'] as Map).cast<String, dynamic>();
      expect(fields.containsKey('partial'), isTrue);
      final labelMap = refresh.firstWhere(
        (step) => step['id'] == 'mapjwglxtHostLabel',
      );
      expect((labelMap['values'] as Map)['partial'], '部分成功');
      final toneMap = refresh.firstWhere(
        (step) => step['id'] == 'mapjwglxtHostTone',
      );
      expect((toneMap['values'] as Map)['partial'], 'warning');
      final effective = refresh.firstWhere(
        (step) => step['id'] == 'mapjwglxtEffectiveCode',
      );
      expect(
        (effective['values'] as Map)['true-false-true-false-false|none'],
        'partial',
      );
    });

    test('批次详情渲染数据集明细，源行显示聚合状态', () {
      final pages = (views['pages'] as Map).cast<String, dynamic>();
      final auth = pages['auth'] as Map;
      final nodes = <Map>[];
      void walk(Object? node) {
        if (node is Map) {
          nodes.add(node.cast<String, dynamic>());
          for (final value in node.values) {
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            walk(value);
          }
        }
      }

      walk(auth['root']);
      final collections = nodes
          .where((node) => node['type'] == 'collection')
          .toList();
      final sourceList = collections.firstWhere(
        (node) => node['bind'] == 'sourceSyncResults',
      );
      final sourceItem = (sourceList['item'] as Map).cast<String, dynamic>();
      final sourceChildren = (sourceItem['children'] as List).cast<Map>();
      expect(
        sourceChildren.any((child) => child['type'] == 'badge' && (child['label'] as Map)['field'] == 'label'),
        isTrue,
      );
      final datasetList = collections.firstWhere(
        (node) => node['bind'] == 'sourceSyncDatasetResults',
      );
      final datasetItem = (datasetList['item'] as Map).cast<String, dynamic>();
      final datasetChildren = (datasetItem['children'] as List).cast<Map>();
      final badge = datasetChildren.firstWhere(
        (child) => child['type'] == 'badge',
      );
      expect(badge['toneField'], 'statusTone');
      final texts = datasetChildren
          .where((child) => child['type'] == 'styledText')
          .map((child) => child['value'])
          .toList();
      expect(texts, contains('{{label}}'));
      expect(texts, contains('{{summary}}'));
    });

    test('成绩页下拉写回后先重算派生字段再应用筛选', () {
      final academics = ((views['pages'] as Map)['academics'] as Map);
      final followUps = (academics['actionFollowUps'] as Map).cast<String, dynamic>();
      expect(followUps['gradesSync'], ['refresh', 'setGradeFilters']);
      expect((academics['actions'] as Map)['refresh'], 'refreshAcademics');
      expect(academics['pullRefreshAction'], 'gradesSync');
    });
  });

  group('0.1.95 运行', () {
    late ExternalPlugin plugin;
    setUpAll(() => plugin = _loadPlugin(_targetDir));

    test('课表数据项写回课程与时段', () async {
      final transport = _jwxtTransport();
      final out = await _runFlow(plugin, _timetableFlow, transport);
      expect(out['writeback'], isTrue);
      expect(out['syncScope'], 'timetable');
      expect(_names(out, 'courses'), ['程序设计基础', '高等数学A']);
      expect((out['sessions'] as List), hasLength(2));
      expect(out['syncSummary'], contains('课表同步查询完成'));
      expect(out.containsKey('grades'), isFalse);
      expect(out.containsKey('exams'), isFalse);
      expect(out.containsKey('sourceId'), isFalse);
    });

    test('考试数据项只写回考试', () async {
      final out = await _runFlow(plugin, _examsFlow, _jwxtTransport());
      expect(out['writeback'], isTrue);
      expect(out['syncScope'], 'exams');
      expect((out['exams'] as List), hasLength(1));
      expect(out.containsKey('courses'), isFalse);
      expect(out.containsKey('grades'), isFalse);
    });

    test('成绩数据项只写回成绩', () async {
      final out = await _runFlow(plugin, _gradesFlow, _jwxtTransport());
      expect(out['writeback'], isTrue);
      expect(out['syncScope'], 'grades');
      expect((out['grades'] as List), hasLength(2));
      expect(out.containsKey('courses'), isFalse);
      expect(out.containsKey('exams'), isFalse);
    });

    test('同课同学期两次考试记录都保留且 id 不同', () async {
      final out = await _runFlow(
        plugin,
        _gradesFlow,
        _jwxtTransport(gradesBody: _retakeGradesJson()),
      );
      final grades = (out['grades'] as List).cast<Map>();
      expect(grades, hasLength(2));
      final ids = grades.map((row) => row['id']).toList();
      expect(ids.toSet(), hasLength(2));
      expect(
        grades.map((row) => row['scoreText']).toList(),
        ['52', '78'],
      );
    });

    test('接口声明总条数大于取回条数时失败并保留原成绩', () async {
      final truncated = _jwxtTransport(
        gradesBody: _gradesJsonWithTotal(400, rows: 2),
      );
      await expectLater(
        _runFlow(plugin, _gradesFlow, truncated),
        throwsA(
          predicate(
            (error) => '$error'.contains('已保留原成绩'),
            '总数大于取回行数时报单页上限',
          ),
        ),
      );
    });

    test('无总数字段且正好取满 300 条时按无法确认完整失败', () async {
      final full = _jwxtTransport(gradesBody: _gradesJsonNoTotal(rows: 300));
      await expectLater(
        _runFlow(plugin, _gradesFlow, full),
        throwsA(
          predicate(
            (error) => '$error'.contains('单页上限为 300 条'),
            '无总数字段时取满 300 条即失败',
          ),
        ),
      );
    });

    test('总数与取回都是 300 条时视为完整并写回', () async {
      final out = await _runFlow(
        plugin,
        _gradesFlow,
        _jwxtTransport(gradesBody: _gradesJsonWithTotal(300, rows: 300)),
      );
      expect(out['writeback'], isTrue);
      expect((out['grades'] as List), hasLength(300));
    });

    test('培养方案数据项写回课程与学分要求', () async {
      final out = await _runFlow(plugin, _planFlow, _jwxtTransport());
      expect(out['writeback'], isTrue);
      expect(out['syncScope'], 'plan');
      final planCourses = (out['planCourses'] as List).cast<Map>();
      expect(planCourses.length, 3);
      expect(
        planCourses.map((row) => row['courseName']).toList(),
        ['高等数学A', '程序设计基础', '大学英语（三）'],
      );
      expect((out['planRequirements'] as List), hasLength(2));
      expect(out.containsKey('courses'), isFalse);
      expect(out.containsKey('grades'), isFalse);
    });

    test('学籍数据项写回学籍', () async {
      final out = await _runFlow(plugin, _profileFlow, _jwxtTransport());
      expect(out['writeback'], isTrue);
      expect(out['syncScope'], 'profile');
      final profile = (out['profile'] as Map).cast<String, Object?>();
      expect(profile['studentNo'], '2026123456');
      expect(profile['name'], '合成学生');
      expect(out.containsKey('courses'), isFalse);
    });

    test('没有当前学期时培养方案与学籍仍可同步', () async {
      final base = _hostContext()..remove('activeSemesterId');
      for (final flowId in [_planFlow, _profileFlow]) {
        final out = await _runFlowRaw(
          plugin,
          flowId,
          _jwxtTransport(),
          base,
        );
        expect(out['writeback'], isTrue, reason: flowId);
      }
    });

    test('会话失效时单项失败，其它数据项仍可写回', () async {
      final failingPlan = _jwxtTransport(
        planBody: _loginPage,
        planFinalUri: _casLoginUri,
      );
      await expectLater(
        _runFlow(plugin, _planFlow, failingPlan),
        throwsA(
          predicate(
            (error) =>
                error.toString().contains('登录状态已失效') ||
                '$error'.contains('登录状态已失效'),
            '培养方案单源报登录失效',
          ),
        ),
      );

      final timetableOut = await _runFlow(
        plugin,
        _timetableFlow,
        _jwxtTransport(),
      );
      final gradesOut = await _runFlow(plugin, _gradesFlow, _jwxtTransport());
      expect(timetableOut['writeback'], isTrue);
      expect(gradesOut['writeback'], isTrue);
      expect((gradesOut['grades'] as List), hasLength(2));
    });

    test('空课表被拦截且不写回', () async {
      final empty = _jwxtTransport(scheduleBody: jsonEncode({'kbList': []}));
      await expectLater(
        _runFlow(plugin, _timetableFlow, empty),
        throwsA(
          predicate(
            (error) => '$error'.contains('已保留原课表'),
            '空课表提示保留原数据',
          ),
        ),
      );
    });

    test('空成绩被拦截且不写回', () async {
      final empty = _jwxtTransport(
        gradesBody: jsonEncode({'items': [], 'totalResult': 0}),
      );
      await expectLater(
        _runFlow(plugin, _gradesFlow, empty),
        throwsA(
          predicate(
            (error) => '$error'.contains('未获取到可写回的成绩'),
            '空成绩提示保留原数据',
          ),
        ),
      );
    });

    group('refreshSources 批次映射', () {
      Map<String, Object?> hostRow({
        String sourceId = 'jwglxt',
        required bool ok,
        required bool partial,
        bool needsLogin = false,
        bool offline = false,
        String label = '',
      }) => {
        'sourceId': sourceId,
        'label': label,
        'ok': ok,
        'partial': partial,
        'summary': partial ? '部分数据集未保存' : '已保存',
        'needsLogin': needsLogin,
        'offline': offline,
      };

      Future<Map<String, Object>> runRefresh(List<Object?> rows) => _runFlowWithVars(
        plugin,
        'refreshSources',
        _ScriptedTransport(
          (request) async =>
              throw StateError('refreshSources 不应发请求：${request.url}'),
        ),
        {'sourceSyncResults': rows},
      );

      test('源级 partial 映射为部分成功', () async {
        final out = await runRefresh([
          hostRow(ok: false, partial: true, label: '部分成功'),
          hostRow(sourceId: 'aexp', ok: true, partial: false, label: '同步成功'),
        ]);
        expect(out['jwglxtStatusLabel'], '部分成功');
        expect(out['jwglxtStatusTone'], 'warning');
      });

      test('全部成功与全失败分别映射为同步成功/同步失败', () async {
        final okOut = await runRefresh([
          hostRow(ok: true, partial: false, label: '同步成功'),
        ]);
        expect(okOut['jwglxtStatusLabel'], '同步成功');
        expect(okOut['jwglxtStatusTone'], 'success');

        final failOut = await runRefresh([
          hostRow(ok: false, partial: false, label: '同步失败'),
        ]);
        expect(failOut['jwglxtStatusLabel'], '同步失败');
        expect(failOut['jwglxtStatusTone'], 'danger');
      });
    });
  });
}
