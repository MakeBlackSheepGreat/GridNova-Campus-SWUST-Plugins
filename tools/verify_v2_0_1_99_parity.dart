// 0.1.99 parity 修复验证（宿主 1.33.0 条件执行 + 校历兜底）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_99_parity.dart
//
// 只读插件源码 JSON 与制品节点；flow 用宿主真实解释器 + 合成 transport 跑，
// 渲染走真实 DeclarativeViews/DeclarativePage；0 网络、0 真实账号或成绩、
// 0 设备、0 正式签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';
import 'package:gridnova_campus/ui/theme.dart';
import 'package:provider/provider.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.99';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.98';
const String _snapshotSource = 'lib/plugins/runtime/plugin_data_snapshot.dart';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      'fd85e90457d3c468b929767cacca78532382a1e839dcd65cf6274c730f1cf51b',
  'flows.json':
      '763e376abe0ad07768c7edd5a6ea5e186be61ea265402e03796128dc2536b91e',
  'views.json':
      'ddd357a3b3e6a5762bfff4f1b75ed156f18968a0ac5f6f7569c5ffe48feb83c3',
};

const String _captchaAbsentMessage = '统一身份认证未返回图形验证码，无法执行验证码恢复';
const String _semesterProbeMessage = '当前学期不可用，请先在应用中选择学期';
const int _pdfIconSize = 48;
const int _pdfIconSizeBase = 40;

/// 页面数据 / 会话字段：这些变量由宿主注入或由 session_activate 写入，不是
/// 流程内部产出。除此之外，任何 emit 的 input 都必须在前序 save*As 里出现过
/// ——0.1.98 的 refreshCalendar 尾部 emit holidays 就是漏了这一层校验，最后一步
/// 抛 FLOW_VARIABLE_MISSING 把整轮产出一并丢掉。
/// 宿主侧为兼容 0.1.98 遗留 emit 临时加过的快照别名，不算合法产出方。
const Set<String> _legacySnapshotAliases = {'holidays'};

const Set<String> _hostInjectedInputs = {
  'value',
  'calendarMonth',
  'examSemesterScope',
  'authState',
  'needsReauth',
  'authPhoneMasked',
};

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

List<Map<String, dynamic>> _walkMaps(Object? node) {
  final out = <Map<String, dynamic>>[];
  void walk(Object? value) {
    if (value is Map) {
      out.add(value.cast<String, dynamic>());
      for (final child in value.values) {
        walk(child);
      }
    } else if (value is List) {
      for (final child in value) {
        walk(child);
      }
    }
  }

  walk(node);
  return out;
}

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

