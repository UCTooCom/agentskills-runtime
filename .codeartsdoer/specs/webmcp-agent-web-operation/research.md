# Agent 操作 Web 应用链路 —— 参考研究

## 1. 研究目标

为打通"Agent 直接操作 Web 应用"，研究两方面的权威依据：

1. OpenTiny 官方文章《从开发到运行：OpenTiny NEXT 如何构建 Agent 时代的 Web 应用？》
   （已转存为 `apps/web-admin/web/docs/opentiny-next-from-dev-to-run.md`）
2. `apps/community-resources` 仓库 `reference/codelabs-opentiny-next-complete` 分支中的
   `events/hc-2026/codelabs-demo` 完整可运行示例

## 2. 官方文章要点

### 2.1 OpenTiny NEXT 的三段式能力

| 阶段 | 产品 | 职责 |
|---|---|---|
| AI 开发 | Agent Skills（TinyVue / TinyRobot / TinyEngine DSL Generator） | 让组件、平台、文档、规范成为 Agent 可消费的资产 |
| AI 交互 | TinyRobot（Components/Chat/Kit/CLI/Skill）+ GenUI SDK（Server/Renderer/Materials/Actions/Theme） | 对话交互 + 按任务动态生成界面 |
| AI 执行 | NEXT-SDKs（WebMCP / Polyfill / WebSkills / webmcp-cli / PageTool） | Agent 进入 Web 应用并完成任务 |

### 2.2 AI 执行的两条路径（关键）

> 对于能够修改源码的业务应用，更推荐通过 WebMCP 将关键业务能力直接暴露给 Agent。
> 对于无法提前适配的网页，则可以使用 PageTool。
> 两条路径并不是互相替代。WebMCP Tool 更适合稳定、明确的业务操作；PageTool 提供更广泛的页面覆盖能力。
> 在一个完整任务中，Agent 也可以同时使用两类工具。

### 2.3 接入方式的演进（关键，直接影响本工程）

> 一年前，WebMCP 尚未形成今天这样的浏览器端标准接口形态，因此 NEXT-SDKs 更侧重通过
> `WebMcpServer`、`WebMcpClient` 和 WebAgent MCP Proxy 建立 Web 应用与外部 Agent 之间的连接。
>
> 随着 WebMCP 标准逐渐形成，接入方式开始变得更加直接。**现在更推荐开发者围绕标准
> `document.modelContext` 注册 WebMCP Tool**，NEXT-SDKs 则通过 Polyfill 等能力补齐当前浏览器支持，
> 在原生 API 尚未完全可用时提供兼容实现。
>
> NEXT-SDKs 的角色逐渐从"建立一套 Web 与 Agent 的连接机制"，转向
> "**优先使用标准 WebMCP 描述页面能力，并负责兼容、连接和执行**"。

**对本项目的影响**：`src/mcp-servers/` 的 `server.registerTool`（WebMcpServer 模式）属于官方已明确
放弃演进的旧接入方式；新工作应统一到 `document.modelContext`。

### 2.4 官方策略

> 尽量拥抱 Web 标准，同时在标准尚未完全落地的阶段提供可用的工程能力。

## 3. 参考实现 `codelabs-demo` 研究

### 3.1 示例定位

电商管理后台（概览大盘 / 库存 / 订单 / 价保），对应官方文章第四章"以电商系统价保单为例"的 Demo，
是官方认可的**完整**接入样例。

### 3.2 四步接入结构

```
Step 1  TinyRobot Chat        对话框、模型选择、流式对话
Step 2  GenUI                 模型返回结构化可交互界面
Step 3  WebMCP + WebSkills    页面注册业务工具 + 业务技能文档
Step 4  PageTool              页面元素查询 / 滚动定位 / 导航点击
```

### 3.3 关键发现：参考示例的 Agent 运行在浏览器内

`src/TinyRobotChat.vue` 使用的是：

