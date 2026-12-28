# 校本助手 v2（0.1.95）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2），宿主协议下限 `>=1.31.0 <2.0.0`。
- 本版本只新增 `0.1.95/` 与 `tools/build_v2_0_1_95.py`、`tools/patch_v2_0_1_95_*.py`、`tools/verify_v2_0_1_95_partial_sync.dart`；`0.1.94` 及更早版本目录保持冻结。
- 已由发布者离线私钥签名：发布者 `ed25519:c152c23e418c28d8`，制品摘要 `be130d7651cc9ac334e9bce31966da060027fd21024dac4a01351c2541d70f8d`。

## 0.1.95 改动

### 1. 全量同步按数据项拆分

- 新教务全量不再是一个整条流程：课表、考试、培养方案、学籍各自成 flow，成绩复用既有成绩流程。
- 每个数据项独立校验并独立写回：单项请求失败、会话失效或返回空数据时，只跳过该项并保留该数据集原有内容。
- 登录页与学分页的全量组按 `jwglxt` 单源多条编排；旧的整条全量流程已删除，不再出现「一条失败全部丢弃」。

### 2. 批次状态与明细

- 批次按宿主 1.31.0 的「源级聚合 + 数据集明细」契约显示：源卡显示聚合短状态，详情列出各数据项结果。
- 全部成功、部分成功、全部失败分别映射为同步成功、部分成功、同步失败；部分成功单独成状态。

### 3. 成绩数据完整性

- 成绩行补稳定 `id`，重修记录不再被同名课程合并掉。
- 单页上限 300 条：声明总条数大于取回条数时判失败并保留原成绩；无总数字段且正好取满 300 条时按无法确认完整处理。
- 成绩页下拉触发同步写回后，先重算派生字段再应用学期筛选，避免分析区沿用旧统计。

### 4. 保留的能力与边界

- 继承 0.1.94 的三源开关、独立同步动作、AEXP 有界分页、matrix 门户发现与多表解析、每 flow 请求预算、来源隔离与凭据/trace 边界。
- 培养方案与学籍数据项不依赖当前学期，没有当前学期时仍可同步。
- 未包含培养方案 PDF 解析、后台同步进度、历史学期 AEXP 全量；不猜测未确认接口。

## 验证证据

### 结构 + 合成运行时回归（26 项）

```powershell
flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_95_partial_sync.dart
```

实测：`26` 项全部通过，覆盖各数据项独立写回、单项会话失效仍写回其它项、空课表/空成绩拦截、成绩总分校验与 300 条边界、批次状态映射、批次详情渲染、成绩页下拉重算顺序、宿主协议下限。

> 该验证器导入了 `flutter_test`，必须用 `flutter test` 运行；直接用 `dart` 执行会在本机 Dart 3.11/3.12 的 FFI 变换阶段崩溃，属于工具链问题。

### 插件 SDK

```powershell
dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95
dart run tool/plugin_sdk.dart verify third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95/plugin.gnplugin --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95/plugin.sig.json --publisher third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.95/publisher.json
```

实测：

```text
VALID plugin=cn.swust.campus-v2 version=0.1.95 digest=be130d7651cc9ac334e9bce31966da060027fd21024dac4a01351c2541d70f8d
VERIFIED plugin=cn.swust.campus-v2 version=0.1.95 keyId=ed25519:c152c23e418c28d8 digest=be130d7651cc9ac334e9bce31966da060027fd21024dac4a01351c2541d70f8d
```

## 真实验证状态

- 验证来自合成夹具、规范 SDK 制品与宿主测试；尚未用真实账号完成登录后全量同步验收，也未在模拟器上跑 0.1.95 的设备验收。
- 仓库不保存私钥；本目录只含公开 `publisher.json`、`plugin.sig.json` 与签名制品，不含账号、Cookie 或个人数据。
