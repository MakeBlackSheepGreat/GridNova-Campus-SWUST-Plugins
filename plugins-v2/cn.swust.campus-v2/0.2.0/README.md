# 西南科技大学校本助手 v2（0.2.0）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 适配对象：正方教学管理信息服务平台 jw-base 9.2.x（`https://jwxt.swust.edu.cn/jw-base/`，Vue3 SPA + 传统 `.html` JSON 端点）。
- 已用发布者密钥重新签名（`plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为 0.2.0 内容）；仍未进入正式 catalog，属于可离线导入的预览包。
- 权限：`data.read`、`storage.plugin`、`network.request`（`https://jwxt.swust.edu.cn`）、`session.import`（同源，仅用于导入统一身份认证会话 Cookie）。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；`settings.entry`：v2-auth-sync（登录与同步）。

## 登录方式（统一身份认证 + Cookie）

- 插件不收集账号密码：教务走统一身份认证，插件只导入用户在应用内浏览器完成认证后的 `https://jwxt.swust.edu.cn` 会话 Cookie，对应权限 `{"capability":"session.import","origins":["https://jwxt.swust.edu.cn"]}`。
- 认证入口由清单声明：`authEntry` = `https://cas.swust.edu.cn/authserver/login?service=https%3A%2F%2Fjwxt.swust.edu.cn%2Fsso%2Fzfiotlogin`（宿主不内置学校域名；缺省时回落到 `session.import` 第一个源的根路径）。只接受不带用户信息与片段的 HTTPS 地址。
- flow 第一步是会话探测：`GET /xbsy/xbsy_cxGrxx.html`（`responseType: text`、`onHttpError: continue`），响应命中 `"code":"0"` 视为已登录（`sessionAlive` = true）。
- 探测未命中时由 `sessionRequired` 这条 `assert`（`equals: true`、`errorKind: needsLogin`）中断本轮，提示「请先在应用内完成统一身份认证登录，再回来重试」；宿主据此把失败映射成「需要重新登录」，而不是普通同步失败。
- 历史：0.2.0 早期版本走「RSA 加密密码 + `login_slogin` 表单提交」，在统一身份认证前置后不可用；相关步骤（`yhm`/`mm` 表单、`login_getPublicKey`、`rsa_pkcs1_v1_5`、`captcha`、验证码断言）已全部删除，`flows.json` 中不再有 `prompt` / `captcha` / `crypto` 登录步骤。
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

教学评价 `evaluations` collection：

| view 字段 | 正方字段 | 说明 |
| --- | --- | --- |
| `courseName` | `kcmc` | 课程名，collection titleField |
| `courseCode` | `kch_id` | 课程号 |
| `teacher` | `jsxm` | 教师；该字段整行为空时用 `jzgmc`（教职工名）回退补齐 |
| `className` | `jxbmc` | 教学班 |
| `location` | `jxdd` | 教学地点（实测 19 条里 4 条为空） |
| `classTime` | `sksj` | 上课时间（同上 4 条为空） |
| `weeks` | `zcmc` | 周次文本 |
| `rating` | `bfzpf` | 评分（数字） |
| `statusText` | `tjztmc` | 提交状态文本 |
| `statusCode` | `pjzt` | 评价状态码转文本，`0` = 未评 |
| `college` | `jgmc` | 开课学院 |
| `semesterId` | `xnm` + `xqm` | 与成绩/考试同一套推导：`{{yearStart}}-{{yearEnd}}-{{termIndex}}` |

`teacher` 的回退不是单字段能表达的（`map_records` 的 field 只能声明一条 `path`），因此 flows 里用两次 `map_records` 实现：`mapEvaluations` 取 `jsxm`，`mapEvaluationsTeacherFallback` 取 `jzgmc`，再用 `filterEvaluationTeacher` / `filterEvaluationTeacherMissing` 把「有教师」和「教师为空」拆开，`pickEvaluationFallbackRows` 只从回退表里取缺失行（按 `id` 匹配），`mergeEvaluations` 用 `append_list` 合并，最后 `filterEvaluationName` 丢掉课程名为空的行。

