# Agent 操作 Web 应用链路闭环 —— 设计文档

## 1. 设计目标

把 `problem-analysis.md` 中定位的六个断点补齐，使"Agent 操作 Web 应用"端到端可用。
核心是解决两件事：**指令怎么可靠地下行**（断点 1）、**下行后谁来执行并回传**（断点 2）。

## 2. 关键设计决策

### 决策 1：指令下行通道选型 —— 复用 MCP 传输（方案 B）

#### 背景

`WebMCPToolHelper` 当前通过 `SSEConnectionManager.pushMessage(sessionId, "tool_call", data)` 下行，
依赖前端建立 `GET /api/v1/uctoo/webmcp/sse` 独立 EventSource。该连接已在 v19 被移除，
原因是它会导致后续 fetch 请求体丢失（"Empty request body"）。

#### 候选对比

| 方案 | 改动量 | 风险 | 结论 |
|---|---|---|---|
| A 恢复独立 SSE + 根治根因 | 小（后端不动） | 根因未明，排查成本高；仍多占一条长连接 | 不采用 |
| **B 复用 MCP 传输** | 中（改后端消息路由 + 前端收发） | 中，需扩展 MCP 层消息 | **采用** |
| C 改用 WebSocket | 中（新增 WS 会话映射） | 中，需维护双通道映射 | 备选 |

#### 方案 B 说明

前端 `WebMcpClient` 已与后端建立 MCP 连接（`client.connect({agent:true, builtin:true, type:'sse'})`）。
该连接本身就是会话级的、双向的：前端用它发 MCP 请求，后端用它推 MCP 响应与通知。
tool_call 可以作为**服务端发起的 MCP 请求**在同一连接上下行，无需新增长连接。

需要解决的核心问题：**MCP 标准中 `tools/call` 是客户端→服务端方向**，
服务端→客户端的主动请求在标准 MCP 中只有 sampling / roots / elicitation 三类。

#### 解决办法（两选一，建议在 T-002 中验证后定稿）

- **B1（推荐）：扩展自定义 MCP 方法 `webmcp/toolCall`**
  后端通过已建立的传输发送 `{jsonrpc:"2.0", id, method:"webmcp/toolCall", params:{callId,toolName,arguments,route}}`，
  前端 `WebMcpClient` 侧注册该方法处理器，执行后以 JSON-RPC 响应回传结果。
  优点：语义清晰、请求-响应天然配对了 callId 问题、不污染标准方法。
  代价：引入一个非标准方法名（但 WebMCP 本身仍在演进，官方也保留了自有扩展空间）。

- **B2：复用 `tools/call` 反向调用 + `/tool-result` 回传**
  后端把 tool_call 作为通知（无 id）下推，前端执行后仍走 `POST /tool-result`。
  优点：后端 `WebMCPToolHelper` 与 `PendingToolCallManager` 完全不用改。
  代价：通知无 id，仍需 callId 做应用层配对；前端仍要发一次 HTTP POST。

**建议先按 B2 落地打通闭环（改动最小、风险最低），在闭环验证通过后再评估是否演进到 B1。**
B1 的价值在于把结果回传也并入同一连接，可省掉一次 HTTP 往返并简化 callId 匹配。

### 决策 2：前端工具执行器 —— 收敛到单一执行入口

#### 现状问题

`App.vue` 收到 tool_call 后 `window.postMessage` 广播，只有 `ApprovalOptionsCard.vue` 消费审批类。
`document.modelContext.executeTool` 从未被调用。

#### 设计

新建前端工具执行器模块，作为 tool_call 的**唯一**执行入口：

```
src/webmcp/
├── tool-executor.ts       # 统一执行入口：查工具 → 执行 → 回传
├── tool-registry.ts       # document.modelContext 读写封装 + 变更监听
├── result-reporter.ts     # 回传结果（/tool-result 或 MCP 响应）
├── pagetool-init.ts       # PageTool 初始化与黑名单
└── index.ts
```

执行流程：

