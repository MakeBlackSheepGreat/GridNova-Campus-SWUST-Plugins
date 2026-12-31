# 西南科技大学校本助手 v2（0.2.0）

- 运行时：外部插件运行时 v2（manifest schemaVersion 2 + views schemaVersion 2）。
- 适配对象：正方教学管理信息服务平台 jw-base 9.2.x（`https://jwxt.swust.edu.cn/jw-base/`，Vue3 SPA + 传统 `.html` JSON 端点）。
- 已用发布者密钥重新签名（`plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为 0.2.0 内容）；仍未进入正式 catalog，属于可离线导入的预览包。
- 权限：`data.read`、`storage.plugin`、`network.request`（`https://jwxt.swust.edu.cn` 与 `https://cas.swust.edu.cn`）。本版已删除 `session.import` 权限与清单里的 `authEntry`，认证在插件内用手机号 + 短信验证码完成。
- 已声明 `ui.navTab`：v2-academics（成绩）与 v2-hub（综合）；`settings.entry`：v2-auth-sync（登录与同步）。

## 登录方式（手机号 + 短信验证码）

- 认证走学校统一身份认证（金智 CAS，`https://cas.swust.edu.cn`）：插件在应用内直接用手机号 + 短信动态码登录，CAS 与教务的会话 Cookie 由宿主按插件隔离的 Cookie 罐接住，后续抓取直接复用。不收集账号密码，也不导入 Cookie——`session.import` 与 `authEntry` 已从清单删除，宿主因此不再显示「在内置浏览器里登录」的入口。
- 三个接口（2026-12-31 只读复核过第 1 条与登录页，未真实下发短信）：

| 用途 | 方法 | 路径 | 参数 / 返回 |
| --- | --- | --- | --- |
| 查询短信登录是否开放 | GET | `/authserver/getMobileSmsLoginSetting` | → `{"success":true,"bind":true}` |
| 下发动态码 | POST | `/authserver/getDynamicCode` | form `mobile=<手机号>` → `{"success":true,"msg":"动态码已发送"}` |
| 提交登录 | POST | `/authserver/login` | 见下 |

- **必须带移动端 UA**：同一个登录页在桌面 UA 下是 31 KB 的账号密码表单（`username`/`password`/`captcha`，`lm=usernameLogin`），只有移动端 UA 才会渲染 7 KB 的手机号 + 动态码表单（`username`/`dynamicCode`，`lm=dynamicLogin`）。2026-12-31 实测两种 UA 的 input 集合分别为 `username,execution,_eventId,geolocation,lm,password,captcha,rememberMe,…` 与 `execution,_eventId,lm,geolocation,username,dynamicCode`。所以 CAS 侧请求统一用移动端 UA 常量（`set` 步骤 `casMobileUa`，iPhone Safari 17 的 UA 串），登录成功后的教务请求仍切回桌面 UA（`storage_read` 的 `ua.desktop`）。
- 提交登录表单：`username=<手机号>&dynamicCode=<验证码>&execution=<登录页隐藏域>&_eventId=submit&lm=dynamicLogin&geolocation=`，请求头带 `Referer: <登录页 URL>` 与 `Origin: https://cas.swust.edu.cn`。
- `execution` 从登录页隐藏域取（正则 `name="execution"[^>]*value="([^"$]+)"`，`"$` 开头的模板值被排除），取不到时回落 `e1s1` —— 该部署移动端表单实测就是 `e1s1`。
- 登录成功后 CAS 302 回 `service=https://jwxt.swust.edu.cn/sso/zfiotlogin`，宿主传输层跟随跳转把教务会话 Cookie 收进同一 Cookie 罐；流程随后用既有探测逻辑（`GET /xbsy/xbsy_cxGrxx.html` 命中 `"code":"0"`）确认是否真的登录成功，再给 `loginResultText` 文案。`loginAndTimetable` 的第一步探测与 `sessionRequired`（`equals: true`、`errorKind: needsLogin`）保持不变：登录态失效时仍提示「需要重新登录」，而不是普通同步失败。

| 流程 | 输入 | 步骤 | 请求 | 输出 |
| --- | --- | --- | --- | --- |
| `smsSendCode` | 手机号 | 13 | 1（`getDynamicCode`） | `smsSendMessage` |
| `smsLogin` | 手机号 + 短信验证码 | 14 | 3（登录页 GET、登录 POST、教务探测 GET） | `loginResultText` |

