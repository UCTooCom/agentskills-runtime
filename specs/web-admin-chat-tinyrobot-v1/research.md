# 用户原始需求

> 「请用opentiny最新版本的聊天页面，替换web项目中的原有聊天页面 `apps/web-admin/src/views/chat/index.vue`」
>
> 「使用 `apps/agentskills-runtime/skills/sdd` 目录中的规范驱动开发技能进行开发，先在 `apps/agentskills-runtime/specs` 目录创建工程目录和文档」
>
> 「遵循项目已有开发规范，对接 agentskills-runtime 后端 webmcp 聊天接口，可以参考 `apps/agentskills-runtime/specs/genui-chat-integration` 目录中的全局右下角悬浮窗的 tiny-remoter 集成工程文档」

- 目标：用 OpenTiny TinyRobot v1.0 的**完整聊天页**替换 web-admin 路由聊天页，同时保持既有 webmcp 后端对接契约与 GenUI 集成能力不被破坏。
- 范围（In Scope）：`src/views/chat/index.vue` 页面替换；复用仓内已 vendored 的 `@opentiny/tiny-robot-chat` Chat 套件源码；补齐必要的 Vite alias；保持 webmcp 后端契约（baseURL / `"<code>:<modelId>"` 通道 / MCP / 会话注册）；GenUI 开关与渲染能力不回退。
- 非范围（Out of Scope）：不碰 `src/App.vue` 全局右下角悬浮窗；不改 `agentskills-runtime` 后端；不引入 React；不把聊天组件替换为 `GenuiChat`；本阶段不新增 npm 依赖、不跑 `pnpm install`。
- 关键约束：所有 Node 命令在仓库根执行；`@vue/shared` 不可进 Vite `dedupe`（本日已修，2026-11-16）；AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行。

---

# 研究结果

## 一、现状与定位

### 1.1 与既有相关工程的关系

本任务与仓库内三个既有工程强相关，定位为**「复用底座 + 局部替换」**，不是全新工程：

1. **`genui-chat-integration`（同 specs 目录）**：已定稿的 GenUI 实装工程。它确立了 web-admin 的**双聊天入口**边界——入口 A `src/views/chat/index.vue → ChatRemoter.vue → TinyRobotChat.vue`，入口 B `src/App.vue → npm TinyRemoter`（全局右下角悬浮窗），并要求 GenUI 开关两入口一致（`genui-enabled.ts`）。本任务**只替换入口 A 的路由聊天页**，入口 B 保持不动，但必须保证 GenUI 开关/渲染能力在替换后仍成立。该工程明确红线「不把聊天组件替换成 `GenuiChat`」「不覆盖 `TinyRobotChat.vue`」（因其含 `linkifyTextNodes` bugfix、`contentRendererMatches` 0.5.1 迁移等多处本地修复）。
2. **`multimodal-native-chat`（spec L44）**：确立「不将 tiny-remoter 聊天组件重构或替换为 GenuiChat，仅对齐 wire 契约」的边界，本任务继承。
3. **vendored `src/lib/tiny-robot/packages/chat`**：已同步进仓的 OpenTiny Chat 套件源码（v1.0 能力），但尚未接入 web-admin 主应用——`package.json` 版本字段为 `0.5.1`，`src/index.ts` 已导出 `TrChat`、`TrChatUI`、`useChatRuntime`、`useChatRuntimeFromConversation`、`useChatRuntimeAdapter` 等完整能力；`Chat.vue` / `ChatUI.vue` 已实现 v1.0 文章描述的完整聊天页、Runtime、模型选择、MCP 面板与浮窗布局。属于「**已有但只有源码、未接线**」的半成品，本次要补齐接线。

### 1.2 本质区别（决定不能简单复用）

现有聊天链路与 vendored TrChat 栈形似但驱动源不同，不能直接把 `ChatRemoter.vue` 当成 TrChat 用：

