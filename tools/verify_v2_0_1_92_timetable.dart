// 0.1.92 老教务 matrixPages 课表自动扫描接线验证（协议 1.27.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_92_timetable.dart
//
// 只读插件源码 JSON；用合成 portal/成绩/考试/课表页面和脚本化假传输，
// 0 真实网络、0 真实账号或课表、0 设备、0 签名、0 catalog 改动。

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/data/models.dart';
import 'package:gridnova_campus/data/repository.dart';
import 'package:gridnova_campus/data/vault.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.92';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.91';
const String _pluginId = 'cn.swust.campus-v2';

const Map<String, String> _baseSha256 = {
  'manifest.json':
      '7890756606364b46fc09a7dba55b0ec6ca24d86c704ddd553337d449cd6a9ae2',
  'flows.json':
      '2ab50334c0f1821c39b15759e5d8478bff7d00d4d833cd321981905a53cfe8ae',
  'views.json':
      '9718e38ade4cb53ac76f45e7e8f9b25208f00649e0aeb8918971fe948c5712f8',
};

const String _timetableHtml = '''
<table id="kb">
  <tr><th>节次</th><th>星期一</th><th>星期二</th></tr>
  <tr>
    <td>1-2节</td>
    <td>高等数学<br>张三<br>1-16周<br>东1-101</td>
    <td>大学英语<br>李四<br>1-16周(单)<br>西2-201</td>
  </tr>
  <tr>
    <td>3-4节</td>
    <td>体育</td>
    <td></td>
  </tr>
</table>
''';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

