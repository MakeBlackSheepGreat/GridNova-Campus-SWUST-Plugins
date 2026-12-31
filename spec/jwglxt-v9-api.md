# 新版教务（正方 jw-base 9.2）接口契约

> 2026-12-30 用已登录浏览器实测确认，仅记录端点与字段名，不含任何账号、姓名、学号或成绩数据。

## 平台
- 前端：`https://jwxt.swust.edu.cn/jw-base/`（Vue3 SPA，正方 ZFSOFT 教学管理信息服务平台 v9.2.081）
- 后端仍为 `*.html` JSON 端点和 `/api/**` 网关并存；旧 `pyfa`（培养方案）模块已下线。

## 登录：实测结论（重要更正）

**`/api/**` 网关在该部署不可用**（`/api/open/rsa/publickey`、`/api/authentication/token/login`、`/api/authentication/cas/getCASLoginProcess` 全部 404「系统维护页面」），新版 `jw-base` 登录页自身即报“网络请求错误,未找到该资源!”。因此 SPA 的 token 登录路线**不可用**，不要再按它实现。

### 仍可用的经典登录（RSA + 表单）
1. `GET /xtgl/login_getPublicKey.html` → `{ "modulus": "<base64>", "exponent": "<base64>" }`（实测 200 JSON）
2. 用 RSA PKCS#1 v1.5 加密密码，密文转 base64 作为 `mm`
3. `POST /xtgl/login_slogin.html`，表单字段：`yhm`(账号)、`mm`(密文)、`yzm`(验证码，若该站点启用)、`mmsfjm=1`
4. 成功后同一 Cookie 会话即可访问下方 `.html` 数据端点
- 是否强制验证码需在退出登录状态下确认（当前会话已登录，无法只读判定）→ 插件用 `captcha` 操作按需弹出。
- CAS 入口 `cas.swust.edu.cn` 仍存在，可作为备选分支，但 `/api/authentication/cas/*` 不可用。

### 归档：SPA 设计意图（不可用，仅备查）
1. `GET /api/open/rsa/publickey` → `{ "modulus": "<base64>", "exponent": "<base64>" }`
2. 用 RSA PKCS#1 v1.5 公钥加密密码：前端 `setPublic(b64tohex(modulus), b64tohex(exponent))` → `hex2b64(encrypt(password))`，即**密文再转 base64**。
3. `POST /api/authentication/token/login?principal=<账号>&credentials=<base64密文>&key=<modulus base64>`（axios `joinParamsToUrl`，参数在 query 上）。
4. 响应即 token（前端 `setToken(resp, 'local')`），后续请求带 `Authorization`；token 名称/头格式需在真机抓一次确认。
5. CAS 分支：`GET /api/authentication/cas/getCASLoginProcess` → `{enabled, server_login_url, service_url}`；enabled 时前端跳 `server_login_url?service=...`，回调 `GET /api/authentication/sso/authenticationToken?uid=<uid>`。
- 登出：`POST /api/authentication/token/logout`
- 站点配置：`GET /api/open/config/webui?app_code=client-app`

## 数据端点（已登录会话下实测 200 + JSON）

### 个人信息 / 当前学期
- `GET /xbsy/xbsy_cxGrxx.html` → `{code:"0", data:{dqxqm, nextxqm, ...}}`；`dqxqm` 为当前学期代码（3=秋，12=春）。

### 成绩
- `POST /cjcx/cjcx_cxXsgrcj.html?doType=query`
- form：`xnm`(学年起始年)、`xqm`(学期码)、`queryModel.showCount`、`queryModel.currentPage`；`xnm`/`xqm` 留空即全部学期。
- 响应：`{items:[...], totalResult, totalCount}`
- 关键字段：`kcmc`课程名、`kch`课程号、`kch_id`、`xf`学分、`jd`绩点、`bfzcj`百分成绩、`cj`成绩（等级制时为等级文本）、`kcxzmc`课程性质（必修/选修…）、`xnm`/`xnmmc`学年、`xqm`/`xqmmc`学期、`jxbmc`教学班、`jsxm`教师、`kcbj`、`sfxwkc`是否学位课。

### 课表
- `POST /kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151`
- form：`xnm`、`xqm`、`kzlx=ck`
- 响应：`{xsxx:{...}, kbList:[...], sjkList, xqjmcMap, ...}`
- `kbList` 关键字段：`kcmc`、`kch`、`kch_id`、`jxb_id`、`xqj`(星期几 1-7)、`jcs`/`jc`(节次文本，如 `1-2`)、`jcmb`、`zcd`/`zcmc`(周次文本)、`cdmc`(地点)、`xm`(教师)、`xf`、`xqmc`。