| 维度 | 现有入口 A 栈 | vendored TrChat 栈 | 工程结论 |
|---|---|---|---|
| 页面骨架 | `index.vue` 是介绍页 + 「打开聊天」按钮，聊天以 `ChatRemoter` 浮窗呈现 | `TrChat` 自身即完整聊天页（会话列表 / 消息区 / 输入区 / 浮窗） | 需把「介绍页 + 浮窗按钮」改造为直接承载完整聊天页 |
| 请求驱动 | `TinyRemoter`（`@opentiny/next-remoter`）内部 `CustomAgentModelProvider` | `useChatRuntime` → `useConversation` → `responseProvider`（`fetch + SSE`） | 后端契约要**重新落到 Runtime 层**，不能沿用 Remoter 内部实现 |
| 会话协议 | `session_created` 事件 → `session-created` emit + `registerToolsToBackend` | `ChatRuntime` 未见等价的「会话创建 / 工具注册」事件契约 | **待核实**：需自定义 `responseProvider` / 插件桥接 |
| MCP | `mcpServers` → `/api/v1/uctoo/webmcp/mcp`（`type: sse`） | `mcpServers` → `createDefaultMcpAdapter` + `createMcpToolPlugin` | **待核实**：两套 MCP 语义是否同构 |
| 模型通道 | `llmConfigs[].model = "<code>:<modelId>"` | `modelProviders[].models[].id` 作为请求 `model` | 语义可对齐（`model.id` 可取 `"code:modelId"`），但需实测 |
| GenUI 挂载 | `TinyRobotChat.vue` 的 `contentRendererMatches` | `ui.bubble.bubbleProvider`（`Omit<BubbleProviderProps,'store'>`）→ `TrBubbleProvider` | 存在潜在挂载点，但**需 POC 验证**与既有 GenUI 改造兼容 |

## 二、已有可复用基础设施盘点

> 仅列与本次任务强相关项，每条标注「路径 + 能复用什么 + 复用方式」。

### 2.1 vendored Chat 套件（核心复用对象）
- `src/lib/tiny-robot/packages/chat/src/index.ts`：已导出 `TrChat`、`TrChatUI`、`useChatRuntime`、`useChatRuntimeFromConversation`、`useChatRuntimeAdapter` 及全部 `types` —— **原样作为 alias 入口**，无需改导出。
- `.../chat/src/Chat.vue`：`TrChat = ChatUI + useChatRuntimeAdapter`，`props` 含 `runtime` / `ui` / `floatingState` / `historyData`，`emits` 含 `bubble-event`、`runtime-action-error`，`defineExpose` 含 `send` —— **改造复用**（作为新页面主组件）。
- `.../chat/src/ChatUI.vue`：完整聊天界面，含 `layout-main` 等大量插槽与 `submit` / `bubble-event` / `mcp-*` 事件 —— **原样调用**（由 `TrChat` 内部驱动）。
- `.../chat/src/runtime/useChatRuntime.ts`：三种接入方式之一「`TrChat + useChatRuntime`」的入口；接收 `modelProviders` / `mcpServers` / `conversation` / `beforeSend`，内部生成 `responseProvider` —— **改造复用**（需桥接 webmcp 契约）。
- `.../chat/src/runtime/provider/{types,responseProvider,requestPlugin}.ts`：provider 配置 `type: 'openai'|'deepseek'|'qwen'`、`apiUrl`、`models`；请求体 `model` 取自 `model.id`，走 `fetch + sseStreamToGenerator` —— **复用协议骨架 + 待扩展**。
- `.../chat/src/composables/useChatRuntimeAdapter.ts`：把 `ChatRuntime` 映射为 `ChatUIData`（conversation/bubble/sender/model/mcp/request）并统一 `runtime.actions.send` —— **原样复用**。
- `.../chat/src/types/ui/{data,options}.ts`：`ChatUIData` / `ChatUIOptions`（含 `ui.layout.surface.mode='floating'`、`ui.bubble.bubbleProvider`、`ui.model`、`ui.mcp`）—— **原样复用配置契约**。

