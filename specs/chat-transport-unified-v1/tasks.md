# 任务分解：chat-transport-unified-v1

> SDD 工程：`chat-transport-unified-v1` · task 步 · 2026-11-22 · **v1.8（事故复盘后修订）**
> ⚠️ 2026-11-22：runtime + web 均编译通过，但真并发实测**串号失败**。新增 **T-G 事故修复组（P0，优先于 T-C 其余项）**；根因见 `root-cause-20261122.md`。
> 已定闸口：统一基线 = 单连接真流式；5 项待核实由 review §7 全部拍板；S1+S2 为 ATOMIC 硬约束。
> 上游：`research.md`（事实）、`spec.md`（REQ-UTC-01…12）、`design.md`（收敛方案 + 唯一契约）、`review.md`（拍板）、`root-cause-20261122.md`（2026-11-22 串号事故复盘）。
> 分组：T-A 核实（含 v1.5 前置闸口）→ T-B 前端收敛 → T-C 后端契约 → T-D 回归验证 → T-E 文档收口 → T-F 契约专项 → **T-G 事故修复（P0）**。每组独立可验证。
> 工程红线：仓颉改动用 `cangjie-coder`、AI 不跑 `cjpm build` / `pnpm`；Node 命令在仓库根；不新增 npm 依赖。
>
> **A3 前置闸口状态（2026-11-22 更新）**：v1.5 后端改造（事件桥/任务键/取消通知）已由用户独立 cmd 人工编译通过，web 也已构建通过；但同轮真并发实测仍串号，根因见 `root-cause-20261122.md`。因此 A3 作为"编译闸口"已关闭，**并发闸口未关闭**；后续以 T-G 为最高优先级，T-C 剩余项须与 T-G1/G2/G4 合并落地。

---

## 开发规范（全任务强制遵守）

1. **阶段口径**：四份 md 文档已完成并经 review 拍板；编码已启动（T-A~T-F），2026-11-22 串号事故后新增 T-G 事故修复组（P0，尚未编码）。AI 不跑 `cjpm build` / `pnpm` / Vite 构建。
2. 编码前：每处改动先 grep 工程内既有 import / 同类实现 / 官方技能，确认 API 存在；查不到即停并报告，禁止凭印象写 API。
3. 仓颉代码：用 `cangjie-coder`（查阅文档 → 检索代码 → 编辑适配 → 写入文件）。
4. 编译：由用户独立 cmd `cjpm build`，回传日志后再判断是否进入下一步；AI 不运行编译。
5. 不回退 agent-rbac-delegation-v1 的 v1.4/v1.5 成果；不采信客户端自报 userId。
6. 后端地址唯一来源 `getRuntimeMcpUrl()`；不写死域名；Vite `dedupe` 只 `['vue']`。
7. **ATOMIC（review §7.0）**：T-B1（补 sid）与 T-B2（去双源 + eventStream.ts 处置）同轮同验收，不得拆开交付。

---

## T-A 核实组（编码前置，先做）

| 任务 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| **T-A0** | **前置闸口：确认 v1.5 已通过人工编译 + §3D 真并发回归（A3）** | — | 用户回传编译日志与回归结论；未过则 T-C 转为"连带修复 v1.5"而非"只核实" |
| T-A1 | 只读核实取消链路 `cancel.ts` 现状：id / sid / requestId（review §7.1 已给锚点 :35-40，需本地复核） | T-A0 | 结论 + 文件行号，确认移除 id、补双键的落点 |
| T-A2 | 只读核实 `tools/call` 回传路径与 `dispatchNotificationToSession` 的 sid 传递（review §7.2） | — | 结论 + 证据；纳入 T-D/T-F 回归 |
| T-A3 | 只读核实 GenUI action 是否已有专用通道（review §7.3 判 OUT OF SCOPE） | — | 结论 + 证据（本期不改，只确认无专用通道） |
| T-A4 | 核实 `eventStream.ts:254-255` 重连分支 + `EventStreamOptions`（A2 漏改点），决定"参数化 sid 保留为续传器"还是"删除" | — | 给出处置结论 + 证据锚点；写入 T-B2 |
| T-A5 | 核实 `App.vue:33-37` `fixedSessionId` 生成与登录态联动点（review §7.5：惰性 UUID + 登录态重置） | — | 结论 + 影响面（App.vue / 取消链路 / 服务端绑定） |
| T-A6 | 核实后端 `deriveSessionKey` 是否已读 `Mcp-Session-Id` 头、`SSEConnectionManager` 事件 id 单调性与缓冲上限配置位（G3/G7） | T-A0 | 结论 + 文件行号，供 T-C 改造 |

