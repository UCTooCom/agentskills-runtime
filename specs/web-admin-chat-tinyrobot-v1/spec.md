# web-admin 聊天页替换为 OpenTiny TinyRobot v1.0 — 需求规格说明书（spec.md）

| 项 | 值 |
|---|---|
| 文档 | `spec.md` |
| 关联 research | `research.md`（同目录；研究结论由只读调研交付，本步直接采信，不重新调研、不臆测） |
| 生成日期 | 2026-11-16 |
| 版本 | 1.0 |
| 状态 | 待 gate-spec 闸口确认（含 4 项「待核实」验收前置） |
| SDD 阶段 | spec |
| feature_name | `web-admin-chat-tinyrobot-v1` |
| 撰写角色 | `sdd-spec-writer` |
| 遵循模板 | `skills/sdd/templates/spec_template.md`（六节结构）+ `skills/sdd/templates/ears-format.md`（EARS 验收语法） |
| 需求编号空间 | `REQ-CHATV1-01` … `REQ-CHATV1-08`（固定编号与标题，design.md / tasks.md 逐条引用，不得改动） |
| 本步边界 | 只写 WHAT，不写 HOW；不产出实现代码、不修改其它任何文件 |

**需求缘起（用户原话，摘自 research.md 开头，原文保留、不得改写失真）**

> 「请用opentiny最新版本的聊天页面，替换web项目中的原有聊天页面 `apps/web-admin/src/views/chat/index.vue`」
>
> 「使用 `apps/agentskills-runtime/skills/sdd` 目录中的规范驱动开发技能进行开发，先在 `apps/agentskills-runtime/specs` 目录创建工程目录和文档」
>
> 「遵循项目已有开发规范，对接 agentskills-runtime 后端 webmcp 聊天接口，可以参考 `apps/agentskills-runtime/specs/genui-chat-integration` 目录中的全局右下角悬浮窗的 tiny-remoter 集成工程文档」

**已定 / 待定口径（写入本规格时必须明确区分，不得混淆）**

【已定】

1. 只替换入口 A `apps/web-admin/src/views/chat/index.vue`；不碰 `src/App.vue` 全局右下角悬浮窗；不改 `agentskills-runtime` 后端；不引入 React；不新增 npm 依赖、不跑 `pnpm install`；复用 vendored `src/lib/tiny-robot/packages/chat` + 补 Vite alias。
2. 采用 `TrChat + useChatRuntime` 作为主方案（v1.0 文章方式一，完整聊天页）；`TrChatUI + 自有发送逻辑` 作为设计阶段回退方案，不写进本期交付范围，但写进风险 / 降级策略（见 REQ-CHATV1-08）。
3. webmcp 后端契约必须保持：`baseURL=getRuntimeMcpUrl()`、请求 `model="<channel>:<modelId>"`、`mcpServers.url=${agentRoot}/api/v1/uctoo/webmcp/mcp`、`systemPrompt` 工具清单、会话创建后 `registerTool` 到 `/api/v1/uctoo/mcp/stream`；禁止改成外部 OpenAI 服务或写死域名。
4. GenUI 开关与渲染能力不得回退；工具确认卡片与 `ui.extensions.tabs` 业务页签本期不实现，但设计必须保留扩展点，不得堵死后续接入。

【待核实——一律写为「验收前置」而非「已支持」结论；必须先只读核实 / POC 通过才允许进入编码】

1. `session_created` / `registerTool` 是否后端必需。
2. `ChatMcpServers` 与 webmcp SSE 工具协议是否同构。
3. GenUI 的 `contentRendererMatches` 能否从 `TinyRobotChat.vue` 迁移到 vendored `TrChat` 的 `ui.bubble.bubbleProvider`。
4. `@vueuse/core` 版本差异（vendored `^13.9.0` vs web-admin `^10.11.1`）是否有运行时冲突。

【红线（不可协商）】

- 所有 Node 命令在仓库根执行。
- Vite `dedupe` 只能是 `['vue']`，`@vue/shared` 不得回退加入（2026-11-16 已修，勿回退）。
- AI 不跑 `cjpm`。
- 构建与浏览器验证由用户在本地执行。

**需求（REQ）一览表（权威编号，design.md / tasks.md 逐条引用）**

| 编号 | 一句话摘要 | 口径 | 覆盖章节 |
|---|---|---|---|
| REQ-CHATV1-01 | 路由聊天页替换为完整 TrChat 页，仅入口 A、不碰 App.vue | 已定 | 5.1 |
| REQ-CHATV1-02 | webmcp 后端契约原样保持，禁止外部 OpenAI / 写死域名 | 已定 | 5.2 |
| REQ-CHATV1-03 | 会话创建事件与工具注册到 mcp/stream 的等价落地 | 部分待核实（验收前置） | 5.3 |
| REQ-CHATV1-04 | Agent 选择与通道目录（`"code:modelId"`）保留 | 已定（语义映射待 POC） | 5.4 |
| REQ-CHATV1-05 | GenUI 开关与渲染能力不回退，双入口一致 | 已定（挂载待 POC） | 5.5 |
| REQ-CHATV1-06 | Vite alias 补齐 + 依赖红线（不新增 npm 依赖） | 已定 | 5.6 |
| REQ-CHATV1-07 | 可构建、可人工验证（仓库根 / 不跑 cjpm / 用户本地验证） | 已定 | 5.7 |
| REQ-CHATV1-08 | 降级策略与回退方案；待核实项 POC 前置；扩展点保留 | 待核实 + 扩展点已定 | 5.8 |

---

# **1. 组件定位**

## **1.1 核心职责**

本组件负责将 web-admin 入口 A 的路由聊天页替换为 OpenTiny TinyRobot v1.0 完整聊天页，在保持 webmcp 后端契约与 GenUI 能力不回退的前提下实现页面形态升级。

## **1.2 核心输入**

本组件接收的外部输入（均来自 web-admin 既有骨架，路径相对 `apps/web-admin/`）：