### 考试
- `POST /kwgl/kscx_cxXsksxxIndex.html?doType=query`
- form：`xnm`、`xqm`、`queryModel.showCount`、`queryModel.currentPage`
- 响应：`{items:[...], totalResult}`
- 关键字段：`kcmc`、`kch`、`kssj`(考试时间文本)、`cdmc`(考场)、`jxdd`、`zwh`(座位号)、`ksmc`(考试名称)、`xf`、`xnm`/`xqm`。

### 已下线 / 不可用
- 培养方案：`/pyfa/pyfa_cxXsPyfa.html`、`/pyfa/pyfa_cxXsPyfaIndex.html`、`/xsxxxggl/xsxxxggl_cxXsPyfa.html`、`/jxzxjh/*`、`/xsjhsy/*` 全部 404「系统维护页面」→ 这些**猜出来的**课程级明细接口不可用。但培养方案本身仍可取：它挂在学生信息查询页（N100801）的「培养方案」标签里、以 **PDF** 形式返回，真实路径在 `/jxzxjhgl/`（与 404 的 `/jxzxjh/` 不是同一段）。详见 2026-12-31 复核与「插件实现：培养方案 PDF」小节；本条曾被误读成「插件不再抓培养方案」，已更正。
- 学期列表：未发现独立接口；学期集合由成绩 `items` 的 `xnm/xnmmc/xqm/xqmmc` 去重推导。

## 抓取重设计要点
- 旧 flow 依赖 CAS 表单登录与 `kbcx/xskbcx_cxXsKb.html`（仍可用）+ `xtgl/login_slogin.html`（已非表单页，仅壳）→ 必须改为 token 登录。
- 请求需 `Referer: https://jwxt.swust.edu.cn/jw-base/`，否则部分 `.html` 端点返回警告页。
- 所有 `.html` 数据端点返回中文键名，映射需按上表逐字段改名，旧 flow 的英文键映射全部作废。

---

## 2026-12-30 二次实测：模块清单与可抓取数据

### 新版 SPA 的真实结构（重要）
`jw-base` 只是外壳，**每个功能页都是 iframe 加载的老页面**：

| 模块 | iframe / 老页面 |
| --- | --- |
| 学生信息查询 | `/xsxxxggl/xsgrxxwh_cxXsGrxx.html?gnmkdm=N100801&layout=default` |
| 个人课表查询 | `/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default` |
| 学生成绩查询 | `/cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default` |
| 考试信息查询 | `/kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105&layout=default` |
| 学业情况查询 | `/xsxy/xsxyqk_cxXsxyqkIndex.html?echarts=1&gnmkdm=N105515&layout=default` |
| 周次课表查询 | `/kbcx/xskbcxZccx_cxXskbcxIndex.html?gnmkdm=N2154&layout=default` |
| 学分绩点查询 | `/design/viewFunc_cxDesignFuncPageIndex.html?gnmkdm=N3050199&layout=default` |
| 学生选课 | `/xsxk/zzxkyzb_cxZzxkYzbIndex.html?gnmkdm=N253512&layout=default` |
| 学生评价 | `/xspjgl/xspj_cxXspjIndex.html?doType=details&gnmkdm=N401605&layout=default` |
| 毕业设计选题 | `/xsbysjgl/xsxt_cxXsxt.html?gnmkdm=N532530&layout=default` |

路由表（Vue router）共 47 条，业务模块见 `/01`~`/06`（报名申请 / 信息维护 / 选课 / 信息查询 / 教学评价 / 毕业设计），另有 `/tzgg` 通知公告、`/xxzl` 消息总览、`/xxxq` 消息详情。

### 已验证可直接取数的接口（Cookie 会话即可）
| 数据 | 端点 | 规模/字段要点 |
| --- | --- | --- |
| 成绩 | `POST /cjcx/cjcx_cxXsgrcj.html?doType=query` | items；kcmc/kch/xf/jd/bfzcj/cj/kcxzmc/ksxz/sfxwkc/jsxm/jxbmc |
| 考试 | `POST /kwgl/kscx_cxXsksxxIndex.html?doType=query` | items；kssj/cdmc/jxdd/zwh/ksmc/kch/xf |
| 课表 | `POST /kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151` | kbList + xsxx；xqj/jcs/jc/zcd/zcmc/cdmc/xm/xf |
| 个人信息/学籍卡 | `GET /xbsy/xbsy_cxGrxx.html` | data：xm/yhm/njmc/jgmc/zymc/xxmc/xnmc/xqmc/dqxnm/dqxqm/nextxnm/nextxqm |
| 教学评价 | `POST /xspjgl/xspj_cxXspjIndex.html?doType=query&gnmkdm=N401605&layout=default` | items；kcmc/jsxm/jzgmc/jxbmc/jxdd/sksj/zcmc/bfzpf/pjzt/tjztmc |

