// 0.1.94 老教务课表单元格拆分与列表行回退验证（协议 1.28.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_94_timetable_fallback.dart
//
// 只读插件源码 JSON；用合成 portal/课表/成绩/考试页面和脚本化假传输，
// 0 真实网络、0 真实账号或课表、0 设备、0 签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.94';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.93';
const String _pluginId = 'cn.swust.campus-v2';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '41a5767cce5d57842b5055348cae651acfbcf48534d805333e863ae7bdf34876',
  'flows.json':
      '0524d2a704f10f2dfdb15b1e3412e877eb8d0431cac845d8fba3ee8bac89879c',
  'views.json':
      '763a3433fb3149bbcc6c4952650454ee71a0a566a07f05d04b84aa54edfd1b73',
};

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _encode(Object? value) => jsonEncode(value);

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

TransportResponse _html(String body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: body,
      finalUri: finalUri,
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );

ExternalPlugin _loadPlugin(String dir) => ExternalPlugin.fromJson(
  manifestSource: File('$dir/manifest.json').readAsStringSync(),
  flowsSource: File('$dir/flows.json').readAsStringSync(),
  viewsSource: File('$dir/views.json').readAsStringSync(),
);

Future<Map<String, Object>> _runMatrix(
  ExternalPlugin plugin,
  _ScriptedTransport transport,
) async {
  final storage = MemoryPluginStorage();
  await storage.write(_pluginId, 'source_matrix_enabled', true);
  final broker = HostBroker(
    transport: transport,
    storage: storage,
    grants: {
      plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
    },
  );
  return plugin.runFlow(
    'syncMatrixFull',
    broker: broker,
    prompts: (_) async => throw StateError('matrix sync must not prompt'),
    maxRequests: 16,
    initialVars: _hostContext(),
  );
}

const String _portalLinks = '''
<a href="/acadmicManager/index.cfm?event=gradeQuery">成绩查询</a>
<a href="https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm?event=examQuery">考试安排</a>
<a href="/acadmicManager/index.cfm?event=timetableQuery">学生课表</a>
''';

const String _noTimetableLinks = '''
<a href="/acadmicManager/index.cfm?event=gradeQuery">成绩查询</a>
<a href="https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm?event=examQuery">考试安排</a>
''';

String _portalHtml(String links) =>
    '<html><body><table><thead><tr><th>导航</th></tr></thead>'
    '<tbody><tr><td>门户</td></tr></tbody></table>$links</body></html>';

const String _gradePage = '''
<html><body>
<table><thead><tr><th>课程名称</th><th>课程号</th><th>学分</th><th>成绩</th><th>绩点</th></tr></thead>
<tbody><tr><td>高等数学A</td><td>MATH1001</td><td>4.0</td><td>92</td><td>4.2</td></tr></tbody></table>
</body></html>
''';

const String _examPage = '''
<html><body>
<table><thead><tr><th>课程名称</th><th>考试时间</th><th>考试地点</th><th>座位号</th></tr></thead>
<tbody><tr><td>大学物理</td><td>2027-01-15 14:00-15:40</td><td>西2-305</td><td>8</td></tr></tbody></table>
</body></html>
''';

// 合成课表网格：覆盖 .kbcontent 同格多课程、.kbcontent1 与 .kbcontent 混排
// （逗号选择器）、无块包裹的整格回退、嵌套 .kbcontent > .kbcontent1 去重、
// 仅 .kbcontent1 单块。
const String _gridPage = '''
<html><body>
<table id="kb">
  <tr>
    <th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th>
    <th>星期四</th><th>星期五</th>
  </tr>
  <tr>
    <td>1-2节</td>
    <td>
      <div class="kbcontent">高等数学A<br>张三<br>1-16周<br>东1-101</div>
      <div class="kbcontent">线性代数<br>李四<br>1-8周<br>东1-102</div>
    </td>
    <td>
      <div class="kbcontent1">数据结构<br>孙八<br>1-16周<br>东1-104</div>
      <div class="kbcontent">操作系统<br>周九<br>1-8周<br>东1-105</div>
    </td>
    <td>体育<br>赵六<br>1-16周<br>运动场</td>
    <td>
      <div class="kbcontent"><div class="kbcontent1">概率论<br>钱七<br>1-16周<br>东1-103</div></div>
    </td>
    <td><div class="kbcontent1">大学英语<br>王五<br>1-16周(单)<br>西2-201</div></td>
  </tr>
</table>
</body></html>
''';

