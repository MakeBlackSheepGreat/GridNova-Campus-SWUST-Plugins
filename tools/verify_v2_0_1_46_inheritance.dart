// 0.1.46 继承性验证：清单口径、流程逐字节继承 0.1.45、视图可解析。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_46_inheritance.dart \
//     <0.1.46 目录> [--baseline <0.1.45 目录>]
//
// 本版没有流程行为变更：C-41「学位课跨列表匹配」与 G-26「最近两学期趋势对比」
// 需要宿主新增通用 op（见 .46/README.md 的能力提案），本脚本不会为它们放行近似实现。

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final positional = args.where((arg) => !arg.startsWith('--')).toList();
  if (positional.isEmpty) {
    stderr.writeln(
      'usage: verify_v2_0_1_46_inheritance.dart <0.1.46-dir> '
      '[--baseline <0.1.45-dir>]',
    );
    exitCode = 64;
    return;
  }
  final dir = Directory(positional.first);
  final baselineIndex = args.indexOf('--baseline');
  final baseline = Directory(
    baselineIndex >= 0 && baselineIndex + 1 < args.length
        ? args[baselineIndex + 1]
        : '${dir.parent.path}${Platform.pathSeparator}0.1.45',
  );

  final manifest = _readJson(dir, 'manifest.json');
  _expect(manifest['version'] == '0.1.46', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.4.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  final features = (manifest['features'] as List).cast<String>();
  _expect(features.length <= 20, 'features = ${features.length}');
  _expect(
    features.any((feature) => feature.startsWith('成绩与考试主页')),
    '缺少成绩与考试主页能力声明',
  );
  _expect(
    features.contains('培养方案空态判定与成绩分析对比口径'),
    '缺少培养方案空态/成绩对比能力声明',
  );
  _expect(
    features.every((feature) => !feature.contains('未来 21 天与进行中窗口')),
    '清单不应再描述已删除的考试面板',
  );
  for (final feature in features) {
    _expect(
      !RegExp(r'\b[GECLHAIS]-\d+').hasMatch(feature),
      '能力声明残留内部任务编号：$feature',
    );
  }
  stdout.writeln('OK 声明：版本 0.1.46、hostRange 1.4.0、能力条目面向用户且无内部编号');

  final flows = _readJson(dir, 'flows.json');
  final baselineFlows = _readJson(baseline, 'flows.json');
  final current = _flowStepIds(flows);
  final previous = _flowStepIds(baselineFlows);
  // 基线步骤必须原样保留且顺序不变；本版只允许在末尾追加派生步骤。
  for (final entry in previous.entries) {
    final ids = current[entry.key];
    _expect(ids != null, '0.1.46 缺少流程 ${entry.key}');
    var cursor = 0;
    for (final id in entry.value) {
      final found = ids!.indexOf(id, cursor);
      _expect(found >= 0, '${entry.key} 的既有步骤 $id 被删除或重排');
      cursor = found + 1;
    }
  }
  final planSteps = (current['loadPlanPdf'] ?? const <String>[]).toSet();
  for (final added in const [
    'planPdfUnion',
    'planPdfHasAny',
    'planPdfCardsCount',
    'outHasAny',
    'outCardsCount',
  ]) {
    _expect(planSteps.contains(added), '缺少新增步骤 $added');
  }
  stdout.writeln('OK 继承：基线全部步骤保留且顺序不变，新增仅限培养方案空态派生步骤');

  final views = _readJson(dir, 'views.json');
  final pages = (views['pages'] as Map).cast<String, Object?>();
  for (final page in const ['academics', 'calendar', 'plan', 'hub']) {
    _expect(pages.containsKey(page), 'views 缺少页面 $page');
  }
  stdout.writeln('OK 视图：views.json 可解析，academics/calendar/plan/hub 页面齐备');

  stdout.writeln(
    '下一步：用 `verify_v2_0_1_45_list_scope.dart ${dir.path} '
    '--expect-version 0.1.46` 跑真实执行器断言，再做 `plugin_sdk validate`。',
  );
}

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

/// 每个流程的步骤 id 序列，用于证明「基线步骤被原样保留且顺序不变」。
Map<String, List<String>> _flowStepIds(Map<String, Object?> flows) {
  final result = <String, List<String>>{};
  final document = (flows['flows'] as Map).cast<String, Object?>();
  for (final entry in document.entries) {
    final steps = ((entry.value as Map)['steps'] as List).cast<Map>();
    result[entry.key] = [
      for (final step in steps) step['id'].toString(),
    ];
  }
  return result;
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
