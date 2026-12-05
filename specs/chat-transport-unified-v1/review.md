# 复核报告：chat-transport-unified-v1

> 复核对象：`research.md` / `spec.md` / `design.md` / `tasks.md`
> 复核时间：2026-11-21 ｜ 基线：`apps/agentskills-runtime` 与 `apps/web-admin` 当前工作区源码
> 复核方式：静态比对（代码锚点逐条核验 + 最佳实践对照），不执行构建

---

# 0. 结论

| 维度 | 判定 |
|---|---|
| **文档正确性** | **高**：核验 20+ 处代码锚点全部命中，两个关键结论（"主入口没送 sid"、"双源是串号通道"）经源码证实成立。**但有 1 处会漏改的实质遗漏（A2）+ 1 个未声明的前置依赖（A3）。** |
| **完备性** | **良**：REQ→design→tasks 追踪完整，边界与红线清晰；缺取消粒度、幂等重连、sid 归属强制等契约细节。 |
| **业界最佳实践** | **方向符合，尚未超出**：两键正交、契约优先、单连接真流式都是正确选择；但 4 项关键契约能力缺失（见 §4 的 G1–G4），补上后才谈得上"超出"。 |
| **可否进入编码** | **可以，但建议先修 A2 + 补 G1/G4 两项 REQ**（改动量小，成本远低于事后返工）。 |

---

# 1. 事实核验（逐项）

## 1.1 完全命中（20 项）

