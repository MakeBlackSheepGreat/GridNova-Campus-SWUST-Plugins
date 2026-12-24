# 西南科技大学校本助手 v2（0.1.32）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 签名与发布：由发布者使用受控离线私钥通过 `tool/plugin_sdk.dart pack` 生成 `plugin.gnplugin`、`plugin.sig.json`，并随 `publisher.json` 与 `README.md` 组成 `plugin.gnplugin.zip`；仓库不保存私钥。签名核验方式与命令见下文。
- 本版本只新增 `0.1.32/`，不修改 `0.1.31/` 及更早版本目录；`tools/build_v2_0_1_32.py` 只读取 `0.1.31` 并写入 `0.1.32`，不入库任何密钥、账号或抓取数据。

## 0.1.32 改动

### 1. 清理过期冗余入口

- 删除 v2 草稿阶段的空壳页面与路由：`oldJw`、`labJw`、`hall`、`bus` 及 `openOldJw/openLabJw/openHall/openBus`。
- 删除设置页重复的「新版教务」入口（`v2-jw-portal`）；设置页只保留「登录与同步」这一个设置贡献（`v2-auth-sync`）。
- 删除实验性的新版教务直接账号密码登录入口与旧 `loginAndTimetable` / `loginJwxtDirectAndTimetable` 流程；综合页不再出现重复的教务入口。

### 2. 综合页分组收口全部网页跳转（内置浏览器）

- 所有 http(s) 网页入口都收口到综合页「教务服务」「特色培养」分组，统一使用 `actionRow` 的 `target: "builtIn"`；宿主未补齐该字段时会明确校验失败，不会退回外部浏览器冒充内置浏览器。
- 「教务服务 / 新版教务（jw-base）」分层包含：
  - 教学管理信息服务平台（首页）：`https://jwxt.swust.edu.cn/jw-base/#/jw/homepage`
  - 教学评价：`https://jwxt.swust.edu.cn/jw-base/#/05/N401605`
  - 学生选课：`https://jwxt.swust.edu.cn/jw-base/#/03/N253512`
  - 学业情况 / 培养方案：`https://jwxt.swust.edu.cn/jw-base/#/04/N105515`
  - 「教务数据查询（原生）」路由到 `jwPortal` 页面
- 「常用教务与校园系统」保留并统一内置浏览器打开：新教务系统、老教务系统、实验教务系统、一站式服务大厅。
- 「官方统一认证（内置浏览器兜底）」仅保留一个官方 CAS 链接，用于短信登录遇到图形验证码或交互验证时由用户在内置浏览器手动完成；不读取、不保存、不把其中输入当作插件会话（不做会话提取）。
- 「特色培养」新增创新实践班招生简章内置浏览器入口，原创新班页头的 `link` 外链去除，避免重复入口。
- 综合页管理弹窗新增 `jw`（教务服务）分组，默认顺序为 `calendar,jw,innovation,shuttle,contacts,facilities`；旧版本已保存的 `hub_order` 缺少 `jw` 时由 `managedSections` 自动补齐。

### 3. 保留新版教务原生只读查询

- `jwPortal`（标题「教务数据查询」）从设置页移到综合页「教务服务 → 教务数据查询（原生）」进入，AppBar 返回综合页。
- 保留原生动作与数据绑定，不依赖网页 iframe：
  - `refreshJwPortal`：19 项新版教务服务清单。
  - `loadEvaluations`：教学评价未评/已保存/已提交计数与列表。
  - `loadSelectionStatus`：选课开放状态（`#iskxk`）。
  - `loadAcademicPlan`：培养方案必修/限选/其他三张课程表。
- `jwPortal` 页面内不再包含任何网页外链、直接登录实验或课表抓取预览。

### 4. 统一身份认证短信登录（0.1.32 最高优先级）

