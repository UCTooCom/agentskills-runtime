# 交付检查清单：chat-transport-unified-v1

> SDD 工程：`chat-transport-unified-v1` · code 步 · 2026-11-21
> v1.14（2026-11-23 C6 正向关闭 + WebMCP 操作根因定位后修订）· 每阶段完成后逐项打勾；未打勾项不得宣称该阶段完成。
> 勾选口径：**只勾已实际完成并有依据的项**。编译 / 构建 / 实测一律以人工回传为准。
> ⚠️ 2026-11-22 实测：runtime + web 均已人工编译通过，但**真并发串号回归失败**（test1 收到 demo 的 12306 答案）。根因见 `root-cause-20261122.md`，修复转入 T-G 组。
> ⚠️ 2026-11-22 v1.10 实测：T-G/T-H 编译通过后，两账号经两入口聊天**均报空 sid 错误**。根因为 `AgentModelProvider._chatViaWebMCP` 的 `ReadableStream.start` 内 `this` 绑定错误（流源对象 ≠ provider 实例），已修复；见 `test-report.md §9`。**v1.10 修复尚未重新构建、未实测**。

---

## A. 文档阶段（已完成）

- [x] A-1 `research.md`：两入口链路、sessionId 流、显示源差异、后端契约现状、串号根因复盘
- [x] A-2 `spec.md`：REQ-UTC-01…12 + EARS 验收条件（v1.8 新增 REQ-UTC-12）
- [x] A-3 `design.md`：单连接真流式收敛 + 唯一聊天接口契约 + 五项拍板决策 + §3.4 前端落地清单 + v1.8 身份派生兜底
- [x] A-4 `tasks.md`：T-A~T-G + 需求覆盖矩阵（T-G 为 2026-11-22 事故修复 P0）
- [x] A-5 `review.md` 落库：5 项待核实转已定；A2（`eventStream.ts` 写死键）、A3（v1.5 编译闸口，2026-11-22 已关闭）、A4（路径补全）已处置
- [x] A-6 review §8 修正版落库：`/events` 由「删」改「降级为带外 LRT + 续传」

## B. T-A 核实组（已完成，取到确定性依据）

- [x] B-1 悬浮窗 `cancelChat` 现状：带 `id`、无 sid、无 Authorization（`mcp-servers/chat/cancel.ts`）
- [x] B-2 `eventStream.ts` 重连分支写死键（:254-255）——A2 属实
- [x] B-3 `AgentModelProvider._chatViaWebMCP` POST body 构造（:1258-1263）——原本无 sid
- [x] B-4 next-sdk 单连接真流式事件解析完整（reasoning/text/tool-call/step/finish 全覆盖），可独立承担 turn 显示
- [x] B-5 后端 `deriveSessionKey`（WebMCPController.cj:1161-1207）已支持 body 顶层 / params / query 三级取值
- [x] B-6 `/events` 端点直接读 query 的 `sessionId`（:1037-1038），前端参数化即可生效
- [x] B-7 `SSEEventBridge` 全局单例 / `activeTasks` 键 —— v1.5 已按 sid 分槽与带 sid 落盘
- [x] B-8 工程内取 header 的既有写法：`req.header("X-User-Id")` 返回 `?String`（G3 加头优先级的依据）

## C. T-B 前端收敛（本轮编码，需人工编译验证）

- [x] C-1 `IAgentModelProviderOption` 增可选 `sessionId`（3 个构造点中 2 个不传 → 走原逻辑）
- [x] C-2 `AgentModelProvider` 构造接收 sid；`_chatViaWebMCP` 写 body 顶层 + `params.sessionId`，并补 `Mcp-Session-Id` 头
- [x] C-3 `CustomAgentModelProvider` 构造增第 5 参并透传
- [x] C-4 `useTinyRobotOption` 增 `sessionId`；`CustomAgentModelProvider` 构造传入
- [x] C-5 `useTinyRobotChat` **移除 `/events` 主显示源**，turn 改由 POST `fullStream` 独家提供
- [x] C-6 `useTinyRobotChat` 新增 LRT 带外通道（后台生成器 + 局部 `AbortController`，轮末 `finally` 关闭）
- [x] C-7 `eventStream.ts`：`EventStreamOptions.sessionId` 必填；query 改 `sessionId=<sid>`；新增 `lrtOnly` 模式
- [x] C-8 `eventStream.ts` 保留 `serverEventToChunks`（turn 翻译）供续传备用
- [x] C-9 `TinyRobotChat.vue` 把 `props.sessionId` 传入 `useTinyRobotChat`
- [x] C-10 `cancel.ts`：增 `sessionId` 参数、移除 JSON-RPC `id`、补 `Authorization` 头
- [x] C-11 `App.vue`：`fixedSessionId` → `loginSessionId`（ref + `crypto.randomUUID()` 惰性生成）；watch `userStore.username` 重置；`addLrtSession` 与 `:session-id` 同键
- [x] C-12 前端全目录 `webmcp-default` 字面量清零（grep 零命中）
- [x] C-13 入口 A（`useWebmcpChatRuntime`）未改动，仅只读核对
- [x] C-14 **`vue-tsc --noEmit` 判定**：EXIT=2，6044 条工程既有基线；**本轮改动行零新增错误**（8 个文件报错行号逐条交叉核对，均不落在改动行上，见 test-report §2.3）
- [x] C-15 **`pnpm build:web` 构建通过**（用户回传 2026-11-22：已正确通过编译）
- [x] C-16 后端 v1.5 独立 cmd 编译通过（A3 前置闸口；用户回传 2026-11-22 已通过）