学籍与当前学期（`buildProfile` 的 `profile` 输出，同时逐个扁平 emit 一份，供视图直接 `{field: ...}` 绑定）：

| view 字段 | 正方字段（`/xbsy/xbsy_cxGrxx.html` 的 data） | 说明 |
| --- | --- | --- |
| `studentName` | `xm` | 姓名 |
| `studentNo` | `yhm` | 用户名 / 学号 |
| `grade` | `njmc` | 年级 |
| `college` | `jgmc` | 学院 |
| `major` | `zymc` | 专业 |
| `schoolName` | `xxmc` | 学校 |
| `termYear` | `xnmc` | 当前学年名（注意：与 `termXnm` 的学年代码不是同一个值） |
| `termName` | `xqmc` | 当前学期名 |

`profile` 里同时写一份 `name` 别名（=`studentName`，即 `xm`）：宿主 `declarative_import` 解析 `StudentProfile` 时读的键是 `name` / `studentNo` / `college` / `major` / `grade`，只写 `studentName` 的话应用侧学籍会是空。

手机号 `sjhm` 明确不抓取、不输出。`buildProfile.termYear` 在本版改为 `xnmc`（原为 `termXnm` 的学年代码）；`semesterId` / `termCode` / `termSource` 等既有键的计算方式未变。

## 可抓取数据清单

| 数据 | 出处（请求） | 落地字段 | 状态 |
| --- | --- | --- | --- |
| 成绩 | `POST /cjcx/cjcx_cxXsgrcj.html?doType=query` | `grades` | 可用 |
| 考试 | `POST /kwgl/kscx_cxXsksxxIndex.html?doType=query` | `exams` | 可用 |
| 课表 | `POST /kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151` | `courses` / `sessions` | 可用 |
| 个人信息 / 当前学期 | `GET /xbsy/xbsy_cxGrxx.html` | `profile` + 扁平学籍字段 | 可用 |
| 教学评价 | `POST /xspjgl/xspj_cxXspjIndex.html?doType=query&gnmkdm=N401605&layout=default` | `evaluations` / `evaluationCount` | 可用（实测 200 JSON，19 条） |
| 培养方案 | `/pyfa/*` | 无 | **不可用**：接口已下线（404「系统维护页面」），学分页只保留由成绩聚合的进度 |

所有 `.html` 端点都要带 `Referer: https://jwxt.swust.edu.cn/jw-base/`；请求前必须先有统一身份认证会话 Cookie。

### 原版页面深链（供后续做跳转用）

| 页面 | 深链 |
| --- | --- |
| 成绩 | `/cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005` |
| 考试 | `/kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105` |
| 个人课表 | `/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151` |
| 周次课表 | `/kbcx/xskbcxZccx_cxXskbcxIndex.html?gnmkdm=N2154` |
| 学籍信息 | `/xsxxxggl/xsgrxxwh_cxXsGrxx.html?gnmkdm=N100801` |
| 学业情况 | `/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515` |
| 学分绩点 | `/design/viewFunc_cxDesignFuncPageIndex.html?gnmkdm=N3050199` |
| 选课 | `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512` |
| 教学评价 | `/xspjgl/xspj_cxXspjIndex.html?doType=details&gnmkdm=N401605` |
| 毕业设计选题 | `/xsbysjgl/xsxt_cxXsxt.html?gnmkdm=N532530` |

深链都是相对 `https://jwxt.swust.edu.cn` 的站内路径；跳转时同样需要已登录会话，且 `gnmkdm` 参数不能省。

## 本版页面变化

