# 西南科技大学校本插件市场

本仓库是 GridNova Campus 全部西南科技大学校本插件的**唯一集中仓库**：保存插件源码、签名安装包、功能说明与隐私/权限声明。维护发布以 GitHub 为主仓库、自动同步到 AtomGit；用户端插件商店只读取 AtomGit 官方索引，目录中的制品镜像以 AtomGit 优先、GitHub 作为备用。

- GitHub：https://github.com/MakeBlackSheepGreat/GridNova-Campus-SWUST-Plugins
- AtomGit：https://atomgit.com/MakeBlackSheepGreat/GridNova-Campus-SWUST-Plugins
- 应用清单入口：[catalog.json](catalog.json)
- 统一源码区：[sources/](sources/README.md)
- 发布规范：[SPEC.md](SPEC.md)
- 迁移清单：[MIGRATION.md](MIGRATION.md)

## 可安装插件

| 名称 | 类型 / 所属 | 版本 | 安装包大小 | 权限 | 状态 |
|---|---|---|---:|---|---|
| 西南科技大学校本助手（原校园入口索引） | 页面 / 校园 | 0.2.0 | 2,043 字节 | 无网络、无存储、无账号 | 已签名；新增子功能声明，教务同步等待接入 |

## 迁移中的插件源码

| 源码 | 内容 | 当前状态 |
|---|---|---|
| [sources/swust-innovation](sources/swust-innovation/) | 创新实践班/特色培养独立 Flutter 包 | 已从默认应用撤出，尚未构建为 `.gnplugin` |
| [sources/swust-school](sources/swust-school/) | 西南科技大学学校档案、常用入口、电话班车、通识学分要求等 | 2026-12-22 已从主应用迁出，过渡归档待接入新 SDK |
| [sources/swust-calendar](sources/swust-calendar/) | SWUST 校历、节假日、讲次分带、作息数据与校历抓取器 | 2026-12-22 已从主应用核心迁出，待接入新 SDK |
| [sources/swust-auth](sources/swust-auth/) | 统一身份认证、RSA/UA、旧版 HTTP 会话实现 | 2026-12-22 已从主应用迁出，过渡归档 |
| [sources/swust-jwglxt](sources/swust-jwglxt/) | 新教务抓取、培养方案 PDF、学位课/学分模型 | 2026-12-22 已从主应用迁出，过渡归档 |
| [sources/swust-aexp](sources/swust-aexp/) | 实验教务抓取 | 2026-12-22 已从主应用迁出，过渡归档 |
| [sources/swust-matrix](sources/swust-matrix/) | 旧教务抓取与通用表格解析 | 2026-12-22 已从主应用迁出，过渡归档 |
| [sources/swust-sync](sources/swust-sync/) | 校本多教务系统同步引擎 | 2026-12-22 已从主应用迁出，过渡归档 |
| [sources/swust-legacy](sources/swust-legacy/) | 撤出的成绩、考试、综合页、培养方案、学分、AI 工具设置，以及数据源管理、校历、学分/绩点等孤儿页面 | 过渡归档，仍引用旧宿主内部接口，待解耦 |

主干中仍残留的校历作息、统一认证、教务抓取与校本默认分支正在按 [MIGRATION.md](MIGRATION.md) 逐模块迁入 `sources/`，不会伪造为已可安装插件。

## 安全说明

每个安装包由独立市场发布者密钥签名；仓库只保存公钥、签名和制品，不保存私钥。应用安装前必须校验 SHA-256、发布者公钥和 Ed25519 签名，展示功能、隐私、权限与大小，并由用户确认。

## 标准化目录元数据（catalog@2）

- 每个插件条目必须包含 `version`、`channel`、`hostRange`、`supportedAppVersions` 与 `tags`。
- 所有本应用插件必须带特殊标签 `gridnova.campus.plugin`；官方自维护插件带 `gridnova.official`。
- `supportedAppVersions` 声明支持的基础软件版本范围；`hostRange` 必须与 manifest 一致。
- 每个插件 id 在 catalog 中只能登记一个当前版本；详见 `SPEC.md` 与 `spec/schemas/plugin_catalog.schema.json`。
