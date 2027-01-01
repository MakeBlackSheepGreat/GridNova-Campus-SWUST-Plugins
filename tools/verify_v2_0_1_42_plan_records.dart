// 0.1.42 培养方案课程整理与展示的静态 + 合成验证。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_42_plan_records.dart <插件版本目录>
//
// 只使用合成 HTML、现场生成的合成 PDF 与合成文本，不访问网络、不读取真实教务数据。
//
// 覆盖：
//   1. 包校验与声明（页、动作、分组、emit、无硬编码专业/年级）
//   2. loadAcademicPlan：三张合成课程表 → 按学期 DegreeCourse 形状记录、
//      总课数/总学分、缺学分兜底、缺表边界
//   3. loadPlanPdf：头卡字段（专业/年级来自 plugin storage）、PDF 页数与字数
//   4. 文本记录运算符参考实现：把运行时抽出的 PDF 文本按页还原成课程记录，
//      作为宿主 `match_records` 契约的验收向量（含页级「学位课」门控反例）

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _planFlowId = 'loadAcademicPlan';
const String _pdfFlowId = 'loadPlanPdf';
const String _majorFallback = '专业未同步';
const String _gradeFallback = '年级未同步';
const String _headSource = '教务系统培养方案 PDF';
const String _headNote = '仅列出成功识别的课程，完整要求以教务原文为准。';

const List<String> _planHeaders = [
  '修读状态',
  '课程号',
  '课程名称',
  '学时',
  '课程性质',
  '学分',
  '课程类别',
  '最大成绩',
  '绩点',
  '成绩',
  '重修',
  '建议修读学年',
];

/// 合成培养方案 PDF 的分页文本：每页一组行，用来同时驱动 PDF 与参考解析。
const List<List<String>> _planPages = [
  [
    '2024级软件工程专业本科人才培养方案',
    '2024版',
    '学位课 课程号 课程名称 学分 总学时 理论 实践 开课学期',
    'CS123456 高等数学A[1] 5.0 80 64 16 1 ★',
    'CS223457 大学英语[1] 3.0 48 32 16 1',
  ],
  [
    '课程号 课程名称 学分 总学时 理论 实践 开课学期',
    'CS323458 数据结构 3.5 56 40 16 2 √',
    'CS423459 计算机网络 3.0 48 32 16 3',
    'CS523460 概率论与数理统计 3.0 48 32 8 4',
    'CS623461 Programming 2.0 32 32 0 5',
  ],
  [
    'CS323458 数据结构 3.5 56 40 16 2',
  ],
];

/// 反例：行内带学位标记，但该页没有「学位课」表头。
const List<List<String>> _markerWithoutHeaderPages = [
  [
    '课程号 课程名称 学分 总学时 理论 实践 开课学期',
    'CS723462 线性代数 3.0 48 40 8 1 ★',
  ],
];

/// 契约期望：页级「学位课」门控成立时，只有带标记的行是学位课。
const List<Map<String, Object?>> _expectedRecords = [
  {
    'code': 'CS123456',
    'name': '高等数学A[1]',
    'credit': 5.0,
    'hours': 80,
    'semester': 1,
    'isDegree': true,
  },
  {
    'code': 'CS223457',
    'name': '大学英语[1]',
    'credit': 3.0,
    'hours': 48,
    'semester': 1,
    'isDegree': null,
  },
  {
    'code': 'CS323458',
    'name': '数据结构',
    'credit': 3.5,
    'hours': 56,
    'semester': 2,
    'isDegree': null,
  },
  {
    'code': 'CS423459',
    'name': '计算机网络',
    'credit': 3.0,
    'hours': 48,
    'semester': 3,
    'isDegree': null,
  },
];

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: verify_v2_0_1_42_plan_records.dart <version-dir>',
    );
    exitCode = 64;
    return;
  }
  try {
    await _verify(args.single);
  } catch (error) {
    stderr.writeln('FAIL $error');
    exitCode = 1;
  }
}