- `smsSendCode` 文案：`success == true` 直接用服务端 `msg`（缺省「动态码已发送，请注意查收」）；`success == false` 加「发送失败：」前缀并取服务端 `msg`（缺省「请稍后重试」），例如「发送失败：该手机号未绑定」。
- `smsLogin` 文案：探测命中 →「登录成功：已取得教务会话，可以同步成绩与课表」；未命中 →「登录未通过：请确认手机号与短信验证码（动态码有时效，失效后请重新获取）」。
- 失败提示口径：CAS 不可达（不在校园网 / 未开 aTrust）时传输层直接抛 `SESSION_TRANSPORT_NETWORK` / `SESSION_TRANSPORT_TIMEOUT`，不产出文案——这是有意的区分，网络不可达时重试只会白费一条短信验证码。
- **URL 不能经 `set` 变量传给 `request.url`**：URL 模板按 `uriEncode: true` 插值，整段地址会被编码成非法 URL（报 `TRANSPORT_UNSAFE_URL`）。所以登录页地址直接内联在两个 `request.url` 里，`casLoginUrl` 变量只用于 `Referer` 头（头模板不做编码）。
- 页面动作必须在 `views.json` 的 `actions`（或 `sourceSync`）里引用，`ExternalPlugin.fromJson` 才注册该 flow；只写进 `flows.json` 但没被引用的流程连深度解析都不会发生，调用时报 `FLOW_NOT_FOUND`。当前 `pages.auth.actions` 需要引用的三个 flow id 是 `loginAndTimetable`、`smsSendCode`、`smsLogin`。
- 历史：0.2.0 早期版本走「RSA 加密密码 + `login_slogin` 表单提交」，在统一身份认证前置后不可用，相关步骤（`yhm`/`mm` 表单、`login_getPublicKey`、`rsa_pkcs1_v1_5`、`captcha`、验证码断言）已全部删除。0.2.0 上一版改为「内置 WebView 认证 + `session.import` 导 Cookie」，本版再改为手机号 + 短信验证码，登录相关端点只剩上面三个。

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
| 学业进度（计划课程统计 + GPA） | `GET /xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default`（服务端渲染 HTML） | `planTotalCourses` / `planPassedCourses` / `planFailedCourses` / `planNotStartedCourses` / `planInProgressCourses` / `planOutOfPlanPassed` / `gpaPage` / `planSummary` | 可用（正则解析服务端渲染文本） |
| 培养方案文档（PDF） | `GET /xsxxxggl/xsgrxxwh_cxXsGrxx.html?gnmkdm=N100801&layout=default` → `GET /jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html?jxzxjhxx_id=<方案ID>&gnmkdm=N100801` | `planId` / `planPdfAvailable` / `planPdfText` | 可用（方案 ID 从 N100801 页面正则 `jxzxjhxx_id=(\d+)` 取，子页直接返回 PDF，用 `pdf_text` 抽文本；详见下文「培养方案文档（PDF）」） |
| 选课记录 | `GET /xsxxxggl/xsxxwh_cxXsxkxx.html` | `selections` / `selectionCount` | 可用（实测 200 JSON，69 条；详见下文「选课记录」） |
| 培养方案课程级明细（旧接口） | `/pyfa/*` | 无 | **不可用**：接口确已下线（404「系统维护页面」）；计划课程**汇总数**与 GPA 走学业情况查询页，方案**文档正文**走出上一条 PDF 链路 |

所有 `.html` 端点都要带 `Referer: https://jwxt.swust.edu.cn/jw-base/`；请求前必须先有统一身份认证会话 Cookie。

### 学业情况查询页（计划课程统计与 GPA）

`GET https://jwxt.swust.edu.cn/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default` 是**服务端渲染**，HTML 里直接带培养方案 / 学分要求统计，形如：

```text
计划总课程<!-- 计划总课程 -->&nbsp;96&nbsp; 门 通过<!-- 通过 -->&nbsp;13&nbsp; 门，未通过<!-- 未通过 --> &nbsp;0&nbsp;门；未修<!-- 未修 -->&nbsp;57&nbsp; 门；在读<!-- 在读 -->&nbsp;26&nbsp; 门
平均学分绩点<!-- 平均学分绩点 -->（GPA）： <font ...> 3.516 </font>
还有「计划外 通过 N 门」。
```

flow 侧步骤：`fetchAcademicStatus`（`GET`、`responseType: text`、`Referer: /jw-base/`、`onHttpError: continue`）→ 7 条 `extract`（`format: regex`）→ `buildPlanSummary`（`set` 模板拼汇总句）→ 逐个扁平 `emit` 给视图 `{field: ...}` 绑定。所有 `extract` 都是 `optional: true` + `default: ""`，页面取不到时只让这些字段为空，不中断整轮同步。

| 输出字段 | 页面文本锚点 | 正则（`group: 1`） | 说明 |
| --- | --- | --- | --- |
| `planTotalCourses` | 计划总课程 | `计划总课程(?:[^0-9<>]|<[^>]*>){0,200}?(\d+)` | 计划总课程门数 |
| `planPassedCourses` | 通过 | `通过(?:[^0-9<>]|<[^>]*>){0,60}?(\d+)` | 已通过门数 |
| `planFailedCourses` | 未通过 | `未通过(?:[^0-9<>]|<[^>]*>){0,60}?(\d+)` | 未通过门数 |
| `planNotStartedCourses` | 未修 | `未修(?:[^0-9<>]|<[^>]*>){0,60}?(\d+)` | 未修门数 |
| `planInProgressCourses` | 在读 | `在读(?:[^0-9<>]|<[^>]*>){0,60}?(\d+)` | 在读门数 |
| `planOutOfPlanPassed` | 计划外 … 通过 | `计划外(?:[^0-9<>]|<[^>]*>){0,80}?通过(?:[^0-9<>]|<[^>]*>){0,60}?(\d+)` | 计划外已通过门数 |
| `gpaPage` | 平均学分绩点 | `平均学分绩点(?:[^0-9<>]|<[^>]*>){0,200}?(\d+(?:\.\d+)?)` | 学业情况页给出的 GPA |
| `planSummary` | — | 由上方 4 个计数拼出：`计划 96 门 · 通过 13 门 · 在读 26 门 · 未修 57 门` | 视图一行汇总 |

**为什么不直接用 `[^0-9]{0,200}?` 跨**：关键字与数字之间夹着 `<!-- 计划总课程 -->` 注释，`[^0-9]` 确实能跨过注释；但同一段里也可能夹带**属性里含数字的标签**（例如 `平均学分绩点<!-- 平均学分绩点 -->（GPA）： <font color="red" size="4"> 3.516 </font>`）。实测 `平均学分绩点[^0-9]{0,200}?(\d+\.?\d*)` 会先在 `size="4"` 上命中、返回 `4` 而不是 `3.516`，`color="#c00"` 一类属性会得到 `00`。所以这里统一把完整标签当作不透明片段跳过：`(?:[^0-9<>]|<[^>]*>)` 只吃「非数字非尖括号字符」或「整段 `<...>`」，注释与标签都能跨，标签内数字不会被误取。合成 HTML 对拍结果：`[^0-9]` 版 `gpaPage=4`，标签感知版 `gpaPage=3.516`；六个计数两种写法结果一致。

