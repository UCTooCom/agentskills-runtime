# Agent 操作 Web 应用链路 —— 现状与问题分析

## 1. 背景

`webmcp-new-completion` 与 `webmcp-tool-chain` 两个 sdd 工程已基本完成 OpenTiny 技术栈与
agentskills-runtime（仓颉）的集成，并用 agentskills-runtime 替代了原开源项目 NestJS 后端中的
WebAgent 角色，充当 MCP 中枢层。

但"Agent 直接操作 Web 应用"这条能力在当前工程里**尚未端到端打通**：后端 Agent 能发现前端工具、
能决策调用，但调用指令送不到前端执行体，执行结果也回不来。

本文基于对以下三处代码的实际勘察，定位断点：

- `apps/agentskills-runtime/src/` 中 WebMCP 相关仓颉实现
- `apps/web-admin/web/src/` 中 TinyRobot / WebMCP 前端实现
- `apps/community-resources` 的 `reference/codelabs-opentiny-next-complete` 分支中的 `codelabs-demo` 完整示例

## 2. 现状盘点

### 2.1 后端 agentskills-runtime（仓颉）

| 组件 | 文件 | 状态 |
|---|---|---|
| WebMCPController | `src/app/controllers/uctoo/webmcp/WebMCPController.cj` | 已实现 |
| WebMCPProtocol | `src/app/services/webmcp/WebMCPProtocol.cj` | 已实现 |
| MenuDataProvider | `src/app/services/webmcp/MenuDataProvider.cj` | 已实现 |
| WebMCPRoutes | `src/app/routes/webmcp/WebMCPRoutes.cj` | 已实现 |
| FrontendToolAdapter | `src/skill/frontend_tool_adapter.cj` | 已实现 |
| WebMCPToolHelper | `src/tool/webmcp/WebMCPToolHelper.cj` | 已实现 |
| SSEConnectionManager | `src/tool/webmcp/SSEConnectionManager.cj` | 已实现 |
| PendingToolCallManager | `src/tool/webmcp/PendingToolCallManager.cj` | 已实现 |
| FrontendToolRegistry | `src/tool/webmcp/FrontendToolRegistry.cj` | 已实现 |
| WebMCPToolContext | `src/tool/webmcp/WebMCPToolContext.cj` | 已实现 |
| 后端内置工具 | `web_navigate_tool` / `web_notify_tool` / `web_request_approval_tool` | 已实现 |

已注册的 HTTP 端点（`WebMCPRoutes.cj`）：

```
POST /api/v1/uctoo/webmcp/mcp            streamableHttp（兼容 /api/v1/webmcp/mcp）
POST /api/v1/uctoo/webmcp/tool-result    前端回传工具执行结果
GET  /api/v1/uctoo/webmcp/sse            工具调用指令推送通道（EventSource）
GET  /api/v1/uctoo/webmcp/events         可重连事件流（lastEventId 回放）
GET  /api/v1/uctoo/webmcp/health
GET  /api/v1/uctoo/webmcp/remote
GET  /api/v1/uctoo/webmcp/client
```

已实现的调用语义（`WebMCPProtocol.handleToolsRegister` → `FrontendToolAdapter.invoke`）：

```
tools/register → FrontendToolRegistry.register()
                → agent.addFrontendTool()  → ToolManager 可发现
Agent 调用      → FrontendToolAdapter.invoke()
                → WebMCPToolHelper.executeToolCall(toolName, args, 120000, route)
                    ├─ 生成 callId
                    ├─ SSEConnectionManager.pushMessage(sessionId, "tool_call", data)
                    ├─ PendingToolCallManager.register(callId, ...)
                    └─ Condition.await 阻塞等待 /tool-result 唤醒（120s 超时）
```

**结论：后端链路是完整的。**

### 2.2 前端 web-admin

- 采用 **vendored NEXT-SDKs 源码**：`src/lib/webmcp-sdk/packages/{next-sdk, next-remoter, webmcp-cli, next-wxt}`，
  `package.json` 中以 `file:./src/lib/webmcp-sdk/packages/...` 引用，非 npm 官方版本。