```
收到 tool_call { callId, toolName, arguments, route }
  │
  ├─ 1. 查 modelContext.listTools() 找 descriptor
  │     找不到 → 回传 error="未找到工具 {toolName}"
  │
  ├─ 2. 路由前置检查
  │     descriptor 有 route 且当前路由不符 → 跳转并等待就绪
  │     跳转失败 → 回传 error="ROUTE_REQUIRED:..."
  │
  ├─ 3. 执行 executeTool(descriptor, JSON.stringify(arguments))
  │     抛异常 → 回传 error=异常信息
  │     超时 30s → 回传 error="工具执行超时"
  │
  └─ 4. 回传 { callId, result } 或 { callId, error }
```

#### 与既有 ApprovalOptionsCard 的关系

`ApprovalOptionsCard.vue` 当前直接监听 `next-sdk:tool-call`。改造后：

- 审批类工具（`web_request_approval`）仍走执行器分发，执行器识别到审批工具后
  再 postMessage 给审批卡片渲染 UI，卡片提交后由执行器统一回传
- 即：**执行器是唯一入口，审批卡片退化为审批 UI 组件**，不再直接消费 tool_call

### 决策 3：工具注册体系收敛到 `document.modelContext`

`src/mcp-servers/` 的 `server.registerTool` 属于官方已明确不推荐的旧模式。
新工具一律用 `document.modelContext.registerTool`：

- **应用级常驻工具**：`navigate_url`、`system-overview`、`get_skill_content` → 在 `main.ts` 注册
- **页面级工具**：随页面 `onMounted` 注册、`onUnmounted` 用 AbortController 注销

`src/mcp-servers/` 既有工具排期迁移（REQ-OP-07，P2），本阶段不动。

### 决策 4：后端改动最小化

后端 `WebMCPToolHelper` / `PendingToolCallManager` / `FrontendToolAdapter` 逻辑正确，
本阶段**只改消息出口**，不动阻塞等待与超时逻辑：

```
WebMCPToolHelper.executeToolCall
  ├─ 生成 callId                                 （不变）
  ├─ 【改】pushMessage → 改为通过会话已建立的传输下推
  ├─ PendingToolCallManager.register             （不变）
  └─ Condition.await 阻塞等待                     （不变）
```

建议保留 `SSEConnectionManager` 作为传输实现之一，新增一个传输抽象，
使 tool_call 可走 SSE / MCP / WS 任一实现，便于回退。

> 说明：涉及仓颉代码（.cj）的编写必须使用 **cangjie-coder 技能**。
> 本文中的代码均为结构示意，实际实现以 cangjie-coder 生成的符合语言规范的代码为准。

## 3. 详细设计

### 3.1 前端：工具注册封装

```ts
// src/webmcp/tool-registry.ts
export interface ToolRegistrationOptions {
  route?: string
  signal?: AbortSignal
}

export function getModelContext() {
  return (document as any).modelContext ?? (navigator as any).modelContext
}

export async function listTools(): Promise<WebMcpToolDescriptor[]> {
  const ctx = getModelContext()
  if (!ctx) return []
  const fn = ctx.listTools ?? ctx.getTools
  if (!fn) return []
  const tools = await fn.call(ctx)
  return Array.isArray(tools) ? tools : []
}

export function registerTool(descriptor: WebMcpToolDescriptor, options?: ToolRegistrationOptions) {
  const ctx = getModelContext()
  if (!ctx?.registerTool) throw new Error('document.modelContext 不可用，请先 initializeBuiltinWebMCP()')
  return ctx.registerTool(descriptor, options)
}

export function onToolChange(cb: () => void): () => void {
  const ctx = getModelContext()
  ctx?.addEventListener?.('toolchange', cb)
  return () => ctx?.removeEventListener?.('toolchange', cb)
}
```

### 3.2 前端：统一执行器

```ts
// src/webmcp/tool-executor.ts
const TOOL_TIMEOUT_MS = 30_000

export async function executeToolCall(msg: ToolCallMessage): Promise<ToolResultMessage> {
  const { callId, toolName, arguments: args, route } = msg

  const tools = await listTools()
  const descriptor = tools.find((t) => t.name === toolName)
  if (!descriptor) {
    return { callId, error: `未找到工具 ${toolName}，该工具可能随页面卸载已注销` }
  }

  if (route && !isCurrentRoute(route)) {
    const ok = await navigateTo(route)
    if (!ok) return { callId, error: `ROUTE_REQUIRED：请先进入 ${route} 再重试` }
  }

  try {
    const result = await withTimeout(
      () => executeModelContextTool(descriptor, args),
      TOOL_TIMEOUT_MS,
    )
    return { callId, result }
  } catch (e) {
    return { callId, error: e instanceof Error ? e.message : String(e) }
  }
}
```

