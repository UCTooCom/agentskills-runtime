# web-admin 聊天页替换为 OpenTiny TinyRobot v1.0 — 技术设计文档（design.md）

| 项 | 值 |
|---|---|
| 文档 | `design.md` |
| 关联上游 | `research.md`（只读调研结论，直接采信）、`spec.md`（REQ-CHATV1-01 … REQ-CHATV1-08 为权威编号与标题，本文逐条引用，**不得改动编号与标题**） |
| 生成日期 | 2026-11-16 |
| 版本 | 1.0 |
| 状态 | 草稿（待 gate-design 闸口确认；本文只写 HOW，不产出实现代码） |
| SDD 阶段 | design |
| feature_name | `web-admin-chat-tinyrobot-v1` |
| 撰写角色 | `sdd-design-writer` |
| 遵循模板 | `skills/sdd/templates/design_template.md`（10 节结构） |
| 本步边界 | 细化 webmcp → Runtime 适配层、alias 精确写法、GenUI 挂载迁移、4 项 POC 前置、降级策略与文件级变更清单；不跑构建 / 不跑浏览器验证 / 不新增 npm 依赖 / 不改后端 |

---

## 文档信息补充：口径与红线（贯穿全文）

- **已定**：只替换入口 A `apps/web-admin/src/views/chat/index.vue`；入口 B `src/App.vue` 全局右下角悬浮窗保持不动；主方案 `TrChat + useChatRuntime`，回退方案 `TrChatUI + 自有发送逻辑`；复用 vendored `src/lib/tiny-robot/packages/chat` + 补 Vite alias；不新增 npm 依赖、不跑 `pnpm install`。
- **待核实（一律写为「验收前置」，禁止写成「已支持 / 已验证通过」）**：① `session_created` / `registerTool` 是否后端必需；② `ChatMcpServers` 与 webmcp SSE 是否同构；③ `contentRendererMatches` 能否迁移到 vendored `TrChat` 的 `ui.bubble.bubbleProvider`；④ `@vueuse/core`（vendored `^13.9.0` vs web-admin `^10.11.1`）是否有运行时冲突。详见 §3.5。
- **红线（不可协商）**：所有 Node 命令在仓库根执行；Vite `dedupe` 只能是 `['vue']`，`@vue/shared` 不得回退加入；AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行；不引入 React；不把聊天组件替换为 `GenuiChat`；不覆盖 `TinyRobotChat.vue` 既有本地修复；不降低 `@opentiny/tiny-robot-kit@0.5.1`；不把请求改指向外部 OpenAI 或写死域名。

---

## 1. 设计概述

### 1.1 设计目标

把 web-admin 入口 A 的路由聊天页从「介绍页 + 打开聊天浮窗按钮」升级为 vendored OpenTiny TinyRobot v1.0 完整聊天页（`TrChat`），同时满足三条不回退：webmcp 后端契约不回退、GenUI 开关与渲染能力不回退、双入口开关一致性不回退。以「复用 vendored 源码 + 精确 alias + 最小适配层」为路径，把改造面收敛在前端集成层，不触碰后端与入口 B。

对应需求：REQ-CHATV1-01（页面形态）、REQ-CHATV1-02（契约保持）、REQ-CHATV1-04（Agent/通道）、REQ-CHATV1-05（GenUI 不回退）、REQ-CHATV1-06（alias/依赖红线）。

### 1.2 设计原则

1. **优先复用、最小新建**：vendored Chat 套件已具备 v1.0 完整能力（`src/index.ts:1-35` 导出齐全），仅在契约无法承载处新建最小适配模块；不为「看起来更干净」重写 UI 或协议。
2. **契约锚定事实源**：webmcp 契约逐条对应 `ChatRemoter.vue` 既有实现（行号见 §3.2 映射表），baseURL 只能来自 `getRuntimeMcpUrl()`（`src/utils/runtime-config.ts:133-135`）。
3. **待核实项诚实标注**：源码未提供的语义（`session_created`、`registerTool`、`systemPrompt` 显式注入、SSE MCP 同构）一律标注「验收前置」，并配套「POC 不通过时的回退方案」，不编造已支持。
4. **换栈不丢能力**：GenUI 四档开关、渲染常驻、action 回传在新栈中必须有等价落点，否则执行 §3.4 的明确回退策略。
5. **扩展点不堵死**：工具确认卡片（`toolPlugin.shouldPauseToolCall` + `bubble-event`）与业务页签接入位本期不实现但保留（REQ-CHATV1-08）。
6. **红线优先于优雅**：`dedupe: ['vue']`、`@vue/shared` 不入 dedupe、不新增依赖、用户本地验证等红线优先于任何「改进」冲动。

### 1.3 技术选型

| 组件 | 技术选型 | 说明 |
|------|---------|------|
| 编程语言 | TypeScript + Vue 3 SFC | 沿用 web-admin；vendored Chat 为 Vue 3 `<script setup>` |
| 框架 | Vue 3 + Vite（`@vitejs/plugin-vue`） | 沿用现有 `vite.config.base.ts`，不引入其它框架 |
| 聊天 UI 底座 | vendored `@opentiny/tiny-robot-chat`（`src/lib/tiny-robot/packages/chat`） | 通过精确 alias 解析到 `packages/chat/src/index.ts`；不 npm 安装 |
| Runtime | `useChatRuntime` → `useConversation` → `responseProvider`（`fetch + sseStreamToGenerator`） | 主方案；webmcp 契约在此层以等价形态落地 |
| 请求/流 | 复用 vendored `responseProvider.ts` 的 `fetch + sseStreamToGenerator`，或自定义等价 provider | 二者互斥，取舍见 §3.2.4 与闸口问题 Q2 |
| MCP | `ChatMcpServers` + `createDefaultMcpAdapter`，或 `UseChatRuntimeMcpAdapter` 自定义 | 与 webmcp SSE 同构性属 POC2，失败走自定义 adapter 或回退方案 |
| 数据库 | 沿用现有 web-admin，无新增 | 本工程不建表、不建列；GenUI 状态仍走 localStorage |
| 样式 | vendored `@opentiny/tiny-robot` / `-chat` 样式入口 + 必要深度选择器 | 不降低 0.5.1，不改既有 shim |

---

## 2. 系统架构

### 2.1 架构图（主干链路与替换边界）

```
┌─────────────────────────── web-admin (Vue 3 + Vite) ───────────────────────────┐
│                                                                                 │
│  【入口 A｜本次唯一被替换】                                                      │
│  src/views/chat/index.vue                                                       │
│    ├─ 保留：fetchAgents / fetchChannels(channelCatalog) / selectedChannelId      │
│    ├─ 保留：handleSessionCreated → addLrtSession（LRT 进度会话登记）             │
│    ├─ 改造：介绍页 + 「打开聊天」按钮  ──►  直接渲染 TrChat 完整聊天页            │
│    └─ 新增接线：ui.bubble.bubbleProvider（GenUI 渲染器）                          │
│                         │ props: runtime / ui / historyData                      │
│                         ▼                                                        │
│  ┌────────────────────────────────────────────────────────────┐                │
│  │ vendored TrChat（Chat.vue = ChatUI.vue + useChatRuntimeAdapter）│                │
│  │   ChatUI.vue：会话列表 / 消息区 / 输入区 / 大量 layout 插槽   │                │
│  │   useChatRuntimeAdapter.ts：Runtime → ChatUIData             │                │
│  └──────────────────────────┬─────────────────────────────────┘                │
│                             │ runtime                                          │
│                             ▼                                                  │
│  ┌────────────────────────────────────────────────────────────┐                │
│  │ 【新增】webmcp → Runtime 适配层（最小模块，见 §3.2）         │                │
│  │   channelCatalog → modelProviders(models[].id="code:modelId")│                │
│  │   getRuntimeMcpUrl() → apiUrl                               │                │
│  │   getRegisteredToolsForBackend() → systemPrompt 工具清单     │                │
│  │   mcpServers → ChatMcpServers / 自定义 mcp adapter          │                │
│  │   session_created / registerTool → 最小桥接 + LRT 登记       │                │
│  └──────────────────────────┬─────────────────────────────────┘                │
│                             │ fetch + SSE / JSON-RPC                            │
└─────────────────────────────┼─────────────────────────────────────────────────┘
                              ▼
        webmcp 后端：getRuntimeMcpUrl() = <agentRoot>/api/v1/uctoo/webmcp/mcp
        MCP stream：  <agentRoot>/api/v1/uctoo/mcp/stream（registerTool）
        通道目录：    fetchChannelCatalogWithRetry()

  【入口 B｜本次不碰】src/App.vue → npm TinyRemoter（全局右下角悬浮窗）
        ▲ 与入口 A 共享同一 GenUI 四档开关持久化（config/genui-mode.ts）
        └── 红线：不改 App.vue、不覆盖 TinyRobotChat.vue、不换 GenuiChat
```

