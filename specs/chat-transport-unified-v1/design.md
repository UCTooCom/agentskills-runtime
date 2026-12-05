# 聊天入口与传输机制统一 — 技术设计（design.md）

| 项 | 值 |
|---|---|
| 文档 | `design.md` |
| SDD 工程 | `chat-transport-unified-v1` |
| 阶段 | design（v1.8 事故复盘后修订；文档已定，T-G 修复待编码） |
| 日期 | 2026-11-21（v1.8：2026-11-22 事故复盘修订） |
| 上游 | `research.md`（事实基础）、`spec.md`（REQ-UTC-01…12）、`review.md`（拍板决策）、`root-cause-20261122.md`（串号事故复盘） |
| 统一基线 | 单连接真流式（入口 A `useWebmcpChatRuntime` 模式） |

> 本文件定义 HOW 的方向与契约；仓颉改动用 `cangjie-coder`，按"查阅文档 → 检索代码 → 编辑适配 → 写入文件"执行，先取确定依据再改。
>
> **v1.6 修订（据 review.md §5/§7）**：§2.2 D3~D6 由"待核实"转"已定"；§3.2 S2 补 `eventStream.ts:254-255` 处置、S6 定为惰性 UUID；§5 唯一契约补 requestId/contractVersion/Mcp-Session-Id 头优先级/sid 归属/严格模式；§6 待核实项改为 5 项拍板决策；新增会话生命周期与可观测性；§7 回归用例扩展；§9 REQ 映射扩至 11。
>
> **v1.8 修订（据 2026-11-22 真并发事故）**：空 sid 不得回退到全局 `webmcp-default`；已认证请求必须回退到 `u:{userId}`（REQ-UTC-12），固定键仅限未认证请求且受严格模式约束。POST 与 `/events` 必须复用同一个 `deriveSessionKey`，新增 T-G1/G2/G3/G4 与 G-R1~G-R6 回归；详见 `root-cause-20261122.md`。

---

## 1. 设计概述

### 1.1 设计目标

1. 让悬浮窗（主入口）与 chat 页（辅助入口）使用**同一套传输机制**：一次 POST 带唯一 sid、一条响应流承载全部事件。
2. 把后端已有的 `deriveSessionKey` 隔离能力"接通"到主入口——解决 v1.5 后端改了、主入口没送 sid 导致的空转（research §5）。
3. 固化**唯一聊天接口契约**，app / 小程序按契约接入，不重复实现 `/events` 回放状态机。
4. 全程不回退 RBAC 身份隔离（v1.4/v1.5 成果）。

### 1.2 设计原则

| 原则 | 含义 |
|---|---|
| 单源优先 | 一次请求一条流；双源（POST 流 + /events 回放）是串号温床，消除为主显示源 |
| 两键正交 | sessionId 管会话隔离，`u:{userId}` 管身份隔离；互不替代、互不承载 |
| 前端送键、后端认键 | 身份键只从验签 locals 取；会话键由前端生成并随 POST 传递 |
| 基线不改、收敛异端 | 入口 A 作为基线样例保持，悬浮窗向其对齐，降低回归面 |
| 传输与渲染解耦 | 统一的是传输层，TinyRobot / TrChat 渲染器与 GenUI 挂载不重写 |

### 1.3 技术选型

| 层 | 选型 | 说明 |
|---|---|---|
| 前端传输 | fetch POST SSE（单连接真流式） | 入口 A 现用形态，next-sdk v22 已具备 |
| 后端协议 | WebMCP `completion/complete`（JSON-RPC 2.0 over StreamableHTTP） | 唯一聊天接口 |
| 会话隔离键 | 前端生成 sessionId（UUID） | 全链路隔离键 |
| 身份隔离键 | `u:{userId}`（验签 locals） | protocol 分实例 |

---

## 2. 系统架构

### 2.1 目标架构（统一后）

```
                    ┌─────────────────────────────────────────┐
                    │  前端（统一传输机制：单连接真流式）        │
                    │                                         │
  悬浮窗(主) ─┐      │  sid = crypto.randomUUID()（每会话）      │
              ├─→   │  POST /mcp { method:'completion/complete',│
  chat页(辅) ─┘      │    sessionId:sid, params:{sessionId:sid,…}}│
                    │  ← SSE 流：reasoning/content/tool/完成    │
                    └──────────────────┬──────────────────────────┘
                                       │ 唯一聊天接口契约
                    ┌──────────────────▼──────────────────────────┐
                    │  agentskills-runtime（WebMCPController）      │
                    │  deriveSessionKey(body,req) → sid             │
                    │  （空 sid 时兜底 u:{userId}，非全局固定键）    │
                    │  deriveUserKey(req.locals) → u:{userId}       │
                    │  ├ SSE 通道按 sid ─┐                          │
                    │  ├ 事件桥按 sid    ├ 正交，互不替代            │
                    │  ├ 任务归属按 sid  │                          │
                    │  └ protocol 按 u:  ┘                          │
                    └──────────────────┬──────────────────────────┘
                                       │
              ┌────────────────────────┼────────────────────────┐
              ▼                        ▼                        ▼
          web 两入口                app 端                   小程序端
        （同一契约，无分支）      （生成 sid+POST+消费流）  （同 app）
```

### 2.2 现状 → 目标的关键差异