```ts
import { TrChat, useLocalChatRuntime } from '@opentiny/tiny-robot-chat'

const runtime = useLocalChatRuntime({
  conversation: {
    useMessageOptions: {
      responseProvider: providerRuntime.responseProvider,
      plugins: [createGenuiSchemaStreamPlugin(isGenuiActive), businessSkillPlugin],
    },
  },
  mcp: webMcpAdapter,
})
```

**这是本项研究最重要的发现**：参考实现里不存在后端 Agent 参与工具执行。

- 模型调用：浏览器直连 DashScope / DeepSeek（`VITE_ALIYUN_DASHSCOPE_KEY` / `VITE_DEEPSEEK_API_KEY`）
- 工具发现：`getModelContext()` → `document.modelContext.listTools()`
- 工具执行：`modelContext.executeTool(tool, JSON.stringify(args))` —— 全部在页面内完成
- 技能装载：`import.meta.glob('../../skills/**/SKILL.md', {query:'?raw'})` → `loadSkillWithDetails` → `skillPlugin`

即参考实现走的是**本地运行时（local chat runtime）**，而 UCToo 走的是**远端 Agent（agentskills-runtime）**。
两者架构不同，参考实现不能直接照搬，但可以借鉴三个部分：工具注册写法、WebSkills 组织方式、PageTool 接入方式。

### 3.4 可借鉴点一：工具注册写法

`src/business/orders.ts`（应用级常驻工具）：

```ts
const modelContext = getModelContext()
modelContext.registerTool({
  name: 'order_query',
  description: '查询订单列表，可按订单号、客户姓名或状态筛选；不传参数时返回全部订单。',
  inputSchema: { type: 'object', properties: {...} },
  execute: async (input) => {
    // 复用页面现有状态，回写筛选条件，让 AI 回复与页面看到同一份数据
    orderFilterStatus.value = status ?? ''
    orderSearchText.value = orderId?.trim() || customerName?.trim() || ''
    return { content: [{ type: 'text', text }] }
  },
})
```

页面级工具（官方手册推荐写法），在 `onMounted` 注册、`onUnmounted` 用 `AbortController` 注销：

```ts
const abortController = new AbortController()
onMounted(() => {
  document.modelContext.registerTool({...}, { signal: abortController.signal })
})
onUnmounted(() => { abortController.abort() })
```

### 3.5 可借鉴点二：路由前置条件

`src/business/orders.ts` 中 `routeRequirement(router)`：当不在目标路由时，工具返回
`ROUTE_REQUIRED：请先使用 PageTool 点击 orders-navigation 进入 /orders，然后重试当前订单工具。`

这是"WebMCP Tool + PageTool 组合"的实用模式：**业务工具声明路由前置条件，由 PageTool 完成导航后重试**。
官方手册同时注明：next-sdk 0.4.11 未导出 `setNavigator`，无法在 adapter 层接路由跳转回调，
跨路由场景就是靠这种"返回前置条件 + 重试"处理的。

### 3.6 可借鉴点三：WebSkills 业务技能文档

`src/skills/orders/SKILL.md`，YAML frontmatter + 四段结构：

```md
---
name: orders
description: 订单查询技能。当用户需要查询订单列表、订单状态、客户订单或指定订单详情时使用。
---
# 订单查询
## 适用范围        <- 工具只在页面挂载后可用，不可用时不虚构结果
## 可用工具        <- order_query / order_detail
## 参数规则        <- 参数如何填、枚举值含义
## 工具选择        <- 什么意图用哪个工具、参数不足怎么办、未找到怎么办
```

装载方式（`src/tiny-robot-chat/skills/business-skills.ts`）：

```ts
const skillModules = import.meta.glob('../../skills/**/SKILL.md', { query: '?raw', import: 'default' })
const paths = await getMainSkillPaths(skillModules)          // @opentiny/next-sdk
const skill = await loadSkillWithDetails({ source: 'browser', fileList: [entry] })  // tiny-robot-kit
skillPlugin({ selection: () => ({ mode: 'manual', skills: skills.value }) })
```