### 培养方案文档（PDF）

链路（2026-12-31 浏览器实测，不是猜接口）：

1. `GET /xsxxxggl/xsgrxxwh_cxXsGrxx.html?gnmkdm=N100801&layout=default` —— 「学生信息查询」页（`responseType: text`、`Referer: /jw-base/`、`onHttpError: continue`）。
2. 该页「培养方案」**标签**内部再嵌一层 iframe：`/jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html?jxzxjhxx_id=<方案ID>&fromXh_id=&gnmkdm=N100801`。方案 ID 用正则 `jxzxjhxx_id=(\d+)` 从第 1 步的 HTML 里取。
3. 这个子页地址**直接 GET 返回的就是 PDF 文档本身**（响应体以 `%PDF-` 开头，约 11 KB），不是 HTML、也不是 JSON。
4. 插件按 `responseType: base64` 收下文档字节，交给运行时 `pdf_text` 算子抽文本（`maxPages: 30`、`maxChars: 60000`）。

`loginAndTimetable` 内的步骤（接在 `buildPlanSummary` 之后、扁平 `emit` 之前）：

| 步骤 id | 操作 | 说明 |
| --- | --- | --- |
| `fetchPlanDocPage` | `request` GET N100801、`responseType: text`、`onHttpError: continue` | 取学生信息查询页 HTML |
| `extractPlanDocId` | `extract` `format: regex`、`pattern: jxzxjhxx_id=(\d+)`、`optional: true`、`default: ""` | 得 `planId` |
| `planDocSeed` + `planDocGate` | `set` 造一条常量项 → `filter_list` `notEmpty: true` | v2 flow 没有 if/else：先用列表 + 过滤把「有没有方案 ID」变成 0 项 / 1 项 |
| `planDocFetch` | `repeat` `over: planDocGate`、`maxIterations: 1` | 闸门为空时迭代 0 次——整个 PDF 抓取连请求都不发 |
| ↳ `planDocRequest` | `request` GET 方案 PDF、`responseType: base64`、`onHttpError: continue` | 只在方案 ID 非空时执行 |
| ↳ `planPdfParse` | `pdf_text` `maxPages: 30`、`maxChars: 60000`、`onFail: continue` | 扫描版无文本层 / PDF 损坏 / 误拿 HTML 错误页都只降级，不中断同步 |
| ↳ `planPdfExtract` | `extract` `format: json`、`path: text`、`optional: true` | 从 `pdf_text` 的结果对象里取出纯文本 |
| `planPdfTextFinal` | `default_var` `default: 未获取到培养方案文档` | 没拿到文本时的占位文案 |
| `planPdfSignalSeed` + `planPdfSignalGate` + `planPdfCount` + `planPdfAvailable` | `set` + `filter_list` + `count_list` + `map_value` | 由「有没有解析出正文」得出文本型 `true` / `false` |

预算：本流程静态 128 步（上限 128；「选课记录」那 5 步包在 1 个 `repeat` 容器里，子步骤不计入顶层上限）、11 次请求（上限 16）、1 次 `pdf_text`（上限 2）。方案 ID 缺失时实际只发 10 次请求。

输出：`planId`、`planPdfAvailable`（`"true"` / `"false"` 文本）、`planPdfText`（正文；没取到时为「未获取到培养方案文档」）。

为什么不走批量抓取算子：方案 ID 是**页面级**的单个值，PDF 只有一份；用 `repeat` 的 0/1 闸门比再引一套候选链更省请求预算，也让「没有方案」和「PDF 解析失败」在输出上区分得开。

### 选课记录

`GET https://jwxt.swust.edu.cn/xsxxxggl/xsxxwh_cxXsxkxx.html`（`Referer: https://jwxt.swust.edu.cn/jw-base/`、`X-Requested-With: XMLHttpRequest`）返回 `{"items": [...], "totalResult": N}`，2026-12-31 实测 200 + JSON、69 条。

| 视图字段 | 教务原字段 | 说明 |
| --- | --- | --- |
| `courseName` | `kcmc` | 课程名 |
| `courseCode` | `kch` | 课程号 |
| `teacher` | `jsxm` | 教师 |
| `className` | `jxbmc` | 教学班 |
| `location` | `jxdd` | 教学地点 |
| `classTime` | `sksj` | 上课时间（原样文本，未做拆分） |
| `category` | `kclbmc` | 课程类别 |
| `college` | `kkxy` | 开课学院 |
| `id` | — | 由 `s-{{courseCode}}-{{className}}` 模板拼出，仅作列表键，不上屏 |

`loginAndTimetable` 内新增的步骤：

| 步骤 id | 操作 | 说明 |
| --- | --- | --- |
| `selectionRecords` | `repeat` `count: 1` | 下面 5 步的容器，只执行一次（原因见下） |
| ↳ `fetchSelections` | `request` GET 选课记录、`responseType: json`、`onHttpError: continue` | 取 `{items, totalResult}` |
| ↳ `mapSelections` | `map_records` `items: items`、`itemsMissingAsEmpty: true`、`skipNonMapItems: true` | 8 个视图字段全部带 `default: ""` |
| ↳ `countSelections` | `count_list` | 得 `selectionCount` |
| ↳ `e56Selections` | `emit` | 输出 `selections`，供『选课』段列表绑定 |
| ↳ `e57SelectionCount` | `emit` | 输出 `selectionCount`，供指标卡绑定 |