### 3.3 前端：PageTool 初始化

```ts
// src/webmcp/pagetool-init.ts
import { registerPageAgentTool } from '@opentiny/next-sdk'

const DEFAULT_BLACKLIST = [
  '.chat-add-window', '.chat-add-launcher', '.tr-sender', '.tr-bubble',
  '[data-page-tool-exclude="true"]',
]

let initialized = false
export function initializePageTool(extra: string[] = []): void {
  if (initialized) return
  initialized = true
  registerPageAgentTool({
    enableHighlight: false,
    removeMaskAfterToolCall: true,
    a11yConfig: {
      blacklist: [...DEFAULT_BLACKLIST, ...extra],
      whitelist: [],
      exposedAttributes: ['data-page-tool-id', 'data-page-tool-action'],
    },
  })
}
```

`main.ts` 中的初始化顺序（顺序不能变）：

```ts
initializeBuiltinWebMCP()   // 1. 先注入 Polyfill
initializePageTool()        // 2. 再注册 PageTool（内部依赖 modelContext）
registerAppTools()          // 3. 最后注册业务工具
createApp(App).use(router).mount('#app')
```

### 3.4 前端：WebSkills 装载

```
src/skills/
├── uctoo-operator/SKILL.md      # 系统操作（导航、概览）
└── <业务名>/SKILL.md            # 业务技能，随业务扩展
```

装载：

```ts
const skillModules = import.meta.glob('../skills/**/SKILL.md', { query: '?raw', import: 'default' })
const paths = await getMainSkillPaths(skillModules)
const skills = await Promise.all(paths.map(loadOne))
skillPlugin({ selection: () => ({ mode: 'manual', skills }) })
```

> 依赖 `@opentiny/next-sdk` 的 `getMainSkillPaths` / `getSkillMdContent`
> 与 `@opentiny/tiny-robot-kit` 的 `loadSkillWithDetails` / `skillPlugin`。
> 当前 vendored fork 与 tiny-robot-kit 0.5.1 是否提供这些 API 需在 T-006 中确认，
> 若不可用则退化为"读取 SKILL.md 原文注入 system prompt"的简化实现。

### 3.5 后端：传输抽象

在 `magic.tool.webmcp` 包中新增传输抽象（仓颉代码须用 cangjie-coder 技能编写）：

```
interface ToolCallTransport {
    func send(sessionId: String, callId: String, payload: String): Bool
    func hasSession(sessionId: String): Bool
}
```

实现：

- `SSETransport`：包装现有 `SSEConnectionManager`（保留，便于回退）
- `McpTransport`：通过会话已建立的 MCP 连接下推（本阶段新增）

`WebMCPToolHelper` 改为持有 `ToolCallTransport`，构造时按会话可用情况选择实现。

**注意包依赖方向**：新增类放在 `magic.tool.webmcp` 包内，
不得让 `magic.tool.webmcp` import `magic.app.services.webmcp`，避免循环依赖。

### 3.6 后端：保持不变的部分

| 组件 | 是否改动 | 说明 |
|---|---|---|
| `FrontendToolAdapter` | 不改动 | invoke 已正确委托给 WebMCPToolHelper |
| `PendingToolCallManager` | 不改动 | 注册/匹配/清理/超时逻辑正确 |
| `WebMCPToolContext` | 不改动 | 会话上下文注入正确 |
| `handleToolsRegister` | 不改动 | 已支持 tools/tool/裸对象三种格式 |
| `/tool-result` 端点 | 不改动 | 已实现 callId 校验与 404/400 |
| `WebMCPToolHelper` | **仅改出口** | pushMessage → transport.send |

## 4. 验收 Demo 场景

对齐参考实现的订单场景，在 UCToo 中选一个**真实业务页面**做端到端验收。
建议选 `entity`（数据库表管理）或订单类页面，要求：