## T-B 前端收敛组（悬浮窗向基线对齐）

| 任务 | 内容 | 依赖 | 验收 | 本轮状态 |
|---|---|---|---|---|
| T-B1 | 悬浮窗 `completion/complete` body 补 sessionId（顶层 + params），与入口 A 同形；sid 由宿主经 options 传入 provider | T-A5 | 抓取悬浮窗 POST body → 两处含同值 sid | ✅ 已编码（并补 `Mcp-Session-Id` 头） |
| T-B2 | **ATOMIC**：悬浮窗 turn 事件改由 POST 响应流独家提供；`/events` **降级为带外 LRT 通道 + 续传通道**并按 sid 参数化；**同步处置 `eventStream.ts` 写死键**（query 改 `sessionId=<sid>`） | T-A4 + T-B1（同轮） | 前端全目录 `webmcp-default` 零命中；流式显示 + LRT 卡片正常 | ✅ 已编码（grep 零命中） |
| T-B3 | 取消链路 `cancel.ts` 改 `notifications/cancelled`：移除 `id`，params 带 sessionId（requestId 待后端 T-C4） | T-A1/T-A5 | 见 T-F1（同会话两轮独立取消） | ✅ 部分完成（sid 已带；requestId 待后端） |
| T-B4 | `tools/call` 结果内联返回不广播；进度 `notifications/progress` 带 sid + toolCallId | T-A2 | 见 T-F2（同名工具并发不互换） | ✅ 核实无需前端改动（`callId` 内联定位，不广播） |
| T-B5 | GenUI action 本期不改（OUT OF SCOPE）；LRT 进度沿用共享契约，渲染不回退 | T-A3 | 两入口 LRT 行为一致；无新增专用通道 | ✅ 已编码（评审卡片走 LRT 带外通道） |
| T-B6 | `App.vue:33-37` sid 改登录会话级惰性 `crypto.randomUUID()`，登录/登出/切号重置 | T-A5 | 切换账号 sid 不同；旧 sid 失效 | ✅ 已编码（watch `userStore.username` 重置） |
| T-B7 | 入口 A（基线）保持不动，仅做对照验证 | — | 基线请求形态未被改动 | ✅ 未改动（只读核对） |

## T-C 后端契约组（接通 + 固化）

| 任务 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| T-C1 | `deriveSessionKey` 增 `Mcp-Session-Id` 头优先级：body 顶层 > 头 > params > query > 回退（G3，需查 HttpRequest 取头 API） | T-A0/T-A6 | 两入口 body + 多端头均能取到 sid，日志非零且不同 |
| T-C2 | 核实 v1.5 事件桥按 sid 分槽、`activeTasks` 键带 sid 每处连接点（不重写；v1.5 未过则连带修复） | T-A0/T-C1 | 并发事件按 sid 归位 |
| T-C3 | `/events` 端点（:1038）改为只做续传、校验 sid 归属；`?? "webmcp-default"` 回退受严格模式开关包裹 | T-A4/T-C5 | 不再有固定键主订阅依赖；越权订阅 409 |
| T-C4 | 取消 `dispatchNotificationToSession` 支持 `(sid, requestId)` 精确定位；改会话级 cancelFlags 为按轮记录/清除 | T-B3 | 见 T-F1 |
| T-C5 | sid 归属服务端强制：首次绑定 `(sid→userId)`，POST/通知/`/events` 校验，冲突 409（G4）；绑定用内存态，不新增表 | T-C1 | 见 T-F4 |
| T-C6 | 严格模式开关 + `webmcp-default` sunset：缺 sid 可配 400、告警计数；兼容期默认可关（G5） | T-C1 | 见 T-F6 |
| T-C7 | 契约字段落地：`requestId` 贯穿流事件与日志、`contractVersion` 识别、`response.failed` 错误码枚举、`resync_required`（G8/G9/G10） | T-C1~C6 | 契约文档可被端开发者独立实现；见 T-F |
| T-C8 | 有界缓冲与 `Last-Event-ID` 续传：SSEConnectionManager 按 sid 有界缓冲（建议 1000 条/10 分钟可配）、超限 `resync_required` | T-A6/T-C2 | 见 T-F3/T-F5 |

