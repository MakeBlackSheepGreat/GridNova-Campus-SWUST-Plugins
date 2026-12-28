# 西南科技大学校本插件市场

本仓库是 GridNova Campus 全部西南科技大学校本插件的**唯一集中仓库**：保存插件源码、签名安装包、功能说明与隐私/权限声明。维护发布以 GitHub 为主仓库、自动同步到 AtomGit；用户端插件商店只读取 AtomGit 官方索引，目录中的制品镜像以 AtomGit 优先、GitHub 作为备用。

- GitHub：https://github.com/MakeBlackSheepGreat/GridNova-Campus-SWUST-Plugins
- AtomGit：https://atomgit.com/MakeBlackSheepGreat/GridNova-Campus-SWUST-Plugins
- 应用清单入口：[catalog.json](catalog.json)
- 统一源码区：[sources/](sources/README.md)
- 发布规范：[SPEC.md](SPEC.md)
- 迁移清单：[MIGRATION.md](MIGRATION.md)

## 可安装插件

| 名称 | 类型 / 所属 | 版本 / 渠道 | 安装包大小 | 权限 | 状态 |
|---|---|---|---:|---|---|
| 西南科技大学校本助手（原校园入口索引） | 页面 / 校园 | 0.3.0 / beta | 2,531 字节 | 无网络、无存储、无账号 | 已签名；离线入口索引，明确说明已上架与待接入能力 |
| 西南科技大学教务课表同步（实验） | 数据源 / 教务 | 0.1.0 / experimental | 6,707 字节 | 仅 `network.request` → cas.swust.edu.cn、jwxt.swust.edu.cn；运行期处理账号/Cookie/课表 | 已签名；仅 CAS 密码登录 + 指定学期课表抓取，未做真实账号验收 |
| 西南科技大学校本助手 v2 | 页面 / 校园 | 0.1.95 / beta | 793,355 字节 | `data.read`、`data.write`、`storage.plugin`、`network.request` → cas/jwxt/sjjx/matrix | 已签名；三源同步与全量按数据项独立写回，合成验证 26 项通过，未做真实账号与真机验收 |

> 每个已上架版本目录同时提供 `plugin.gnplugin.zip` 离线签名包，可在应用「插件商店 → 导入压缩包」导入；应用仍会校验摘要、发布者指纹与 Ed25519 签名。

**声明式 v2 校本助手**：`plugins-v2/cn.swust.campus-v2/` 下保留了 `0.1.11` 至 `0.1.95` 的
声明式版本目录，覆盖成绩与考试、学分/绩点、培养方案、校历与放假、综合页入口、创新实践班等能力。
其中 `0.1.95` 已签名并登记进 `catalog.json`（`channel: beta`，`hostRange >=1.31.0`），
带 `plugin.gnplugin`、`plugin.sig.json`、`publisher.json` 与离线 `plugin.gnplugin.zip`；
更早的版本目录仍只作源码审阅与离线验证，不进入商店。当前不宣称已完成真实账号、真实数据或真机验收。

> 版本链不是累计链：`0.1.75`、`0.1.76`、`0.1.77` 都从 `0.1.74` 派生，`0.1.78`–`0.1.80`
> 只接在 `0.1.77` 上。因此 `0.1.80` **不含** `0.1.75` 的考试面板切片与 `0.1.76` 的
> 学分/培养方案切片；需要完整功能时必须按 `tools/compose_v2_cumulative.py` 的合成口径重发新版本，
> 详见 [AUDIT_V2_CHAIN_2026-12-28.md](AUDIT_V2_CHAIN_2026-12-28.md)。

## 校验工具

| 命令 | 作用 | 边界 |
|---|---|---|
| `python tools/validate_repo.py` | 校验 `catalog.json` 与 `plugins/`、`plugins-v2/` 下已签名上架制品（摘要、大小、签名包四项字节、manifest 字段一致） | 不校验版本链结构 |
| `python tools/validate_v2_chain.py` | 校验 `plugins-v2` 版本链：目录结构、manifest 契约、生成脚本可复现、补丁幂等、验证器形态、分支回退、历史目录冻结 | 只读，不改任何制品 |
| `python tools/compose_v2_cumulative.py --base 0.1.74 --apply 0.1.75,0.1.76,0.1.77,0.1.78,0.1.79,0.1.80` | 在内存中按序叠加分支补丁，核对能否合成 cumulative 版本 | 默认不落盘，`--out` 才写文件 |

历史版本目录一经提交即冻结：不要为了对齐当前宿主协议去改写旧目录或旧生成脚本，那会改变
`digest` 并让已签包与声明失效。协议下限只在链头（当前最新版本）上作为安装门禁校验。
旧原生源码与历史兼容实现归档在 `sources/`，并未消失，也未伪装成已迁移能力。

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
| [sources/swust-compat-restored](sources/swust-compat-restored/) | 2026-12-22 临时恢复过的 `swustLegacy` 原生兼容源码与测试 | 历史与行为参考归档，不是可安装插件 |

旧原生实现与历史兼容实现已按 [MIGRATION.md](MIGRATION.md) 归档到 `sources/`；只有完成声明式重写、签名打包并进入 catalog 的能力才列为可安装插件，其余保持待接入。

## 安全说明

每个安装包由独立市场发布者密钥签名；仓库只保存公钥、签名和制品，不保存私钥。应用安装前必须校验 SHA-256、发布者公钥和 Ed25519 签名，展示功能、隐私、权限与大小，并由用户确认。

## 标准化目录元数据（catalog@2）

- 每个插件条目必须包含 `version`、`channel`、`hostRange`、`supportedAppVersions` 与 `tags`。
- 所有本应用插件必须带特殊标签 `gridnova.campus.plugin`；官方自维护插件带 `gridnova.official`。
- `supportedAppVersions` 声明支持的基础软件版本范围；`hostRange` 必须与 manifest 一致。
- 每个插件 id 在 catalog 中只能登记一个当前版本；详见 `SPEC.md` 与 `spec/schemas/plugin_catalog.schema.json`。