1. 页面注册至少两个业务工具（列表查询 + 详情查询）
2. 页面元素标注 PageTool 标记（页面容器 query、列表 navigation、侧边导航 navigation）
3. 编写对应 SKILL.md
4. 验收路径：

```
用户："帮我查询 entity 表的前 10 条数据"
  → Agent 调用业务工具 → 指令下行 → 前端执行 → 回传结果 → Agent 回答

用户（在非目标页）："帮我查询 entity 表的前 10 条数据"
  → Agent 调用业务工具 → 回传 ROUTE_REQUIRED
  → Agent 用 PageTool 点击侧边导航 → 进入目标页 → 重试业务工具 → 成功
```

第二条路径是本次工程的**关键验收项**，它同时验证了 WebMCP Tool、PageTool、
路由前置条件与多轮重试四个能力。

## 5. 风险与应对

| 风险 | 影响 | 应对 |
|---|---|---|
| MCP 传输不支持服务端主动下推 | 方案 B 不成立 | 回退方案 C（WebSocket），后端已有 WS 实现 |
| vendored fork 缺少 `registerPageAgentTool` 等新 API | PageTool 无法接入 | T-006 先做 API 可用性盘点，缺失则从官方 0.4.11 移植 |
| tiny-robot-kit 0.5.1 无 `loadSkillWithDetails` | WebSkills 无法按官方方式装载 | 退化为 SKILL.md 原文注入 system prompt |
| "Empty request body" 根因未明 | 换通道后仍可能复现 | T-001 增加根因排查任务，先定位再选通道 |
| 审批链路改造影响现有功能 | 审批回归 | 执行器保留审批消息格式，ApprovalOptionsCard 只改消费入口 |

## 6. 与既有任务的关系

`webmcp-new-completion/tasks.md` 中以下任务与本工程重叠，需同步状态：

| 任务 | 原状态 | 本工程处理 |
|---|---|---|
| T-005 前端工具调用闭环 | 进行中 | **由本工程完成** |
| T-006 后端会话管理 | 进行中 | 本工程不涉及，保持 |
| T-007 集成测试与验证 | 待开始 | **由本工程完成**（含验收 Demo） |
| T-009 用户认证机制集成 | 待开始 | 本工程依赖，需先完成 |

---

## 7. 2026-11-23 设计迭代：B 方案前置断点与 PC 零插件接线

### 7.1 决策 1（方案 B）的前置条件修正

`design.md §决策1` 采用方案 B（复用 MCP 传输下推 tool_call）。2026-11-23 验证发现：
**方案 B 的后端（WebMCPProtocol tools/register + FrontendToolRegistry + addFrontendTool）已完整实现，
但前端上报源头 `createMcpServer()` 从未在主应用启动链调用**，导致 `tools/register` 从未发出、
agent 工具清单无页面工具。这是对原设计"前端工具已上报"这一隐含前提的修正。

新增前置任务（B 方案成立的必要条件）：
1. `main.ts` 或 `App.vue` onMounted 增加 `await createMcpServer()`；
2. `client.connect({agent:true, builtin:true, clientTransport})` 使用与 server 配对的 transport；
3. 验证：`tools/register` 日志出现 + `tools/list` 返回数 >75 且含 `query-entity-list`。

### 7.2 PC 客户端零插件接线（新增设计方向）

用户诉求"只装 PC 客户端不装扩展"。设计要点（详见 research §7.2）：
- Electron 内嵌 web-admin 已自带 polyfill（`main.ts:20 initializeBuiltinWebMCP()`）与登录态；
- CLI 默认 CDP 独立实例（`~/.webmcp_chrome_profile`）是浏览器靶子错，需改为连 PC 内嵌页的 CDP 端口
  （`WEBMCP_CDP_PORT`，browser.ts 已支持）；
- iframe 非独立 CDP target，可能需升级 `WebContentsView`/`BrowserView`；
- **关键**：无论 A/B/C 哪条路径，7.1 的 `createMcpServer()` → `tools/register` 上报链都是共性前置，必须先修。

### 7.3 护栏（cli_tool.cj / browser_tool.cj）按模式区分

