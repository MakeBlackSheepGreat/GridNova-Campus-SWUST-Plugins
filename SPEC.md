# 校本插件市场规范

## 目录结构

- catalog.json：应用统一入口；schemaVersion=1，每个插件必须给出唯一 id、名称、简介、版本、functionType、category、功能列表、权限/隐私、安装包相对路径、字节数、SHA-256、签名/发布者路径与发布者 keyId。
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