- 单次用户触发、同一流程 `smsLogin` 完成：输入手机号 → 发送动态码 → 输入验证码 → 提交登录 → 验证教务会话 → 才显示已认证。
- 具体契约（对齐归档源码 `sources/swust-auth/unified_auth.dart` 与 v5.1.1 `lib/auth/unified_auth.dart`）：
  1. 第一个 `prompt` 只询问绑定手机号（`kind: phone`）。
  2. 以移动端 UA 打开 CAS 登录页（`service=https://jwxt.swust.edu.cn/sso/zfiotlogin`），断言页面提供短信表单（含 `dynamicCode`），否则提示使用综合页内置浏览器官方入口。
  3. `GET /authserver/getMobileSmsLoginSetting`，断言 `bind == true`，未绑定不发码。
  4. 用户触发后仅发送一次 `POST /authserver/getDynamicCode`（form `mobile`），断言返回 `success == true`。
  5. 第二个 `prompt` 只询问短信动态码（`kind: otp`、`secret: true`）；输入学年/学期不在认证阶段询问。
  6. 重新打开 CAS 登录页获取新的 `execution`，以移动端 UA 提交 `/authserver/login`：`username`、`dynamicCode`、`execution`、`_eventId=submit`、`lm=dynamicLogin`、`geolocation=""`。
  7. 断言结果不包含登录表单/动态码字段、不包含图形验证码提示、最终 URL 已进入 `jwxt.swust.edu.cn`。
  8. 请求新版教务服务列表接口 `GET https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html`，断言不含 `login_slogin` 且包含 `gnmkmc`，以实际服务列表证明已认证；不依赖旧首页 `gnmkmc`/`gnmkdm` 文本。
  9. 仅在上述验证全部通过后写入 `authenticated=1` 并 emit `authenticated=1` 与成功文案；失败/取消/未绑定/未提供短信表单均不会写入已认证状态。
- 凭据边界：手机号与动态码仅存在于单次 flow 运行变量和宿主 prompt 输入中，不写入 `storage.plugin`、不 emit 到页面数据、不进入日志/文档/提交；插件存储只保存非敏感的 `authenticated` 标志。动态码输入 `secret: true`，宿主对话框按密文处理。
- 失败重试：错误验证码、发送失败、取消输入都会以宿主错误提示返回，未认证分支保持可再次点击「统一认证短信登录」；取消后可重试，单次触发不会重复调用发码接口。
- 认证页状态：`refreshAuth` 只读取 `authenticated` 标志；`authenticated=1` 时默认页只突出「轻量同步」「全量同步」两个有效操作，并保留「重新认证」处理应用重启后的内存会话失效。会话 Cookie 由宿主 `IoSessionNetworkTransport` 在应用进程内共享，跨应用重启持久化（D-32）尚未实现，页面明确提示重启后需重新认证。

### 5. 登录后轻量同步 / 全量同步（真实只读查询，仅预览）

- 两个流程真实不同，且都有 `authenticated=1`、新版服务列表会话校验、失败提示「登录状态已失效，请重新认证」：
  - `lightSync`（轻量同步，3 次请求）：
    1. `GET /xbsy/xbsy_cxJsxsMenuList.html` 校验会话；
    2. `POST /kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151` 查询所选学期课表；
    3. `POST /kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105` 查询所选学期考试。
  - `fullSync`（全量同步，5 次请求）：
    1. 同上校验会话；
    2. 所选学期课表；
    3. 所选学期考试；
    4. `POST /cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005` 查询全部成绩；
    5. `GET /xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default` 并用 `parse_table` 解析必修/限选/其他三张培养方案课程表。
- 认证阶段不再询问学年/学期；只有在点击同步时才在同步 prompt 中选择 `termYear`（学年起始年，4 位年份）与 `termXqm`（学期代码 3/12/16）。
- 诚实范围：页面与 `syncSummary` 明确写「仅预览」「尚未写回保险库」。当前宿主未提供多数据集写回（D-35/D-36），因此轻量/全量同步不声称写回、不伪造成功；两者输出键分别为 `syncCourses/syncSessions/syncExams`（轻量）与追加 `syncGrades/syncPlanRequired/syncPlanElective/syncPlanOther`（全量）。
- 全量同步当前覆盖「所选学期课表 + 考试、全部历史成绩、培养方案三张课程表」；历史学期课表枚举、学籍、培养方案 PDF 链接发现/解析仍待宿主通用能力补齐，不写成已实现。

