# 校本插件迁移清单

统一仓库 `sources/` 是全部已撤出校本源码的集中位置；`plugins/` 只存放已签名可安装制品。以下状态按实际代码与验证记录更新，不把迁移中的源码写成可安装插件。

| 功能 | 当前状态 | 统一仓库位置 / 目标插件 |
|---|---|---|
| 校内常用系统入口说明 | 已发布 0.1.0 签名静态说明插件，应用商店已实机安装验证 | `plugins/cn.swust.campus-index/0.1.0/` |
| 创新实践班/特色培养名单与页面 | 已从默认应用撤出，源码已归集到统一仓库；尚未打包为 `.gnplugin` | `sources/swust-innovation/` |
| 成绩、考试、综合页、培养方案展示、学分页面、AI 工具设置等前期撤出物 | 已从 lib/test 物理撤出，源码统一归档；仍引用旧宿主接口，待解耦 | `sources/swust-legacy/` |
| 学校档案、常用入口、电话班车、通识学分要求 | 2026-12-22 已从主应用 `lib/school/` 全部迁出，`school.dart` 与 `swust_school.dart` 均在插件仓库，主应用无学校档案注册/引用 | `sources/swust-school/`（过渡归档） |
| 校历、放假、讲次分带、作息来源数据 | 2026-12-22 已从 `lib/core/campus_time.dart` 迁出 `swustCalendar/swustHolidays/swustBands/builtinTermOf/holidayOf`；主应用只保留通用 `Schedule.defaults` | `sources/swust-calendar/campus_time_swust.dart` |
| 培养方案/学位课数据模型与学分计算 | 仍在主应用 `lib/school/degree_courses.dart`，被 `vault/adapter/plan_pdf/app_state` 引用，下一轮随教务适配迁出 | `sources/swust-jwglxt/` |
| 数据源管理页、校历页、通识学分认定模型、绩点分析页（孤儿 UI） | 2026-12-22 已从主应用 `lib/ui/` 移除并归档，相关旧测试一并归档 | `sources/swust-legacy/` |
| 统一认证/手机号登录与 aTrust/校园网提示 | 仍在主应用 `lib/auth/unified_auth.dart` 与状态层，待迁出 | `swust-auth` |
| 新教务 jwglxt 登录与课表/成绩/考试/培养方案抓取 | 仍在主应用 `lib/fetch/jwglxt.dart` 等，待迁出 | `swust-jwglxt` |
| 旧教务 matrix 成绩与学籍 | 仍在主应用 `lib/fetch/matrix.dart` 等，待迁出 | `swust-matrix` |
| 实验教务 aexp 课表 | 仍在主应用 `lib/fetch/aexp.dart` 等，待迁出 | `swust-aexp` |
| 校本校历抓取、综合页入口与默认分支 | 部分入口仍在模型/保险库/状态/UI 中，待清理 | `swust-calendar` / `swust-campus-hub` |

## 统一原则

1. 全部西南科技大学专属插件（源码、文档、签名制品、索引）只保留在本仓库，不再散落到 `third_party/swust_plugins` 或主应用源码目录。
2. `catalog.json` 是应用商店唯一插件索引；所有可安装插件都从本仓库的 `plugins/` 发布。
3. 每迁出一个模块，都由主应用负责人复核：主应用 `lib/` 不再包含其学校专属实现与域名；旧保险库字段原样保留；对应测试迁到本仓库或改为通用核心回归。