现护栏 `cli_tool.cj:100` / `browser_tool.cj:67` 对同源 app URL 一律拒绝并提示 `navigate_url`。
在 CDP 独立浏览器模式下这是"堵死路却没开活路"（独立浏览器里没有 navigate_url）。
修复上报链后如走 B（agent 直调页面工具）则护栏保留；如走 A（PC 内嵌页 CDP）需按模式/来源区分放行。

---

## 8. 2026-11-23 第二轮设计修正：以 document.modelContext 为上报源（T-016）

### 8.1 设计决策

| 决策 | 内容 | 理由 |
|---|---|---|
| D8-1 | 上报源改为 `document.modelContext.getTools()/listTools()`，`mcp-servers` Map 仅补 route | `tool-executor.ts:findDescriptor()` 只从 modelContext 查工具；Map 中的工具后端下发后前端无法执行 |
| D8-2 | `createMcpServer()` 改为非阻塞后台补全，禁止挡在 `reportFrontendTools()` 前 | 本轮实测 `tools/register` 0 次；await 挂起不会走 catch，比"抛错有兜底"更危险 |
| D8-3 | 登录态变化重报 | 09:23:27 页面首载 `No token`，此时上报无效；登录后必须重发 |
| D8-4 | 监听 modelContext `toolschanged`（300ms 防抖）重报 | entity-table 的 `query-entity-list` 在路由挂载时才注册 |
| D8-5 | inputSchema 归一化为 JSON Schema；polyfill 的 JSON 字符串先 parse，Zod 形状降级空 schema | 后端 `FrontendToolDefinition.inputSchema` 必须是 JsonObject；避免把 Zod `_def` 图序列化进请求 |

### 8.2 关键实现点（App.vue）

- `normalizeToolSchema(raw)`：字符串先 `JSON.parse`；无 `type` 的对象（Zod 形状）降级为
  `{type:'object', properties:{}, additionalProperties:true}`；保留 required/items/enum/description。
- `collectReportableTools()`：Map 先入 → modelContext 按 name 覆盖并补 route；返回 `{tools, sources}`。
- `reportFrontendTools(reason)`：每次打印 reason、工具数、来源、sid 前 8 位；打印响应状态与响应体前 300 字。
- 兼容 `useWebmcpChatRuntime.ensureSession()` 的旧上报路径：它仍读 Map，Map 由后台 `createMcpServer()` 填充，两者可共存。

### 8.3 验收口径

与 `spec.md §11.3` 一致。**已构建并实测通过**（2026-11-23 21:41 日志），详见 `research.md §9`。

---

## 9. T-017：tool_call 下行桥（断点 2 的最终接线）

### 9.1 设计决策

| 编号 | 决策 | 理由 |
|---|---|---|
| D9-1 | 复用 `/events` 订阅，不恢复 `/sse` | 本轮日志 49 次 `/events` 订阅、0 次 `/sse`；新增长连接会重演 v19 连接池争用 |
| D9-2 | 新增统一桥 `webmcp/tool-call-bridge.ts`，两个 `/events` 消费端都接入 | 无法预先保证每轮聊天走 EventSource 还是 fetch 流；桥内 callId 去重保证只执行一次 |
| D9-3 | 只接 `tool_call`，不碰 `tool-call-start/end` | 后者是 SSEEventBridge 的 UI 展示帧，toolCallId 不同，不参与 /tool-result 闭环 |
| D9-4 | 执行仍走既有 `tool-executor.ts` → `document.modelContext.executeTool` | T-016 的上报源与执行源保持一致，避免再次出现"上报了但执行端找不到描述符" |
| D9-5 | 桥接层打印 callId/toolName，执行器打印开始/回传 | 本轮 4 次超时全靠后端日志反推；前端必须留下可核对的证据 |

### 9.2 改动文件

- `apps/web-admin/src/webmcp/tool-call-bridge.ts`（新增）：`dispatchBackendToolCall(payload)`，
  校验 callId/toolName → 有界 Set（1000）去重 → `window.postMessage({type:'next-sdk:tool-call', ...})`。