1. **用户访问聊天路由的导航指令**：来自路由对 `src/views/chat/index.vue` 的挂载，触发完整聊天页渲染。
2. **用户聊天与选择操作指令**：输入消息、Agent 选择、模型 / 通道切换，分别经 `index.vue` 既有 `selectedChannelId` 与新增 Runtime 通道配置进入会话。
3. **通道目录数据**：来自 `index.vue` 既有 `channelCatalog`（`fetchChannelCatalogWithRetry`），提供可选 Agent / 模型清单，通道 id 形如 `"code:modelId"`。
4. **webmcp 后端响应流**：来自 `getRuntimeMcpUrl()` 指向的 OpenAI 兼容端点，以 SSE 形式返回对话分片。
5. **MCP 工具数据**：来自 `${agentRoot}/api/v1/uctoo/webmcp/mcp`（`type: sse`）的工具发现，以及 `getRegisteredToolsForBackend()` 提供的工具清单注入 `systemPrompt`。
6. **会话创建事件**：来自既有 `session_created` 事件（`ChatRemoter.vue:237-298` 的 emit），驱动 LRT 进度会话登记与 `registerTool` 投递。
7. **GenUI 既有开关与渲染契约**：来自 `genui-chat-integration` 工程的 `next-remoter-genui-enabled` 持久化开关、`TinyRobotChat.vue` 的 `contentRendererMatches`（0.5.1 契约）与 `GenuiCard.vue` 渲染常驻能力。
8. **构建配置输入**：`config/vite.config.base.ts` 既有三条 `tiny-robot*` alias、`dedupe: ['vue']`、`optimizeDeps.entries`（`index.html`）。

## **1.3 核心输出**

1. **完整聊天页 UI**：向终端用户直接呈现含会话列表 / 消息区 / 输入区的 TrChat 完整页面（不再经介绍页 + 浮窗按钮）。
2. **webmcp 聊天请求**：向 `getRuntimeMcpUrl()` 发出的 `fetch + SSE` 请求，`model="<channel>:<modelId>"`，保持后端可识别的 wire 契约。
3. **工具注册请求**：向 `${agentRoot}/api/v1/uctoo/mcp/stream` 发出的 `method: 'registerTool'` POST（会话创建后）。
4. **LRT 进度会话登记**：经既有 `handleSessionCreated` / `addLrtSession` 向进度会话体系登记会话。
5. **GenUI 呈现不回退产物**：入口 A 切换后仍按既有开关与渲染契约呈现生成式 UI，且与入口 B 开关态一致。
6. **可验证产物**：用户本地构建 / 浏览器实测的输入条件与回传结论（AI 不执行构建与浏览器验证）。

## **1.4 职责边界**

本组件明确不负责以下事项（防止职责蔓延）：

1. **不改 `agentskills-runtime` 后端**：本工程为 web-admin 前端集成，后端代码与接口契约均不修改，仅以等价形态对接。
2. **不碰 `src/App.vue` 全局右下角悬浮窗**：入口 B 完全保持不动，仅替换入口 A。
3. **不把聊天组件替换为 `GenuiChat`**：承接 `genui-chat-integration/spec.md` 与 `multimodal-native-chat/spec.md` L44 红线，仅对齐 wire 契约，不重构 tiny-remoter。
4. **不新增 npm 依赖、不跑 `pnpm install`**：复用 vendored `src/lib/tiny-robot/packages/chat` + 补 Vite alias；不引入 `@opentiny/tiny-robot-chat` 的 npm 安装。
5. **不引入 React**：不引入任何 React 运行时或 React 宿主层。
6. **不把请求改指向外部 OpenAI 服务、不写死域名**：`baseURL` 只能来自 `getRuntimeMcpUrl()`。
7. **不降低 tiny-robot-kit@0.5.1、不把 `@vue/shared` 加入 Vite `dedupe`**：`dedupe` 只能是 `['vue']`。
8. **本期不实现工具确认卡片与 `ui.extensions.tabs` 业务页签**：只保留扩展点，不堵死后续接入（见 REQ-CHATV1-08）。
9. **AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行**：本步只产出规格，不执行构建与实测。
10. **不写实现方案**：技术选型细化、适配层代码结构、alias 正则写法属 design 步，本步只定义 WHAT 与可验收红线。

---

# **2. 领域术语**

**入口 A（路由聊天页）**
: web-admin 中由 `src/views/chat/index.vue` 承载的聊天路由页面，是本次唯一被替换的聊天入口。
: 备注：原形态为「介绍页 + 打开聊天浮窗按钮」，聊天由 `ChatRemoter` 承载；替换后由 TrChat 直接承载。

**入口 B（全局右下角悬浮窗）**
: 由 `src/App.vue` 挂载的全局 TinyRemoter 悬浮窗，与入口 A 并列；本次不修改，但须保证 GenUI 开关两入口一致。
: 备注：对应 REQ-CHATV1-01 / REQ-CHATV1-05。

**vendored Chat 套件**
: 仓内已同步的 `@opentiny/tiny-robot-chat` 源码，位于 `src/lib/tiny-robot/packages/chat`，`package.json` 版本标识为 `0.5.1`，`src/index.ts` 已导出 `TrChat` / `TrChatUI` / `useChatRuntime` / `useChatRuntimeAdapter` 等完整能力。
: 备注：版本标识 ≠ 功能缺失；属于「已有源码但只有源码、未接线」的半成品。

**TrChat**
: vendored Chat 套件中的完整聊天页主组件，等价于 `ChatUI + useChatRuntimeAdapter`，自身含会话列表 / 消息区 / 输入区 / 浮窗布局。
: 备注：主方案的核心承载组件。

**`useChatRuntime`**
: vendored Chat 套件提供的 Runtime 接入入口，接收 `modelProviders` / `mcpServers` / `conversation` / `beforeSend`，内部生成 `responseProvider`（`fetch + SSE`）。
: 备注：webmcp 契约需在此层以等价形态落地；其既有契约不含 `session_created` / `registerTool` 语义（待核实前置 1）。

**webmcp 后端契约**
: web-admin 与 `agentskills-runtime` 后端之间既有的聊天对接约定，含 `baseURL=getRuntimeMcpUrl()`、`model="<channel>:<modelId>"`、`mcpServers.url` 指向 webmcp/mcp、`systemPrompt` 工具清单、`registerTool` 投递到 mcp/stream。
: 备注：事实源为 `ChatRemoter.vue`；必须原样保持，禁止改成外部 OpenAI 服务或写死域名。

**`<channel>:<modelId>`**
: 请求体中 `model` 字段的取值格式，由通道编码与模型标识拼接而成；既有 `selectedChannelId` 与 vendored `modelProviders[].models[].id` 均按此语义对齐。
: 备注：语义可对齐，但需 POC 实测请求体。

**会话登记 / `registerTool`**
: 会话创建（`session_created`）后，向 `${agentRoot}/api/v1/uctoo/mcp/stream` 投递 `method: 'registerTool'` 请求以向后端注册前端工具，并登记 LRT 进度会话的既有链路。
: 备注：是否后端必需属待核实前置 1，核实前不得假定其可省略。

