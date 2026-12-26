# 校本助手 v2（0.1.50）

- 基线：`0.1.49`（SDK digest `03e63849a68a0e4cfb1f7328ce5f1d9b96af08ad7f338d0409357117b19f4176`）。
  本版只写 `0.1.50`，不改 `.48`/`.49`。
- 生成：`python third_party/swust_plugins_repo/tools/build_v2_0_1_50.py`
  （本版无视图改动，`views.json` 逐字节复制 `0.1.49`；需要视图改动时用 `--views-patch`）。
- 验证：`verify_v2_0_1_50_plan_pdf.dart`。

## 0.1.50 改动

### 1. C-46 PDF 字节校验（补齐）

- `loadPlanPdf` 在 `bytes`（下载 base64）之后、`pdf_text` 之前新增
  `pdfMagicGuard`：`assert matches "^JVBERi0"`，
  失败文案对齐 v5.1.1 原文「无法获取培养方案 PDF」。HTML 错误页/空响应不会再进入解析。
- `^JVBERi0` 校验的是完整 5 字节：`base64("%PDF-") == "JVBERi0="`，前 7 个字符
  正好覆盖 5 个字节（第 8 个是补齐位），第 5 字节必须是 `-`（0x2D）。
- 旧写法 `^JVBERi` 只钉到第 5 字节高 4 位（0x2X 段）：`%PDF `、`%PDF.`、`%PDF/`、
  `%PDF+` 都能骗过它，在新规则下全部按原文失败；`%PDFX`、只有 4 字节的 `%PDF`、
  `%PDF0` 也被拒绝（合成回归覆盖）。
- **体积边界**：`pdf_text` 与下载同受宿主单次载荷上限约束（2 MiB 级），
  v5.1.1 允许 5..24 MB 的附件；本版未放宽传输层/解析上限，超出仍会失败。

### 2. C-55 专业过滤通用词补齐（修复误删）

- `.48` 的 `majorFilter.notMajorTokens` 缺少「培养方案/培养计划/教学计划」等通用词，
  导致标签形如「培养方案.pdf」「培养方案下载」的链接被当成「其他专业」误删。
- 本版对所有带 `majorFilter` 的 `extract_links` 补齐通用词表（不含任何校名/域名）：
  培养方案、培养计划、教学计划、方案、计划、专业、年级、年度、届、级、年、版、
  下载、查看、预览、附件、文件、文档、链接、详情。
- 合成回归：同一页面上「培养方案.pdf」「培养方案下载」「查看培养方案」三条链接都能保留，
  而「通信工程专业培养方案」仍被正确排除。

## 审计：C-45 ~ C-55 现状

| 条目 | 现状 |
| --- | --- |
| C-45 候选发现 | 已具备：`extract_links` 三层候选（preferred→attachment→detail）按 URL 去重，详情层 `pdfSignal:"exclude"` + `labelPattern` + `max:2`；默认 issue「培养方案 PDF 下载失败，请稍后重试」**仍缺**（见下） |
| C-46 下载校验 | `%PDF-` 魔数本版补齐；5..24 MB 区间受宿主 2 MiB 上限约束，未改传输层 |
| C-47 文本校验 | 宿主 1.5.0 已提供 `assert.containsVar`/`notContainsVar`；本版 flow 仍只做「含培养方案/培养计划」正则与 `PDF_TEXT_EMPTY`，专业名/年级/其他专业断言**尚未接进 flow**（留给 0.1.51） |
| C-48 课程表识别 | 已具备（`match_records` + `where` + `flags` + `dedupeBy`） |
| C-49 元素覆盖 | 已具备（`sources` 七类 + 旧式 `object param`） |
| C-50 详情页发现 | 已具备（`labelPattern` + `pdfSignal:"exclude"`） |
| C-51 安全与文本采集 | 已具备（`<base>` 安全同源、控制字符/反斜杠拒绝、查询参数同源校验、`labelFields`） |
| C-52 PDF 信号 | 已具备（`pdfSignal` 四态 + 非 PDF 扩展名） |
| C-53 正负词表 | 已具备（`matchAny`/`excludeTextAny`，词表由插件声明） |
| C-54 下载语义 | 已具备（`requireOrDownload` + `downloadMarkers`） |
| C-55 专业过滤 | 本版补齐通用词；「学院/学部」等机构后缀已在 `orgSuffixes` |

### 仍缺、需要宿主能力（不伪造）

1. **C-47 专业名/年级/其他专业判定**：宿主能力已就绪（`containsVar`/`notContainsVar`），
   缺的是 flow 侧接线：v5.1.1 会先去空白、再判「含专业名」「无其他专业标题」「年级一致」，
   去空白与标题切分需要新的通用文本算子，本版不做半套。
2. **C-45 默认 issue「培养方案 PDF 下载失败，请稍后重试」**：需要能捕获 `request` 失败
   并转成文案；现状是硬失败 `FLOW_HTTP_STATUS`。
3. **C-46 5..24 MB 区间**：宿主单响应上限 2 MiB；若要对齐需放宽传输层上限，属于安全边界调整。

## 验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_50.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_50_plan_pdf.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.50
dart run tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.50
```

2026-12-26 复跑：生成器从 `0.1.49` 写出且 `views.json` 与基线同哈希；
`verify_v2_0_1_50_plan_pdf.dart` 五项全过；SDK 输出
`VALID plugin=cn.swust.campus-v2 version=0.1.50 digest=5dc85ac2f8a47bd78e30502cd0e728cca870afa805d3c87a13757825f3449ad7`。