### 2.2 webmcp 后端对接契约（必须保留）
- `src/views/chat/index.vue`：当前路由页已持有 `channelCatalog`（`fetchChannelCatalogWithRetry`）、`selectedChannelId`（`"code:modelId"`）、`handleSessionCreated`（登记 LRT 进度会话）、`addLrtSession` —— **改造复用**（保留通道目录与会话登记逻辑）。
- `src/lib/webmcp-sdk/packages/next-remoter/src/components/ChatRemoter.vue`：webmcp 后端对接的事实标准层，关键契约：
  - `llmConfig.baseURL = getRuntimeMcpUrl()`（`ChatRemoter.vue:157-163`）；
  - `llmConfigs[].id` / `.model` 严格为 `"<code>:<modelId>"`，`providerType: 'openai'`（`ChatRemoter.vue:102-128`）；
  - `mcpServers[].url = ${agentRoot}/api/v1/uctoo/webmcp/mcp`、`type: 'sse'`（`ChatRemoter.vue:196-208`）；
  - `systemPrompt` 内嵌 `getRegisteredToolsForBackend()` 工具清单（`ChatRemoter.vue:172-194`）；
  - `session_created` → `registerToolsToBackend`，POST 到 `${agentRoot}/api/v1/uctoo/mcp/stream`，`method: 'registerTool'`（`ChatRemoter.vue:237-298`）。
  —— **契约复用 / 实现替换**：这些契约必须在新 Runtime 适配层中以等价形态保留，**不改成外部 OpenAI 服务**。

### 2.3 构建配置与依赖现状
- `config/vite.config.base.ts`：已有 `@opentiny/tiny-robot`、`@opentiny/tiny-robot-svgs`、`@opentiny/tiny-robot-kit`（shim）等 alias（L72-88），`dedupe: ['vue']`（L99，已移除 `@vue/shared`），`optimizeDeps.entries` 固定 `index.html`（L145）—— **改造复用**（补 chat alias，其余不动）。
- `apps/web-admin/package.json` + 根 `pnpm-lock.yaml`：`tiny-robot-kit@0.5.1` 精确锁；**无 `@opentiny/tiny-robot-chat` 依赖记录**（lock 仅见 `tiny-robot{,-kit,-svgs}` 0.3.3/0.5.1）—— 支撑「复用 vendored 源码 + alias」路线。

### 2.4 GenUI 集成工程（边界与约束来源）
- `genui-chat-integration/{research,design,spec,tasks,final-decision}.md`：提供双入口边界、不替换聊天组件红线、开关一致性要求，以及 `contentRendererMatches` 0.5.1 契约、`GenuiCard.vue` 渲染常驻、`next-remoter-genui-enabled` 持久化等既有改造 —— **约束复用 / 待回归验证**。

### 2.5 v1.0 参考文档（能力清单）
- `apps/web-admin/docs/tiny-robot-v1.0-release.md`：确认三种接入方式（TrChat+useChatRuntime / TrChatUI+自有逻辑 / TrChat+useChatRuntimeFromConversation）、`ui.sender.toolbar` 重排隐藏入口、`ui.layout.surface` 浮窗、模型选择器、`mcpServers` 扩展面板、`toolPlugin.shouldPauseToolCall` 工具确认 —— **能力参照**。

## 三、能力缺口分析（已有 vs 待建）