| # | 差异点 | 现状 | 目标 | 落点 |
|---|---|---|---|---|
| D1 | 悬浮窗 POST body 无 sid | AgentModelProvider.ts:1258-1263 | body 顶层 + params 均带 sid | 前端（悬浮窗链路） |
| D2 | 悬浮窗主显示源是 `/events?webmcp-default` | useTinyRobotChat.ts:169/193-204 | 以 POST 响应流为主，去掉固定键回放 | 前端（悬浮窗链路） |
| D3 | 悬浮窗 sessionId 生成时机 | App.vue:37 `uctoo-session-${Date.now()}` 页面级 | 登录会话级惰性 `crypto.randomUUID()`，登录态变更重置 | 前端 App.vue（review §7.5） |
| D4 | 取消动作键 | `cancel.ts` 只带 reason + id，无 sid/requestId（review §7.1） | `notifications/cancelled` 带 sessionId + requestId，不带 id | 前端 cancel.ts + 后端（review §7.1） |
| D5 | 工具回传 | `tools/call` 协议内同步处理，进度走 notifications（review §7.2） | 内联返回，禁止广播；进度带 sid + toolCallId | 前端 + 后端核实（review §7.2） |
| D6 | 后端空 sid → 全局 `webmcp-default` 回退 | WebMCPController.cj:1038、:1161-1207 | 空 sid 时按已认证身份派生 `u:{userId}`；固定键仅限未认证请求；`/events` 与 POST 复用同一派生函数；严格模式可拒绝缺 sid | 后端（cangjie-coder，T-G1/G2/G4） |
| D7 | 前端 `/events` 消费端硬编码 | useTinyRobotChat.ts:169 + eventStream.ts:254-255 两处写死 | 去主显示源 + eventStream.ts 处置（参数化或删） | 前端（A2 漏改点，T-B2） |

---

## 3. 前端收敛设计

### 3.1 基线（入口 A，保持不变）

`views/chat/index.vue` → `useWebmcpChatRuntime` 已实现目标形态：

1. `ensureSession()` 生成唯一 sid（`crypto.randomUUID()`）。
2. POST payload 顶层 + `params.sessionId` 同值（useWebmcpChatRuntime.ts:462/464）。
3. `webmcpSseToCompletions(response, …)` 直接消费响应流（:484）。

**设计决定**：基线样例不动，作为悬浮窗改造的对照与验收基准。

### 3.2 悬浮窗（入口 B）收敛步骤

调用链：`App.vue` → `TinyRemoter`(next-remoter) → `TinyRobotChat.vue` → `useTinyRobotChat` → `CustomAgentModelProvider` → next-sdk `AgentModelProvider._chatViaWebMCP`。

| 步骤 | 动作 | 证据锚点 | 拍板依据 | 本轮状态 |
|---|---|---|---|---|
| S1 | 把 sessionId 注入 `completion/complete` 的 body（顶层 + params），与入口 A 同形 | `AgentModelProvider.ts:1258-1263`（原无该字段） | review §7.0 ATOMIC | ✅ 已编码：`useTinyRobotOption.sessionId` → `CustomAgentModelProvider` 构造第 5 参 → `IAgentModelProviderOption.sessionId` → `AgentModelProvider` 实例字段 → `_chatViaWebMCP` 写 body 顶层 + params，并补 `Mcp-Session-Id` 头 |
| S2 | turn 事件改由 POST 响应流独家提供；`/events` **降级为带外 LRT 通道 + 续传通道**并按 sid 参数化；同步处置 `eventStream.ts` 重连分支写死键 | `useTinyRobotChat.ts`（旧 :169 预连接 / :193-204 主源生成器）、`eventStream.ts:254-255` | review §8（修正版）+ §7.4；A2 漏改点 | ✅ 已编码：见 §3.4 |
| S3 | 取消通知改为 `notifications/cancelled`：移除 `id`，`params` 带 sessionId（requestId 双键待后端 T-C4） | `useTinyRobotChat.ts` `abortRequest` → `@/mcp-servers/chat/cancel` | review §7.1 | ✅ 部分完成：sid 已带、`id` 已移除、Authorization 已补；requestId 待 T-C4 |
| S4 | `tools/call` 结果请求内联返回不广播；进度走 `notifications/progress` 带 sid + toolCallId | 前端 `webmcp/tool-executor.ts:70`（postMessage → App.vue → POST `/tool-result`） | review §7.2 | ✅ 前端无需改动：回传按后端生成的 `callId` 内联定位（`_pendingToolCallManager.handleResult(callId)`），不广播；带 sid 的通道由后端 v1.5 承接 |
| S5 | GenUI action 本期不动（OUT OF SCOPE）；LRT 进度沿用共享契约，渲染不回退 | review §7.3；`useLrtEvent.ts` + `eventStream.ts` 双通道 | review §7.3 + spec REQ-UTC-03.4 | ✅ 已编码：评审卡片继续由 `/events` 带外通道供 LRT；进度卡由 `useLrtEvent` 全局通道供 |
| S6 | `fixedSessionId` 改为登录会话级惰性 `crypto.randomUUID()`，登录/登出/切号重置 | `App.vue:33-37` | review §7.5 | ✅ 已编码：`loginSessionId`（ref）+ `createLoginSessionId()`，watch `userStore.username` 重置 |

> **S1+S2 ATOMIC（review §7.0 硬约束）**：必须同轮、同一验收——前端全目录 `webmcp-default` 零命中；仅后端保留"兼容回退 + 严格模式开关"两处且被配置包裹。
> 编码纪律：S1~S6 均须在 code 步先 grep 到确定依据（既有传参先例 / 同类实现）再改；不得凭印象写 API。

### 3.3 为什么先改悬浮窗的"显示源"而非只补 sid

只补 sid 而不消除 `/events?webmcp-default` 主源，仍会有第二条固定键通道在广播事件——A 的答案仍可能通过回放流串到 B。因此 S1 与 S2 必须**同轮完成**，单源 + 带键才成立（对齐 SDD 契约"破坏性变更双侧同轮"）。

### 3.4 本轮前端落地清单（v1.7 基线 + v1.9 补记 + v1.10 根因修复）

