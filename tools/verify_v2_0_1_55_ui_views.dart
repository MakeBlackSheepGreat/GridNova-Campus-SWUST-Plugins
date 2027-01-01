// 0.1.55 UI 视图补丁独立回归：成绩明细 countFrom 计数、gradeInsights 试算接线、
// G-39/G-40/G-41 文案与有效门数口径、G-37/G-38 校验声明、补丁幂等与零网络。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_55_ui_views.dart <0.1.55目录> [0.1.54基线目录]
//
// 只用合成数据与正式 DeclarativeViews / DeclarativeFlow 执行器；
// 幂等复跑在系统临时目录进行，不改写产物目录。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _errorText = '请输入有效数字';
const String _rangeErrorText = '请检查目标绩点、课程学分和预计分数范围';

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
  String get joined => texts.join('|');
}

Map<String, Object?> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, Object?>();

String _readText(Directory dir, String name) =>
    File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync();

void _expect(bool condition, String message) {
  if (!condition) {
    stderr.writeln('FAIL $message');
    exit(1);
  }
}

Iterable<Map<String, Object?>> _walk(Object? node) sync* {
  if (node is Map) {
    yield node.cast<String, Object?>();
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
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

Iterable<T> _nodesOfType<T extends ViewNode>(ViewNode root) sync* {
  if (root is T) yield root;
  for (final child in _childNodes(root)) {
    yield* _nodesOfType<T>(child);
  }
}

String _resolveValue(
  ValueRef ref,
  Map<String, Object?>? row,
  Map<String, Object?> page,
) {
  final field = ref.field;
  if (field != null) {
    final raw = row != null && row[field] != null ? row[field] : page[field];
    return raw?.toString() ?? '';
  }
  final template = ref.template;
  if (template != null) {
    return template.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z][a-zA-Z0-9_]*)\}\}'),
      (m) {
        final name = m.group(1)!;
        final rv = row?[name] ?? page[name];
        return rv == null ? '' : rv.toString();
      },
    );
  }
  return ref.resolve(row);
}

// 模拟宿主 _buildDialogChild 在 revealResults=true/false 下的结果门控。
void _renderDialogResult(
  ViewNode node,
  Map<String, Object?> dialogRow,
  Map<String, Object?> pageData, {
  required Set<String> resultKeys,
  required Set<String> gateVars,
  required bool revealResults,
  required _Rendered out,
}) {
  final effectiveRow = <String, Object?>{...dialogRow};
  if (!revealResults) {
    for (final key in resultKeys) {
      effectiveRow[key] = '';
    }
  }
  if (node is V2WhenSpec) {
    if (node.varName != null) {
      if (!revealResults && gateVars.contains(node.varName)) return;
      final value = effectiveRow[node.varName!] ?? pageData[node.varName!];
      bool eq(Object? expected) =>
          value == expected ||
          (value != null &&
              expected != null &&
              value.toString() == expected.toString());
      final matches = node.varNotEquals != null
          ? !eq(node.varNotEquals)
          : eq(node.varEquals);
      if (!matches) return;
    } else {
      return;
    }
    for (final child in node.children) {
      _renderDialogResult(
        child,
        effectiveRow,
        pageData,
        resultKeys: resultKeys,
        gateVars: gateVars,
        revealResults: revealResults,
        out: out,
      );
    }
  } else if (node is V2TextSpec) {
    if (!revealResults && _refsOf(node.value).any(resultKeys.contains)) {
      return;
    }
    final text = _resolveValue(node.value, effectiveRow, pageData);
    if (text.isNotEmpty) out.texts.add(text);
  } else if (node is V2PanelSpec) {
    for (final child in node.children) {
      _renderDialogResult(
        child,
        effectiveRow,
        pageData,
        resultKeys: resultKeys,
        gateVars: gateVars,
        revealResults: revealResults,
        out: out,
      );
    }
  }
}

Set<String> _refsOf(ValueRef ref) {
  final names = <String>{};
  if (ref.field != null) names.add(ref.field!);
  final template = ref.template;
  if (template != null) {
    for (final m in RegExp(
      r'\{\{([a-zA-Z][a-zA-Z0-9_]*)\}\}',
    ).allMatches(template)) {
      names.add(m.group(1)!);
    }
  }
  return names;
}

