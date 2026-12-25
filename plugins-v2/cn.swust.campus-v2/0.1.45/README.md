# 校本助手 v2（0.1.45）

- 基线：`0.1.44`（培养方案 PDF 解析 + 学籍身份口径）。由
  `tools/build_v2_0_1_45.py --from 0.1.44` 生成；`0.1.43`/`0.1.44` 只读，不改动。
- `hostRange` 提升到 `>=1.3.0 <2.0.0`：本版用到宿主协议 `1.3.0` 的 `sort_list`、
  `filter_list` 的日期窗口（`afterVar`/`beforeVar`/`inclusive`）。
- 三份 JSON 由生成器产出；`views.json` **逐字节复制自基线**，视图改动由 UI 侧用独立
  补丁脚本维护（不要在本脚本里改视图）。`README.md` 为手写文档，不在生成范围内。
- `.44` 的运营行为全部原样继承：`assert(authenticated=="1")` 硬门、**学籍只取当前会话**
  （不落盘 `plan_account`，也不读写 `plan_major`/`plan_grade`，只在 `loginWithSms`/`signOut`
  里 `storage_remove` 清 0.1.41–0.1.43 残留）、`extract_links.majorFilter.major` 用 `{{planMajorText}}`。

## 0.1.45 改动（后端流程）

### 1. 考试：完整列表排序与 21 天窗口（E-34、E-37）

- `refreshAcademics` 的 `ex`（`exam_overview`）增加 `saveAllAs: "examsInScope"`，取得
  当前学期范围内的完整考试行（含 `phase`、`startsAtIso` 等展示字段）。
- `examSorted`（`sort_list`）：`keys:[{field:"startsAtIso", order:"asc", missing:"last",
  kind:"dateTime"}]`，对应 v5.1.1 `exams` 的「按开始时间升序、时间待定排最后」。
- `examWindowNow` / `examWindowLimit`（`date_math`，后者 `offsetDays: 21`）→
  `examWindowInRange`（`filter_list`，`afterVar`/`beforeVar` + `inclusive:false`）：
  v5.1.1 `upcomingExamsAt` 用的是严格 `isAfter(now)` 与 `isBefore(now+21d)`，因此必须开区间。
- `examWindowOngoing`（`filter_list`，`phase == ongoing`）→ `append_list` 合并 →
  `examWindow`（`sort_list` 升序）→ `examWindowCount`（`count_list`）。
- 新输出：`examsSorted`、`examUpcoming21`、`examUpcoming21Count`。

### 2. 校历日程：ISO 原文拆成展示口径（L-19、L-20 的流程侧）

- `refreshCalendar` 在 `holiday_overview` 之后新增 `agendaRows`（`map_records`），输入仍是
  宿主注入的 `calendarEvents`，输出 `calendarAgenda`，每行字段：
  `id`、`title`、`month`、`day`、`dayText`（`M/D`，去前导零）、`startHm`、`endHm`（`HH:mm`）、
  `location`、`reminderMinutes`（int，可空）、`relatedExamId`、`examMissing`。
- 视图直接绑定这些字段后不再显示 `2026-12-06T09:00:00.000` 这类原文；`calendarEvents`
  绑定保持原样，旧视图不受影响。提醒文案的四分支（准时/分钟/小时/NhMm）仍未做，
  `reminderMinutes` 先给数值，留给视图或后续版本。

## 明确没有重复实现的部分

- **G-18 学期范围失效回退**：`exam_overview` 已经在 `scope` 不在「有数据的学期」里时回退
  `''`；本版不再加 `fallback_value`，只用合成回归固定该行为。
- **G-58 有成绩学期倒序**：`exam_overview` 的 `semesterOptions` 已按学期 `startDate` 倒序
  且只含出现过的学期；成绩流程再用 `filter_list` 去掉空值并补「全部修读记录」。
- **E-36 全局非空**：`exam_overview.hasAnyExam` 直接输出，无需 `count_list`。

