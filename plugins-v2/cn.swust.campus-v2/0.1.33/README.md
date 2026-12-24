# 西南科技大学校本助手 v2（0.1.33）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 本版本只新增 `0.1.33/`，不修改 `0.1.32` 及更早版本目录；`tools/build_v2_0_1_33.py` 只读取 `0.1.32`、只写入 `0.1.33`，不读取或写入密钥。
- 签名与发布：由发布者使用受控离线私钥通过 `tool/plugin_sdk.dart pack` 生成 `plugin.gnplugin`、`plugin.sig.json`，并将 `plugin.gnplugin`、`plugin.sig.json`、`publisher.json`、`README.md` 四项放入 `plugin.gnplugin.zip`；仓库不保存私钥。

## 0.1.33 改动

### 1. 数据源页按 v5.1.1 `lib/ui/sources_page.dart` 重制

- 页面标题改为「数据源」，仍由唯一设置贡献 `v2-auth-sync`（标签「登录与同步」）进入；页面内容按旧版数据源页组织：
  - 顶部「需要校园网环境」提示卡（`wifiTethering` 图标与旧版原文）。
  - 三态账号卡：未登录（`personOff` 灰卡）、已登录（`verifiedUser` 主题渐变卡 + 脱敏手机号 + 认证相对时间 + 「已登录」）、需重新验证（`warningAmber` + 「需重新验证」）。
  - 未登录显示「手机号登录」；已登录/需重新验证显示「重新验证」与「退出」确认对话框；退出对话框标题、正文、按钮文案与旧版一致（「退出统一身份认证？」/「已同步的课表与成绩不受影响」/「取消」「退出」），成功后提示「已退出登录」。
  - 上次同步文本：宿主直接注入「暂无成功同步记录」或「上次同步成功 yyyy-MM-dd HH:mm」。
  - 数据源头「数据源」+「N / 3 已启用」；新教务、实验教务两张主卡，旧系统分组含「旧系统」+「不建议使用」徽标 + 旧版说明原文，以及老教务卡。
  - 「轻量同步」主按钮（refresh 图标/同步中 loading，flex 3）+「全量」次按钮（cloudDownload 图标，flex 2），忙碌时均禁用；推荐全量时显示「首次登录自动全量同步。若未取到数据，可点「全量」重试。」，否则显示「轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。」。
  - 有同步结果时显示「最近一次同步变更」行（compareArrows 图标 + 宿主 `syncResultSummary` + chevronRight），整行打开底部 sheet 查看摘要与变更文本。
  - 「关于登录」说明卡：保留旧版标题与统一身份说明；因宿主本切片会话仅保存在应用进程内存（不落盘 Cookie），第二段如实改为「会话由应用在当前运行期间隔离保存在内存中……或应用重启后，重新验证一次手机号即可」，不宣称加密持久化。
- 数据源开关真实处理：
  - 新教务系统（`jwglxt`）：真实可用，默认启用；开关布尔值持久化在插件命名空间键 `source_jwglxt_enabled`（非敏感偏好），切换动作 `toggleJwglxt`，同步前读取；关闭后点击同步返回「没有启用的数据源」。
  - 实验教务系统（`aexp`）与老教务系统（`matrix`）：当前版本未接入真实查询，卡片保留旧版名称/描述/旧系统分组与说明，但开关禁用并标注「暂未接入」「当前版本暂未接入……，暂不可同步」；不伪造同步或成功。
  - 源状态标签由宿主注入的 `syncResultNeedsLogin/syncResultOffline/syncResultStatus` 通过 `refreshSources` 映射为 需要重新登录 / 同步成功 / 同步失败 / 未同步（取消写回不标成功）。

### 2. 官方短信登录（单表单、明确发码、60 秒倒计时、失败重试）

