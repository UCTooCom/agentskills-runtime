# 聊天入口与传输机制统一 — 需求规格说明书（spec.md）

| 项 | 值 |
|---|---|
| 文档 | `spec.md` |
| SDD 工程 | `chat-transport-unified-v1` |
| 关联 research | `research.md`（同目录，只读调研结论，本步直接采信） |
| 阶段 | spec（v1.8 事故复盘后修订；文档已定，T-G 修复待编码） |
| 日期 | 2026-11-21（v1.8：2026-11-22 事故复盘修订） |
| 需求编号空间 | `REQ-UTC-01` … `REQ-UTC-13`（固定编号，design/tasks 逐条引用；v1.6 新增 10/11，v1.8 新增 12，v1.9 新增 13） |
| 遵循模板 | `skills/sdd/templates/spec_template.md` + `ears-format.md` |

> **v1.6 修订（据 review.md §5/§7）**：REQ-UTC-03 取消改为按 `requestId` 定向、`sessionId` 分区（G1）；新增 REQ-UTC-10（sid 归属服务端强制校验，G4）、REQ-UTC-11（严格模式 + `webmcp-default` sunset，G5）；REQ-UTC-02/04 标 `ATOMIC`；GenUI action 标 `OUT OF SCOPE`；原 5 项"待核实"全部转"已定"。
>
> **v1.8 修订（据 2026-11-22 真并发事故）**：新增 REQ-UTC-12——空 sid 的隔离键必须由已认证身份派生 `u:{userId}`，禁止全局固定键 `webmcp-default`；POST 与 `/events` 必须复用同一派生结果。证据与机制见 `root-cause-20261122.md`。
> **v1.9 修订（据 2026-11-22 13:36 编译后复测事故）**：REQ-UTC-12 **实现未落地**（`deriveSessionKey` 仍回退 `webmcp-default`），且发现第二层缺陷——会话历史 checkpoint 仅按 `agentId` 存取，导致跨用户上下文混合。新增 REQ-UTC-13（历史按 userId+sessionId 分区）；验收口径改为"运行期抓包 + 日志键一致"，编译通过不作为证据。详见 `review.md §9`。
>
> **v1.9 编码落地补记**：REQ-UTC-12 / REQ-UTC-13 的**条款不变**（需求定义本就是对的，失效的是实现）。
> 本轮已按条款完成编码：后端六级派生 + 严格模式 400 + `/events` 同键（T-G1/G2/G4）、
> 历史零 DDL 分区（T-H1）、同槽并发保护与定向清理（T-H2）、前端空 sid 硬断言（T-H3）。
> 实现明细见 `test-report.md §7`，人工验证清单见 `test-report.md §8`。
> ⚠️ **状态仍是"待编译 + 待回归"** —— 编码完成不等于验收通过，P0 并发闸口未关闭。
>
> **v1.10 补记（编译后实测失败）**：用户回传 T-G/T-H 编译通过后，两账号经两入口聊天均报「会话隔离键 sessionId 为空」。根因是前端 `AgentModelProvider._chatViaWebMCP` 的 `ReadableStream.start` 内 `this` 绑定到流源对象而非 provider 实例，`this.sessionId` 恒空 —— **REQ-UTC-12「两入口 POST 必须带非空且互异的 sid」的验收在 v1.9 从未真正通过**（断言此前不存在，空 sid 静默串号）。已修 v1.10（方法开头 `const self = this`，流内改 `self.sessionId`），明细见 `test-report.md §9`。

> **v1.11 复测补记**：用户重新构建后实测，**核心串号场景 C3 通过**（demo 收到电影上映、test1 收到北京天气，并发无交叉）。REQ-UTC-12 的核心目标（多用户并发隔离）已达成。
>
> **v1.13 补记（C7 通过 + C6 真根因修复）**：用户新增测试——demo 经 chat 页、test1 经悬浮窗继续对话均出卡正确，**C7 双入口 + C5 能力不回退通过**。但核验日志发现 C6 服务端 `loaded` 仍 0 命中，**排除测法问题后锁定真实缺陷**：`checkpoint_manager.cj` 把 SQL 风格 `"created_at DESC"` 当 sort 传入只认 Prisma 风格的 `parseSort`，拼成非法 SQL 被静默吞成空列表 —— 即 REQ-UTC-13 的**读取端从未真正生效**（保存端正确）。已用 `cangjie-coder` 修 3 处，**待人工重编 runtime 后回传 `loaded N`（N>0）**。详见 `test-report.md §12`。**P0 全量闸口仍未关闭，RBAC P1 继续阻塞**。