### 2.2 模块划分

| 层 | 模块 | 状态 | 落点（相对 `apps/web-admin/`） |
|---|---|---|---|
| 构建层 | chat 精确 alias | 改造 | `config/vite.config.base.ts`（`dedupe: ['vue']` 不动） |
| 页面层 | 路由聊天页直接承载 TrChat | 改造 | `src/views/chat/index.vue` |
| 适配层 | webmcp → Runtime 契约映射 | **新建（最小）** | `src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts` |
| 适配层 | 会话创建 / registerTool 桥接 | **新建（最小）** | `.../src/composable/webmcpSessionBridge.ts`（可并入上者） |
| 适配层 | systemPrompt / apiUrl 请求注入 | **新建（最小，POC 后定形态）** | `.../src/composable/webmcpProviderRequest.ts` |
| GenUI | 共享气泡渲染器集合 | **新建（抽取）** | `.../src/config/genuiBubbleRenderers.ts` |
| UI 底座 | TrChat / ChatUI / useChatRuntime / useChatRuntimeAdapter | 复用（vendored） | `src/lib/tiny-robot/packages/chat/src/*` |
| 契约事实源 | `ChatRemoter.vue` 的 webmcp 对接契约 | 复用契约 / 保留文件 | `src/lib/webmcp-sdk/packages/next-remoter/src/components/ChatRemoter.vue` |
| GenUI 现状 | `TinyRobotChat.vue` 及本地修复 | **不覆盖**、仅抽取渲染器 | `.../src/components/TinyRobotChat.vue` |
| 入口 B | 全局悬浮窗 | **不修改** | `src/App.vue` |

### 2.3 【存量对比表】现有实现 / vendored TrChat 能力 / 结论

> 逐项给出「现有实现（含源码锚点）→ vendored TrChat 能力（含源码锚点）→ 结论：复用 / 改造 / 新建 / 不做什么」。结论只描述取舍，不含实现代码。

| 维度 | 现有实现（入口 A 栈） | vendored TrChat 能力 | 结论 |
|---|---|---|---|
| **页面骨架** | `index.vue:121-201`：介绍页（`chat-info`）+「打开聊天」按钮 → `showChat` → `ChatRemoter` 浮窗；`ChatRemoter.vue:337-385` 以 `TinyRemoter` 浮窗承载聊天 | `Chat.vue:202-323` = `ChatUI.vue` + `useChatRuntimeAdapter`，自身即完整页（会话列表 / 消息区 / 输入区 / `layout-*` 插槽 / `ui.layout.surface.mode='floating'`） | **改造**：`index.vue` 去掉介绍页与按钮，直接渲染 `TrChat`（入口 A 用 `normal` 形态）；浮窗能力保留但不用于入口 A；不重写 UI 骨架 |
| **请求驱动** | `ChatRemoter.vue:337-349`：`TinyRemoter` 内部 `CustomAgentModelProvider` 负责请求，`@message` 只处理 `session_created`（L237-246） | `useChatRuntime.ts:36-92` → `useConversation` → `responseProvider`（`responseProvider.ts:42-64` 的 `fetch + sseStreamToGenerator`）；内置插件 `errorStatePlugin` / `runConfigContextPlugin` / provider request / mcp tool | **改造（契约复用、实现替换）**：请求驱动落到 `useChatRuntime`；复用 `fetch + SSE` 骨架；不复用 Remoter 内部实现；`systemPrompt` 等 Remoter 私有语义需适配层补齐（§3.2.3） |
| **模型通道** | `ChatRemoter.vue:103-128`：`llmConfigs[].id` 与 `.model` 均为 `"<code>:<modelId>"`，`providerType:'openai'`；`selectedModelId` 持久化到 `localStorage`（L51-80） | `presets.ts:70-106`：`resolveProviderModels` 把 `models[].id` 解析为 `ChatResolvedProviderModel.id`；`responseProvider.ts:47` 以 `currentModel.id` 作请求体 `model` | **改造复用**：`channelCatalog` → `modelProviders`，`models[].id = "<code>:<modelId>"`；保留默认通道回落（L130-146）；**风险**：`presets.ts:63-68` 会为 `apiUrl` 追加 `/chat/completions`，后端是否接受属闸口问题 Q2 / POC 配套 |
| **MCP** | `ChatRemoter.vue:196-208`：`mcpServers = [{url: <agentRoot>/api/v1/uctoo/webmcp/mcp, type:'sse'}]`；工具注册走 `/mcp/stream`（L262-287） | `mcp/types.ts:1-13`：`ChatMcpServerConfig{id,name,baseUrl,installed?}`；`createDefaultMcpAdapter.ts:115-131` 用 `StreamableHTTPClientTransport` + `client.listTools()/callTool()`（L141/L289），工具名加 `<serverId>__<name>` 前缀（L44） | **待核实 / 改造（POC2）**：源配置形状与传输层均不同构；先做最小映射（`url`→`baseUrl`、`installed:true`），POC 失败改用 `UseChatRuntimeMcpAdapter` 自定义 `listTools/callTool`，再失败走降级策略；不宣称已同构 |
| **会话注册** | `ChatRemoter.vue:237-246`：`session_created` → `emit('session-created')` + `registerToolsToBackend`；L251-298：POST `<agentRoot>/api/v1/uctoo/mcp/stream`，`method:'registerTool'`，`jsonrpc:'2.0'`；`index.vue:102-108` → `addLrtSession` | `useChatRuntime.ts` 全文件**无** `session_created` / `registerTool` 事件或选项；`Chat.vue` emits 中亦无会话创建语义 | **新建（最小桥接，POC1 定必需性）**：适配层提供等价事件触发 + `registerTool` 投递 + 保留 `addLrtSession`；若后端不依赖注册则退化为仅 LRT 登记；核实前不得删除链路 |
| **GenUI 挂载** | `TinyRobotChat.vue:30`：`tr-bubble-provider :content-renderer-matches="contentRendererMatches" :store="bubbleStore"`；L749-851 共 6 条渲染器；四档开关 `genui-mode.ts` + `GenUISwitch`；action 回走 `tr-sender`（L653-661） | `options.ts:124-128`：`ui.bubble.bubbleProvider?: Omit<BubbleProviderProps, 'store'>`；`Chat.vue` 提供 `bubble-event` / `bubble-content-footer` 等插槽与 emit | **POC3 验证后决策**：优先把 6 条渲染器抽为共享模块，经 `ui.bubble.bubbleProvider` 挂载到 TrChat；action 改走 TrChat 暴露的 `send()`（`Chat.vue:88`）；失败则执行 §3.4 的「保留 TinyRobotChat.vue 作为 bubble renderer」或「暂缓替换并回退」；**不换 GenuiChat、不覆盖 TinyRobotChat.vue** |
| **样式** | `index.vue:203-321` scoped CSS；`TinyRobotChat.vue:1073-1290` 大量 `:deep()` 修复（tr-container / tr-bubble / 抽屉 / 提交按钮隐藏等） | `Chat.vue`/`ChatUI.vue` 自带组件样式，但无 web-admin 定制 `:deep()` 修复；vendored `@opentiny/tiny-robot` / `-chat` 样式需显式引入 | **新建 + 改造**：新增样式入口引入 vendored 样式；按需迁移必要深度选择器到 `index.vue`；不改 0.5.1 既有样式、不动 shim；详见 §3.7 |
| **Agent 选择** | `index.vue:15-16,30-49,126-134`：`agentList` + `TinySelect` 选 Agent（仅影响标题/展示），`channelCatalog` + `selectedChannelId` 决定实际模型；「不选则默认模型」（L161/L178） | `useChatRuntime` 有 `composer.model` 与 `selectModel`（`useChatRuntimeAdapter.ts:294-306`），但不感知 web-agent 概念 | **改造复用**：保留 `index.vue` 的 Agent 下拉与通道目录 UI；`selectedChannelId` 映射为 `modelProviders` 默认选中项（POC 验证请求体一致）；Agent 选择继续只作展示语义，不写死模型清单 |