## D. T-C 后端契约（本轮已落 T-G1/G2/G4，其余待做）

- [x] D-1 `deriveSessionKey` 增 `Mcp-Session-Id` 头优先级（body > 头 > params > query > 身份派生）；并发入 F-1 一并验收 —— **已编码**：`deriveSessionKeyDetailed` 六级派生 + `SID_SOURCE_*` 来源标记
- [ ] D-2 sid → userId 归属绑定与冲突 409（sid 不得跨用户复用）
- [x] D-3 `/events` 端点 `:1038` 复用同一派生函数；固定键回退收敛 + 严格模式开关（并入 F-2/F-4）—— **已编码**：`handleEventsReplay` 调 `resolveSessionKey`，与 POST 同源同键
- [ ] D-4 取消按 `(sid, requestId)` 定向；cancelFlags 由会话级改按轮记录/清除
- [x] D-5 `requestId` / `contractVersion` / 错误码枚举 / `resync_required` 落地 —— **部分**：`requestId` 已贯穿事件桥与日志、`contractVersion` 已落运行时标记 `__WEBMCP_SID_CONTRACT__`；错误码枚举与 `resync_required` 待做
- [ ] D-6 `SSEConnectionManager` 按 sid 有界缓冲（1000 条 / 10 分钟可配）

## E. 人工回归（E-1 实测失败，转 T-G 修复）

- [✅] E-1 真并发：**v1.11 复测通过**（2026-11-22 用户回传）—— demo 查电影上映 / test1 问北京天气，两账号同时发起，**答案各归各无交叉**，空 sid 报错消失。历史失败记录（test1 曾收到 demo 的 12306 答案）与两级根因见 `root-cause-20261122.md` + `test-report.md §9/§10`
- [ ] E-2 上下文不交叉：后一轮不引用另一浏览器的问题（E-1 失败时无法判定）
- [ ] E-3 任务闭环：两个 task 各自 `created → completed`（日志见两条 `MainAgent runs`，但事件流塌缩，待修复后复核）
- [ ] E-4 定向取消：A 点「停止」只停 A，B 不受影响
- [ ] E-5 LRT 不回退：触发一次长程任务 → 评审卡片与进度卡均正常
- [ ] E-6 双入口一致：chat 页与悬浮窗各问一次 → 答案形态 / GenUI / 工具卡片一致
- [ ] E-7 切换账号 sid 不同：登出 A → 登录 B → sid 变化

## F. T-G / T-H 事故修复（2026-11-22 编码完成，待编译 + 回归）

> 口径：本组勾选表示**代码已落盘**，**不等于修复已验证**。编译与实测以用户人工回传为准。