- `src/App.vue` 已实现：
  - `navigator.modelContext.registerTool` 注册 3 个工具：`get_skill_content`、`navigate_url`、`system-overview`
  - `new WebMcpClient()` + `connect({ agent: true, builtin: true, url: MCP_URL, type: 'sse' })`
  - `handleToolResponse`：监听 `window` 消息 `next-sdk:tool-response` → `POST /tool-result`
- `src/components/ApprovalOptionsCard.vue` 监听 `next-sdk:tool-call`，仅处理审批类工具
- `src/mcp-servers/{entity,user,role,permission,menu,locale,chat}/tools.ts`：遗留的 `server.registerTool` 模式

依赖版本对比（对照参考实现 `codelabs-demo`）：

| 包 | web-admin | codelabs-demo | 差异 |
|---|---|---|---|
| `@opentiny/next-sdk` | `file:` vendored fork | `0.4.11` | fork，未跟随官方 |
| `@opentiny/tiny-robot` | `0.5.1` | `0.5.2-alpha.10` | 落后 |
| `@opentiny/tiny-robot-kit` | `0.5.1` | `0.5.2-alpha.10` | 落后 |
| `@opentiny/tiny-robot-chat` | **缺失** | `0.5.2-alpha.10` | 缺失 |
| GenUI SDK | **缺失** | `1.3.0` | 缺失 |
| `@mcp-b/webmcp-polyfill` | `^2.0.0` | 由 `initializeBuiltinWebMCP()` 提供 | 旧 polyfill |

## 3. 断点定位

### 断点 1【P0】专用 SSE 工具指令通道已被主动关闭

`src/App.vue` 的 `useWebAgentServer()` 中，`connectSSE(sessionId)` 的调用被注释移除，注释原文：

```
// v19 根治：移除 connectSSE(sessionId) 调用
// 根因：connectSSE 创建 EventSource 长连接，占用浏览器 fetch 的 keep-alive 连接池，
// 后续 _chatViaWebMCP 的 fetch 创建的新连接请求体在传输过程中丢失
// → 后端 req.body.size = 0 → 400 "Empty request body"。
```

后果：`GET /api/v1/uctoo/webmcp/sse` 无人连接 → `SSEConnectionManager` 中无该 sessionId 的连接 →
`WebMCPToolHelper.executeToolCall` 的 `pushMessage` 返回 `false` → 工具直接返回
`{"error":"操作推送失败，请刷新页面重试"}`。

即：**后端推送段断开，工具调用在第一步就失败**，且失败是"静默"的（只有 WARN 日志，用户侧表现为 Agent 回复"操作推送失败"）。

### 断点 2【P0】`tool_call` 没有通用执行方

即使 SSE 通道恢复，`App.vue` 收到 `tool_call` 后的处理是：

```js
window.postMessage({
  type: 'next-sdk:tool-call',
  callId, toolName, route, input: args
}, window.location.origin)
```

它只是**广播**出去，并不自己执行。而全局搜索 `next-sdk:tool-call` 的消费方只有两个文件：

- `src/App.vue`（发送方）
- `src/components/ApprovalOptionsCard.vue`（消费方，且只处理审批类工具）

代码中**从未调用** `document.modelContext.executeTool(...)`。

后果：`get_skill_content`、`navigate_url`、`system-overview` 以及任何业务工具都无人执行 →
`/tool-result` 永不触发 → `PendingToolCallManager` 必然等到 120 秒超时。

### 断点 3【P0】前端工具注册是否回传后端未确认

后端 `FrontendToolRegistry` 与 `agent.addFrontendTool` 依赖前端通过 MCP `tools/register` 上报工具定义。
`App.vue` 只调用了 `navigator.modelContext.registerTool`，是否经 `WebMcpClient` 代理模式自动同步到后端
**在当前代码中无法确认**，`webmcp-new-completion/tasks.md` 中 T-005（前端工具调用闭环）状态仍为"进行中"。

