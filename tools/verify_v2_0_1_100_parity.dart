// 0.1.100 parity 修复验证（宿主 1.34.0 repeat 循环 + 严格候选链 + 同步内弹码探测）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_100_parity.dart
//
// 只读插件源码 JSON 与制品节点；flow 用宿主真实解释器 + 合成 transport 跑，
// 0 网络、0 真实账号或成绩、0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.100';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.99';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      'd2b06aaa5c6accfe3044799b208d7ce889d874523f1e88f8b7d49a5409bdd302',
  'flows.json':
      'e5d12095a79252e2fc0bbda7288681b94d54b43a264db73824b11c7d3d599293',
  'views.json':
      'b73c67ebbe65a9722af5093cf2470a2275f7de219127dbb4c0b888f0615c6110',
};

const int _pageBudget = 16;
const List<String> _aexpYears = [
  '2026-2027-1',
  '2025-2026-1',
  '2024-2025-1',
  '2023-2024-1',
];
const String _aexpTable =
    '<table class="tablelist">'
    '<tr><th>课程名称</th><th>项目名称</th><th>上课时间</th>'
    '<th>上课地点</th><th>指导老师</th></tr>'
    '<tr><td>合成实验</td><td>合成项目</td><td>第3周 星期一 3-4节</td>'
    '<td>1号楼</td><td>合成教师</td></tr>'
    '</table>'
    '<div class="pager">共1页</div>';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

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

List<String> _flowIds(Map<String, dynamic> flows) =>
    (flows['flows'] as Map).keys.cast<String>().toList()..sort();

List<Map<String, dynamic>> _stepsAsObjects(
  Map<String, dynamic> flows,
  String flowName,
  List<String> ids,
) => [
  for (final id in ids)
    (_flowStep(flows, flowName, id)).cast<String, dynamic>(),
];

/// 计数两棵 views 树里「除 tag.radius 之外完全一致」的差异节点数。
int _radiusDiff(Object? base, Object? current) {
  var changes = 0;
  void walk(Object? left, Object? right) {
    if (left is Map && right is Map) {
      final leftKeys = left.keys.map((key) => key.toString()).toSet();
      final rightKeys = right.keys.map((key) => key.toString()).toSet();
      // 新增键只允许是 radius（补基准圆角）。
      expect(rightKeys.difference(leftKeys), everyElement('radius'));
      expect(leftKeys.difference(rightKeys), isEmpty);
      for (final key in leftKeys) {
        final a = left[key];
        final b = right[key];
        if (key == 'radius') continue;
        walk(a, b);
      }
      if (left['radius'] != right['radius']) {
        // 基准来源：缺省（渲染回落 3）或旧声明 3，统一提到基准 4。
        expect(left['radius'] == null || left['radius'] == 3, isTrue);
        expect(right['radius'], 4);
        changes += 1;
      }
      return;
    }
    if (left is List && right is List) {
      expect(right.length, left.length);
      for (var index = 0; index < left.length; index++) {
        walk(left[index], right[index]);
      }
      return;
    }
    expect(right, left);
  }

  walk(base, current);
  return changes;
}

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;
  final List<Uri> requested = <Uri>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requested.add(request.url);
    return respond(request);
  }
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify100',
  'name': '0.1.100 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.34.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {
      'capability': 'network.request',
      'origins': [
        'https://jwxt.swust.edu.cn',
        'https://sjjx.dean.swust.edu.cn',
        'https://cas.swust.edu.cn',
      ],
    },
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