Future<void> _verify(String dirPath) async {
  final package = await PluginPackage.fromDirectory(Directory(dirPath));
  _expect(package.version == '0.1.42', 'version = ${package.version}');
  _expect(
    package.hostRange == '>=1.1.0 <2.0.0',
    'hostRange = ${package.hostRange}',
  );
  final document = (jsonDecode(package.files['flows.json']!) as Map)
      .cast<String, Object?>();
  final views = (jsonDecode(package.files['views.json']!) as Map)
      .cast<String, Object?>();
  final manifestJson = (jsonDecode(package.files['manifest.json']!) as Map)
      .cast<String, Object?>();
  _checkManifest(manifestJson);
  _checkDeclaration(document, views);
  stdout.writeln('OK 声明：培养方案页、学年分组、兜底列表、退出清理与 plan_grade 落库符合预期');

  final flow = DeclarativeFlow.fromDocument(document, _planFlowId);
  final empty = await _run(
    flow,
    transport: _SyntheticTransport(pageHtml: _planPageHtml),
  );
  _expect(empty['planMajorText'] == _majorFallback, 'planMajorText 兜底缺失');
  _expect(empty['planGradeText'] == _gradeFallback, 'planGradeText 兜底缺失');
  _expect(empty['planCourseCount'] == 3, 'planCourseCount = ${empty['planCourseCount']}');
  _expect(
    empty['planIncompleteCount'] == 1,
    'planIncompleteCount = ${empty['planIncompleteCount']}',
  );
  stdout.writeln('OK 缺字段兜底：未同步专业/年级 →「$_majorFallback」「$_gradeFallback」');

  final plan = await _run(
    flow,
    transport: _SyntheticTransport(pageHtml: _planPageHtml),
    storage: const {'plan_major': '软件工程', 'plan_grade': '2024级'},
  );
  _expect(plan['planMajorText'] == '软件工程', 'planMajorText = ${plan['planMajorText']}');
  _expect(plan['planGradeText'] == '2024级', 'planGradeText = ${plan['planGradeText']}');
  final courses = (plan['planCourses'] as List).cast<Map>();
  _expect(courses.length == 3, 'planCourses = ${courses.length}');
  final first = courses[0].cast<String, Object?>();
  _expect(first['courseCode'] == 'CS123456', 'courseCode = ${first['courseCode']}');
  _expect(first['courseName'] == '高等数学A[1]', 'courseName = ${first['courseName']}');
  _expect(first['credit'] == 4.0, 'credit = ${first['credit']}');
  _expect(first['hours'] == 64, 'hours = ${first['hours']}');
  _expect(first['studyYear'] == 1, 'studyYear = ${first['studyYear']}');
  _expect(
    first['studyYearLabel'] == '第1学年',
    'studyYearLabel = ${first['studyYearLabel']}',
  );
  _expect(first['courseType'] == '必修', 'courseType = ${first['courseType']}');
  final third = courses[2].cast<String, Object?>();
  _expect(third['credit'] == 2.0, 'third.credit = ${third['credit']}');
  _expect(third['studyYear'] == null, '缺学年行 studyYear 应为 null');
  _expect(
    third['studyYearLabel'] == '未标学年',
    '缺学年行 studyYearLabel = ${third['studyYearLabel']}',
  );
  _expect(plan['planCourseCount'] == 3, 'planCourseCount = ${plan['planCourseCount']}');
  _expect(plan['planTotalCredits'] == 9.5, 'planTotalCredits = ${plan['planTotalCredits']}');
  _expect(plan['planTotalCreditsText'] == '9.5', 'planTotalCreditsText = ${plan['planTotalCreditsText']}');
  _expect(plan['planIncompleteCount'] == 1, 'planIncompleteCount = ${plan['planIncompleteCount']}');
  final incomplete = (plan['planCoursesIncomplete'] as List).cast<Map>();
  _expect(incomplete.length == 1, 'planCoursesIncomplete = ${incomplete.length}');
  final incompleteRow = incomplete.single;
  _expect(
    incompleteRow['courseCode'] == 'CS423459',
    '兜底行 courseCode = ${incompleteRow['courseCode']}',
  );
  stdout.writeln(
    'OK 课程整理：3 条记录 · 第1/3/未标学年 · 总学分 9.5 · 缺学分 1 条单列',
  );

  await _expectFailure(
    flow,
    '缺课程表',
    transport: _SyntheticTransport(pageHtml: '<html><body><p>无表格</p></body></html>'),
    code: 'PARSER_TABLE_NOT_FOUND',
  );
  stdout.writeln(
    'OK 已知边界：页面没有课程表时仍按 0.1.41 的固定表序号报 PARSER_TABLE_NOT_FOUND',
  );

  final pdfFlow = DeclarativeFlow.fromDocument(document, _pdfFlowId);
  final pdf = await _run(
    pdfFlow,
    transport: _SyntheticTransport(
      pageHtml: _pdfPageHtml,
      pdfBytes: _syntheticPdf(pages: _planPages),
    ),
    storage: const {'plan_major': '软件工程', 'plan_grade': '2024级'},
  );
  _expect(pdf['planHeadMajor'] == '软件工程', 'planHeadMajor = ${pdf['planHeadMajor']}');
  _expect(pdf['planHeadGrade'] == '2024级', 'planHeadGrade = ${pdf['planHeadGrade']}');
  _expect(pdf['planHeadSource'] == _headSource, 'planHeadSource = ${pdf['planHeadSource']}');
  _expect(pdf['planHeadNote'] == _headNote, 'planHeadNote = ${pdf['planHeadNote']}');
  _expect(pdf['planPdfPageCount'] == 3, 'planPdfPageCount = ${pdf['planPdfPageCount']}');
  _expect((pdf['planPdfChars'] as num) > 0, 'planPdfChars 应为正数');
  final pdfNoGrade = await _run(
    pdfFlow,
    transport: _SyntheticTransport(
      pageHtml: _pdfPageHtml,
      pdfBytes: _syntheticPdf(pages: _planPages),
    ),
    storage: const {'plan_major': '软件工程'},
  );
  _expect(pdfNoGrade['planHeadGrade'] == _gradeFallback, '缺年级时头卡应显示兜底文案');
  stdout.writeln('OK 头卡：专业/年级取自 plugin storage，缺年级回退「$_gradeFallback」');

  // 运行时把分页文本拼成一段；这里按页还原后喂给契约参考实现。
  final text = pdf['planPdfText'] as String;
  final lines = _lines(text);
  final flattened = [for (final page in _planPages) ...page];
  _expect(lines.length == flattened.length, 'PDF 行数 = ${lines.length}');
  for (var index = 0; index < flattened.length; index++) {
    _expect(
      lines[index] == flattened[index],
      '第 $index 行 = ${lines[index]}',
    );
  }
  final pages = <String>[];
  var cursor = 0;
  for (final page in _planPages) {
    pages.add(lines.sublist(cursor, cursor + page.length).join('\n'));
    cursor += page.length;
  }
  final records = _parsePlanRecordsReference(pages);
  _expect(records.length == _expectedRecords.length, 'records = ${records.length}');
  for (var index = 0; index < records.length; index++) {
    _expect(
      jsonEncode(records[index]) == jsonEncode(_expectedRecords[index]),
      'record[$index] = ${jsonEncode(records[index])}',
    );
  }
  _expect(
    RegExp(r'(20\d{2})版').firstMatch(text)?[1] == '2024',
    '方案版本未识别',
  );
  stdout.writeln(
    'OK 契约向量：合成 PDF 文本 → ${records.length} 条记录'
    '（学位课标记 ${records.where((row) => row['isDegree'] == true).length} 条，'
    '学时不一致与无中文名行已丢弃，重复行已去重）',
  );

  final gated = _parsePlanRecordsReference([
    for (final page in _markerWithoutHeaderPages) page.join('\n'),
  ]);
  _expect(gated.single['isDegree'] == null, '缺「学位课」表头的页不应标记学位课');
  final docScope = _parsePlanRecordsReference([
    _planPages.first.join('\n'),
    _markerWithoutHeaderPages.single.join('\n'),
  ], documentScope: true);
  final overMarked = docScope.firstWhere(
    (row) => row['code'] == 'CS723462',
    orElse: () => throw StateError('文档级门控漏读了标记行'),
  );
  _expect(
    overMarked['isDegree'] == true,
    '文档级门控应把标记行误判为学位课（用于说明必须按页门控）',
  );
  stdout.writeln(
    'OK 页级门控：缺「学位课」表头时标记行不算学位课；文档级门控会误判，'
    '故宿主运算符须支持按页匹配',
  );

  await _checkHostExecutor();
}

