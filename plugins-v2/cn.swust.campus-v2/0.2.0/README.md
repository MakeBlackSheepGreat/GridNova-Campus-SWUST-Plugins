# 西南科技大学校本助手 v2（0.2.0）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 适配对象：正方教学管理信息服务平台 jw-base 9.2.x（`https://jwxt.swust.edu.cn/jw-base/`，Vue3 SPA + 传统 `.html` JSON 端点）。
- 已用发布者密钥重新签名（`plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为 0.2.0 内容）；仍未进入正式 catalog，属于可离线导入的预览包。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；`settings.entry`：v2-auth-sync（登录与同步）。

## 登录方式（实测更正）

- 账号密码登录采用「RSA 加密 + 教学管理信息服务平台登录页表单提交」：`/api` 网关实测 404，`/api/authentication/token/login` 这条 token 登录通路不可用，插件不走 token 模式。
- 认证页文案：「教务账号密码登录（RSA 加密，走教学管理信息服务平台登录页）」，保留「需校园网 / aTrust」提示。
- 页面动作与 flow id 必须同名：`views.json` 的 `pages.auth.actions` 与登录按钮当前指向 `loginAndTimetable`（与 `flows.json` 现有 flow id 一致）。flows 若改名（例如改成 `loginAndFetch`），必须同步改这两处，否则按钮报 `FLOW_NOT_FOUND`。

## 字段映射（视图侧，按 spec/jwglxt-v9-api.md 字段表）

成绩 `grades` collection（view 字段 <- 正方字段）：

| view 字段 | 正方字段 | 说明 |
| --- | --- | --- |
| `courseName` | `kcmc` | 课程名，collection titleField |
| `credit` | `xf` | 学分 |
| `gradePoint` | `jd` | 绩点 |
| `scoreText` | `cj`（等级制为等级文本）/ `bfzcj` | 成绩展示文本 |
| `courseType` | `kcxzmc` | 课程性质 |
| `semesterName` | `xqmmc`（可含 `xnmmc` 学年） | 学期 |

考试 `exams` collection：`courseName`(`kcmc`)、`examName`(`ksmc`)、`examTime`(`kssj`)、`examRoom`(`jxdd`)、`seatNo`(`zwh`)；flows 同时额外输出 `examType`/`location`/`examTimeText`/`examDate`/`startTime`/`endTime` 供后续聚合使用。

> 视图字段名以 spec 字段表为准：本次改写时 `flows.json` 仍是旧版（无成绩/考试 `map_records` 的 saveAs）。若 flows 侧最终采用不同名称，请以 flows 的 saveAs 为准同步本文件。

## 本版页面变化

- 成绩页：`segmented` 双段（成绩 / 考试）。成绩卡保留绩点、加权均分、必修绩点、学分进度；列表改为新字段映射，支持按课程名/性质/学期搜索，排序为绩点、学分、学期、课程名。
- 考试页：列表改为 `courseName / examName / examTime / examRoom / seatNo`，排序改为考试时间、考场。
- 学分页：`/pyfa/*` 培养方案接口已下线（404「系统维护页面」），本页改为「培养方案模块已下线」说明卡 + 由成绩聚合的学分进度（`creditRate` / `creditProgressText` / `earnedCredit`），不再保留培养方案课程列表，避免误导。
- 认证页：文案改为 RSA 加密的教务账号密码登录，保留「需校园网 / aTrust」提示；抓取结果预览仍绑定 `courses` / `sessions`。

## 仍需验证（未在真机确认）

- `courseType`（`kcxzmc`）真实取值：列表筛选项仍写「必修/限选/任选/体育」，若真实值为「必修课」「专业选修课」这类带后缀文本，需按实际值校正筛选。
- `semesterName` 拼装规则与排序是否可读（是否包含学年前缀）。
- `examTime`（`kssj`）是否已是可直接展示的时间文本、`seatNo`（`zwh`）为空时的展示。
- 学分进度的分母来源：成绩聚合只有已获学分，`creditRate` 的分母需要计划学分，缺该字段时进度条只体现已获学分。
- 登录后 token/Cookie 的具体承载头，以及 `.html` 端点必须带 `Referer: https://jwxt.swust.edu.cn/jw-base/` 的行为。
- 重打包签名：改动 `views.json` 后 `plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为旧产物，发布前需重新 pack。

## 本地校验

```
dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0
```

0.2.0 实测输出：`VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=<sha256>`；另用 `DeclarativeViews.parse` 载入本目录 `views.json` 通过（10 个页面，`academics`→`gpaTrial`、`auth`→`loginAndTimetable` 两个动作均能在 `flows.json` 找到）。