### 断点 4【P1】PageTool 未接入

`registerPageAgentTool` / `initializeBuiltinWebMCP` 仅出现在两处：

- vendored `src/lib/webmcp-sdk/packages/next-sdk/page-tools/`
- vendored `src/lib/webmcp-sdk/packages/webmcp-cli/src/inject/page-init.ts`（CLI 注入脚本）

**业务运行时从未调用**。业务页面也没有 `data-page-tool-id` / `data-page-tool-action` 标记。
因此 Agent 无法对未适配页面做元素查询、滚动定位和导航点击。

### 断点 5【P1】缺少 WebSkills 业务技能文档体系

参考实现在 `src/skills/<业务名>/SKILL.md` 中定义业务技能，由 `loadSkillWithDetails` + `skillPlugin` 装载，
让模型知道"什么时候用哪个工具、参数怎么填、结果怎么回答"。

web-admin 目前是把技能文档 raw import 成一个 `skills` 对象，再包成 `get_skill_content` 工具供模型拉取，
**没有按 WebSkills 规范组织，也没有 skillPlugin 装载**。

### 断点 6【P1】GenUI 未真正落地

vendored `next-remoter/src/components/TinyRobotChat.vue` 保留了 `GenUISwitch`，但同一文件注释写明：

```
// 注：genui-sdk-vue 依赖已移除（上一发布版本无此依赖，且会引入整个 OpenTiny 低代码引擎栈）
```

且 `genuiUrl` 硬编码指向 `https://agent.opentiny.design/api/v1/ai/prompt`（OpenTiny 官方服务）。
`package.json` 中无 GenUI SDK 依赖。

### 断点 7【P2】`src/mcp-servers/` 是旧版接入方式

`src/mcp-servers/*` 使用 `server.registerTool` 注册 entity / user / role / permission / menu / locale / chat
等工具，属于 `WebMcpServer` 旧模式。OpenTiny 官方文章《从开发到运行》第 3.2 节已明确接入方式发生演进：

> 现在更推荐开发者围绕标准 `document.modelContext` 注册 WebMCP Tool，NEXT-SDKs 则通过 Polyfill
> 等能力补齐当前浏览器支持。

两套注册方式并存，工具来源不唯一，是后续维护的隐患。

## 4. 根因判断

整条链路可以拆成五段：

```
① 前端注册工具 → ② 上报后端注册表 → ③ Agent 决策并推送指令 → ④ 前端执行 → ⑤ 结果回传
```

当前状态：

| 段 | 状态 | 说明 |
|---|---|---|
| ① 前端注册 | ✅ | `navigator.modelContext.registerTool` 已用（3 个工具） |
| ② 上报后端 | ⚠️ 未确认 | 依赖 WebMcpClient 代理模式自动同步，无显式代码 |
| ③ 推送指令 | ❌ | 专用 SSE 通道被关闭（断点 1） |
| ④ 前端执行 | ❌ | 无执行方，未调用 `executeTool`（断点 2） |
| ⑤ 结果回传 | ⚠️ 空转 | `/tool-result` 端点与前端 `handleToolResponse` 都在，但无结果可回传 |

**根因：③④ 两段同时断开，导致 ⑤ 永远拿不到结果，整条闭环不成立。**
后端实现是完整的，问题集中在前端执行侧与传输通道选型。

## 5. 遗留风险

1. **v19 的规避方案不能直接回退**。当初移除 `connectSSE` 是为了修 "Empty request body"，
   简单恢复 EventSource 会让该问题复发。需要换传输方案或先根治根因。
2. **vendored fork 与官方版本脱节**。`next-sdk` / `next-remoter` 是本地 fork，
   官方 0.4.11 / tiny-robot-chat 0.5.2 的新能力（本地 chat runtime、MCP adapter、PageTool 新 API）拿不到。
3. **`web_navigate` 等后端内置工具与前端工具的边界未收敛**。`webmcp-tool-chain` 已提出
   "后端内置工具应重新定位为前端工具"（REQ-TC-06），但当前仍是两套并存。