/// 真实执行器证据：用宿主的 `match_records` + `extract.optional` 跑同一批合成文本。
///
/// 0.1.42 没有使用这两个能力，这里只做「.43 接线前先把契约跑通」；宿主还没提供
/// 运算符时按 SKIP 处理，不把参考实现当成宿主行为。
Future<void> _checkHostExecutor() async {
  // 课程名约束（含汉字、≤65）必须落在 pattern 里：运算符只做匹配，不做语义过滤。
  const recordPattern =
      r'(?<code>\b[A-Z]{2,4}\d{5,7}\b)'
      r'(?<name>(?=[^\n]{0,64}[\u4e00-\u9fff])[^\n]{0,64}?)'
      r'(?<credit>[0-9]{1,2}(?:\.[0-9]{1,2})?)\s+(?<hours>[0-9]{1,3})\s+'
      r'(?<theory>[0-9]{1,3})\s+(?<practice>[0-9]{1,3})\s+'
      r'(?<semester>1[0-2]|[1-9])(?:[ \t]*(?<degree>★|√|是))?[ \t]*(?:\n|$)';
  final document = <String, Object?>{
    'schemaVersion': 2,
    'flows': <String, Object?>{
      'rehearsal': <String, Object?>{
        'id': 'rehearsal',
        'steps': <Object?>[
          {
            'id': 'records',
            'op': 'match_records',
            'input': 'planPages',
            'itemPath': 'text',
            'pattern': recordPattern,
            'requireItemMatches': '学位课',
            'where': [
              {
                'groupSum': {
                  'target': 'hours',
                  'parts': ['theory', 'practice'],
                },
              },
            ],
            'flags': {
              'isDegree': {
                'all': [
                  {'itemMatches': '学位课'},
                  {'groupNotEmpty': 'degree'},
                ],
              },
            },
            'dedupeBy': ['code', 'semester', 'name'],
            'max': 400,
            'saveAs': 'planRawRecords',
          },
          {
            'id': 'normalize',
            'op': 'map_records',
            'input': 'planRawRecords',
            'saveAs': 'planRecords',
            'fields': {
              'code': {'path': 'code', 'type': 'string', 'default': ''},
              'name': {'path': 'name', 'type': 'string', 'default': ''},
              'credit': {'path': 'credit', 'type': 'double', 'default': null},
              'hours': {'path': 'hours', 'type': 'int', 'default': null},
              'semester': {'path': 'semester', 'type': 'int', 'default': null},
              'isDegree': {'path': 'isDegree', 'type': 'bool', 'default': false},
              'page': {'path': '_item', 'type': 'int', 'default': 0},
            },
          },
          {
            'id': 'version',
            'op': 'extract',
            'input': 'planText',
            'format': 'regex',
            'pattern': r'(20\d{2})\s*版',
            'group': 1,
            'optional': true,
            'default': '',
            'saveAs': 'planVersion',
          },
          {'id': 'emitRecords', 'op': 'emit', 'input': 'planRecords', 'saveAs': 'planRecords'},
          {'id': 'emitVersion', 'op': 'emit', 'input': 'planVersion', 'saveAs': 'planVersion'},
        ],
      },
    },
  };

  final DeclarativeFlow flow;
  try {
    flow = DeclarativeFlow.fromDocument(document, 'rehearsal');
  } on PluginFailure catch (failure) {
    stdout.writeln('SKIP 真实执行器：宿主还没有 match_records（${failure.code}）');
    return;
  }
  try {
    final result = await _runFlow(
      flow,
      initialVars: {
        'planPages': [
          for (final page in _planPages) {'text': page.join('\n')},
        ],
        'planText': [
          for (final page in _planPages) page.join('\n'),
        ].join('\n'),
      },
    );
    final records = (result['planRecords'] as List).cast<Map>();
    _expect(records.length == _expectedRecords.length, 'executor.records = ${records.length}');
    for (var index = 0; index < _expectedRecords.length; index++) {
      final expected = _expectedRecords[index];
      final actual = records[index];
      _expect(actual['code'] == expected['code'], 'executor[$index].code = ${actual['code']}');
      _expect(actual['name'] == expected['name'], 'executor[$index].name = ${actual['name']}');
      _expect(actual['credit'] == expected['credit'], 'executor[$index].credit = ${actual['credit']}');
      _expect(actual['hours'] == expected['hours'], 'executor[$index].hours = ${actual['hours']}');
      _expect(actual['semester'] == expected['semester'], 'executor[$index].semester = ${actual['semester']}');
      _expect(
        actual['isDegree'] == (expected['isDegree'] == true),
        'executor[$index].isDegree = ${actual['isDegree']}',
      );
      _expect(actual['page'] == (index < 2 ? 0 : 1), 'executor[$index].page = ${actual['page']}');
    }
    _expect(result['planVersion'] == '2024', 'executor.planVersion = ${result['planVersion']}');

    final gated = await _runFlow(
      flow,
      initialVars: {
        'planPages': [
          for (final page in _markerWithoutHeaderPages) {'text': page.join('\n')},
        ],
        'planText': _markerWithoutHeaderPages.single.join('\n'),
      },
    );
    final marker = ((gated['planRecords'] as List).cast<Map>()).single;
    _expect(marker['isDegree'] == false, 'executor 页级门控失效：${marker['isDegree']}');
    _expect(gated['planVersion'] == '', 'executor.optional 未命中应写默认值');
    stdout.writeln(
      'OK 真实执行器：match_records 产出 ${records.length} 条记录、'
      '页级门控生效、extract.optional 未命中回退默认值',
    );
  } on PluginFailure catch (failure) {
    if (failure.code == 'FLOW_UNKNOWN_OP') {
      stdout.writeln('SKIP 真实执行器：宿主还没有 match_records（FLOW_UNKNOWN_OP）');
      return;
    }
    rethrow;
  }
}

