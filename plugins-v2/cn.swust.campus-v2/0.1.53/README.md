# 0.1.53

从 `0.1.52` 链式派生，只新增独立流程 `gradeScope`（成绩范围与统计），
其余 34 条 flow 与 `0.1.52` 完全一致；`views.json` 复制 `0.1.52`，
如存在 `tools/patch_v2_0_1_53_views.py` 则交给它改。

## 对应矩阵

成绩模块（A2）的数据面：G-17/G-18/G-58/G-59/G-60，以及 G-12/G-13/G-14
的展示文本。界面样式（G-52/G-56/G-57）与需要阈值着色的 G-55 色调仍由视图/
宿主负责。

## 流程

`gradeScope` 输入 `grades`、`semesters`、`gradeSemesterScope`，输出：

| 变量 | 语义 |
| --- | --- |
| `gradeScopeOptions` | 只含「有成绩记录」的学期，`startDate` 倒序，首项 `{"value":"","label":"全部修读记录"}` |
| `gradeScopeId` | 生效范围；选中学期不存在或无成绩时回退 `""` |
| `gradeScopeLabel` | 生效范围标题（`全部修读记录` 或学期名） |
| `gradeScopeRows` | 范围内成绩，保持宿主原始行序（默认排序即原列表） |
| `gradeScopeCount` / `gradeScopeFailedCount` | 范围内条数 / 不及格条数 |
| `gradeScopeGpaText` / `gradeScopeWeightedText` | 绩点 2 位 / 加权均分 1 位 |
| `gradeScopeRequiredGpaText` / `gradeScopeRequiredCredit` | 必修绩点 2 位 / 必修学分 |
| `gradeScopeTotalCreditText` / `gradeScopeEarnedCreditText` | 需修 / 已修，1 位小数 |
| `gradeScopeStatsFailedCount` / `gradeScopeCourseCount` | 统计口径失败数 / 课程数 |

实现要点：

- 学期选项由 `grades.semesterId` 反查 `semesters`（`filter_list.inFieldVar`），
  不再借 `exam_overview` 的考试分组顺序；
- 失效范围先与「全部」拼接再取第 0 项，空列表也能取到回退值；
- 范围过滤用 `optionalVars`，范围为空时谓词中性，保留全部记录（含无学期）；
- 统计交给宿主 `grade_stats`，文本格式与 v5.1.1 一致（绩点 2 位、均分 1 位）。

## 验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_53.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_53_flows.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.53 `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.52
```

覆盖：选项只含有成绩学期、首项文案、失效/未知范围回退、指定学期原序与统计
文本、空快照与缺变量不抛错、34 条既有 flow 与 `0.1.52` 完全一致。
