# 西南科技大学校本助手 v2（0.1.16）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；依赖 `data.read` 只读课表快照。
- 0.1.12：`onLoad` 自动 `refreshAcademics`（grade_stats / grade_analysis / credit_summary），总览与学分进度、分布 bars、趋势列表、试算 dialog。
- 0.1.13：考试分段接 `exam_overview`（最近一场卡 + 三组列表）、隐藏成绩开关、试算结果区 `trialDone` 门控。
- 0.1.14 新增：
  - 「只看不及格」开关：`filter_list` 生成 `failedGrades`，`onlyFailed` toggle 在两套成绩列表间切换（显示全部/只看不及格）。
  - 成绩行卡片改为原版样式：左侧课程名 + 「性质 · 学分 · 绩点」，右侧大号分数（`scoreDisplay`）。
- 0.1.15 新增：
  - 成绩行分数按 v5.1.1 区间着色：不及格 `danger`、≥85 `success`、≥70 `accent`、其余 `warning`（`styledText.color` 绑定 `scoreTone`）。
  - 行副标题改绑快照 `metaLine`（性质 · 学分 · 绩点），绩点为空时不再显示空的「绩点 」后缀。
- 0.1.16 新增（需宿主 1.0.0+ 提供 `data.write` 与日历桥）：
  - 清单新增 `data.write` 权限（安装/更新时由用户确认）。
  - 「最近一场考试」卡内展示复习任务列表（`reviewTasks`，来自 `filter_list` 按 `relatedExamId == nextExamId` 过滤 `calendarEvents`），每行含标题 · 开始时间与「删除」按钮（行内 seed 传 `eventId`）。
  - 「安排复习」对话框（日期 / 开始 / 结束三个字段）→ `addReview` 流程经 `calendar_add_event` 写入宿主日程；`removeReview` 流程经 `calendar_remove_event` 删除。
  - 动作完成后宿主自动重跑页面 `onLoad` 刷新，复习任务列表即时更新。
- 仍为草稿：未进入官方 catalog；搜索/排序/类型筛选沿用 collection 能力；完整学分页、综合页与认证同步流程待后续版本。