**需求缘起（用户原话，摘自 research.md §0）**

> 「我希望 web 前端的实现可以统一成一致的机制，无论哪个聊天入口都有相同的机制。而后端也统一成一致的机制，可能后续还要新增 app 端和小程序端都可以对接到后端 runtime 的同一个聊天接口。」

**已定 / 待定口径**

【已定】
1. 统一基线 = 单连接真流式（入口 A `useWebmcpChatRuntime` 模式）：POST body 带唯一 sessionId + 直接消费 POST 响应流。
2. 悬浮窗（入口 B，用户主入口）向该基线收敛；chat 页（入口 A）作为基线样例保持。
3. 后端确立**唯一聊天接口契约**，app / 小程序 / 未来端只对接它。
4. 本轮只产出 SDD 文档；编码另起一轮，仓颉改动用 `cangjie-coder`，不跑 `cjpm build`。

【已由 review §7 拍板（编码据此执行，不再阻塞）】
1. S1+S2 **ATOMIC**：悬浮窗补 sid 与去 `/events` 双源必须同轮，否则仍串号（REQ-UTC-02/04）。
2. 取消 = `sessionId` + `requestId` 双键；notification 不带 id（REQ-UTC-03）。
3. `tools/call` 请求内联返回、禁止广播；进度 `notifications/progress` 带 sid + toolCallId（REQ-UTC-03）。
4. GenUI action **OUT OF SCOPE**；未来只走 `tools/call` / `notifications/*`，禁止专用通道（REQ-UTC-03）。
5. 断线重连 = POST 主 + `Last-Event-ID` 续传 + 有界缓冲 + 重发复用 requestId 幂等（REQ-UTC-07）。
6. sid = 登录会话级惰性 `crypto.randomUUID()`，登录态变更重置，服务端绑定校验（REQ-UTC-01/10）。

【前置闸口状态（2026-11-22 更新）】
- A3（v1.5 编译）**已关闭**：用户已回传 runtime 与 web 均人工编译通过。
- 真并发闸口**未关闭**：同轮实测两浏览器仍串号；根因是运行期 sid 为空 + 后端回退全局固定键，而非编译失败或 Agent 路由错误。修复按 REQ-UTC-12 / T-G 执行，不把"编译通过"写成"实测通过"。

【红线】
- 不得为统一而削弱 RBAC 身份隔离（`u:{userId}` 分实例、token 由 per-agent context 派生，见 agent-rbac-delegation-v1）。
- 不得改回"前端自报 userId"；身份只从 `req.locals["userId"]`（验签后）取。
- 所有 Node 命令在仓库根执行；不写死后端地址；不新增 npm 依赖。

---

## 需求一览表（权威编号）

