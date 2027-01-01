// 0.1.60 成绩搜索框外观切片独立验证：G-42（协议 1.8.0 searchHeight/searchRadius）。
//
// 覆盖：
// 1. 宿主 1.8.0 解析三个成绩搜索集合：searchHeight=34、searchRadius=9；
// 2. hint「搜索课程」、searchAction/searchVar/debounceMs/itemBottomPadding 与 0.1.59 一致；
// 3. 创新实践班与新版教务页的搜索集合未声明新键，解析后仍为 38 高 / 10 圆角；
// 4. 全量视图与 0.1.59 的差异只有 3 个节点各 2 个新增键，其余键与顺序不变；
// 5. flows.json 与 0.1.59 逐字节一致，成绩筛选链路（G-43 大小写不敏感/trim）不回归；
// 6. manifest version/hostRange/features 口径。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_60_search_ui.dart \
//     <0.1.60-dir> [0.1.59-baseline-dir]
//
// 只用合成数据与正式 DeclarativeViews / DeclarativeFlow 执行器；0 网络、0 设备、
// 不写产物目录、不读 output/captures。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _hint = '搜索课程';
const String _searchAction = 'setGradeFilters';
const String _searchVar = 'gradeQuery';
const double _height = 34;
const double _radius = 9;
const double _defaultHeight = 38;
const double _defaultRadius = 10;

/// 0.1.59 中三个成绩搜索集合所在的 JSON 路径（补丁只允许改动这三处）。
const List<String> _gradeNodePaths = [
  'views.pages.academics.root.children[1].children[1].children[2].children[0]'
      '.children[0].children[0]',
  'views.pages.academics.root.children[1].children[1].children[2].children[0]'
      '.children[1].children[0].children[0]',
  'views.pages.academics.root.children[1].children[1].children[2].children[0]'
      '.children[1].children[1].children[0]',
];

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('搜索框外观验证不应发起网络请求：${request.url}');
  }
}

class _Diff {
  const _Diff(this.kind, this.path, this.before, this.after);

  final String kind;
  final String path;
  final Object? before;
  final Object? after;

  @override
  String toString() => '$kind $path ($before -> $after)';
}

class _RunResult {
  const _RunResult(this.outputs);

  final Map<String, Object> outputs;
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

void _diff(Object? a, Object? b, String path, List<_Diff> out) {
  if (a is Map && b is Map) {
    final aKeys = [for (final key in a.keys) '$key'];
    final bKeys = [for (final key in b.keys) '$key'];
    for (final key in aKeys) {
      if (!b.containsKey(key)) {
        out.add(_Diff('removed', '$path.$key', a[key], null));
        continue;
      }
      _diff(a[key], b[key], '$path.$key', out);
    }
    for (final key in bKeys) {
      if (!a.containsKey(key)) {
        out.add(_Diff('added', '$path.$key', null, b[key]));
      }
    }
    final stripped = [
      for (final key in bKeys)
        if (key != 'searchHeight' && key != 'searchRadius') key,
    ];
    if (aKeys.length != stripped.length) {
      out.add(_Diff('order', path, aKeys.join(','), bKeys.join(',')));
    } else {
      for (var i = 0; i < aKeys.length; i++) {
        if (aKeys[i] != stripped[i]) {
          out.add(_Diff('order', path, aKeys.join(','), bKeys.join(',')));
          break;
        }
      }
    }
    return;
  }
  if (a is List && b is List) {
    if (a.length != b.length) {
      out.add(_Diff('length', path, a.length, b.length));
      return;
    }
    for (var i = 0; i < a.length; i++) {
      _diff(a[i], b[i], '$path[$i]', out);
    }
    return;
  }
  if (!_sameJson(a, b)) {
    out.add(_Diff('value', path, a, b));
  }
}

Iterable<ViewNode> _layoutChildren(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
}

Iterable<V2CollectionSpec> _collectionsOf(ViewNode node) sync* {
  if (node is V2CollectionSpec) {
    yield node;
    for (final child in node.header) {
      yield* _collectionsOf(child);
    }
    yield* _collectionsOf(node.item);
    return;
  }
  for (final child in _layoutChildren(node)) {
    yield* _collectionsOf(child);
  }
}

bool _isGradeSearch(V2CollectionSpec node) =>
    node.searchHint == _hint &&
    node.searchAction == _searchAction &&
    node.searchVar == _searchVar;

Future<_RunResult> _runFlow(
  Map<String, dynamic> flows,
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
  final flow = DeclarativeFlow.fromDocument(flows, _searchAction);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return _RunResult(result.outputs);
}

List<String> _names(Map<String, Object> out) => [
  for (final row in (out['gradeFilteredRows'] as List? ?? const []).cast<Map>())
    '${row['courseName']}',
];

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
  'scoreDisplay': score?.toString() ?? '--',
  'scoreTone': !passed
      ? 'danger'
      : score == null
      ? 'onSurface'
      : score >= 85
      ? 'success'
      : score >= 70
      ? 'accent'
      : 'warning',
  'metaLine': '$type · ${credit.toInt()} 学分',
  'credit': credit,
  'gradePoint': point,
  'courseType': type,
  'nature': nature,
  'passed': passed,
};

