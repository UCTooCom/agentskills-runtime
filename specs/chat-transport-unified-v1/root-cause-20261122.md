# 根因复盘：2026-11-22 双浏览器并发聊天串号（实测失败）

> SDD 工程：`chat-transport-unified-v1` · 事故复盘 · 2026-11-22
> 输入：`apps/web-admin/src/views/website/assets/img/misc/chat_concurrent_error.png`
> 日志：`apps/agentskills-runtime/logs/agentskills-runtime-20261122-103959.log`
> 口径：runtime 与 web 均**已人工编译通过**；本文只做证据复盘与修复方案，AI 不跑编译/构建。

---

## 0. 一句话结论

**前端两个并发 `completion/complete` 请求的 body 里 `sessionId` 都是空串 `""`，后端 `deriveSessionKey` 因此回退到全局固定键 `webmcp-default`，导致两个用户的所有 SSE 事件都写进同一个事件桥槽、同一条回放缓冲，被广播到两个浏览器——于是 test1（问天气）的窗口显示了 demo（查 12306）的答案。**

隔离机制本身（v1.5 的按 sid 分槽、按 userId 分 protocol 实例）**没有被推翻**；失效点在**入口没把 sid 送进来 → 固定键回退**。这正好命中 design.md §5.6 和 tasks.md T-C6 早已标记"兼容期可关、默认回退"的风险位。

---

## 1. 现象（截图证据）

| 窗口 | 账号 | 角色 | 用户提问 | 实际显示 |
|---|---|---|---|---|
| Chrome | `demo@uctoo.com` | 超管（`505cf909…`，role `2338cf7b…`） | 「今天从深圳到北京有哪些高铁票」 | 12306 查询推理 + 结果（**符合预期**） |
| Edge | `test1@uctoo.com` | 普通用户（`acca5836…`，role `6352fad7…`） | 「明天深圳的天气」 | **12306 查询推理 + 结果**（`train_date=2026-11-24, from_station=IOQ, to_station=BXP`）——串号 |

截图右侧 Edge 窗口顶部气泡是「帮我查询一下明天深圳的天气」，正文却是 `https://hw.fw.12306.cn/...`、`train_date / from_station / to_station / purpose_codes` 等火车票查询中间产物；这是**另一个用户那一路的工具事件**被渲染进了本窗口。

---

## 2. 日志证据链（时间线，全部来自同一 runtime 日志）

并发窗口集中在 `13:36:40 ~ 13:36:42`：

| # | 行号 | 时间 | 证据 | 含义 |
|---|---|---|---|---|
| E1 | 14070 | 13:36:40.887 | `Events replay connection established: sessionId=7bd9f333-…` | 用户 A 订阅 `/events`，sid 是**真 UUID** |
| E2 | 14072-14074 | 13:36:41.074 | `Token valid, userId: 505cf909…` | 请求 A 身份＝超管 demo |
| E3 | **14078** | 13:36:41.076 | `WebMCP request body: {"method":"completion/complete","sessionId":"","params":{"sessionId":"","model":…}}` | **A 的 POST body：顶层与 params 的 sid 都是空串** |
| E4 | **14155** | 13:36:41.582 | `Real stream connection hijacked: sessionId=webmcp-default` | A 的流被挂到固定键 |
| E5 | 14163 | 13:36:41.595 | `Events replay connection established: sessionId=b5b553ee-…` | 用户 B 订阅 `/events`，sid 也是**真 UUID** |
| E6 | 14171-14172 | 13:36:41.683 | `Token valid, userId: acca5836…` | 请求 B 身份＝普通 test1 |
| E7 | **14177** | 13:36:41.685 | `WebMCP request body: {"method":"completion/complete","sessionId":"","params":{"sessionId":"",…}}` | **B 的 POST body：sid 同样是空串** |
| E8 | **14334** | 13:36:42.004 | `Real stream connection hijacked: sessionId=webmcp-default` | B 的流也被挂到**同一个**固定键 |
| E9 | **14410 / 14413** | 13:36:42.267 / 42.289 | `[SSEEventBridge] 已初始化，sessionId=webmcp-default` ×2 | **两个事件桥实例初始化在同一 sid 槽** |
| E10 | 14419-14420 | 13:36:42.757 | `MainAgent runs` ×2 | 两个 Agent 并发运行 |
| E11 | 14441 | 13:36:48.385 | `主公欲知明日深圳天气…` → `api.open-meteo.com/...latitude=22.54&longitude=114.06` | B（天气）那一路**正确地**在查天气 |
| E12 | 14471 | 13:36:49.438 | `用户要查后天（2026-11-24）深圳→北京的高铁车次…` → `kyfw.12306.cn/...` | A（12306）那一路**正确地**在查车票 |
| E13 | 14846/14847 | 13:38:52 | `已清理 sessionId=webmcp-default` / `Real stream completed: sessionId=webmcp-default` | A 那一路结束（166s） |
| E14 | 15715/15716 | 13:44:30 | `已清理 sessionId=webmcp-default` / `Real stream completed: sessionId=webmcp-default` | B 那一路结束（约 8 分钟后） |