| 编号 | 一句话摘要 | 口径 | 覆盖章节 |
|---|---|---|---|
| REQ-UTC-01 | 两入口使用同一套聊天 runtime 机制（单连接真流式）；sid 为登录会话级惰性 UUID | 已定 | 5.1 |
| REQ-UTC-02 | 唯一 sessionId 语义：每会话生成、随 POST/头传递、全链路作隔离键（**ATOMIC**，与 04 同轮） | 已定 | 5.2 |
| REQ-UTC-03 | 取消按 requestId 定向(sessionId 分区)、工具内联回传、GenUI action OUT OF SCOPE、LRT 对齐 | 已定 | 5.3 |
| REQ-UTC-04 | 后端唯一聊天接口契约，多端（app/小程序）可对接（**ATOMIC**，与 02 同轮） | 已定 | 5.4 |
| REQ-UTC-05 | 真并发隔离：A/B 同时聊天不串号、任务各自闭环 | 已定 | 5.5 |
| REQ-UTC-06 | 身份与权限不回退（RBAC 契约保持） | 已定 | 5.6 |
| REQ-UTC-07 | 断线重连：POST 主 + Last-Event-ID 续传 + 有界缓冲 + requestId 幂等 | 已定 | 5.7 |
| REQ-UTC-08 | 本轮边界：可构建可人工验证；AI 不跑 cjpm/pnpm | 已定 | 5.8 |
| REQ-UTC-09 | 存量兼容：既有工程成果不破坏、回归清单可追溯 | 已定 | 5.9 |
| REQ-UTC-10 | sid 归属服务端强制校验：首次绑定 sid→userId，跨用返回 409 | 已定（review G4） | 5.10 |
| REQ-UTC-11 | 严格模式 + `webmcp-default` sunset：缺 sid 可配 400、告警计数、兼容期可关 | 已定（review G5） | 5.11 |
| **REQ-UTC-12** | **空 sid 隔离键必须由已认证身份派生 `u:{userId}`，禁止全局固定键；POST 与 `/events` 同键** | **已定；实现已编码（v1.9），待编译 + 待回归** | **5.12** |
| **REQ-UTC-13** | **会话历史（checkpoint）必须按（userId, sessionId）分区存取，禁止仅按 agentId 跨用户共享上下文** | **已定；实现已编码（v1.9），待编译 + 待回归** | **5.13** |

---

# 1. 组件定位

## 1.1 核心职责

把 web-admin 两个聊天入口（悬浮窗主入口 + chat 页辅助入口）统一到同一套"单连接真流式"传输机制，并固化后端唯一聊天接口契约，使 web / app / 小程序等多端可用同一种方式对接 agentskills-runtime。

## 1.2 核心输入

1. 两入口现有实现源码（research §2）。
2. 后端 v1.4/v1.5 已落盘的会话隔离与 RBAC 契约（research §4）。
3. 用户拍板的统一基线与本轮范围（research §0）。
4. review §7 对原 5 项待核实的拍板决策（research §7 / review.md）。

## 1.3 核心输出

1. 统一后的前端聊天 runtime 机制（文档形态，本轮不动代码）。
2. 后端唯一聊天接口契约（请求/响应/隔离键/取消/工具/事件）。
3. 多端对接指引（app / 小程序最小接入步骤）。
4. 需求覆盖矩阵可追溯的 tasks.md。

## 1.4 职责边界（明确不负责）

1. 本轮不写任何前端 / 仓颉代码，不跑 `cjpm build`、不跑 `pnpm`、不跑构建。
2. 不推翻 `agent-rbac-delegation-v1` 已落盘的 v1.4/v1.5 成果（身份、token、事件桥、任务归属隔离）。
3. 不改 RBAC 权限模型、不新增数据库表。
4. 不重写 TinyRobot / TrChat 渲染器；统一的是传输层，不是 UI 组件。
5. 不引入 React、不新增 npm 依赖。

---

# 2. 领域术语

**单连接真流式（统一基线）**
: 一次聊天 = 一次 `POST /mcp`（body 带唯一 sessionId）→ 一条响应流（SSE）承载全部 reasoning / content / tool-call / 完成事件。入口 A 现用形态，本轮定为唯一基线。

**双源（待消除）**
: 悬浮窗现状——`GET /events?sessionId=webmcp-default` 回放流当主显示源 + POST 响应流当回退。两路并存是串号通道。

**sessionId（会话隔离键）**
: 每会话唯一标识，客户端生成，随 POST body 顶层与 `params` 传递；后端 `deriveSessionKey` 读它作为 SSE 通道、事件桥、任务归属、取消通知的统一隔离键。

**protocolKey（身份隔离键）**
: `u:{userId}`，由验签后 `req.locals["userId"]` 派生，用于 protocol 实例分实例；与 sessionId 是两条正交的键。

**悬浮窗入口 / 入口 B**
: `App.vue` 挂载的全局 TinyRemoter，用户主入口；走 useTinyRobotChat → next-sdk AgentModelProvider → POST /mcp。

**chat 页入口 / 入口 A**
: `views/chat/index.vue`，辅助入口；走 TrChat + useWebmcpChatRuntime → POST /mcp。

