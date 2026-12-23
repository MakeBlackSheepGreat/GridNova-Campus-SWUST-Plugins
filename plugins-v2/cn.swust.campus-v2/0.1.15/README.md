# 西南科技大学校本助手 v2（0.1.15）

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
- 仍为草稿：未进入官方 catalog；搜索/排序/类型筛选沿用 collection 能力；完整学分页、综合页与认证同步流程待后续版本。
