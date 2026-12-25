# 校本助手 v2（0.1.41）

- 本目录从 `0.1.40` 派生，只新增 `loadPlanPdf` 流程；`0.1.40` 及更早版本目录保持原样。
- `hostRange` 为 `>=1.1.0 <2.0.0`（视图沿用 `varNotEquals` 能力，需宿主协议 `1.1.0`）。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.40 改动

- G-35：绩点试算弹窗第二字段标签由「预计学分」改为 v5.1.1 原文「预计课程学分」（字段名 `projectedCredits` 不变，`flows.json` 未改）。
- G-47 / G-48：成绩明细区改为可折叠标题行（`collapsible`）。未隐藏时标题「成绩明细」、副标题「共 {{statsCourseCount}} 门」、默认展开，内部保留「只看不及格」开关与两组成绩列表；隐藏成绩时切换为标题「成绩明细」、副标题「已隐藏」，展开后显示「成绩明细已隐藏」占位，不泄露课程列表。
- G-49：只看不及格列表无结果时的空态文案由「没有不及格的课程」改为 v5.1.1 原文「没有不及格记录」。
- `flows.json` 与 0.1.39 完全一致；未改后端 runtime、网络登录或同步流程。
- 未覆盖边界：
  - G-47 明细副标题「共 {{statsCourseCount}} 门」取总 `statsCourseCount`（筛选后计数需 flow 提供 `shownCount`，本切片未改 flows）。
  - G-49 的「没有匹配「query」的课程」「这个学期暂无成绩」需要搜索词/学期范围状态变量，当前声明式搜索在运行时内部状态管理，纯 views 无法读取 `_queries`，故未伪造三分支联动。
  - G-18/G-58 学期范围筛选需 flow 提供按学期过滤的统计/列表与回退状态，本切片未做；未做模拟器/真机截图验收。

---

# 校本助手 v2（0.1.39）

- 本目录从 `0.1.38` 派生，仅写入 `0.1.39/`；`0.1.38` 及更早版本目录保持原样。
- 因视图使用 `when.varNotEquals`（0.1.38 引入、宿主协议 `1.1.0` 支持），`hostRange` 收紧为 `>=1.1.0 <2.0.0`，不再允许旧 `1.0.0` 宿主误装。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.39 改动

- 对齐矩阵 G-20（隐藏成绩时整块成绩分析不渲染）：将成绩分段下的「成绩分析」折叠卡（标题「成绩分析」、副标题「分布、学期变化与计算口径」）整体包进 `when { toggle: "hideGrades", equals: false }`。切换隐藏成绩后，分析卡连同分布、趋势和行数据一并移除，与 v5.1.1 `if (concealed) return const SizedBox.shrink()` 一致。
- 对齐矩阵 G-32（绩点试算入口隐藏联动）：将「绩点试算」dialog 触发卡（`label`「预计成绩与目标绩点试算」）包进 `when { toggle: "hideGrades", equals: false }`，隐藏成绩时不显示入口。
- 对齐矩阵 G-24（趋势空态原文）：`anTrend` 分组的 `collection.emptyText` 由「暂无学期趋势」改为 v5.1.1 原文「暂无可计算的数值成绩」。
- 保留 0.1.38 的综合页紧凑排版与考试「进行中」分组（含 `varNotEquals: 0` 非空守卫）；`flows.json` 与 0.1.38 完全一致，未改任何网络/登录/同步流程。
- 尚未覆盖的相邻缺口：
  - C-10 教务培养方案要求卡三态与 `requiredCredit>0` 默认过滤仍未做：当前 DSL `collection.filters` 仅为用户手动切换的 chip 筛选，`when.varEquals` 不接受 `null`（无法区分 `earnedCredit == null` 的「待教务核实」），需要通用底座支持默认过滤条件或 null/比较条件，未在本版本伪造实现。
  - 模拟器逐屏像素验收、试算结果原文 G-39、学期下拉 G-17 等仍留后续切片。

---

# 校本助手 v2（0.1.38）

- 本目录从不可变 `0.1.37` 只读派生，仅写入 `0.1.38/`，不修改 `0.1.37` 及历史版本目录和 `catalog.json`。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.38 改动

