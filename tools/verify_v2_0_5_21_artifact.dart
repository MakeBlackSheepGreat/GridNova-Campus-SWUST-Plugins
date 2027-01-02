// 0.5.21 制品结构验证（链校验要求每个版本有验证器）。
// 运行：flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_5_21_artifact.dart

import 'package:flutter_test/flutter_test.dart';

import 'v2_artifact_check.dart';

void main() {
  group('0.5.21 artifact', () {
    runV2ArtifactCheck('0.5.21');
  });
}