### 3.7 可借鉴点四：PageTool 接入

初始化（`src/main.ts`）：

```ts
import { initializeBuiltinWebMCP } from '@opentiny/next-sdk'
import { registerPageAgentTool } from '@opentiny/next-sdk'

initializeBuiltinWebMCP()
initializePageTool()          // 内部调 registerPageAgentTool
registerOrderTools(router)
```

`src/tiny-robot-chat/pagetool/pagetool-init.ts`：

```ts
registerPageAgentTool({
  enableHighlight: false,
  removeMaskAfterToolCall: true,
  a11yConfig: {
    blacklist: ['.chat-add-window', '.chat-add-launcher', '.tr-sender', '.tr-bubble',
                '[data-page-tool-exclude="true"]', ...],
    whitelist: [...],
    exposedAttributes: ['data-page-tool-id', 'data-page-tool-action', ...],
  },
})
```

页面标记：

```html
<div class="orders-view"
     data-page-tool-id="orders-page"
     data-page-tool-action="query"
     aria-label="订单管理页面"></div>

<router-link to="/orders"
             data-page-tool-id="orders-navigation"
             data-page-tool-action="navigation"
             aria-label="进入订单管理"></router-link>
```

SKILL.md 中补充页面目标边界：

```md
## PageTool 页面目标
- orders-page：订单管理页面；允许动作：query
- orders-navigation：左侧"订单管理"导航；允许动作：navigation

## PageTool 禁止操作
- 不操作未声明的元素
- 不使用 fill、select 或 executeJavascript
- 不使用 PageTool 提交、删除、发布、支付或执行其他副作用
```

### 3.8 安全边界（官方明确要求）

> 提交、删除、发布、支付等操作必须使用带权限校验和确认机制的专用工具，不能通过 PageTool 或 Skill 开放。

这与本项目已有的 `web_request_approval` 审批工具方向一致。

## 4. 两条技术路线的对比

| 维度 | 参考实现（本地运行时） | UCToo（远端 Agent） |
|---|---|---|
| Agent 位置 | 浏览器 | agentskills-runtime（仓颉） |
| 模型调用 | 浏览器直连厂商 | runtime 聚合多厂商 |
| 工具执行 | 页面内 `executeTool` | 需跨进程：后端推送 → 前端执行 → 回传 |
| 后端能力 | 无（不参与） | Skill、记忆、长程任务、审批、权限 |
| 复杂度 | 低 | 高（多一跳网络往返） |
| 现状 | 官方推荐且可运行 | 后端已就绪，前端执行侧断开 |

**结论**：UCToo 不能改用本地运行时（会丢掉后端 Skill / 权限 / 审批 / 长程任务能力），
必须保留远端 Agent 架构，因此**必须解决跨进程工具调用这一跳**。
参考实现中可复用的部分是工具注册写法、WebSkills 组织、PageTool 接入；不可复用的是执行位置。

## 5. 指令下行通道的候选方案

`problem-analysis.md` 断点 1 指出专用 SSE 通道被关闭，且不能简单恢复。候选方案：

### 方案 A：恢复专用 SSE 并根治 "Empty request body"

- 做法：重新启用 `GET /api/v1/uctoo/webmcp/sse`，同时排查 v19 记录的根因
- 优点：改动最小，后端 `WebMCPToolHelper` 不用动
- 缺点：根因是浏览器连接池与后端请求体读取的交互问题，排查成本高；一个页面多一条长连接

### 方案 B：复用已建立的 MCP 传输（推荐）

- 做法：`WebMcpClient` 已与后端建立 MCP 连接（`type:'sse'` 或改为 WebSocket），
  tool_call 作为 MCP 层消息在同一连接上下行，前端执行后用 `tools/call` 结果或 `/tool-result` 回传
