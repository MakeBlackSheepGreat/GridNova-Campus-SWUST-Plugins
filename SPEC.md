# 标准化插件市场仓库规范（gridnova-plugin-catalog@2）

## 目录结构

- catalog.json：应用统一入口；必须声明 `standardVersion: "gridnova-plugin-catalog@2"`、`schemaVersion: 1`；每个插件必须给出唯一 id、名称、简介、**当前插件版本 version、发布渠道 channel、支持的基础软件版本 supportedAppVersions、插件协议版本范围 hostRange、标准化 tags**、functionType、category、功能列表、权限/隐私、安装包相对路径、字节数、SHA-256、签名/发布者路径与发布者 keyId。
- 每个插件 id 在 catalog 中只能登记一个当前有效版本；历史版本目录保留用于回滚，但不得同时出现在 plugins 列表中，避免商店出现同一插件的多个版本卡片。
- plugins/<id>/<version>/：不可变版本目录（schemaVersion 1），包含 plugin.gnplugin、plugin.sig.json、publisher.json、README.md 与可选 source/。
- plugins-v2/<id>/<version>/：不可变声明式版本目录（schemaVersion 2），至少包含 manifest.json、flows.json、views.json；被 catalog 登记的版本还必须带 plugin.gnplugin、plugin.sig.json、publisher.json、README.md 与 plugin.gnplugin.zip。
- 发布新版本只新增版本目录，不改写旧版本或旧签名；应用更新通过更高 SemVer 完成。

## 发现仓库标准

- 应用接受 GitHub 或 AtomGit 仓库链接，例如 `https://github.com/owner/repo`、`https://github.com/owner/repo/tree/main/subdir`、`https://atomgit.com/owner/repo` 与 `https://atomgit.com/owner/repo/tree/main`。
- 仓库链接由应用归一化为根目录（或 tree 子目录）下的 `catalog.json`：GitHub 使用 `raw.githubusercontent.com/<owner>/<repo>/<ref|HEAD>/<subdir>/catalog.json`；AtomGit 使用 `https://api.atomgit.com/api/v5/repos/<owner>/<repo>/raw/<subdir>/catalog.json`（有 ref 时追加 `?ref=`）。
- 应用展示的发现仓库名称读取 `catalog.json` 根部的 `name`，不需要用户在客户端手写；缺少有效 `name` 时才回退到 `owner/repo`。
- 兼容旧版直接填写的 raw catalog 地址；仓库链接与等价 raw 地址会按归一化结果去重。
- 仓库根目录必须有 `catalog.json`，且每个可安装版本必须通过 `tools/validate_repo.py`；应用仍会验签、校验摘要并让用户确认发布者与权限。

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

应用从 GitHub/AtomGit 仓库链接归一化后的 raw catalog.json 获取索引，选定版本后下载制品、签名与发布者公钥，校验文件大小/摘要、发布者信任、Ed25519 签名、宿主兼容与权限，再由用户显式确认安装。镜像文件必须逐字节一致。

当前上架的 `cn.swust.campus-v2@0.1.95` 已通过主项目 `tool/plugin_sdk.dart pack/validate` 签发并进入 catalog@2；主应用商店界面已接通仓库链接发现、真实下载、摘要/Ed25519 校验与用户确认安装。后续新增制品的双平台安装仍需逐个验证。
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

`validate_repo.py` 覆盖 `catalog.json` 与 `plugins/`、`plugins-v2/` 下已签名上架制品（摘要、大小、
离线包四项字节与 manifest 字段一致）；版本链结构与历史目录冻结用独立命令：

```bash
python tools/validate_v2_chain.py
python tools/validate_v2_chain.py --from 0.1.69 --to 0.1.80
```

校验包含：目录与入口文件齐备、manifest 与 `spec/schemas/plugin_manifest.schema.json`
（即宿主 `plugin_manifest.dart` 契约）一致、flow op 与视图节点类型在宿主支持集合内、
生成脚本由上一版基线幂等复现（`--check`）、补丁脚本二次应用守卫、验证器存在且入口形态正确、
分支派生造成的切片回退、已提交历史目录是否被改动。

## plugins-v2 版本链（可签名上架）

`plugins-v2/<id>/<version>/` 保存 `manifest.json`、`flows.json`、`views.json` 声明式源码。
历史版本可以只有源码；进入 `catalog.json` 的版本必须补齐 `.gnplugin`/签名/公钥/README 与离线 zip。

1. **历史目录冻结**：`<version>/` 一经提交不再改动。manifest 中的 `version`、`hostRange`、
   `features`、`description` 都是该版本生成时的声明；改写历史目录会改变 `digest`，使已签包的
   摘要、签名与应用内已安装记录对不上。需要修正只能在更新的版本里重发。
