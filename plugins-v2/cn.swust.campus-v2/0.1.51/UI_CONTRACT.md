# 0.1.51 成绩筛选：页面接线契约

本文件只描述 flow 侧已经提供的东西，以及页面/宿主必须怎么调用。所有变量名、
步骤 id、输出名都以 `flows.json` 里的 `setGradeFilters` 为准。

## 1. 页面要写的三个变量

| 变量 | 类型 | 取值 | 说明 |
| --- | --- | --- | --- |
| `gradeOnlyFailed` | bool | `true` / `false` | 「只看不及格」开关 |
| `gradeType` | string | `全部` / `必修` / `限选` / `任选` / `体育` | 下拉选项；未知值按「全部」处理 |
| `gradeQuery` | string | 任意文本 | 关键词原样写入，流程内部 `trim()` 后再匹配 |
| `gradeSort` | string | `""` / `credit` / `score` / `gpa` | 空串=默认顺序（保持教务原始顺序），其余按数值降序 |

排序会影响「逐课口径前 5 条」（v5.1.1 是 `filteredGrades.take(5)`，取的是排序后的
`shown`），所以**排序变化也要重新调用** `setGradeFilters`；分布桶与排序无关，
不会因为排序改变。

## 2. 什么时候必须调用 `setGradeFilters`

以下任一变化后都要调用一次（同一个动作里写完变量再调用）：

1. `gradeOnlyFailed` 变化；
2. `gradeType` 变化；
3. `gradeQuery` 变化（建议 200–300ms debounce，避免每次按键都跑）；
4. `gradeSort` 变化（默认/学分/成绩/绩点）；
5. 学期变化：先跑 `setGradeSemester`，**再**跑 `setGradeFilters`。

第 5 条的顺序不能反：分析输入是 `gradeDegreeRows`，它由
`refreshAcademics` / `setGradeSemester` 在新学期范围确定后经 `degree_match`
重新生成再 `emit`。先跑筛选就会拿上一个学期的行。

## 3. 列表与分析绑定

- 成绩明细列表绑定 **`gradeFilteredRows`**（已经按 `gradeSort` 排好序；不要再按开关切到 `failedGrades`）。
  `failedGrades` 仍保留给「不及格」相关的旧卡片/文案，不要同时作为第二个明细列表，
  否则会出现 `.50` 上观察到的「明细 1 条、计数 8」。
- 分布条绑定 `anBucket90` / `anBucket80` / `anBucket70` / `anBucket60` /
  `anBucketFail` / `anNonNumeric`；标题条数绑定 `gradeFilteredCount`；
  逐课口径绑定 `gradeExplanations`。这些名字与 `.49` 视图一致，视图不需要改绑定。
- 趋势（`anTrend*`、`anCompare*`、`gradeRecentGpaLine` 等）由学期流程按全量
  `grades` 产出，**不要**改绑到筛选结果。
- 统计卡（`stats*`）与绩点试算（`sim*`）仍按学期范围，不随类型/关键词变化，
  与 v5.1.1 一致。

## 4. 流程保证

- 纯函数：`setGradeFilters` 不发网络、不写存储、不读本地文件，重复调用结果一致。
- 缺变量兜底：`gradeOnlyFailed` 缺省 `false`、`gradeType` 缺省 `全部`、
  `gradeQuery` 缺省空串，首帧不会失败。
- 空结果：`gradeFilteredCount=0`，六个桶全 0，`gradeExplanations=[]`。
- 行数上限：`filter_list` 与 `grade_analysis` 都按宿主既有上限（≤5000 行）。
- 逐课说明最多 5 条，顺序与筛选结果一致（对齐 v5.1.1 `filteredGrades.take(5)`）。

## 5. 与 v5.1.1 的差异（已知且接受）

- 类型匹配按 v5.1.1 `_matchType` 拆成两个互斥谓词：必修/限选/任选只看
  `courseType+nature`，体育只看 `courseName`。课名里带「必修」字样的任选课不会被
  「必修」命中；`courseType=体育` 但课名不含「体育」的课也不会被「体育」命中。
- 排序在流程里做（可变排序键），因为逐课口径的「前 5 条」依赖顺序；分页/滚动仍由
  视图负责。v5.1.1 里学分/成绩/绩点为 null 时分别按 0/-1/-1 参与比较，本版统一
  按「缺失值排最后」处理，所以缺学分课程在学分降序时不会再混进最前面。

## 6. 自验命令

```powershell
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_51_grade_filters.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.51
```

验证覆盖：中性态、只看不及格、四种类型、关键词去空白、三段叠加、空结果、
逐课说明来源、三种排序与「默认保持原序 + 分布不随排序变」，以及
「先 `setGradeSemester` 再筛选」时计数与明细都换成最新学期。
