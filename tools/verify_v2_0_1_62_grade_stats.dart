// 0.1.62 成绩统计空值口径切片独立验证（矩阵 G-01 / G-13 / G-14 / G-21 / G-27）。
//
// 覆盖：
// 1. 视图零改动：views.json 与基线逐字节一致；
// 2. 流程最小改动：只有 refreshAcademics / setGradeSemester 两个流程各插一个
//    w62WeightedText 归一化步骤并改写同名 emit，其余流程逐字节一致；
// 3. 行为：用真实补丁步骤组探针执行 grade_stats → w62WeightedText → emit，
//    断言「加权平均分为 0 → --」「有数值 → 保留 1 位小数」「GPA 满绩 5.00 截断」；
// 4. 成绩筛选链路：分布/计数随「只看不及格」收敛（G-21），
//    口径说明取筛选后前 5 条（G-27），必修绩点按 requiredCredit 门槛（G-13）；
// 5. manifest 口径与 0 网络。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_62_grade_stats.dart \
//     <0.1.62-dir> [baseline-dir]
//
// 只用合成数据与正式 DeclarativeFlow 执行器；0 网络、0 设备、不写产物目录。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _patchedFlows = 'refreshAcademics,setGradeSemester';
const String _stepId = 'w62WeightedText';
const String _textVar = 'statsWeightedText';
const String _pattern = r'^(?!0(?:\.0+)?$)([\s\S]+)$';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('成绩统计验证不应发起网络请求：${request.url}');
  }
}

Map<String, dynamic> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, dynamic>();