补充统计：

- 全日志仅 2 条 `completion/complete`，两条 body 的 `sessionId` **全为空**（`grep -o '"sessionId":"[^"]*"' | sort | uniq -c` → `4 "sessionId":""`：每条 body 出现顶层 + params 各一次）。
- 两条请求的 userId 不同（505cf909 / acca5836），role 不同（超管 `*` 10 权限 vs 普通 44 权限），system prompt 长度不同（102144 vs 94288）——**说明身份与菜单注入是按用户正确隔离的，问题没串、权限没串**。

---

## 3. 机制还原：为什么会串

```
前端 A (demo)                          前端 B (test1)
POST body sessionId:""                 POST body sessionId:""
        │                                     │
        ▼                                     ▼
deriveSessionKey(body,req)            deriveSessionKey(body,req)
  body 顶层 "" → 跳过                    body 顶层 "" → 跳过
  params "" → 跳过                       params "" → 跳过
  query 无 → 跳过                        query 无 → 跳过
  return "webmcp-default"               return "webmcp-default"     ← 两条流塌缩进同一个键
        │                                     │
        ├── protocolKey = u:{505cf909} ────────┼── protocolKey = u:{acca5836}
        │   （protocol 实例隔离 ✅ 生效）        │
        │                                     │
        ▼                                     ▼
SSEConnectionManager.registerConnection("webmcp-default", writerA)
SSEConnectionManager.registerConnection("webmcp-default", writerB)   ← 同一 key 挂了两个 writer
SSEEventBridge.initialize(mgr, "webmcp-default")  ×2                 ← 同一 sid 槽初始化两次
        │                                     │
        ▼                                     ▼
A 的 reasoning/tool-call/content 事件 ──┬──► writerA + writerB   （A 的事件串到 B）
B 的 reasoning/tool-call/content 事件 ──┴──► writerA + writerB   （B 的事件串到 A）
```

**关键区分（避免误判）**：

- **问题路由没串、身份没串**：E2/E6 的两个 userId、E11/E12 的两个不同查询证明 protocol 按 `u:{userId}` 分实例是生效的，A 的问题只进 A 的 agent，B 的只进 B 的 agent。
- **串的是"输出事件的投递"**：`SSEEventBridge` 与 `SSEConnectionManager` 的槽键是 `sessionId`（E9 两个都 `webmcp-default`），键一旦相同，事件桥的 `pushMessage(sessionId, …)` 就广播给该键下所有 writer。
- **后端 `activeTasks` 键带 sid**（v1.5）也没救场——因为 sid 相同，任务键同样塌缩。所以截图里 B 窗口看到的是 A 那一路的**工具事件正文**，而非单纯答案串台。

---

## 4. 直接根因：为什么 POST body 的 sid 是空的

前端源码链路（编译进 dist）本身是**接通的**：

```
App.vue  loginSessionId = crypto.randomUUID()
  → :session-id="loginSessionId" (App.vue:664)
  → TinyRemoter（= TinyRobotChat.vue，index.ts:1 别名）
  → useTinyRobotChat({ sessionId: props.sessionId }) (TinyRobotChat.vue:475)
  → chatSessionId = sessionId || '' (useTinyRobotChat.ts:55)
  → new CustomAgentModelProvider(..., chatSessionId) (:56)
  → options.sessionId = sessionId || '' (CustomAgentModelProvider.ts:113)
  → new AgentModelProvider(options)
  → body: { sessionId: sid, params: { sessionId: sid, ... } } (AgentModelProvider.ts:1271-1272)
```