2. **生成链可复现**：每个版本必须有 `tools/build_v2_<version>.py`，读取上一版目录、
   只写入目标版本目录，并在不写盘的前提下用 `--check` 复验。补丁逻辑放
   `tools/patch_v2_<version>_{views,flows}.py`，且须在二次应用时报错而不是重复追加。
3. **协议下限随版本走**：旧生成脚本里的 `HOST_RANGE`（如 `>=1.16.0 <2.0.0`）保持原样，
   不要为了对齐当前宿主协议就地改新。当前宿主协议只在**链头**版本上作为安装门禁：
   链头 `hostRange` 必须包含宿主 `kHostProtocolVersion`，否则该链头不可安装。
4. **分支必须显式收口**：若某版本从更早的基线派生（如 `0.1.75`/`0.1.76`/`0.1.77` 都源自
   `0.1.74`），它的切片不会自动进入其后的版本。发布前跑 `validate_v2_chain.py` 看
   `REGRESSION` 行，并用 `compose_v2_cumulative.py` 核对各分支切片能否在同一基线上顺序叠加。
   对目录尚未落盘的在建切片，用 `--patch-only <version>` 只验补丁兼容性，不做产物覆盖率核对。
5. **验证器两种形态**：`verify_v2_<version>_*.dart` 要么是 `flutter test` 文件（`void main()` +
   `test()`，头部写 `flutter test <path>`），要么是脚本式（`main(List<String> args)`，
   头部写 `dart run <path> <plugin-dir>`，且不得引用 `flutter_test`）。混用会导致
   「文件存在但跑不起来」。
6. **协议断言用包含关系**：验证器不应断言 `kHostProtocolVersion` 等于某个历史值；
   应断言宿主版本落在该版本声明的 `hostRange` 内，这样协议向前升级不会让历史验证器失效。
7. **学校档案贡献**：schemaVersion 2 的 `contributes[]` 可声明
   `{"slot":"school.profile","profile":{...}}`；该贡献不包含 `flow`/`view`，
   档案字段全部来自插件，宿主不提供校本默认值。同一清单只能声明一份；使用它的
   插件把 `hostRange` 下限写为 `>=1.20.0`。字段与生命周期见主仓
   `docs/PLUGIN_SDK.md` 的「school.profile 通用学校档案贡献」。
8. **紧凑选择器宽度 `select.maxWidth`**：协议 `1.21.0` 起 `select` 节点可声明可选数值
   `maxWidth`（64..320 dp），用于覆盖紧凑胶囊的默认最大宽度（带图标 188、不带图标 118），
   防止完整学期名称被截断成省略号。声明该字段的插件必须把 `hostRange` 写为
   `>=1.21.0 <2.0.0`，避免在不支持该字段的旧宿主上触发 `VIEW_INVALID`（含未知字段）。
   与 1.21.0 同批的表格识别算子也属于同一协议发布，宿主侧须原子合入后再放行链头。
9. **月历日格标签 `calendar.markLabels`**：协议 `1.22.0` 起 `calendar` 节点可声明可选布尔
   `markLabels`（缺省 `false`），`marks` 项可带通用文本 `label`（如节假日声明 `label: "休"`）。
   开启后宿主为带非空 `label` 的日格输出 26×26 tone 13% 圆底与下方 8px 标签，所有日格底部
   固定 10px 槽位（普通 tone mark 无标签时仍画 5px 圆点、完全无 mark 留空占位）以保持行高一致。
   依赖该字段的插件必须把 `hostRange` 写为 `>=1.22.0 <2.0.0`；标签文案完全由插件声明，宿主不内置节假日。
## 离线签名压缩包（2026-12-23）

- 每个上架版本目录同时提供 `plugin.gnplugin.zip`。zip 根目录（或单一顶层目录）包含四个条目：`plugin.gnplugin`、`plugin.sig.json`、`publisher.json`、`README.md`，不允许额外文件、重复条目、绝对路径或 `..` 点段。
- 应用插件商店「导入压缩包」在内存中读取 zip：输入上限 8 MiB、制品 6 MiB、README 256 KiB、签名/公钥各 16 KiB；不将 zip 条目路径直接写到磁盘。
- 解包后仍按 `.gnplugin` 规范重算制品摘要，并校验发布者 keyId、签名绑定摘要与 Ed25519 签名；之后走与在线商店相同的用户确认、首次信任发布者、安装/更新/回滚流程。离线安装的 `source` 记录为 `local://bundle/<文件名>`。
- 离线包仅改变分发容器，不降低签名与权限门禁；不带签名的裸 zip、裸 `.gnplugin` 或只有目录源码的压缩包不可安装。
