// 0.1.52 UI 视图补丁独立回归（真实 DeclarativeFlow 输出 + 类型化 ViewNode 渲染模拟）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_52_ui_views.dart <0.1.52目录> [0.1.51基线目录]
//
// 只用合成数据，0 网络、0 设备、不改写产物目录（幂等检查在系统临时目录进行）。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const Set<String> _targetPages = {'academics', 'credit', 'plan'};
const String _generalHint = '教务系统不返回通识课分类';
const String _planEmptyTitle = '尚未获取培养方案 PDF';
const String _planEmptyDesc = '登录后执行全量同步，应用会自动从教务系统下载并解析你的培养方案。';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('UI 验证不应发起网络请求：${request.url}');
  }
}

class _Rendered {
  final List<String> texts = [];
  final List<String> badges = [];
  final List<String> tags = [];
  final List<String> icons = [];
  final List<String> buttons = [];

  List<String> get labels => [...texts, ...badges, ...tags, ...buttons];
  String get joined => labels.join('|');
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_52_ui_views.dart <0.1.52-dir> [0.1.51-baseline-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  if (!dir.existsSync()) {
    stderr.writeln('目录不存在：${dir.path}');
    exitCode = 66;
    return;
  }

  final viewsRaw = _readJson(dir, 'views.json');
  final flowsRaw = _readJson(dir, 'flows.json');
  final manifestRaw = _readJson(dir, 'manifest.json');
  _expect(
    manifestRaw['version'] == '0.1.52',
    'manifest.version 应为 0.1.52，实际 ${manifestRaw['version']}',
  );
  _expect(
    manifestRaw['hostRange'] == '>=1.6.0 <2.0.0',
    '0.1.52 hostRange 必须与宿主协议 1.6.0 同步（>=1.6.0 <2.0.0），实际 ${manifestRaw['hostRange']}',
  );
  final parsed = DeclarativeViews.parse(viewsRaw);
  for (final id in _targetPages) {
    _expect(parsed.page(id) != null, '$id 页解析失败');
  }
  _expect(parsed.pageIds.length == 9, '页面数量应为 9，实际 ${parsed.pageIds.length}');

  if (args.length == 2) {
    final baseDir = Directory(args[1]);
    if (baseDir.existsSync()) {
      final baseViews = _readJson(baseDir, 'views.json');
      _expect(
        _nonTargetPagesEqual(viewsRaw, baseViews),
        '视图补丁不得改写 academics / credit / plan 之外的页面',
      );
    } else {
      stderr.writeln('提示：基线目录不存在，跳过跨版本非目标页对比：${baseDir.path}');
    }
  }

  final tmp = Directory.systemTemp.createTempSync('gn52_views_idem_');
  try {
    for (final name in ['views.json', 'flows.json']) {
      final text = File(
        '${dir.path}${Platform.pathSeparator}$name',
      ).readAsStringSync();
      File(
        '${tmp.path}${Platform.pathSeparator}$name',
      ).writeAsStringSync(text, flush: true);
    }
    final once = File(
      '${tmp.path}${Platform.pathSeparator}views.json',
    ).readAsStringSync();
    final py = Platform.isWindows ? 'python' : 'python3';
    final script = File(
      Platform.script.toFilePath(),
    ).parent.uri.resolve('patch_v2_0_1_52_views.py');
    final proc = await Process.run(py, [
      script.toFilePath(),
      '--target',
      tmp.path,
    ]);
    _expect(proc.exitCode == 0, '幂等复跑补丁失败：${proc.stderr}');
    final twice = File(
      '${tmp.path}${Platform.pathSeparator}views.json',
    ).readAsStringSync();
    _expect(once == twice, '补丁必须原地幂等');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('OK 视图 schema 解析、页面边界、补丁原地幂等通过');

  final academics = parsed.page('academics')!;
  final credit = parsed.page('credit')!;
  final plan = parsed.page('plan')!;

  for (final page in [academics, credit, plan]) {
    for (final row in _nodesOfType<V2RowSpec>(page.root)) {
      _expect(
        row.flex.isEmpty || row.flex.length == row.children.length,
        '${page.id} 存在 flex 长度与 children 不等的 Row：${row.flex} vs ${row.children.length}',
      );
    }
  }

  final transport = _NoTransport();
  Future<Map<String, Object>> runFlow(
    String flowId,
    Map<String, Object?> vars,
  ) async {
    final flow = DeclarativeFlow.fromDocument(flowsRaw, flowId);
    final result = await flow.run(
      broker: HostBroker(
        transport: transport,
        storage: MemoryPluginStorage(),
        grants: {
          _pluginId: PluginGrant.fromApprovedPermissions(const [
            PermissionRequest(capability: PluginCapability.storagePlugin),
            PermissionRequest(capability: PluginCapability.dataRead),
          ]),
        },
      ),
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: vars,
    );
    return result.outputs;
  }

  // ── 考试：真实 refreshAcademics 合成考试集 + 四个列表渲染 ──
  final now = DateTime.now();
  String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final upcomingDay = isoDay(now.add(const Duration(days: 10)));
  final soonDay = isoDay(now.add(const Duration(days: 1)));
  final pastDay = isoDay(now.subtract(const Duration(days: 10)));
  final examSemesterId = '${now.year}-${now.year + 1}-1';
  final examInputs = <Map<String, Object?>>[
    {
      'id': 'e-live',
      'courseName': '进行中的考试课',
      'semesterId': examSemesterId,
      'examDate': isoDay(now),
      'startTime': '00:01',
      'endTime': '23:59',
      'location': '本部教学楼 108',
      'seatNo': '15',
    },
    {
      'id': 'e-next',
      'courseName': '最近考试课',
      'semesterId': examSemesterId,
      'examDate': isoDay(now.add(const Duration(days: 5))),
      'startTime': '09:00',
      'endTime': '11:00',
      'location': '西区教学楼 305',
      'seatNo': '21',
    },
    {
      'id': 'e-soon',
      'courseName': '临近考试课',
      'semesterId': examSemesterId,
      'examDate': soonDay,
      'startTime': '09:00',
      'endTime': '11:00',
      'location': '东区教学楼 101',
      'seatNo': '8',
    },
    {
      'id': 'e-later',
      'courseName': '远期考试课',
      'semesterId': examSemesterId,
      'examDate': upcomingDay,
      'startTime': '14:00',
      'endTime': null,
      'location': '',
      'seatNo': '',
    },
    {
      'id': 'e-pending',
      'courseName': '待定考试课',
      'semesterId': examSemesterId,
      'examDate': upcomingDay,
      'startTime': '',
      'endTime': '',
      'location': '',
      'seatNo': '',
    },
    {
      'id': 'e-nodate',
      'courseName': '完全未排期考试课',
      'semesterId': examSemesterId,
      'examDate': null,
      'startTime': null,
      'endTime': null,
      'location': null,
      'seatNo': null,
    },
    {
      'id': 'e-past',
      'courseName': '已结束考试课',
      'semesterId': examSemesterId,
      'examDate': pastDay,
      'startTime': '08:00',
      'endTime': '10:00',
      'location': '北区教学楼 202',
      'seatNo': '3',
      'examBatch': '第一批',
    },
  ];
  final academicsOut = await runFlow('refreshAcademics', {
    'grades': const <Object?>[],
    'exams': examInputs,
    'semesters': [
      {
        'id': examSemesterId,
        'name': '合成第一学期',
        'startDate': isoDay(DateTime(now.year, 8, 24)),
      },
    ],
    'planCourses': const <Object?>[],
    'planDegreeCourses': const <Object?>[],
    'calendarEvents': const <Object?>[],
    'examSemesterScope': '',
    'gradeSemesterScope': '',
  });

  final examBinds = [
    'examOngoing',
    'examUpcoming',
    'examPending',
    'examFinished',
  ];
  for (final bind in examBinds) {
    final rows = (academicsOut[bind] as List? ?? const [])
        .whereType<Map>()
        .toList();
    _expect(rows.isNotEmpty, '合成考试集应让 $bind 非空');
    for (final row in rows) {
      _expect(row['dayText'] is String, '$bind dayText 必须为 String');
      _expect(row['dayTone52'] is String, '$bind dayTone52 必须为 String');
      _expect(row['startMark52'] is String, '$bind startMark52 必须为 String');
      _expect(row['endMark52'] is String, '$bind endMark52 必须为 String');
      _expect(
        row['locationText52'] is String,
        '$bind locationText52 必须为 String',
      );
    }
  }

  final allExamRender = _Rendered();
  for (final bind in examBinds) {
    final col = _findCollection(academics.root, bind);
    _expect(col.hideWhenEmpty, '$bind 列表应 hideWhenEmpty=true');
    final raw = (academicsOut[bind] as List).cast<Map>();
    for (final item in raw) {
      final rowMap = item.map((k, v) => MapEntry(k.toString(), v));
      _render(col.item, rowMap, {...academicsOut}, allExamRender);
    }
  }
  final examText = allExamRender.joined;
  _expect(examText.contains('待定考试课'), '待确认考试课程名应显示');
  _expect(examText.contains('已结束考试课'), '已结束考试课程名应显示');
  _expect(examText.contains('时间待定'), '无开始时间考试应显示「时间待定」');
  _expect(
    !examBinds.any((b) => (academicsOut[b] as List).isEmpty),
    '四组均非空时守卫正常',
  );

  // 逐行断言：pending / finished 不渲染任何 dayText 徽标或空 badge。
  for (final bind in ['examPending', 'examFinished']) {
    final col = _findCollection(academics.root, bind);
    for (final rawRow in (academicsOut[bind] as List).cast<Map>()) {
      final rowMap = rawRow.map((k, v) => MapEntry(k.toString(), v));
      final one = _Rendered();
      _render(col.item, rowMap, {...academicsOut}, one);
      _expect(one.badges.isEmpty, '$bind 不应出现状态徽标（空角标或残留徽标）：${one.badges}');
      _assertCleanLabels(one.labels, '$bind 单行渲染');
    }
  }

  // 时间三分支 + 地点行守卫 + 紧凑无日期行。
  final upCol = _findCollection(academics.root, 'examUpcoming');
  final laterRow = (academicsOut['examUpcoming'] as List)
      .cast<Map>()
      .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
      .firstWhere((r) => r['courseName'] == '远期考试课');
  final laterRender = _Rendered();
  _render(upCol.item, laterRow, {...academicsOut}, laterRender);
  _expect(
    laterRender.labels.contains('14:00 开始 · 结束待定'),
    '只有开始时间应显示「开始 · 结束待定」：${laterRender.labels}',
  );
  _expect(
    laterRender.icons.where((i) => i == 'place').isEmpty,
    '无地点考试不得渲染 place 图标',
  );
  _expect(
    laterRender.badges.isNotEmpty &&
        !laterRender.badges.any((b) => b.trim().isEmpty),
    '远期未结束考试应有非空倒计时徽标',
  );

  final pendingCol = _findCollection(academics.root, 'examPending');
  for (final rawRow in (academicsOut['examPending'] as List).cast<Map>()) {
    final rowMap = rawRow.map((k, v) => MapEntry(k.toString(), v));
    final r = _Rendered();
    _render(pendingCol.item, rowMap, {...academicsOut}, r);
    _expect(
      r.labels.contains('时间待定') && !r.labels.any((t) => t.contains('开始 ·')),
      'hasStart 为空时必须只走「时间待定」分支：${r.labels}',
    );
    _expect(r.badges.isEmpty, '时间待确认卡不得出现角标');
  }

  final nodateCol = _findCollection(academics.root, 'examPending');
  final compactRender = _Rendered();
  _render(
    nodateCol.item,
    {
      ...laterRow,
      'courseName': '完全未排期考试课',
      'dateShort': '',
      'weekdayName': '',
      'weekText': '',
      'startMark52': '',
      'endMark52': '',
      'dayText': '',
      'locationText52': '',
    },
    {...academicsOut},
    compactRender,
  );
  _expect(
    compactRender.labels.contains('完全未排期考试课') &&
        compactRender.labels.contains('时间待定') &&
        compactRender.badges.isEmpty &&
        compactRender.icons.isEmpty &&
        compactRender.labels.length == 2,
    '无日期紧凑行结构不符：${compactRender.labels} icons=${compactRender.icons}',
  );
  stdout.writeln('OK 考试视图：待确认/已结束零空角标，时间三分支互斥，无地点不渲染地点行，无日期紧凑行与临考角标正常');

  // ── 学分页：C-10 三态同行互斥、C-11 通识修满切换、C-25 标签守卫 ──
  final creditSatisfied = await runFlow('refreshCredit', {
    'planCourses': [
      {
        'courseName': '国家安全教育',
        'courseType': '必修',
        'credit': 1.0,
        'completed': true,
        'status': '4',
        'suggestedSemester': '2026-2027-1',
        'inPlan': true,
      },
      {
        'courseName': '美育鉴赏',
        'courseType': '',
        'credit': 2.0,
        'completed': true,
        'status': '4',
        'inPlan': true,
      },
      {
        'courseName': '通识导论',
        'courseType': '任选',
        'credit': 2.0,
        'completed': true,
        'status': '4',
        'inPlan': true,
      },
    ],
    'planRequirementActiveCount': 3,
    'planRequirementsActive': [
      {
        'id': 'r1',
        'name': '毕业总学分',
        'requiredCredit': 160.0,
        'earnedCredit': 160.0,
        'status': 'satisfied',
        'passed': true,
      },
      {
        'id': 'r2',
        'name': '必修课程',
        'requiredCredit': 120.0,
        'earnedCredit': null,
        'status': 'unverified',
        'passed': false,
      },
      {
        'id': 'r3',
        'name': '选修课程',
        'requiredCredit': 40.0,
        'earnedCredit': 6.5,
        'status': 'progress',
        'passed': false,
      },
    ],
  });
  final reqCol = _findCollection(credit.root, 'planRequirementsView');
  final reqOutRows = (creditSatisfied['planRequirementsView'] as List)
      .cast<Map>();
  _expect(reqOutRows.length == 3, '要求行数应为 3');
  final expectedReqText = {
    '毕业总学分': '已满足',
    '必修课程': '待教务核实',
    '选修课程': '已修 6.5 / 40.0 学分',
  };
  for (final row in reqOutRows) {
    final r = _Rendered();
    _render(reqCol.item, row.map((k, v) => MapEntry(k.toString(), v)), {
      ...creditSatisfied,
    }, r);
    _expect(
      r.labels.contains(row['name']) &&
          r.labels.contains(expectedReqText[row['name']]) &&
          r.labels.length == 2,
      'C-10 要求行必须单行精确三态互斥：$row -> ${r.labels}',
    );
  }
  final creditFullRender = _Rendered();
  _render(credit.root, null, {...creditSatisfied}, creditFullRender);
  _expect(
    creditFullRender.labels.contains('通识选修学分已修满') &&
        !creditFullRender.labels.any((t) => t.contains(_generalHint)),
    '通识选修全部满足时应只显示「通识选修学分已修满」',
  );
  final courseTypeTags = _nodesOfType<V2TagSpec>(
    credit.root,
  ).where((t) => t.label.field == 'courseType').toList();
  final statusTags = _nodesOfType<V2TagSpec>(
    credit.root,
  ).where((t) => t.label.field == 'statusTag').toList();
  _expect(
    courseTypeTags.length == 1 && statusTags.length == 1,
    '课程瓦片应有性质/状态 tag',
  );
  for (final tag in [...courseTypeTags, ...statusTags]) {
    _expect(
      _hasWhenGuardForField(credit.root, tag.label.field!),
      'tag ${tag.label.field} 必须放在对应 when 非空守卫内，避免空 tag',
    );
  }

  final creditUnmet = await runFlow('refreshCredit', {
    'planCourses': const <Object?>[],
    'planRequirementActiveCount': 0,
    'planRequirementsActive': const <Object?>[],
  });
  final unmetRender = _Rendered();
  _render(credit.root, null, {...creditUnmet}, unmetRender);
  _expect(
    !unmetRender.labels.contains('通识选修学分已修满') &&
        unmetRender.labels.any((t) => t.contains(_generalHint)),
    '通识未修满时应显示距毕业还差提示，不显示已修满',
  );
  _expect(
    !unmetRender.labels.contains('教务培养方案要求'),
    '无 requiredCredit>0 节点时要求卡整块隐藏',
  );
  stdout.writeln('OK 学分视图：要求行单行三态互斥、通识修满/未修满互斥、空要求整块隐藏、空标签守卫');

  // ── 培养方案：平铺 collection 原序、去尾零、待核对、无多余筛选/空标点 ──
  final rawPlanPages = (viewsRaw['pages'] as Map).cast<String, Object?>();
  final rawPlanJson = jsonEncode(rawPlanPages['plan']);
  _expect(
    !rawPlanJson.contains('"groupedCollection"') &&
        !rawPlanJson.contains('filterAllLabel'),
    '方案页不得再使用 groupedCollection 的组头计数/全部学期 chip',
  );
  final planGroups = (academicsOut['planGroupedCourses'] as List?) ?? const [];
  _expect(planGroups.isEmpty, 'academics 不应误产出方案分组');

  final planStateOut = await runFlow('refreshPlanState', {
    'planCourses': const <Object?>[],
    'planCourseRows': [
      {
        'courseCode': 'EN101',
        'courseName': '大学英语',
        'credit': 3.0,
        'semester': 1,
        'hours': 48,
        'isDegree': false,
      },
      {
        'courseCode': 'MA101',
        'courseName': '高等数学',
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
        'isDegree': true,
      },
      {
        'courseCode': 'MA101',
        'courseName': '高 等 数 学',
        'credit': 5.0,
        'semester': 1,
        'hours': 80,
        'isDegree': true,
      },
      {
        'courseCode': 'CS201',
        'courseName': '数据结构',
        'credit': 3.5,
        'semester': 2,
        'hours': null,
        'isDegree': true,
      },
    ],
    'planMajorText': '软件工程',
    'planCollegeText': '计算机学院',
    'planVersionText': '2024',
    'planIssueText': '',
    'planFetchedAtText': '2026-12-23 20:30',
    'planTotalCredits': 160.0,
  });
  final compactCol = _findCollection(plan.root, 'planGroupedCourses');
  _expect(
    compactCol.id == 'planCourseCompactList',
    '方案列表 id 应为 planCourseCompactList',
  );
  final renderedCourses = _Rendered();
  final planRows = (planStateOut['planGroupedCourses'] as List).cast<Map>();
  _expect(
    planRows.length == 3 &&
        planRows[0]['courseName52'] == '大学英语' &&
        planRows[1]['courseName52'] == '高等数学' &&
        planRows[2]['courseName52'] == '数据结构',
    '方案课程应保持学期升序与同学期原表顺序：$planRows',
  );
  _render(plan.root, null, {...planStateOut}, renderedCourses);
  final planText = renderedCourses.joined;
  for (final expected in [
    '软件工程',
    '教务系统 PDF · 2026-12-23 20:30',
    '仅列出成功识别的课程，完整要求以教务原文为准。',
    '计算机学院',
    '2024 版',
    '4 条',
    '160',
    '大学英语',
    '高等数学',
    '原表 2 条 · 10 学分（160 学时）',
    '待核对',
  ]) {
    _expect(planText.contains(expected), '方案视图缺少「$expected」：$planText');
  }
  // 单条右侧学分为去尾零后的 creditText52（大学英语 3、数据结构 3.5）。
  _expect(
    renderedCourses.labels.contains('3') &&
        renderedCourses.labels.contains('3.5'),
    '单条学分应去尾零渲染为 3 与 3.5：${renderedCourses.labels}',
  );
  _expect(
    !renderedCourses.labels.any(
      (t) => t == '3.0' || t == '5.0' || t == '160.0',
    ),
    '方案页不得出现 3.0/5.0/160.0 尾零',
  );
  _expect(
    !planText.contains('尚未获取培养方案 PDF') && !planText.contains('，以下为上次成功解析的内容。'),
    '有方案且无 issue 时不应显示空态标题或空 issue 残句',
  );
  _assertCleanLabels(renderedCourses.labels, '方案完整头卡与课程列表');

  final partialPlanOut = await runFlow('refreshPlanState', {
    'planCourses': const <Object?>[],
    'planCourseRows': [
      {
        'courseCode': 'EN101',
        'courseName': '大学英语',
        'credit': 3.0,
        'semester': 1,
        'hours': null,
        'isDegree': false,
      },
    ],
    'planMajorText': '软件工程',
    'planCollegeText': '',
    'planVersionText': '',
    'planIssueText': '下载超时',
    'planFetchedAtText': '已缓存',
    'planTotalCredits': null,
  });
  final partialRender = _Rendered();
  _render(plan.root, null, {...partialPlanOut}, partialRender);
  _expect(
    partialRender.joined.contains('下载超时，以下为上次成功解析的内容。') &&
        partialRender.labels.contains('—'),
    'issue 提示与总学分「—」兜底缺失：${partialRender.labels}',
  );
  _expect(
    !partialRender.labels.contains('2024 版') &&
        !partialRender.labels.any(
          (t) => t.contains('· 版') || t.contains(' · ·'),
        ),
    '无学院/版本时不应出现版本空壳或悬空分隔点',
  );
  _assertCleanLabels(partialRender.labels, '方案部分字段缺失');

  final emptyPlanOut = await runFlow('refreshPlanState', {
    'planCourses': const <Object?>[],
    'planCourseRows': const <Object?>[],
    'planMajorText': '',
    'planCollegeText': '',
    'planVersionText': '',
    'planIssueText': '',
    'planFetchedAtText': '已缓存',
    'planTotalCredits': null,
  });
  final emptyRender = _Rendered();
  _render(plan.root, null, {...emptyPlanOut}, emptyRender);
  _expect(
    emptyRender.labels.contains(_planEmptyTitle) &&
        emptyRender.labels.contains(_planEmptyDesc) &&
        emptyRender.buttons.contains('前往账号与同步'),
    '空方案应显示基准空态标题、说明与「前往账号与同步」按钮：${emptyRender.labels}',
  );
  _expect(!emptyRender.labels.contains('教务系统 PDF · 已缓存'), '空方案不得渲染方案头卡空壳');
  _assertCleanLabels(emptyRender.labels, '方案空态');
  _expect(transport.calls == 0, '所有本地 onLoad 流程网络调用次数必须为 0');
  stdout.writeln('OK 培养方案视图：原序平铺紧凑卡、去尾零、原表 N 条与待核对、空态与 issue/空值兜底、零空标点');
  stdout.writeln('ALL PASS verify_v2_0_1_52_ui_views');
}

bool _hasWhenGuardForField(ViewNode root, String field) {
  bool visit(ViewNode node, bool guarded) {
    if (node is V2WhenSpec &&
        node.varName == field &&
        node.varNotEquals == '') {
      guarded = true;
    }
    if (node is V2TagSpec && node.label.field == field) {
      return guarded;
    }
    for (final child in _childNodes(node)) {
      if (visit(child, guarded)) return true;
    }
    return false;
  }

  return visit(root, false);
}

String _resolveValue(
  ValueRef ref,
  Map<String, Object?>? row,
  Map<String, Object?> page,
) {
  final field = ref.field;
  if (field != null) {
    if (row != null && row.containsKey(field) && row[field] != null) {
      return row[field].toString();
    }
    if (page[field] != null) return page[field].toString();
  }
  final template = ref.template;
  if (template != null) {
    return template.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z][a-zA-Z0-9_]*)\}\}'),
      (m) {
        final name = m.group(1)!;
        final rv = row?[name];
        if (rv is String || rv is num || rv is bool) return rv.toString();
        final pv = page[name];
        return pv == null ? '' : pv.toString();
      },
    );
  }
  return ref.resolve(row);
}

