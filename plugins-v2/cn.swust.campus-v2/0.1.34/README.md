# 校本助手 v2（0.1.34）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 本版本只新增 `0.1.34/`，不修改 `0.1.33` 及更早版本目录；`tools/build_v2_0_1_34.py` 只读取 `0.1.33`、只写入 `0.1.34`，不读取或写入密钥。
- 版本内容已冻结，当前未签名；签名与发布由发布者使用受控离线私钥完成，流程见文末「签名前检查与签名节点」。仓库不保存私钥，`0.1.34` 不生成伪签名产物。

## 0.1.34 改动

### 1. 修复 0.1.33 `fullSync` 的 `FLOW_VARIABLE_MISSING` 根因适配

- 根因已核实：`PluginPackage.fromDirectory` 使用 `canonicalJson` 递归按键排序，打乱 `map_records.fields` 的声明顺序。0.1.33 的 `mapExams/mapGrades` 中 `semesterId` 依赖先算出的 `yearStart/yearEnd/termIndex`，规范制品里 `semesterId` 排在这些字段之前，导致模板变量缺失。
- 通用运行时已改为 `map_records` 两阶段解析：先计算所有 `path` 字段，再迭代解析 `value` 行模板；依赖无法解析时以 `FLOW_VARIABLE_MISSING` 安全失败。插件流程不依赖辅助字段前缀或声明顺序。
- 已用真实 SDK `PluginPackage.fromDirectory` 生成 `0.1.33` 的规范制品并执行 `fullSync` 合成回归：规范 JSON 中 `semesterId` 确实位于 `yearStart` 之前，运行时仍能正确得到 `semesterId=2026-2027-1`、2 条成绩及考试记录。0.1.34 同样按规范制品加载和验收，未修改 0.1.33 目录。

### 2. 三源开关、独立同步动作与全局编排

- 数据源页三张源卡均按真实状态显示并可切换：
  - 新教务系统 `jwglxt`：默认启用，存储键 `source_jwglxt_enabled`，动作 `toggleJwglxt`。
  - 实验教务系统 `aexp`：默认启用，存储键 `source_aexp_enabled`，动作 `toggleAexp`。
  - 老教务系统 `matrix`：默认关闭，存储键 `source_matrix_enabled`，动作 `toggleMatrix`。
- `refreshSources` 读取三项开关，输出 `jwglxtEnabled/aexpEnabled/matrixEnabled`、`sourceCountText`、三卡边框/图标 tone 与状态标签；整体计数与各卡状态以宿主注入的状态/写回结果为准。
- 页面动作新增独立可验收流程：`syncJwglxtLight`、`syncJwglxtFull`、`syncAexpLight`、`syncAexpFull`、`syncMatrixFull`；原 `lightSync/fullSync` 动作键保留为全局入口，并通过 `pages.auth.sourceSync` 编排为按启用顺序串行执行：
  - `lightSync`：`jwglxtEnabled` 的 `syncJwglxtLight` → `aexpEnabled` 的 `syncAexpLight`。
  - `fullSync`：`jwglxtEnabled` 的 `syncJwglxtFull` → `aexpEnabled` 的 `syncAexpFull` → `matrixEnabled` 的 `syncMatrixFull`。
  - 每个源走各自 flow、写回确认与 sourceId；单源失败/取消后继续后续源；全部禁用由宿主提示「没有启用的数据源」；`syncBusy` 覆盖整组执行并在结束时复位。
- 登录成功仍输出 `afterLoginFullAction="fullSync"`、`afterLoginWeeklyAction="lightSync"`，宿主按 `recommendedFull` 触发同一 `sourceSync` 编排入口。
- 来源隔离：`syncJwglxt*` 不输出 `sourceId`，沿用 `${pluginId}`；`syncAexp*` 输出短键 `sourceId:"aexp"`，`syncMatrixFull` 输出 `sourceId:"matrix"`，宿主事务按 `pluginId:sourceId` 隔离写回。

### 3. 新教务（jwglxt）同步稳健性