Future<Map<String, Object>> _runFlow(
  DeclarativeFlow flow, {
  required Map<String, Object?> initialVars,
}) async {
  final broker = HostBroker(
    transport: _SyntheticTransport(pageHtml: _planPageHtml),
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: initialVars,
  );
  return result.outputs;
}

void _checkManifest(Map<String, Object?> manifest) {
  final features = (manifest['features'] as List).cast<String>();
  for (final expected in const [
    '培养方案页：专业/年级头卡、课程记录与总学分统计',
    '培养方案课程按学年分组浏览（每组课数与学分合计）',
    '教务全量同步保存年级（plan_grade）',
  ]) {
    _expect(features.contains(expected), 'manifest features 缺少「$expected」');
  }
  final permissions = (manifest['permissions'] as List).cast<Map>();
  final capabilities = {
    for (final entry in permissions) entry['capability'] as String,
  };
  _expect(
    capabilities.containsAll({
      'data.read',
      'data.write',
      'storage.plugin',
      'network.request',
    }),
    'permissions = $capabilities',
  );
}

void _checkDeclaration(
  Map<String, Object?> document,
  Map<String, Object?> views,
) {
  final flows = (document['flows'] as Map).cast<String, Object?>();
  List<Map<String, Object?>> steps(String id) =>
      ((flows[id] as Map)['steps'] as List)
          .cast<Map>()
          .map((step) => step.map((key, value) => MapEntry('$key', value)))
          .toList();

  Map<String, Object?> stepOf(String flowId, String stepId) =>
      steps(flowId).firstWhere(
        (entry) => entry['id'] == stepId,
        orElse: () => throw StateError('$flowId 缺少步骤 $stepId'),
      );

  final readMajor = stepOf(_pdfFlowId, 'readMajor');
  _expect(
    readMajor['op'] == 'storage_read' && readMajor['key'] == 'plan_major',
    'readMajor = $readMajor',
  );
  final readGrade = stepOf(_pdfFlowId, 'readGrade');
  _expect(
    readGrade['op'] == 'storage_read' && readGrade['key'] == 'plan_grade',
    'readGrade = $readGrade',
  );
  final gradeText = stepOf(_pdfFlowId, 'gradeText');
  _expect(gradeText['default'] == _gradeFallback, 'gradeText.default = ${gradeText['default']}');

  final saveGrade = stepOf('syncJwglxtFull', 'savePlanGrade');
  _expect(
    saveGrade['op'] == 'storage_write' && saveGrade['key'] == 'plan_grade',
    'savePlanGrade = $saveGrade',
  );

  // 插件存储按 pluginId 隔离、不按账号隔离：退出登录必须清掉学籍派生键。
  final removed = {
    for (final entry in steps('signOut').where(
      (entry) => entry['op'] == 'storage_remove',
    ))
      entry['key'] as String,
  };
  _expect(
    removed.containsAll({'plan_major', 'plan_grade'}),
    'signOut 清理键 = $removed',
  );

  final planSteps = steps(_planFlowId);
  final planRows = stepOf(_planFlowId, 'planRows');
  _expect(planRows['op'] == 'parse_tables', 'planRows.op = ${planRows['op']}');
  _expect(planRows['all'] == true, 'planRows 应一次收齐多张表');
  _expect(planRows['allowEmpty'] == true, 'planRows 应允许没有课程表');
  final columns = (planRows['columns'] as Map).cast<String, Object?>();
  for (final key in const [
    'courseCode',
    'courseName',
    'credit',
    'hours',
    'studyYear',
    'studyYearLabel',
  ]) {
    _expect(
      (stepOf(_planFlowId, 'normalizePlan')['fields'] as Map).containsKey(key),
      'normalizePlan 缺少字段 $key',
    );
  }
  _expect(
    columns.containsKey('courseCode') && columns.containsKey('courseName'),
    'planRows.columns = $columns',
  );
  final fields = (stepOf(_planFlowId, 'normalizePlan')['fields'] as Map)
      .cast<String, Object?>();
  final yearLabel = (fields['studyYearLabel'] as Map).cast<String, Object?>();
  _expect(
    (yearLabel['map'] as Map)['3'] == '第3学年',
    'studyYearLabel.map = ${yearLabel['map']}',
  );
  _expect(yearLabel['default'] == '未标学年', 'studyYearLabel 缺默认值');
  _expect(
    (fields['credit'] as Map)['type'] == 'double' &&
        (fields['credit'] as Map).containsKey('default'),
    'credit 字段需可空解析',
  );

  final split = stepOf(_planFlowId, 'splitWithCredit');
  final splitMissing = stepOf(_planFlowId, 'splitMissingCredit');
  _expect(
    split['op'] == 'filter_list' && split['notEmpty'] == true,
    'splitWithCredit = $split',
  );
  _expect(
    splitMissing['op'] == 'filter_list' && splitMissing['notEmpty'] == false,
    'splitMissingCredit = $splitMissing',
  );
  final sum = stepOf(_planFlowId, 'sumPlanCredits');
  _expect(
    sum['op'] == 'credit_summary' &&
        sum['saveRequiredTotalAs'] == 'planTotalCredits',
    'sumPlanCredits = $sum',
  );

  final emitted = {
    for (final entry in planSteps.where((step) => step['op'] == 'emit'))
      entry['saveAs'] as String,
  };
  _expect(
    emitted.containsAll({
      'planMajorText',
      'planGradeText',
      'planCourses',
      'planCoursesIncomplete',
      'planCourseCount',
      'planIncompleteCount',
      'planTotalCredits',
      'planTotalCreditsText',
    }),
    'plan emit 输出 = $emitted',
  );

  final planScope = jsonEncode({
    'loadAcademicPlan': flows['loadAcademicPlan'],
    'loadPlanPdf': flows['loadPlanPdf'],
  });
  for (final hardcoded in const ['软件工程', '计算机科学', '2024级', '2023级']) {
    _expect(!planScope.contains(hardcoded), '培养方案流程里出现了硬编码「$hardcoded」');
  }

  final pages = (views['pages'] as Map).cast<String, Object?>();
  final plan = (pages['plan'] as Map).cast<String, Object?>();
  final actions = (plan['actions'] as Map).cast<String, Object?>();
  _expect(actions['refreshPlan'] == _planFlowId, 'refreshPlan = ${actions['refreshPlan']}');
  _expect(actions['refreshPlanPdf'] == _pdfFlowId, 'refreshPlanPdf = ${actions['refreshPlanPdf']}');
  _expect(plan['onLoad'] == 'refreshPlan', 'plan.onLoad = ${plan['onLoad']}');
  final routes = (plan['routes'] as Map).cast<String, Object?>();
  _expect(routes['back'] == 'jwPortal', 'plan.routes.back = ${routes['back']}');
  final portalRoutes = ((pages['jwPortal'] as Map)['routes'] as Map)
      .cast<String, Object?>();
  _expect(portalRoutes['openPlan'] == 'plan', 'jwPortal 缺少 openPlan 路由');

  final root = (plan['root'] as Map).cast<String, Object?>();
  final children = (root['children'] as List).cast<Map>();
  final grouped = children.firstWhere(
    (node) => node['type'] == 'groupedCollection',
    orElse: () => throw StateError('plan 页缺少 groupedCollection'),
  );
  _expect(grouped['bind'] == 'planCourses', 'grouped.bind = ${grouped['bind']}');
  _expect(grouped['sumField'] == 'credit', 'grouped.sumField = ${grouped['sumField']}');
  final dimension = ((grouped['dimensions'] as List).first as Map).cast<String, Object?>();
  _expect(
    dimension['field'] == 'studyYearLabel',
    'grouped.dimension = ${dimension['field']}',
  );
  final order = (dimension['order'] as List).cast<String>();
  _expect(
    order.first == '第1学年' && order.last == '未标学年',
    'grouped.dimension.order = $order',
  );
  final incompleteList = children.firstWhere(
    (node) => node['bind'] == 'planCoursesIncomplete',
    orElse: () => throw StateError('plan 页缺少缺学分兜底列表'),
  );
  _expect(incompleteList['hideWhenEmpty'] == true, '兜底列表缺少 hideWhenEmpty');
  final pdfCards = children.firstWhere(
    (node) => node['bind'] == 'planPdfCards',
    orElse: () => throw StateError('plan 页缺少 PDF 结果卡'),
  );
  _expect(pdfCards['hideWhenEmpty'] == true, 'planPdfCards 缺少 hideWhenEmpty');
  final planPageJson = jsonEncode(plan);
  for (final hardcoded in const ['软件工程', '计算机科学', '2024级']) {
    _expect(!planPageJson.contains(hardcoded), '培养方案页出现了硬编码「$hardcoded」');
  }
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required _SyntheticTransport transport,
  Map<String, String> storage = const {},
}) async {
  final pluginStorage = MemoryPluginStorage();
  for (final entry in storage.entries) {
    await pluginStorage.write(_pluginId, entry.key, entry.value);
  }
  final broker = HostBroker(
    transport: transport,
    storage: pluginStorage,
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(
          capability: PluginCapability.networkRequest,
          origins: ['https://jwxt.swust.edu.cn'],
        ),
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
  );
  return result.outputs;
}