/// 4 门：英文大小写混合、中文、不及格课。
List<Map<String, Object?>> _grades() => [
  _gradeRow(
    'a1',
    'Data Structures',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 88,
    point: 3.8,
    passed: true,
  ),
  _gradeRow(
    'a2',
    'data science',
    type: '限选',
    nature: '通识',
    credit: 3,
    score: 75,
    point: 2.5,
    passed: true,
  ),
  _gradeRow(
    'a3',
    '数据结构',
    type: '必修',
    nature: '学科基础',
    credit: 4,
    score: 55,
    point: 0,
    passed: false,
  ),
  _gradeRow(
    'a4',
    '高等数学',
    type: '必修',
    nature: '学科基础',
    credit: 5,
    score: 92,
    point: 4.2,
    passed: true,
  ),
];

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run verify_v2_0_1_60_search_ui.dart '
      '<0.1.60-dir> [0.1.59-baseline-dir]',
    );
    exit(2);
  }
  final target = Directory(args[0]).absolute;
  final baseline = args.length > 1
      ? Directory(args[1]).absolute
      : Directory(
          '${target.parent.path}${Platform.pathSeparator}0.1.59',
        ).absolute;
  _expect(target.existsSync(), '目标目录不存在：${target.path}');
  _expect(baseline.existsSync(), '基线目录不存在：${baseline.path}');

  // 1. 宿主 1.8.0 解析
  final views = _readJson(target, 'views.json');
  final baselineViews = _readJson(baseline, 'views.json');
  final parsed = DeclarativeViews.parse(views);
  _expect(parsed.pageIds.length == 9, '页面数量应为 9，实际 ${parsed.pageIds.length}');
  final academics = parsed.page('academics');
  _expect(academics != null, '缺少 academics 页面');
  final gradeCollections = [
    for (final node in _collectionsOf(academics!.root))
      if (_isGradeSearch(node)) node,
  ];
  _expect(
    gradeCollections.length == 3,
    '成绩搜索集合应为 3 个，实际 ${gradeCollections.length}',
  );

  // 2. 三个成绩节点：34/9 与既有搜索配置
  for (final node in gradeCollections) {
    _expect(
      node.searchHeight == _height,
      '成绩搜索 searchHeight 应为 $_height，实际 ${node.searchHeight}',
    );
    _expect(
      node.searchRadius == _radius,
      '成绩搜索 searchRadius 应为 $_radius，实际 ${node.searchRadius}',
    );
    _expect(node.bind == 'gradeFilteredRows', '成绩搜索应绑定 gradeFilteredRows');
    _expect(node.debounceMs == 250, '成绩搜索防抖应为 250，实际 ${node.debounceMs}');
    _expect(
      node.itemBottomPadding == 8,
      '成绩行底距应保持 8，实际 ${node.itemBottomPadding}',
    );
    _expect(node.id == 'gradesList', '成绩集合 id 应为 gradesList，实际 ${node.id}');
  }
  print(
    'OK G-42/1 三个成绩搜索集合解析为 searchHeight=${_height.toInt()} '
    'searchRadius=${_radius.toInt()}，hint「$_hint」/action/var/防抖/行底距不变',
  );

  // 3. 其它集合保持默认 38/10
  final allCollections = <V2CollectionSpec>[
    for (final pageId in parsed.pageIds)
      ..._collectionsOf(parsed.page(pageId)!.root),
  ];
  final others = [
    for (final node in allCollections)
      if (!_isGradeSearch(node)) node,
  ];
  _expect(others.isNotEmpty, '未找到除成绩页外的搜索集合');
  for (final node in others) {
    _expect(
      node.searchHeight == _defaultHeight,
      '${node.searchHint} 应保持默认高 $_defaultHeight，实际 ${node.searchHeight}',
    );
    _expect(
      node.searchRadius == _defaultRadius,
      '${node.searchHint} 应保持默认圆角 $_defaultRadius，实际 ${node.searchRadius}',
    );
  }
  final innovation = others.where((node) => node.searchHint == '搜索班级名称或内容');
  _expect(innovation.length == 1, '创新实践班搜索集合应恰好 1 个');
  print('OK G-42/2 其余 ${others.length} 个搜索集合（含创新实践班）保持 38 高 / 10 圆角');

  // 4. 原始 JSON：只有这三个节点、只有两个新键
  final diffs = <_Diff>[];
  _diff(baselineViews, views, 'views', diffs);
  _expect(diffs.length == 6, '与 0.1.59 的差异应为 6 处，实际 ${diffs.length}：$diffs');
  final parents = <String>{};
  for (final diff in diffs) {
    _expect(diff.kind == 'added', '差异应为新增键，实际 ${diff.kind}：${diff.path}');
    final segments = diff.path.split('.');
    final key = segments.last;
    _expect(
      key == 'searchHeight' || key == 'searchRadius',
      '只允许新增 searchHeight/searchRadius，实际 ${diff.path}',
    );
    final expected = key == 'searchHeight' ? _height : _radius;
    _expect(
      diff.after == expected,
      '${diff.path} 应为 ${expected.toInt()}，实际 ${diff.after}',
    );
    parents.add(segments.sublist(0, segments.length - 1).join('.'));
  }
  _expect(parents.length == 3, '差异应集中在 3 个节点，实际 ${parents.length}');
  _expect(
    _sameJson(parents.toList()..sort(), _gradeNodePaths.toList()..sort()),
    '差异节点路径与 0.1.59 成绩搜索位置不一致：${parents.toList()..sort()}',
  );
  for (final parent in parents) {
    final node = _nodeAt(<String, dynamic>{'views': views}, parent);
    _expect(node is Map, '路径 $parent 不是节点');
    final nodeMap = node as Map;
    _expect(
      nodeMap['searchHint'] == _hint,
      '$parent.searchHint 应为「$_hint」，实际 ${nodeMap['searchHint']}',
    );
  }
  print('OK G-42/3 views 与 0.1.59 的差异仅 3 节点 × searchHeight/searchRadius');

  // 5. flows 逐字节一致
  final flowBytes = _readBytes(target, 'flows.json');
  final baselineFlowBytes = _readBytes(baseline, 'flows.json');
  _expect(
    flowBytes.length == baselineFlowBytes.length,
    'flows.json 长度应保持 ${baselineFlowBytes.length}，实际 ${flowBytes.length}',
  );
  for (var i = 0; i < flowBytes.length; i++) {
    if (flowBytes[i] != baselineFlowBytes[i]) {
      _expect(false, 'flows.json 第 $i 字节与 0.1.59 不一致');
    }
  }
  print('OK G-42/4 flows.json 与 0.1.59 逐字节一致（${flowBytes.length} 字节）');

  // 6. manifest 口径
  final manifest = _readJson(target, 'manifest.json');
  final baselineManifest = _readJson(baseline, 'manifest.json');
  _expect(manifest['id'] == _pluginId, 'manifest id 应为 $_pluginId');
  _expect(manifest['version'] == '0.1.60', 'manifest version 应为 0.1.60');
  _expect(
    manifest['hostRange'] == '>=1.8.0 <2.0.0',
    'manifest hostRange 应为 >=1.8.0 <2.0.0，实际 ${manifest['hostRange']}',
  );
  _expect(
    _sameJson(manifest['permissions'], baselineManifest['permissions']),
    'permissions 应与 0.1.59 一致',
  );
  _expect(
    _sameJson(manifest['contributes'], baselineManifest['contributes']),
    'contributes 应与 0.1.59 一致',
  );
  final features = (manifest['features'] as List).cast<String>();
  final baselineFeatures = (baselineManifest['features'] as List)
      .cast<String>();
  _expect(features.length == 20, 'features 应为 20 项，实际 ${features.length}');
  _expect(
    features.length == baselineFeatures.length,
    'features 数量应与 0.1.59 一致',
  );
  _expect(
    _sameJson(features.sublist(0, 19), baselineFeatures.sublist(0, 19)),
    'features 前 19 项应与 0.1.59 一致',
  );
  _expect(
    features.last.contains('34') && features.last.contains('9'),
    'features 末项应写明搜索框 34 高/9 圆角，实际 ${features.last}',
  );
  for (final item in features) {
    _expect(item.length <= 80, 'features 条目超过 80 字：$item');
  }
  print(
    'OK G-42/5 manifest 0.1.60 / hostRange >=1.8.0 <2.0.0 / features 仅末项更新',
  );

  // 7. 成绩筛选链路回归（G-43 语义不变）
  final flows = _readJson(target, 'flows.json');
  final rows = _grades();
  Future<List<String>> run({
    String query = '',
    bool onlyFailed = false,
    String type = '',
    String sort = '',
  }) async {
    final result = await _runFlow(flows, {
      'gradeDegreeRows': rows,
      'gradeOnlyFailed': onlyFailed,
      'gradeType': type,
      'gradeQuery': query,
      'gradeSort': sort,
    });
    final count = result.outputs['gradeFilteredCount'];
    _expect(
      count is int && count == _names(result.outputs).length,
      'gradeFilteredCount（$count）应与行数 ${_names(result.outputs).length} 一致',
    );
    return _names(result.outputs);
  }

  _expect(
    _sameJson(await run(query: 'DATA'), ['Data Structures', 'data science']),
    '查询 DATA 应大小写不敏感命中两门英文课',
  );
  _expect(
    _sameJson(await run(query: '  data  '), [
      'Data Structures',
      'data science',
    ]),
    '首尾空白应先 trim 再匹配',
  );
  _expect(
    _sameJson(await run(), ['Data Structures', 'data science', '数据结构', '高等数学']),
    '空查询应保持原序全量',
  );
  _expect(_sameJson(await run(query: '结构'), ['数据结构']), '中文关键词应原样命中');
  _expect((await run(query: 'DATA', onlyFailed: true)).isEmpty, '不及格筛选下不应命中');
  _expect(
    _sameJson(await run(query: 'data', type: '限选'), ['data science']),
    '关键词与类型筛选应叠加',
  );
  final sorted = await run(sort: 'credit');
  _expect(sorted.length == 4, '按学分排序后行数应为 4，实际 ${sorted.length}');
  _expect(sorted.first == '高等数学', '按学分降序首行应为高等数学，实际 ${sorted.first}');
  print('OK G-42/6 setGradeFilters 回归通过（大小写/trim/空查询原序/中文/叠加/排序）');

  print('ALL PASS 0.1.60 G-42 搜索框切片（合成数据，0 网络，0 设备）');
}

Object? _nodeAt(Map<String, dynamic> document, String path) {
  Object? current = document;
  for (final segment in path.split('.')) {
    final match = RegExp(
      r'^([A-Za-z0-9_]+)((?:\[\d+\])*)$',
    ).firstMatch(segment);
    if (match == null) return null;
    if (current is! Map) return null;
    current = current[match.group(1)!];
    for (final indexMatch in RegExp(r'\[(\d+)\]').allMatches(match.group(2)!)) {
      if (current is! List) return null;
      final index = int.parse(indexMatch.group(1)!);
      if (index >= current.length) return null;
      current = current[index];
    }
  }
  return current;
}