**GenUI 不回退**
: 替换入口 A 后，GenUI 开关持久化（`next-remoter-genui-enabled`）、`contentRendererMatches`（0.5.1 契约）与 `GenuiCard.vue` 渲染常驻能力须继续成立，且与入口 B 一致。
: 备注：挂载到 vendored `ui.bubble.bubbleProvider` 的可行性属待核实前置 3。

**双入口一致**
: 入口 A 与入口 B 在 GenUI 开关态、协议注入、渲染与 action 回传上行为保持一致的要求。
: 备注：入口 B 不动，故入口 A 切换后须回归验证一致性。

**扩展点**
: 本期不实现但须保留的后续接入位，含 `toolPlugin.shouldPauseToolCall` 工具确认卡片与 `ui.extensions.tabs` 业务页签，以及 `ui.bubble.bubbleProvider` 的 GenUI 挂载位。
: 备注：对应 REQ-CHATV1-08；不得堵死后续接入。

**POC / 只读核实前置**
: 在编码前必须以只读方式核实或用最小验证确认的 4 项未知（会话注册必需性 / MCP 协议同构 / GenUI 挂载可行 / `@vueuse/core` 运行时冲突）；未通过则禁止进入编码。
: 备注：一律写为「验收前置」，不得写成「已支持」。

**vendored alias**
: 在 `config/vite.config.base.ts` 中新增的 `@opentiny/tiny-robot-chat` 精确解析规则，指向 vendored `packages/chat/src/index.ts`，并须避免被 `@opentiny/tiny-robot` 前缀规则劫持。
: 备注：属已定方案（REQ-CHATV1-06）。

---

# **3. 角色与边界**

## **3.1 核心角色**

- **终端聊天用户**：在 web-admin 入口 A 直接打开完整聊天页，输入消息、选择 Agent / 模型、查看 GenUI 渲染结果；其全局右下角悬浮窗（入口 B）行为须不受影响。
- **功能验证 / 运维人员**：在仓库根执行 Node 命令、在本地执行 Vite 构建与浏览器实测、回传 POC 结论、判定 4 项待核实前置与双入口一致性是否通过。

## **3.2 外部系统**

- **webmcp 后端 / Agent·LLM 服务端**：接收 `baseURL=getRuntimeMcpUrl()` 的 `fetch + SSE` 请求（`model="<channel>:<modelId>"`），返回对话分片；接收 `systemPrompt` 工具清单。
- **MCP stream 服务（`/api/v1/uctoo/mcp/stream`）**：接收会话创建后的 `registerTool` 投递；webmcp/mcp（`/api/v1/uctoo/webmcp/mcp`，`type: sse`）提供工具发现。
- **通道目录数据源**：由 `index.vue` 既有 `fetchChannelCatalogWithRetry` 提供 Agent / 模型清单（`"code:modelId"`）。
- **vendored TinyRobot Chat 套件**：提供 TrChat / ChatUI / useChatRuntime / useChatRuntimeAdapter 及 UI 配置契约，是本次复用的 UI 底座。
- **GenUI 集成能力（`genui-chat-integration` 既有改造）**：提供开关持久化、`contentRendererMatches` 渲染契约与 `GenuiCard.vue`，是「不回退」约束的来源与回归对象。
- **Vite 构建配置**：`config/vite.config.base.ts` 的 alias / dedupe / optimizeDeps，是 alias 补齐与依赖红线的落点。
: 备注：`agentskills-runtime` 后端源码与数据库不在本组件交互边界内（见 1.4），故不列入本节、不进入上下文图；入口 B（`src/App.vue`）仅作「不变」边界，不参与交互。

## **3.3 交互上下文**

系统上下文图（只展示组件与外部交互，不展示内部结构、不含数据库 / 缓存、不含详细接口参数）：

```plantuml
@startuml
title web-admin 聊天页替换 — 系统上下文图
skinparam componentStyle rectangle

actor "终端聊天用户" as User
actor "功能验证 / 运维人员" as Ops

component "路由聊天页替换组件\n(入口 A / web-admin)" as Core

component "webmcp 后端 / Agent·LLM 服务端" as Agent
component "MCP stream 服务\n(registerTool / 工具发现)" as MCP
component "通道目录数据源\n(fetchChannelCatalogWithRetry)" as Catalog
component "vendored TinyRobot Chat 套件\n(TrChat / useChatRuntime)" as Vended
component "GenUI 集成能力\n(开关 / contentRendererMatches / GenuiCard)" as GenUI
component "Vite 构建配置" as Build

User --> Core : 访问聊天路由 / 发消息 / 选 Agent·模型 / 看 GenUI
Ops --> Core : 仓库根 Node 命令 / 本地构建·浏览器实测 / POC 回传

Core --> Agent : webmcp 请求(baseURL + "code:modelId" + SSE)
Agent --> Core : SSE 对话分片
Core --> MCP : registerTool / 工具发现(systemPrompt 工具清单)
MCP --> Core : 工具清单与注册结果
Core --> Catalog : 获取通道目录
Catalog --> Core : Agent / 模型清单
Core --> Vended : 复用 TrChat / useChatRuntime
Vended --> Core : 完整聊天页 UI 与 Runtime 能力
Core --> GenUI : 迁移并回归开关 / 渲染能力
GenUI --> Core : 不回退的 GenUI 呈现与一致开关态
Core --> Build : 补 alias / 守 dedupe 红线

note right of Core
  入口 B(App.vue 全局悬浮窗) 与
  agentskills-runtime 后端源码
  不在本组件交互边界内(见 1.4) 且本次不修改
end note
@enduml
```

---

# **4. DFX 约束**

> 本章前置定义非功能性红线。下列数值为本规格设定的可验证红线（最终阈值在 gate-spec 确认），非对既有系统实测值；凡引用既有版本 / 配置事实处均标注来源 research。每条必须可量化、可验证，禁用「尽量」「适当」等模糊词。

## **4.1 性能**

1. **页面首屏**：本地 dev 单次页面加载后，完整聊天页达到可交互状态不得超过 3s（以用户本地实测为准）。
2. **首包响应**：在 webmcp 后端正常响应前提下，首条 SSE 分片到达并可见不得超过 2s。
3. **通道切换**：用户切换 Agent / 模型后，请求 `model` 更新与面板状态刷新不得超过 1s。
4. **通道目录加载**：`fetchChannelCatalogWithRetry` 既有重试与加载行为保持不变，不得因替换引入额外串行阻塞。

## **4.2 可靠性**