Map<String, Object?> _grade(
  String name, {
  required String semesterId,
  required num? credit,
  num? score,
  num? gradePoint,
  String? scoreText,
  String courseType = '必修',
}) {
  final passed = score != null
      ? score >= 60
      : (scoreText == null || !scoreText.contains('不及格'));
  return {
    'courseName': name,
    'semesterId': semesterId,
    'credit': credit,
    'score': score,
    'gradePoint': gradePoint,
    'scoreText': scoreText,
    'courseType': courseType,
    'nature': courseType,
    'passed': passed,
  };
}

int _expectedSampleCount(List<Map<String, Object?>> rows) {
  var n = 0;
  for (final row in rows) {
    final credit = (row['credit'] as num?)?.toDouble() ?? 0;
    final score = row['score'];
    final gp = row['gradePoint'];
    final hasScore =
        score is num ||
        (score is String && double.tryParse(score.trim()) != null);
    final hasGp =
        gp is num || (gp is String && double.tryParse(gp.trim()) != null);
    if (credit > 0 && (hasScore || hasGp)) n++;
  }
  return n;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_55_ui_views.dart <0.1.55-dir> [0.1.54-baseline-dir]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  _expect(dir.existsSync(), '目录不存在：${dir.path}');

  final manifest = _readJson(dir, 'manifest.json');
  final flowsRaw = _readJson(dir, 'flows.json');
  final viewsRaw = _readJson(dir, 'views.json');
  _expect(manifest['version'] == '0.1.55', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange 必须为 >=1.6.0 <2.0.0，实际 ${manifest['hostRange']}',
  );
  final parsed = DeclarativeViews.parse(viewsRaw);
  _expect(parsed.pageIds.length == 9, '页面数应为 9，实际 ${parsed.pageIds.length}');
  final academics = parsed.page('academics');
  _expect(academics != null, 'academics 页解析失败');

  if (args.length == 2) {
    final baseDir = Directory(args[1]);
    _expect(baseDir.existsSync(), '基线目录不存在：${baseDir.path}');
    _expect(
      _readText(dir, 'flows.json') == _readText(baseDir, 'flows.json'),
      '0.1.55 flows.json 必须与 0.1.54 完全一致',
    );
    final baseViews = _readJson(baseDir, 'views.json');
    final pages = (viewsRaw['pages'] as Map).cast<String, Object?>();
    final basePages = (baseViews['pages'] as Map).cast<String, Object?>();
    for (final key in basePages.keys) {
      if (key == 'academics') continue;
      _expect(
        jsonEncode(pages[key]) == jsonEncode(basePages[key]),
        '非目标页面 $key 不得被修改',
      );
    }
    stdout.writeln('OK 链式边界：flows 与 0.1.54 逐字节一致，非 academics 页面零改动');
  }

  // 补丁原地幂等（临时目录连续两次执行）。
  final tmp = Directory.systemTemp.createTempSync('gn55_views_idem_');
  try {
    for (final name in ['views.json', 'flows.json']) {
      File(
        '${tmp.path}${Platform.pathSeparator}$name',
      ).writeAsStringSync(_readText(dir, name), flush: true);
    }
    final script = File(
      Platform.script.toFilePath(),
    ).parent.uri.resolve('patch_v2_0_1_55_views.py').toFilePath();
    final py = Platform.isWindows ? 'python' : 'python3';
    final first = await Process.run(py, [script, '--target', tmp.path]);
    _expect(first.exitCode == 0, '第一次补丁失败：${first.stderr}');
    final onceViews = _readText(tmp, 'views.json');
    final onceFlows = _readText(tmp, 'flows.json');
    final second = await Process.run(py, [script, '--target', tmp.path]);
    _expect(second.exitCode == 0, '第二次补丁失败：${second.stderr}');
    _expect(
      _readText(tmp, 'views.json') == onceViews &&
          _readText(tmp, 'flows.json') == onceFlows,
      '补丁必须原地幂等',
    );
    _expect(
      onceViews == jsonEncode(viewsRaw) ||
          jsonDecode(onceViews).toString() == viewsRaw.toString() ||
          _deepEqualJson(jsonDecode(onceViews), viewsRaw),
      '产物 views.json 应为补丁直接结果',
    );
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('OK schema 解析、hostRange 1.6.0 与补丁原地幂等通过');

  // 成绩明细 countFrom 计数契约。
  final rawAcademics = (viewsRaw['pages'] as Map)['academics'] as Map;
  final detailCollapsibles = _walk(
    rawAcademics,
  ).where((n) => n['type'] == 'collapsible' && n['title'] == '成绩明细').toList();
  _expect(detailCollapsibles.length == 2, '成绩明细折叠区应为可见+隐藏共 2 个');
  for (final block in detailCollapsibles) {
    _expect(
      block['subtitle'] == '共 {{count}} 门',
      '副标题必须为「共 {{count}} 门」：$block',
    );
    _expect(
      block['countFrom'] == 'gradeFilteredRows',
      'countFrom 必须为 gradeFilteredRows',
    );
    _expect(
      !jsonEncode(block['subtitle']).contains('statsCourseCount') &&
          !jsonEncode(block).contains('筛选后 {{gradeFilteredCount}} 门'),
      '不得残留 statsCourseCount 或旧筛选副标题',
    );
  }
  final visibleDetail = detailCollapsibles.firstWhere(
    (b) => _walk(
      b,
    ).any((n) => n['type'] == 'collection' && n['bind'] == 'gradeFilteredRows'),
  );
  final detailCol = _nodesOfType<V2CollectionSpec>(
    academics!.root,
  ).singleWhere((c) => c.id == 'gradesList');
  _expect(detailCol.bind == 'gradeFilteredRows', '明细列表仍绑定 gradeFilteredRows');
  final typedCollapsibles = _nodesOfType<V2CollapsibleSpec>(
    academics.root,
  ).where((c) => c.countFrom == 'gradeFilteredRows').toList();
  _expect(typedCollapsibles.length == 2, 'V2CollapsibleSpec 解析 countFrom 失败');
  stdout.writeln(
    'OK 明细计数：可见/隐藏副标题统一「共 {{count}} 门」+ countFrom=gradeFilteredRows（忽略 ${visibleDetail['id']} 额外字段）',
  );

  // 试算弹窗声明契约。
  final dialogs = _nodesOfType<V2DialogSpec>(academics.root)
      .where(
        (d) => d.title != null && d.fields.any((f) => f.name == 'targetGpa'),
      )
      .toList();
  _expect(dialogs.length == 1, '绩点试算弹窗应恰好 1 个');
  final dialog = dialogs.single;
  _expect(dialog.action == 'trialGpa', '弹窗动作键保留 trialGpa，实际 ${dialog.action}');
  _expect(
    academics.actions['trialGpa'] == 'gradeInsights',
    'actions[trialGpa] 必须指向 gradeInsights，实际 ${academics.actions['trialGpa']}',
  );
  final rawDialogs = _walk(
    rawAcademics,
  ).where((n) => n['type'] == 'dialog' && n['title'] == '绩点试算').toList();
  _expect(
    jsonEncode(rawDialogs.single['seed']) ==
        jsonEncode({'grades': 'gradesInScope'}),
    '弹窗 seed 必须为 {grades: gradesInScope}，实际 ${rawDialogs.single['seed']}',
  );
  _expect(
    !academics.actionReloadOnLoad.contains('trialGpa'),
    'actionReloadOnLoad 不得再对 trialGpa 触发整页 onLoad',
  );
  final target = dialog.fields.firstWhere((f) => f.name == 'targetGpa');
  final credits = dialog.fields.firstWhere((f) => f.name == 'projectedCredits');
  final score = dialog.fields.firstWhere((f) => f.name == 'projectedScore');
  _expect(
    target.min?.resolve() == '0' && target.max?.resolve() == '5',
    'targetGpa 区间 [0,5]，实际 ${target.min?.resolve()}..${target.max?.resolve()}',
  );
  _expect(
    credits.min?.resolve() == '0' && credits.exclusiveMin,
    'projectedCredits min=0 且 exclusiveMin，实际 ${credits.min?.resolve()} / ${credits.exclusiveMin}',
  );
  _expect(
    score.min?.resolve() == '0' && score.max?.resolve() == '100',
    'projectedScore 区间 [0,100]',
  );
  for (final field in [target, credits, score]) {
    _expect(field.keyboard == 'decimal', '${field.name} keyboard 须为 decimal');
    _expect(field.errorText == _errorText, '${field.name} errorText 不符');
    _expect(
      field.rangeErrorText == _rangeErrorText,
      '${field.name} rangeErrorText 不符',
    );
    _expect(
      field.defaultValue.resolve(null) == fDefaultFor(field.name),
      '${field.name} 默认值不符，实际 ${field.defaultValue.resolve(null)}',
    );
  }
  for (final node in _dialogResultRefs(dialog.children)) {
    _expect(
      const {
        'insightsProjectedLine',
        'insightsReachableText',
        'insightsReachLine',
        'insightsUnreachableLine',
      }.contains(node),
      '结果区只允许引用 insights* 输出，发现：$node',
    );
  }
  for (final row in _nodesOfType<V2RowSpec>(academics.root)) {
    _expect(
      row.flex.isEmpty || row.flex.length == row.children.length,
      'Row flex 长度与 children 不一致',
    );
  }
  stdout.writeln(
    'OK 试算接线：trialGpa→gradeInsights、seed=gradesInScope、G-37/G-38 字段校验与 insights 结果绑定',
  );

  final transport = _NoTransport();
  Future<Map<String, Object>> runFlow(
    String flowId,
    Map<String, Object?> vars, {
    Map<String, String>? stored,
  }) async {
    final storage = MemoryPluginStorage();
    for (final entry in (stored ?? const <String, String>{}).entries) {
      await storage.write(_pluginId, entry.key, entry.value);
    }
    final flow = DeclarativeFlow.fromDocument(flowsRaw, flowId);
    final result = await flow.run(
      broker: HostBroker(
        transport: transport,
        storage: storage,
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

  const sem1 = '2026-2027-1';
  const sem2 = '2025-2026-2';
  final grades = <Map<String, Object?>>[
    _grade('高数', semesterId: sem1, credit: 3, score: 80),
    _grade('物理', semesterId: sem1, credit: 3, score: 55),
    _grade('体育', semesterId: sem1, credit: 1, gradePoint: 2.5),
    _grade('军训', semesterId: sem1, credit: 0, score: 95),
    _grade('通识', semesterId: sem1, credit: 2, scoreText: '通过'),
    _grade('英语', semesterId: sem2, credit: 4, score: 90),
  ];
  final semesters = const [
    {'id': sem2, 'name': '上学期', 'startDate': '2026-02-20'},
    {'id': sem1, 'name': '本学期', 'startDate': '2026-08-31'},
  ];

  final resultKeys = <String>{
    'insightsProjectedLine',
    'insightsReachLine',
    'insightsUnreachableLine',
  };
  const gateVars = <String>{'insightsProjectedLine'};
  final dialogFieldsRow = <String, Object?>{
    for (final f in dialog.fields)
      f.name: _resolveValue(f.defaultValue, null, const {}),
  };

  String renderTrial(Map<String, Object?> pageData, {bool reveal = true}) {
    final out = _Rendered();
    for (final child in dialog.children) {
      _renderDialogResult(
        child,
        dialogFieldsRow,
        pageData,
        resultKeys: resultKeys,
        gateVars: gateVars,
        revealResults: reveal,
        out: out,
      );
    }
    return out.joined;
  }

  // 默认学期（全部记录含两学期 6 行，有效样本 N=4：3/80 + 3/55 + 1/gp2.5 + 4/90）。
  final semDefault = await runFlow('setGradeSemester', {
    'grades': grades,
    'semesters': semesters,
    'planDegreeCourses': const [],
    'gradeSemesterScope': '',
  });
  final scopedAll = (semDefault['gradesInScope'] as List).cast<Map>();
  _expect(scopedAll.length == 6, '默认范围应有 6 行成绩，实际 ${scopedAll.length}');
  final allDefault = await runFlow('gradeInsights', {
    ...semDefault,
    'grades': semDefault['gradesInScope'],
    'targetGpa': '2.5',
    'projectedCredits': '3',
    'projectedScore': '85',
  });
  _expect(
    allDefault['insightsSampleCount'] == 4,
    '全量范围有效样本应为 4（0学分/纯文字排除），实际 ${allDefault['insightsSampleCount']}',
  );
  final allRendered = renderTrial({...semDefault, ...allDefault});
  _expect(allRendered.startsWith('试算后绩点 '), '应渲染 G-39 标题原文：$allRendered');
  _expect(
    allRendered.contains('（按当前4门有效成绩计算）'),
    'G-39 N 门样本文案未对齐：$allRendered',
  );
  // 首开/失败/输入变化（宿主 revealResults=false）不显示任何旧结果。
  _expect(
    renderTrial(allDefault, reveal: false).isEmpty,
    'revealResults=false 时不得显示任何试算结果',
  );
  _expect(
    renderTrial(const <String, Object?>{'gradeFilteredCount': 6}).isEmpty,
    '页面 gradeFilteredCount 变化本身不得冒充试算结果（gate=insightsProjectedLine）',
  );

  // 切到本学期 sem1：5 行（3 门有效：C=7, P=11.5），试算 t=2.0/c=3/s=80 -> 2.05 / 78.3。
  final semOne = await runFlow(
    'setGradeSemester',
    {
      'grades': grades,
      'semesters': semesters,
      'planDegreeCourses': const [],
      'gradeSemesterScope': sem1,
    },
    stored: {'grade_semester_scope': sem1},
  );
  final scopedOne = (semOne['gradesInScope'] as List).cast<Map>();
  _expect(scopedOne.length == 5, 'sem1 范围应有 5 行，实际 ${scopedOne.length}');
  final nSem1 = _expectedSampleCount(scopedOne.cast<Map<String, Object?>>());
  _expect(nSem1 == 3, 'sem1 手工有效门数应为 3，实际 $nSem1');
  final trialSem1 = await runFlow('gradeInsights', {
    ...semOne,
    'grades': semOne['gradesInScope'],
    'targetGpa': '2.0',
    'projectedCredits': '3',
    'projectedScore': '80',
  });
  final textSem1 = renderTrial({...semOne, ...trialSem1});
  _expect(
    textSem1 == '试算后绩点 2.05|达到目标约需 78.3 分（按当前3门有效成绩计算）',
    'G-39/G-41 本学期口径两行精确文案不符：$textSem1',
  );

  // 明细副标题计数（countFrom=gradeFilteredRows 对应集合行数）随筛选走 8→1→0。
  const detailFilterGrades = [
    (name: '高等数学', type: '必修', score: 92),
    (name: '线性代数', type: '必修', score: 55),
    (name: '大学英语', type: '限选', score: 84),
    (name: '大学物理', type: '必修', score: 56),
    (name: '数据结构', type: '必修', score: 45),
    (name: '体育（一）', type: '必修', score: 77),
    (name: '概率论', type: '必修', score: 66),
    (name: '程序设计', type: '任选', score: 58),
  ];
  final filterBaseRows = [
    for (final g in detailFilterGrades)
      _grade(
        g.name,
        semesterId: sem1,
        credit: 2,
        score: g.score,
        courseType: g.type,
      ),
  ];
  final filterSeedVars = {
    'grades': filterBaseRows,
    'gradeDegreeRows': filterBaseRows,
    'gradeSemesterScope': sem1,
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeQuery': '',
    'gradeSort': '',
  };
  final fAll = await runFlow('setGradeFilters', filterSeedVars);
  final fOne = await runFlow('setGradeFilters', {
    ...filterSeedVars,
    'gradeQuery': '大学物理',
  });
  final fZero = await runFlow('setGradeFilters', {
    ...filterSeedVars,
    'gradeQuery': '不存在的课程',
  });
  final counts8_1_0 = [
    (fAll['gradeFilteredRows'] as List).length,
    (fOne['gradeFilteredRows'] as List).length,
    (fZero['gradeFilteredRows'] as List).length,
  ];
  _expect(
    jsonEncode(counts8_1_0) == jsonEncode(const [8, 1, 0]),
    '筛选后 gradeFilteredRows 计数应为 8→1→0，实际 $counts8_1_0',
  );
  // countFrom='gradeFilteredRows' 在宿主中匹配的是 collection.id 或空回退第一个；
  // 此处同时核对可见明细 collection 的 id 与 countFrom 指向关系。
  _expect(detailCol.id == 'gradesList', '明细 collection id 应为 gradesList');
  _expect(
    !textSem1.contains('大学') &&
        !textSem1.contains('{{') &&
        !textSem1.contains('statsCourseCount'),
    '结果不得残留模板或未使用变量',
  );

  // 切到上学期 sem2：1 行（N=1，C=4，P=16），t=3.5/c=3/s=90 -> 4.00 / 78.3。
  final semTwo = await runFlow(
    'setGradeSemester',
    {
      'grades': grades,
      'semesters': semesters,
      'planDegreeCourses': const [],
      'gradeSemesterScope': sem2,
    },
    stored: {'grade_semester_scope': sem2},
  );
  final trialSem2 = await runFlow('gradeInsights', {
    ...semTwo,
    'grades': semTwo['gradesInScope'],
    'targetGpa': '3.5',
    'projectedCredits': '3',
    'projectedScore': '90',
  });
  final textSem2 = renderTrial({...semTwo, ...trialSem2});
  _expect(
    textSem2 == '试算后绩点 4.00|达到目标约需 78.3 分（按当前1门有效成绩计算）',
    '学期切换后样本与试算口径必须同步变为 N=1：$textSem2',
  );
  stdout.writeln(
    'OK G-39/G-41 UI：全量 N=4、sem1 N=3（含挂科55分、排除0学分与纯文字）→「试算后绩点 2.05」「达到目标约需 78.3 分（按当前3门有效成绩计算）」、sem2 N=1，且首开/未揭示态零结果',
  );

  // G-40 不可达 UI 文案。
  final unreachable = await runFlow('gradeInsights', {
    ...semOne,
    'grades': semOne['gradesInScope'],
    'targetGpa': '3.5',
    'projectedCredits': '3',
    'projectedScore': '90',
  });
  final unreachableText = renderTrial({...semOne, ...unreachable});
  _expect(
    unreachableText == '试算后绩点 2.35|按输入学分计算，目标超过五分制上限',
    'G-40 不可达两行文案不符：$unreachableText',
  );
  _expect(!unreachableText.contains('达到目标约需'), '不可达时不得渲染可达文案');
  _expect(
    renderTrial({...semOne, ...unreachable}, reveal: false).isEmpty,
    '失败/重算前 reveal=false 必须清空不可达旧结果',
  );
  stdout.writeln(
    'OK G-40 UI：不可达「试算后绩点 2.35」+「按输入学分计算，目标超过五分制上限」，且 reveal=false 清空',
  );

  // flow 层越界/非数值输入抛 FLOW_INPUT_INVALID（由弹窗映射 rangeErrorText/errorText）。
  for (final invalid in const [
    ('5.1', '3', '90'),
    ('-0.1', '3', '90'),
    ('3.5', '0', '90'),
    ('3.5', '-1', '90'),
    ('3.5', '3', '100.1'),
    ('3.5', '3', '-0.1'),
    ('abc', '3', '90'),
    ('3.5', 'NaN', '90'),
    ('3.5', '3', 'Infinity'),
  ]) {
    var code = '';
    try {
      await runFlow('gradeInsights', {
        'grades': scopedOne,
        'targetGpa': invalid.$1,
        'projectedCredits': invalid.$2,
        'projectedScore': invalid.$3,
      });
    } on PluginFailure catch (failure) {
      code = failure.code;
    }
    _expect(
      code == 'FLOW_INPUT_INVALID',
      '越界 $invalid 错误码应为 FLOW_INPUT_INVALID，实际 $code',
    );
  }
  _expect(transport.calls == 0, '全程网络请求次数必须为 0，实际 ${transport.calls}');
  stdout.writeln(
    'OK G-37/G-38 flow 层：9 组非数字/越界输入全部 FLOW_INPUT_INVALID，且全程 0 网络',
  );

  stdout.writeln('ALL PASS verify_v2_0_1_55_ui_views');
}

String fDefaultFor(String name) => switch (name) {
  'targetGpa' => '3.50',
  'projectedCredits' => '3',
  'projectedScore' => '85',
  _ => '',
};

bool _deepEqualJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEqualJson(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEqualJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

Set<String> _dialogResultRefs(List<ViewNode> children) {
  final refs = <String>{};
  void visit(ViewNode node) {
    if (node is V2TextSpec) refs.addAll(_refsOf(node.value));
    if (node is V2WhenSpec && node.varName != null) refs.add(node.varName!);
    for (final child in _childNodes(node)) {
      visit(child);
    }
  }

  for (final child in children) {
    visit(child);
  }
  return refs;
}
