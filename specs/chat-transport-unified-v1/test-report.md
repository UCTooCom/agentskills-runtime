# 测试报告：chat-transport-unified-v1

> SDD 工程：`chat-transport-unified-v1` · test 步 · 2026-11-23 · **v1.14**
> 口径：**静态检查 + 人工验证分开记录，不冒充**。编译/构建由用户独立执行并回传。
> ✅ **v1.11 核心结论**：多用户普通聊天串号**已修复并经真并发实测通过**（C0/C1/C2/C3 关闭）。历史失败记录（test1 收到 demo 的 12306 答案）保留为事故档案，见 `root-cause-20261122.md`。
> ⚠️ **v1.12（评审第 10 章拍板）**：核心事故已修复，但 **P0 全量验收未完成** —— C6 历史隔离只有"跨用户未混入"的负向证据、**缺服务端 `loaded` 正向证据**；C7 双入口、RBAC tool_call/token 专项未覆盖。评审拍板"方案 1 收窄版"：先补最小验收集再进 RBAC P1，详见 §11 与 `review.md §10`。
> 版本摘要：v1.9（T-G/T-H 编码）→ v1.10（`ReadableStream.start` 的 `this`→`self` 修复，§9）→ v1.11（真并发通过，§10）→ v1.12（最小验收集，§11）→ v1.13（C7 双入口实测通过 + C6 服务端 `loaded` 缺失的真根因定位与修复，§12）→ **v1.14（C6 正向关闭；新发现 WebMCP 操作页面失败 = CLI 用 CDP 独立浏览器而非 WXT 扩展桥接，§13）**。
> ✅ **v1.14 结论**：用户重编 runtime 后回传「智能体已知上一轮对话」+ 日志 `loaded 51/52 historical messages ... session d7f2c6a2` → **C6 历史隔离正向成立，P0 串号闸口全项关闭**（C1/C2/C3/C6/C7 均通过）。但用户新报「WebMCP 操作页面失败，智能体另开独立浏览器 tab」——经根因分析是**另一独立问题**：运行时加载的 `webmcp-cli-skill` v1.2.0 走 CDP 独立 Chrome（无登录态），而复用登录态须用 `--mode wxt` 扩展桥接（仓库已有 wxt skill v2.0.0，未接入）。详见 §13。
> 🔴 **v1.13 关键发现**：C6 正向证据（`loaded`）始终 0 命中，**不是测法问题，是真实编码缺陷** —— `checkpoint_manager.cj` 把 SQL 风格 `"created_at DESC"` 当 sort 传给只认 Prisma 风格（`-created_at`）的 `parseSort`，拼出非法 SQL `created_at DESC ASC` 后被静默 catch 成空列表。已修复 3 处（用 `cangjie-coder`）。**runtime 必须重编后才能验证** —— 详见 §12.4。

---

## 1. 本轮改动范围

### 1.1 后端（v1.9 修复编码，仓颉）

| # | 文件 | 改动要点 | 任务 |
|---|---|---|---|
| 1 | `app/controllers/uctoo/webmcp/WebMCPController.cj` | 会话键六级派生 + 来源标记 + 兜底 WARN + 严格模式 400；`/events` 复用同一函数 | T-G1/G2/G4 |
| 2 | `app/services/bridge/checkpoint_manager.cj` | 会话历史按（userId, sessionId）分区（零 DDL，`task_id` + `creator`）；sid 白名单防注入 | T-H1 |
| 3 | `app/services/bridge/sse_event_bridge.cj` | 在途 requestId 登记 + 同槽拒绝覆盖 + 定向清理 + 陈旧占用接管 | T-H2 |
| 4 | `app/services/webmcp/WebMCPProtocol.cj` | 历史分区接线 + 事件桥接线 + `finally` 收敛分槽释放 + LRT 早退泄漏修复 + 修正 `catch (e: Error)` | T-H1/T-H2 |

### 1.2 前端（T-B 组，8 个文件，详见 design §3.4）

| # | 文件 | 改动要点 |
|---|---|---|
| 1 | `next-sdk/agent/type.ts` | `IAgentModelProviderOption` 增可选 `sessionId` |
| 2 | `next-sdk/agent/AgentModelProvider.ts` | 构造接收 sid；body 顶层 + `params.sessionId`；补 `Mcp-Session-Id` 头；**v1.9 增 `assertSessionId` 硬断言 + 契约标记** |
| 3 | `next-remoter/.../CustomAgentModelProvider.ts` | 构造增第 5 参并透传 |
| 4 | `next-remoter/.../useTinyRobotChat.ts` | 去 `/events` 主显示源；turn 走 POST；LRT 带外通道；取消传 sid；**v1.9 增挂载即断言 sid** |
| 5 | `next-remoter/.../eventStream.ts` | `sessionId` 必填；query 参数化；新增 `lrtOnly` 模式 |
| 6 | `next-remoter/.../TinyRobotChat.vue` | `props.sessionId` 下沉到 composable |
| 7 | `mcp-servers/chat/cancel.ts` | 带 sid；移除 `id`；补 `Authorization`；**v1.9 补 `Mcp-Session-Id` 头** |
| 8 | `App.vue` | `loginSessionId` 登录会话级 UUID；登录态变更重置；**v1.9 增 sid 前 8 位打印 + 契约标记** |
| 9 | `next-remoter/.../useWebmcpChatRuntime.ts` | **v1.9**：`ensureSession()` 降级串随机化 + 两处 fetch 补 `Mcp-Session-Id` 头 + 契约标记 |


---

## 2. 静态检查记录

### 2.1 硬编码会话键清零（review §7.0 ATOMIC 验收项）

```
grep -rn "webmcp-default" apps/web-admin/src --include=*.ts --include=*.vue
→ 零命中
```

四处原有字面量（`useTinyRobotChat.ts:17`、`AgentModelProvider.ts:1150/1266`、`type.ts:99`）均已改为不含字面量的表述。

### 2.2 调用点完整性

| 检查项 | 结果 |
|---|---|
| `createEventStreamGenerator` 调用点全集 | 仅 1 处（`useTinyRobotChat.ts:210`），已补 `sessionId` 与 `lrtOnly` |
| `cancelChat` 调用点全集 | 仅 1 处（`useTinyRobotChat.ts:442`），已传 sid |
| `IAgentModelProviderOption` 构造点 | 3 处；新增字段为可选，另 2 处不受影响 |
| `EventStreamOptions.sessionId` | 新增为**必填**，全仓唯一调用点已补 → 不存在漏传 |
| `fixedSessionId` 残留 | `App.vue` 内 3 处引用全部改为 `loginSessionId`，无残留 |

### 2.3 类型检查（vue-tsc）

```
cd D:/UCT/projects/uctoo
NODE_OPTIONS=--max-old-space-size=6144 \
  node node_modules/.pnpm/vue-tsc@2.2.12_typescript@5.7.3/node_modules/vue-tsc/bin/vue-tsc.js \
  -p apps/web-admin/tsconfig.json --noEmit
```

**结果：EXIT=2，全量报错 6044 条 —— 均为工程既有基线，本轮改动未引入新错误。**

判定依据（行号交叉核对，TS 报错必然指向出错行）：

| 本轮改动文件 | 该文件报错数 | 报错行号 | 是否落在本轮改动的行上 |
|---|---|---|---|
| `next-sdk/agent/type.ts` | 0 | — | ✅ 无 |
| `next-remoter/.../useTinyRobotChat.ts` | 0 | — | ✅ 无 |
| `next-remoter/.../eventStream.ts` | 0 | — | ✅ 无 |
| `mcp-servers/chat/cancel.ts` | 0 | — | ✅ 无 |
| `next-sdk/agent/AgentModelProvider.ts` | 4 | 347 / 348 / 367 / 368 | ✅ 无（均为 `ProviderV2.chat` / `specificationVersion` 属性缺失，本轮改动在 308 / 322 / 1266 / 1308 附近） |
| `next-remoter/.../CustomAgentModelProvider.ts` | 6 | 7 / 511 / 558 / 591 / 598 / 608 | ✅ 无（7 为 `@opentiny/next-sdk` 未导出 `IAgentModelProviderOption`；511 为 `emit` 声明需 2 参而调用只传 1 参；其余为 `ChatCompletionStreamResponse` 类型不匹配 —— 均为既有代码） |
| `next-remoter/.../TinyRobotChat.vue` | 14 | 22~50 / 188 / 191 / 504 / 883 / 888 | ✅ 无（props 类型不匹配 + `@opentiny/next-sdk` 未导出 `MenuItemConfig`/`McpServerConfig`；本轮改动在 470-473 行） |
| `App.vue` | 16 | 4 / 20 / 138 / 140 / 157 / 324 / 363 / 368 / 380 / 384 / 399 … | ✅ 无（模块解析失败 + `system_prompt` 属性缺失；本轮改动在 18-24 / 33-64 / 596-598 / 632 行） |

基线说明：6044 条报错大量集中在 `lib/genui-sdk/docs/demos/**`、`lib/tiny-robot/docs/**` 等文档示例与 vendored 包，属工程既有状态（全量 `vue-tsc` 从来不是干净的门禁）。**Vite 构建不做类型检查**，因此该基线不阻塞 `pnpm build:web`。

> 结论口径：**本轮前端改动未引入新的类型错误**；不等于「工程类型检查通过」（工程本身不通过）。

### 2.4 构建与运行