// 合成列表型课表：校本列名 课程名称/教师/地点/节次/周次/星期，含无效行、
// 重复行、单字星期、缺省周次与可选列缺失。
const String _listPage = '''
<html><body>
<table id="kblist">
  <tr>
    <th>课程名称</th><th>教师</th><th>地点</th>
    <th>节次</th><th>周次</th><th>星期</th>
  </tr>
  <tr>
    <td>高等数学A</td><td>张三</td><td>东1-101</td>
    <td>1-2节</td><td>1-16周</td><td>星期一</td>
  </tr>
  <tr>
    <td>大学英语B</td><td>李四</td><td>西2-201</td>
    <td>3-4节</td><td>2-16周(双)</td><td>周三</td>
  </tr>
  <tr>
    <td>程序设计</td><td></td><td>东1-102</td>
    <td>5-6节</td><td></td><td>三</td>
  </tr>
  <tr>
    <td></td><td>张三</td><td>东1-101</td>
    <td>1-2节</td><td>1-16周</td><td>星期四</td>
  </tr>
  <tr>
    <td>物理实验</td><td>王五</td><td>西2-202</td>
    <td>7-8节</td><td>1-16周</td><td>星期九</td>
  </tr>
  <tr>
    <td>化学</td><td>赵六</td><td>东1-103</td>
    <td>待定</td><td>1-16周</td><td>星期五</td>
  </tr>
  <tr>
    <td>高等数学A</td><td>张三</td><td>东1-101</td>
    <td>1-2节</td><td>1-16周</td><td>星期一</td>
  </tr>
  <tr>
    <td>体育</td><td>钱七</td><td>运动场</td>
    <td>9-10节</td><td>1-15周(单)</td><td>天</td>
  </tr>
</table>
</body></html>
''';

// 网格与列表同时存在：矩阵扫描已产出课程，列表行必须被闸门丢弃。
const String _gridAndListPage = '''
<html><body>
<table id="kb">
  <tr><th>节次</th><th>星期一</th></tr>
  <tr><td>1-2节</td><td><div class="kbcontent">网格课程<br>甲老师<br>1-16周<br>东1-101</div></td></tr>
</table>
<table id="kblist">
  <tr><th>课程名称</th><th>教师</th><th>地点</th><th>节次</th><th>周次</th><th>星期</th></tr>
  <tr><td>列表课程一</td><td>乙老师</td><td>西2-201</td><td>3-4节</td><td>1-16周</td><td>星期二</td></tr>
  <tr><td>列表课程二</td><td>丙老师</td><td>西2-202</td><td>5-6节</td><td>1-16周</td><td>星期三</td></tr>
</table>
</body></html>
''';

_ScriptedTransport _matrixTransport({
  required String links,
  String timetablePage = _gridPage,
  String gradePage = _gradePage,
  String examPage = _examPage,
}) {
  final portalUri = Uri.parse(
    'https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm'
    '?event=studentPortal%3ADEFAULT_EVENT',
  );
  return _ScriptedTransport((request) async {
    if (request.url.host == 'cas.swust.edu.cn') {
      return _html(_portalHtml(links), finalUri: portalUri);
    }
    if (request.url.host == 'matrix.dean.swust.edu.cn') {
      final event = request.url.queryParameters['event'] ?? '';
      if (event == 'studentPortal:DEFAULT_EVENT') {
        return _html(_portalHtml(links), finalUri: portalUri);
      }
      switch (event) {
        case 'gradeQuery':
          return _html(gradePage, finalUri: request.url);
        case 'examQuery':
          return _html(examPage, finalUri: request.url);
        case 'timetableQuery':
          return _html(timetablePage, finalUri: request.url);
      }
    }
    throw StateError(
      'unexpected matrix request: ${request.method} ${request.url}',
    );
  });
}