**唯一聊天接口契约**
: 后端对多端暴露的、唯一的完整对话接口约定（方法 / 参数 / 流事件 / 隔离键 / 取消 / 错误）。本轮在 design.md 固化。

**前置闸口**
: 不属于本工程设计、而是外部依赖的前提条件（如 A3：runtime v1.5 人工编译，2026-11-22 已关闭）；未通过前不得宣称下游能力成立，须在 T-A 核实并阻断后续任务。与"已拍板的设计决策"区分：后者已定稿可直接编码；编译闸口关闭也不等于真并发闸口关闭。

---

# 3. 角色与边界

## 3.1 核心角色

- **终端用户**：通过悬浮窗或 chat 页聊天；两入口行为须一致、并发不串号。
- **前端开发者**：按统一契约收敛两入口，并对齐取消/工具/GenUI/LRT 行为。
- **后端开发者**：按唯一聊天接口契约固化和校验；用 `cangjie-coder`，人工编译。
- **未来端开发者（app / 小程序）**：只按唯一契约接入，不重复实现 `/events` 回放状态机。
- **验证人员**：在仓库根跑命令、本地构建、真并发实测、回传结论。

## 3.2 外部系统

- agentskills-runtime（WebMCPController / WebMCPProtocol / SSEEventBridge / AgentPersistenceEventHandler）。
- UCToo 后端鉴权（JWT → `req.locals["userId"]`）、菜单与通道目录数据源。
- GenUI SDK（contentRendererMatches / customActions）、LRT 进度事件体系。

---

# 4. DFX 约束

## 4.1 一致性

1. 两入口在同一会话语义、同一请求形态、同一显示源上必须一致；口径以入口 A 为准。
2. 同一份契约文档必须能同时指导 web 两入口与 app / 小程序接入，无额外分支说明。

## 4.2 可靠性

1. 真并发下 A/B 会话的事件、任务、取消、上下文必须互不串号（REQ-UTC-05）。
2. 断线重连能力不得因消除双源而降级（REQ-UTC-07，形态已定为 Last-Event-ID 续传 + 有界缓冲 + requestId 幂等）。

## 4.3 安全性

1. sessionId 仅作会话隔离键，不得承载身份；身份只从验签后的 locals 取。
2. 客户端自报 userId 一律不采信（延续 v1.4 口径）。
3. 取消 / 工具回传必须带本会话 sid，禁止广播式取消。

## 4.4 可维护性 / 兼容性

1. 传输层统一与 UI 渲染层解耦；不因统一重写 TinyRobot / TrChat 渲染器。
2. 已确认闸口成果（RBAC、v1.4/v1.5）必须回归通过，不得回退。
3. 所有 Node 命令在仓库根；AI 不跑 `cjpm build`；用户本地构建与实测。

---

# 5. 核心能力

## 5.1 两入口机制统一（REQ-UTC-01）

1. **基线规则**：The 系统 shall 以单连接真流式作为两入口唯一的聊天传输机制。
   a. 验收条件：审查两入口请求链路 → 均为一次 POST `/mcp`（body 带 sid）+ 消费该 POST 响应流；悬浮窗不再以 `/events` 回放为主显示源。
2. **双通道规则（ATOMIC，与 REQ-UTC-04 同轮；review §8 修正版）**：turn 级事件与会话级带外事件分流，**不是删除 `/events`**：
   - **turn 级**（reasoning-* / output_text.delta / tool-call-* / completed/failed）：POST 响应流为**唯一主显示源**；
   - **会话级 / 带外**（`lrt_event`：review_required / artifact_ready / 进度）：`/events?sessionId=<sid>` 为**带外投递 + `Last-Event-ID` 续传**通道，`eventStream.ts:254-255` 写死键必须参数化为真实 sid（与 `useLrtEvent.ts:121` 对齐）。
   只补 sid 而不分流双通道，或保留 `/events` 主显示源，均视为未完成。
   a. 验收条件：前端全目录检索 `/events` 订阅的 `webmcp-default` 硬编码**零命中**；抓取悬浮窗请求 → POST 是 turn 唯一主源、`/events` 只承载 lrt_event 与续传；`serverEventToChunks`（turn 事件翻译）代码保留供续传。
