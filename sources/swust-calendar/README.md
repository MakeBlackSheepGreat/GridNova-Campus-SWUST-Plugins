# swust-calendar 迁移源码

从主应用 `lib/core/campus_time.dart` 迁出的纯数据与规则：

- `campus_time_swust.dart`：西南科技大学 12 节默认作息来源数据、讲次分带 `swustBands`、已核实学期开学日 `swustCalendar` 与 `builtinTermOf`、法定节假日 `SwustHoliday/swustHolidays` 与 `holidayOf`。

主应用保留通用 `ClassSlot/ExamSlot/Schedule` 模型与中性默认表 `Schedule.defaults`；已移除上述西南科技大学专属数据、课表网格的节假日“休”标记以及遗留抓取器对 `builtinTermOf` 的依赖。原 `core_test.dart`/`regression_test.dart`/`robustness_test.dart` 中针对这些数据的专用测试已从主干移除，迁移到插件时可基于本文件重新建立。