### 用 `doType=query` 打不通、且页面为 JS 渲染的模块
学籍信息、学业情况（含 GPA/加权趋势）、学分绩点（designer 页）、选课、毕业设计：直接 POST `?doType=query&gnmkdm=…&layout=default` 返回的是页面 HTML（35–357 KB），无 JSON items；页面内也未观察到可复用的 XHR（数据可能在页面脚本里二次请求，需在页面内点「查询」后再抓）。

### 培养方案：接口下线，但汇总可解析（2026-12-31 更正）
- `/pyfa/*`、`/xsxxxggl/xsxxxggl_cxXsPyfa.html`、`/jxzxjh/*`、`/xsjhsy/*` 仍 404「系统维护页面」，**课程级培养方案明细接口确实不可用**。
- 但 `GET /xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default` 是**服务端渲染**，HTML 内直接带培养方案/学分要求汇总：
  - `平均学分绩点<!-- 平均学分绩点 -->（GPA）： <font ...> 3.516 </font>`
  - `计划总课程<!-- 计划总课程 -->&nbsp;96&nbsp; 门 通过<!-- 通过 -->&nbsp;13&nbsp; 门，未通过<!-- 未通过 --> &nbsp;0&nbsp;门；未修<!-- 未修 -->&nbsp;57&nbsp; 门；`
  - 另有「在读」「计划外 通过 N 门」
- 解析注意：关键字与数字之间夹着 `<!-- 注释 -->` 和**带数字属性的标签**（如 `<font size="4">`），正则必须用标签感知写法 `(?:[^0-9<>]|<[^>]*>)`，否则会把标签里的数字当成数据。
- 学分绩点页 `/design/viewFunc_cxDesignFuncPageIndex.html?doType=query&gnmkdm=N3050199&layout=default` 也是服务端渲染页面，但未见课程级数据。

### 其他线索
- 学生照片：`/photo/photo_cxEncodedXszp.html?type=2&encodeXhid=<密文>&zplx=rxqzp|rxhzp|syzp|bdzp`，需从学籍页拿 `encodeXhid`，暂未使用。
- 字典：`/query/query_cxNzxZdz.html?zdm=<代码>`（`DQXNXQ` 返回 code 0 无 data，需正确 zdm）。

---

## 2026-12-31 复核：学生信息查询页（N100801）的全部子页

上一轮我按 `/pyfa/*` 404 就断言「培养方案不可用」，是错的。N100801 页有 10 个标签，其中「培养方案」标签内部再嵌 iframe，返回 **PDF**。页面自身的脚本 `/js/comp/jwglxt/xjgl/xsxxgl/ckXsxx.js` 里暴露了全部子页地址：

| 标签 | 子页地址 | 实测 |
| --- | --- | --- |
| 培养方案 | `/jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html?jxzxjhxx_id=<方案ID>&fromXh_id=&gnmkdm=N100801` | **PDF**（`%PDF-`，~11KB）；方案 ID 从 N100801 页面 HTML 正则 `jxzxjhxx_id=(\d+)` 取 |
| 选课信息 | `/xsxxxggl/xsxxwh_cxXsxkxx.html` | **JSON items，69 条**；kcmc/kch/jsxm/jxbmc/jxdd/sksj/kcgsmc/kclbmc/kkxy |
| 学籍异动申请 | `/xjyd/xjydsq_cxXjydsq.html?doType=query&shzt=3` | **JSON items** |
| 成绩信息 | `/cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&doType=query` | 同成绩接口 |
| 等级考试 | `/xsxxxggl/xsxxwh_cxDjksxx.html` | 返回 2902B「错误提示」页，未定性（可能需功能开通或额外参数） |
| 奖励 | `/xsjcgl/jlxxwh_getXsJlxx.html` | 同上 |
| 处分 | `/xsjcgl/xscfxxwh_getXsCfxx.html` | 同上 |
| 家庭成员 | `/xsxxxggl/xsxxwh_cxXsjtcy.html` | 同上 |
| 学籍异动记录 | `/xsxxxggl/xsxxwh_cxXsxxjl.html` | 同上 |
| 专业信息 | `/xsxxxggl/xsxxwh_cxZxzyxx.html` / `_cxFxzyxx.html` / `_cxWzyxx.html` | 同上 |
| 学业预警 | `/xyyjgl/xyyj_cxXsbyjcbIndex.html` / `xyyj_cxXsxyxxLbIndex2.html` | 同上 |
| 学年/学期 | `/xsxxxggl/xsxxwh_cxXxqm.html` / `_cxXsxnjd.html` / `_cxBjxxList.html` | 未测 |

