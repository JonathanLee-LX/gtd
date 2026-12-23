# iOS 应用（SwiftUI）

iOS v1 是原生 SwiftUI 客户端，直接调用现网 REST（`https://gtd.livs.top`）。它不加载网页，也不复制 `TaskService`。业务规则仍只在 Worker 的 service 里。

客户端不能设置 `source`。登录走 Better Auth 的会话，和浏览器一样；服务端把这类请求记成 `human`。不要改用 MCP Token 登录：Token 入口的 `source` 是 `mcp`。

登录页默认只显示「用 Google 登录」。邮箱密码仍可用，要点「使用邮箱登录」才出现，点「收起邮箱登录」可以再藏回去。键盘上方有「完成」，点输入框以外的空白处也会收起。截止日期用日期选择，不用手打 `YYYY-MM-DD`。服务器配好 `GOOGLE_CLIENT_ID` 和 `GOOGLE_CLIENT_SECRET` 之后，这个按钮才会真正打开 Google 授权；没配时点下去会说明还没有配置。应用先向 `/api/auth/sign-in/social` 要授权地址，把这次响应里的 state cookie 放进内置浏览器，再打开 Google；授权成功后把会话 cookie 交回 `HTTPCookieStorage`，后续请求和邮箱登录用同一份会话。公开注册关闭时，Google 只能进入已经存在的账号。

## 能做什么

- 邮箱密码登录、Google 登录、保持会话、退出
- 今日焦点、收件箱、下一步、已安排、等待、将来
- 项目、搜索（含 `@` 情境标签）、周回顾
- 任务详情自动保存、完成、删除
- 附件：点「添加附件」后从相册或文件选择图片 / PDF，上传仍经 Worker 代理
- 设置：提醒时间、API Token、归档项目、回收站
- 智能记下：调用现有 `/api/ai/parse` 与 `/api/ai/commit`

## 这一版不做

- App Store 上架、推送证书、Apple 登录
- 通行密钥：仍只在 `gtd.livs.top` 网页上使用
- 离线数据库、后台同步
- 用网页套壳代替原生界面

网页推送仍按 `docs/notifications.md`。iOS 应用可以改同一份提醒设置，但系统推送订阅还在已安装的网页应用上。

## 打开和运行

需要 macOS 和 Xcode。工程由 `ios/project.yml` 生成，仓库里也提交了生成后的 `ios/GTD.xcodeproj`。

```sh
# 若改了 project.yml
xcodegen generate --spec ios/project.yml --project ios

open ios/GTD.xcodeproj
```

在 Xcode 里选 iPhone 模拟器，运行 `GTD`。

命令行：

```sh
xcodebuild -project ios/GTD.xcodeproj -scheme GTD \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

默认服务器是 `https://gtd.livs.top`。登录页可以改服务器地址，方便连本地 `http://localhost:5173`。模拟器访问本机用这个地址即可。

本地要先有账号。生产默认关闭注册；本地在 `.dev.vars` 打开 `ALLOW_SIGNUP=true` 后，可用登录页注册，或先在网页注册。

指向本地服务器启动：

```sh
xcrun simctl launch booted dev.jonathanleelx.gtd -GTDBaseURL http://localhost:5173
```

## 会话

- Cookie 存在系统的 `HTTPCookieStorage`，退出应用再打开，7 天内用过应仍保持登录。
- 只有 `/api/me` 返回 401 才回到登录页。断网或 5xx 显示重试，不把人踢出去。
- 请求会带 `Origin`，值为当前 API 源，这样 Better Auth 的来源检查能通过。这不是第二套登录协议。

## 验收

1. 打开应用，看到原生登录页，不是网页。
2. 用现有账号登录，进入今日。
3. 新建一条下一步，完成后列表里消失，并有触感反馈。
4. 收件箱记一条，整理成下一步。
5. 打开任务详情，改标题后不点保存，返回再打开，标题还在。
6. 杀掉应用再打开，仍保持登录。
7. 退出后回到登录页。
8. 抓包或看请求体：创建和更新任务都不带 `source`。