- `syncJwglxtLight`（3 次请求）查询当前学期课表与考试；`syncJwglxtFull`（5 次请求）再加全部历史成绩与培养方案三表预览。两者保留 `semesters/courses/sessions/exams/grades` 标准键、`syncCourses/...` 预览别名与 `writeback:true`。
- `map_records` 启用 `itemsMissingAsEmpty` 与 `skipNonMapItems`，并使用两阶段顺序无关映射；空响应、缺少 `kbList/items`、非对象行、缺 `xnm/xqm`、缺 `kssj`、`cj="优秀"/"--"`、`jd=null`、`xf=""` 等行不会崩溃，无效行经 `filter_list` 过滤后写回。
- 课程要求非空 `id` 与 `name`，时段要求非空 `courseId/courseName` 且 `weekday/startSlot/endSlot/weeks` 合法，避免生成空课程、孤立时段或越界时段；无任何可写回数据时以「未获取到可写回的新教务数据…」失败，不伪造成功。
- 服务列表探针与登录校验拆分：
  - 同步探针以最终 URL 落到 `jwxt.swust.edu.cn` 且响应不含 `login_slogin` 判定认证仍有效；服务列表缺少 `gnmkmc` 只在登录 flow 的登录证明中按响应格式异常处理，不再把格式差异误报为「登录状态已失效」。
  - `loginWithSms` 仍通过 CAS 短信表单、最终 URL、`login_slogin` 与 `gnmkmc` 证明后调用 `session_activate`；逻辑响应缺少 `gnmkmc` 时提示「教务服务列表响应格式异常，无法确认登录状态，请稍后重试」，与认证失效文案分离。

### 4. 实验教务（AEXP）真实有界查询

- 实现按 `activeSemesterId` 查询当前学期的实验课表：CAS service 换票 → `/aexp/stuIndex.jsp` → `/aexp/stuLeft.jsp` 预热 → `http_pages` 分页抓取 `/teachn/teachnAction/index.action`。
- 分页遵守实测约定：第 1 页不带 `page.pageNum`，第 2 页起使用 `page.pageNum={{page}}`（`pageStart=2`），每页都带 `currYearterm={{activeSemesterId}}`；读取「共 N 页」并在末页停止，最多 12 页；单 flow 最多 3 次预热 + 12 页 = 15 次请求，不超过 16 次预算。
- 使用 `parse_tables` 解析 `table.tablelist`，支持 `thead` 汇总行 + `tbody` 表头、嵌套标签与空白归一；提取课程名称、项目名称、上课时间、上课地点、指导老师，并从 `3周星期三7-8节` 类型文本解析 `week/weekday/startSlot/endSlot`，过滤无效时间与空课程，输出课程、时段、学期元数据与 `sourceId:"aexp"`。
- 空表/「暂无数据」按空结果处理并最终失败；`登录超时` 与 `越权访问` 在分页阶段提前停止并给出可读错误；关闭 AEXP 开关时返回「实验教务系统未启用」且不发请求。
- 边界：`syncAexpFull` 当前与轻量一样只查询 `activeSemesterId` 指向的当前学期，单 flow 预算上限为 16；历史学期枚举尚未覆盖，摘要中明确写出「历史学期未覆盖」，未伪造历史学期数据。

### 5. 老教务（matrix）门户发现与多表解析

- `matrix` 默认关闭；开关关闭时 `syncMatrixFull` 返回「老教务系统未启用」且不发请求。
- 流程：CAS service 进入学生门户 → 校验最终落点与登录页标记 → `extract_links` 从门户 HTML 发现相关入口（关键词含 课表/课程表/成绩/考试/安排/查询/学生课表/学期；排除 `logout`/`javascript:`；仅同源 HTTPS；最多 8 条，按 URL 与 label 去重并解析相对地址）→ `fetch_urls` 有界抓取（单页非 2xx/传输失败返回 `ok:false` 并继续其他页，权限/预算失败整体失败）→ `parse_tables` 扫描门户与已抓取页面。
- 成绩表要求 `课程名称` + `成绩`，其余课程代码/学分/绩点/课程性质/考核方式为可选列；考试表要求 `课程名称` + `考试时间`，地点/座位号为可选列。`all:true` 聚合多表，跳过无关表与占位行；缺失可选列不崩溃；仅实现 matrix 的 grades/exams 能力，不抓取课表。
- 输出 `semesters/grades/exams` 与预览别名，设置 `writeback:true`、`sourceId:"matrix"`；空入口或空表时以「未从老教务系统中识别出可解析的数据表…」失败，不伪造成功。

### 6. 凭据与日志边界

- 登录手机号与动态码只存在于本次 flow 的输入与请求表单，不写入插件/宿主存储，不 emit 原始手机号/动态码，不进入 `HostBroker.trace`。
- 会话继续只保存在宿主进程内存中的脱敏手机号与时间；退出调用 `session_logout`；重启后回到 signedOut。
- 新增 `http_pages/extract_links/fetch_urls` 的 trace 只记录步数、页数、链接数、请求数等计数，不记录 URL 或 HTML body；网络源权限限定为 `cas.swust.edu.cn`、`jwxt.swust.edu.cn`、`sjjx.dean.swust.edu.cn`、`matrix.dean.swust.edu.cn`。

## 验证证据

### 静态回归

```powershell
python third_party/swust_plugins_repo/tools/verify_v2_0_1_34.py
```