Future<void> _expectFailure(
  DeclarativeFlow flow,
  String name, {
  required _SyntheticTransport transport,
  required String code,
}) async {
  try {
    await _run(flow, transport: transport);
  } on PluginFailure catch (failure) {
    _expect(failure.code == code, '$name 错误码 = ${failure.code}');
    return;
  }
  throw StateError('$name 未失败');
}

class _SyntheticTransport implements NetworkTransport {
  _SyntheticTransport({required this.pageHtml, Uint8List? pdfBytes})
    : pdfBytes = pdfBytes ?? _syntheticPdf();

  final String pageHtml;
  final Uint8List pdfBytes;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    if (request.url.path.contains('xsxyqk_cxXsxyqkIndex')) {
      return TransportResponse(
        status: 200,
        body: pageHtml,
        headers: const {'content-type': 'text/html; charset=utf-8'},
        finalUri: request.url,
      );
    }
    if (request.url.path.endsWith('.pdf')) {
      return TransportResponse(
        status: 200,
        body: '',
        bodyBytes: pdfBytes,
        headers: const {'content-type': 'application/pdf'},
        finalUri: request.url,
      );
    }
    throw StateError('unexpected request ${request.url}');
  }
}

String _planPageHtml = _tablePage([
  [
    ['已修', 'CS123456', '高等数学A[1]', '64', '必修', '4.0', '学科基础', '90', '4.0', '85', '否', '1'],
  ],
  [
    ['未修', 'CS223457', '数据结构', '48', '限选', '3.5', '专业核心', '', '', '', '否', '3'],
  ],
  [
    ['未修', 'CS323458', '通识选修示例', '32', '任选', '2.0', '通识', '', '', '', '否', ''],
    ['未修', 'CS423459', '学分缺失示例', '16', '任选', '', '通识', '', '', '', '否', '2'],
  ],
]);

