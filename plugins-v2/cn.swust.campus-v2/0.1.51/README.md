# 校本助手 v2（0.1.51）

- 基线：`0.1.50`（SDK digest `5dc85ac2f8a47bd78e30502cd0e728cca870afa805d3c87a13757825f3449ad7`）。
  本版只写 `0.1.51`，不改 `.48`/`.49`/`.50`。
- 生成：`python third_party/swust_plugins_repo/tools/build_v2_0_1_51.py`
  （本版只新增流程；若同目录存在 `patch_v2_0_1_51_views.py` 会带 `--target` 自动应用，
  没有则 `views.json` 逐字节复制 `0.1.50`）。
- 验证：`verify_v2_0_1_51_grade_filters.dart`。
- `hostRange`：`>=1.5.1 <2.0.0`（依赖 `filter_list.fields`/`optionalVars`/`trimVar`）。
- 页面接线契约：[UI_CONTRACT.md](UI_CONTRACT.md)（变量、调用时机、绑定、限制）。

## 0.1.51 改动：成绩筛选管线与分布联动（G-44 / G-45 / G-46）

新增流程 `setGradeFilters`，把 v5.1.1 `grades_page.dart` 的筛选顺序
「不及格 → 类型 → 关键词 → 排序」搬到 flow 侧，并让分布、计数、逐课说明跟随筛选结果：

| 段 | 步骤 | 规则 |
| --- | --- | --- |
| 1 不及格 | `sgfFailed` | `filter_list{field:"passed", equalsVar:"gradeFailValue", optionalVars:true}`；开关关闭时 `gradeFailValue=null`，该段自动跳过 |
| 2 类型 | `sgfTypeKind` + `sgfTypeName` | 两个互斥可选谓词：`fields:["courseType","nature"] + containsVar:"gradeTypeKindToken"`（必修/限选/任选）与 `field:"courseName" + containsVar:"gradeTypeNameToken"`（体育）；选体育时前者的 token 为空、选其余时后者为空，等价于「或」但不会把课名混进类型匹配 |
| 3 关键词 | `sgfQuery` | `filter_list{field:"courseName", containsVar:"gradeQuerySafe", trimVar:true, optionalVars:true}`；先 trim 再包含，空白关键词不生效 |
| 4 排序 | `sgfSortRows` | `sort_list{keys:[{fieldVar:"gradeSortField", order:"desc", kind:"number", missing:"last"}]}`；`gradeSort` 空串时字段名为空、该键跳过（稳定排序保持原序） |
| 5 联动 | `sgfAnalysis` / `sgfCount` | `grade_analysis` 取**排序后**的筛选结果产出 `anScopedBucket*` 与 `gradeExplanations`，`count_list` 产出 `gradeFilteredCount` |

- 输出变量名与 `.49` 视图一致：`anBucket90/80/70/60/Fail`、`anNonNumeric`、
  `gradeFilteredCount`、`gradeExplanations`，页面不需要改绑定就能随筛选刷新。
- **趋势不动**：`anTrend*`、`anCompare*` 仍由 `refreshAcademics`/`setGradeSemester`
  按全量 `grades` 计算。筛选只改「当期分布」，不会把其他学期从趋势里抹掉。
- **排序在流程内**：v5.1.1 的逐课口径是排序后 `filteredGrades.take(5)`，所以排序必须
  先于 `grade_analysis`。`gradeSort` 取 `credit`/`score`/`gpa` 时按对应数值降序、
  缺失值排最后；空串保持教务原序。分布桶与顺序无关，三档排序结果一致。
- 入参兜底：`gradeOnlyFailed`/`gradeType`/`gradeQuery`/`gradeSort` 缺失时按
  `false`/`全部`/空串/默认序处理，页面首次渲染不会因为变量还没写而失败。

## 与 v5.1.1 的口径对照

| 基准行为（`grades_page.dart`） | 本版实现 |
| --- | --- |
| `onlyFailed` 过滤 `!g.passed` | `filter_list passed == false` |
| `_matchType`：`'$courseType$nature'` 包含；`体育` 只看 `courseName` | `sgfTypeKind`（仅 `courseType+nature`）+ `sgfTypeName`（仅 `courseName`）两个互斥谓词 |
| 关键词 `courseName.toLowerCase().contains(query.trim().toLowerCase())` | `containsVar` + `trimVar`（中文无大小写差异） |
| 分布与逐课说明取 `filteredGrades`（排序后筛选结果） | `sgfSortRows` → `grade_analysis(input:"gradeFilteredRowsSorted")` |
| 排序：学分/成绩/绩点降序，null 按 0/-1/-1 参与比较 | `sort_list{fieldVar:"gradeSortField"}`，null 统一排最后 |
| 统计卡/试算取学期范围列表（不随类型/关键词变） | `stats*`/`sim*` 仍按 `gradesInScope`，本流程不改 |
| 趋势取全部成绩 | `anTrend*` 不参与本流程 |

**类型反例**（verifier 覆盖）：课名含「必修」但 `courseType+nature` 是任选 →
不会被「必修」命中；`courseType=体育` 但课名不含「体育」→ 不会被「体育」命中。

## 验证

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_51.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_51_grade_filters.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.51
dart run tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.51
```

2026-12-26 复跑：`verify_v2_0_1_51_grade_filters.dart` 九项全过
（声明/形状/中性态/只看不及格/类型四种/关键词/三段叠加/空结果/逐课说明）；
SDK 输出 `VALID ... version=0.1.51 digest=f554c43c9bceaf4ef7cf5d046af4886f50c31bef8f2b75602ffb34e01528eeb6`。

## 仍未覆盖

- 视图侧接线（collection 筛选状态 → 页面变量 → 触发 `setGradeFilters`）由页面编排负责；
  本版只保证流程与输出变量就绪。
- C-47 培养方案文本的专业名/年级断言仍未接进 flow（宿主 `containsVar` 已就绪）。