- 使用通用 `formSheet` 底部表单，字段仅「手机号」（keyboard phone, maxLength 11, phoneAndroid 图标）与「短信动态码」（keyboard otp, maxLength 8, password 图标），均支持保留已输入内容；无任何网页跳转、无学年/学期输入。
- 表单动作：
  - 「获取动态码」`sendSmsCode`：用户显式触发；`assert` 手机号 `^1[3-9]\d{9}$`（失败文案「请输入正确的 11 位手机号」）；移动端 UA `POST https://cas.swust.edu.cn/authserver/getDynamicCode`（form `mobile`）；校验 `success == true`（失败「发送失败，请检查手机号或稍后重试」）；成功后输出 `smsInfo`「动态码已发送，请查收短信」并清空 `smsError`。表单动作声明 `countdownSeconds: 60`、`countdownLabel: "重新发送({{seconds}}s)"`，由宿主通用 `formSheet` 在成功后本地 1 秒 tick 倒计时、期间禁用该按钮、失败不启动、再次成功重置。
  - 「登录」`loginWithSms`：用户显式触发；校验手机号与动态码（「请输入短信里的动态码」）；移动端 UA 打开 CAS 登录页（`service=https://jwxt.swust.edu.cn/sso/zfiotlogin`），断言存在 `dynamicCode` 短信表单（缺失或不可用提示「统一身份认证短信登录暂不可用，请稍后重试」）；提取 `execution` 后移动端 UA 提交 `/authserver/login`：`username`、`dynamicCode`、`execution`、`_eventId=submit`、`lm=dynamicLogin`、`geolocation=""`；断言不返回登录表单（「账号或动态码不正确」）、不返回图形验证码页（「统一身份认证要求图形验证码，请稍后重试」）、最终 URL 进入 `jwxt.swust.edu.cn`；再以桌面 UA 请求 `GET https://jwxt.swust.edu.cn/xbsy/xbsy_cxJsxsMenuList.html` 并断言无 `login_slogin` 且含 `gnmkmc`，以实际服务列表证明已认证；全部通过后才调用 `session_activate`（宿主仅内存保存脱敏手机号与认证时间，不落盘/不写日志），随后 emit `authenticated="1"`、`authPhoneMasked`、`loginSucceeded="1"`、`afterLoginFullAction="fullSync"`、`afterLoginWeeklyAction="lightSync"` 并清空表单反馈。成功时 `closeOnSuccess` 关闭表单；错误/取消/验证码分支不建立会话、不显示已认证，可重试。
- 凭据边界：手机号与动态码仅用于本次 flow 请求与 prompt/表单值；不写入任何插件/宿主存储，不 emit 原始手机号或动态码，不进入文档、提交或持久日志；`HostBroker.trace` 只记录动作名/脱敏字段。
- 认证后首次同步：宿主在登录 action 成功后按 `recommendedFull` 选择 `afterLoginFullAction`（首次无数据时为 `fullSync`）或 `afterLoginWeeklyAction`（`lightSync`），自动执行同页对应 action；随后因 flow 输出 `writeback:true`，宿主先 dryRun 预览并弹「确认写回同步结果？」确认框，用户点「确认写回」才事务写入，取消不写；写回失败/空数据/保存失败均有保护与可读摘要。

### 3. 登录后轻量 / 全量同步（真实不同查询、标准中性输出、确认写回）

- 认证后不再输入任何学期代码：宿主注入 `activeSemesterId`、`activeSemesterName`、`activeSemesterStartDate`、`activeSemesterTotalWeeks`；flow 用正则提取 `termYear` 与学期序号，并用插件内映射 `map_value {"1":"3","2":"12","3":"16"}` 得到请求参数 `termXqm`（宿主只做通用查表）。
- 两个流程无 prompt、无网页跳转，均先读取 `source_jwglxt_enabled`（关闭则「没有启用的数据源」），并请求服务列表接口验证会话（失效提示「登录状态已失效，请重新验证手机号」）：
  - `lightSync`（3 次请求）：`xbsy_cxJsxsMenuList.html` → `POST kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151`（当前学期课表）→ `POST kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105`（当前学期考试）。
  - `fullSync`（5 次请求）：上述 3 项 + `POST cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005`（全部历史成绩）+ `GET xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default`（培养方案三张课程表，`parse_table.tableIndex` 0/1/2，仅预览未写回）。