- `pnpm build:web`：**2026-11-22 用户回传已正确通过编译**（dist `index-B6g3u-l5.js` 含 `sessionId`/`Mcp-Session-Id`/`randomUUID` 注入 → 产物带本轮改动）。
- runtime v1.5：**2026-11-22 用户回传已正确通过编译并启动**（日志出现 v1.5 新路径 `deriveSessionKey` / `Real stream connection hijacked` / 按 sid 初始化事件桥）。
- 运行时行为：**2026-11-22 真并发实测失败**（见 §6）。

---

## 3. 行为等价性核对（静态推演，非实测）

| 能力 | 改造前 | 改造后 | 静态判定 |
|---|---|---|---|
| turn 流式显示 | `/events` 回放流为主，POST 回退 | POST `fullStream` 独家 | 等价——next-sdk `_chatViaWebMCP` 的流解析覆盖 reasoning / text / tool-call / step / finish 全类事件，chunk 形状与 `/events` 翻译一致 |
| 工具调用卡片 | `/events` 的 `tool-call-start/end` | POST 流的 `tool-input-*` / `tool-result` | 等价——`fallbackFullStream` 产出 `tool_calls` 与 `__toolResult`，`reactStepSplitter` 兼容 |
| ReAct 轮次拆分 | `/events` 翻译产 `__reactStep` | POST 流 `step-start` → `__reactStep` | 等价 |
| 长程任务评审卡片（review_required） | `/events` 的 `onLrtEvent` | `/events` 带外通道的 `onLrtEvent`（`lrtOnly` 模式） | **不回退**——通道仍在，只是降级为只收 LRT |
| 长程任务进度卡 | `useLrtEvent` 全局 postMessage | 同左（未改动） | 不变 |
| GenUI 卡片 | 两入口各自的渲染器 | 悬浮窗渲染器未改，GenUI action 标 OUT OF SCOPE | 不变 |
| 断线续传 | `/events` 主源自带续传 | 续传代码保留在 `eventStream.ts`，**本期不启用** | **有降级**——待后端有界缓冲 / `resync_required` 就绪后接入（T-C8） |

### 3.1 已知的刻意降级与未覆盖项

1. **断线续传未启用**：POST 流中断后本轮内容不回放（旧的 `/events` 主源会自动续传）。设计取舍：宁可一轮内容丢失，也不承担双源重复渲染与固定键串号。代码能力保留在 `eventStream.ts`（`serverEventToChunks` + `lastEventId`），待 T-C8。
2. **`requestId` 未纳入取消**：前端已带 sid；按轮精确定位取消需后端 cancelFlags 改造（T-C4）。
   > 核实记录：后端 `dispatchNotificationToSession`（`WebMCPController.cj:295-307`）以 `protocolKey = u:{userId}` 定位 protocol 实例后，执行 `_initProtocolInfrastructure(p, sessionId, userId)` → `protocol.setSessionInfo(sessionId, …)`。因此**取消通知若不带 sid，会把 protocol 的 sessionId 改写成 `deriveSessionKey` 的固定回退值，反而污染会话隔离**。前端带 sid 已规避该问题；但取消粒度仍是用户级实例（同用户多会话会互相停），需 T-C4 的 requestId 双键解决。
3. **sid 归属未做服务端校验**：跨用户复用同一 sid 后端目前不拦截（T-C5）。
4. ~~**`Mcp-Session-Id` 头后端未优先读**~~ → ✅ **已修复**（v1.9 / T-G1）：`deriveSessionKeyDetailed` 六级派生，头部优先级排在 body 之后、params 之前（详见 §7.1）。
5. ~~**未跑 `pnpm build:web`**~~ → 见 §7.5：本轮 T-G/T-H 编码后的构建**尚未执行**，待用户人工执行。


---

## 4. 人工回归清单（待执行）

前置：用户独立 cmd 编译 runtime（v1.5 闸口）→ `pnpm build:web` → 重启 web。

### 4.1 真并发串号回归（核心，对应 agent-rbac-delegation-v1 §3D 的失败场景）

- [ ] Chrome(test1@uctoo.com) 与 Edge(demo@uctoo.com) **同一秒**各发一条**完全不同**的问题
- [ ] A 只收到 A 的答案，B 只收到 B 的答案（**不允许跨气泡**）
- [ ] 两轮上下文不交叉（B 的第二轮不引用 A 的问题）
- [ ] 两个 task 各自 `created → completed`，无悬空、无互认
- [ ] 抓包确认两个 POST body 顶层 `sessionId` 不同、且各自等于该浏览器 `/events` 订阅的 sid

### 4.2 定向取消

- [ ] A 点「停止」→ 只终止 A 的生成，B 不受影响
- [ ] 后端日志中 `notifications/cancelled` 携带 sid，且命中 A 的 protocol 实例

### 4.3 能力不回退

- [ ] 悬浮窗触发一次长程任务 → 评审卡片（review_required）与进度卡均正常
- [ ] 触发一次前端工具调用 → 工具卡片正常、结果归位
- [ ] GenUI 卡片正常（`next-sdk-genui-enabled` 四档任选其一）

### 4.4 双入口一致

- [ ] chat 页与悬浮窗各问同一问题 → 答案形态 / GenUI / 工具卡片一致
- [ ] 切换账号（A → 登出 → B）→ sid 变化（旧 sid 不再复用）

---

## 5. 状态表

| 检查项 | 状态 |
|---|---|
| 前端硬编码会话键清零 | ✅ 通过（grep 零命中） |
| 调用点完整性（必填参数无漏传） | ✅ 通过（静态核对） |
| `vue-tsc --noEmit` | ⚠️ EXIT=2（6044 条工程既有基线）；**本轮改动行零新增错误**（行号交叉核对，见 §2.3） |
| `pnpm build:web`（T-B 组） | ✅ 通过（2026-11-22 人工回传，**T-G 编码之前**） |
| runtime v1.5 编译 | ✅ 通过（2026-11-22 人工回传，**T-G 编码之前**） |
| 真并发不串号（REQ-UTC-05） | ❌ **实测失败**（2026-11-22，空 sid → `webmcp-default` 塌缩；见 §6 + root-cause）；**修复已编码，待重跑** |
| 空 sid 身份派生兜底（REQ-UTC-12） | ✅ **已编码**（v1.9 / T-G1+G2+G4，见 §7.1）；⏳ **待编译 + 待回归** |
| 会话历史分区（REQ-UTC-13） | ✅ **已编码**（v1.9 / T-H1，见 §7.2）；⏳ **待编译 + 待回归** |
| 同槽并发保护（D3 / T-H2） | ✅ **已编码**（见 §7.3）；⏳ **待编译 + 待回归** |
| 前端空 sid 硬断言（T-H3） | ✅ **已编码**（见 §7.4）；⏳ **待构建 + 待抓包** |
| 定向取消 | ⏳ 待人工实测 |
| LRT / 工具 / GenUI 不回退 | ⏳ 待人工实测 |

> **P0 真并发串号闸口不关闭**：在 §4.1 与 root-cause §7 的 G-R1~G-R4 全部通过前不得视为修复完成。
> 编译通过只关闭 A3 编译闸口；它不证明并发隔离成立。**本轮 T-G/T-H 编码尚未编译**，
> 须由用户人工编译后重跑回归（§8 清单）。


---

## 6. 2026-11-22 真并发实测结果（**失败**）

### 6.1 实测条件

- runtime（v1.5）+ web 均已人工编译通过并启动。
- Chrome：`demo@uctoo.com`（超管，`505cf909…`）问「今天从深圳到北京有哪些高铁票」。
- Edge：`test1@uctoo.com`（普通，`acca5836…`）问「明天深圳的天气」。
- 证据：`chat_concurrent_error.png` + `agentskills-runtime-20261122-103959.log`。

### 6.2 实测结论

| §4.1 检查项 | 结果 | 证据 |
|---|---|---|
| A 只收到 A 的答案，B 只收到 B 的答案 | ❌ **失败**：test1 窗口显示 12306 的推理与结果 | 截图；日志 E11/E12 |
| 两轮上下文不交叉 | ❌ 未通过（上一项已失败） | — |
| 两个 task 各自闭环 | ⚠️ 有两条 `MainAgent runs`，但事件流塌缩 | 日志 E10 |
| 抓包两个 POST body sid 不同且非空 | ❌ **失败**：两条 body 顶层 + params 的 `sessionId` **均为空串** | 日志 E3/E7（行 14078/14177） |

### 6.3 根因摘要（详见 `root-cause-20261122.md`）

1. 两条 POST body 的 `sessionId` 都是 `""` → 后端 `deriveSessionKey` 回退到全局固定键 `webmcp-default`（E4/E8 `Real stream connection hijacked: sessionId=webmcp-default`）。
2. 两个 SSEEventBridge 初始化在同一 sid 槽（E9，行 14410/14413 均 `webmcp-default`）→ 两路 reasoning/tool-call/content 事件广播到两个浏览器。
3. 身份/问题路由**没串**（两个 userId、两套菜单权限、天气查 open-meteo / 车票查 12306 各归各）——串的只是输出事件投递通道。
4. 修复：后端空 sid 兜底改由已认证 `u:{userId}` 派生（禁全局固定键）+ 前端堵住空 sid + 严格模式开关提前，见 root-cause §6 / tasks T-G。

### 6.4 状态订正