| 文件 | 改动 | 关键点 |
|---|---|---|
| `next-sdk/agent/type.ts` | `IAgentModelProviderOption` 增可选 `sessionId` | 3 个构造点中 2 个不传该字段 → 走原逻辑，不破坏 `useNextAgent` / `useBuiltinMcpServer` |
| `next-sdk/agent/AgentModelProvider.ts` | 构造接收 `sessionId`；`_chatViaWebMCP` 写 body 顶层 + `params.sessionId`，并补 `Mcp-Session-Id` 头 | `_chatViaWebMCP` 只有 1 个调用点，注入点唯一 |
| `next-remoter/.../CustomAgentModelProvider.ts` | 构造增第 5 参 `sessionId`，透传给 `IAgentModelProviderOption` | sid 从宿主下沉到 provider 的必经点 |
| `next-remoter/.../useTinyRobotChat.ts` | ① `useTinyRobotOption` 增 `sessionId`；② **移除 `/events` 主显示源**，turn 改由 POST `fullStream` 独家提供；③ 新增 **LRT 带外通道**（后台生成器 + 局部 `AbortController`，轮末关闭）；④ `abortRequest` 传 sid | 取消双源是本次串号的核心 |
| `next-remoter/.../eventStream.ts` | ① `EventStreamOptions.sessionId` **必填**；② query 改为 `sessionId=<sid>`（删除固定键字面量）；③ 新增 `lrtOnly` 模式：只透传 `lrt_event`，不翻译 turn 事件、不视作终态 | turn 事件翻译 `serverEventToChunks` 保留，供 POST 断线后续传（T-C8） |
| `next-remoter/.../TinyRobotChat.vue` | 把 `props.sessionId` 传入 `useTinyRobotChat` | 打通宿主 → composable → provider 的 sid 链 |
| `mcp-servers/chat/cancel.ts` | 增 `sessionId` 参数；移除 JSON-RPC `id`；补 `Authorization` 头 | 定向取消 + 与其余请求同一鉴权约定 |
| `App.vue` | `fixedSessionId` → `loginSessionId`（ref，`crypto.randomUUID()` 惰性生成）；watch `userStore.username` 重置；`addLrtSession` 与 `:session-id` 用同一 sid | LRT 订阅与 POST 运行必须落在同一会话键 |

**v1.9 补记（本轮新增，共 5 处）**

| 文件 | 改动 | 关键点 |
|---|---|---|
| `next-sdk/agent/AgentModelProvider.ts` | ① 导出 `SID_CONTRACT_VERSION = 'chat-transport-unified-v1@v1.9'` 并挂 `globalThis.__WEBMCP_SID_CONTRACT__`；② 新增 `assertSessionId(sid, source)`：开发态 **throw**、生产态 **error + `X-Session-Missing` 响应头**；③ fetch 请求头补 `Mcp-Session-Id` | 契约标记是 **C0 取证抓手** —— 评审"前端实际跑旧包"的结论与代码事实（alias 已存在）冲突，改由运行时标记判定"bundle 是否含本轮修复"，比看构建日志更可靠 |
| `next-remoter/.../useTinyRobotChat.ts` | 挂载即断言 sid；sid 为空时 `console.error` 明确提示"最坏同用户级共享"风险 | 把"静默降级为全局共享"变成**显式可见的失败**，避免运维层面查不到 |
| `next-remoter/.../useWebmcpChatRuntime.ts` | ① 打契约标记；② `postJsonRpc` / `responseProvider` 两处 fetch 补 `Mcp-Session-Id` 头；③ `ensureSession()` 降级串由**固定串**改为 `webmcp-${Date.now()}-${Math.random().toString(36).slice(2,10)}` | 降级串随机化：固定降级串会在同一天被两个用户撞上 —— 那正是 D1 的形态，只是把窗口从"必然"缩到"极低" |
| `App.vue` | 启动日志打印 sid **前 8 位** + 契约标记；登录态变更时打印新 sid | 打印前 8 位而非全量：足以区分两个 sid，又不把完整会话键写进日志 |
| `mcp-servers/chat/cancel.ts` | 缺 sid 时 WARN；请求头补 `Mcp-Session-Id` | 取消不带 sid 会让后端 `deriveSessionKey` 回退固定键，反把 protocol 的 sessionId 改写成固定值 → 污染隔离（见下方取舍 4） |

**v1.9 前端取舍（2 条）**

1. **断言用"开发态 throw / 生产态 error + 响应头"两档**：生产态直接 throw 会让白屏（用户连降级聊天都用不了），代价远大于收益；改为 `console.error` + `X-Session-Missing` 响应头，既留证据又不阻断可用性。
2. **降级串只随机化、不强制拉黑**：前端无法知道后端是否已升级、也无法强制用户重新登录。把"必然撞车"降为"极低概率撞车"，同时保留后端 `u:{userId}` 身份派生与严格模式闸口作为最终防线 —— **前端不是安全边界，后端才是**。

**v1.10 根因修复（编译后实测失败，2026-11-22）**

用户回传 T-G/T-H 编译通过后，两账号经两入口聊天**均报「会话隔离键 sessionId 为空」**。
根因确定：`AgentModelProvider._chatViaWebMCP` 在 `ReadableStream.start` 回调内读 `this.sessionId`，
而 `start` 是对象方法简写、其 `this` 由 Streams 规范绑定为 **underlying source 对象**（`{ start }` 本身），
**不是 provider 实例** → `this.sessionId` 恒 `undefined` → sid 恒空，与宿主传值无关。

| 文件 | 改动 | 关键点 |
|---|---|---|
| `next-sdk/agent/AgentModelProvider.ts` | `_chatViaWebMCP` 方法开头加 `const self = this`；流内 `this.sessionId` → `self.sessionId` | 同文件 `_chatReActStream`（:937）早有同样处理并在 start 内用 `self._buildMessagesForModel` / `self.responseMessages`（:983/1034/1047/1080/1162）—— 本方法此前遗漏。同族全域扫描仅 2 处 `async start(controller)`，另一处已用 `self`，无遗漏 |