## T-D 回归验证组

| 任务 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| T-D1 | 真并发回归（两浏览器不同问题，来源于 agent-rbac-delegation-v1 §3D） | T-B/T-C | A/B 答案各归其主、上下文不交叉 |
| T-D2 | 任务闭环：两个 task 各自 created→completed，无悬空/认领 | T-D1 | 日志核对两个 taskId 完整闭环 |
| T-D3 | 双入口一致性：同一问题两入口各问一次 | T-B7 | 答案形态 / GenUI / 工具卡片一致 |
| T-D4 | 身份不回退：复用 v1.4/v1.5 串行切换 + 多浏览器在场用例 | T-B/T-C | RBAC 无回退 |
| T-D5 | 多端契约可接入性：按 design §5.5 写最小示例，跑三轮对话 + 一次取消 | T-C7 | 最小示例闭环 |
| T-D6 | 断线重连韧性按 T-A4 形态验证（续传，非主显示） | T-A4/T-B2/T-C8 | 内容不丢不串 |

## T-E 文档收口组

| 任务 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| T-E1 | 四份 md 按 review 落库清单修订到 v1.6；2026-11-22 事故后统一升 v1.8 | — | 四文件存在、无占位符、REQ 01…12 覆盖 |
| T-E2 | 更新当日工作日志，记录 review 拍板与编码启动 | T-E1 | `.workbuddy/memory/2026-11-21.md` 有条目；2026-11-22 事故复盘另记当日日志 |
| T-E3 | 回填本工程 test-report / checklist（按人工编译与真并发结论更新） | code 步 | ✅ 已回填：编译通过、真并发失败、T-G 待编码 |

## T-F 契约专项组（review §7 / G1-G4，可人工实测）

| 任务 | 内容 | 依赖 | 验收 |
|---|---|---|---|
| T-F1 | 同会话两轮并发，取消其一，另一轮继续产出；取消标志按轮清除 | T-B3/T-C4 | 精确取消单轮，不整会话停 |
| T-F2 | A/B 并发调用同名工具，结果不互换、进度不串流 | T-B4/T-C2 | 各归其主 |
| T-F3 | 同 requestId 重发 POST 两次 → 工具只执行一次 | T-C7 | 幂等，返回同一结果或 409 |
| T-F4 | 用 A 的 sid 以 B 身份 POST / 订阅 `/events?sessionId=A` | T-C5 | 409，拿不到 A 的事件 |
| T-F5 | 断线后带 lastEventId 续传；制造超缓冲事件 | T-C8 | 只回放本 sid 未读；超限 `resync_required` |
| T-F6 | 严格模式开/关两态发无 sid 请求 | T-C6 | 严格 400+告警；兼容可用+计数 |

---

## T-G 事故修复组（2026-11-22 新增，P0，优先于 T-C 其余项）

> 依据：`root-cause-20261122.md`。实测两条 completion body 的 `sessionId` 均为空串 → 后端回退 `webmcp-default` → 两用户事件写进同一槽 → 串号。
> 分组内 **G1+G2（后端身份派生兜底）+ G3（前端堵空串）必须同轮**：只修一侧仍会串或退化。

