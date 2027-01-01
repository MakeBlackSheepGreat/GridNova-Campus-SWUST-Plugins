// 0.1.52 后端验证：培养方案同学期原序、学分去尾零、重复组明细与待核对，
// 考试卡角标数据（dayTone/hasStart/hasEnd/地点行守卫），通识选修是否修满。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_52_flows.dart <0.1.52-dir>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('0.1.52 后端验证不应发起网络请求');
  }
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
}) async {
  final broker = HostBroker(
    transport: _NoTransport(),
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
    initialVars: vars,
  );
  return result.outputs;
}

Map<String, dynamic> _readJson(Directory dir, String name) {
  final text = File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync();
  return jsonDecode(text) as Map<String, dynamic>;
}

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

/// 与 `loadPlanPdf` 的 normalize 输出同形；同学期同课号同名（含全角/空格差异）合并。
List<Map<String, Object?>> _planCourses() => [
  {
    'courseCode': 'EN1',
    'courseName': '大学英语',
    'credit': 4.0,
    'hours': 64,
    'semester': 1,
    'isDegree': false,
  },
  {
    'courseCode': 'CS1',
    'courseName': '高等数学',
    'credit': 5.0,
    'hours': 80,
    'semester': 1,
    'isDegree': true,
  },
  {
    'courseCode': 'CS1',
    'courseName': '高 等 数 学',
    'credit': 5.0,
    'hours': 80,
    'semester': 1,
    'isDegree': true,
  },
  {
    'courseCode': 'MA2',
    'courseName': '线性代数',
    'credit': 3.0,
    'hours': null,
    'semester': 1,
    'isDegree': false,
  },
  {
    'courseCode': 'CS3',
    'courseName': '数据结构',
    'credit': 3.5,
    'hours': 56,
    'semester': 2,
    'isDegree': true,
  },
];

Map<String, Object?> _planStateVars({
  List<Map<String, Object?>>? rows,
  Object? college = '合成学院',
  Object? version = '2024',
  Object? issue,
  num? totalCredits = 20.5,
}) => {
  'planCourses': const <Object?>[],
  'planCourseRows': rows ?? _planCourses(),
  'planMajorText': '合成专业',
  'planCollegeText': college,
  'planVersionText': version,
  'planIssueText': issue,
  'planFetchedAtText': '已缓存',
  'planTotalCredits': totalCredits,
};

List<String> _names(List<Map> groups, String field) => [
  for (final row in groups) '${row[field]}',
];

void _expectPlanGroups(
  List<Map> groups, {
  required String label,
}) {
  _expect(groups.length == 4, '$label 分组数 = ${groups.length}');
  // 基准 `_SemesterBlock` 的 groups 是插入序：大学英语在文档里排在高数前，
  // 旧版按 courseName 升序会把它排到「高等数学」后面，这里断言原序保留。
  _expect(
    _names(groups, 'courseName52').join('|') == '大学英语|高等数学|线性代数|数据结构',
    '$label 同学期原序 = ${_names(groups, 'courseName52')}',
  );
  final math = groups.firstWhere((row) => row['courseName52'] == '高等数学');
  _expect(math['groupCount52'] == 2, '$label 高数合并条数 = ${math['groupCount52']}');
  _expect(math['creditText52'] == '5', '$label 高数首行学分 = ${math['creditText52']}');
  _expect(
    math['creditSumText52'] == '10',
    '$label 高数学分去尾零 = ${math['creditSumText52']}',
  );
  _expect(
    math['hoursSumText52'] == '160',
    '$label 高数学时去尾零 = ${math['hoursSumText52']}',
  );
  _expect(math['hasHours52'] == true, '$label 高数应为有学时');
  _expect(
    math['courseDetailText52'] == '原表 2 条 · 10 学分（160 学时）',
    '$label 高数明细 = ${math['courseDetailText52']}',
  );
  _expect(math['needsReview52'] == true, '$label 高数应为待核对');
  _expect(math['reviewText52'] == '待核对', '$label 高数待核对文案 = ${math['reviewText52']}');
  _expect(math['rawCountText52'] == '原表 2 条', '$label 高数原表条数 = ${math['rawCountText52']}');

  final linear = groups.firstWhere((row) => row['courseName52'] == '线性代数');
  _expect(linear['groupCount52'] == 1, '$label 线代条数 = ${linear['groupCount52']}');
  _expect(linear['creditSumText52'] == '3', '$label 线代学分 = ${linear['creditSumText52']}');
  _expect(linear['hasHours52'] == false, '$label 线代无学时');
  _expect(
    linear['hoursSumText52'] == '0',
    '$label 线代学时合计 = ${linear['hoursSumText52']}',
  );
  _expect(
    linear['courseDetailNoHoursText52'] == '原表 1 条 · 3 学分',
    '$label 线代无学时明细 = ${linear['courseDetailNoHoursText52']}',
  );
  _expect(linear['needsReview52'] == false, '$label 线代不应待核对');

  _expect(
    groups.first['semesterTitle52'] == '第1学期',
    '$label 首组学期 = ${groups.first['semesterTitle52']}',
  );
  _expect(groups.first['semesterSort52'] == 1, '$label 首组学期序 = ${groups.first['semesterSort52']}');
  _expect(groups.last['semesterSort52'] == 2, '$label 末组学期序 = ${groups.last['semesterSort52']}');
}