**设计教训（写入红线）**：`ReadableStream` 的 `start` / `pull` / `cancel` 回调内的 `this`
不是宿主类实例。凡在流回调中访问类成员，**必须**在回调外 `const self = this` 再引用。
本次缺陷静默期正是 2026-11-22 串号事故的直接成因（空 sid → 后端回退固定键），
v1.9 的 `assertSessionId` 把它从隐性串号暴露成显性错误，才得以定位。

**已知次生缺陷（v1.10 未改，回归中观察）**：`App.vue` 登录态变化时换新 `loginSessionId`，
但 `useTinyRobotChat.ts:55` 的 `chatSessionId` 是 setup 期快照、无 watch 回写 →
悬浮窗 provider 的 sid 可能停留在登录前值，与 `App.vue:640 addLrtSession` 的 sid 不一致。
不影响本次空 sid 报错（快照非空），故不在 v1.10 修复范围；若 C5/C6 出现 LRT 归位异常再修。

**关键实现取舍（3 条）**

1. **LRT 带外通道必须独立于 responseProvider**：`/events` 生成器若在 responseProvider 内 `yield*`，会阻塞 POST `fullStream` 的消费（生成器只在终态才结束）。故用独立 `AbortController` 在后台启动，轮末 `finally` 中 abort 关闭——既不阻塞 turn 显示，也不残留连接。
2. **为什么不做「POST 失败回退 /events」**：双源同轮会重复渲染，且旧回退路径正是串号通道之一。断线续传能力保留在 `eventStream.ts`（`serverEventToChunks` + `lastEventId`），待后端提供有界缓冲与 `resync_required` 后接入（design §7.4 / tasks T-C8）。
3. **sid 缺失时宁可不订阅**：`useTinyRobotChat` 拿不到 sid 时跳过 `/events` 订阅并告警，而不是退回任何固定会话键——固定键会让多用户共用同一条通道。
4. **取消必须带 sid（不只是为了定向）**：后端 `dispatchNotificationToSession`（`WebMCPController.cj:295-307`）拿到的是 `protocolKey = u:{userId}` 定位的 protocol 实例，随后执行 `_initProtocolInfrastructure(p, sessionId, userId)` → `protocol.setSessionInfo(sessionId, …)`。**若前端取消通知不带 sid，`deriveSessionKey` 会回退到固定键，把 protocol 的 sessionId 改写成那个固定值——反而污染会话隔离。** 前端带上 sid 正好规避该问题。
   > 遗留：取消目前仍是**用户级 protocol 实例**粒度（同一用户的多个会话共用一个实例，取消任一个即停该实例）。按轮精确取消需后端引入 `requestId` 双键并把 cancelFlags 改为按轮记录/清除（T-C4）。

**未做项（留待后端轮 T-C）**

- `Mcp-Session-Id` 头优先级与身份派生兜底：前端已带头，但 2026-11-22 实测运行期 sid 仍为空；后端需把头优先级与"空 sid → `u:{userId}`"一并落到 `deriveSessionKey`（`WebMCPController.cj:1161-1207`，T-G1 并入原 T-C1）。
- 取消的 `requestId` 精确定位：前端已带 sid；`requestId` 双键与按轮 cancelFlags 需后端改造（T-C4）。
- sid → userId 归属校验（跨用户复用返回 409）：服务端侧（T-C5）。

---

## 4. 后端契约设计

### 4.1 隔离键规则（保持并接通）

| 键 | 来源 | 用途 | 不得混用 |
|---|---|---|---|
| `sessionId` | 前端 POST body 顶层 / params | SSE 通道、事件桥槽、任务归属、取消通知 | 不承载身份 |
| `u:{userId}` | `req.locals["userId"]`（验签后） | protocol 实例分实例、菜单注入 | 不采信客户端自报 |

后端现状已具备（research §4）：`deriveSessionKey`（WebMCPController.cj:1161-1207）、事件桥按 sid 分槽、`activeTasks` 键带 sid、`dispatchNotificationToSession` 带 sessionId。**设计决定**：不重写这些逻辑，只在 code 步核实其与统一契约的每处连接点（尤其 D6 `/events` 按 sid 隔离）。

**2026-11-22 事故修正**：只"接通按 sid 隔离"仍不够——当客户端 sid 为空时，`deriveSessionKey` 会回退全局常量 `webmcp-default`，两个不同用户的请求因此落到同一个事件桥槽与回放缓冲。这里必须补一层**身份派生兜底**（REQ-UTC-12）：已认证身份下隔离键最低退化为 `u:{userId}`，只允许同一用户内共享，绝不跨用户；全局固定键仅留给未认证请求，并被严格模式约束。

**v1.9 复测补充（实现未落地）**：2026-11-22 13:36 日志 14177 的 POST body 为 `"sessionId":""`，14155/14334 两次 hijack 均落到 `webmcp-default`，证明上述兜底尚未写入运行代码。落地顺序固定为：body 顶层 → `Mcp-Session-Id` 头 → params → query → `u:{userId}` →（仅未认证）`webmcp-default`；兜底触发时 WARN 输出 `requestId / sidSource / userIdHash`；严格模式下已认证空 sid 直接 400 `MISSING_SESSION_ID`。

**v1.9 编码落地（已写入代码，待编译 + 待回归）**：上述派生规则已在 `WebMCPController.cj` 落地为
`deriveSessionKeyDetailed(body, req): (String, String)`（六级按序命中即返回）+ `resolveSessionKey(body, req): (String, Bool)`（解析 + 兜底可观测）。
来源用常量 `SID_SOURCE_BODY / HEADER / PARAMS / QUERY / IDENTITY / FALLBACK` 标记，
兜底（落到 `identity`/`fallback`）即判定"客户端未提供 sid"并打 WARN。
⚠️ **可观测口径修正**：WARN 输出的是**脱敏** `userIdHash`（`raw.hashCode()`），**不是** userId 本身 ——
隔离键推导依赖 userId，把它写进日志等于给日志加一把身份泄漏面。WARN 里的 `sidSource` 已足够定位"到底是谁没传 sid"。
严格模式开关为环境变量 `WEBMCP_STRICT_SESSION`（识别 `1/true/on/yes`，大小写与首尾空白容错），
缺 sid 时返回 400 + `{"error":"MISSING_SESSION_ID"}`。
旧 `deriveSessionKey(body, req)` 已删除（避免 unused private 警告）。
`/events` 端点 `handleEventsReplay` 同步改调 `resolveSessionKey("", req)`，**删除原 `?? "webmcp-default"`**，
使 POST 与回放落到**同一函数、同一键**。