- 成绩页：`segmented` 由两段扩到三段（成绩 / 考试 / 评价）。索引固定为 成绩=0、考试=1、评价=2，既有两段内容未改动；新增 `when equals=2` 分支，内含暖色「教学评价」面板（`evaluationCount` + 「评价状态以教务为准」）与 `evaluationsList` 列表（空态「暂无评价数据」，按课程名 / 评分排序，条目展示课程名、状态徽标、教师、教学班、评分）。
- 成绩卡保留绩点、加权均分、必修绩点、学分进度；成绩列表支持按课程名/性质/学期搜索，排序为绩点、学分、学期、课程名。
- 考试页：列表改为 `courseName / examName / examTime / examRoom / seatNo`，排序改为考试时间、考场。
- 综合页：顶部新增轻量「我的学籍」面板（学院 / 专业 / 年级 + 学年学期说明行），数据全部走 `{field: ...}` 绑定，缺值时渲染为空文本而不是报错。
- 学分页：`/pyfa/*` 培养方案接口已下线（404「系统维护页面」），本页改为「培养方案模块已下线」说明卡 + 由成绩聚合的学分进度（`creditRate` / `creditProgressText` / `earnedCredit`），不再保留培养方案课程列表，避免误导。
- 认证页：改为统一身份认证会话导入（在应用内浏览器完成认证后回来重试），不再有账号密码表单；保留「需校园网 / aTrust」提示；抓取结果预览仍绑定 `courses` / `sessions`。
- 本版同时修复一处既有缺陷：`mapSemesters` 的 `input` 原写成了步骤 id `semesterRows`，而 `group_rows` 的输出变量是 `semesters`，导致整条 `loginAndTimetable` 在学期聚合处报 `FLOW_VARIABLE_MISSING`；现改为 `semesters`。

## 仍需验证（未在真机确认）

- `courseType`（`kcxzmc`）真实取值：列表筛选项仍写「必修/限选/任选/体育」，若真实值为「必修课」「专业选修课」这类带后缀文本，需按实际值校正筛选。
- `semesterName` 拼装规则与排序是否可读（是否包含学年前缀）。
- `examTime`（`kssj`）是否已是可直接展示的时间文本、`seatNo`（`zwh`）为空时的展示。
- 学分进度的分母来源：成绩聚合只有已获学分，`creditRate` 的分母需要计划学分，缺该字段时进度条只体现已获学分。
- 教学评价：`pjzt` 的真实取值集合（当前按 `0` = 未评、其余按文本原样展示），以及 `bfzpf` 是「评分」还是「评分分值上限」；`jxdd` / `sksj` 为空时列表只留课程名与状态。
- 学籍正则：`xm` / `yhm` / `njmc` / `jgmc` / `zymc` / `xxmc` / `xnmc` / `xqmc` 用 `[,{]\s*"key"\s*:\s*"(值)"` 从 `/xbsy/xbsy_cxGrxx.html` 的 JSON 文本里提取，需真机确认字段都在同一层 `data` 对象里、且值不是 HTML 实体。
- 导入的会话 Cookie 是否完整覆盖统一身份认证回跳后所需字段（需在真机上从应用内浏览器完成认证后直接同步验证）。
- `.html` 端点必须带 `Referer: https://jwxt.swust.edu.cn/jw-base/` 的行为。
- 重打包签名：改动 `views.json` 后 `plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为旧产物，发布前需重新 pack。

## 本地校验

```
dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0
```

本版实测输出：`VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=80e302816a8a5b3479ccfc0aa4393b5c3aaa5be0fb6c7b2d6c7216cf8f8c0e40`；另用 `DeclarativeViews.parse` 载入本目录 `views.json` 通过（10 个页面，`academics`→`gpaTrial`、`auth`→`loginAndTimetable` 两个动作均能在 `flows.json` 找到），并用合成传输跑通一次 `loginAndTimetable`：`evaluations` 2 条（其中缺 `jsxm` 的那条教师由 `jzgmc` 补齐）、`evaluationCount=2`、`profile.college/major/grade/termYear/termName` 与扁平 `studentNo` 均有值。