bool _whenMatches(
  V2WhenSpec node,
  Map<String, Object?>? row,
  Map<String, Object?> page,
) {
  if (node.toggleId != null) return node.toggleEquals == false;
  if (node.varName == null) {
    // 分段条分支在纯数据渲染模拟中默认不展开 segment when（segment 非空）。
    return false;
  }
  final value = row != null && row[node.varName!] != null
      ? row[node.varName!]
      : page[node.varName!];
  bool eq(Object? expected) =>
      value == expected ||
      (value != null &&
          expected != null &&
          value.toString() == expected.toString());
  return node.varNotEquals != null
      ? !eq(node.varNotEquals)
      : eq(node.varEquals);
}

void _render(
  ViewNode node,
  Map<String, Object?>? row,
  Map<String, Object?> page,
  _Rendered out,
) {
  if (node is V2ColumnSpec ||
      node is V2RowSpec ||
      node is V2WrapSpec ||
      node is V2PanelSpec ||
      node is V2PaddingSpec ||
      node is V2CollapsibleSpec) {
    for (final child in _childNodes(node)) {
      _render(child, row, page, out);
    }
  } else if (node is V2WhenSpec) {
    if (_whenMatches(node, row, page)) {
      for (final child in node.children) {
        _render(child, row, page, out);
      }
    }
  } else if (node is V2TextSpec) {
    final value = _resolveValue(node.value, row, page);
    if (value.isNotEmpty) out.texts.add(value);
  } else if (node is V2TagSpec) {
    final label = _resolveValue(node.label, row, page);
    out.tags.add(label);
  } else if (node is V2BadgeSpec) {
    final label = _resolveValue(node.label, row, page);
    out.badges.add(label);
  } else if (node is V2ButtonSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.buttons.add(label);
  } else if (node is V2IconSpec) {
    out.icons.add(node.name);
  } else if (node is V2MetricSpec) {
    out.texts.addAll([
      _resolveValue(node.label, row, page),
      _resolveValue(node.value, row, page),
    ]);
  } else if (node is V2CollectionSpec) {
    final raw = page[node.bind];
    final rows = raw is List ? raw.whereType<Map>().toList() : const <Map>[];
    if (rows.isEmpty && node.hideWhenEmpty) return;
    for (final item in rows) {
      _render(
        node.item,
        item.map((k, v) => MapEntry(k.toString(), v)),
        page,
        out,
      );
    }
  } else if (node is V2GroupedCollectionSpec) {
    final raw = page[node.bind];
    final rows = raw is List ? raw.whereType<Map>().toList() : const <Map>[];
    for (final item in rows) {
      _render(
        node.item,
        item.map((k, v) => MapEntry(k.toString(), v)),
        page,
        out,
      );
    }
  }
}

