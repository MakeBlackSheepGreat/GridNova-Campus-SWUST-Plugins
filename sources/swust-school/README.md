# swust-school 迁移源码

从主应用 `lib/school/` 迁出的学校档案与抽象层：

- `school.dart`：`SchoolProfile`、`SchoolRegistry`、学校联系人/班车/场馆/学分要求等类型的概念来源。
- `swust_school.dart`：`SwustSchool` 实现，含校名、CAS/教务/图书馆地址、校历/作息/节假日、通识学分要求、校内入口、电话与班车等。

当前为过渡归档：文件内的相对导入仍指向旧主应用结构，尚未改造成声明式插件运行时包；主应用已移除对这两个文件的引用，默认作息改为中心默认 `Schedule.defaults`，不再注册内置学校档案。后续接入宿主学校档案扩展点时再按新 SDK 重写。