| 缺口 | 现状 | 待建（本工程范围） | 复用/新建 |
|------|------|-------------------|-----------|
| `@opentiny/tiny-robot-chat` 模块解析 | Vite alias 只覆盖 `@opentiny/tiny-robot` / `-svgs` / `-kit`，**无 `-chat` alias**；npm 也未装该包 | 补一条 alias 指向 vendored `packages/chat/src/index.ts`；注意 `tiny-robot` 字符串 find 会前缀命中 `-chat`，需精确正则或置于其前 | 复用 vendored 源码 / 新建配置 |
| 路由聊天页形态 | `index.vue` 是介绍页 + 浮窗按钮，聊天由 `ChatRemoter` 承载 | 改为直接渲染完整聊天页（TrChat），并保留 Agent 选择、通道目录、会话登记 | 改造复用 |
| webmcp 请求契约落到 Runtime | 契约集中在 `ChatRemoter.vue`（TinyRemoter 内部） | 在 `useChatRuntime` 层以等价 `responseProvider` / `beforeSend` / 插件承载 `baseURL` + `"code:modelId"` + SSE | 复用契约 / 新建适配层 |
| 会话创建与工具注册 | `session_created` → `registerToolsToBackend` 在 Remoter 内 | 在新 Runtime 栈中补齐会话创建事件与 `registerTool` 投递（或证明后端不依赖前端注册） | 待核实 / 新建 |
| MCP 面板 | Remoter `mcpServers` 指向 webmcp/mcp | 映射到 `ChatMcpServers` 并验证 tool discovery / 启停语义 | 待核实 / 改造 |
| GenUI 挂载 | 挂在 `TinyRobotChat.vue` 的 `contentRendererMatches` | 验证 `ui.bubble.bubbleProvider.contentRendererMatches` 能否承载既有 `GenuiCard.vue` 与开关 | 待核实 / 回归验证 |
| 工具确认 / 扩展面板 | 现有 ChatRemoter 未启用 v1.0 的确认卡片与扩展面板 | 本期是否实现需闸口确认（见第五节未知项） | 待决策 |
| 构建与浏览器验证 | 本阶段不跑构建 | 由用户在仓库根执行 Vite dev/build 与浏览器实测并回传 | 人工步骤 |

## 四、推荐工程方案

### 4.1 总体形态

一个**「路由聊天页替换 + Runtime 适配 + Vite alias 补齐」的前端集成工程**，与 `genui-chat-integration` 平级；只替换入口 A（`src/views/chat/index.vue`），不触碰 `src/App.vue` 全局悬浮窗，不新增 npm 依赖。

### 4.2 核心编排草图（供后续 design 细化）

```
闸口 G0：确认范围与未知项（会话注册 / MCP 语义 / GenUI 挂载 / 工具确认取舍）
   │
   ├─ ① 盘点并锁定可复用基础设施（本研究 §2）────────────┐
   │                                                       │
   ├─ ② 补 Vite alias（@opentiny/tiny-robot-chat → vendored src）
   │        └─ 防坑：不能让 tiny-robot 前缀规则劫持 -chat 解析
   │
   ├─ ③ 选型闸口 G1：TrChat + useChatRuntime（推荐）
   │        └─ 备选：TrChatUI + 自有发送逻辑（保留 Remoter 对接层）
   │
   ├─ ④ 实现 webmcp → Runtime 适配层（baseURL / model / mcp / session / systemPrompt）
   │        └─ POC：请求体 model 是否为 "code:modelId"、SSE 是否通、会话是否注册
   │
   ├─ ⑤ 改造 index.vue 直接承载 TrChat，保留 Agent/通道目录/会话登记
   │
   ├─ ⑥ GenUI 挂载迁移 + 双入口开关一致性回归（不碰 App.vue）
   │
   └─ ⑦ 闸口 G2：用户本地构建 + 浏览器实测回传 → spec/design/tasks 收口
```

### 4.3 复用决策（严守「优先复用」原则）

**明确回答：为什么复用 vendored Chat 源码，而不是 npm 安装 `@opentiny/tiny-robot-chat@1.0`。**

