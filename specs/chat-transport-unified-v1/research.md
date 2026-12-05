# 聊天入口与传输机制统一 — 现状调研（research.md）

| 项 | 值 |
|---|---|
| 文档 | `research.md` |
| SDD 工程 | `chat-transport-unified-v1` |
| 阶段 | research（只读调研，本轮不编码） |
| 日期 | 2026-11-21 |
| 调研方式 | 只读源码核对（web-admin 前端 + agentskills-runtime 后端 + 既有 SDD 工程文档） |
| 已定方向（用户拍板） | ① 以**单连接真流式**为统一基线；② 先补 SDD 文档，再进入编码 |
| 第三方复核 | `review.md`（2026-11-21）——20 项锚点命中、5 项待核实全部拍板；本版按 §5 落库清单 + §7 决策修订 |
| 事故复盘 | `root-cause-20261122.md`（2026-11-22 真并发串号）——空 sid + 全局固定键回退导致跨用户串号 |

> **v1.6 修订（2026-11-21，据 review.md）**：补 A2（`eventStream.ts` 重连分支也写死 `webmcp-default`，是漏改点）、A3（v1.5 后端改造**代码已落盘、未编译验证**，是 T-C 前置闸口）、A4（补全任务归属文件路径）；§7 的 5 项"待核实"已由 review 拍板为"已定"，决策与依据见 §7 与 review §7。
>
> **v1.8 修订（2026-11-22，据真并发实测）**：A3 编译闸口已关闭（runtime + web 均编译通过），但真并发仍串号；根因不是"前端没送 sid"这么单一，而是**运行期两条 body 的 sid 仍为空 + 后端 `deriveSessionKey` 回退全局固定键 `webmcp-default`**。本文 §4/§5 保留当时调研结论，2026-11-22 的修正结论以 `root-cause-20261122.md` 为权威，已落库为 REQ-UTC-12 / T-G。

## 0. 缘起（用户原话，原文保留）

> 「web 项目中实际上是有两个聊天入口的，一个是 `apps/web-admin/src/views/chat` 聊天页面，一个是右下角悬浮的全局 tiny-remoter，这两个前端聊天入口可能前端的实现行为是不一致的……而且应该是以更早实现的右下角悬浮窗聊天入口作为用户使用的主入口，后来同步上游 opentiny 开源项目版本时添加的 chat 页面只是一个辅助入口。我希望 web 前端的实现可以统一成一致的机制，无论哪个聊天入口都有相同的机制。而后端也统一成一致的机制，可能后续还要新增 app 端和小程序端都可以对接到后端 runtime 的同一个聊天接口。如果需要前端完善也可以新增需求、设计、任务到工程文档中。」

### 本轮前置决策（AskUserQuestion，2026-11-21）

| 决策点 | 用户选择 | 影响 |
|---|---|---|
| 统一基线 | **单连接真流式（推荐）** | 以 chat 页 `useWebmcpChatRuntime` 的"POST body 带唯一 sid + 直接消费响应流"为基线，悬浮窗向其收敛 |
| 本轮范围 | **先补 SDD 文档（推荐）** | 只产出 research/spec/design/tasks，不动代码；编码与编译另起一轮 |

---

## 1. 为什么要新建独立工程，而不是改既有工程

| 既有工程 | 它在文档里写死的边界 | 为什么装不下"统一"需求 |
|---|---|---|
| `specs/web-admin-chat-tinyrobot-v1` | spec §1.4：「只替换入口 A；**不碰 `src/App.vue` 全局悬浮窗**；不改后端」 | 本次恰恰要改 App.vue 悬浮窗 + 后端契约，塞进去自相矛盾 |
| `specs/agent-rbac-delegation-v1` | 主题是 RBAC 委托与 P0 会话隔离；v1.5 已做 SSE 键按 body sid 隔离 | 它假设前端已带 sid；悬浮窗没带，是它的上游缺口，属不同关注点 |
| `.codeartsdoer/specs/webmcp-completion` | 后端 WebMCP 协议总规格（initialize/tools/completion/会话管理） | 是协议全景，不描述"两入口统一"这一具体收敛动作 |
| `.codeartsdoer/specs/webmcp-new-completion` | 悬浮窗（TinyRemoter）早期接入方案 | 记录的是接入当时形态，未覆盖后续 v22 单连接真流式与双入口分歧 |

