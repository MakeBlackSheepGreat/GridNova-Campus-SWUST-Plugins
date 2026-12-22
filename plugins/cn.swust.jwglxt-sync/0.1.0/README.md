# 西南科技大学教务同步（实验） 0.1.0

- 插件 id：`cn.swust.jwglxt-sync`
- 状态：**实验源码包，尚未签名、未上架 catalog、未用真实账号验证**。
- 纯声明式 flow v2：不包含 Dart/JS/ArkTS 或任意文件/进程能力。
- 网络权限：`network.request` 仅限 `https://cas.swust.edu.cn` 与 `https://jwxt.swust.edu.cn`。
- 流程：读取 JWGLXT 登录入口 → 提取 CAS execution → 表单提交账号密码 → 断言语义成功（最终域为 jwxt 且无密码错误）→ 请求 `N2151` 课表 JSON → `map_records` 转成中性 courses/sessions → emit 标准性输出。
- 已知限制：当前仅密码流程，未处理需要图形验证码的账号；`endSlot` 假定节次文本含 `-` 范围；课程 id 依赖课表返回的 `kch`；只抓取指定学期课表，成绩/考试/学籍/培养方案未迁移；尚未接入正式运行器与预览确认 UI，不能用真实外部账号完成验收。
- 下一步：使用合成 CAS/JWGLXT 服务验证 JSON 流程，再补可选验证码分支、单节次解析、成绩/考试映射与正式 runner，通过真实用户授权测试后再打包签名上架。