1. 源码已完整在仓：`packages/chat/src/index.ts` 导出齐全，`Chat.vue` / `ChatUI.vue` 已实现 v1.0 文章描述的完整聊天页、Runtime、模型选择、MCP 面板、浮窗布局；`package.json` 的 `0.5.1` 是 vendored monorepo 的版本标识，不代表功能缺失。
2. 依赖现状不支持「顺手安装」：web-admin `package.json` 与根 `pnpm-lock.yaml` 均无 `@opentiny/tiny-robot-chat` 记录；新增 npm 依赖需在仓库根跑 `pnpm install`，与「本阶段不新增依赖 / Node 命令在仓库根」约束冲突，且会引入新的版本冲突面（参见 genui 工程 0.3.3 vs 0.5.1 的教训）。
3. 构建配置已有同构范式：三条 `tiny-robot*` alias 已把 `@opentiny/tiny-robot` / `-svgs` / `-kit` 指向 vendored 源码；补一条 `-chat` alias 是最小、同构的改动。
4. 默认复用清单：`Chat.vue` / `ChatUI.vue` / `useChatRuntime` / `useChatRuntimeAdapter` / `ChatUIData` / `ChatUIOptions` / `index.vue` 的 Agent 与通道目录逻辑 / `ChatRemoter.vue` 暴露的后端契约 / `genui-chat-integration` 的开关与渲染改造 / Vite alias 与 `dedupe: ['vue']`。
5. 仅当「Runtime 的 provider 契约确实承载不了 webmcp 会话/注册协议」时，才**新建最小 webmcp 适配插件**（理由：Runtime 内置 `responseProvider` 只有 `fetch + SSE`，无 `session_created` / `registerTool` 语义，复用明显不成立）——该文件数控制在 §4.4 范围内。

**候选方案与推荐（研究阶段给推荐，留待 spec 固化）：**

- **候选一（推荐）：`TrChat + useChatRuntime`**。理由：v1.0 文章「方式一」的完整聊天页形态最贴合「替换原有聊天页面」；vendored 源码已具备全部 UI 能力；`modelProviders[].models[].id` 可取 `"code:modelId"`，`responseProvider` 的 `fetch + SSE` 与 webmcp 的 OpenAI 兼容端点同构，改造面集中在适配层。**风险**是会话创建/工具注册/MCP 语义需 POC 验证。
- **候选二（备选）：`TrChatUI + 自有发送逻辑`**。理由：对应文章「方式二」，可最大限度保留 `ChatRemoter.vue` 已验证的 webmcp 对接层（不需要重写协议），后端风险最低。**风险**是 `ChatRemoter` 当前渲染的是 `TinyRobotChat.vue` 而非 `TrChatUI`，两者组合方式需额外设计，且页面骨架要自行实现。
- 本研究**推荐候选一**，但不排除候选二；最终由 spec 闸口结合 POC 结论固化。

### 4.4 需新建的最小集合

1. 修改 `apps/web-admin/config/vite.config.base.ts`：新增 `@opentiny/tiny-robot-chat` 的精确 alias（指向 vendored `packages/chat/src/index.ts`），并确保不被 `@opentiny/tiny-robot` 前缀规则劫持（`dedupe` 保持 `['vue']`，`@vue/shared` 不得加入）。
2. 新增 webmcp → Runtime 适配模块（落点待 spec 定，建议 `src/lib/webmcp-sdk/packages/next-remoter/src/composable/` 或 chat 适配目录）：承载 `baseURL=getRuntimeMcpUrl()`、`model="<code>:<modelId>"`、`mcpServers`、会话创建事件、`registerTool` 投递、`systemPrompt`。
3. 改造 `apps/web-admin/src/views/chat/index.vue`：从介绍页改为直接承载 `TrChat`，保留 Agent 选择、通道目录、`handleSessionCreated` / `addLrtSession` 逻辑。
4. 新增样式引入（vendored `@opentiny/tiny-robot` 与 `-chat` 的样式入口），并核对与现有 0.5.1 样式不冲突。
5. GenUI 挂载与开关一致性回归所需的**最小**改造（具体文件由 GenUI 工程现状 + POC 结论决定，本阶段不预判数量）。

## 五、关键设计决策与风险

