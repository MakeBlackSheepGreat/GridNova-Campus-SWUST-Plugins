# 西南科技大学校本助手 v2（0.1.0-alpha.1）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 这是按 v5.1.1 原版 UI 重制的第一切片源码；尚未签名、未进入 catalog，不是可安装发布版。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）。
- 依赖 `data.read` 只读课表快照；成绩页已用 v2 `segmented`、`panel/warm`、`metric`、`progress`、`collapsible`、`list/card` 搭出 v5.1.1 成绩页结构。
- 仍待完成：真实计算目标绩点试算、搜索/筛选/排序、完整学分进度、考试切页、原版综合页全部卡片、认证与同步流程和打包签名。