Map<String, dynamic> _stepOf(
  Map<String, dynamic> flows,
  String flowName,
  String stepId,
) => _flowStep(flows, flowName, stepId);

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify99',
  'name': '0.1.99 验证合成插件',
  'version': '0.1.0',
  'hostRange': '>=1.0.0 <2.0.0',
  'license': 'MIT',
  'permissions': [
    {
      'capability': 'network.request',
      'origins': ['https://school.example'],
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

class _Transport implements NetworkTransport {
  _Transport([this.responses = const {}]);
  final Map<String, TransportResponse> responses;
  final List<String> requested = <String>[];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requested.add(request.url.toString());
    final hit = responses[request.url.path];
    return hit ?? const TransportResponse(status: 404, body: 'missing');
  }
}

Future<Map<String, Object?>> _runSyntheticFlow(
  Map<String, Object?> flowsDocument,
  String flowId, {
  Map<String, Object?>? initialVars,
  CaptchaHandler? captcha,
}) async {
  final plugin = ExternalPlugin.fromJson(
    manifestSource: jsonEncode(_syntheticManifest()),
    flowsSource: jsonEncode(flowsDocument),
    viewsSource: jsonEncode(_syntheticViews()),
  );
  final broker = HostBroker(
    transport: _Transport(),
    grants: {
      plugin.manifest.id: PluginGrant.allRequestedForFixture(plugin.manifest),
    },
  );
  return plugin.runFlow(
    flowId,
    broker: broker,
    prompts: (_) async => const <String, String>{},
    captcha: captcha,
    initialVars: initialVars,
  );
}

Map<String, Object?> _oneFlowDocument(List<Map<String, Object?>> steps) =>
    <String, Object?>{
      'schemaVersion': 2,
      'flows': {
        'probe': {'id': 'probe', 'steps': steps},
      },
    };

List<Map<String, Object?>> _stepsAsObjects(
  Map<String, dynamic> flows,
  String flowName,
  List<String> ids,
) => [
  for (final id in ids)
    (_flowStep(flows, flowName, id)).cast<String, Object?>(),
];
Future<void> _pumpNodes(
  WidgetTester tester,
  List<Object?> nodes,
  Map<String, Object?> data,
) async {
  activeMd3Theme = Md3Theme.defaultBlue;
  AppTheme.apply(Brightness.light);
  final definition = DeclarativeViews.parse(<String, Object?>{
    'schemaVersion': 2,
    'pages': {
      'probe': {
        'title': 'probe',
        'root': {'type': 'column', 'gap': 8, 'children': nodes},
      },
    },
  }).page('probe')!;
  final appState = AppState();
  addTearDown(appState.dispose);
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: DeclarativePage(definition: definition, data: data),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  final views = _readJson(_targetDir + '/views.json');
  final flows = _readJson(_targetDir + '/flows.json');
  final manifest = _readJson(_targetDir + '/manifest.json');
  final baseViews = _readJson(_baseDir + '/views.json');
  final baseFlows = _readJson(_baseDir + '/flows.json');
  late final ExternalPlugin artifact = ExternalPlugin.fromJson(
    manifestSource: File(_targetDir + '/manifest.json').readAsStringSync(),
    flowsSource: File(_targetDir + '/flows.json').readAsStringSync(),
    viewsSource: File(_targetDir + '/views.json').readAsStringSync(),
  );

  Future<Map<String, Object?>> runArtifact(
    String flowId, {
    Map<String, Object?>? initialVars,
    CaptchaHandler? captcha,
  }) {
    final broker = HostBroker(
      transport: _Transport(),
      grants: {
        artifact.manifest.id: PluginGrant.allRequestedForFixture(
          artifact.manifest,
        ),
      },
    );
    return artifact.runFlow(
      flowId,
      broker: broker,
      prompts: (_) async => const <String, String>{},
      captcha: captcha,
      initialVars: initialVars,
    );
  }

  group('0.1.99 结构与数据', () {
    test('V99/1 继承 0.1.98 冻结基线，页面集合与 flow 数量不变', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.98/' + entry.key,
        );
      }
      final parsed = DeclarativeViews.parse(views);
      final baseParsed = DeclarativeViews.parse(baseViews);
      expect(parsed.pageIds.toSet(), baseParsed.pageIds.toSet());
      final current = (flows['flows'] as Map).keys.toSet();
      final base = (baseFlows['flows'] as Map).keys.toSet();
      expect(current, base, reason: '0.1.99 不新增/不删流程');
    });

    test('V99/2 manifest 提到 0.1.99、下限 1.33.0，权限与贡献不变', () {
      final baseManifest = _readJson(_baseDir + '/manifest.json');
      expect(manifest['version'], '0.1.99');
      expect(baseManifest['version'], '0.1.98');
      expect(manifest['hostRange'], '>=1.33.0 <2.0.0');
      expect(baseManifest['hostRange'], '>=1.32.0 <2.0.0');
      expect(
        jsonEncode(manifest['permissions']),
        jsonEncode(baseManifest['permissions']),
      );
      expect(
        jsonEncode(manifest['contributes']),
        jsonEncode(baseManifest['contributes']),
        reason: '档案贡献保持 0.1.98 原样',
      );
      final features = (manifest['features'] as List).cast<String>();
      expect(features, hasLength(20));
      expect(features.any((item) => item.contains('1.33.0')), isTrue);
      expect(features.every((item) => item.length <= 80), isTrue);
      final description = manifest['description'] as String;
      expect(description.length <= 200, isTrue);
      expect(description.startsWith('0.1.99：继承 0.1.98'), isTrue);
    });

    test('V99/3 全量 flows 都能被宿主解析器接受（含新增与改写的步骤）', () {
      final document = (flows as Map).cast<String, Object?>();
      final names = (flows['flows'] as Map).keys.cast<String>().toList();
      expect(names, hasLength(45));
      for (final name in names) {
        final parsed = DeclarativeFlow.fromDocument(document, name);
        expect(parsed.id, name, reason: name);
      }
    });

    test('V99/4 refreshCalendar 不再引用 holidays，全库 emit 输入均可追溯', () {
      final steps = _flowSteps(flows, 'refreshCalendar');
      var legacy = 0;
      void scan(Object? node) {
        if (node is Map) {
          for (final entry in node.entries) {
            if (entry.key == 'id') continue;
            scan(entry.value);
          }
        } else if (node is List) {
          for (final item in node) {
            scan(item);
          }
        } else if (node is String) {
          if (node == 'holidays' || node.contains('{{holidays}}')) legacy++;
        }
      }

      for (final step in steps) {
        scan(step);
      }
      expect(legacy, 0, reason: '0.1.99 不再引用遗留变量 holidays');
      final baseSteps = _flowSteps(baseFlows, 'refreshCalendar');
      expect(
        baseSteps.any(
          (step) => step['op'] == 'emit' && step['input'] == 'holidays',
        ),
        isTrue,
        reason: '0.1.98 尾部确有 holidays emit',
      );

      // 宿主为 0.1.98 的遗留 emit 临时加过 holidays 兼容别名，这里显式剔除，
      // 保证这条门槛在别名删掉前后都成立。
      final snapshotKeys =
          RegExp(r"'([a-zA-Z][a-zA-Z0-9]*)':")
              .allMatches(File(_snapshotSource).readAsStringSync())
              .map((match) => match.group(1)!)
              .toSet()
            ..removeAll(_legacySnapshotAliases);
      final unresolved = <String>[];
      for (final name in (flows['flows'] as Map).keys.cast<String>()) {
        final flowSteps = _flowSteps(flows, name);
        final produced = <String>{};
        for (final step in flowSteps) {
          if (step['op'] == 'emit') continue;
          for (final entry in step.entries) {
            if (entry.key.startsWith('save') && entry.value is String) {
              produced.add(entry.value as String);
            }
          }
        }
        for (final step in flowSteps) {
          if (step['op'] != 'emit') continue;
          final input = step['input'];
          if (input is! String) continue;
          if (produced.contains(input) ||
              snapshotKeys.contains(input) ||
              _hostInjectedInputs.contains(input)) {
            continue;
          }
          unresolved.add(name + '.' + (step['id'] as String) + '->' + input);
        }
      }
      expect(unresolved, isEmpty, reason: 'emit 输入必须有产出方或宿主注入');
    });

    test('V99/5 校历兜底：内置 3 学期 + 9 假期 + 推算级学期接在快照之后', () {
      final steps = _flowSteps(flows, 'refreshCalendar');
      final ids = steps.map((step) => step['id']).toList();
      expect(ids.contains('s21BuiltinTerms'), isTrue);
      final builtinTerms = _stepOf(flows, 'refreshCalendar', 's21BuiltinTerms');
      final terms = (builtinTerms['value'] as List).cast<Map>();
      expect(terms, hasLength(3));
      expect(terms.map((row) => row['id']).toList(), [
        '2026-2027-1',
        '2026-2027-2',
        '2027-2028-1',
      ]);
      for (final row in terms) {
        expect(row['totalWeeks'], 20);
        expect(row['startDate'], isA<String>());
      }
      final builtinHolidays = _stepOf(
        flows,
        'refreshCalendar',
        's21BuiltinHolidays',
      );
      final holidays = (builtinHolidays['value'] as List).cast<Map>();
      expect(holidays, hasLength(9));
      expect(holidays.first['start'], '2026-09-15');
      expect(holidays[1]['start'], '2026-10-01');

      // 快照在前：append_list 先吃 schoolCalendar，再吃内置表与推算级学期。
      final merged = _stepOf(flows, 'refreshCalendar', 's21TermsBuiltin');
      expect(merged['op'], 'append_list');
      expect((merged['inputs'] as List).cast<String>(), [
        'schoolCalendar',
        's21BuiltinTerms',
        's21GuessTerm',
      ]);
      expect(merged['uniqueBy'], 'id');
      final mergedHolidays = _stepOf(flows, 'refreshCalendar', 's21Holidays');
      expect((mergedHolidays['inputs'] as List).cast<String>(), [
        'schoolHolidays',
        's21BuiltinHolidays',
      ]);
      expect(mergedHolidays['uniqueBy'], 'start');

      final overview = _stepOf(flows, 'refreshCalendar', 'so');
      expect(overview['op'], 'semester_overview');
      expect(overview['semesters'], 'semesters');
      expect(overview['builtin'], 's21TermsBuiltin');
      final holidayOverview = _stepOf(flows, 'refreshCalendar', 'ho');
      expect(holidayOverview['op'], 'holiday_overview');
      expect(holidayOverview['holidays'], 's21Holidays');

      // 推算级：8 月切分、秋 9/1、春 2/23、20 周。
      final guessDate = _stepOf(flows, 'refreshCalendar', 's21GuessDate');
      expect(guessDate['op'], 'date_math');
      expect(guessDate['offsetDays'], 0);
      final guessMonth = _stepOf(flows, 'refreshCalendar', 's21GuessMonth');
      expect(guessMonth['format'], 'regex');
      expect(guessMonth['pattern'], r'^\d{4}-(\d{2})');
      final flavors = _stepOf(flows, 'refreshCalendar', 's21GuessFlavor');
      final table = (flavors['values'] as Map).cast<String, Object?>();
      expect(table, hasLength(12));
      for (var month = 1; month <= 12; month++) {
        final key = month.toString().padLeft(2, '0');
        expect(table[key], month >= 8 ? 'autumn' : 'spring', reason: key);
      }
      final rows =
          (_stepOf(flows, 'refreshCalendar', 's21GuessRows')['value'] as List)
              .cast<Map>();
      expect(rows, hasLength(2));
      final spring = rows.firstWhere((row) => row['flavor'] == 'spring');
      final autumn = rows.firstWhere((row) => row['flavor'] == 'autumn');
      expect(spring['startDate'], '{{s21GuessYear}}-02-23');
      expect(spring['id'], '{{s21GuessPrevYear}}-{{s21GuessYear}}-2');
      expect(autumn['startDate'], '{{s21GuessYear}}-09-01');
      expect(autumn['id'], '{{s21GuessYear}}-{{s21GuessNextYear}}-1');
      final guessTerm = _stepOf(flows, 'refreshCalendar', 's21GuessTerm');
      expect(guessTerm['op'], 'map_records');
      expect((guessTerm['fields'] as Map)['totalWeeks'], {
        'value': '20',
        'type': 'int',
      });

      // pickMonth 是独立动作，换月也要有假期兜底。
      final monthIds = _flowSteps(flows, 'pickMonth').map((s) => s['id']);
      expect(monthIds.contains('s21Holidays'), isTrue);
      expect(_flowStep(flows, 'pickMonth', 'ho')['holidays'], 's21Holidays');

      // 0.1.98 基线没有兜底（这是设备上「学期日期为空」的成因）。
      final baseIds = _flowSteps(
        baseFlows,
        'refreshCalendar',
      ).map((s) => s['id']);
      expect(baseIds.contains('s21BuiltinTerms'), isFalse);
      expect(
        _flowStep(baseFlows, 'refreshCalendar', 'so')['builtin'],
        'schoolCalendar',
      );
    });

    test('V99/6 S-30/S-21：学期门槛改条件执行 + 8 月切分推算补登记', () {
      final steps = _flowSteps(flows, 'syncMatrixFull');
      final ids = steps.map((step) => step['id']).toList();
      final probe = _stepOf(flows, 'syncMatrixFull', 'requireSemester');
      expect(probe['op'], 'assert');
      expect(probe['onFail'], 'continue');
      expect(probe['saveOkAs'], 's21HasSemester');
      expect(probe['message'], _semesterProbeMessage);
      expect(probe.containsKey('errorKind'), isFalse);

      final pick = _stepOf(flows, 'syncMatrixFull', 's21PickMode');
      expect(pick['values'], {'true': 'real', 'false': 'guess'});
      expect(pick['default'], 'guess');
      final rows =
          (_stepOf(flows, 'syncMatrixFull', 's21ResolvedRows')['value'] as List)
              .cast<Map>();
      expect(rows, hasLength(2));
      expect(rows[0]['mode'], 'real');
      expect(rows[0]['id'], '{{activeSemesterId}}');
      expect(rows[1]['mode'], 'guess');
      expect(rows[1]['id'], '{{s21SemesterTermId}}');
      expect(rows[1]['startDate'], '{{s21SemesterTermStart}}');
      expect(rows[1]['totalWeeks'], '20');
      expect(
        _stepOf(flows, 'syncMatrixFull', 's21ResolvedPick')['equalsVar'],
        's21PickMode',
      );

      final semesters = _stepOf(flows, 'syncMatrixFull', 'setSemesters');
      expect(
        ((semesters['value'] as List).first as Map)['id'],
        '{{s21ResolvedId}}',
      );
      for (final stepId in ['mapMatrixGrades', 'mapMatrixExams']) {
        final fields =
            (_stepOf(flows, 'syncMatrixFull', stepId)['fields'] as Map);
        expect(
          (fields['semesterId'] as Map)['value'],
          '{{s21ResolvedId}}',
          reason: stepId,
        );
      }
      expect(
        ids.indexOf('requireSemester') < ids.indexOf('s21SemesterFlavor'),
        isTrue,
      );
      expect(
        ids.indexOf('s21SemesterFlavor') < ids.indexOf('s21ResolvedId'),
        isTrue,
      );
      expect(
        ids.indexOf('s21ResolvedId') < ids.indexOf('setSemesters'),
        isTrue,
      );

      final baseProbe = _flowStep(
        baseFlows,
        'syncMatrixFull',
        'requireSemester',
      );
      expect(baseProbe.containsKey('onFail'), isFalse);
    });

    test('V99/7 S-18：模块号 × 学期候选链（探测 -> 条件执行）', () {
      final steps = _flowSteps(flows, 'syncJwglxtExams');
      final ids = steps.map((step) => step['id']).toList();
      final fetch = _stepOf(flows, 'syncJwglxtExams', 'fetchExams');
      expect(fetch['url'], contains('{{s18Module}}'));
      expect(fetch['url'], isNot(contains('N358105')));
      expect((fetch['headers'] as Map)['Referer'], contains('{{s18Module}}'));

      final module = _stepOf(flows, 'syncJwglxtExams', 's18Module');
      expect(module['op'], 'map_value');
      expect(module['input'], 's18PrimaryModuleOk');
      expect(module['values'], {'true': 'N358105'});
      expect(module['default'], 'N105515');
      final probe = _stepOf(flows, 'syncJwglxtExams', 's18ModProbe');
      expect(probe['onFail'], 'continue');
      expect(probe['saveOkAs'], 's18PrimaryModuleOk');
      expect(probe['contains'], 'kscx_cxXsksxxIndex');

      final altXqm = _stepOf(flows, 'syncJwglxtExams', 's18AltXqm');
      expect(altXqm['values'], {'3': '12', '12': '3', '16': '3'});
      expect(altXqm['default'], '12');
      final altRequest = _stepOf(flows, 'syncJwglxtExams', 's18ExamPageAlt');
      expect(altRequest['op'], 'request');
      expect(altRequest['url'], contains('{{s18Module}}'));
      expect((altRequest['form'] as Map)['xqm'], '{{s18AltXqm}}');
      expect((altRequest['form'] as Map)['xnm'], '{{termYear}}');

      final curFields =
          (_stepOf(flows, 'syncJwglxtExams', 'mapExamsRaw')['fields'] as Map);
      expect((curFields['s18Rank'] as Map)['value'], '1');
      final altFields =
          (_stepOf(flows, 'syncJwglxtExams', 's18ExamsAlt')['fields'] as Map);
      expect((altFields['s18Rank'] as Map)['value'], '2');
      for (final name in ['location', 'seatNo', 'examType']) {
        expect(altFields[name], curFields[name], reason: name);
      }

      final rank = _stepOf(flows, 'syncJwglxtExams', 's18Rank');
      expect(rank['op'], 'map_value');
      expect(rank['input'], 's18RankSig');
      expect(rank['values'], {
        'true|false': '1',
        'true|true': '1',
        'false|true': '2',
      });
      expect(rank['default'], '');
      final merged = _stepOf(flows, 'syncJwglxtExams', 's18ExamRows');
      expect(merged['op'], 'append_list');
      expect((merged['inputs'] as List).cast<String>(), [
        'examsRaw',
        's18ExamsAlt',
      ]);
      final pick = _stepOf(flows, 'syncJwglxtExams', 's18PickRank');
      expect(pick['op'], 'filter_list');
      expect(pick['input'], 'exams1');
      expect(pick['field'], 's18Rank');
      expect(pick['equalsVar'], 's18Rank');
      expect(pick['saveAs'], 'exams2');

      expect(
        _stepOf(flows, 'syncJwglxtExams', 'filterExamCourse')['input'],
        's18ExamRows',
      );
      expect(
        _stepOf(flows, 'syncJwglxtExams', 'filterExamSemester')['input'],
        'exams2',
      );
      final require = _stepOf(flows, 'syncJwglxtExams', 'e95RequireExams');
      expect(require['message'], contains('N358105'));
      expect(require['message'], contains('N105515'));
      expect(ids.indexOf('s18Module') < ids.indexOf('fetchExams'), isTrue);
      expect(
        ids.indexOf('mapExamsRaw') < ids.indexOf('s18ExamPageAlt'),
        isTrue,
      );
      expect(
        ids.indexOf('s18ExamRows') < ids.indexOf('filterExamCourse'),
        isTrue,
      );

      final baseFetch = _flowStep(baseFlows, 'syncJwglxtExams', 'fetchExams');
      expect(baseFetch['url'], contains('gnmkdm=N358105'));
      expect(
        _flowSteps(
          baseFlows,
          'syncJwglxtExams',
        ).any((step) => step['id'] == 's18AltXqm'),
        isFalse,
      );
    });

    test('V99/8 A-13：验证码改成「探测 -> captcha.whenVar」条件弹码', () {
      final steps = _flowSteps(flows, 'recoverSessionCaptcha');
      final ids = steps.map((step) => step['id']).toList();
      final probe = _stepOf(
        flows,
        'recoverSessionCaptcha',
        'r70AssertCaptchaPresent',
      );
      expect(probe['op'], 'assert');
      expect(probe['onFail'], 'continue');
      expect(probe['saveOkAs'], 'captchaOffered');
      final prompt = _stepOf(
        flows,
        'recoverSessionCaptcha',
        'r70PromptCaptcha',
      );
      expect(prompt['op'], 'captcha');
      expect(prompt['whenVar'], 'captchaOffered');
      expect(prompt['saveAs'], 'captchaAnswer');
      final path = _stepOf(
        flows,
        'recoverSessionCaptcha',
        'r70ExtractCaptchaPath',
      );
      expect(path['optional'], isTrue);
      expect(path['default'], '');
      final require = _stepOf(
        flows,
        'recoverSessionCaptcha',
        'r70RequireCaptchaAnswer',
      );
      expect(require['op'], 'assert');
      expect(require['input'], 'captchaAnswer');
      expect(require['empty'], isFalse);
      expect(require['message'], _captchaAbsentMessage);
      expect(
        ids.indexOf('r70PromptCaptcha') <
            ids.indexOf('r70RequireCaptchaAnswer'),
        isTrue,
      );
      expect(
        ids.indexOf('r70RequireCaptchaAnswer') < ids.indexOf('r70SubmitLogin'),
        isTrue,
      );
      final basePrompt = _flowStep(
        baseFlows,
        'recoverSessionCaptcha',
        'r70PromptCaptcha',
      );
      expect(basePrompt.containsKey('whenVar'), isFalse);
    });

    test('V99/9 views：触发器图标 / 实心完成勾 / 48px PDF 图标', () {
      final allDialogs = <Map<String, dynamic>>[];
      for (final pageId in (views['pages'] as Map).keys) {
        allDialogs.addAll(
          _walkMaps(
            _page(views, pageId as String),
          ).where((node) => node['type'] == 'dialog'),
        );
      }
      expect(allDialogs, hasLength(5));
      final triggers = <String, String>{};
      for (final dialog in allDialogs) {
        if (dialog['triggerIcon'] != null) {
          triggers[dialog['action'] as String] =
              dialog['triggerIcon'] as String;
          expect(
            dialog.containsKey('icon'),
            isFalse,
            reason: '图标已在触发器上，标题区不再声明',
          );
        }
      }
      expect(triggers, {'addReview': 'addTask', 'trialGpa': 'calculate'});
      for (final pageId in (baseViews['pages'] as Map).keys) {
        for (final node in _walkMaps(_page(baseViews, pageId as String))) {
          expect(
            node.containsKey('triggerIcon'),
            isFalse,
            reason: pageId as String,
          );
        }
      }

      final icons = <Map<String, dynamic>>[];
      for (final pageId in (views['pages'] as Map).keys) {
        icons.addAll(
          _walkMaps(
            _page(views, pageId as String),
          ).where((node) => node['type'] == 'icon'),
        );
      }
      final done = icons.where((node) => node['name'] == 'checkCircleFilled');
      expect(done, hasLength(1));
      expect(done.single['size'], 16);
      expect(
        icons.any((node) => node['name'] == 'checkCircle'),
        isFalse,
        reason: '完成态不再用描边版',
      );
      final pdf = icons.where((node) => node['name'] == 'pictureAsPdf');
      expect(pdf, hasLength(1));
      expect(pdf.single['size'], _pdfIconSize);

      final baseIcons = <Map<String, dynamic>>[];
      for (final pageId in (baseViews['pages'] as Map).keys) {
        baseIcons.addAll(
          _walkMaps(
            _page(baseViews, pageId as String),
          ).where((node) => node['type'] == 'icon'),
        );
      }
      expect(
        baseIcons.firstWhere((node) => node['name'] == 'pictureAsPdf')['size'],
        _pdfIconSizeBase,
      );
      expect(baseIcons.any((node) => node['name'] == 'checkCircle'), isTrue);
    });

    test('V99/10 不产出签名与打包产物', () {
      expect(File(_targetDir + '/plugin.sig.json').existsSync(), isFalse);
      expect(File(_targetDir + '/plugin.gnplugin').existsSync(), isFalse);
    });
  });

  group('0.1.99 宿主联动（真解释器 + 真渲染）', () {
    test('V99/11 快照全空时 refreshCalendar 仍产出 termEntries / 假期角标', () async {
      final out = await runArtifact(
        'refreshCalendar',
        initialVars: const {
          'semesters': <Object?>[],
          'schoolCalendar': <Object?>[],
          'schoolHolidays': <Object?>[],
          'activeSemesterId': '',
          'calendarMonth': '2026-10',
          'calendarEvents': <Object?>[],
        },
      );
      final terms = (out['termEntries'] as List).cast<Map>();
      expect(terms.length, greaterThanOrEqualTo(3));
      // termEntries 的每行只保留渲染字段（name/subtitle/tagText/startMonth/
      // borderTone），学期 id 由 semester_overview 折进 name 与 startMonth。
      expect(
        terms.map((row) => row['name']).toList(),
        containsAll(['2026-2027学年第一学期', '2026-2027学年第二学期', '2027-2028学年第一学期']),
      );
      expect(
        terms.map((row) => row['startMonth']).toList(),
        containsAll(['2026-08', '2027-02', '2027-08']),
      );
      for (final term in terms) {
        expect((term['subtitle'] as String).contains('开学'), isTrue);
        expect(term['borderTone'], 'neutral');
      }
      final marks = (out['calendarMarks'] as List).cast<Map>();
      expect(marks, hasLength(7), reason: '2026-10 国庆 10/1–10/7');
      expect(marks.first['label'], '休');
      expect(marks.first['date'], '2026-10-01');
      expect(out['calendarMonth'], '2026-10');
      expect((out['upcomingHolidays'] as List), isNotEmpty);
      expect(out['hasUpcomingHolidays'], isTrue);
    });

    test('V99/12 快照非空时快照优先于内置表', () async {
      final out = await runArtifact(
        'refreshCalendar',
        initialVars: const {
          'semesters': <Object?>[],
          'schoolCalendar': [
            {
              'id': '2026-2027-1',
              'name': '快照学期',
              'startDate': '2026-08-31',
              'endDate': '2027-01-17',
              'totalWeeks': 20,
              'startMonth': '2026-08',
            },
            {
              'id': '2099-2099-1',
              'name': '2099 测试学期',
              'startDate': '2099-02-01',
              'totalWeeks': 20,
              'startMonth': '2099-02',
            },
          ],
          'schoolHolidays': <Object?>[],
          'activeSemesterId': '2026-2027-1',
          'calendarMonth': '2026-10',
          'calendarEvents': <Object?>[],
        },
      );
      final terms = (out['termEntries'] as List).cast<Map>();
      final current = terms.firstWhere((row) => row['startMonth'] == '2026-08');
      expect(current['name'], '快照学期', reason: '快照行压过内置常量');
      expect(current['tagText'], '当前');
      expect(current['borderTone'], 'accent');
      final extra = terms.firstWhere((row) => row['name'] == '2099 测试学期');
      expect(extra['startMonth'], '2099-02');
      expect(terms.length, greaterThanOrEqualTo(4));
    });

    test('V99/13 候选链选中首个有数据的候选，另一学期兜底可用', () async {
      final chainIds = ['s18RankSig', 's18Rank', 's18ExamRows'];
      List<Map<String, Object?>> build(bool curOk, bool altOk) => [
        {
          'id': 'seedCur',
          'op': 'set',
          'value': [
            {'id': 'cur-1', 's18Rank': '1'},
          ],
          'saveAs': 'examsRaw',
        },
        {
          'id': 'seedAlt',
          'op': 'set',
          'value': [
            {'id': 'alt-1', 's18Rank': '2'},
          ],
          'saveAs': 's18ExamsAlt',
        },
        {'id': 'seedCurOk', 'op': 'set', 'value': curOk, 'saveAs': 's18CurOk'},
        {'id': 'seedAltOk', 'op': 'set', 'value': altOk, 'saveAs': 's18AltOk'},
        ..._stepsAsObjects(flows, 'syncJwglxtExams', chainIds),
        {
          'id': 'pick',
          'op': 'filter_list',
          'input': 's18ExamRows',
          'field': 's18Rank',
          'equalsVar': 's18Rank',
          'saveAs': 'picked',
        },
        {
          'id': 'emitPicked',
          'op': 'emit',
          'input': 'picked',
          'saveAs': 'picked',
        },
        {'id': 'emitRank', 'op': 'emit', 'input': 's18Rank', 'saveAs': 'rank'},
      ];

      final both = await _runSyntheticFlow(
        _oneFlowDocument(build(true, true)),
        'probe',
      );
      expect((both['picked'] as List).map((row) => (row as Map)['id']), [
        'cur-1',
      ]);
      expect(both['rank'], '1');

      final fallback = await _runSyntheticFlow(
        _oneFlowDocument(build(false, true)),
        'probe',
      );
      expect((fallback['picked'] as List).map((row) => (row as Map)['id']), [
        'alt-1',
      ]);
      expect(fallback['rank'], '2');

      final none = await _runSyntheticFlow(
        _oneFlowDocument(build(false, false)),
        'probe',
      );
      expect(none['picked'], isEmpty);
      expect(none['rank'], '');
    });

    test('V99/14 captcha.whenVar：无验证码页不弹码、有验证码页才弹', () async {
      List<Map<String, Object?>> build() => [
        {
          'id': 'page',
          'op': 'request',
          'method': 'GET',
          'url': 'https://school.example/login',
          'responseType': 'html',
          'saveAs': 'casLoginPage',
        },
        {
          'id': 'img',
          'op': 'set',
          'value': 'iVBORw0KGgo=',
          'saveAs': 'captchaImage',
        },
        ..._stepsAsObjects(flows, 'recoverSessionCaptcha', [
          'r70AssertCaptchaPresent',
          'r70PromptCaptcha',
          'r70RequireCaptchaAnswer',
        ]),
        {
          'id': 'echo',
          'op': 'emit',
          'input': 'captchaAnswer',
          'saveAs': 'captchaAnswer',
        },
      ];

      final plain = ExternalPlugin.fromJson(
        manifestSource: jsonEncode(_syntheticManifest()),
        flowsSource: jsonEncode(_oneFlowDocument(build())),
        viewsSource: jsonEncode(_syntheticViews()),
      );
      var asked = 0;
      final plainBroker = HostBroker(
        transport: _Transport({
          '/login': const TransportResponse(
            status: 200,
            body: '<html>普通登录页，没有图形验证码</html>',
          ),
        }),
        grants: {
          plain.manifest.id: PluginGrant.allRequestedForFixture(plain.manifest),
        },
      );
      Object? failure;
      try {
        await plain.runFlow(
          'probe',
          broker: plainBroker,
          prompts: (_) async => const <String, String>{},
          captcha: (_) async {
            asked++;
            return 'AB12';
          },
        );
      } catch (error) {
        failure = error;
      }
      expect(asked, 0, reason: 'whenVar 为假时整步跳过，不弹码');
      expect(failure, isA<PluginFailure>());
      expect((failure! as PluginFailure).message, _captchaAbsentMessage);

      final withCaptcha = ExternalPlugin.fromJson(
        manifestSource: jsonEncode(_syntheticManifest()),
        flowsSource: jsonEncode(_oneFlowDocument(build())),
        viewsSource: jsonEncode(_syntheticViews()),
      );
      var askedAgain = 0;
      final captchaBroker = HostBroker(
        transport: _Transport({
          '/login': const TransportResponse(
            status: 200,
            body: '<html><img src="/authserver/captcha.jpg"></html>',
          ),
        }),
        grants: {
          withCaptcha.manifest.id: PluginGrant.allRequestedForFixture(
            withCaptcha.manifest,
          ),
        },
      );
      final out = await withCaptcha.runFlow(
        'probe',
        broker: captchaBroker,
        prompts: (_) async => const <String, String>{},
        captcha: (_) async {
          askedAgain++;
          return 'AB12';
        },
      );
      expect(askedAgain, 1);
      expect(out['captchaAnswer'], 'AB12');
    });

    testWidgets('V99/15 对话框触发器渲染 OutlinedButton + 图标', (tester) async {
      final dialog = _walkMaps(_page(views, 'academics')).firstWhere(
        (node) => node['type'] == 'dialog' && node['action'] == 'addReview',
      );
      await _pumpNodes(tester, [dialog], const {'hasReviewTasks': false});
      expect(find.text('安排复习'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(OutlinedButton),
          matching: find.byType(Icon),
        ),
        findsOneWidget,
      );
    });

    testWidgets('V99/16 完成态渲染实心勾 Icons.check_circle', (tester) async {
      final icon = _walkMaps(_page(views, 'academics')).firstWhere(
        (node) => node['type'] == 'icon' && node['name'] == 'checkCircleFilled',
      );
      await _pumpNodes(tester, [icon], const {});
      final widgets = tester.widgetList<Icon>(find.byType(Icon)).toList();
      expect(widgets, hasLength(1));
      expect(widgets.single.icon, Icons.check_circle);
    });
  });
}
