// 0.1.48 UI 视图补丁独立回归（真实 DeclarativeFlow 输出 + 类型化 ViewNode 渲染模拟）。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_48_ui_views.dart <0.1.48目录> [0.1.47基线目录]
//
// 只用合成数据，0 网络、0 设备、不改写产物目录（幂等检查在系统临时目录进行）。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/calendar_metrics.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/runtime/row_metrics.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _holidayNote = '只列放假，不列补班——学校学生不调休，教职工的补班日学生照常放假。';
const String _requirementDesc = '按教务系统同步的要求节点展示。课程替代和学分认定以学校审核结果为准。';
const String _planNote = '仅列出成功识别的课程，完整要求以教务原文为准。';
const Set<String> _targetPages = {'credit', 'calendar', 'plan'};
const Set<String> _networkOps = {
  'request',
  'fetch_urls',
  'http_pages',
  'pdf_text',
  'session_activate',
};

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('本地刷新流程不应发起网络请求：${request.url}');
  }
}

class _Rendered {
  final List<String> texts = [];
  final List<String> badges = [];

  List<String> get all => [...texts, ...badges];
  String get joined => all.join('|');
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_48_ui_views.dart <0.1.48-dir> [0.1.47-baseline-dir]',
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
  final parsed = DeclarativeViews.parse(viewsRaw);
  for (final id in _targetPages) {
    _expect(parsed.page(id) != null, '$id 页解析失败');
  }
  _expect(parsed.pageIds.length == 9, '页面数量应为 9');

  if (args.length == 2) {
    final baseViews = _readJson(Directory(args[1]), 'views.json');
    _expect(
      _nonTargetPagesEqual(viewsRaw, baseViews),
      '视图补丁不得改写 credit / calendar / plan 之外的页面',
    );
  }

