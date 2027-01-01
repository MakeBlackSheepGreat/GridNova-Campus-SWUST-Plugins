// 0.1.40 成绩明细折叠、试算标签与不及格空态切片合成验证。
//
// 用法：dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_40_grade_detail.dart <插件版本目录>

import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: verify_v2_0_1_40_grade_detail.dart <version-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args[0]);
  final pkg = await PluginPackage.fromDirectory(dir);
  if (pkg.version != '0.1.40' || pkg.hostRange != '>=1.1.0 <2.0.0') {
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

  var detailVisibleOk = false;
  var detailHiddenOk = false;
  var failedEmptyOk = false;
  var labelOk = false;

  void scanFields(List<V2DialogFieldSpec> fields) {
    for (final f in fields) {
      if (f.name == 'projectedCredits' && f.label == '预计课程学分') {
        labelOk = true;
      }
    }
  }

  void scan(ViewNode node) {
    if (node is V2DialogSpec) scanFields(node.fields);
    if (node is V2CollapsibleSpec) {
      final t = node.title.literal ?? node.title.template;
      final s = node.subtitle?.template ?? node.subtitle?.literal;
      if (t == '成绩明细' && s == '共 {{statsCourseCount}} 门' && node.initiallyExpanded) {
        detailVisibleOk = true;
      }
      if (t == '成绩明细' && s == '已隐藏' && !node.initiallyExpanded) {
        detailHiddenOk = true;
      }
      for (final child in node.children) {
        scan(child);
      }
      return;
    }
    if (node is V2CollectionSpec && node.bind == 'failedGrades') {
      if (node.emptyText == '没有不及格记录') failedEmptyOk = true;
    }
    final children = switch (node) {
      V2ColumnSpec() => node.children,
      V2WhenSpec() => node.children,
      V2PanelSpec() => node.children,
      V2RowSpec() => node.children,
      _ => const <ViewNode>[],
    };
    for (final child in children) {
      scan(child);
    }
  }

  scan(page.root);
  if (!detailVisibleOk || !detailHiddenOk || !failedEmptyOk || !labelOk) {
    throw StateError('G-35/G-47/G-48/G-49 checks failed: detailV=$detailVisibleOk detailH=$detailHiddenOk failedE=$failedEmptyOk label=$labelOk');
  }

  stdout.writeln('OK 0.1.40 digest=${pkg.digest} hostRange=${pkg.hostRange} G-35/G-47/G-48/G-49 verified');
  stdout.writeln('OK host 1.1.0 accepted, host 1.0.0 rejected');
}



