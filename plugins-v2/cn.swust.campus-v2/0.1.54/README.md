# 0.1.54

从 `0.1.53` 链式派生：`flows` 复制 `0.1.53` 并新增独立流程 `gradeInsights`，
既有 flow 逐字节不变；`views.json` 取自 `0.1.52`，因此后续补齐的 .52 UI
补丁会在重跑生成器时自动继承。`hostRange` 下限随宿主协议升到 `1.6.0`。

## 对应矩阵

成绩模块（A2）的数据面：G-39（试算结果原文）、G-41（有效成绩样本口径），
并一次性复用宿主已具备的 G-12/G-13/G-14（累计/必修/加权文本）、
G-21/G-22（五档分布与非数值数）、G-25/G-26/G-28（学期趋势与最近对比）、
G-27/G-29/G-30/G-31（逐课口径）。

## 流程

`gradeInsights` 输入 `grades`、`targetGpa`、`projectedCredits`、`projectedScore`
（缺省 3.50 / 3 / 85，与 v5.1.1 弹窗一致），输出：

| 变量 | 语义 |
| --- | --- |
| `insightsProjectedGpaText` / `insightsRequiredScoreText` / `insightsReachableText` | 试算绩点 2 位 / 所需分数 1 位或「不可达」/「可达・不可达」 |
| `insightsSampleCount` | 有效成绩门数：`credit > 0` 且有分数或教务绩点 |
| `insightsProjectedLine` | 「试算后绩点 X.XX」 |
| `insightsReachLine` | 「达到目标约需 X.X 分（按当前 N 门有效成绩计算）」 |
| `insightsUnreachableLine` | 「按输入学分计算，目标超过五分制上限」 |
| `insightsGpaText` / `insightsWeightedText` | 累计绩点 2 位 / 加权均分 1 位 |
| `insightsRequiredGpaText` / `insightsRequiredCredit` | 必修绩点 2 位 / 必修学分 |
| `insightsTotalCreditText` / `insightsEarnedCreditText` | 需修 / 已修 1 位小数 |
| `insightsFailedCount` / `insightsCourseCount` | 失败数 / 课程数 |
| `insightsBucket90/80/70/60/Fail`、`insightsNonNumeric` | 五档分布与非数值数 |
| `insightsTrend` / `insightsTrendCount` | 每学期 `semesterId/count/creditText/gpaText/weightedAverageText` |
| `insightsHasRecentComparison` / `insightsRecentGpaLine` / `insightsRecentWeightedLine` | 最近两学期对比开关与两行原文（无对比时为空串） |
| `insightsExplanations` | 前 5 门逐课口径（零学分 / 文字成绩 / 低于 60 / 原始绩点 / 公式换算） |

实现要点：

- 试算基点取 `grade_stats` 的 `simGpa`/`simCredits`（仅 `credit > 0` 且
  有分数或绩点），与基准 `simulateGpa` 的 `included` 集合一致；
- 有效门数用 `filter_list` 两步现算：`credit` 正则排除 0/0.0，再对
  `fields: ["score","gradePoint"]` 做 `notEmpty`，避免把两条 OR 重复计数；
- 不 emit 可能为 null 的 `recentComparison` 本身，只给开关与已格式化行，
  防止宿主 `emit` 对 null 抛 `FLOW_VARIABLE_MISSING`。

## 验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_54.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_54_flows.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.54 `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.53 `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.52
```

覆盖：7 条 v5.1.1 试算向量与三条文案、有效门数口径、累计/必修/加权文本、
五档分布、两学期趋势与最近对比行、逐课口径三分支、越界参数错误码、
flows 与 `0.1.53` 完全一致、views 与 `0.1.52` 逐字节一致。