结论：按 SDD 铁律 1，阶段文档默认落 `specs/{feature_name}/`；本次需求横跨前端两入口 + 后端契约 + 未来多端，是新交付面，新建 `specs/chat-transport-unified-v1/`。

---

## 2. 两个聊天入口的实现链路（核心事实）

### 2.1 入口 B — 右下角悬浮窗（用户主入口）

```
App.vue
  └─ <TinyRemoter :session-id="fixedSessionId" :agent-root="AGENT_ROOT"
                  :llm-config :llm-configs :mcp-servers :skills :menu-items>   (:629-642)
       └─ next-remoter/src/index.ts:1  TinyRemoter = components/TinyRobotChat.vue
            └─ TinyRobotChat.vue:137/468  useTinyRobotChat({...})
                 └─ useTinyRobotChat.ts:90  responseProvider
                      ├─ :169 GET /events?sessionId=webmcp-default&fromTail=1 （预连接，写死）
                      ├─ :180 agent.chatStream(...)  → 触发 POST /mcp
                      ├─ :193-204 createEventStreamGenerator(/events) = 主显示源
                      │    └─ eventStream.ts:254-255 重连分支同样写死 sessionId=webmcp-default（A2 漏改点！）
                      └─ :211-215 回退 fullStream
                 └─ CustomAgentModelProvider → next-sdk AgentModelProvider._chatViaWebMCP (:1156)
                      └─ :1258-1263 构造 completion/complete body（无 sessionId）
                      └─ :1287-1297 fetch POST /mcp（带 Authorization）
                      └─ :1304-1308 v22 单连接真流式：直接解析 POST 响应流
```

### 2.2 入口 A — 聊天路由页（辅助入口）

```
views/chat/index.vue
  └─ :5  TrChat（vendored tiny-robot chat）
       └─ :11/:41  useWebmcpChatRuntime({...})
            └─ useWebmcpChatRuntime.ts:429 responseProvider
                 ├─ :430 sid = ensureSession() → crypto.randomUUID()
                 ├─ :458-469 payload = {method:'completion/complete',
                 │                       sessionId: sid, params:{sessionId: sid, ...}}
                 ├─ :471-478 fetch POST /mcp（带 Authorization）
                 └─ :484 webmcpSseToCompletions(response, ...) = 直接消费 POST 响应流
```

### 2.3 一句话概括差异

- **入口 B**：POST body **不带 sid**，另开一条 `GET /events?sessionId=webmcp-default` 回放流当主显示源（**双源**，且写死固定键）。
- **入口 A**：POST body **带唯一 sid**，直接消费 POST 响应流（**单源单连接**）。

---

## 3. 逐项对照表

| 维度 | 入口 B 悬浮窗（主） | 入口 A chat 页（辅） | 是否一致 |
|---|---|---|---|
| sessionId 生成 | `uctoo-session-${Date.now()}`（App.vue:37，页面实例级） | `crypto.randomUUID()`（运行时，会话级） | ❌ 生成时机与粒度不同 |
| sessionId 进 POST body | **否**（AgentModelProvider.ts:1258-1263 无该字段） | **是**（顶层 + params，useWebmcpChatRuntime.ts:462/464） | ❌ 关键差异 |
| SSE 显示源 | GET `/events?sessionId=webmcp-default`（主）+ POST 流（回退） | POST 响应流（唯一） | ❌ 双源 vs 单源 |
| 流式实现版本 | next-sdk v22 单连接真流式（已具备，但被 `/events` 抢先） | 单连接真流式 | ⚠️ 底层同构，上层用法不同 |
| Authorization | 带（AgentModelProvider.ts:1292） | 带（useWebmcpChatRuntime.ts:455-456） | ✅ 一致 |
| model 格式 | `<channel>:<modelId>`（App.vue:llmConfigs） | `<channel>:<modelId>` | ✅ 一致 |
| 取消通知 | `cancelChat`（`@/mcp-servers/chat/cancel`，useTinyRobotChat.ts:8） | abortSignal 中断 fetch | ❌ 机制不同 |
| 工具卡片 / GenUI / LRT | useTinyRobotChat 全链路（reactStepSplitter / contentRendererMatches / onLrtEvent） | 共享 contentRendererMatches + LRT composable | ⚠️ 部分共享，需回归 |

---

## 4. 后端契约现状