1. **降级成功率 100%**：待核实前置未通过或适配失败时，必须有可见错误态 / 回退路径，白屏率为 0。
2. **SSE 异常可恢复**：SSE 中断或异常时，用户须得到可见错误提示且可重试，会话不残留错误态。
3. **会话连续性**：替换后多轮对话须正常往返；LRT 进度会话登记行为与接入前一致。
4. **会话登记失败处理待定**：`registerTool` 失败时的处理策略，必须在 POC 确认后端是否必需后再固化；确认前不得假定「失败可忽略」（对应待核实前置 1）。
5. **双入口一致率 100%**：入口 A 切换后，入口 B 行为与接入前一致；GenUI 开关态两入口一致（REQ-CHATV1-05）。

## **4.3 安全性**

1. **baseURL 唯一来源**：`baseURL` 只能来自 `getRuntimeMcpUrl()`，禁止写死域名、禁止改指向外部 OpenAI 服务。
2. **model 格式约束**：请求 `model` 必须严格为 `<channel>:<modelId>`，禁止拼接任意来源字符串。
3. **工具清单来源约束**：`systemPrompt` 工具清单只能来自 `getRegisteredToolsForBackend()`，禁止注入未授权工具描述。
4. **MCP 端点约束**：`mcpServers.url` 必须指向 `${agentRoot}/api/v1/uctoo/webmcp/mcp`（`type: sse`），禁止改指向外部端点。

## **4.4 可维护性**

1. **adapter 与页面分离**：webmcp → Runtime 的适配逻辑必须独立成模块，不得内联进 `index.vue`；页面只负责承载 TrChat 与传递配置。
2. **扩展点保留**：工具确认卡片（`toolPlugin.shouldPauseToolCall`）与 `ui.extensions.tabs` 业务页签本期不实现，但适配层与 UI 配置须保留其接入位，不得硬编码堵死（REQ-CHATV1-08）。
3. **契约锚定可追溯**：webmcp 契约在适配层中的落地须逐条对应 `ChatRemoter.vue` 既有实现，便于回归核对。
4. **alias 精确性**：新增的 `-chat` alias 必须以精确规则匹配，避免 `@opentiny/tiny-robot` 前缀命中导致解析歧义。

## **4.5 兼容性**

1. **Vite dedupe 红线**：`config/vite.config.base.ts` 的 `dedupe` 只能是 `['vue']`；`@vue/shared` 不得回退加入（2026-11-16 已修，勿回退）。
2. **多版本共存**：必须保持 `@opentiny/tiny-robot-kit@0.5.1` 精确锁不被降低；vendored chat 包版本标识为 `0.5.1`，须与既有 0.5.1 运行时同源共存；不得引入 `0.3.3` 冲突链；`optimizeDeps.entries`（`index.html`）与既有 `-svgs` / `-kit` alias / shim 不得被破坏。
3. **alias 前缀命中防护**：`@opentiny/tiny-robot` 为字符串 `find` 会按前缀命中 `tiny-robot-chat`，新增 chat alias 须用精确规则或置于前缀规则之前（research §五 风险 6）。
4. **`@vueuse/core` 版本差异待核实**：vendored chat 声明 `^13.9.0`、web-admin 为 `^10.11.1`，是否有运行时 / 构建冲突属待核实前置 4，须 POC 通过后才允许进入编码；未通过则触发降级策略（REQ-CHATV1-08）。
5. **依赖红线**：不新增 npm 依赖、不跑 `pnpm install`；不引入 React；不降低 tiny-robot-kit@0.5.1；`@vue/shared` 不进 `dedupe`。
6. **命令与验证边界**：所有 Node 命令在仓库根执行；AI 不跑 `cjpm`；构建与浏览器验证由用户在本地执行。

---

# **5. 核心能力**

> 按业务模块划分，与用户心智模型对齐；每块含「业务规则 / 交互流程（时序图）/ 异常场景」三个固定子章节。业务规则用「必须 / 应当 / 禁止」并附「验收条件：触发场景 → 预期行为」；EARS 句式保留英文关键字前缀（When / While / If / Where / The 系统 shall），变量部分用中文。本节只写 WHAT，路径行号用于锚定**既有契约事实**，实现方案属 design 步。各模块覆盖的 REQ 见第 0 节需求一览表。

## **5.1 页面形态替换（REQ-CHATV1-01）**

### **5.1.1 业务规则**

1. **单入口替换规则**：必须只替换入口 A `src/views/chat/index.vue`，入口 B `src/App.vue` 全局右下角悬浮窗必须保持不动。
   a. 验收条件：核对替换范围 → 仅 `index.vue` 发生改造，`src/App.vue` 无任何改动。
2. **完整页形态规则**：When 用户访问聊天路由，the 系统 shall 直接渲染 TrChat 完整聊天页（会话列表 / 消息区 / 输入区），不得先呈现介绍页 + 「打开聊天」浮窗按钮。
   a. 验收条件：访问聊天路由 → 直接呈现完整聊天页，无「打开聊天」中间按钮。
3. **入口 B 不变规则**：While 入口 B 悬浮窗存在，the 系统 shall 保持其行为与接入前一致。
   a. 验收条件：替换后打开全局悬浮窗 → 行为与接入前一致。
4. **禁止项**：禁止替换 `GenuiChat`、禁止覆盖 `TinyRobotChat.vue` 既有本地修复、禁止改动后端。
   a. 验收条件：核对 git diff → 无 `GenuiChat` 替换、无 `TinyRobotChat.vue` 整体覆盖、无后端改动。
5. **EARS 补充（Ubiquitous）**：The 系统 shall 不引入 React、不新增 npm 依赖。
   a. 验收条件：核对依赖树与 lock → 无 React 引入、无 `@opentiny/tiny-robot-chat` npm 安装记录。

### **5.1.2 交互流程**

```plantuml
@startuml
title 5.1 页面形态替换 — 主干时序
actor "终端聊天用户" as User
participant "路由(index.vue 替换后)" as Page
participant "TrChat 完整聊天页" as TrChat
participant "入口 B(App.vue 悬浮窗)" as EntryB

User -> Page : 访问聊天路由
Page -> TrChat : 直接渲染完整聊天页
TrChat --> User : 会话列表 / 消息区 / 输入区
User -> TrChat : 输入消息 / 选择 Agent·模型
TrChat --> User : 流式回复气泡
EntryB --> User : 悬浮窗行为保持原样(未触碰)
@enduml
```

### **5.1.3 异常场景**

1. **入口 B 被意外改动**
   a. 触发条件：替换过程中误修改 `src/App.vue`。
   b. 系统行为：判定回归不通过，阻断交付并要求恢复入口 B。
   c. 用户感知：全局悬浮窗行为若变化即视为缺陷。
