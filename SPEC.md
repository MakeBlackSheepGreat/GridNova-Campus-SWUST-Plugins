# 标准化插件市场仓库规范（gridnova-plugin-catalog@2）

## 目录结构

- catalog.json：应用统一入口；必须声明 `standardVersion: "gridnova-plugin-catalog@2"`、`schemaVersion: 1`；每个插件必须给出唯一 id、名称、简介、**当前插件版本 version、发布渠道 channel、支持的基础软件版本 supportedAppVersions、插件协议版本范围 hostRange、标准化 tags**、functionType、category、功能列表、权限/隐私、安装包相对路径、字节数、SHA-256、签名/发布者路径与发布者 keyId。
- 每个插件 id 在 catalog 中只能登记一个当前有效版本；历史版本目录保留用于回滚，但不得同时出现在 plugins 列表中，避免商店出现同一插件的多个版本卡片。
- plugins/<id>/<version>/：不可变版本目录，包含 plugin.gnplugin、plugin.sig.json、publisher.json、README.md 与可选 source/。
- 发布新版本只新增版本目录，不改写旧版本或旧签名；应用更新通过更高 SemVer 完成。

## 必填展示字段

1. 名称与简介：面向用户的中文名称、短摘要与详细说明，不能以内部代号代替。
2. 功能类型 functionType：page / settings / dataSource / automation / integration / developer。
3. 所属分类 category：learning / academics / campus / appearance / tools / system / development。
4. 功能 features：可核对的能力列表。目录中的 `features` 是商店展示列表；插件清单 `manifest.json` 也可带可选 `features` 字符串数组（1..20 项、每项 1..80 字），供已安装后的插件管理页展示子功能。未接入的可执行能力必须显式标注「待接入」，不得写成已可用。
5. 安装包大小 sizeBytes 与 SHA-256：按实际发布制品计算。
6. 权限 permissions：逐项列出 capability 与精确 HTTPS origins；没有权限必须明确为空数组。
7. 隐私 privacy：是否采集账号、Cookie、学业数据、行为追踪、网络源、本地用户数据。
8. 兼容范围与许可证：hostRange、license、依赖。
9. 发布者：keyId、公钥、签名均可独立验证；私钥不得入库。

## 安装与验证

应用从 GitHub/AtomGit raw 获取 catalog.json，选定版本后下载制品、签名与发布者公钥，校验文件大小/摘要、发布者信任、Ed25519 签名、宿主兼容与权限，再由用户显式确认安装。镜像文件必须逐字节一致。

当前 0.1.0 制品已通过主项目 `tool/plugin_sdk.dart pack/validate` 签发并进入 P4/P5 市场核心兼容格式。主应用商店界面已接通真实下载、摘要/Ed25519 校验与用户确认安装（2026-12-22 实机从 GitHub 源验证），后续新增制品的双平台安装仍需逐个验证。
## 标签与版本标准化（必填）

### 1. tags

- 1..12 个不重复标签，每个匹配 `^[a-z0-9][a-z0-9._-]{0,31}$`，小写、不含 # 和空格。
- **所有面向本课表应用的插件必须包含特殊标签 `gridnova.campus.plugin`**，应用与校验脚本据此识别插件归属。
- 官方仓库自维护插件额外带 `gridnova.official`；第三方作者不要伪造该标签。`gridnova.*` 命名空间保留给应用/官方规范使用。
- 主题标签示例：`campus-index`、`campus`、`academics`、`schedule`、`calendar`、`sync`、`ai`、`appearance`、`tools`。
- 标签仅用于分类和检索，不代表权限或自动信任；是否可安装仍由签名、摘要、权限与宿主兼容决定。

### 2. 支持的基础软件版本 supportedAppVersions

- 必填字符串，SemVer 范围表达式，例如 `>=5.2.0-pre.1 <6.0.0`；描述插件支持哪些格新校园基础软件版本。
- 与 manifest 的 hostRange（插件协议/宿主契约范围，例如 `>=1.0.0 <2.0.0`）分开维护：前者面向应用发行版本，后者面向插件运行时协议版本，catalog 的 hostRange 必须与 manifest 完全一致。
- 主应用下载验签后会校验 catalog hostRange 与制品 manifest hostRange 一致；不一致以 `CATALOG_HOST_RANGE_MISMATCH` 拒绝安装。

### 3. 当前插件版本 version 与 channel

- `version` 必填 SemVer（支持 `x.y.z`、`x.y.z-pre`、构建元数据），必须与 manifest 及签名制品一致。
- `channel` 必填：`stable`（稳定当前版）、`beta`（测试版）、`experimental`（实验源码/试验能力）。catalog 只登记当前发布版本；发布新版本增加新目录并更新当前条目，旧目录保持不可变用于回滚。
- 推荐每个版本目录 README 同步写明插件版本、基础软件兼容范围、标签、权限和限制。

### 4. 应用端展示

- 插件商店卡片显示：插件版本、发布渠道、支持基础软件范围、插件协议范围、标签、签名制品与隐私/权限。
- 确认安装/更新弹窗同样展示支持基础软件版本、标签、发布者指纹、权限与 SHA-256。
- 旧 catalog 兼容策略：应用解析器对缺省标签/兼容字段保持向后兼容，但官方仓库校验脚本会拒绝未达标条目；新提交必须按本规范补齐。

### 5. 校验命令

```bash
python tools/validate_repo.py
```

校验包含：标准版本号、SemVer、渠道枚举、标签规范与必需特殊标签、hostRange/supportedAppVersions、manifest 与 catalog 身份/权限/features/hostRange 一致性、单 id 当前版本唯一性、制品大小与摘要、私钥禁入。
## 离线签名压缩包（2026-12-23）

- 每个上架版本目录同时提供 `plugin.gnplugin.zip`。zip 根目录（或单一顶层目录）包含四个条目：`plugin.gnplugin`、`plugin.sig.json`、`publisher.json`、`README.md`，不允许额外文件、重复条目、绝对路径或 `..` 点段。
- 应用插件商店「导入压缩包」在内存中读取 zip：输入上限 8 MiB、制品 6 MiB、README 256 KiB、签名/公钥各 16 KiB；不将 zip 条目路径直接写到磁盘。
- 解包后仍按 `.gnplugin` 规范重算制品摘要，并校验发布者 keyId、签名绑定摘要与 Ed25519 签名；之后走与在线商店相同的用户确认、首次信任发布者、安装/更新/回滚流程。离线安装的 `source` 记录为 `local://bundle/<文件名>`。
- 离线包仅改变分发容器，不降低签名与权限门禁；不带签名的裸 zip、裸 `.gnplugin` 或只有目录源码的压缩包不可安装。
