// 0.1.106 parity 验证（S-06 最后一项：校历真值必须最后写）。
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: prefer_interpolation_to_compose_strings
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_106_parity.dart
//
// 只读插件制品 JSON 与宿主实现源码；行为类断言一律用宿主真实解释器 +
// 合成传输/合成响应跑，0 网络、0 真实账号或成绩、0 设备、0 正式签名。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/data/repository.dart';
import 'package:gridnova_campus/data/vault.dart';
import 'package:gridnova_campus/fetch/adapter.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.106';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.105';

/// 0.1.105 冻结基线哈希。
const Map<String, String> _baseSha256 = {
  'manifest.json':
      'c3c7e2efae719e146ca09356844149f1671e5c3c8202f283ec4ecd7ea28fde30',
  'flows.json':
      '809b506ed60724fd821696b5be6967586f4bf62351e74894fdeda6d692014510',
  'views.json':
      'b2eaeafbe251358f6d2f3f3912b7e64f1c9b8f12b70c65e10332470e86944f99',
};

/// S-06：全量同步组里的两条争议项。
const String _calendarAction = 'syncCalendarTerms';
const String _timetableAction = 'syncJwglxtTimetable';
const List<String> _pages = ['auth', 'credit'];

/// 逐学期抓取侧：hasData 闸门（只给确有数据的学期登记学期行）。
const String _repeatId = 's06FetchTerms';
const String _gateSource = 's06DataTermsAcc';
const String _gateStep = 's06SemestersWithData';

/// 合成场景的真值 / 推算值。
const String _termAutumn = '2025-2026-1';
const String _termSpring = '2025-2026-2';
const String _truthAutumn = '2025-09-07';
const String _truthSpring = '2026-02-25';
const String _derivedAutumn = '2025-09-01';
const String _derivedSpring = '2026-02-23';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _hostSource(String path) => File(path).readAsStringSync();