- 综合页紧凑化：标题字号收紧至 `19`，根节点间距由 `12` 调为 `8`，访问说明 banner 与页尾说明卡内边距调为 `10`、圆角 `12`/`11`，各分组面板圆角统一 `12`，分组内 facilities 行上下内边距由 `12` 调为 `8`，保留全部入口与管理综合页交互。
- 考试页对齐矩阵 E-05/E-06/E-07：新增「进行中」分组（`examOngoing` / `examOngoingCount`），与「即将开始」「时间待确认」「已结束」四组统一包在 `when` 的 `varNotEquals: 0` 非空守卫中，空组连同标题一并隐藏；每组 collection 保留 `emptyText` 兜底。
- 流程数据：`exam_overview` 补充输出 `examOngoing` 列表与 `examOngoingCount` 计数（其余 flows 与 0.1.37 保持一致）。

---

# 校本助手 v2（0.1.37）

- 本目录从不可变 `0.1.35` 只读派生，仅写入 `0.1.37/`，不修改 `0.1.36` 及历史版本和 `catalog.json`。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.37 改动

- 源卡状态、色调、副标题摘要、进度和最近错误详情统一由本源有效状态（当前批次 `sourceSyncResults` 精确匹配项 > 本源持久 `state_<source>`）派生，消除 0.1.36 批次失败时徽章变红但副标题仍显示旧成功摘要的错位。
- 每张源卡持久化 `progress_<source>` 并在 `progress` 组件展示同步进度；`failed`/`offline`/`needsLogin` 分别渲染带分类标题和详情文本的结构化最近错误块。
- 同步流程在各网络步骤后写入进度值，登录断言失败时写入 `needsLogin` 与原因详情，成功时写入 `success`、写回摘要和 `1.0` 进度。
- 「最近同步详情」sheet 绑定 `sourceDetailRows`，逐项展示三张源卡一致的有效短状态、色调与详情。
- 轻量/全量按钮保持 `sourceSync` 组动作（`lightSync`/`fullSync`），写回不弹逐源确认，整批结束后由宿主统一 SnackBar 与详情反馈。

---

# 校本助手 v2（0.1.35）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 本版本只新增 `0.1.35/`，不修改 `0.1.34` 及更早版本目录；`tools/build_v2_0_1_35.py` 只读取 `0.1.34`、只写入 `0.1.35`，不读取或写入密钥。
- 当前为未签名版本；签名与发布由发布者使用受控离线私钥完成，仓库不保存私钥或伪签名产物。

## 0.1.35 改动

### 1. 同步结果与授权反馈（最高优先级用户反馈）

- 数据源页源卡徽章只绑定短状态：`同步成功`、`同步失败`、`需要重新登录`、`未同步`；查询数量、写回摘要与失败原因不再写入卡片徽章。
- `pages.auth.sourceSync` 每项新增用户可读 `label`：`新教务`、`实验教务`、`老教务`；宿主授权说明、底部反馈与详情使用这些标签，不显示原始 `sourceId`。
- 与宿主 `grant_fix` 的同步授权策略配合：
  - 普通插件以用户明确的安装/启用作为授权；轻量/全量同步按启用的数据源直接写回，不再逐源或按次询问保存授权，也不再弹出逐源写回确认框。
  - 同步结束后以旧版 SnackBar +「详情」底部 sheet 汇总结果；每源显示可读名称、短状态与写回摘要，详情保留在底部 sheet 中。
  - `lastSuccessfulSyncAt` 只在全部启用源成功且最后一个源完成时更新；存在失败或取消时恢复原时间，避免误报「上次同步成功」。
- 插件各同步 flow 的 `syncSummary` 使用完成语义（读取数量/写回摘要），源卡与摘要不显示中间确认文案；同步写回结果由宿主统一反馈。

### 2. 新教务全量：学籍与培养方案写回（D-36）