1. **决策：复用 vendored Chat 源码 + Vite alias，不新增 npm 依赖、不跑 `pnpm install`。** 原因见 §4.3；这是满足版本一致性与红线约束的最小路径。
2. **决策：研究阶段推荐 `TrChat + useChatRuntime`，但保留 `TrChatUI + 自有发送逻辑` 备选。** 原因见 §4.3；最终选择留待 spec 闸口固化。
3. **风险（高）：ChatRuntime 的 provider 接口能否直接承载 webmcp 的 `"code:modelId"` 与 SSE/会话协议。** 源码显示 `responseProvider` 以 `fetch(apiUrl)` 发送、`model` 取 `model.id`、用 `sseStreamToGenerator` 解析 SSE；把 `apiUrl` 设为 `getRuntimeMcpUrl()`、`models[0].id` 设为 `"code:modelId"` 在**请求体层面可对齐**，但 `session_created`、`registerTool` 到 `/mcp/stream`、`systemPrompt` 注入**均不在 `useChatRuntime` 既有契约内**。缓解：POC 前先只读确认 webmcp 后端是否可以不依赖前端会话注册；若依赖，则新建最小适配插件，**不得改成外部 OpenAI 服务**。
4. **风险（中）：MCP 语义差异。** `ChatMcpServers` 走 `createDefaultMcpAdapter` + `createMcpToolPlugin`（工具发现/启停/调用），与现有 webmcp 的 SSE + `/mcp/stream` 注册是否同构未知。缓解：POC 验证工具发现与调用链路，失败则回退到「TrChatUI + 自有发送逻辑」候选。
5. **风险（高）：GenUI 开关/渲染能力在换栈后丢失。** 现有改造挂在 `TinyRobotChat.vue` 的 `contentRendererMatches`；vendored `TrChat` 提供 `ui.bubble.bubbleProvider`（`Omit<BubbleProviderProps,'store'>`）作为潜在挂载点，但能否透传 `contentRendererMatches`、与 `GenuiCard.vue` 渲染常驻及 `next-remoter-genui-enabled` 四档开关共用，未实测。缓解：spec 必须把「GenUI 双入口不回退」列为 REQ；POC 验证迁移路径；不碰 `App.vue` 入口。
6. **风险（中）：alias 前缀命中。** `tiny-robot` 为字符串 `find`，会按前缀命中 `tiny-robot-chat`，导致解析到 `components/src/index.ts/chat` 而失败（genui 工程已有同类坑）。缓解：chat alias 用精确正则 `/^@opentiny\/tiny-robot-chat$/` 或置于 `tiny-robot` 规则之前。
7. **风险（中）：工具确认 / 扩展面板是否本期实现。** v1.0 提供 `toolPlugin.shouldPauseToolCall` + `bubble-event` 的 resume/reject、`ui.extensions.tabs`，但现有 ChatRemoter 未启用；本期范围未定。缓解：列为闸口 G0 问题，由用户决定纳入本期或后续。
8. **约束（红线，不可协商）：** 所有 Node 命令在仓库根执行；`@vue/shared` 不可进 `dedupe`（`vite.config.base.ts:95-99` 已注明 2026-11-16 修复，勿回退；注意 `genui-chat-integration/final-decision.md:630` 的旧记录已过时）；AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行；不碰 `App.vue` 全局悬浮窗；不改 `agentskills-runtime` 后端；不引入 React；不降 `tiny-robot-kit@0.5.1`。

**必须诚实标注的未知/待核实项（不编造确定性结论）：**

- `session_created` / `registerToolsToBackend` 在 webmcp 后端是否为**必需**前置（若为可选，则适配层可大幅简化）。
- `ChatMcpServers` 与 `/api/v1/uctoo/webmcp/mcp`（SSE）协议是否同构，工具发现/调用是否可直接对接。
- GenUI 开关在 `TrChat` 中的具体挂载方式（`ui.bubble.bubbleProvider` 能否承载 `contentRendererMatches`）及四档开关迁移是否受影响。
- 工具确认 / 扩展面板是否纳入本期。
- vendored chat 包声明的 `@vueuse/core@^13.9.0` 与 web-admin 的 `^10.11.1`、样式引入路径是否产生运行时/构建冲突（未实测）。
- 用户在 `index.vue` 中「不选 Agent 则使用默认模型」的语义如何映射到 `modelProviders` 的默认选中项。