**为什么包在 `repeat` 里**：`loginAndTimetable` 的**顶层**步骤已到 128 上限，而 `DeclarativeFlow.fromDocument` 只校验顶层 `steps` 数组长度（`repeat` 的子步骤另按 1..32 校验）。同文件里的 `planDocFetch` 已用同一手法把 `request` / `pdf_text` / `extract` 收进一个 `repeat`。这里 `count: 1` 保证只跑一次、不额外发请求。

**字段缺省策略**：线上课 / 实践课可能缺 `jxdd`、`sksj`，因此每个映射字段都写 `"default": ""`；`type: string` 的字段在源值为空串时保留空串本身（运行时只在 `int` / `double` 等需要类型转换的字段上把空串回退成默认值），不会抛 `FLOW_EXTRACT_NOT_FOUND`。

输出：`selections`（数组，按 `courseName` / `className` 可排序）、`selectionCount`（数值）。

### 选课与志愿（`loadSelection`）

选课页在 SPA 路由 `#/03/N253512`，外层 iframe 为 `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default`。本流程不操作页面，只按同源会话请求三个 JSON/HTML 端点，独立于 `loginAndTimetable`（后者顶层已 128/128 满额）。

**四类课程对照表（2026-2027 学年第 2 学期实测）**：

| 页签 | `kklxdm` | `rwlx` | `xkly` | `sfkxq` | `xkkz_id`（选课课程组，按学期变化） | 池条目数 |
| --- | --- | --- | --- | --- | --- | --- |
| 主修（必修） | `01` | `1` | `1` | `0` | 由页面 `queryCourse(this,'01',...)` 第三个参数给出 | 14 |
| 主修专业（限选） | `91` | `1` | `0` | `0` | 同上（`'91',...`） | 2 |
| 素质选修课 | `10` | `2` | `0` | `1` | 同上（`'10',...`） | 219 |
| 体育项目 | `05` | `2` | `0` | `1` | 同上（`'05',...`） | 119 |

- `rwlx` = 任务类型：`1` 为计划内预置类（必修 / 限选），`2` 为志愿填报类（素质选修 / 体育）。该值由页面 `initCxtj(kklxdm)` 在客户端写入隐藏域，服务端 HTML 里没有，因此在流程中按上表写死。
- `xkkz_id` 每学期由教务生成，**不能写死**：流程用正则 `queryCourse\(this,'<kklxdm>','([^']+)'` 从选课首页 HTML 的页签 `onclick` 里取。

**三个接口**（均需 `Referer: https://jwxt.swust.edu.cn/jw-base/`、`X-Requested-With: XMLHttpRequest`，会话 Cookie 来自 `smsLogin` 登录后留下的统一身份认证会话）：

| 端点 | 方法 | 用途 | 返回 |
| --- | --- | --- | --- |
| `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default` | GET | 选课首页 HTML：学年学期、学生维度隐藏域、四类页签的 `xkkz_id` | HTML（51 KB） |
| `/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html?gnmkdm=N253512` | POST form | 某类的课程池（每个教学班一行） | `{flag, tmpList[], sfxsjc}` |
| `/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html?gnmkdm=N253512` | POST form | 已选 / 志愿填报记录 | `[{...}]` 裸数组 |

- `/xsxk/zzxkyzb_cxZzxkYzbDisplay.html`（框架 HTML）在**不带查询条件时返回空壳**（正文「请使用上方的查询工具条查询所需要选的教学班！」），页面的课程与教学班表格是客户端按 `PartDisplay` 结果渲染的，因此没有「一次拿全」的捷径。教学班层面的教师/时间/地点/容量改由 `/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html` 逐门课补齐（见下节「教学班明细展开」）。
- `PartDisplay` 的 `kspage`/`jspage` 是分组分页参数；`jspage=200` 时可一次取回整类（实测 219 条），无需「点此查看更多」翻页。

**`tmpList` 字段（课程池）**：`kcmc` 课程名、`kch` 课程号、`kch_id` 课程 ID、`jxbmc` 教学班名、`xf` 学分、`jxbxf` 教学班学分、`rwzxs` 任务总学时、`yxzrs` 已选人数、`kzmc` 课程组名、`sftj` 是否调剂、`cxbj` 重修标记、`xxkbj` 有先行课标记、`kklxdm`、`kcrow`、`jxb_id`。**不含**教师、上课时间、地点、容量。

**`ChoosedDisplay` 字段（已选 / 志愿）**：`kcmc`、`kch`、`jxbmc`、`jsxx`（`工号/姓名/职称`，多人用 `;` 分隔）、`sksj` 上课时间、`jxdd` 地点、`xf` 学分、`jxbrs` 教学班容量、`yxzrs` 已选人数、`kklxdm`/`kklxmc` 课程类别、`zy` 志愿序号、`sftj` 是否调剂（0 不调剂 / 1 调剂，仅志愿类有）、`sxbj` 选上否、`jdlx` 行类型（`1` 为课程池占位行，需过滤）、`rwlx`、`xkkz_id`、`isInxksj`、`sfktk`、`tjkcs`/`tjzy`（可填志愿数与当前志愿）。

**状态语义**：`sxbj=1` → 已选上（页面蓝色「已选上」）；`sxbj=0` 且 `zy≥1` → 志愿已填、结果待筛选；`jdlx=1` 的行是「素质选修课 / 体育项目」这类课程池占位行（`kch` 形如 `kklx_10`），流程用 `filter_list kind notEquals "1"` 丢掉。

