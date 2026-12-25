# 校本助手 v2（0.1.42）

- 本目录从不可变 `0.1.41` 只读派生，只写入 `0.1.42/`；`0.1.41` 及更早版本目录、`catalog.json`、签名历史均未改动。
- `hostRange` 保持 `>=1.1.0 <2.0.0`（沿用 `groupedCollection`、`parse_tables`、`credit_summary` 等既有宿主能力，无需更高协议）。
- 三份 JSON 由 `tools/build_v2_0_1_42.py` 生成，可重复执行；脚本只读 `0.1.41`，不反向写入，也不改动本文件。
- 当前未签名；签名与离线发布由发布者使用受控离线私钥执行。

## 0.1.42 改动

### 1. 新增培养方案页（`pages.plan`）

- 头卡：专业、年级、来源「教务系统课程表」、统计「课程记录 N 条」「总学分 X」、原文提示「仅列出成功识别的课程，完整要求以教务原文为准。」。
- 专业与年级取自插件存储 `plan_major` / `plan_grade`；缺值分别是「专业未同步」「年级未同步」，不写死任何专业名或年级。
- 课程列表用 `groupedCollection` 按「建议修读学年」分组，每组标题显示「N 门」与「X 学分」，默认展开第 1、2 学年；缺学年的行归入「未标学年」。
- 缺学分行单列到独立列表（`hideWhenEmpty`），标注「这一行教务原文没有学分，已单列，不参与总学分统计。」，避免把空学分当 0 参与合计。
- 培养方案 PDF 结果卡沿用 0.1.41 的 `planPdfCards`（链接/页数/字数），卡片上显式标注「学位课标记待接入」「方案版本待接入」。
- `jwPortal` 增加 `openPlan` 路由与「打开培养方案页」按钮，旧按钮与列表行为不变。

### 2. `loadAcademicPlan` 扩展（原 4 步 → 23 步）

- `planRows`：`parse_tables` 以 `all:true` 一次收齐教务页三张课程表，不再依赖固定表序号；`allowEmpty:true` 允许没有命中表。
- `normalizePlan`：`map_records` 归一成 `DegreeCourse` 形状——`courseCode`、`courseName`、`credit`（double，可空）、`hours`（int，可空）、`studyYear`（int，可空）、`studyYearLabel`（`第N学年` / `未标学年`）、`courseType`、`category`、`studyStatus`。
- `splitWithCredit` / `splitMissingCredit`：按 `credit` 是否为空拆成主列表与兜底列表。
- `countPlan` / `countMissing` / `sumPlanCredits`：`count_list` 出总课数与兜底条数，`credit_summary` 的 `requiredTotal` 出总学分。
- 显式 `emit` 8 个页面绑定：`planMajorText`、`planGradeText`、`planCourses`、`planCoursesIncomplete`、`planCourseCount`、`planIncompleteCount`、`planTotalCredits`、`planTotalCreditsText`。

### 3. 年级落库（`syncJwglxtFull`）

- `parseProfile.fields.grade` 补 `default: ""`：学籍页没有年级输入框时按空文本落库，不让 `extract` 因 null 直接失败。
- 新增 `extractPlanGrade` + `savePlanGrade`，写入 `plan_grade`，与 0.1.41 的 `plan_major` 同一套写法。

### 4. `loadPlanPdf` 头卡字段

- 新增 `readGrade` + `gradeText`（缺值「年级未同步」），并 `emit` `planHeadMajor` / `planHeadGrade` / `planHeadSource` / `planHeadNote`。
- 0.1.41 的链接发现、下载、页数/文本/课程号校验与失败文案全部保持原样。

## 未实现与阻塞（C-39~C-44、C-47、C-48 的 PDF 部分）

培养方案 PDF 文本已经在 0.1.41 取到（`planPdfText`），本版**没有**把它解析成按学期课程记录。原因是宿主现有运算符都不能完成「文本 → 多条记录」这一步：

| 现有能力 | 实际语义 | 为什么不够 |
| --- | --- | --- |
| `extract`（`format: regex`） | 只取 `firstMatch` 的单个分组 | 一份方案有几十到上百行课程，无法捕获全部行 |
| `map_records` | 对已有 JSON 列表逐行映射字段 | 输入必须是数组，无法从一段文本产生行 |
| `parse_table` / `parse_tables` / `parse_table_grid` | 只接受 HTML 表 | PDF 文本没有表格结构，`pdf_text` 输出是纯文本 |
| `filter_list` / `count_list` / `credit_summary` | 对已有行做过滤与统计 | 只能在记录生成之后使用 |

因此以下字段本版未启用，且没有用近似值冒充：

- 学位课标记（`isDegree`）：v5.1.1 只在「页内含『学位课』且该行带 ★/√/是 标记」时置真，需要按页解析文本。
- 方案版本（`20xx版`）：需要文本中可选命中的正则，`extract` 一旦没匹配就抛 `FLOW_EXTRACT_NOT_FOUND`，没有「可选匹配 + 默认值」。
- 学期粒度（1..12）：只有 PDF 课程表带学期列，教务页课程表给的是「建议修读学年」。

