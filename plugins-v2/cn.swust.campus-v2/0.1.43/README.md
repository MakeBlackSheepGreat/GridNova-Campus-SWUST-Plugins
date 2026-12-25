# 校本助手 v2（0.1.43）

- 基线：不可变 `0.1.42`。生成器 `tools/build_v2_0_1_43.py` 只在内存完成全部转换与断言后写出 `manifest.json` / `flows.json` / `views.json`，不改历史目录、不改 `catalog.json`、不生成签名制品，也不覆盖本 README。
- `hostRange`：`>=1.3.0 <2.0.0`。本版不直接依赖 1.3.0 新算子，但下游 `.44/.45` 链路已按 1.3.0 统一对齐。
- 本版专注成绩页学期范围（G-08 / G-09 / G-17 / G-18 / G-58 / G-59 / G-60）；培养方案 `plan` 页与 `loadAcademicPlan` / `loadPlanPdf` 流程原样继承 `0.1.42`。

## 0.1.43 改动

### 1. 学期范围流程与持久化

- `refreshAcademics` 从插件存储 `grade_semester_scope` 读取持久化范围，调用 `exam_overview` 解析：
  - 下拉只包含**有成绩记录**的学期（`startDate` 倒序），首项固定 `value=""`、`label="全部修读记录"`（G-17 / G-58）；
  - 失效学期 id 自动回退空串（G-18）；
  - `saveAllAs` 直接产出当前范围集合 `gradesInScope`，`st` / `an` / `fg` 统计、趋势、不及格列表和成绩列表全部改吃 `gradesInScope`（G-59 / G-60）；
  - 额外解析并 emit `gradeSemesterLabel`（当前范围显示名，累计为「全部修读记录」，选中具体学期为学期名）。
- 新增 `setGradeSemester` 流程：先解析并回退非法范围，**先持久化再重算**当前范围的统计、趋势、不及格与列表并 emit。空字符串哨兵代表「全部修读记录」也会真实写入存储，不会被 `default_var` 误覆盖为旧学期。
- `signOut` 增加 `storage_remove grade_semester_scope`，退出登录清理成绩范围缓存。

### 2. 统计卡视图与空间利用率（G-08 / G-09 / G-17 / G-16）

- 标题区第一行：当前范围名 `{{gradeSemesterLabel}}` + **仅 `gradeSemesterScope == ""` 显示**的「累计」徽标（G-09）。
- 第二行紧凑并排：内嵌学期下拉（`type: select`，label「切换学期」，选中即触发 `setGradeSemester` 并自动收起、回显选中项，替代原 sheet 弹层与重复第二个 sheet）+ 原有「隐藏成绩」开关。
- 统计指标：
  - 平均学分绩点后缀说明 `/ 5.0`；
  - 加权平均分 `statsWeightedAverage == 0` 显示 `--`，非零显示 `statsWeightedText`；
  - 必修绩点 `statsRequiredGpa != 0` 时显示，避免无必修成绩时出现 `0.00` 误导。
- 学分进度条与「查看学分进度」均仅 `hasPlan == true` 时渲染（原位包装已有非空节点，不产生空 `children` 的 `when` 节点）；原整行大按钮压缩为轻量可点击行（`type: tap`），节省纵向空间。
- 成绩明细 `bind` 统一指向 `gradesInScope`（不及格分支绑定 `failedGrades`），空态文案「这个学期暂无成绩」；体育筛选按 `courseName` 包含「体育」匹配，排序补「默认顺序 / 按绩点」。

## 验证证据

```powershell
python third_party/swust_plugins_repo/tools/build_v2_0_1_43.py
dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.43
dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_43_grade_scope.dart third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.43
```

实测输出（真实执行器、纯合成数据、无网络请求）：

```text
VALID plugin=cn.swust.campus-v2 version=0.1.43 digest=...
OK 静态视图：G-08 内嵌下拉、G-09 累计徽标条件、G-17 首项语义与 hasPlan 非空包装
OK G-09/G-17/G-58：累计首项「全部修读记录」、仅含有成绩的学期且按开学日倒序
OK G-59/G-60：选学期后统计/趋势/不及格列表/成绩列表联动并持久化，重进保留
OK G-09 哨兵边界：从具体学期切回「全部」后持久化空串生效，不误用旧范围
OK G-18：持久化失效学期 id 自动回退「全部修读记录」
OK 退出清理：signOut 声明移除 grade_semester_scope
```

## 边界与未覆盖

- 下拉组件为宿主通用 `select`（圆角、菜单宽度和 offset 由宿主主题统一决定），与 v5.1.1 原生 PopupMenu 的 13/11 圆角像素值不同；「选中勾/加粗」由 Flutter 原生下拉选中态承担，未在条目内单独画勾。
- 未做模拟器或真机截图验收，未签名、未写入 `catalog.json`。
