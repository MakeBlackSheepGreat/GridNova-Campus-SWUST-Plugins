// 0.1.56 考试视图 API 契约校验（独立 validator，不改 .55 生成物与 UI 验证器）：
// 直接复用 0.1.55 flows 里的 examBadge52* 步骤，确认 E-24/26/27/28/29/31/32/33
// 需要的行字段都存在、类型正确，并覆盖无日期/今日/1-3 天/4 天、仅开始/仅结束、
// 有/无地点与批次。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_56_exams_api.dart <0.1.56-dir>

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
    throw StateError('考试 API 校验不应发起网络请求');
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

Map<String, Object?> _row(
  String name, {
  String dateShort = '',
  String dayText = '',
  String phase = 'upcoming',
  String startTime = '',
  String endTime = '',
  String location = '',
  String seatNo = '',
  String locationLine = '',
  String examBatch = '',
  String startsAtIso = '',
  String timeRange = '',
}) => {
  'courseName': name,
  'dateShort': dateShort,
  'dateFull': dateShort.isEmpty ? '' : '12月14日',
  'dateIso': dateShort.isEmpty ? '' : '2026-12-14',
  'weekdayName': dateShort.isEmpty ? '' : '周一',
  'weekText': dateShort.isEmpty ? '' : '第15周',
  'semesterName': '2026-2027-1',
  'semesterId': '2026-2027-1',
  'id': name,
  'startTime': startTime,
  'endTime': endTime,
  'examBatch': examBatch,
  'location': location,
  'seatNo': seatNo,
  'phase': phase,
  'phaseLabel': phase,
  'timeRange': timeRange,
  'locationLine': locationLine,
  'dayText': dayText,
  'countdownText': '',
  'startsAtIso': startsAtIso,
  'isNext': false,
};

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_56_exams_api.dart <0.1.55-dir>',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final flows = _readJson(dir, 'flows.json');
  final steps = ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps'] as List;
  final byId = {
    for (final step in steps.cast<Map>()) '${step['id']}': step,
  };

  // 四条分组各自重映射后回写同名变量。
  for (final entry in const {
    'examBadge52Ongoing': 'examOngoing',
    'examBadge52Upcoming': 'examUpcoming',
    'examBadge52Pending': 'examPending',
    'examBadge52Finished': 'examFinished',
  }.entries) {
    _expect(byId.containsKey(entry.key), '缺少 ${entry.key}');
  }
  for (final entry in const {
    'e108': 'examOngoing52',
    'e109': 'examUpcoming52',
    'e110': 'examPending52',
    'e111': 'examFinished52',
  }.entries) {
    final emit = byId[entry.key];
    _expect(emit != null, '缺少 emit ${entry.key}');
    _expect('${emit!['input']}' == entry.value, '${entry.key} 输入 = ${emit['input']}');
  }

  final badgeStep = byId['examBadge52Ongoing']!;
  final fields = (badgeStep['fields'] as Map).cast<String, dynamic>();
  for (final name in const [
    'courseName',
    'dateShort',
    'weekdayName',
    'weekText',
    'startTime',
    'endTime',
    'timeRange',
    'locationText52',
    'placeLineText52',
    'examBatchText52',
    'dayText',
    'dayTone52',
    'startMark52',
    'endMark52',
    'titleTone56',
    'dateTone56',
    'phase',
    'countdownText',
  ]) {
    _expect(fields.containsKey(name), '考试行缺少字段 $name');
  }

  final mini = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'examApi': {
        'id': 'examApi',
        'steps': [
          badgeStep,
          {
            'id': 'emitRows',
            'op': 'emit',
            'input': 'examOngoing52',
            'saveAs': 'examRows',
          },
        ],
      },
    },
  }, 'examApi');
  final out = await _run(mini, vars: {
    'examOngoing': [
      // 无日期：E-27 紧凑行。
      _row('无日期', phase: 'pending'),
      // 只有开始时间：E-29 第三分支。
      _row(
        '仅开始',
        dateShort: '12/14',
        dayText: '今天',
        startTime: '10:00',
        timeRange: '10:00',
        startsAtIso: '2026-12-14T10:00:00.000',
      ),
      // 只有结束时间：startMark 为空，仍走「时间待定」。
      _row(
        '仅结束',
        dateShort: '12/14',
        endTime: '11:30',
      ),
      // 完整时间 + 地点 + 座位 + 批次：E-29/E-31/E-30。
      _row(
        '完整',
        dateShort: '12/14',
        dayText: '1 天后',
        startTime: '10:00',
        endTime: '11:30',
        timeRange: '10:00 - 11:30',
        location: '东1-101',
        seatNo: '12',
        locationLine: '东1-101 · 座位 12',
        examBatch: '第一批',
        startsAtIso: '2026-12-14T10:00:00.000',
      ),
      // 无地点只有座位：placeLineText52 会是「座位 7」，视图必须用 locationText52 守卫。
      _row(
        '仅座位',
        dateShort: '12/18',
        dayText: '5 天后',
        startTime: '09:00',
        timeRange: '09:00',
        seatNo: '7',
        locationLine: '座位 7',
        startsAtIso: '2026-12-18T09:00:00.000',
      ),
      // 已结束：muted 与空角标。
      _row(
        '已结束',
        dateShort: '12/01',
        phase: 'finished',
        startTime: '09:00',
        endTime: '10:00',
        timeRange: '09:00 - 10:00',
        startsAtIso: '2026-12-01T09:00:00.000',
      ),
    ],
  });
  final rows = (out['examRows'] as List).cast<Map>();
  _expect(rows.length == 6, '行数 = ${rows.length}');
  for (final row in rows) {
    for (final key in const [
      'courseName',
      'dateShort',
      'dayText',
      'dayTone52',
      'startMark52',
      'endMark52',
      'locationText52',
      'placeLineText52',
      'examBatchText52',
      'titleTone56',
      'dateTone56',
      'phase',
    ]) {
      _expect(row[key] is String, '${row['courseName']} 的 $key 不是 String：${row[key]}');
    }
  }

  final compact = rows[0];
  _expect(compact['dateShort'] == '', '无日期 dateShort = ${compact['dateShort']}');
  _expect(compact['dayText'] == '', '无日期 dayText = ${compact['dayText']}');
  _expect(compact['dayTone52'] == 'neutral', '无日期 tone = ${compact['dayTone52']}');

  final startOnly = rows[1];
  _expect(startOnly['startMark52'] != '', '仅开始 startMark 为空');
  _expect(startOnly['endMark52'] == '', '仅开始 endMark = ${startOnly['endMark52']}');
  _expect(startOnly['dayTone52'] == 'warning', '今天 tone = ${startOnly['dayTone52']}');
  _expect(startOnly['timeRange'] == '10:00', '仅开始 timeRange = ${startOnly['timeRange']}');

  final endOnly = rows[2];
  _expect(endOnly['startMark52'] == '', '仅结束 startMark = ${endOnly['startMark52']}');
  _expect(endOnly['endMark52'] == '', '仅结束 endMark = ${endOnly['endMark52']}');

  final full = rows[3];
  _expect(full['startMark52'] != '' && full['endMark52'] != '', '完整时间标记为空');
  _expect(full['dayTone52'] == 'warning', '1 天后 tone = ${full['dayTone52']}');
  _expect(full['locationText52'] == '东1-101', '地点 = ${full['locationText52']}');
  _expect(full['placeLineText52'] == '东1-101 · 座位 12', '地点行 = ${full['placeLineText52']}');
  _expect(full['examBatchText52'] == '第一批', '批次 = ${full['examBatchText52']}');

  final seatOnly = rows[4];
  _expect(seatOnly['locationText52'] == '', '仅座位 locationText 应为空');
  _expect(seatOnly['placeLineText52'] == '座位 7', '仅座位地点行 = ${seatOnly['placeLineText52']}');
  _expect(seatOnly['dayTone52'] == 'neutral', '5 天后 tone = ${seatOnly['dayTone52']}');

  final finished = rows[5];
  _expect(finished['phase'] == 'finished', '已结束 phase = ${finished['phase']}');
  _expect(finished['dayText'] == '', '已结束 dayText = ${finished['dayText']}');
  _expect(finished['dayTone52'] == 'neutral', '已结束 tone = ${finished['dayTone52']}');
  _expect(finished['titleTone56'] == 'muted', '已结束标题色 = ${finished['titleTone56']}');
  _expect(finished['dateTone56'] == 'muted', '已结束日期块色 = ${finished['dateTone56']}');
  _expect(full['titleTone56'] == 'onSurface', '未结束标题色 = ${full['titleTone56']}');
  _expect(full['dateTone56'] == 'accent', '未结束日期块色 = ${full['dateTone56']}');

  // E-34/E-37 的查询动作仍在 refreshAcademics 里接线。
  _expect(byId.containsKey('examSorted'), '缺少 examSorted 排序步骤');
  _expect(byId.containsKey('examWindowInRange'), '缺少 upcoming21 窗口过滤');
  _expect(byId.containsKey('examWindowOngoing'), '缺少 ongoing 并入');

  // 宿主 exam_overview 语义回归（E-04/E-05/E-06/E-16/E-26/E-36），固定 now。
  final overview = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'examOverview': {
        'id': 'examOverview',
        'steps': [
          {...byId['ex']!, 'now': 'nowVar'},
          {'id': 'eOptions', 'op': 'emit', 'input': 'examSemesterOptions', 'saveAs': 'options'},
          {'id': 'eHasAny', 'op': 'emit', 'input': 'hasAnyExam', 'saveAs': 'hasAny'},
          {'id': 'eNext', 'op': 'emit', 'input': 'nextExamCourse', 'saveAs': 'nextCourse'},
          {'id': 'eNextCountdown', 'op': 'emit', 'input': 'nextExamCountdown', 'saveAs': 'countdown'},
          {'id': 'eOngoing', 'op': 'emit', 'input': 'examOngoing', 'saveAs': 'ongoing'},
          {'id': 'eUpcoming', 'op': 'emit', 'input': 'examUpcoming', 'saveAs': 'upcoming'},
          {'id': 'ePending', 'op': 'emit', 'input': 'examPending', 'saveAs': 'pending'},
          {'id': 'eFinished', 'op': 'emit', 'input': 'examFinished', 'saveAs': 'finished'},
        ],
      },
    },
  }, 'examOverview');
  final exams = [
    _exam('进行中', '2026-12-13', '09:00', '11:00'),
    _exam('明天最早', '2026-12-14', '08:00', '09:00'),
    _exam('后天', '2026-12-15', '09:00', '10:00'),
    _exam('待确认', '2026-12-14', '', ''),
    _exam('已结束', '2026-12-01', '09:00', '10:00'),
    {
      'id': '无日期',
      'courseName': '无日期',
      'semesterId': '2026-2027-1',
      'examDate': null,
      'startTime': '',
      'endTime': '',
    },
  ];
  final overviewOut = await _run(overview, vars: {
    'exams': exams,
    'semesters': [
      {
        'id': '2026-2027-1',
        'name': '2026-2027学年第一学期',
        'startDate': '2026-09-01',
      },
    ],
    'examSemesterScope': '',
    'nowVar': '2026-12-13T10:00:00.000',
  });
  _expect(overviewOut['hasAny'] == true, 'hasAnyExam = ${overviewOut['hasAny']}');
  _expect(overviewOut['nextCourse'] == '明天最早', 'nextExamCourse = ${overviewOut['nextCourse']}');
  _expect(overviewOut['countdown'] == '还有 22 小时', '倒计时 = ${overviewOut['countdown']}');
  final options = (overviewOut['options'] as List).cast<Map>();
  _expect(options.length == 2, '学期选项 = ${options.length}');
  _expect(options.first['label'] == '全部考试', '首项 = ${options.first['label']}');
  _expect(
    options.last['label'] == '2026-2027学年第一学期',
    '学期标签 = ${options.last['label']}',
  );
  final upcoming = (overviewOut['upcoming'] as List).cast<Map>();
  _expect(upcoming.length == 1 && upcoming.single['courseName'] == '后天', '即将开始组 = $upcoming');
  _expect(
    upcoming.single['dayText'] == '2 天后',
    '后天 dayText = ${upcoming.single['dayText']}',
  );
  final pending = (overviewOut['pending'] as List).cast<Map>();
  _expect(pending.length == 2, '时间待确认组 = ${pending.length}');
  _expect(
    pending.every((row) => row['dayText'] == ''),
    '待确认不应有角标文案：${pending.map((row) => row['dayText']).toList()}',
  );
  final finishedGroup = (overviewOut['finished'] as List).cast<Map>();
  _expect(
    finishedGroup.length == 1 && finishedGroup.single['dayText'] == '',
    '已结束组 = $finishedGroup',
  );
  stdout.writeln(
    'ALL PASS 0.1.56 exams API：6 行覆盖无日期/仅开始/仅结束/完整/仅座位/已结束，'
    'dateShort、dayTone52、startMark52、endMark52、locationText52、placeLineText52、'
    'examBatchText52 均为 String；E-27/28/29/30/31/32/33 所需字段齐备；'
    'titleTone56/dateTone56 已结束 muted、未结束 onSurface/accent；'
    'exam_overview 回归（E-04/05/06/16/26/36）通过',
  );
}

Map<String, Object?> _exam(String name, String date, String start, String end) => {
  'id': name,
  'courseName': name,
  'semesterId': '2026-2027-1',
  'examDate': date,
  'startTime': start,
  'endTime': end,
};
