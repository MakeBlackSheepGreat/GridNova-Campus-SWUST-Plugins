# 0.1.52

从 `0.1.51` 派生，只改声明式后端（`flows.json`）与验证器；`views.json` 由
`tools/patch_v2_0_1_52_views.py` 负责，未提供补丁时逐字节复制基线。

## 本轮修复

### 培养方案（`refreshPlanState` / `loadPlanPdf`）

- 分组排序改为只按 `semesterSort52` 升序做稳定排序，同学期保留 PDF / 快照的
  原始行序。基准 `plan_page.dart` 的 `_SemesterBlock` 用 `groups` 的插入序，
  旧版按 `courseName48` 升序会把「大学英语」排到「高等数学」后面。
- 行内新增去尾零文本：`creditText52`（组内首行学分）、`creditSumText52`、
  `hoursSumText52`；宿主 `group_rows` 只给 double，视图直接渲染会出「3.0」。
- 重复组口径：`groupCount52`、`needsReview52`、`reviewText52`（「待核对」）、
  `rawCountText52`（「原表 N 条」）、`courseDetailText52`
  （「原表 N 条 · 合计 X 学分（Y 学时）」）、`courseDetailNoHoursText52`、
  `hasHours52`。
- 头卡标量 `planIssueText` / `planFetchedAtText` / `planCollegeText` /
  `planVersionText` 先 `default_var` 兜成恒 `String`，视图用 `varNotEquals ""`
  即可不渲染空壳。
- `loadPlanPdf` 的 `group_rows` 补 `hours → hoursSum`，与快照口径一致。

### 考试（`refreshAcademics`）

四个分组 `examOngoing` / `examUpcoming` / `examPending` / `examFinished`
经 `map_records` 重写后仍按原名 emit，行内保留
`courseName`/`dateShort`/`dateFull`/`dateIso`/`weekdayName`/`weekText`/
`semesterName`/`semesterId`/`id`/`startTime`/`endTime`/`examBatch`/
`location`/`seatNo`/`phase`/`phaseLabel`/`isNext`/`timeRange`/
`locationLine`/`dayText`/`countdownText`/`startsAtIso`，并新增：

| 字段 | 类型 | 语义 |
| --- | --- | --- |
| `examBatchText52` | String | 批次，缺省 `""` |
| `locationText52` | String | 原始地点，缺省 `""`；地点行守卫用它 |
| `placeLineText52` | String | `locationLine` 原文；无地点时可能是「座位 X」，须配 `locationText52` 判空 |
| `dayTone52` | String | `dayText` 为「进行中/今天/1..3 天后」给 `warning`，其余 `neutral` |
| `startMark52` | String | 非空 = 有有效开始时刻 |
| `endMark52` | String | 非空 = 开始与结束时刻都有效（三分支时间文案互斥用） |

`dayText` 在 pending / finished 上为空，视图用 `when dayText varNotEquals ""`
即可去掉空角标。

### 学分（`refreshCredit`）

- `generalAllSatisfied`（bool）与 `generalUnmetCount`（int）：三项通识要求
  `satisfied` 全部为真时给 `true`。
- 要求行新增 `earnedCreditText52` / `requiredCreditText52`，与
  `earnedCreditText48` 并存，缺失给 `—`。

## 宿主限制（本版未绕过）

- `group_rows` 只保留首行，没有字符串 join，重复组给的是合计口径，
  逐条「A 学分、B 学分」清单需要改宿主 `row_metrics.group_rows`。
- `groupedCollection` 组头 `count` 取合并后行数、`sum` 固定
  `toStringAsFixed(1)`（14 学分显示「14.0」），且分组数 > 1 时必有
  「全部学期」chip 行；改用 `collection` 平铺可绕开。
- `map_records.field.map` 与 `map_value.values` 不接受空字符串键，因此
  「空/非空」只能用非空哨兵字符串或 `default_var` 兜底，不能直接产出 bool。

## 验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_52.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_52_flows.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.52
```

`verify_v2_0_1_52_flows.dart` 覆盖：同学期原序、学分/学时去尾零、重复组明细
与待核对、头卡空值兜底、PDF 生成链字段一致、考试角标与时间哨兵、通识满足
布尔，以及 34 条 flow 的全量解析。
