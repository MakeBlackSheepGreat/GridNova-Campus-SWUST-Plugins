# 校本助手 v2（0.1.44）

- 基线：`0.1.43`（成绩页联合版）。由 `tools/build_v2_0_1_44.py --from 0.1.43` 生成，
  成绩页与成绩/学分相关流程原样继承（`academics` 页面与 `refreshAcademics`/`setGradeSemester`/
  `gpaTrial`/`addReview`/`rescheduleReview`/`removeReview`/`setExamSemester`/`refreshCredit`
  逐字节一致），本版不重画成绩 UI。
- `hostRange` 提升到 `>=1.2.0 <2.0.0`：本版用到宿主协议 `1.2.0` 提供的 `match_records`、
  `extract.optional` 与 `extract_links` 的 `sources`/`labelFields`/`matchAny`/`excludeTextAny`/
  `pdfSignal`/`excludeExtensions`/`downloadMarkers`/`majorFilter` 参数。
- 三份 JSON 由 `tools/build_v2_0_1_44.py` 生成，可重复执行；脚本只读基线，不改历史版本目录、
  不改 `catalog.json`、不生成签名制品。本文件为手写文档，不在生成范围内。

## 0.1.44 改动

### 1. 培养方案 PDF 真正解析成课程记录（C-39~C-44、C-47、C-48）

- `pdf_text` 之后取 `pages`，交给 `match_records` 逐页匹配：命名组
  `code/name/credit/hours/theory/practice/semester/degree`，`where` 用
  `groupSum`（总学时 = 理论 + 实践）与 `groupNotEmpty`（丢弃页眉页脚误命中），
  `flags.isDegree` 用 `all:[itemMatches 学位课, groupNotEmpty degree]` 做页级学位课门控，
  `dedupeBy:[code,semester,name]` 去重，`max 400`。
- 课程名「含汉字、≤65」写在 `pattern` 里（`(?<name>(?=[^\n]{0,64}[\u4e00-\u9fff])[^\n]{0,64}?)`）：
  运算符只做匹配，不做语义过滤，英文行必须由正则挡掉。
- `map_records` 收敛成 `DegreeCourse` 形状：`courseCode`、`courseName`、`credit`（double）、
  `hours`（int）、`semester`（int）、`semesterLabel`（`第N学期`/`未标学期`）、`isDegree`（bool）、
  `page`（原始页下标）。
- 记录为空仍由 `courseGuard` 出 v5.1.1 原文「未识别到 PDF 中的课程表，请核对教务原文」，
  因此 `match_records.allowEmpty` 保持 `true`，不把宿主 `FLOW_RECORDS_EMPTY` 文案暴露给用户。
- 方案版本用 `extract.optional`（`(20\d{2})\s*版`）：未命中写空串，再由 `default_var` 回落
  「版本未标注」，不再因为缺版本中断整条链路。

### 2. 附件发现按校本规则分层（C-49~C-55）

- `linksPreferred`（优先层）：7 类来源（`a/area/iframe/frame/embed/object/objectParam`）、
  标签来源 `text/title/ariaLabel/alt/download`、正向词 `培养方案/培养计划/curriculum`、
  负向词 `通知/公告/新闻/成绩/课表/考试/名单/公示/安排`、`pdfSignal: requireOrDownload`、
  `unwrapQueryParam: file`、下载标记 `getfile/filedown/downfile/xiazai/attach`、
  追加排除扩展名 `csv/txt`，并用 `majorFilter` 把当前专业（`{{planMajorStored}}`）的候选排在最前。
- `linksAttachment`（兜底层）：同一套词表但**不做**专业过滤。实测教务附件标签经常只有
  「培养方案下载」，只靠专业过滤会把候选全部砍掉，兜底层保证仍有可用候选。