- 标准中性输出：除保留 0.1.32 预览别名 `syncCourses/syncSessions/syncExams/syncGrades` 外，额外 emit `semesters/courses/sessions/grades/exams` 供宿主 `DeclarativeImportMapper`/事务写回；`grades`/`exams` 每行用通用 `map_records` 扩展（`map`、`offset`、行字段 `value` 模板）把 `xnm/xqm` 映射为 `YYYY-(YYYY+1)-学期序号` 的 `semesterId`，并用正则拆分 `kssj` 的考试日期/开始/结束时间。flow 输出 `writeback:true`、`syncScope: weekly|full`、`syncMode`、`syncSummary`、`syncDone="1"`。
- 写回确认与诚实边界：宿主只在 `writeback==true` 时执行 dryRun 预览与确认框，确认后事务写回并回滚保护；页面显示宿主注入的 `syncResultSummary/syncResultChanges/lastSuccessfulSyncText`。本版本写回类型：课表（课程/时段）、考试、成绩与当前学期元数据；培养方案三表仅保留预览键（宿主本切片未扩展 plan/profile 写回），不伪造写回；未实现历史学期课表枚举、学籍、培养方案 PDF、校历抓取；写回失败/取消/未登录状态均不显示成功。

### 4. 主仓配套契约（并行代理已实现）

- `browser_target`：通用视图扩展 `switchRow`、`formSheet`（含 `countdownSeconds/countdownLabel`、多动作、`seedFields`、`infoTextField/errorTextField`、`closeOnSuccess`）、`button.icon/loadingField/disabledField/height`、`panel.toneField/gradient/borderToneField`、`icon.boxed`、`progress.height` 及通用图标；无任何学校名称/域名/规则进入宿主。
- `cleanup`：通用 flow v2 操作 `map_value`、`session_activate`、`session_logout`，`map_records` 的 `map/offset/value` 行映射，页面 `writeback:true` 确认写回事务与 `syncResultStatus/syncBusy/hasSyncResult/...` 注入，`afterLoginFullAction/afterLoginWeeklyAction` 登录后同页 action 触发，以及 `activeSemester*/recommendedFull/...` 通用上下文；不写学校代码映射。

### 5. 实验教务/老教务不可用原因与后续最小通用能力

- 实验教务（AEXP）当前仅显示不可用卡：
  - 旧版依据：`sources/swust-legacy/test/aexp_test.dart` 覆盖真实抓包表格解析（14 条实验安排、4 门课程、`3周星期三7-8节` → 周三第 7-8 节第 3 周单周、地点/教师清洗、所有 session 指向存在课程、空页/越权页不产出、分页「共 2 页」与末页链接）；原测试引用夹具 `test/fixtures/aexp_timetable.html` 未随归档保留，需要合成/公开 HTML 夹具重建。
  - 已具备：`request` 预热链（`/swust/`→`/aexp/stuIndex.jsp`→`/aexp/stuLeft.jsp`）、`parse_table`、`map_records` 新增 `map/offset/value` 已能表达中文星期与单周时间字段映射。
  - 仍缺最小通用能力：**有界分页/循环 flow op**（读取「共 N 页」并逐页追加、合并去重，限制页数上限）；以及 `parse_table` 对 `tablelist` 嵌套标签/空白归一化的合成夹具验证。补齐后可按旧测试向量实现真实 AEXP 查询与写回。
- 老教务（matrix）当前仅显示旧系统分组与不可用卡：
  - 旧版依据：`sources/swust-matrix/matrix.dart` 的 ColdFusion 学生门户入口（`/acadmicManager/index.cfm?event=studentPortal:DEFAULT_EVENT`）与登录后功能入口自适应发现，不硬编码功能 URL；`sources/swust-legacy/test/parser_test.dart` 的 `GenericTableParser` 表格分类（课表/成绩/考试/未知）与 `scanPage` 扫描；`sync_requests_test.dart` 中 matrix 不进入 weekly/grades/exams 范围。
  - 仍缺最小通用能力：通用链接发现/过滤（从门户 HTML 提取候选链接）、页面多表扫描与表类型分类、按发现链接做有界循环抓取（flow 无循环/条件）；旧测试本身也表明只能依赖表格特征而非固定 URL。补齐后才可真实接入，不能仅凭卡片开关假装可用。

