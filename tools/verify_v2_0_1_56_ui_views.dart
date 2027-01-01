// 0.1.56 UI 视图补丁独立回归：考试卡紧凑密度、无日期单行、临考高亮、
// 已结束 muted、地点行/空角标守卫、学期选择器与最近一场卡对齐。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_56_ui_views.dart <0.1.56目录> [0.1.55基线目录]
//
// 只用合成数据与正式 DeclarativeViews / DeclarativeFlow 执行器；0 网络、
// 0 设备、不改写产物目录（幂等复跑在系统临时目录进行）。

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const List<String> _examBinds = [
  'examOngoing',
  'examUpcoming',
  'examPending',
  'examFinished',
];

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
  final List<Map<String, String>> tagDetails = [];
  final List<String> icons = [];
  final List<String> borderTones = [];
  final List<String> panelTones = [];
  final List<int> rowChildCounts = [];
  final List<String> emptyTags = [];
  final List<String> colors = [];
  final List<int?> maxLines = [];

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

V2CollectionSpec _findCollection(ViewNode root, String bind) {
  final found = _nodesOfType<V2CollectionSpec>(
    root,
  ).where((c) => c.bind == bind).toList();
  _expect(found.length == 1, 'bind=$bind 的列表应恰好 1 个，实际 ${found.length}');
  return found.single;
}

V2WhenSpec _examSegmentNode(DeclarativeViews views) {
  final found = _nodesOfType<V2WhenSpec>(
    views.page('academics')!.root,
  ).where((w) => w.segment == 'gradesSegment' && w.equals == 1).toList();
  _expect(found.length == 1, '考试 segment 分支应恰好 1 个');
  return found.single;
}

String _resolveValue(
  ValueRef ref,
  Map<String, Object?>? row,
  Map<String, Object?> page,
) {
  final field = ref.field;
  if (field != null) {
    if (row != null && row[field] != null) return row[field].toString();
    if (page[field] != null) return page[field].toString();
    return '';
  }
  final template = ref.template;
  if (template != null) {
    return template.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z][a-zA-Z0-9_]*)\}\}'),
      (m) {
        final name = m.group(1)!;
        final rv = row?[name] ?? page[name];
        if (rv is String || rv is num || rv is bool) return rv.toString();
        return '';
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
  if (node.varName == null) return false;
  final value = row?[node.varName!] ?? page[node.varName!];
  bool eq(Object? expected) =>
      value == expected || value?.toString() == expected?.toString();
  return node.varNotEquals != null
      ? !eq(node.varNotEquals)
      : eq(node.varEquals);
}

String _resolveColorField(String? field, String fallback, Map<String, Object?>? row, Map<String, Object?> page) {
  if (field == null) return fallback;
  final v = row?[field] ?? page[field];
  return (v ?? '').toString().trim().isEmpty ? fallback : v.toString().trim();
}