2. **页面仍停留介绍页形态**
   a. 触发条件：`index.vue` 未成功切换为 TrChat 直接承载。
   b. 系统行为：判定页面形态未达成，禁止进入 gate-spec。
   c. 用户感知：仍见「打开聊天」按钮即视为未替换。

## **5.2 webmcp 后端契约保持（REQ-CHATV1-02）**

### **5.2.1 业务规则**

1. **baseURL 规则**：`baseURL` 必须等于 `getRuntimeMcpUrl()`，禁止写死域名或改指向外部 OpenAI 服务。
   a. 验收条件：读取适配层配置 → `baseURL === getRuntimeMcpUrl()`。
2. **model 通道规则**：When 发送请求，the 系统 shall 将请求 `model` 设为 `<channel>:<modelId>`，与既有 `llmConfigs[].model` 语义等价。
   a. 验收条件：抓取请求体 → `model` 形如 `"code:modelId"` 且来自用户所选通道。
3. **MCP 端点规则**：`mcpServers.url` 必须指向 `${agentRoot}/api/v1/uctoo/webmcp/mcp`（`type: sse`），`systemPrompt` 必须内嵌 `getRegisteredToolsForBackend()` 工具清单。
   a. 验收条件：核对适配层配置 → MCP url 与工具清单注入均存在且指向正确端点。
4. **禁止项**：禁止改成外部 OpenAI 服务、禁止写死域名、禁止剥离 `systemPrompt` 工具清单。
   a. 验收条件：审查请求链路 → 无任何外部域名 / 外部 OpenAI 端点。
5. **EARS 补充（Ubiquitous）**：The 系统 shall 保持上述契约为等价形态，不得因换栈丢失任一项。
   a. 验收条件：逐条对照 `ChatRemoter.vue:157-208 / 172-194` → 五项契约在适配层均有等价落点。

### **5.2.2 交互流程**

```plantuml
@startuml
title 5.2 webmcp 契约保持 — 主干时序
actor "终端聊天用户" as User
participant "路由聊天页替换组件" as Core
participant "webmcp 后端 / Agent 服务" as Agent
participant "MCP stream / webmcp mcp" as MCP

User -> Core : 发送消息(选定通道)
Core -> Core : 组装 baseURL=getRuntimeMcpUrl / model="code:modelId"
Core -> MCP : 获取工具清单 -> systemPrompt 注入
Core -> Agent : fetch + SSE 请求(baseURL + model + systemPrompt)
Agent --> Core : SSE 对话分片
Core --> User : 流式气泡
@enduml
```

### **5.2.3 异常场景**

1. **契约被改写为外部服务**
   a. 触发条件：适配层误把 `baseURL` 指向外部 OpenAI 或写死域名。
   b. 系统行为：判定契约破坏，阻断交付。
   c. 用户感知：请求失败或后端不识别，须以契约回归捕获而非上线后发现。
2. **工具清单缺失**
   a. 触发条件：`systemPrompt` 未注入 `getRegisteredToolsForBackend()` 工具清单。
   b. 系统行为：判定契约不完整，要求补齐。
   c. 用户感知：后端工具调用异常，须在 POC 阶段暴露。

## **5.3 会话创建与工具注册（REQ-CHATV1-03）**

### **5.3.1 业务规则**

1. **会话创建映射规则**：When 会话创建事件（既有 `session_created`）触发，the 系统 shall 在新 Runtime 栈中以等价形态驱动 `handleSessionCreated` / `addLrtSession` 登记 LRT 进度会话。
   a. 验收条件：新建会话 → LRT 进度会话登记行为与接入前一致。
2. **工具注册规则**：When 会话创建完成，the 系统 shall 向 `${agentRoot}/api/v1/uctoo/mcp/stream` 投递 `method: 'registerTool'`（POST），等价保留既有 `registerToolsToBackend`。
   a. 验收条件：抓取注册请求 → 端点与 method 与 `ChatRemoter.vue:237-298` 一致。
3. **核实前置规则（待核实，不得写成「已支持」）**：必须先只读核实 `session_created` / `registerTool` 是否为 webmcp 后端必需；POC 未通过前不得进入编码，也不得假定其可省略。
   a. 验收条件：只读核实 / POC 未通过 → 停在闸口，禁止编码；通过后 → 方可确定适配层是否需桥接。
4. **禁止项**：禁止在核实前以「后端不需要注册」为由删除会话登记链路。
   a. 验收条件：审查适配层 → 未经批准不得移除 `session_created` / `registerTool` 等价链路。

### **5.3.2 交互流程**

```plantuml
@startuml
title 5.3 会话创建与工具注册 — 主干时序
actor "终端聊天用户" as User
participant "路由聊天页替换组件" as Core
participant "MCP stream 服务" as Stream
participant "LRT 进度会话体系" as LRT

User -> Core : 新建 / 进入会话
alt 核实后端必需
    Core -> Core : 以等价形态发出会话创建事件
    Core -> Stream : POST registerTool(method=registerTool)
    Core -> LRT : handleSessionCreated / addLrtSession
    Stream --> Core : 注册结果
else 核实后端不依赖
    Core -> LRT : 仅登记进度会话
end
Core --> User : 会话就绪
@enduml
```

### **5.3.3 异常场景**

1. **必需性未核实即编码**
   a. 触发条件：4 项待核实前置未通过即进入编码。
   b. 系统行为：闸口阻断，要求先只读核实 / POC。
   c. 用户感知：验证人员得到「需先核实」的明确结论。
2. **registerTool 投递失败**
   a. 触发条件：注册请求失败且后端确认依赖该注册。
   b. 系统行为：给出可见错误态，禁止静默继续；处理策略在 POC 后固化。
   c. 用户感知：可见提示，工具不可用但非白屏。

## **5.4 Agent 选择与通道目录（REQ-CHATV1-04）**

### **5.4.1 业务规则**

1. **通道目录保留规则**：必须保留 `index.vue` 既有 `channelCatalog`（`fetchChannelCatalogWithRetry`）与 `selectedChannelId`，不得重写后端目录接口。
   a. 验收条件：进入页面 → 通道目录正常加载，选项与接入前一致。
2. **model 映射规则**：When 用户选择通道 / 模型，the 系统 shall 将 vendored `modelProviders[].models[].id` 设为所选 `"code:modelId"`，使请求 `model` 与既有 `selectedChannelId` 语义对齐。
   a. 验收条件：选择某通道后发消息 → 请求 `model` 与所选 `selectedChannelId` 一致（POC 实测）。
