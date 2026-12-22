# swust-legacy 迁移源码说明

本目录是统一插件仓库的过渡归档：包含从默认应用撤出的校本业务页面与贡献壳。文件名保持原样，便于和主应用旧版本对照：

- 页面：`campus_hub_page.dart`、`grades_page.dart`、`exams_page.dart`、`credit_page.dart`、`plan_page.dart`
- 2026-12-22 追加孤儿页面：`sources_page.dart`（校本数据源管理）、`calendar_page.dart`（SWUST 校历/放假）、`credit_model.dart`（通识学分认定）、`grade_analytics.dart`（绩点分析）、`captcha_dialog.dart`（旧验证码弹窗）、`sync_changes_sheet.dart`（旧同步变更摘要）
- 插件/贡献壳：`academics_plugin.dart`、`hub_plugin.dart`、`assistant_tools_plugin.dart`
- 测试：`test/` 下原有的综合页重排、考试下一场、培养方案、绩点分析、学校档案选择相关用例

当前这些文件内部仍使用旧主干的相对导入（如 `../../ui/state/app_state.dart`、`../plugin_kernel.dart`），**不随主应用分析/构建，也不是 `catalog.json` 中可安装的制品**。后续工作：逐个改成独立包或由声明式插件运行时提供的通用能力，接入宿主 SDK 后再签名发布。保留源码是为了不丢失已迁出的校本功能实现与回归用例。