- `syncJwglxtFull` 仍为唯一 owner flow，不输出 `sourceId`（保持 `${pluginId}` 来源）；`syncAexp*/syncMatrixFull` 不输出以下三键，也不输出 `pdfPlan/pdfPlanIssue`。
- 新增学籍页请求：
  - `GET https://jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801`（确认的旧版协议）。
  - 使用 `parse_html_records` 按旧版字段别名读取：`studentNo`（`xh_id/xh`）、`name`（`xm`）、`college`（`dwmc/jg_id`）、`major`（`zymc/zy_id`）、`className`（`bjmc/bj_id`）、`grade`（`nj/dqxnd`）、`education`（`pycc/xz`）。
  - 字段支持 `id`、`input[name]` 选择器与 `value` 属性/归一文本兜底；缺失字段为 `null`。`enrollmentDate` 未在旧版协议确认，不伪造；`updatedAt` 交由宿主按抓取时间兜底。
  - `profile` 对象保持中性字段，不写 `sourceId`；空学籍（`studentNo/name` 均缺失）由宿主按空档案忽略并保留旧值。
- 培养方案要求节点：
  - 从已确认的学业情况页 `GET /xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default` 的 `[xfyqjd_id]` 节点提取。
  - 字段：`id`=`xfyqjd_id`；`name` 取 `data-content` 或中文文本兜底（缺失时宿主回退 `id`）；`earnedCredit`=`yxxf`、`requiredCredit`=`yqzdxf`、`passed`=`sftg`（宿主接受 `1/0` 布尔语义）。
  - `allowEmpty:true`；空节点列表输出空数组，宿主保留旧培养方案要求。
- 培养方案课程：
  - 使用 `parse_tables` 聚合已确认的 3 张 `table.table.text-center`（必修/限选/其他课程表），解析课程名称、课程号、学分、课程性质、类别、修读状态、成绩、成绩学年/学期、建议修读学年/学期。
  - `status` 统一为契约值 `4`（已修完）、`3`（在修）、`1`（未修）；兼容表格显示的数字与中文文本映射，未知状态输出 `null`。
  - 实际学期 `semesterName` 与建议学期 `suggestedSemester` 由 `<学年>-<学期>` 拼接并通过 `YYYY-YYYY-[123]` 校验，不完整时输出 `null`；`planCredit` 沿用教务表同一学分列；`inPlan` 对培养方案三表标记为 `true`。
  - 过滤空课程名与空要求 id；空表输出空数组，宿主按空快照保留旧培养方案课程。
- 写回边界：`planCourses/planRequirements/profile` 只由 `syncJwglxtFull` 显式输出；非空快照按宿主契约整表替换/字段合并，空数组或空学籍不触发覆盖。培养方案 PDF 仍不输出。

### 3. 待验证会话恢复（D-32）

- `pages.auth.actions` 新增 `restoreSession`；数据源页在 `authState='reauthRequired'` 且 `sessionRestorePending=true` 时显示「恢复登录」按钮，直接调用该动作，保证待验证用户有可达入口；若宿主后续自动触发同一动作，复核成功后 `sessionRestorePending=false`，按钮自动隐藏。
- `restoreSession` 使用已恢复 Cookie 请求 `GET xbsy_cxJsxsMenuList.html`，校验最终主机仍在 `jwxt.swust.edu.cn` 且响应不含 `login_slogin`；通过后调用 `session_activate` 并设置 `verifyExisting:true`，不接收或输出原始手机号/动态码。
- 复核成功输出 `authenticated='1'`、`authState='signedIn'`、`needsReauth=false`、`sessionRestorePending=false`、`restoreSucceeded='1'`；宿主按会话桥返回脱敏手机号与时间。复核失败或过期由宿主清理待验证持久会话并引导重新验证手机号。
- 仅恢复服务端明确带 `Expires/Max-Age` 的 Cookie；纯 session-only Cookie 重启后不恢复，不人为延长有效期。

### 4. 其他保留与边界