- `linksDetail`：`pdfSignal: exclude` 配 `labelPattern`
  `^(?:查看|我的|个人|专业|学生|本科|人才)*(?:培养方案|培养计划)(?:查看|查询|详情|预览)?$`，
  用于只有详情页入口的页面。
- 三层按「优先 → 兜底 → 详情」拼接并按 URL 去重，先到先取。

### 3. 培养方案页（`pages.plan`）

- 头卡：专业、年级、方案版本、课程记录数、学位课数、总学分、来源与原文提示。
- 按学期分组（`第1学期`…`第12学期` + `未标学期`），每组显示门数与学分合计。
- 学位课单列（`tag`「学位课」），数据来自 `flags.isDegree`，不再用「必修即学位课」的近似。
- 优先层为空时显示「附件未按专业匹配，请核对原文」，把兜底层接手的事实暴露给用户。
- 教务课程表（学年口径）收进折叠区，作为学年粒度校对；缺学分课程单列且不计入总学分。

### 4. 学籍身份只认当前会话（换号/未登录隔离）

**核心约束：不落盘任何身份标识，也不复用任何学籍缓存。**

- 打码手机号（`authPhoneMasked`）可能为空，也可能不同账号相同，不能当账号唯一标识；
  所以 `0.1.44` 起删除了 `plan_account`，`plan_major`/`plan_grade` 也不再读写。
- 学籍专业/年级只取当前会话：`loadPlanPdf` 与 `loadAcademicPlan` 第一步
  `assert(authenticated == "1")`（未登录直接拒绝，0 次请求），随后请求学籍页
  `xsgrxxwh_cxXsgrxx.html` 取 `zymc`/`nj`；取不到就按
  「未获取到学籍专业，请重新全量同步」失败，绝不回落到历史值。
- 链接层的 `majorFilter.major` 用 `{{planMajorText}}`，也就是当前会话解析出的专业。
- `loginWithSms`（`session_activate` 之后）与 `signOut`（`session_logout` 之后）仍保留
  `storage_remove plan_major` / `plan_grade`：用途是清掉 `0.1.41`~`0.1.43` 旧版本残留在设备上的
  学籍缓存，本版本不再产生这类写入。

**验证过的边界（合成测试）**

- 存储里预置别的账号的 `plan_major`/`plan_grade`/`plan_account`：头卡仍显示当前会话的值。
- 学籍页取不到专业时：不论存储里有什么、掩码手机号相同还是为空，都按「未获取到学籍专业」失败。
- 学籍页返回另一个账号：头卡显示新账号的「网络工程 / 2023级」，与存储里的旧值无关。
- 成功后检查存储：`plan_major`/`plan_grade`/`plan_account` 三个键都不存在（未落盘）。
- 未登录：0 次网络请求，不读任何缓存。

**残留风险（如实记录）**

- 动作失败时宿主不会清空页面数据：学籍请求本身抛错（断网、403）时，页面保留上一次成功渲染的头卡
  与课程列表，直到下一次成功刷新。插件无法主动清空页面绑定值。
- 课程记录（PDF 列表、教务课程表）没有逐条打账号标签，只靠下一次成功刷新覆盖；本次收敛的是
  学籍身份字段与「不落盘身份标识」。
- 断网时培养方案无法解析：学籍页请求是链路必需步骤，本版不提供离线兜底（离线阅读仍可打开已缓存的
  PDF 链接与既有页面数据，但不会用旧学籍证明新数据）。

## 校本词表（全部由插件声明，宿主不内置）

