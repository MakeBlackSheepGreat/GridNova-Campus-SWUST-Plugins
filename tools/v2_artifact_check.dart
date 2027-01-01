// 校本插件 v2 制品的通用结构检查（供 verify_v2_0_5_* 验证器复用）。
//
// 只读插件制品 JSON 与宿主协议常量：0 网络、0 账号、0 设备、0 签名。
// 检查项：manifest 版本与 hostRange、views 能被宿主解析器接受、
// 每个 page action 都指向真实存在的 flow。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';

const _root = 'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2';

Map<String, Object?> _load(String dir, String name) =>
    jsonDecode(File('$_root/$dir/$name').readAsStringSync())
        as Map<String, Object?>;

bool _satisfies(String range, String version) {
  final match = RegExp(r'>=\s*([0-9.]+)\s*<\s*([0-9.]+)').firstMatch(range);
  if (match == null) return false;
  List<int> parts(String v) => v.split('.').map(int.parse).toList();
  final current = parts(version);
  final low = parts(match.group(1)!);
  final high = parts(match.group(2)!);
  int cmp(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      final d = a[i] - b[i];
      if (d != 0) return d;
    }
    return 0;
  }

  return cmp(current, low) >= 0 && cmp(current, high) < 0;
}

void runV2ArtifactCheck(String version) {
  test('$version manifest 版本与 hostRange', () {
    final manifest = _load(version, 'manifest.json');
    expect(manifest['version'], version);
    final range = manifest['hostRange'] as String;
    expect(
      _satisfies(range, kHostProtocolVersion),
      isTrue,
      reason: '宿主 $kHostProtocolVersion 不在 $range 范围内',
    );
    final features = manifest['features'] as List;
    expect(features.length, lessThanOrEqualTo(20));
    for (final feature in features) {
      expect(feature.toString().length, lessThanOrEqualTo(80));
    }
  });

  test('$version views 能被宿主解析器接受，且 action 指向存在的流程', () {
    final views = DeclarativeViews.parse(_load(version, 'views.json'));
    final flows = _load(version, 'flows.json');
    final defined = (flows['flows']! as Map).keys.cast<String>().toSet();
    expect(views.pageIds, isNotEmpty);
    final missing = <String>[];
    for (final id in views.pageIds) {
      for (final action in views.page(id)!.actions.values) {
        if (!defined.contains(action)) missing.add('$id:$action');
      }
    }
    expect(missing, isEmpty, reason: '悬空 action：$missing');
  });

  test('$version 全部流程都能被宿主解释器解析', () {
    final flows = _load(version, 'flows.json');
    final doc = <String, Object?>{
      'schemaVersion': flows['schemaVersion'],
      'flows': flows['flows'],
    };
    for (final id in (flows['flows']! as Map).keys.cast<String>()) {
      final flow = DeclarativeFlow.fromDocument(doc, id);
      expect(flow.id, id);
    }
  });
}