void _render(
  ViewNode node,
  Map<String, Object?>? row,
  Map<String, Object?> page,
  _Rendered out,
) {
  if (node is V2ColumnSpec ||
      node is V2WrapSpec ||
      node is V2PaddingSpec ||
      node is V2CollapsibleSpec) {
    for (final child in _childNodes(node)) {
      _render(child, row, page, out);
    }
  } else if (node is V2RowSpec) {
    // 宿主 Row 对所有非 icon 子节点（包括渲染为 SizedBox.shrink 的 when）
    // 一律包 Expanded；验证器据此检查条件子节点不放在 Row 内。
    out.rowChildCounts.add(node.children.length);
    for (final child in node.children) {
      _render(child, row, page, out);
    }
  } else if (node is V2PanelSpec) {
    out.panelTones.add(node.tone);
    out.borderTones.add(_resolveColorField(node.borderToneField, 'neutral', row, page));
    for (final child in node.children) {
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
    if (value.isNotEmpty) {
      out.texts.add(value);
      out.maxLines.add(node.maxLines);
      out.colors.add(
        _resolveColorField(node.colorField, node.color, row, page),
      );
    }
  } else if (node is V2TagSpec) {
    // 宿主 tag 对空 label 返回 SizedBox.shrink（不产生可见空角标）。
    final label = _resolveValue(node.label, row, page);
    if (label.trim().isEmpty) {
      out.emptyTags.add(label);
    } else {
      out.tags.add(label);
      tagDetailsAdd(out, label, _resolveColorField(node.toneField, node.tone, row, page));
    }
  } else if (node is V2BadgeSpec) {
    out.badges.add(_resolveValue(node.label, row, page));
  } else if (node is V2ButtonSpec) {
    final label = _resolveValue(node.label, row, page);
    if (label.isNotEmpty) out.texts.add(label);
  } else if (node is V2IconSpec) {
    out.icons.add(node.name);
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
  }
}

void tagDetailsAdd(_Rendered out, String label, String tone) {
  out.tagDetails.add({'label': label, 'tone': tone});
}

void _assertCleanLabels(List<String> labels, String scope) {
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

void _assertRowsNoConditionalSlots(ViewNode root, String scope) {
  for (final row in _nodesOfType<V2RowSpec>(root)) {
    for (final child in row.children) {
      _expect(
        child is! V2WhenSpec,
        '$scope Row 直接子节点不得为条件 when（宿主 Expanded 会留空槽）',
      );
    }
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.length > 2) {
    stderr.writeln(
      'usage: verify_v2_0_1_56_ui_views.dart <0.1.56-dir> [0.1.55-baseline-dir]',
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
  _expect(manifestRaw['version'] == '0.1.56', 'manifest.version 应为 0.1.56');
  _expect(
    manifestRaw['hostRange'] == '>=1.6.0 <2.0.0',
    'hostRange 应为 >=1.6.0 <2.0.0',
  );

  final parsed = DeclarativeViews.parse(viewsRaw);
  _expect(parsed.pageIds.length == 9, '页面数量应为 9');
  final academicsPage = parsed.page('academics')!;

  if (args.length == 2) {
    final baseDir = Directory(args[1]);
    if (baseDir.existsSync()) {
      final baseViews = _readJson(baseDir, 'views.json');
      final afterPages = (viewsRaw['pages'] as Map).cast<String, Object?>();
      final beforePages = (baseViews['pages'] as Map).cast<String, Object?>();
      for (final key in beforePages.keys) {
        if (key == 'academics') continue;
        _expect(
          jsonEncode(afterPages[key]) == jsonEncode(beforePages[key]),
          '非目标页 $key 不得改动',
        );
      }
      // 成绩段（gradesSegment==0）与页面 actions 必须逐字保持 .55。
      final beforeAcad = (beforePages['academics'] as Map).cast<String, Object?>();
      final afterAcad = (afterPages['academics'] as Map).cast<String, Object?>();
      _expect(
        jsonEncode(afterAcad['actions']) == jsonEncode(beforeAcad['actions']),
        'academics.actions 不得改动（保留 .55 试算/筛选接线）',
      );
      final beforeRoot =
          (beforeAcad['root'] as Map)['children'] as List;
      final afterRoot = (afterAcad['root'] as Map)['children'] as List;
      _expect(
        beforeRoot.length == afterRoot.length,
        'academics.root 顶层节点数不得变化',
      );
      for (var i = 0; i < beforeRoot.length; i++) {
        final node = beforeRoot[i] as Map;
        final isExamSeg = node['type'] == 'when' &&
            node['segment'] == 'gradesSegment' &&
            node['equals'] == 1;
        if (!isExamSeg) {
          _expect(
            jsonEncode(afterRoot[i]) == jsonEncode(node),
            'academics.root[$i]（非考试段）不得改动',
          );
        }
      }
    } else {
      stderr.writeln('提示：基线目录不存在，跳过跨版本页面边界对比：${baseDir.path}');
    }
  }

  // 幂等 + 不触碰 flows.json。
  final tmp = Directory.systemTemp.createTempSync('gn56_views_idem_');
  try {
    for (final name in ['views.json', 'flows.json']) {
      File('${tmp.path}${Platform.pathSeparator}$name')
          .writeAsStringSync(_readText(dir, name), flush: true);
    }
    final once = _readText(tmp, 'views.json');
    final flowsBefore = _readText(tmp, 'flows.json');
    final py = Platform.isWindows ? 'python' : 'python3';
    final script = File(Platform.script.toFilePath())
        .parent
        .uri
        .resolve('patch_v2_0_1_56_views.py');
    final proc = await Process.run(py, [
      script.toFilePath(),
      '--target',
      tmp.path,
    ]);
    _expect(proc.exitCode == 0, '幂等复跑补丁失败：${proc.stderr}');
    _expect(_readText(tmp, 'views.json') == once, '补丁必须原地幂等');
    _expect(_readText(tmp, 'flows.json') == flowsBefore, '视图补丁不得改写 flows.json');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('OK schema 解析、非考试页/成绩段/actions 零改动、补丁原地幂等通过');

  final examSegment = _examSegmentNode(parsed);
  _assertRowsNoConditionalSlots(examSegment, '考试区');
  for (final bind in _examBinds) {
    final col = _findCollection(academicsPage.root, bind);
    _expect(col.hideWhenEmpty, '$bind 列表应 hideWhenEmpty=true');
  }

  // 真实 refreshAcademics 合成考试集。
  final transport = _NoTransport();
  final flow = DeclarativeFlow.fromDocument(flowsRaw, 'refreshAcademics');
  final now = DateTime.now();
  String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final sem1 = '${now.year}-${now.year + 1}-1';
  final sem2 = '${now.year - 1}-${now.year}-2';
  final semStart = DateTime(now.year, now.month, now.day - 14);
  final out = await flow.run(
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
    initialVars: {
      'grades': const <Object?>[],
      'exams': [
        {
          'id': 'e-next',
          'courseName': '最近线性代数',
          'semesterId': sem1,
          'examDate': isoDay(now.add(const Duration(days: 1))),
          'startTime': '09:00',
          'endTime': '11:00',
          'location': '西区教学楼 305',
          'seatNo': '21',
        },
        {
          'id': 'e-today',
          'courseName': '今日进行中考试',
          'semesterId': sem1,
          'examDate': isoDay(now),
          'startTime': '00:01',
          'endTime': '23:59',
          'location': '东区教学楼 101',
          'seatNo': '8',
        },
        {
          'id': 'e-soon',
          'courseName': '两天后考试',
          'semesterId': sem1,
          'examDate': isoDay(now.add(const Duration(days: 2))),
          'startTime': '14:00',
          'endTime': '16:00',
          'location': '',
          'seatNo': '',
        },
        {
          'id': 'e-later',
          'courseName': '十天后考试',
          'semesterId': sem1,
          'examDate': isoDay(now.add(const Duration(days: 10))),
          'startTime': '14:00',
          'endTime': '16:00',
          'location': '北区教学楼 202',
          'seatNo': '3',
          'examBatch': '第二场',
        },
        {
          'id': 'e-nodate',
          'courseName': '大学物理未排期考试课程名称很长很长用于验证单行省略',
          'semesterId': sem1,
          'examDate': null,
          'startTime': null,
          'endTime': null,
          'location': null,
          'seatNo': null,
        },
        {
          'id': 'e-past',
          'courseName': '已结束高等数学',
          'semesterId': sem2,
          'examDate': isoDay(now.subtract(const Duration(days: 12))),
          'startTime': '08:00',
          'endTime': '10:00',
          'location': '旧教学楼 108',
          'seatNo': '02',
          'examBatch': '第一批',
        },
      ],
      'semesters': [
        {'id': sem1, 'name': '本学期合成', 'startDate': isoDay(semStart)},
        {
          'id': sem2,
          'name': '上学期合成',
          'startDate': isoDay(DateTime(now.year - 1, 2, 20)),
        },
      ],
      'planCourses': const <Object?>[],
      'planDegreeCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'examSemesterScope': '',
      'gradeSemesterScope': '',
    },
  );
  final data = out.outputs;
  _expect(transport.calls == 0, 'refreshAcademics 网络调用必须为 0');

  Map<String, Object?> findRow(String name) {
    for (final bind in _examBinds) {
      for (final raw in (data[bind] as List? ?? const [])) {
        final m = (raw as Map).cast<String, Object?>();
        if (m['courseName'] == name) return m;
      }
    }
    throw StateError('未找到合成考试行 $name');
  }

  // E-32：dayTone52 与 dayText 组合 + tag 颜色。
  final ongoingItem = _renderRow(academicsPage.root, findRow('今日进行中考试'), data);
  _expect(
    ongoingItem.tagDetails.any(
      (t) => t['label'] == '进行中' && t['tone'] == 'warning',
    ),
    'E-32 进行中徽标应为 warning 色：${ongoingItem.tagDetails}',
  );
  final todayRow = {
    ...findRow('今日进行中考试'),
    'dayText': '今天',
    'dayTone52': 'warning',
    'phase': 'upcoming',
  };
  final todayItem = _renderRow(academicsPage.root, todayRow, data);
  _expect(
    todayRow['dayTone52'] == 'warning' &&
        todayItem.tagDetails.any((t) => t['label'] == '今天' && t['tone'] == 'warning'),
    'E-32 今天徽标应为 warning 色：${todayItem.tagDetails}',
  );
  final pendingDatedRow = {
    ...findRow('两天后考试'),
    'courseName': '有日期无时刻考试',
    'phase': 'pending',
    'startMark52': '',
    'endMark52': '',
    'dayText': '',
    'dayTone52': 'neutral',
  };
  final pendingDatedItem = _renderRow(academicsPage.root, pendingDatedRow, data);
  _expect(
    pendingDatedItem.texts.contains('时间待定') &&
        pendingDatedItem.tagDetails.isEmpty &&
        pendingDatedItem.badges.isEmpty &&
        !pendingDatedItem.texts.any((t) => t.contains('开始 ·')),
    'E-29 有日期但无开始时刻应显示「时间待定」且无角标：${pendingDatedItem.labels}',
  );
  final soonItem = _renderRow(academicsPage.root, findRow('两天后考试'), data);
  _expect(
    soonItem.tagDetails.any((t) => t['label'] == '2 天后' && t['tone'] == 'warning') &&
        soonItem.borderTones.contains('warning'),
    'E-28/E-32 2 天后应为 warning 角标与 warning 边框：${soonItem.tagDetails} ${soonItem.borderTones}',
  );
  final laterItem = _renderRow(academicsPage.root, findRow('十天后考试'), data);
  _expect(
    laterItem.tagDetails.any((t) => t['label'] == '10 天后' && t['tone'] == 'neutral') &&
        !laterItem.borderTones.contains('warning') &&
        laterItem.texts.contains('第二场'),
    'E-30/E-32 >3 天徽标应为 neutral 且无预警边框、显示批次：${laterItem.labels}',
  );
  stdout.writeln('OK E-28/E-32/E-30：临考 warning 边框与角标、>3 天 neutral、批次文本');

  // E-27：无日期紧凑单行。
  final nodateItem = _renderRow(academicsPage.root, findRow('大学物理未排期考试课程名称很长很长用于验证单行省略'), data);
  _expect(
    nodateItem.icons.length == 1 &&
        nodateItem.icons.single == 'schedule' &&
        nodateItem.texts.length == 2 &&
        nodateItem.texts.last == '时间待定' &&
        nodateItem.texts.first.contains('大学物理') &&
        nodateItem.labels.length == 2 &&
        nodateItem.tagDetails.isEmpty &&
        nodateItem.badges.isEmpty &&
        !nodateItem.icons.contains('place') &&
        nodateItem.maxLines.whereType<int>().contains(1),
    'E-27 无日期必须只渲染「课程名 + 时间待定」单行紧凑结构与 schedule 图标：'
    '${nodateItem.labels} icons=${nodateItem.icons}',
  );
  // 紧凑行结构静态校验：圆角 11。
  final nodatePanel = _nodesOfType<V2PanelSpec>(
    _findCollection(academicsPage.root, 'examPending').item,
  ).firstWhere((p) => p.radius == 11);
  _expect(nodatePanel.children.length == 1, 'E-27 紧凑卡 panel 只含 1 个 Row');
  stdout.writeln('OK E-27：无日期紧凑单行（圆角 11 + schedule 图标 + 单行省略 + 右侧时间待定）');

  // E-29 时间三分支（有日期考试）与 E-31 地点行守卫。
  _expect(
    ongoingItem.texts.contains('00:01 - 23:59') &&
        !ongoingItem.texts.any((t) => t.contains('开始 ·')),
    '完整时间对显示「开始 - 结束」：${ongoingItem.texts}',
  );
  _expect(
    soonItem.texts.contains('14:00 - 16:00') &&
        !soonItem.icons.contains('place') &&
        !soonItem.labels.any((t) => t.contains('东区') || t.contains('座位')),
    '完整时间对显示「开始 - 结束」，无地点不渲染地点行/图标：${soonItem.labels}',
  );
  _expect(
    laterItem.texts.contains('14:00 - 16:00') &&
        laterItem.icons.contains('place') &&
        laterItem.texts.contains('北区教学楼 202 · 座位 3'),
    'E-31 有地点时渲染 place 图标 + 「地点 · 座位 X」：${laterItem.labels}',
  );
  stdout.writeln('OK E-29/E-31：时间三分支互斥，有/无地点行与图标正确，地点拼接正确');

  // E-33 已结束 muted + 零倒计时角标/边框。
  final pastRow = findRow('已结束高等数学');
  final pastItem = _renderRow(academicsPage.root, pastRow, data);
  _expect(
    pastRow['titleTone56'] == 'muted' &&
        pastRow['dateTone56'] == 'muted' &&
        pastItem.colors.where((c) => c == 'muted').length >= 3 &&
        pastItem.tagDetails.isEmpty &&
        pastItem.badges.isEmpty &&
        !pastItem.borderTones.contains('warning') &&
        pastItem.labels.contains('12月') == false &&
        pastItem.texts.contains('08:00 - 10:00') &&
        pastItem.texts.contains('第一批'),
    'E-33 已结束必须标题/日期 muted 且无角标、无预警边框：colors=${pastItem.colors} tags=${pastItem.tagDetails} borders=${pastItem.borderTones}',
  );
  stdout.writeln('OK E-33：已结束标题与日期 muted、零空角标、无预警边框');

  // E-10 选择器外观与接线。
  final selects = _nodesOfType<V2SelectSpec>(
    examSegment,
  ).where((s) => s.action == 'setExamSemester').toList();
  _expect(selects.length == 1, 'setExamSemester 选择器应恰好 1 个');
  final sel = selects.single;
  final rawViews = (viewsRaw['pages'] as Map)['academics'] as Map;
  Map? rawSelectJson;
  void findRawSelect(Object? n) {
    if (n is Map) {
      if (n['type'] == 'select' && n['action'] == 'setExamSemester') {
        rawSelectJson = n;
      }
      for (final v in n.values) {
        findRawSelect(v);
      }
    } else if (n is List) {
      for (final v in n) findRawSelect(v);
    }
  }
  findRawSelect(rawViews['root']);
  _expect(
    rawSelectJson?['label'] == '切换学期' &&
        rawSelectJson?['bind'] == 'examSemesterOptions' &&
        rawSelectJson?['valueField'] == 'value' &&
        rawSelectJson?['labelField'] == 'label' &&
        rawSelectJson?['selected'] == 'examSemesterScope' &&
        rawSelectJson?['seedField'] == 'examSemesterScope' &&
        sel.label == '切换学期',
    'E-10 考试学期选择器绑定与标签不符：$rawSelectJson',
  );
  final opts = (data['examSemesterOptions'] as List).cast<Map>();
  _expect(
    opts.length == 3 &&
        opts.first['value'] == '' &&
        opts.first['label'] == '全部考试',
    'E-04/E-10 学期选项首项应为「全部考试」，共 3 项：$opts',
  );
  stdout.writeln('OK E-10：学期选择器标签「切换学期」、绑定 examSemesterOptions/setExamSemester、首项全部考试');

  // E-12/E-13 最近一场卡：primaryContainer tone、图钉图标、课程/详情/学期行。
  final rawRoot = (viewsRaw['pages'] as Map)['academics']['root'];
  Map? nextPanelJson;
  void findNextPanel(Object? n) {
    if (n is Map) {
      if (n['type'] == 'panel' && jsonEncode(n).contains('最近一场考试')) {
        nextPanelJson = n;
      }
      for (final v in n.values) {
        findNextPanel(v);
      }
    } else if (n is List) {
      for (final v in n) findNextPanel(v);
    }
  }
  findNextPanel(rawRoot);
  _expect(
    nextPanelJson != null &&
        nextPanelJson!['tone'] == 'primary' &&
        jsonEncode(nextPanelJson).contains('pushPinOutlined') &&
        jsonEncode(nextPanelJson).contains('{{nextExamCourse}}') &&
        jsonEncode(nextPanelJson).contains('{{nextExamDetail}}') &&
        jsonEncode(nextPanelJson).contains('{{nextExamSemesterLine}}') &&
        jsonEncode(nextPanelJson).contains('{{nextExamCountdown}}'),
    'E-12/E-13 最近一场卡 tone/图标/字段缺失：$nextPanelJson',
  );
  _expect(
    data['hasNextExam'] == true &&
        data['nextExamCourse'] == '最近线性代数' &&
        (data['nextExamDetail'] as String).contains('西区教学楼 305') &&
        (data['nextExamDetail'] as String).contains('座位 21') &&
        (data['nextExamCountdown'] as String).startsWith('还有 '),
    '最近一场数据绑定值异常：next=${data['nextExamCourse']} detail=${data['nextExamDetail']} cd=${data['nextExamCountdown']}',
  );
  // E-03 空态保持原文。
  final rawExamSegment = [
    for (final node in (rawViews['root'] as Map)['children'] as List)
      if (node is Map &&
          node['type'] == 'when' &&
          node['segment'] == 'gradesSegment' &&
          node['equals'] == 1)
        node,
  ];
  _expect(
    rawExamSegment.length == 1 &&
        jsonEncode(rawExamSegment).contains('还没有考试安排') &&
        jsonEncode(rawExamSegment).contains('教务系统公布考试安排后，同步一次就会显示在这里') &&
        jsonEncode(rawExamSegment).contains('手机号登录 / 同步') &&
        jsonEncode(rawExamSegment).contains('eventNote'),
    'E-03 空态文案/图标必须保留',
  );
  _assertCleanLabels(
    [...todayItem.labels, ...soonItem.labels, ...laterItem.labels, ...pastItem.labels],
    '考试卡渲染',
  );
  _expect(transport.calls == 0, '全部渲染断言后网络调用仍必须为 0');
  stdout.writeln('OK E-12/E-13/E-03：最近一场 primaryContainer+图钉+字段拼接，空态保留，全程 0 网络');
  stdout.writeln('ALL PASS verify_v2_0_1_56_ui_views');
}

_Rendered _renderRow(
  ViewNode pageRoot,
  Map<String, Object?> row,
  Map<String, Object?> page,
) {
  final col = _findCollection(pageRoot, _bindForRow(row));
  final out = _Rendered();
  _render(col.item, row, page, out);
  return out;
}

String _bindForRow(Map<String, Object?> row) {
  switch (row['phase']) {
    case 'ongoing':
      return 'examOngoing';
    case 'upcoming':
      return 'examUpcoming';
    case 'finished':
      return 'examFinished';
    default:
      return 'examPending';
  }
}
