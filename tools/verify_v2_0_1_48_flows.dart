// 0.1.48 非 UI 流程验证：校历上限、方案要求视图字段、同学期课程合并。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_48_flows.dart <0.1.48-dir>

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
    throw StateError('本轮验证不应发起网络请求');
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

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: verify_v2_0_1_48_flows.dart <0.1.48-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.48', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.5.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  stdout.writeln('OK 声明：版本 0.1.48、hostRange 1.5.0（只读培养方案快照字段）');

  // ── 校历：放假卡非空布尔 + 日程升序与 10 条上限 ──
  final calendar = DeclarativeFlow.fromDocument(flows, 'refreshCalendar');
  final namespace = {
    'semesters': const <Object?>[],
    'calendarEvents': [
      for (var index = 0; index < 12; index++)
        {
          'id': 'evt$index',
          'title': '日程$index',
          'startAt': '2026-12-${(20 - index).toString().padLeft(2, '0')}T09:00:00.000',
          'endAt': '',
          'location': '',
          'reminderMinutes': 10,
        },
    ],
  };
  final cal = await _run(calendar, vars: namespace);
  _expect(cal['hasCalendarEvents'] == true, 'hasCalendarEvents = ${cal['hasCalendarEvents']}');
  final top = (cal['calendarEventTop10'] as List).cast<Map>();
  _expect(top.length == 10, 'calendarEventTop10 = ${top.length}');
  final dates = [for (final row in top) '${row['sortDate']}'];
  final sorted = [...dates]..sort();
  _expect(dates.join('|') == sorted.join('|'), 'calendarEventTop10 未按开始时间升序');
  _expect(
    cal['hasUpcomingHolidays'] is bool,
    'hasUpcomingHolidays 类型 = ${cal['hasUpcomingHolidays'].runtimeType}',
  );
  stdout.writeln('OK 校历：calendarEventTop10 按开始时间升序且最多 10 条；hasCalendarEvents/hasUpcomingHolidays 为布尔');

  // ── 方案要求：扁平化字段（earnedCredit 为 null 时给空串） ──
  final credit = DeclarativeFlow.fromDocument(flows, 'refreshCredit');
  final req = await _run(credit, vars: {
    'planCourses': const <Object?>[],
    'planMajorText': '',
    'planGradeLabel': '',
    'planPdfTotalCredits': 0.0,
    'planRequirementActiveCount': 2,
    'planRequirementsActive': [
      {'id': 'r1', 'name': '通识课', 'requiredCredit': 4.0, 'earnedCredit': 3.0, 'passed': false},
      {'id': 'r2', 'name': '专业核心', 'requiredCredit': 12.0, 'earnedCredit': null, 'passed': false},
    ],
  });
  final reqRows = (req['planRequirementsView'] as List).cast<Map>();
  _expect(reqRows.length == 2, 'planRequirementsView = ${reqRows.length}');
  _expect(reqRows[0]['name'] == '通识课', 'req[0].name = ${reqRows[0]['name']}');
  _expect(reqRows[0]['requiredCredit48'] == 4.0, 'req[0].requiredCredit = ${reqRows[0]['requiredCredit48']}');
  _expect(reqRows[0]['earnedCreditText48'] == '3.0', 'req[0].earned = ${reqRows[0]['earnedCreditText48']}');
  _expect(reqRows[1]['earnedCreditText48'] == '', 'req[1].earned 应为空串：${reqRows[1]['earnedCreditText48']}');
  _expect(req['planRequirementActiveCount'] == 2, 'planRequirementActiveCount = ${req['planRequirementActiveCount']}');
  stdout.writeln('OK 方案要求：planRequirementsView 含 name/requiredCredit/earnedCreditText/passed，null 学分给空串');

  // ── 方案课程：同学期同名合并且带条数/学分合计，学期升序 ──
  // `loadPlanPdf` 需要登录与网络；这里只跑本版新增的合并/格式化步骤（真实生成步骤原样拷贝）。
  final planSteps = ((flows['flows'] as Map)['loadPlanPdf'] as Map)['steps'] as List;
  final picked = <Map>[
    for (final step in planSteps.cast<Map>())
      if (const {
        'planGroups48',
        'planGroupsFlat48',
        'planGroupsSort48',
        'planGroupsCount48',
        'planTotalText48',
        'e48Groups',
        'e48GroupCount',
        'e48TotalText',
      }.contains(step['id']))
        step,
  ];
  final plan = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'planGroups': {'id': 'planGroups', 'steps': picked},
    },
  }, 'planGroups');
  final planRun = await _run(plan, vars: {
    // 与 loadPlanPdf 的 normalize 输出同形（courseCode/courseName/credit/hours/semester/semesterLabel/isDegree）。
    'planPdfCourses': [
      {'courseCode': 'CS1', 'courseName': '高等数学', 'credit': 5.0, 'hours': 80, 'semester': 1, 'semesterLabel': '第1学期', 'isDegree': true},
      {'courseCode': 'CS1', 'courseName': '高等数学', 'credit': 5.0, 'hours': 80, 'semester': 1, 'semesterLabel': '第1学期', 'isDegree': true},
      {'courseCode': 'CS2', 'courseName': '大学英语', 'credit': 3.0, 'hours': 48, 'semester': 1, 'semesterLabel': '第1学期', 'isDegree': false},
      {'courseCode': 'CS3', 'courseName': '数据结构', 'credit': 3.5, 'hours': 56, 'semester': 2, 'semesterLabel': '第2学期', 'isDegree': true},
      // 原表可能没有学期列：semester / semesterLabel 均为 null，排序键必须回退 0、标题回退「未知学期」。
      {'courseCode': '', 'courseName': '军训', 'credit': 1.0, 'hours': 16, 'semester': null, 'semesterLabel': null, 'isDegree': false},
    ],
    'planPdfTotalCredits': 16.5,
  });
  final groups = (planRun['planGroupedCourses'] as List).cast<Map>();
  _expect(
    groups.length == 4,
    'planGroupedCourses = ${jsonEncode(groups)}',
  );
  final math = groups.firstWhere((row) => row['courseName48'] == '高等数学');
  _expect(
    math['groupCount48'] == 2,
    '高等数学 group = ${jsonEncode(math)}',
  );
  _expect(math['creditSum48'] == 10.0, '高等数学 creditSum = ${math['creditSum48']}');
  _expect(math['rawCountText48'] == '原表 2 条', 'rawCountText = ${math['rawCountText48']}');
  _expect(groups.first['semesterSort48'] == 0, '无学期行应排首位 = ${groups.first['semesterSort48']}');
  _expect(
    groups.first['semesterTitle48'] == '未标学期',
    '无学期行标题 = ${groups.first['semesterTitle48']}',
  );
  _expect(groups.last['semesterSort48'] == 2, '末组学期 = ${groups.last['semesterSort48']}');
  _expect(planRun['planGroupedCount'] == 4, 'planGroupedCount = ${planRun['planGroupedCount']}');
  _expect(planRun['planTotalCreditsText'] == '16.5', 'planTotalCreditsText = ${planRun['planTotalCreditsText']}');
  stdout.writeln('OK 方案课程：同学期同名合并（条数/学分合计）、按学期升序（缺学期回退 0/未标学期）、总学分 2 位去尾零');

  // ── 首次进入：本地旧库快照（11 行 / 160 学分），0 网络 ──
  final state = DeclarativeFlow.fromDocument(flows, 'refreshPlanState');
  final rows = [
    for (var index = 0; index < 11; index++)
      {
        'courseCode': 'C$index',
        'courseName': '合成课程$index',
        // 行内学分合计 155（≠160）：证明总学分取自宿主 `planTotalCredits`，不是求和。
        'credit': index == 0 ? 55.0 : 10.0,
        'semester': index < 6 ? 1 : 2,
        'hours': 32,
        'isDegree': index < 2,
      },
  ];
  final stateRun = await _run(state, vars: {
    'planCourses': const <Object?>[],
    'planCourseRows': rows,
    'planMajorText': '合成专业',
    'planCollegeText': '合成学院',
    'planVersionText': '2024',
    'planIssueText': '',
    'planFetchedAtText': '已缓存',
    'planTotalCredits': 160.0,
  });
  _expect(stateRun['planPdfHasAny'] == true, '旧库有课程时 planPdfHasAny 应为 true');
  _expect(stateRun['planCourseRowCount'] == 11, 'planCourseRowCount = ${stateRun['planCourseRowCount']}');
  _expect(stateRun['planTotalCreditsText'] == '160', 'planTotalCreditsText = ${stateRun['planTotalCreditsText']}');
  _expect(stateRun['planMajorText'] == '合成专业', 'planMajorText = ${stateRun['planMajorText']}');
  _expect(stateRun['planVersionText'] == '2024', 'planVersionText = ${stateRun['planVersionText']}');
  _expect(stateRun['planFetchedAtText'] == '已缓存', 'planFetchedAtText = ${stateRun['planFetchedAtText']}');
  _expect(stateRun['planIssueText'] == '', 'planIssueText = ${stateRun['planIssueText']}');
  final cachedGroups = (stateRun['planGroupedCourses'] as List).cast<Map>();
  _expect(cachedGroups.length == 11, 'planGroupedCourses = ${cachedGroups.length}');
  _expect(
    cachedGroups.first['semesterTitle48'] == '第1学期',
    'semesterTitle48 = ${cachedGroups.first['semesterTitle48']}',
  );
  // 旧库快照路径也必须合并同学期同名课程（与 PDF 流程同一套 keyFields），
  // 且条数来自 group_rows 的 groupCount，不能落回 default 1。
  final cachedDup = await _run(state, vars: {
    'planCourses': const <Object?>[],
    'planCourseRows': [
      {'courseCode': 'CS101', 'courseName': '高等数学', 'credit': 5.0, 'semester': 1, 'hours': 80, 'isDegree': true},
      {'courseCode': 'CS101', 'courseName': '高 等 数 学', 'credit': 5.0, 'semester': 1, 'hours': 80, 'isDegree': true},
    ],
    'planMajorText': '合成专业',
    'planCollegeText': '合成学院',
    'planVersionText': '2024',
    'planIssueText': '',
    'planFetchedAtText': '已缓存',
    'planTotalCredits': 10.0,
  });
  final dupGroups = (cachedDup['planGroupedCourses'] as List).cast<Map>();
  _expect(dupGroups.length == 1, '旧库合并后应只剩 1 组：${jsonEncode(dupGroups)}');
  _expect(dupGroups.single['groupCount48'] == 2, '旧库合并 groupCount48 = ${dupGroups.single['groupCount48']}');
  _expect(dupGroups.single['groupCountRaw48'] == 2, '旧库合并 groupCountRaw48 = ${dupGroups.single['groupCountRaw48']}');
  _expect(dupGroups.single['creditSum48'] == 10.0, '旧库合并 creditSum48 = ${dupGroups.single['creditSum48']}');
  _expect(dupGroups.single['rawCountText48'] == '原表 2 条', '旧库合并文案 = ${dupGroups.single['rawCountText48']}');
  _expect(cachedDup['planCourseRowCount'] == 2, '旧库行数应保留原始 2 行 = ${cachedDup['planCourseRowCount']}');
  stdout.writeln(
    'OK 首次进入：refreshPlanState 只读旧库快照给出 11 行/160 学分/头卡标量，'
    '重复行合并 2 条、原始行数不变，静默要求 0 网络（传输层未被调用）',
  );

  // 总学分缺失时必须回退 `—`，而不是用行内求和凑数。
  final noTotal = await _run(state, vars: {
    'planCourses': const <Object?>[],
    'planCourseRows': rows,
    'planMajorText': '合成专业',
    'planCollegeText': '合成学院',
    'planVersionText': '2024',
    'planIssueText': '',
    'planFetchedAtText': '已缓存',
    'planTotalCredits': null,
  });
  _expect(noTotal['planTotalCreditsText'] == '—', '无总学分时 = ${noTotal['planTotalCreditsText']}');
  _expect(noTotal['planCourseRowCount'] == 11, '无总学分时行数 = ${noTotal['planCourseRowCount']}');
  stdout.writeln('OK 总学分：取宿主 planTotalCredits（行内合计 155 ≠ 160）、缺失时回退「—」');
}

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