| # | 文档断言 | 核验结果 |
|---|---|---|
| 1 | 悬浮窗 sessionId = `uctoo-session-${Date.now()}`，页面级 | ✅ [App.vue:37](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue#L37) |
| 2 | 悬浮窗 `:session-id="fixedSessionId"` | ✅ [App.vue:632](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue#L632) |
| 3 | 悬浮窗 `/events?sessionId=webmcp-default&fromTail=1` 预连接 | ✅ [useTinyRobotChat.ts:169](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts#L169) |
| 4 | `createEventStreamGenerator` 作为主显示源 | ✅ [useTinyRobotChat.ts:193](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts#L193) |
| 5 | 悬浮窗 POST body **无** sessionId | ✅ [AgentModelProvider.ts:1258-1263](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-sdk/agent/AgentModelProvider.ts#L1258-L1263) 仅 method/params/jsonrpc/id |
| 6 | chat 页 `ensureSession()` 生成唯一 sid | ✅ [useWebmcpChatRuntime.ts:337/430](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts#L337) |
| 7 | sid 同时进 body 顶层与 params | ✅ [useWebmcpChatRuntime.ts:462/464](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts#L461-L464) |
| 8 | 直接消费 POST 响应流 | ✅ [useWebmcpChatRuntime.ts:484](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts#L484) |
| 9 | `deriveSessionKey(body, req)` 取值优先级 | ✅ [WebMCPController.cj:1161-1207](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1161-L1207)：body 顶层 → params → 数组首项 → query → 默认 |
| 10 | `deriveUserKey` 只读验签 locals | ✅ [WebMCPController.cj:1223](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1223) |
| 11 | protocol 实例按 `u:{userId}` 分实例 | ✅ [#L231](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L231) / [#L380](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L380) `let protocolKey = deriveUserKey(req)` |
| 12 | `/events` 回退 `webmcp-default` | ✅ [WebMCPController.cj:1038](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1038) |
| 13 | 取消通知已带 sessionId | ✅ [#L213](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L213) / [#L361](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L361) `dispatchNotificationToSession(..., deriveSessionKey(body, req))` |
| 14 | 事件桥 v1.5 按 sid 分槽 | ✅ [sse_event_bridge.cj:33-59](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L33-L59)：`_sseManagers`/`_reasoningStepCounts`/`_toolCallSeqs`/`_openToolCalls` 均为 `HashMap<sessionId,…>` |
| 15 | 任务归属按 sid（非 agentName） | ✅ [agent_persistence_event_handler.cj:58-63/122](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/agent_persistence_event_handler.cj#L58-L63) `let sid = sa.sessionId` + `resolveTaskKey` |
| 16 | test-report §3D 真并发失败证据存在 | ✅ [test-report.md §3D](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/test-report.md) 含 demo/Edge、test1/Chrome 实测与截图名 |
| 17 | 既有工程边界引用 | ✅ `web-admin-chat-tinyrobot-v1`、`webmcp-completion`、`webmcp-new-completion` 均存在 |
| 18 | 不采信客户端自报 userId | ✅ 与 [DeserializeUserMiddleware](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/DeserializeUserMiddleware.cj#L139-L143) 现状一致 |
| 19 | Authorization 两入口均带 | ✅ 入口 A `:471`；入口 B `AgentModelProvider.ts:1287+` |
| 20 | 全链路单一事件源可行 | ✅ next-sdk v22 单连接真流式已在 `_chatViaWebMCP` 内实现 |

## 1.2 偏差与遗漏（4 项）

### A2（实质遗漏，必须修）`eventStream.ts` 同样写死 `webmcp-default`

- research/design/tasks 只把 `useTinyRobotChat.ts:169` 与 `:193-204` 列为改造点。
- 但 `createEventStreamGenerator` 内部在**重连分支**也写死了固定键：
  [eventStream.ts:254-255](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts#L254-L255)
  ```
  ? `sessionId=webmcp-default&lastEventId=${currentLast}`
  : `sessionId=webmcp-default&fromTail=1`
  ```
- **后果**：按 T-B2 只移除 `useTinyRobotChat.ts` 的调用后，`eventStream.ts` 要么成为带固定键的死代码、要么被其它路径继续引用。**只要这个文件不被删除或参数化，"双源固定键"就没有真正消除**，且 design §4.2 对 `/events` 的"保留/移除"两态没有覆盖"前端消费器如何处置"。
- **修正**：T-B2 增加 `eventStream.ts` 的处置项（删除 / 参数化 sid / 保留为按 sid 的韧性备路），并在 design §3.2 的 S2 与 §4.2 写明。

### A3（依赖风险，需声明）"v1.5 已改"与"未编译未实测"的表述不一致

- research §4/§5 把 v1.5 的事件桥/任务键描述为"已改"，读起来像已生效能力。
- 但 `agent-rbac-delegation-v1/test-report.md` 自己写明：**"v1.5 修复已落盘，待人工编译 + 真并发回归……未编译、未实测，不得视为通过"**（[test-report L15](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/test-report.md#L15)）。
- 本工程把"后端已具备按 sid 隔离"当作既定前提（design §4.1 "不重写、只核实"）。若 v1.5 编译不过或回归失败，本工程的前置不成立。
- **修正**：在 research §4 增加状态标注"代码已落盘、**未编译验证**"，并在 tasks 的 T-A 组加一条前置闸口：**确认 v1.5 已通过人工编译与 §3D 并发回归**，否则本工程的 T-C 组需连带修复。

### A1（精度小瑕疵）`deriveSessionKey` 不读标准会话头

- 已确认取值链**不含** `Mcp-Session-Id`（[WebMCPController.cj:1161-1206](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1161-L1206)）。
- 但后端 CORS 已暴露 `mcp-session-id`（[HTTPServer.cj:308-320](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/core/server/HTTPServer.cj#L308-L320)），MCP 客户端也在用它（[http_mcp_client.cj:137](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/mcp/http_mcp_client.cj#L137)）。
- 见 §4 G3：多端接入建议支持该头。

### A4（引用瑕疵）`agent_persistence_event_handler.cj` 未给目录

实际路径为 `src/app/services/bridge/`，research 只写文件名，跨目录定位易失败。建议补全路径。

---

# 2. 文档结构评价

| 项 | 评价 |
|---|---|
| REQ 编号与追踪 | ✅ `REQ-UTC-01…09` 固定编号，design §9 与 tasks 覆盖矩阵双向可追溯 |
| 已定 / 待核实分离 | ✅ **做得比多数团队严谨**：5 项待核实全部标注"验收前置，不得写成已支持" |
| 边界与红线 | ✅ 明确不重写 UI、不改 RBAC 模型、不新增表、不新增 npm 依赖 |
| 待核实项处置 | ✅ design §6 给预案不给结论，符合"先核实再定稿"纪律 |
| 与既有工程边界 | ✅ research §1 用表格说明为何新建工程而非改既有，理由成立 |
| 风险表 | ✅ 5 条风险均有缓解措施 |

---

# 3. 与业界最佳实践的差距

按影响排序。G1/G4 建议在编码前补入 REQ，其余可进 backlog。

## G1（重要）取消的粒度：sid 是会话键，不能唯一定位"本轮请求"

- 现状文档：REQ-UTC-03/§5.4 写"按本会话 sid 定向取消"。
- 问题：同一会话内若并发两轮（用户连发两条），取消会同时命中两轮，无法只停其中一条。行业做法是**取消按 requestId / turnId**，sid 只作外层分区。
- 建议：在契约中增加 `requestId`（可直接用 JSON-RPC `id` 或独立 runId），`cancel` 携带 `sessionId + requestId`；无 requestId 时退化为按 sid 取消（兼容）。

## G2（重要）幂等与断线续传：POST 重发可能重复执行工具

- 现状文档：design §6 预案"POST 重发（幂等由 sid + 会话状态保证）"。
- 问题：`sid` 标识会话而非单次请求，重发同一轮可能**重复执行工具调用、重复计费、重复写任务**。"会话状态保证幂等"没有落地机制。
- 建议二选一：
  - a) 引入 `requestId` 幂等键 + 服务端去重窗口（推荐，简单）；
  - b) 采用 `Last-Event-ID` 续传——后端 `SSEConnectionManager` 已有全局事件序号（[SSEConnectionManager.cj:59](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/SSEConnectionManager.cj#L59) 注释明确"供 Last-Event-ID 重连语义使用"），前端可直接利用。

## G3（重要）标准 MCP 会话头未纳入契约

- 多端（尤其 app / 小程序用官方 MCP SDK）通常按 `Mcp-Session-Id` 头传会话，而非 body。
- 建议契约明确优先级：**body 顶层 > `Mcp-Session-Id` 头 > params > query > 拒绝**；并在 §5.5 推荐 app/小程序用 header。成本极低，价值高。

## G4（重要，安全）sid 归属未做服务端强制

- spec §6.2 只写"同一 sid 不得跨用户复用"，属**对客户端的约束**，无服务端校验。
- 若保留 `/events?sessionId=X`，攻击者只要猜到/枚举到他人 sid，就可能订阅到他人事件流。
- 建议：sid 首次绑定时记录 `(sid → userId)`；后续 POST / `/events` 均校验绑定，冲突返回 `409`（或 `403`）。这条应升为 REQ。

## G5（建议）`webmcp-default` 静默回退等于保留根因

保留回退是为了兼容旧客户端，但**静默回退会让新客户端也能悄悄退回共享键**。建议：
- 增加"严格模式"配置：缺失 sid → `400`；
- 兼容期仅对白名单旧客户端放行，并设 sunset 日期；
- 缺 sid 请求打告警日志并计数。

## G6（建议）sid 生成必须规范化

`App.vue:37` 现用 `uctoo-session-${Date.now()}`：可预测、毫秒内可能碰撞。T-A5 定稿时应**强制 `crypto.randomUUID()`**，并禁止时间戳式 sid。

## G7–G12（可进 backlog）

| 编号 | 缺口 | 建议 |
|---|---|---|
| G7 | 会话生命周期 | 定义 sid TTL、单用户最大并发会话数、孤儿会话/任务清理 |
| G8 | 可观测性 | `requestId`/`traceId` 贯穿日志与事件；定义 TTFT、完成率、缺 sid 率等指标 |
| G9 | 契约版本 | 增加 `contractVersion` 与弃用策略，避免多端硬编码 |
| G10 | 错误分类 | `response.failed` 增加可重试/不可重试与错误码枚举 |
| G11 | 长连接鉴权过期 | accessToken 在流式期间过期的处理与重连鉴权 |
| G12 | 自动化测试 | 对 design §5 的请求/事件 schema 做契约测试；目前仅人工回归 |

---

# 4. 超出多数团队实践的亮点

1. **两键正交**（sessionId 管内会话、`u:{userId}` 管身份）划分干净，避免了"一个键兼任两职"的常见反模式。
2. **"已定 / 待核实"分栏 + 验收前置**，明确禁止把假设写成结论——这是最值得保留的工程习惯。
3. **用真实失败证据驱动设计**：research §5 基于 test-report §3D 的实测串号，逐层归因（前端层/显示层/后端层/身份层），而非凭直觉重写。
4. **基线不动、异端收敛**：保留入口 A 作为对照样例，把回归面压到最小。
5. **传输与渲染解耦**：明确不重写 TinyRobot/TrChat，避免"统一"变成"重写"。
6. **多端最小接入五步法**，并显式说明"不需要 /events 回放状态机"，降低了新端实现复杂度。
7. **S1+S2 必须同轮完成**的判断正确：只补 sid 不消双源，仍有固定键广播通道。

---

# 5. 最小修订清单

## research.md
1. 补 `eventStream.ts:254-255` 硬编码事实（A2）。
2. v1.5 能力标注"代码已落盘、未编译验证"（A3）。
3. `agent_persistence_event_handler.cj` 补全路径 `src/app/services/bridge/`（A4）。

## spec.md
1. REQ-UTC-03 取消改为"按 `requestId` 定向，`sessionId` 作分区"（G1）。
2. 新增 REQ：sid 归属服务端强制校验（G4）。
3. 新增 REQ：严格模式 + `webmcp-default` sunset（G5）。
4. §6 契约增加 `requestId`、`contractVersion`、错误码枚举（G2/G9/G10）。

## design.md
1. §3.2 S2 增加 `eventStream.ts` 的删除/参数化处置（A2）。
2. §5.2 请求体增加 `requestId`；§5.3 事件携带 `requestId`（G1/G8）。
3. §5 增加 `Mcp-Session-Id` 头优先级（G3）。
4. §6 重连预案改为"`requestId` 幂等 + `Last-Event-ID` 续传"（G2）。
5. §4.2 明确 `/events` 若保留必须校验 sid 归属（G4）。
6. 新增 §会话生命周期与可观测性（G7/G8）。

## tasks.md
1. T-B2 增加 `eventStream.ts` 处置；T-C3 对齐。
2. T-A 组新增前置闸口："确认 v1.5 已人工编译通过 + §3D 并发回归通过"（A3）。
3. 新增 T-F 组：契约测试（请求/事件 schema）、严格模式开关、sid 归属校验用例（G4/G12）。
4. T-A5 明确 sid 必须 `crypto.randomUUID()`（G6）。

---

# 6. 总评

文档的**方向、边界、事实准确性**都达到可直接指导编码的水准；尤其"两键正交 + 契约优先 + 待核实纪律"这三点已经优于常见工程实践。距离"超出业界最佳实践"还差四块拼图：**取消粒度、幂等续传、标准会话头、sid 归属强制**——它们都不是架构级返工，而是契约字段与校验点的补充。

**建议：先修 A2（否则漏改）与 A3（否则前置不成立），把 G1/G4 升为 REQ，即可进入编码。**

> 本报告为静态复核，未执行编译与并发实测；所有判断基于 2026-11-21 工作区快照。

---

# 7. 五项"待核实"的拍板决策

> 说明：以下决策基于当前工作区代码实测（非推测）。5 项均可**直接定稿**，编码时不再以"待核实"阻塞。

## 7.0 先确认："S1+S2 必须同轮"应升为**硬约束**

同意 coding agent 的判断，并且建议把它从"设计安排"提升为不可分割的交付单元：

- **只做 S1**（悬浮窗补 sid）：POST 带上了 sid，但 `/events` 固定键主订阅仍在推送 → 事件双源继续指向 `webmcp-default`，串号**原样存在**。
- **只做 S2**（去掉双源）：悬浮窗失去唯一事件源 → 直接不可用。

两者是同一次故障的两半，必须**同一 PR、同一验收**。建议 REQ-UTC-02/04 标注 `ATOMIC`，任务合并为 T-B2'。
**验收**：前端全目录检索 `webmcp-default` 零命中；仅后端保留"兼容回退 + 严格模式开关"两处且被配置包裹。

---

## 7.1 取消：**必须带 sid，且必须带 requestId**（双键）

**现状证据**：[cancel.ts:35-40](file:///D:/UCT/projects/uctoo/apps/web-admin/src/mcp-servers/chat/cancel.ts#L35-L40) 只发 `{method, params:{reason}, jsonrpc, id}`：
- **没有 sessionId** → 后端 `deriveSessionKey` 回退到 `webmcp-default`，取消信号落不到目标会话；
- **`id: Date.now()%1000000`** 既是通知 id（**违反 JSON-RPC 2.0：notification 不得带 id**），又会被后端 `parseMethodAndId` 当作 requestId 解析（[WebMCPController:206-221](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L206-L221)）；
- **没有 requestId** → 无法区分同一会话里的两轮，只能整会话取消。

**决策**：
1. 通知体**移除 `id`**（notification 不是 request，不得有 id，也不得回响应）。
2. `params` 增加 `sessionId`（必填）与 `requestId`（必填，指向在途 completion 的 JSON-RPC id）。
3. 后端优先级：**requestId 精确定位单轮**；缺失时才降级为按 `sessionId` 取消整会话（仅兼容期）。
4. 取消标志按 `(sid, requestId)` 记录，轮次结束即清除（现有实现是会话级 `cancelFlags`，不随轮次清除，属于 G1 的根源）。

**落库**：spec REQ-UTC-03 改写为"按 requestId 定向、sessionId 分区"；design §5.2/§5.4 增字段；tasks 增用例"同会话两轮并发，取消其一，另一轮继续产出"。
**依据**：MCP 规范的 `notifications/cancelled` 本就用 requestId 定位请求；会话级取消是当前并发能力的天花板。

---

## 7.2 `tools/call` 回传：**请求内联返回，禁止广播**

**现状证据**：`tools/call` 在协议内同步处理（[WebMCPProtocol:414](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L414)），异步进度走 `notifications/*`（[:433](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L433)）；工具配对键 v1.5 已改为 `sessionId|toolName`（[sse_event_bridge.cj:58-59](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L58-L59)）。

**决策**：
1. `tools/call` 的 result/error **只沿发起请求的 POST 响应流返回**，不得进入任何广播或全局 SSE 通道。
2. 异步进度用 `notifications/progress`，必须携带 `sessionId` + `toolCallId`；`toolCallId` 由服务端按 sid 序号生成（`_toolCallSeqs` 已具备）。
3. **禁止以 toolName 作为跨会话配对键**（v1.5 现状保持，禁止回退）。
4. 编码时用两个用户并发调用同名工具的用例确认现有路径；若不满足，按本条改。

**验收**：T-E 用例——A/B 两用户同时调用同名工具，结果不互换、进度不串流。

---

## 7.3 GenUI action：**不新增通道，按统一契约扩展**（本期 OUT OF SCOPE）

**现状证据**：GenUI 目前只有 POC（[PocGenui.vue](file:///D:/UCT/projects/uctoo/apps/web-admin/src/poc-genui/PocGenui.vue#L3-L11)），**两个聊天入口均未接入 action 通道**；`docs/chat-integration.md` 也没有 action 传输定义。

**决策**：
1. 本期**不实现** GenUI action 传输，文档明确标 `OUT OF SCOPE`，避免为未落地能力增加契约复杂度。
2. 定死未来扩展规则：action 一律表达为 `tools/call`（需回执）或 `notifications/*`（无需回执），**必须携带 `sessionId`**，**禁止新增专用 SSE/WS 通道**。
3. action schema 参考 `docs/opentiny-genui-chat-advanced.md`，但传输层服从本工程契约。

**验收**：本期只检查"无专用通道、无硬编码会话键"。

---

## 7.4 断线重连：**POST 为主 + `Last-Event-ID` 续传，`/events` 只做续传**

**现状证据**：前端已有 `fromTail` / `lastEventId` 双态（[eventStream.ts:233-255](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts#L233-L255)）；后端 SSE 事件带全局序号，注释明确"供 Last-Event-ID 重连语义使用"（[SSEConnectionManager.cj:59](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/SSEConnectionManager.cj#L59)）。

**决策**：
1. 主显示路径：**POST 单连接真流式**（不变）。
2. 断线：优先 `GET /events?sessionId=<sid>&lastEventId=<id>` **续传**；事件 id 全局单调；只回放该 sid 的事件；**必须校验 sid 归属**。
3. `/events` 不再承担主显示（即 S2），只承担续传；`fromTail` 仅在没有 `lastEventId` 时使用。
4. 客户端若选择重发 POST：**必须复用同一 `requestId`**，服务端返回同一结果或 `409`，禁止重复执行工具（G2 的落地点）。
5. 服务端为每个 sid 保留**有界缓冲**（建议 1000 条 / 10 分钟，可配）；超限丢弃并返回 `resync_required`，由前端提示"请刷新会话"。

**落库**：design §6 的"保留 / 移除"两态改为本条四步决策；tasks 增三个用例：续传归属校验、有界缓冲溢出、重发幂等。

---

## 7.5 `fixedSessionId` 生成时机：**按登录会话惰性生成 UUID，登录态变更即重置**

**现状证据**：[App.vue:33-37](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue#L33-L37) 用 `uctoo-session-${Date.now()}`，注释说明"固化是为了避免每次渲染重复握手"——**动机正确，但取值不安全**：时间戳可预测、毫秒内可碰撞，且 app 页面级 ≠ 登录会话级。

**决策**：
1. **算法**：`crypto.randomUUID()`，禁止时间戳/自增/可预测值。
2. **时机**：首次需要 sid 时**惰性生成**（不在 render 内求值），由模块级单例或 Store 持有，继续满足"避免重复握手"的原意。
3. **生命周期**：与**已认证用户会话**绑定；登录、登出、切换账号必须重置；同一用户同一登录会话内复用。
4. **多会话**：一个对话一个 sid；页面刷新后从会话记录恢复；不把 sid 明文单独存 localStorage，随会话记录保存。
5. **服务端**：sid 首次使用时绑定 `(sid → userId)`，后续不匹配返回 `409`（G4 落地）。

**验收**：同一浏览器先后登录 A、B，sid 必不同；用 A 的 sid 以 B 身份访问，返回 `409`。

---

## 7.6 决策汇总与落库清单

| # | 待核实项 | 决策 | 落库位置 | 验收 |
|---|---|---|---|---|
| 0 | S1+S2 是否同轮 | **同轮，硬约束** | REQ-UTC-02/04 标 ATOMIC | 前端 `webmcp-default` 零命中 |
| 1 | 取消是否带 sid | **sid + requestId 双键；通知不带 id** | REQ-UTC-03、design §5.2/5.4 | 同会话两轮独立取消 |
| 2 | tools/call 是否串 | **请求内联返回，禁止广播** | design §5、tasks T-E | 同名工具并发不互换 |
| 3 | GenUI action 是否同构 | **本期不做；未来只走 tools/call / notifications** | spec §4 标 OUT OF SCOPE | 无专用通道 |
| 4 | 断线重连形态 | **POST 主 + Last-Event-ID 续传 + 有界缓冲 + 重发幂等** | design §6、tasks T-E | 断线续传不重复执行 |
| 5 | fixedSessionId 时机 | **登录会话级惰性 UUID，登录态变更重置，服务端绑定校验** | REQ-UTC-01、design §3.2、tasks T-A5 | A/B 切换 sid 不同、跨用 409 |

**结论：5 项全部由"待核实"转为"已定"，可直接进入编码；其中第 1、5 项同时关闭了 G1 与 G4。**

> 本节决策基于 2026-11-21 工作区源码实测；若后续 v1.5 编译回归改变了会话级取消实现，需按 7.1 第 4 点复核一次。

---

# 8. S2 与 LRT 事件通道：拍板决策

> 背景：coding agent 发现 next-sdk 的 POST 响应流（`_chatViaWebMCP`）只解析 8 类 turn 事件，不处理 `lrt_event`；而当前 `/events` 消费器（`eventStream.ts`）的 `onLrtEvent` 回调负责长程任务评审卡片（`review_required` 等）。若 S2 简单地"把 fullStream 提为唯一主源、删掉 /events"，会丢失 LRT 交互卡片，违反 REQ-UTC-03.4「LRT 行为不回退」与 REQ-UTC-07「韧性不降级」。

## 8.1 先核实事实（代码实测）

| 断言 | 证据 | 结论 |
|---|---|---|
| next-sdk POST 流不解析 `lrt_event` | `apps/web-admin/src/lib/webmcp-sdk/packages/next-sdk` 全目录 0 匹配 `lrt_event` | ✅ 属实 |
| `/events` 消费器承担 LRT 卡片 | [eventStream.ts:326-336](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts#L326-L336) 命中 `event: lrt_event` → `onLrtEvent(data)`；[useTinyRobotChat.ts:209-210](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts#L209-L210) 把回调上抛给 TinyRobotChat 渲染卡片 | ✅ 属实 |
| 服务端 `lrt_event` 是**会话级/带外事件**，非 turn 级 | [lrt_event_bridge.cj:440-456](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/lrt_event_bridge.cj#L440-L456)：`mgr.hasConnection(sessionId)` 后 `pushMessage(sessionId, "lrt_event", wire)`；LRT 后台执行器在 [lrt_host_executor.cj:855](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/lrt/lrt_host_executor.cj#L855) 推 `artifact_ready`，可在无活动 POST 时发生 | ✅ 属实：LRT 卡片可在 POST 流已结束后出现 |
| 服务端 SSE 通道**已经按 sessionId 分槽** | [SSEConnectionManager.cj:48-51](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/SSEConnectionManager.cj#L46-L51)：`_connections`/`_buffers` 均为 `HashMap<String, ...>` 键 = sessionId | ✅ 服务端无串号，串号根因在前端硬编码键 |
| 前端**有两个** `/events` 消费者，行为不一致 | ①悬浮窗 [eventStream.ts:254-255](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts#L254-L255) 写死 `sessionId=webmcp-default`；②聊天页/全局 [useLrtEvent.ts:117-125](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useLrtEvent.ts#L117-L125) **已正确参数化**真实 sessionId，用 EventSource 订阅 | ✅ 这正是本工程要消除的"两个入口不一致" |

## 8.2 决策：选方案 1，但**重构表述**——`/events` 不删，降级为「带外事件 + 续传」通道

### 不选方案 2（在 next-sdk POST 流里补 lrt_event 解析）的理由

1. **语义错误**：`lrt_event` 是**会话生命周期 / 带外事件**，`review_required` / `artifact_ready` 可在没有活动 POST 时触发（用户已离开聊天、任务后台跑完）。next-sdk fullStream 只在一轮 turn 存活期间存在，根本收不到这些事件 → 方案 2 只能覆盖"恰好开着聊天流"的子集，后台 LRT 卡片照样丢。
2. **违反单一事件源**：把同一类事件在 POST 流和 /events 两处各自解析一遍，等于保留"双源"，正是本工程要消灭的反模式（对照经验 1484984：流解析点应是单一 source of truth，业务下沉为订阅者）。
3. **分层污染**：`lrt_event` 不是 chat chunk，塞进 turn-stream 解析器会污染 turn 契约。

### 不选方案 3（本期接受 LRT 降级）的理由

直接违反 REQ-UTC-03.4 与 REQ-UTC-07，且评审卡片是核心交互，不是可选项。

### 方案 1 的正确形态（对 coding agent 表述的修正）

coding agent 说"POST 主源 + /events 仅收 LRT"——**方向对，但表述不全且有隐患**，定稿如下：

**事件分两类，走两条都按 sid 隔离的通道：**

| 事件类 | 包含 | 通道 | 职责 |
|---|---|---|---|
| **Turn 级**（与单次请求绑定） | reasoning-*、response.output_text.delta、tool-call-*、response.completed/failed | **POST 响应流**（next-sdk fullStream） | 唯一主显示源 |
| **会话级 / 带外**（不与单次请求绑定） | `lrt_event`（review_required / artifact_ready / 进度）；未来后台通知、GenUI 后台 action | **`/events?sessionId=<sid>`** | 带外事件投递 + `Last-Event-ID` 续传 |

关键约束（缺一不可，否则方案 1 会重新引入串号）：

1. **`/events` 不删除**——S2 只把它从"主显示源"降为"带外事件 + 续传通道"。
2. **`/events` 必须 sid 参数化**：移除 [eventStream.ts:254-255](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/eventStream.ts#L254-L255) 的硬编码 `webmcp-default`，改用真实 sid（与 [useLrtEvent.ts:121](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useLrtEvent.ts#L121) 对齐）。**这是 A2 的延伸，不是可选项**——否则保留 /events 收 LRT 等于把串号通道原样留着，只是换了个事件名。
3. **`/events` 服务端必须校验 sid 归属**（落实 §7.4 / G4）：首次绑定 `(sid→userId)`，不匹配返回 409。
4. **`eventStream.ts` 的 turn 事件翻译（`serverEventToChunks`）保留但降级为续传用途**：POST 掉线时，/events 回放缓冲里的 turn 事件仍需翻译为 chunk 续传（这正是它现在的 `lastEventId` 重连逻辑），所以这段代码**不删**，只是不再作为主源。
5. **两个 `/events` 消费者应收敛**：`eventStream.ts`（悬浮窗）与 `useLrtEvent.ts`（聊天页）当前对 `lrt_event` 各解析一遍、各维护一套连接。本工程的"统一"目标要求二者最终合并为一个带 sid 的消费器实现，避免漂移——可作为 T-B/T-C 的收尾项，不阻塞 S2 上线。

## 8.3 这条决策顺带关闭的问题

- **关闭 A2 的剩余面**：A2 只点了 eventStream.ts 硬编码键，本章明确要求其参数化与 useLrtEvent 对齐。
- **补强 §7.4**：§7.4 已定 `/events` 作为 `Last-Event-ID` 续传通道；本章明确它**同时**承载带外事件（LRT 及未来扩展），两类职责共享同一条 sid 通道。
- **保留 §7.3 的一致性**：GenUI 后台 action 若上线，走同一条带外通道，不另开通道。

## 8.4 落库清单

| 位置 | 改动 |
|---|---|
| spec.md | REQ-UTC-02 明确：S2 = "POST 为 turn 唯一主源；`/events` 降级为 sid 隔离的带外+续传通道"，而非"删除 /events"；REQ-UTC-03.4 标注 LRT 经 `/events` 带外通道保证不回退 |
| design.md | §3.2 S2 改为"降级 + 参数化"；新增"事件分类表"（上表）；明确 `/events` 三类职责（带外事件 / 续传 / 归属校验）；补充 §4.2 的 `/events` 所有权校验 |
| tasks.md | T-B2 增加：eventStream.ts 参数化 sid + 保留 serverEventToChunks 供续传；T-C3 对齐；新增 T-E 用例："POST 流关闭后，LRT review_required 仍能经 /events 到达并渲染卡片"、"A/B 两用户 LRT 事件不互窜" |
| review §7.4 | 无需改，本章为其补充带外事件职责 |

## 8.5 验收口径

- 悬浮窗 POST 为主显示源，/events 不再作为 turn 主源；
- 关闭 POST 流后，后台 LRT 的 `review_required` / `artifact_ready` 仍能在悬浮窗渲染出卡片；
- A、B 两用户并发，各自只收到自己的 LRT 事件（sid 隔离 + 归属校验生效）；
- 全局检索前端 `webmcp-default` 对 /events 订阅的硬编码**零命中**（useLrtEvent 已是参数化的，eventStream 需跟进）。

> 本章为对 coding agent 三选一的拍板：**方案 1（修正版）**，方案 2/3 否决。决策基于 2026-11-21 源码实测。

---

# 9. 编译通过后仍串号：2026-11-22 真并发事故复盘

> 输入证据：`logs/agentskills-runtime-20261122-103959.log`；截图 `chat_concurrent_error.png`、`chat_concurrency_reply_error.png`；`stream_thinking_chain` 工程文档。
> 结论：**不是"修复失效"，而是"修复未真正生效"**——本轮直接成因是 D1（空 sid → 同槽广播）；同时发现 D2 潜伏缺陷（下一轮必然历史污染）。两者需同批关闭，P0 闸口才能重新打开。

## 9.1 结论先行

| 编号 | 缺陷 | 层级 | 造成的现象 | 证据强度 |
|---|---|---|---|---|
| **D1** | 运行期 POST body 的 `sessionId` 为空串，后端 `deriveSessionKey` 静默回退 `webmcp-default` | 传输/隔离键 | 两用户共用同一会话槽：事件、思考链、取消、工具配对互串 | **日志实证** |
| **D2** | 会话历史 checkpoint 只按 `agentId` 存取，不含 userId/sessionId | 上下文 | 下一轮请求会载入他人回合 → 历史污染（本轮请求体显示开局未载入跨用户历史，故非本轮直接成因，但属定时炸弹） | **代码实证；本轮未触发** |
| **D3** | `SSEEventBridge` 按 `sessionId` 分槽，且 `pushMessage` 向该槽**所有连接广播**；D1 下两用户同槽 | 会话级状态 | 两个浏览器的 POST 流都收到两轮的全部 turn 事件 → 同一气泡被两轮 delta 交替追加，正文/思考链/工具卡片混排 | **代码实证 + 请求体实证** |

用户判断"可能和动态思维链有关联"是**正确但不完整**的：思维链混排是 D1+D3 的**症状**；本轮"正文混合"的直接机制是**同槽广播**（D3），不是模型读到了对方历史（D2，本轮未触发但下一轮必然触发）。

## 9.2 日志与截图证据（逐条锚定）

| 行号 | 日志 | 说明 |
|---|---|---|
| 14171-14172 | `Token valid, userId: acca5836-…` | 身份 A 已认证 |
| 14153 | `Built menu tree with 11 root items for userId=505cf909-…` | 身份 B 已认证（两个不同用户） |
| **14177** | `{"method":"completion/complete","sessionId":"","params":{"sessionId":"",…}}` | **决定性证据：前端确实发了 sid 字段，但值为空串**；不是后端丢字段 |
| **14078** | 第一条 body（13:36:41.076）：`messages` 中 user 轮**只有**"帮我查询一下后天从深圳到北京都有哪些高铁"；全文 `12306=0 / 天气=0` | 高铁请求**开局没有**对方历史 |
| **14177** | 第二条 body（13:36:41.685）：`messages` 中 user 轮**只有**"帮我查询一下明天深圳的天气" | 天气请求**开局也没有**对方历史 → 混合发生在**运行期**，不是开局上下文 |
| 14155 | `Real stream connection hijacked: sessionId=webmcp-default` | 用户 B 的 POST 落到固定键 |
| 14334 | `Real stream connection hijacked: sessionId=webmcp-default` | 用户 A 的 POST 也落到同一固定键（相隔 0.4s，真并发） |
| 14163 / 14161-14163 | `/events … sessionId=b5b553ee-…` | **同一次运行里 `/events` 用的是真实 sid** → POST 与 `/events` 键分裂（split-brain） |
| 14410 / 14413 | `[SSEEventBridge] 已初始化，sessionId=webmcp-default` ×2 | 两个并发 run 共用同一分槽 → 步骤计数/工具序号互相推进 |
| 14846-14847 | `已清理 sessionId=webmcp-default` + `Real stream completed` | A 完成时清理共享槽，B 若仍在跑会被连带清掉 |
| 14167 / 14339 | `InjectDecision … session=webmcp-default` | 技能注入、任务归属同样按固定键，污染面继续扩大 |

截图对应关系：
- `chat_concurrent_error.png`：左窗问"明天深圳天气"，气泡里却是 12306 `leftTicket` 的 query 参数与 HTTP 错误页；右窗在问 12306。
- `chat_concurrency_reply_error.png`：同一回复内先出现天气折线图（Open-Meteo/Aisha 数据源），紧接着是"深圳到北京西 高铁 车次时刻表 / G302 商务座 ¥3816.5"。
- **两段内容分别属于两个用户的问题**：本轮请求体开局均无对方历史（14078/14177），因此不是"开局上下文混合"，而是**运行期同槽广播**把两轮流事件写进了同一连接集合 → 指向 D3。

## 9.3 根因链（按请求生命周期逐层拆）

### L0 前端：sid 未到达 Provider（D1 起点）

`TinyRobotChat.vue` → `useTinyRobotChat` → `CustomAgentModelProvider` → `AgentModelProvider` 的透传链在**源码上**是通的：
- [TinyRobotChat.vue](file:///d:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/components/TinyRobotChat.vue) `sessionId: props.sessionId`
- [useTinyRobotChat.ts](file:///d:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts#L54-L56) `const chatSessionId = sessionId || ''`
- [CustomAgentModelProvider.ts](file:///d:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/CustomAgentModelProvider.ts#L111-L116) `sessionId: sessionId || ''`
- [AgentModelProvider.ts](file:///d:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-sdk/agent/AgentModelProvider.ts#L1268-L1273) 顶层 + `params` 双写

但日志 14177 显示值为空 → 断点在**运行期解析到的模块**，而非源码。已实测：
- `apps/web-admin/package.json` 中 `"@opentiny/next-remoter": "file:./src/lib/webmcp-sdk/packages/next-remoter"`；
- `node_modules/@opentiny/next-remoter` 是 **Junction**，指向 pnpm store 的 `file+apps+…` 目录；
- 该目录 `LastWriteTime = 2026/11/17`，manifest 版本 `0.4.11`，目录下仅见 `package.json` / `README.md`，未见 `src/`、`dist/`；
- 本地源码 `TinyRobotChat.vue` / `useTinyRobotChat.ts` / `CustomAgentModelProvider.ts` 的 `LastWriteTime = 2026/11/21 23:46`。

**判定：本次实际参与构建/运行的不是 11/21 修改后的源码**（要么是旧预构建产物，要么 `pnpm install` 后未重建链接）。这解释了"编译通过但行为没变"。

同时存在**入口不一致**：日志 1440/2791 的 `notifications/cancelled` 已经带真实 sid，说明一条链路（`useWebmcpChatRuntime`）是带 sid 的；而悬浮窗的主聊天 POST 是空 sid。更早的 1214（10:42）仍是 `{"method":"notifications/cancelled","params":{"reason":"user cancelled"},"id":359091}`——**无 sid 且 notification 带 id**，说明取消实现至今仍有两套。两个入口远未真正统一。

### L1 后端：空 sid 被静默兜底为全局固定键（违反已定需求）

[WebMCPController.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1161-L1207) 的 `deriveSessionKey` 在四级来源都取不到时 `return "webmcp-default"`；`/events` 在 [WebMCPController.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1038) 同样兜底。

这与 **REQ-UTC-12** 已经写死的规则直接冲突（5.12 第 1/2 条：空 sid 须派生 `u:{userId}`，已认证请求不得回退 `webmcp-default`）。也就是说：**需求已定、代码未落**，编译通过只是把旧逻辑编译了一遍。

### L2 同槽广播 + 状态共享（D3：正文与思维链混合的直接机制）

[SSEEventBridge](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L39-L59) 的所有分槽都只以 `sessionId` 为键：
- `_sseManagers[sid]`、`_reasoningStepCounts[sid]`、`_toolCallSeqs[sid]`、`_openToolCalls[sid|toolName]`；
- [initialize](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L82-L100) 对同一 sid 是 `add` 覆盖 + 计数归零；
- [clear](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L106-L118) 按 sid 删除。

两个用户同为 `webmcp-default` 时：B 的 `initialize` 会把 A 的计数清零/覆盖；A 的 `clear` 会删掉 B 的 manager；`reasoning-sse-{stepCount}` 由两路交替推进 → 前端"思考过程"面板出现**跨用户交错**。这正是截图里思维链内容看起来"半段天气、半段高铁"的机制之一。

**同槽广播的致命放大**：`_sseManagers` 的类型是 `HashMap<sessionId, HashMap<connId, (String)->Bool>>`——同一 sid 下是**连接集合**，`pushMessage(sid, …)` 会把事件写给该 sid 的**每一条**连接。因此两个浏览器各自 hijack 的 POST 真流式连接都挂在 `webmcp-default` 这个槽里：高铁轮的 `response.output_text.delta`、工具卡片、`reasoning-*` 会同时写进天气用户的连接，天气轮的事件也会写进高铁用户的连接。前端按 `__reactStep` 把两路 chunk 追加进同一条 assistant 气泡 → **同一回复前半段天气、后半段高铁**。这与两条 body 开局均无对方历史（见 9.2）完全吻合：混合发生在**运行期推送层**，无需模型读到对方上下文。

同类共享还包括：
- 取消标志 `WebSocketSessionManager.cancelAgent(_sessionId)` → A 点"停止"可能取消 B；
- 工具调用 `tool-call-start/end` 与 `sessionId|toolName` 配对 → 同名工具（如 `browser`/`fetch`）跨用户错配；
- 技能注入 `SkillAutoInjector(session=webmcp-default)`、任务归属 `AgentPersistenceEventHandler` 均按 sid。

### L3 上下文共享（D2：本轮未触发，下一轮必然）

> 本节不是本轮的直接成因（14078/14177 两条 body 开局都只含当前用户消息），但本轮结束后保存的 checkpoint 会被**下一个发问的用户**按 agentId 取出，从下一轮起必然历史污染。属 P0 必修。

[checkpoint_manager.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/checkpoint_manager.cj#L19-L63)：
- 保存：`po.agentId = agentId`；`taskId` 只写进 metadata，**没有写入 `po.taskId`**；`creator` 因 `create(po, agentId)` 被填成 **agentId**（不是 userId）；
- 读取：`loadLatestCheckpoint(agentId)` 只按 `agent_id` 过滤 + `created_at DESC` 取最新一条。

调用点 [WebMCPProtocol.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L1922-L1939)（流式）与 `:1644-1666`（非流式）都只传 `_agentId`。

后果：**同一 Agent 的所有用户共享"最近一轮"历史**。从下一轮起，B 的请求会把 A 上一轮的用户消息 + 工具结果当作 `Conversation` 载入，模型据此生成"同时回答两件事"的混合答案；反过来 A 也会读到 B 的上下文。并发时两轮各自覆盖保存，污染会持续累积。本轮两条 body 尚未出现对方历史，说明窗口尚未到期；一旦用户继续追问即必然复现。

### L4 可观测性缺口

入口只在 hijack 时打印最终键，**没有打印 sid 来源**（body/header/params/query/fallback）与 requestId/userId 摘要；前端也没有对空 sid 做断言。导致"编译通过"被误当成"修复通过"。

## 9.4 为什么"编译通过"不等于"修复通过"

1. **前端**：`file:` 依赖经 pnpm Junction 解析到 11/17 的旧包，11/21 的源码改动未进入实际构建 → 编译的是旧行为。
2. **后端**：REQ-UTC-12 未实现，编译的是"仍会回退 `webmcp-default`"的旧逻辑。
3. **验证口径**：本轮闸口必须从"编译成功"改为"**运行期抓包 + 日志键断言 + 双账号并发用例**"，见 9.6。

## 9.5 修复方案（P0，按依赖顺序）

### P0-1 后端：空 sid 禁止落固定键（REQ-UTC-12 落地）

文件：[WebMCPController.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1161-L1207)
1. `deriveSessionKey` 取值顺序固定为：body 顶层 → `Mcp-Session-Id` 头 → `params.sessionId` → query → **已认证 `deriveUserKey(req)`** → 未认证时：严格模式 400 `MISSING_SESSION_ID`，非严格模式才允许 `webmcp-default`。
2. 兜底触发时 `WARN` 输出 `requestId / userIdHash / sidSource / agentId`，禁止打印 token。
3. `/events`（`:1038`）改为调用同一 `deriveSessionKey`，不得自行 `?? "webmcp-default"`。
4. 新增严格开关（`webmcp.strictSession`），默认关、可观测计数、给出 sunset 计划。

### P0-2 后端：历史按（userId, sessionId）分区（新增 REQ-UTC-13）

> D2：本轮请求体开局未含对方历史，故非本轮直接成因；但下一轮必然触发，与 P0-1 同批关闭。

文件：[checkpoint_manager.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/checkpoint_manager.cj#L19-L63)、[WebMCPProtocol.cj](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L1922-L1939)
1. `saveCheckpoint` 增加 `sessionId`、`userId` 形参：`po.taskId = sessionId`（复用现有列，避免 DDL 变更）、`create(po, userId)`（现实现传的是 agentId）、metadata 保留三元组便于审计。
2. `loadLatestCheckpoint(agentId, sessionId, userId)` 过滤条件改为 `agent_id = ? AND task_id = ?`（并校验 `creator`）；旧数据（`task_id` 为空）**不得**被新会话加载。
3. 两个调用点同步传入 `_sessionId` 与 `_userId`；`_sessionId` 为空时直接跳过历史加载并 WARN（宁可无历史，不可串历史）。
4. 迁移策略：存量 `agent_contexts` 旧行视为"无归属"，只读展示用途，不参与新会话上下文；不做破坏性删除。

### P0-3 前端：真实来源可用 + 非空硬断言

1. 解决模块解析：为 `@opentiny/next-remoter` 增加 Vite alias 指向 `src/index.ts`，或执行 `pnpm install --force` 后重建，确保运行的是 11/21 之后的源码；用 9.6 C0 用例证明。
2. `AgentModelProvider._chatViaWebMCP` 在 `sid` 为空时**显式抛错/上报**（开发态 throw，生产态带 `X-Session-Missing: 1` 并让后端 400），禁止发送空串。
3. 两入口（`App.vue` 悬浮窗 `loginSessionId`、`views/chat` 的 `useWebmcpChatRuntime`）启动即打印 sid 并断言非空；取消通知继续使用同一 sid。

### P0-4 后端：同槽并发保护

[SSEEventBridge.initialize](file:///d:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L82-L100)：
- 若 `sid` 已存在且仍有未完成 run，打 `ERROR` 并拒绝覆盖（返回冲突），或把内部计数键改为 `sid|requestId`；
- `clear(sessionId, requestId)` 只清本轮，不得误清并发中的另一轮。

### P0-5 回归与可观测

- 每轮统一 `requestId`，日志串起 `userIdHash → sid → agentId → taskId`；
- `test-report.md` 记录本次为 **FAIL**（附 14177/14155/14334 证据），修复后重跑 9.6。

## 9.6 验收用例（真并发，P0 闸口）

| 用例 | 步骤 | 通过标准 |
|---|---|---|
| **C0 模块来源** | 构建后检查 bundle / 运行时打印 | 实际执行的 `useTinyRobotChat` 含 `chatSessionId` 透传；不是 0.4.11 旧包 |
| **C1 sid 非空且互异** | chrome=demo、edge=test1 同时发问，抓 POST body | 两条 body 顶层 `sessionId` 与 `params.sessionId` 均非空且不同；日志 hijack 键为两个不同值 |
| **C2 回答不混合** | demo 问 12306，test1 问天气 | demo 回复不含天气/气温/折线图；test1 回复不含车次/票价 |
| **C3 思考链不交叉** | 观察两侧"思考过程" | 各自 step 从 0 连续递增；不出现对方关键词；reasoning id 不重复 |
| **C4 取消隔离** | 仅 A 点停止 | 仅 A 的 run 终止；B 继续产出直至完成 |
| **C5 断线续传** | A 的 POST 中断后重连 `/events` | 只回放 A 的 sid 事件；B 不受影响 |
| **C6 历史隔离** | 同一用户开两个会话先后提问 | 第二会话不携带第一会话内容；刷新后仍隔离 |
| **C7 旧数据不外泄** | 用修复前产生的旧 checkpoint | 新会话不加载旧行；无跨用户历史 |

## 9.7 落库清单（回归失败后重新打开）

| 位置 | 改动 |
|---|---|
| `spec.md` | REQ-UTC-12 状态由"已定"改为"**已定但实现未落地（回归失败）**"；新增 **REQ-UTC-13 会话历史按（userId, sessionId）分区**；DFX 增加"编译通过不作为验收证据" |
| `design.md` | 新增 §2.5「会话历史分区」；§2.1 明确 `deriveSessionKey` 兜底顺序；§6 增加同槽并发保护与 `clear(requestId)` |
| `tasks.md` | 重新打开 T-G1~T-G5；新增 **T-H1** 历史分区、**T-H2** 同槽保护、**T-H3** 前端非空断言与模块解析、**T-H4** 双账号并发回归 C0~C7 |
| `test-report.md` | 记录 2026-11-22 13:36 实测 **FAIL**，引用 14155/14177/14334/14410/14413 |
| `root-cause-20261122.md` | 补充 D2（checkpoint 按 agentId）与 D3（SSEEventBridge 分槽）两层；原文档只覆盖 D1 |

## 9.8 闸口结论

- **P0 未关闭**。当前状态：编译通过、真并发失败（FAIL）。
- 关闭条件（缺一不可）：
  1. C1/C2/C3 全绿（不串号、不混答、思考链不交叉）；
  2. C4/C5/C7 全绿（取消、续传、历史隔离）；
  3. 日志中同一轮 `requestId` 的 `sid` 在 POST 与 `/events` 完全一致；
  4. 源码检索 `webmcp-default` 仅剩"未认证 + 非严格模式"分支。
- 工程纪律：**本轮禁止再把"cjpm build / vite build 成功"写成"实测通过"**；一切以 9.6 的抓包与日志为准。

---

# 10. 最新真并发日志复核与下一工程拍板（2026-11-22）

> 复核证据：[agentskills-runtime-20261122-195533.log](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log)。
> 复核范围：`chat-transport-unified-v1` 与 `agent-rbac-delegation-v1` **已开发部分**；不执行编译，不修改仓颉代码。
> 编号口径：本章 C1~C7 采用 `chat-transport-unified-v1/test-report.md` §10 的现行定义。§9.6 早期的 C2/C3/C5/C7 命名与该口径不同；其中“断线续传”和“旧数据不外泄”在本章单列，不因编号相同而被误判为已验收。

## 10.1 结论先行

1. **核心串号事故已修复并通过真实并发验证**：两个请求的 body sid 非空且互异，POST hijack、`/events`、事件桥初始化/清理均按真实 sid 分槽；demo 的电影答案与 test1 的北京天气答案各归其主，两个 task 均独立闭环。
2. **C1、C2 不再需要浏览器抓包补证**：服务端记录的原始 POST body 与 hijack 日志已是直接证据；C3 由用户实测与 runtime 答案/任务日志共同证明。
3. **C6 只能判定“跨用户历史未混入”的负向证据成立，不能判定全绿**：第二轮查询和保存都按 sid 分区，但全日志没有 `WebMCPProtocol stream: loaded ... historical messages`，尚无服务端成功重载本人分区历史的正向证据。
4. **RBAC 的 AC-4 真并发聊天、AC-9 的普通聊天 SSE 部分已被本轮覆盖；tool_call 回传与 token 键隔离仍未覆盖**。因此 RBAC P0 全量闸口尚未开放，P1 不能直接启动。
5. **拍板：选择方案 1（先补最小验收集），但收窄执行范围**。不重复补 C1 抓包；只补 C6 正向续史、C7 双入口，以及 RBAC 的 tool_call/token 两项专项，通过后再进 P1。不选择“直接进下一工程”，也不无限期“留守修次生缺陷”。

## 10.2 已开发实现与运行期证据对照

| 已开发项 | 代码复核 | 最新运行期证据 | 判定 |
|---|---|---|---|
| 前端真实 sid 注入 | [AgentModelProvider.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-sdk/agent/AgentModelProvider.ts#L1207-L1323) 已捕获 `self`，在 `ReadableStream.start` 内用 `self.sessionId`，并保留非空断言、body 双写和 `Mcp-Session-Id` | [日志 7595/7607](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7595-L7607)：demo=`56052fe4…`/requestId=`131072`，test1=`2b90cfea…`/requestId=`131894` | **代码 + 实测通过** |
| 后端会话键派生与身份兜底 | [WebMCPController.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1266-L1336) 已按 body → header → params → query → `u:{userId}` → 未认证兼容键派生；严格模式入口存在 | 两条已认证请求均直接使用 body 的真实 sid；本日志未出现 `webmcp-default` 或缺 sid 兜底 WARN | **代码 + 实测通过** |
| `/events` 与 POST 同槽 | 控制器统一调用会话键解析 | [日志 7580/7587](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7580-L7587) 与上述 POST sid 一一对应 | **实测通过** |
| 事件桥按 sid + requestId 归属 | [sse_event_bridge.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj#L121-L218) 已有在途登记、同槽不覆盖、陈旧接管和 requestId 定向清理 | 初始化 [7906/7909](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7906-L7909)，清理 [8319](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L8319-L8320)/[8675](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L8673-L8676)；sid/requestId 各自匹配，无同槽冲突日志 | **代码 + 实测通过** |
| 聊天 checkpoint 分区 | [checkpoint_manager.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/checkpoint_manager.cj#L46-L178) 已写 `task_id=sessionId`、`creator=userId`，按 `agent_id+task_id` 读取并校验 creator，非法/空 sid fail-closed；聊天流式接线见 [WebMCPProtocol.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L1973-L1996) | 分区保存见 [8317/8673](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L8317-L8322)，第二轮过滤见 [9491/10160](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L9491-L9492) | **写入/过滤已证明；正向重载待证** |
| 同名 MAIN agent 任务隔离 | [agent_persistence_event_handler.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/agent_persistence_event_handler.cj#L54-L63) 的 `activeTasks` 已按 agent 会话上下文解析任务键 | task `7a7b3fe9…`、`2cdb4a5e…` 分别创建于 [7921/7925](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7921-L7925)，分别完成于 [8316](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L8315-L8320)/[8670](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L8669-L8676)，无互认或悬空 | **代码 + 实测通过** |
| RBAC per-agent token 上下文 | [http_tool.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/http_tool.cj#L19-L36) 已持有 `AgentSessionContext`，[token 注入段](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/http_tool.cj#L163-L179) 从实例上下文派生 tokenKey | 最新日志没有 `[HttpTool] Auto-injected Authorization` / `TokenManager` 记录 | **仅代码证明，未实测** |

## 10.3 chat 工程验收矩阵（本轮复核后）

| 用例 | 状态 | 证据与边界 |
|---|---|---|
| C0 新代码实际生效 | ✅ | 用户已重新构建运行；v1.10 的 `self` 修复后，原始 body 已出现两个真实 sid，不再是空 sid，也不存在旧包行为 |
| C1 body sid 非空互异 | ✅ **可直接关闭** | 原始 body [7595/7607](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7595-L7607)；无需再要求 DevTools 截图 |
| C2 hijack 隔离 | ✅ **可直接关闭** | [7724/7824](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L7724-L7824) 为两个不同 sid；`/events` 同 sid |
| C3 事件/答案归位 | ✅ | 用户确认 demo 收电影、test1 收北京天气；runtime 分别成功完成并清理各自 sid，两个 task 均 status=2 |
| C4 定向取消 | ⏳ | 日志虽有 `notifications/cancelled`，但没有“A 停止时 B 仍继续”的并发断言，且 requestId 精确取消尚未实现；不能由取消通知存在推定通过 |
| C5 能力不回退 | 🟡 部分覆盖 | 普通回答和 schemaJSON 输出存在；LRT `review_required`、前端 WebMCP 工具回传未覆盖，不能把普通 GenUI 输出等同于全部能力回归 |
| C6 历史隔离 | 🟡 **负向通过，正向待补** | 第二轮 body [9392](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L9392) 含 demo 自己的电影结果“奥德赛”，不含 test1 的天气提问；[9963](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log#L9963) 为新 sid 的金价问题。精确短语“查询明天北京的天气”全日志仅出现于 7607，天气结果标识 `city=101010100` 仅出现于 8661。**但没有分区历史 `loaded` 日志，且 9392 是前端请求体，不能拿其中的电影内容冒充服务端 checkpoint 重载证据** |
| C7 双入口一致 | ⏳ | 本次核心回归覆盖悬浮窗并发，不构成 chat 页与悬浮窗的同问题对比验收 |
| 断线续传 | ⏳ 单列 | 未执行 POST 中断后按 sid 的 `/events` 续传测试；该能力此前已明确为本期刻意降级，不得写成已支持 |
| 旧 checkpoint 不外泄 | ⏳ 单列 | 有 sid 白名单和 `task_id` 过滤的代码保护，但未用修复前旧行做定向验证 |

**chat 状态口径**：核心事故修复目标达成；P0 全量验收尚不能宣布完成。当前最重要的剩余项仍是 C6 的“服务端正确加载本人历史”正向验证，而不是重复验证已经通过的 sid/答案隔离。

## 10.4 RBAC 工程复核与 P1 闸口

| RBAC 验收项 | 本轮可继承的证据 | 判定 |
|---|---|---|
| AC-4 请求级真并发 | 两请求相隔约 44ms 进入，两个 `MainAgent runs` 交错；身份、答案、task 均各自闭环 | **普通聊天场景通过** |
| AC-9 双键 - 普通聊天 SSE | 真实 sid 贯穿 POST、`/events`、事件桥与清理，无 `webmcp-default` 塌缩 | **本轮覆盖部分通过** |
| AC-9 双键 - tool_call | 最新日志无 WebMCP `tools/call` / `WebMCPToolHelper` 回传证据；runtime 内部搜索/HTTP 工具不等于前端工具回传 | **未覆盖** |
| AC-9 键源 - token | `HttpTool` 的 per-agent 实现存在，但无 tokenKey/`Auto-injected` 运行日志 | **未覆盖** |
| P1 委托凭据 T-08~T-17 | [checklist.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/checklist.md#L23-L37) 仍未勾选 T-07/T-32 与 P0 闸口，P1 各项未开始 | **保持阻塞** |

因此，本轮结果可以订正 RBAC 文档中“请求级真并发仍完全未验证”的旧状态，但**不能把“答案没串”扩大解释为“tool_call 和 token 也没串”**。P0 全量通过前，不得进入涉及 DDL 与委托 token 的 P1 编码。

## 10.5 次生问题与文档纠偏

1. **checkpoint 仍有双写**：聊天分区保存之外，`AgentPersistenceEventHandler` 在 [onAgentEnd](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/agent_persistence_event_handler.cj#L269-L275) 又调用旧 3 参保存，日志对应 8321/8671 等 `partitioned=false`。其旧读取段 [149-154](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/bridge/agent_persistence_event_handler.cj#L149-L154) 当前只记录数量、没有传给 agent，故不能据此断言本轮仍串历史；但冗余行与旧消费者风险应另立清理任务。**若 C6 正向测试通过，本项不阻塞 P1；若失败，先排查本项与分区重载链路。**
2. **旧包根因结论作废**：§9.3/§9.4 曾判断 build 使用 11/17 旧包；后续 `test-report` §7.4、§9 已用 Vite alias、新断言实际触发和 `this` 绑定证据将其排除。后续排查不得再沿“重装 node_modules”方向重复消耗，正式根因以 `ReadableStream.start` 的 `this`/`self` 为准。
3. **测试文档状态需收敛**：`test-report.md` 顶部仍保留“真并发失败”的当前态警告，§10.2 仍写 C1/C2 未回传；本章之后应把失败记录保留为历史事故，同时将当前状态改为“核心通过、剩余项待验”，并同步 C1/C2 的日志直证。
4. **独立安全项**：日志 7589/7601 等仍输出完整 accessToken。不得在新文档中复制其值；建议在 P1 委托凭据阶段同步加入日志脱敏验收，避免委托 token 出现同类泄漏。该项与串号根因无关，不作为本轮返工理由。

## 10.6 拍板与执行顺序

### 决策：选 **1）先补 C6 等最小验收集，再进下一工程**

不选 2：C6 正向续史未闭环，RBAC 的 tool_call/token 也完全没有运行期证据，直接进 P1 会违反已写入 checklist 的 P0 闸口。

不选 3：次生双写、文档漂移和登录态 sid 快照观察项都不应无限扩大为“留守修完所有问题”。只有最小验收暴露实际缺陷时才回到对应实现修复；其余进入明确 backlog。

### 最小执行集（按顺序）

1. **直接登记已通过项**：用本日志关闭 C1/C2/C3，不再要求重复抓包或重复首轮并发。
2. **补 C6 正向续史**：沿 demo、test1 当前各自会话继续问“我上一轮问了什么？”。双方只能回答本会话上一轮问题，不得提及对方内容；同时必须回传对应 `Raw filter(agent_id+task_id)` 和 `WebMCPProtocol stream: loaded ... session <各自sid>`。若只有正确答案而没有 `loaded`，不得据此认定服务端 checkpoint 重载通过；若出现跨用户内容或无重载，先修 D2，再进 P1。
3. **补 C7 双入口**：同一账号分别经悬浮窗与 chat 页发同一问题，核对两入口 POST sid 非空、回答/卡片正常、取消带同一 sid；账号切换后不得复用旧 sid。
4. **合并补 RBAC AC-9 与 C5 工具项**：A/B 同时触发各自前端 WebMCP 工具，断言 tool_call 结果只回传本 sid，且另一方无该工具卡片/结果。
5. **补 RBAC token 键专项**：A/B 各触发需要登录态的出站 HttpTool，核对日志分别派生 `u:{A}`、`u:{B}`，无互相覆盖，无全局默认 token 回退。
6. **同步文档后开 P1**：更新两个工程的 `test-report.md` 与 RBAC `checklist.md`，只在上述证据齐全后进入 T-08。chat 工程未覆盖的断线续传、旧数据定向验证和 requestId 精确取消继续保留为未完成项，不因 P1 启动而自动关闭。

**最终边界**：本轮可以宣布“多用户普通聊天串号已修复”，不能宣布“chat 全量验收完成”或“RBAC P0 全量通过”。方案 1 的目的正是用最小补证把这三件事区分清楚，而不是继续扩修或绕过闸口。
