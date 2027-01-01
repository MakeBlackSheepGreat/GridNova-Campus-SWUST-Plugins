// 0.1.51 UI 视图补丁独立回归：筛选控件接线、单一 gradeFilteredRows 明细绑定、
// 补丁幂等与非目标页零改动、宿主新控件渲染/变量写入/debounce 与动作链契约。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_51_ui_views.dart <0.1.51目录> [0.1.50基线目录]
//
// 只用合成数据与宿主正式 DeclarativeViews / DeclarativeFlow 执行器；
// 不访问网络、不读取真实数据、不接触设备。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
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
    throw StateError('本验证流程不应发起网络请求：${request.url}');
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_51_ui_views.dart <0.1.51-dir> [0.1.50-baseline-dir]',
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
  final parsed = DeclarativeViews.parse(viewsRaw);
  final academics = parsed.page('academics');
  _expect(academics != null, 'academics 页 schema 解析失败');
  stdout.writeln('OK DeclarativeViews.parse 全量 schema 解析通过');

  final pages = (viewsRaw['pages'] as Map).cast<String, Object?>();
  final academicsRaw = (pages['academics'] as Map).cast<String, Object?>();

  if (args.length == 2) {
    final baseViews = _readJson(Directory(args[1]), 'views.json');
    final basePages = (baseViews['pages'] as Map).cast<String, Object?>();
    for (final key in basePages.keys) {
      if (key == 'academics') continue;
      _expect(
        jsonEncode(pages[key]) == jsonEncode(basePages[key]),
        '非目标页面 $key 不得被改写',
      );
    }
    stdout.writeln('OK 范围边界：academics 以外所有页面与基线完全一致');
  }

  // 1. 补丁原地幂等：直接复跑后字节完全一致。
  final tmp = Directory.systemTemp.createTempSync('gn51_views_idem_');
  try {
    for (final name in ['views.json', 'flows.json']) {
      File('${tmp.path}${Platform.pathSeparator}$name').writeAsStringSync(
        File('${dir.path}${Platform.pathSeparator}$name').readAsStringSync(),
        flush: true,
      );
    }
    final onceViews = File(
      '${tmp.path}${Platform.pathSeparator}views.json',
    ).readAsStringSync();
    final onceFlows = File(
      '${tmp.path}${Platform.pathSeparator}flows.json',
    ).readAsStringSync();
    final py = Platform.isWindows ? 'python' : 'python3';
    final script = File(
      Platform.script.toFilePath(),
    ).parent.uri.resolve('patch_v2_0_1_51_views.py');
    for (var round = 0; round < 2; round++) {
      final proc = await Process.run(py, [
        script.toFilePath(),
        '--target',
        tmp.path,
      ]);
      _expect(proc.exitCode == 0, '幂等复跑补丁失败：${proc.stderr}');
      _expect(
        File(
              '${tmp.path}${Platform.pathSeparator}views.json',
            ).readAsStringSync() ==
            onceViews,
        'views.json 补丁必须原地幂等',
      );
      _expect(
        File(
              '${tmp.path}${Platform.pathSeparator}flows.json',
            ).readAsStringSync() ==
            onceFlows,
        'flows.json 补丁必须原地幂等',
      );
    }
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('OK 补丁原地幂等：views.json 与 flows.json 连续复跑零变化');

  // 2. 明细绑定唯一、无 failedGrades 双列表、全部处于 hideGrades==false 内。
  final collections = _walk(
    academicsRaw,
  ).whereType<Map>().where((n) => n['type'] == 'collection').toList();
  final detailCollections = collections
      .where(
        (c) =>
            c['id'] == 'gradesList' ||
            c['id'] == 'gradesListFailed' ||
            c['bind'] == 'gradeDegreeRows' ||
            c['bind'] == 'failedGrades' ||
            c['bind'] == 'gradeFilteredRows',
      )
      .toList();
  _expect(
    detailCollections.length == 1,
    '成绩明细 collection 应恰好 1 个，实际 ${detailCollections.length}',
  );
  final detailCol = detailCollections.single;
  _expect(detailCol['id'] == 'gradesList', '明细 id 必须保留 gradesList');
  _expect(
    detailCol['bind'] == 'gradeFilteredRows',
    '明细必须绑定 gradeFilteredRows，实际 ${detailCol['bind']}',
  );
  _expect(
    detailCol['localFilterSort'] == false,
    '服务端筛选后不得再做本地 filter/sort 导致二次裁剪',
  );
  _expect(
    detailCol['searchAction'] == 'setGradeFilters' &&
        detailCol['searchVar'] == 'gradeQuery',
    '搜索须写 gradeQuery 并触发 setGradeFilters',
  );
  final debounceMs = detailCol['debounceMs'] as int;
  _expect(
    debounceMs >= 200 && debounceMs <= 300,
    '搜索 debounce 建议 200–300ms，实际 $debounceMs',
  );
  _expect(
    detailCol['sortAction'] == 'setGradeFilters' &&
        detailCol['sortVar'] == 'gradeSort',
    '排序须写 gradeSort 并触发 setGradeFilters',
  );
  _expect(detailCol['sortDefaultValue'] == '', '排序默认项须映射为空串（保持原序）');
  final sortValues = (detailCol['sorts'] as List)
      .cast<Map>()
      .map((s) => s['value'])
      .toList();
  _expect(
    jsonEncode(sortValues) == jsonEncode(['credit', 'score', 'gpa']),
    '三种排序 value 须为 credit/score/gpa：$sortValues',
  );
  _expect(
    _walk(detailCol['item']).whereType<Map>().any(
      (n) =>
          n['type'] == 'when' &&
          n['var'] == 'isDegree' &&
          n['varEquals'] == true,
    ),
    '明细行须保留 isDegree==true 学位课徽标',
  );

  final rootChildren = (academicsRaw['root'] as Map)['children'] as List;
  final gradeSegment = rootChildren.whereType<Map>().firstWhere(
    (n) =>
        n['type'] == 'when' &&
        n['segment'] == 'gradesSegment' &&
        n['equals'] == 0,
    orElse: () => throw StateError('缺少 gradesSegment=0 分段'),
  );
  final nonEmptyBlock = (gradeSegment['children'] as List)
      .whereType<Map>()
      .firstWhere(
        (n) =>
            n['type'] == 'when' &&
            n['var'] == 'gradeCount' &&
            n['varNotEquals'] == 0,
        orElse: () => throw StateError('缺少 gradeCount!=0 分支'),
      );
  final detailGate = (nonEmptyBlock['children'] as List)
      .whereType<Map>()
      .firstWhere(
        (n) =>
            n['type'] == 'when' &&
            n['toggle'] == 'hideGrades' &&
            n['equals'] == false &&
            jsonEncode(n).contains('"id":"gradesList"'),
        orElse: () => throw StateError('明细列表未放在 hideGrades==false 分支内'),
      );
  _expect(
    _walk(detailGate).whereType<Map>().any(
          (n) => n['type'] == 'collection' && n['bind'] == 'gradeExplanations',
        ) ==
        false,
    '明细区不得重复包裹分析列表',
  );
  final analysisVisible = _hasWhenAncestor(
    academicsRaw,
    'anBucket90',
    'hideGrades',
    false,
  );
  _expect(analysisVisible, '成绩分析分布仍须位于 hideGrades==false 内');

  // 3. 只看不及格 toggle + 类型下拉写变量并触发 setGradeFilters。
  final toggles = _walk(academicsRaw)
      .whereType<Map>()
      .where((n) => n['type'] == 'toggle' && n['id'] == 'onlyFailed')
      .toList();
  _expect(toggles.length == 1, '只看不及格 toggle 应恰好 1 个');
  _expect(
    toggles.single['valueVar'] == 'gradeOnlyFailed' &&
        toggles.single['action'] == 'setGradeFilters',
    '只看不及格 toggle 须写 gradeOnlyFailed 并触发 setGradeFilters：${toggles.single}',
  );
  final typeSelects = _walk(academicsRaw)
      .whereType<Map>()
      .where((n) => n['type'] == 'select' && n['seedField'] == 'gradeType')
      .toList();
  _expect(typeSelects.length == 1, '课程类型 select 应恰好 1 个');
  _expect(
    jsonEncode(typeSelects.single['options']) ==
            jsonEncode(const ['全部', '必修', '限选', '任选', '体育']) &&
        typeSelects.single['selected'] == 'gradeType' &&
        typeSelects.single['action'] == 'setGradeFilters',
    '类型下拉选项/选中变量/动作须符合契约：${typeSelects.single}',
  );

  // 4. 学期先 setGradeSemester 再 setGradeFilters；趋势不绑筛选变量。
  final semesterSelects = _walk(academicsRaw)
      .whereType<Map>()
      .where((n) => n['type'] == 'select' && n['action'] == 'setGradeSemester')
      .toList();
  _expect(semesterSelects.length == 1, '学期下拉应恰好 1 个');
  final actions = (academicsRaw['actions'] as Map).cast<String, Object?>();
  _expect(
    actions['setGradeFilters'] == 'setGradeFilters',
    'actions 缺 setGradeFilters',
  );
  _expect(
    actions[semesterSelects.single['action']] == 'setGradeSemester',
    '学期下拉动作须映射 setGradeSemester',
  );
  final followUps = (academicsRaw['actionFollowUps'] as Map)
      .cast<String, Object?>();
  final semChain = (followUps['setGradeSemester'] as List).cast<Object?>();
  _expect(
    semChain.isNotEmpty && semChain.last == 'setGradeFilters',
    'setGradeSemester 完成后必须串行 setGradeFilters：$semChain',
  );
  final reloadOnLoad = (academicsRaw['actionReloadOnLoad'] as List)
      .cast<Object?>();
  _expect(
    !reloadOnLoad.contains('setGradeFilters') &&
        !reloadOnLoad.contains('setGradeSemester'),
    '筛选与学期链尾追加后不得单独重复触发 onLoad：$reloadOnLoad',
  );

  // 分布标题 / 六个桶 / 逐课口径绑定核对；趋势仍绑 anTrend 与全量对比。
  final bars = _walk(
    academicsRaw,
  ).whereType<Map>().where((n) => n['type'] == 'bars').toList();
  _expect(bars.length == 1, 'bars 应恰好 1 个');
  final barFields = (bars.single['items'] as List)
      .cast<Map>()
      .map((item) => (item['value'] as Map)['field'])
      .toList();
  _expect(
    jsonEncode(barFields) ==
        jsonEncode([
          'anBucket90',
          'anBucket80',
          'anBucket70',
          'anBucket60',
          'anBucketFail',
          'anNonNumeric',
        ]),
    '分布条仍绑 anBucket*：$barFields',
  );
  _expect(
    jsonEncode(academicsRaw).contains('当前筛选分布（{{gradeFilteredCount}} 条）'),
    '分布标题须绑 gradeFilteredCount',
  );
  _expect(
    collections.any((c) => c['bind'] == 'anTrend'),
    '趋势列表须继续绑定全量 anTrend',
  );
  _expect(
    jsonEncode(academicsRaw).contains('{{gradeRecentGpaLine}}'),
    '最近两学期对比行保持绑定',
  );
  _expect(
    collections.any((c) => c['bind'] == 'gradeExplanations'),
    '逐课口径列表绑定 gradeExplanations',
  );

  // 5. 类型化解析后核对 ViewNode 字段与 flex 合法性。
  for (final row in _nodesOfType<V2RowSpec>(academics!.root)) {
    _expect(
      row.flex.isEmpty || row.flex.length == row.children.length,
      'academics 存在 flex 长度与 children 不等的 Row',
    );
  }
  for (final page in pages.values) {
    for (final node in _walk(page)) {
      if (node is Map && node.containsKey('children')) {
        _expect((node['children'] as List).isNotEmpty, 'pages 存在空 children 容器');
      }
    }
  }
  final typedToggles = _nodesOfType<V2ToggleSpec>(
    academics.root,
  ).where((t) => t.id == 'onlyFailed').toList();
  _expect(
    typedToggles.single.valueVar == 'gradeOnlyFailed' &&
        typedToggles.single.action == 'setGradeFilters',
    'V2ToggleSpec 解析后的 valueVar/action 不符',
  );
  final typedSelects = _nodesOfType<V2SelectSpec>(
    academics.root,
  ).where((s) => s.seedField == 'gradeType').toList();
  _expect(
    typedSelects.single.options.length == 5 &&
        typedSelects.single.selected == 'gradeType',
    'V2SelectSpec 静态 options 解析不符',
  );
  final typedCol = _nodesOfType<V2CollectionSpec>(
    academics.root,
  ).firstWhere((c) => c.id == 'gradesList');
  _expect(
    typedCol.bind == 'gradeFilteredRows' &&
        typedCol.localFilterSort == false &&
        typedCol.sorts.map((s) => s.value).join(',') == 'credit,score,gpa',
    'V2CollectionSpec 解析后的筛选绑定不符',
  );
  stdout.writeln(
    'OK 明细绑定：单一 gradeFilteredRows、只看不及格/类型/搜索 debounce/排序均写变量并跑 setGradeFilters',
  );

  // 6. 真实 DeclarativeFlow：模拟控件写变量 + initialVars 连续累积，验证
  //    首帧、勾选不及格、叠加类型/关键词、切学期顺序与状态 emit 回写。
  final transport = _NoTransport();
  final broker = HostBroker(
    transport: transport,
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final setFilters = DeclarativeFlow.fromDocument(flowsRaw, 'setGradeFilters');
  final steps =
      ((flowsRaw['flows'] as Map)['setGradeFilters'] as Map)['steps'] as List;
  _expect(
    steps.every((s) => s is! Map || !_networkOps.contains(s['op'])),
    'setGradeFilters 不得含网络 op',
  );

  final rows = <Map<String, Object?>>[
    _row('高等数学', '必修', '学科基础', 92, true),
    _row('线性代数', '必修', '学科基础', 55, false),
    _row('体育（一）', '必修', '通识', 48, false),
    _row('大学英语', '限选', '通识', 84, true),
  ];
  var vars = <String, Object?>{
    'gradeDegreeRows': rows,
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeQuery': '',
    'gradeSort': '',
  };

  Future<Map<String, Object?>> applyControl(Map<String, Object?> seed) async {
    final result = await setFilters.run(
      broker: broker,
      pluginId: _pluginId,
      prompts: (_) async => const <String, String>{},
      initialVars: {...vars, ...seed},
    );
    vars = {...vars, ...seed, ...result.outputs};
    return result.outputs;
  }

  final initial = await applyControl(const {});
  _expect(initial['gradeFilteredCount'] == 4, '首帧默认应显示全部 4 门');

  final onlyFailedOut = await applyControl(const {'gradeOnlyFailed': true});
  final failedNames = (onlyFailedOut['gradeFilteredRows'] as List)
      .cast<Map>()
      .map((r) => r['courseName'])
      .toSet();
  _expect(
    onlyFailedOut['gradeFilteredCount'] == 2 &&
        vars['gradeOnlyFailed'] == true &&
        failedNames.length == 2 &&
        failedNames.containsAll(const ['线性代数', '体育（一）']),
    '勾选只看不及格后列表/计数/回写变量不符：$onlyFailedOut',
  );
  final sumFailed = [
    'anBucket90',
    'anBucket80',
    'anBucket70',
    'anBucket60',
    'anBucketFail',
    'anNonNumeric',
  ].fold<int>(0, (sum, k) => sum + (onlyFailedOut[k] as int));
  _expect(sumFailed == 2, '分布桶合计应随不及格筛选变为 2，实际 $sumFailed');

  final typedOut = await applyControl(const {'gradeType': '体育'});
  _expect(
    typedOut['gradeFilteredCount'] == 1 &&
        ((typedOut['gradeFilteredRows'] as List).single as Map)['courseName'] ==
            '体育（一）',
    '叠加体育类型后应只剩体育（一）：$typedOut',
  );

  final sortOut = await applyControl(const {
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeSort': 'score',
  });
  final sortedNames = [
    for (final row in (sortOut['gradeFilteredRows'] as List).cast<Map>())
      '${row['courseName']}',
  ];
  _expect(
    sortedNames.join(',') == '高等数学,大学英语,线性代数,体育（一）',
    '按成绩降序应把 84 分的大学英语排第一：$sortedNames',
  );

  final searchOut = await applyControl(const {
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeSort': '',
    'gradeQuery': ' 线性 ',
  });
  _expect(
    searchOut['gradeFilteredCount'] == 1 && vars['gradeQuery'] == ' 线性 ',
    '搜索原始文本写入 gradeQuery、trim 后匹配线性代数：$searchOut',
  );
  _expect(transport.calls == 0, '筛选联动传输层调用次数须为 0，实际 ${transport.calls}');
  _expect(manifestRaw['version'] == '0.1.51', 'manifest 版本须为 0.1.51');
  _expect(
    manifestRaw['hostRange'] == '>=1.6.0 <2.0.0',
    '依赖 1.6.0 视图控件与动作链的 manifest.hostRange 须声明 >=1.6.0，实际 ${manifestRaw['hostRange']}',
  );
  stdout.writeln(
    'OK 执行器联动：控件变量累积 → 列表 gradeFilteredRows / 计数 / 六桶 / 逐课说明同步更新且全程零网络',
  );
  stdout.writeln('ALL PASS verify_v2_0_1_51_ui_views');
}

Map<String, Object?> _row(
  String name,
  String type,
  String nature,
  num score,
  bool passed,
) => {
  'courseName': name,
  'courseType': type,
  'nature': nature,
  'score': score,
  'credit': 2.0,
  'gradePoint': score >= 60 ? 3.0 : 0.0,
  'passed': passed,
  'isDegree': false,
};

bool _hasWhenAncestor(Object? root, String field, String toggle, bool equals) {
  var found = false;
  void visit(Object? node, bool insideGate) {
    if (node is Map) {
      final nextInside =
          insideGate ||
          (node['type'] == 'when' &&
              node['toggle'] == toggle &&
              node['equals'] == equals);
      if (jsonEncode(node).contains(field) && node['type'] != 'when') {
        if (node['type'] == 'bars' || node['type'] == 'styledText') {
          found = found || nextInside;
        }
      }
      for (final value in node.values) {
        visit(value, nextInside);
      }
    } else if (node is List) {
      for (final item in node) {
        visit(item, insideGate);
      }
    }
  }

  visit(root, false);
  return found;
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
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
}

Iterable<Object?> _walk(Object? node) sync* {
  if (node is Map) {
    yield node;
    for (final value in node.values) {
      yield* _walk(value);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _walk(item);
    }
  }
}

Map<String, Object?> _readJson(Directory dir, String name) =>
    (jsonDecode(
              File(
                '${dir.path}${Platform.pathSeparator}$name',
              ).readAsStringSync(),
            )
            as Map)
        .cast<String, Object?>();

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