### 2.4 组件交互（主干顺序）

1. 用户访问聊天路由 → `index.vue` 直接渲染 `TrChat`，传入 `runtime`（适配层产出）与 `ui`（含 GenUI `bubbleProvider`）。
2. `TrChat` 内部 `useChatRuntimeAdapter` 把 `ChatRuntime` 映射为 `ChatUIData`（`useChatRuntimeAdapter.ts:155-214`），渲染会话列表 / 消息区 / 输入区。
3. 用户选通道 / 发消息 → 适配层的 `modelProviders` 决定请求 `model`；`systemPrompt` 工具清单按 POC 结论注入。
4. `responseProvider` 向 `getRuntimeMcpUrl()` 发 `fetch + SSE`，分片回流为气泡。
5. 会话创建 → 适配层桥接触发 `registerTool` 到 `/mcp/stream`，并调用 `addLrtSession` 登记 LRT 进度会话。
6. Agent 回复含 GenUI 围栏 → `contentRendererMatches` → `GenuiCard` / `HtmlArtifact` 等渲染常驻；用户点击卡片 → action 拼为下一句走 TrChat 发送。
7. 入口 B 全程不参与本次改造，仅与入口 A 共享 `genui-mode.ts` 开关持久化。

---

## 3. 详细设计

### 3.1 【alias 方案】精确正则写法与放置顺序

#### 3.1.1 精确写法

在 `apps/web-admin/config/vite.config.base.ts` 的 `resolve.alias`（当前 L30-89）中新增一条，指向 vendored chat 入口：

| 项 | 值 |
|---|---|
| `find` | `/^@opentiny\/tiny-robot-chat$/` |
| `replacement` | `resolve(__dirname, '../src/lib/tiny-robot/packages/chat/src/index.ts')` |

该写法与文件内既有精确范式 `/^@opentiny\/vue-icon$/`（L51）、`/^@opentiny\/vue-theme$/`（L55）一致，解析目标是已存在的 `chat/src/index.ts`（该文件导出 `TrChat` / `TrChatUI` / `useChatRuntime` / `useChatRuntimeAdapter` / 全部 `types`，见 `index.ts:1-35`），**无需 npm 安装、无需改导出**。

#### 3.1.2 放置顺序

必须把该精确规则放在裸包名字符串规则 `find: '@opentiny/tiny-robot'`（当前 L81-83，指向 `components/src/index.ts`）**之前**。建议紧邻 `-kit` shim（L75-77）与裸 `-robot`（L81）之间插入，并保持三条既有 `tiny-robot*` 规则的相对顺序不变。`@opentiny/tiny-robot-svgs`（L85-88）与 `@opentiny/tiny-robot-kit`（L75-77）字符串更长，不会被 `-chat` 前缀命中，顺序无强制要求。

#### 3.1.3 为什么不能用字符串 `find`

Vite 的 alias 数组按**声明顺序**匹配，字符串 `find` 采用**前缀/子串包含**方式命中（文件内 L48-50 注释已明确该坑：「字符串 find 会按前缀命中 subpath」）。`@opentiny/tiny-robot` 是 `@opentiny/tiny-robot-chat` 的前缀：若 chat alias 用字符串 `find` 或放在裸 `-robot` 规则之后，裸 `-robot` 规则会先命中并把模块 ID 替换为 `.../components/src/index.ts`，残留的 `-chat` 被拼到该路径上（genui 工程同类坑见 `final-decision.md:622`、`design.md:163`），构建期解析失败。精确正则 `/^…$/` 只匹配完整裸包名，既不劫持 `-chat`，也不误吞 `-svgs` / `-kit` 与任何 subpath。

#### 3.1.4 `dedupe` 红线

- `dedupe` 保持 `['vue']`（当前 L99，**不动**）。
- **`@vue/shared` 不得回退加入**。原因已在源码注释 `vite.config.base.ts:95-98` 写明：pnpm 严格 `node_modules` 下 web-admin 根目录未直接安装 `@vue/shared`，把它加入 `dedupe` 会把解析 basedir 钉到 root，导致 `vue.esm-bundler.js` 的 `import ... from '@vue/shared'` 失败；移除后按 importer 解析到 Vue 自身虚拟存储，与 `dedupe('vue')` 同版本收口不冲突。
- `genui-chat-integration/final-decision.md:630` 记录的 `dedupe: ['vue', '@vue/shared']` 是 **2026-11-16 修复前的旧记录，已过时**，不得据其回退。
- 同时不破坏 `server.fs.allow`（L101-113）、`optimizeDeps.entries = index.html`（L145）、三条既有 shim 与 less `modifyVars`（L158-169）。

### 3.2 【webmcp → Runtime 适配层】

#### 3.2.1 模块落点与职责边界

**落点**：`apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts`（主），配套 `webmcpSessionBridge.ts`（会话桥接）与 `webmcpProviderRequest.ts`（apiUrl/systemPrompt 请求注入，形态由闸口问题 Q2 决定）。选择该目录的理由：与 webmcp 契约事实源 `ChatRemoter.vue` 同层，可直接复用 `getRegisteredToolsForBackend()` 与 `@/utils/runtime-config` 的 helper，不新增依赖、不污染页面。

| 职责 | 适配层负责 | 适配层不负责 |
|---|---|---|
| 契约映射 | `channelCatalog` → `modelProviders`；`getRuntimeMcpUrl()` → `apiUrl`；`mcpServers` → `ChatMcpServers` / 自定义 mcp adapter；工具清单 → `systemPrompt` | 不改后端契约、不写死域名、不改 `runtime-config.ts` |
| 会话 | 提供会话创建等价触发点、`registerTool` 投递、调用 `addLrtSession` | 不重写 LRT 事件体系、不改 `useLrtEvent` |
| 请求 | 在 `useChatRuntime` 允许的挂载点（自定义 `responseProvider` / `beforeSend` / `plugins`）落地请求体契约 | 不重复实现 SSE 解析（复用 `sseStreamToGenerator`） |
| 页面分工 | 只导出配置与回调 | UI 渲染、Agent 下拉、通道目录拉取仍由 `index.vue` 负责（不内联适配逻辑，满足 spec §4.4） |

#### 3.2.2 数据流：channelCatalog → modelProviders