String _pdfPageHtml =
    '<html><body><a href="/attachment/plan-2024.pdf">培养方案 PDF</a></body></html>';

String _tablePage(List<List<List<String>>> tables) {
  final buffer = StringBuffer('<html><body>');
  for (final rows in tables) {
    buffer.write('<table class="table text-center"><thead><tr>');
    for (final header in _planHeaders) {
      buffer.write('<th>$header</th>');
    }
    buffer.write('</tr></thead><tbody>');
    for (final row in rows) {
      buffer.write('<tr>');
      for (final cell in row) {
        buffer.write('<td>$cell</td>');
      }
      buffer.write('</tr>');
    }
    buffer.write('</tbody></table>');
  }
  buffer.write('</body></html>');
  return buffer.toString();
}

List<String> _lines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// 宿主 `match_records` 契约的参考实现：按页匹配命名组，逐条收敛与去重。
///
/// [documentScope] 为 true 时把所有页拼成一段再匹配，用来复现「文档级
/// 学位课门控会误标」的问题。
List<Map<String, Object?>> _parsePlanRecordsReference(
  List<String> pages, {
  bool documentScope = false,
}) {
  final pattern = RegExp(
    r'(?<code>\b[A-Z]{2,4}\d{5,7}\b)(?<name>[^\n]{0,360}?)'
    r'(?<credit>[0-9]{1,2}(?:\.[0-9]{1,2})?)\s+(?<hours>[0-9]{1,3})\s+'
    r'(?<theory>[0-9]{1,3})\s+(?<practice>[0-9]{1,3})\s+'
    r'(?<semester>1[0-2]|[1-9])(?:[ \t]*(?<degree>★|√|是))?[ \t]*(?:\n|$)',
  );
  final scopes = documentScope ? [pages.join('\n')] : pages;
  final seen = <String>{};
  final records = <Map<String, Object?>>[];
  for (final scope in scopes) {
    final degreeColumn = scope.replaceAll(RegExp(r'\s+'), '').contains('学位课');
    for (final match in pattern.allMatches(scope)) {
      final name = match.namedGroup('name')!.trim().split('\n').first.trim();
      if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(name) || name.length > 65) {
        continue;
      }
      final hours = int.parse(match.namedGroup('hours')!);
      if (hours !=
          int.parse(match.namedGroup('theory')!) +
              int.parse(match.namedGroup('practice')!)) {
        continue;
      }
      final code = match.namedGroup('code')!;
      final semester = int.parse(match.namedGroup('semester')!);
      if (!seen.add('$code|$semester|$name')) continue;
      records.add({
        'code': code,
        'name': name,
        'credit': double.parse(match.namedGroup('credit')!),
        'hours': hours,
        'semester': semester,
        'isDegree': degreeColumn && match.namedGroup('degree') != null
            ? true
            : null,
      });
    }
  }
  return records;
}