- 保留 0.1.34 的三源开关、独立同步动作、AEXP 有界分页（最多 12 页，含预热共 15 请求）、matrix 门户链接发现/逐项抓取/多表解析、每 flow ≤16 请求预算、来源隔离与凭据/trace 边界。
- `syncJwglxtFull` 现为 6 次请求（会话探针、课表、考试、全部成绩、培养方案页、学籍页），仍在 16 次预算内；`syncJwglxtLight` 仍为 3 次请求。
- 真实可用范围如实标注：学籍来自旧版确认的 `xsgrxxwh_cxXsgrxx.html`；培养方案要求/课程来自旧版确认的学业情况页；未调用未确认的学籍修改接口或培养方案 PDF 接口；不猜测未知字段。
- AEXP 全量当前仍只查当前学期（历史学期未覆盖）；matrix 只覆盖成绩/考试；未实现后台同步/进度、跨重启会话的纯 session Cookie 持久化或培养方案 PDF。

## 验证证据

### 静态回归

```powershell
python third_party/swust_plugins_repo/tools/verify_v2_0_1_35.py
```

实测：`OK v2 0.1.35 static regression`。覆盖 `sourceSync` 可读 label、短状态与完成语义摘要、学籍/要求/方案字段与解析约束、空行过滤、仅 owner flow 输出三键、恢复 flow 的 `verifyExisting` 无手机号约束、预算与旧目录未改动。

### 合成运行时回归（真实 SDK 规范制品 + HostBroker）

```powershell
dart --packages=.dart_tool/package_config.json `
  third_party/swust_plugins_repo/tools/verify_v2_0_1_35.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.35