### 4.4 会话历史分区（REQ-UTC-13，2026-11-22 复测 D2）

- 问题：`CheckpointManager.saveCheckpoint` 只写 `agentId`，`loadLatestCheckpoint(agentId)` 只按 `agent_id` 取最新一条 → 同一 Agent 的所有用户共享"最近一轮"上下文；从下一轮起 B 会把 A 的消息/工具结果载入。本轮请求体开局未含对方历史，故 D2 非本轮直接成因（本轮混合来自 4.1 同槽广播），但必须与 D1 同批关闭，否则下一轮必现。
- 方案（不新增 DDL）：写 checkpoint 时 `po.taskId = sessionId`、`create(po, userId)`（现实现把 agentId 当 creator 传入，需改为 userId）；读取时 `agent_id + task_id`（并校验 `creator`）取最新；`sessionId` 为空则跳过加载并 WARN，禁止回退到"该 agent 最新一条"。
- 旧数据：`task_id` 为空的存量行不参与新会话上下文，仅保留审计；迁移不做破坏性删除。
- 调用点：`WebMCPProtocol.cj:1922-1939`（流式）与 `:1644-1666`（非流式）同步传入 `_sessionId/_userId`。

**v1.9 编码落地（已写入代码）**：`CheckpointManager` 增 5 参 `saveCheckpoint(agentId, execution, taskId, sessionId, userId)`
与 3 参 `loadLatestCheckpoint(agentId, sessionId, userId)`；两者共用私有 `saveCheckpointInternal`。
分区列复用 `agent_contexts.task_id`（← sessionId）与 `agent_contexts.creator`（← userId），
**零 DDL 变更** —— `create()` 只在 creator 为空时才填 creatorId，故显式写死后不会被覆盖。
读取过滤条件为 `agent_id = X AND task_id = sid`，再对 `creator` 做**二次校验**（不一致 → 拒绝加载，返回 None）。
另加 `isSafePartitionKey(raw)` 字节级白名单（`0-9 A-Z a-z - _ . :`）：
sid 来自客户端且会被拼进 SQL 的 WHERE 子句，不做白名单即构成注入面；含非法字符一律**跳过**（fail-closed），不做"清洗后继续"。
⚠️ **保留 1 参旧版 `loadLatestCheckpoint(agentId)` 与 3 参 `saveCheckpoint`**：
`lrt_host_executor.cj:314`、`agent_persistence_event_handler.cj:151`、`AgentExecutionExecutor.cj:116` 仍在调用 1 参版
（它们用 taskId 表达自己的归集维度，与聊天链路语义不同）。删除会破坏编译。
**聊天链路禁止调用 1 参版**，已在方法注释中写明。

🔴 **v1.13 加固（sort 参数，2026-11-22 23:26 日志核验发现）**：上述分区读写**逻辑本身正确**，但 3 处 `getListWithFilter(...)` 的 sort 参数误用 SQL 风格 `"created_at DESC"`。该 API 的 sort 走 `RequestParserService.parseSort`（只认 Prisma 风格 `-field` 表降序），SQL 风格串被当成**字段名**，经 `buildOrderByClause` 拼成 `created_at DESC ASC` 非法 SQL → `getListWithFilter` 的 `catch` 静默返回空列表 → `loadLatestCheckpoint` 恒得 None → 服务端 `loaded` 日志**从未出现**（C6 正向证据一直缺失的真因，非测法问题）。已改为 `"-created_at"`（:128/:164/:226）并加根因注释。
**教训**：本工程所有 `getListWithFilter` 调用，sort 只接受 `""`（默认 `created_at DESC`）或 `"-field"`；写 SQL 风格排序串不会编译报错、只会运行时静默丢数据。
**待人工重编 runtime 后验证**：`loaded N historical messages`（N>0）须出现。证据链见 `test-report.md §12`。

### 4.5 同槽并发保护（2026-11-22 复测 D3）

- `SSEEventBridge.initialize(sid)` 若检测到同 sid 仍有未完成 run，拒绝覆盖（返回冲突或内部计数键改 `sid|requestId`），避免思考链 `stepCount` / `toolCallSeq` 交叉。
- `clear` 增加 `requestId`，只清本轮，避免先完成的一轮把并发中的另一轮槽删掉。
- `cancelAgent` 增加 `requestId` 定向，避免 A 的"停止"取消 B 的 run。

**v1.9 编码落地（已写入代码）**：