```
index.vue.channelCatalog (fetchChannelCatalogWithRetry, index.vue:85-94)
        │  map：{ code, default_model, display_name, is_default, status }
        ▼
modelProviders: [{
  type: 'openai',                       // 对齐 ChatRemoter.vue:113
  apiUrl: getRuntimeMcpUrl(),            // 见 §3.2.3 / Q2
  models: channelCatalog.map(c => ({
    id: `${c.code}:${c.default_model}`,  // = "<code>:<modelId>"，对应 ChatRemoter.vue:107,112
    label: c.display_name || c.code,
    // 默认选中项对应 c.is_default（ChatRemoter.vue:110,138-142）
  })),
}]
        │  resolveProviderModels (presets.ts:70-106)
        ▼
responseProvider 请求体 model = currentModel.id (responseProvider.ts:47) = "<code>:<modelId>"
```

- **默认模型**：`is_default` 项作为 `modelProviders` 默认选中；用户不选 Agent 时沿用既有「默认模型」语义（`index.vue:161,178`）。
- **持久化**：`selectedChannelId` 继续由 `index.vue` 的 `v-model` 持有；是否保留 `ChatRemoter.vue:51-80` 的 `uctoo_llm_channel_last` localStorage 记忆，由任务阶段决定（属 UI 细节，不影响 wire 契约）。
- **失败即回退**：POC 若发现请求体 `model` 与 `"<code>:<modelId>"` 不一致（spec §5.4.3 场景 2），判定语义未对齐，触发 §3.6 降级。

#### 3.2.3 数据流：getRuntimeMcpUrl() → apiUrl（含 Q2 岔路）

- **源证据**：`ChatRemoter.vue:157-163` 的 `llmConfig.baseURL = getRuntimeMcpUrl()`；`runtime-config.ts:133-135` 定义 `getRuntimeMcpUrl() = getRuntimeApiURL() + '/api/v1/uctoo/webmcp/mcp'`。
- **目标**：适配层 `apiUrl` 唯一取 `getRuntimeMcpUrl()`，禁止 `import.meta.env` 直读或硬编码。
- **源码事实与风险**：`useChatRuntime` 使用 `modelProviders` 时会调用 `resolveProviderModels`（`useChatRuntime.ts:50`），其中 `presets.ts:63-68` 的 `normalizeChatCompletionsUrl()` 会在路径后**追加 `/chat/completions`**。因此走 `modelProviders` 路径时，实际 `fetch` 的 URL 是 `<agentRoot>/api/v1/uctoo/webmcp/mcp/chat/completions`，而非 `getRuntimeMcpUrl()` 原值。**后端是否接受该端点属闸口问题 Q2，必须由用户本地 POC 判定，不得假定。**
- **POC 不通过时的回退方案（不得编造已支持）**：
  - **路径 B（推荐回退）**：改走自定义 `responseProvider`——`useChatRuntime` 支持 `conversation.useMessageOptions.responseProvider`（`useChatRuntime.ts:40,64-69`）且此时**不得**再传 `modelProviders`（L46-48 互斥校验）。在自定义 provider 内直接 `fetch(getRuntimeMcpUrl())`，不经 `normalizeChatCompletionsUrl`；`model` 由请求插件写入 `requestBody`，UI 模型选择退化为由 `index.vue` 既有 Agent / 通道下拉承担。
  - 若路径 B 仍不能满足（例如后端要求 JSON-RPC 包装而非 OpenAI 形态），**不在前端捏造协议**，直接触发 §3.6 降级到 `TrChatUI + 自有发送逻辑`，保留 `ChatRemoter.vue` 已验证的对接层。

#### 3.2.4 数据流：systemPrompt 工具清单注入

- **源证据**：`ChatRemoter.vue:172-194`：`systemPrompt` 由 `getRegisteredToolsForBackend()` 拼出「前端页面工具」清单，作为 prop 传给 `TinyRemoter`；工具注册另走 `registerToolsToBackend`（L251-298）。
- **源码事实**：`useChatRuntimeOptions`（`useChatRuntime.ts:24-34`）**没有 `systemPrompt` 选项**；`createProviderResponseProvider`（`responseProvider.ts:6-70`）只透传 `requestBody` 并覆盖 `model` / `stream`，不读 `systemPrompt`。因此 webmcp 的工具清单**不能直接落到 Runtime 的现成选项**。
- **等价落点（POC 后择一，均属「新建最小适配」而非「已支持」）**：
  1. **自定义 `responseProvider`**：在发请求前把工具清单合并进请求体 `messages[0].content`（system 段）或后端约定的 system 字段；与 §3.2.3 路径 B 合并实现，最可控。
  2. **`beforeSend` / 插件注入**：`useChatRuntime` 提供 `beforeSend`（L29）与 `plugins`（经 `useMessageOptions.plugins`，L66），可在 `onBeforeRequest` 阶段写入工具清单；需 POC 确认写入的字段能被后端识别。
- **禁止**：不得剥离工具清单、不得注入未授权工具描述、不得改指向外部 prompt 服务；GenUI 的四档 prompt 注入（`CustomAgentModelProvider` 既有逻辑）须与本工具清单合并而非互相覆盖（关联 §3.4.2）。
- **POC 不通过时的回退方案**：若 POC 证明工具清单无法经上述挂载点进入后端请求，判定契约无法等价落地，**不在前端伪造 backend 行为**，触发 §3.6 降级到 `TrChatUI + 自有发送逻辑`（`ChatRemoter.vue` 的 `:system-prompt` 已验证链路原样保留）。

#### 3.2.5 数据流：mcpServers 映射

```
ChatRemoter.vue:196-208  mcpServers[] = { id:'chat-mcp', name, url:<agentRoot>/api/v1/uctoo/webmcp/mcp, type:'sse', enabled:true, addState:'added' }
        │  最小映射（形状对齐）
        ▼
ChatMcpServerConfig (mcp/types.ts:1-11) = {
  id: 'chat-mcp', name, baseUrl: <同一 url>, installed: true,
  headers?, timeout?
}
        │  createDefaultMcpAdapter (useChatRuntime.ts:52,61)
        ▼
StreamableHTTPClientTransport + client.listTools()/callTool()
```

- **不同构事实（必须诚实标注）**：现有 webmcp 用 `PluginInfo.type:'sse'`（SSE 传输 + `/mcp/stream` JSON-RPC 注册），vendored 适配器用 `StreamableHTTPClientTransport`（`createDefaultMcpAdapter.ts:120`）与 MCP `listTools/callTool`（L141/L289）；工具名被加 `<serverId>__<name>` 前缀（L44）。二者**语义不同构**，映射不等于可用。
- **POC2 判据**（见 §3.5.2）：以最小映射跑 `discover/listTools/callTool` 能否成功。
- **失败回退**：改用 `UseChatRuntimeMcpAdapter`（`useChatRuntime.ts:18-22,32` 提供 `mcp` 入参，与 `mcpServers` 互斥），由适配层自行实现 `listTools/callTool` 以贴合 webmcp SSE；若仍失败 → §3.6 降级。
- **扩展点保留**：工具启停 / 确认卡片由 `ChatMcpRuntime` 与 `ui.mcp` 提供接入位（`options.ts:42,154`），本期不实现但不堵死（REQ-CHATV1-08）。

#### 3.2.6 数据流：session_created / registerTool 桥接