- 优点：不新增长连接，天然规避连接池问题；符合"优先使用标准协议"；后端已有 `/mcp` 端点
- 缺点：需要后端在 MCP 传输上支持服务端→客户端的主动请求，改动涉及 `WebMCPProtocol`

### 方案 C：改用 WebSocket 承载工具指令

- 做法：后端 `WebMCPController` 已有 WebSocket 实现，将 tool_call 改走 WS
- 优点：全双工，无连接池问题
- 缺点：需新增 WS 会话与 SSE 会话的映射管理

**建议采用方案 B**，方案 C 作为备选。最终选型在 `design.md` 中确认。

## 6. 研究结论

1. 参考实现证明了"页面注册业务工具 + WebSkills + PageTool"这套组合是官方认可的完成形态，
   其**工具注册写法、技能文档结构、PageTool 标记规范**可直接照搬到 web-admin。
2. 参考实现的执行位置在浏览器，UCToo 的执行位置在后端，**这一跳必须自己实现**，参考实现给不了答案。
3. 官方已明确 `document.modelContext` 是现行标准，`src/mcp-servers/` 的 WebMcpServer 模式应收敛。
4. 指令下行通道建议复用 MCP 传输（方案 B），避免重蹈 v19 的 "Empty request body"。

---

## 7. 2026-11-23 研究追加：B 方案验证 + 零插件 PC 客户端路径

### 7.1 B 方案验证结论：当前不成立，断点在前端工具上报

**B 方案定义**（本工程 §4 / design 决策 1）：复用 MCP 传输做 tool_call 下推，
让 agent 直接调用页面已注册工具（`navigate_url`、`query-entity-list` 等），不走 webmcp-cli/CDP。

**验证方法**：只读代码链路 + 运行日志实证（未改代码、未编译）：

| 检查项 | 结果 | 证据 |
|---|---|---|
| 后端 `tools/register` 处理 | ✅ 存在 | `WebMCPProtocol.cj:950-1081` |
| 后端 `addFrontendTool` 注入 agent | ✅ 存在 | `WebMCPProtocol.cj:1076/1081`、`skill_aware_agent.cj:173` |
| 后端 `getTools()` 合并前端工具 | ✅ 存在 | `WebMCPProtocol.cj:634-645` |
| `FrontendToolRegistry` 实现 | ✅ 存在 | `src/tool/webmcp/FrontendToolRegistry.cj:59` |
| 运行时 `tools/list` 响应 | ✅ 75 个工具 | 日志 L3871 / L9685（但无页面工具） |
| 前端 `tools/register` 调用代码 | ✅ 存在 | `useWebmcpChatRuntime.ts:364-381` |
| **前端 `tools/register` 实际发出** | ❌ **0 次** | 日志 grep 0 命中；`createMcpServer()` 主应用从未调用 |
| 前端 `createMcpServer()` 调用 | ❌ 缺失 | 仅 doc-ai demo 包调用；`App.vue`/`main.ts` 无 |
| agent 实际工具清单 | 仅内置 | 日志仅 `cli_execute`/`file_read`/`python_execute`；`navigate_url` 仅在思考链出现 |

**结论**：B 方案的后端 3/3 就绪、前端执行器就绪，但**上报源头断了**：
`mcp-servers/index.ts:33 createMcpServer()` 从未在主应用启动链调用 → `registeredTools` Map 为空 →
`useWebmcpChatRuntime.ts:367` 的 `if (!tools.length) return` 直接早退 → `tools/register` 永不发出。

> **2026-11-23 修复（T-014，已编码待实测）**：在 App.vue 启动链补 `createMcpServer()` + 独立 `reportFrontendTools()`，
> 让 `tools/register` 在启动期即上报（后端注册表全局单例，一次覆盖两个入口）。详见 tasks.md T-014。未编译、未实测。