**学生维度参数来源**：全部来自 `GET /xsxk/zzxkyzb_cxZzxkYzbIndex.html` 的隐藏域（`name="x" id="x" value="v"` 形式，用 14 条 `extract` 正则取）：`xkxnm`/`xkxqm`（当前选课学年学期）、`xqh_id`、`jg_id_1`、`zyh_id`、`njdm_id`、`bh_id`、`xbm`、`mzm`、`xslbdm`、`xz`、`ccdm`、`xsbj`、`zyfx_id`。都写成 `optional: true` + `default: ""`，页面取不到只让参数为空，不中断。

**写死的常量位（来源：同上隐藏域实测）**：`xklc=1`、`bklx_id=0`、`sfkkjyxdxnxq=0`、`kzkcgs=0`、`gnjkxdnj=0`、`bjgkczxbbjwcx=0`、`sfkknj/sfkkzy/kzybkxy/sfznkx/zdkxms=0`、`bhbcyxkjxb/sfkcfx/kkbk/adzxk/kxqxsbj/kkbkdj/bklbkcj/sfkgbcx/sfrxtgkcxd=0`、`tykczgxdcs=0`、`bbhzxjxb/zxgbxkkg/rlkz/xkzgbj/glxxzgk/sfkhk=0`、`xkkz_xh=`（空）、`jxbzb=`（空）。`ChoosedDisplay` 的 `xkly` 固定 `0`（实测 0/1 返回同一集合）。

**输出变量**：`selectionPools`（四类合并、`id` 去重）、`selectionPools01`/`91`/`10`/`05`（分类池，供分段视图各自 `bind`）、`selections`（已选 / 志愿，已过滤占位行；与 `loginAndTimetable` 的 `selections` 同名，后跑者覆盖）与别名 `selectionEntries` / `selectionEntryCount`（选课页绑定这两个，避免被同步流程覆盖）、`selectionPoolCount`、`selectionPoolCount01`…`05`、`selectionCount`、`selectionCategories`（`[{key,label,count}]`）。池条目额外产出可读文案 `creditText`/`takenText`/`hoursText`，以及教学班明细字段 `teacher`/`classTime`/`location`/`capacityText`（未展开时为空串）与 `detailState`（`教学班明细已展开` / `教学班明细未展开`）；已选条目产出 `teacher`（从 `jsxx` 正则取首个姓名）、`statusText`、`volunteerText`、`adjustText`、`seatText`（`已选 taken/容量`）。

**预算**：66 步（上限 128）、顶层 6 次请求 + 4 个 `repeat` 逐门课明细（`maxIterations` 24 / 8 / 44 / 34，合计上限 110 次），最坏 116 次（上限 120，清单里 `requestBudget` 已设为 120）；11 次 `emit`。

**已知限制**：课程池接口本身不返回教师、上课时间、地点与容量，这些只能靠逐门课的明细接口补；本轮预算只够展开 110 条以内的池条目（四类合计 354 条），超出部分保留「未展开」。需要逐门课看全部教学班或填报志愿时，仍走原版选课页（`#/03/N253512`）。

### 教学班明细展开

宿主从本版起把页面动作的请求上限做成了清单字段 `requestBudget`（默认 16，本插件设 120），所以 `loadSelection` 可以在一次动作里逐门课补明细。

**接口**：`POST /xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html?gnmkdm=N253512`（form 表单，`Referer` 用选课首页地址）按 `kch_id` 取该课程下的**全部教学班**，返回裸数组、每个教学班一条。

响应字段：`jxb_id` / `do_jxb_id` 教学班 ID、`jsxx` 教师（`工号/姓名/职称`，多教师用 `;` 分隔）、`sksj` 上课时间（如 `星期三第3-4节{1-16周}`）、`jxdd` 教学地点（如 `东1208`）、`xqumc` 校区、`jxbrl` 教学班容量、`yxzrs` 已选人数、`jxms` 教学班名称备注（常见 `--`）、`kkxymc` 开课学院、`kcxzmc` 课程性质、`kclbmc` 课程类别、`skfsmc` 授课方式、`yqmc` 园区、`xf` 学分、`sfkhk`。

**必填参数**：52 个表单字段（学生维度 + 四类页签参数 + `kch_id`）。其中两组开关按类别不同，写错时服务端返回字符串 `"0"`（前端 `data=="0"` 判定为「非法访问」），不是空数组：

| 类别 | `rwlx` | `xkly` | `sfkxq` | `xkxskcgskg` | `rlzlkz` | 单门课返回条数（实测） |
| --- | --- | --- | --- | --- | --- | --- |
| 主修（必修）`01` | `1` | `1` | `0` | `0` | `1` | 1 |
| 主修专业（限选）`91` | `1` | `0` | `0` | `0` | `1` | 1 |
| 素质选修课 `10` | `2` | `0` | `1` | `1` | `0` | 1 |
| 体育项目 `05` | `2` | `0` | `1` | `1` | `0` | 1～23（按课程） |

- `jxbzb` 传教学班 ID 不过滤（返回空数组），`jxb_id` 传了也不过滤，因此「一门课一次请求」拿回的是整门课的教学班；体育项目的 119 条池条目其实只对应 12 门课程（单门最多 23 个教学班）。
- 响应按文本取回，再用 `extract` 正则 `\[[\s\S]*\]` 取出数组文本、`parse_json` 解析；取不到时回落 `[]`。这样某个类别被服务端拒绝（`"0"`）时该类条目整体保持「未展开」，不会让整轮同步失败。

**合并方式**（`append_list` 的「首项保留」去重当左连接用）：

