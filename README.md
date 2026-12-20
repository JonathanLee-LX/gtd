# 个人 GTD 工作台

全栈待办：React SPA + Hono API + D1 + MCP，部署在 Cloudflare Workers。

网页和 AI 助手共用同一套 `TaskService`。第一版覆盖 GTD 工作台（收件箱、项目、优先级、截止日期、今日焦点）和个人 MCP Token。产品内自然语言建任务刻意放到后面。

## 栈

- Cloudflare Workers + Vite + React
- Hono + Zod
- D1 + Drizzle
- Better Auth（邮箱密码，session 在 D1）
- MCP：`/mcp` Streamable HTTP JSON-RPC

## 本地

```sh
cd gtd
cp .dev.vars.example .dev.vars   # 已有则跳过
pnpm install
pnpm db:migrate:local
pnpm test
pnpm dev
```

打开 http://localhost:5173。公开注册默认关闭；本地若需注册，在 `.dev.vars` 设置 `ALLOW_SIGNUP=true`。MCP 说明见 `docs/mcp.md`。情境标签约定（`@电脑` / `@出门` / `@电话`）见 `docs/gtd.md`。

## 部署

远端 D1 `gtd` 已创建（`database_id` 在 `wrangler.json`）。本地开发继续用 `.dev.vars` 里的 `BETTER_AUTH_URL=http://localhost:5173`。

```sh
pnpm wrangler secret put BETTER_AUTH_SECRET
pnpm db:migrate
pnpm run deploy
```

线上地址：https://gtd.livs.top

Worker 固定在 `aws:ap-southeast-1`（`wrangler.json` 的 `placement.region`，不能和 `mode` 一起写），让执行靠近 D1 主库。曾经用 Smart Placement（`mode: smart`），但来自 AMS/IAD 的流量太低，分析结果不稳定；2026-10-17 的 2 次部署和 3 个 secret 版本重置了分析，Worker 退回美东本地执行（`cf-placement: local-IAD`），每次 D1 往返都要跨到 APAC。现在的区域是只读探针量出来的：请求从 IAD 进入，新加坡（`remote-SIN`）一批 D1 中位数约 9.5ms，快于香港和东京；备选是 `aws:ap-east-1`。回滚改回 `"mode": "smart"` 即可，不动数据。`run_worker_first` 覆盖 `/*`（`/assets/*` 除外），所以 HTML 和 `sw.js` 也到这个区域：上海打开页面没有多一跳，美东和欧洲会多一跳。

推到 `main` 之后，部署工作流会请求 `https://gtd.livs.top/api/health`（现成接口，不读 D1），确认响应头 `cf-placement` 以 `remote-` 开头，最多等 15 分钟。

旧地址 `https://gtd.jonathanleelx.workers.dev` 只为兼容保留：页面会 307 跳到 gtd.livs.top（登录接口 308），`/mcp` 和带 Bearer Token 的 `/api/*` 在旧地址上仍可用，但新配置请一律用 gtd.livs.top。登录 cookie 只认 gtd.livs.top，这样浏览器、桌面端、手机只有一份登录态（#82）。

**登录只能在 https://gtd.livs.top 上进行**：workers.dev 旧地址和 Cloudflare 预览地址（`<版本>-gtd.<子域>.workers.dev`）上登录不可用（不在 trustedOrigins 里），请改用 gtd.livs.top。

Google 登录要同时配置 `GOOGLE_CLIENT_ID` 和 `GOOGLE_CLIENT_SECRET`（本地放 `.dev.vars`，生产用 `wrangler secret put`）。Google Cloud 里的授权回调是 `https://gtd.livs.top/api/auth/callback/google`，本地再加 `http://localhost:5173/api/auth/callback/google`。登录页默认只显示「用 Google 登录」。邮箱登录收在「使用邮箱登录」后面，点开才出现。没配这两项时，点 Google 按钮会说明还没有配置。公开注册关闭时，Google 只能登录已经存在的账号。这时已有账号的本地邮箱即使还没验证，只要 Google 返回同一已验证邮箱，也会关联进去。公开注册打开时，本地邮箱必须已经验证，Google 才会关联到已有账号。桌面壳加载的是同一张网页，所以也会出现这个按钮。

产品内 AI 走 Cloudflare Workers AI（`wrangler.json` 里已绑定 `AI`），不需要外部 API key。模型在 `src/worker/services/ai.ts` 的 `AI_MODEL` 常量里可换。

### GitHub 自动部署

推送到 `main` 会跑 GitHub Actions：先测试，再应用 D1 迁移并 `wrangler deploy`。部署成功后从 runner 请求 `https://gtd.livs.top/api/health`，确认 `cf-placement` 以 `remote-` 开头（最多等 15 分钟，否则失败）。

仓库 Secrets（Settings → Secrets and variables → Actions）：

- `CLOUDFLARE_ACCOUNT_ID`：Cloudflare 账号 ID
- `CLOUDFLARE_API_TOKEN`：权限至少包含 **Edit Cloudflare Workers** 和 **D1 Edit**

创建 Token：https://dash.cloudflare.com/profile/api-tokens

`BETTER_AUTH_SECRET` 已写在 Worker secrets 里，部署不会覆盖。

生产环境 `BETTER_AUTH_URL=https://gtd.livs.top` 写在 `wrangler.json` 的 `vars` 里（不是密钥，不要再用 `wrangler secret put` 设同名值，会冲突）。本地开发不受影响：请求来自 `localhost` / `127.0.0.1` 时始终用请求自己的 origin，`.dev.vars` 里的 `BETTER_AUTH_URL=http://localhost:5173` 也会覆盖 `vars`。


## iOS 应用

原生 SwiftUI 客户端，直接调用现网 REST，不加载网页，也不复制业务逻辑。打开、运行和验收见 [`docs/ios.md`](docs/ios.md)。

```sh
open ios/GTD.xcodeproj
```

## 桌面壳（Tauri）

原生窗口加载**现网** GTD（同源，无第二 API 基址）。本地 `dev` / 打包见 [`docs/desktop.md`](docs/desktop.md)。

```sh
pnpm install
pnpm desktop:dev    # 打开现网窗口
pnpm desktop:build  # 打包（需本机 Tauri 依赖）
```

## 阶段

0. 脚手架（本仓库）
1. schema / auth / REST
2. GTD Web
3. MCP Token
4. Cloudflare 部署
5. 产品内 AI（xAI：自然语言 → 草稿 → 确认写入）