- **源证据**：`ChatRemoter.vue:237-246`（`session_created` → emit + `registerToolsToBackend`）、L251-298（POST `<agentRoot>/api/v1/uctoo/mcp/stream`，`jsonrpc:'2.0'`，`method:'registerTool'`，逐工具 `fetch`）、`index.vue:102-108`（`handleSessionCreated` → `addLrtSession`）。
- **源码事实**：`useChatRuntime` 与 `Chat.vue` 均**无**会话创建事件契约；这是 Runtime 栈与 Remoter 栈最本质的差异（research §1.2）。
- **等价落点（新建最小桥接，POC1 定必需性）**：
  1. 在适配层暴露一个「会话创建回调」，在 Runtime 栈中选取可观测的等价触发点（如首个用户消息发送成功 / 首条 assistant 回复到达，具体时机由任务阶段结合 POC 定），回调内执行 `registerToolsToBackend` 等价的 `fetch(<agentRoot>/api/v1/uctoo/mcp/stream, method:'registerTool')`。
  2. 同一回调触发 `index.vue` 的 `handleSessionCreated`（保留 `addLrtSession` 与 `Modal.message` 行为），使 LRT 进度会话登记不回退。
  3. **不改成外部服务、不写死域名**：端点必须由 `getRuntimeAgentRoot()` 派生（对齐 `runtime-config.ts:143-145`）。
- **失败回退**：
  - 若 POC1 证明后端**不依赖**前端注册 → 桥接退化为仅 LRT 登记，可删去 `registerTool` 投递（须有 POC 结论为依据，不得凭感觉）。
  - 若后端**依赖**但在 Runtime 栈无法稳定捕获会话创建时机 → 触发 §3.6 降级（回退方案保留 `ChatRemoter.vue` 的 `@message` 链路，该链路已验证）。

### 3.3 路由聊天页改造（index.vue）

| 保留 | 改造 | 不做什么 |
|---|---|---|
| `fetchAgents` / `agentList` / `agentOptions`（L73-83,30-35）、`fetchChannels` / `channelCatalog`（L85-94）、`selectedChannelId`、`handleSessionCreated` / `addLrtSession`（L102-108）、`getRuntimeWsUrl` / `getRuntimeAgentRoot`（L27-28） | 模板 L121-201：删除 `chat-info` 介绍区与「打开聊天」按钮，`showChat` 门控取消，直接渲染 `TrChat`；新增适配层调用与 `ui` 配置（含 GenUI `bubbleProvider`）；`selectedChannelId` 作为模型通道输入 | 不重写通道目录接口、不写死模型清单、不改 `src/App.vue`、不把请求改指向外部 OpenAI |

- 页面只负责「拉数据 + 传配置 + 承载 TrChat + 展示会话状态」，适配逻辑独立成模块（spec §4.4.1）。
- `TrChat` 的 `defineExpose.send`（`Chat.vue:88`）作为 GenUI action 与快捷操作的统一发送出口（配合 §3.4.3）。

### 3.4 【GenUI 不回退】换栈后开关与渲染保持策略

> 事实源：`TinyRobotChat.vue:30,342-351,559-851`（6 条 `contentRendererMatches`、`GenUISwitch`、`handleGenuiAction`、`linkifyTextNodes` bugfix、渲染层围栏解析）、`genui-chat-integration/design.md:185-186,276`、`final-decision.md:197-224,959`。红线：不覆盖 `TinyRobotChat.vue`、不换 `GenuiChat`、不碰 `App.vue`。

#### 3.4.1 开关不丢（单一状态源，双入口共享）

- 四档开关 `off/mini/standard/plus` 的持久化与迁移继续由 `src/lib/webmcp-sdk/packages/next-remoter/src/config/genui-mode.ts` 提供（`loadGenuiLevel` / `normalizeGenuiLevel` / `saveGenuiLevel`，`TinyRobotChat.vue:162-167,342-351`），localStorage key 沿用 `next-remoter-genui-enabled`（`genui-chat-integration/design.md:185`）。
- 入口 A 换栈后从同一 `genui-mode.ts` 读写档位，**入口 B（`App.vue`）不修改**，仍绑定同一持久化 key → 双入口开关态一致（REQ-CHATV1-05）。
- 档位只控制是否向模型注入 GenUI prompt，不改 `baseURL`、不隐藏历史卡片（`final-decision.md:197-206`、`TinyRobotChat.vue:558-562`）；此行为在新栈必须保持，防止开关一切换就把请求打到未配置的托管服务。

#### 3.4.2 prompt 注入不丢

- 原链路：`customAgentProvider.genuiLevel = genuiLevel`（`TinyRobotChat.vue:491`），由 provider 在请求组装时按档位拼接 GenUI 输出规范。
- 新栈：档位状态由适配层读取，与 §3.2.4 的 `systemPrompt` 工具清单**合并**后经确定的挂载点注入；`off` 档不注入，历史卡片仍渲染。具体挂载点与合并顺序属 POC3 / Q2 结论，不预设。

#### 3.4.3 渲染与 action 不丢（优先迁移路径）

1. 把 `TinyRobotChat.vue:749-851` 的 6 条渲染器（schemaJson 混排 / schema-card / html-artifact / image_url / review_required / 含链接 text）连同 `toContentComponent` 的 try/catch 降级（L587-605）、`linkifyTextNodes` bugfix（L613-641）、`renderGenuiMixed` 围栏解析（L717-747）**抽取为共享模块** `config/genuiBubbleRenderers.ts`；`TinyRobotChat.vue` 改为引用该模块（仅改引用，不整体覆盖，保留其本地修复）。
2. 通过 `TrChat` 的 `ui.bubble.bubbleProvider = { contentRendererMatches: <共享渲染器>, ... }`（`options.ts:124-128`）挂载；`store` 字段由 vendored 内部持有（`Omit<...,'store'>`），原 `bubbleStore.toolCallResults` 注入方式（`TinyRobotChat.vue:386-388,472-475`）需在 POC3 确认替代路径。
3. action 回传：原 `handleGenuiAction`（`TinyRobotChat.vue:653-661`）改为拼文本 + 卡片状态后调用 `TrChat` 暴露的 `send()`（`Chat.vue:88`），或经 `bubble-event` emit（`Chat.vue:73,153-155`）由页面转调；均走同一会话历史，可追溯可重放。
4. 双入口一致性回归由用户在本地完成（REQ-CHATV1-07）：分别在两入口切档发消息，比对开关态、卡片渲染与 action 回传。

#### 3.4.4 若无法迁移：明确二选一策略（必须写死，不留模糊）

- **策略 A（优先）：保留 `TinyRobotChat.vue` 作为 bubble renderer**。当 `ui.bubble.bubbleProvider` 无法承载 `contentRendererMatches`（POC3 失败）但 TrChat 的插槽（`Chat.vue:244-322` 的 `layout-main` / `bubble-content-footer` / `bubble-after` 等）可挂载时，入口 A 仍由 TrChat 提供输入与会话骨架，GenUI 气泡渲染委托给 `TinyRobotChat.vue` 的渲染子树（或共存的渲染容器）；`TinyRobotChat.vue` **原文件不覆盖**，只复用其渲染器。此策略保证 GenUI 零回退，代价是入口 A 存在双渲染层，需回归验证样式与事件不冲突。
- **策略 B（最后手段）：暂缓替换并回退**。当策略 A 也不可行（POC3 失败且插槽无法承载），**本期暂缓换栈**：`index.vue` 保持 `ChatRemoter.vue → TinyRobotChat.vue` 现状，不引入 TrChat；仅交付 alias 配置与适配层的预备设计，GenUI 零风险。此策略视为「主方案不通过」，按 §3.6 记录阻塞原因，**不得**通过替换 `GenuiChat`、覆盖 `TinyRobotChat.vue` 或引入 React 绕过。

### 3.5 【4 项 POC 前置】验证方法 / 通过判据 / 失败回退

> 一律写为「验收前置」。**本文不写「已验证通过」**；每项结论须由用户在本地按方法执行后回传。

#### 3.5.1 POC1：`session_created` / `registerTool` 后端必需性