这是**设计阶段 T-005 状态"进行中"的具体卡点**，不是新缺陷。修复 B 的最小改动即调用 `createMcpServer()`：
1. `main.ts` 或 `App.vue` onMounted 中 `await createMcpServer()`（建立 serverTransport + 注册业务工具）
2. 确认 `client.connect({agent:true, builtin:true, clientTransport})` 使用同一 transport（App.vue:425 现有 connect 需传入 `clientTransport`）
3. 重编 web 后验证日志出现 `tools/register` 且 `tools/list` 返回数 >75、含 `query-entity-list`

### 7.2 零插件 PC 客户端路径（用户诉求：只装 PC 客户端，不装浏览器扩展）

用户明确诉求"零插件、装个 PC 客户端就能用 WebMCP 操作已登录页面"。三处文档 + pc-client 代码核对：

**现成资产**：
- PC 客户端已是 Electron 42 + Vue 3，构建把 web-admin 完整打进 `resources/web-admin/`，主进程 `WebAdminServer`
  （`electron/modules/webadmin-server.ts`）在 `localhost:3031` 托管，渲染进程 `<iframe>` 加载（pc_desktop_client spec §959-986）
- web-admin `main.ts:1,20` 已调 `initializeBuiltinWebMCP()`，polyfill 自注入、**无扩展依赖**
- 页面工具用 `registerTool + route` 注册到 `navigator.modelContext`（App.vue:460/485/569）
- `PcClientInstallerIntegration` 已把 runtime/PostgreSQL/seed 打进安装包，仓颉 `ucInstaller.exe` 零配置安装
- OpenTiny 官方 `next-sdk.md` 确认 `initializeBuiltinWebMCP()` + `type:'builtin'` 无扩展路径成立

**三条零插件路径**（详见 `chat-transport-unified-v1/test-report.md §14.2`）：

| 路径 | 做法 | 改动量 | 前提 / 与 7.1 的关系 |
|---|---|---|---|
| **B 工具直连（先验证）** | agent 直接调页面注册工具，不走浏览器操作 | 无（若已暴露） | ⚠️ 7.1 验证结果：**当前不成立**，需先补 `createMcpServer()` 调用 |
| **A CDP 桥接内嵌页** | Electron 开 CDP 端口，CLI 连它而非另起 Chrome | CLI 零改动（已支持 `WEBMCP_CDP_PORT`），改 PC 开关 + 护栏 | ① iframe 非独立 target，可能需升级 `WebContentsView`；② 仍需 7.1 的 `tools/register` 修复才能让 agent 有工具 |
| **C 内置桥接** | Electron 复刻扩展 WebSocket bridge | 中（维护自有协议） | 最彻底但工作量最大 |

**关键洞察**：零插件解决的是 7.2 的"浏览器靶子错"（CDP 独立实例 → 内嵌已登录页），
但**不能自动修复 7.1 的前端上报断链**。两条断链独立，需分别处理。

**推进顺序建议**：
1. 先补 `createMcpServer()` 调用（7.1 最小改动），让 B 方案成立 —— 这是所有路径的共性前置
2. B 通后再按 A 做 PC 客户端 CDP 桥接（如用户坚持零插件形态）
3. C 作备选

### 7.3 对原研究结论第 4 条的更新

原 §6 结论 4「指令下行通道建议复用 MCP 传输（方案 B）」**仍然成立**，但需补充：
方案 B 的前提（前端工具已上报、agent 能看到工具）在 2026-11-23 验证中**尚未满足**，
必须先打通 `createMcpServer()` → `tools/register` → `addFrontendTool` 这条上报链，方案 B 的"下推"才有意义。

---

## 8. 2026-11-23 第二轮：上报源应从 Map 换成 modelContext

### 8.1 实测事实