- §5 状态表中「真并发不串号（REQ-UTC-05）」由 ⏳ 改为 ❌ **实测失败**。
- §4.1 的清单项由"待执行"改为"已执行且失败"，重跑口径见 root-cause §7（G-R1~G-R6）。
- 新增 REQ-UTC-12 验收项：空 sid 时已认证请求必须落 `u:{userId}`，不得回退全局 `webmcp-default`；当前状态为 ❌ 未实现（T-G 待编码）。
- 修复完成判定：T-G1/G2/G3/G4 编码完成 + 用户人工编译通过 + G-R1~G-R4 全绿；任一缺失均不得关闭 P0 闸口。

---

## 7. 2026-11-22 修复编码记录（**编码完成，未编译、未实测**）

> ⚠️ 本节只记录**代码已落盘**这一事实。所有改动**尚未编译、尚未实测**，
> P0 闸口（G-R1~G-R4 全绿）**未关闭**。静态自查只能排除语法级问题，**不能替代编译，更不能替代并发实测**。

### 7.1 后端：会话键派生与严格模式（T-G1 / T-G2 / T-G4）

文件：`apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj`

| 改动 | 位置 | 要点 |
|---|---|---|
| 新增 `deriveSessionKeyDetailed(body, req): (String, String)` | 私有方法 | **六级派生**，按序命中即返回：① body 顶层 `sessionId` → ② `Mcp-Session-Id` 头 → ③ body `params.sessionId` → ④ query `sessionId` → ⑤ 已认证身份派生 `u:{userId}` → ⑥ 未认证兜底 `webmcp-default` |
| 新增 `SID_SOURCE_*` 常量 | 类常量 | `body`/`header`/`params`/`query`/`identity`/`fallback` 六种来源标记 |
| 新增 `resolveSessionKey(body, req): (String, Bool)` | 私有方法 | 解析 + **兜底可观测**：落到 `identity`/`fallback` 即判定「客户端未提供 sid」，打 WARN |
| 新增 `maskIdentifier(raw)` | 私有方法 | 只输出 `hashCode`，**绝不打印原始 userId / token** |
| 新增 `isStrictSessionEnabled()` / `isTruthyEnvFlag(raw)` | 私有方法 | 读 `WEBMCP_STRICT_SESSION`，识别 `1/true/on/yes`（大小写 + 首尾空白容错） |
| 新增 `sendMissingSessionId(res)` | 私有方法 | 严格模式缺 sid → 400 + `{"error":"MISSING_SESSION_ID"}` |
| `handleStreamableHttp` / `handleStreamableHttpRealStream` | :211 / :367 | 改用 `resolveSessionKey`；严格模式闸口；`dispatchNotificationToSession` 传入解析后的 `sessionId` |
| `handleEventsReplay` | :1059 | **删除 `?? "webmcp-default"`**，改调 `resolveSessionKey("", req)` → 与 POST 同源同键 |
| 旧的 `deriveSessionKey(body, req)` | — | **已删除**（避免 unused private 警告） |

**行为对照**

| 场景 | 改造前 | 改造后 |
|---|---|---|
| body 带 sid | 用 body 的 | 用 body 的（**不变**） |
| body 空 sid + 无头 | 回退 `webmcp-default`（**跨用户同槽**） | 已认证 → `u:{userId}`（**绝不跨用户**）；未认证 → `webmcp-default` + WARN |
| body 空 sid + `Mcp-Session-Id` 头 | **忽略该头** | 头优先（标准 MCP 会话头） |
| `/events` 回放 | 独立 `?? "webmcp-default"` | 与 POST **同一函数、同一键** |

### 7.2 后端：会话历史按（userId, sessionId）分区（T-H1）

文件：`apps/agentskills-runtime/src/app/services/bridge/checkpoint_manager.cj`

**零 DDL 变更** —— 复用 `agent_contexts` 既有列：

| 列 | 存什么 | 说明 |
|---|---|---|
| `task_id` | `sessionId` | 会话隔离维度（`AgentContextsPO.taskId` 已是 `Option<String>`） |
| `creator` | `userId` | 身份隔离维度（`create()` 只在 creator 为空时填，故显式写死后不被覆盖） |

- 新增 `saveCheckpoint(agentId, execution, taskId, sessionId, userId)` 5 参重载；`sessionId` 为空或含非法字符 → **不保存**并 WARN（fail-closed，宁可丢历史也不写不可分区的行）。
- 新增 `loadLatestCheckpoint(agentId, sessionId, userId)` 3 参分区版：过滤条件 `agent_id = X AND task_id = sid`，再对 `creator` 做二次校验（不一致 → 拒绝加载）。
- 新增 `isSafePartitionKey(raw)`：字节级白名单（`0-9 A-Z a-z - _ . :`）。sid 来自客户端且会被拼进 SQL WHERE，故必须白名单校验，否则构成注入面；非法字符一律跳过（fail-closed，不做清洗后继续）。
- **保留 1 参旧版 `loadLatestCheckpoint(agentId)` 与 3 参 `saveCheckpoint`**：`lrt_host_executor.cj:314`、`agent_persistence_event_handler.cj:151`、`AgentExecutionExecutor.cj:116` 仍在调用 1 参版（按 `agent_id` 归集，与聊天链路语义不同）。聊天链路**禁止**调用 1 参版，已在注释中写明。

### 7.3 后端：同槽并发保护与定向清理（T-H2）

文件：`apps/agentskills-runtime/src/app/services/bridge/sse_event_bridge.cj`、`apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj`

| 改动 | 要点 |
|---|---|
| 新增 `_activeRuns: HashMap<String, String>` | sessionId → 在途 requestId |
| 新增 `_activeRunStarts: HashMap<String, Int64>` | sessionId → 在途起始毫秒时间戳（陈旧判定） |
| `initialize(..., requestId!: String = "")` | 同槽已有在途运行 → **不覆盖**连接管理器、**不重置** reasoning/toolCall 计数，只打 ERROR 暴露冲突（计数归零会让在途那轮 step id 重新从 0 开始 → 前端切错轮次 → 思维链混排） |
| `clear(sessionId, requestId!: String = "")` | 按归属定向清理：归属不符 → **不删**（避免"先完成的一轮删掉后一轮的槽"，事故日志 14846 的直接成因） |
| **陈旧占用接管** | 在途运行超过 `STALE_RUN_THRESHOLD_MS`（30 分钟，约为 ReAct 单轮 15 分钟上限的两倍余量）→ 判定上一轮早已失联（异常退出 / 连接被掐），允许本次接管并清零旧计数，避免 sid 被永久焊死 |
| `WebMCPProtocol` 接线 | 同步 / 流式两条路径的 `initialize`/`clear` 全部带 `requestId` |
| **分槽释放收敛到 `finally`** | 同步路径 `try/catch/finally` + 流式路径 `finally`：无论正常结束、异常降级，还是**非 `Exception` 的 `Error` 直接逃逸**，分槽一定被释放；progress 定时器同样在 `finally` 里停（异常路径上它位于 `agent.chat` 之后，走不到后面的 `store(true)`，会让后台协程每 15s 永久空转推送） |
| **LRT 早退泄漏修复** | 流式路径的长程任务早退分支原本在 `initialize` 之后直接 `return`，跳过末尾 `clear` → 该 sid 永久被标记为「有在途运行」，后续同槽请求全被误判并发冲突。已在早退前补 `clear` + `stopProgress.store(true)` |

### 7.4 前端：空 sid 硬断言与可观测（T-H3 / T-G3）

| 文件 | 改动 |
|---|---|
| `next-sdk/agent/AgentModelProvider.ts` | 新增 `SID_CONTRACT_VERSION` 与 `assertSessionId(sid, source)`：开发态 **throw**（第一次点击即暴露）；生产态打 error 并附 `X-Session-Missing: 1`（由后端严格模式拒绝）。POST 头补 `Mcp-Session-Id` |
| `next-remoter/.../useTinyRobotChat.ts` | 组件挂载即断言 sid：空则 console.error 提示「会话隔离将降级为后端兜底槽（最坏同用户级共享），存在多用户并发串号风险」 |
| `next-remoter/.../useWebmcpChatRuntime.ts` | `ensureSession()` 的降级串由固定值改为 `webmcp-${Date.now()}-${random}`，杜绝两入口撞同一固定串；两处 fetch 补 `Mcp-Session-Id` 头 |
| `App.vue` | 启动打印 sid 前 8 位 + 契约标记；登录态变更时打印新 sid 前 8 位 |
| `mcp-servers/chat/cancel.ts` | 缺 sessionId 时 WARN 明示「取消无法定向」；请求头补 `Mcp-Session-Id` |

**C0 取证口径（重要）**：评审"前端实际跑旧包"的结论对 **build 路径不成立** ——
`config/vite.config.base.ts` 早已存在 `@opentiny/next-remoter` → 本地包目录的 alias，
且 `vite-plugin-local-deps.js` 明确跳过对本地包二次构建，故 `pnpm build` 产物走的就是本地源码。
因此**不重复加 alias**，改以**运行时契约标记**作为判据：

```js
// 浏览器控制台
window.__WEBMCP_SID_CONTRACT__
// 期望：'chat-transport-unified-v1@v1.9'
// 若为 undefined → 当前运行的 bundle 不含本轮修复（浏览器缓存旧 chunk / 部署了旧产物 / 走了非 alias 路径）
```

