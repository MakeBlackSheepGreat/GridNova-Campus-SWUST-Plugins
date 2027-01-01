// 0.1.105 parity 验证（S-02 / S-06 / S-07 / S-13 / S-16 / S-24）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_105_parity.dart
//
// 只读插件制品 JSON 与宿主实现源码；行为类断言一律用宿主真实解释器 +
// 合成传输/合成 HTML 夹具跑，0 网络、0 真实账号或成绩、0 设备、0 正式签名。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.105';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.104';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '6dd08afaafc38c0c643587b2634d62eb77133ff97bd3d26645bd3845449e8ed4',
  'flows.json':
      'b2a9aeed26f41fef8bccef837323ac3a2b87573238264952721f0354548a1748',
  'views.json':
      'db96bcf388a42f4fdf61201741eda0f6e5b89719426f4767634cdda4ec65c070',
};

/// S-02：站点证据第五段。
const String _serverToken = 'ZFSOFT';
const String _headerField = 's02ProbeHeaders';

/// S-06：全量同步组首位与逐学期抓取。
const String _calendarAction = 'syncCalendarTerms';
const String _repeatId = 's06FetchTerms';

/// S-07：培养方案 PDF issue 原文（基准 jwglxt.dart:281）。
const String _planPdfIssue = '教务培养方案页面读取失败，请稍后全量同步';

/// S-13：缺表文案原文（基准 jwglxt.dart:799）。
const String _missingTableText = '未找到课表表格（#kbtable），页面结构可能已变化';

/// S-24：越权降级 warning 原文（基准 aexp.dart:210-306）。
const String _aexpForbiddenText = '实验课表访问失败，已保留本地记录';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _hostSource(String path) => File(path).readAsStringSync();

int _countInFile(String path, String needle) => RegExp(
  RegExp.escape(needle),
).allMatches(File(path).readAsStringSync()).length;

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

List<String> _flowIds(Map<String, dynamic> flows) =>
    (flows['flows'] as Map).keys.cast<String>().toList()..sort();

List<Map<String, dynamic>> _flowSteps(
  Map<String, dynamic> flows,
  String name,
) => (((flows['flows'] as Map)[name] as Map)['steps'] as List)
    .cast<Map>()
    .map((step) => step.cast<String, dynamic>())
    .toList();

Map<String, dynamic> _flowStep(
  Map<String, dynamic> flows,
  String flowName,
  String stepId,
) {
  for (final step in _flowSteps(flows, flowName)) {
    if (step['id'] == stepId) return step;
  }
  fail(flowName + ' 缺少步骤 ' + stepId);
}

List<String> _stepIds(Map<String, dynamic> flows, String flowName) =>
    _flowSteps(flows, flowName).map((step) => step['id'].toString()).toList();

/// 取 [fromId, toId] 之间的步骤（含两端）；toId 省略时取到末尾。
List<Map<String, dynamic>> _slice(
  Map<String, dynamic> flows,
  String flowName,
  String fromId, [
  String? toId,
]) {
  final ids = _stepIds(flows, flowName);
  final start = ids.indexOf(fromId);
  expect(start, greaterThanOrEqualTo(0), reason: flowName + ' 缺少 ' + fromId);
  final end = toId == null ? ids.length - 1 : ids.indexOf(toId);
  expect(end, greaterThanOrEqualTo(start), reason: flowName + ' 结束步骤异常');
  return _flowSteps(flows, flowName).sublist(start, end + 1);
}

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      respond(request);
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify105',
  'name': '0.1.105 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.38.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {'capability': 'storage.plugin', 'origins': <Object?>[]},
    {
      'capability': 'network.request',
      'origins': [
        'https://jwxt.swust.edu.cn',
        'https://cas.swust.edu.cn',
        'https://sjjx.dean.swust.edu.cn',
      ],
    },
    {'capability': 'data.write', 'origins': <Object?>[]},
    {'capability': 'data.read', 'origins': <Object?>[]},
  ],
  'dependencies': const <Object?>[],
  'entry': {'flows': 'flows.json', 'views': 'views.json'},
  'contributes': [
    {'slot': 'ui.page', 'flow': 'probe', 'view': 'home'},
  ],
};

Map<String, Object?> _syntheticViews() => <String, Object?>{
  'schemaVersion': 1,
  'pages': {
    'home': {
      'title': '结果',
      'root': {'type': 'text', 'value': 'ok'},
    },
  },
};