3. **默认模型规则**：Where 用户不选 Agent，the 系统 shall 使用通道目录的默认模型项（既有「不选则默认模型」语义）。
   a. 验收条件：不选 Agent 直接发消息 → 使用默认模型，请求可正常发出。
4. **禁止项**：禁止写死模型清单、禁止改后端目录接口。
   a. 验收条件：审查实现 → 模型清单来自 `channelCatalog`，无硬编码。

### **5.4.2 交互流程**

```plantuml
@startuml
title 5.4 Agent 选择与通道目录 — 主干时序
actor "终端聊天用户" as User
participant "路由聊天页替换组件" as Core
participant "通道目录数据源" as Catalog
participant "webmcp 后端" as Agent

Core -> Catalog : fetchChannelCatalogWithRetry
Catalog --> Core : 通道目录清单
Core --> User : 展示 Agent / 模型选项
User -> Core : 选择通道 / 模型(或不选)
Core -> Core : modelProviders[].models[].id = "code:modelId"
User -> Core : 发送消息
Core -> Agent : 请求(model=所选或默认通道)
Agent --> Core : 回复
Core --> User : 气泡
@enduml
```

### **5.4.3 异常场景**

1. **通道目录加载失败**
   a. 触发条件：`fetchChannelCatalogWithRetry` 重试后仍失败。
   b. 系统行为：保持既有失败处理，给出可见提示，不崩溃。
   c. 用户感知：可见错误提示，会话不白屏。
2. **model 映射不一致**
   a. 触发条件：POC 发现 `modelProviders` 的请求体 `model` 与 `"code:modelId"` 不一致。
   b. 系统行为：判定语义未对齐，回退到候选二（TrChatUI + 自有发送逻辑）评估。
   c. 用户感知：验证人员得到失败定位，不静默上线。

## **5.5 GenUI 开关与渲染能力不回退（REQ-CHATV1-05）**

### **5.5.1 业务规则**

1. **开关不回退规则**：必须保持 `next-remoter-genui-enabled` 持久化开关及其四档语义（如有）不变，入口 A 切换后开关仍可见可切换。
   a. 验收条件：替换后打开开关 → 持久化与切换行为与接入前一致。
2. **渲染不回退规则**：While 会话中存在历史 GenUI 卡片，the 系统 shall 继续以生成式 UI 呈现（`GenuiCard.vue` 渲染常驻），不得降级为纯文本或原始 JSON。
   a. 验收条件：关闭开关后重开历史会话 → 既有卡片仍以 UI 呈现。
3. **双入口一致规则**：入口 A 与入口 B 的 GenUI 开关态与渲染行为必须一致。
   a. 验收条件：分别在两入口开启开关发消息 → 开关态与渲染结果一致。
4. **挂载核实前置（待核实，不得写成「已支持」）**：必须先通过 POC 验证 `TinyRobotChat.vue` 的 `contentRendererMatches`（0.5.1 契约 `find(message, content)` + `renderer` + `priority`）能否迁移到 vendored `TrChat` 的 `ui.bubble.bubbleProvider`；未通过则触发降级策略，不得宣称已支持。
   a. 验收条件：POC 未通过 → 停在闸口并回退评估；通过后 → 方可确定挂载路径。
5. **禁止项**：禁止把聊天组件替换为 `GenuiChat`、禁止覆盖 `TinyRobotChat.vue` 既有本地修复、禁止降低 tiny-robot 0.5.1。
   a. 验收条件：核对 diff → 既有组件与 0.5.1 锁保持不变。

### **5.5.2 交互流程**

```plantuml
@startuml
title 5.5 GenUI 不回退与双入口一致 — 主干时序
actor "终端聊天用户" as User
participant "入口 A(替换后 TrChat)" as EntryA
participant "GenUI 开关/渲染能力" as GenUI
participant "入口 B(App.vue 不变)" as EntryB

User -> EntryA : 开启 GenUI 开关并发送消息
EntryA -> GenUI : 按 0.5.1 契约匹配 / 渲染卡片
GenUI --> EntryA : 可交互卡片(GenuiCard 常驻)
User -> EntryB : 查看开关态与历史卡片
EntryB -> GenUI : 读取同一持久化开关态
GenUI --> EntryB : 一致渲染
Note over EntryA,EntryB: POC 须验证 contentRendererMatches -> ui.bubble.bubbleProvider 迁移
@enduml
```

### **5.5.3 异常场景**

1. **GenUI 挂载迁移失败**
   a. 触发条件：`contentRendererMatches` 无法迁移到 `ui.bubble.bubbleProvider`。
   b. 系统行为：判定 GenUI 不回退未达成，触发降级策略（REQ-CHATV1-08），阻断交付。
   c. 用户感知：验证人员得到「需保留原挂载或回退」的明确结论。
2. **双入口开关不一致**
   a. 触发条件：入口 A 切换后两入口开关态出现分歧。
   b. 系统行为：阻断交付，要求恢复一致性（入口 B 不动）。
   c. 用户感知：两入口开关显示不一致即视为缺陷。

## **5.6 Vite alias 补齐与依赖红线（REQ-CHATV1-06）**

### **5.6.1 业务规则**

1. **alias 规则**：必须在 `config/vite.config.base.ts` 新增 `@opentiny/tiny-robot-chat` 的精确 alias，指向 vendored `packages/chat/src/index.ts`；须防止被 `@opentiny/tiny-robot` 前缀规则劫持。
   a. 验收条件：构建解析 → `@opentiny/tiny-robot-chat` 命中 vendored chat 入口，非 `components/src/index.ts/chat`。
2. **dedupe 红线规则**：`dedupe` 只能是 `['vue']`，`@vue/shared` 不得回退加入。
   a. 验收条件：核对配置 → `dedupe: ['vue']`，无 `@vue/shared`。
3. **无新增依赖规则**：When 补 alias，the 系统 shall 复用 vendored 源码，不得新增 npm 依赖、不得运行 `pnpm install`。
   a. 验收条件：核对 `package.json` 与 `pnpm-lock.yaml` → 无新增 chat 依赖记录、无 `pnpm install` 执行。
4. **既有配置不破坏规则**：三条既有 `tiny-robot*` alias、0.5.1 shim、`optimizeDeps.entries`（`index.html`）必须保持可用。
   a. 验收条件：构建 → 既有 alias 与 shim 仍生效。
5. **禁止项**：禁止引入 React、禁止降低 `tiny-robot-kit@0.5.1`、禁止把 `@vue/shared` 加入 `dedupe`。
   a. 验收条件：审查配置与依赖树 → 三项均未发生。