| 环节 | 现状 | 证据 |
|---|---|---|
| sessionId 派生 | `deriveSessionKey(body, req)`：body 顶层 → params → 数组首项 → query → 回退 `webmcp-default` | `WebMCPController.cj:1161-1207` |
| 用户身份派生 | `deriveUserKey(req)` 直读 `req.locals["userId"]` → `u:{userId}`；不采信客户端自报 | `WebMCPController.cj:1223-1232` |
| SSE 通道 | 真流式分支按 `deriveSessionKey` 结果 resetBuffer / registerConnection / pushMessage / unregister | `WebMCPController.cj:379-380, 435, 450, 506, 515` |
| `/events` 回放端点 | `sessionId = sidOpt ?? "webmcp-default"`；悬浮窗写死连固定键 | `WebMCPController.cj:1038` |
| 事件桥 | v1.5 已改按 sid 分槽，全局 handler 从 `evt.agent` 反查会话 | `src/app/services/bridge/sse_event_bridge.cj`（本轮前已落盘） |
| 任务归属 | v1.5 已改 `activeTasks` 键为 `s:{sid}|{agentName}` | `src/app/services/bridge/agent_persistence_event_handler.cj`（本轮前已落盘；A4：research 初版漏写目录，此处补全） |
| 取消通知 | v1.5 已改 `dispatchNotificationToSession(body, userId, protocolKey, sessionId)` | `WebMCPController.cj:213, 295, 361` |
| `/events` 消费端硬编码 | `useTinyRobotChat.ts:169` 预连接 + `eventStream.ts:254-255` 重连分支，两处写死 `webmcp-default` | `useTinyRobotChat.ts:169`；`eventStream.ts:254-255`（A2 漏改点，T-B2 必须一并处置） |

**关键结论**：后端 v1.5 已经具备"按 body sid 全链路隔离"的能力，但它依赖**前端把 sid 放进 body**。入口 A 放了的、能用；入口 B 没放，后端只能回退固定键 `webmcp-default`——后端能力对主入口空转。

> **A3 前置状态（review 指出）**：上述 v1.5 事件桥 / 任务归属 / 取消通知改造均为**代码已落盘、未编译验证**状态（证据：`agent-rbac-delegation-v1/test-report.md` §0「未编译、未实测，不得视为通过」）。本工程 design §4.1"不重写、只核实"成立的**前提**是 v1.5 通过人工编译 + §3D 真并发回归；否则 T-C 后端组需连带修复。T-A 组已加该前置闸口。
>
> **2026-11-22 更新**：A3 编译闸口已由用户回传关闭（runtime + web 均编译通过）；但 §3D 真并发回归失败，失败点已从"未编译"转为"空 sid 塌缩到 `webmcp-default`"，见 `root-cause-20261122.md`。

---

## 5. 串号根因复盘（为什么 v1.5 只覆盖一半）

日志证据见 `agent-rbac-delegation-v1/test-report.md §3D`：demo（Edge）与 test1（Chrome）几乎同时发消息，demo 的 Edge 答案串入 test1 会话、demo task 悬空。

分层归因：

1. **前端层（本轮要解决的缺口）**：悬浮窗 POST body 不带 sid（AgentModelProvider.ts:1258-1263），所有悬浮窗用户在后端眼里都是 `sessionId=webmcp-default`。
2. **显示层**：悬浮窗把 `/events?sessionId=webmcp-default` 当主显示源（useTinyRobotChat.ts:169/193），所有用户订阅同一条回放通道，互相收到对方的 reasoning/content/tool-call 事件。
3. **后端层（v1.5 已改，但被 1 架空）**：deriveSessionKey / 事件桥 / 任务归属 / 取消已按 sid 隔离；输入恒为固定键时隔离失效。
4. **身份层（v1.4 已改，仍有效）**：protocol 按 `u:{userId}` 分实例、token 由 per-agent context 派生；这层没坏，但阻止不了 SSE 显示串号。

**一句话**：v1.5 修好了"后端按 sid 隔离"，但主入口从没把 sid 送进来——缺的是前端这一半。统一两入口到单连接真流式，正好补上它。