1. 池条目在 `map_records` 时多带 `jxbId`（`jxb_id`）与 5 个占位字段：`teacher`/`classTime`/`location`/`capacityText`（空串）与 `detailState`（`教学班明细未展开`）。
2. 每类池先用 `limit_list` 截出预算内的前 N 条，再 `repeat` 逐条：`extract` 取 `item.jxbId` / `item.courseId` → 请求明细 → `map_records` 出整门课的教学班（含每班 `capacityText`）→ `filter_list` 按 `jxbId` 等值只留与池条目相同的那一个教学班 → `extract` 取 `0.teacher` / `0.classTime` / `0.location` / `0.capacityText` → `filter_list` 从 `selectionPools` 取回同一条池条目，`map_records` 重建成完整行（`detailState` 改为 `教学班明细已展开`）→ `append_list` 累加。
3. 收尾 `append_list inputs: [已展开行, 原池行] uniqueBy: id`：已展开行排在前面并被保留，原池行只补上没被展开的 id，因此条目总数不变、也不会出现半截行。

**预算取舍**：`repeat` 单次迭代硬上限 64，因此按类别拆成 4 个循环，`maxIterations` 分别是 `01`=24、`91`=8、`10`=44、`05`=34（合计上限 110 条）。顺序按 必修 → 限选 → 素质 → 体育；本次实测池量 14 / 2 / 219 / 119（素质池随选课进度在 219～220 之间浮动），实际明细请求 14 + 2 + 44 + 34 = 94 次，加首页 1 次、四类池 4 次、已选 1 次共 100 次（上限 120，最坏 116 次）。素质 220 条里只展开前 44 条、体育 119 条里只展开前 34 条，其余 260 条保留 `detailState=教学班明细未展开`，`teacher`/`classTime`/`location`/`capacityText` 为空串，不报错。

**未展开条目在页面上的表现**：`pages.selection` 的池条目新增一行 caption，绑定 `teacher` / `classTime` / `location` / `capacityText`；未展开时这四个字段都是空串，渲染为空文本，同一行末尾的 `detailState` 显示「教学班明细未展开」，不会出现空缺标签或错位。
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

- 新增独立页面 `pages.selection`（选课与志愿，`background: warm`）：顶部四类课程 segmented（主修（必修）/ 主修专业（限选）/ 素质选修课 / 体育项目），每类一个 `collection` 绑定对应分类池（`selectionPools01/91/10/05`），条目展示课程名、教学班徽标、课程号、学分、已选人数、学时、课程组，并新增一行 caption 展示教师 / 上课时间 / 教学地点 / `已选 taken/容量`，未展开的条目显示「教学班明细未展开」；下方「已选与志愿」`collection` 绑定 `selections`，条目展示课程名、状态徽标（已选上 / 待筛选）、类别、第 N 志愿、调剂文案、教学班、教师、上课时间、地点、`已选 taken/容量`。入口：综合页新增「选课与志愿」面板按钮（`openSelection` → `selection`），未改 `manifest.json` 的 `ui.navTab` 与 `settings.entry`。
- `pages.selection.actions.syncSelection` → flow `loadSelection`，与 `auth` 页一样遵循「动作名与 flow id 同名或显式映射」的约定（此处为显式映射，键名与 flow id 不同但取值一致）。

- 成绩页：`segmented` 由两段扩到三段（成绩 / 考试 / 评价）。索引固定为 成绩=0、考试=1、评价=2，既有两段内容未改动；新增 `when equals=2` 分支，内含暖色「教学评价」面板（`evaluationCount` + 「评价状态以教务为准」）与 `evaluationsList` 列表（空态「暂无评价数据」，按课程名 / 评分排序，条目展示课程名、状态徽标、教师、教学班、评分）。
- 成绩卡保留绩点、加权均分、必修绩点、学分进度；成绩列表支持按课程名/性质/学期搜索，排序为绩点、学分、学期、课程名。
- 考试页：列表改为 `courseName / examName / examTime / examRoom / seatNo`，排序改为考试时间、考场。
- 综合页：顶部新增轻量「我的学籍」面板（学院 / 专业 / 年级 + 学年学期说明行），数据全部走 `{field: ...}` 绑定，缺值时渲染为空文本而不是报错。
- 学分页：`/pyfa/*` 培养方案接口确已 404（「系统维护页面」），但学业情况查询页 `/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default` 是服务端渲染，计划课程统计与 GPA 可解析；本页顶部改为「学业进度（来自学业情况查询页）」面板（计划课程 / 已通过 / 未修 / 在读四个指标 + `planSummary` 汇总行 + `gpaPage` 一行），原「培养方案模块已下线」说明文字改为「学分要求明细以学业情况查询页为准，本页只读取汇总」，下方保留由成绩聚合的学分进度（`creditRate` / `creditProgressText` / `earnedCredit`）；「学业进度」面板下方新增可折叠的「培养方案文档（PDF）」面板（`collapsible`，副标题「来自学生信息查询页的培养方案标签」，内容为 `planPdfText` 正文，折叠态默认收起）。
- 成绩页：`segmented` 由三段扩到四段（成绩 / 考试 / 评价 / 选课）。索引固定为 成绩=0、考试=1、评价=2、选课=3，既有 0/1/2 三段内容一字未动；新增 `when equals=3` 分支，内含暖色「选课记录」面板（`selectionCount` + 「已选课程以教务为准」）与 `selectionsList` 列表（空态「暂无选课记录」，按课程名 / 教学班排序，条目展示课程名、教学班徽标、教师、教学地点、上课时间）。
- 认证页：改为手机号 + 短信验证码登录（`smsSendCode` 发动态码、`smsLogin` 提交登录），不再有账号密码表单、也不再有内置浏览器导 Cookie 的入口；保留「需校园网 / aTrust」提示；抓取结果预览仍绑定 `courses` / `sessions`。页面上的手机号输入、发码按钮与验证码输入由同批 `views.json` 改动接入，flow 侧已就绪。
- 本版同时修复一处既有缺陷：`mapSemesters` 的 `input` 原写成了步骤 id `semesterRows`，而 `group_rows` 的输出变量是 `semesters`，导致整条 `loginAndTimetable` 在学期聚合处报 `FLOW_VARIABLE_MISSING`；现改为 `semesters`。

