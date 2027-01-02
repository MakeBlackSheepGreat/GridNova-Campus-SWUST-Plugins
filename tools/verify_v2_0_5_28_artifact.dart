// 0.5.28 制品结构验证（链校验要求每个版本有验证器）。
import 'package:flutter_test/flutter_test.dart';

import 'v2_artifact_check.dart';

void main() {
  group('0.5.28 artifact', () {
    runV2ArtifactCheck('0.5.28');
  });
}
