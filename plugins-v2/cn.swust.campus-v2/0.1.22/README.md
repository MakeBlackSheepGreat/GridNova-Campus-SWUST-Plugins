# 西南科技大学校本助手 v2（0.1.22）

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
- 0.1.17 新增：
  - 学分修读进度页重做：页面 `onLoad` 执行 `refreshCredit`（`credit_summary` + `match_requirements`），总览显示「37.0 / 54.0、68.5%、必修 30.5 / 43.5、选修 6.5 / 10.5、在修 7.0、还差 17.0」；通识选修区显示各项（国家安全教育 1/1、美育通识课 0/2、其他任选通识课 7/2 及命中课程）与说明；教务培养方案要求区以 `planRequirements` 列表展示；保留培养方案课程列表。
  - 「安排复习」对话框设置 `closeOnConfirm`，保存成功后自动关闭；新任务标题模板改为「复习{{nextExamCourse}}」（去掉多余空格）。
- 0.1.18 新增：
  - 校历页（`onLoad=refreshCalendar`）重做：学期列表（同步学期 + 内置校历合并、按开始日期倒序、标「当前」/「进行中」/「未同步 ·」副标题、查看按钮跳到开学月）、月历（`calendar` 节点，放假日期 danger 标记、今日高亮）、放假安排（未来假期 8 条，含“休”徽标、范围与天数）、我的日程。
  - `semester_overview` / `holiday_overview` 驱动；内置校历与节假日常量随插件打包（2026-2028）。
- 0.1.19：refreshCalendar 追加 emit holidays，修复学期「查看」按钮切换月份时 holiday_overview 缺少 holidays 变量的问题。
- 0.1.20 新增：
  - 综合页对齐 v5.1.1：学习区四个外链（新教务/老教务/实验教务/一站式大厅，link 节点打开外部浏览器、带「需校园网 / aTrust」徽标）、特色培养 2026 年创新实践班、校园班车两张卡片（首末班与班次数量）、校园电话 4 条、校园服务 4 条（图书馆/学生食堂/游泳池/师生综合服务大厅）。
  - 班车时刻页重建：两条线路的首末班、全部发车时刻与乘车说明。
- 0.1.21 新增：
  - 创新实践班对齐 v5.1.1：25 个班与 14 个依托单位完整数据迁入插件资产；按依托单位分组（班级数降序、同数按单位名升序、组内保持原序），搜索覆盖班名与正文，显示动态「N 个班 · M 个依托单位」统计和无匹配空态。
  - 招生简章入口改为卡片式外链；班级条目为原版圆角卡片（标题、两行摘要、右箭头）；点击携带班级名与段落数组进入详情页，详情按 v5.1.1 的小标题竖条/正文层级渲染，AppBar 标题为班级名并支持返回列表。
- 0.1.22 新增：
  - 综合页对齐 v5.1.1 管理入口：右上「管理综合页」按钮打开「管理综合页入口」对话框；五项入口支持左侧手柄拖动排序、图钉固定/取消固定、眼睛显示/隐藏、恢复默认、取消与保存。
  - 管理偏好经宿主 `storage.plugin` 写入插件命名空间（`hub_order`/`hub_pinned`/`hub_hidden`），页面 `onLoad=refreshHub` 读取并在重启后保留；固定项优先、隐藏项过滤、未保存改动不落盘。
  - 综合页改为 `managedSections` 动态区块：学习/特色培养/校园班车/校园电话/校园服务；顶部访问说明补充 wifi_off 图标与 warning 样式，页尾补公开信息说明卡，页面底色改回默认 surface。
- 仍为草稿：未进入官方 catalog；搜索/排序/类型筛选沿用 collection 能力；完整学分页、综合页与认证同步流程待后续版本。