已与宿主侧对齐的契约（由宿主在协议 `1.2.0` 提供，本版未使用、未修改宿主代码）：

- 新运算符 `match_records`：`input` 支持字符串或数组，逐个元素独立 `allMatches`（页级门控靠它）；`pattern` 必填且须含命名组；`requireItemMatches` 给出时每条记录带 `_itemMatched`；`flags` 用 `all`/`any` + `{"itemMatches"}`/`{"groupNotEmpty"}`/`{"groupMatches"}` 产出布尔字段；`where` 目前支持 `groupSum`（如总学时 = 理论 + 实践）；`dedupeBy` 按去空白组值去重；`max` 1..2000。
- `extract.optional`（仅 `format: "regex"`）：未命中写 `default` 而不抛 `FLOW_EXTRACT_NOT_FOUND`。
- 使用这两个能力的版本需要 `hostRange: ">=1.2.0 <2.0.0"`；本版只用到 `1.1.0` 能力，保持原范围。

## 存储隔离与失败保留

宿主的插件存储按 `pluginId` 建命名空间（`plugin_state/<pluginId>/state.json`），会话存储同样是 `$pluginId#session`，**都不按学号或账号分区**。因此本版新增：

- `signOut` 在 `session_logout` 之后追加 `storage_remove plan_major` / `storage_remove plan_grade`，退出登录即清掉学籍派生键，避免下一位使用者看到上一位学生的专业与年级。
- 残留风险（未修，宿主能力所限）：不点「退出登录」而直接换账号登录时，`plan_major` / `plan_grade` 仍会被新会话沿用，`loadPlanPdf` 的专业前置校验与头卡都会串号。要根治需要宿主提供「按账号分命名空间」的插件存储，本版没有伪造实现。
- 失败保留：同步中途失败（请求、断言、HTTP 状态）时流程在写库之前就抛错，旧值不会被覆盖；但学籍页若解析不到专业/年级，`parse_html_records` 会给出空串并照常写入，等于用空值覆盖旧值。`storage_write` 目前没有「空值跳过」选项，这一点与 0.1.41 的 `plan_major` 行为一致，本版未单独加固。

## 边界与口径差异

- 分组列按 0.1.41 已确认的表头「建议修读学年」读取（同时接受「建议修读学期」作为别名）。若教务改版为学期列，同一数字会显示成「第N学年」，需要等 PDF 学期维度接入后校正。
- 总学分取 `credit_summary.requiredTotal`，文本形式为 1 位小数（如 `9.5`）；v5.1.1 的「最多 2 位小数并去尾零」尚未对齐。
- 页面没有课程表时沿用 0.1.41 的固定表序号 `parse_table`，报 `PARSER_TABLE_NOT_FOUND`；本版没有改写这三个旧步骤，避免影响 `jwPortal` 已有绑定。
- 未做模拟器或真机截图验收，也未签名、未进 `catalog.json`。

## 验证证据

### 静态与合成回归（不访问网络、不使用真实教务数据）

```powershell
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_42_plan_records.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.42
```

实测输出：

```text
OK 声明：培养方案页、学年分组、兜底列表、退出清理与 plan_grade 落库符合预期
OK 缺字段兜底：未同步专业/年级 →「专业未同步」「年级未同步」
OK 课程整理：3 条记录 · 第1/3/未标学年 · 总学分 9.5 · 缺学分 1 条单列
OK 已知边界：页面没有课程表时仍按 0.1.41 的固定表序号报 PARSER_TABLE_NOT_FOUND
OK 头卡：专业/年级取自 plugin storage，缺年级回退「年级未同步」
OK 契约向量：合成 PDF 文本 → 4 条记录（学位课标记 1 条，学时不一致与无中文名行已丢弃，重复行已去重）
OK 页级门控：缺「学位课」表头时标记行不算学位课；文档级门控会误判，故宿主运算符须支持按页匹配
OK 真实执行器：match_records 产出 4 条记录、页级门控生效、extract.optional 未命中回退默认值
```

最后一行是**真实执行器**证据：验证脚本用同一批合成文本内联一条 `match_records` + `extract.optional` 流程，跑宿主运算符本身，再与期望记录逐字段比对。0.1.42 自身不使用这两个能力；宿主未提供（协议 < `1.2.0`）时该行输出 `SKIP 真实执行器`，不会用参考实现冒充宿主行为。

合成数据范围：

- 教务页 HTML：三张 12 列表头相同的课程表、4 条合成课程（含 1 条缺学分、1 条缺学年），夹具直接写在验证脚本里，不读取 `docs/probe/captures/`。
- 培养方案 PDF：脚本现场生成 3 页 Type0 + ToUnicode 的合成 PDF（专业名、课程号、学分/总学时/理论/实践/学期列与 ★ 标记），走真实 `pdf_text` 解析路径。
- 生成脚本 `tools/build_v2_0_1_42.py` 只做 JSON 派生，验证脚本只读合成数据，全程未触碰真实账号、Cookie、课表或成绩。