- `apps/web-admin/src/webmcp/tool-executor.ts`：导出消息类型常量 `TOOL_CALL_MSG_TYPE` /
  `TOOL_RESPONSE_MSG_TYPE`；执行开始与结果回传各补一条 console.info。
- `apps/web-admin/src/composables/useLrtEvent.ts`：EventSource 增加 `tool_call` 监听，转交桥。
- `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts`：
  在 lrtOnly 过滤**之前**处理 `tool_call` 并 `continue`，不污染 chat chunk 翻译与终态判定。
- `apps/web-admin/src/App.vue`：旧 `/sse` 的 `tool_call` 处理器改走同一桥（防将来双通道重复投递）。

### 9.3 时序

```
agent 选择页面工具
  → WebMCPToolHelper.pushMessage(sid, "tool_call", {callId, toolName, arguments, route})
  → SSEConnectionManager → /events（useLrtEvent / eventStream 任一条在线）
  → tool-call-bridge（callId 去重）→ window 'next-sdk:tool-call'
  → tool-executor：document.modelContext.getTools() 找 descriptor → executeTool
  → window 'next-sdk:tool-response' → App.vue:handleToolResponse
  → POST /api/v1/uctoo/webmcp/tool-result {callId, result}
  → PendingToolCallManager.handleResult → agent 拿到结果继续推理
```

### 9.4 闸口

T-017 已编码 + 静态语法校验通过，**未构建、未实测**；按约定交用户在独立 cmd 执行 `pnpm build:web`。
验收口径见 `spec.md §12.3`。若仍超时，下一步取证点是浏览器控制台是否出现桥接日志：
有桥接日志无执行日志 → 查 descriptor 是否存在；两者都有但无 `/tool-result` → 查 `handleToolResponse` 的 AGENT_URL。

---

## 10. T-018：重报时机与工具契约补齐

### 10.1 设计决策

| 编号 | 决策 | 理由 |
|---|---|---|
| D10-1 | 主 context 监听 `toolchange`，testingShim 监听 `toolschanged`，300ms 防抖 | polyfill 只在主 context 发前者、testingShim 发后者；双监听互不遗漏 |
| D10-2 | 追加路由变化兜底重报 | 事件竞态或页面未派发时仍能覆盖切换路由后的新工具 |
| D10-3 | 清理句柄移到 setup 顶层 `onBeforeUnmount` | 原代码在 `onMounted` 回调里注册生命周期钩子，脱离 setup 上下文不可靠 |
| D10-4 | crontab 工具补 `name_contains` 与真实数据返回 | 用户语义是"包含"，且 agent 需要数据才能回答；原实现只回页码 |
| D10-5 | `navigate_url` 命中 404 时 `flushRouter()` 后重试一次 | 动态菜单路由与 catch-all 竞争；用户从菜单打开同路由正常 |
| D10-6 | 技能文案补 v4 分页路径 | 避免 agent 用 `?limit=&page=` 探测后误判后端未注册 |

### 10.2 改动文件

- `apps/web-admin/src/App.vue`：双事件监听 + 路由兜底 + 顶层清理；`navigate_url` 404 重试与最终路径回显。
- `apps/web-admin/src/views/database/uctoo/crontab/components/crontab-table.vue`：
  `name_contains` → `operator:'contains'`；等待表格加载后返回行数据与 total；补 `tools` 元数据。
- `apps/web-admin/src/skills/uctoo-operator/SKILL.md`：v4 CRUD 分页 URL 形状说明。
- 六份工程文档：本轮证据、决策与验收清单。

### 10.3 闸口

T-018 **已实测通过并关闭**（2026-11-24）：用户重编 web 后，Chrome/Edge、管理员/普通用户
均可正确通过 WebMCP 操作 web 应用。B 方案全链路闭环。

同批修复了阻断实测的 web 白屏：路由模块循环依赖（`router/index → constant → 布局 → store → router`）
使 Rollup 把 `constant` 的定义排到 `createRouter` 之后，运行时 `...constant` 触发 TDZ。
`constant.ts` 的 `DefaultLayout` 与 `aibuilder.ts` 的 `PublicLayout` 改为异步组件断环。
若后续再出现白屏且报 `constant` 未初始化，先检查是否有人把这两个布局改回同步 import。