## 6. 问题分析结论

需要一次专项工程，目标是把"Agent 操作 Web 应用"做成端到端可用，具体要解决：

1. 选定一条**可靠的指令下行通道**替代被关闭的专用 SSE（候选：MCP 传输复用 / WebSocket / 恢复 SSE 并根治根因）
2. 补上**前端工具执行器**，真正调用 `document.modelContext.executeTool` 并回传结果
3. 明确**工具注册上报后端**的机制并验证
4. 接入 **PageTool**，覆盖未适配页面的查询、定位、导航
5. 建立 **WebSkills 业务技能文档**体系
6. 评估 **GenUI** 与 **tiny-robot-chat 版本升级**的必要性

详细方案见 `research.md`、`spec.md`、`design.md`、`tasks.md`。

---

## 7. 2026-11-23 实测根因迭代：CDP 独立浏览器 + 前端上报断链（T-013 续）

> 本节为 2026-11-23 实测后的追加分析。串号工程 `chat-transport-unified-v1` 已关闭 P0 闸口，
> 但 WebMCP 操作页面仍失败。证据：`logs/agentskills-runtime-20261123-050146.log` +
> 截图 `webmcp_operation_fail.png` / `webmcp_operation_fail1.png`。

### 7.1 实测现象

用户让 agent 通过 WebMCP 查 entity 表含 open 的数据，agent 反复另起独立 Chrome（只有 `chrome://new-tab-page/`），
被护栏拒绝后改走 `psql` 直连数据库作答 —— **界面操作目标未达成**。

日志链路：
- L5414 / L6876：`webmcp-cli state` → 连到独立实例，`activeTabid=EDC12F3C…`，只有 1 个新标签页
- L6865：agent 思考「`navigate_url` 等前端所注之器，不在吾可调之列」
- L6839-6840：`webmcp-cli tabs open http://localhost:3031` → `cli_tool.cj:100` 护栏拒绝（"would lose login session"）
- L6917-6930：agent 结论「所连者既非主公之会话，故无从取得页面级工具」，转 psql

### 7.2 根因 A（浏览器靶子错）：CLI 默认 CDP 独立实例，无登录态

`webmcp-cli/src/browser.ts`：`getCdpPort()` 默认 9222；`getWorkspaceDir()` → `~/.webmcp_chrome_profile`；
`connectBrowser()` L358 端口无响应时 spawn 全新 Chrome。该实例：
- 无用户 Cookie / SSO / 已登录 tab → 打开后台必被踢到登录页
- `injectDomainTools()` L593 按 hostname 找预置工具 bundle，`chrome://new-tab-page/` 无 bundle → 只有 `page-agent-tool`，**没有 `navigate_url` 与 entity 领域工具**

三层死锁：CDP 独立浏览器无工具 → 护栏拒绝打开同源页 → 提示用页面级工具 → 独立浏览器里没这个工具。

### 7.3 根因 B（B 方案验证结果）：前端工具上报链从未触发 —— `createMcpServer()` 未调用

**B 方案（agent 直接调用页面工具）当前不成立。** 后端机制其实完整，断点在前端上报的源头。

后端已就绪（代码实证）：
| 环节 | 文件:行 | 状态 |
|---|---|---|
| `tools/register` 处理 + `addFrontendTool` 注入 | `WebMCPProtocol.cj:950-1081` | ✅ 已实现 |
| `getTools()` 合并前端工具 | `WebMCPProtocol.cj:634-645` | ✅ 已实现 |
| `FrontendToolRegistry` | `src/tool/webmcp/FrontendToolRegistry.cj:59` | ✅ 已实现 |
| `tools/list returning 75 tools` | 日志 L3871 / L9685 | ✅ 有响应（但 75 个全是内置+skill，无页面工具） |