3. **渲染器保留规则**：While 统一传输层，the 系统 shall 保留两入口各自既有渲染器与 GenUI 挂载，不重写 UI。
   a. 验收条件：两入口 UI 与 GenUI 渲染行为与接入前一致。
4. **sid 生成规则（review §7.5）**：The 系统 shall 以 `crypto.randomUUID()` 惰性生成 sid（禁止时间戳/自增），与已认证登录会话绑定；登录、登出、切换账号必须重置，同一登录会话内复用。
   a. 验收条件：同一浏览器先后登录 A、B → sid 不同；未登录态不生成有效 sid。

## 5.2 唯一 sessionId 语义（REQ-UTC-02）

1. **生成规则**：每会话 shall 生成唯一 sessionId，算法固定 `crypto.randomUUID()`（见 REQ-UTC-01.4）；两入口同形。
   a. 验收条件：开两个会话 → 两个 sessionId 不同，且非 `uctoo-session-<毫秒>` 形式。
2. **传递规则**：The 系统 shall 将 sessionId 同时放入 POST body 顶层与 `params.sessionId`；app / 小程序多端 shall 支持 `Mcp-Session-Id` 请求头（优先级见 6.1）。
   a. 验收条件：抓取两入口 POST body → 两处均含同一 sid；MCP SDK 用头传递时后端也能取到。
3. **隔离键规则**：后端 shall 以 `deriveSessionKey` 读到的 sid 统一作为 SSE 通道、事件桥、任务归属、取消通知的隔离键。
   a. 验收条件：并发两会话 → `sse_event_bridge` 事件按 sid 分槽、`activeTasks` 键带 sid、取消只命中本会话。

## 5.3 悬浮窗行为对齐（REQ-UTC-03）

1. **取消对齐规则（review §7.1）**：取消 shall 以 `notifications/cancelled` 表达，**不得带 JSON-RPC `id`**；`params` 必含 `sessionId` 与 `requestId`（指向在途 completion 的 JSON-RPC id）。后端优先按 `(sessionId, requestId)` 精确定位单轮；仅当 requestId 缺失时降级按 sessionId 取消整会话（兼容期）。取消标志按轮次记录、轮次结束即清除。
   a. 验收条件：同一会话连发两轮，取消其一 → 只中断该轮，另一轮继续产出；取消通知无 `id` 字段。
2. **工具回传对齐规则（review §7.2）**：`tools/call` 的 result/error shall 只沿发起请求的 POST 响应流内联返回，不得进入任何广播或全局 SSE 通道；异步进度用 `notifications/progress`，必带 `sessionId` + `toolCallId`；禁止以 toolName 作跨会话配对键。
   a. 验收条件：A/B 两用户并发调用同名工具 → 结果不互换、进度不串流。
3. **GenUI action 边界（review §7.3，OUT OF SCOPE）**：本期 shall 不实现 GenUI action 传输。未来扩展时 action 一律表达为 `tools/call`（需回执）或 `notifications/*`（无需回执），必带 `sessionId`，禁止新增专用 SSE/WS 通道。
   a. 验收条件：本期代码无新增专用通道、无硬编码会话键。
4. **LRT 对齐规则（review §8，不回退）**：`lrt_event` 是会话级/带外事件（可在无活动 POST 时发生），shall 经 `/events?sessionId=<sid>` 带外通道投递（REQ-UTC-02.2），不得依赖 turn 主源；悬浮窗 review_required / artifact_ready 卡片、LRT 进度事件 shall 与 chat 页行为一致。未来 GenUI 后台 action 走同一带外通道，不另开专用通道。
   a. 验收条件：关闭 POST 流后，后台 LRT 的 review_required / artifact_ready 仍能在悬浮窗渲染卡片；A/B 两用户并发 LRT 事件不互窜。

## 5.4 后端唯一聊天接口契约 / 多端对接（REQ-UTC-04）

1. **单接口规则（ATOMIC，与 REQ-UTC-02 同轮）**：The 系统 shall 对多端暴露唯一的对话接口 `POST /api/v1/uctoo/webmcp/mcp`（`completion/complete`），app / 小程序不得另起协议分支；`/events` 仅作续传、不作主显示。
   a. 验收条件：three-end 接入文档只描述该接口一条主链路；前端全目录无写死 `webmcp-default` 主订阅。