| 参数 | 取值 |
| --- | --- |
| `sources` | `a`、`area`、`iframe`、`frame`、`embed`、`object`、`objectParam` |
| `labelFields` | `text`、`title`、`ariaLabel`、`alt`、`download` |
| `matchAny` | `培养方案`、`培养计划`、`curriculum` |
| `excludeTextAny` | `通知`、`公告`、`新闻`、`成绩`、`课表`、`考试`、`名单`、`公示`、`安排` |
| `pdfSignal` | 附件层 `requireOrDownload`；详情层 `exclude` |
| `downloadMarkers` | `getfile`、`filedown`、`downfile`、`xiazai`、`attach` |
| `excludeExtensions` | `csv`、`txt`（叠加宿主内置的非 PDF 扩展名） |
| `majorFilter` | `major={{planMajorStored}}`、`majorSuffix=专业`、`planKeywords=[培养方案,培养计划]`、`notMajorTokens=[本科,全日制,全校,各专业,下载,查看,附件]`、`orgSuffixes=[学院,学部,系,中心]`、`stripSuffixes=[培养方案,培养计划,专业,年级,级,版,下载,查看,附件]`、`stripPrefixes=[查看,点击,下载,全校,各专业,附件]` |

## 边界与已知风险

- 专业归属只在**链接层**强匹配。宿主 `assert` 还不支持用变量做正则，所以 C-47 的
  「PDF 正文含其他专业标题」「年级不符」这类文本级校验本版未实现；兜底层接手的附件会在页面
  显式提示「附件未按专业匹配，请核对原文」。
- 学期列只有 PDF 有；教务页课程表是「建议修读学年」，两者不混用（学年口径收进折叠区）。
- 总学分取 `credit_summary.requiredTotal`，显示 1 位小数；v5.1.1 的「最多 2 位小数去尾零」未对齐。
- 学籍页解析不到专业/年级时仍会以空串覆盖旧值：`storage_write` 没有「空值跳过」选项。
- 未做模拟器/真机截图验收，未签名、未进 `catalog.json`。

## 验证证据

```powershell
# 同一个工具核对 .44 与 .45：版本号取自制品 manifest，hostRange 按版本严格比对
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_44_plan_pdf_records.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.44
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_44_plan_pdf_records.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.45
```

实测输出：

```text
OK 声明（0.1.44，hostRange >=1.2.0 <2.0.0）：登录前置、学籍只取当前会话、链接词表、match_records 与 extract.optional 参数齐备；plan_* 无读无写
OK 真实解析：忽略存储里的他账号学籍 · 4 条课程记录（第1/1/2/3学期）· 学位课 1 门 · 总学分 14.5 · 版本 2024
OK 无可信身份：学籍页取不到专业时按「未获取到学籍专业」失败；掩码手机号相同或为空都不改变结论
OK 未登录硬门：0 次网络请求直接拒绝，不读任何缓存学籍
OK 兜底层：附件标签不含专业名时仍能发现候选，不会因专业过滤全部落空
OK 可缺字段：PDF 没有「20xx版」时回退「版本未标注」，流程不中断
OK 换号：头卡显示当前会话的「网络工程 / 2023级」，与存储里的旧值无关
OK 其他专业：优先层计数 0，兜底层接手；页面会显示「附件未按专业匹配，请核对原文」
OK 失败分支：无候选 / 无课程表 / 页数超限 均保留 v5.1.1 原文
```

覆盖方式：

- 联合版本一致性：`tools/build_v2_0_1_44.py` 以 `0.1.43` 为源生成，生成后逐个比对 `academics`
  页面与 8 条成绩/学分流程，确认与 `0.1.43` 完全一致；`--from` 缺省会自动选最高基线。
- 真实执行器：整条 `loadPlanPdf` 走宿主正式运算符实现（`extract_links` →
  `request.urlVar` → `pdf_text` → `match_records` → `map_records` → `filter_list` →
  `count_list`/`credit_summary` → `extract.optional`），不是参考实现。
- 合成数据：4 页 Type0 + ToUnicode 合成 PDF（含学位课表头与 ★ 标记、重复行、总学时不一致行、
  英文名行）、含其他专业附件/iframe/object/非 PDF/通知链接的合成 HTML、`MemoryPluginStorage`
  里的合成 `plan_major`/`plan_grade`。全部由脚本现场生成，未使用真实账号、Cookie、课表或成绩。