/// 用宿主真实解释器跑一段合成步骤，返回 emit 出来的输出。
Future<Map<String, Object?>> _runSteps(
  List<Map<String, dynamic>> steps, {
  Map<String, Object?>? initialVars,
  required TransportResponse Function(TransportRequest request) respond,
}) async {
  final flowsDocument = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probe': {
        'id': 'probe',
        'steps': [for (final step in steps) step.cast<String, Object?>()],
      },
    },
  };
  final plugin = ExternalPlugin.fromJson(
    manifestSource: jsonEncode(_syntheticManifest()),
    flowsSource: jsonEncode(flowsDocument),
    viewsSource: jsonEncode(_syntheticViews()),
    hostVersion: '1.38.0',
  );
  final broker = HostBroker(
    transport: _Transport(respond),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
    storage: MemoryPluginStorage(),
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    maxRequests: 64,
    initialVars: initialVars,
  );
}

/// 课表网格夹具（含 rowspan 合并格）：3 门课 / 3 个时段。
const String _kbtableHtml = '''
<html><body>
<table id="kbtable">
  <tr><th>节次</th><th>星期一</th><th>星期二</th></tr>
  <tr>
    <td rowspan="2">1-2节</td>
    <td rowspan="2">高等数学<br>张三<br>1-18周<br>东1-101</td>
    <td>形势与政策<br>王五<br>3-6周<br>西2-201</td>
  </tr>
  <tr><td>创新创业<br>赵六<br>7-8周<br>西2-202</td></tr>
</table>
</body></html>
''';

/// 列表课表夹具：2 门课 / 2 个时段。
const String _kblistHtml = '''
<html><body>
<table id="kblist">
  <tr><th>课程名称</th><th>教师</th><th>地点</th><th>节次</th><th>周次</th><th>星期</th></tr>
  <tr><td>课程A</td><td>教师A</td><td>东1-101</td><td>1-2节</td><td>1-16周</td><td>星期一</td></tr>
  <tr><td>课程B</td><td>教师B</td><td>西2-201</td><td>3-4节</td><td>2-16周(双)</td><td>周三</td></tr>
</table>
</body></html>
''';

/// 成绩 HTML 表夹具：两门真成绩 + 一行「合计」。
const String _gradeTableHtml = '''
<html><body>
<table>
  <tr><th>课程名称</th><th>成绩</th><th>学分</th><th>绩点</th><th>课程代码</th>
      <th>课程性质</th><th>学期</th></tr>
  <tr><td>高等数学</td><td>92</td><td>4</td><td>4.2</td><td>MA101</td>
      <td>必修</td><td>2025-2026-1</td></tr>
  <tr><td>线性代数</td><td>88</td><td>3</td><td>3.6</td><td>MA102</td>
      <td>必修</td><td>2025-2026-1</td></tr>
  <tr><td>合计</td><td>180</td><td>7</td><td></td><td></td><td></td><td></td></tr>
</table>
</body></html>
''';