补了 `createMcpServer()` 的重编版本（dist 09:15）在 09:23 启动后，runtime 日志依旧
`tools/register` 0 次；agent 继续走 9222 独立 Chrome（`webmcp_operation_fail2.png`），
并在回答中明确 `tools/list` 无 `navigate_url`（`webmcp_operation_fail3.png`、日志 :3007）。

### 8.2 注册表对照（关键架构事实）

| 注册表 | 写入方 | 读取方 | 是否能被 agent 执行 |
|---|---|---|---|
| `mcp-servers/index.ts` 的 `registeredTools` Map | `createMcpServer()` 里 `registerXxxTools(server)` → `server.registerTool` 重写版 | `getRegisteredToolsForBackend()` → `tools/register` | ❌ 只是描述副本，无执行器 |
| `document.modelContext`（polyfill） | `initializeBuiltinWebMCP()`、`registerAgentTool`、`registerPageTool`、`registerPageAgentTool`、entity-table 页面挂载 | `tool-executor.ts` 的 `findDescriptor()` + `executeTool()` | ✅ 唯一真正可执行源 |

T-014 把"描述副本"当成了上报源；即便 Map 填上了，若其中工具没有同步进 modelContext，
后端下发 `tools/call` 后前端执行器也找不到描述符。正确做法是**以 modelContext 为上报源**，
Map 仅用于补充 `route` 元数据。

### 8.3 修正后的上报时序（T-016）

```
main.ts: initializeBuiltinWebMCP()          ← polyfill 就位
App.vue onMounted:
  registerAgentTool × 3 → document.modelContext
  initializePageTool()  → document.modelContext (page-agent-tool)
  reportFrontendTools('startup')            ← 不等 createMcpServer，直接 getTools() 上报
  createMcpServer() 后台补全 → reportFrontendTools('after-createMcpServer')
  startToolExecutor()
  mc.addEventListener('toolschanged')       ← entity-table 等页面工具挂载时重报
  watch(userStore.username)                 ← 登录后重报（启动期通常无 token）
```

### 8.4 对路径选择的影响

- B 方案仍应优先验证；本轮未通过是**前置未满足**，不是 B 的架构否决。
- T-015（PC CDP 桥接）仍解决"必须导航时的靶子"问题，但与 B 解耦：
  B 通了之后，若 agent 仍需操作未适配页面（PageTool），才需要 T-015。

---

## 9. 第三轮实测：B 前置已通，断点转移到 tool_call 下行消费

### 9.1 实测结论表

| 环节 | 2026-11-23 21:41 日志证据 | 判定 |
|---|---|---|
| 前端上报 `tools/register` | 2 次，各 23 工具；`Registered frontend tool` / `Synced ... to Agent ToolManager` 齐全 | ✅ 通（T-016 关闭） |
| agent 发现工具 | `tools/list returning 97 tools`（原 75 + 23 去重后） | ✅ 通 |
| agent 选择工具 | 直接调 `page-agent-tool` / `query-entity-list`，**不再**启动 9222 Chrome | ✅ 通 |
| 后端下发指令 | `tool_call pushed`，`SSEConnectionManager.pushMessage` 返回 true | ✅ 通 |
| 前端接收并执行 | 0 次 `tool-result request received`，4 次 120s 超时 | ❌ 断 |
| 会话隔离 | demo/test1 两用户各自问答成功，无串号 | ✅ 通 |

### 9.2 两条 SSE 通道的分工（本轮澄清）

| 通道 | 端点 | 后端写入方 | 前端消费方 | 实际状态 |
|---|---|---|---|---|
| 遥控/旧工具通道 | `/api/v1/uctoo/webmcp/sse` | `SSEConnectionManager` | `App.vue:connectSSE()` | **0 连接**，依赖 `client.connect()` 返回 sessionId，本轮为空 |
| 可重连事件通道 | `/api/v1/uctoo/webmcp/events` | `SSEConnectionManager`（`tool_call` / `lrt_event` / turn 帧） | `useLrtEvent.ts`（EventSource）、`eventStream.ts`（fetch） | 49 次订阅，但两处都只处理 `lrt_event` |