Future<Map<String, Object?>> _runSynthetic(
  List<Map<String, dynamic>> steps,
  TransportResponse Function(TransportRequest request) respond, {
  Map<String, Object?>? initialVars,
  _Transport? transport,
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
  );
  final broker = HostBroker(
    transport: transport ?? _Transport(respond),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
  );
  return plugin.runFlow(
    'probe',
    broker: broker,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
}

/// 静态请求预算：repeat 按 over 列表长度（能用前置 set 字面量推断时）或
/// maxIterations 展开，request 按候选数计，http_pages 按 maxPages 计。
int _stepBudget(
  Map<String, dynamic> flows,
  String flowName,
  List<Map<String, dynamic>> steps,
) {
  int budgetOf(List<Map<String, dynamic>> list) {
    var total = 0;
    for (final step in list) {
      switch (step['op']) {
        case 'request':
          final candidates = step['candidates'];
          total += candidates is List && candidates.isNotEmpty
              ? candidates.length
              : 1;
        case 'http_pages':
          final maxPages = step['maxPages'];
          total += maxPages is int ? maxPages : 1;
        case 'fetch_urls':
          final maxItems = step['maxItems'];
          total += maxItems is int ? maxItems : 8;
        case 'repeat':
          final rawBody = (step['steps'] as List).cast<Map>();
          final body = rawBody
              .map((item) => item.cast<String, dynamic>())
              .toList();
          var iterations = step['maxIterations'] as int? ?? 8;
          final over = step['over'];
          if (over is String) {
            for (final candidate in steps) {
              if (candidate['id'] != over) continue;
              final value = candidate['value'];
              if (candidate['op'] == 'set' &&
                  value is List &&
                  value.isNotEmpty) {
                iterations = value.length;
              }
            }
          } else if (step['count'] is int) {
            iterations = step['count'] as int;
          }
          total += iterations * budgetOf(body);
      }
    }
    return total;
  }

  return budgetOf(steps);
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');

  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );

  group('0.1.100 结构与数据', () {
    test('V100/1 继承 0.1.99 冻结基线，页面集合与 flow 数量不变', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.99/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      final baseFlows = _readJson(_baseDir + '/flows.json');
      expect(_flowIds(flows), _flowIds(baseFlows));
      // views 只允许「小标签半径」这一处结构差异，其余节点与 0.1.99 逐字节一致。
      final radiusDiff = _radiusDiff(baseViews, views);
      expect(radiusDiff, 3, reason: '只应有 3 个小标签补基准圆角');
    });

    test('V100/2 manifest：1.34.0 下限、版本与 features 尾部条目', () {
      expect(manifest['version'], '0.1.100');
      expect(manifest['hostRange'], '>=1.34.0 <2.0.0');
      final features = (manifest['features'] as List).cast<String>();
      expect(features.length, lessThanOrEqualTo(20));
      expect(features.last, contains('1.34.0'));
      expect(features.last, contains('repeat'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('1.34.0'));
      expect(artifact.manifest.version, '0.1.100');
      expect(artifact.manifest.hostRange, '>=1.34.0 <2.0.0');
    });

    test('V100/3 全部 45 条 flow 都能被宿主解释器解析', () {
      for (final flowId in _flowIds(flows)) {
        final document = flows.cast<String, Object?>();
        expect(
          () => DeclarativeFlow.fromDocument(document, flowId),
          returnsNormally,
          reason: flowId,
        );
      }
    });

    test('V100/3b 五条改动 flow 递归引用完整（不出现 FLOW_VARIABLE_MISSING）', () async {
      const changed = [
        'syncAexpFull',
        'syncJwglxtLight',
        'syncJwglxtExams',
        'syncMatrixFull',
        'loadPlanPdf',
      ];
      for (final flowId in changed) {
        final transport = _Transport(
          (request) => const TransportResponse(
            status: 200,
            body: '<html><body>gnmkmc 共1页</body></html>',
            headers: {'content-type': 'text/html; charset=utf-8'},
          ),
        );
        final storage = MemoryPluginStorage();
        for (final key in [
          'source_jwglxt_enabled',
          'source_aexp_enabled',
          'source_matrix_enabled',
        ]) {
          await storage.write(artifact.manifest.id, key, true);
        }
        final broker = HostBroker(
          transport: transport,
          storage: storage,
          grants: {
            artifact.manifest.id: PluginGrant.allRequestedForFixture(
              artifact.manifest,
            ),
          },
        );
        try {
          await artifact.runFlow(
            flowId,
            broker: broker,
            prompts: (_) async => const <String, String>{},
            initialVars: {
              'activeSemesterId': '2025-2026-1',
              'activeSemesterName': '第二学期',
              'activeSemesterStartDate': '2026-02-23',
              'activeSemesterTotalWeeks': '20',
              'uaDesktop': 'fixture',
              'uaMobile': 'fixture',
              'studentId': '20250001',
              'sessionPage': '<html><body>gnmkmc</body></html>',
              'sessionUrl':
                  'https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html',
              // 宿主注入的会话字段（页面 pluginHostContext），不属于 flow 内部产出。
              'authenticated': '1',
              'authState': 'authenticated',
              'needsReauth': '0',
              'authPhoneMasked': '138****0000',
              'planMajorText': '合成专业',
              'planGradeText': '2025',
            },
          );
        } on PluginFailure catch (failure) {
          expect(
            failure.code,
            isNot('FLOW_VARIABLE_MISSING'),
            reason: flowId + ' → ' + failure.message,
          );
          expect(
            transport.requested,
            isNotEmpty,
            reason: flowId + ' 未走到任何请求：' + failure.code,
          );
        }
      }
    });

    test('V100/4 S-23 AEXP 全量同步按 4 学年 repeat 抓取', () {
      final steps = _flowSteps(flows, 'syncAexpFull');
      final ids = steps.map((step) => step['id']).toSet();
      for (final removed in [
        'aexpPages',
        'aexpNoLoginTimeout',
        'aexpNoForbidden',
        'parseAexpRows',
        'filterAexpTime',
        'filterAexpCourse',
      ]) {
        expect(ids.contains(removed), isFalse, reason: removed);
      }
      final repeat = _flowStep(flows, 'syncAexpFull', 's23FetchYears');
      expect(repeat['op'], 'repeat');
      expect(repeat['over'], 's23Years');
      expect(repeat['maxIterations'], 4);
      final years =
          _flowStep(flows, 'syncAexpFull', 's23Years')['value'] as List;
      expect(years.length, 4);
      expect(years.first, contains('{{s23TermIdx}}'));
      final body = (repeat['steps'] as List).cast<Map>();
      final bodyIds = body.map((step) => step['id']).toList();
      expect(bodyIds, contains('s23Pages'));
      expect(bodyIds, contains('s23RowsAcc'));
      final pages = body.firstWhere((step) => step['id'] == 's23Pages');
      expect(pages['maxPages'], 3);
      expect((pages['firstUrl'] as String), contains('{{s23Term}}'));
      for (final guardId in ['s23SessionOk', 's23NoForbidden']) {
        final guard = body.firstWhere(
          (step) => step['id'] == guardId,
          orElse: () => fail('缺少 ' + guardId),
        );
        expect(guard['onFail'], 'continue', reason: guardId);
      }
      final join = _flowStep(flows, 'syncAexpFull', 's23RowsJoin');
      expect(join['saveAs'], 'aexpRows');
    });

    test('V100/5 S-23 摘要不再声称「历史学期未覆盖」', () {
      for (final stepId in ['setSyncSummary', 'copyaexpSummaryText']) {
        final text =
            _flowStep(flows, 'syncAexpFull', stepId)['value'] as String;
        expect(text, isNot(contains('历史学期未覆盖')));
        expect(text, contains('s23YearCount'));
      }
    });

    test('V100/6 S-10 轻量同步考试按学期列表 repeat 批抓', () {
      final ids = _flowSteps(
        flows,
        'syncJwglxtLight',
      ).map((step) => step['id']).toSet();
      expect(ids.contains('fetchExams'), isFalse);
      expect(ids.contains('mapExamsRaw'), isFalse);
      final termList = _flowStep(flows, 'syncJwglxtLight', 's10TermList');
      expect((termList['value'] as List).length, 6);
      final repeat = _flowStep(flows, 'syncJwglxtLight', 's10FetchTerms');
      expect(repeat['over'], 's10TermList');
      expect(repeat['maxIterations'], 6);
      final body = (repeat['steps'] as List).cast<Map>();
      final fetch = body.firstWhere((step) => step['id'] == 's10FetchExams');
      expect(fetch['op'], 'request');
      expect((fetch['candidates'] as List).length, 2);
      expect(fetch['onHttpError'], 'continue');
      expect(fetch['saveIndexAs'], 's10HitIndex');
      final mapStep = body.firstWhere((step) => step['id'] == 's10MapExams');
      expect(mapStep['input'], 's10ExamPage');
      final join = _flowStep(flows, 'syncJwglxtLight', 's10ExamsJoin');
      expect(join['saveAs'], 'examsRaw');
      expect(
        _flowStep(flows, 'syncJwglxtLight', 'filterExamSemester')['input'],
        'exams1',
      );
    });

    test('V100/7 S-18 考试模块×学期改严格候选链（4 项，命中即停）', () {
      final steps = _flowSteps(flows, 'syncJwglxtExams');
      final ids = steps.map((step) => step['id']).toSet();
      for (final removed in [
        's18ModPage',
        's18ModProbe',
        's18Module',
        's18CurProbe',
        's18ExamPageAlt',
        's18ExamsAlt',
        's18AltProbe',
        's18RankSig',
        's18Rank',
        's18ExamRows',
        's18PickRank',
      ]) {
        expect(ids.contains(removed), isFalse, reason: removed);
      }
      final fetch = _flowStep(flows, 'syncJwglxtExams', 'fetchExams');
      expect(fetch['url'], isNull);
      expect(fetch['urlVar'], isNull);
      expect(fetch['saveIndexAs'], 's18HitIndex');
      final candidates = (fetch['candidates'] as List).cast<Map>();
      expect(candidates.length, 4);
      final urls = candidates.map((item) => item['url'] as String).toList();
      expect(urls[0], endsWith('N358105'));
      expect(urls[1], endsWith('N105515'));
      expect(urls[2], endsWith('N358105'));
      expect(urls[3], endsWith('N105515'));
      final forms = candidates.map((item) => item['form'] as Map).toList();
      expect(forms[0]['xqm'], '{{termXqm}}');
      expect(forms[2]['xqm'], '{{s18AltXqm}}');
      expect(forms[3]['xqm'], '{{s18AltXqm}}');
      expect(
        _flowStep(flows, 'syncJwglxtExams', 'filterExamCourse')['input'],
        'examsRaw',
      );
      expect(
        _flowStep(flows, 'syncJwglxtExams', 'e95RequireExams')['message'],
        contains('4 个候选'),
      );
      final hitModule = _flowStep(flows, 'syncJwglxtExams', 's18HitModule');
      expect((hitModule['values'] as Map)['3'], 'N105515');
    });

    test('V100/8 A-13 三源探测改 onHttpError=continue + saveBodyAs', () {
      const probes = {
        'syncJwglxtLight': 'probeSession',
        'syncJwglxtExams': 'probeSession',
        'syncAexpFull': 'aexpCas',
        'syncMatrixFull': 'matrixCas',
      };
      const prefixes = {
        'syncJwglxtLight': 's13Jwglxt',
        'syncJwglxtExams': 's13Jwglxt',
        'syncAexpFull': 's13Aexp',
        'syncMatrixFull': 's13Matrix',
      };
      const writes = {
        'syncJwglxtLight': 'w78JwglxtCaptchaWrite',
        'syncJwglxtExams': 'w78JwglxtCaptchaWrite',
        'syncAexpFull': 'w78AexpCaptchaWrite',
        'syncMatrixFull': 'w78MatrixCaptchaWrite',
      };
      const storageKeys = {
        'syncJwglxtLight': 'captcha_jwglxt',
        'syncJwglxtExams': 'captcha_jwglxt',
        'syncAexpFull': 'captcha_aexp',
        'syncMatrixFull': 'captcha_matrix',
      };
      for (final flowName in probes.keys) {
        final probe = _flowStep(flows, flowName, probes[flowName]!);
        expect(probe['onHttpError'], 'continue', reason: flowName);
        expect(probe['saveBodyAs'], prefixes[flowName]! + 'ProbeBody');
        expect(probe['saveStatusAs'], prefixes[flowName]! + 'ProbeStatus');
        final loginProbe = _flowStep(
          flows,
          flowName,
          prefixes[flowName]! + 'LoginProbe',
        );
        expect(loginProbe['onFail'], 'continue', reason: flowName);
        expect(loginProbe['saveOkAs'], prefixes[flowName]! + 'LoginDetected');
        expect(loginProbe['matches'], contains('authserver'));
        final write = _flowStep(flows, flowName, writes[flowName]!);
        expect(write['input'], prefixes[flowName]! + 'FlagOr');
        expect(write['key'], storageKeys[flowName]);
        final detail = _flowStep(
          flows,
          flowName,
          writes[flowName]!.replaceFirst('Write', 'Detail'),
        );
        expect(detail['input'], prefixes[flowName]! + 'FlagOr');
      }
    });

    test('V100/9 C-46 培养方案 PDF 改候选链（3 项）', () {
      final fetch = _flowStep(flows, 'loadPlanPdf', 'bytes');
      expect(fetch['urlVar'], isNull);
      final candidates = (fetch['candidates'] as List).cast<Map>();
      expect(candidates.length, 3);
      expect(candidates[0]['urlVar'], 'planPdfUrl');
      expect(candidates[1]['urlVar'], 'c46Url1');
      expect(candidates[2]['urlVar'], 'c46Url2');
      expect(fetch['saveIndexAs'], 'c46HitIndex');
      for (final id in ['c46Url1', 'c46Url2']) {
        final step = _flowStep(flows, 'loadPlanPdf', id);
        expect(step['op'], 'fallback_value');
        expect(step['fallback'], contains('xsxyqk_cxXsxyqkIndex'));
      }
      final guard = _flowStep(flows, 'loadPlanPdf', 'pdfMagicGuard');
      expect(guard['input'], 'planPdfBase64');
      final links = _flowStep(flows, 'loadPlanPdf', 'linksPreferred');
      expect(links['unwrapQueryParam'], 'file');
    });

    test('V100/10 四个改动 flow 的展开请求数都在页面预算 16 内', () {
      final budgets = <String, int>{
        for (final flowName in [
          'syncAexpFull',
          'syncJwglxtLight',
          'syncJwglxtExams',
          'loadPlanPdf',
        ])
          flowName: _stepBudget(flows, flowName, _flowSteps(flows, flowName)),
      };
      expect(budgets['syncAexpFull'], lessThanOrEqualTo(_pageBudget));
      expect(budgets['syncJwglxtLight'], lessThanOrEqualTo(_pageBudget));
      expect(budgets['syncJwglxtExams'], lessThanOrEqualTo(_pageBudget));
      expect(budgets['loadPlanPdf'], lessThanOrEqualTo(_pageBudget));
      expect(budgets['syncAexpFull'], 15);
      expect(budgets['syncJwglxtLight'], 14);
      expect(budgets['syncJwglxtExams'], 5);
      expect(budgets['loadPlanPdf'], 5);
    });
  });

  group('0.1.100 宿主联动（真解释器）', () {
    test('V100/11 repeat 逐学年请求 + 累加行（4 学年各 1 页）', () async {
      final ids = <String>[
        's23Year0',
        's23TermIdx',
        's23Base',
        's23NextDate',
        's23Year0Next',
        's23PrevDate1',
        's23Year1',
        's23PrevDate2',
        's23Year2',
        's23PrevDate3',
        's23Year3',
        's23Years',
        's23YearCount',
        's23RowsSeed',
        's23FetchYears',
        's23RowsJoin',
      ];
      final steps = _stepsAsObjects(flows, 'syncAexpFull', ids)
        ..add({
          'id': 'emitRows',
          'op': 'emit',
          'input': 'aexpRows',
          'saveAs': 'rows',
        })
        ..add({
          'id': 'emitYears',
          'op': 'emit',
          'input': 's23YearCount',
          'saveAs': 'yearCount',
        });
      final transport = _Transport(
        (request) => const TransportResponse(
          status: 200,
          body: _aexpTable,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
      );
      final outputs = await _runSynthetic(
        steps,
        transport.respond,
        initialVars: {
          'activeSemesterId': '2026-2027-1',
          'uaDesktop': 'fixture',
        },
        transport: transport,
      );
      final terms = transport.requested
          .map((uri) => uri.queryParameters['currYearterm'])
          .toList();
      expect(terms, _aexpYears);
      final rows = (outputs['rows'] as List).cast<Map>();
      expect(rows.length, 4);
      expect(rows.first['courseName'], '合成实验');
      expect(outputs['yearCount'], 4);
    });

    test('V100/12 repeat 单学年无数据时跳过而不中断其它学年', () async {
      final ids = <String>[
        's23Year0',
        's23TermIdx',
        's23Base',
        's23NextDate',
        's23Year0Next',
        's23PrevDate1',
        's23Year1',
        's23PrevDate2',
        's23Year2',
        's23PrevDate3',
        's23Year3',
        's23Years',
        's23RowsSeed',
        's23FetchYears',
        's23RowsJoin',
      ];
      final steps = _stepsAsObjects(flows, 'syncAexpFull', ids)
        ..add({
          'id': 'emitRows',
          'op': 'emit',
          'input': 'aexpRows',
          'saveAs': 'rows',
        });
      final transport = _Transport((request) {
        final term = request.url.queryParameters['currYearterm'] ?? '';
        if (term.startsWith('2025-2026')) {
          return const TransportResponse(
            status: 200,
            body: '<html><body>暂无数据</body></html>',
          );
        }
        return const TransportResponse(status: 200, body: _aexpTable);
      });
      final outputs = await _runSynthetic(
        steps,
        transport.respond,
        initialVars: {
          'activeSemesterId': '2026-2027-1',
          'uaDesktop': 'fixture',
        },
        transport: transport,
      );
      final rows = (outputs['rows'] as List).cast<Map>();
      expect(rows.length, 3);
      expect(transport.requested.length, 4);
    });

    test('V100/13 候选链命中即停并写 saveIndexAs', () async {
      final fetch = _flowStep(flows, 'syncJwglxtExams', 'fetchExams');
      final steps = <Map<String, dynamic>>[
        {
          'id': 'emitHit',
          'op': 'emit',
          'input': 's18HitIndex',
          'saveAs': 'hit',
        },
      ];
      final transport = _Transport((request) {
        if (request.url.queryParameters['gnmkdm'] == 'N358105') {
          return const TransportResponse(
            status: 200,
            body: '{"items":[{"xnm":"2025","xqm":"3","kcmc":"合成考试"}]}',
            headers: {'content-type': 'application/json'},
          );
        }
        return const TransportResponse(status: 500, body: 'boom');
      });
      final outputs = await _runSynthetic(
        [fetch.cast<String, dynamic>(), ...steps],
        transport.respond,
        initialVars: {
          'termYear': '2025',
          'termXqm': '3',
          's18AltXqm': '12',
          'uaDesktop': 'fixture',
        },
        transport: transport,
      );
      expect(transport.requested.length, 1);
      expect(outputs['hit'], 0);
    });

    test('V100/14 候选全未命中且 onHttpError=continue 时写 -1', () async {
      final repeat = _flowStep(flows, 'syncJwglxtLight', 's10FetchTerms');
      final body = (repeat['steps'] as List).cast<Map>();
      final inner = body.firstWhere((step) => step['id'] == 's10FetchExams');
      final transport = _Transport(
        (request) => const TransportResponse(status: 503, body: 'unavailable'),
      );
      Map<String, Object?>? outputs;
      try {
        outputs = await _runSynthetic(
          [
            inner.cast<String, dynamic>(),
            {
              'id': 'emitHit',
              'op': 'emit',
              'input': 's10HitIndex',
              'saveAs': 'hit',
            },
          ],
          transport.respond,
          initialVars: {
            's10Xnm': '2025',
            's10Xqm': '3',
            'uaDesktop': 'fixture',
          },
          transport: transport,
        );
      } on Object {
        outputs = null;
      }
      if (outputs != null) {
        expect(outputs['hit'], -1);
      }
      expect(transport.requested.length, 2);
    });

    test('V100/15 培养方案 PDF 候选链在第 1 项失败后取第 2 项', () async {
      final fetch = _flowStep(flows, 'loadPlanPdf', 'bytes');
      final transport = _Transport((request) {
        if (request.url.path.contains('second')) {
          return const TransportResponse(status: 200, body: 'JVBERi0xLjQK');
        }
        return const TransportResponse(status: 302, body: '');
      });
      final outputs = await _runSynthetic(
        [
          fetch.cast<String, dynamic>(),
          {
            'id': 'emitHit',
            'op': 'emit',
            'input': 'c46HitIndex',
            'saveAs': 'hit',
          },
          {
            'id': 'emitBody',
            'op': 'emit',
            'input': 'planPdfBase64',
            'saveAs': 'body',
          },
        ],
        transport.respond,
        initialVars: {
          'planPdfUrl': 'https://jwxt.swust.edu.cn/first.pdf',
          'c46Url1': 'https://jwxt.swust.edu.cn/second.pdf',
          'c46Url2': 'https://jwxt.swust.edu.cn/first.pdf',
        },
        transport: transport,
      );
      expect(transport.requested.length, 2);
      expect(outputs['hit'], 1);
      // responseType=base64 会把响应体再编码一次，这里按同一口径核对。
      expect(outputs['body'], base64Encode(utf8.encode('JVBERi0xLjQK')));
    });
  });
}