Map<String, dynamic> _page(Map<String, dynamic> views, String id) =>
    ((views['pages'] as Map)[id] as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _group(Map<String, dynamic> views, String id) =>
    (((_page(views, id) as Map)['sourceSync'] as Map)['fullSync'] as List)
        .cast<Map>()
        .map((entry) => entry.cast<String, dynamic>())
        .toList();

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

String _iso(DateTime value) =>
    value.year.toString().padLeft(4, '0') +
    '-' +
    value.month.toString().padLeft(2, '0') +
    '-' +
    value.day.toString().padLeft(2, '0');

class _Transport implements NetworkTransport {
  _Transport(this.respond);
  final TransportResponse Function(TransportRequest request) respond;

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      respond(request);
}

Map<String, Object?> _syntheticManifest() => <String, Object?>{
  'schemaVersion': 1,
  'id': 'org.example.verify106',
  'name': '0.1.106 验证合成插件',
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

/// 校历夹具：两个学期，开学日与逐学期抓课表的推算值都不同（真值 09-07 / 02-25）。
Map<String, Object?> _calendarPayload() => <String, Object?>{
  'xqlbList': [
    {'xnm': '2025', 'xqm': '3', 'xqkssj': '2025-09-07', 'xqjssj': '2026-01-25'},
    {
      'xnm': '2025',
      'xqm': '12',
      'xqkssj': '2026-02-25',
      'xqjssj': '2026-07-15',
    },
  ],
};

/// 逐学期抓取：每个学期返回一门课；[skipXqm] 指定的学期返回空 kbList。
TransportResponse _timetableResponse(
  TransportRequest request, {
  String? skipXqm,
}) {
  if (request.url.path.contains('xskbcx_cxXsKb')) {
    if (request.method == 'POST') {
      final xnm = request.formBody?['xnm'] ?? '';
      final xqm = request.formBody?['xqm'] ?? '';
      if (xqm == skipXqm) {
        return const TransportResponse(
          status: 200,
          body: '{"kbList":[]}',
          headers: {'content-type': 'application/json'},
        );
      }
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
    // 页面通道：JSON 课表有数据时 S-13 的网格结果不参与合并。
    return const TransportResponse(status: 200, body: '<html></html>');
  }
  return const TransportResponse(status: 200, body: '<html></html>');
}

/// 逐学期抓取切片的初始变量（主流程前段的 default_var 结果由夹具直接给出）。
Map<String, Object?> _timetableVars(List<Map<String, Object?>> terms) =>
    <String, Object?>{
      'uaDesktop': 'verify-ua',
      'activeSemesterId': _termSpring,
      'activeSemesterName': '2025-2026学年第二学期',
      'activeSemesterStartDate': _derivedSpring,
      'activeSemesterTotalWeeks': 20,
      'semesterNameSafe': '2025-2026学年第二学期',
      'semesterStartDateSafe': _derivedSpring,
      'semesterTotalWeeksSafe': 20,
      'termOptions': terms,
    };

List<Map<String, Object?>> _twoTerms() => <Map<String, Object?>>[
  {'xnm': '2025', 'xqm': '3', 'index': 1, 'semesterId': _termAutumn},
  {'xnm': '2025', 'xqm': '12', 'index': 2, 'semesterId': _termSpring},
];

/// 按 [viewsDoc] 里 `fullSync` 的声明顺序逐项走宿主真实合并入口。
///
/// 只注入校历与课表两路输出，其余项（考试/培养方案/学籍/成绩/实验教务/matrix）
/// 在这条切片里不产出 bundle，因此不参与合并——争议只发生在这两项之间。
Map<String, String> _replayGroup({
  required Map<String, dynamic> viewsDoc,
  required String pageId,
  required FetchBundle timetable,
  required FetchBundle calendar,
  required bool seeded,
}) {
  final VaultDocument start = VaultDocument();
  if (seeded) {
    // 「上一轮已同步」：学期行先落在推算值上。
    Repository(start).merge(timetable, sourceId: 'jwglxt');
  }
  final doc = VaultDocument.fromJson(
    (jsonDecode(jsonEncode(start.toJson())) as Map).cast<String, dynamic>(),
  );
  final repo = Repository(doc);
  for (final entry in _group(viewsDoc, pageId)) {
    final action = entry['action'];
    if (action == _calendarAction) {
      repo.merge(calendar, sourceId: 'jwglxt');
    } else if (action == _timetableAction) {
      repo.merge(timetable, sourceId: 'jwglxt');
    }
  }
  return {
    for (final semester in repo.document.semesters)
      semester.id: _iso(semester.startDate),
  };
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

  group('0.1.106 结构与基线', () {
    test('V106/1 继承 0.1.105 冻结基线：flows 零改动，仅 auth/credit 两页的组顺序变化', () {
      for (final entry in _baseSha256.entries) {
        expect(
          _sha256(_baseDir + '/' + entry.key),
          entry.value,
          reason: '0.1.105/' + entry.key,
        );
      }
      expect(
        parsed.pageIds.toSet(),
        DeclarativeViews.parse(baseViews).pageIds.toSet(),
      );
      expect(_flowIds(flows), _flowIds(baseFlows));
      // 本轮只搬动 views 里的组顺序：flows.json 与 0.1.105 逐字节相同。
      expect(_sha256(_targetDir + '/flows.json'), _baseSha256['flows.json']);
      expect(
        File(_targetDir + '/flows.json').readAsBytesSync(),
        File(_baseDir + '/flows.json').readAsBytesSync(),
      );
      // 只动 auth / credit 两页。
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
    });

    test('V106/2 manifest：版本 0.1.106、hostRange 不抬、features 尾部条目', () {
      expect(manifest['version'], '0.1.106');
      expect(manifest['hostRange'], '>=1.38.0 <2.0.0');
      final baseManifest = _readJson(_baseDir + '/manifest.json');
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
      expect(features.last, contains('校历'));
      expect(features.last, contains('组尾'));
      final description = manifest['description'] as String;
      expect(description.length, lessThanOrEqualTo(200));
      expect(description, contains('0.1.106'));
      expect(description, contains('后写者胜'));
      expect(artifact.manifest.version, '0.1.106');
      expect(artifact.manifest.hostRange, '>=1.38.0 <2.0.0');
    });

    test('V106/3 全部 flow 与九个页面都能被宿主解释器解析', () {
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

  group('S-06 校历搬到全量组尾', () {
    test('V106/4 auth/credit 的 syncCalendarTerms 都是组尾最后一项，项数与其余项顺序不变', () {
      for (final pageId in _pages) {
        final full = _group(views, pageId);
        final baseFull = _group(baseViews, pageId);
        // 项数不变。
        expect(full, hasLength(baseFull.length), reason: pageId);
        expect(full, hasLength(8), reason: pageId);
        // 0.1.105 的形状：校历在首位（本补丁的输入）。
        expect(baseFull.first['action'], _calendarAction, reason: pageId);
        // 0.1.106：校历是最后一项，且只出现一次。
        expect(full.last['action'], _calendarAction, reason: pageId);
        expect(
          full.where((entry) => entry['action'] == _calendarAction),
          hasLength(1),
          reason: pageId,
        );
        // 其余项顺序不变：106 的前 7 项 == 105 的第 2..8 项。
        expect(
          full.sublist(0, 7).map((entry) => entry['action']).toList(),
          baseFull.sublist(1, 8).map((entry) => entry['action']).toList(),
          reason: pageId,
        );
        // 搬移的是同一个条目（形状不因位置变化）。
        expect(
          jsonEncode(full.last),
          jsonEncode(baseFull.first),
          reason: pageId,
        );
        expect(full.last['sourceId'], 'jwglxt', reason: pageId);
        expect(full.last['enabledField'], 'jwglxtEnabled', reason: pageId);
        expect(full.last['label'], '新教务校历', reason: pageId);
        expect(full.first['action'], _timetableAction, reason: pageId);
        expect(full.first['enabledField'], 'jwglxtEnabled', reason: pageId);
        // credit 页的组条目都带 needsLoginAction，搬移后仍留在同一页内。
        if (pageId == 'credit') {
          expect(full.last['needsLoginAction'], 'restoreSession');
        } else {
          expect(full.last.containsKey('needsLoginAction'), isFalse);
        }
      }
      // 校历动作仍是已声明的流程 id（宿主按 sourceSync 直接绑定）。
      expect(_flowIds(flows), contains(_calendarAction));
      expect(
        _flowSteps(flows, _calendarAction).map((step) => step['op']),
        contains('calendar_terms'),
      );
      // 宿主侧：组内按声明顺序串行执行，每个动作各自写回（→ 组顺序即合并顺序）。
      final page = _hostSource('lib/ui/external_plugin_page.dart');
      expect(page, contains('for (final entry in entries)'));
      expect(
        page,
        contains('for (var index = 0; index < enabled.length; index++)'),
      );
      expect(page, contains('_runActionWithSeedChecked('));
      // 合并语义：同 id 学期「日期不同就更新」，后写者胜。
      final merge = _hostSource('lib/data/repository_merge_part.dart');
      expect(
        merge,
        contains('if (!sameDay || s.totalWeeks != existing.totalWeeks)'),
      );
    });

    test('V106/5 逐学期抓取的 hasData 闸门未被破坏：没有数据的学期不登记', () async {
      final repeat = _flowStep(flows, _timetableAction, _repeatId);
      expect(repeat['op'], 'repeat');
      expect(repeat['over'], 'termOptions');
      final body = (repeat['steps'] as List).cast<Map>();
      final bodyIds = body.map((step) => step['id'].toString()).toList();
      expect(bodyIds, containsAll(<String>['s06DataWitness', _gateSource]));
      final acc = body.firstWhere((step) => step['id'] == _gateSource);
      expect(acc['op'], 'append_list');
      expect(acc['uniqueBy'], 'semesterId');
      final gate = _flowStep(flows, _timetableAction, _gateStep);
      expect(gate['op'], 'filter_list');
      expect(gate['inFieldVar'], _gateSource);
      expect(gate['inField'], 'semesterId');
      for (final id in ['s06SemestersOther', 's06SemestersActive']) {
        expect(
          _flowStep(flows, _timetableAction, id)['input'],
          _gateStep,
          reason: id,
        );
      }
      expect(
        _flowStep(flows, _timetableAction, 's06Semesters')['input'],
        's06SemestersUnion',
      );
      // 0.1.105 里这条闸门已在位：本轮只核对，不是新增。
      expect(
        _flowStep(baseFlows, _timetableAction, _gateStep)['inFieldVar'],
        _gateSource,
      );
      // 行为验证：第三个学期两个通道都没有数据 → 不登记学期行。
      const noDataTerm = '2024-2025-2';
      final outputs = await _runSteps(
        _slice(flows, _timetableAction, _repeatId, 't95EmitWriteback'),
        initialVars: _timetableVars(<Map<String, Object?>>[
          ..._twoTerms(),
          {'xnm': '2024', 'xqm': '12', 'index': 2, 'semesterId': noDataTerm},
        ]),
        respond: (request) => _timetableResponse(request, skipXqm: '12'),
      );
      final semesters = (outputs['semesters']! as List).cast<Map>();
      expect(semesters.map((row) => row['id']).toSet(), <String>{_termAutumn});
      expect(
        semesters.map((row) => row['id']),
        isNot(contains(noDataTerm)),
        reason: '没有数据的学期不该出现在学期行里',
      );
      // 当期学期同样没有数据（skipXqm=12 同时命中它），因此也不登记。
      expect(semesters, hasLength(1));
    });

    test('V106/6 合成场景：校历真值最后写入 → 学期 startDate 等于真值，0.1.105 的顺序仍被推算值覆盖', () async {
      // 切片起点 1：syncCalendarTerms 全流程（calendar_terms → map_records → semesters）。
      final calendarOutputs = await _runSteps(
        _flowSteps(flows, _calendarAction),
        respond: (request) => TransportResponse(
          status: 200,
          body: jsonEncode(_calendarPayload()),
          headers: const {'content-type': 'application/json'},
        ),
      );
      // 切片起点 2：syncJwglxtTimetable 的 s06FetchTerms → t95EmitWriteback（逐学期抓取到写回判定）。
      final timetableOutputs = await _runSteps(
        _slice(flows, _timetableAction, _repeatId, 't95EmitWriteback'),
        initialVars: _timetableVars(_twoTerms()),
        respond: _timetableResponse,
      );
      final calendarBundle = DeclarativeImportMapper.fromOutputs(
        calendarOutputs,
        sourceId: 'jwglxt',
      );
      final timetableBundle = DeclarativeImportMapper.fromOutputs(
        timetableOutputs,
        sourceId: 'jwglxt',
        defaultSemesterId: _termSpring,
      );
      // 前提：两路给出的开学日确实不同——校历真值 vs 逐学期抓取的推算值。
      final calendarDates = {
        for (final semester in calendarBundle.semesters)
          semester.id: _iso(semester.startDate),
      };
      expect(calendarDates, <String, String>{
        _termAutumn: _truthAutumn,
        _termSpring: _truthSpring,
      });
      final derivedDates = {
        for (final semester in timetableBundle.semesters)
          semester.id: _iso(semester.startDate),
      };
      expect(derivedDates, <String, String>{
        _termAutumn: _derivedAutumn,
        _termSpring: _derivedSpring,
      });
      expect(_truthAutumn, isNot(_derivedAutumn));
      expect(_truthSpring, isNot(_derivedSpring));

      const truth = <String, String>{
        _termAutumn: _truthAutumn,
        _termSpring: _truthSpring,
      };
      const derived = <String, String>{
        _termAutumn: _derivedAutumn,
        _termSpring: _derivedSpring,
      };

      for (final pageId in _pages) {
        // 0.1.106：校历在组尾 → 真值最后写，学期 startDate 等于校历真值。
        expect(
          _replayGroup(
            viewsDoc: views,
            pageId: pageId,
            timetable: timetableBundle,
            calendar: calendarBundle,
            seeded: true,
          ),
          truth,
          reason: pageId + ' 上一轮已同步（学期行原本是推算值）后应回到真值',
        );
        // 空保险库起点：课表动作先落课程与学期行，校历仍能修正为真值。
        expect(
          _replayGroup(
            viewsDoc: views,
            pageId: pageId,
            timetable: timetableBundle,
            calendar: calendarBundle,
            seeded: false,
          ),
          truth,
          reason: pageId + ' 空库起点应直接落在真值',
        );
        // 0.1.105 的顺序（校历在首位）：同一批数据里真值被随后的推算值覆盖。
        expect(
          _replayGroup(
            viewsDoc: baseViews,
            pageId: pageId,
            timetable: timetableBundle,
            calendar: calendarBundle,
            seeded: true,
          ),
          derived,
          reason: pageId + ' 0.1.105 顺序应按后写者胜落在推算值上',
        );
      }
    });
  });
}