2. **契约完整规则**：接口契约 shall 明确 method / params（sessionId/model/stream/messages）/ 响应 SSE 事件 / 取消 / 工具 / 错误码。
   a. 验收条件：design.md §5 契约章节齐全，可被端开发者独立实现。
3. **最小接入规则**：新端 shall 只需"生成 sid → POST 带 sid → 消费响应流"三步即可对话，无需 `/events` 回放状态机。
   a. 验收条件：按契约写出最小示例可完成一轮对话。

## 5.5 真并发隔离（REQ-UTC-05）

1. **不串号规则**：When A/B 两会话几乎同时发消息，the 系统 shall 保证 A 只收 A 的答案、B 只收 B 的答案、上下文不交叉。
   a. 验收条件：两浏览器各发不同问题 → 断言双方答案各归其主。
2. **任务闭环规则**：每个会话的 task shall 独立 created → completed，不出现悬空或互相认领。
   a. 验收条件：查日志 → 两个 taskId 各自完整闭环。
3. **回归基线**：以 `agent-rbac-delegation-v1/test-report.md §3D` 的失败场景为回归用例。

## 5.6 身份与权限不回退（REQ-UTC-06）

1. **身份源规则**：protocol 实例键 shall 继续由 `req.locals["userId"]` 派生 `u:{userId}`，禁止采信客户端自报 userId。
   a. 验收条件：审查 deriveUserKey → 只读 locals。
2. **token 隔离规则**：token 键 shall 继续由 per-agent `AgentSessionContext` 派生，不依赖全局默认绑定。
   a. 验收条件：两会话并发工具调用 → 各用各的 token。
3. **RBAC 回归**：能力交集、三段式权限、超管菜单等既有闸口成果须无回退。

## 5.7 断线重连与韧性（REQ-UTC-07，review §7.4 已定）

1. **主路径规则**：主显示 shall 为 POST 单连接真流式，不变。
2. **续传规则**：断线 shall 优先 `GET /events?sessionId=<sid>&lastEventId=<id>` 续传；事件 id 全局单调，只回放该 sid 事件，且**必须校验 sid 归属**（REQ-UTC-10）；`fromTail` 仅在没有 lastEventId 时使用。
   a. 验收条件：断线后续传 → 只收到本会话未读事件，不丢不串不越权。
3. **幂等规则**：客户端重发 POST shall 复用同一 `requestId`；服务端 shall 返回同一结果或 `409`，禁止重复执行工具。
   a. 验收条件：同 requestId 重发两轮 → 工具只执行一次。
4. **有界缓冲规则**：服务端 shall 为每个 sid 保留有界缓冲（建议 1000 条 / 10 分钟，可配）；超限返回 `resync_required`，由前端提示刷新会话。

## 5.8 本轮边界（REQ-UTC-08）

1. **阶段口径**：SDD 文档阶段（research/spec/design/tasks）已完成并经 review 拍板；**编码阶段已启动**（见 tasks.md T-A~T-F）。仓颉改动一律用 `cangjie-coder`。
2. **不跑构建规则**：AI shall 不跑 `cjpm build`、不跑 `pnpm`、不跑 Vite 构建。
   a. 验收条件：执行记录核对 → 无上述命令。
3. **可人工验证规则**：交付物 shall 含人工构建 / 真并发实测的输入条件与清单。
   a. 验收条件：用户按清单可在独立 cmd 得到明确通过 / 失败结论。

## 5.9 存量兼容（REQ-UTC-09）

1. **成果保留规则**：`agent-rbac-delegation-v1` 的 v1.4/v1.5 改动、`web-admin-chat-tinyrobot-v1` 的 TrChat 替换 shall 不被破坏。
   a. 验收条件：回归两工程既有验证项全部通过。
2. **不新增依赖规则**：统一过程 shall 不新增 npm 依赖、不引入 React、不降低 tiny-robot-kit@0.5.1、`@vue/shared` 不进 `dedupe`。
   a. 验收条件：核对 package.json / lock / vite 配置。