String _sha256(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _encode(Object? value) => jsonEncode(value);

Map? _creditTrailingRow(Object? node) {
  if (node is List) {
    for (final item in node) {
      final found = _creditTrailingRow(item);
      if (found != null) return found;
    }
    return null;
  }
  if (node is! Map) return null;
  if (node['type'] == 'row' && node['children'] is List) {
    final children = node['children'] as List;
    final hasAmount = children.any(
      (child) =>
          child is Map &&
          child['type'] == 'styledText' &&
          child['value'] ==
              '{{creditPlanEarnedText}} / {{creditRequiredTotalText}}',
    );
    final hasSee = children.any(
      (child) =>
          child is Map &&
          child['type'] == 'styledText' &&
          child['value'] is String &&
          (child['value'] as String).contains('查看'),
    );
    if (hasAmount && hasSee) return node;
  }
  for (final value in node.values) {
    final found = _creditTrailingRow(value);
    if (found != null) return found;
  }
  return null;
}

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

Future<void> _expectFailure(
  ExternalPlugin plugin,
  _ScriptedTransport transport,
  String expectedMessage,
) async {
  try {
    await _runMatrix(plugin, transport);
    throw StateError('syncMatrixFull should fail');
  } on PluginFailure catch (failure) {
    expect(failure.message, contains(expectedMessage));
  }
}

const String _portalLinks = '''
<a href="/acadmicManager/index.cfm?event=gradeQuery">成绩查询</a>
<a href="https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm?event=examQuery">考试安排</a>
<a href="/acadmicManager/index.cfm?event=timetableQuery">学生课表</a>
<a href="/acadmicManager/index.cfm?event=timetableQuery2">学期课表</a>
<a href="/acadmicManager/index.cfm?event=bufferQuery">缓考查询</a>
''';

const String _noTimetableLinks = '''
<a href="/acadmicManager/index.cfm?event=gradeQuery">成绩查询</a>
<a href="https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm?event=examQuery">考试安排</a>
<a href="/acadmicManager/index.cfm?event=bufferQuery">缓考查询</a>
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

const String _mixedPage =
    '''
<html><body>
$_timetableHtml
<table><thead><tr><th>课程名称</th><th>成绩</th><th>学分</th><th>绩点</th></tr></thead>
<tbody><tr><td>通识选修</td><td>优秀</td><td>1.0</td><td></td></tr></tbody></table>
<table><thead><tr><th>课程名称</th><th>考试时间</th><th>考试地点</th><th>座位号</th></tr></thead>
<tbody><tr><td>大学物理</td><td>2027-01-15 14:00-15:40</td><td>西2-305</td><td>8</td></tr></tbody></table>
</body></html>
''';

_ScriptedTransport _matrixTransport({
  required String links,
  String timetablePage = _mixedPage,
  String duplicateTimetablePage = _timetableHtml,
  String gradePage = _gradePage,
  String examPage = _examPage,
  bool emptyPages = false,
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
      if (emptyPages) {
        return _html(
          '<html><body><p>空页面</p></body></html>',
          finalUri: request.url,
        );
      }
      switch (event) {
        case 'gradeQuery':
          return _html(gradePage, finalUri: request.url);
        case 'examQuery':
          return _html(examPage, finalUri: request.url);
        case 'timetableQuery':
          return _html(timetablePage, finalUri: request.url);
        case 'timetableQuery2':
          return _html(duplicateTimetablePage, finalUri: request.url);
        case 'bufferQuery':
          return _html('server error', finalUri: request.url, status: 500);
      }
    }
    throw StateError(
      'unexpected matrix request: ${request.method} ${request.url}',
    );
  });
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

  test('V92/1 manifest 链头、1.27.0 门禁与冻结 .91 未改动', () {
    expect(manifest['version'], '0.1.92');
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
    final features = (manifest['features'] as List).cast<String>();
    expect(features, hasLength(20));
    expect(features.last, contains('parse_timetable_tables'));
    expect(features.last, contains('mainAxisAlignment'));
    expect(features.last, contains('1.27.0'));

    for (final entry in _baseSha256.entries) {
      expect(
        _sha256('$_baseDir/${entry.key}'),
        entry.value,
        reason: '.91/${entry.key} 必须保持冻结',
      );
    }
  });

  test('V92/2 仅 syncMatrixFull 与学分进度 trailing 行变化，其余保持 .91', () {
    final current = (flows['flows'] as Map).cast<String, dynamic>();
    final base = (baseFlows['flows'] as Map).cast<String, dynamic>();
    expect(current.length, base.length);
    for (final id in base.keys) {
      if (id == 'syncMatrixFull') continue;
      expect(_encode(current[id]), _encode(base[id]), reason: id);
    }

    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pages.keys.toSet(), basePages.keys.toSet());
    for (final id in pages.keys) {
      if (id == 'academics') continue;
      expect(_encode(pages[id]), _encode(basePages[id]), reason: id);
    }
    final trailing = _creditTrailingRow(pages['academics']);
    expect(trailing, isNotNull);
    expect(trailing!['mainAxisAlignment'], 'end');
    final withoutAlignment =
        jsonDecode(jsonEncode(pages['academics'])) as Map<String, dynamic>;
    final baseTrailing = _creditTrailingRow(withoutAlignment);
    expect(baseTrailing, isNotNull);
    baseTrailing!.remove('mainAxisAlignment');
    expect(_encode(withoutAlignment), _encode(basePages['academics']));

    final versionDir = Directory(
      'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2',
    );
    final artifacts = versionDir
        .listSync()
        .whereType<Directory>()
        .where(
          (dir) =>
              dir.path.split(Platform.pathSeparator).last.startsWith('0.1.92'),
        )
        .toList();
    expect(artifacts, hasLength(1), reason: '.92 制品目录必须唯一');
  });

  test('V92/3 扫描步骤位于 matrixPages 之后，成绩/考试步骤保持原样', () {
    final steps = ((flows['flows'] as Map)['syncMatrixFull'] as Map)['steps']
        .cast<Map>();
    final baseSteps =
        ((baseFlows['flows'] as Map)['syncMatrixFull'] as Map)['steps']
            .cast<Map>();
    final ids = steps.map((step) => step['id']).toList();
    final fetchIndex = ids.indexOf('matrixFetchLinks');
    final scanIndex = ids.indexOf('matrixScanTimetable');
    expect(fetchIndex, greaterThanOrEqualTo(0));
    expect(scanIndex, fetchIndex + 1);
    final scan = steps[scanIndex];
    expect(scan['op'], 'parse_timetable_tables');
    expect(scan['input'], 'matrixPages');
    expect(scan['tableSelector'], 'table');
    expect(scan['headerRows'], 5);
    expect(scan['semesterId'], '{{activeSemesterId}}');
    expect(scan['allowEmpty'], isTrue);
    expect(scan['saveAs'], 'matrixTimetableScan');

    final preserved = <String>[
      'matrixExtractLinks',
      'matrixFetchLinks',
      'parseMatrixGradesPortal',
      'parseMatrixGradesPages',
      'appendMatrixGradeRowsRaw',
      'filterMatrixGradeName',
      'filterMatrixGradeScore',
      'mapMatrixGrades',
      'filterMatrixGradeSemester',
      'parseMatrixExamsPortal',
      'parseMatrixExamsPages',
      'appendMatrixExamRowsRaw',
      'filterMatrixExamName',
      'mapMatrixExams',
      'filterMatrixExamSemester',
    ];
    Map byId(List<Map> list, String id) =>
        list.firstWhere((step) => step['id'] == id);
    for (final id in preserved) {
      expect(
        _encode(byId(steps, id)),
        _encode(byId(baseSteps, id)),
        reason: id,
      );
    }

    final emits = {
      for (final step in steps)
        if (step['op'] == 'emit') step['saveAs']: step['input'],
    };
    expect(emits['courses'], 'courses');
    expect(emits['sessions'], 'sessions');
    expect(emits['syncCourses'], 'courses');
    expect(emits['syncSessions'], 'sessions');
    expect(emits['grades'], 'grades');
    expect(emits['exams'], 'exams');

    final append = byId(steps, 'appendMatrixAnyRows');
    expect(append['inputs'], ['courses', 'sessions', 'grades', 'exams']);
    final summary = byId(steps, 'setSyncSummary')['value'] as String;
    expect(summary, contains('{{coursesCount}}'));
    expect(summary, contains('{{sessionsCount}}'));
  });

  test('V92/4 混合课表/成绩/考试页与重复课表页：扫描、映射、去重', () async {
    final transport = _matrixTransport(links: _portalLinks);
    final out = await _runMatrix(plugin, transport);
    expect(out['sourceId'], 'matrix');
    expect(out['writeback'], isTrue);
    expect(out['syncScope'], 'full');
    expect(out['courses'], hasLength(3));
    expect(out['sessions'], hasLength(3));
    expect(out['grades'], hasLength(2));
    expect(out['exams'], hasLength(2));
    expect(_encode(out['syncCourses']), _encode(out['courses']));
    expect(_encode(out['syncSessions']), _encode(out['sessions']));

    final courses = (out['courses'] as List).cast<Map>();
    final names = courses.map((course) => course['name']).toList();
    expect(names, containsAll(<String>['高等数学', '大学英语', '体育']));
    expect(names.where((name) => name == '高等数学'), hasLength(1));
    for (final course in courses) {
      expect(course['id'], startsWith('mx-'));
      expect(course['semesterId'], '2026-2027-1');
    }

    final sessions = (out['sessions'] as List).cast<Map>();
    for (final session in sessions) {
      expect(session['id'], startsWith('mxs-'));
      expect(session['courseId'], startsWith('mx-'));
      expect(session['semesterId'], '2026-2027-1');
      expect(session['weekday'], inInclusiveRange(1, 7));
      expect(session['startSlot'], inInclusiveRange(1, 24));
      expect(
        session['endSlot'],
        greaterThanOrEqualTo(session['startSlot'] as int),
      );
      expect(session['weeks'], isNotEmpty);
    }
    final english = sessions.firstWhere(
      (session) => courses.any(
        (course) =>
            course['id'] == session['courseId'] && course['name'] == '大学英语',
      ),
    );
    final englishWeeks = (english['weeks'] as List).cast<int>();
    expect(englishWeeks, contains(1));
    expect(englishWeeks, isNot(contains(2)));

    final sourceId = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    expect(sourceId, '$_pluginId:matrix');
    final mapped = DeclarativeImportMapper.fromOutputs(out, sourceId: sourceId);
    expect(mapped.courses, hasLength(3));
    expect(mapped.sessions, hasLength(3));
    expect(mapped.grades, hasLength(2));
    expect(mapped.exams, hasLength(2));
    expect(mapped.sessions.first.provenance?.sourceId, sourceId);
  });

  test('V92/5 无 timetable 页面：课程/时段为空且旧成绩/考试流程回归一致', () async {
    final newTransport = _matrixTransport(links: _noTimetableLinks);
    final oldTransport = _matrixTransport(links: _noTimetableLinks);
    final out = await _runMatrix(plugin, newTransport);
    final baseOut = await _runMatrix(basePlugin, oldTransport);

    expect(out['courses'], isEmpty);
    expect(out['sessions'], isEmpty);
    expect(out['syncCourses'], isEmpty);
    expect(out['syncSessions'], isEmpty);
    expect(_encode(out['grades']), _encode(baseOut['grades']));
    expect(_encode(out['exams']), _encode(baseOut['exams']));
    expect(out['writeback'], isTrue);
  });

  test('V92/6 无课表匹配时写回不删除同来源已有课程/时段', () async {
    final transport = _matrixTransport(links: _noTimetableLinks);
    final out = await _runMatrix(plugin, transport);
    final sourceId = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    final mapped = DeclarativeImportMapper.fromOutputs(out, sourceId: sourceId);
    final provenance = Provenance(
      sourceId: sourceId,
      fetchedAt: DateTime(2026, 12, 1),
    );
    final doc = VaultDocument(
      semesters: [
        Semester(
          id: '2026-2027-1',
          name: '2026-2027学年第一学期',
          startDate: DateTime(2026, 8, 31),
        ),
      ],
      courses: [
        Course(
          id: 'legacy-matrix-course',
          semesterId: '2026-2027-1',
          name: '已有课程',
          provenance: provenance,
        ),
      ],
      sessions: [
        CourseSession(
          id: 'legacy-matrix-session',
          courseId: 'legacy-matrix-course',
          semesterId: '2026-2027-1',
          weekday: 3,
          startSlot: 1,
          endSlot: 2,
          weeks: const {1},
          provenance: provenance,
        ),
      ],
    );
    final repo = Repository(doc);
    final report = repo.merge(mapped, sourceId: sourceId);
    expect(report.addedCourses, 0);
    expect(report.addedSessions, 0);
    expect(
      doc.courses.where((course) => course.id == 'legacy-matrix-course'),
      hasLength(1),
    );
    expect(
      doc.sessions.where((session) => session.id == 'legacy-matrix-session'),
      hasLength(1),
    );
  });

  test('V92/7 空页面仍按原错误门禁失败，异常课表 HTML 可提取', () async {
    await _expectFailure(
      plugin,
      _matrixTransport(links: _noTimetableLinks, emptyPages: true),
      '未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据',
    );

    const malformed = '''
<html><body><table><tr><th>节次<th>星期一
<tr><td>1-2节<td>高等数学<br>张三<br>1-16周<br>东1-101
</table></body></html>
''';
    final malformedTransport = _matrixTransport(
      links:
          '<a href="/acadmicManager/index.cfm?event=timetableQuery">学生课表</a>',
      timetablePage: malformed,
      duplicateTimetablePage: '<html><body></body></html>',
    );
    final out = await _runMatrix(plugin, malformedTransport);
    expect(out['courses'], hasLength(1));
    expect(out['sessions'], hasLength(1));
    expect((out['courses'] as List).single['name'], '高等数学');
    expect((out['sessions'] as List).single['startSlot'], 1);
    expect((out['sessions'] as List).single['endSlot'], 2);
  });

  test('V92/8 auth sourceSync full 仍绑定 matrix，SDK 包可解析', () async {
    final auth = ((views['pages'] as Map)['auth'] as Map);
    final full = (auth['sourceSync'] as Map)['fullSync'] as List;
    final matrix = full.cast<Map>().firstWhere(
      (entry) => entry['action'] == 'syncMatrixFull',
    );
    expect(matrix['sourceId'], 'matrix');
    expect(matrix['enabledField'], 'matrixEnabled');

    final package = await PluginPackage.fromDirectory(Directory(_targetDir));
    final sdkPlugin = package.toExternalPlugin();
    expect(sdkPlugin.manifest.version, '0.1.92');
    expect(sdkPlugin.manifest.hostRange, '>=1.27.0 <2.0.0');
    expect(
      sdkPlugin.views
          .page('auth')!
          .sourceSync['fullSync']!
          .any((entry) => entry.action == 'syncMatrixFull'),
      isTrue,
    );
  });
}