| 机制 | 实现 |
|---|---|
| 在途登记 | `SSEEventBridge` 增 `_activeRuns: HashMap<String, String>`（sessionId → 在途 requestId）与 `_activeRunStarts: HashMap<String, Int64>`（起始毫秒时间戳） |
| 同槽拒绝覆盖 | `initialize` 检测到同 sid 已有在途运行 → **不覆盖**连接管理器、**不重置** reasoning/toolCall 计数，只打 ERROR 暴露冲突。计数归零会让在途那轮的 step id 重新从 0 开始 → 前端据此切错轮次 → 两轮思维链混排（D3 的放大器） |
| 定向清理 | `clear(sessionId, requestId!)`：归属不符 → **不删**（修掉"先完成的一轮删掉后一轮的槽"，事故日志 14846 的直接成因） |
| 陈旧占用接管 | 在途超过 `STALE_RUN_THRESHOLD_MS`（30 分钟 ≈ ReAct 单轮 15 分钟上限的两倍余量）→ 判定上一轮早已失联（异常退出 / 连接被掐），允许本次接管并清零旧计数，**避免该 sid 被永久焊死** |
| 释放路径收敛 | 同步 / 流式两条路径的分槽释放统一收敛到 `finally`：正常结束、异常降级、**以及非 `Exception` 的 `Error` 直接逃逸**，分槽一定被释放。progress 定时器同样在 `finally` 里停 —— 异常路径上它位于 `agent.chat` 之后，走不到后面的 `store(true)`，会让后台协程每 15s 永久空转推送 |
| LRT 早退泄漏 | 流式路径的长程任务早退分支原本在 `initialize` 之后直接 `return`，跳过末尾 `clear` → 该 sid 永久被标记为"有在途运行"，后续同槽请求全被误判并发冲突。已在早退前补 `clear` + `stopProgress.store(true)` |

**顺带修正的既有缺陷**：`WebMCPProtocol.cj` 原 `catch (e: Error)` **捕不到任何业务异常** ——
仓颉里 `Error` 与 `Exception` 是**平行基类**（各自 `<: ToString`），而 `agent.chat` 抛出的是 `Exception` 子类
（`ModelException` / `ToolException` / `AgentCancelException`）。后果：模型一报错，异常直接逃出 `handleCompletionComplete`。
已改为 `catch (e: Exception)`。**教训**：仓颉里 `catch (e: Error)` 不是"兜底一切"，写 catch 必须先确认目标异常的继承链。


### 4.2 `/events` 端点定位（降级：带外 LRT + 续传）

- 目标定位：**带外 LRT 通道 + 断线续传**，**不再承担 turn 主显示**（review §8 修正版）。
- 前端已参数化：`eventStream.ts` 的 query 一律带真实 sid，固定会话键字面量已从前端清零（`webmcp-default` 零命中）。
- 后端待办（T-G2 并入原 T-C）：`WebMCPController.cj:1038` 的 `?? "webmcp-default"` 必须改为复用 T-G1 的同一 `deriveSessionKey`，使 POST 真流式与 `/events` 续传落到同一隔离键；已认证空 sid 落到 `u:{userId}`，未认证才可用固定键；再加 sid 归属校验（跨用户订阅返回 409，T-C5）。
  > **v1.9 编码落地**：前两项已完成 —— `handleEventsReplay` 已删除 `?? "webmcp-default"`，改调 `resolveSessionKey("", req)`，与 POST **同函数同键**。sid 归属校验（409）仍待 T-C5。
- 保留 turn 事件翻译（`serverEventToChunks`）作为续传路径，待有界缓冲（`resync_required`）就绪后启用（T-C8）。

### 4.3 取消与工具回传

- 取消：`dispatchNotificationToSession(body, userId, protocolKey, sessionId)` 已带 sessionId；需验证悬浮窗取消链路送出的 sid 与之一致（D4）。
- 工具回传：`tools/call` 结果须带 sid 才能正确归位（D5）；这是上一轮 test-report 标注的遗留风险，本轮纳入统一契约验收。

---

## 5. 唯一聊天接口契约（面向 web / app / 小程序）

> 本节是本次统一的核心交付物。端开发者只需按本节实现即可对话，无需了解 `/events` 或多入口差异。

### 5.1 接口

| 项 | 值 |
|---|---|
| 方法 | POST |
| 路径 | `/api/v1/uctoo/webmcp/mcp` |
| 协议 | JSON-RPC 2.0（StreamableHTTP 风格） |
| method | `completion/complete` |
| 鉴权 | `Authorization: Bearer <accessToken>`（与其他 web 请求一致） |
| 会话头 | `Mcp-Session-Id: <sid>`（可选，多端 MCP SDK 常用；优先级见 5.2） |
| 响应 | `text/event-stream`（单连接真流式） |

### 5.2 请求体（统一形态）

```json
{
  "jsonrpc": "2.0",
  "id": "<requestId：本轮唯一，取消与幂等均据此定向>",
  "method": "completion/complete",
  "sessionId": "<客户端生成的唯一 sid>",
  "contractVersion": "1.0",
  "params": {
    "sessionId": "<与顶层同值>",
    "model": "<channel>:<modelId>",
    "stream": true,
    "messages": [
      { "role": "system", "content": "<按端侧 GenUI 档位构造>" },
      { "role": "user", "content": "..." }
    ]
  }
}
```

约束：
- **sid 取值优先级**：body 顶层 `sessionId` > `Mcp-Session-Id` 头 > `params.sessionId` > query > **已认证身份派生 `u:{userId}`** >（仅未认证、严格模式关时）`webmcp-default` 回退并告警（G3/G5、REQ-UTC-12）。前四级为空且身份已认证时，禁止使用全局固定键。
- JSON-RPC `id` 即 `requestId`；同 requestId 重发须幂等（返回同一结果或 409，不重复执行工具）。
- `contractVersion` 可选，供多端弃用策略（G9）；`model` 必须 `<channel>:<modelId>`，通道来自目录接口。
- 身份由后端从 JWT 解析，**请求体带 userId 一律不采信**；sid 首次使用绑定 `(sid→userId)`，跨用 409（G4）。

### 5.3 响应流事件

| 事件 | 含义 | 隔离要求 |
|---|---|---|
| `reasoning-start` / `reasoning-delta` / `reasoning-end` | 思维链增量 | 只推本 sid 连接，带 requestId |
| `response.output_text.delta` | 正文增量 | 同上 |
| `tool-call-start` / `tool-call-end` | 工具生命周期（toolCallId / step） | 同上；配对键为 sid+toolCallId，禁止用 toolName |
| `notifications/progress` | 工具异步进度 | 必带 sid + toolCallId；不广播 |
| `lrt_event` | 长程任务控制（review_required 等） | 只推本 sid |
| `response.completed` | 本轮完成 | 只推本 sid，带 requestId |
| `response.failed` | 错误 | 同上；带可重试标志 + 错误码枚举（G10） |
| `resync_required` | 缓冲溢出，需刷新会话 | 同上 |