## 测试与验证证据

- 静态回归：
  - `python third_party/swust_plugins_repo/tools/verify_v2_0_1_32.py`
  - 结果：`OK v2 0.1.32 static regression`
- 合成运行时回归（使用宿主真实 `ExternalPlugin`/`HostBroker`/`MemoryPluginStorage` 运行流程，含合成 CAS 短信、课表、考试、成绩、培养方案响应；无真实账号/网络/设备）：
  - `dart --packages=.dart_tool/package_config.json third_party/swust_plugins_repo/tools/verify_v2_0_1_32.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32`
  - 实测输出：
    - `OK smsLogin one-trigger flow (prompts=2, requests=6, verified=service-list)`
    - `OK SMS failure/cancel/retry contracts (no false authenticated state)`
    - `OK lightSync real current-term query (requests=3, preview)`
    - `OK fullSync broader query (requests=5, preview, distinct flow)`
    - `OK expired session rejects sync and asks re-auth`
- 插件 SDK 校验：
  - `dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32`
  - 实测输出：`VALID plugin=cn.swust.campus-v2 version=0.1.32 digest=5e0efbb2d18d7c82302ba46126cf285d01a4c3ba7b2bf278f488a0cf981bbd5a`
- 仓库旧目录校验：`python third_party/swust_plugins_repo/tools/validate_repo.py` → `OK catalog plugins=2 validated`（只检查既有 `plugins/` 签名上架条目，不修改旧版本）。

## 签名与核验方式（命令模板，不读取/输出密钥）

```powershell
# 1. 校验 0.1.32 源码目录（不接触密钥）
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32

# 2. 使用受控离线私钥签名打包（<...> 由持钥人替换；仓库不保存私钥；输出路径保持在 0.1.32 目录内）
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart pack `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32 `
  --key "<signing-key.json 路径>" `
  --out third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32/plugin.sig.json

# 3. 验签
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart verify `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.32/plugin.sig.json `
  --publisher "<既有 publisher.json 路径>"
```

- 本版本实测核验输出：`VERIFIED plugin=cn.swust.campus-v2 version=0.1.32 keyId=ed25519:c152c23e418c28d8 digest=5e0efbb2d18d7c82302ba46126cf285d01a4c3ba7b2bf278f488a0cf981bbd5a`；同时确认 `plugin.sig.json.artifactDigest` 与上述 digest 一致、`publisher.json` 的 keyId 与公钥指纹一致。
- 离线安装包按仓库规范将 `plugin.gnplugin`、`plugin.sig.json`、`publisher.json`、`README.md` 四项放在 `plugin.gnplugin.zip` 根目录；应用「设置 → 插件商店 → 导入压缩包」会重算制品摘要并校验 Ed25519 签名。

## 明确未完成/边界

- 未修改 `catalog.json`；本版本位于 `plugins-v2` 草稿目录，进入正式商店索引需另行完成上架登记与兼容范围核验。
- 轻量/全量同步尚未写回保险库；全量范围不含历史学期课表枚举、学籍、培养方案 PDF、校历抓取（宿主通用同步/写回/PDF 能力待补，D-32/D-35/D-36/D-37）。
- 本次验证全部基于合成夹具与本地校验命令，未使用真实账号、真实抓取或设备执行验收；真实校园网/aTrust 手工冒烟尚未覆盖。
- 若官方统一认证追加图形验证码/交互验证，声明式短信流程会明确失败并提示到综合页内置浏览器官方入口手动完成；插件不会读取或复用该网页输入。