void _assertCleanLabels(List<String> labels, String scope) {
  for (final raw in labels) {
    final text = raw.trim();
    _expect(text.isNotEmpty, '$scope 渲染出空白文本/徽标/标签：「$raw」');
    if (text == '—' || text == '--') continue;
    _expect(
      !text.contains('{{') && !text.contains('}}'),
      '$scope 渲染残留未插值模板：$text',
    );
    _expect(
      RegExp(r'[\u4e00-\u9fffA-Za-z0-9]').hasMatch(text),
      '$scope 渲染出纯标点/分隔符残片：「$text」',
    );
    _expect(
      !text.contains('· ·') && !text.contains('··'),
      '$scope 出现连续分隔符：$text',
    );
    _expect(
      !RegExp(r'(^·|·$|·\s*[，。])').hasMatch(text),
      '$scope 首尾出现悬空分隔点：$text',
    );
  }
}

Iterable<T> _nodesOfType<T extends ViewNode>(ViewNode root) sync* {
  if (root is T) yield root;
  for (final child in _childNodes(root)) {
    yield* _nodesOfType<T>(child);
  }
}

Iterable<ViewNode> _childNodes(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2CollectionSpec) yield node.item;
  if (node is V2GroupedCollectionSpec) yield node.item;
}

V2CollectionSpec _findCollection(ViewNode root, String bind) {
  final found = _nodesOfType<V2CollectionSpec>(
    root,
  ).where((c) => c.bind == bind).toList();
  if (found.length != 1) {
    throw StateError('bind=$bind 的列表应恰好 1 个，实际 ${found.length}');
  }
  return found.single;
}

Map<String, Object?> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, Object?>();

bool _nonTargetPagesEqual(
  Map<String, Object?> after,
  Map<String, Object?> before,
) {
  final aPages = (after['pages'] as Map).cast<String, Object?>();
  final bPages = (before['pages'] as Map).cast<String, Object?>();
  if (aPages.length != bPages.length) return false;
  for (final key in bPages.keys) {
    if (_targetPages.contains(key)) continue;
    if (jsonEncode(aPages[key]) != jsonEncode(bPages[key])) return false;
  }
  return true;
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
