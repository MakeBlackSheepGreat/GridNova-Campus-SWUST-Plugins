// 0.1.54 后端验证：成绩洞察流（试算 8 条 v5.1.1 向量 + 有效成绩门数 + 统计/
// 分布/趋势/最近对比/逐课口径），全离线；并核对 flows 链式继承 0.1.53、
// views 继承 0.1.52。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_54_flows.dart \
//     <0.1.54-dir> [0.1.53-dir] [0.1.52-dir]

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
    throw StateError('0.1.54 成绩洞察流不应发起网络请求');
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

String _readText(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

Map<String, Object?> _grade(
  String name, {
  num? credit = 1,
  num? score,
  num? gradePoint,
  String? semesterId = '',
  String? courseType = '必修',
  bool passed = true,
  String? scoreText,
}) => {
  'courseName': name,
  'semesterId': semesterId,
  'credit': credit,
  'score': score,
  'gradePoint': gradePoint,
  'passed': passed,
  'courseType': courseType,
  'nature': courseType,
  'scoreText': scoreText,
};

/// 8 条 v5.1.1 试算向量（test/v511_gpa_projection_vectors_test.dart），
/// 基线与学分改由成绩行构造：10 学分 90 分 ⇒ 4.0 绩点、10 学分。
List<Map<String, Object?>> _vectorGrades(double gpa, double credits) {
  if (credits == 0) return const [];
  final rows = <Map<String, Object?>>[];
  var remaining = credits;
  while (remaining > 0) {
    final credit = remaining >= 10 ? 10 : remaining;
    final score = 50 + gpa * 10; // 90 → 4.0，80 → 3.0，70 → 2.0，100 → 5.0
    rows.add(_grade('向量课${rows.length}', credit: credit, score: score));
    remaining -= credit;
  }
  return rows;
}

Future<Map<String, Object>> _runTrial(
  DeclarativeFlow flow, {
  required List<Map<String, Object?>> grades,
  required String target,
  required String credits,
  required String score,
}) => _run(flow, vars: {
  'grades': grades,
  'targetGpa': target,
  'projectedCredits': credits,
  'projectedScore': score,
});

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_54_flows.dart <0.1.54-dir> [0.1.53-dir] [0.1.52-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.54', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.any((feature) => feature.contains('成绩洞察与试算')),
    'features 缺少本轮标签：$features',
  );

  final flowIds = [for (final key in (flows['flows'] as Map).keys) '$key'];
  for (final flowId in flowIds) {
    DeclarativeFlow.fromDocument(flows, flowId);
  }
  _expect(flowIds.contains('gradeInsights'), '缺少 gradeInsights 流程');
  _expect(flowIds.length >= 36, '流程数 = ${flowIds.length}');
  stdout.writeln(
    'OK 声明：版本 0.1.54、hostRange 1.6.0、${flowIds.length} 条 flow 全部可解析',
  );

  if (args.length >= 2) {
    final baseFlows = _readJson(Directory(args[1]), 'flows.json');
    final base = (baseFlows['flows'] as Map).cast<String, dynamic>();
    final current = (flows['flows'] as Map).cast<String, dynamic>();
    final added = current.keys.toSet().difference(base.keys.toSet());
    _expect(added.length == 1 && added.single == 'gradeInsights', '新增 flow = $added');
    for (final entry in base.entries) {
      _expect(
        jsonEncode(entry.value) == jsonEncode(current[entry.key]),
        '${entry.key} 与 0.1.53 不一致',
      );
    }
    stdout.writeln('OK 链式基线：既有 flow 与 0.1.53 完全一致，仅新增 gradeInsights');
  }
  if (args.length >= 3) {
    final expectedViews = _readText(Directory(args[2]), 'views.json');
    _expect(
      _readText(dir, 'views.json') == expectedViews,
      'views.json 未继承 0.1.52',
    );
    stdout.writeln('OK 视图继承：views.json 与 0.1.52 逐字节一致');
  }

  final flow = DeclarativeFlow.fromDocument(flows, 'gradeInsights');

  // ── v5.1.1 试算向量 ──
  final vectors = [
    (gpa: 0.0, credits: 0.0, target: '3.5', pCredits: '2', score: '90',
      projected: '4.00', required: '85.0', reachable: '可达'),
    (gpa: 4.0, credits: 20.0, target: '4.5', pCredits: '2', score: '50',
      projected: '3.64', required: '不可达', reachable: '不可达'),
    (gpa: 3.0, credits: 30.0, target: '3.0', pCredits: '2', score: '60',
      projected: '2.88', required: '80.0', reachable: '可达'),
    (gpa: 0.0, credits: 0.0, target: '5.0', pCredits: '1', score: '100',
      projected: '5.00', required: '100.0', reachable: '可达'),
    (gpa: 5.0, credits: 10.0, target: '1.0', pCredits: '1', score: '100',
      projected: '5.00', required: '0.0', reachable: '可达'),
    (gpa: 2.0, credits: 10.0, target: '1.9', pCredits: '1', score: '100',
      projected: '2.27', required: '60.0', reachable: '可达'),
    (gpa: 0.0, credits: 0.0, target: '0.0', pCredits: '1', score: '59.9',
      projected: '0.00', required: '0.0', reachable: '可达'),
  ];
  for (final vector in vectors) {
    final out = await _runTrial(
      flow,
      grades: _vectorGrades(vector.gpa, vector.credits),
      target: vector.target,
      credits: vector.pCredits,
      score: vector.score,
    );
    _expect(
      out['insightsProjectedGpaText'] == vector.projected,
      '向量 ${vector.target}/${vector.pCredits}/${vector.score} 试算绩点 = '
      '${out['insightsProjectedGpaText']}',
    );
    _expect(
      out['insightsRequiredScoreText'] == vector.required,
      '向量 ${vector.target} 所需分数 = ${out['insightsRequiredScoreText']}',
    );
    _expect(
      out['insightsReachableText'] == vector.reachable,
      '向量 ${vector.target} 可达 = ${out['insightsReachableText']}',
    );
    _expect(
      out['insightsProjectedLine'] == '试算后绩点 ${vector.projected}',
      '文案 = ${out['insightsProjectedLine']}',
    );
  }
  // 样本门数：空成绩为 0，两个 10 学分成绩为 2。
  final emptyTrial = await _runTrial(
    flow,
    grades: const [],
    target: '3.5',
    credits: '2',
    score: '90',
  );
  _expect(emptyTrial['insightsSampleCount'] == 0, '空样本门数 = ${emptyTrial['insightsSampleCount']}');
  _expect(
    emptyTrial['insightsReachLine'] == '达到目标约需 85.0 分（按当前0门有效成绩计算）',
    '空样本文案 = ${emptyTrial['insightsReachLine']}',
  );
  final twoTrial = await _runTrial(
    flow,
    grades: _vectorGrades(4.0, 20.0),
    target: '4.5',
    credits: '2',
    score: '50',
  );
  _expect(twoTrial['insightsSampleCount'] == 2, '两门样本门数 = ${twoTrial['insightsSampleCount']}');
  _expect(
    twoTrial['insightsUnreachableLine'] == '按输入学分计算，目标超过五分制上限',
    '不可达文案 = ${twoTrial['insightsUnreachableLine']}',
  );
  stdout.writeln(
    'OK 试算：7 条向量（4.00/85.0、3.64/不可达、2.88/80.0、5.00/100.0、'
    '5.00/0.0、2.27/60.0、0.00/0.0）与「试算后绩点 / 约需 X 分」原文一致',
  );

  // 样本门数口径：credit>0 且（分数或绩点至少一项）。
  final sampleOut = await _run(flow, vars: {
    'grades': [
      _grade('有分数', credit: 3, score: 85),
      _grade('只有绩点', credit: 2, gradePoint: 2.5),
      _grade('零学分', credit: 0, score: 95),
      _grade('文字成绩', credit: 2, scoreText: '通过'),
      _grade('无学分字段', credit: null, score: 70),
    ],
    'targetGpa': '3.5',
    'projectedCredits': '3',
    'projectedScore': '85',
  });
  _expect(sampleOut['insightsSampleCount'] == 2, '样本口径门数 = ${sampleOut['insightsSampleCount']}');
  stdout.writeln('OK 有效门数：0 学分、纯文字、缺学分都排除，仅计 2 门');

  // ── 统计 / 分布 / 趋势 / 最近对比 / 逐课口径 ──
  final mixed = await _run(flow, vars: {
    'grades': [
      _grade('高等数学', credit: 5, score: 88, semesterId: '2026-2027-1'),
      _grade('线性代数', credit: 3, score: 55, semesterId: '2026-2027-1', passed: false),
      _grade('大学英语', credit: 4, score: 82, semesterId: '2025-2026-2', courseType: '限选'),
      _grade('体育（一）', credit: 1, gradePoint: 2.5, semesterId: '2025-2026-2'),
      _grade('军训', credit: 0, scoreText: '通过'),
    ],
    'targetGpa': '3.5',
    'projectedCredits': '3',
    'projectedScore': '85',
  });
  _expect(mixed['insightsGpaText'] == '3.43', '累计绩点 = ${mixed['insightsGpaText']}');
  _expect(mixed['insightsWeightedText'] == '77.8', '加权均分 = ${mixed['insightsWeightedText']}');
  _expect(
    mixed['insightsRequiredGpaText'] == '3.58',
    '必修绩点 = ${mixed['insightsRequiredGpaText']}',
  );
  _expect(mixed['insightsRequiredCredit'] == 6.0, '必修学分 = ${mixed['insightsRequiredCredit']}');
  _expect(mixed['insightsTotalCreditText'] == '13.0', '需修 = ${mixed['insightsTotalCreditText']}');
  _expect(mixed['insightsEarnedCreditText'] == '10.0', '已修 = ${mixed['insightsEarnedCreditText']}');
  _expect(mixed['insightsFailedCount'] == 1, '失败数 = ${mixed['insightsFailedCount']}');
  _expect(mixed['insightsCourseCount'] == 5, '课程数 = ${mixed['insightsCourseCount']}');

  _expect(mixed['insightsBucket90'] == 0, '90+ = ${mixed['insightsBucket90']}');
  _expect(mixed['insightsBucket80'] == 2, '80-89 = ${mixed['insightsBucket80']}');
  _expect(mixed['insightsBucket70'] == 0, '70-79 = ${mixed['insightsBucket70']}');
  _expect(mixed['insightsBucketFail'] == 1, '不及格 = ${mixed['insightsBucketFail']}');
  _expect(mixed['insightsNonNumeric'] == 2, '非数值 = ${mixed['insightsNonNumeric']}');

  _expect(mixed['insightsTrendCount'] == 2, '趋势学期数 = ${mixed['insightsTrendCount']}');
  final trend = (mixed['insightsTrend'] as List).cast<Map>();
  _expect(trend.length == 2, '趋势行数 = ${trend.length}');
  _expect(
    trend[0]['semesterId'] == '2025-2026-2',
    '趋势首行 = ${trend[0]['semesterId']}',
  );
  _expect(trend[0]['gpaText'] == '3.06', '趋势首行绩点 = ${trend[0]['gpaText']}');
  _expect(
    trend[0]['weightedAverageText'] == '82.0',
    '趋势首行均分 = ${trend[0]['weightedAverageText']}',
  );
  _expect(trend[1]['gpaText'] == '2.38', '趋势末行绩点 = ${trend[1]['gpaText']}');
  _expect(
    trend[1]['weightedAverageText'] == '75.6',
    '趋势末行均分 = ${trend[1]['weightedAverageText']}',
  );
  _expect(mixed['insightsHasRecentComparison'] == true, '应有最近对比');
  _expect(
    mixed['insightsRecentGpaLine'] == '2025-2026-2  3.06 → 2026-2027-1  2.38',
    '最近对比绩点行 = ${mixed['insightsRecentGpaLine']}',
  );
  _expect(
    mixed['insightsRecentWeightedLine'] == '加权均分 82.0 → 75.6',
    '最近对比均分行 = ${mixed['insightsRecentWeightedLine']}',
  );

  final explanations = (mixed['insightsExplanations'] as List).cast<Map>();
  _expect(explanations.length == 5, '逐课口径行数 = ${explanations.length}');
  _expect(
    '${explanations[1]['explanation']}' == '成绩低于 60，按学校五分制公式计为 0；按 3.0 学分加权',
    '低于 60 口径 = ${explanations[1]['explanation']}',
  );
  _expect(
    '${explanations[3]['explanation']}' == '采用教务系统提供的原始绩点；按 1.0 学分加权',
    '原始绩点口径 = ${explanations[3]['explanation']}',
  );
  _expect(
    '${explanations[4]['explanation']}' == '学分为零或缺失，不计入学分加权统计',
    '零学分口径 = ${explanations[4]['explanation']}',
  );
  stdout.writeln(
    'OK 成绩洞察：累计 3.43 / 加权 77.8 / 必修 3.58（6 学分）、需修 13.0 / '
    '已修 10.0、分布 0/2/0/1 + 非数值 2、两学期趋势 3.06→2.38 与 '
    '82.0→75.6、逐课口径含「低于 60」「原始绩点」「零学分」三分支',
  );

  // ── 参数越界：宿主抛 FLOW_INPUT_INVALID ──
  for (final invalid in const [
    (target: '5.1', credits: '1', score: '90'),
    (target: '3.5', credits: '0', score: '90'),
    (target: '3.5', credits: '1', score: '100.1'),
  ]) {
    var code = '';
    try {
      await _runTrial(
        flow,
        grades: const [],
        target: invalid.target,
        credits: invalid.credits,
        score: invalid.score,
      );
    } on PluginFailure catch (failure) {
      code = failure.code;
    }
    _expect(
      code == 'FLOW_INPUT_INVALID',
      '越界 ${invalid.target}/${invalid.credits}/${invalid.score} 错误码 = $code',
    );
  }
  stdout.writeln('OK 试算越界：5.1 / 0 学分 / 100.1 分都报 FLOW_INPUT_INVALID');

  stdout.writeln(
    'ALL PASS 0.1.54 后端：试算文案与有效门数 / 统计与必修范围 / 分布 / '
    '跨学期趋势与最近对比 / 逐课口径',
  );
}