**2026-11-22 实测修正**：前端补 sid 的代码虽然已编译进产物，但真并发时两条 `completion/complete` body 里的 `sessionId` 仍是空串；后端 `deriveSessionKey` 因此回退全局 `webmcp-default`，两个用户（demo / test1）的 SSE 事件写进同一个事件桥槽与回放缓冲。身份键 `u:{userId}` 与 Agent 任务路由均正确（天气走天气、12306 走 12306），串的只是输出事件投递层。完整证据链、机制图与修复方案见 `root-cause-20261122.md`；由此新增 REQ-UTC-12 与 T-G 事故修复组。

---

## 6. 统一方向的技术依据（为什么选单连接真流式）

1. **底层已具备**：next-sdk `AgentModelProvider._chatViaWebMCP` 自 v22 起就是单连接真流式（:1229-1230 注释、:1304-1308 实现），reasoning/content/tool-call 全从 POST 响应流解析。悬浮窗的 `fullStream` 回退路径（useTinyRobotChat.ts:211-215）走的就是它。
2. **双源是历史包袱**：`/events` 回放流最初为"断线重连补发"设计（useTinyRobotChat.ts:145-155 的时序注释），但它把 sessionId 写死、又抢在主显示源位置，成为串号通道。
3. **单源天然隔离**：POST 响应流是"一次请求一条连接"，配合 body 唯一 sid，事件桥/任务归属/取消全链路都能对齐——这正是 v1.5 后端已经准备好的机制。
4. **多端可复制**：app / 小程序只需"生成 sid → POST /mcp 带 sid → 消费响应流"，无需实现 `/events` 长连接与回放状态机。

---

## 7. 已定 / 待核实口径

【已定】
- 统一基线：单连接真流式（useWebmcpChatRuntime 模式）。
- 本轮只补文档，不编码、不跑 cjpm、不跑 pnpm。
- 悬浮窗是主入口、chat 页是辅助入口（用户明确）。

【原 5 项待核实 —— 已由第三方 review §7 全部拍板为"已定"，编码不再以此阻塞】

| # | 原待核实项 | review 拍板决策 | 详细依据 |
|---|---|---|---|
| 0 | S1+S2 是否同轮 | **同轮，升为硬约束（ATOMIC）**：只补 sid 不消双源仍串；只去双源则悬浮窗无显示源 | review §7.0 |
| 1 | 取消是否带 sid | **sid + requestId 双键；notification 不得带 id**；后端优先按 requestId 精确定位单轮，缺失才降级按 sid | review §7.1 |
| 2 | `tools/call` 是否串 | **请求内联返回，禁止广播**；进度走 `notifications/progress` 带 sid + toolCallId；禁止回退用 toolName 作配对键 | review §7.2 |
| 3 | GenUI action 同构 | **本期 OUT OF SCOPE**；未来 action 一律表达为 `tools/call` 或 `notifications/*` 且必带 sid，禁止新增专用通道 | review §7.3 |
| 4 | 断线重连形态 | **POST 主 + `Last-Event-ID` 续传 + 有界缓冲（建议 1000 条/10 分钟）+ 重发复用同一 requestId 幂等**；`/events` 只做续传 | review §7.4 |
| 5 | `fixedSessionId` 时机 | **登录会话级惰性 `crypto.randomUUID()`，登录/登出/切号即重置**，服务端首次绑定 sid→userId，跨用返回 409 | review §7.5 |

> 五项决策已落库到 spec.md / design.md / tasks.md；编码以其为准，不再回到"待核实"状态。review §7 末尾注记：若后续 v1.5 编译回归改变了会话级取消实现，需按其 §7.1 第 4 点复核一次（对应本工程 T-A 前置闸口）。

---

## 8. 红线（全程不可协商）

- 所有 Node 命令在仓库根 `D:\UCT\projects\uctoo` 执行。
- AI 不跑 `cjpm build`；编译由用户独立 cmd 完成并回传日志。
- 仓颉代码（若后续编码）必须用 `cangjie-coder`，先有确定依据再改。
- Vite `dedupe` 只能是 `['vue']`，`@vue/shared` 不得回退加入。
- 不写死后端地址；一律经 `runtime-config` 解析。
- 双轨仓库源码改动须同步（私有开发 ↔ 开源快照）。

---

> 调研自检：两个入口的链路、sessionId 流、SSE 显示源、后端契约、串号根因均已基于源码定位到文件与行号；已明确与四个既有工程的边界关系；用户前置决策已记录。2026-11-22 的真并发事故修正已索引至 `root-cause-20261122.md`。全文无占位符。状态：调研结论已落库；编译闸口已关闭、真并发闸口未关闭。