已核对证据：

- `dist/assets/index-B6g3u-l5.js`（构建时间 10:35:35）含 `Mcp-Session-Id`、`sessionId:vc||""`、`randomUUID`（8 处）、`sessionId:ts.sessionId`——**构建产物带注入代码**。
- runtime 日志用的是新 `deriveSessionKey`（v1.5+），runtime 同样是新构建。
- 但两个 body 的 sid 仍为空 → **不是"没编译"，是"运行期 `chatSessionId` 取值为空"**。

### 4.1 待进一步定位（不臆断）

`chatSessionId` 为空只可能来自其上游 `loginSessionId` 在该时刻为空。可能的运行时原因（需浏览器控制台/抓包确认，本轮不下结论）：

1. **测试用的两个浏览器窗口并非都走了 `App.vue` 的全局 `TinyRemoter`**：截图里 Chrome 是 `aibuilder` 页、右侧是 `board/home` 页，两者都是 web-admin 路由页；若某入口用的是 `useWebmcpChatRuntime`（`views/chat/index.vue`）而非全局悬浮窗，其 sid 生成在 `ensureSession()`，未初始化时 `sessionId` 为 `''`（`useWebmcpChatRuntime.ts:298/338`）。
2. **`loginSessionId` 的 `watch(userStore.username)` 在登录完成前/切换瞬间重置**：watch 回调无 immediate，但登录态变化会重生成 sid；若 Provider 在重置前创建、sid 引用取的是旧空值，则发出空串（需确认 Provider 是否持有最初快照）。
3. **悬浮窗 Principal prop 未透传到该页面实例**：`:session-id` 绑定在 `App.vue:664`，若某构建分支的 `TinyRemoter` 未收到 prop，`props.sessionId` 即 `undefined` → `chatSessionId=''`。

> 无论哪一个，都改变不了 §5 的结论：**后端不能把"客户端是否带 sid"当作隔离正确性的前提**。这是本次事故最重要的架构教训。

---

## 5. 根因定性（两层）

| 层 | 定性 | 证据 | 是否本次可直接修 |
|---|---|---|---|
| **机制根因（放大器）** | `deriveSessionKey` 在 sid 缺失时回退到**全局单值** `webmcp-default`，把所有"没带 sid 的客户端"塌缩进一条通道 | E3/E7 空串 + E4/E8/E9 固定键 | ✅ 后端（cangjie-coder） |
| **触发根因（源头）** | 前端运行期 `chatSessionId` 为空，两个入口至少有一个没把登录会话级 sid 注入 POST body | 全日志 2 条 body 均空；源码链路通、dist 带注入 → 运行期取值问题 | ✅ 前端（需浏览器侧定位） |

**两者必须同轮修**：只修前端，任何漏传 sid 的客户端（旧版缓存、app、小程序、异常时序）仍会塌缩串号；只修后端，前端空 sid 仍会退化到"同用户级"或触发严格模式拒绝，影响可用性。

---

## 6. 修复方案（更新后的工程方案，覆盖原 T-C6 的"可关可延后"口径）

### 6.1 P0-A：后端把"固定键回退"改成"按认证用户派生隔离键"（本轮必须做）

**原则**：sid 不可信（客户端自报），userId 可信（JWT 验签）。**隔离键的兜底必须由可信身份派生，绝不能退化为全局常量。**

- `WebMCPController.cj` 的 `deriveSessionKey(body, req)`（:1161-1207）改为：body 顶层 > `Mcp-Session-Id` 头（T-C1）> params > query > **`deriveUserKey(req)`（即 `u:{userId}`，可信兜底）**；仅当连 userId 都为空（未认证）时才用 `webmcp-default` 并强告警。
- 效果：即便前端仍传空 sid，两个不同用户也会落到 `u:{505cf909…}` / `u:{acca5836…}` 两个不同槽，**从机制上根除跨用户串号**（同一用户的两个窗口仍可能共用，属可接受的下一层问题，见 §6.4）。
- 同步点：`/events` 端点（:1038 的 `?? "webmcp-default"`）必须用**同一个**派生函数，否则 POST 与回放槽键不一致。
- 新增断言日志：`deriveSessionKey` 返回兜底键时打 `WARN [WebMCPController] sid 缺失，使用身份派生兜底键 u:{…}`，与本次 E3/E7 的空串形成可观测对照。