List<int> _readBytes(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsBytesSync();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

bool _sameJson(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

Future<Map<String, Object>> _runFlow(
  Map<String, Object?> document,
  String flowId,
  Map<String, Object?> vars,
) async {
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final flow = DeclarativeFlow.fromDocument(document, flowId);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return result.outputs;
}

Map<String, Object?> _gradeRow(
  String id,
  String name, {
  required String type,
  required String nature,
  required num credit,
  num? score,
  num? point,
  required bool passed,
}) => {
  'id': id,
  'courseName': name,
  'courseCode': '',
  'semesterId': '2026-2027-1',
  'score': score,
  'scoreText': '',
  'scoreDisplay': score == null ? '--' : '$score',
  'scoreTone': !passed ? 'danger' : 'success',
  'metaLine': '$type · ${credit.toInt()} 学分',
  'credit': credit,
  'gradePoint': point,
  'courseType': type,
  'nature': nature,
  'passed': passed,
};

/// 8 门：3 门必修（含 1 门不及格）、3 门选修、2 门文字成绩无分数。
List<Map<String, Object?>> _grades() => [
  _gradeRow(
    'g1',
    '高等数学',
    type: '必修',
    nature: '学科基础',
    credit: 5,
    score: 92,
    point: 4.2,
    passed: true,
  ),
  _gradeRow(
    'g2',
    '大学物理',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 56,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    'g3',
    '线性代数',
    type: '必修',
    nature: '学科基础',
    credit: 3,
    score: 78,
    point: 2.8,
    passed: true,
  ),
  _gradeRow(
    'g4',
    'Data Structures',
    type: '限选',
    nature: '通识',
    credit: 3,
    score: 88,
    point: 3.8,
    passed: true,
  ),
  _gradeRow(
    'g5',
    '音乐鉴赏',
    type: '任选',
    nature: '通识',
    credit: 2,
    score: 65,
    point: 1.5,
    passed: true,
  ),
  _gradeRow(
    'g6',
    '体育（一）',
    type: '体育',
    nature: '公共基础',
    credit: 1,
    score: 90,
    point: 4,
    passed: true,
  ),
  _gradeRow('g7', '军事理论', type: '必修', nature: '公共基础', credit: 2, passed: true),
  _gradeRow('g8', '程序设计', type: '限选', nature: '通识', credit: 0, passed: true),
];

List<String> _names(Map<String, Object> out, String key) => [
  for (final row in (out[key] as List? ?? const []).cast<Map>())
    '${row['courseName']}',
];

Map<String, Object?> _flowOf(Map<String, Object?> document, String id) =>
    ((document['flows'] as Map)[id] as Map).cast<String, Object?>();

List<Map> _stepsOf(Map<String, Object?> flow) =>
    (flow['steps'] as List).cast<Map>();

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run verify_v2_0_1_62_grade_stats.dart '
      '<0.1.62-dir> [baseline-dir]',
    );
    exit(2);
  }
  final target = Directory(args[0]).absolute;
  final baseline = args.length > 1
      ? Directory(args[1]).absolute
      : Directory(
          '${target.parent.path}${Platform.pathSeparator}0.1.61',
        ).absolute;
  _expect(target.existsSync(), '目标目录不存在：${target.path}');
  _expect(baseline.existsSync(), '基线目录不存在：${baseline.path}');

  // 1. 视图零改动
  final viewsBytes = _readBytes(target, 'views.json');
  final baselineViewsBytes = _readBytes(baseline, 'views.json');
  _expect(
    viewsBytes.length == baselineViewsBytes.length,
    'views.json 长度应保持 ${baselineViewsBytes.length}，实际 ${viewsBytes.length}',
  );
  for (var i = 0; i < viewsBytes.length; i++) {
    if (viewsBytes[i] != baselineViewsBytes[i]) {
      _expect(false, 'views.json 第 $i 字节与基线不一致');
    }
  }
  print('OK G-14/1 views.json 与基线逐字节一致（${viewsBytes.length} 字节，视图零改动）');

  // 2. 流程最小改动
  final flows = _readJson(target, 'flows.json');
  final baselineFlows = _readJson(baseline, 'flows.json');
  final targetIds = (flows['flows'] as Map).keys.map((key) => '$key').toSet();
  final baselineIds = (baselineFlows['flows'] as Map).keys
      .map((key) => '$key')
      .toSet();
  _expect(
    _sameJson(targetIds.toList()..sort(), baselineIds.toList()..sort()),
    '流程集合应与基线一致',
  );
  final patched = _patchedFlows.split(',');
  for (final id in targetIds) {
    if (patched.contains(id)) continue;
    _expect(
      _sameJson(_flowOf(flows, id), _flowOf(baselineFlows, id)),
      '未纳入切片范围的流程 $id 不应改动',
    );
  }
  for (final id in patched) {
    final targetSteps = _stepsOf(_flowOf(flows, id));
    final baselineSteps = _stepsOf(_flowOf(baselineFlows, id));
    _expect(
      targetSteps.length == baselineSteps.length + 1,
      '$id 步数应为 ${baselineSteps.length + 1}，实际 ${targetSteps.length}',
    );
    final statsIndex = targetSteps.indexWhere(
      (step) => step['op'] == 'grade_stats',
    );
    _expect(statsIndex >= 0, '$id 缺少 grade_stats');
    final insertIndex = targetSteps.indexWhere((step) => step['id'] == _stepId);
    _expect(insertIndex >= 0, '$id 缺少 $_stepId');
    _expect(
      insertIndex == statsIndex + 1,
      '$id 的 $_stepId 应紧跟 grade_stats，实际位置 $insertIndex / $statsIndex',
    );
    _expect(
      _sameJson(targetSteps[insertIndex], {
        'id': _stepId,
        'op': 'extract',
        'input': _textVar,
        'format': 'regex',
        'pattern': _pattern,
        'group': 1,
        'optional': true,
        'default': '--',
        'saveAs': _stepId,
      }),
      '$id 的 $_stepId 内容与预期不一致：${jsonEncode(targetSteps[insertIndex])}',
    );
    final withoutInsert = [
      for (var i = 0; i < targetSteps.length; i++)
        if (i != insertIndex) targetSteps[i],
    ];
    _expect(
      withoutInsert.length == baselineSteps.length,
      '$id 去掉归一化步骤后步数与基线不一致',
    );
    var emitRewrites = 0;
    for (var i = 0; i < baselineSteps.length; i++) {
      final before = baselineSteps[i];
      final after = withoutInsert[i];
      _expect(before['id'] == after['id'], '$id 第 $i 步 id 变化');
      if (_sameJson(before, after)) continue;
      _expect(
        before['op'] == 'emit' && before['saveAs'] == _textVar,
        '$id 第 $i 步出现预期外改动：${jsonEncode(before)} -> ${jsonEncode(after)}',
      );
      _expect(
        before['input'] == _textVar && after['input'] == _stepId,
        '$id 的 ${before['id']} input 应改为 $_stepId',
      );
      emitRewrites++;
    }
    _expect(emitRewrites == 1, '$id 应恰好改写 1 处 emit，实际 $emitRewrites');
  }
  print('OK G-14/2 flows 仅两流程各插 1 步 + 改 1 处 emit，其余流程逐字节一致');

  // 3. manifest 口径
  final manifest = _readJson(target, 'manifest.json');
  final baselineManifest = _readJson(baseline, 'manifest.json');
  _expect(manifest['version'] == '0.1.62', 'manifest version 应为 0.1.62');
  _expect(
    manifest['hostRange'] == baselineManifest['hostRange'],
    'hostRange 应继承基线 ${baselineManifest['hostRange']}，实际 ${manifest['hostRange']}',
  );
  _expect(
    _sameJson(manifest['permissions'], baselineManifest['permissions']),
    'permissions 应与基线一致',
  );
  _expect(
    _sameJson(manifest['contributes'], baselineManifest['contributes']),
    'contributes 应与基线一致',
  );
  final features = (manifest['features'] as List).cast<String>();
  final baselineFeatures = (baselineManifest['features'] as List)
      .cast<String>();
  _expect(features.length == baselineFeatures.length, 'features 数量应与基线一致');
  _expect(
    _sameJson(
      features.sublist(0, features.length - 1),
      baselineFeatures.sublist(0, baselineFeatures.length - 1),
    ),
    'features 除末项外应与基线一致',
  );
  _expect(features.last.contains('--'), 'features 末项应写明加权平均分空值「--」');
  for (final item in features) {
    _expect(item.length <= 80, 'features 条目超过 80 字：$item');
  }
  print('OK G-14/3 manifest 0.1.62，hostRange/权限/contributes 继承基线');

  // 4. 探针：真实补丁步骤 + 合成成绩
  final statsStep = _stepsOf(
    _flowOf(flows, 'refreshAcademics'),
  ).firstWhere((step) => step['op'] == 'grade_stats');
  final transformStep = _stepsOf(
    _flowOf(flows, 'refreshAcademics'),
  ).firstWhere((step) => step['id'] == _stepId);
  final probeDocument = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probe': {
        'id': 'probe',
        'steps': [
          {...statsStep, 'id': 'probeStats', 'input': 'probeRows'},
          transformStep,
          {
            'id': 'probeEmit',
            'op': 'emit',
            'input': _stepId,
            'saveAs': _textVar,
          },
          {
            'id': 'probeEmitGpa',
            'op': 'emit',
            'input': 'statsGpaText',
            'saveAs': 'probeGpaText',
          },
          {
            'id': 'probeEmitRequired',
            'op': 'emit',
            'input': 'statsRequiredCredit',
            'saveAs': 'probeRequiredCredit',
          },
          {
            'id': 'probeEmitRequiredGpa',
            'op': 'emit',
            'input': 'statsRequiredGpaText',
            'saveAs': 'probeRequiredGpaText',
          },
          {
            'id': 'probeEmitWeightedRaw',
            'op': 'emit',
            'input': 'statsWeightedAverage',
            'saveAs': 'probeWeightedRaw',
          },
        ],
      },
    },
  };

  Future<Map<String, Object>> probe(List<Map<String, Object?>> rows) =>
      _runFlow(probeDocument, 'probe', {'probeRows': rows});

  final noRows = await probe(const []);

  // 负向基线：未打补丁的 grade_stats 直接 emit 应输出 0.0，证明 G-14 缺陷真实存在。
  final baselineStats = _stepsOf(
    _flowOf(baselineFlows, 'refreshAcademics'),
  ).firstWhere((step) => step['op'] == 'grade_stats');
  final negativeDocument = <String, Object?>{
    'schemaVersion': 2,
    'flows': {
      'probeNegative': {
        'id': 'probeNegative',
        'steps': [
          {...baselineStats, 'id': 'negStats', 'input': 'probeRows'},
          {
            'id': 'negEmit',
            'op': 'emit',
            'input': _textVar,
            'saveAs': _textVar,
          },
        ],
      },
    },
  };
  final negative = await _runFlow(negativeDocument, 'probeNegative', {
    'probeRows': const <Map<String, Object?>>[],
  });
  _expect(
    negative[_textVar] == '0.0',
    '基线未打补丁时应输出 0.0，实际 ${negative[_textVar]}',
  );
  _expect(noRows[_textVar] == '--', '空成绩时加权平均分应显示「--」，实际 ${noRows[_textVar]}');
  _expect((noRows['probeWeightedRaw'] as num?) == 0, '空成绩时原始加权平均分应为 0');
  _expect(noRows['probeGpaText'] == '0.00', '空成绩 GPA 应为 0.00');
  _expect((noRows['probeRequiredCredit'] as num?) == 0, '空成绩必修学分应为 0');

  final textOnly = await probe([
    _gradeRow(
      't1',
      '军事理论',
      type: '必修',
      nature: '公共基础',
      credit: 2,
      passed: true,
    ),
    _gradeRow('t2', '程序设计', type: '限选', nature: '通识', credit: 0, passed: true),
  ]);
  _expect(
    textOnly[_textVar] == '--',
    '只有文字成绩时加权平均分应显示「--」，实际 ${textOnly[_textVar]}',
  );
  _expect((textOnly['probeWeightedRaw'] as num?) == 0, '只有文字成绩时原始加权平均分为 0');
  _expect(
    (textOnly['probeRequiredCredit'] as num?) == 0,
    '无有效必修绩点时必修学分为 0（G-13 门槛）',
  );

  final numeric = await probe(_grades());
  final expectedWeighted =
      (92 * 5 + 56 * 4 + 78 * 3 + 88 * 3 + 65 * 2 + 90 * 1) /
      (5 + 4 + 3 + 3 + 2 + 1);
  _expect(
    numeric[_textVar] == expectedWeighted.toStringAsFixed(1),
    '有数值成绩时应保留 1 位小数 ${expectedWeighted.toStringAsFixed(1)}，'
    '实际 ${numeric[_textVar]}',
  );
  _expect(numeric[_textVar] != '--', '有数值成绩时不应输出「--」');
  _expect((numeric['probeRequiredCredit'] as num) > 0, '含必修有效绩点时应给出必修学分（G-13）');

  final full = await probe([
    _gradeRow(
      'f1',
      '满分课',
      type: '必修',
      nature: '学科基础',
      credit: 4,
      score: 100,
      point: 5,
      passed: true,
    ),
  ]);
  _expect(full['probeGpaText'] == '5.00', '百分制满分 GPA 应为 5.00（G-01）');
  _expect(full['probeRequiredGpaText'] == '5.00', '满分课必修绩点应为 5.00（G-01）');

  final justBelow = await probe([
    _gradeRow(
      'b1',
      '临界课',
      type: '必修',
      nature: '学科基础',
      credit: 4,
      score: 59.9,
      point: 0,
      passed: false,
    ),
  ]);
  _expect(
    justBelow['probeGpaText'] == '0.00',
    '59.9 分应计 0 绩点（G-01），实际 ${justBelow['probeGpaText']}',
  );
  _expect(justBelow['probeRequiredGpaText'] == '0.00', '59.9 分不计入必修绩点');
  print(
    'OK G-14/4 探针：空/文字成绩→「--」，数值成绩保留 1 位小数，'
    '满绩 5.00 与 59.9→0 截断成立（G-01/G-13/G-14）',
  );

  // 5. 成绩筛选链路：分布随筛选收敛（G-21）、口径取筛选后前 5（G-27）
  final gradeFlows = <String, Object?>{
    'schemaVersion': flows['schemaVersion'],
    'flows': {'setGradeFilters': _flowOf(flows, 'setGradeFilters')},
  };
  Future<Map<String, Object>> filter({
    String query = '',
    bool onlyFailed = false,
    String type = '',
    String sort = '',
  }) => _runFlow(gradeFlows, 'setGradeFilters', {
    'gradeDegreeRows': _grades(),
    'gradeOnlyFailed': onlyFailed,
    'gradeType': type,
    'gradeQuery': query,
    'gradeSort': sort,
  });

  int bucketTotal(Map<String, Object> out) =>
      [
            'anBucket90',
            'anBucket80',
            'anBucket70',
            'anBucket60',
            'anBucketFail',
            'anNonNumeric',
          ]
          .map((key) => (out[key] as num?)?.toInt() ?? 0)
          .fold(0, (sum, value) => sum + value);

  final all = await filter();
  _expect(
    all['gradeFilteredCount'] == 8,
    '默认应有 8 门，实际 ${all['gradeFilteredCount']}',
  );
  _expect(bucketTotal(all) == 8, '默认分布合计应为 8，实际 ${bucketTotal(all)}');
  _expect(_names(all, 'gradeExplanations').length == 5, '口径说明默认应为 5 行');

  final failed = await filter(onlyFailed: true);
  _expect(
    failed['gradeFilteredCount'] == 1,
    '只看不及格应为 1 门，实际 ${failed['gradeFilteredCount']}',
  );
  _expect(
    bucketTotal(failed) == 1,
    '只看不及格时分布合计应随筛选收敛为 1，实际 ${bucketTotal(failed)}',
  );
  _expect(
    _names(failed, 'gradeExplanations').length == 1,
    '只看不及格时口径说明应只剩 1 行，实际 ${_names(failed, 'gradeExplanations').length}',
  );
  _expect(
    _sameJson(_names(failed, 'gradeExplanations'), ['大学物理']),
    '口径说明应取筛选后课程，实际 ${_names(failed, 'gradeExplanations')}',
  );

  final typed = await filter(type: '必修');
  _expect(
    typed['gradeFilteredCount'] == 4,
    '必修应为 4 门，实际 ${typed['gradeFilteredCount']}',
  );
  _expect(
    _names(typed, 'gradeExplanations').length == 4,
    '必修只有 4 门时口径说明应为 4 行，实际 ${_names(typed, 'gradeExplanations').length}',
  );

  final narrowed = await filter(type: '必修', query: '大学');
  _expect(
    narrowed['gradeFilteredCount'] == 1,
    '必修 + 关键词应只剩 1 门，实际 ${narrowed['gradeFilteredCount']}',
  );
  _expect(
    bucketTotal(narrowed) == 1,
    '叠加筛选后分布合计应为 1，实际 ${bucketTotal(narrowed)}',
  );
  print('OK G-14/5 分布计数与口径说明随筛选收敛（G-21/G-27）');

  print('ALL PASS 0.1.62 成绩统计口径切片（合成数据，0 网络，0 设备）');
}