> `tools/call` 的 result/error **只走 POST 响应内联返回**，不进入任何广播 / 全局 SSE 通道（review §7.2）。

### 5.4 取消（review §7.1）

```json
{ "jsonrpc": "2.0", "method": "notifications/cancelled",
  "params": { "sessionId": "<sid>", "requestId": "<在途 completion 的 id>", "reason": "..." } }
```

- notification **不得带 `id`**（JSON-RPC 2.0：通知无 id，也不回响应）；现 `cancel.ts:35-40` 的 `id: Date.now()%1000000` 是 bug，须移除。
- 后端优先级：**按 `(sessionId, requestId)` 精确定位单轮**；requestId 缺失时才降级按 sessionId 取消整会话（仅兼容期）。
- 取消标志按 `(sid, requestId)` 记录，轮次结束即清除（v1.5 现状是会话级 cancelFlags，是 G1 根源，须改）。

### 5.5 最小接入步骤（app / 小程序）

1. 用户登录拿到 accessToken（与 web 同源鉴权）。
2. 每会话生成唯一 sid（`crypto.randomUUID()`，登录态变更重置）。
3. 按 §5.2 组装 body，`fetch` POST 到 `/mcp`，带 `Authorization` + `Mcp-Session-Id` 头。
4. 按 §5.3 逐事件消费响应流，按 `sessionId` + `requestId` 归位本会话本轮。
5. 断线时用最后 eventId 走 `GET /events?sessionId=<sid>&lastEventId=<id>` 续传（REQ-UTC-07）。
6. 需要取消时按 §5.4 发送带 `sessionId` + `requestId` 的 `notifications/cancelled`（无 id）。

> app / 小程序**不需要**：MCP transport 握手、多入口适配分支、`webmcp-default` 固定键概念。`/events` 仅用于续传，不是主显示。

### 5.6 兼容性边界（REQ-UTC-11 / REQ-UTC-12）

- **已认证请求的兜底键（REQ-UTC-12）**：前四级 sid 来源均为空时，服务端必须用 `u:{userId}` 作为隔离键并打 WARN；不得使用任何跨用户共享的全局常量。该兜底只保证"同用户内共享、不跨用户"，不能替代客户端生成登录会话级 sid。
- `webmcp-default` 回退仅限**未认证请求**与旧客户端兼容路径，受严格模式开关约束：可配"缺 sid → 400 + 告警计数"，兼容期默认可关并设 sunset 日期。
- POST 真流式、`/events` 续传、取消通知、事件桥分槽必须复用同一 `deriveSessionKey` 结果，避免"POST 用 sid、回放用固定键"的错配（T-G2）。
- sid 归属服务端强制（REQ-UTC-10）：首次绑定 `(sid→userId)`，POST / 通知 / `/events` 续传均校验，跨用 409。
- 本契约为唯一对话主链路；`tools/list`、`initialize` 等 MCP 方法不受影响，仍按既有协议。

---

## 6. 五项拍板决策的设计落地（review §7，原待核实项）

| # | 原待核实项 | 拍板决策 | 设计落点 | 验收 |
|---|---|---|---|---|
| 0 | S1+S2 是否同轮 | **同轮硬约束 ATOMIC** | §3.2 S1+S2 | 前端 `webmcp-default` 零命中 |
| 1 | 取消是否带 sid | sid + requestId 双键、notification 无 id、按轮清除 | §5.4、§3.2 S3 | 同会话两轮独立取消 |
| 2 | tools/call 是否串 | 请求内联返回、禁止广播、进度带 sid+toolCallId | §5.3、§3.2 S4 | 同名工具并发不互换 |
| 3 | GenUI action 同构 | 本期 OUT OF SCOPE；未来只走 tools/call / notifications，禁专用通道 | §3.2 S5、spec 5.3.3 | 无专用通道、无硬编码键 |
| 4 | 断线重连形态 | POST 主 + Last-Event-ID 续传 + 有界缓冲 + requestId 幂等 | §5.6、§7.5 | 续传不重复执行 |
| 5 | fixedSessionId 时机 | 登录会话级惰性 UUID，登录态变更重置，服务端绑定校验 | §3.2 S6、§5.2 | A/B 切换 sid 不同、跨用 409 |

> 五项已由 review 基于工作区源码实测拍板，编码直接执行；不再写"待核实"。A3（v1.5 编译）闸口已于 2026-11-22 关闭；但真并发实测暴露空 sid + 全局固定键回退，新增 REQ-UTC-12 / T-G 为 P0，五项拍板结论不变。

## 6.1 会话生命周期与可观测性（review G7/G8）

- **生命周期**：sid 与已认证登录会话绑定；登录/登出/切号重置。建议 sid TTL、单用户最大并发会话数、孤儿会话/任务清理列为 backlog（本期不强制实现，避免扩大改动面）。
- **有界缓冲**：每 sid 保留有界事件缓冲（建议 1000 条 / 10 分钟，可配）；支撑 `Last-Event-ID` 续传，超限返回 `resync_required`（REQ-UTC-07.4）。
- **可观测性**：`requestId` / `traceId` 贯穿日志与流事件（G8）；建议采集 TTFT、完成率、缺 sid 率、sid 归属冲突数（409）、严格模式拦截数。这四项先做日志埋点，指标聚合可进 backlog。
- **错误分类（G10）**：`response.failed` 带可重试标志 + 错误码枚举（如 `auth_expired` / `resync_required` / `session_conflict` / `internal`）。
- **契约版本（G9）**：`contractVersion` 随请求上报，服务端据此选择兼容策略，避免多端硬编码。

---

## 7. 回归与验收设计