实测：`OK v2 0.1.34 static regression`。覆盖三轮源卡/动作/`sourceSync` 契约、网络源与 `data.write` 权限、五条同步流程预算（均 ≤16）、canonical 排序相关字段、AEXP/matrix 参数与过滤规则、探针文案拆分及 0.1.33 目录未改动。

### 合成运行时回归（真实 `ExternalPlugin` / `HostBroker` / `PluginPackage`）

```powershell
dart --packages=.dart_tool/package_config.json `
  third_party/swust_plugins_repo/tools/verify_v2_0_1_34.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34
```

实测输出：

- `OK canonical 0.1.34 package and sourceSync groups`
- `OK canonical 0.1.33 fullSync root-cause regression (order-independent)`
- `OK refreshSources and three source switches`
- `OK syncJwglxtFull (5 requests, non-standard rows, canonical order)`
- `OK lightSync and guards (format marker, empty lists, expiry, disabled)`
- `OK loginWithSms (session proof, format anomaly split, credential boundary)`
- `OK syncAexpLight/Full (pagination, tablelist, cross-semester, budget)`
- `OK AEXP guards (empty, timeout, forbidden, disabled)`
- `OK syncMatrixFull (link discovery, partial failure, tables, guards)`

所有请求均由合成传输层响应，覆盖非标准 jwglxt 行、AEXP 表格分页/12 页预算/跨学期/空页/超时/越权、matrix 相对链接/排除规则/单页 500 继续/可选列/空数据、三源开关与来源隔离、登录格式异常与认证失效拆分。未访问真实网络、真实账号、设备、抓取资料或 `output/`。

### 插件 SDK 校验

```powershell
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34
```

实测：`VALID plugin=cn.swust.campus-v2 version=0.1.34 digest=d343ea7e54a99b78b1a0ea0314b1a2bf0cf845e41b8a2f742418c4e0fc9bda42`。该 digest 为签名前 `manifest/flows/views` 规范制品摘要；本 README 不参与插件包体摘要。`0.1.34` 当前无 `plugin.gnplugin/plugin.sig.json`。

## 真实验证状态与边界

- 真实环境用户已手动登录；0.1.33 全量曾报 `FLOW_VARIABLE_MISSING`，轻量曾报会话失效。0.1.34 已针对规范制品顺序与服务列表探针误报完成合成修复，并完成签名前静态/合成验证，但**尚未完成真实登录后的 0.1.34 教务同步实测**，不能将合成通过表述为真实环境已验证。
- 未执行真实发码/短信验证码、图形验证码、校园网/aTrust 或设备验收；图形验证码分支仍明确失败提示，未实现图片验证码流程。
- 会话只保存在当前应用进程内存，未实现跨重启 Cookie 持久化（D-32）；未实现后台同步/进度（D-35）。
- AEXP 全量暂未覆盖历史学期；matrix 仅覆盖成绩/考试表，不抓取课表；培养方案三表仍为预览，未输出 `planCourses/planRequirements/profile` 写回（D-36 学籍/计划写回留待 0.1.35）；未实现培养方案 PDF（D-37）。
- `0.1.34` 目录不包含私钥、签名产物、真实账号、抓取资料、个人课表/成绩或构建产物；`0.1.33` 及更早版本保持原样。

## 签名前检查与签名节点

签名前确认项：

1. 版本已冻结，`manifest.json` 仍包含 `data.read`、`storage.plugin`、`network.request`、`data.write`；网络源为 CAS、jwxt、sjjx、matrix 四项。
2. 运行上述静态回归、Dart 合成回归与 `tool/plugin_sdk.dart validate`，digest 以最新 `validate` 输出为准。
3. 保持 `0.1.33` 及更早目录不可变；确认 `0.1.34` 无密钥/真实数据/抓取资料。
4. **签名节点**：当前已完成 0.1.34 版本冻结与未签名验证，下一步由发布者在受控离线环境执行 `pack`（不把私钥带入仓库或对话），随后在离线包上执行 `verify` 并核对 digest、keyId 与 zip 四项字节。

发布者签名与核验命令模板（`<...>` 由持钥人替换）：

```powershell
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34

dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart pack `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34 `
  --key "<signing-key.json 路径>" `
  --out third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34/plugin.sig.json

dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart verify `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.34/plugin.sig.json `
  --publisher "<既有 publisher.json 路径>"
```

签名后应将 `plugin.gnplugin`、`plugin.sig.json`、`publisher.json`、`README.md` 四项打包为 `plugin.gnplugin.zip`，核对离线包四项与磁盘文件字节一致，再进入商店导入/设备验收。真实登录后的同步验证仍应在 0.1.34 签名后按受控流程执行，并在验收记录中注明实际覆盖范围与未覆盖项。
