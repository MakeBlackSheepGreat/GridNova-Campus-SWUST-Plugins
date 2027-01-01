// 0.1.57 成绩页 UI 视图独立回归：统计卡内嵌学期选择、分析默认收起、GPA 试算入口、
// G-47 折叠计数、G-49 三态空文案、G-50 排序/筛选接线、G-52/53/55/56 行卡片与标签/
// 分数阈值与「分」后缀，以及非目标页面零改动、视图补丁原地幂等与全程 0 网络。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_57_ui_views.dart <0.1.57目录> [0.1.56基线目录]
//
// 只用合成数据与正式 DeclarativeViews / DeclarativeFlow 执行器；0 网络、0 设备、
// 不改写产物目录（幂等复跑在系统临时目录进行，不执行 build_v2_0_1_57.py）。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('UI 验证不应发起网络请求：${request.url}');
  }
}

class _ViewState {
  final Map<String, bool> toggles;
  final int segment;

  const _ViewState({
    this.toggles = const {'hideGrades': false},
    this.segment = 0,
  });

  _ViewState copyWith({Map<String, bool>? toggles}) =>
      _ViewState(toggles: toggles ?? this.toggles, segment: segment);
}

class _Rendered {
  final List<String> texts = [];
  final List<String> badges = [];
  final List<String> tags = [];
  final List<Map<String, Object>> tagDetails = [];
  final List<String> icons = [];
  final List<String> borderTones = [];
  final List<String> panelTones = [];
  final List<double> panelRadii = [];
  final List<double> panelPaddings = [];
  final List<double?> panelPaddingLefts = [];
  final List<String> styles = [];
  final List<double?> fontSizes = [];
  final List<String> colors = [];
  final List<int?> maxLines = [];
  final List<String> suffixParentTypes = [];

  List<String> get labels => [...texts, ...badges, ...tags];
  String get joined => labels.join('|');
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

Iterable<T> _nodesOfType<T extends ViewNode>(ViewNode root) sync* {
  if (root is T) yield root;
  for (final child in _layoutChildren(root)) {
    yield* _nodesOfType<T>(child);
  }
  if (root is V2CollectionSpec) {
    for (final child in root.header) {
      yield* _nodesOfType<T>(child);
    }
    yield* _nodesOfType<T>(root.item);
  }
}

Iterable<ViewNode> _activeLayoutChildren(
  ViewNode node,
  Map<String, Object?> page,
  _ViewState state,
) sync* {
  for (final child in _layoutChildren(node)) {
    if (child is V2WhenSpec) {
      if (_whenMatches(child, null, page, state)) {
        yield* _activeLayoutChildren(child, page, state);
      }
      continue;
    }
    yield child;
  }
}

Iterable<T> _activeNodesOfType<T extends ViewNode>(
  ViewNode root,
  Map<String, Object?> page,
  _ViewState state, {
  bool includeCollectionItem = false,
}) sync* {
  if (root is V2WhenSpec) {
    if (!_whenMatches(root, null, page, state)) return;
  } else {
    if (root is T) yield root;
  }
  for (final child in _activeLayoutChildren(root, page, state)) {
    yield* _activeNodesOfType<T>(
      child,
      page,
      state,
      includeCollectionItem: includeCollectionItem,
    );
  }
  if (root is V2CollectionSpec) {
    for (final headerChild in root.header) {
      yield* _activeNodesOfType<T>(
        headerChild,
        page,
        state,
        includeCollectionItem: includeCollectionItem,
      );
    }
    if (includeCollectionItem) {
      yield* _activeNodesOfType<T>(
        root.item,
        page,
        state,
        includeCollectionItem: true,
      );
    }
  }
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
    return '';
  }
  final template = ref.template;
  if (template != null) {
    return template.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z][a-zA-Z0-9_]*)\}\}'),
      (m) {
        final name = m.group(1)!;
        final v = (row != null && row[name] != null) ? row[name] : page[name];
        if (v is String || v is num || v is bool) return v.toString();
        return '';
      },
    );
  }
  return ref.resolve(row);
}

String _resolveColorField(
  String? field,
  String fallback,
  Map<String, Object?>? row,
  Map<String, Object?> page,
) {
  if (field == null) return fallback;
  final v = (row != null && row[field] != null) ? row[field] : page[field];
  final text = (v ?? '').toString().trim();
  return text.isEmpty ? fallback : text;
}

bool _v2Bool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    if (raw == 'true') return true;
    if (raw == 'false') return false;
  }
  return fallback;
}