### 6.2 P0-B：前端定位并堵住空 sid（本轮必须做）

- 在 `App.vue` / `useTinyRobotChat` / `AgentModelProvider` 的 sid 传递链路上加**启动断言**：`console.assert(sessionId, '[chat-transport] sessionId 为空，将触发后端兜底键')`，并抓包确认两个入口 POST body 顶层 + params 的 sid 均为**非空且不同**。
- 核对 `views/chat/index.vue`（入口 A，`useWebmcpChatRuntime`）是否在首次 `chatStream` 前调用 `ensureSession()`；若否，把 sid 生成提前到 setup，与悬浮窗口径统一。
- 核对 `loginSessionId` 的 watch 重置是否让已创建的 Provider 持有空快照；必要时把 sid 改为 getter/响应式读取。
- **验收**：两个浏览器同一秒发不同问题，抓包显示两条 body 顶层 `sessionId` 不同、非空，且各自等于该浏览器 `/events` 的 sid（原 test-report §4.1 最后一项）。

### 6.3 P0-C：严格模式开关提前启用（原 T-C6 从"可延后"提到本轮）

- 配置开关 `webmcp.strictSession`：开 → 缺 sid 直接 400 + `MISSING_SESSION_ID` 告警计数；兼容期默认关，但保留 sunset 日期。
- 与 §6.1 的身份派生兜底组成双保险：兼容期"能跑且不串"，严格期"不符合契约直接拒"。

### 6.4 P1（随后）：同用户多会话细分与 sid 归属校验

- T-C5：`(sid→userId)` 首次绑定 + 跨用 409（防 A 拿 B 的 sid 订阅）。
- T-C4：取消按 `(sid, requestId)` 定向，避免同用户两窗口互相取消。
- 同用户多窗口若 sid 相同仍共槽：靠 P0-B 保证 sid 逐登录会话唯一即可，不额外增加服务端状态。

---

## 7. 回归验证（更新 test-report §4 的强制执行项）

复现前置：重启 runtime（含 §6.1）+ 重建 web（含 §6.2）+ 两浏览器分别登录 demo/test1。

| 用例 | 期望 | 对应证据反证 |
|---|---|---|
| G-R1 两浏览器同一秒发不同问题（天气 vs 12306） | 各自只收到自己的答案与工具事件 | 不再出现 E9 的双 `webmcp-default` |
| G-R2 抓包两条 completion body | 顶层 + params `sessionId` 均非空且不同 | E3/E7 的空串消失 |
| G-R3 日志 `Real stream connection hijacked` | 出现两个不同的 sid（或身份派生键），不再同为 `webmcp-default` | E4/E8 反证 |
| G-R4 `SSEEventBridge 已初始化` | 两个不同 sid 槽 | E9 反证 |
| G-R5 故意发无 sid 请求 | 兼容期落到 `u:{userId}` 不串；严格期 400 | §6.1/§6.3 |
| G-R6 定向停止 A | B 继续产出 | T-C4 |

> **P0 闸口**：G-R1~G-R4 全通过前，不得宣称 chat-transport-unified-v1 修复完成。

---

## 8. 对既有文档结论的修正

1. `test-report.md` §5 状态表把"真并发不串号"从 ⏳ 改为 ❌ 实测失败，并指向本文。
2. `checklist.md` C-15/C-16 勾为已完成（用户已回传编译通过）；原 E-1 实测结论为失败。
3. `tasks.md` 新增 **T-G 事故修复组**（P0-A/B/C + P1），优先级高于 T-C 其余项。
4. `design.md` §5.6 兼容性边界：把"固定键回退"改为"身份派生兜底"，固定键仅用于未认证请求；§6 决策 5 同步；§9 增 REQ-UTC-12。
5. `spec.md` 增 REQ-UTC-12：sid 缺失时隔离键必须由已认证身份派生，禁止全局固定键。