/// 培养方案页夹具：三张课程表（流程按下标 0/1/2 取）+ 一个 PDF 附件链接。
String _planPageHtml() {
  String row(String name, String code) =>
      '<tr><td>已修完</td><td>' +
      name +
      '</td><td>' +
      code +
      '</td><td>必修</td><td>4</td><td>公共基础</td><td>92</td>'
          '<td>4.2</td><td>2025-2026</td><td>1</td><td>2025-2026</td></tr>';
  String table(String name, String code) =>
      '<table class="table text-center"><tr><th>修读状态</th><th>课程名称</th>'
          '<th>课程号</th><th>课程性质</th><th>学分</th><th>课程类别</th>'
          '<th>成绩</th><th>绩点</th><th>成绩学年</th><th>学期</th>'
          '<th>建议修读学年</th></tr>' +
      row(name, code) +
      '</table>';
  return '<html><body>'
          '<a href="https://jwxt.swust.edu.cn/xsxy/getfile/plan.pdf">2026版培养方案</a>'
          '' +
      table('高等数学', 'MA101') +
      table('线性代数', 'MA102') +
      table('大学物理', 'PH101') +
      '</body></html>';
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    hostVersion: '1.38.0',
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );
  final parsed = DeclarativeViews.parse(views);

  group('0.1.105 结构与基线', () {
    test('V105/1 继承 0.1.104 冻结基线：页面/流程集合一致，改动只落 2 页 6 流程', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.104/' + entry.key,
        );
      }
      expect(
        parsed.pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮动 auth / credit 两页（S-06① 全量组首位）。
      const touchedPages = {'auth', 'credit'};
      final basePages = baseViews['pages'] as Map;
      final pages = views['pages'] as Map;
      for (final id in basePages.keys) {
        expect(
          jsonEncode(basePages[id]) == jsonEncode(pages[id]),
          touchedPages.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
      // 本轮动 6 个流程：S-02/S-06②/S-13/S-07/S-16/S-24（轻量 + 全量）。
      const touchedFlows = {
        'detectJwglxtSite',
        'syncJwglxtTimetable',
        'syncJwglxtPlan',
        'syncJwglxtGrades',
        'syncAexpLight',
        'syncAexpFull',
      };
      final baseFlowMap = baseFlows['flows'] as Map;
      final flowMap = flows['flows'] as Map;
      for (final id in baseFlowMap.keys) {
        expect(
          jsonEncode(baseFlowMap[id]) == jsonEncode(flowMap[id]),
          touchedFlows.contains(id) ? isFalse : isTrue,
          reason: id.toString(),
        );
      }
    });

    test('V105/2 manifest：版本 0.1.105、hostRange 不抬、features 尾部条目', () {
      expect(manifest['version'], '0.1.105');
      expect(manifest['hostRange'], '>=1.38.0 <2.0.0');
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      // 本轮不引入新宿主能力：下限保持 1.38.0，与 0.1.104 一致。
      expect(manifest['hostRange'], baseManifest['hostRange']);
      final hostVersion = _hostSource(
        'lib/plugins/contracts/host_version.dart',
      );
      final match = RegExp(
        r"kHostProtocolVersion = '([^']+)'",
      ).firstMatch(hostVersion);
      expect(match, isNotNull);
      expect(
        match!.group(1) == '1.38.0' || match.group(1)!.startsWith('1.38.'),
        isTrue,
        reason: 'hostRange 下限 1.38.0 应已被宿主协议覆盖',
      );
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('逐学期课表'));
      expect(features.last, contains('课表网格'));
      expect(features.last, contains('实验教务越权降级'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.105'));
      expect(description, contains('S-02'));
      expect(description, contains('S-24'));
      expect(artifact.manifest.version, '0.1.105');
      expect(artifact.manifest.hostRange, '>=1.38.0 <2.0.0');
    });

    test('V105/3 全部 flow 与九个页面都能被宿主解释器解析', () {
      for (final flowId in _flowIds(flows)) {
        final document = flows.cast<String, Object?>();
        expect(
          () => DeclarativeFlow.fromDocument(document, flowId),
          returnsNormally,
          reason: flowId,
        );
      }
      expect(parsed.pageIds, hasLength(9));
    });
  });

  group('S-02 站点探测的 server 头证据', () {
    test('V105/4 探测改 request + saveHeadersAs，证据文本补 server: 段', () {
      final probe = _flowStep(flows, 'detectJwglxtSite', 's02ProbePages');
      expect(probe['op'], 'request');
      expect(probe['saveHeadersAs'], _headerField);
      expect(probe['urlVar'], 's02ProbeTarget');
      expect(probe['onHttpError'], 'continue');
      expect(probe['responseType'], 'text');
      final target = _flowStep(flows, 'detectJwglxtSite', 's02ProbeTarget');
      expect(target['op'], 'set');
      expect(
        target['value'],
        'https://jwxt.swust.edu.cn/xtgl/login_slogin.html',
      );
      final evidence = _flowStep(flows, 'detectJwglxtSite', 's02EvidenceText');
      expect(evidence['value'], endsWith('|server:{{s02HeaderServerToken}}'));
      // 0.1.104 是 fetch_urls 且全仓没有 saveHeadersAs。
      final baseProbe = _flowStep(
        baseFlows,
        'detectJwglxtSite',
        's02ProbePages',
      );
      expect(baseProbe['op'], 'fetch_urls');
      expect(baseProbe.containsKey('saveHeadersAs'), isFalse);
      expect(_countInFile(_baseDir + '/flows.json', 'saveHeadersAs'), 0);
      // 宿主侧：request 支持 saveHeadersAs，响应头键小写。
      final runtime = _hostSource('lib/plugins/runtime/declarative_flow.dart');
      expect(runtime, contains("if (step.saveHeadersAs != null)"));
      final transport = _hostSource(
        'lib/plugins/runtime/io_session_network_transport.dart',
      );
      expect(transport, contains('toLowerCase'));
    });

    test('V105/5 合成响应 headers:{server: ZFSOFT} → 证据含 server:ZFSOFT', () async {
      final steps = _flowSteps(flows, 'detectJwglxtSite');
      Future<String> run(Map<String, String> headers) async {
        final outputs = await _runSteps(
          steps,
          respond: (request) => TransportResponse(
            status: 200,
            body: '<html>jwglxt login_slogin zftal-ui ZFSOFT</html>',
            headers: headers,
          ),
        );
        return outputs['jwglxtSiteEvidence']!.toString();
      }

      final hit = await run(const {'server': 'ZFSOFT'});
      expect(hit, contains('server:' + _serverToken));
      expect(hit.split('|').last, 'server:' + _serverToken);
      expect(hit, contains('jwglxt'));
      final miss = await run(const {'server': 'nginx'});
      expect(miss, contains('server:'));
      expect(miss, isNot(contains('server:' + _serverToken)));
      final absent = await run(const {});
      expect(absent, contains('server:'));
      expect(absent, isNot(contains('server:' + _serverToken)));
      // 大小写不同的头值也要命中（宿主把键小写、值保留原样）。
      final mixed = await run(const {'server': 'ZfSoft-Gateway'});
      expect(mixed, contains('server:' + _serverToken));
    });
  });

  group('S-06 校历进首位与逐学期课表', () {
    test('V105/6 auth/credit 的 fullSync 首位是 syncCalendarTerms', () {
      for (final pageId in const ['auth', 'credit']) {
        final raw = _page(views, pageId)['sourceSync'] as Map;
        final full = (raw['fullSync'] as List).cast<Map>();
        expect(full, hasLength(8), reason: pageId);
        final head = full.first.cast<String, dynamic>();
        expect(head['action'], _calendarAction, reason: pageId);
        expect(head['sourceId'], 'jwglxt', reason: pageId);
        expect(head['enabledField'], 'jwglxtEnabled', reason: pageId);
        expect(head['label'], '新教务校历', reason: pageId);
        // 原首位（新教务课表）仍在，位置后移一位。
        expect(full[1]['action'], 'syncJwglxtTimetable');
      }
      // credit 页的组条目都带 needsLoginAction，新条目要一致。
      final creditFull =
          ((_page(views, 'credit')['sourceSync'] as Map)['fullSync'] as List)
              .cast<Map>();
      expect(creditFull.first['needsLoginAction'], 'restoreSession');
      final authFull =
          ((_page(views, 'auth')['sourceSync'] as Map)['fullSync'] as List)
              .cast<Map>();
      expect(authFull.first.containsKey('needsLoginAction'), isFalse);
      // 校历动作是已声明的流程 id，宿主按 sourceSync 直接绑定，无需页面 actions。
      expect(_flowIds(flows), contains(_calendarAction));
      expect(
        _flowSteps(flows, _calendarAction).map((step) => step['op']),
        contains('calendar_terms'),
      );
      // 0.1.104 的全量组没有校历这一项。
      for (final pageId in const ['auth', 'credit']) {
        final baseRaw = (_page(baseViews, pageId)['sourceSync'] as Map);
        final baseFull = (baseRaw['fullSync'] as List).cast<Map>();
        expect(baseFull, hasLength(7), reason: pageId);
        expect(
          baseFull.any((entry) => entry['action'] == _calendarAction),
          isFalse,
        );
      }
      final host = _hostSource('lib/plugins/runtime/external_plugin.dart');
      expect(host, contains('数据源动作允许直接引用流程 id'));
      expect(host, contains('declaredFlowIds.contains(entry.action)'));
    });

    test('V105/7 3 学期夹具 → semesters 3 条、courses.semesterId 覆盖 3 学期', () async {
      final repeat = _flowStep(flows, 'syncJwglxtTimetable', _repeatId);
      expect(repeat['op'], 'repeat');
      expect(repeat['over'], 'termOptions');
      expect(repeat['as'], 's06Term');
      expect(repeat['maxIterations'], greaterThanOrEqualTo(8));
      final body = (repeat['steps'] as List).cast<Map>();
      expect(body, hasLength(lessThanOrEqualTo(32)));
      expect(
        body.map((step) => step['op']),
        containsAll(<String>[
          'request',
          'map_records',
          'append_list',
          'storage_write',
        ]),
      );
      // 去重键：按学期 id 合并，不按课程 id。
      expect(
        body.any(
          (step) =>
              step['op'] == 'append_list' && step['uniqueBy'] == 'semesterId',
        ),
        isTrue,
      );
      // 0.1.104 只抓当前学期：没有 repeat，fetchTimetable 直接用 termYear/termXqm。
      final baseFetch = _flowStep(
        baseFlows,
        'syncJwglxtTimetable',
        'fetchTimetable',
      );
      expect((baseFetch['form'] as Map)['xnm'], '{{termYear}}');
      expect(
        _flowSteps(
          baseFlows,
          'syncJwglxtTimetable',
        ).any((step) => step['op'] == 'repeat'),
        isFalse,
      );

      const term1 = '2025-2026-1';
      const term2 = '2025-2026-2';
      const term3 = '2024-2025-2';
      // 切片到 writeback 为止：最后一个 emit 引用的 captcha 标记由前段算得，不在片内。
      final steps = _slice(
        flows,
        'syncJwglxtTimetable',
        _repeatId,
        't95EmitWriteback',
      );
      final outputs = await _runSteps(
        steps,
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'activeSemesterId': term2,
          'activeSemesterName': '2025-2026学年第二学期',
          'activeSemesterStartDate': '2026-02-23',
          'activeSemesterTotalWeeks': 20,
          // 切片从逐学期抓取开始，主流程前段的 default_var 结果由夹具直接给出。
          'semesterNameSafe': '2025-2026学年第二学期',
          'semesterStartDateSafe': '2026-02-23',
          'semesterTotalWeeksSafe': 20,
          'termOptions': <Map<String, Object?>>[
            {'xnm': '2025', 'xqm': '3', 'index': 1, 'semesterId': term1},
            {'xnm': '2025', 'xqm': '12', 'index': 2, 'semesterId': term2},
            {'xnm': '2024', 'xqm': '12', 'index': 2, 'semesterId': term3},
          ],
        },
        respond: (request) {
          if (request.url.path.contains('xskbcx_cxXsKb')) {
            if (request.method == 'POST') {
              final xnm = request.formBody?['xnm'] ?? '';
              final xqm = request.formBody?['xqm'] ?? '';
              final code = 'C' + xnm + xqm;
              return TransportResponse(
                status: 200,
                body: jsonEncode({
                  'kbList': [
                    {
                      'kch': code,
                      'kcmc': '课程' + code,
                      'xm': '教师',
                      'xf': '2',
                      'zhxs': '32',
                      'kcxzmc': '必修',
                      'xqj': '1',
                      'jc': '1-2',
                      'zcd': '1-16',
                      'cdmc': '东1-101',
                    },
                  ],
                }),
                headers: const {'content-type': 'application/json'},
              );
            }
            // 页面通道：有 JSON 课表时 S-13 的网格结果不参与合并。
            return const TransportResponse(status: 200, body: _kbtableHtml);
          }
          return const TransportResponse(status: 200, body: '<html></html>');
        },
      );

      final semesters = (outputs['semesters']! as List).cast<Map>();
      expect(semesters, hasLength(3));
      expect(semesters.map((row) => row['id']).toSet(), <String>{
        term1,
        term2,
        term3,
      });
      // 当期学期用宿主给的开学日，其余按学期 id 推算。
      final active = semesters.firstWhere((row) => row['id'] == term2);
      expect(active['startDate'], '2026-02-23');
      expect(active['totalWeeks'], 20);
      final autumn = semesters.firstWhere((row) => row['id'] == term1);
      expect(autumn['startDate'], '2025-09-01');
      expect(autumn['name'], '2025-2026学年第一学期');
      final spring = semesters.firstWhere((row) => row['id'] == term3);
      expect(spring['startDate'], '2025-02-23');

      final courses = (outputs['courses']! as List).cast<Map>();
      expect(courses, hasLength(3));
      expect(courses.map((row) => row['semesterId']).toSet(), <String>{
        term1,
        term2,
        term3,
      });
      final sessions = (outputs['sessions']! as List).cast<Map>();
      expect(sessions, hasLength(3));
      expect(sessions.map((row) => row['semesterId']).toSet(), <String>{
        term1,
        term2,
        term3,
      });
      // JSON 通道有课时不该冒缺表文案。
      expect((outputs['warnings']! as List).single, '');
    });
  });

  group('S-13 课表网格与列表回退', () {
    test('V105/8 #kbtable 网格 + #kblist 回退 + 缺表文案', () async {
      final table = _flowStep(flows, 'syncJwglxtTimetable', 's13Kbtable');
      expect(table['op'], 'parse_timetable_table');
      expect(table['tableSelector'], '#kbtable');
      expect(table['allowEmpty'], isTrue);
      expect(table['semesterId'], '{{activeSemesterId}}');
      final list = _flowStep(flows, 'syncJwglxtTimetable', 's13KblistRows');
      expect(list['op'], 'parse_tables');
      expect(list['tableSelector'], '#kblist');
      expect(list['allowEmpty'], isTrue);
      final rows = _flowStep(flows, 'syncJwglxtTimetable', 's13KblistParsed');
      expect(rows['op'], 'parse_timetable_rows');
      expect(rows['input'], 's13KblistRows');
      expect(_countInFile(_baseDir + '/flows.json', 'kbtable'), 0);
      expect(
        _countInFile(_targetDir + '/flows.json', 'kbtable'),
        greaterThanOrEqualTo(1),
      );

      final steps = <Map<String, dynamic>>[
        ..._slice(flows, 'syncJwglxtTimetable', 's13KbPage', 's06AllSessions'),
        // 主流程的 emit 在更后面，这里只为读取变量补两条等价 emit。
        {
          'id': 'v105EmitCourses',
          'op': 'emit',
          'input': 'courses',
          'saveAs': 'courses',
        },
        {
          'id': 'v105EmitSessions',
          'op': 'emit',
          'input': 'sessions',
          'saveAs': 'sessions',
        },
      ];
      Future<Map<String, Object?>> run(String page) => _runSteps(
        steps,
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'activeSemesterId': '2025-2026-2',
          's06HasJsonCourses': false,
        },
        respond: (request) => TransportResponse(status: 200, body: page),
      );

      final grid = await run(_kbtableHtml);
      final gridCourses = (grid['courses']! as List).cast<Map>();
      final gridSessions = (grid['sessions']! as List).cast<Map>();
      expect(gridCourses, hasLength(3));
      expect(gridSessions, hasLength(3));
      expect(gridCourses.map((row) => row['name']).toSet(), <String>{
        '高等数学',
        '形势与政策',
        '创新创业',
      });
      // rowspan 覆盖格不重复出时段：高等数学只有一个时段，跨 1-2 节。
      final math = gridSessions.firstWhere((row) => row['teacher'] == '张三');
      expect(math['startSlot'], 1);
      expect(math['endSlot'], 2);
      expect(gridSessions.where((row) => row['teacher'] == '张三'), hasLength(1));
      expect((grid['warnings']! as List).single, '');

      final listOnly = await run(_kblistHtml);
      final listCourses = (listOnly['courses']! as List).cast<Map>();
      expect(listCourses, hasLength(2));
      expect(listCourses.map((row) => row['name']).toSet(), <String>{
        '课程A',
        '课程B',
      });
      expect((listOnly['sessions']! as List), hasLength(2));

      final missing = await run('<html><body><p>页面结构已变化</p></body></html>');
      expect((missing['courses']! as List), isEmpty);
      expect((missing['sessions']! as List), isEmpty);
      expect((missing['warnings']! as List).single, _missingTableText);
    });

    test('V105/12 全量流程里缺表不再硬失败，改为带文案的 partial', () async {
      final require = _flowStep(
        flows,
        'syncJwglxtTimetable',
        't95RequireTimetable',
      );
      expect(require['op'], 'assert');
      expect(require['onFail'], 'continue');
      expect(require['saveOkAs'], 't95HasTimetable');
      // 0.1.104 的同一步骤是硬断言：空课表直接中断整轮。
      expect(
        _flowStep(
          baseFlows,
          'syncJwglxtTimetable',
          't95RequireTimetable',
        ).containsKey('onFail'),
        isFalse,
      );

      final steps = _slice(
        flows,
        'syncJwglxtTimetable',
        _repeatId,
        't95EmitWriteback',
      );
      final outputs = await _runSteps(
        steps,
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'activeSemesterId': '2025-2026-2',
          'activeSemesterName': '2025-2026学年第二学期',
          'activeSemesterStartDate': '2026-02-23',
          'activeSemesterTotalWeeks': 20,
          'semesterNameSafe': '2025-2026学年第二学期',
          'semesterStartDateSafe': '2026-02-23',
          'semesterTotalWeeksSafe': 20,
          'termOptions': <Map<String, Object?>>[
            {
              'xnm': '2025',
              'xqm': '12',
              'index': 2,
              'semesterId': '2025-2026-2',
            },
          ],
        },
        respond: (request) {
          if (request.url.path.contains('xskbcx_cxXsKb') &&
              request.method == 'POST') {
            return const TransportResponse(
              status: 200,
              body: '{"kbList":[]}',
              headers: {'content-type': 'application/json'},
            );
          }
          // 页面通道也没有课表表：两路都空。
          return const TransportResponse(
            status: 200,
            body: '<html><body><p>当前学期未排课</p></body></html>',
          );
        },
      );
      expect((outputs['courses']! as List), isEmpty);
      expect((outputs['sessions']! as List), isEmpty);
      expect((outputs['semesters']! as List), isEmpty);
      expect((outputs['warnings']! as List).single, _missingTableText);
      expect(outputs['writeback'], isTrue);
      final bundle = DeclarativeImportMapper.fromOutputs(
        outputs,
        sourceId: 'jwglxt',
      );
      expect(bundle.warnings, contains(_missingTableText));
      expect(DeclarativeImportMapper.declaresRecords(outputs), isFalse);
      expect(DeclarativeImportMapper.declaresRecordIntent(outputs), isTrue);
    });
  });

  group('S-07 培养方案 PDF 失败降级为 planIssue', () {
    test('V105/9 PDF 404 → 计划课程照常写回，planIssue 等于基准原文', () async {
      final pdfStep = _flowStep(flows, 'syncJwglxtPlan', 's07PdfBytes');
      expect(pdfStep['op'], 'request');
      expect(pdfStep['responseType'], 'base64');
      expect(pdfStep['onHttpError'], 'continue');
      expect(pdfStep['maxBytes'], 25165824);
      expect(pdfStep['followRedirects'], isFalse);
      final textStep = _flowStep(flows, 'syncJwglxtPlan', 's07PdfText');
      expect(textStep['op'], 'pdf_text');
      expect(textStep['onFail'], 'continue');
      expect(textStep.containsKey('saveErrorAs'), isTrue);
      expect(_countInFile(_baseDir + '/flows.json', _planPdfIssue), 0);
      expect(_countInFile(_targetDir + '/flows.json', _planPdfIssue), 1);
      // 0.1.104 的培养方案流程没有 PDF 步骤。
      expect(
        _flowSteps(baseFlows, 'syncJwglxtPlan').map((step) => step['op']),
        isNot(contains('pdf_text')),
      );

      final outputs = await _runSteps(
        _flowSteps(flows, 'syncJwglxtPlan'),
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'activeSemesterId': '2025-2026-2',
        },
        respond: (request) {
          if (request.url.path.contains('xsxyqk_cxXsxyqkIndex')) {
            return TransportResponse(status: 200, body: _planPageHtml());
          }
          if (request.url.path.contains('getfile') ||
              request.url.path.endsWith('.pdf')) {
            // 附件 404：网页正常，只有 PDF 取不到。
            return const TransportResponse(status: 404, body: 'not found');
          }
          return const TransportResponse(
            status: 200,
            body: '<html>jwxt 主控菜单 gnmkdm</html>',
          );
        },
      );
      final planCourses = (outputs['planCourses']! as List).cast<Map>();
      expect(planCourses, hasLength(3));
      expect(outputs['writeback'], isTrue);
      expect(outputs['planIssue'], _planPdfIssue);
      // 写回前先确认这条 issue 会被宿主的 notices 通道收下。
      final bundle = DeclarativeImportMapper.fromOutputs(
        outputs,
        sourceId: 'jwglxt',
      );
      expect(bundle.pdfPlanIssue, _planPdfIssue);
      expect(bundle.warnings, contains(_planPdfIssue));
      expect(bundle.planCourses, hasLength(3));
    });
  });

  group('S-16 成绩空结果的 HTML 兜底', () {
    test('V105/10 items:[] + HTML 表含「合计」行 → 只出 2 条成绩', () async {
      final steps = _flowSteps(flows, 'syncJwglxtGrades');
      final fetch = _flowStep(flows, 'syncJwglxtGrades', 'fetchGrades');
      expect(fetch['saveBodyAs'], 'g96GradeRawBody');
      final htmlStep = _flowStep(flows, 'syncJwglxtGrades', 'g96GradePageHtml');
      expect(htmlStep['op'], 'request');
      expect(htmlStep['responseType'], 'html');
      final parsed = _flowStep(flows, 'syncJwglxtGrades', 'g96GradeRows');
      expect(parsed['op'], 'parse_tables');
      final columns = (parsed['columns'] as Map).cast<String, dynamic>();
      for (final column in const [
        'courseName',
        'scoreText',
        'credit',
        'gradePoint',
        'courseCode',
        'courseType',
        'semester',
      ]) {
        expect(columns.containsKey(column), isTrue, reason: column);
      }
      final require = _flowStep(flows, 'syncJwglxtGrades', 'g93RequireGrades');
      expect(require['input'], 'g96GradesOrEmpty');
      expect(_countInFile(_baseDir + '/flows.json', 'confirmedEmpty'), 0);

      Future<Map<String, Object?>> run(String page) => _runSteps(
        steps,
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'activeSemesterId': '2025-2026-2',
        },
        respond: (request) {
          if (request.url.path.contains('cjcx_cxXsgrcj') &&
              request.method == 'POST') {
            return const TransportResponse(
              status: 200,
              body: '{"items":[],"totalResult":0,"totalCount":0}',
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.contains('cjcx_cxXsgrcj')) {
            return TransportResponse(status: 200, body: page);
          }
          return const TransportResponse(
            status: 200,
            body: '<html>jwxt 主控菜单 gnmkdm</html>',
          );
        },
      );

      final withTable = await run(_gradeTableHtml);
      final grades = (withTable['grades']! as List).cast<Map>();
      expect(grades, hasLength(2));
      expect(grades.map((row) => row['courseName']).toSet(), <String>{
        '高等数学',
        '线性代数',
      });
      expect(withTable['confirmedEmpty'], isTrue);
      expect(withTable['writeback'], isTrue);

      // 真·确认空：没有 HTML 表时不再抛错，而是 confirmedEmpty = true。
      final empty = await run('<html><body><p>本学期无成绩</p></body></html>');
      expect((empty['grades']! as List), isEmpty);
      expect(empty['confirmedEmpty'], isTrue);
      expect(empty['writeback'], isTrue);
      final bundle = DeclarativeImportMapper.fromOutputs(
        empty,
        sourceId: 'jwglxt',
      );
      expect(bundle.confirmedEmpty, isTrue);
      expect(bundle.grades, isEmpty);
      // 宿主侧：confirmedEmpty 让「合法空」跳过写回拦截。
      final page = _hostSource('lib/ui/external_plugin_page.dart');
      expect(page, contains('!holdsRecords && !confirmedEmpty'));
      expect(page, contains('_retainedEmptyFields(warnings)'));
    });
  });

  group('S-24 实验教务越权降级为 warning', () {
    test('V105/11 响应含「越权访问」→ 不抛错、warnings 含文案、学期不登记', () async {
      for (final flowName in const ['syncAexpLight', 'syncAexpFull']) {
        final anyForbidden = _flowStep(flows, flowName, 's24AnyRows');
        expect(anyForbidden['op'], 'append_list');
        expect(
          (anyForbidden['inputs'] as List).first,
          'aexpAnyRows',
          reason: flowName,
        );
        final require = _flowStep(flows, flowName, 'requireAexpData');
        expect(require['input'], 's24AnyRows', reason: flowName);
        final warn = _flowStep(flows, flowName, 's24Warnings');
        expect(
          (warn['value'] as List).single,
          '{{s24WarnText}}',
          reason: flowName,
        );
        final emit = _flowStep(flows, flowName, 's24EmitWarnings');
        expect(emit['saveAs'], 'warnings', reason: flowName);
      }
      // 轻量流程：越权断言已降级，不再是硬失败。
      final light = _flowStep(flows, 'syncAexpLight', 'aexpNoForbidden');
      expect(light['notContains'], '越权访问');
      expect(light['onFail'], 'continue');
      expect(light['saveOkAs'], 'aexpForbiddenOk');
      final baseLight = _flowStep(
        baseFlows,
        'syncAexpLight',
        'aexpNoForbidden',
      );
      expect(baseLight.containsKey('onFail'), isFalse);
      // 全量流程：逐学年越权聚合成一个 warning。
      final repeat = _flowStep(flows, 'syncAexpFull', 's23FetchYears');
      final bodyIds = (repeat['steps'] as List)
          .cast<Map>()
          .map((step) => step['id'].toString())
          .toList();
      expect(bodyIds, contains('s24ForbiddenAcc'));
      expect(
        bodyIds.indexOf('s24ForbiddenAcc'),
        greaterThan(bodyIds.indexOf('s23NoForbidden')),
      );
      expect(_countInFile(_baseDir + '/flows.json', _aexpForbiddenText), 0);
      expect(_countInFile(_targetDir + '/flows.json', _aexpForbiddenText), 2);

      final outputs = await _runSteps(
        _flowSteps(flows, 'syncAexpLight'),
        initialVars: <String, Object?>{
          'uaDesktop': 'verify-ua',
          'uaMobile': 'verify-ua-mobile',
          'activeSemesterId': '2025-2026-2',
          'activeSemesterName': '2025-2026学年第2学期',
          'activeSemesterStartDate': '2026-02-23',
          'activeSemesterTotalWeeks': 20,
        },
        respond: (request) {
          if (request.url.path.contains('authserver/login')) {
            return TransportResponse(
              status: 200,
              body: '<html>authserver login</html>',
              finalUri: Uri.parse('https://sjjx.dean.swust.edu.cn/swust/'),
            );
          }
          if (request.url.path.contains('teachnAction')) {
            return const TransportResponse(
              status: 200,
              body: '<html><body>越权访问：您无权查看该学年实验安排</body></html>',
            );
          }
          return const TransportResponse(status: 200, body: '<html></html>');
        },
      );
      final warnings = (outputs['warnings']! as List).cast<String>();
      expect(warnings, contains(_aexpForbiddenText));
      expect((outputs['semesters']! as List), isEmpty);
      expect((outputs['courses']! as List), isEmpty);
      expect((outputs['sessions']! as List), isEmpty);
      // writeback 仍为 true：空记录 + warning 会被宿主的 retainedEmpty 分支拦住，
      // 不落任何写回事务，同时把这一批标成 partial（见下面对宿主源码的断言）。
      expect(outputs['writeback'], isTrue);
      final bundle = DeclarativeImportMapper.fromOutputs(
        outputs,
        sourceId: 'aexp',
      );
      expect(bundle.warnings, contains(_aexpForbiddenText));
      expect(DeclarativeImportMapper.declaresRecords(outputs), isFalse);
      expect(DeclarativeImportMapper.declaresRecordIntent(outputs), isTrue);
      // 宿主侧：带 warning 的一批按 partial 呈现。
      final page = _hostSource('lib/ui/external_plugin_page.dart');
      expect(page, contains("'syncResultStatus': 'partial'"));
      expect(page, contains("outcome.warnings = warnings;"));
      expect(page, contains(': (anyOk ? \'partial\' : \'failed\');'));
    });
  });
}