- **验证方法**：
  1. 只读：通读 `ChatRemoter.vue:237-298` 与 `index.vue:102-108`，确认前端现有注册链路的完整契约；只读搜索后端对 `method:'registerTool'` 的处理入口（不改后端）。
  2. 最小 POC：在测试环境用最小脚本向 `<agentRoot>/api/v1/uctoo/mcp/stream` POST 一次 `registerTool`，对比「注册 / 不注册」两种情况下工具调用是否可用；并在 Runtime 栈模拟一次会话创建，观察是否可稳定捕获触发点。
- **通过判据**：明确得出「必需」或「不依赖」结论；若「必需」，适配层能在新栈中发出端点 / method / body 与 `ChatRemoter.vue:262-287` 一致的 POST，且 `addLrtSession` 登记未丢失。
- **失败回退**：后端必需但在 Runtime 栈无法稳定桥接 → §3.6 降级；后端不依赖 → 适配层退化为仅 LRT 登记（须有 POC 结论，不得默认）。

#### 3.5.2 POC2：`ChatMcpServers` 与 webmcp SSE 同构性

- **验证方法**：
  1. 只读：`createDefaultMcpAdapter.ts:115-131,133-155,271-291`（`StreamableHTTPClientTransport`、`listTools`、`callTool`、工具名前缀）、`mcp/types.ts:1-13`；对照 `ChatRemoter.vue:196-208` 的 `type:'sse'` 配置。
  2. 最小 POC：用最小映射（`url`→`baseUrl`、`installed:true`）构造 `ChatMcpServers`，调用 `createDefaultMcpAdapter` 的 `discover / listTools / callTool`（只读工具，不改后端），观察握手、工具清单与调用结果。
- **通过判据**：`StreamableHTTPClientTransport` 能连上 `<agentRoot>/api/v1/uctoo/webmcp/mcp`，`listTools` 返回工具且 `callTool` 可成功调用；工具名前缀不破坏后端路由。
- **失败回退**：改用 `UseChatRuntimeMcpAdapter` 自定义 `listTools/callTool` 贴合 webmcp SSE；仍失败 → §3.6 降级。

#### 3.5.3 POC3：`contentRendererMatches` → `ui.bubble.bubbleProvider` 迁移

