# 西南科技大学校本助手 v2（0.1.13）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；依赖 `data.read` 只读课表快照。
- 0.1.12 已有：页面 `onLoad` 自动执行 `refreshAcademics`（grade_stats / grade_analysis / credit_summary），总览 3.37/80.3/3.29 与 37.0/54.0，成绩分析 `bars` + 趋势列表，试算 `dialog`。
- 0.1.13 新增：
  - 考试分段接 `exam_overview`：最近一场考试卡（倒计时「还有 12 小时」、课程、日期时间地点座位、学期周次）、「即将开始 / 时间待确认 / 已结束」分组计数与列表（`examUpcoming/examPending/examFinished` collection，行模板含日期、星期、周次、时间、地点座位与「N 天后」徽标）。
  - 成绩隐藏开关：`toggle` 节点（隐藏成绩/显示成绩）切换后隐藏总览指标、学分进度与成绩明细，显示「绩点、均分和成绩已隐藏」「成绩明细已隐藏」。
  - 试算弹窗：`gpaTrial` 增加 `trialDone` 输出，结果区仅在计算后显示，点击计算前只显示三个输入字段。
- 仍为草稿：未进入官方 catalog；只看不及格筛选、行卡片密度、完整学分页、综合页与认证同步流程待后续版本。