## 5.10 sid 归属服务端强制校验（REQ-UTC-10，review G4）

1. **绑定规则**：sid 首次使用时，服务端 shall 记录 `(sid → userId)` 绑定（来自验签 locals，不采信自报）。
   a. 验收条件：首个带 sid 的请求完成后，后端持有该 sid 的归属记录。
2. **冲突拒绝规则**：后续 POST / `notifications/*` / `GET /events` 的 sid shall 与绑定 userId 一致，冲突返回 `409`（或 `403`），并记告警。
   a. 验收条件：用 A 的 sid 以 B 身份访问（含订阅 `/events?sessionId=A`）→ 返回 409，拿不到 A 的事件流。
3. **续传承载**：`Last-Event-ID` 续传 shall 同样校验 sid 归属（REQ-UTC-07.2），防枚举 sid 越权订阅。

## 5.11 严格模式与兼容回退（REQ-UTC-11，review G5）

1. **严格模式规则**：可配置"严格模式"下，缺失 sid 的请求 shall 返回 `400`（而非静默回退 `webmcp-default`）。
   a. 验收条件：开严格模式 → 无 sid 请求被 400 拒绝并有告警日志。
2. **兼容期规则**：严格模式默认可关（兼容旧客户端），但 shall 对缺 sid 请求打告警日志并计数；`webmcp-default` 静默回退设 sunset 日期，到期默认转严格。
   a. 验收条件：兼容模式下缺 sid 请求仍可用但可观测；配置可切换严格模式。

## 5.12 空 sid 的身份派生兜底（REQ-UTC-12，2026-11-22 事故）

1. **身份派生兜底规则**：When body 顶层 sid、`Mcp-Session-Id` 头、`params.sessionId`、query sid 均为空且请求已通过鉴权，the 系统 shall 以 `u:{userId}` 作为本次请求的隔离键，并打 WARN 日志。
   a. 验收条件：两个不同用户同时发出 `sessionId: ""` 的 `completion/complete` → 日志中两条流分别落到不同 `u:{userId}` 槽，SSE 事件不互串。
2. **禁止全局固定键规则**：已认证请求 shall **不得**在任何链路上回退到 `webmcp-default`；该固定键仅允许未认证请求在非严格模式下使用，并纳入 sunset。
   a. 验收条件：源码检索 `webmcp-default` 仅出现在未认证/严格模式兼容分支；真并发日志不再出现两个用户共用同一 `webmcp-default` 槽。
3. **同键派生规则**：POST `completion/complete` 真流式与 `GET /events` 续传 shall 复用同一个 `deriveSessionKey`，保证"请求流隔离键 = 回放/带外通道隔离键"。
   a. 验收条件：同一轮请求中 POST hijack 日志与 `/events` 订阅日志的隔离键一致；不同用户的 LRT 带外事件不互串。
4. **前端非空 sid 规则**：两个聊天入口 shall 保证 POST body 顶层与 `params.sessionId` 均携带非空 sid，且等于各自 `/events` 使用的 sid；sid 按登录会话级生成，切换账号重置。
   a. 验收条件：抓取悬浮窗与 chat 页并发请求 → 两条 body 的 sid 非空且互异；若前端构造失败，应显式报错而非发送空串。
5. **可观测规则**：身份派生兜底触发时 shall 记录脱敏 userId（或 requestId/traceId）与 warn 原因，禁止打印完整 token。
   a. 验收条件：日志可按 requestId 追踪兜底发生次数，且不泄露鉴权凭证。

## 5.13 会话历史按身份与会话分区（REQ-UTC-13，2026-11-22 复测事故 D2）

1. **保存分区规则**：When 保存 checkpoint，the 系统 shall 同时写入 `agentId`、`userId`、`sessionId` 三个归属字段（可复用 `agent_contexts.task_id` 存 sessionId、`creator` 存 userId，避免 DDL 变更），不得只写 `agentId`。
   a. 验收条件：并发两用户各完成一轮后，库中两条 checkpoint 的 `task_id` 分别等于各自 sid，`creator` 分别等于各自 userId。