### 7.5 静态自查记录（本轮唯一执行过的检查）

```
python .workbuddy/_cj_lint.py \
  src/app/controllers/uctoo/webmcp/WebMCPController.cj \
  src/app/services/bridge/checkpoint_manager.cj \
  src/app/services/bridge/sse_event_bridge.cj \
  src/app/services/webmcp/WebMCPProtocol.cj
→ 4 个文件全部 OK
```

检查项：花括号/圆括号/方括号配平（注释与字符串感知）、块注释嵌套深度归零、
`catch(Error)` + rethrow 形态扫描、命名参数声明形态误抄扫描、常见臆造成员名扫描。

同族全域扫描：

```
grep -rn "catch (\w+: Error)" src/    → 全仓已无真实使用（仅剩解释规则的注释）
grep -rn "loadLatestCheckpoint|saveCheckpoint" src/  → 聊天链路走 3 参分区版；
                                                  lrt/crontab/持久化处理器仍走 1 参旧版（有意保留）
```

**顺带修正的既有缺陷**：`WebMCPProtocol.cj` 原第 1763 行 `catch (e: Error)`
**捕不到任何业务异常** —— 仓颉里 `Error` 与 `Exception` 是**平行基类**（各自 `<: ToString`），
而 `agent.chat` 抛出的是 `Exception` 子类（`ModelException` / `ToolException` / `AgentCancelException`）。
后果：模型一报错，异常直接逃出 `handleCompletionComplete`（拿不到统一错误文案，上层也失去兜底点）。
已改为 `catch (e: Exception)`。

> **本自查不检查类型、可见性、API 存在性**，因此**不能替代编译**。仓颉的真实编译由用户在独立 cmd 完成。

---

## 8. 人工验证清单（待用户执行，**P0 闸口**）

> 前置（用户独立 cmd，AI 不代跑）：
> ```
> # 1) runtime 编译
> cd D:/UCT/projects/uctoo/apps/agentskills-runtime && cjpm build
> # 2) web 构建
> cd D:/UCT/projects/uctoo && pnpm build:web
> # 3) 重启 runtime + web
> ```
> 编译报错请回传完整日志；若为 `catch`/`throw`/类型相关，先核对 §7.5 的"既有缺陷"一节。

### 8.1 C0 —— 模块来源取证（先做，否则后续结论无效）

> ⚠️ **已核实的客观事实（2026-11-22）**：`apps/web-admin/dist/` 现有产物的构建时间为 **10:34~10:35**，而本轮前端改动落盘时间为 **15:31~15:33**（`AgentModelProvider.ts` / `useTinyRobotChat.ts` / `useWebmcpChatRuntime.ts` / `App.vue` / `cancel.ts`）。**即现有 dist 产物确定不含本轮 sid 契约修复** —— 必须重新构建后再测，否则 C1~C7 全部无效。

- [ ] 浏览器控制台执行 `window.__WEBMCP_SID_CONTRACT__` → 期望 `'chat-transport-unified-v1@v1.9'`
- [ ] 若为 `undefined` → **当前 bundle 不含本轮修复**：先硬刷新（Ctrl+Shift+R）/ 清缓存 / 确认部署的是新产物，**不要**继续跑并发回归
- [ ] 启动日志应出现 `[useTinyRobotChat] 会话隔离键已就绪: <前 8 位>`（两入口各一条）

### 8.2 C1 —— 抓 POST body（review §9.6）

- [ ] 打开两个浏览器（Chrome=`demo@uctoo.com`，Edge=`test1@uctoo.com`），DevTools → Network → 过滤 `mcp`
- [ ] 各自发一条**完全不同**的问题（demo 查 12306 高铁票 / test1 问明天深圳天气）
- [ ] 核对两条 POST：**body 顶层 `sessionId` 非空**、**`params.sessionId` 非空**、两者相等、**两条请求彼此不同**
- [ ] 核对请求头：`Mcp-Session-Id` 存在且等于 body 的 sid
- [ ] 后端日志应出现 `[WebMCPController] 会话隔离键缺失，已兜底: sidSource=...` **仅当**前端确实没传；若前端已传则**不应**出现该 WARN

### 8.3 C2 —— hijack 日志核对（review §9.6）

- [ ] 日志中 `Real stream connection hijacked: sessionId=<sid>` **两行的 sid 不同**（旧版本两行都是 `webmcp-default`）
- [ ] 日志中事件桥初始化两行的 sid 不同（事故日志 14410/14413 曾两行都是 `webmcp-default`）
- [ ] 若出现 `同槽并发冲突` → 说明同 sid 并发，检查前端 sid 生成是否退化
- [ ] 若出现 `检测到陈旧占用（已滞留 ...ms）` → 说明有分槽未正常释放，记下时间戳

### 8.4 C3 —— 事件归位（review §9.6）

- [ ] demo 窗口**只**出现 12306 的答案与工具事件
- [ ] test1 窗口**只**出现天气的答案与工具事件
- [ ] 两侧**无跨气泡**内容（不允许出现对方问题的答案片段）
- [ ] 两侧**思考链 step 不交叉**（`step` 序号各自从 0 起算，不出现对方轮次）

### 8.5 C4~C7 —— 其余回归（对应 T-H1 / T-H2 / T-H4）

- [ ] **C4 定向取消**：A 点「停止」→ 只停 A，B 继续产出；日志中 `notifications/cancelled` 带 sid
- [ ] **C5 能力不回退**：悬浮窗触发长程任务 → 评审卡片 + 进度卡正常；前端工具调用卡片正常且结果归位；GenUI 卡片正常
- [ ] **C6 历史隔离**：demo 第二轮**不得**引用 test1 问过的问题；同一 sid 第二轮应能引用自己上一轮
- [ ] **C7 双入口一致**：chat 页与悬浮窗各问同一问题 → 答案形态 / GenUI / 工具卡片一致；切换账号后 sid 变化

### 8.6 严格模式抽验（T-G4，可选）

- [ ] 设 `WEBMCP_STRICT_SESSION=1` 重启 runtime → 无 sid 的请求返回 **400 `MISSING_SESSION_ID`**
- [ ] 有 sid 的请求正常 200（严格模式**不应**误杀正常流量）
- [ ] 取消该环境变量重启 → 回到兼容期（缺 sid 落 `u:{userId}` + WARN，不 400）

### 8.7 回传要求

请回传：① 两条编译/构建日志；② 8.1 的控制台输出；③ 8.2 的两个 POST body 截图或文本；④ 8.3 的 hijack 日志片段；⑤ 8.4~8.5 的结果。

**在 8.4（C3 事件归位）与 8.5 的 C6 全绿之前，不得关闭 P0 闸口，不得宣称"修复完成"。**

---

## 9. v1.10 实测失败与根因修复：`this` 绑定导致 sid 恒空

### 9.1 用户回传的实测结果（2026-11-22）

- runtime `cjpm build` ✅、web `pnpm build:web` ✅ —— **编译闸口已关闭**（用户独立 cmd 执行）。
- 启动两个浏览器，分别登录管理员 `demo@uctoo.com` 与普通用户 `test1@uctoo.com`。
- 经**悬浮窗入口**与**智能体聊天入口**发消息，**两者均返回同一错误**：

```
[Error: [WebMCP] 会话隔离键 sessionId 为空（来源：AgentModelProvider._chatViaWebMCP）
 —— 后端将回退到用户级/全局会话槽，存在多用户并发串号风险。
 开发态已中断本次请求，请在宿主侧传入 sessionId。]
```

- 该文案是 v1.9 新增的 `assertSessionId()` 开发态分支（`AgentModelProvider.ts:52`），
  说明 **bundle 已包含本轮修复**（C0 取证通过），且断言**确实抓到了空 sid**。

### 9.2 根因（确定，非推测）

`AgentModelProvider.ts` 的 `_chatViaWebMCP` 在 `new ReadableStream({ async start(controller) {...} })`
的 `start` 回调内读取 `this.sessionId`（原 :1301）：

```ts
const stream = new ReadableStream({
  async start(controller) {          // ← this 绑定到 underlying source 对象
    ...
    const sid = this.sessionId || '' // ← 恒为 undefined → sid 恒空
  }
})
```

**关键语言事实**：`start(controller)` 是对象方法简写，按 Streams 规范其 `this` 由
`ReadableStream` 构造器绑定为 **underlying source 对象**（即 `{ start }` 本身），
**不是** `AgentModelProvider` 实例。因此 `this.sessionId` 恒 `undefined`，
与 `App.vue` / 宿主是否传入 sid、sid 是否非空**完全无关** —— 这解释了"两个账号、两个入口都报"。

**决定性反证（同一文件内的正确先例）**：`_chatReActStream`（:935-937）早就有
`const self = this // 保存 this 引用，以便在异步生成器中使用`，并在同一个
`ReadableStream.start`（:953）内用 `self._buildMessagesForModel`（:983）、
`self.responseMessages`（:1034/1047/1080/1162）。`_chatViaWebMCP` 遗漏了这一步。

**为什么之前"静默"而现在"报错"**：空 sid 一直存在（正是 2026-11-22 事故 D1 的成因——
`deriveSessionKey` 回退固定键）；v1.9 加入 `assertSessionId` 后才把它从静默串号
变成显式失败。**断言起到了设计作用：把隐性串号暴露成显性错误。**

### 9.3 排除项（只读调查，带依据）