### **5.6.2 交互流程**

```plantuml
@startuml
title 5.6 alias 补齐与依赖红线 — 主干时序
actor "功能验证 / 运维人员" as Ops
participant "Vite 构建配置" as Build
participant "vendored Chat 源码" as Vended
participant "依赖树 / lock" as Deps

Ops -> Build : 新增 chat 精确 alias(dedupe 保持 ['vue'])
Build -> Vended : 解析 @opentiny/tiny-robot-chat -> chat/src/index.ts
Build --> Ops : 解析命中 vendored(无前缀劫持)
Ops -> Deps : 核对无新增依赖 / 无 pnpm install
Deps --> Ops : 依赖树满足红线
@enduml
```

### **5.6.3 异常场景**

1. **前缀劫持**
   a. 触发条件：`tiny-robot` 前缀规则命中 `-chat`，解析到 `components/src/index.ts/chat`。
   b. 系统行为：构建期解析失败，要求改用精确规则或调整顺序。
   c. 用户感知：验证人员得到解析失败定位。
2. **dedupe 回退**
   a. 触发条件：`@vue/shared` 被重新加入 `dedupe`。
   b. 系统行为：判定红线破坏，阻断交付。
   c. 用户感知：潜在运行时异常，须以配置核对提前拦截。

## **5.7 可构建、可人工验证（REQ-CHATV1-07）**

### **5.7.1 业务规则**

1. **命令边界规则**：所有 Node 命令必须在仓库根执行；AI 不跑 `cjpm`。
   a. 验收条件：审查执行记录 → 无在非仓库根执行的 Node 命令、无 `cjpm` 调用。
2. **人工验证规则**：构建与浏览器验证必须由用户在本地执行，AI 不代为执行。
   a. 验收条件：交付物含本地构建 / 浏览器实测的输入条件与回传清单，AI 未执行构建。
3. **可验证性规则**：When 用户按手册在本地构建与实测，the 系统 shall 能给出明确通过 / 失败结论及失败环节定位。
   a. 验收条件：本地 Vite dev/build + 浏览器实测 → 聊天页、webmcp 请求、GenUI 渲染、双入口一致均可判定。
4. **禁止项**：禁止由 AI 代替用户执行构建与浏览器验证。
   a. 验收条件：执行记录核对 → 构建与实测由用户完成。

### **5.7.2 交互流程**

```plantuml
@startuml
title 5.7 人工构建与浏览器验证 — 主干时序
actor "功能验证 / 运维人员" as Ops
participant "仓库根(Node 命令)" as Root
participant "路由聊天页替换组件" as Core
participant "浏览器实测" as Browser

Ops -> Root : 在仓库根执行 Vite dev/build
Root --> Ops : 构建结果(通过/失败定位)
Ops -> Browser : 打开聊天页实测
Browser -> Core : 发消息 / 切模型 / 开关 GenUI / 看悬浮窗
Core --> Browser : 页面 / 请求 / GenUI / 双入口表现
Browser --> Ops : 实测结论与失败环节
@enduml
```

### **5.7.3 异常场景**

1. **在非仓库根执行命令**
   a. 触发条件：Node 命令未在仓库根执行。
   b. 系统行为：判定违反红线，要求重跑。
   c. 用户感知：验证人员得到命令位置提示。
2. **构建 / 实测失败**
   a. 触发条件：本地构建或浏览器实测未通过。
   b. 系统行为：给出失败环节（alias / 契约 / GenUI / 双入口）与依据，禁止静默跳过。
   c. 用户感知：可定位的失败结论。

## **5.8 降级策略、POC 前置与扩展点保留（REQ-CHATV1-08）**

### **5.8.1 业务规则**

1. **POC 前置规则（4 项待核实）**：编码前必须先只读核实 / POC 通过以下 4 项——① `session_created`/`registerTool` 是否后端必需；② `ChatMcpServers` 与 webmcp SSE 协议是否同构；③ `contentRendererMatches` 能否迁移到 `ui.bubble.bubbleProvider`；④ `@vueuse/core` 版本差异是否有运行时冲突。未通过者禁止进入编码。
   a. 验收条件：任一前置未通过 → 停在闸口并回退评估；全部通过 → 方可进入编码。
2. **主方案规则**：主方案为 `TrChat + useChatRuntime`（v1.0 文章方式一，完整聊天页）。
   a. 验收条件：主方案 POC 通过 → 按主方案交付。
3. **回退方案规则**：Where 主方案 POC 未通过，the 系统 shall 回退到 `TrChatUI + 自有发送逻辑`（方式二，保留 ChatRemoter 已验证的 webmcp 对接层）；该回退方案不写进本期交付范围，仅作为降级路径。
   a. 验收条件：主方案会话 / MCP / GenUI 任一关键 POC 失败 → 切回退方案评估，不强行上线主方案。
4. **扩展点保留规则**：必须保留工具确认卡片（`toolPlugin.shouldPauseToolCall` + `bubble-event` 的 resume/reject）与 `ui.extensions.tabs` 业务页签的接入位；本期不实现，但不得堵死后续接入。
   a. 验收条件：审查 UI 配置与适配层 → 预留接入位，无硬编码阻断。
5. **降级可见性规则**：If 任一待核实前置未通过或适配失败，then the 系统 shall 给出可见错误态 / 回退结论，白屏率为 0。
   a. 验收条件：模拟失败 → 有可见结论与回退路径，无白屏。
6. **禁止项**：禁止在 POC 未通过时宣称「已支持」；禁止以降级为由删除扩展点接入位。
   a. 验收条件：审查文档与实现 → 待核实项均标注为前置、扩展点仍在。

### **5.8.2 交互流程**

```plantuml
@startuml
title 5.8 POC 前置 / 降级 / 扩展点 — 主干时序
actor "功能验证 / 运维人员" as Ops
participant "路由聊天页替换组件" as Core
participant "4 项待核实 POC" as POC

Ops -> Core : 触发编码前闸口
Core -> POC : 只读核实 / POC(会话注册/MCP/GenUI/vueuse)
alt 全部通过
    POC --> Core : 通过
    Core --> Ops : 采用主方案 TrChat + useChatRuntime
else 关键项失败
    POC --> Core : 失败(附定位)
    Core --> Ops : 回退 TrChatUI + 自有发送逻辑评估
end
Core --> Ops : 保留工具确认 / tabs 扩展点(本期不实现)
@enduml
```

### **5.8.3 异常场景**

