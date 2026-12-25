# 校本助手 v2（0.1.36）

- 本目录从不可变 `0.1.35` 只读派生，仅写入 `0.1.36/`，不修改历史版本和 `catalog.json`。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.36 改动

- 每张源卡的状态码保存到插件私有存储 `state_<source>`，成功摘要保存到 `detail_<source>`；卡副标题读取本源持久摘要，徽章短状态与色调由本源状态和当前批次 `sourceSyncResults` 精确匹配项共同决定，其他源或全局 `syncResultNeedsLogin` 不会串色。
- 同步流程在登录断言前短暂写入 `needsLogin` 用于中断点状态，断言通过后恢复原状态；全部请求与写回完成后写入 `success` 和 `syncSummary`。非登录失败由当前批次 `sourceSyncResults` 立即呈现为本源「同步失败」，持久状态保留上次成功态以避免把瞬时错误永久固化。
- 进入页面时 `refreshSources` 固定产出三源 `sourceDetailRows`，「最近同步详情」sheet 直接绑定该集合展示三源名称、短状态和持久摘要。显式点击同步后的详情由宿主 `sourceSyncResults` 与源卡即时状态展示。
- 移除原新教务卡下方绑定全局 `syncResultNeedsLogin` / `syncResultOffline` 的提示块，避免把其他源失败挂在新教务名下。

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