## 六、后续步骤指引（交接给 spec / design / tasks）

- **下一步（需求规格）**：固化 REQ —— ① 路由聊天页替换为完整 TrChat；② webmcp 后端契约保持（baseURL / `"code:modelId"` / MCP / 工具注册 / systemPrompt），禁止改外部 OpenAI；③ 只替换入口 A、不碰 `App.vue`，GenUI 双入口开关与渲染不回退；④ 复用 vendored 源码 + alias，不新增 npm 依赖；⑤ 构建红线（仓库根 / `@vue/shared` 不进 dedupe / AI 不跑 cjpm / 用户本地验证）；⑥ 工具确认与扩展面板取舍（待闸口）。
- **再下一步（设计）**：细化 webmcp → Runtime 适配层（responseProvider / beforeSend / 插件边界）、`ChatMcpServers` 映射、会话与工具注册桥接、GenUI 挂载迁移与回归方案、样式与类型引入、alias 精确正则写法。
- **任务规划**：大致拆为五类 —— ① Vite alias 与样式配置；② webmcp Runtime 适配层；③ 路由聊天页改造（含 Agent / 通道目录 / 会话登记保留）；④ GenUI 挂载与双入口一致性回归；⑤ 人工构建 + 浏览器实测回传。

---

# 附录 A：本研究直接复用的关键文件索引

| 用途 | 文件 | 备注 |
|------|------|------|
| SDD 研究结构骨架 | `apps/agentskills-runtime/skills/sdd/templates/research-template.md` | 直接仿写结构 |
| v1.0 能力清单 / 三种接入方式 | `apps/web-admin/docs/tiny-robot-v1.0-release.md` | 原文引用 |
| 待替换路由聊天页 | `apps/web-admin/src/views/chat/index.vue` | 改造复用（保留 Agent / 通道目录 / 会话登记） |
| webmcp 对接契约事实源 | `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/components/ChatRemoter.vue` | 契约复用 / 实现替换 |
| vendored Chat 导出入口 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/index.ts` | 原样作为 alias 目标 |
| vendored Chat 包版本标识 | `apps/web-admin/src/lib/tiny-robot/packages/chat/package.json` | `0.5.1`（版本标识 ≠ 功能缺失） |
| TrChat 主组件 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/Chat.vue` | 改造复用 |
| 完整聊天界面 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/ChatUI.vue` | 原样调用（含插槽 / bubble-event） |
| Runtime 入口 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/runtime/useChatRuntime.ts` | 改造复用（webmcp 适配） |
| Provider 配置契约 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/runtime/provider/types.ts` | 复用，`models[].id` 承载 `"code:modelId"` |
| Provider 请求实现 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/runtime/provider/responseProvider.ts`、`requestPlugin.ts` | 复用骨架 + 待扩展（无会话/注册语义） |
| Runtime → UI 适配 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/composables/useChatRuntimeAdapter.ts` | 原样复用 |
| UI 数据 / 配置契约 | `apps/web-admin/src/lib/tiny-robot/packages/chat/src/types/ui/data.ts`、`options.ts` | 原样复用（`ui.bubble.bubbleProvider` 为 GenUI 潜在挂载点） |
| 构建配置现状 | `apps/web-admin/config/vite.config.base.ts` | 改造复用（补 chat alias；`dedupe: ['vue']` 不动） |
| 依赖现状（无 chat 包） | `apps/web-admin/package.json`、根 `pnpm-lock.yaml` | 支撑「复用 vendored + alias」路线 |
| 双入口 / 不替换组件边界 | `apps/agentskills-runtime/specs/genui-chat-integration/{research,design,spec,tasks,final-decision}.md` | 约束复用 / 待回归验证 |
| 组件替换边界 | `apps/agentskills-runtime/specs/multimodal-native-chat/spec.md`（L44） | 原文引用 |