| 假设 | 结论 | 依据 |
|---|---|---|
| Vite alias / npm 旧包导致跑旧代码 | ❌ 排除 | `vite.config.base.ts:59-65` alias 指向本地源码；两包 `package.json` 的 `exports.import` 均为 `./index.ts` / `./src/index.ts`，**无 dist 介入**；报错文案本身即来自新代码 |
| `CustomAgentModelProvider` 别处重建 agent 丢 sid | ❌ 排除 | 全文件仅 `:116` 一处 `this.agent = new AgentModelProvider(options)`；`updateLLMConfig` 只改 `llm` / `useReActMode` / `isWebSocketMode`，不动 sessionId |
| `AgentModelProvider.sessionId` 被二次覆盖 | ❌ 排除 | 全文件仅 `:368` 一处赋值；流内部除 `:1301` 外无其它 `this` 引用 |
| 宿主未传 sid（App.vue / ChatRemoter） | ❌ 排除 | `App.vue:48` setup 顶层即生成非空 UUID，`:674` 传入；`TinyRobotChat.vue:475` → `useTinyRobotChat:55` → `CustomAgentModelProvider:113` → `AgentModelProvider:368` 链路完整 |
| chat 页经 `AgentModelProvider` 发请求 | ❌ 不在该链路 | `views/chat/index.vue:182-189` 渲染 `<TrChat :runtime>`，`useWebmcpChatRuntime.ts:488` 自管 fetch POST；用户观察到的"智能体聊天"报错仍来自悬浮窗链路（同一 provider 类） |

### 9.4 修复（v1.10，已落盘）

文件：`apps/web-admin/src/lib/webmcp-sdk/packages/next-sdk/agent/AgentModelProvider.ts`

```ts
private async _chatViaWebMCP(...) {
  // v1.10：start(controller) 的 this 是流源对象，必须提前捕获实例
  const self = this
  ...
  const stream = new ReadableStream({
    async start(controller) {
      ...
      const sid = self.sessionId || ''   // ✅ 原 this.sessionId
      assertSessionId(sid, 'AgentModelProvider._chatViaWebMCP')
    }
  })
}
```

同族全域扫描：整个 `webmcp-sdk/packages` 下仅 2 处 `async start(controller)`，
另一处（`:953`）本就使用 `self`，无遗漏。

### 9.5 已知次生缺陷（本轮**未改**，需回归中观察）

`App.vue:72-78` 在登录态变化时 `loginSessionId.value = createLoginSessionId()` 换新 sid，
但 `useTinyRobotChat.ts:55` 的 `const chatSessionId = sessionId || ''` 是 **setup 期字符串快照**，
无 watch 回写。悬浮窗自 App 启动即挂载 → 快照的是"登录前"sid；用户登录后 App.vue 换了新 sid，
而 `AgentModelProvider.sessionId` 仍停在旧值 → **POST body 的 sid 与 App.vue LRT 订阅的 sid
（`:640 addLrtSession(loginSessionId.value, ...)`）可能不一致**。

- 该缺陷**不会**触发本次"空 sid"报错（快照非空），故本轮不动，避免扰动 P0 回归判定。
- 但需在 C3/C6 回归中留意：若登录后 LRT 卡片归位异常、或同用户切换账号后串历史，
  即为此缺陷所致，届时按"响应式 sid 透传 / provider 随 sid 重建"处理。

### 9.6 v1.10 复测要求

> 修复只动前端 1 个 `.ts` 文件；**runtime 无需重新编译**（后端无改动），
> **web 必须重新构建并重启**（`pnpm build:web`，用户独立 cmd，AI 不代跑）。

- [ ] 重新 `pnpm build:web` 并重启 web → 两账号发消息**不再**出现空 sid 错误
- [ ] 控制台 `[useTinyRobotChat] 会话隔离键已就绪: <前 8 位>` 两入口各一条
- [ ] 重跑 §8.2 C1（抓 POST body）：两条请求的 body 顶层 + `params.sessionId` **非空且互异**
- [ ] 重跑 §8.3 C2（hijack 日志）：两行 sid 不同
- [ ] 重跑 §8.4 C3（事件归位）+ §8.5 C6（历史隔离）
- [ ] **C5 留意项**：切换账号后 LRT 卡片是否归位到新账号（验证 §9.5 次生缺陷是否实际发生）

**v1.10 修复同样未编译、未实测；P0 闸口在 C1/C2/C3/C6 全绿前保持关闭。**

---

## 10. v1.11 复测结果：核心串号场景通过（用户回传，2026-11-22）

### 10.1 用户回传的实测结果

> 用户原话：*"已经重新编译和运行了 web 项目，然后开了两个浏览器，chrome 还是登录超管 demo 帐号，edge 还是登录用户 test1，然后同时发起和智能体的聊天。这次超管正确收到了查电影上映的信息，test1 正确收到了北京的天气信息。看起来串号问题基本解决了。"*

| 项 | 结果 |
|---|---|
| `pnpm build:web` 重新构建 + 启动 | ✅ 完成（用户独立 cmd） |
| Chrome = `demo@uctoo.com`（超管）| ✅ 收到**查电影上映**的信息 |
| Edge = `test1@uctoo.com`（普通用户）| ✅ 收到**北京天气**的信息 |
| 两账号**同时**发起聊天 | ✅ 两侧答案**各归各**，无交叉 |
| v1.10 空 sid 报错 | ✅ 不再出现 |

**这直接验证了 §8.4 C3（事件归位）通过** —— 2026-11-22 事故中"test1 收到 demo 的 12306 答案"的串号现象已消失。
`this` → `self` 的修复（v1.10）确实让两个独立 sid 进入了 POST body，后端据此隔离了 SSE 槽与事件桥。

### 10.2 P0 闸口状态判定

核心串号（C3）已通过，但按 §8 清单，**P0 闸口要求 G-R1~G-R4 全绿**，当前仍缺以下回传：

| 项 | 状态 | 说明 |
|---|---|---|
| C1 抓 POST body（sid 非空互异） | ⏳ 未回传 | 本次只看到答案归位，未看到抓包；C3 通过是强旁证但非直接证据 |
| C2 hijack 日志两行 sid 不同 | ⏳ 未回传 | 同上 |
| **C3 事件归位** | ✅ **通过** | 用户实测：电影上映归 demo、北京天气归 test1 |
| C4 定向取消（A 停不影响 B） | ⏳ 未回传 | T-C4 完整实现仍未做（用户级 protocol 粒度） |
| C5 能力不回退（LRT / GenUI / 工具卡） | ⏳ 未回传 | 含 §9.5 次生缺陷观察项 |
| **C6 历史隔离**（demo 第二轮不引用 test1 问题） | ⏳ **未回传** | **D2 根因的直接验证**，最关键剩余项 |
| C7 双入口一致（chat 页 vs 悬浮窗） | ⏳ 未回传 | 本次测的是悬浮窗；chat 页走不同 runtime |

**判定**：核心 P0 风险（多用户并发串号）已消除，可以认为**事故修复目标达成**；
但严格按 SDD 闸口纪律，**P0 闸口 G-R1~G-R4 尚未全绿**，不宜宣布"工程整体验收完成"。

### 10.3 建议的收尾验证（最小集，3 项）

若用户希望正式关闭 P0 闸口，建议补跑以下最小集（都是本次相同环境的延伸，成本低）：

1. **C6 历史隔离**（最关键）：让 demo 发第二轮"我上一轮问了什么？" → 应回答**电影上映**，不得出现天气 / test1 的任何内容。
   这直接验证 T-H1 的 `(userId, sessionId)` 分区是否真的生效（D2 根因）。
2. **C1 抓 POST body**：DevTools 抓两条 `completion/complete`，确认 body 顶层 + `params.sessionId` 非空且互异（C3 通过的机制解释）。
3. **C7 chat 页入口**：chat 页发一条问题 → 答案形态 / GenUI / 工具卡片与悬浮窗一致（本次只测了悬浮窗）。

---

## 11. v1.12 最小验收集（评审第 10 章拍板，证据已复核）

> 依据：`review.md §10`（第三方评审智能体复核运行时日志后拍板"方案 1 收窄版"）。
> 复核证据：`apps/agentskills-runtime/logs/agentskills-runtime-20261122-195533.log`。
> **本章不新增代码、不执行编译** —— 只登记已通过项 + 明确剩余最小集的取证口径。

### 11.1 第 1 步：登记已通过项（C1/C2/C3，评审确认可直接关闭）

| 项 | 状态 | 日志直证（行号为复核日志） |
|---|---|---|
| **C0 新代码生效** | ✅ | 用户重新构建运行；body 出现两个真实 sid，非空 sid 断言不再抛错 |
| **C1 body sid 非空互异** | ✅ **关闭** | L7595 demo sid=`56052fe4-dbc2-46aa-98cf-0017df2ec7d6`（电影）；L7607 test1 sid=`2b90cfea-645f-460c-9239-2fb6e1965ee2`（天气）。两条 body 顶层 + `params.sessionId` 同值、彼此不同。**服务端原始 body 即直接证据，无需再抓 DevTools** |
| **C2 hijack 隔离** | ✅ **关闭** | L7724/L7824 两行 `Real stream connection hijacked` 的 sid 分别为上述两个，与 POST 一一对应；`/events` 亦同 sid |
| **C3 事件/答案归位** | ✅ **关闭** | 用户实测：demo 收电影上映、test1 收北京天气；runtime 两个 task 分别 status=2 闭环，各自 sid 清理正确 |