前端断链（关键发现，逐层实证）：
```
mcp-servers/index.ts:33  createMcpServer()          ← 主应用从未调用（仅 doc-ai demo 包调用）
  → 内部 registerXxxTools(server) 未执行
    → server.registerTool 重写版 :122 不触发 → registeredTools Map 为空
      → getRegisteredToolsForBackend() :75 返回 []
        → useWebmcpChatRuntime.ts:367  `if (!tools.length) return` 早退
          → :368 `postJsonRpc('tools/register', …)` 永不执行
            → 日志 tools/register 0 次（已核验）
              → 后端 FrontendToolRegistry 空 → agent.tools 无页面工具
```

**这与原断点 3「前端工具注册是否回传后端未确认」完全对应，现可确定回答：未回传，原因是 `createMcpServer()` 从未在主应用启动链调用。**

> **2026-11-23 修复（T-014，已编码待实测）**：App.vue onMounted 增加 `await createMcpServer()` 填充 Map，
> 并新增启动期 `reportFrontendTools()` 直发 `tools/register`（覆盖不触发 ensureSession 的悬浮窗入口）。
> 详见 `tasks.md` T-014 实施记录。未编译、未实测。

证据要点：
- `grep -rn createMcpServer src/` 仅 doc-ai 系列 demo 包有调用；`App.vue` / `main.ts` 无调用
- `registeredTools` Map：`:117 / :127` 有 `.set()`，但填充点全在 `registerFrontendTool()` / `server.registerTool` 重写版内，二者依赖 `createMcpServer()` 中的 `registerXxxTools(server)` 触发
- `main.ts:20` 只有 `initializeBuiltinWebMCP()`（polyfill 注入），没有 MCP server 工具注册
- agent 工具清单日志仅见 `cli_execute` / `file_read` / `python_execute` 等内置工具；`navigate_url` 5 次出现全是 agent 思考链中"不在可调之列"的描述，非工具清单项

### 7.4 对原「五段链路」状态的更新

| 段 | 原判定（problem-analysis §4） | 2026-11-23 实证更新 |
|---|---|---|
| ① 前端注册 | ✅ | ⚠️ 部分：polyfill 自注入有，业务工具 `registerXxxTools` 未执行 |
| ② 上报后端 | ⚠️ 未确认 | ❌ **确认断开**：`tools/register` 0 次，`createMcpServer()` 未调用 |
| ③ 推送指令 | ❌ | ❌ 未变（依赖 ②） |
| ④ 前端执行 | ❌ | ⚠️ `tool-executor.ts` 已实现，等待 ②③ |
| ⑤ 结果回传 | ⚠️ 空转 | ⚠️ 未变 |

### 7.5 与 PC 客户端零插件方案的关系

见新增 `research.md §7`：PC 客户端内嵌 web-admin 已自带 polyfill 与登录态，
但**同样受 7.3 的 `createMcpServer()` 未调用断链影响** —— 即"零插件"能解决浏览器靶子问题（7.2），
却不能自动解决工具上报问题（7.3）。两条断链需分别修复。

---

## 8. 2026-11-23 第二轮实测：T-014 补调用后仍未闭环

### 8.1 证据（用户人工重编 web + 重启 runtime 后）

| 项 | 结果 | 来源 |
|---|---|---|
| 构建产物含 T-014 代码 | ✅ `index-BzEnsdQF.js` 含 `[App] tools/register 上报成功` / `createMcpServer 完成`，dist 时间 09:15 晚于源码 07:53 | dist 静态核对 |
| runtime 收到 `tools/register` | ❌ **0 次**（全日志 3770 行仅 2 次 `completion/complete`，无 initialize / tools/list / tools/register） | `logs/agentskills-runtime-20261123-092306.log` |
| 后端注册日志 | ❌ 无 `Registered frontend tool to registry` / `tools/register completed` | 同上（全量 grep） |
| agent 行为 | 仍调用 `webmcp-cli` / `cli_execute`，经 CDP 9222 独立 Chrome 新 tab（`chrome://new-tab-page/`），在空白页注入 page-agent-tool | 截图 `webmcp_operation_fail2.png` |
| 用户诉求句 | "请帮我查询 link 列包含 open 的数据，指定使用 webmcp 标准的智能体操作 web 方式" | 截图 `webmcp_operation_fail3.png` |
| agent 自述 | "`navigate_url` 不在我当前可调用之器列（`tools/list` 中未见）"；最终回答"未闭环（受阻，未取到数据）" | 日志 :3007 / :3002 |