bool _whenMatches(
  V2WhenSpec node,
  Map<String, Object?>? row,
  Map<String, Object?> page,
  _ViewState state,
) {
  if (node.toggleId != null) {
    final effective = state.toggles.containsKey(node.toggleId!)
        ? state.toggles[node.toggleId!]!
        : _v2Bool(page[node.toggleId!], fallback: false);
    return effective == node.toggleEquals;
  }
  if (node.varName != null) {
    final value = (row != null && row[node.varName!] != null)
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
  return state.segment == node.equals;
}

void _render(
  ViewNode node,
  Map<String, Object?>? row,
  Map<String, Object?> page,
  _ViewState state,
  _Rendered out, {
  String? parentType,
}) {
  if (node is V2WhenSpec) {
    if (_whenMatches(node, row, page, state)) {
      for (final child in node.children) {
        _render(child, row, page, state, out, parentType: parentType);
      }
    }
    return;
  }
  if (node is V2RowSpec) {
    for (final child in node.children) {
      _render(child, row, page, state, out, parentType: 'V2RowSpec');
    }
    return;
  }
  if (node is V2ColumnSpec || node is V2WrapSpec || node is V2PaddingSpec) {
    for (final child in _layoutChildren(node)) {
      _render(
        child,
        row,
        page,
        state,
        out,
        parentType: node.runtimeType.toString(),
      );
    }
    return;
  }
  if (node is V2CollapsibleSpec || node is V2TapSpec) {
    for (final child in _layoutChildren(node)) {
      _render(
        child,
        row,
        page,
        state,
        out,
        parentType: node.runtimeType.toString(),
      );
    }
    return;
  }
  if (node is V2PanelSpec) {
    out.panelTones.add(node.tone);
    out.panelRadii.add(node.radius);
    out.panelPaddings.add(node.padding);
    out.panelPaddingLefts.add(node.paddingLeft);
    out.borderTones.add(
      _resolveColorField(node.borderToneField, 'surface', row, page),
    );
    for (final child in node.children) {
      _render(child, row, page, state, out, parentType: 'V2PanelSpec');
    }
    return;
  }
  if (node is V2TextSpec) {
    final value = _resolveValue(node.value, row, page);
    if (value.isNotEmpty) {
      out.texts.add(value);
      out.styles.add(node.style);
      out.fontSizes.add(node.fontSize);
      out.maxLines.add(node.maxLines);
      out.colors.add(
        _resolveColorField(node.colorField, node.color, row, page),
      );
      if (value == '分' && parentType != null) {
        out.suffixParentTypes.add(parentType);
      }
    }
    return;
  }
  if (node is V2TagSpec) {
    final label = _resolveValue(node.label, row, page).trim();
    if (label.isNotEmpty) {
      out.tags.add(label);
      out.tagDetails.add({
        'label': label,
        'tone': _resolveColorField(node.toneField, node.tone, row, page),
        'radius': node.radius,
        'fontSize': node.fontSize,
        'fontWeight': node.fontWeight,
        'backgroundAlpha': node.backgroundAlpha,
        'paddingHorizontal': node.paddingHorizontal,
        'paddingVertical': node.paddingVertical,
      });
    }
    return;
  }
  if (node is V2BadgeSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.badges.add(label);
    return;
  }
  if (node is V2IconSpec) {
    out.icons.add(node.name);
    return;
  }
  if (node is V2ButtonSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.texts.add(label);
    return;
  }
}

void _assertCleanLabels(Iterable<String> labels, String scope) {
  for (final raw in labels) {
    final text = raw.trim();
    _expect(text.isNotEmpty, '$scope 渲染出空白文本：「$raw」');
    _expect(
      !text.contains('{{') && !text.contains('}}'),
      '$scope 残留未插值模板：$text',
    );
    _expect(
      !text.contains('· ·') && !text.contains('··'),
      '$scope 出现连续分隔符：$text',
    );
  }
}

void _assertNoRowConditionalSlots(ViewNode root, String scope) {
  for (final row in _nodesOfType<V2RowSpec>(root)) {
    for (final child in row.children) {
      _expect(
        child is! V2WhenSpec,
        '$scope Row 直接子节点不得为 when（宿主 Expanded 会留空槽）',
      );
    }
  }
}

Map<String, Object?> _snapshotGrade({
  required String id,
  required String courseName,
  required String courseType,
  required String nature,
  required double credit,
  required double? score,
  String? scoreText,
  required double? gradePoint,
  required String semesterId,
}) {
  final passed = score != null
      ? score >= 60
      : !(scoreText?.contains('不及格') ?? false);
  final scoreDisplay = scoreText ?? score?.toString() ?? '--';
  final scoreTone = !passed
      ? 'danger'
      : score == null
      ? 'onSurface'
      : score >= 85
      ? 'success'
      : score >= 70
      ? 'accent'
      : 'warning';
  return {
    'id': id,
    'courseCode': 'C$id',
    'courseName': courseName,
    'courseType': courseType,
    'nature': nature,
    'credit': credit,
    'score': score,
    'scoreText': scoreText,
    'scoreDisplay': scoreDisplay,
    'scoreTone': scoreTone,
    'metaLine':
        '$courseType · $credit 学分${gradePoint == null ? '' : ' · 绩点 $gradePoint'}',
    'gradePoint': gradePoint,
    'semesterId': semesterId,
    'passed': passed,
  };
}

List<Map<String, Object?>> _syntheticGrades(String sem1, String sem2) => [
  _snapshotGrade(
    id: 'g1',
    courseName: '高等数学',
    courseType: '必修',
    nature: '正常',
    credit: 5,
    score: 92,
    scoreText: '92',
    gradePoint: 4.2,
    semesterId: sem1,
  ),
  _snapshotGrade(
    id: 'g2',
    courseName: '线性代数',
    courseType: '必修',
    nature: '重修',
    credit: 3,
    score: 55,
    scoreText: '55',
    gradePoint: 0,
    semesterId: sem1,
  ),
  _snapshotGrade(
    id: 'g3',
    courseName: '大学英语',
    courseType: '限选',
    nature: '正常',
    credit: 4,
    score: 84,
    scoreText: '84',
    gradePoint: 3.4,
    semesterId: sem2,
  ),
  _snapshotGrade(
    id: 'g4',
    courseName: '大学物理',
    courseType: '必修',
    nature: '正常',
    credit: 3,
    score: 56,
    scoreText: '56',
    gradePoint: 0,
    semesterId: sem1,
  ),
  _snapshotGrade(
    id: 'g5',
    courseName: '数据结构',
    courseType: '必修',
    nature: '正常',
    credit: 4,
    score: 45,
    scoreText: '45',
    gradePoint: 0,
    semesterId: sem1,
  ),
  _snapshotGrade(
    id: 'g6',
    courseName: '体育（一）',
    courseType: '体育',
    nature: '正常',
    credit: 1,
    score: 77,
    scoreText: '77',
    gradePoint: 2.7,
    semesterId: sem2,
  ),
  _snapshotGrade(
    id: 'g7',
    courseName: '概率论',
    courseType: '任选',
    nature: '正常',
    credit: 3,
    score: 66,
    scoreText: '66',
    gradePoint: 1.6,
    semesterId: sem2,
  ),
  _snapshotGrade(
    id: 'g8',
    courseName: '艺术鉴赏',
    courseType: '任选',
    nature: '正常',
    credit: 2,
    score: null,
    scoreText: '优秀',
    gradePoint: null,
    semesterId: sem2,
  ),
];

V2CollapsibleSpec _activeDetailCollapsible(
  V2WhenSpec gradeSegment,
  Map<String, Object?> page,
  _ViewState state,
  bool hidden,
) {
  final collapsibles = _activeNodesOfType<V2CollapsibleSpec>(
    gradeSegment,
    page,
    state,
  ).where((c) => c.title.literal == '成绩明细').toList();
  final target = collapsibles.where((c) {
    final text = c.subtitle?.template ?? c.subtitle?.literal ?? '';
    if (hidden) return text.contains('已隐藏');
    return !text.contains('已隐藏');
  }).toList();
  _expect(
    target.length == 1,
    'hideGrades=${hidden ? 'true' : 'false'} 时「成绩明细」折叠卡应恰好激活 1 个，'
    '实际 ${target.length}（全部 ${collapsibles.length}）',
  );
  return target.single;
}

V2CollectionSpec _activeGradesCollection(
  V2CollapsibleSpec detail,
  Map<String, Object?> page,
  _ViewState state,
) {
  final cols = <V2CollectionSpec>[];
  void walk(ViewNode node) {
    if (node is V2WhenSpec) {
      if (!_whenMatches(node, null, page, state)) return;
    }
    if (node is V2CollectionSpec) {
      if (node.bind == 'gradeFilteredRows' || node.id == 'gradesList') {
        cols.add(node);
      }
      for (final h in node.header) {
        walk(h);
      }
      return;
    }
    for (final child in _layoutChildren(node)) {
      walk(child);
    }
  }

  for (final child in detail.children) {
    walk(child);
  }
  _expect(cols.length == 1, '当前筛选状态下成绩列表应恰好激活 1 个，实际 ${cols.length}');
  return cols.single;
}

V2CollectionSpec? _collectionForCount(V2CollapsibleSpec root, String id) {
  V2CollectionSpec? hit;
  V2CollectionSpec? bindHit;
  void walk(ViewNode node) {
    if (hit != null) return;
    if (node is V2CollectionSpec) {
      if (id.isEmpty || node.id == id) hit = node;
      if (bindHit == null && node.bind == id) bindHit = node;
      return;
    }
    for (final child in _layoutChildren(node)) {
      walk(child);
      if (hit != null) return;
    }
  }

  walk(root);
  return hit ?? bindHit;
}

String _renderEmptyText(
  V2CollectionSpec col,
  Map<String, Object?> page,
  int rowsCount,
) {
  final queryRaw = (page[col.searchVar.isEmpty ? 'query' : col.searchVar] ?? '')
      .toString()
      .trim();
  return col.emptyText
      .replaceAll('{{query}}', queryRaw)
      .replaceAll('{{count}}', rowsCount.toString());
}

Future<Map<String, Object>> _runFlow(
  Map<String, Object?> flowsRaw,
  String flowId,
  Map<String, Object?> vars,
  _NoTransport transport,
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
  _expect(transport.calls == 0, '执行 $flowId 后网络调用必须为 0，实际 ${transport.calls}');
  return result.outputs;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_57_ui_views.dart <0.1.57-dir> [0.1.56-baseline-dir]',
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
  final baselineDir = args.length == 2
      ? Directory(args[1])
      : Directory('${dir.parent.path}${Platform.pathSeparator}0.1.56');
  if (!baselineDir.existsSync()) {
    stderr.writeln('缺少 0.1.56 基线目录：${baselineDir.path}');
    exitCode = 66;
    return;
  }

  final viewsRaw = _readJson(dir, 'views.json');
  final flowsRaw = _readJson(dir, 'flows.json');
  final manifestRaw = _readJson(dir, 'manifest.json');
  final baseViewsRaw = _readJson(baselineDir, 'views.json');
  final baseFlowsRaw = _readJson(baselineDir, 'flows.json');

  _expect(manifestRaw['version'] == '0.1.57', 'manifest.version 应为 0.1.57');
  _expect(
    manifestRaw['hostRange'] == '>=1.7.0 <2.0.0',
    'hostRange 应为 >=1.7.0 <2.0.0',
  );

  final parsed = DeclarativeViews.parse(viewsRaw);
  _expect(parsed.pageIds.length == 9, '页面数量应为 9，实际 ${parsed.pageIds.length}');
  final academicsDef = parsed.page('academics')!;
  final academicsPage = academicsDef.root;
  _assertNoRowConditionalSlots(academicsPage, '成绩页');
  _expect(
    academicsDef.actionFollowUps['refresh']?.contains('setGradeFilters') ==
        true,
    '首开 refresh 的 actionFollowUps 必须包含 setGradeFilters',
  );

  // 1. 非目标段与 flows 差异边界。
  final afterPages = (viewsRaw['pages'] as Map).cast<String, Object?>();
  final beforePages = (baseViewsRaw['pages'] as Map).cast<String, Object?>();
  for (final key in beforePages.keys) {
    if (key == 'academics') continue;
    _expect(
      jsonEncode(afterPages[key]) == jsonEncode(beforePages[key]),
      '非目标页 $key 不得改动',
    );
  }
  final beforeAcad = (beforePages['academics'] as Map).cast<String, Object?>();
  final afterAcad = (afterPages['academics'] as Map).cast<String, Object?>();
  for (final key in beforeAcad.keys) {
    if (key == 'root') continue;
    _expect(
      key == 'listPadding'
          ? jsonEncode(afterAcad[key]) ==
                jsonEncode(const {
                  'left': 16,
                  'top': 8,
                  'right': 16,
                  'bottom': 0,
                  'bottomNav': true,
                })
          : jsonEncode(afterAcad[key]) == jsonEncode(beforeAcad[key]),
      'academics.$key 除允许的 listPadding 外不得改动',
    );
  }
  _expect(
    afterAcad.length == beforeAcad.length + 1 &&
        beforeAcad['listPadding'] == null,
    'academics 只应新增 listPadding 一个页面级键',
  );
  _expect(
    academicsDef.listPadding != null &&
        academicsDef.listPadding!.left == 16 &&
        academicsDef.listPadding!.top == 8 &&
        academicsDef.listPadding!.right == 16 &&
        academicsDef.listPadding!.bottom == 0 &&
        academicsDef.listPadding!.bottomNav,
    'G-05 解析后的 PageDefinition.listPadding 应为 16/8/16/0 且 bottomNav=true',
  );
  final beforeRoot = ((beforeAcad['root'] as Map)['children'] as List);
  final afterRoot = ((afterAcad['root'] as Map)['children'] as List);
  _expect(
    jsonEncode((afterAcad['root'] as Map)['gap']) ==
        jsonEncode((beforeAcad['root'] as Map)['gap']),
    'academics.root.gap 不得改动',
  );
  _expect(beforeRoot.length == afterRoot.length, 'academics.root 顶层节点数不得变化');
  for (var i = 0; i < beforeRoot.length; i++) {
    final node = beforeRoot[i] as Map;
    final isGradeSeg =
        node['type'] == 'when' &&
        node['segment'] == 'gradesSegment' &&
        node['equals'] == 0;
    final isGradesTopSegmented =
        node['type'] == 'segmented' && node['id'] == 'gradesSegment';
    if (isGradesTopSegmented) {
      _expect(
        node['topInset'] == null &&
            jsonEncode({...node, 'topInset': 4}) ==
                jsonEncode(afterRoot[i]),
        'G-57 顶层 gradesSegment segmented 除 topInset=4 外不得改动',
      );
      continue;
    }
    if (!isGradeSeg) {
      _expect(
        jsonEncode(afterRoot[i]) == jsonEncode(node),
        'academics.root[$i]（非成绩段）不得改动',
      );
    }
  }
  final topSegmenteds = _nodesOfType<V2SegmentedSpec>(academicsPage)
      .where((s) => s.id == 'gradesSegment')
      .toList();
  _expect(
    topSegmenteds.length == 1 && topSegmenteds.single.topInset == 4,
    'G-57 segmented topInset 解析值应为 4（宿主按 topBarInset(context)+4 消费）',
  );

  final baseFlows = (baseFlowsRaw['flows'] as Map).cast<String, Object?>();
  final newFlows = (flowsRaw['flows'] as Map).cast<String, Object?>();
  _expect(baseFlows.length == newFlows.length, 'flow 总数不得变化');
  for (final key in baseFlows.keys) {
    if (key == 'setGradeFilters') continue;
    _expect(
      jsonEncode(newFlows[key]) == jsonEncode(baseFlows[key]),
      '非目标 flow $key 必须与 0.1.56 逐字一致',
    );
  }
  final sgfSteps = ((newFlows['setGradeFilters'] as Map)['steps'] as List)
      .cast<Map>();
  final sgfBaseSteps = ((baseFlows['setGradeFilters'] as Map)['steps'] as List)
      .cast<Map>();
  final sgfWithoutNew = sgfSteps
      .where((s) => s['id'] != 'sgfDecorate57')
      .toList();
  _expect(
    sgfWithoutNew.length == sgfBaseSteps.length,
    'setGradeFilters 除 sgfDecorate57 外不应增删其他步骤',
  );
  for (var i = 0; i < sgfBaseSteps.length; i++) {
    final a = sgfBaseSteps[i];
    final b = sgfWithoutNew[i];
    if (a['id'] == 'sgfEmitRows') {
      _expect(
        b['input'] == 'gradeFilteredRows57' &&
            jsonEncode({...a, 'input': b['input']}) == jsonEncode(b),
        'sgfEmitRows 只应把 input 改为 gradeFilteredRows57',
      );
    } else {
      _expect(
        jsonEncode(a) == jsonEncode(b),
        'setGradeFilters 步骤 ${a['id']} 不得改动',
      );
    }
  }
  stdout.writeln(
    'OK 边界：其余 8 页/非成绩段/root 其他键零改动；flows 仅 setGradeFilters 插入 sgfDecorate57',
  );

  // 2. 视图补丁原地幂等且不触碰 flows.json（只在临时目录复跑 patch）。
  final tmp = Directory.systemTemp.createTempSync('gn57_views_idem_');
  final targetFlowsTextBefore = _readText(dir, 'flows.json');
  try {
    for (final name in ['views.json', 'flows.json']) {
      File(
        '${tmp.path}${Platform.pathSeparator}$name',
      ).writeAsStringSync(_readText(dir, name), flush: true);
    }
    final flowsBefore = _readText(tmp, 'flows.json');
    final py = Platform.isWindows ? 'python' : 'python3';
    final script = File(
      Platform.script.toFilePath(),
    ).parent.uri.resolve('patch_v2_0_1_57_views.py');
    final p1 = await Process.run(py, [
      script.toFilePath(),
      '--target',
      tmp.path,
    ]);
    _expect(p1.exitCode == 0, '第一次补丁失败：${p1.stderr}');
    final once = _readText(tmp, 'views.json');
    final p2 = await Process.run(py, [
      script.toFilePath(),
      '--target',
      tmp.path,
    ]);
    _expect(p2.exitCode == 0, '第二次补丁失败：${p2.stderr}');
    _expect(_readText(tmp, 'views.json') == once, '补丁必须原地幂等');
    _expect(_readText(tmp, 'flows.json') == flowsBefore, '视图补丁不得改写 flows.json');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  _expect(
    _readText(dir, 'flows.json') == targetFlowsTextBefore,
    '验证器不得改写目标 flows.json',
  );
  stdout.writeln('OK 幂等：patch_v2_0_1_57_views.py 原地复跑字节一致且不触碰 flows.json');

  // 3. 真实链路 refreshAcademics -> setGradeFilters（合成成绩、快照形状）。
  final transport = _NoTransport();
  final grades = _syntheticGrades('2026-2027-1', '2025-2026-2');
  final snapshotVars = <String, Object?>{
    'grades': grades,
    'exams': const <Object?>[],
    'semesters': [
      {
        'id': '2026-2027-1',
        'name': '2026-2027学年第一学期',
        'startDate': '2026-09-01',
      },
      {
        'id': '2025-2026-2',
        'name': '2025-2026学年第二学期',
        'startDate': '2026-02-22',
      },
    ],
    'planCourses': [
      {'courseName': '高等数学', 'credit': 5.0, 'completed': true},
      {'courseName': '大学英语', 'credit': 4.0, 'completed': true},
    ],
    'planDegreeCourses': [
      {'courseName': '高等数学', 'courseCode': 'Cg1'},
    ],
    'calendarEvents': const <Object?>[],
    'examSemesterScope': '',
    'gradeSemesterScope': '',
    'gradeOnlyFailed': false,
    'gradeType': '全部',
    'gradeQuery': '',
    'gradeSort': '',
  };
  final refreshOut = await _runFlow(
    flowsRaw,
    'refreshAcademics',
    snapshotVars,
    transport,
  );
  _expect(
    (refreshOut['gradeDegreeRows'] as List? ?? const []).length == 8,
    'refreshAcademics 应输出 8 门 gradeDegreeRows',
  );
  final afterRefresh = {...snapshotVars, ...refreshOut};
  _expect(
    (afterRefresh['gradeCount'] as int? ?? (grades).length) != 0,
    'gradeCount 非 0 才能进入非空成绩分支',
  );
  final basePage = <String, Object?>{
    ...afterRefresh,
    'gradeCount': 8,
    'hasPlan': true,
  };

  Future<Map<String, Object?>> applyFilters({
    Map<String, Object?>? pageVars,
    Object? onlyFailed,
    Object? type,
    Object? query,
    Object? sort,
  }) async {
    final pageData = {...basePage, ...?pageVars};
    final seed = <String, Object?>{
      ...pageData,
      if (onlyFailed case final v?) 'gradeOnlyFailed': v,
      if (type case final v?) 'gradeType': v,
      if (query case final v?) 'gradeQuery': v,
      if (sort case final v?) 'gradeSort': v,
    };
    final out = await _runFlow(flowsRaw, 'setGradeFilters', seed, transport);
    return {...pageData, ...out};
  }

  final defaultPage = await applyFilters();
  _expect(
    defaultPage['gradeFilteredCount'] == 8 &&
        (defaultPage['gradeFilteredRows'] as List).length == 8,
    '默认筛选后应为 8 门',
  );
  final failedPage = await applyFilters(onlyFailed: true);
  _expect(
    failedPage['gradeFilteredCount'] == 3 &&
        (failedPage['gradeFilteredRows'] as List).length == 3,
    '只看不及格应为 3 门（线性代数/大学物理/数据结构），实际 ${failedPage['gradeFilteredCount']}',
  );
  final queryPage = await applyFilters(query: ' 大学 ');
  _expect(queryPage['gradeFilteredCount'] == 2, '关键词「大学」应筛选出 2 门');
  final sortCredit = await applyFilters(sort: 'credit');
  final sortScore = await applyFilters(sort: 'score');
  final sortGpa = await applyFilters(sort: 'gpa');
  String firstName(Map<String, Object?> p) =>
      '${((p['gradeFilteredRows'] as List).first as Map)['courseName']}';
  _expect(
    firstName(sortCredit) == '高等数学' &&
        firstName(sortScore) == '高等数学' &&
        firstName(sortGpa) == '高等数学',
    '按学分/成绩/绩点排序首行均应为高等数学',
  );
  stdout.writeln(
    'OK 数据链：refreshAcademics→setGradeFilters 8→不及格3/关键词2，三种排序可执行且 0 网络',
  );

  final gradeSegmentNodes = _nodesOfType<V2WhenSpec>(
    academicsPage,
  ).where((w) => w.segment == 'gradesSegment' && w.equals == 0).toList();
  _expect(gradeSegmentNodes.length == 1, 'gradesSegment==0 分支应恰好 1 个');
  final gradeSegment = gradeSegmentNodes.single;
  const unhiddenState = _ViewState(toggles: {'hideGrades': false});
  const hiddenState = _ViewState(toggles: {'hideGrades': true});

  // 4. G-05/G-07 统计卡、分析默认收起、试算入口与顺序。
  final emptyBranchPage = {...basePage, 'gradeCount': 0};
  final emptyRendered = _Rendered();
  for (final child in _activeLayoutChildren(
    gradeSegment,
    emptyBranchPage,
    unhiddenState,
  )) {
    _render(child, null, emptyBranchPage, unhiddenState, emptyRendered);
  }
  _expect(
    emptyRendered.texts.contains('还没有成绩数据') &&
        emptyRendered.texts.contains('手机号登录 / 同步') &&
        emptyRendered.icons.contains('menuBook') &&
        !emptyRendered.labels.any((t) => t.contains('成绩明细已隐藏')),
    'G-06 空库应显示菜单书图标、还没有成绩数据与登录按钮：${emptyRendered.labels}',
  );

  final nonEmptyChildren = _activeLayoutChildren(
    gradeSegment,
    basePage,
    unhiddenState,
  ).toList();
  _expect(
    nonEmptyChildren.isNotEmpty && nonEmptyChildren.first is V2PanelSpec,
    '非空成绩首块应为内嵌学期选择器的统计卡（无独立前置筛选行）',
  );
  final statsPanel = nonEmptyChildren.first as V2PanelSpec;
  _expect(
    statsPanel.tone == 'warm' &&
        statsPanel.radius == 18 &&
        statsPanel.gradient &&
        statsPanel.padding == 12 &&
        statsPanel.paddingLeft == 16,
    'G-07 统计卡应为 warm/gradient/radius=18/padding=12/paddingLeft=16：'
    '${statsPanel.tone} ${statsPanel.radius} ${statsPanel.gradient} ${statsPanel.padding}',
  );
  final statsSelects = _nodesOfType<V2SelectSpec>(statsPanel).toList();
  _expect(
    statsSelects.length == 1 &&
        statsSelects.single.action == 'setGradeSemester' &&
        statsSelects.single.bind == 'gradeSemesterOptions',
    '统计卡内应恰好 1 个 setGradeSemester 学期选择器',
  );
  final statsToggles = _nodesOfType<V2ToggleSpec>(statsPanel).toList();
  _expect(
    statsToggles.any((t) => t.id == 'hideGrades' && t.label.literal == '隐藏成绩'),
    '统计卡内应保留隐藏成绩 toggle',
  );
  final statRendered = _Rendered();
  _render(statsPanel, null, basePage, unhiddenState, statRendered);
  _expect(
    statRendered.badges.contains('累计') &&
        statRendered.texts.contains('平均学分绩点 / 5.0') &&
        statRendered.texts.contains('加权平均分') &&
        statRendered.texts.contains('学分进度') &&
        statRendered.texts.contains('查看 ›'),
    '累计徽标、绩点/均分标签与合并后的学分进度查看入口应在统计卡内：${statRendered.labels}',
  );
  final statsScopedRendered = _Rendered();
  _render(
    statsPanel,
    null,
    {...basePage, 'gradeSemesterScope': '2026-2027-1'},
    unhiddenState,
    statsScopedRendered,
  );
  _expect(!statsScopedRendered.badges.contains('累计'), '选择具体学期后「累计」徽标不应显示');
  final statsHiddenRendered = _Rendered();
  _render(statsPanel, null, basePage, hiddenState, statsHiddenRendered);
  _expect(
    statsHiddenRendered.texts.contains('绩点、均分和成绩已隐藏') &&
        !statsHiddenRendered.texts.contains('平均学分绩点 / 5.0'),
    '隐藏成绩时统计卡数字应隐藏并显示提示文案：${statsHiddenRendered.texts}',
  );

  final analyticsCollapsibles = _activeNodesOfType<V2CollapsibleSpec>(
    gradeSegment,
    basePage,
    unhiddenState,
  ).where((c) => c.title.literal == '成绩分析').toList();
  _expect(
    analyticsCollapsibles.length == 1 &&
        !analyticsCollapsibles.single.initiallyExpanded,
    '成绩分析折叠卡应保留且默认收起（让首屏露出更多成绩行）',
  );
  final analyticsBars = _nodesOfType<V2BarsSpec>(
    analyticsCollapsibles.single,
  ).single;
  _expect(
    analyticsBars.items.every((i) => i.max == null) &&
        analyticsBars.items.length == 6,
    '分布 bars 应有 6 桶且不写死固定 max（用宿主 autoMax）',
  );
  final trialDialogs = _activeNodesOfType<V2DialogSpec>(
    gradeSegment,
    basePage,
    unhiddenState,
  ).where((d) => d.action == 'trialGpa').toList();
  _expect(trialDialogs.length == 1, '未隐藏时应恰好 1 个 trialGpa 试算弹窗');
  final trial = trialDialogs.single;
  _expect(
    trial.title?.literal == '绩点试算' &&
        trial.fields.length == 3 &&
        trial.fields[0].defaultValue.literal == '3.50' &&
        trial.fields[1].defaultValue.literal == '3' &&
        trial.fields[2].defaultValue.literal == '85' &&
        trial.fields.every((f) => f.keyboard == 'decimal'),
    'GPA 试算弹窗标题、decimal 键盘与默认值 3.50/3/85 必须保留',
  );
  final hiddenActiveCollapsibleTitles = _activeNodesOfType<V2CollapsibleSpec>(
    gradeSegment,
    basePage,
    hiddenState,
  ).map((c) => c.title.literal).toList();
  final hiddenActiveDialogs = _activeNodesOfType<V2DialogSpec>(
    gradeSegment,
    basePage,
    hiddenState,
  ).where((d) => d.action == 'trialGpa').toList();
  _expect(
    !hiddenActiveCollapsibleTitles.contains('成绩分析') &&
        hiddenActiveDialogs.isEmpty,
    '隐藏成绩时成绩分析与试算弹窗都不应激活',
  );
  final detailUnhidden = _activeDetailCollapsible(
    gradeSegment,
    defaultPage,
    unhiddenState,
    false,
  );
  final analyticsIndex = nonEmptyChildren.indexOf(analyticsCollapsibles.single);
  final detailIndex = nonEmptyChildren.indexOf(detailUnhidden);
  _expect(
    analyticsIndex >= 0 && detailIndex > analyticsIndex,
    '顺序应为统计卡→分析/试算→成绩明细：analysis=$analyticsIndex detail=$detailIndex',
  );
  stdout.writeln(
    'OK G-05/G-07/分析/试算：统计卡内嵌选择器与进度通栏、分析默认收起、试算保留、hideGrades 分支互斥（像素与顶栏避让由宿主控制）',
  );

  // 5. G-47 折叠标题、countFrom 过滤计数与 hideGrades 分支。
  _expect(
    detailUnhidden.initiallyExpanded &&
        detailUnhidden.countFrom == 'gradesList' &&
        detailUnhidden.subtitle != null &&
        detailUnhidden.subtitle!.template == '{{count}}',
    'G-47 未隐藏明细应默认展开、subtitle={{count}}、countFrom=gradesList',
  );
  final countNodeDefault = _collectionForCount(
    detailUnhidden,
    detailUnhidden.countFrom,
  );
  _expect(
    countNodeDefault != null &&
        countNodeDefault.id == 'gradesList' &&
        countNodeDefault.bind == 'gradeFilteredRows' &&
        !countNodeDefault.localFilterSort,
    'countFrom=gradesList 必须解析到 bind=gradeFilteredRows 的过滤后集合',
  );
  _expect(
    _resolveValue(detailUnhidden.subtitle!, null, {
          ...defaultPage,
          'count': (defaultPage['gradeFilteredRows'] as List).length,
        }) ==
        '8',
    '默认明细计数应解析为 8',
  );
  final detailFailed = _activeDetailCollapsible(
    gradeSegment,
    failedPage,
    unhiddenState,
    false,
  );
  final failedCount = (failedPage['gradeFilteredRows'] as List).length;
  _expect(
    _resolveValue(detailFailed.subtitle!, null, {
          ...failedPage,
          'count': failedCount,
        }) ==
        '3',
    '只看不及格后明细 {{count}} 应收敛为 3（而非总数 8）',
  );
  final hiddenDetail = _activeDetailCollapsible(
    gradeSegment,
    defaultPage,
    hiddenState,
    true,
  );
  final hiddenDetailRendered = _Rendered();
  for (final child in hiddenDetail.children) {
    _render(child, null, defaultPage, hiddenState, hiddenDetailRendered);
  }
  _expect(
    hiddenDetail.subtitle?.literal == '已隐藏' &&
        hiddenDetailRendered.texts.contains('成绩明细已隐藏') &&
        !hiddenDetail.initiallyExpanded,
    '隐藏态明细应显示「已隐藏」与「成绩明细已隐藏」',
  );
  // 隐藏态下不应同时出现展开的成绩列表。
  final activeCollsWhenHidden = _activeNodesOfType<V2CollectionSpec>(
    gradeSegment,
    defaultPage,
    hiddenState,
  ).where((c) => c.bind == 'gradeFilteredRows').toList();
  _expect(
    activeCollsWhenHidden.isEmpty,
    'hideGrades=true 时不应渲染 gradeFilteredRows 列表，实际 ${activeCollsWhenHidden.length} 个',
  );
  stdout.writeln('OK G-47：成绩明细标题/8→3 过滤后计数收敛/已隐藏副标题与互斥分支通过');

  // 6. G-50 搜索、类型/不及格筛选、排序接线。
  final colDefault = _activeGradesCollection(
    detailUnhidden,
    defaultPage,
    unhiddenState,
  );
  _expect(
    colDefault.bind == 'gradeFilteredRows' &&
        colDefault.localFilterSort == false &&
        colDefault.searchHint == '搜索课程' &&
        colDefault.searchAction == 'setGradeFilters' &&
        colDefault.searchVar == 'gradeQuery' &&
        colDefault.sortAction == 'setGradeFilters' &&
        colDefault.sortVar == 'gradeSort' &&
        colDefault.sortDefaultValue == '',
    'G-50/G-46 集合搜索/排序必须绑定 setGradeFilters（localFilterSort=false）',
  );
  final sortLabels = colDefault.sorts.map((s) => s.label).toList();
  final sortValues = colDefault.sorts.map((s) => s.value ?? s.field).toList();
  _expect(
    sortLabels.join('|') == '按学分|按成绩|按绩点' &&
        sortValues.join('|') == 'credit|score|gpa',
    'G-50 排序选项必须为「按学分/按成绩/按绩点」（宿主固定提供首项「默认顺序」）：$sortLabels',
  );
  _expect(
    colDefault.itemBottomPadding == 8,
    'G-52 collection.itemBottomPadding 应为 8，实际 ${colDefault.itemBottomPadding}',
  );
  _expect(
    colDefault.sortDefaultLabel == '默认顺序' &&
        colDefault.sortInactiveText == '排序' &&
        colDefault.sortActivePrefix == '排序：' &&
        colDefault.sortTooltip == '排序方式' &&
        colDefault.sortShowCheck &&
        colDefault.sortAccentActive &&
        colDefault.sortMenuIcon == 'swapVert' &&
        colDefault.sortItemHeight == 40,
    'G-50 排序菜单 1.7.0 字段不符：'
    'default=${colDefault.sortDefaultLabel} inactive=${colDefault.sortInactiveText} '
    'tooltip=${colDefault.sortTooltip} check=${colDefault.sortShowCheck} '
    'accent=${colDefault.sortAccentActive} icon=${colDefault.sortMenuIcon} '
    'itemHeight=${colDefault.sortItemHeight}',
  );
  final headerSelects = _nodesOfType<V2SelectSpec>(
    colDefault,
  ).where((s) => s.action == 'setGradeFilters').toList();
  _expect(
    headerSelects.length == 1 &&
        headerSelects.single.label == '课程类型' &&
        headerSelects.single.options.join('|') == '全部|必修|限选|任选|体育' &&
        headerSelects.single.valueField == 'value' &&
        headerSelects.single.labelField == 'label' &&
        headerSelects.single.selected == 'gradeType' &&
        headerSelects.single.seedField == 'gradeType',
    '课程类型 select 绑定与静态 options/valueField/labelField 必须正确',
  );
  final headerToggles = _nodesOfType<V2ToggleSpec>(
    colDefault,
  ).where((t) => t.action == 'setGradeFilters').toList();
  _expect(
    headerToggles.length == 1 &&
        headerToggles.single.id == 'gradeOnlyFailed' &&
        headerToggles.single.valueVar == 'gradeOnlyFailed' &&
        headerToggles.single.label.literal == '只看不及格',
    '只看不及格 toggle 必须绑定 valueVar=gradeOnlyFailed、action=setGradeFilters',
  );
  // G-49 三个空态分支各自的集合控件接线一致。
  for (final branchPage in [
    queryPage,
    await applyFilters(
      pageVars: {
        'gradeDegreeRows': grades.where((g) => g['passed'] == true).toList(),
      },
      onlyFailed: true,
    ),
    await applyFilters(pageVars: {'gradeDegreeRows': const <Object?>[]}),
  ]) {
    final detail = _activeDetailCollapsible(
      gradeSegment,
      branchPage,
      unhiddenState,
      false,
    );
    final c = _activeGradesCollection(detail, branchPage, unhiddenState);
    _expect(
      c.searchAction == 'setGradeFilters' &&
          c.sortAction == 'setGradeFilters' &&
          c.sorts.length == 3 &&
          c.itemBottomPadding == 8 &&
          c.sortDefaultLabel == '默认顺序' &&
          c.sortInactiveText == '排序' &&
          c.sortTooltip == '排序方式' &&
          c.sortShowCheck &&
          c.sortAccentActive &&
          c.sortMenuIcon == 'swapVert' &&
          c.sortItemHeight == 40,
      'G-49 每个空态分支的集合都必须保留搜索/排序接线、G-52 底距与 G-50 排序菜单样式',
    );
  }
  stdout.writeln(
    'OK G-50/G-46：搜索「搜索课程」、课程类型 5 项静态 select（含 valueField/labelField）、只看不及格、三种排序 value 绑定',
  );

  // 7. G-49 三态空文案精确匹配。
  final noQueryHit = await applyFilters(query: '不存在的课程xyz');
  _expect(
    (noQueryHit['gradeFilteredRows'] as List).isEmpty &&
        noQueryHit['gradeQuery'] == '不存在的课程xyz',
    '关键词无匹配应产出空 gradeFilteredRows 且回写 gradeQuery',
  );
  final detailQueryEmpty = _activeDetailCollapsible(
    gradeSegment,
    noQueryHit,
    unhiddenState,
    false,
  );
  final colQueryEmpty = _activeGradesCollection(
    detailQueryEmpty,
    noQueryHit,
    unhiddenState,
  );
  _expect(
    _renderEmptyText(colQueryEmpty, noQueryHit, 0) == '没有匹配「不存在的课程xyz」的课程',
    'G-49 搜索无匹配文案不精确：${_renderEmptyText(colQueryEmpty, noQueryHit, 0)}',
  );

  final noFailed = await applyFilters(
    pageVars: {
      'gradeDegreeRows': grades.where((g) => g['passed'] == true).toList(),
    },
    onlyFailed: true,
  );
  _expect(
    (noFailed['gradeFilteredRows'] as List).isEmpty &&
        noFailed['gradeOnlyFailed'] == true,
    '全通过数据开只看不及格应 0 行且 gradeOnlyFailed=true',
  );
  final detailNoFailed = _activeDetailCollapsible(
    gradeSegment,
    noFailed,
    unhiddenState,
    false,
  );
  final colNoFailed = _activeGradesCollection(
    detailNoFailed,
    noFailed,
    unhiddenState,
  );
  _expect(
    _renderEmptyText(colNoFailed, noFailed, 0) == '没有不及格记录',
    'G-49 无不及格记录文案不精确：${_renderEmptyText(colNoFailed, noFailed, 0)}',
  );

  final semEmpty = await applyFilters(
    pageVars: {'gradeDegreeRows': const <Object?>[]},
  );
  _expect(
    (semEmpty['gradeFilteredRows'] as List).isEmpty &&
        semEmpty['gradeQuery'] == '' &&
        semEmpty['gradeOnlyFailed'] == false,
    '无关键词未开只看不及格空集应满足学期空态条件',
  );
  final detailSemEmpty = _activeDetailCollapsible(
    gradeSegment,
    semEmpty,
    unhiddenState,
    false,
  );
  final colSemEmpty = _activeGradesCollection(
    detailSemEmpty,
    semEmpty,
    unhiddenState,
  );
  _expect(
    _renderEmptyText(colSemEmpty, semEmpty, 0) == '这个学期暂无成绩',
    'G-49 学期暂无成绩文案不精确：${_renderEmptyText(colSemEmpty, semEmpty, 0)}',
  );
  stdout.writeln('OK G-49：空态三分支精确文案（搜索词插值/没有不及格记录/这个学期暂无成绩）全部命中');

  // 8. G-52/53/54/55/56 行卡结构、标签、边框、副行与分数阈值/后缀。
  final item = colDefault.item;
  _expect(item is V2PanelSpec, '成绩行 item 根节点应为 panel');
  final cardPanel = item as V2PanelSpec;
  _expect(
    cardPanel.radius == 13 &&
        cardPanel.padding == 12 &&
        cardPanel.paddingLeft == 14 &&
        cardPanel.tone == 'surface' &&
        cardPanel.borderToneField == 'cardBorder57',
    'G-52 卡片应为 surface、radius=13、padding=12（上下 12）、paddingLeft=14、borderToneField=cardBorder57',
  );
  final itemTags = _nodesOfType<V2TagSpec>(item).toList();
  _expect(
    itemTags.length == 3,
    'G-53 行卡静态 tag 模板应恰好 3 个，实际 ${itemTags.length}',
  );
  _expect(
    itemTags[0].tone == 'warning' &&
        itemTags[1].tone == 'neutral' &&
        itemTags[2].tone == 'accent' &&
        itemTags[2].label.field == 'degreeTag57',
    '三类标签 tone 应为 warning（重修）/ neutral（类型）/ accent（学位课）',
  );
  for (final tag in itemTags) {
    _expect(
      tag.radius == 4 &&
          tag.fontSize == 9 &&
          tag.fontWeight == 'w600' &&
          tag.backgroundAlpha == 0.12 &&
          tag.paddingHorizontal == 4 &&
          tag.paddingVertical == 1,
      'G-56 tag 应为 radius=4/fontSize=9/w600/backgroundAlpha=0.12/padding=4x1，实际 '
      '${tag.radius}/${tag.fontSize}/${tag.fontWeight}/${tag.backgroundAlpha}/'
      '${tag.paddingHorizontal}x${tag.paddingVertical}',
    );
  }
  final scoreTexts = _nodesOfType<V2TextSpec>(
    item,
  ).where((t) => t.value.field == 'scoreDisplay').toList();
  _expect(
    scoreTexts.length == 1 &&
        scoreTexts.single.fontSize == 19 &&
        scoreTexts.single.style == 'title',
    'G-55 scoreDisplay styledText 应为 title 且 fontSize=19',
  );

  Map<String, Object?> rowByName(Map<String, Object?> page, String name) =>
      (page['gradeFilteredRows'] as List)
          .cast<Map>()
          .map((m) => m.cast<String, Object?>())
          .firstWhere((r) => r['courseName'] == name);

  _Rendered renderRow(Map<String, Object?> row, [Map<String, Object?>? page]) {
    final out = _Rendered();
    _render(item, row, page ?? defaultPage, unhiddenState, out);
    return out;
  }

  // 高等数学：学位课（由 degree_match 命中 planDegreeCourses）+ 92 分 → 92 + 分 + success。
  final mathRow = rowByName(defaultPage, '高等数学');
  _expect(mathRow['isDegree'] == true, 'degree_match 应将培养方案中的高等数学标为学位课');
  final mathOut = renderRow(mathRow);
  _expect(
    mathOut.fontSizes.contains(19) && mathOut.fontSizes.contains(9) == false,
    'G-55 分数渲染后应使用 19px 覆盖字号（tag 不写入 fontSizes）：${mathOut.fontSizes}',
  );
  _expect(
    mathOut.tagDetails.every(
      (t) =>
          t['radius'] == 4 &&
          t['fontSize'] == 9 &&
          t['fontWeight'] == 'w600' &&
          (t['backgroundAlpha'] as double) == 0.12 &&
          t['paddingHorizontal'] == 4 &&
          t['paddingVertical'] == 1,
    ),
    'G-56 行内实际渲染标签样式不符：${mathOut.tagDetails}',
  );
  _expect(
    mathOut.tags.contains('高等数学') == false &&
        mathOut.texts.first == '高等数学' &&
        mathOut.tags.join('|') == '必修|学位课' &&
        mathOut.tagDetails[1]['tone'] == 'accent' &&
        mathOut.texts.contains('92') &&
        mathOut.texts.contains('分') &&
        mathOut.colors.contains('success') &&
        mathOut.suffixParentTypes.contains('V2WrapSpec') &&
        !mathOut.borderTones.contains('danger'),
    'G-53/G-55 学位课 92 分应为 课程名 + [必修][学位课] + 92 分(success) 且无 danger 边框：'
    'tags=${mathOut.tags} colors=${mathOut.colors} suffixParents=${mathOut.suffixParentTypes}',
  );

  // 线性代数：重修 + 不及格 55 → 重修(warning) + 必修(neutral) + danger 边框 + danger 分数。
  final retakeRow = rowByName(defaultPage, '线性代数');
  _expect(
    retakeRow['retakeTag57'] == '重修' && retakeRow['cardBorder57'] == 'danger',
    'sgfDecorate57 应为重修不及格行生成 retakeTag57=重修 与 cardBorder57=danger',
  );
  final retakeOut = renderRow(retakeRow);
  _expect(
    retakeOut.tagDetails.length == 2 &&
        retakeOut.tagDetails[0]['label'] == '重修' &&
        retakeOut.tagDetails[0]['tone'] == 'warning' &&
        retakeOut.tagDetails[1]['label'] == '必修' &&
        retakeOut.tagDetails[1]['tone'] == 'neutral' &&
        retakeOut.borderTones.contains('danger') &&
        retakeOut.colors.contains('danger') &&
        retakeOut.texts.contains('55') &&
        retakeOut.texts.contains('分'),
    'G-52/53/55 重修不及格行应为 [重修 warning][必修 neutral]、danger 边框、danger 55 分：'
    'tags=${retakeOut.tagDetails} borders=${retakeOut.borderTones} colors=${retakeOut.colors}',
  );

  // 大学英语：84 分 → accent 且无「分」异常；体育 77 → accent（>=70），概率论 66 → warning（<70）。
  final englishOut = renderRow(rowByName(defaultPage, '大学英语'));
  _expect(
    englishOut.colors.contains('accent') &&
        englishOut.texts.contains('84') &&
        englishOut.texts.contains('分') &&
        !englishOut.tags.contains('重修') &&
        !englishOut.tags.contains('学位课'),
    '84 分应 accent + 分后缀，非重修非学位课不渲染对应标签：${englishOut.tagDetails} ${englishOut.colors}',
  );
  final peOut = renderRow(rowByName(defaultPage, '体育（一）'));
  final probOut = renderRow(rowByName(defaultPage, '概率论'));
  _expect(
    peOut.colors.contains('accent') && probOut.colors.contains('warning'),
    'G-55 77 分应为 accent、66 分应为 warning：pe=${peOut.colors} prob=${probOut.colors}',
  );
  // 非数值成绩「优秀」（score=null）：scoreDisplay=优秀、scoreTone=onSurface、无「分」后缀。
  final artRow = rowByName(defaultPage, '艺术鉴赏');
  final artOut = renderRow(artRow);
  _expect(
    artOut.texts.contains('优秀') &&
        !artOut.texts.contains('分') &&
        artOut.colors.contains('onSurface') &&
        !artOut.borderTones.contains('danger'),
    'G-55 非数值成绩（优秀）应显示原 scoreDisplay/onSurface 且不带「分」后缀：texts=${artOut.texts} colors=${artOut.colors}',
  );
  // 副行 metaLine（快照透传，含学分与绩点）。
  _expect(
    mathOut.texts.contains(mathRow['metaLine']) &&
        '${mathRow['metaLine']}'.contains('学分') &&
        '${mathRow['metaLine']}'.contains('绩点'),
    'G-54 副行应渲染 metaLine（含学分与绩点）：${mathOut.texts}',
  );
  for (final r in defaultPage['gradeFilteredRows'] as List) {
    final out = renderRow((r as Map).cast<String, Object?>());
    _assertCleanLabels(out.labels, '成绩行');
  }
  stdout.writeln(
    'OK G-52/G-53/G-54/G-55：radius13/padding12-14/重修与学位与类型标签/及格与不及格 danger 边框/scoreTone 阈值色/数值「分」后缀与非数值无后缀',
  );

  stdout.writeln(
    'OK 1.7.0 通用视觉参数：G-05 listPadding 16/8/16/0+bottomNav、G-52 itemBottomPadding=8、'
    'G-56 tag 4/9px/w600/12%/padding 4x1、G-55 scoreDisplay fontSize=19、'
    'G-57 segmented topInset=4（topBarInset+4）、G-50 tooltip/排序文案/默认顺序/勾选/accent/swapVert/40；'
    '其余 8 页与 flows 边界断言通过；像素级真机对照仍待设备验收',
  );

  _expect(transport.calls == 0, '全程网络调用必须为 0，实际 ${transport.calls}');
  _expect(
    _readText(dir, 'flows.json') == targetFlowsTextBefore,
    '验证结束时目标 flows.json 必须未被改动',
  );
  stdout.writeln('ALL PASS verify_v2_0_1_57_ui_views');
}