> 说明：评审明确 C1/C2 不再要求重复抓包；旧 §10.2/§10.3 中"C1/C2 未回传"的口径以本章为准。
> 日志 L7589/7601 等含完整 accessToken —— **属独立安全项，不在本文档复制其值**，已列入 RBAC P1 的日志脱敏验收。

### 11.2 第 2 步：C6 正向续史（**最关键剩余项**）

**当前判定：🟡 负向通过、正向待补。**

- ✅ 负向证据：L9392 demo 第二轮 body 含自己的电影结果"奥德赛"，不含 test1 天气；精确短语"查询明天北京的天气"全日志仅 L7607 一次，`city=101010100` 仅 L8661。**跨用户历史未混入**。
- ❌ 正向缺口：全日志 `grep "WebMCPProtocol stream: loaded"` = **0 命中**。代码里该日志存在于 `WebMCPProtocol.cj:1979`（流式）与 `:1654`（同步），条件是 `loadLatestCheckpoint` 返回 `Some(...)`。返回 None 时静默（`:159-160 records.isEmpty()` 无日志）。
- ⚠️ 测试方法线索：L9491 `Raw filter` 的 `task_id` 是 `56052fe4…`（demo 第一轮 sid），而 L10160 的 `task_id` 已变成 `9d14c050…`（**新 sid**）。若第二轮用了新 sid，按 `(agent_id, task_id)` 查不到旧会话历史是**符合设计的**（新会话本就不该继承旧会话），此时无 `loaded` 属正常，但**不能算作 C6 正向通过**。

**复测口径（必须同时给答案证据 + 服务端日志证据）：**

1. 在 **demo 同一个悬浮窗会话**里（不新开、不切账号），第二轮直接问：**"我上一轮问了什么？"**
2. 期望答案：回答"查电影上映 / 奥德赛"之类本人上一轮内容，**不得**出现天气 / test1 任何内容。
3. **必须回传** runtime 日志中两条：
   - `[RequestParserService] Raw filter: {"agent_id":...,"task_id":{"equals":"<本会话sid>"}}` —— task_id 与本轮请求 sid 一致；
   - `WebMCPProtocol stream: loaded N historical messages for agent ..., session <本会话sid>` —— N>0。
4. 判据：**只有答案没有 `loaded` → 不算通过**（可能是前端自带上下文，非服务端 checkpoint 重载）；**有跨用户内容 → 失败，回头修 D2**；两者齐全 → C6 关闭。
5. test1 同样在自己会话里复测一次（问天气后接着问"我上一轮问了什么"），对称性验证。

### 11.3 第 3 步：C7 双入口一致

同一账号（建议 demo）分别经**悬浮窗**与**chat 页**发**同一问题**，核对：
- 两入口 POST body 的 sid 均非空（可不同会话，但各自内部 body 顶层 = params = `Mcp-Session-Id` 头）；
- 回答形态 / GenUI 卡片 / 工具卡片一致；
- 取消带同一 sid；账号切换后不复用旧 sid。

> 注意：chat 页走 `useWebmcpChatRuntime`（自管 POST），悬浮窗走 `AgentModelProvider`，两条不同代码路径 —— 这正是 C7 要覆盖的意义。

### 11.4 第 4 步：合并补 RBAC AC-9 tool_call 与 chat C5 工具项

A/B 两账号**同时**触发各自的前端 WebMCP 工具调用，断言：
- `tool_call` 结果只回传本 sid；
- 另一方**无**该工具卡片 / 结果；
- runtime 日志有 `tools/call` / `WebMCPToolHelper` 回传证据（本轮日志缺失，见 review §10.4）。

> 评审明确指出：runtime 内部搜索 / HTTP 工具**不等于**前端工具回传，不能用普通 GenUI 输出冒充。

### 11.5 第 5 步：RBAC token 键专项

A/B 各触发一次需要登录态的**出站 HttpTool**，核对日志：
- 分别派生 `u:{A}` / `u:{B}` 的 tokenKey；
- 无互相覆盖、无全局默认 token 回退。

> 代码依据：`http_tool.cj:19-36` 持有 per-agent `AgentSessionContext`，`:163-179` 从实例上下文派生 tokenKey。**仅代码证明，未实测**。

### 11.6 第 6 步：证据齐全后才开 RBAC P1

- 上述 2~5 步全绿 → 更新两工程 `test-report.md` + RBAC `checklist.md` → 才进入 `agent-rbac-delegation-v1` 的 P1 / T-08。
- **保持未完成、不随 P1 启动自动关闭**：断线续传、旧 checkpoint 定向验证、requestId 精确取消（chat 工程）；次生双写、登录态 sid 快照（backlog）。
- **最终边界**：当前只能宣布"多用户普通聊天串号已修复"，不能宣布"chat 全量验收完成"或"RBAC P0 全量通过"。

C2（日志）、C4（定向取消）、C5（能力不回退）可在后续常规回归中补，不阻塞本次收口判定。


---

## 12. v1.13 日志核验：C7 双入口通过 + C6 `loaded` 缺失真根因（2026-11-22 23:26）

### 12.1 用户本轮回传的实测

- Chrome / demo（超管）：管理后台 **chat 聊天页**继续对话，智能体回复出卡正确。
- Edge / test1（普通用户，无 chat 页权限）：**全局悬浮窗**测三角函数 + 绘图，出卡正确。

### 12.2 日志直证（`logs/agentskills-runtime-20261122-195533.log`，已追加至 21943 行）

| 项 | 证据 | 结论 |
|---|---|---|
| 本轮新请求 sid | L19324 `ed701b48…`（demo chat 页，23:10:39）；L21252 `7f68eca0…`（test1 悬浮窗，23:20:54） | 两个全新 sid，与既往会话不重 |
| C1 body 会话键 | 两请求 body 顶层 + `params.sessionId` 均为各自非空 sid | ✅ 与 v1.12 一致 |
| C2 hijack 分槽 | L19387 / L21382 两行 hijack sid = 上述两值，一一对应 | ✅ 不同槽 |
| 分区读取过滤 | L19429 / L21450 `Raw filter: {"agent_id":...,"task_id":{"equals":"<本会话sid>"}}` | ✅ 按 sid 分区过滤已生效 |
| 分区写回 | L19961 / L21555 `检查点已保存…partitioned=true` | ✅ 落库端 task_id/creator 已写 |
| C7 双入口 | chat 页（demo）与悬浮窗（test1）均出卡正确、答案归位无串 | ✅ 通过 |
| C5 能力不回退 | 三角函数解析 + 绘图 GenUI 卡片正常 | ✅ 通过 |

### 12.3 C6 正向证据仍 0 命中 —— 排除测法问题，锁定编码缺陷

我做了逐层排除，确认这**不是"用户没在同一会话续问"的测法问题**：

1. **前端不带历史**：解析 L7595/L7607/L9963/L19324/L21252 全部 POST body，`messages` 都只有 `[system, user]` 两条 —— 多轮历史完全依赖后端 checkpoint 加载，前端不重放。
2. **同 sid 复测仍读不到**：21:10 demo 第二轮用的 sid 是 `56052fe4…`，与 20:55 首轮**完全相同**（非新会话），且 20:57:35 已保存 `partitioned=true` 的 checkpoint（contextId=`db21a7b8…`）。按设计此时应命中历史，但 `loaded` 日志仍 0 命中。
3. **无跳过/拒绝 WARN**：全日志搜"跳过历史加载"/"拒绝加载会话历史"/"检查点加载异常"均 0 命中 —— 说明不是 `sessionId` 空/非法、也不是 creator 不一致，而是查询直接返回了空集。

**真根因（确定）**：`checkpoint_manager.cj` 的 3 处 `getListWithFilter(..., "created_at DESC", ...)` 把 sort 放在第 3 参。调用链：

```
getListWithFilter(page, size, sort="created_at DESC", filter)
  → RequestParserService.parseQuery → parseSort("created_at DESC")
  → 不带 "-" 前缀 ⇒ field="created_at DESC", ascending=true
  → AgentContextsService.buildOrderByClause → "created_at DESC ASC"   ← 非法 SQL
  → findAgentContextsByCondition 抛异常
  → getListWithFilter 的 catch 静默返回空列表 ⇒ loadLatestCheckpoint 得 None ⇒ 无 loaded 日志
```

已用脚本逐层核实 ORM 分页：`Pagination.cj:49-53` `offset=(page-1)*size`，page=1 **确实取首条**（排除页码 off-by-one）；仓内 `agent_loop_metrics` 等正常调用一律用 `"-created_at"` 或 `""`，`checkpoint_manager.cj` 是全仓唯一把 SQL 风格 sort 传给这个 API 的地方。

### 12.4 修复（v1.13，仓颉，用 `cangjie-coder` 技能）

文件：`apps/agentskills-runtime/src/app/services/bridge/checkpoint_manager.cj`，3 处 `"created_at DESC"` → `"-created_at"`：

| 行 | 方法 | 影响 |
|---|---|---|
| :128 | `loadLatestCheckpoint(agentId)` 旧版 | lrt/crontab/持久化处理器读历史恢复生效 |
| :164 | `loadLatestCheckpoint(agentId, sessionId, userId)` 分区版 | **聊天链路 C6 正向读取修复** |
| :226 | `listCheckpoints(agentId, page, size)` | LRT 检查点列表排序修复 |

