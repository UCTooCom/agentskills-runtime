# POC 结论记录（T-01 ~ T-04）

| 项 | 值 |
|---|---|
| 工程 | `web-admin-chat-tinyrobot-v1` |
| 日期 | 2026-11-16 |
| 阶段 | tasks → code 准入闸口（GATE-POC） |
| 结论 | **4/4 PASS**（源码级核实通过；运行时/浏览器项按 tasks T-17~T-19 由用户本地回传） |
| 本轮边界 | 只读核实，未改源码、未跑构建、未跑 `pnpm install` / `cjpm` |

---

## T-01 会话创建 / 前端工具注册必需性

**结论：PASS（基础聊天不依赖前端工具注册；注册必须使用方法名 `tools/register`）。**

证据：

1. `apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj:406-443` 的 `handleMethod()` 支持 `initialize`、`tools/list`、`tools/call`、`tools/register`、`tools/unregister`、`sendMessage`、`notifications/*`；**没有** `registerTool` 分支。
2. 同文件 `:925-1010` 的 `handleToolsRegister()` 注释明确：前端通过 `tools/register` 注册工具，兼容 `params.tools`（数组）、`params.tool`（单个）、以及 params 直接为工具对象。该动作只把前端工具写入 `FrontendToolRegistry` / Agent ToolManager，**不是聊天前置条件**。
3. `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/components/ChatRemoter.vue:265-280` 当前 POST 的 `method` 写的是 `'registerTool'`。按后端 `handleMethod()` 会落入 `Unknown method: registerTool`。这是**既有缺陷**，不是本次替换引入。

落地决策：

- 基础聊天不需要在首条消息前强制注册前端工具；`sessionId` 继续由 webmcp 会话流程产生并用于 LRT 登记。
- 新适配层若注册前端工具，必须发送 `method: 'tools/register'`，`params.tools: [...]`，端点沿用 `${agentRoot}/api/v1/uctoo/mcp/stream`。
- `addLrtSession(id)` 与 `@session-created` 语义保留。

---

## T-02 `ChatMcpServers` 与 webmcp 工具协议同构性

**结论：PASS（方法级同构；采用自定义 JSON-RPC adapter 规避 SDK 传输层差异）。**

证据：

1. 后端 `WebMCPProtocol.cj:409-440` 已支持 MCP 标准方法：`initialize` / `tools/list`（兼容 `listTools`）/ `tools/call`（兼容 `invokeTool`）/ `notifications/initialized`；`:532` 返回 `protocolVersion: "2025-11-25"`。
2. 端点：`apps/agentskills-runtime/src/app/routes/webmcp/WebMCPRoutes.cj:40,78` 注册 GET/POST `/api/v1/uctoo/webmcp/mcp`；`src/app/routes/uctoo/mcp/McpRoute.cj:25-27` 也接受 POST `/api/v1/uctoo/mcp/stream`。
3. vendored 默认适配器 `apps/web-admin/src/lib/tiny-robot/packages/chat/src/runtime/mcp/createDefaultMcpAdapter.ts:115-155` 用 `@modelcontextprotocol/sdk` 的 `StreamableHTTPClientTransport` + `client.listTools()` / `callTool()`；与后端方法名同构。
4. 传输层差异（SDK 的 `Mcp-Session-Id` 头、GET SSE 通道）未在后端做等价保证；因此不直接依赖 SDK transport。

落地决策：

- 本次实现**自定义 `ChatMcpRuntime` adapter**，用 `fetch` 直接 POST JSON-RPC 到 `getRuntimeMcpUrl()`，实现 `tools/list` / `tools/call`，不新增依赖。
- MCP 面板配置沿用 `ChatMcpServers`，但 `baseUrl` 由 `getRuntimeMcpUrl()` 注入，禁止写死域名。
- 运行时工具调用是否成功仍由 T-19 浏览器实测确认；本 POC 只判定“契约可落地”。

---

## T-03 GenUI 渲染迁移到 `ui.bubble.bubbleProvider`