`WebMCPToolHelper` 写的是后者，前端监听的是前者 ⇒ 指令落空。
注意 `SSEEventBridge` 另有 `tool-call-start` / `tool-call-end` 帧（用于 UI 展示，toolCallId 由 bridge 生成），
与 `WebMCPToolHelper` 的 `tool_call`（callId 由 helper 生成、需回传 /tool-result）是**两套事件**，
不可混为一谈；T-017 只接后者。

### 9.3 T-017 方案

新增 `webmcp/tool-call-bridge.ts`：把 `tool_call` 的 `{callId, toolName, arguments, route}`
转成 window 消息 `next-sdk:tool-call`，由 `tool-executor.ts` 按 name 从 `document.modelContext`
取描述符执行，结果经 `App.vue:handleToolResponse` POST `/tool-result`。
在 `useLrtEvent.ts` 与 `eventStream.ts` 两个 `/events` 消费端都接入，桥内按 callId 去重
（有界 Set），避免同一帧被两条订阅重复执行。`App.vue` 的旧 `/sse` 处理器也改走同一桥，
防止将来 `/sse` 恢复时重复投递。

---

## 10. polyfill 事件面与页面工具的注册时机（第四轮）

### 10.1 事件对象对照（读 `@mcp-b/webmcp-polyfill/dist/index.js` 得出）

| 对象 | `registerTool` 后派发 | 谁能收到 |
|---|---|---|
| `navigator.modelContext`（主 context，经 `initializeBuiltinWebMCP` 挂到 `document.modelContext`） | `toolchange` | 监听主 context 的 `toolchange` |
| `navigator.modelContextTesting`（testingShim） | `toolchange` + `toolschanged` | 监听 testingShim 的 `toolschanged` |

T-016 的 App.vue 监听的是 `document.modelContext` 的 `toolschanged` —— 主 context 上**不发这个事件**。
这解释了为什么启动期已有工具能上报，而路由切换后新注册的工具永远不重报。

### 10.2 两个页面工具的实现差异

| 维度 | entity-table | crontab-table（修复前） |
|---|---|---|
| `registerPageTool` 调用 | 有 `tools` 元数据 | 只有 handlers，无元数据 |
| 模糊过滤 | `link` 用 equals（但 agent 用 `contains` 走页面 UI） | 只有 equals，没有 `name_contains` |
| 返回内容 | 拼出 `rows` JSON + total | 仅"查询成功，页码 X" |
| 注册时机 | 启动首轮上报前（`query-entity-list` 已在清单） | 用户切换路由后才注册，且无重报 |

### 10.3 对方案的影响

- T-017 已实测闭环，无需再改下行通道；剩余问题全部落在"工具元数据与重报时机"。
- Crontab 仍是 skill 文案里"人类式操作"的推荐演示场景，`query-crontab-list` 补齐元数据
  是为了让工具清单完整、可排错，并未改变"优先用 `page-agent-tool` 操作界面"的产品约定。
- `navigate_url` 需要在命中 404 时重建动态路由重试，否则 agent 会在错误页面上继续推理。

### 10.4 B 方案验证结论（2026-11-24 收敛）

T-018 实测通过后，B 方案（agent 在已登录页面直接调用前端工具）验证闭环：
Chrome/Edge 任意角色均可完成 WebMCP 页面操作，无需浏览器扩展、无需另起 9222 独立 Chrome。

结论更新：此前"createMcpServer 未调用 / 上报源选错 / 下行通道断 / 重报时机错 / 工具契约缺"
五层断链已逐层关闭。剩余 T-015（PC 零插件）不再是"让 agent 能操作已登录页面"的必要条件，
而是"把该能力搬进 PC 客户端内嵌 web-admin"的载体问题；`agent-rbac-delegation-v1` 为独立后续工程。