### 8.2 根因（在 7.3 之上再进一层）

1. **上报链仍未触发**：T-014 只加了 `await createMcpServer()` + `reportFrontendTools()`，但
   - `getRegisteredToolsForBackend()` 只读 `mcp-servers/index.ts` 的 `registeredTools` Map；
   - 该 Map 由 `server.registerTool` 重写版填充，而 agent 实际能执行的是 `document.modelContext` 里的工具（polyfill），两者**不是同一个注册表**；
   - 若 `createMcpServer()` 的 `await rawServer.connect(...)` 挂起或注册阶段抛错，后面的上报被整段跳过；即便不挂起，Map 来源也不等于可执行来源。
2. **启动期未登录**：日志 09:23:27 页面首次加载时 `No token`，此时上报即便发出也没有可用身份；登录态变化后原实现没有重报点。
3. **页面级工具晚注册**：`entity-table` 的 `query-entity-list` 在路由挂载时才 `document.modelContext.registerTool`，一次性启动上报覆盖不到。

### 8.3 结论

T-014 的"补 `createMcpServer()` 调用"是必要但**不充分**条件。B 方案前置未通过，
不能据此宣称 B 失败——真正没验证到的是"agent 有页面工具可调"这一状态本身。
本轮新增 T-016：直接从 `document.modelContext.getTools()` 取可执行工具上报，
并在登录态变化 / `toolschanged` 时重报，解除 `createMcpServer()` 对上报链的阻塞。

---

## 9. 2026-11-23 第三轮实测：上报链已通，断在 tool_call 下行消费

### 9.1 证据（logs/agentskills-runtime-20261123-214125.log、截图 fail4.png）

- 21:54:26 / 21:54:35 两次 `tools/register` 各成功 **23** 个工具；21:55:34 `tools/list returning 97 tools`，
  其中含 `query-entity-list` / `navigate_url` / `page-agent-tool`，且日志出现 `Synced frontend tool to Agent ToolManager`。
  ⇒ **T-016 已实测通过**，B 方案前置（agent 有页面工具可调）成立。
- 用户场景：Chrome 登录 demo 管理员，火车票查询成功（走脚本/WebFetch），随后用 WebMCP 查 entity 表失败；
  Edge 登录 test1，天气查询成功。说明聊天与会话隔离正常，问题只在"agent → 页面工具"这一段。
- 22:30:41 起 agent 直接调用 `page-agent-tool`（browserState、searchTree）与 `query-entity-list`
  （filter `{"link":{"$contains":"uctoo"}}`），不再新开 9222 浏览器。⇒ 上报链与工具发现都成功。
- 但四次调用全部 `tool_call timed out`（120s），日志中 **0 次 `WebMCP tool-result request received`**，
  agent 最终回答"前端通道凡四度逾时…检索未曾发起"。21:57 的 `get_connection_status` 也曾超时，同因。

### 9.2 根因：推到了 /events，却只有 /sse 的监听器

- 后端 `WebMCPToolHelper.executeToolCall` 经 `SSEConnectionManager.pushMessage(sessionId, "tool_call", ...)`
  下发指令；`pushMessage` 返回 true（日志 `tool_call pushed`），说明 `/events` 订阅确实在线。
- 本轮 runtime 日志只有 `Events replay (reconnectable SSE) request received`（49 次），
  **没有一次 `/sse` 连接**。前端 `App.vue:connectSSE()` 监听的正是 `/sse`，从未生效。
- 真正在用的两条 `/events` 消费端都只处理 `lrt_event`：
  `composables/useLrtEvent.ts`（EventSource）与 `eventStream.ts`（lrtOnly 模式的 fetch 流）。
  `tool_call` 帧到达即被丢弃 → 没有执行、没有 `/tool-result` → 后端阻塞到 120s 超时。