/// 现场生成含中文的合成 PDF（Type0 + ToUnicode，纯测试文本）。
Uint8List _syntheticPdf({
  List<List<String>> pages = const [
    ['培养方案 2024级 软件工程专业', 'CS123456 Software Engineering'],
  ],
}) {
  final buffer = StringBuffer('%PDF-1.7\n');
  final offsets = <MapEntry<int, int>>[];
  void writeObject(int number, String body) {
    offsets.add(MapEntry(number, buffer.length));
    buffer
      ..write('$number 0 obj\n')
      ..write(body)
      ..write('\nendobj\n');
  }

  final cids = <int, int>{};
  int cidFor(int rune) => cids.putIfAbsent(rune, () => cids.length + 1);

  final pageContents = <String>[];
  for (final lines in pages) {
    final content = StringBuffer();
    if (lines.isNotEmpty) {
      content.write('BT /F1 12 Tf 72 780 Td\n');
      for (final line in lines) {
        final hex = StringBuffer();
        for (final rune in line.runes) {
          hex.write(cidFor(rune).toRadixString(16).padLeft(4, '0'));
        }
        content.write('<${hex.toString().toUpperCase()}> Tj 0 -16 Td\n');
      }
      content.write('ET');
    }
    pageContents.add(content.toString());
  }

  writeObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
  writeObject(
    3,
    '<< /Type /Font /Subtype /Type0 /BaseFont /SyntheticCJK '
    '/Encoding /Identity-H /DescendantFonts [4 0 R] /ToUnicode 5 0 R >>',
  );
  writeObject(
    4,
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /SyntheticCJK '
    '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
    '/Supplement 0 >> /FontDescriptor 6 0 R /DW 1000 >>',
  );
  writeObject(
    6,
    '<< /Type /FontDescriptor /FontName /SyntheticCJK /Flags 4 '
    '/FontBBox [0 -200 1000 900] /ItalicAngle 0 /Ascent 900 /Descent -200 '
    '/CapHeight 900 /StemV 80 >>',
  );

  final cmap = StringBuffer()
    ..write('/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n')
    ..write(
      '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) '
      '/Supplement 0 >> def\n',
    )
    ..write('/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n')
    ..write('1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n');
  final mappings = [
    for (final entry in cids.entries)
      '<${entry.value.toRadixString(16).padLeft(4, '0')}> '
          '<${_utf16Hex(entry.key)}>',
  ];
  for (var start = 0; start < mappings.length; start += 100) {
    final chunk = mappings.sublist(
      start,
      start + 100 > mappings.length ? mappings.length : start + 100,
    );
    cmap
      ..write('${chunk.length} beginbfchar\n')
      ..write(chunk.join('\n'))
      ..write('\nendbfchar\n');
  }
  cmap.write(
    'endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend',
  );
  writeObject(5, '<< /Length ${cmap.length} >>\nstream\n$cmap\nendstream');

  final kids = <String>[];
  for (var index = 0; index < pageContents.length; index++) {
    final pageNumber = 7 + index * 2;
    final contentNumber = pageNumber + 1;
    kids.add('$pageNumber 0 R');
    writeObject(
      pageNumber,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 3 0 R >> >> '
      '/Contents $contentNumber 0 R >>',
    );
    final stream = pageContents[index];
    writeObject(
      contentNumber,
      '<< /Length ${stream.length} >>\nstream\n$stream\nendstream',
    );
  }
  writeObject(
    2,
    '<< /Type /Pages /Kids [${kids.join(' ')}] /Count ${pages.length} >>',
  );

  final xref = buffer.length;
  final total = 6 + pages.length * 2 + 1;
  buffer.write('xref\n0 $total\n0000000000 65535 f \n');
  for (final entry in offsets..sort((a, b) => a.key.compareTo(b.key))) {
    buffer.write('${entry.value.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size $total /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  return Uint8List.fromList(latin1.encode(buffer.toString()));
}

String _utf16Hex(int rune) {
  if (rune <= 0xFFFF) {
    return rune.toRadixString(16).padLeft(4, '0').toUpperCase();
  }
  final value = rune - 0x10000;
  final high = 0xD800 + (value >> 10);
  final low = 0xDC00 + (value & 0x3FF);
  final text =
      '${high.toRadixString(16).padLeft(4, '0')}'
      '${low.toRadixString(16).padLeft(4, '0')}';
  return text.toUpperCase();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