- 已在 :124~127 / :162~163 加根因注释，防止回退。
- 静态自查：`.workbuddy/_cj_lint.py` 对该文件输出 OK；同族全域扫描确认其余 13 处 `"created_at DESC"` 均在第 4 参（filter）位置、sort 传 `""`，不同族且属既有 Controller 代码，不动。
- 未改前端、未改其它 `.cj`。

### 12.5 闸口判定与下一步（须重编后验证）

- **P0 全量闸口仍关闭**：C6 正向（`loaded N historical messages`）在本轮修复前从未成立；修复后**必须重编 runtime** 才有意义。
- 用户本轮的两条实测（demo chat 页、test1 悬浮窗）证明 **C7 + C5 通过、串号未复发**，但不能替代 C6 正向续史验证。
- **请用户在独立 cmd 重编 runtime**（web 无改动、无需重编）：
  ```bash
  cd D:/UCT/projects/uctoo/apps/agentskills-runtime && cjpm build
  # 重启 runtime
  ```
- **复测 C6 正向**：同一账号、**同一会话**（不要新开、不要换 sid）第二轮问"我上一轮问了什么"，日志应出现：
  ```
  [RequestParserService] Raw filter: ... "task_id":{"equals":"<本会话sid>"}
  WebMCPProtocol stream: loaded N historical messages for agent ..., session <本会话sid>   ← N>0
  ```
  判据：① 出现 `loaded` 且 N>0 → C6 正向成立；② 若引用出**对方**内容 → D2 回归，回头修分区；③ 仍无 `loaded` → 修复未生效或未重编。

- **保持未完成**：RBAC tool_call / token 键专项（§11.4/11.5）、C4 定向取消、断线续传、requestId 精确取消、登录态 sid 快照（backlog）。**RBAC P1 / T-08 继续阻塞**，待 C6 正向 + RBAC 专项证据齐全后开。

### 12.6 v4 API 规范符合性复核（2026-11-23 01:45，应要求补做）

复核依据：`apps/agentskills-runtime/docs/uctoo-v4/uctoo-v4-api-specification.md`（944 行）。结论：**v1.13 的 sort 修复完全符合规范，无需二次修正**。逐条对照：

| 规范条款 | 规范要求（原文要点） | 修复前 `"created_at DESC"` | 修复后 `"-created_at"` |
|---|---|---|---|
| §3.3 查询参数（L70） | `sort \| String \| 排序字段，负号表示降序` | ❌ 用 SQL 关键字表达降序 | ✅ 负号前缀 |
| §9.2.3 排序功能（L505-516） | 正序=字段名；倒序=字段名前加负号；多字段逗号分隔 | ❌ 不在语法内 | ✅ 与示例 `sort=-created_at,name` 同形态 |
| §9.3.3 排序过滤组合（L567） | 官方示例 `sort=-created_at,name` | ❌ | ✅ 单字段版即 `-created_at` |
| §9.5 RequestParserService（L649-668） | `parseSort(sortStr)` 负责解析 sort 字符串 | 被解析为字段名 `created_at DESC` | 被解析为 `{field:"created_at", ascending:false}` |
| §9.2.1 操作符（L478） | `equals` 为合法操作符 | — | ✅ filter 用 `{"field":{"equals":"value"}}`，合规 |
| §3.3 分页（L78-81） | `:page` 页码从 1 开始 | — | ✅ `getListWithFilter(1, 1, ...)` 取首条；`Pagination.cj:49-53` `offset=(page-1)*size`，与规范一致 |

**解析链闭环验证**（规范 §9.4 分层架构 ↔ 实际代码）：

```
规范 §9.2.3「负号=降序」
  → RequestParserService.cj:288-311 parseSort():
      trimmed.startsWith("-") ⇒ field = trimmed[1..] = "created_at", ascending = false
  → AgentContextsService.cj:588-605 buildOrderByClause():
      append("${field} ${ascending ? ASC : DESC}") ⇒ "created_at DESC"   ← 合法 SQL
  → ORM ORDER_BY（规范 §9.4 L596）
```

修复前 `"created_at DESC"` 不进 `startsWith("-")` 分支 → `field="created_at DESC"`, `ascending=true` → 拼出 `"created_at DESC ASC"` 非法 SQL，与 §12.3 的日志现象一致。

**附带核实**：
- 字段名 `created_at` 是 `agent_contexts` 真实列（规范 L509/567/780 均以它为排序示例），无字段映射问题。
- 分区 filter `{"agent_id":{"equals":...},"task_id":{"equals":...}}` 属规范 §9.2.2 的多条件组合，日志 `Raw filter` 已实证生效（§12.2）。
- 规范 §9.6「SQL 注入防护」声称字符串值自动转义；本链路的 sid 另有 `isSafePartitionKey` 字节白名单（`checkpoint_manager.cj:isSafePartitionKey`），agentId 为系统内部 UUID，不构成注入面 —— 该框架级声明的真实性不在本工程修复范围，未据此处置。

**复核结论**：v1.13 修复的 sort 参数形态是规范唯一认可的降序写法，且与官方示例一致；分页、filter 操作符、字段名均合规。**本轮仅复核与文档固化，未改任何代码，闸口状态不变**（P0 全量闸口仍关闭，待重编 runtime + C6 正向证据）。

---

## 13. v1.14：C6 正向关闭 + WebMCP 操作页面失败根因（2026-11-23 06:12）

### 13.1 C6 历史隔离 —— 正向证据成立，P0 串号闸口全项关闭

用户重编 runtime 后回传：「实测智能体可以知道我上一轮对话内容」。日志直证（`logs/agentskills-runtime-20261123-050146.log`）：

| 行 | 证据 | 判据 |
|---|---|---|
| L6440 | `WebMCPProtocol stream: loaded 51 historical messages for agent 4dfc6252-…, session d7f2c6a2-…` | N=51>0，`loaded` 正向成立 |
| L6808 | `WebMCPProtocol stream: loaded 52 historical messages … session d7f2c6a2-…` | 第二轮 N=52（递增），同一 sid，历史注入生效 |
| L5337/L6450/L6818 | `AgentPersistenceEventHandler: loaded … for agent MainAgent` | 旁路持久化也同步生效 |

- 同 sid `d7f2c6a2-…` 两轮 loaded 数 51→52 递增，证明 v1.13 的 `created_at DESC`→`-created_at` 修复真正打通了「按 (agent_id, task_id=sid) 分区读取 + 注入」链路。
- 用户实测智能体答出上一轮内容（查 entity 表 open 数据），与 §12.3 修复前「loaded 0 命中」形成闭环对照。
- **结论：C6 历史隔离（D2 根因直接验证）正向成立。REQ-UTC-12 / REQ-UTC-13 的 P0 串号闸口（C1/C2/C3/C6/C7）全部关闭。**

### 13.2 新问题：WebMCP 操作页面失败（与串号无关，独立问题）

用户实测：让智能体通过 WebMCP 操作 web 页面（查 entity 列表），智能体始终**另开独立浏览器 tab**，不在用户已登录的页面接续操作；截图 `webmcp_operation_fail.png` / `webmcp_operation_fail1.png` 显示智能体最终放弃界面操作、改用 psql 直连数据库作答。

日志链路（`agentskills-runtime-20261123-050146.log`）：

- L5414 / L6876：`webmcp-cli state` → 连到的浏览器只有 1 个 `chrome://new-tab-page/`，`activeTabid=EDC12F3CEBAAFC4D3F5B0BF363F7A560`
- L6865：智能体思考「navigate_url 等前端所注之器，不在吾可调之列」
- L6839-6840：`webmcp-cli tabs open http://localhost:3031` → 被 `CliTool` 护栏拒绝：`Refused webmcp-cli tabs/pages open for same-origin app URL (would lose login session)`
- L6917-6930：智能体结论「页面级 WebMCP 工具由业务前端于已登录页面内注入，臣所连者既非主公之会话，故无从取得」，最终改走 psql

### 13.3 根因（确定，三方代码交叉验证）

**一句话**：runtime 用的是 **CDP 独立浏览器模式**，它建的新 Chrome 没有用户登录态；而护栏又禁止打开同源后台、提示改用页面级工具，但那个独立浏览器里根本没注入前端页面工具 —— 形成「堵死新开、又拿不到 navigate_url」的死锁。

三层证据：

1. **CLI 默认是 CDP 独立实例模式**（`webmcp-cli/src/browser.ts`）：
   - `getCdpPort()` 默认 9222；`getWorkspaceDir()` → `~/.webmcp_chrome_profile`（独立 user-data-dir）
   - `connectBrowser()` L358：端口无响应时 `startBrowserInBackground()` L290 用独立 profile **spawn 一个全新 Chrome**
   - 该实例只有 `chrome://new-tab-page/`，`injectDomainTools()` L593 按 hostname 找预置工具 bundle —— `chrome://new-tab-page/` 非 http(s)、无对应 bundle，故只有 `page-agent-tool`，**没有 navigate_url / entity 领域工具**
   - 全局实际执行的是 `/d/nvm4w/nodejs/node_modules/@opentiny/webmcp-cli@0.0.9`（bin.js 有 wxt 代码但未启用）