  final tmp = Directory.systemTemp.createTempSync('gn48_views_idem_');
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
    ).parent.uri.resolve('patch_v2_0_1_48_views.py');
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
  stdout.writeln('OK 视图 schema 解析、范围边界、补丁原地幂等通过');

  final credit = parsed.page('credit')!;
  final calendar = parsed.page('calendar')!;
  final plan = parsed.page('plan')!;

  for (final page in [credit, calendar, plan]) {
    for (final row in _nodesOfType<V2RowSpec>(page.root)) {
      _expect(
        row.flex.isEmpty || row.flex.length == row.children.length,
        '${page.id} 存在 flex 长度与 children 不等的 Row：flex=${row.flex} children=${row.children.length}',
      );
    }
  }

  final transport = _NoTransport();
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
        PermissionRequest(capability: PluginCapability.dataRead),
      ]),
    },
  );
  Future<Map<String, Object>> runFlow(
    String flowId,
    Map<String, Object?> vars,
  ) async {
    final flow = DeclarativeFlow.fromDocument(flowsRaw, flowId);
    final result = await flow.run(
      broker: broker,
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: vars,
    );
    return result.outputs;
  }

  // ── C-10 三态互斥 ──
  // 宿主快照 `planRequirementsActive` 已过滤 requiredCredit>0（见
  // plugin_data_snapshot.dart），r0（requiredCredit=0）只属于原始
  // `planRequirements`，不应放进 `planRequirementsActive` 夹具。
  final creditOut = await runFlow('refreshCredit', {
    'planCourses': const <Object?>[],
    'planRequirementActiveCount': 3,
    'planRequirementsActive': [
      {
        'id': 'r1',
        'name': '毕业总学分',
        'requiredCredit': 160.0,
        'earnedCredit': 160.0,
        'passed': true,
        'status': 'satisfied',
      },
      {
        'id': 'r2',
        'name': '必修课程',
        'requiredCredit': 120.0,
        'earnedCredit': null,
        'passed': false,
        'status': 'unverified',
      },
      {
        'id': 'r3',
        'name': '选修课程',
        'requiredCredit': 40.0,
        'earnedCredit': 6.5,
        'passed': false,
        'status': 'progress',
      },
    ],
  });
  final reqRows = (creditOut['planRequirementsView'] as List).cast<Map>();
  _expect(reqRows.length == 3, 'refreshCredit 应按输入 3 行输出，实际 ${reqRows.length}');
  final reqCol = _findCollection(credit.root, 'planRequirementsView');
  final colJson = jsonEncode(
    _rawNodeWithBind(viewsRaw, 'credit', 'planRequirementsView'),
  );
  _expect(!colJson.contains('"var":"passed"'), '不得残留 passed 二态分支');
  _expect(colJson.contains('status48'), 'C-10 绑定 status48');

  final expectedLines = {
    '毕业总学分': '已满足',
    '必修课程': '待教务核实',
    '选修课程': '已修 6.5 / 40.0 学分',
  };
  for (final row in reqRows) {
    final rowOut = _Rendered();
    _render(reqCol.item, row.cast<String, Object?>(), const {}, rowOut);
    final name = row['name'];
    _expect(
      rowOut.all.length == 2 &&
          rowOut.all.contains(name) &&
          rowOut.all.contains(expectedLines[name]),
      '要求行三态互斥渲染不符：$row -> ${rowOut.all}',
    );
  }
  final allCreditTexts = _Rendered();
  _render(credit.root, const {}, {...creditOut}, allCreditTexts);
  _expect(
    allCreditTexts.joined.contains('教务培养方案要求') &&
        allCreditTexts.joined.contains(_requirementDesc),
    'C-10 标题/说明缺失',
  );

  final emptyReqOut = await runFlow('refreshCredit', {
    'planCourses': const <Object?>[],
    'planRequirementActiveCount': 0,
    'planRequirementsActive': const <Object?>[],
  });
  final emptyReqTexts = _Rendered();
  _render(credit.root, const {}, {...emptyReqOut}, emptyReqTexts);
  _expect(
    !emptyReqTexts.joined.contains('教务培养方案要求'),
    '无 requiredCredit>0 节点时要求卡整块隐藏（对齐 v5.1.1 visible.isEmpty）',
  );
  _expect(transport.calls == 0, 'refreshCredit 不得发网络');
  stdout.writeln(
    'OK C-10：satisfied/unverified/progress 三态互斥逐行渲染精确匹配，空活跃节点整块隐藏',
  );

  // ── L-15 / L-16 / L-17 / L-18 校历 ──
  for (final col in _nodesOfType<V2CollectionSpec>(calendar.root)) {
    if (col.id == 'calendarEventsList') {
      _expect(col.bind == 'calendarEventTop10', '日程列表必须绑定 calendarEventTop10');
      _expect(col.searchHint == null, '日程列表不得保留搜索框');
      _expect(col.sorts.isEmpty, '日程列表不得保留排序下拉');
      _expect(col.filters.isEmpty, '日程列表不得有多余筛选');
      _expect(col.hideWhenEmpty, '日程列表 hideWhenEmpty=true');
    }
  }
  _expect(
    !_nodesOfType<V2CollectionSpec>(
      calendar.root,
    ).any((c) => c.bind == 'calendarAgenda'),
    '校历页不得残留 calendarAgenda 未截断绑定',
  );
  _expect(
    (computeHolidayOverview(
                  holidays: [
                    for (var i = 0; i < 10; i++)
                      {
                        'name': '合成假期$i',
                        'start': DateTime(
                          2099,
                          1,
                          10 + i * 2,
                        ).toIso8601String(),
                        'end': DateTime(2099, 1, 11 + i * 2).toIso8601String(),
                      },
                  ],
                  month: '2099-01',
                  now: DateTime(2099, 1, 1),
                )['upcoming']!
                as List)
            .length ==
        8,
    'L-15 放假上限 8 条',
  );

  final emptyCalRender = _Rendered();
  _render(calendar.root, const {}, const {
    'hasUpcomingHolidays': false,
    'upcomingHolidays': <Object?>[],
    'hasCalendarEvents': false,
    'calendarEventTop10': <Object?>[],
  }, emptyCalRender);
  for (final forbidden in ['放假安排', '暂无放假安排', _holidayNote, '我的日程', '暂无日程数据。']) {
    _expect(
      !emptyCalRender.all.contains(forbidden),
      '空数据时校历不应渲染「$forbidden」，实际 ${emptyCalRender.all}',
    );
  }

  final calEvents = [
    for (var i = 0; i < 12; i++)
      {
        'title': '日程${12 - i}',
        'startAt': DateTime(2026, 12, 27 - i, 9, 0).toIso8601String(),
        'endAt': DateTime(2026, 12, 27 - i, 10, 0).toIso8601String(),
        'location': '地点${12 - i}',
      },
  ];
  final calOut = await runFlow('refreshCalendar', {
    'semesters': const <Object?>[],
    'calendarEvents': calEvents,
  });
  _expect(calOut['hasCalendarEvents'] == true, '12 条日程 hasCalendarEvents=true');
  final top10 = (calOut['calendarEventTop10'] as List).cast<Map>();
  _expect(top10.length == 10, 'calendarEventTop10 最多 10 条');
  final sortDates = [for (final e in top10) '${e['sortDate']}'];
  _expect(
    jsonEncode(sortDates) == jsonEncode([...sortDates]..sort()),
    'calendarEventTop10 必须按开始时间升序',
  );

  final holidayOverview = computeHolidayOverview(
    holidays: [
      {'name': '元旦', 'start': '2027-01-01', 'end': '2027-01-01'},
      {'name': '春节', 'start': '2027-02-05', 'end': '2027-02-12'},
    ],
    month: '2026-12',
    now: DateTime(2026, 12, 26),
  );
  final calFullData = <String, Object?>{
    ...calOut,
    'upcomingHolidays': holidayOverview['upcoming'],
    'hasUpcomingHolidays': true,
  };
  final calRender = _Rendered();
  _render(calendar.root, const {}, calFullData, calRender);
  _expect(
    calRender.all.contains('放假安排') && calRender.all.contains(_holidayNote),
    '有未来假期时显示标签与 L-16 文案',
  );
  _expect(
    calRender.all.contains('休') && calRender.all.contains('元旦'),
    '放假行字段完整：${calRender.all}',
  );
  _expect(
    calRender.all.contains('2027/1/1 · 1 天'),
    '跨年日期格式一致：${calRender.all}',
  );
  _expect(
    calRender.all.contains('2027/2/5–2/12 · 8 天'),
    '多天假期格式一致：${calRender.all}',
  );
  for (final row in top10) {
    _expect(calRender.all.contains(row['title']), '截断后日程标题应渲染：$row');
  }
  _expect(!calRender.all.contains('日程12'), '第 11 条之后的日程不应渲染');
  stdout.writeln('OK L-15/16/18：空库全隐藏、有数据渲染 L-16 文案与跨年日期、日程升序 Top10 且无搜索/排序');

  // ── 培养方案 C-34 ~ C-39 + 无空标点 ──
  _expect(
    plan.onLoad == 'refreshPlanState',
    'plan.onLoad 绑定本地 refreshPlanState',
  );
  _expect(
    plan.actions['refreshPlanPdf'] == 'loadPlanPdf' &&
        plan.actions['refreshPlan'] == 'loadAcademicPlan',
    '手动读取入口保留',
  );
  final rawPlanJson = jsonEncode(_rawPage(viewsRaw, 'plan'));
  for (final needle in [
    '教务系统 PDF · {{planFetchedAtText}}',
    '{{planCourseRowCount}} 条',
    '{{planTotalCreditsText}}',
    '{{planIssueText}}，以下为上次成功解析的内容。',
    'courseName48',
    'creditSum48',
    'rawCountText48',
    '待核对',
  ]) {
    _expect(rawPlanJson.contains(needle), 'plan 视图缺少绑定：$needle');
  }
  _expect(
    !rawPlanJson.contains('semesterLabel'),
    '方案页不得引用易为空的 semesterLabel 字段',
  );

  final planRows = <Map<String, Object?>>[
    {
      'courseCode': 'CS101',
      'courseName': '高等数学',
      'credit': 5.0,
      'semester': 1,
      'hours': 80,
      'isDegree': true,
    },
    {
      'courseCode': 'CS101',
      'courseName': '高 等 数 学',
      'credit': 5.0,
      'semester': 1,
      'hours': 80,
      'isDegree': true,
    },
    {
      'courseCode': 'CS102',
      'courseName': '大学英语',
      'credit': 3.0,
      'semester': 1,
      'hours': 48,
      'isDegree': false,
    },
    for (var i = 3; i < 10; i++)
      {
        'courseCode': 'CS10$i',
        'courseName': '合成课程$i',
        'credit': 1.5,
        'semester': 2,
        'hours': null,
        'isDegree': i.isEven,
      },
    {
      'courseCode': '',
      'courseName': '未标学期选修',
      'credit': 2.0,
      'semester': null,
      'hours': null,
      'isDegree': false,
    },
  ];
  final fullPlanOut = await runFlow('refreshPlanState', {
    'planCourses': const <Object?>[],
    'planCourseRows': planRows,
    'planMajorText': '计算机科学与技术',
    'planCollegeText': '计算机学院',
    'planVersionText': '2024',
    'planIssueText': '',
    'planFetchedAtText': '2026-12-23 20:30',
  });
  _expect(fullPlanOut['planPdfHasAny'] == true, '旧库课程非空时 planPdfHasAny=true');
  _expect(fullPlanOut['planCourseRowCount'] == 11, 'planCourseRowCount 应为 11');
  final groups = (fullPlanOut['planGroupedCourses'] as List).cast<Map>();
  final groupedMath = groups.where((g) => g['groupCount48'] == 2).toList();
  _expect(
    groupedMath.length == 1 && groupedMath.first['courseName48'] == '高等数学',
    '同学期同名去空白合并应生效',
  );
  final groupedList = _nodesOfType<V2GroupedCollectionSpec>(
    plan.root,
  ).singleWhere((g) => g.bind == 'planGroupedCourses');
  final courseNameTexts = _nodesOfType<V2TextSpec>(
    groupedList.item,
  ).where((t) => t.value.field == 'courseName48').toList();
  _expect(
    courseNameTexts.length == 1 &&
        courseNameTexts.single.value.template == null,
    'courseName48 课程名必须使用 {field: courseName48} 绑定而非模板/字面量',
  );
  _expect(
    formatNumberText(null, decimals: 2, trimZeros: true, nullText: '—') == '—',
    'C-37 null 学分格式化为 —',
  );

  final fullPlanRender = _Rendered();
  _render(plan.root, const {}, {...fullPlanOut}, fullPlanRender);
  final fullText = fullPlanRender.joined;
  _expect(fullText.contains('计算机科学与技术'), '专业名应显示');
  _expect(
    fullText.contains('教务系统 PDF · 2026-12-23 20:30'),
    '来源与本地时间应显示：$fullText',
  );
  _expect(fullText.contains(_planNote), '方案说明文案应显示');
  _expect(
    fullText.contains('计算机学院') && fullText.contains('2024 版'),
    '学院与版本行应分别显示',
  );
  _expect(fullText.contains('11 条'), '课程记录 N 条应显示');
  _expect(
    fullText.contains('原表 2 条') && fullText.contains('待核对'),
    '多条合并显示原表 N 条与待核对',
  );
  _expect(!fullText.contains('，以下为上次成功解析的内容。'), 'issue 为空时不得渲染残句');
  _expect(
    !fullText.contains('尚未解析培养方案') && !fullText.contains('· ·'),
    '不得出现 .47 空壳提示',
  );
  _assertCleanTexts(fullPlanRender.all, '有方案头卡/列表');

  final missingFieldsOut = await runFlow('refreshPlanState', {
    'planCourses': const <Object?>[],
    'planCourseRows': planRows.take(2).toList(),
    'planMajorText': '合成专业',
    'planCollegeText': '',
    'planVersionText': '',
    'planIssueText': '解析遇到缺页',
    'planFetchedAtText': '已缓存',
  });
  final partialRender = _Rendered();
  _render(plan.root, const {}, {...missingFieldsOut}, partialRender);
  final partialText = partialRender.joined;
  _expect(
    partialText.contains('解析遇到缺页，以下为上次成功解析的内容。'),
    'C-35 issue 拼接正确：$partialText',
  );
  _expect(partialText.contains('教务系统 PDF · 已缓存'), 'C-36 fetchedAt 兜底显示');
  _expect(
    !partialText.contains('版 ·') && !partialText.contains(' · 版'),
    '无版本时不出现版本分隔符',
  );
  _assertCleanTexts(partialRender.all, '部分字段缺失');

  final emptyPlanOut = await runFlow('refreshPlanState', {
    'planCourses': [
      {'courseName': '教务课程表行', 'credit': 3.0},
    ],
    'planCourseRows': const <Object?>[],
    'planMajorText': '',
    'planCollegeText': '',
    'planVersionText': '',
    'planIssueText': '',
    'planFetchedAtText': '已缓存',
  });
  final emptyPlanRender = _Rendered();
  _render(plan.root, const {}, {...emptyPlanOut}, emptyPlanRender);
  _expect(
    emptyPlanOut['planPdfHasAny'] == false,
    '旧库 planCourseRows 空时 planPdfHasAny=false',
  );
  _expect(
    emptyPlanRender.joined.contains('前往账号与同步') &&
        emptyPlanRender.joined.contains('尚未获取培养方案'),
    '空快照应渲染引导入口：${emptyPlanRender.joined}',
  );
  _expect(!emptyPlanRender.joined.contains('教务系统 PDF ·'), '空快照不得渲染方案头卡空壳');
  _expect(transport.calls == 0, '所有 onLoad 流程网络调用次数必须为 0');
  stdout.writeln('OK 方案页执行与渲染：旧库快照驱动、合并/互斥/issue/条件行正确、零空标点、0 网络');
  stdout.writeln('ALL PASS verify_v2_0_1_48_ui_views');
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
  if (node.varName == null) return false;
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
    final label = _resolveValue(node.label, row, page).trim();
    if (label.isNotEmpty) out.badges.add(label);
  } else if (node is V2BadgeSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.badges.add(label);
  } else if (node is V2ButtonSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.texts.add(label);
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

void _assertCleanTexts(List<String> texts, String scope) {
  for (final raw in texts) {
    final text = raw.trim();
    _expect(text.isNotEmpty, '$scope 渲染出空白文本节点');
    if (text == '—' || text == '--') continue; // C-37 合法空值占位符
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
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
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

Map<String, Object?> _rawPage(Map<String, Object?> views, String id) =>
    (((views['pages'] as Map)[id]) as Map).cast<String, Object?>();

Object? _rawNodeWithBind(
  Map<String, Object?> views,
  String pageId,
  String bind,
) {
  Object? found;
  void visit(Object? node) {
    if (node is Map) {
      if (node['type'] == 'collection' && node['bind'] == bind) found = node;
      for (final value in node.values) {
        visit(value);
      }
    } else if (node is List) {
      for (final item in node) {
        visit(item);
      }
    }
  }

  visit(_rawPage(views, pageId));
  return found;
}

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