### 9.3 结论与修复

这是**断点 2（指令下行消费）**，与已修复的上报链是两件事。新增 T-017：补一条统一
`tool_call` 下行桥，把 `/events` 的 `tool_call` 帧转成 `next-sdk:tool-call` 交给已启动的
`tool-executor.ts` 执行；两条 `/events` 订阅都接入并按 callId 去重，避免重复回传。

---

## 10. 第四轮实测：T-017 通过，crontab 失败是"工具晚注册未重报"

### 10.1 证据（同一日志续写至 18294 行，截图 webmcp_operation_half_success.png）

- 23:50 起连续 **21 次 `WebMCP tool-result request received` + `Tool result handled`**，
  且自 22:39 之后 **0 次 `tool_call timed out`** ⇒ **T-017 实测通过并关闭**。
- Edge/test1：直接调 `query-entity-list`，agent 返回 link 含 test 的两条记录（截图右侧），
  全程不新开 9222；说明"上报 → 发现 → 下发 → 执行 → 回传"整条闭环成立。
- Chrome/demo：agent 用 `navigate_url` 进 crontab 页后 `page-agent-tool` 报 404，
  随后多次用 `fetch('/api/v1/uctoo/crontab?limit=1&page=1')` 得到 404，
  最终自述"crontab 前端管理页未生成、后端 CRUD 路由未注册"。
- 但日志 :16187 显示 23:47:12 页面正常请求 `GET /api/v1/uctoo/crontab/10/1` 且通过权限校验；
  截图左侧 crontab 表也有真实数据。⇒ agent 的"后端未注册"结论是**用错分页 URL 形状**导致的误判。

### 10.2 真正的 crontab 断链

1. **页面工具没进工具清单**：全日志 `query-crontab-list` **0 次命中**；`tools/register` 始终是
   23 个工具（含 `query-entity-list`）。crontab-table.vue 明明在 `onMounted` 调
   `registerPageTool({ handlers: { 'query-crontab-list': ... } })`，但没有触发重报。
2. **重报监听挂错事件**：`@mcp-b/webmcp-polyfill` 的 `notifyToolsChanged()` 在**主 context**
   派发 `toolchange`，而 `toolschanged` 只派发在 `navigator.modelContextTesting`（testingShim）。
   T-016 的 App.vue 只监听 `document.modelContext` 的 `toolschanged` → 永远收不到。
   entity 工具之所以在清单里，是因为 entity 页在启动首轮上报前就已挂载（子 onMounted 早于父）。
3. **即便注册了也拿不到数据**：crontab 的 `query-crontab-list` 没有 `tools` 元数据
   （agent 只看到空 schema），只支持 `equals` 过滤（用户要"名称包含 test"），
   且只返回"查询成功，页码 X"，不返回任何行数据。

### 10.3 次生问题

- `navigate_url` 到 `/vue-pro/database/uctoo/crontab` 落到 404，而用户从菜单打开同一路由正常：
  动态菜单路由尚未就绪时 catch-all 抢先匹配。
- 技能文案缺少 v4 分页路径提示，导致 agent 用 `?limit=&page=` 探测并误判后端缺失。

### 10.4 实测收敛（2026-11-24）

用户重编 web 后复测：Chrome/Edge、管理员/普通用户均可正确通过 WebMCP 操作 web 应用。
T-018 的三项根因（工具变更监听接错事件、crontab 工具无元数据/无数据返回、navigate_url 404）
均已被修复覆盖，无残留现象。

补充根因一条：本轮曾出现 web 白屏，控制台 `Cannot access 'constant' before initialization at index.ts:12:8`。
系路由模块循环依赖 `router/index → constant → 布局 → store → router/index` 使 Rollup 把
`constant` 定义排到 `createRouter` 之后（产物中使用点 11313275 < 定义点 11365999）造成 TDZ。
已通过将 `DefaultLayout` / `PublicLayout` 改为异步组件断环解决；这是 T-018 能被实测的前提。
