// 0.1.91 S-10 `semester_terms` / S-20 `calendar_terms` 离线验证（协议 1.25.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_91_terms.dart
//
// 只读插件源码 JSON；S-10 用合成的学期 id/课表页 HTML，S-20 用脚本化假传输
// 返回合成校历 JSON（含失败候选、空表、越界周数、日期边界、非数字学年）。
// 0 真实网络、0 真实账号/课表/校历数据、0 设备、0 签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.91';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.90';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '40ad4e90f59429926ce1efc2d802531974e404c6e0ba7ad6a4917935579acedd',
  'flows.json':
      'd5b02a2cf9fe8266700877ed371cae6367f1435dfe5e1992dc2cb1cab398eeae',
  'views.json':
      '8fc5e8089d3399854d10bfcf6451fc7d268a0c2b38a875c1ff6689fb1dc44065',
};

const List<String> _touchedFlows = [
  'syncJwglxtLight',
  'syncJwglxtFull',
  'syncCalendarTerms',
];
const List<String> _legacyS10Steps = [
  'extractTermYear',
  'extractTermIndex',
  'mapTermXqm',
];

const String _desktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

const List<String> _candidateUrls = [
  'https://jwxt.swust.edu.cn/xtgl/index_cxXqlb.html',
  'https://jwxt.swust.edu.cn/xtgl/index_cxXqlb.html?gnmkdm=N2151',
  'https://jwxt.swust.edu.cn/xqlb/xqlb_cxXqlb.html',
  'https://jwxt.swust.edu.cn/jcxx/xqlb_cxXqlb.html',
];

const String _pluginId = 'cn.swust.campus-v2';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _encode(Object? value) => jsonEncode(value);

List<Object?> _flowSteps(Map<String, dynamic> flows, String id) {
  final flow = (flows['flows'] as Map)[id] as Map;
  return (flow['steps'] as List).cast<Object?>();
}

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) {
    calls++;
    throw StateError('unexpected network request: ${request.url}');
  }
}

class _ScriptedTransport implements NetworkTransport {
  _ScriptedTransport(this.handler);

  final TransportResponse Function(TransportRequest request) handler;
  final List<TransportRequest> requests = [];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    return handler(request);
  }
}

TransportResponse _status(int status, {String body = ''}) =>
    TransportResponse(status: status, body: body);

Future<Map<String, Object>> _runSteps(
  List<Object?> steps, {
  required PluginGrant grant,
  Map<String, Object?> vars = const {},
  NetworkTransport? transport,
}) async {
  final flow = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'main': {'id': 'main', 'steps': steps},
    },
  }, 'main');
  final broker = HostBroker(
    transport: transport ?? _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: {_pluginId: grant},
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const {},
    initialVars: vars,
  );
  return result.outputs;
}