1. **POC 失败仍强行编码**
   a. 触发条件：待核实前置未通过即进入编码。
   b. 系统行为：闸口阻断，要求回退评估。
   c. 用户感知：验证人员得到「禁止编码」的明确结论。
2. **回退方案亦不可行**
   a. 触发条件：主方案与回退方案关键 POC 均失败。
   b. 系统行为：停在本期交付边界外，输出阻塞说明，不引入 React 或外部服务绕过。
   c. 用户感知：得到阻塞原因与后续决策建议。
3. **扩展点被堵死**
   a. 触发条件：适配层硬编码导致工具确认 / tabs 无法后续接入。
   b. 系统行为：判定扩展点缺失，要求保留接入位。
   c. 用户感知：后续扩展受阻即视为设计缺陷。

---

# **6. 数据约束**

> 本章定义核心领域对象的**逻辑约束**（业务含义 / 取值范围 / 格式 / 关联 / 必填性），不含字段类型、存储方式、索引、外键等实现细节。所有对象复用既有载体或 vendored 契约，禁止改动后端契约本身。

## **6.1 webmcp 请求契约对象**

> 载体：适配层从 `getRuntimeMcpUrl()` 与既有 `ChatRemoter.vue` 契约映射而来，须与后端 wire 契约等价。

1. **baseURL**：必须等于 `getRuntimeMcpUrl()`，禁止写死域名或改指向外部 OpenAI 服务。
2. **model**：必须严格为 `<channel>:<modelId>`，取值来自所选通道 `selectedChannelId` 或 vendored `modelProviders[].models[].id`；不选通道时取目录默认模型。
3. **mcpServers.url**：必须为 `${agentRoot}/api/v1/uctoo/webmcp/mcp`，`type` 必须为 `sse`。
4. **systemPrompt**：必须内嵌 `getRegisteredToolsForBackend()` 返回的工具清单，禁止注入未授权工具。
5. **流式协议**：请求响应必须为 SSE；须与 vendored `responseProvider` 的 `fetch + sseStreamToGenerator` 骨架兼容（是否完全同构属待核实前置 2）。

## **6.2 会话登记对象**

> 载体：既有 `session_created` 事件与 `handleSessionCreated` / `addLrtSession`、`registerToolsToBackend`。

1. **session_created**：必须为会话创建事件，驱动 LRT 进度会话登记；是否后端必需属待核实前置 1，核实前不得删除。
2. **registerTool 端点**：必须为 `${agentRoot}/api/v1/uctoo/mcp/stream`，`method` 必须为 `registerTool`，投递时机为会话创建后。
3. **LRT 进度会话**：必须由 `addLrtSession` 登记，语义与接入前一致。
4. **失败策略**：`registerTool` 失败处理须在 POC 确认后端必需性后固化；确认前不得假定可忽略。

## **6.3 Agent / 通道目录对象**

1. **channelCatalog**：必须来自 `index.vue` 既有 `fetchChannelCatalogWithRetry`，禁止写死或改后端接口。
2. **selectedChannelId**：必须为当前所选通道标识，格式 `<channel>:<modelId>`，与请求 `model` 一致。
3. **默认模型**：用户不选 Agent 时必须取通道目录默认模型项，不得为空。
4. **modelProviders[].models[].id**：必须承载所选 `<channel>:<modelId>`，使请求体 `model` 与既有语义对齐（POC 实测为准）。

## **6.4 GenUI 开关与渲染契约对象**

1. **next-remoter-genui-enabled**：必须为持久化开关，两入口共享同一状态；四档语义（如有）保持不变。
2. **contentRendererMatches**：必须遵循 0.5.1 契约 `find(message, content)` + `renderer` + `priority = BubbleRendererMatchPriority.CONTENT - 1`，由 `registerContentRenderer(key, renderer)` 注册。
3. **ui.bubble.bubbleProvider**：必须为 vendored `TrChat` 的 GenUI 潜在挂载点（`Omit<BubbleProviderProps,'store'>`）；能否承载 `contentRendererMatches` 属待核实前置 3，未通过不得宣称已支持。
4. **GenuiCard 渲染常驻**：关闭开关时历史 `schema-card` 仍须以生成式 UI 呈现，不得降级为纯文本。
5. **双入口一致**：入口 A 与入口 B 的开关态、协议注入、渲染与 action 回传必须一致。

## **6.5 Vite 构建配置对象**

1. **alias**：`@opentiny/tiny-robot-chat` 必须精确指向 vendored `packages/chat/src/index.ts`，不得被 `@opentiny/tiny-robot` 前缀规则劫持。
2. **dedupe**：取值只能是 `['vue']`；`@vue/shared` 不得加入（2026-11-16 已修，勿回退）。
3. **optimizeDeps.entries**：必须保持固定 `index.html`，不得破坏。
4. **既有 alias / shim**：三条 `tiny-robot*` alias 与 0.5.1 兼容 shim 必须保持可用。
5. **依赖红线**：不新增 npm 依赖、不跑 `pnpm install`、不引入 React、不降低 `tiny-robot-kit@0.5.1`。

## **6.6 扩展点预留对象**

1. **工具确认卡片**：必须保留 `toolPlugin.shouldPauseToolCall` 与 `bubble-event` 的 resume / reject 接入位；本期不实现，不得堵死后续接入。
2. **业务页签**：必须保留 `ui.extensions.tabs` 接入位；本期不实现，不得堵死后续接入。
3. **回退方案位**：必须保留 `TrChatUI + 自有发送逻辑` 作为降级路径的记录，不写进本期交付范围。
4. **待核实标注**：4 项待核实前置在设计与实现中必须保持「验收前置」标注，不得改写为「已支持」结论。

---

> 契约自检：六节结构（1 组件定位 / 2 领域术语 / 3 角色与边界 / 4 DFX 约束 / 5 核心能力 / 6 数据约束）齐全；PlantUML 上下文图与各模块主干时序图按模板要求绘制；`REQ-CHATV1-01` … `REQ-CHATV1-08` 编号与标题固定，覆盖页面形态 / webmcp 契约 / 会话登记 / Agent·通道目录 / GenUI 不回退 / alias·依赖红线 / 可构建可验证 / 降级策略；「已定」与「待核实（验收前置）」口径已区分；职责边界写明不改后端、不碰 App.vue、不替换 GenUI 为 GenuiChat、不新增 npm 依赖；红线（仓库根执行命令 / `dedupe=['vue']` / 不跑 cjpm / 用户本地验证）已纳入 DFX 与数据约束。全文无占位符残留。状态：待 gate-spec 闸口确认。
