# 校园插件仓库标准规范

任何个人或 Agent 都可以按本规范制作 GridNova 声明式插件并上传到自己的 Git 仓库；应用侧只需添加该仓库的 catalog.json HTTPS 地址即可发现、校验和安装。

## 仓库最小结构

```text
catalog.json
plugins/<pluginId>/<version>/
  manifest.json
  flows.json
  views.json
  plugin.gnplugin        # 由 tool/plugin_sdk.dart pack 生成
  plugin.sig.json        # Ed25519 分离签名
  publisher.json         # 发布者公钥（私钥不得入库）
  README.md
spec/schemas/            # 可选：建议随仓库提供 JSON Schema
sources/                 # 可选：插件源码；不被宿主默认执行
```

## 目录 catalog.json

`schemaVersion: 1`，顶层含 `id/name/updatedAt/repositories/plugins`。每个 `plugins[]` 条目必须声明：`id, name, summary, description, version, license, functionType, category, status, sizeBytes, sha256, paths{readme,artifact,signature,publisher}, publisherKeyId, features, permissions, privacy, contributes`。
- `sizeBytes` 必须等于 `.gnplugin` 文件实际字节数；`sha256` 必须等于该文件实际 SHA-256（小写十六进制）。
- `repositories[]` 列出制品镜像：`provider,url,rawBase,refQuery`；用户端 App 会按顺序尝试下载。当前正式统一仓库把 AtomGit 放第一镜像，GitHub 用于源码主仓库与备用镜像。
- `features` 是面向用户的子功能名称；尚未真正接入的能力必须明确后缀「待接入」。

## 清单 manifest.json v1

遵循 `spec/schemas/plugin_manifest.schema.json`：`schemaVersion=1`、至少三段的稳定小写 `id`、`name/description/functionType/category/version/hostRange/license/permissions/dependencies/entry/contributes`，可选 `features`（1..20 项、每项 1..80 字，用于插件管理页展示子功能）。
- 流程与视图只能使用宿主白名单的声明式 JSON；外部插件包不得携带 Dart/ArkTS/JS/Python、原生库、可执行脚本或文件路径访问。
- `permissions` 逐项给出 capability 与精确 HTTPS origins；无权限写空数组；不得申请超出功能的权限。
- 保持学校无关：多学校适配使用独立插件 id 与精确站点源，不把任何具体学校硬编码进宿主。

## 模板与 Agent 创作

- `spec/templates/school_plugin.template.json` 是跨学校模板，使用 `[SCHOOL_NAME]`、`[SCHOOL_HOST]`、`[AREA_NAME]` 占位符。
- 主应用内置 `assets/agent/skills/plugin_author.json` 与 `plugin_install.json`，Agent 只能输出 `{manifest, flows, views}` 结构化提案，经宿主 `PluginPackage` 校验、本地发布者签名后才可安装；模型输出不直接接触工程目录或私钥。

## 发布与校验步骤

1. 在 `plugins/<id>/<version>/` 准备 manifest/flows/views/README。
2. 用主仓库 `dart run tool/plugin_sdk.dart validate plugins/<id>/<version>` 校验。
3. 用离线发布私钥执行 `dart run tool/plugin_sdk.dart pack plugins/<id>/<version> --key <signing-key.json> --out .../plugin.gnplugin --signature .../plugin.sig.json`；直接运行 `verify` 复核。
4. 计算制品字节数与 SHA-256，更新 `catalog.json` 与 README 的版本表；旧版本目录保持不可变以便回滚。
5. 运行 `python tools/validate_repo.py` 检查规范完整性，然后提交并同步到 GitHub（主仓）与 AtomGit 镜像。

## 安全与版本

- 私钥只保存在受控离线位置，不得提交到仓库；`tools/validate_repo.py` 会扫描 `signing-key/private/seed` 等敏感标记。
- 新版本使用更高 SemVer；更新只允许升级，回滚只切回已验签的旧版本。
- 插件权限升级需要重新确认；停用/卸载遵循宿主规则，默认卸载保留插件数据。

## flow v2（认证抓取，进行中）

宿主从 `schemaVersion: 2` 开始提供认证抓取所需的通用能力，插件只写声明式 JSON。当前已实现：
- `request` 支持 `headers`、`form`、`json` 模板变量 `{{var}}`、`responseType: json/html/text`、`saveStatusAs`、`saveHeadersAs`、`saveUrlAs`；
- 宿主 `IoSessionNetworkTransport` 管理 Cookie 会话（按插件隔离、不暴露给插件）、跟随重定向（有上限、跨源清理敏感头）；
- 启用 `network.request` 权限与精确 HTTPS origins 后，所有请求仍经宿主代理校验。

尚未实现：验证码挑战、RSA/AES 密码预处理、HTML/JSON 变量提取、业务断言、数据映射/写回与正式运行入口。只有宿主实际实现并通过测试的能力才可写入已可用功能说明；西南科技大学教务纯 JSON 插件重写仍在进行，当前商店 0.2.0 的在线同步仍标注待接入。详细规范以主仓库 `docs/PLUGIN_RUNTIME_V2.md` 为准。

flow v2 第2切片新增：`extract`（HTML/JSON/正则）、`assert`、`emit`、`crypto`（RSA PKCS1v1.5 / AES-128-CBC PKCS7）、`captcha`（图片 base64→宿主回调），`request.responseType` 增加 `base64`。数据映射写回和纯 JSON SWUST 教务插件仍待后续；正式版功能声明不得提前标为可用。

flow v2 第3切片新增：`map_records` 声明式数组字段映射（path/type/regex/group/default）；宿主 `DeclarativeImportMapper` 接受中性标准化 outputs（semesters/courses/sessions/grades/exams）并经 `AppState.applyDeclarativeImport` 预览/写回/回滚。学校特定字段名解析必须在插件 flow 内完成，不得把学校规则写入主干。正式运行 UI 与 SWUST 纯 JSON 流程仍待后续。
