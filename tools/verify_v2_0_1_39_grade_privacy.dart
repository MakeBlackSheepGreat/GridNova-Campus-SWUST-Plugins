// 0.1.39 成绩隐藏联动与趋势空态切片合成验证。
//
// 用法：dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_39_grade_privacy.dart <插件版本目录>

import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: verify_v2_0_1_39_grade_privacy.dart <version-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args[0]);
  final pkg = await PluginPackage.fromDirectory(dir);
  if (pkg.version != '0.1.39' || pkg.hostRange != '>=1.1.0 <2.0.0') {
    throw StateError('unexpected version/hostRange: ${pkg.version} ${pkg.hostRange}');
  }

  var rejectedOldHost = false;
  try {
    await PluginPackage.fromDirectory(dir, hostVersion: '1.0.0');
  } on PluginSdkException catch (e) {
    rejectedOldHost = e.code == 'MANIFEST_HOST_INCOMPATIBLE';
  }
  if (!rejectedOldHost) {
    throw StateError('host 1.0.0 should be rejected with MANIFEST_HOST_INCOMPATIBLE');
  }

  final plugin = pkg.toExternalPlugin();
  final page = plugin.views.page('academics');
  if (page == null) throw StateError('academics page missing');

  var guardCollapsible = false;
  var guardDialog = false;
  var trendEmptyOk = false;

  void scan(ViewNode node) {
    if (node is V2WhenSpec && node.toggleId == 'hideGrades' && !node.toggleEquals) {
      for (final child in node.children) {
        if (child is V2CollapsibleSpec) guardCollapsible = true;
        if (child is V2DialogSpec) guardDialog = true;
      }
    }
    if (node is V2CollectionSpec && node.bind == 'anTrend') {
      trendEmptyOk = node.emptyText == '暂无可计算的数值成绩';
    }
    final children = switch (node) {
      V2ColumnSpec() => node.children,
      V2WhenSpec() => node.children,
      V2CollapsibleSpec() => node.children,
      _ => const <ViewNode>[],
    };
    for (final child in children) {
      scan(child);
    }
  }

  scan(page.root);
  if (!guardCollapsible || !guardDialog || !trendEmptyOk) {
    throw StateError('G-20/G-32/G-24 view guards mismatch');
  }

  stdout.writeln('OK 0.1.39 digest=${pkg.digest} hostRange=${pkg.hostRange} G-20/G-32/G-24 verified');
  stdout.writeln('OK host 1.1.0 accepted, host 1.0.0 rejected');
}
