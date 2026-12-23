# 西南科技大学校本助手 v2（0.1.12）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；依赖 `data.read` 只读课表快照。
- 0.1.12：成绩页接入宿主新增通用动作与组件：
  - 页面 `onLoad` 自动执行 `refreshAcademics`：`grade_stats`（GPA / 加权均分 / 必修绩点 / 学分 / 试算输入）、`grade_analysis`（五档分布 + 非数值 + 学期趋势）、`credit_summary`（37.0/54.0 等学分进度）。
  - 总览面板改绑 `grade_stats` 文本输出；学分进度改绑 `credit_summary` 的 `creditRatio` 与 `{{creditPlanEarnedText}} / {{creditRequiredTotalText}}`。
  - 绩点试算改为 `dialog` 节点（字段 3.50/3/85，取消「关闭」、确认「计算」），确认后携带种子变量运行 `gpaTrial`，在弹窗内显示「试算后绩点」与「按输入学分计算，目标超过五分制上限」（不可达时）。
  - 成绩分析折叠区改用 `bars` 节点（90–100/80–89/70–79/60–69/0–59/非数值）与学期趋势 `collection`。
- 仍为草稿：未进入官方 catalog；考试分段、搜索/筛选/排序、完整学分页、综合页与认证同步流程待后续版本。