## 测试与验证证据

- 静态回归：
  - `python third_party/swust_plugins_repo/tools/verify_v2_0_1_33.py`
  - 实测：`OK v2 0.1.33 static regression`
- 合成运行时回归（宿主真实 `ExternalPlugin`/`HostBroker`/`MemoryPluginStorage`/`FakeSessionBridge`，全部使用合成 CAS/课表/考试/成绩/培养方案响应；无真实账号/网络/设备）：
  - `dart --packages=.dart_tool/package_config.json third_party/swust_plugins_repo/tools/verify_v2_0_1_33.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33`
  - 实测输出：
    - `OK refreshSources (defaults, count, success/cancel/fail/auth/offline status)`
    - `OK toggleJwglxt persistence and refresh`
    - `OK unavailable legacy/experimental sources are truthful`
    - `OK sendSmsCode (one mobile request, validation, failure retry path)`
    - `OK loginWithSms (execution, menu proof, session activate, follow-up, failures)`
    - `OK signOut clears host memory session and emits signed-out`
    - `OK lightSync (3 requests, term mapping, standard writeback bundle)`
    - `OK fullSync (5 requests, historical grade semesters, plan preview only)`
    - `OK sync guards (disabled source, invalid semester, expired session)`
- 插件 SDK 校验：
  - `dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33`
  - 实测：`VALID plugin=cn.swust.campus-v2 version=0.1.33 digest=ce76ba3c76b2566ea7d289ad9bcebf207b730c88326aa5cfb757f70d6705aa2d`
- 旧目录校验：`python third_party/swust_plugins_repo/tools/validate_repo.py` → `OK catalog plugins=2 validated`。
- 宿主通用层测试（并行代理）：`test/declarative_sources_components_test.dart`、`test/declarative_page_sync_writeback_test.dart` 覆盖新通用节点、内存会话、写回确认/取消/失败与登录后 follow-up action 选择。

## 签名前检查与签名核验方式

签名前确认项：
1. `manifest.json` 已声明 `data.write`（写回必需）、`network.request` 仅 `https://cas.swust.edu.cn`、`https://jwxt.swust.edu.cn`；`0.1.33` 目录未加入密钥/真实数据。
2. 上述静态/合成回归与 `validate` 通过，digest 以 `validate` 最新输出为准。
3. 保持 `0.1.32` 及更早目录不可变；签名前不生成伪签名产物。

发布者签名与核验命令模板（不读取/输出私钥；`<...>` 由持钥人替换）：

```powershell
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33

dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart pack `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33 `
  --key "<signing-key.json 路径>" `
  --out third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33/plugin.sig.json

dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart verify `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33/plugin.gnplugin `
  --signature third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.33/plugin.sig.json `
  --publisher "<既有 publisher.json 路径>"
```

- 核验输出应为 `VERIFIED plugin=cn.swust.campus-v2 version=0.1.33 keyId=<publisher.json keyId> digest=<validate 输出 digest>`；离线 zip 四项字节需与磁盘文件一致。

## 明确未完成/边界

- 真实账号、真实发码/验证码、真实校园网/aTrust 或设备验收未执行；真实短信登录可能遇到图形验证码/交互验证，流程会明确失败并提示重试。
- 会话只保存在应用进程内存，应用重启/AppState dispose 后回到 signedOut（不显示假登录）；未实现旧版加密持久 Cookie（D-32）。
- 实验教务、老教务当前仅显示不可用卡，未真实查询/同步；需要的通用能力见第 5 节。
- 全量同步未实现历史学期课表枚举、学籍、培养方案 PDF、校历抓取；培养方案仅预览不写回；无后台定时同步/验证码弹窗图片流程。
- 登录/发码失败当前由宿主错误提示（SnackBar）呈现，formSheet 的 `errorTextField` 预留但 flow 失败分支无输出写入（无 flow try/catch 条件能力）。
- 未修改 `catalog.json`；未改动 `0.1.32` 及更早版本。
