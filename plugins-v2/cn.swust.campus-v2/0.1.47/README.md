# 校本助手 v2（0.1.47）

- 基线：`0.1.46`（`digest=c1a954afac2c594f042574fed182b4c978298c4290c359a6e5f403ac94871be0`）。
- 生成：`python third_party/swust_plugins_repo/tools/build_v2_0_1_47.py`
  —— 默认必须应用 `patch_v2_0_1_47_views.py`（缺脚本即失败，不回退基线视图）；
  生成器不硬绑主仓路径，宿主字段预检需要显式 `--host-root <主仓根>`，不传即打印「未校验」。
- `hostRange`：`>=1.4.0 <2.0.0`（`degree_match` 等 1.4.0 能力）。

## 0.1.47 改动：成绩行学位课标记（C-41）

- `refreshAcademics` 与 `setGradeSemester` 两处都在成绩范围确定后追加三步：
  1. `append_list` 兜底 → `planDegreeCoursesSafe`：`planDegreeCourses` 缺失或为空时为 `[]`；
  2. `degree_match(courses: gradesInScope, degreeCourses: planDegreeCoursesSafe)` →
     `gradeDegreeRows`（原行 + `isDegree`，字段与顺序不变）与 `gradeDegreeCount`；
  3. `degree_match(courses: failedGrades, …)` → **`failedGrades` 原名保留**，每行带 `isDegree`。
- 判定口径与 v5.1.1 `isDegreeCourse` 一致：名称去全部空白（含 U+3000）；双方课程号都非空时
  只比课程号，不等**不回退**名称；课程名为空或学位清单为空 → `false`。
- 本版**不改写 `planCourses`**，也不把 `planCourses` 当学位清单；不会用空/部分 PDF 结果覆盖
  正常教务课程表。

## 数据来源（重要边界）

- 只用宿主 `DataSnapshot` 已持久注入的可信字段：
  - `grades[*].courseCode`（成绩行课程号）；
  - `planDegreeCourses`（只读投影：当前保险库**旧方案** `LegacyVaultView.pdfPlan` 中的学位课，
    只含 `courseCode`/`courseName`，去重、≤2000）。
- **新版 PDF 解析出的学位标记仍未持久化**：`loadPlanPdf` 的 `planDegreeCourses` 只是该流程
  运行期变量，不会注入成绩页。因此在旧保险库没有方案 PDF 数据时，本版标记全为 `false` —— 这是
  如实行为；待宿主把新 PDF 的学位标记写回保险库后，本链路自动生效，无需改流程。

## 培养方案页 onLoad（C-34）

- 页面 `onLoad` 走本地无网络动作 `refreshPlanState`（`count_list` + `emit`），首次进入即给出
  明确的 `planPdfHasAny=false`/`planCourseCount`；`loadAcademicPlan`、`loadPlanPdf` 保留为
  用户点击入口（「读取教务课程表」「读取培养方案 PDF」），不再自动联网。

## 验证（本目录通过）

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_47.py --host-root .
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_47_degree.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.47
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_47_ui_views.dart `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.47
dart run tool/plugin_sdk.dart validate `
  third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.47
```

- `verify_v2_0_1_47_degree.dart`：6 项通过（声明、流程形状、真实路由、C-41 四类判定、
  缺 `planDegreeCourses` 兜底、`setGradeSemester` 口径一致）。
- `verify_v2_0_1_47_ui_views.dart`：5 项通过（schema、`gradeDegreeRows`/`failedGrades` 徽标、
  G-06 空态、C-34 onLoad 与手动按钮、`refreshPlanState` 三态且 0 次网络调用）。
- `plugin_sdk validate` → `VALID version=0.1.47 digest=ef28c08a796dcfeaa04724f4767dbb6860c21d00e4d8659642edc128b66ba066`。

## 边界

- 本目录未做正式签名、未上架；隔离验收以主仓验收记录为准（此处不单独声明设备安装状态）。
- C-42 `planFor` 在 v5.1.1 无 UI 调用点，本版按 owner 决定只保留宿主 `plan_lookup` 能力，不接线。
