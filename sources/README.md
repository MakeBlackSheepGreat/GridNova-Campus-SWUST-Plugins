# 校本插件源码区

这里是 `GridNova-Campus-SWUST-Plugins` 的统一源码入口。所有西南科技大学专属插件的可审计源码、迁移中的宿主解耦代码和测试都集中在本目录，不再散落在主应用仓库的各处。

## 目录

- `swust-innovation/`：从默认应用撤出的创新实践班/特色培养独立 Flutter 包，可独立运行 `flutter test`（依赖自行解析）。
- `swust-school/`：学校档案、学校抽象层、常用入口、电话班车、通识学分要求。
- `swust-calendar/`：校历、节假日、讲次分带、作息来源数据与校历抓取器。
- `swust-auth/`：统一身份认证、CAS 手机号/RSA 登录、随机浏览器标识（UA）实现。
- `swust-jwglxt/`：正方新教务抓取/解析、培养方案 PDF 链接与解析、学位课/培养方案模型。
- `swust-aexp/`：实验教务课表抓取与解析。
- `swust-matrix/`：旧教务矩阵抓取与通用表格解析器。
- `swust-sync/`：校本统一认证会话驱动的多教务系统同步引擎与文档检查点实现源码。
- `swust-legacy/`：2026-12-22 从主应用 `lib/` 与 `test/` 撤出的页面、贡献壳、旧测试，以及 `sync_changes_sheet.dart`、`captcha_dialog.dart` 等依赖旧宿主的界面。

## 说明

- `plugins/<id>/<version>/` 与 `plugins-v2/<id>/<version>/` 存放已构建、签名并写入 `catalog.json` 的不可变声明式插件；当前上架版本是 `cn.swust.campus-v2@0.1.95`。旧 `cn.swust.campus-index` 与 `cn.swust.jwglxt-sync` 已下架删除。
- `sources/` 中的代码不会被主应用默认编译或执行。除 `swust-innovation` 外，其余模块仍引用旧主干的相对路径或类型，属于**待解耦迁移源码**，不是可安装 `.gnplugin`。后续需按新宿主 SDK 改写成独立包或声明式流程后再签名发布。
- 主应用已移除对上述模块的编译依赖；默认核心只保留通用数据模型/契约与旧保险库字段兼容（`pdfPlan` 以原始 JSON 保留）。