## 仍需验证（未在真机确认）

- `courseType`（`kcxzmc`）真实取值：列表筛选项仍写「必修/限选/任选/体育」，若真实值为「必修课」「专业选修课」这类带后缀文本，需按实际值校正筛选。
- `semesterName` 拼装规则与排序是否可读（是否包含学年前缀）。
- `examTime`（`kssj`）是否已是可直接展示的时间文本、`seatNo`（`zwh`）为空时的展示。
- 学分进度的分母来源：成绩聚合只有已获学分，`creditRate` 的分母需要计划学分；本版新增的 `planTotalCourses`（学业情况查询页的服务端渲染汇总）可作为口径参考，但 `creditRate` 目前仍走本地计划学分字段，尚未接这条汇总。
- 学业情况查询页正则的**首个命中位置**需真机核对：`通过` / `未修` / `在读` 用 `{0,60}?` 惰性跨标签，若整页更早处另有一处「通过…数字」（例如表头或其它统计卡片）会先命中它，届时需要给正则加左侧锚点（如要求紧跟在 `计划总课程 … 门` 之后）。
- 教学评价：`pjzt` 的真实取值集合（当前按 `0` = 未评、其余按文本原样展示），以及 `bfzpf` 是「评分」还是「评分分值上限」；`jxdd` / `sksj` 为空时列表只留课程名与状态。
- 学籍正则：`xm` / `yhm` / `njmc` / `jgmc` / `zymc` / `xxmc` / `xnmc` / `xqmc` 用 `[,{]\s*"key"\s*:\s*"(值)"` 从 `/xbsy/xbsy_cxGrxx.html` 的 JSON 文本里提取，需真机确认字段都在同一层 `data` 对象里、且值不是 HTML 实体。
- 短信登录真机闭环：本版只在只读层面复核了 `getMobileSmsLoginSetting`（`{"success":true,"bind":true}`）与登录页移动端表单（`execution=e1s1`、`dynamicCode` 字段存在），**没有真实下发过短信**；真机上首次发码后需确认 `getDynamicCode` 的 `msg` 文案、验证码位数（`prompt` 字段 `kind: otp` 只接受 4–8 位数字）与 `geolocation` 传空串是否被服务端接受。
- 登录 POST 的 `Referer` 用登录页 URL 原样回传（不带重定向后的最终地址）；若某次 CAS 把登录页跳到带额外参数的地址，需核对是否仍被接受。
- `smsLogin` 判定成功的口径复用 `"code":"0"` 探测：若教务首页在会话刚建立时短暂返回未登录壳页，会得到「登录未通过」文案，需要真机确认时序（必要时在探测前加一次服务页预热请求）。
- CAS 会话 Cookie 与教务 Cookie 现在都要靠 `network.request` 的精确源（`https://jwxt.swust.edu.cn`、`https://cas.swust.edu.cn`）才能写入 Cookie 罐与持久化；真机升级后需确认旧版通过 `session.import` 导入的 Cookie 不会与新会话冲突（旧实现遗留在会话存储里的 Cookie 建议在首次短信登录前清一次）。
- `.html` 端点必须带 `Referer: https://jwxt.swust.edu.cn/jw-base/` 的行为。
- 选课记录：`totalResult` 与 `items` 的关系（默认返回条数上限）未验证，若某学期记录超过默认分页大小需补 `queryModel.showCount`；`jxdd`（线上课）与 `sksj` 的真实为空情况、`kcgsmc`（课程归属）是否也需要上屏，待真机核对。
- 重打包签名：改动 `views.json` 后 `plugin.gnplugin` / `plugin.sig.json` / `plugin.gnplugin.zip` 均为旧产物，发布前需重新 pack。

## 本地校验

```
dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0
```

本版（加入学业进度解析后）实测输出：`VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=2682619266971c068497d2fd2d9eb8bf700582e4fc9eb393fcc1125242a4a657`；flows 经 `DeclarativeFlow.fromDocument` 深度解析通过（`loginAndTimetable` 114 步、8 次请求，未超 128 步 / 16 请求上限），views 经 `DeclarativeViews.parse` 载入通过（10 个页面，含 `credit`）；并用合成传输跑通一次 `loginAndTimetable`：学业情况页合成 HTML 上 `planTotalCourses=96`、`planPassedCourses=13`、`planFailedCourses=0`、`planNotStartedCourses=57`、`planInProgressCourses=26`、`planOutOfPlanPassed=2`、`gpaPage=3.516`、`planSummary=计划 96 门 · 通过 13 门 · 在读 26 门 · 未修 57 门`；同一次合成运行里既有字段照常产出（`gpa=3.5`、`gradeCount=1`、`studentName` 有值），说明新增步骤没有影响既有链路。