「错误提示」页是同一个 2902 字节壳页，换 Referer（`/jw-base/` 或父页）与补 `xh_id` 参数都不改变结果，判断为**功能未开通或需要页面内一次性令牌**，需要在真实页面里点标签后抓 XHR 才能定性。

### 插件实现：培养方案 PDF（0.2.0）

链路（与上表一致，写成可执行的最短路径）：

1. `GET https://jwxt.swust.edu.cn/xsxxxggl/xsgrxxwh_cxXsGrxx.html?gnmkdm=N100801&layout=default`
   - 头：`Referer: https://jwxt.swust.edu.cn/jw-base/`、`Accept: text/html,application/xhtml+xml`；`responseType: text`；`onHttpError: continue`（拿不到就只让下游字段为空）。
   - 这是「学生信息查询」页本体，「培养方案」是它的一个标签。
2. 从该页 HTML 取方案 ID：正则 `jxzxjhxx_id=(\d+)`，`group: 1`，`optional: true`、`default: ""`。
3. `GET https://jwxt.swust.edu.cn/jxzxjhgl/jxzxjhxxwh_cxDyJxzxjhxx.html?jxzxjhxx_id=<方案ID>&fromXh_id=&gnmkdm=N100801`
   - 该标签内部再嵌一层 iframe，**这个地址直接返回 PDF 文档本体**：响应体以 `%PDF-` 开头，实测约 11 KB，`Content-Type` 不是 HTML。
   - `responseType: base64`（运行时把响应字节编码成 base64 交给下一步），`onHttpError: continue`。
4. `pdf_text`：`maxPages: 30`、`maxChars: 60000`、`onFail: continue`。允许降级的失败码只有「内容不可用」三类——`PDF_TEXT_EMPTY`（扫描版无文本层）、`PDF_PARSE_FAILED`（加密/损坏）、`PDF_INPUT_INVALID`（拿到的不是 PDF，典型是 HTML 错误页）。
   - 结果对象形如 `{pageCount, extractedPages, pages: [{page, text, chars, truncated, error}], text, chars, truncated, truncatedPages, failedPages, textEmpty}`，正文在 `text`；流程用 `extract`（`format: json`、`path: text`）取出来。

v2 flow 没有 `if/else`，0/1 次抓取用「常量列表 + `filter_list` + `repeat`」表达：`set` 造一条 `{plan: "{{planId}}"}` → `filter_list`（`notEmpty: true`）得到 0 或 1 项 → `repeat over:` 该列表、`maxIterations: 1`；闸门为空时迭代 0 次，PDF 请求根本不会发出。

预算（`loginAndTimetable` 现状）：静态 **127** 步（解析上限 128）、**10** 次请求（本轮上限 16）、**1** 次 `pdf_text`（上限 2）；方案 ID 缺失时为 9 次请求、0 次 `pdf_text`。

输出字段：`planId`、`planPdfAvailable`（文本 `"true"` / `"false"`，由「有没有解析出正文」推得）、`planPdfText`（正文；失败或未取到时为「未获取到培养方案文档」）。

注意区分口径：
- 方案**文档正文** → 本条 PDF 链路；
- 计划课程**汇总数**与 GPA → 学业情况查询页 `/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515` 的服务端渲染文本；
- 课程级**明细列表**（逐门课程/学分/建议学期）→ 仍无可用接口，`/pyfa/*` 已下线。

### 经验教训
- 判断某功能「是否可用」不能只看猜出来的接口 404；正方把很多内容放在**页面内嵌套 iframe / PDF / 服务端渲染 HTML** 里，必须走一遍真实页面：SPA 路由 → 外层 iframe → 标签 → 内层 iframe。
- 页面自带脚本（`/js/comp/jwglxt/...js`）里通常有完整的子页地址表，比猜接口快且准。