| 任务 | 内容 | 依赖 | 验收 | 本轮状态 |
|---|---|---|---|---|
| **T-G1** | `WebMCPController.deriveSessionKey`（:1161-1207）的兜底从全局 `webmcp-default` 改为**已认证用户派生** `u:{userId}`（复用 `deriveUserKey`）；缺 sid 时打 WARN。优先级：body 顶层 > `Mcp-Session-Id` 头（并入 T-C1）> params > query > 身份派生 > （未认证才）`webmcp-default` | 闸口：v1.5 已编译通过（✅ 2026-11-22） | 两条空 sid 请求落到不同 `u:{userId}` 键；日志出现兜底 WARN | ✅ **已编码**：`deriveSessionKeyDetailed` 六级派生 + 来源标记（`SID_SOURCE_*`）+ `resolveSessionKey` 兜底 WARN（脱敏 userIdHash）。**待人工编译 + 回归** |
| **T-G2** | `/events` 端点（:1038 的 `?? "webmcp-default"`）复用 T-G1 同一派生函数，保证 POST 与回放槽键一致 | T-G1 | `/events?sessionId=""` 与 POST 落到同一用户槽 | ✅ **已编码**：`handleEventsReplay` 删除 `?? "webmcp-default"`，改调 `resolveSessionKey(""`，req)`，与 POST 同源同键。**待人工编译 + 回归** |
| **T-G3** | 前端定位并堵住空 `chatSessionId`：两入口（App.vue 悬浮窗 / `views/chat` 的 `useWebmcpChatRuntime`）POST body 顶层 + params 的 sid **非空且互异**；加启动断言 + 抓包核对 | — | G-R2：两条 body sid 非空且不同，等于各自 `/events` sid | ✅ **已编码**（T-H3 承载）：`useWebmcpChatRuntime.ensureSession()` 降级串改为 `webmcp-${Date.now()}-${rand}`；两入口启动打印 sid 前 8 位 + 契约标记。**待人工编译 + 抓包核对** |
| **T-G4** | 严格模式开关 `webmcp.strictSession`（原 T-C6 提前）：开 → 缺 sid 400 + `MISSING_SESSION_ID` 告警；兼容期默认关 + sunset | T-G1 | G-R5：兼容期落到 `u:{userId}` 不串；严格期 400 | ✅ **已编码**：开关 `WEBMCP_STRICT_SESSION`（1/true/on/yes）；`sendMissingSessionId` 返回 400 `MISSING_SESSION_ID`。**待人工编译 + 回归** |
| **T-G5** | 重跑真并发回归 G-R1~G-R6（root-cause §7） | T-G1~G4 | G-R1~G-R4 全绿，P0 闸口方可关闭 | ⏳ **未开始**（等用户人工编译后执行） |

> 说明：T-G1/G2 让"客户端漏传 sid"最坏退化为同用户级共享，**不再跨用户**；T-G3 恢复登录会话级细分；T-G4 提供不符合契约时的硬闸门。三者叠加才同时满足"不串 + 可用 + 可观测"。

> **回归状态（2026-11-22 13:36 复测，FAIL）**：T-G1/T-G2 未落地（日志仍 `sessionId=webmcp-default`）；T-G3 未生效（日志 14177 body `sessionId:""`，前端解析到 11/17 旧包）。T-G1~T-G5 **重新打开为 P0**。

> **编码状态（2026-11-22 本轮收尾）**：T-G1/G2/G4 后端编码完成，T-G3 前端编码完成（并入 T-H3）。
> ⚠️ **"编码完成"不等于"修复完成"** —— 全部改动**尚未编译、尚未实测**，P0 闸口（G-R1~G-R4 全绿）**未关闭**。

### T-H 事故复测修复组（2026-11-22 13:36 复测，P0，D2/D3）

| 任务 | 内容 | 依赖 | 验收 | 本轮状态 |
|---|---|---|---|---|
| **T-H1** | **历史分区（D2，REQ-UTC-13）**：`CheckpointManager.saveCheckpoint` 增加 `sessionId/userId`，写 `po.taskId = sessionId`、`create(po, userId)`（现传的是 agentId）；`loadLatestCheckpoint(agentId, sessionId, userId)` 按 `agent_id + task_id`（并校验 userId）过滤；同步修改 `WebMCPProtocol.cj:1926` 与 `:1646` 两个调用点；sid 为空跳过加载并 WARN | T-G1（sid 必须先正确） | C6/C7：下一轮不载入他人历史；同用户两会话历史隔离；旧行不被加载（C2 的正文混合由 T-H2 关闭） | ✅ **已编码**：**零 DDL 变更** —— 复用 `agent_contexts.task_id` 存 sessionId、`creator` 存 userId；读取按 `agent_id + task_id` 过滤 + creator 二次校验；sid 空 / 含非法字符一律 fail-closed 跳过。**保留 1 参旧版重载**（lrt/crontab/持久化处理器仍在用）。**待人工编译 + 回归** |
| **T-H2** | **同槽并发保护（D3，REQ-UTC-12 补充）**：`SSEEventBridge.initialize` 检测同 sid 仍有未完成 run 时拒绝覆盖（冲突返回/内部计数键改 `sid|requestId`）；`clear(sessionId, requestId)` 只清本轮；`cancelAgent` 增加 requestId 定向 | T-H1 | C4：仅 A 停止不影响 B；思考链 step 不交叉；A 完成不清理 B 的槽 | ✅ **已编码**：新增 `_activeRuns`（sessionId→requestId 在途登记）+ `_activeRunStarts`（陈旧判定）；`initialize` 冲突时**不覆盖分槽、不重置计数**；`clear(sessionId, requestId)` 按归属定向清理；**陈旧占用接管**（>30min 允许新请求接管，避免 sid 被焊死）；同步/流式两条路径的分槽释放统一收敛到 `finally`（含 `Error` 型异常逃逸）。**待人工编译 + 回归** |
| **T-H3** | **前端模块来源与空 sid 硬断言**：为 `@opentiny/next-remoter` 增加 Vite alias 指向 `src/index.ts`（或 `pnpm install --force` + 重建），确保运行 11/21 之后源码；`AgentModelProvider._chatViaWebMCP` 空 sid 时开发态 throw、生产态带 `X-Session-Missing` 且后端 400；两入口启动打印并断言 sid 非空 | — | C0/C1：运行 bundle 含 `chatSessionId` 透传；两条 POST body sid 非空且互异 | ✅ **已编码**（alias 项见下方订正）：`assertSessionId()` 开发态 throw / 生产态打 error + 附 `X-Session-Missing: 1`；两入口启动断言 + 打印 sid 前 8 位；**运行时契约标记 `window.__WEBMCP_SID_CONTRACT__`** 作为 C0 取证手段。**待人工编译 + 抓包核对** |
| **T-H4** | **真并发回归 C0~C7**：按 `review.md §9.6` 执行双账号（demo/test1）并发、取消、断线续传、历史隔离四组用例 | T-H1~H3 | C1/C2/C3 全绿且 C4/C5/C7 全绿；日志同轮 `requestId` 的 POST/`/events` sid 一致 | ⏳ **未开始**（等用户人工编译后执行） |
| **T-H5** | **证据留痕**：`test-report.md` 记录本次 FAIL（14078/14177 空 sid、14155/14334 同槽、14410/14413 双初始化、1214 旧取消格式、14846 清共享槽）；修复后记录 PASS；`root-cause-20261122.md` 补充 D2/D3 | — | 报告含抓包与日志锚点，禁用"编译通过"作为通过依据 | ✅ 本轮已回填编码现状与待验证项；⏳ PASS 待回归后补录 |

> **⚠️ T-H3 的 Vite alias 前提已订正**：评审"前端实际跑旧包"的结论对 **build 路径不成立** ——
> `config/vite.config.base.ts` 早已存在 `@opentiny/next-remoter` → 本地包目录的 alias，
> 且 `vite-plugin-local-deps.js` 明确跳过对本地包二次构建，故 `pnpm build` 产物走的就是本地源码。
> 因此**不重复加 alias**（加了也无害但无收益），改以**运行时契约标记** `window.__WEBMCP_SID_CONTRACT__`
> 作为 C0 的取证手段：控制台执行该表达式，若为 `undefined` 即说明**当前运行的 bundle 不含本轮修复**
> （浏览器缓存旧 chunk / 部署了旧产物 / 走了非 alias 路径），而不是去猜 alias 配没配。


---

## 需求覆盖矩阵（REQ × 任务）

| REQ | 覆盖任务 | 状态 |
|---|---|---|
| REQ-UTC-01 两入口机制统一 | T-B1/T-B2/T-B6/T-B7、T-D3 | 前端已编码，待编译 + 回归 |
| REQ-UTC-02 唯一 sessionId 语义（ATOMIC） | T-A5、T-B1/T-B2、T-C1/T-C2 | 前端已编码；后端 T-C1 **已编码**（`deriveSessionKeyDetailed` 六级派生 + `Mcp-Session-Id` 头），待编译 + 回归 |
| REQ-UTC-03 取消/工具/GenUI/LRT 对齐 | T-A1/A2/A3、T-B3/B4/B5、T-F1/T-F2 | 前端已编码（sid 定向取消、LRT 带外保留、GenUI OUT OF SCOPE）；requestId 双键待 T-C4 |
| REQ-UTC-04 后端唯一契约 / 多端（ATOMIC） | T-C7、T-D5、design §5 | 文档已定；契约标记 `__WEBMCP_SID_CONTRACT__` 已落地，其余待编码 |
| REQ-UTC-05 真并发隔离 | T-D1/T-D2、T-C2 | ⏳ 待人工实测（P0 闸口未关闭） |
| REQ-UTC-06 身份不回退 | T-C1/T-C4、T-D4 | 已定（v1.4/v1.5 已有） |
| REQ-UTC-07 断线重连韧性 | T-A4、T-B2、T-C3/T-C8、T-D6、T-F3/T-F5 | 前端侧已降级为带外+续传形态；后端有界缓冲待 T-C8 |
| REQ-UTC-08 本轮边界 | 全程（AI 不跑 cjpm/pnpm） | ✅ 持续遵守（本轮仅跑静态自查脚本，未触发任何构建） |
| REQ-UTC-09 存量兼容 | T-B7、T-D4、design §8 | 已定，待回归 |
| REQ-UTC-10 sid 归属强制校验 | T-C5、T-F4 | 已定（G4），待编码 |
| REQ-UTC-11 严格模式 + sunset | T-C6、T-F6、**T-G4** | ✅ **已编码**（`WEBMCP_STRICT_SESSION` + 400 `MISSING_SESSION_ID`），待编译 + 回归 |
| **REQ-UTC-12 空 sid 隔离键须由已认证身份派生，禁全局固定键** | **T-G1/T-G2/T-G3/T-G5、T-H2** | ✅ **编码完成**（后端六级派生 + 前端空 sid 硬断言 + 契约标记）；⏳ **待人工编译 + G-R1~G-R4 回归** |
| **REQ-UTC-13 会话历史按（userId, sessionId）分区** | **T-H1/T-H4/T-H5** | ✅ **编码完成**（零 DDL，`task_id` + `creator` 分区 + creator 二次校验 + sid 白名单防注入）；⏳ 待编译 + 回归 |

---

## 完成状态（2026-11-22，本轮编码收尾，v1.9）

- [x] `research.md` 落盘（两入口链路 / sessionId 流 / 显示源差异 / 后端契约 / 串号根因）
- [x] `spec.md` 落盘（REQ-UTC-01…13 + EARS 验收；v1.8 新增 REQ-UTC-12，v1.9 新增 REQ-UTC-13）
- [x] `design.md` 落盘（单连接真流式收敛 + 唯一聊天接口契约 + 五项拍板决策；v1.8 增加身份派生兜底）
- [x] `tasks.md` 落盘（T-A~T-H + 覆盖矩阵；T-G/T-H 为事故修复 P0）
- [x] `review.md` 第三方复核，5 项待核实全部拍板，A2/A3/A4 已落库（v1.6）
- [x] `review` §8 修正版落库：`/events` 由「删」改「降级为带外 LRT + 续传」，S2 表述同步修订（v1.7）
- [x] `review.md` §9 落库：编译后复测 FAIL 复盘（D1 空 sid / D2 历史按 agentId / D3 思考链分槽），修复方案与 C0~C7 验收（v1.9）
- [x] T-A 核实组完成（A1~A6 取到确定性代码依据；A3 编译闸口 2026-11-22 已由用户回传通过）
- [x] **T-B 前端收敛组编码完成**（8 个文件，见 design §3.4）：S1 补 sid 入 body/params/头、S2 去双源 + LRT 带外、S3 取消带 sid 去 id、S4 核实无需前端改动、S5 LRT 能力保留、S6 登录会话级 UUID
- [x] 前端 `webmcp-default` 字面量清零（grep 零命中）
- [x] 前端类型检查 / `pnpm build:web`：用户 2026-11-22 回传编译通过
- [x] runtime v1.5：用户 2026-11-22 回传独立 cmd 编译通过
- [x] **T-G/T-H 编码后重编通过**：用户 2026-11-22 再次回传 `cjpm build` + `pnpm build:web` 均正确通过 —— **编译闸口关闭**
- [x] `root-cause-20261122.md` 落盘：确认两条 completion body 的 sid 均为空串 → 后端回退 `webmcp-default` → 两用户 SSE 事件写进同一槽
- [x] **T-G 编码完成**：T-G1（后端六级派生 + 兜底 WARN）、T-G2（`/events` 同源同键）、T-G4（严格模式 400）；T-G3（前端空 sid 硬断言）并入 T-H3
- [x] **T-H 编码完成**：T-H1（历史零 DDL 分区）、T-H2（同槽并发保护 + 定向清理 + 陈旧接管 + `finally` 收敛）、T-H3（前端断言 + 契约标记）
- [x] 静态自查通过：4 个 `.cj` 文件括号配平 + 块注释嵌套深度 + `catch(Error)+throw` 形态扫描（脚本 `.workbuddy/_cj_lint.py`）
- [x] 顺带修正既有缺陷：`WebMCPProtocol.cj` 原 `catch (e: Error)` **捕不到业务异常**（`Error` 与 `Exception` 是平行基类），已改 `catch (e: Exception)`
- [❌] **编译后首次实测失败（v1.10 起因）**：两账号经两入口聊天均报「会话隔离键 sessionId 为空」。根因 `AgentModelProvider._chatViaWebMCP` 的 `ReadableStream.start` 内 `this` 绑定到流源对象 → `this.sessionId` 恒空，与宿主传值无关。见 `test-report.md §9`
- [x] **T-J（新增）v1.10 修复已编码**：`AgentModelProvider.ts` 方法开头 `const self = this`，流内 `this.sessionId` → `self.sessionId`；同族全域扫描无遗漏
- [x] **v1.10 修复已重新 `pnpm build:web` + 实测**（runtime 无改动无需重编）
- [x] **核心串号 C3 通过**（v1.11，用户回传）：demo 收电影上映、test1 收北京天气，两账号并发无交叉；空 sid 报错消失。见 `test-report.md §10`
- [x] **C0/C1/C2/C3 已关闭**（评审 §10.3 日志直证）：C1 body sid 非空互异、C2 hijack 分槽、C3 用户实测归位；不再重复抓包（见 `test-report.md §11.1`）
- [x] **C7 双入口一致通过**（v1.13）：demo 经 chat 页、test1 经悬浮窗均出卡正确无串；C5 三角函数 + 绘图能力不回退同通过（日志直证 `test-report.md §12.2`）
- [x] **C6 `loaded` 缺失真根因修复**（v1.13）：排除测法问题后锁定 `checkpoint_manager.cj:124/158/220` 用 SQL 风格 `"created_at DESC"` 作 sort → 拼成非法 SQL 被静默吞成空列表；已用 `cangjie-coder` 改为 `"-created_at"`（3 处）+ 静态自查 OK（`test-report.md §12.3/12.4`）
- [x] **C6 正向续史通过（v1.14）**：用户重编 runtime 后回传「智能体已知上一轮对话」，日志 L6440/L6808 `loaded 51/52 historical messages ... session d7f2c6a2`（N 递增）→ v1.13 sort 修复生效（`test-report.md §13.1`）
- [x] **串号 P0 闸口全项关闭（v1.14）**：C1/C2/C3/C6/C7 全通过，REQ-UTC-12 / REQ-UTC-13 的 P0 串号目标达成
- [ ] **新独立问题：WebMCP 操作页面失败，待用户拍板**（`test-report.md §13`）：根因 = runtime 加载的 skill v1.2.0 走 CDP 独立 Chrome（无登录态）+ 护栏禁同源打开 + 该浏览器无 `navigate_url` → 死锁；正解 = 切 `--mode wxt` 扩展桥接（仓库已有 wxt skill v2.0.0）。**不计入本工程 P0，建议独立立项**
- [ ] RBAC tool_call + token 键专项仍未覆盖（§11.4/11.5），阻塞 RBAC P1
- [ ] T-C 剩余契约项（requestId 双键、sid 归属校验、有界缓冲等），与 T-G 合并推进
- [ ] T-D/T-F 人工回归：G-R1~G-R6 + 契约专项，均待 v1.10 重新构建后重跑

> **v1.11（2026-11-22）核心串号 C3 实测通过**：demo 收电影上映 / test1 收北京天气，并发无交叉。
> 事故修复目标（多用户并发串号）已达成；A3 编译闸口、v1.10 空 sid 修复均经实测验证。
> **但 P0 整体验收闸口仍未关闭**：C6 历史隔离（D2 根因的直接验证）、C1 抓包、C7 chat 页入口三项待回传（最小集见 `test-report.md §10.3`）。
> 严格按 SDD 纪律不宣布"工程整体验收完成"，亦不把 C3 单项通过冒充全量回归通过。