```

实测输出：

```text
OK canonical 0.1.35 package, labels and restore action
OK canonical 0.1.33 fullSync root-cause regression (order-independent)
OK refreshSources and three source switches
OK syncJwglxtFull (6 requests, plan/profile, non-standard rows)
OK empty plan/profile mapping preserves old data semantics
OK lightSync and guards (format marker, empty lists, expiry, disabled)
OK loginWithSms (session proof, format anomaly split, credential boundary)
OK restoreSession (verifyExisting promotes pending, failure path)
OK syncAexpLight/Full (pagination, tablelist, cross-semester, budget)
OK AEXP guards (empty, timeout, forbidden, disabled)
OK syncMatrixFull (link discovery, partial failure, tables, guards)
```

覆盖要点：

- 规范制品加载与 `sourceSync` 标签验证；canonical 0.1.33 全量根因回归继续通过。
- 学籍 HTML 同时包含 `span` 与 `input`，覆盖选择器、value 属性与文本兜底；培养方案要求树 2 节点；三张课程表覆盖中文/数字状态、实际/建议学期、成绩、学分与 `inPlan`；输出经 `DeclarativeImportMapper` 得到学籍、方案课程与要求。
- 空培养方案/空学籍输出不会映射为覆盖数据（`planCourses/planRequirements` 为空、`profile` 为空档案，保留宿主旧值）。
- 恢复 flow 覆盖待验证态提升、过期/复核失败路径；无原始手机号输出。
- 已有三源开关、jwglxt 非标准行、登录凭据边界、AEXP 分页/预算、matrix 链接发现/部分失败/可选列测试继续通过。

### 插件 SDK 校验

```powershell
dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.35
```

实测：`VALID plugin=cn.swust.campus-v2 version=0.1.35 digest=93a1998ff3bf1e5c1ac1c23b856de62199a8b7813d2761d9b005ab3800005041`。当前未签名，`0.1.35` 无 `plugin.gnplugin/plugin.sig.json`。

## 真实验证状态与签名节点

- 当前验证全部来自合成夹具、SDK 规范制品与宿主测试；尚未进行 0.1.35 真实登录后学籍/培养方案/会话恢复实测，也未进行模拟器/真机验收。
- `0.1.35` 不包含私钥、签名产物、真实账号、Cookie、个人数据或抓取资料；`0.1.34` 及更早版本未改动。
- 签名节点：完成评审后由发布者在受控离线环境运行 `tool/plugin_sdk.dart pack` 与 `verify`，核对 digest、keyId 和 zip 四项字节后再进入商店/设备验收。


## 0.1.41 培养方案 PDF 链路：入口、候选发现与文本校验（未签名）

- 变更范围：`flows.json` 新增 `loadPlanPdf`，并在 `syncJwglxtFull` 增加「专业写入插件存储」两个步骤（`plan_major`）；`views.json` 把 `jwPortal.loadPlan` 指向 `loadPlanPdf`，保留原课程表入口为 `loadPlanCourses`，新增 PDF 结果卡片；`manifest.json` 只改版本号、描述与 features；权限、贡献槽位与其余 30 个流程未改。
- 专业前置（C-45）：`loadPlanPdf` 先 `storage_read plan_major`（缺省空串），为空即 `FLOW_ASSERTION_FAILED`「未获取到学籍专业，请重新全量同步」。全量同步在解析学籍后把专业写入该键，升级用户重新全量同步一次即可满足前置。
- 候选发现（C-45/C-52/C-54）：GET 培养方案页 → `extract_links` 三路：PDF 信号（`includeTextAny: ["培养方案","培养计划"]`、`unwrapQueryParam: "file"`、`pdfSignalsOnly: true`、`max: 3`）、下载属性/URL 关键字（`download`、`downfile`、`filedown`、`xiaza`）、附件关键字（`getfile`、`attach`、`fujian`）；后两路用 `excludeUrlContains` 排除 doc/xls/ppt/zip/图片/音视频/可执行扩展名 → `append_list uniqueBy: "url"` 合并 → 空候选断言「教务页面未提供可识别的培养方案 PDF 链接」→ 取首个候选。
- 下载与解析（C-46/C-47/C-48）：`request`（`urlVar: planPdfUrl`、`Accept: application/pdf`、`responseType: base64`）→ `pdf_text`（`maxPages: 150`、`maxChars: 400000`）→ 页数上限断言「培养方案页数过多，无法自动识别个人方案」→ 方案标题断言 `培养(?:方案|计划)`「无法确认 PDF 与当前专业匹配」→ 课程号断言 `[A-Z]{2,4}\d{5,7}`「未识别到 PDF 中的课程表，请核对教务原文」→ emit `planPdfLink/planPdfText/planPdfPageCount/planPdfChars/planPdfTruncated/planPdfCards`。
- 视图入口：`jwPortal` 的 `loadPlan` 绑定 `loadPlanPdf`，按钮「读取培养方案 PDF 文本」；原「读取学业情况课程表」绑定 `loadPlanCourses`（`loadAcademicPlan`）。成功后在「培养方案 PDF 已解析」卡片显示页数、文本字数与「打开培养方案 PDF」内置浏览器链接。
- 宿主依赖：`extract_links.unwrapQueryParam/pdfSignalsOnly`、`request.urlVar`、`pdf_text` 与 `storage.plugin`；`hostRange` 仍为 `>=1.1.0 <2.0.0`，不新增权限。
- 稳定失败分支：`FLOW_ASSERTION_FAILED`（无专业/无候选/页数超限/非方案文本/无课程表，文案同上）、`FLOW_HTTP_STATUS`（附件非 2xx）、`PDF_TEXT_EMPTY`（扫描版无文本层）、`PDF_PARSE_FAILED`（损坏/加密）、`PDF_INPUT_TOO_LARGE` 与 `FLOW_RESPONSE_TOO_LARGE`（附件超 2 MiB）、`PDF_ENGINE_UNAVAILABLE`（宿主引擎不可用）、`FLOW_BUDGET_EXCEEDED`（解析次数超限）。非断言类失败的宿主提示仍带错误码前缀。
- 验证：`dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_41_plan_pdf.dart <版本目录>` 用合成 HTML 与含中文的现场合成 PDF 覆盖声明、视图入口、专业存储、成功路径、下载语义候选与九类失败分支；`dart --packages=.dart_tool/package_config.json tool/plugin_sdk.dart validate <版本目录>` 通过。
- 未覆盖：候选只取首个（DSL 无分支/重试，v5.1.1 的详情页与菜单页回退、最多 3 次尝试未实现）；C-47 的专业名、年级、其他专业动态比对，C-48 的表格行解析与学位课标记，C-49 的 iframe/embed/object 元素，C-51 的 `<base>`、标签聚合与查询参数嵌套地址校验，C-53 的中英文负向词表均未实现；2 MiB 上限窄于 v5.1.1 的 5..24 MB；未签名、未装模拟器、未用真实教务数据。