本次（加入「选课记录」后）实测：`dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0` 仍返回 `VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=97ae4999cf0653a521de2fb4fd8776eaba0328ed3067d0133c03cf0fc96326b5`（digest 不含 README，改文档不会改它）；`DeclarativeFlow.fromDocument` 对全部 3 个流程深度解析通过（`loginAndTimetable` 顶层 128 步 / 含 `repeat` 子步骤 136 步 / 11 次请求，均未超 128 与 16 上限），`DeclarativeViews.parse` 载入 10 个页面通过；另用合成传输单独跑通 `selectionRecords` 容器：恰好 1 次请求命中 `/xsxxxggl/xsxxwh_cxXsxkxx.html`，两行合成记录映射出 `courseName` / `courseCode` / `teacher` / `className` / `location` / `classTime` / `category` / `college`，缺 `jxdd` / `sksj` 的行按 `default: ""` 落空串，`selectionCount=2`，`id` 按模板拼成 `s-ONL7-网课01班`。

本次（加入「选课与志愿」`loadSelection` 后）实测：`dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0` 返回 `VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=3db273e7efb1abf650b1b4c77b8608c280b1ea052f38543ce11c995652f12c87`；`DeclarativeFlow.fromDocument` 对全部 4 个流程深度解析通过（`loadSelection` 49 步 / 6 次请求 / 11 次 `emit`，`loginAndTimetable` 顶层 128 步 / 11 次请求，均未超 128 步与 16 次请求上限），`DeclarativeViews.parse` 载入 11 个页面通过（新增 `selection`）；并用真实会话对四类池与已选接口各取一次数据后，按流程内的 `map_records` 规格离线复算映射：池条目 14 / 2 / 219 / 119 共 354 条、合并去重后 `selectionPools` 仍为 354，`selections` 为 22 条（其中 `jdlx=1` 占位行 3 条被 `filter_list` 丢弃后应为 19 条），`statusText` 已选上 16 / 待筛选 6，`teacher` 正则从 `1020030017/蔡波/讲师（高校）` 得到 `蔡波`，`seatText` 形如 `已选 101/100`。

本次（加入「教学班明细展开」后，2026-12-31 实测）：`dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0` 返回 `VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=6c9cf09278e761c5ec8afcf0824c55ef92216273d72421c41fd823cee10f67cf`；`ExternalPlugin.loadDirectory` 深度解析 flows + views 通过，`loadSelection` 顶层 66 步 / 6 次顶层请求 / 4 个 `repeat`（`maxIterations` 24 / 8 / 44 / 34，单次迭代 14 步、1 次请求）最坏 116 请求，均未超 128 步与 120 请求；另用合成传输真跑一次 `loadSelection`（2 条必修 + 10 条限选 + 1 条素质 + 同课程 2 条体育 + 空已选）：请求 19 次、其中明细 13 次（2 + 8 + 1 + 2，限选按上限 8 截断），必修条目映射出 `teacher=兰梅`、`classTime=星期三第3-4节{1-16周}`、`location=东1208`、`capacityText=已选 72/76`；同一门课的两个体育教学班各自匹配到自己的教师与时间（`卢峰` / 星期三第3-4节 与 `王翔宇` / 星期一第7-8节），说明按 `jxb_id` 等值筛选生效；限选 10 条中 8 条 `教学班明细已展开`、2 条 `教学班明细未展开` 且四个明细字段为空串；合并后池仍 15 条、`id` 无重复。真实会话侧另用页面记录到的表单回放四类明细接口，返回条数与字段（`jsxx` / `sksj` / `jxdd` / `jxbrl` / `yxzrs`）与上表一致。
本次（认证方式改为「手机号 + 短信验证码登录」后，2026-12-31 实测）：`dart run tool/plugin_sdk.dart validate third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.2.0` 返回 `VALID plugin=cn.swust.campus-v2 version=0.2.0 digest=34a28c9650d8ecd9c47be6c632fb43c172cb515c181bb360282a62ea7b4759be`（digest 不含 README，改文档不会改它）；`DeclarativeFlow.fromDocument` 对全部 6 个流程深度解析通过，新增的 `smsSendCode` 为 13 步 / 1 次请求、`smsLogin` 为 14 步 / 3 次请求，`loginAndTimetable` 与 `loadSelection` 未改动，均远低于 128 步与 `requestBudget`（120）上限；另用合成传输（不发真实短信、不请求真实站点）真跑两条流程：`smsSendCode` 恰好 1 次 `POST https://cas.swust.edu.cn/authserver/getDynamicCode`、form `{mobile}`、头带 `Origin: https://cas.swust.edu.cn` 与移动端 UA，服务端 `success=true` 时 `smsSendMessage=动态码已发送`、`success=false,msg=该手机号未绑定` 时 `smsSendMessage=发送失败：该手机号未绑定`、`success=true` 且 `msg` 为空时回落 `动态码已发送，请注意查收`；`smsLogin` 依次发出 3 次请求——`GET` 登录页（移动端 UA）→ `POST /authserver/login`（form 断言 `username/dynamicCode/execution=e1s1/_eventId=submit/lm=dynamicLogin/geolocation=` 全等，头带 `Origin` 与含 `service=` 的 `Referer`）→ 教务探测 `GET /xbsy/xbsy_cxGrxx.html`（桌面 UA，不带 `Mobile`），探测命中 `"code":"0"` 时 `loginResultText=登录成功：已取得教务会话，可以同步成绩与课表`、返回登录页 HTML 时 `loginResultText=登录未通过：请确认手机号与短信验证码（动态码有时效，失效后请重新获取）`。只读复核侧确认 `GET /authserver/getMobileSmsLoginSetting` 返回 `{"success":true,"access_token":null,"msg":"","bind":true}`，移动端 UA 的登录页 7225 B、隐藏域 `execution=e1s1`、表单字段为 `execution,_eventId,lm,geolocation,username,dynamicCode`；桌面 UA 同一页 31481 B，多出 `password`/`captcha`/`rememberMe` 并出现 `lm=usernameLogin`，与「只有移动端 UA 才走手机号 + 短信登录」的约定一致。