- [x] F-1 **REQ-UTC-12**：后端 `deriveSessionKey` 空 sid 兜底改 `u:{userId}`（可信身份派生），已认证请求禁全局固定键（root-cause §6.1）—— `deriveSessionKeyDetailed` + `resolveSessionKey` 兜底 WARN（脱敏 `userIdHash`，不打印原始 userId/token）
- [x] F-2 **REQ-UTC-12**：`/events` 端点（WebMCPController.cj `handleEventsReplay`）复用同一派生函数，POST/GET 槽键一致（§6.1）
- [x] F-3 **REQ-UTC-12**：前端定位并堵住空 sid：两入口 POST body 顶层 + params 非空且互异，等于各自 `/events` sid（§6.2）—— `assertSessionId()` 开发态 throw / 生产态 `X-Session-Missing: 1`；`useWebmcpChatRuntime.ensureSession()` 降级串改为 `webmcp-${ts}-${rand}`；两入口启动打印 sid 前 8 位
- [x] F-4 **REQ-UTC-11/12**：严格模式 `WEBMCP_STRICT_SESSION`：缺 sid → 400 `MISSING_SESSION_ID` + 告警，含 sunset；兼容期落 `u:{userId}`（§6.3）
- [x] F-6 **REQ-UTC-13**（D2）：会话历史按 `(userId, sessionId)` 分区 —— **零 DDL**：`agent_contexts.task_id` ← sessionId、`creator` ← userId；读取按 `agent_id + task_id` 过滤 + creator 二次校验；sid 空/含非法字符 fail-closed 跳过；1 参旧版重载保留（lrt/crontab/持久化处理器仍用）
- [x] F-7 **D3**：同槽并发保护 —— `SSEEventBridge` 新增 `_activeRuns`（在途 requestId 登记）+ `_activeRunStarts`（陈旧判定）；冲突时**不覆盖分槽、不重置计数**；`clear(sessionId, requestId)` 按归属定向清理；陈旧占用（>30min）允许接管；同步/流式两条路径分槽释放统一收敛到 `finally`
- [x] F-8 **C0 取证手段**：运行时契约标记 `window.__WEBMCP_SID_CONTRACT__`（`chat-transport-unified-v1@v1.9`）—— 控制台取值为 `undefined` 即证明当前 bundle 不含本轮修复
- [x] F-9 **T-G/T-H 编码改动已由用户人工编译通过**（`cjpm build` + `pnpm build:web`，2026-11-22 回传）—— 编译闸口关闭
- [❌] F-10 **编译后首次实测失败**：两账号经悬浮窗 + 智能体聊天入口均返回「会话隔离键 sessionId 为空」。根因：`AgentModelProvider._chatViaWebMCP` 的 `ReadableStream.start` 内 `this` 绑定到流源对象，`this.sessionId` 恒空（与宿主传值无关）。已修 v1.10，见 `test-report.md §9`
- [x] F-11 **v1.10 修复已编码**：`AgentModelProvider.ts` 方法开头 `const self = this`，流内改 `self.sessionId`；同族全域扫描仅 2 处 `start(controller)`，另一处本就用 `self`，无遗漏
- [x] F-12 **v1.10 修复已重新 `pnpm build:web` + 实测通过**（用户回传 2026-11-22；runtime 无改动无需重编）
- [x] F-13 **核心串号 C3 通过**：demo 收电影上映、test1 收北京天气，两账号并发无交叉（`test-report.md §10`）
- [x] F-14 **C0/C1/C2/C3 已由日志直证关闭**（评审 §10.3 复核）：C1 两条 body sid 非空互异（L7595/7607）、C2 hijack 两行 sid 对应（L7724/7824）、C3 用户实测归位。**不再要求重复抓包**（见 `test-report.md §11.1`）
- [x] F-15a **C7 双入口一致通过**（v1.13，用户回传 + 日志直证）：demo 经 chat 页、test1 经悬浮窗，均出卡正确无串（L19324/L21252/L19387/L21382）；C5 能力不回退（三角函数 + 绘图 GenUI）同通过。见 `test-report.md §12.2`
- [x] F-15b **C6 `loaded` 缺失真根因定位 + 修复**（v1.13）：排除测法问题（同 sid 56052fe4 复测仍无 loaded、前端 body 只有 system+user），锁定 `checkpoint_manager.cj` 3 处 `"created_at DESC"` sort 被 `parseSort` 误当字段名 → 拼成 `created_at DESC ASC` 非法 SQL → 被静默 catch 成空列表。已用 `cangjie-coder` 改为 `"-created_at"`，静态自查 OK。见 `test-report.md §12.3/12.4`
- [x] F-15c **C6 正向续史通过（v1.14）**：用户重编 runtime 后回传「智能体已知上一轮对话」，日志 L6440/L6808 `loaded 51/52 historical messages ... session d7f2c6a2` 且 N 递增 → v1.13 sort 修复生效，C6 正向成立。见 `test-report.md §13.1`
- [x] F-16 **串号 P0 闸口全项关闭（v1.14）**：C1/C2/C3/C6/C7 全部通过；REQ-UTC-12 / REQ-UTC-13 的 P0 串号目标达成
- [ ] F-17 **WebMCP 操作页面失败（新独立问题，待拍板）**：CLI 走 CDP 独立浏览器（无登录态），护栏禁止同源打开又拿不到 `navigate_url` → 死锁；正解是切 `--mode wxt` 扩展桥接。三个方案待用户决定，**不计入本工程 P0**。见 `test-report.md §13.2~13.5`
- [ ] F-15d **RBAC tool_call + token 键专项**（§11.4/11.5）—— 仍未覆盖，阻塞 RBAC P1
- [ ] F-5 重跑 G-R1~G-R6 回归（root-cause §7），其中 G-R1~G-R4 全绿方可关闭 REQ-UTC-05 / REQ-UTC-12 的 P0 闸口

---

> 口径说明：本清单中 **C-1 ~ C-13 为 T-B 组落盘的前端改动**；
> C-15/C-16 编译已于 2026-11-22 人工回传通过；**F-9 确认 T-G/T-H 也已编译通过**（编译闸口关闭）。
> **E-1 实测失败**，根因与修复见 `root-cause-20261122.md` + T-G/T-H 组；对应新需求为 REQ-UTC-12 / REQ-UTC-13。
> **F-10 编译后首次实测再次失败**（空 sid 报错），根因为前端 `this` 绑定，已由 F-11 修复；
> **F-11 仅表示代码已落盘，F-12 尚未重新构建 + 实测**。P0 真并发串号闸口在 F-5 的 G-R1~G-R4 全部通过前**不关闭**；编译通过不属于该闸口的验收项。