void main() {
  final flows = _readJson('$_targetDir/flows.json');
  final views = _readJson('$_targetDir/views.json');
  final baseViews = _readJson('$_baseDir/views.json');
  final baseFlows = _readJson('$_baseDir/flows.json');
  final manifest = _readJson('$_targetDir/manifest.json');
  final baseManifest = _readJson('$_baseDir/manifest.json');

  test('V91/1 manifest 链头、1.25.0 兼容与冻结 .90 未改动', () {
    expect(manifest['version'], '0.1.91');
    expect(manifest['hostRange'], '>=1.25.0 <2.0.0');
    expect(
      SemVerRange.parse(
        manifest['hostRange'] as String,
      ).allows(SemVer.parse(kHostProtocolVersion)),
      isTrue,
    );
    expect(kHostProtocolVersion, '1.25.0');
    expect(manifest['permissions'], baseManifest['permissions']);
    expect(manifest['contributes'], baseManifest['contributes']);
    expect(manifest['entry'], baseManifest['entry']);
    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(20));
    expect(features.last, contains('semester_terms'));
    expect(features.last, contains('calendar_terms'));

    for (final entry in _baseSha256.entries) {
      expect(
        _sha256('$_baseDir/${entry.key}'),
        entry.value,
        reason: '.90/${entry.key} 必须保持冻结',
      );
    }
  });

  test('V91/2 其余 37 个流程与 .90 完全一致，新增流程已登记', () {
    final current = (flows['flows'] as Map).cast<String, dynamic>();
    final base = (baseFlows['flows'] as Map).cast<String, dynamic>();
    expect(current.length, base.length + 1);
    expect(current.containsKey('syncCalendarTerms'), isTrue);
    for (final id in base.keys) {
      if (_touchedFlows.contains(id)) continue;
      expect(_encode(current[id]), _encode(base[id]), reason: id);
    }
    for (final id in _touchedFlows) {
      expect(current.containsKey(id), isTrue, reason: id);
    }
  });

  test('V91/3 S-10 两条同步都改用 semester_terms 且输出名不变', () {
    for (final flowId in ['syncJwglxtLight', 'syncJwglxtFull']) {
      final steps = _flowSteps(flows, flowId);
      final ids = steps.whereType<Map>().map((step) => step['id']).toList();
      for (final legacy in _legacyS10Steps) {
        expect(ids, isNot(contains(legacy)), reason: '$flowId/$legacy');
      }
      final termIndex = ids.indexOf('s10SemesterTerms');
      expect(termIndex, greaterThan(0), reason: flowId);
      expect(ids[termIndex + 1], 'fetchTimetable', reason: flowId);
      expect(ids[termIndex - 1], 's10StudentIdSafe', reason: flowId);

      final termStep = steps[termIndex] as Map;
      expect(termStep['op'], 'semester_terms');
      expect(termStep['semester'], 'activeSemesterId');
      expect(termStep['page'], 'sessionPage');
      expect(termStep['studentId'], 'studentIdSafe');
      expect(termStep['indexCodes'], ['3', '12', '16']);
      expect(termStep['studentIdYearDigits'], 4);
      expect(termStep['minEnrollmentYear'], 2015);
      expect(termStep['historyYears'], 3);
      expect(termStep['saveXnmAs'], 'termYear');
      expect(termStep['saveXqmAs'], 'termXqm');
      expect(termStep['saveSourceAs'], 'termSource');
      expect(termStep['saveTermsAs'], 'termOptions');
      expect(termStep['saveSemesterIdAs'], 'termSemesterId');

      // 接口面保持不变：termOptions 只作内部可枚举项，不经 emit 暴露。
      final emits = steps
          .whereType<Map>()
          .where((step) => step['op'] == 'emit')
          .map((step) => step['input'])
          .toList();
      expect(emits, isNot(contains('termOptions')), reason: flowId);
      expect(emits, contains('semesters'), reason: flowId);
      expect(emits, contains('courses'), reason: flowId);
      expect(emits, contains('sessions'), reason: flowId);
    }
  });

  test('V91/4 S-10 合成样本：学期 id/页面回退/学号枚举', () async {
    final plugin = ExternalPlugin.fromJson(
      manifestSource: File('$_targetDir/manifest.json').readAsStringSync(),
      flowsSource: File('$_targetDir/flows.json').readAsStringSync(),
      viewsSource: File('$_targetDir/views.json').readAsStringSync(),
    );
    final grant = PluginGrant.fromManifestApproved(plugin.manifest);
    final steps = _flowSteps(flows, 'syncJwglxtLight');
    final s10 = <Object?>[
      for (final step in steps.whereType<Map>())
        if (step['id'] == 's10StudentIdSafe' ||
            step['id'] == 's10SemesterTerms')
          step,
    ];
    expect(s10, hasLength(2));
    // 只读样本：把内部变量显式 emit 出来，生产流程本身没有新增 emit。
    final probe = <Object?>[
      ...s10,
      for (final name in const [
        'termYear',
        'termXqm',
        'termSource',
        'termOptions',
        'termSemesterId',
      ])
        {
          'id': 'emit${name[0].toUpperCase()}${name.substring(1)}',
          'op': 'emit',
          'input': name,
          'saveAs': name,
        },
    ];

    final transport = _NoTransport();
    final second = await _runSteps(
      probe,
      grant: grant,
      transport: transport,
      vars: const {
        'activeSemesterId': '2026-2027-2',
        'sessionPage': '<html><body>合成菜单页</body></html>',
      },
    );
    expect(transport.calls, 0, reason: 'semester_terms 不得触网');
    expect(second['termYear'], '2026');
    expect(second['termXqm'], '12');
    expect(second['termSource'], 'semester');
    expect(second['termSemesterId'], '2026-2027-2');
    final options = (second['termOptions'] as List).cast<Map>();
    expect(options, hasLength(8));
    expect(options.first['semesterId'], '2026-2027-1');
    expect(options[1]['semesterId'], '2026-2027-2');

    for (final entry in {'2026-2027-1': '3', '2026-2027-3': '16'}.entries) {
      final out = await _runSteps(
        probe,
        grant: grant,
        vars: {'activeSemesterId': entry.key, 'sessionPage': ''},
      );
      expect(out['termYear'], '2026', reason: entry.key);
      expect(out['termXqm'], entry.value, reason: entry.key);
    }

    final pageHtml =
        '<select id="xnm">'
        '<option value="2024">2024</option>'
        '<option value="2025" selected>2025</option>'
        '</select>'
        '<select id="xqm">'
        '<option value="3">秋</option>'
        '<option value="16" selected>第三</option>'
        '</select>';
    final fallback = await _runSteps(
      probe,
      grant: grant,
      vars: {'activeSemesterId': '', 'sessionPage': pageHtml},
    );
    expect(fallback['termYear'], '2025');
    expect(fallback['termXqm'], '16');
    expect(fallback['termSource'], 'page');

    final withStudentId = await _runSteps(
      probe,
      grant: grant,
      vars: const {
        'activeSemesterId': '2025-2026-1',
        'sessionPage': '',
        'studentId': '2023123456',
      },
    );
    final studentOptions = (withStudentId['termOptions'] as List).cast<Map>();
    expect(studentOptions, hasLength(5));
    expect(
      studentOptions.map((item) => item['semesterId']),
      contains('2023-2024-1'),
    );
  });

  test('V91/5 S-20 声明：四个候选路径/方法/表单/Referer 全在插件清单', () {
    final steps = _flowSteps(flows, 'syncCalendarTerms');
    final ids = steps.whereType<Map>().map((step) => step['id']).toList();
    expect(ids, [
      's20ReadDesktopUa',
      's20CalendarTerms',
      's20MapSemesters',
      's20CountSemesters',
      's20Summary',
      's20Writeback',
      's20EmitSemesters',
      's20EmitSummary',
      's20EmitCount',
    ]);
    final termStep = steps[1] as Map;
    expect(termStep['op'], 'calendar_terms');
    expect(termStep['allowEmpty'], isTrue);
    expect(termStep['saveTermsAs'], 'calendarTerms');
    expect(termStep['saveSourceAs'], 'calendarSource');
    final candidates = (termStep['candidates'] as List).cast<Map>();
    expect(candidates, hasLength(4));
    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      expect(candidate['url'], _candidateUrls[i]);
      expect(candidate['method'], 'POST');
      expect(candidate['form'], {'xnm': '', 'xqm': ''});
      expect(candidate['headers'], {
        'User-Agent': '{{uaDesktop}}',
        'Referer': _candidateUrls[i],
      });
    }

    final hostSources = [
      'lib/plugins/runtime/academic_terms.dart',
      'lib/plugins/runtime/declarative_flow.dart',
      'lib/plugins/runtime/declarative_flow_parse_part.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    expect(hostSources, isNot(contains('jwxt.swust.edu.cn')));
    expect(hostSources, isNot(contains('/xtgl/')));
    expect(hostSources, isNot(contains('/xqlb/')));

    final calendarActions =
        ((views['pages'] as Map)['calendar'] as Map)['actions'] as Map;
    expect(calendarActions['syncCalendarTerms'], 'syncCalendarTerms');
  });

  Future<Map<String, Object>> runCalendar(_ScriptedTransport transport) async {
    final plugin = ExternalPlugin.fromJson(
      manifestSource: File('$_targetDir/manifest.json').readAsStringSync(),
      flowsSource: File('$_targetDir/flows.json').readAsStringSync(),
      viewsSource: File('$_targetDir/views.json').readAsStringSync(),
    );
    return plugin.runFlow(
      'syncCalendarTerms',
      broker: HostBroker(
        transport: transport,
        storage: MemoryPluginStorage(),
        grants: {
          plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
        },
      ),
      prompts: (_) async => const {},
      maxRequests: 8,
    );
  }

  test('V91/6 S-20 失败继续、周数 clamp、日期边界与 semesters 映射', () async {
    final payload = {
      'xqlbList': [
        {
          'xnm': '2026',
          'xqm': '3',
          'xqkssj': '2026年9月7日',
          'xqjssj': '2026-09-21',
        },
        {
          'xnm': '2025',
          'xqm': '12',
          'xqkssj': '2026/2/23',
          'xqjssj': '2026-08-01',
        },
        {
          'xnm': '2027',
          'xqm': '3',
          'xqkssj': '2027-02-22',
          'xqjssj': '2027-09-30',
        },
        {'xnm': '2026', 'xqm': '16', 'xqkssj': '2026-09-07'},
        {'xnm': '2026', 'xqm': '3', 'xqkssj': '2026-13-05'},
        {'xnm': '2026', 'xqkssj': '2026-09-07'},
      ],
    };
    final transport = _ScriptedTransport((request) {
      final path = request.url.path;
      if (path == '/xtgl/index_cxXqlb.html' && request.url.query.isEmpty) {
        return _status(500, body: 'synthetic upstream error');
      }
      if (path == '/xtgl/index_cxXqlb.html') {
        return _status(200, body: '<html>synthetic login page</html>');
      }
      if (path == '/xqlb/xqlb_cxXqlb.html') {
        return _status(200, body: jsonEncode(payload));
      }
      return _status(404, body: 'unexpected ${request.url}');
    });
    final outputs = await runCalendar(transport);

    expect(transport.requests, hasLength(3));
    for (final request in transport.requests) {
      expect(request.method, 'POST');
      expect(request.formBody, {'xnm': '', 'xqm': ''});
      expect(request.headers['Referer'], request.url.toString());
      expect(request.headers['User-Agent'], _desktopUa);
    }
    expect(transport.requests[1].url.query, 'gnmkdm=N2151');

    expect(outputs['writeback'], isTrue);
    expect(outputs['calendarTermCount'], 4);
    expect(outputs['syncSummary'], contains('已写回'));
    final semesters = (outputs['semesters'] as List).cast<Map>();
    expect(semesters, hasLength(4));
    expect(semesters.map((row) => row['id']).toList(), [
      '2026-2027-1',
      '2025-2026-2',
      '2027-2028-1',
      '2026-2027-3',
    ]);
    expect(semesters.map((row) => row['name']).toList(), [
      '2026-2027学年第一学期',
      '2025-2026学年第二学期',
      '2027-2028学年第一学期',
      '2026-2027学年第三学期',
    ]);
    expect(semesters.map((row) => row['startDate']).toList(), [
      '2026-09-07',
      '2026-02-23',
      '2027-02-22',
      '2026-09-07',
    ]);
    // ceil(days/7) 后 clamp 到 16..26；无结束日按 20。
    expect(semesters.map((row) => row['totalWeeks']).toList(), [
      16,
      23,
      26,
      20,
    ]);

    // 写入形态与既有 semesters 契约一致：只含 id/name/startDate/totalWeeks。
    for (final row in semesters) {
      expect(row.keys.toSet(), {'id', 'name', 'startDate', 'totalWeeks'});
      expect(row['id'], matches(RegExp(r'^\d{4}-\d{4}-[123]$')));
    }
  });

  test('V91/7 S-20 全候选失败/空表：writeback=false 且不产出学期', () async {
    final allFail = _ScriptedTransport((request) {
      final index = _candidateUrls.indexOf(request.url.toString());
      switch (index) {
        case 0:
          return _status(500, body: 'synthetic error');
        case 1:
          return _status(200, body: '<html>synthetic html</html>');
        case 2:
          return _status(200, body: jsonEncode({'xqlbList': []}));
        default:
          return _status(
            200,
            body: jsonEncode({
              'xqlbList': [
                {'xnm': '20x6', 'xqm': '3', 'xqkssj': '2026-09-07'},
              ],
            }),
          );
      }
    });
    final failed = await runCalendar(allFail);
    expect(allFail.requests, hasLength(4));
    expect(failed['writeback'], isFalse);
    expect(failed['calendarTermCount'], 0);
    expect(failed['semesters'], isEmpty);
    expect(failed['syncSummary'], contains('未写入'));

    final empty = _ScriptedTransport(
      (request) => _status(200, body: jsonEncode({'items': <Object?>[]})),
    );
    final emptyOut = await runCalendar(empty);
    expect(empty.requests, hasLength(4));
    expect(emptyOut['writeback'], isFalse);
    expect(emptyOut['semesters'], isEmpty);

    final unauthorized = _ScriptedTransport(
      (request) => _status(401, body: '<html>login_slogin</html>'),
    );
    final unauthorizedOut = await runCalendar(unauthorized);
    expect(unauthorizedOut['writeback'], isFalse);
    expect(unauthorizedOut['semesters'], isEmpty);
  });

  testWidgets('V91/8 校历页按钮解析、其余页面与 .90 一致', (tester) async {
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pages.keys.toSet(), basePages.keys.toSet());
    for (final page in pages.keys) {
      if (page == 'calendar') continue;
      expect(_encode(pages[page]), _encode(basePages[page]), reason: page);
    }

    final definition = DeclarativeViews.parse(views).page('calendar')!;
    await tester.pumpWidget(
      MaterialApp(
        home: DeclarativePage(
          definition: definition,
          data: const {
            'termEntries': <Object?>[],
            'calendarMonth': '2026-09',
            'calendarMarks': <Object?>[],
            'upcomingHolidays': <Object?>[],
            'holidays': <Object?>[],
            'calendarAgenda': <Object?>[],
            'activeSemesterId': '',
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('同步校历'), findsOneWidget);
  });

  test('V91/9 SDK PluginPackage 解析与 toExternalPlugin 通过', () async {
    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    final plugin = package.toExternalPlugin();
    expect(plugin.manifest.version, '0.1.91');
    expect(plugin.manifest.hostRange, '>=1.25.0 <2.0.0');
    expect(
      plugin.views.page('calendar')!.actions['syncCalendarTerms'],
      'syncCalendarTerms',
    );
  });
}