- **验证方法**：
  1. 只读：`options.ts:124-128`（`bubbleProvider: Omit<BubbleProviderProps,'store'>`）、`TinyRobotChat.vue:30,559-851`（6 条渲染器与优先级、`linkifyTextNodes` bugfix、围栏解析）、`Chat.vue:73,88,244-322`（`bubble-event` / `send` / 插槽）；只读确认 `@opentiny/tiny-robot` 的 `BubbleProviderProps` 是否暴露 `contentRendererMatches`。
  2. 最小 POC：把共享渲染器经 `ui.bubble.bubbleProvider` 传给 `TrChat`，渲染一条含 ` ```schemaJson ` 围栏的 mock 消息，观察卡片是否命中、`GenuiCard` 是否常驻、四档开关是否只控 prompt、action 能否走 `send()` 回传。
- **通过判据**：6 类渲染（schemaJson 混排 / schema-card / html-artifact / image_url / review_required / 含链接 text）在 TrChat 下全部命中；关档后历史卡片仍以 UI 呈现；两入口开关态一致；`store.toolCallResults` 的替代路径明确。
- **失败回退**：执行 §3.4.4 策略 A（保留 `TinyRobotChat.vue` 作为 bubble renderer）或策略 B（暂缓替换并回退）；禁止换 `GenuiChat`、禁止覆盖 `TinyRobotChat.vue`。

#### 3.5.4 POC4：`@vueuse/core` 13.9 vs 10.11 冲突

- **验证方法**：
  1. 只读：核对 `packages/chat/package.json` 的 `@vueuse/core@^13.9.0` 声明、web-admin `package.json` 的 `^10.11.1`、根 `pnpm-lock.yaml` 实际解析版本与依赖路径。
  2. 最小 POC（由用户在仓库根执行，AI 不代跑）：本地 `vite build` + 打开聊天页，观察是否有构建失败、重复实例告警或 composable 运行时错误。
- **通过判据**：构建通过；运行时无 `@vueuse/core` 相关报错或重复实例告警；聊天页可交互。
- **失败回退**：不改 lock、不跑 `pnpm install`、不新增依赖；优先通过 alias/配置把 vendored chat 的 `@vueuse/core` 解析收敛到 web-admin 已有版本并验证 API 兼容；若仍冲突 → §3.6 降级（`TrChatUI` 路径不依赖相关 composable）。

### 3.6 【降级策略】主方案失败时切 TrChatUI + 自有发送逻辑

- **主方案**：`TrChat + useChatRuntime`（v1.0 文章方式一）。
- **回退方案**：`TrChatUI + 自有发送逻辑`（方式二），**不写进本期交付范围**，仅作降级路径（REQ-CHATV1-08）。
- **触发条件（任一成立即触发）**：
  1. POC1：会话注册后端必需但 Runtime 栈无法稳定桥接。
  2. POC2：MCP 不同构且自定义 `UseChatRuntimeMcpAdapter` 仍无法完成工具发现/调用。
  3. POC3：GenUI 挂载迁移失败且 §3.4.4 策略 A / B 均不可接受。
  4. POC4：`@vueuse/core` 冲突无法在不新增依赖前提下化解。
  5. §3.2.3 / §3.2.4：apiUrl 端点或 systemPrompt 工具清单在 Runtime 栈无法等价落地。
  6. 用户本地构建 / 浏览器实测主方案失败（spec §5.7.3）。
- **影响面**：
  - 页面仍直接承载完整聊天页，但由 `TrChatUI` 提供 UI 骨架，发送逻辑由自有代码承接；`ChatRemoter.vue` 已验证的 webmcp 对接层（baseURL / `"<code>:<modelId>"` / `systemPrompt` / `mcpServers` / `registerTool` / `session_created`）**原样保留**，后端契约零变更。
  - GenUI 仍挂 `TinyRobotChat.vue`（不回退、不换 GenuiChat）；`index.vue` 的 Agent / 通道目录 / LRT 登记保留。
  - Vite chat alias 保留（`TrChatUI` 同样经该 alias 解析）；扩展点（工具确认 / tabs）仍保留接入位。
- **回退亦不可行**：主方案与回退方案关键 POC 均失败 → 停在交付边界外，输出阻塞说明与决策建议；不引入 React、不改后端、不换外部服务绕过（spec §5.8.3 场景 2）。
- **降级可见性**：任一 POC 未通过或适配失败，必须有可见错误态 / 回退结论，白屏率为 0。

### 3.7 【文件级变更清单】

> 只列预计文件路径与改动性质，**不写实现代码**。vendored 源码原则上不改（仅通过 props / slots / ui 配置扩展）；如 POC 证明必须改，单独列出并走闸口。

**新增**：

| 文件 | 性质 |
|---|---|
| `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts` | 新建：webmcp → Runtime 主适配（modelProviders / mcp / 会话回调 / GenUI ui 配置聚合） |
| `.../src/composable/webmcpSessionBridge.ts` | 新建：会话创建等价触发 + `registerTool` 投递 + `addLrtSession` 桥接（可并入主适配） |
| `.../src/composable/webmcpProviderRequest.ts` | 新建：apiUrl / systemPrompt 工具清单的请求注入（形态由 Q2 / POC 定；若走纯 `modelProviders` 路径可缩减） |
| `.../src/config/genuiBubbleRenderers.ts` | 新建：从 `TinyRobotChat.vue` 抽取的 6 条渲染器与降级工具，供两入口共享 |
| `apps/web-admin/src/views/chat/chat-theme.css`（或等价样式入口） | 新建：vendored `@opentiny/tiny-robot` / `-chat` 样式引入与必要深度选择器 |

**修改**：

| 文件 | 性质 |
|---|---|
| `apps/web-admin/config/vite.config.base.ts` | 修改：新增 `/^@opentiny\/tiny-robot-chat$/` 精确 alias，置于裸 `-robot` 规则之前；`dedupe: ['vue']` 与其它配置不动 |
| `apps/web-admin/src/views/chat/index.vue` | 修改：介绍页/按钮 → 直接承载 `TrChat`；保留 Agent/通道目录/LRT 登记；新增适配层调用与 GenUI `ui` 配置；样式迁移 |
| `.../src/components/TinyRobotChat.vue` | **最小修改**：仅把 `contentRendererMatches` 实现改为引用共享模块（保留 `linkifyTextNodes` 等本地修复与全部行为）；**禁止整体覆盖**（POC3 / §3.4.4 策略 A 下执行） |
| （条件）`.../src/lib/tiny-robot/packages/chat/src/*` | 原则上不修改；仅当 POC 证明必须（如 `store` 透传）才列出，需闸口单独批准 |

**明确不改动**：`src/App.vue`（入口 B）、`agentskills-runtime` 后端、`package.json` / `pnpm-lock.yaml`（不新增依赖、不跑 install）、`genui-mode.ts` 的持久化 key 语义、既有三条 `tiny-robot*` alias 与 `-kit` shim、`optimizeDeps.entries`。

---

## 4. 数据设计

### 4.1 数据模型（逻辑约束，复用既有载体）

| 对象 | 来源/载体 | 关键约束 |
|---|---|---|
| webmcp 请求契约 | 适配层从 `getRuntimeMcpUrl()` 与 `ChatRemoter.vue` 映射 | `baseURL === getRuntimeMcpUrl()`；`model === "<code>:<modelId>"`；`mcpServers.url = <agentRoot>/api/v1/uctoo/webmcp/mcp`（`type:'sse'`）；`systemPrompt` 含 `getRegisteredToolsForBackend()` 工具清单；SSE 响应（同构性属 POC2） |
| 会话登记对象 | `session_created` + `handleSessionCreated` / `addLrtSession` + `registerToolsToBackend` | 端点 `<agentRoot>/api/v1/uctoo/mcp/stream`，`method:'registerTool'`，会话创建后投递；失败策略待 POC1 固化 |
| Agent / 通道目录 | `index.vue` 的 `channelCatalog` / `selectedChannelId` | 来自 `fetchChannelCatalogWithRetry`，不写死、不改后端；不选时取 `is_default` 项；`models[].id` 与请求 `model` 一致 |
| GenUI 开关与渲染 | `genui-mode.ts` + `contentRendererMatches` + `GenuiCard.vue` | 四档持久化两入口共享；`find(message,content)` + `renderer` + `priority = CONTENT - 1`；`ui.bubble.bubbleProvider = Omit<BubbleProviderProps,'store'>`；关档历史卡片仍渲染 |
| Vite 构建配置 | `vite.config.base.ts` | `-chat` alias 精确匹配；`dedupe: ['vue']`；`optimizeDeps.entries = index.html`；既有 alias / shim 不破坏 |
| 扩展点预留 | `toolPlugin.shouldPauseToolCall` + `bubble-event` + `ui.extensions` 类配置 | 本期不实现，接入位保留；`ui.extensions.tabs` 若 vendored `ChatUIOptions` 无该字段，则以 `Chat.vue` 的 `layout-right-aside*` 插槽作为等价接入位（见闸口问题 Q4） |

### 4.2 数据关系

```
channelCatalog ──map──> modelProviders.models[].id (= "<code>:<modelId>")
selectedChannelId ──决定──> 默认选中 model ──> 请求体 model
getRuntimeMcpUrl() ──> apiUrl ──> fetch(apiUrl) ──> SSE 分片 ──> bubble.messages
getRegisteredToolsForBackend() ──> systemPrompt 工具清单 ──> 请求体
session_created ──> registerTool(/mcp/stream) + addLrtSession
genuiLevel ──> prompt 注入（只控 prompt）+ contentRendererMatches（渲染常驻）
```

### 4.3 数据表

沿用现有 web-admin，**无新增数据表 / 字段**；GenUI 档位与通道选择仍为 localStorage 持久化。

---

## 5. API 设计

### 5.1 后端端点清单（沿用现有，不改后端）

| 方法 | 路径 | 描述 | 来源 |
|---|---|---|---|
| POST | `getRuntimeMcpUrl()` = `<agentRoot>/api/v1/uctoo/webmcp/mcp` | webmcp 聊天（OpenAI 兼容请求 + SSE 响应）；实际 URL 是否追加 `/chat/completions` 属 Q2 / POC | `runtime-config.ts:133-135`、`ChatRemoter.vue:157-163` |
| POST | `<agentRoot>/api/v1/uctoo/mcp/stream` | 会话创建后 `method:'registerTool'` 工具注册（JSON-RPC 2.0） | `ChatRemoter.vue:262-287` |
| GET | 既有通道目录接口（`fetchChannelCatalogWithRetry`） | Agent / 模型通道目录 | `index.vue:85-94` |

### 5.2 关键契约锚点

- **聊天请求**：`model` 严格 `<code>:<modelId>`；`stream:true`；请求体其余字段由 `MessageRequestBody` 提供（`responseProvider.ts:45-50`）。
- **工具注册**：body 含 `jsonrpc:'2.0'`、`id`、`method:'registerTool'`、`params.tool{name,title,description,inputSchema,route}`、`sessionId`（`ChatRemoter.vue:265-279`）。
- **工具清单**：`getRegisteredToolsForBackend()` 输出注入 `systemPrompt`（`ChatRemoter.vue:172-194`）。
- **MCP 工具发现**：`listTools` / `callTool`（vendored 适配器）与 webmcp SSE 是否同构属 POC2，不在设计阶段下结论。

---

## 6. 接口设计

### 6.1 内部接口

| 接口 | 形态 | 用途 |
|---|---|---|
| `useWebmcpChatRuntime(options)` | 返回 `ChatRuntime`（供 `TrChat :runtime`） | 聚合 modelProviders / mcp / session 回调 / GenUI ui 配置 |
| `webmcpSessionBridge` | 暴露会话创建回调 | 触发 `registerTool` 与 `addLrtSession` |
| `webmcpProviderRequest` | 自定义 `responseProvider` / `beforeSend` / 插件（形态由 Q2 定） | 落地 apiUrl 与 systemPrompt 工具清单 |
| `genuiBubbleRenderers` | `contentRendererMatches` 数组 + `toContentComponent` 等 | 两入口共享渲染器 |
| `TrChat` props / emits | `runtime` / `ui` / `historyData` / `floatingState`；`bubble-event` / `runtime-action-error`；`defineExpose.send` | 页面与 Runtime 的边界（`Chat.vue:41-93`） |

### 6.2 外部接口

同 §5.1；`baseURL` 唯一来源 `getRuntimeMcpUrl()`，工具清单唯一来源 `getRegisteredToolsForBackend()`，端点均由 `getRuntimeAgentRoot()` 派生。

### 6.3 扩展点接口（本期预留，不实现）

- 工具确认：`toolPlugin.shouldPauseToolCall` + `Chat.vue` 的 `bubble-event` resume/reject。
- 业务页签：`ui.extensions.tabs` 类配置；若 vendored `ChatUIOptions` 无该字段，以 `Chat.vue:268-276` 的 `layout-right-aside` / `layout-right-aside-panel` 插槽为等价接入位（闸口问题 Q4）。
- GenUI 挂载：`ui.bubble.bubbleProvider`（接入位已确认存在于 `options.ts:124-128`，能否承载属 POC3）。

---

## 7. 安全设计

- **baseURL 唯一来源**：只能是 `getRuntimeMcpUrl()`，禁止写死域名、禁止改指向外部 OpenAI 服务（spec §4.3.1 / REQ-CHATV1-02）。
- **model 格式约束**：请求 `model` 严格 `<channel>:<modelId>`，取值来自 `channelCatalog` / `selectedChannelId`，禁止拼接任意来源字符串（spec §4.3.2）。
- **工具清单来源约束**：`systemPrompt` 工具清单只能来自 `getRegisteredToolsForBackend()`，禁止注入未授权工具描述（spec §4.3.3）。
- **MCP 端点约束**：`mcpServers.url` 必须指向 `<agentRoot>/api/v1/uctoo/webmcp/mcp`（`type:'sse'`），`registerTool` 必须投递到 `<agentRoot>/api/v1/uctoo/mcp/stream`（spec §4.3.4）。
- **渲染安全**：`linkifyTextNodes` 用 VNode 构造可点击链接（不 `v-html`），自定义渲染器保留 try/catch 降级（`TinyRobotChat.vue:587-641`），避免渲染期异常导致空气泡 / 白屏。
- 其它认证 / 权限 / 数据安全：沿用现有 web-admin 口径，无新增。

---

## 8. 性能设计

沿用现有 web-admin 口径，无新增。spec §4.1 的首屏 ≤3s、首片 SSE ≤2s、通道切换 ≤1s 等指标为验收红线，由用户在本地实测回传（REQ-CHATV1-07）；本设计不新增与既有口径不同的性能机制。

---

## 9. 部署设计

沿用现有 web-admin 口径，无新增。alias 精确化与样式引入均属既有 Vite 构建配置范畴；不新增 npm 依赖、不跑 `pnpm install`、不改 `optimizeDeps.entries`、不改 `App.vue`。构建与浏览器验证由用户在本地执行（REQ-CHATV1-07）。

---

## 10. 附录

### 10.1 参考文档

| 文档 / 文件 | 用途 |
|---|---|
| `research.md`（同目录） | 现状盘点、能力缺口、复用决策 |
| `spec.md`（同目录） | REQ-CHATV1-01 … 08 权威编号与标题、DFX 约束 |
| `skills/sdd/templates/design_template.md` | 本文 10 节结构 |
| `apps/web-admin/config/vite.config.base.ts` | alias / dedupe / optimizeDeps 现状（`L30-145`） |
| `apps/web-admin/src/views/chat/index.vue` | 待替换页面（Agent / 通道目录 / LRT 登记） |
| `.../next-remoter/src/components/ChatRemoter.vue` | webmcp 契约事实源（`L102-128,157-208,237-298`） |
| `.../next-remoter/src/components/TinyRobotChat.vue` | GenUI 挂载现状（`L30,342-351,559-851`） |
| `apps/web-admin/src/utils/runtime-config.ts` | 后端地址唯一真相源（`L133-145`） |
| vendored `packages/chat/src/{index.ts,Chat.vue,ChatUI.vue}` | TrChat / ChatUI 能力 |
| vendored `.../runtime/{useChatRuntime.ts,provider/*,mcp/*}` | Runtime / provider / MCP 契约 |
| vendored `.../composables/useChatRuntimeAdapter.ts`、`types/ui/{data,options}.ts` | Runtime → UI 映射与 `ui.bubble.bubbleProvider` |
| `apps/agentskills-runtime/specs/genui-chat-integration/{design.md,final-decision.md}` | 双入口边界、GenUI 开关口径、`@vue/shared` 旧记录过时 |
| `apps/web-admin/docs/tiny-robot-v1.0-release.md` | 三种接入方式能力参照 |

### 10.2 REQ 追溯表（编号与标题原样引用 spec）

| 编号 | 标题（spec 原文） | 本文落点 |
|---|---|---|
| REQ-CHATV1-01 | 路由聊天页替换为完整 TrChat 页，仅入口 A、不碰 App.vue | §2.1 / §2.3 / §3.3 |
| REQ-CHATV1-02 | webmcp 后端契约原样保持，禁止外部 OpenAI / 写死域名 | §3.2（全）/ §5 / §7 |
| REQ-CHATV1-03 | 会话创建事件与工具注册到 mcp/stream 的等价落地 | §3.2.6 / §3.5.1 |
| REQ-CHATV1-04 | Agent 选择与通道目录（`"code:modelId"`）保留 | §3.2.2 / §3.3 / §4.1 |
| REQ-CHATV1-05 | GenUI 开关与渲染能力不回退，双入口一致 | §3.4 / §3.5.3 |
| REQ-CHATV1-06 | Vite alias 补齐 + 依赖红线（不新增 npm 依赖） | §3.1 / §3.7 / §6.3 |
| REQ-CHATV1-07 | 可构建、可人工验证（仓库根 / 不跑 cjpm / 用户本地验证） | §8 / §9 / §3.5（POC 执行边界） |
| REQ-CHATV1-08 | 降级策略与回退方案；待核实项 POC 前置；扩展点保留 | §3.5 / §3.6 / §6.3 |

### 10.3 需要闸口确认的问题

| 编号 | 问题 | 影响 |
|---|---|---|
| Q1 | `session_created` / `registerTool` 是否后端必需（POC1）？若必需，是否接受在 Runtime 栈新建最小桥接？ | 决定适配层是否保留注册链路；影响是否触发 §3.6 降级 |
| Q2 | 后端是否接受 `normalizeChatCompletionsUrl()` 追加 `/chat/completions` 后的端点？若不接受，是否同意走「自定义 responseProvider 直连 `getRuntimeMcpUrl()`」路径 B？ | 决定 modelProviders 路径能否成立，以及 systemPrompt 注入方式 |
| Q3 | GenUI 迁移若失败，选择 §3.4.4 策略 A（保留 `TinyRobotChat.vue` 作为 bubble renderer）还是策略 B（暂缓替换并回退）？ | 决定入口 A 是否本期完成换栈；红线是不换 `GenuiChat`、不覆盖 `TinyRobotChat.vue` |
| Q4 | 工具确认卡片与 `ui.extensions.tabs` 业务页签：本期确认不实现，接入位是以 `ChatUIOptions` 的 `ui.extensions`（若存在）还是 `layout-right-aside*` 插槽为准？ | 决定扩展点预留形态，影响后续接入成本 |
| Q5 | 入口 A 是否保留 `uctoo_llm_channel_last` 的 localStorage 记忆，还是仅用 `selectedChannelId` 单一状态？ | 影响 UI 细节，不影响 wire 契约 |
| Q6 | 上述 POC 由用户在本地执行后回传结论；是否确认「任一 POC 未通过即停在闸口、不进入编码」？ | 决定 gate-design → 编码的准入 |

### 10.4 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-11-16 | `sdd-design-writer` | 初稿：按模板 10 节落盘；含存量对比表、alias 精确方案、webmcp→Runtime 适配层、4 项 POC 前置、GenUI 不回退策略、降级策略、文件级变更清单；状态待 gate-design 闸口确认 |

---

> 自检：10 节结构齐全（1 概述 / 2 架构 / 3 详细设计 / 4 数据 / 5 API / 6 接口 / 7 安全 / 8 性能 / 9 部署 / 10 附录）；【存量对比表】覆盖页面骨架 / 请求驱动 / 模型通道 / MCP / 会话注册 / GenUI 挂载 / 样式 / Agent 选择 8 项并逐项给出结论；alias 给出 `/^@opentiny\/tiny-robot-chat$/` 精确写法与放置顺序并说明字符串 find 前缀命中风险、`dedupe: ['vue']` 与 `@vue/shared` 红线；适配层逐条给出数据流、契约映射与「POC 不通过时的回退方案」；4 项 POC 均含验证方法 / 通过判据 / 失败回退，无「已验证通过」表述；GenUI 不回退给出策略 A/B 明确二选一；文件级变更清单只列路径与性质；降级策略含触发条件与影响面；REQ-CHATV1-01 … 08 编号与标题原样引用未改动。全文无占位符残留。
