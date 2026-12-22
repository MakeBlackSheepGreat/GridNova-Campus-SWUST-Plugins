# swust-auth

从主应用 `lib/auth/` 与 `lib/net/rsa.dart` 迁出的西南科技大学统一身份认证源码：`unified_auth.dart`（CAS 手机号/动态码登录、票据与会话）、`user_agents.dart`（校内站点浏览器标识池）、`rsa.dart`（登录公钥加密）、`session.dart`（带 Cookie/重定向/原始字节与校本代理规则的 HTTP 会话）。

过渡归档：仍使用旧宿主相对导入，需接入外部插件运行时或独立 Flutter 包后再发布为 `.gnplugin`。