**结论：PASS（类型契约与挂载点均存在；action 回传经适配层 `send()` 落地）。**

证据：

1. `apps/web-admin/src/lib/tiny-robot/packages/components/src/bubble/index.type.ts:288-297`：`BubbleProviderProps` 明确含 `contentRendererMatches?: BubbleContentRendererMatch[]`，且 `store?: Record<string, unknown>`。
2. `apps/web-admin/src/lib/tiny-robot/packages/chat/src/types/ui/options.ts:126`：`bubbleProvider?: Omit<BubbleProviderProps, 'store'>`，即调用方提供渲染器，store 由 Chat 内部提供。
3. `apps/web-admin/src/lib/tiny-robot/packages/chat/src/ui/messages/ChatMessages.vue:61-65` 构造 `bubbleProviderProps` 并 `:186` 传给 `TrBubbleProvider`，`store` 由 ChatMessages 自己补，迁移路径成立。
4. `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/components/TinyRobotChat.vue:749+` 已有 6 类 `contentRendererMatches`（GenUI 混合块、schema-card、HtmlArtifact、ReviewCard 等）与 `handleGenuiAction()`（`:653`）。

落地决策（对应用户闸口选择）：

- 抽取共享渲染器模块 `genuiBubbleRenderers.ts`，`TinyRobotChat.vue` **只改为引用**，不覆盖其 `linkifyTextNodes` 等本地修复；入口 B 不动。
- 新路由页把共享渲染器挂到 `ui.bubble.bubbleProvider.contentRendererMatches`。
- `GenuiCard` 的 `onSubmit` 从原 `handleGenuiAction()` 等价迁移：经适配层 `send()` / `bubble-event` 把 action 回传给后端；四档开关继续用 `config/genui-mode.ts` 单一状态源。
- 若迁移实测失败，按用户拍板走策略 A：在 `TrChat` 中复用既有 `TinyRobotChat.vue` 作为 bubble renderer，不换 `GenuiChat`。

---

## T-04 `@vueuse/core` 13.9 vs 10.11 冲突

**结论：PASS（不存在版本冲突；vendored 源码按 web-admin 的 10.11.1 解析）。**

证据：

1. `apps/web-admin/package.json:65` 固定 `"@vueuse/core": "^10.11.1"`；`apps/web-admin/node_modules/@vueuse/core/package.json:3` 实测版本 `10.11.1`。
2. `packages/chat/package.json` 声明 `^13.9.0` 只在 vendored monorepo 自身安装时生效；本项目通过 Vite alias 引用源码，不会触发该包的独立安装，也不需要 `pnpm install`。
3. chat 源码仅从 `@vueuse/core` 导入 `useBreakpoints`、`useWindowSize`（`ChatUI.vue:2`）、`useScroll`、`useEventListener`、`useResizeObserver`、`useMutationObserver`（`ui/messages/ScrollToBottom.vue:2`）。
4. 这六个 API 均存在于 web-admin 当前 `node_modules/@vueuse/core/index.d.ts`（分别见 `:762`、`:5376`、`:2722`、`:1906`、`:1786`、`:3320`）。

落地决策：

- 不新增依赖、不改 lock、不跑 `pnpm install`；alias 后由 web-admin 的 10.11.1 统一解析。
- 运行时是否出现重复实例/组合式 API 异常仍由 T-19 浏览器实测确认；静态门禁已排除版本缺失风险。

---

## 闸口结论与遗留项

- **GATE-POC = PASS**：允许启动 T-05 ~ T-16 的编码任务。
- 既有缺陷（P1，非本次引入）：`ChatRemoter.vue` 使用 `registerTool`，后端要求 `tools/register`。本次新适配层按正确方法实现；不回头修改入口 B。
- 运行时验证仍属 T-17（用户本地 `pnpm build:web`）、T-18（`genui-runtime-check.py`）、T-19（浏览器四档 / 出卡 / action / 双入口）三项，未执行前不宣称端到端通过。