## 生成与验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_45.py --from 0.1.44
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_45_list_scope.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.45
dart run tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.45
```

本目录当前的合成验证输出（合成学期/成绩/考试/日程，不触网、不读真实数据）：

```text
OK 声明：版本 0.1.45、hostRange 1.3.0、三项能力已登记
OK 流程形状：E-34/E-37 用 sort_list + 日期窗口，范围回退仍由 exam_overview 承担
OK G-18/G-58：失效范围回退「全部」，下拉只含有成绩的学期并按开学日倒序
OK E-34：考试按开始时间升序，时间待定排最后
OK E-37：21 天窗口按严格边界（22 天外与时间待定被排除），进行中并入后升序
OK E-36：hasAnyExam 与 21 天窗口在无考试时均为空/假
OK G-18：setGradeSemester 有效范围保留、失效范围回退全部
OK 校历日程：ISO 时间拆成 dayText/startHm/endHm，视图无需再解析原文
```

`dart run tool/plugin_sdk.dart validate .../0.1.45`：
`VALID plugin=cn.swust.campus-v2 version=0.1.45 digest=99f2278df844a6e9a90a8b276dd1243c2d31792adc88d47a2a4f581b3bcf15d9`。

## 边界与后续

- 未签名、未进 `catalog.json`、未装设备；`views.json` 仍等于 `0.1.44` 基线，视图接线由
  UI 侧补丁脚本完成后再出最终制品 digest。
- `0.1.43` 的学期下拉还在收口；`0.1.44` 会从最终 `0.1.43` 重生成，届时重跑本生成器
  （`--from 0.1.44`）即可吸收，无需改脚本。
- 21 天窗口作用于当前 `examSemesterScope` 范围内的考试，不等同于 v5.1.1「活动学期」口径，
  差异已在矩阵 E-37 行记录。

## 历史中间态（已作废，仅留过程说明）

> 以下 digest 与「未接视图」结论都是 `.45` 迭代过程中的中间态，**不再有效**：
> `c27eb147`、`217eb8f2`、`09c1cc06`、`627d4d71`、`922d03bb`、`1d4d0e0b`、`b6a76aa5`。
> 有效结论只有一处，见下节「最终链」。

- 生成器为适配新版 `.43`/`.44` 加了三处兼容（行为不变、不放松验证）：
  1. **feature 前缀改写**：`.43` 把「成绩与考试主页（v2 重制）」扩写成「…含学期范围选择与累计徽标」，
     生成器按前缀 `成绩与考试主页` 改写，并自检两条必需条目存在，缺一即失败。
  2. **`set` 列表别名改写**：新版 `.43`/`.44` 用 `{"op":"set","value":"{{g43ScopedRaw}}"}` 给列表起别名，
     宿主 `set` 模板只接受标量（会报 `FLOW_TEMPLATE_TYPE`），生成器等价改写成 `append_list` 单输入复制。
  3. `views.json` 默认逐字节复制基线，视图改动只走 `--views-patch`。
- 三处考试归一化（`mapExamsRaw`×2、`mapMatrixExams`）补 `examBatch` 透传（E-30）。
- 复验方法（数值以「最终链」为准）：`verify_v2_0_1_45_list_scope.dart` 9/9；`.44` 的验证器对 `.45` 9/9。

## 最终链（唯一有效结论，2026-12-26）

- 基线：`0.1.44` = `9226cdeee50d80c818985918bfcb18fc63698f6401445c9dfaba14a5786a29fc`
  （由最终 `0.1.43` = `3a4c8e7b740fb67b5b7de297e73f7ef620d0f0690f9030ce972a53c522f57efa` 派生）；
  该版学籍只取当前会话——无 `plan_account`、不读写 `plan_major`/`plan_grade`，只在登录/退出时清理旧残留。
- 构建：`python third_party/swust_plugins_repo/tools/build_v2_0_1_45.py --from 0.1.44 --views-patch third_party/swust_plugins_repo/tools/patch_v2_0_1_45_views.py`，
  重复执行 digest 不变（幂等已验）。
- 视图补丁只改 `academics`（`examsSorted`/`examUpcoming21` 面板）与 `calendar`（`calendarAgenda` 字段），
  其余页面逐字节等于 `.44`。
- **本目录唯一有效制品**：`VALID version=0.1.45 digest=5bc0bc7d909c0a0b816228fc9be5016dc49a84a3abfe1ded25cd39324ffd940d`
  （`574be79` 的生成器已含 `sortDate`；`bac161eb`/`b6a76aa5` 都是更早的中间态测试包，已作废）。
- 验证输出：`verify_v2_0_1_45_list_scope.dart` 9/9；`.44` 的 `verify_v2_0_1_44_plan_pdf_records.dart` 对 `.45` 9/9。
- `G-26`「最近两学期对比」单列：宿主没有「按索引取列表尾两项」的 op，流程侧无法安全派生。
