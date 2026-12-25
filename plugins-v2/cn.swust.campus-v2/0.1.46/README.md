# 校本助手 v2（0.1.46）

- 基线：`0.1.45`（`digest=5bc0bc7d909c0a0b816228fc9be5016dc49a84a3abfe1ded25cd39324ffd940d`）。
- 生成：`python third_party/swust_plugins_repo/tools/build_v2_0_1_46.py`
  —— 默认强制应用 UI 视图补丁 `third_party/swust_plugins_repo/tools/patch_v2_0_1_46_views.py`，
  缺脚本直接失败，不会静默回退到基线视图；`--target` 约定由 UI 侧脚本负责。
- `hostRange` 提升到 `>=1.4.0 <2.0.0`：本版用到宿主 1.4.0 的 `grade_analysis`
  新输出（最近两学期对比、逐课计算口径）。

## 0.1.46 流程改动（只追加，不改既有步骤）

- `loadPlanPdf`：新增 `planPdfHasAny`（`planPdfCards` 或 `planPdfCourses` 任一非空为 true，
  两者皆空为 false）与 `planPdfCardsCount`（卡片条数），供培养方案页空态判定使用。
- `refreshAcademics`：`grade_analysis` 接出三组输出并 emit——
  - `gradeRecentComparison`（Map|null，`trend` 不足两学期时为 null）：
    `gpaLine`（形如 `2025-2026-2  3.06 → 2026-2027-1  2.88`）、`weightedLine`
    （`加权均分 80.3 → 82.1`）以及 `from*/to*` 原始数值与文本；
  - `hasGradeRecentComparison`（bool，视图 `when` 用）；
  - `gradeExplanations`（List，按输入顺序前 5 条，含 `courseName/credit/included/weight/explanation`）。

## 尚未在本版实现（不做近似）

- **C-41 学位课标记**：需要宿主 `degree_match`（按代码优先、名称回退打 `isDegree` 标记）。
  宿主 owner 已冻结该 op 契约，当前仍在接解析与执行；落地后在 0.1.47 接线，
  变量计划为 `degreeRows`（原行 + `isDegree`）与 `degreeCount`。
- **C-42 培养方案专业匹配**：同上，等宿主 `plan_lookup`
  （`matchedPlan`/`matchedPlanIndex`/`matchedPlanMajor`/`hasMatchedPlan`/`matchedDegreeCourses`）。
- **`planRequirements` 数值过滤**（`requiredCredit > 0`）：宿主 `filter_list` 没有数值区间条件，
  且 `grade_stats` 尚无 `requiredCredit` 输出，需宿主补齐后由视图或流程使用。

## 验证（本目录当前中间态）

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_46.py
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_46_inheritance.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.46
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_45_list_scope.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.46 --expect-version 0.1.46
dart run tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.46
```

当前结果（全部通过）：

- 继承验证：基线步骤全部保留且顺序不变，新增仅限下列追加步骤/流程。
- 真实执行器 `verify_v2_0_1_45_list_scope.dart … --expect-version 0.1.46`：11 项
  （含 0/1/2 学期对比行、切换学期后对比归零、`gradeExplanations`/`statsRequiredCredit`、
  首次进入 `refreshPlanState` 给出 `planPdfHasAny=false`）。
- UI 侧 `verify_v2_0_1_46_ui_views.dart`：9 项（含 G-26 两学期/一学期两态、空态路由、C-10 `passed` 绑定）。
- `plugin_sdk validate` → `VALID version=0.1.46 digest=c1a954afac2c594f042574fed182b4c978298c4290c359a6e5f403ac94871be0`。

新增本地动作 `refreshPlanState`（无网络、只读本地 `planCourses`）：`planPdfHasAny`
与 `planCourseCount`，用于页面首次进入时给出明确空态，不依赖 `loadPlanPdf` 成功，
也不清除已解析数据。G-26 的展示文案只走字符串 `gradeRecentGpaLine`/`gradeRecentWeightedLine`
（`""` 表示无对比），不 emit Map 型 `gradeRecentComparison`（null 会让 `emit` 失败）。

UI 侧正在修成绩页四个视图问题（重复「全部修读记录」、累计徽标独占一行、加权均分 `0.0` 应显示 `--`、
空成绩应优先显示原版空态），补丁更新后需重跑生成器，最终 digest 会随视图变化。

## 边界

- 未签名、未进 `catalog.json`、未装设备；设备上的插件仍是 `0.1.34`。
- `G-26` 的对比文案由宿主 `recentComparison` 直接给出，插件只做透传，
  文案口径（两个空格、`→`、`加权均分` 前缀）以宿主输出为准。
