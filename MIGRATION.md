# 校本插件迁移清单

统一仓库 `sources/` 是全部已撤出校本源码的集中位置；`plugins/` 与 `plugins-v2/` 只存放目录登记版本所需的源码与已签名可安装制品。以下状态按实际代码与验证记录更新，不把迁移中的源码写成可安装插件。

| 功能 | 当前状态 | 统一仓库位置 / 目标插件 |
|---|---|---|
| 校内常用系统入口说明 | 2026-12-28 已下架并删除旧制品；由 `cn.swust.campus-v2` 的综合页入口承担 | `plugins-v2/cn.swust.campus-v2/` |
| 教务 CAS 密码登录 + 指定学期课表抓取 | 2026-12-28 已下架并删除旧制品；三源同步与登录由 `cn.swust.campus-v2` 承担 | `plugins-v2/cn.swust.campus-v2/` |
| 创新实践班/特色培养名单与页面 | 已从默认应用撤出，源码已归集到统一仓库；尚未打包为 `.gnplugin` | `sources/swust-innovation/` |
| 成绩、考试、综合页、培养方案展示、学分页面、AI 工具设置等前期撤出物 | 已从 lib/test 物理撤出，源码统一归档；仍引用旧宿主接口，待解耦 | `sources/swust-legacy/` |
| 学校档案、常用入口、电话班车、通识学分要求 | 2026-12-22 已从主应用 `lib/school/` 全部迁出，`school.dart` 与 `swust_school.dart` 均在插件仓库，主应用无学校档案注册/引用 | `sources/swust-school/`（过渡归档） |
| 校历、放假、讲次分带、作息来源数据 | 2026-12-22 已从 `lib/core/campus_time.dart` 迁出 `swustCalendar/swustHolidays/swustBands/builtinTermOf/holidayOf`；主应用只保留通用 `Schedule.defaults` | `sources/swust-calendar/campus_time_swust.dart` |
| 培养方案/学位课数据模型与学分计算 | 2026-12-22 已从主应用 `lib/school/degree_courses.dart` 迁出；主应用保险库把旧 `pdfPlan` 当原始 JSON 保留兼容 | `sources/swust-jwglxt/degree_courses.dart` |
| 数据源管理页、校历页、通识学分认定模型、绩点分析页（孤儿 UI） | 2026-12-22 已从主应用 `lib/ui/` 移除并归档，相关旧测试一并归档 | `sources/swust-legacy/` |
| 统一认证/手机号登录与 aTrust/校园网提示 | 2026-12-22 已从主应用 `lib/auth/`、状态层与 `lib/net/rsa.dart` 迁出；主应用 AppState/调试页/UI 已移除登录与同步入口 | `sources/swust-auth/` |
| 新教务 jwglxt 登录与课表/成绩/考试/培养方案抓取 | 2026-12-22 已从主应用迁出 `jwglxt/plan_links/plan_pdf/degree_courses` 与对应旧测试 | `sources/swust-jwglxt/` |
| 旧教务 matrix 成绩与学籍 | 2026-12-22 已从主应用迁出 `matrix/generic_parser` 与对应旧测试 | `sources/swust-matrix/` |
| 实验教务 aexp 课表 | 2026-12-22 已从主应用迁出 `aexp` 与对应旧测试 | `sources/swust-aexp/` |
| 校本校历抓取、统一认证同步引擎与默认分支 | 2026-12-22 已迁出 `calendar_fetcher`、`sync_engine.dart`、`session.dart`、`captcha_dialog`、`sync_changes_sheet`；主应用状态层删除认证/同步/数据源代码，移除 `SourceKind` 学校枚举与默认 URL，旧 `SourceAccount.kind` 改为原始字符串保留，界面文案中性化 | `sources/swust-calendar/` / `sources/swust-sync/` / `sources/swust-auth/` / `sources/swust-legacy/` |

## 统一原则

1. 全部西南科技大学专属插件（源码、文档、签名制品、索引）只保留在本仓库，不再散落到 `third_party/swust_plugins` 或主应用源码目录。
2. `catalog.json` 是应用商店唯一插件索引；可安装插件从本仓库的 `plugins/`（schemaVersion 1）或 `plugins-v2/`（schemaVersion 2）发布，登记版本必须同时具备签名制品、签名、发布者公钥和 README。
3. 每迁出一个模块，都由主应用负责人复核：主应用 `lib/` 不再包含其学校专属实现与域名；旧保险库字段原样保留；对应测试迁到本仓库或改为通用核心回归。

## 已下架历史记录

> 以下 `cn.swust.campus-index` 与 `cn.swust.jwglxt-sync` 记录只用于说明迁移历史；两个插件已于
> 2026-12-28 下架并从仓库删除，不再随 catalog 分发。

## 0.2.0 清单子功能声明（2026-12-22）

- `cn.swust.campus-index@0.2.0` 更名为「西南科技大学校本助手」，保持插件 id 稳定；清单新增可选 `features` 子功能数组，供宿主插件管理页展示。
- 已声明子功能：校园入口索引；教务系统同步（待接入）；成绩与考试查询（待接入）；校历与放假（待接入）；综合页与校园服务（待接入）。当前可执行页面仍是离线校园入口说明，待接入项不计为可用能力。

## 声明式教务同步实验版（2026-12-23 更新）

- `cn.swust.jwglxt-sync@0.1.0` 已签名并上架为 `experimental`：纯声明式 flow v2，CAS 密码登录→JWGLXT 指定学期课表抓取→map_records 标准化课程/时段。
- 宿主运行器、凭据输入、预览确认写回已具备；本包仍只覆盖课表抓取实验链路。
- 明确限制：缺少图形验证码分支；成绩、考试、学籍、培养方案、校历、综合页、学分/创新班等未迁移；合成测试不代表真实账号验收通过。
- 历史原生代码与 `sources/swust-compat-restored/` 保留为参考，不再进入主仓库编译。
## 0.3.0 上架快照（2026-12-23）

- `cn.swust.campus-index@0.3.0`：更新能力披露，明确入口索引可用、教务课表同步实验版为独立插件、其余能力待接入。
- `cn.swust.jwglxt-sync@0.1.0`：首次签名上架，experimental 渠道，两个版本目录均提供 `plugin.gnplugin.zip` 离线签名包。
- 待接入能力继续保留在 `sources/` 与上表，不宣称校本功能已全部补齐。