2. **加载分区规则**：When 加载历史，the 系统 shall 以 `agent_id + session_id`（并校验 userId）为过滤条件取最新 checkpoint；`sessionId` 为空时 shall 跳过加载并 WARN，禁止回退到"该 agent 最新一条"。
   a. 验收条件：同一 Agent 下用户 B 发起新会话，载入的历史消息条数为 0，不含用户 A 的任何用户消息或工具结果。
3. **旧数据隔离规则**：修复前产生的、`task_id` 为空的存量 checkpoint shall 不参与新会话上下文加载，仅保留审计/展示用途。
   a. 验收条件：使用存量旧行复测，新会话上下文不含旧行内容。
4. **禁止项**：禁止任何"仅按 agentId 取最新 checkpoint"的调用点存在于聊天主链路。
   a. 验收条件：源码检索 `loadLatestCheckpoint(` 的调用均传入 userId/sessionId。

---

# 6. 数据约束

## 6.1 聊天请求对象（统一契约载荷）

1. **method**：严格为 `completion/complete`。
2. **sessionId**：必填；取值优先级 **body 顶层 `sessionId` > `Mcp-Session-Id` 请求头 > `params.sessionId` > query > 已认证身份派生 `u:{userId}`**（G3 + REQ-UTC-12，优先支持标准 MCP 会话头）；全局 `webmcp-default` 仅用于未认证兼容请求。sessionId 作为隔离键，不承载身份。
3. **requestId**：JSON-RPC `id` 即本轮 requestId；取消与幂等重发均按它定向。
4. **contractVersion**：可选，标识客户端遵循的契约版本，供多端弃用策略使用（G9）。
5. **model**：严格 `<channel>:<modelId>`。
6. **stream**：`true`（统一基线为流式）。
7. **messages**：OpenAI 兼容 shape；system 由各端按 GenUI 档位构造，经契约约定入口。
8. **Authorization**：`Bearer <accessToken>`，与 web 其余请求一致；body 带 userId 一律不采信。

## 6.2 隔离键对象

1. sessionId → SSE 通道 / 事件桥槽 / 任务归属 / 取消通知 / 归属绑定（sid→userId，冲突 409）。

2. `u:{userId}` → protocol 实例；仅来自验签 locals。

3. 两键正交：同一用户可开多会话（同 u:、不同 sid）；同一 sid 不得跨用户复用（服务端强制）。

## 6.3 流事件对象

1. 统一携带 sessionId + requestId（或可由连接上下文反查），供取消/幂等/观测对齐（G8）。

2. 事件类型至少含：reasoning-start/delta/end、response.output_text.delta、tool-call-start/end、notifications/progress（含 toolCallId）、response.completed/failed、lrt_event、`resync_required`。

3. 完成事件 shall 只推给本 sid 连接；`response.failed` 带可重试标志与错误码枚举（G10）；`tools/call` 结果只走 POST 内联，不广播。

## 6.4 兼容约束对象

1. 既有 `getRuntimeMcpUrl()` 为后端地址唯一来源。

2. `next-remoter-genui-enabled` 四档开关两入口共享。

3. 不新增 DB 表 / 列（sid→userId 归属绑定在内存态，与 v1.5 事件桥同层级）。

4. `webmcp-default` 仅作**未认证请求**的兼容回退，受严格模式开关与 sunset 约束（REQ-UTC-11）；已认证空 sid 必须落 `u:{userId}`（REQ-UTC-12）。
5. POST 真流式与 `/events` 续传共用同一隔离键派生结果；禁止出现"POST 按 sid、回放按固定键"的双键错配（REQ-UTC-12.3）。

---

> 契约自检：六节结构齐全；REQ-UTC-01…12 编号固定并被覆盖；原 5 项"待核实"已全部转"已定"并标注 review §7 依据；新增 G1/G4/G5 三条契约要求与 REQ-UTC-12 空 sid 身份派生兜底；数据约束含 requestId/contractVersion/错误码/Mcp-Session-Id 优先级/sid 归属；身份不回退、唯一 sessionId、多端对接均有可验收条件。全文无占位符。状态：文档已定；T-A/T-B 已完成，T-G 事故修复待编码，P0 并发闸口未关闭。