Map<String, Object?> _stepById(List<Map> steps, String id) =>
    steps.firstWhere((step) => step['id'] == id).cast<String, Object?>();

List<String> _names(Map<String, Object> out) => (out['courses'] as List)
    .cast<Map>()
    .map((course) => course['name'] as String)
    .toList();

Map<String, Object?> _sessionOf(Map<String, Object> out, String name) {
  final courses = (out['courses'] as List).cast<Map>();
  final course = courses.firstWhere((item) => item['name'] == name);
  return (out['sessions'] as List)
      .cast<Map>()
      .firstWhere((session) => session['courseId'] == course['id'])
      .cast<String, Object?>();
}

void main() {
  final flows = _readJson('$_targetDir/flows.json');
  final baseFlows = _readJson('$_baseDir/flows.json');
  final views = _readJson('$_targetDir/views.json');
  final baseViews = _readJson('$_baseDir/views.json');
  final manifest = _readJson('$_targetDir/manifest.json');
  final baseManifest = _readJson('$_baseDir/manifest.json');
  final plugin = _loadPlugin(_targetDir);
  final basePlugin = _loadPlugin(_baseDir);

  test('V94/1 manifest 链头、1.28+ 兼容门禁与冻结 .93 未改动', () {
    expect(manifest['version'], '0.1.94');
    expect(manifest['hostRange'], '>=1.28.0 <2.0.0');
    final currentHost = SemVer.parse(kHostProtocolVersion);
    expect(currentHost >= SemVer.parse('1.28.0'), isTrue);
    expect(
      SemVerRange.parse(manifest['hostRange'] as String).allows(currentHost),
      isTrue,
    );
    expect(manifest['permissions'], baseManifest['permissions']);
    expect(manifest['contributes'], baseManifest['contributes']);
    expect(manifest['entry'], baseManifest['entry']);
    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(20));
    expect(features.last, contains('1.28.0'));
    expect(features.last, contains('回退'));

    for (final entry in _baseSha256.entries) {
      expect(
        _sha256('$_baseDir/${entry.key}'),
        entry.value,
        reason: '.93/${entry.key} 必须保持冻结',
      );
    }
  });

  test('V94/2 仅 syncMatrixFull 与 manifest 头部变化，views 保持 .93', () {
    final current = (flows['flows'] as Map).cast<String, dynamic>();
    final base = (baseFlows['flows'] as Map).cast<String, dynamic>();
    expect(current.length, base.length);
    for (final id in base.keys) {
      if (id == 'syncMatrixFull') continue;
      expect(_encode(current[id]), _encode(base[id]), reason: id);
    }
    expect(_encode(views), _encode(baseViews));

    final changedKeys = <String>[];
    for (final key in manifest.keys) {
      if (_encode(manifest[key]) != _encode(baseManifest[key])) {
        changedKeys.add(key);
      }
    }
    expect(changedKeys.toSet(), {
      'version',
      'hostRange',
      'description',
      'features',
    });
    final baseFeatures = (baseManifest['features'] as List).cast<String>();
    final newFeatures = (manifest['features'] as List).cast<String>();
    expect(newFeatures.take(19).toList(), baseFeatures.take(19).toList());
  });

  test('V94/3 步骤接线：cellBlockSelector、闸门、parse_timetable_rows 与合并顺序', () {
    final steps = ((flows['flows'] as Map)['syncMatrixFull'] as Map)['steps']
        .cast<Map>();
    final baseSteps =
        ((baseFlows['flows'] as Map)['syncMatrixFull'] as Map)['steps']
            .cast<Map>();
    final ids = steps.map((step) => step['id'] as String).toList();

    final scan = _stepById(steps, 'matrixScanTimetable');
    final baseScan = _stepById(baseSteps, 'matrixScanTimetable');
    expect(scan['op'], 'parse_timetable_tables');
    expect(scan['input'], 'matrixPages');
    expect(scan['tableSelector'], 'table');
    expect(scan['headerRows'], 5);
    expect(scan['semesterId'], '{{activeSemesterId}}');
    expect(scan['allowEmpty'], isTrue);
    expect(scan['saveAs'], 'matrixTimetableScan');
    expect(scan['cellBlockSelector'], '.kbcontent, .kbcontent1');
    final scanWithoutBlock = Map<String, Object?>.of(scan)
      ..remove('cellBlockSelector');
    expect(_encode(scanWithoutBlock), _encode(baseScan));

    const ordered = [
      'matrixDedupeSessions',
      'matrixTimetableCourseCount',
      'matrixListRows',
      'matrixListRowsGated',
      'matrixListRowsWhenMatrixEmpty',
      'matrixListTimetable',
      'matrixListMapCoursesRaw',
      'matrixListMapSessionsRaw',
      'matrixMergeCourses',
      'matrixMergeSessions',
      'countMatrixCourses',
      'countMatrixSessions',
    ];
    var last = -1;
    for (final id in ordered) {
      final index = ids.indexOf(id);
      expect(index, greaterThan(last), reason: '$id 顺序');
      last = index;
    }

    final count = _stepById(steps, 'matrixTimetableCourseCount');
    expect(count['op'], 'count_list');
    expect(count['input'], 'courses');
    expect(count['saveAs'], 'matrixCourseCount');

    final rows = _stepById(steps, 'matrixListRows');
    expect(rows['op'], 'parse_tables');
    expect(rows['input'], 'matrixPages');
    expect(rows['tableSelector'], 'table');
    expect(rows['all'], isTrue);
    expect(rows['allowEmpty'], isTrue);
    final columns = (rows['columns'] as Map).cast<String, Object?>();
    expect(columns.keys.toSet(), {
      'name',
      'teacher',
      'location',
      'slots',
      'weeks',
      'weekday',
    });
    final nameSpec = (columns['name'] as Map).cast<String, Object?>();
    expect(nameSpec['aliases'], containsAll(<String>['课程名称', '课程']));
    expect(nameSpec['optional'], isFalse);
    for (final field in ['slots', 'weekday']) {
      expect((columns[field] as Map)['optional'], isFalse, reason: field);
    }
    for (final field in ['teacher', 'location', 'weeks']) {
      expect((columns[field] as Map)['optional'], isTrue, reason: field);
    }
    expect((columns['weekday'] as Map)['aliases'], contains('星期'));
    expect((columns['weeks'] as Map)['aliases'], contains('周次'));
    expect((columns['slots'] as Map)['aliases'], contains('节次'));

    final gated = _stepById(steps, 'matrixListRowsGated');
    expect(gated['op'], 'map_records');
    expect(gated['input'], 'matrixListRows');
    final gateField = ((gated['fields'] as Map)['gate'] as Map)
        .cast<String, Object?>();
    expect(gateField['value'], '{{matrixCourseCount}}');
    expect(gateField['type'], 'string');
    for (final field in [
      'name',
      'teacher',
      'location',
      'slots',
      'weeks',
      'weekday',
    ]) {
      expect(
        (gated['fields'] as Map).containsKey(field),
        isTrue,
        reason: field,
      );
    }

    final gate = _stepById(steps, 'matrixListRowsWhenMatrixEmpty');
    expect(gate['op'], 'filter_list');
    expect(gate['input'], 'matrixListRowsGated');
    expect(gate['field'], 'gate');
    expect(gate['equals'], '0');
    expect(gate['saveAs'], 'matrixListRows0');

    final parse = _stepById(steps, 'matrixListTimetable');
    expect(parse['op'], 'parse_timetable_rows');
    expect(parse['input'], 'matrixListRows0');
    expect(parse['semesterId'], '{{activeSemesterId}}');
    expect(parse['allowEmpty'], isTrue);
    expect(parse['saveAs'], 'matrixListTimetable');

    final mergeCourses = _stepById(steps, 'matrixMergeCourses');
    expect(mergeCourses['op'], 'append_list');
    expect(mergeCourses['inputs'], ['courses', 'matrixListCourses']);
    expect(mergeCourses['uniqueBy'], 'id');
    expect(mergeCourses['saveAs'], 'courses');
    final mergeSessions = _stepById(steps, 'matrixMergeSessions');
    expect(mergeSessions['op'], 'append_list');
    expect(mergeSessions['inputs'], ['sessions', 'matrixListSessions']);
    expect(mergeSessions['uniqueBy'], 'id');
    expect(mergeSessions['saveAs'], 'sessions');

    // 原有矩阵扫描/映射/过滤/去重步骤保持 .93 原样。
    const preserved = [
      'matrixMapCoursesRaw',
      'matrixFilterCourseId',
      'matrixFilterCourseName',
      'matrixDedupeCourses',
      'matrixMapSessionsRaw',
      'matrixFilterSessionCourse',
      'matrixFilterSessionSemester',
      'matrixFilterSessionWeekday',
      'matrixFilterSessionStart',
      'matrixFilterSessionEnd',
      'matrixFilterSessionWeeks',
      'matrixDedupeSessions',
      'countMatrixCourses',
      'countMatrixSessions',
      'appendMatrixAnyRows',
      'setSourceId',
      'emitCourses',
      'emitSessions',
      'emitSyncCourses',
      'emitSyncSessions',
    ];
    for (final id in preserved) {
      expect(
        _encode(_stepById(steps, id)),
        _encode(_stepById(baseSteps, id)),
        reason: id,
      );
    }
    expect(_stepById(steps, 'setSourceId')['value'], 'matrix');
  });

  test('V94/4 网格单元格：逗号选择器拆 .kbcontent/.kbcontent1，嵌套块去重，整格回退', () async {
    final out = await _runMatrix(
      plugin,
      _matrixTransport(links: _portalLinks, timetablePage: _gridPage),
    );
    expect(out['sourceId'], 'matrix');
    expect(out['writeback'], isTrue);
    final names = _names(out);
    expect(names, hasLength(7));
    expect(
      names,
      containsAll(<String>[
        '高等数学A',
        '线性代数',
        '数据结构',
        '操作系统',
        '体育',
        '概率论',
        '大学英语',
      ]),
    );
    expect((out['sessions'] as List), hasLength(7));
    for (final name in names) {
      expect(names.where((item) => item == name), hasLength(1), reason: name);
    }

    final math = _sessionOf(out, '高等数学A');
    expect(math['weekday'], 1);
    expect(math['startSlot'], 1);
    expect(math['endSlot'], 2);
    expect((math['weeks'] as List).length, 16);

    final linear = _sessionOf(out, '线性代数');
    expect(linear['weekday'], 1);
    expect(linear['weeks'], [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(linear['location'], '东1-102');

    final dataStructure = _sessionOf(out, '数据结构');
    expect(dataStructure['weekday'], 2);
    expect(dataStructure['location'], '东1-104');
    final os = _sessionOf(out, '操作系统');
    expect(os['weekday'], 2);
    expect(os['weeks'], [1, 2, 3, 4, 5, 6, 7, 8]);

    final pe = _sessionOf(out, '体育');
    expect(pe['weekday'], 3);
    expect(pe['location'], '运动场');

    final probability = _sessionOf(out, '概率论');
    expect(probability['weekday'], 4);
    expect(probability['location'], '东1-103');

    final english = _sessionOf(out, '大学英语');
    expect(english['weekday'], 5);
    final englishWeeks = (english['weeks'] as List).cast<int>();
    expect(englishWeeks, [1, 3, 5, 7, 9, 11, 13, 15]);

    for (final course in (out['courses'] as List).cast<Map>()) {
      expect(course['id'], startsWith('mx-'));
      expect(course['semesterId'], '2026-2027-1');
    }
    for (final session in (out['sessions'] as List).cast<Map>()) {
      expect(session['id'], startsWith('mxs-'));
      expect(session['courseId'], startsWith('mx-'));
    }
  });

  test('V94/5 列表型课表回退：列别名→通用字段→parse_timetable_rows，无效行跳过、重复行去重', () async {
    final out = await _runMatrix(
      plugin,
      _matrixTransport(links: _portalLinks, timetablePage: _listPage),
    );
    expect(out['sourceId'], 'matrix');
    expect(out['writeback'], isTrue);
    expect(out['syncScope'], 'full');

    final names = _names(out);
    expect(names, ['高等数学A', '大学英语B', '程序设计', '体育']);
    expect(out['sessions'], hasLength(4));
    expect(out['syncSummary'], contains('课程 4 门、时段 4 个'));

    final math = _sessionOf(out, '高等数学A');
    expect(math['weekday'], 1);
    expect(math['startSlot'], 1);
    expect(math['endSlot'], 2);
    expect(math['weeks'], [for (var week = 1; week <= 16; week++) week]);
    expect(math['location'], '东1-101');
    expect(math['teacher'], '张三');

    final english = _sessionOf(out, '大学英语B');
    expect(english['weekday'], 3);
    expect(english['startSlot'], 3);
    expect(english['endSlot'], 4);
    expect(english['weeks'], [2, 4, 6, 8, 10, 12, 14, 16]);

    final programming = _sessionOf(out, '程序设计');
    expect(programming['weekday'], 3);
    expect(programming['startSlot'], 5);
    expect(programming['endSlot'], 6);
    expect(programming['weeks'], [1]);
    expect(programming['teacher'], isNull);
    expect(programming['location'], '东1-102');

    final pe = _sessionOf(out, '体育');
    expect(pe['weekday'], 7);
    expect(pe['startSlot'], 9);
    expect(pe['endSlot'], 10);
    expect(pe['weeks'], [1, 3, 5, 7, 9, 11, 13, 15]);

    for (final course in (out['courses'] as List).cast<Map>()) {
      expect(course['id'], startsWith('mx-'));
      expect(course['semesterId'], '2026-2027-1');
    }
    for (final session in (out['sessions'] as List).cast<Map>()) {
      expect(session['id'], startsWith('mxs-'));
      expect(session['courseId'], startsWith('mx-'));
      expect(session['semesterId'], '2026-2027-1');
    }
    expect(_encode(out['syncCourses']), _encode(out['courses']));
    expect(_encode(out['syncSessions']), _encode(out['sessions']));

    final sourceId = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    expect(sourceId, '$_pluginId:matrix');
    final mapped = DeclarativeImportMapper.fromOutputs(out, sourceId: sourceId);
    expect(mapped.courses, hasLength(4));
    expect(mapped.sessions, hasLength(4));
    expect(mapped.sessions.first.provenance?.sourceId, sourceId);
  });

  test('V94/6 网格已有课程时列表行被闸门丢弃（回退不参与合并）', () async {
    final out = await _runMatrix(
      plugin,
      _matrixTransport(links: _portalLinks, timetablePage: _gridAndListPage),
    );
    expect(_names(out), ['网格课程']);
    expect(out['sessions'], hasLength(1));
    expect(out['syncSummary'], contains('课程 1 门、时段 1 个'));
    final session = (out['sessions'] as List).single as Map;
    expect(session['weekday'], 1);
    expect(session['location'], '东1-101');
  });

  test('V94/7 列表行确定性：重复运行产出完全相同的 id 与顺序', () async {
    final first = await _runMatrix(
      plugin,
      _matrixTransport(links: _portalLinks, timetablePage: _listPage),
    );
    final second = await _runMatrix(
      _loadPlugin(_targetDir),
      _matrixTransport(links: _portalLinks, timetablePage: _listPage),
    );
    expect(_encode(second['courses']), _encode(first['courses']));
    expect(_encode(second['sessions']), _encode(first['sessions']));

    final ids = (first['sessions'] as List)
        .cast<Map>()
        .map((session) => session['id'] as String)
        .toList();
    expect(ids.toSet(), hasLength(ids.length));
    final courseIds = (first['courses'] as List)
        .cast<Map>()
        .map((course) => course['id'] as String)
        .toList();
    expect(courseIds.toSet(), hasLength(courseIds.length));
    for (final session in (first['sessions'] as List).cast<Map>()) {
      expect(courseIds, contains(session['courseId']));
    }
  });

  test('V94/8 无课表页面：成绩/考试解析与 .93 完全一致，课程/时段为空', () async {
    final out = await _runMatrix(
      plugin,
      _matrixTransport(links: _noTimetableLinks),
    );
    final baseOut = await _runMatrix(
      basePlugin,
      _matrixTransport(links: _noTimetableLinks),
    );
    expect(out['courses'], isEmpty);
    expect(out['sessions'], isEmpty);
    expect(out['syncCourses'], isEmpty);
    expect(out['syncSessions'], isEmpty);
    expect(_encode(out['grades']), _encode(baseOut['grades']));
    expect(_encode(out['exams']), _encode(baseOut['exams']));
    expect(out['writeback'], isTrue);
  });

  test('V94/9 列表表头缺必需列（成绩表）不触发回退；网格+成绩+列表混合页各取所需', () async {
    final out = await _runMatrix(
      plugin,
      _matrixTransport(
        links: _portalLinks,
        timetablePage: '$_gradePage$_examPage',
        gradePage: '<html><body></body></html>',
        examPage: '<html><body></body></html>',
      ),
    );
    expect(out['courses'], isEmpty);
    expect(out['sessions'], isEmpty);
    expect((out['grades'] as List), hasLength(1));
    expect((out['exams'] as List), hasLength(1));

    final mixed = await _runMatrix(
      plugin,
      _matrixTransport(
        links: _portalLinks,
        timetablePage: '$_gridPage$_listPage',
      ),
    );
    expect(_names(mixed), hasLength(7));
    expect(_names(mixed), contains('高等数学A'));
    expect(_names(mixed), isNot(contains('大学英语B')));
    expect(_names(mixed), isNot(contains('程序设计')));
    expect(mixed['syncSummary'], contains('课程 7 门、时段 7 个'));
    expect((mixed['grades'] as List), hasLength(1));
  });

  test('V94/10 auth sourceSync full 仍绑定 matrix，SDK 包可解析 0.1.94', () async {
    final auth = ((views['pages'] as Map)['auth'] as Map);
    final full = (auth['sourceSync'] as Map)['fullSync'] as List;
    final matrix = full.cast<Map>().firstWhere(
      (entry) => entry['action'] == 'syncMatrixFull',
    );
    expect(matrix['sourceId'], 'matrix');
    expect(matrix['enabledField'], 'matrixEnabled');

    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    final sdkPlugin = package.toExternalPlugin();
    expect(sdkPlugin.manifest.version, '0.1.94');
    expect(sdkPlugin.manifest.hostRange, '>=1.28.0 <2.0.0');
    expect(
      sdkPlugin.views
          .page('auth')!
          .sourceSync['fullSync']!
          .any((entry) => entry.action == 'syncMatrixFull'),
      isTrue,
    );
  });
}