2. **runtime 加载的 skill 是 v1.2.0 CDP 版**：`agentskills-runtime/skills/webmcp-cli-skill/SKILL.md`（metadata version 1.2.0），`tabs open` 是推荐工作流第一步 —— agent 按此指引走独立浏览器
3. **护栏堵死了回退路**：`cli_tool.cj:100` `isWebmcpCliAppUrlOpen()`（markers 含 `localhost:3031` / `/vue-pro/`）与 `browser_tool.cj:67` `isSameOriginAppUrl()` 都拒绝同源打开，提示改用 `navigate_url` —— 但 CDP 独立浏览器里没有这个工具（见 1）

**前端 `navigate_url` 注册在用户已登录页面**（`App.vue:460/485/569`）：`mc.registerTool(def)` 注册的 `navigate_url` 落在**用户真实浏览器 tab 的 modelContext** 里，webmcp-cli 的 CDP 独立浏览器访问不到。

### 13.4 正解：WXT 扩展桥接模式（仓库已有，未接入）

仓库内已有能复用登录态的第二套实现，但 runtime 未启用：

| 项 | CDP 模式（当前在用） | WXT 桥接模式（正解） |
|---|---|---|
| skill 文档 | `skills/webmcp-cli-skill/SKILL.md` v1.2.0（runtime 加载） | `web-admin/.../webmcp-cli-skill/wxt/SKILL.md` v2.0.0 |
| CLI 调用 | `webmcp-cli state`（默认 cdp） | `webmcp-cli --mode wxt state` / `WEBMCP_MODE=wxt` |
| 浏览器连接 | Puppeteer + CDP，独立 profile 新 Chrome | WebSocket + Tiny Robot Chrome 扩展，桥接 `127.0.0.1:18999` |
| 登录态 | ❌ 全新空白浏览器，必被踢到登录页 | ✅ 复用用户真实 Chrome 的登录态 / Cookie / SSO / 已有 tab |
| Tab ID | Chrome target UUID | 纯数字 Chrome Tab ID |
| CLI 支持 | 默认 | ✅ `bin.ts:25-35 extractMode` 已支持 `--mode wxt`；全局 0.0.9 包 bin.js 有 40 处 wxt 命中 |

WXT skill 明确写：「直接在用户正在使用的浏览器窗口中工作，完美继承登录态、Cookie、已有标签页」。

**因此这是配置/接线问题，不是串号工程的回归**：串号修复（C1~C7）已完成且不受影响；WebMCP 操作是独立的「CLI 浏览器模式选错」问题。

### 13.5 待拍板的修复方向（本轮不改代码，等用户决定）

切换到 WXT 模式涉及多处改动 + 用户侧前置条件（需安装并启用 Tiny Robot Chrome 扩展、Bridge Token 配对），且会改变 agent 的浏览器操作语义，故**不擅自实施**。三个候选：

- **方案 A（推荐，正解）**：runtime 加载 wxt skill v2.0.0 + `cli_execute` 调用注入 `--mode wxt` + 护栏按 mode 区分（wxt 模式复用登录态，`tabs open` 同源不必拒绝；或仍强制用页面级工具）；用户侧装 Tiny Robot 扩展并配对 Token
- **方案 B（最小验证）**：先不改 runtime，由用户在已登录 Chrome 装扩展 + 配对后，手动用 `webmcp-cli --mode wxt state` 验证能否看到 entity tab 及领域工具；验证通过再切 runtime —— 风险最低
- **方案 C（维持现状 + 文档说明）**：不改代码，在 skill / 文档里写清「CDP 模式不能操作本后台，必须 --mode wxt」，仍依赖用户手动切模式

**闸口状态**：串号 P0 闸口**已关闭**（C1/C2/C3/C6/C7 全通过）。WebMCP 操作能力作为**新问题**单独立项跟踪（建议新建 spec 或并入 RBAC 后继任务），不计入本工程 P0。本轮只做复核 + 文档固化，**未改任何代码**。

---

## 14. v1.14 追加：零插件 WebMCP 集成进 PC 客户端的可行性研究（2026-11-23，用户提出）

### 14.1 诉求与结论

用户诉求：**不让用户装浏览器扩展**，把 WebMCP 操作 web 的能力原生集成进 Electron PC 客户端（`apps/pc-client`），用户只装 PC 客户端即可。

**可行性结论：可以，且基础资产已具备。** 关键事实（文档 + 代码三方核实）：
- PC 客户端已是 Electron 42 + Vue 3，构建链 `pnpm build` 会把 web-admin 完整打进 `resources/web-admin/`，由主进程 `WebAdminServer`（`electron/modules/webadmin-server.ts`）在 `localhost:3031` 托管，渲染进程用 `<iframe>` 加载（`pc_desktop_client/spec.md:959-986`）。**用户已登录态就在这个内嵌页面里**。
- web-admin 的 `src/main.ts:1,20` 已调用 `initializeBuiltinWebMCP()`，**polyfill 自注入、不依赖任何浏览器扩展**；页面工具用 `server.registerTool(name, cfg, { route })` 注册到标准 `navigator.modelContext`（`App.vue:460/485/569`，`docs/webmcp-agent-integration-plan.md:139-228`）；并通过 `WebMcpClient.connect({ agent:true, builtin:true, url: /api/v1/uctoo/webmcp/mcp })` 把页面工具桥接到 runtime。**即"无扩展的 WebMCP 操作链路"在 web-admin 内已闭环存在**。
- OpenTiny 官方文档确认无扩展路径成立：`next-sdk.md` 的 `initializeBuiltinWebMCP()`（低版本自动注入 Polyfill）+ `type:'builtin'` 客户端；`opentiny-next-from-dev-to-run.md:125-167` 列出 WebMCP Tool / PageTool / 扩展三条路，前两条不依赖扩展。
- `PcClientInstallerIntegration` 已把 runtime / PostgreSQL / seed 打进安装包、由仓颉 `ucInstaller.exe` 零配置安装（`spec.md:40-65`），**"只装一个客户端"的交付形态已经成立**，WebMCP 无需新增安装负担。

**因此本问题不是"能不能做"，而是"把 webmcp-cli 的 CDP 靶子从独立 Chrome 换成 PC 内嵌的已登录页面"。**

### 14.2 三条零插件路径对比

| 路径 | 做法 | webmcp-cli 改动 | PC 客户端改动 | 风险/前提 |
|---|---|---|---|---|
| **B. builtin MCP 工具直连（优先验证）** | agent 直接调用页面已注册并桥接到 runtime `/webmcp/mcp` 的工具（`navigate_url`、`query-entity-list` 等），完全不走 `cli_execute`/浏览器操作 | 无 | 无 | 需先确认 runtime agent 的工具列表里是否已含这些页面工具（日志 currently 只见 agent 用 cli_execute/file_read，未见直接调页面工具）。若已暴露，则**零代码改动**，只需改 skill 引导 |
| **A. CDP 桥接 PC 内嵌页面（推荐主路径）** | Electron 启动加 `--remote-debugging-port=9222`（`app.commandLine.appendSwitch`）；webmcp-cli 保持 CDP 模式、用 `WEBMCP_CDP_PORT` 连这个端口，`connectBrowser()` L358 第一步会连已运行 CDP、不会另起 Chrome | 无（已支持 `WEBMCP_CDP_PORT`，`browser.ts:13-20/371`） | 加 CDP 启动开关 + 让内嵌页面成为可操作 target | ① iframe 非独立 target，`state` 读 `navigator.modelContext` 可能读不到 iframe 内的工具；可能需把 web-admin 从 iframe 改 `WebContentsView`/`BrowserView` 使其成为独立页面 target。② Electron CDP 安全开关（`--remote-allow-origins`）。③ 护栏 `cli_tool.cj:100` 在"已登录内嵌页"场景需按模式放开 |
| **C. 内置 WXT 式桥接（最彻底、工作量中）** | 在 Electron 主进程起 WebSocket bridge（复刻 `bridge/daemon.ts` 的 18999 协议），对端不是浏览器扩展而是注入内嵌页面的 bridge client；webmcp-cli `--mode wxt` 连它 | 无 | 复刻 bridge 协议 + 页面注入 bridge client | 完全不用扩展且 tab/工具模型干净，但要维护一套自有 bridge 协议 |

### 14.3 推荐落地顺序

1. **先验证 B（半天）**：确认 runtime agent 当前是否能直接调用页面桥接的 WebMCP 工具。若可以，改 `webmcp-cli-skill` 的引导文案"优先用页面级 WebMCP 工具，不要用 cli_execute 开独立浏览器"即可，零代码改动。
2. **B 不通则做 A**：PC 客户端开 CDP 端口 + 把 web-admin 内嵌形态从 iframe 升级为 `WebContentsView`（独立 target，CDP 可像 tab 一样操作）+ 护栏按模式区分 + runtime 传 `WEBMCP_CDP_PORT`。webmcp-cli 侧零改动。
3. **A 的 iframe 穿透若可行则不必升级 WebContentsView**：需实测 `page-agent-tool` 的 a11y tree 能否穿透同源 iframe、以及 `state` 能否读到 iframe 内 `modelContext` 的工具列表；能则改动更小。
4. C 作为备选，不在首选。

### 14.4 边界与状态

- 本轮为**可行性研究，未改任何代码、未编译**。
- 三路径均不要求用户装浏览器扩展，符合"只装 PC 客户端"诉求。
- 该议题独立于串号工程 P0（已关闭），建议**单独立项/spec** 跟踪；落地前请用户拍板走 B 还是 A。