### 7.1 真并发回归（REQ-UTC-05）

- 用例来源：`agent-rbac-delegation-v1/test-report.md §3D`（demo/test1 几乎同时发不同问题）。
- 断言：① A 只收 A 答案；② B 只收 B 答案；③ 两 task 各自 created→completed；④ 上下文不交叉；⑤ 取消只命中本会话。

### 7.2 双入口一致性回归（REQ-UTC-01/03）

- 同一问题分别在悬浮窗与 chat 页各问一次 → 答案形态、GenUI 卡片、工具卡片一致。
- 两入口均抓取请求 → body 都带 sid、均无写死 `webmcp-default` 主订阅。

### 7.3 身份不回退回归（REQ-UTC-06）

- 复用 agent-rbac-delegation-v1 既有串行切换 / 多浏览器在场用例。

### 7.4 多端契约可接入性（REQ-UTC-04）

- 按 §5.5 写一份最小示例（伪代码或脚本），验证三轮对话 + 一次取消可闭环。

### 7.5 契约专项用例（review §7 / G1-G4，T-F 组）

- **同会话两轮独立取消（G1）**：同一 sid 连发两条 completion，取消其中一条 requestId → 另一条继续产出；取消标志按轮清除。
- **同名工具并发不互换（G2/§7.2）**：A/B 同时 `tools/call` 同名工具 → 结果内联各归其主、进度不串流。
- **重发幂等（G2/§7.4）**：同 requestId 重发 POST 两次 → 工具只执行一次，第二次返回同一结果或 409。
- **Last-Event-ID 续传（§7.4）**：断线后带 lastEventId 续传 → 只回放本 sid 未读事件、不丢不串。
- **sid 归属越权（G4）**：用 A 的 sid 以 B 身份 POST / 订阅 `/events?sessionId=A` → 409，拿不到 A 的事件。
- **有界缓冲溢出（§7.4）**：制造超过缓冲上限的事件 → 返回 `resync_required`，前端提示刷新。
- **严格模式（G5）**：开严格模式发无 sid 请求 → 400 + 告警；兼容模式发无 sid → 可用且有计数。
- **登录态切换（§7.5）**：同一浏览器先后登录 A、B → sid 不同；切号后旧 sid 失效。

---

## 8. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| 悬浮窗去掉 `/events` 主源后断线体验下降 | 韧性降级 | REQ-UTC-07 已定 Last-Event-ID 续传；`eventStream.ts` 参数化保留为续传器 |
| 取消 / 工具回传不带 sid | 并发仍串 | REQ-UTC-03 已定双键 / 内联回传；§7.5 专项用例验证 |
| `fixedSessionId` 页面级生成导致多会话同 sid | 会话隔离弱化 | REQ-UTC-01.4 已定惰性 UUID + 登录态重置 + 服务端绑定 |
| **空 sid → `webmcp-default` 塌缩（2026-11-22 实测）** | 两用户事件写进同一事件桥槽，跨用户串号 | REQ-UTC-12：已认证请求兜底 `u:{userId}`；POST/`/events` 同派生函数；T-G3 前端堵空 sid；T-G4 严格模式；G-R1~G-R6 回归 |
| v1.5 编译闸口（A3） | 曾为 T-C 前置依赖 | ✅ 2026-11-22 用户回传编译通过；该闸口已关闭，但不替代并发闸口 |
| **eventStream.ts 漏改（A2）** | 双源固定键未真正消除 | T-B2 明确处置 :254-255；ATOMIC 验收前端零命中 |
| 改动触碰 v1.4/v1.5 已验证逻辑 | 回归风险 | 只核实连接点、不重写；复用既有回归用例 |
| 仓颉改动缺确定依据 | 编译失败 | code 步用 `cangjie-coder`，先 grep 同族 API；不跑 cjpm |

---

## 9. REQ → 设计映射

| REQ | 设计落点 |
|---|---|
| REQ-UTC-01 | §3.1/§3.2/§3.3（两入口收敛、双源消除）、§3.2 S6（惰性 UUID） |
| REQ-UTC-02 | §4.1（两键正交）、§5.2（sid 优先级）、§3.2 S1+S2 ATOMIC |
| REQ-UTC-03 | §3.2 S3-S5、§5.3（事件）、§5.4（取消双键）、§7.2/§7.5 |
| REQ-UTC-04 | §5 全节（唯一契约 + 多端最小接入） |
| REQ-UTC-05 | §7.1、§4.1 |
| REQ-UTC-06 | §4.1、§5.2/§5.4（身份不混）、§7.3 |
| REQ-UTC-07 | §6/§6.1（续传、缓冲、幂等）、§4.2、§7.5 |
| REQ-UTC-08 | §1 头口径、§8（AI 不跑 cjpm/pnpm） |
| REQ-UTC-09 | §8 风险表、§7.3 |
| REQ-UTC-10 | §5.2（sid 归属绑定）、§5.6、§6.1、§7.5 |
| REQ-UTC-11 | §5.6（严格模式 + sunset）、§7.5 |
| **REQ-UTC-12** | **§4.1（身份派生兜底）、§4.2（`/events` 复用派生函数）、§5.2（sid 优先级）、§5.6（禁全局固定键）、§8（事故风险）、`root-cause-20261122.md`** |

---

> 设计自检：目标架构 / 现状差异 / 前端收敛步骤（含 eventStream.ts A2 处置）/ 后端契约（含空 sid 身份派生兜底）/ 唯一接口契约（含 requestId/contractVersion/Mcp-Session-Id/取消双键/sid 归属/严格模式）/ 五项拍板决策落地 / 会话生命周期与可观测性 / 回归设计（含契约专项用例）/ 风险 / REQ-UTC-01…12 映射齐全；仓颉用 cangjie-coder、不跑 cjpm。全文无占位符。状态：文档已定；T-A/T-B 已完成，T-G 事故修复待编码，P0 并发闸口未关闭。