void _expectExamDoc(Map<String, dynamic> flows) {
  final steps = ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps'] as List;
  final inputs = {
    for (final step in steps.cast<Map>())
      if (step['op'] == 'emit' && step['id'] != null)
        '${step['id']}': '${step['input']}',
  };
  _expect(inputs['e108'] == 'examOngoing52', 'e108 输入 = ${inputs['e108']}');
  _expect(inputs['e109'] == 'examUpcoming52', 'e109 输入 = ${inputs['e109']}');
  _expect(inputs['e110'] == 'examPending52', 'e110 输入 = ${inputs['e110']}');
  _expect(inputs['e111'] == 'examFinished52', 'e111 输入 = ${inputs['e111']}');
  _expect(
    steps.any((step) => step['id'] == 'examBadge52Ongoing'),
    'refreshAcademics 缺少 examBadge52Ongoing',
  );
}

void _expectPlanDoc(Map<String, dynamic> flows) {
  final pdfSteps = ((flows['flows'] as Map)['loadPlanPdf'] as Map)['steps'] as List;
  final group = pdfSteps.cast<Map>().firstWhere((step) => step['id'] == 'planGroups48');
  final sums = (group['sumFields'] as Map).cast<String, dynamic>();
  _expect(sums['hours'] == 'hoursSum', 'loadPlanPdf 未汇总 hours：$sums');
  for (final stepId in const ['planGroupsFlat48', 'planGroupsSort48']) {
    _expect(
      pdfSteps.any((step) => step['id'] == stepId),
      'loadPlanPdf 缺少 $stepId',
    );
  }
  for (final flowId in const ['refreshPlanState', 'loadPlanPdf']) {
    final steps = ((flows['flows'] as Map)[flowId] as Map)['steps'] as List;
    final sortStep = steps.cast<Map>().firstWhere(
      (step) => step['op'] == 'sort_list' &&
          (step['keys'] as List).any((key) => key['field'] == 'semesterSort52'),
    );
    final keys = (sortStep['keys'] as List).cast<Map>();
    _expect(keys.length == 1, '$flowId 方案排序键 = $keys');
    _expect(
      keys.single['field'] == 'semesterSort52',
      '$flowId 方案排序字段 = ${keys.single['field']}',
    );
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_52_flows.dart <0.1.52-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.52', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.any((feature) => feature.contains('培养方案原序与考试角标')),
    'features 缺少本轮标签：$features',
  );
  stdout.writeln('OK 声明：版本 0.1.52、hostRange 1.6.0、features ≤ 20');

  // 全流程解析：任一 flow 的步骤字段写错都会在这里当场失败。
  final flowIds = [
    for (final key in (flows['flows'] as Map).keys) '$key',
  ];
  for (final flowId in flowIds) {
    DeclarativeFlow.fromDocument(flows, flowId);
  }
  _expect(flowIds.length >= 30, '流程数 = ${flowIds.length}');
  stdout.writeln('OK 全流程解析：${flowIds.length} 条 flow 均可被宿主解析');

  // ── 培养方案：同学期原序、去尾零、重复组明细、待核对 ──
  final state = DeclarativeFlow.fromDocument(flows, 'refreshPlanState');
  final stateRun = await _run(state, vars: _planStateVars());
  final groups = (stateRun['planGroupedCourses'] as List).cast<Map>();
  _expectPlanGroups(groups, label: 'refreshPlanState');
  _expect(stateRun['planCourseRowCount'] == 5, '行数 = ${stateRun['planCourseRowCount']}');
  _expect(stateRun['planGroupedCount'] == 4, '合并后组数 = ${stateRun['planGroupedCount']}');
  _expect(
    stateRun['planTotalCreditsText'] == '20.5',
    '总学分 = ${stateRun['planTotalCreditsText']}',
  );
  _expect(stateRun['planCollegeText'] == '合成学院', '学院 = ${stateRun['planCollegeText']}');
  _expect(stateRun['planVersionText'] == '2024', '版本 = ${stateRun['planVersionText']}');
  _expect(stateRun['planIssueText'] == '', '空 issue 应给空串：${stateRun['planIssueText']}');
  _expect(
    stateRun['planIssueText'] is String,
    'planIssueText 类型 = ${stateRun['planIssueText'].runtimeType}',
  );
  stdout.writeln(
    'OK 培养方案快照：同学期保留原表顺序（大学英语在高数前）、'
    '3.0→3 / 10.0→10 / 160 去尾零、重复组「原表 2 条 · 10 学分（160 学时）」+ 待核对',
  );

  final fallbackRun = await _run(
    state,
    vars: _planStateVars(college: null, version: null, issue: null, totalCredits: null),
  );
  _expect(fallbackRun['planIssueText'] == '', '缺 issue 时应为空串');
  _expect(fallbackRun['planCollegeText'] == '', '缺学院时应为空串：${fallbackRun['planCollegeText']}');
  _expect(fallbackRun['planVersionText'] == '', '缺版本时应为空串：${fallbackRun['planVersionText']}');
  _expect(
    fallbackRun['planCollegeText'] is String && fallbackRun['planVersionText'] is String,
    '缺学院/版本时仍须是 String（供 varNotEquals "" 判空）',
  );
  _expect(fallbackRun['planTotalCreditsText'] == '—', '缺总学分 = ${fallbackRun['planTotalCreditsText']}');
  stdout.writeln('OK 头卡兜底：缺学院/版本/issue 时给空串（恒 String），总学分缺失回退「—」');

  // ── PDF 生成链：同一套分组字段，不能只有快照口径 ──
  final pdfSteps = ((flows['flows'] as Map)['loadPlanPdf'] as Map)['steps'] as List;
  const pickedIds = {
    'planGroups48',
    'planGroupsFlat48',
    'planGroupsSort48',
    'planGroupsCount48',
    'planTotalText48',
    'e48Groups',
    'e48GroupCount',
    'e48TotalText',
  };
  final picked = [
    for (final step in pdfSteps.cast<Map>())
      if (pickedIds.contains(step['id'])) step,
  ];
  final pdfFlow = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'planGroups': {'id': 'planGroups', 'steps': picked},
    },
  }, 'planGroups');
  final pdfRun = await _run(pdfFlow, vars: {
    'planPdfCourses': [
      for (final row in _planCourses())
        {
          ...row,
          'semesterLabel': row['semester'] == null ? null : '第${row['semester']}学期',
        },
    ],
    'planPdfTotalCredits': 20.5,
  });
  final pdfGroups = (pdfRun['planGroupedCourses'] as List).cast<Map>();
  _expectPlanGroups(pdfGroups, label: 'loadPlanPdf');
  _expect(pdfRun['planGroupedCount'] == 4, 'PDF 组数 = ${pdfRun['planGroupedCount']}');
  _expect(
    pdfRun['planTotalCreditsText'] == '20.5',
    'PDF 总学分 = ${pdfRun['planTotalCreditsText']}',
  );
  _expectPlanDoc(flows);
  stdout.writeln(
    'OK PDF 生成链：与快照同一套 52 字段与排序键，hours 汇总已接进 group_rows',
  );

  // ── 考试角标：data 充足时 warning/neutral、有开始/结束时间、地点行守卫 ──
  final examSteps = ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps'] as List;
  final badgeStep = examSteps
      .cast<Map>()
      .firstWhere((step) => step['id'] == 'examBadge52Ongoing');
  final examFlow = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'examBadge': {
        'id': 'examBadge',
        'steps': [
          badgeStep,
          {
            'id': 'e52BadgeMini',
            'op': 'emit',
            'input': 'examOngoing52',
            'saveAs': 'examOngoing52',
          },
        ],
      },
    },
  }, 'examBadge');
  final examRun = await _run(examFlow, vars: {
    'examOngoing': [
      {
        'courseName': '线性代数',
        'dateShort': '12/14',
        'dateFull': '12月14日',
        'dateIso': '2026-12-14',
        'weekdayName': '周一',
        'weekText': '第15周',
        'semesterName': '2026-2027-1',
        'startTime': '10:00',
        'endTime': '11:30',
        'timeRange': '10:00 - 11:30',
        'location': '东1-101',
        'seatNo': '12',
        'locationLine': '东1-101 · 座位 12',
        'dayText': '1 天后',
        'phase': 'upcoming',
        'phaseLabel': '即将开始',
        'startsAtIso': '2026-12-14T10:00:00.000',
        'examBatch': '',
        'isNext': false,
      },
      {
        'courseName': '大学物理',
        'dateShort': '12/14',
        'dayText': '',
        'phase': 'pending',
        'phaseLabel': '时间待确认',
        'startsAtIso': '',
        'endTime': '',
        'timeRange': '',
        'location': '',
        'seatNo': '',
        'locationLine': '',
        'examBatch': '',
        'isNext': false,
      },
      {
        'courseName': '概率论',
        'dateShort': '12/01',
        'dayText': '',
        'phase': 'finished',
        'phaseLabel': '已结束',
        'startsAtIso': '2026-12-01T09:00:00.000',
        'startTime': '09:00',
        'endTime': '10:00',
        'timeRange': '09:00 - 10:00',
        'location': '西2-201',
        'seatNo': '',
        'locationLine': '西2-201',
        'examBatch': '第一批',
        'isNext': false,
      },
      {
        'courseName': '数据结构',
        'dateShort': '12/18',
        'dayText': '5 天后',
        'phase': 'upcoming',
        'startsAtIso': '2026-12-18T09:00:00.000',
        'startTime': '09:00',
        'endTime': '',
        'timeRange': '09:00',
        'location': '',
        'seatNo': '7',
        'locationLine': '座位 7',
        'examBatch': '',
        'isNext': false,
      },
      {
        // 只有结束时间、没有开始时间：v5.1.1 仍按「时间待定」，hasEnd52 必须为 false。
        'courseName': '离散数学',
        'dateShort': '12/20',
        'dayText': '',
        'phase': 'pending',
        'startsAtIso': '',
        'startTime': '',
        'endTime': '11:00',
        'timeRange': '',
        'location': '',
        'seatNo': '',
        'locationLine': '',
        'examBatch': '',
        'isNext': false,
      },
    ],
  });
  final badgeRows = (examRun['examOngoing52'] as List).cast<Map>();
  _expect(badgeRows.length == 5, '角标行数 = ${badgeRows.length}');
  final soon = badgeRows[0];
  _expect(soon['courseName'] == '线性代数', '行字段丢失：$soon');
  _expect(soon['dateShort'] == '12/14', 'dateShort 丢失：$soon');
  _expect(soon['dayText'] == '1 天后', 'dayText = ${soon['dayText']}');
  _expect(soon['dayTone52'] == 'warning', '1 天后 tone = ${soon['dayTone52']}');
  _expect(soon['startMark52'] != '', '1 天后 startMark 为空');
  _expect(soon['endMark52'] != '', '1 天后 endMark 为空');
  _expect(soon['examBatchText52'] == '', '空批次 = ${soon['examBatchText52']}');
  _expect(soon['locationText52'] == '东1-101', '地点 = ${soon['locationText52']}');
  _expect(soon['placeLineText52'] == '东1-101 · 座位 12', '地点行 = ${soon['placeLineText52']}');
  _expect(soon['timeRange'] == '10:00 - 11:30', '时间区间 = ${soon['timeRange']}');
  final pending = badgeRows[1];
  _expect(pending['dayText'] == '', '待确认 dayText 应为空：${pending['dayText']}');
  _expect(pending['dayTone52'] == 'neutral', '待确认 tone = ${pending['dayTone52']}');
  _expect(pending['startMark52'] == '', '待确认 startMark = ${pending['startMark52']}');
  _expect(pending['endMark52'] == '', '待确认 endMark = ${pending['endMark52']}');
  _expect(pending['locationText52'] == '', '待确认地点 = ${pending['locationText52']}');
  final finished = badgeRows[2];
  _expect(finished['dayTone52'] == 'neutral', '已结束 tone = ${finished['dayTone52']}');
  _expect(finished['examBatchText52'] == '第一批', '批次 = ${finished['examBatchText52']}');
  _expect(finished['placeLineText52'] == '西2-201', '已结束地点行 = ${finished['placeLineText52']}');
  final later = badgeRows[3];
  _expect(later['dayTone52'] == 'neutral', '5 天后 tone = ${later['dayTone52']}');
  _expect(later['startMark52'] != '', '只有开始时间 startMark 为空');
  _expect(later['endMark52'] == '', '只有开始时间 endMark = ${later['endMark52']}');
  _expect(later['locationText52'] == '', '无地点 = ${later['locationText52']}');
  _expect(later['placeLineText52'] == '座位 7', '无地点时地点行原文 = ${later['placeLineText52']}');
  final endOnly = badgeRows[4];
  _expect(endOnly['startMark52'] == '', '只有结束时间 startMark = ${endOnly['startMark52']}');
  _expect(endOnly['endMark52'] == '', '只有结束时间 endMark = ${endOnly['endMark52']}');
  _expectExamDoc(flows);
  stdout.writeln(
    'OK 考试角标：1 天后→warning、5 天后与待确认/已结束→neutral、'
    'dayText 空可隐藏空角标、startMark/endMark 支撑三分支时间文案、地点行有独立守卫',
  );

  // ── 学分：通识要求是否全部满足 + 要求行去尾零文本 ──
  final credit = DeclarativeFlow.fromDocument(flows, 'refreshCredit');
  final creditBase = {
    'planMajorText': '',
    'planGradeLabel': '',
    'planPdfTotalCredits': 0.0,
    'planRequirementActiveCount': 2,
    'planRequirementsActive': [
      {
        'id': 'r1',
        'name': '通识课',
        'requiredCredit': 4.0,
        'earnedCredit': 3.0,
        'status': 'progress',
        'passed': false,
      },
      {
        'id': 'r2',
        'name': '专业核心',
        'requiredCredit': 12.0,
        'earnedCredit': null,
        'status': 'unverified',
        'passed': false,
      },
    ],
  };
  final satisfied = await _run(credit, vars: {
    ...creditBase,
    'planCourses': [
      {'courseName': '国家安全教育', 'credit': 1.0, 'completed': true},
      {'courseName': '美育鉴赏', 'credit': 2.0, 'completed': true},
      {'courseName': '通识导论', 'credit': 2.0, 'completed': true},
    ],
  });
  _expect(
    satisfied['generalAllSatisfied'] == true,
    '三项都满足 generalAllSatisfied = ${satisfied['generalAllSatisfied']}',
  );
  _expect(satisfied['generalUnmetCount'] == 0, '未满足数 = ${satisfied['generalUnmetCount']}');
  final unmet = await _run(credit, vars: {
    ...creditBase,
    'planCourses': const <Object?>[],
  });
  _expect(
    unmet['generalAllSatisfied'] == false,
    '空课程 generalAllSatisfied = ${unmet['generalAllSatisfied']}',
  );
  _expect(unmet['generalUnmetCount'] == 3, '空课程未满足数 = ${unmet['generalUnmetCount']}');
  final reqRows = (satisfied['planRequirementsView'] as List).cast<Map>();
  _expect(reqRows.length == 2, 'planRequirementsView = ${reqRows.length}');
  _expect(reqRows[0]['earnedCreditText52'] == '3', '要求行已修 = ${reqRows[0]['earnedCreditText52']}');
  _expect(reqRows[0]['requiredCreditText52'] == '4', '要求行要求 = ${reqRows[0]['requiredCreditText52']}');
  _expect(reqRows[1]['earnedCreditText52'] == '—', '缺失已修 = ${reqRows[1]['earnedCreditText52']}');
  _expect(reqRows[1]['status48'] == 'unverified', '待核实状态 = ${reqRows[1]['status48']}');
  stdout.writeln(
    'OK 学分页：generalAllSatisfied/generalUnmetCount 随课程变化，'
    '要求行 3.0→3 / 缺失→「—」',
  );

  stdout.writeln('ALL PASS 0.1.52 后端：方案原序 / 去尾零 / 重复组明细与待核对 / 考试角标 / 通识满足');
}
