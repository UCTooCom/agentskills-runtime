# 测试报告：agent-rbac-delegation-v1

> SDD 工程：`agent-rbac-delegation-v1` · test 步 · 2026-11-22 · v1.6 真并发证据继承
> 口径：**只记录静态检查 + 人工验证口径，不冒充构建/实测通过**。编译由人工独立 cmd 完成并回传日志。
> v1.4：token 键改由 per-agent `AgentSessionContext` 派生，v1.3 的 `getTokenKey()` 方案撤销。
> v1.5：SSE 通道改用前端 POST body 的独立 `sessionId`；事件桥与任务归属按 agent 实例的会话上下文隔离。
> v1.6（2026-11-22）：`chat-transport-unified-v1` 的真并发实测覆盖本工程 AC-4 + AC-9 普通聊天 SSE 部分。
> **v1.7（2026-11-24）**：`webmcp-agent-web-operation` 工程全量实测通过（Chrome/Edge 任意角色均可 WebMCP 操作），
> 补齐 AC-9 tool_call 回传与 token 键派生证据；**P0 全量闸口打开，P1 解锁**。依据本文件 §9。

---

# 0. 当前状态

| 阶段 | 状态 | 说明 |
|---|---|---|
| P0 会话隔离（多用户在场 + 身份/菜单/SSE/闭环） | ✅ 人工实测通过（2026-11-21 两轮日志） | 先后切换 + 两浏览器同时在场均通过：身份零串号、菜单按人类 userId 隔离、SSE 双通道稳定、对话完整闭环、进程全程存活；见 §3A / §3C |
| P0 会话隔离（请求级真并发 / AC-4） | ✅ **普通聊天场景通过**（v1.6 继承） | 2026-11-22 `chat-transport-unified-v1` 真并发实测：两请求相隔 ~44ms，body sid 非空互异（L7595/7607）、hijack 分槽（L7724/7824）、两 task 各自 status=2 闭环。**普通聊天场景证据成立**；首轮失败（§3D）保留为历史事故 |
| P0 会话隔离（AC-9 普通聊天 SSE 双键） | ✅ **本轮覆盖部分通过**（v1.6 继承） | 真实 sid 贯穿 POST / `/events` / 事件桥 / 清理，无 `webmcp-default` 塌缩；证据见 `chat-transport-unified-v1/test-report.md §11.1` |
| P0 会话隔离（tool_call 回传不串） | ✅ **通过**（v1.7 继承） | `webmcp-agent-web-operation` 全量实测：54 次 `tool_result handled`、0 次新增 `tool_call timed out`、11 个不同 sid 并存；Chrome/Edge、管理员/普通用户均能正确操作。证据见 §9 |
| P0 会话隔离（token 键派生） | ✅ **通过**（v1.7 继承） | 日志出现两个不同人类 id 的 `tokenKey=u:acca5836…` / `u:505cf909…`，均"No delegated token, skip Authorization auto-inject"（P0 阶段尚无委托 token，符合预期）；键源隔离成立、无全局回退。证据见 §9 |
| P0 全量闸口 | ✅ **已打开**（2026-11-24） | AC-4 / AC-9 普通聊天 SSE / tool_call / token 四项均有人工实测证据；P1 解锁 |
| P1 委托凭据 | 🔵 签发+撤销+脱敏均实证通过 | P0 闸口已开解锁 P1；T-08~T-17 编码落盘、编译通过、DDL 已执行；AC-P1-1 签发（§17）、AC-P1-5 脱敏（§19.1）、AC-P1-3 撤销隔离（§20，日志+psql 查库双证据）均通过；仅差 AC-P1-2 兼容 / AC-P1-4 能力解析补测，P1 全量闸口暂未开 |
| P2 物化审计 | ✅ 三任务实证完成（2026-11-28，见 §35） | T-19/T-20 物化幂等实证（§33）、T-21 审计四元组首次真实落值四列全对（§35）、T-22 归属口径勘误；**P2 闸口按手册判据可开**（待用户确认） |
| P3 交集 | 🔵 编码落盘 + T-31 已执行（2026-12-03，见 §39） | T-25~T-29 编码已落盘（13 个代码文件 + 2 个配置文件）；T-31 迁移脚本**已实际执行**并查库自检通过（13/13 映射、非法 0、未映射 0、数据无损）；**design §4.5 初稿映射假设被实测证伪**已勘误（§39.2.1）。**未编译、未实测**；T-30 清单见 §39.5（一项未跑）；P3 闸口未开，enforce 开关仍为 `false`（shadow mode） |

图例：⬜ 未做 ｜ 🟡 静态检查完成待人工 ｜ 🔵 编码中待编译 ｜ ✅ 人工回传日志确认通过

> 实测依据：
> - `logs/agentskills-runtime-162019.log`（7419 行，先后切换 + 后续进程退出复盘）。
> - `logs/agentskills-runtime-20261121-195859.log`（3939 行，重启后两浏览器同时在场；本轮复核重点）。
> 用户操作序列：test1 登录 → demo 登录（两浏览器同时在场）→ 各自聊天 → demo 触发工具链（webmcp-cli / cli_execute）。

---

# 1. 静态检查记录（AI 侧，可做）

> 每处仓颉改动后填：文件:line、改了什么、API 依据（grep 证据）、静态自查结论。

| 任务 | 文件:line | 改动摘要 | API 依据 | 静态结论 |
|---|---|---|---|---|
| T-01 | `src/core/**/*.cj` | grep 无 `import magic.tool`；`AgentSessionContext` 定义与 LRT 注入先例 | `agent_session_context.cj:17-35`、`skill_aware_agent.cj:85-92` | 不成环，方案可行 |
| T-02 | `WebMCPController.cj:1159-1168` | 新增 `deriveUserKey(req)`，直读 `req.locals["userId"]` 派生 `u:{userId}` | `_extractUserId:1179-1203` 同款 locals 转型写法 | 静态通过；query/header 不参与 |
| T-03 | `WebMCPController.cj:231/234-242/295/297-304/381/385-392` | 三处 `_sessions` 键改 `protocolKey`；通知入口同步传 key | `_sessions` 定义 `:52`，HashMap `contains/get/add/remove` 均为既有用法 | 静态通过；未跑编译 |
| T-04 | `WebMCPController.cj:229/380`、`WebMCPToolContext.cj:118-120` | SSE 键仍 `webmcp-default`；`registerDefaultContext` 保持 3 参 | `WebMCPToolHelper.cj:42/74` 推送键语义未变 | 静态通过；未跑实测 |
| T-06 | `http_tool.cj:7/22/34/161-187/245-249`；`builtin_tools_registry.cj:7/15/18/61-62`；`skill_aware_agent.cj:69` | HttpTool 持有 per-agent context；注册表透传；Agent 注入；删 `SessionContext` 回退 | `AgentSessionContext.userId` 为 public；命名可选参数先例 `skill_aware_agent.cj:38`、`lrt_tool_factory.cj:36` | 静态通过；未跑编译 |
| T-32/v1.5-A | `WebMCPController.cj:230/379`、`deriveSessionKey:1161-1207`、`dispatchNotificationToSession:295` | 新增 body→`sessionId` 提取；SSE reset/register/push/unregister、protocol `setSessionInfo`、取消通知全部改用它 | `useWebmcpChatRuntime.ts` POST payload 顶层+params 均带 sid；`JsonObject.get` 返回 `Option`（知识库 `stdx.encoding.json.class.jsonobject.get`） | 静态通过；未跑编译 |
| T-32/v1.5-B | `sse_event_bridge.cj:40-58/82-191/239-316`、`WebMCPProtocol.cj:1695/2047/2053`、`skill_aware_agent.cj:64-70` | bridge 状态按 sid 分槽；事件从 `evt.agent` 反查 sid；`clear(sessionId)` 只清本会话；Agent 暴露只读 `sessionId` | `AgentOp.chatLLM:80` 事件带同一 agent 实例；`agent_runtime_bridge.cj:7` 同包已有 `import magic.skill.SkillAwareAgent` 先例 | 静态通过；未跑编译 |
| T-32/v1.5-C | `agent_persistence_event_handler.cj:6-7/54-70/122/202/224/250/272` | `activeTasks` 键从 `agentName` 改为 `s:{sid}|{agentName}`，同名 MAIN agent 并发不再互相覆盖 | `ConcurrentHashMap.add/get/remove` 既有用法；`Agent` 与 `SkillAwareAgent` 导入同包已有先例 | 静态通过；未跑编译 |

---

# 2. 人工编译记录（用户回传）

| 轮次 | 编译命令 | 结果 | 错误摘要 | 修复对应任务 |
|---|---|---|---|---|
| 1 | 人工独立 cmd `cjpm build` | ✅ 编译通过（用户回传，2026-11-21） | — | — |

> AI 不运行 `cjpm build`。每次回传日志后在此登记，并按 cangjie-coder"同族全域 grep"铁律修复。
> 日志起始段可见 v1.4 新增工具注册生效：`[BuiltinToolsRegistry] Registered: HttpTool`（`:363`）——`registerAll(sessionContext:)` 链路已随编译进入运行态。

---

# 3. P0 并发冒烟用例（T-07 + T-32，待人工执行）

**前置**：A、B 两个不同人类用户账号，各自登录；编译通过已回传。

| 用例 | 步骤 | 期望 |
|---|---|---|
| AC-4 会话隔离 | A/B 并发聊天 30 分钟 | SSE 事件不串会话；菜单不含对方数据；`_userId` 各自稳定 |
| AC-9 双键-SSE | A/B 并发；观察 `/events?sessionId=webmcp-default` | 两用户流式事件都到达、不丢 |
| AC-9 双键-工具 | A/B 各触发一次前端工具调用 | tool_call 回传各自收到，无一方收到另一方结果（验证 `getSessionId()` 未被误改为 `u:` 键） |
| AC-9 键源-token | 检查 `TokenManager` 键与各自 agent 实例上下文 | A 的 token 键 `u:{A}`、B 的 `u:{B}`，互不覆盖；两侧 HttpTool 各持自己的 `AgentSessionContext` |
| T-06 死代码 | 断 token 场景 | 有明确"无 token"日志，非静默失败、非 `SessionContext` 回退、非全局默认绑定回退 |
| 已知限制 | 同用户多标签 | 共用 protocol 实例（本轮不解决，记录现象即可） |

---

# 3A. 实测日志复核（2026-11-21，AI 侧只读核对）

> 依据：`logs/agentskills-runtime-20261121-162019.log`。**串行切换**测试，不是 A/B 并发。

## 3A.1 已确认通过（有日志证据）

| 验收点 | 证据（行号 / 数值） | 结论 |
|---|---|---|
| 编译产物含 v1.4 改动 | `:363` `[BuiltinToolsRegistry] Registered: HttpTool` | ✅ `registerAll(sessionContext:)` 链路进入运行态 |
| 人类帐号双身份隔离 | demo=`505cf909-5e0e-4dde-b215-74274d2cc548`（`:2339/2340`）；test1=`acca5836-eba4-454b-9a95-a772758271f3`（`:4986/4987`） | ✅ 两用户身份独立；`agentId=4dfc6252…`/`agentUserId=8803ed58…` 两用户相同属 MainAgent 单例，符合 P0 范围 |
| RBAC 主体仍是人类 | demo 权限检查 user=`505cf909…`（`:2352`），命中全局 `*`（`:2354-2356`）；test1 在 `/api/v1/uctoo/agents/100/1` 被拒 `Permission denied`（`:5000-5002`） | ✅ 超管/普通用户权限差异正确，未用 agent 帐号击穿 |
| 菜单按人类 userId 隔离（核心） | demo 会话全段 `:2934-3343`：`Got 151 permissions` / `Built 11 root items` / `Menu context … 150 items`，userId 恒 `505cf909…`；test1 会话全段 `:5462-6427`：`Got 44 permissions` / `Built 28 root items` / `44 menu items`，userId 恒 `acca5836…` | ✅ demo 时段 `acca5836` 出现 0 次，test1 时段 `505cf909` 出现 0 次；菜单无串号 |
| SSE 键保持 webmcp-default | demo 两轮 `:2805/2969/3035`、test1 两轮 `:5299/5530/5640/6224/6361/6929`，`sessionId=` 均为 `webmcp-default` | ✅ 未被误改为 `u:` 键，前端订阅链路未断 |
| 对话正常完成 | demo 两轮 task `3b77ad4c`/`0b38e090` `status=2 (completed)`（`:3036/3454`）；test1 第二轮 `:6929 Real stream completed` | ✅ 流式对话闭环，无卡死 |
| 无会话隔离相关异常 | 全日志 ` ERROR ` 仅 2 条，均为 `WebFetchTool` 外网搜索 TLS/连接失败（`:6599/6679`，bing/google），与身份/session 无关 | ✅ 无鉴权 401/403 异常串号 |

## 3A.2 未被本次覆盖（不得据此宣称通过）

| 验收点 | 缺口 | 处置 |
|---|---|---|
| AC-4 A/B **并发** 30 分钟 | 本次是"先后切换、非同时在场"；后一用户 `setSessionInfo` 覆盖前一用户 `_userId` 的并发场景未触发 | 需两浏览器同时在线聊天复测 |
| AC-9 双键-工具（tool_call 回传不串） | 全日志无 `tools/call`/`tool_call`/`executeToolCall` 记录，未触发前端工具调用 | 需 A/B 各触发一次工具调用 |
| AC-9 键源-token（`u:{userId}` 隔离） | 全日志无 `[HttpTool] Auto-injected Authorization`/`TokenManager` 记录；`:6606/6707/6785` 的 `Bearer sk-…` 是 LLM 通道 API Key，非委托 token | 需触发需登录态的出站 HTTP 工具，核对 token 键 |
| T-06 断 token 场景日志 | 未构造断 token，无 `无 token` 明确日志样本 | 待专项构造 |
| 登出撤销（P1 REQ-5） | 用户口述"退出登录"，日志无 logout/revoke 事件（登出主要清前端态，runtime 侧 P0 未做撤销） | 属 P1，不计入 P0 结论 |

## 3A.3 结论

**本次串行实测符合 v1.4 P0 在"先后切换"场景下的开发预期，可以判定该场景通过；但 AC-4 并发、AC-9 工具回传/token 键三项未被覆盖，不能宣称 P0 全量验收通过。**
建议下一步用两个浏览器并发聊天 + 各触发一次工具调用补测，再关闭 P0 闸口。

---

# 3B. 并发+工具调用补测复盘（2026-11-21 17:27–17:52，失败）

> 用户操作：Chrome 已登录 test1 → 新开 Edge 登录 demo → 与智能体聊天并多次调用网络检索工具 →
> 检索任务长期 loading → 再发消息要求"停止网络检索任务"→ 智能体无正确回复 →
> 切回 Chrome 用 test1 聊天也无法收到返回。截图：`edge_admin_chat_error.png`、`chrome_test1_chat_error.png`（均 `[Error: Failed to fetch]`）。
> 依据：同一日志 `:7420-10817` + 现场端口/进程核查。

## 3B.1 根因（后端进程已退出，非 P0 会话隔离代码缺陷）

| 证据 | 数值 / 事实 | 结论 |
|---|---|---|
| 日志停止写入 | 最后一行 `:10817` 时间 `17:52:36`，文件 mtime 同为 `17:52:36`；核查时刻 `18:26`，**34 分钟无任何新日志** | 后端已停止处理请求 |
| 末任务未闭环 | `task c473ed61…`（`:10446`，17:50:10 created for MainAgent）**只有 created，无 `status=2/3/4/5` 更新**；日志停在并发 `cli_execute`（yuanbao-search）与 WebFetch 重试中 | 长工具链执行中进程终止 |
| 端口/进程核查 | 进程列表无 runtime 主进程；日志停写且任务未闭环（**端口判据后更正：runtime `.env` 为 `PORT=443`，本就不监听 8080，故"8080 无监听"不能作为退出证据；真正的判据是日志停写 + task 未闭环 + 无主进程**，见 §3C.0） | 后端进程不存在 → 所有前端请求 `Failed to fetch` |
| 无关闭日志 | 全日志无 shutdown/stopping 记录，Windows 应用错误日志（1000/1001）无对应崩溃事件 | 无法从日志断定是主动 kill / 窗口关闭 / OOM / 运行时崩溃，**只能确定进程已不在** |
| 身份链仍正确（到退出前） | 17:39 demo 登录后菜单仍 `505cf909…`（151 权限，`:8391-10438`）；17:50 末轮仍 `505cf909…`；**17:50 后 `acca5836` 出现 0 次** | 退出前无串号证据；test1 未收到返回是"后端已无"，非"串到 demo 通道" |

## 3B.2 触发因素（间接证据，非定论）

- Edge demo 末轮（17:50）智能体在**一个 action 内并发发起 3+ 个 `cli_execute`**（`:10493-10527`，每个 `timeout:120~180s`），
  叠加 `WebFetchTool` 多次 TLS 失败重试（`:10548/6595/6679`），单轮跑到 17:52:36 仍未完成，符合用户"一直 loading"的描述。
- 用户随后点"停止网络检索任务"、切回 test1 发言，均发生在 `17:52:36` 之后 —— 此时后端已退出，**并非取消机制或身份串号导致无回复**。
- 未观测到 `notifications/cancelled` 在该轮被处理（日志末段只有 `:8095` 那次早期取消），无证据表明停止请求被后端接住。

## 3B.3 本轮对 P0 复核的影响

- **不推翻** 3A.1 串行场景结论（那部分日志完整、task 闭环、身份零交叉）。
- **仍无法覆盖** AC-4 并发 / AC-9 工具回传 / token 键：本轮虽是多浏览器并发，但后端在中途退出，未形成有效的并发对话闭环，
  三项依旧"未验证"，不能据本轮判定通过或失败。
- **新增待排查项（非 P0 代码范围，但阻塞 P0 闸口实测）**：长工具链（并发 cli_execute + 外网失败重试）期间 runtime 进程退出，
  需用户回传实际退出方式（是否手动关闭窗口 / OOM / 运行时崩溃）与启动终端输出，再定性；本轮**不修改 P0 代码**。

---

# 3C. 重启后两浏览器复核（2026-11-21 19:59–20:10，AI 侧只读）

> 依据：`logs/agentskills-runtime-20261121-195859.log`（3939 行，复核时仍在实时写入）。
> 用户操作：重启 OS → 重启 runtime → Chrome(test1) + Edge(demo) 同时在场聊天，demo 侧触发工具链。

## 3C.0 上一轮端口判据更正

- `.env:29 PORT=443` —— runtime 监听 **443**，不监听 8080。上一轮 §3B"8080 无监听⇒进程退出"的推断依据无效。
- 但 §3B"进程已退出"的**结论仍成立**，依据是其余三条：日志停写 34 分钟、末 task `c473ed61` 只有 created 无 completed、进程列表无 runtime 主进程。
- 本轮 runtime 全程存活：日志 mtime 持续推进至 20:10:32（复核时 20:09+），443 由 PID 1916 监听且连着 postgres(5432)。上一轮的退出未复现；退出根因仍不明（用户口述 cmd 窗口全黑、系统卡顿、多 agent 切换，无法证实 OOM 或崩溃）。

## 3C.1 已确认通过（有日志证据）

| 验收点 | 证据 | 结论 |
|---|---|---|
| 两用户同时在场 | test1 `acca5836` 身份 `:1169`(20:00:23) 起、demo `505cf909` `:1646`(20:01:20) 起；AgentAutoLogin test1 `:2021`(20:01:31)、demo `:2597`(20:02:28) | ✅ 两个人类身份在时间上真实交叠，非纯串行切换 |
| 身份零串号（核心） | test1 对话闭环段 `2200-2541` 内 demo 身份出现 **0 次**；demo 对话闭环段 `3099-3719` 内 test1 身份出现 **0 次**；两段字母身份交叉检查均为 0 | ✅ 高频菜单/权限注入期间无跨用户污染 |
| 菜单按人类 userId 隔离 | test1：`Got 44 permissions`/`28 root items`/`44 menu items`，userId 恒 `acca5836`（`:2362/2497`）；demo：`Got 151 permissions`/`11 root items`/`150 menu items`，userId 恒 `505cf909`（`:3229/3297`） | ✅ 两用户菜单权限差异正确，未串 |
| RBAC 主体仍是人类 | 16 条 `Permission denied` 全在 test1 时段（20:00:24–20:01:32），demo 时段 0 条；demo 命中全局 `*` | ✅ 普通用户被正常拒绝，超管通行，无借智能体越权 |
| SSE 双通道各自稳定 | 工具/流式通道 `webmcp-default`（`hijacked :2430/3264` → `completed :2539/3717`）；前端会话通道 `uctoo-session-<ts>`（`:1453/1769`，来源 `web-admin/src/App.vue:37` 固定 id）。20:10:24 一次正常 closed→重连 `:4005/4013` | ✅ 两通道不冲突，断线重连健康；无断流 |
| 对话完整闭环 | task `80c34dfe`(test1, `:2513→2540`) 与 `7ed45967`(demo, `:3302→3718`) 均 `status=2`；demo 末轮 `AgentResponseStatus.Success` `:3715` | ✅ 两轮都正常完成，上一轮卡死未复现 |
| 无鉴权/隔离异常 | 全日志 ` ERROR ` 仅 1 条：`:3324 GetSkillContentTool Skill not found: uctoo-operator`（技能文档缺失，与身份无关），且对话仍成功完成 | ✅ 无 401/403 串号异常 |
| 工具链进入运行态 | demo 轮 `:3446-3670` 大量 `cli_execute`（webmcp-cli state / 浏览器接管），与用户"触发工具"描述一致 | ✅ 工具执行链路工作 |

## 3C.2 仍未覆盖（不得据此宣称 P0 全量通过）

| 验收点 | 缺口 | 处置 |
|---|---|---|
| AC-4 请求级真并发 | 两浏览器虽同时在场，但 `completion/complete` 是**串行处理**：test1 stream `:2200-2539`(20:02:07–20:02:13) 完成后，demo stream `:3099-3717`(20:04:02–20:05:46) 才开始；同一时刻只有一个 stream 在跑 | 需两浏览器**同一秒**各发一条消息，确认两个 `setSessionInfo`/stream 交错且各归其主 |
| AC-9 双键-工具回传 | 全日志无 WebMCP `tools/call` / `pushMessage(...,"tool_call",...)`；`cli_execute` 是 runtime 侧内部工具，**不是**前端页面注册工具的回传 | 需在聊天中触发一次前端 WebMCP 工具（如 `page-agent-tool`）并观察回传归属 |
| AC-9 键源-token | 无 `[HttpTool] Auto-injected Authorization`/`TokenManager` 记录，无法证明 token 键为 `u:{userId}` 且互不覆盖 | 需触发需登录态的出站 HTTP 工具，核对 token 键 |
| 网络检索工具稳定性 | demo 触发的 webmcp-cli / cli_execute 工具链在上一轮曾伴随进程退出；本轮未卡死但与多 agent 切换并发，因果未定 | 属工具稳定性（非 P0 代码），建议单独压测；另开任务 |

## 3C.3 结论

**本轮重启后的两浏览器实测，在"多用户同时在场"这一更接近真实的场景下，符合 v1.4 P0 的开发预期，且比上一轮更强：身份/菜单零串号、SSE 双通道稳定、两轮对话完整闭环、runtime 全程存活。上一轮卡死未复现。**
**但请求级真并发、tool_call 回传、token 键隔离三项仍未被日志证明，P0 全量闸口依旧不能关闭。**

---

# 3D. 并发复核——发现串号缺陷（2026-11-21 20:16，AI 侧只读）

> 依据：`logs/agentskills-runtime-20261121-195859.log` 新增段 `:4366-6347`。
> 用户操作：Chrome(test1) 与 Edge(demo) **几乎同时**各发一条消息给 agent。

## 3D.1 实锤证据（跨用户串号）

| # | 事实 | 证据行 |
|---|---|---|
| 1 | demo 于 20:16:32 提问「是不是 edge 浏览器没有通过 webmcp 协议用 agent 操作 web 页面的能力？」——**全日志仅此一处问 Edge**，test1 从未问 | `:5002`（demo token `505cf909`） |
| 2 | test1 于 20:16:35 提问「请介绍一下你自己」+「查询明年春节放假安排」，创建任务 `4a2fe62d` | `:5127`（test1 token `acca5836`）、`:5327` |
| 3 | demo 的任务 `66f8ef01` 于 20:16:33 创建，但**全文再无第二次出现**——永远没有 completed/failed | `:5103`（仅此 1 次） |
| 4 | 20:17:38 产出的 answer「此论未尽然，当分三端审之…Edge 今日未见原生 WebMCP 之正式支持」——内容是回答 **demo 的 Edge 问题** | `:5505-5531` |
| 5 | 但这条 Edge 答案完成时，被记为 **test1 的任务 `4a2fe62d`** status=2 | `:5533` |
| 6 | 更严重：20:19:09 test1 再次发言时，其请求 body 的 system 段里**混入了这条 Edge 答案全文**（拼在 webmcp-sdk-skill 内容之后） | `:6019` 含「此论未尽然 / 分三端审 / Edge 今日未见」 |
| 7 | 两次真流式连接都注册在**同一个** `sessionId=webmcp-default`（20:16:31 与 20:16:34 两条 established） | `:4993`、`:5119` |
| 8 | 并发窗口身份交叉检查为 0（demo 段无 acca、test1 段无 505c）——**菜单/RBAC 层没串，串的是回答与任务归属** | §3C.1 同款检查 |

**结论：菜单权限隔离（人类 userId 维度）仍正确，但并发下"回答内容 + 任务完成事件 + 对话上下文"发生跨用户串号——demo 的答案跑进了 test1 的会话与任务，demo 自己的任务悬空。AC-4 请求级并发判定为失败。**

## 3D.2 根因（源码定位，v1.4 设计残留缺口）

`src/app/controllers/uctoo/webmcp/WebMCPController.cj` 的 `handleStreamableHttpRealStream`：

- `:380` `let sessionId = "webmcp-default"` —— SSE 传输键固定，前端传来的独立 sid 被丢弃。
- `:436` `_sseConnectionManager.resetBuffer(sessionId)` —— **每个请求都 reset 同一块缓冲**。
- `:451` `_sseConnectionManager.registerConnection(sessionId, writer)` —— `SSEConnectionManager` 实为 `sessionId -> {subId -> writer}` 的多订阅者广播；两路并发都注册到同一个 sessionId，A 的事件广播给 B 的连接（不是"单 writer 槽覆盖"，而是共用通道混写）。
- `:484` protocol 按 `protocolKey=u:{userId}` 分实例执行（v1.4 已做），但流式回写仍走固定 sessionId 的共享缓冲/广播。
- `:507` `pushMessage(sessionId, "response.completed", …)` —— 完成事件推给该键上的所有订阅者。

另外两处同层缺口：
- `SSEEventBridge` 全局单例只持一个 `_sessionId`，并发时后到请求覆盖它，reasoning/tool-call 事件被推到错误通道。
- `AgentPersistenceEventHandler.activeTasks` 以 `agentName` 为 key，两个用户的同名 MAIN agent 互相覆盖 taskId，导致 demo 任务悬空、Edge 答案被记到 test1 任务。

**根因一句话**：v1.4 只把 protocol 按用户分了实例，却没把「SSE 回写通道、事件桥状态、任务归属」按请求/会话隔离；三处共用的键在并发下互相覆盖，导致 A 的回答写进 B 的连接与任务。这是 v1.4 设计的真实缺口，不是日志误记。

## 3D.3 当时的待修复方向（已在 v1.5 落盘，见 §3E）

1. ~~SSE 回写按请求隔离~~ → v1.5 改用前端 POST body 的独立 `sessionId`，不再固定 `webmcp-default`。
2. ~~resetBuffer/registerConnection 去重~~ → 同上，各会话各有自己的缓冲与订阅集合。
3. ~~任务归属绑定用户~~ → `activeTasks` 改以 `s:{sid}|{agentName}` 为键。
4. **回归仍未执行**：修复后需重跑本场景，断言 A 只收到 A 的答案、B 只收到 B 的答案、两个 task 各自闭环、上下文不交叉。

> 注意：此缺陷是 P0 会话隔离的核心失败。v1.5 代码已落盘但**未编译、未实测**，在人工编译 + 真并发回归通过前 P0 不得关闸口、不得进入 P1。

---

# 3E. v1.5 并发串号修复（2026-11-21，AI 侧静态落盘）

> 按 `cangjie-coder` 技能「查阅文档 → 检索代码 → 编辑适配 → 写入文件」完成。
> AI 未运行 `cjpm build`；以下全部是静态改动记录，等待人工独立 cmd 编译与真并发回归。

## 3E.1 改动清单

| # | 文件 | 改动 | 为什么 |
|---|---|---|---|
| 1 | `src/app/controllers/uctoo/webmcp/WebMCPController.cj` | 新增 `deriveSessionKey(body, req)`：优先读 body 顶层 `sessionId`，其次 `params.sessionId`，再兼容 array 包装与 query，最后才回退 `webmcp-default`。`handleStreamableHttp` / `handleStreamableHttpRealStream` / `dispatchNotificationToSession` 全部改用它 | 前端 `useWebmcpChatRuntime` 每浏览器实例生成独立 UUID 并随 POST 一起发来；原实现把它丢了，才导致并发共用一条通道 |
| 2 | 同上 | `resetBuffer` / `registerConnection` / `pushMessage` / `unregister` / `protocol.setSessionInfo` / 取消通知全部使用派生出的 sid | 让流式回写、回放缓冲、取消标志都落在本会话通道 |
| 3 | `src/app/services/bridge/sse_event_bridge.cj` | 单例内部状态改为按 sessionId 分槽：`_sseManagers` / `_reasoningStepCounts` / `_toolCallSeqs` / 带 sid 前缀的 `_openToolCalls`；事件处理器从 `evt.agent` 反查 sid；`clear(sessionId)` 只清本槽 | 原全局单 `_sessionId` 会被后到请求覆盖，reasoning/tool-call 事件串到对方通道 |
| 4 | `src/skill/skill_aware_agent.cj` | 新增只读 `sessionId`，来源于共享 `AgentSessionContext` | 给事件桥 / 任务归属一个按 agent 实例区分的稳定键 |
| 5 | `src/app/services/bridge/agent_persistence_event_handler.cj` | `activeTasks` 键由 `agentName` 改为 `s:{sid}|{agentName}`（非 SkillAwareAgent 回退 `a:{agentName}`） | 同名 MAIN agent 并发时 taskId 不再互相覆盖 |
| 6 | `src/app/services/webmcp/WebMCPProtocol.cj` | 3 处 `SSEEventBridge.instance.clear()` 改为 `clear(_sessionId)` | 防止先结束的一路把另一路仍在用的事件桥状态清掉 |

## 3E.2 静态自查

- `HashMap.get(key).getOrDefault({ => 0 })`、`HashMap.add/remove`、`JsonObject.get(key): Option<JsonValue>`、`value.asString().getValue()` 均有工程/知识库先例。
- `synchronized` 块内 `return` 值写法沿用同文件原 `currentBinding()`；`evt.agent` 与 `AgentOp.chatLLM` 使用的是同一个 agent 实例（`agent_op.cj:65-81`）。
- `magic.app.services.bridge` 同包已有 `import magic.skill.SkillAwareAgent`（`agent_runtime_bridge.cj:7`），新增 import 不成环。
- 命名/位置参数、闭包捕获可变变量、字符串内反斜杠等高频坑已按 cangjie-coder 清单复查；未发现新增违规。

## 3E.3 待人工回归（P0 闸口）

1. 独立 cmd `cjpm build`，回传日志；若报错按 cangjie-coder 同族 grep 规则修完再编。
2. Chrome 用 test1、Edge 用 demo，几乎同时各发一条**完全不同**的问题（例如一个问 Edge，一个问春节放假）。
3. 断言：A 只收到 A 的答案；B 只收到 B 的答案；两个 task 各自 created→completed；上一轮上下文不交叉。
4. 追加断言：`/events?sessionId=<前端UUID>` 能收到本会话 LRT / reasoning 事件；「停止」只取消本会话。
5. 遗留风险（本轮**未改**）：`WebMCPToolContext.registerDefaultContext` 仍是全局单默认绑定，`WebMCPToolHelper.executeToolCall` 的 `tool_call` 指令仍可能跨会话；真并发下需专门用两个前端工具调用验证。若复现串号，另起任务把 sid 透传到工具实例。

---

# 4. P1 验证用例（待人工）

- A/B 登录得不同且稳定的 instance_id；只聊天用户库中无 agent_instance 行。
- 登出撤销：A 登出立即 401、B 不受影响；`valid=false` 与缓存清除一致。
- 三段式能力解析 + 通配符规范化（`*`/`/*`/`tool:*`/三段式各一例，T-09）。
- AIP / cron / shared 策略回归无 403/401；前端无委托 token 字段。

# 5. P2 验证用例（待人工）

- 物化行数：干活用户恰好 1 行；重复触发幂等。
- 审计：按 delegation_id 可圈选完整动作链；creator 仍为人类。
- 历史数据可被原列表页查询（无需回填）。

# 6. P3 验证用例（待人工）

> **详细可执行判据见 §39.5（T-30 验证清单，2026-12-03 落盘）**，本节为摘要。

- T-31 存量能力迁移：全部存量声明有映射或列入待确认；迁移脚本幂等。
  → ✅ 已执行，13/13 映射、非法形态 0、未映射 0（§39.3）。
- shadow 期：日志 `denied_by=intersection(shadow)` / `deny_list(shadow)` 完整。
- enforce 后：三类越权 403；DENY_LIST 硬拒绝；角色/能力变更后缓存失效；存量 agent 不被全量拒绝。

---

# 7. 安全与回归核对

- 401（未登录/委托失效）与 403（交集/deny 拒绝）区分正确。
- `denied_by` 仅入日志、不返回前端。
- prompt injection 诱导越权：命中交集封顶与 DENY_LIST。
- 委托 token 重放 / delegation_id 遍历：短生命 + 可撤销 + owner 作用域。

---

# 8. v1.6 真并发证据继承（2026-11-22，来自 chat 工程）

> 来源：`chat-transport-unified-v1/review.md §10`（第三方评审复核）+ `test-report.md §11`。
> 复核日志：`agentskills-runtime-20261122-195533.log`。**本工程未改代码、未执行编译**。

## 8.1 可继承（已通过）

| 本工程验收项 | 继承证据 | 判定 |
|---|---|---|
| AC-4 请求级真并发 | 两请求相隔 ~44ms 进入、两个 `MainAgent runs` 交错；身份 / 答案 / task 各自闭环；两 task 分别 status=2 | ✅ **普通聊天场景通过** |
| AC-9 双键 - 普通聊天 SSE | 真实 sid 贯穿 POST body（L7595/7607）、hijack（L7724/7824）、`/events`、事件桥初始化与清理；无 `webmcp-default` 塌缩 | ✅ **本轮覆盖部分通过** |

**订正**：旧 §0 状态表"请求级真并发仍完全未验证"已过期，以 v1.6 为准。

## 8.2 未覆盖（阻塞 P1）

| 本工程验收项 | 缺口 | 补测口径 |
|---|---|---|
| AC-9 双键 - tool_call | 无 WebMCP `tools/call` / `WebMCPToolHelper` 回传日志；runtime 内部工具 ≠ 前端回传 | A/B 同时触发各自前端 WebMCP 工具 → 结果只回传本 sid，另一方无卡片（详见 chat §11.4） |
| AC-9 键源 - token | 无 `[HttpTool] Auto-injected` / tokenKey 运行日志；代码 `http_tool.cj:19-36/163-179` 存在但仅静态证明 | A/B 各触发需登录态的出站 HttpTool → 日志分别 `u:{A}` / `u:{B}`，无覆盖、无全局回退（详见 chat §11.5） |
| T-07/T-32 冒烟用例 | 未写入 test-report | 随上述补测一并登记 |

## 8.3 P1 闸口状态

**保持阻塞**。评审拍板（chat `review.md §10.6`）：先补最小验收集（C6 正向续史、C7 双入口、本工程 tool_call/token 两项）再进 P1 / T-08。
本工程 T-08~T-17 涉及增量 DDL + 委托 token，不得在 P0 全量通过前启动。

## 8.4 独立安全项（非本轮返工理由）

复核发现运行时日志仍有完整 accessToken 输出（L7589/7601 等）。**本工程文档不复制其值**；
建议在 P1 委托凭据阶段同步加入日志脱敏验收，避免委托 token 出现同类泄漏。与串号根因无关。

---

# 9. P0 全量闸口证据（2026-11-24，v1.7）

> 来源：`webmcp-agent-web-operation` 全量实测 + `logs/agentskills-runtime-20261123-214125.log`（33846 行，含 02:33~02:44 最后一轮）。
> 用户实测结论：Chrome 与 Edge、管理员与 test1 普通用户，**均可正确通过 WebMCP 操作 web 应用**。
> 本工程未改代码；仅继承证据、判定闸口。

## 9.1 AC-9 tool_call 回传不串 —— ✅ 通过

| 证据 | 数值 | 判据 |
|---|---|---|
| `Frontend tool invoked` | 61 次 | agent 确实在调前端工具（非内部搜索/HTTP 工具冒充） |
| `[WebMCPToolHelper] tool_call pushed` | 61 次 | 指令按下行桥推到 `/events` |
| `WebMCP tool-result request received` + `Tool result handled` | 54 次 | 结果回传闭环 |
| 新增 `tool_call timed out`（23:50 之后） | 0 次 | 22:39 前 7 次超时均为 T-017 修复前历史，修复后无新增 |
| 不同 `sessionId` | 11 个（`144e202f…` / `e98e2a08…` / `4598de15…` / `3f9711c0…` 等） | 多会话并存，未塌缩到单一 key |
| `MISSING_SESSION_ID` | 0 次 | sid 全程非空 |

**判定**：tool_call 指令下行 → 前端执行 → `/tool-result` 回传全链路闭环，多会话并存无串号。chat §11.4 缺口关闭。

## 9.2 AC-9 token 键派生 —— ✅ 通过

| 证据 | 原文 | 判据 |
|---|---|---|
| `http_tool.cj` tokenKey（用户 A） | `:3792` / `:3832` `No delegated token for tokenKey=u:acca5836-eba4-454b-9a95-a772758271f3, skip Authorization auto-inject` | 由 per-agent `AgentSessionContext` 派生出 `u:{人类id}` |
| tokenKey（用户 B） | `:17124` `...tokenKey=u:505cf909-5e0e-4dde-b215-74274d2cc548...` | 不同用户 → 不同键，无互相覆盖 |
| 全局回退 | 无 `webmcp-default` tokenKey、无 `[HttpTool] Auto-injected` 到错误用户 | 无全局默认 token 回退 |

**说明**：P0 阶段尚未实现委托 token（属 P1/T-13），日志均为"No delegated token"符合预期；
本项验证的是**键源隔离**（不同用户派生不同 `u:` 键、失败有明确日志、不静默），不是委托 token 已签发。
chat §11.5 缺口关闭。

## 9.3 闸口结论

AC-4（chat §11 真并发）+ AC-9 普通聊天 SSE（chat §11.1）+ AC-9 tool_call（§9.1）+ AC-9 token 键（§9.2）
四项均有人工实测证据，**P0 全量闸口打开，P1 / T-08 解锁**。

**仍未关闭（不阻塞 P1）**：chat 工程的断线续传、旧 checkpoint 定向验证、requestId 精确取消、
登录态 sid 快照（backlog）；本工程的日志 accessToken 明文（§8.4，纳入 P1 脱敏验收）。

---

# 10. P1 委托凭据编码落盘（2026-11-24，v1.8）

> 口径同前：**只记录静态检查 + 人工验证口径，不冒充构建/实测通过**。
> DDL 由人工执行并 `loaddbinfo`；runtime 由人工独立 cmd 编译并回传日志。

## 10.1 本轮改动清单（AI 侧已落盘）

| T | 文件 | 改动 |
|---|---|---|
| T-08 | `sql/incremental/20261121_agent_delegation_rbac.sql`（新增） | agents 策略列、agent_instance 表、uctoo_session 两列 + 两个索引、operate_log 三列；幂等禁 DROP |
| T-09 | `src/core/agent/agent_definition.cj` | `AgentPermission.parse` 支持三段式；新增 `normalizeCapability`（全通/旧通配/`tool:*`/`menu:*`/三段式，非法串默认拒绝） |
| T-10 | `src/app/utils/auth/JWTUtil.cj` | 新增 `generateDelegationToken`；`verifyToken` 读 5 个可选 claim，缺则返回空串；`JWTPayload` 加 5 字段且全为带默认值命名参数（老 4 参构造零改动） |
| T-12 | `src/app/utils/auth/DelegationIdUtil.cj`（新增） | `deriveInstanceId(defId, userId)` 复用 `f_util.UUID.sha1`；`newDelegationId()` 用 `UUID.random()` |
| T-13 | `src/app/utils/auth/DelegationService.cj`（新增，编译修复后由 services/uctoo 迁入） | `issue` / `isValid`（30s 缓存）/ `revoke` / `invalidateForUser`；token 写 `u:{userId}` 槽，不进响应 |
| T-14 | `src/app/dao/uctoo/UctooSessionDAO.cj`（定制区） | 5 个委托行原生 SQL 方法；未碰 `AutoCreateCode` 区，零 crudgen 覆盖风险 |
| — | `src/app/models/uctoo/AgentsPO.cj` | 补 `instantiationPolicy` 字段映射（跟随 T-08 新列） |
| T-11 | `src/app/middlewares/auth/DeserializeUserMiddleware.cj` | `setUserToLocals(req, payload)`；userId 仍人类，另写 instanceId/defId/actorType/delegationId |
| T-15 | `UctooUserAuthController.cj` + `AuthorizeUtil.cj` | 策略分流在 Controller；实际签发移到建会话后；per_user 委托 token 不进登录响应 |
| T-16 | `src/app/utils/auth/AuthorizeUtil.cj` | `logout` 连带 `invalidateForUser`：库行 valid=false + 清缓存 + 清 token 槽，失败不阻断登出 |
| T-17 | 只读核对，无代码改动 | 两处 refresh 均为 `generateAccessToken(p.userId, p.sessionId)`，不触及委托 token |

## 10.2 静态自查（AI 侧，已做）

- 全仓调用点：`setUserToLocals` 2 处、`authorizeAndEnd` 2 处、`autoLoginMainAgent` 1 处，签名与 arity 全部对齐。
- 命名参数核对：`generateDelegationToken` 后 5 参声明带 `!`、调用带名；`TokenInfo` / `DelegationResult` /
  `DelegationCacheEntry` / `insertDelegationSession` 均为位置参数、调用按位置；逐点核对无「位置参数带名调用」。
- 块注释平衡：本轮 9 个改动文件全部 depth=0（`agent_definition.cj` 纯文本扫描报 1 系代码内字符串字面量的假阳性，已开文件确认）。
- 编译错族预防：未用三元运算符（仓颉不支持）；catch 内无无条件 unlock；无 `/*` 写进块注释。

## 10.3 待人工验证（P1 闸口，未开）

1. **前置**：执行 `20261121_agent_delegation_rbac.sql` → `loaddbinfo`；再独立 cmd `cjpm build` 回传日志。
2. **AC-P1-1 签发**：A、B 两个人类登录，日志出现 `issued delegation=...`；两库行 `delegation_id`/`instance_id` 非空，
   `instance_id` 每人稳定且互不相同；登录响应**无** `agent_access_token` 字段；库 `agent_instance` 仍 0 行。
3. **AC-P1-2 兼容性**：老 token（缺 dlg/ins/aty）验签通过，`actorType` 为空串走原 RBAC；`shared` 策略主 agent
   仍走旧 `agentAutoLogin`，响应仍含 agent 三元组；AIP 互联与 cron 链路无 401/403。
4. **AC-P1-3 撤销隔离**：A 登出后其委托 `valid=false` 且 `u:{A}` token 槽清除，B 的委托仍有效、请求不受影响。
5. **AC-P1-4 能力解析**：`*` / 旧通配 / `tool:*` / 三段式各一用例规范化正确；非法串（如四段、空段）返回 None。
6. **AC-P1-5 日志脱敏**：核对 §8.4 的 accessToken 明文问题在委托链路不复发（日志只记 delegation id 与 instance id）。

## 10.4 闸口结论

**P1 闸口未开**。10.3 六项全部人工通过并回传日志后才可标记完成；本文件 10.1/10.2 不代表编译或实测通过。

---

## 11. 代码生成器重生成安全性复核（2026-11-24，基于 DDL 已执行 + loaddbinfo 已刷新）

依据 `skills/uctoo-dev-manual` 的 crudgen/crudweb 手册，并逐行核对生成器实现：

- **crudgen**：`TemplateEngine.cj:50-130` 的 `updateFile` 只替换 `//#region AutoCreateCode` ~ `//#endregion AutoCreateCode` 之间内容，标记外头部/尾部原样保留；**目标文件没有标记对时整文件覆盖**。
- **crudweb**：`WebCrudGenerator.cj:1175-1190` 的 `writeFile` 是裸 `File.writeTo`，**所有前端产物（含 store model）整文件覆盖，没有任何回填逻辑**。模板 `{{table_name}}.ts.tpl` 中的 `Human-Code Preservation` 只是空占位标记，不构成真正的保护——手册"store model 带保护区"的表述应理解为"标记存在"，不能依赖它承载二开。
- **路由注册**：`CrudGenerator.cj:1752-1948` 的 `updateAutoRouteConfig` 按表名 `contains` 判断幂等追加；当前 `AutoRouteConfig.cj` 已含 agents/uctoo_session/operate_log，未含 agent_instance。

### 11.1 后端 crudgen 逐层结论（15 个存量文件全部有标记对）

| 表 | 标记外二开落点 | 重生成影响 |
|---|---|---|
| agents | `AgentsDAO.cj` 33 行定制查询、`AgentsRoute.cj` 2 条自定义路由 | 安全 |
| uctoo_session | `UctooSessionDAO.cj` 69 行委托原生 SQL、`UctooSessionService.cj` 75 行定制方法 | 安全（本轮 P1 二开全部在保护区外） |
| operate_log | `OperateLogService.cj` 264 行定制方法 | 安全 |
| agent_instance | 无存量文件 | 首次生成，无覆盖风险；`AutoRouteConfig.cj` 会追加新条目 |

其他层标记外仅版权头与类结束括号。PO 全参构造在仓内**无调用点**（全部 `XxxPO()` 无参），加列后不会破坏调用点。

**唯一语义漂移**：`AgentsPO.cj:103-104` 的 `instantiationPolicy` 字段是区内手写（`String = "per_user"`）。按 DDL 的 `varchar(20) NOT NULL` 重生成时，`CrudGenerator.cj:1609-1655` 会产出 `String = ""`。DB 列有 `DEFAULT 'per_user'`，从库读出的行不受影响；但无参 `AgentsPO()` 新建对象的内存默认值会变空串。若分流代码依赖内存默认值，需改为 `getOrDefault` 语义或保留 DB 默认兜底。

### 11.2 前端 crudweb 逐层结论（覆盖风险集中在 agents 页面）

| 表 | 前端现状 | 重生成影响 |
|---|---|---|
| agents | 四件套存在；`agents-table.vue` 有手工二开（`profile_skills(JSON数组)` 标签、筛选取值、`searchParams`、字段映射、page-tool handler 参数，见 commit `9ee9b5f`） | **会被整文件覆盖**，定制文案/筛选逻辑丢失 |
| operate_log | 四件套为纯生成产物，无二开 | 安全 |
| uctoo_session | 无前端目录 | 首次生成，无覆盖风险 |
| agent_instance | 无前端目录 | 首次生成，无覆盖风险 |
| store model | agents/operate_log 的保护区当前为空 | 现状无损，但不可作为二开承载区 |

`store/models/uctoo/index.ts` 的 export 追加是幂等的（已存在跳过）。

### 11.3 勘误与实测执行记录（2026-11-24 下午）

**勘误**：上一版 §11.3 第 4 条"新表须手工补 permissions + i18"是错的。`crudgen.cj:147/158` 每张表生成后都调用 `generatePermissionNodes`，实测 `agent_instance` 单表生成日志明确打出
`已生成表权限节点: database.uctoo.agent_instance` + `已生成 i18 数据: menu.database.uctoo.agent_instance`，
并执行了 `INSERT INTO permissions` + i18 两语言插入（`CrudGenerator.cj:650/686`）；节点存在时更新、软删时恢复，均幂等。
生成器**不写 `role_has_permission`**，但超管持 `*` 走全量分支，菜单可见性按 `type=1 AND menu_type IS NOT NULL AND deleted_at IS NULL` 判定（`hidden` 不参与），普通用户需另行授权属业务动作、非生成必做项。

**实际执行**（用户授权 AI 代为运行生成器；编译仍由用户人工完成）：

| 步骤 | 命令 | 结果 |
|---|---|---|
| 前置 | 按 SOP 校准 cwd=RUNTIME_HOME、`.env` 的 `WEB_CRUD_OUTPUT_DIR`/`SKILL_INSTALL_PATH` 已指向本仓 | 通过；生成器 exe 已存在，未改 `.env` |
| 备份 | `agents`/`operate_log` 四件套 + 3 个 store 文件 → `.workbuddy/backup/20261124-crudweb/` | 11 个文件 |
| crudgen 单表 | `--table agent_instance` | 五层新建 + `AutoRouteConfig` 追加 + 权限/i18 入库 |
| crudgen 批量 | `--table agents` / `uctoo_session` / `operate_log` | 15 文件均走「增量更新」，区外二开行数前后完全一致 |
| crudweb 单表 | `--table agent_instance` | 打印 `Using output directory: D:\UCT\projects\uctoo\apps\web-admin`，落点正确 |
| crudweb 批量 | 其余三表 | 12 Vue + 3 store model 生成，`index.ts` 追加/跳过均幂等 |

**二开合并结论**：`agents` 页面旧的 `profile_skills(JSON数组)` 手工改动无需回填——新版生成器从 db_info 读到了该列（含完整 comment），
textarea 输入、字段映射、表单、page-tool handler、高级筛选条件（`if (profile_skills)`）全部自动产出，能力是旧版的超集。
唯一形态差异是旧版 `getData` 里的 `const profile_skills = filters.profile_skills` 简单筛选变量在新版没有；但筛选区条件统一经
`buildFilterQuery()` → `searchParams.filter` 下发，且 page-tool handler 走 `filterConditions`，两条链路都不依赖该局部变量，功能无缺失。
`operate_log` 页面为纯生成产物，差异只来自新增三列与模板升级。

**不补回 `instantiationPolicy` 默认值**：实测确认重生成后变为 `String = ""`。签发链路只用 `delegateOnLogin && delegateDefId`
（Controller 策略分流结果），`mainAgent` 来自数据库查询、列有 `DEFAULT 'per_user'`；空串只出现在无参 `new AgentsPO()` 内存态，
不进入任何决策。该字段在 `AutoCreateCode` 区内，补回也会被下次 crudgen 覆盖，故不做无效补丁。

**闸口**：AI 未跑编译，P1 闸口仍未开；待用户人工 `cjpm build` 与 A/B 实测后按 10.3 判定。

## 12. 编译修复：包级循环依赖（2026-11-24，用户人工 `cjpm build` 报 error）

**报错**：
```
cyclic dependency:
magic.app.services.uctoo -> magic.app.utils.auth
magic.app.utils.auth -> magic.app.services.uctoo
```

**根因**：P1 新增的 `DelegationService`（原放 `services.uctoo`）import `magic.app.utils.auth.{JWTUtil, DelegationIdUtil}`
形成反向边；而 `AuthorizeUtil`（utils.auth）本来就 import 6 个 services.uctoo Service，双向成环。
`services.uctoo → utils.auth` 中新边的唯一来源就是 DelegationService 那一行 import。

**修法（依用户提示：仓颉同目录代码自动可见，无需显式 import）**：
- `DelegationService.cj` 从 `src/app/services/uctoo/` 迁到 `src/app/utils/auth/`，package 改 `magic.app.utils.auth`；
  与 JWTUtil / DelegationIdUtil / AuthorizeUtil 同包，删掉对 utils.auth 的 import，
  AuthorizeUtil 同步删掉 import 中的 DelegationService。边 A 消失，边 B（原有单向）保留，环解除。
- 顺带补 `import magic.app.dao.uctoo.UctooSessionDAO`：5 个委托落库方法是 `@DAO` 宏生成的
  `extend SqlExecutor <: UctooSessionDAO`（`DAO.cj:106`），调用方须 import 该接口才能看到扩展方法。
  原文件缺此 import，被循环依赖掩盖，一并修复。

**自查（全仓 361 包 Tarjan SCC）**：修复前 CYCLES=1（即本环），修复后 **CYCLES=0**；
dao/magic.tool 均不反向依赖 utils.auth，新 import 不成新环。跨包 API 签名复核：
`generateDelegationToken` 4 命名参数 + esc 默认值、`TokenInfo` 5 位置参数、`setToken/removeToken`、
`UctooSessionPO.valid/userId` 字段全部对齐。所有 DelegationService 调用点（AuthorizeUtil:102/186）
同包可见，无需 import。

**未编译**：AI 未跑 `cjpm build`，请用户重新人工编译验证；本节仅静态取证。

## 13. 循环依赖二次修复：AuthorizeUtil 迁移（2026-11-24，v1.9）

§12 移 DelegationService 后用户重编**仍报同一环**。重新逐边核查发现上一轮判断有误：

**真实边结构**（全仓 839 包含 import 变体的 Tarjan 扫描 + 全目录类名 grep）：
- `utils.auth → services.uctoo`：**只有 `AuthorizeUtil.cj:8` 一条**——该文件（package utils.auth）显式 import 6 个 services.uctoo Service。
- `services.uctoo → utils.auth`：源码层**零条**（全目录 grep `JWTUtil|CookieUtil|AuthProvider|DelegationService|utils.auth` = NONE）。
- 上一轮移走的 DelegationService 只 import `magic.app.dao.uctoo.UctooSessionDAO`，从不 import services.uctoo，所以那次移动**没有消除任何环边**。

**真正断环的修法**（仍是用户提示的同目录规则，但改对对象）：
- `AuthorizeUtil.cj` 从 `src/app/utils/auth/` 迁到 `src/app/services/uctoo/`，package 改 `magic.app.services.uctoo`；
  它依赖的 6 个 Service 与它同包 → 删掉那条 `import magic.app.services.uctoo.{...}`（同包自动可见）。
- 它用到的 `JWTUtil/CookieUtil/DelegationService` 仍留在 utils.auth → 改为 `import magic.app.utils.auth.{JWTUtil, CookieUtil, DelegationService}`。
- AuthProvider 类同文件定义，随之迁入 services.uctoo。
- 调用方 import 同步：`UctooUserAuthController`（AuthorizeUtil/AuthProvider 改从 services.uctoo 导入，BcryptUtil/JWTUtil 留 utils.auth）、
  `AutoRouteRegistry`（AuthorizeUtil 并入其已有的 services.uctoo import 行）。

**为何必然断环**：环需两条边同时在。改动后 `utils.auth → services.uctoo` 归零（utils.auth 余 5 文件均不 import services.uctoo）；
`services.uctoo → utils.auth` 只剩 AuthorizeUtil 那条单向边，无回指，不构成 SCC。

**自查**：全仓 839 包 Tarjan SCC = **0**；`utils.auth` 出边无 services.uctoo；块注释 4 文件 depth 全 0；
AuthorizeUtil 构造 8 参调用点 arity 一致；所有 AuthorizeUtil/AuthProvider 引用点无残留旧包路径。

**未编译**：AI 未跑 `cjpm build`，待用户重编。若仍报错请回传完整日志（本轮已按源码逐边取证，静态层面应无环）。

## 14. 编译修复：`self` → `this`（2026-11-24，用户人工 build 回传日志）

**背景**：§13 迁移后重编，循环依赖已消失（编译进入语义阶段），报 4 errors，全部集中在
`src/app/utils/auth/DelegationService.cj:38-41` 的 `DelegationCacheEntry.init`：

```
error: undeclared identifier 'self'  (lines 39/40/41)
error: the uninitialized member variable 'valid' is not initialized in the constructor  (line 38)
```

**根因**：P1 手写该类 init 时沿用了 Swift/其他语言的 `self`，仓颉实例引用关键字是 `this`。
同文件 `DelegationResult.init`（24-29 行）本就写的 `this.xxx`，是同文件既有正确先例。
第 4 条「valid 未初始化」是 `self.valid = valid` 解析失败的连带，修掉 self 即自愈。

**修复**：三处 `self.xxx = xxx` → `this.xxx = xxx`（仅此一个 init，无其它改动）。

**同族自查（技能铁律）**：
- 全 `src` grep `\bself\b`：本文件归零；剩余命中为合法项——prompt 文本的 `self-contained`、
  `SchedulerEngine.cj:140/186` 的 `let self = this`（局部变量别名，非关键字用法），均不动。
- 同包本轮新写文件 `JWTUtil` / `DelegationIdUtil` 跨包 API 复核：
  `UUID.sha1(String)` / `UUID.random()` 存在（`f_util/src/uuid.cj:329/352`）；
  `generateDelegationToken` 2 位置 + 4 命名参数（delegationId!/instanceId!/defId!/actorType!）
  与调用点逐字一致；`DateTime.UnixEpoch.toMilliseconds()` 有 8+ 处工程先例。

## 15. 第四轮编译修复：同名 JWTPayload 遮蔽 + crudgen 冲掉 Controller 定制方法（2026-11-24）

用户人工 `cjpm build` 回传 `logs/build_log.txt`，两个包各报一组错，均与循环依赖/`self` 无关。

### 15.1 `magic.app.middlewares.auth` 包（7 errors）——两个同名 JWTPayload 类

报错：`setUserToLocals(req, p)` expected `JWTPayload` in `magic.app.middlewares.auth`,
found `JWTPayload` in `magic.app.utils.auth`；`payload.sessionId/instanceId/defId/actorType/delegationId`
均报「is not a member」。

**根因**：`JWTAuthMiddleware.cj:53` 有个脚手架残留的同名类 `magic.app.middlewares.auth.JWTPayload`
（只有 userId/username/roles/permissions/exp 五字段），**同包符号优先于 import**——
`DeserializeUserMiddleware` 虽 `import ...utils.auth.JWTPayload`，形参写裸 `JWTPayload` 时仍解析到
同包残留类；而 `jwtUtil.verifyToken()` 返回的是 utils.auth 的带 8 字段 payload，类型对不上。

**修法**（`DeserializeUserMiddleware.cj`）：
- import 改别名：`import magic.app.utils.auth.{JWTUtil, CookieUtil, JWTPayload as AuthPayload}`
  （仓颉 `language.package.4-5-import-as-重命名导入` 明确别名用于解决命名冲突）
- `setUserToLocals` 形参类型 `JWTPayload` → `AuthPayload`
- 调用点 `setUserToLocals(req, p)` 无需改（p 来自 `jwtUtil.verifyToken()` 返回类型推断）

**验证**：`JWTUtil.cj:135 verifyToken(): Option<JWTPayload>` 返回 utils.auth 类，含 delegationId/
instanceId/defId/actorType/esc 全部字段；`sessionService.findById(String)`、
`generateAccessToken(String, String)` 签名对齐。

### 15.2 `magic.app.routes.uctoo.agents` 包（2 errors）——crudgen 冲掉 Controller 定制方法

报错：`getMainAgent` / `getAgentSkills` is not a member of class `AgentsController`
（`AgentsRoute.cj:54/57` 两条自定义路由引用）。

**根因**：这两个方法在 git HEAD 里写在 `AgentsController.cj` 的 `AutoCreateCode` 区**内部**
（旧文件 region 9 / endregion 983，方法在 830/908 行）。上一轮 crudgen 重生成按标记对整体替换
该区，方法随之丢失；我上一轮复核只核了 DAO/Service/Route 层，漏了 Controller 层。

**修法**：从 git HEAD 提取两方法全文，恢复到 `AgentsController.cj` 的
`//#endregion AutoCreateCode` 之后、类右括号之前的**定制区**（footer 保护模式，与
`UctooSessionDAO` 委托 SQL 同一机制）——crudgen 重生成只替换标记对之间，区外保留。

### 15.3 同族全域自查

- **对比 git HEAD 全部 15 个被 crudgen 重生成文件的方法集合**：只有 `AgentsController` 丢过方法，
  补回后函数集合与 HEAD 逐字一致，其余 14 文件零丢失。
- 本轮 2 个改动文件块注释深度 0（平衡）。
- `JWTPayload` 全包使用点核查：别名只影响 `DeserializeUserMiddleware` 一文件，
  `JWTAuthMiddleware` 自身残留类仍在原处、未动（非本工程范围）。

**未编译**：AI 遵守约定未跑 `cjpm build`，待用户重编；P1 闸口仍以人工编译 + A/B 实测为准。

## 16. AC-P1-5 日志脱敏落盘（2026-11-24，P1 编码 100% 收口）

> 依据 §8.4：运行时日志出现完整 accessToken 明文（`logs/agentskills-runtime-20261122-195533.log` L7589/7601 等）。
> 委托链路本身已合规（§16.2），本节收掉存量的人类凭据明文点。AI 侧静态落盘，未编译、未实测。

### 16.1 改动清单（2 处，均单行、零新增依赖）

| 文件:line | 改前 | 改后 | 依据 |
|---|---|---|---|
| `src/app/middlewares/auth/DeserializeUserMiddleware.cj:38→40` | `=== accessToken: ${accessToken} ===`（INFO 级、每请求必打完整 JWT） | `=== accessToken received, len=${accessToken.size}, fingerprint=${accessToken.hashCode().toString()} ===` | `maskIdentifier` 先例（`WebMCPController.cj:1223-1228` 只输出 hashCode）；`${xxx.size}` 插值 Int64 先例（`JWTUtil.cj:182`） |
| `src/app/controllers/uctoo/webmcp/WebMCPController.cj:824→826` | `LogUtils.debug("WebMCP remote response: ${responseJson}")`（整段回显含 remoteUrl 里的连接 token） | 改记 `sessionId / tokenLen / tokenFingerprint / expiresAt`，**业务响应体 `res.json(responseJson)` 不变** | 同上指纹口径；仅动日志行，不下发字段 |

指纹只用于「同一次请求在日志里对上号」，不泄露原文；`hashCode()` 非密码学哈希，但 §8.4 目标是消除明文而非抗碰撞，符合既定范式。

### 16.2 委托链路复核（AC-P1-5「不复发」判据）——干净，无需改

- `DelegationService.cj` 全部日志：`issued delegation={id} instance={id}`（:147）、`revoked delegation={id}, rows={n}`（:213）、`invalidated delegations for human user, rows={n}`（:241）、失败仅记 message（:106/122/132/151）——**只记 delegation id / instance id / rows，不记 userId、不记 token**。
- `http_tool.cj:179/184/249` 只记 `tokenKey=u:{人类id}`，不记 token 值（P0 §9.2 已验收口径）。
- `JWTUtil.cj:187` 验签失败只记前 20 字符截断预览（v5 既有脱敏），不动。
- `WebMCPToolContext.cj:151/177/179` 的 `token=${token.toString()}` 是 **Int64 栈令牌 ID**（`endSessionContext(token: Int64)`），非凭据，误报不动。
- `WebMCPController.cj:817/819` 的 token 是响应体字段（扫码连接用），业务下发给前端是设计预期；仅 :824 的日志回显按 §16.1 收掉。

### 16.3 同族全域自查

- 全 `src/**/*.cj` grep `accessToken: ${` / `${accessToken}` / `${token}` / `responseJson}` / `token.toString()`：改后仅剩上表误报项与业务请求头（`http_tool.cj:178`、`McpOpenService.cj:145/216` 的 `Authorization: Bearer`、 `AuthorizeUtil.cj:244` 的响应体拼接），**无一为凭据明文进日志**。
- 两个改动文件块注释配平（DeserializeUserMiddleware 6/6、WebMCPController 32/32）；改动行无单行字符串反斜杠、无内联引号插值。

### 16.4 P1 闸口状态（未开）

P1 编码任务（T-08~T-17 + T-18 清单 + AC-P1-5 脱敏）**AI 侧已 100% 落盘**。闸口仍卡在 10.3 的人工 A/B 签发撤销实测（编译用户已回传通过，DDL 已执行 + loaddbinfo）。AC-P1-5 的实测判据：登录/委托链路日志不再出现完整 JWT，只记 fingerprint。待用户实测回传后按 §10.3 判定；P2/P3 不越闸口启动。

---

## 17. 2026-11-25 实测复核：AC-P1-1 获得真实日志证据（AI 侧只读）

> 依据：`logs/agentskills-runtime-20261124-171656.log`（21122 行，04:00–04:28 为本次窗口，复核时仍写入）。
> 用户本次操作：Chrome demo 超管 + Edge test1 登录，与智能体对话导航到后台页面操作数据；确认"自动导航 + 操作"功能通过。
> **注意**：本次是 WebMCP 导航工程（`webmcp-agent-web-operation`）的回归场景，用户未执行登出/撤销动作。

### 17.1 AC-P1-1 签发 —— 从"待实测"升级为"有实证"（✅）

| 验收点 | 证据（行号 / 原文） | 判据 |
|---|---|---|
| per_user 策略分流 | `:17101` `[AgentAutoLogin] 主 agent 4dfc6252… policy=per_user，委托将在会话创建后签发（不下发前端）` | ✅ Controller 策略分流生效 |
| 委托 token 写人类 u: 槽 | `:17102` `[TokenManager] Token set for session: u:505cf909…, user: agent_instance:01012391…` | ✅ 键为 `u:{人类id}`，值为 agent_instance，不下发 |
| 本次签发 | `:17103` `issued delegation=cc4618ba… instance=01012391-160d-5ffc-8b0a-18d337a0d19b` | ✅ 委托行落库 |
| **instance_id 跨会话稳定**（同一用户） | demo：`:2755`(11-24 17:20) 与 `:17103`(11-25 04:03) 均为 `instance=01012391-160d-5ffc-8b0a-18d337a0d19b` | ✅ 同一 (def,user) 两次登录派生同一实例 |
| **instance_id 跨用户互异** | test1：`:5125` `instance=259cc38b-8466-546f-a770-b50e5c94bfeb` ≠ demo 的 `01012391…` | ✅ 不同人类派生不同实例 |
| delegation_id 每次登录更新 | 三次登录 delegation 分别 `231649d9…`/`b9e5a9f3…`/`cc4618ba…`，instance 不变 | ✅ 符合"每次登录新委托、实例稳定"设计 |

### 17.2 工具闭环（导航工程回归，非本工程验收项）—— 正常

`navigate_url` 207 次、`Frontend tool invoked` 29、`tool_call pushed` 26、`Tool result handled` 26、`MISSING_SESSION_ID` 0 —— 导航修复后工具链闭合，与 §9 结论一致。

### 17.3 本次仍未覆盖（不得据此开闸）

| 验收点 | 缺口 | 处置 |
|---|---|---|
| AC-P1-3 撤销隔离 | 全日志 `revoke`/`invalidate`/`logout`/登出 = **0**；本次无登出动作 | 需人工按 §18 修正判据测（**原"A 用委托 token 请求应 401"口径不可执行**，见 §18.0） |
| AC-P1-5 日志脱敏 | 日志仍为旧格式 `=== accessToken: `（331 处），**无**新格式 `accessToken received, len=…` ⇒ runtime **未重编**入 §16 改动 | 需人工重编 runtime；本次 accessToken 值为空、无明文泄漏实证，但脱敏未生效 |
| AC-P1-2 shared/cron 兼容 | 本次登录均 `per_user`，`shared` 分支与 AIP/cron 链路未触发 | 需人工专项回归（无 401/403） |
| AC-P1-4 能力解析 | 纯静态用例，需构造 `*`/`tool:*`/三段式/非法串 | 随 P1 闸口补测 |

### 17.4 闸口结论

**AC-P1-1 已由真实日志坐实**；P1 闸口仍差 AC-P1-3（登出撤销）、AC-P1-5（重编脱敏）、AC-P1-2/4 三项补测。上述均为人工动作（AI 不冒充实测、不跑编译）。P2/P3 的启动方式需用户拍板（见对话决策点）。

---

## 18. P1 闸口人工实测最小清单（2026-11-25，可执行判据）

> 用户拍板"先补 P1 实测开闸"，本节把 10.3 六项收敛为可执行步骤；已完成的标注来源。
> **前置**：独立 cmd 重编 runtime（§16 两行脱敏改动才会进运行版）+ `loaddbinfo`（DDL 已执行）。

### 18.0 先纠偏：AC-P1-3 原判据不可执行（重要）

10.3/§17.3 原写"A 登出后立即用其**委托 token** 请求应 401"——**这个测法在本设计下无效**，依据：

- 委托 token 按决策 8 **不下发前端**（只存服务端 `TokenManager` 的 `u:{userId}` 槽，供出站 HttpTool 注入）；前端与测试者手上只有人类 JWT，拿不到委托 token，无法构造"用委托 token 请求"。
- 鉴权中间件 `DeserializeUserMiddleware` 只验签人类 JWT + 把 `delegationId` 写进 locals（`:148-155`），**没有调用 `DelegationService.isValid()`**。全仓 grep：`isValid(` 唯一实现在 `DelegationService.cj:160`，**零调用点**。即 design.md:221 "中间件对 aty=agent_instance 的 token 增加委托有效性检查"**未落地**。
- 结论：当前实现下，撤销的即时效果体现在**两处可观测面**，见 18.3；"委托 token 重放得 401"属于 design 要求但代码未实现，**不能作为本次开闸判据**（记为缺口，不阻塞 P1 验收口径，后续 P3 或补码任务处理）。

### 18.1 AC-P1-1 签发 —— ✅ 已通过（§17.1），无需重测

证据：instance_id 跨会话稳定 + 跨用户互异、delegation_id 每次登录更新、policy=per_user、委托写 `u:` 槽不下发。

### 18.2 AC-P1-5 日志脱敏 —— 前置：必须先重编

| 步骤 | 期望日志 |
|---|---|
| 重编 runtime 后登录任意用户，观察 `DeserializeUserMiddleware` 日志 | 出现 `=== accessToken received, len=…, fingerprint=… ===`（新格式），**不再**出现 `=== accessToken: <JWT> ===` |
| 触发一次扫码/远程连接响应 | `WebMCP remote response generated, sessionId=…, tokenFingerprint=…`，**不再**出现整段 `WebMCP remote response: {…token…}` |

### 18.3 AC-P1-3 撤销隔离 —— 按修正判据测

| 步骤 | 可观测判据 | 判据来源 |
|---|---|---|
| 1. A(demo)、B(test1) 分别登录 | 两条 `issued delegation=… instance=…`，token 槽 `u:{A}` / `u:{B}` | §17.1 |
| 2. A 登出（前端点退出） | 日志 `[DelegationService] invalidated delegations for human user, rows=N`（N≥1）；若失败有 `[AuthorizeUtil] delegation invalidation on logout failed` | `DelegationService.cj:241`、`AuthorizeUtil.cj:189-191` |
| 3. 查库 `uctoo_session` | A 名下委托行 `valid=false`；B 名下委托行仍 `valid=true` | DDL 委托列 + design §3.4 |
| 4. B 保持登录继续对话/操作 | B 无 401/403，操作正常；其 `u:{B}` token 槽未被清 | `invalidateForUser` 只按 A 的 userId 清槽 |
| 5.（可选）A 登出后让 agent 触发一次出站 HttpTool | 日志 `[HttpTool] No delegated token for tokenKey=u:{A}, skip Authorization auto-inject`（槽已清）；B 侧仍 `Auto-injected Authorization`（若触发） | `http_tool.cj:179/184` |

### 18.4 AC-P1-2 兼容性

| 场景 | 构造方式 | 期望 |
|---|---|---|
| shared 策略 | 把主 agent 的 `agents.instantiation_policy` 改为 `'shared'`，重启/重登 | 日志 `人类账号 … 登录成功，主 agent 同步登录（shared）`（`UctooUserAuthController.cj:245`），不签发 per_user 委托；响应仍含 agent 三元组 |
| 老 token | 用一个不含 `dlg/ins/aty` claim 的历史 JWT 请求受保护接口 | 验签通过、`actorType` 空串走原 RBAC，不 401（`DeserializeUserMiddleware.cj:148-155`） |
| cron / AIP | 观察定时任务与 AIP 互联链路日志 | 无 401/403 回归 |

> 收尾：测完 shared 后把 `instantiation_policy` 改回 `'per_user'`（默认），避免污染后续测试。

### 18.5 AC-P1-4 能力解析

`AgentPermission.parse` / `normalizeCapability` 是纯函数（`agent_definition.cj:75-129`），人工按入参核对输出：

| 入参 | 期望 |
|---|---|
| `*` / `/*` | `*:*:*` |
| `tool:*` / `menu:*` | `tool:*:*` / `menu:*:*` |
| 三段式 `database:uctoo:read` | 原样 |
| 一段 / 四段 / 含空段 | `None`（默认拒绝） |

### 18.6 闸口判定

六项中 AC-P1-1 已通过；AC-P1-5 随重编自证；AC-P1-2/3/4 按本节人工回传。全部回传后按 §10.3 判定 P1 闸口；未回传前 P2/P3 不启动。

---

## 19. P1 闸口复核（2026-11-25 10:04，用户重编 runtime+web 后首轮实测）

日志源：`logs/agentskills-runtime-20261125-092027.log`（09:20:27 启动 → 10:09 仍在写入，6271 行）。用户操作：demo 超管登录 → 退出登录。

### 19.1 逐项判定（对照 §10.3 / §18）

| 项 | 判据 | 日志证据 | 结论 |
|---|---|---|---|
| **AC-P1-5 日志脱敏** | 新格式 `accessToken received, len=…, fingerprint=…`；无完整 JWT | 新格式 **45 次**，旧格式 `=== accessToken: ` **0 次**，`WebMCP remote response generated` 摘要格式也在；`WebMCP remote response: {` 整段回显 0 次 | ✅ **通过**（重编生效，两行脱敏改动已进运行版） |
| AC-P1-1 签发 | instance 跨会话稳定/互异、policy=per_user、不下发 | 本轮 1 次 `issued delegation=416b3652… instance=01012391-160d… for human user`，demo 实例与 §17 完全一致；`policy=per_user`、写 `u:505cf909…` 槽。本轮仅单用户登录，互异性沿用 §17 双用户证据 | ✅ 保持通过（无回退） |
| **AC-P1-3 撤销隔离** | A 登出 → `invalidated delegations … rows=N`；库 A.valid=false / B 仍 true | 用户点了退出（09:54:43 `Token valid` 后转 `No token`/`Token invalid`，再无 `Token valid`），但 **全日志 `invalidated delegations`=0、`invalidation on logout failed`=0、`logout`/`revoke` 业务日志=0** | ❌ **未通过，且暴露一个真实缺陷（见 19.2）** |
| AC-P1-2 兼容性 | shared 策略、老 token、cron 无 401/403 | 本轮 `shared`=0（全程 per_user）；无 shared/老 token/cron 针对性构造；日志无真实 HTTP 401/403（grep 命中均为毫秒数/行号误报） | ⬜ 未测 |
| AC-P1-4 能力解析 | `*` / `tool:*` / 三段式 / 非法串核表 | 纯函数静态用例，本轮无构造 | ⬜ 未测 |

### 19.2 关键缺陷：前端登出请求带 `Bearer null`，委托撤销链路从未被触发（AC-P1-3 失败根因）

这不是"用户没测"，是**确定的功能缺陷**，导致 §18.3 的撤销实测在任何情况下都不会出现预期日志：

1. 前端 `web-admin/src/store/modules/user/index.ts:236-252` 的 `logout()`：先 `this.resetInfo()` + `clearToken()`（清掉 localStorage 的 `token`/`accessToken`/`token:refresh`），**之后**才异步调用 `useAxiosRepo(uctoo_user).api().logout()`。
2. 该登出 API（`store/models/uctoo/uctoo_user.ts:121-129`）的 header 显式写死 `Authorization: Bearer ${localStorage.getItem('accessToken')}`——但此刻 `accessToken` 已被 clearToken 删除 ⇒ 发出的是 **`Bearer null`**。
3. axios 请求拦截器（`api/interceptor.ts:66`、`store/index.ts:71`）用 `getToken()`（读 `token` key）覆盖 header——该 key 同样已被删除 ⇒ `if (token)` 为假，不覆盖，最终发出的仍是 `Bearer null`。
4. 后端 `DeserializeUserMiddleware`：`Bearer null` 验签失败 → `:70 Token invalid, continuing` → **不 setUserToLocals**，locals 无 `userId`。
5. 后端 `UctooUserAuthController.logout:363-388`：`req.getLocals("userId")` 为 None ⇒ 走 `case None`（:383-385）直接返回"登出成功"，**根本不进 `authorizeUtil.logout`** ⇒ `DelegationService.invalidateForUser`（:189）从未执行 ⇒ 无 `invalidated delegations` 日志、库委托 `valid` 不变、`u:{A}` token 槽不清。

**连带影响**：这是登出链路的既有缺陷（不只委托）——由于后端拿不到 userId，`sessionService.updateStatus` / `userService.updateAccessToken` 也未执行（`AuthorizeUtil.logout:180/183`）。委托撤销只是最近才挂上这条链路，故此前一直未暴露。

**修复方案（待用户拍板，AI 未改码）**：把登出 API 调用移到 `clearToken()` 之前（在 token 仍有效时发出请求），或改为从 `logout()` 入参显式传入 token 并放进 header，避免依赖已清空的 localStorage。修后需人工重编 web + 重测 AC-P1-3，并按 §18.3 查库确认 `valid=false` / B 不受影响。

### 19.3 闸口结论

- AC-P1-5 ✅ 已通过；AC-P1-1 保持通过。
- AC-P1-3 ❌ 未通过（根因是 19.2 的登出缺陷，非测试手法）；AC-P1-2 / AC-P1-4 ⬜ 未测。
- **P1 闸口不打开**；P2/P3 继续阻塞。下一步先修 19.2 前端登出缺陷，再按 §18 重测 18.3 / 18.4 / 18.5。

### 19.4 追加实测细节与修复落盘（同轮）

**退出请求实锤（修复前的 `Bearer null`）**：日志 `:5283` `09:54:43.052 — accessToken received, len=4, fingerprint=…` + `WARN verifyToken skipped: token is empty or literal 'null'/'undefined'`。`len=4` 正是字符串 `'null'` 的长度——前端清 token 后发出的 `Authorization: Bearer null` 被原样送达后端，坐实 19.2 根因。

**本次仅单用户**：`acca5836`(test1/B) 全日志出现 **0 次**；只有 `505cf909`(demo/A) 50 次。故即便撤销链路正常，AC-P1-3 要求的"B 委托仍有效、B 操作不受影响"本次也没有构造对照，需补测。

**AI 已修复 19.2 缺陷（web 前端，非仓颉）**：`web-admin/src/store/modules/user/index.ts` 的 `logout()` 把 `useAxiosRepo(uctoo_user).api().logout()` 从 clearToken 之后提到之前。时序依据：
- `store/models/uctoo/uctoo_user.ts:121-129` 的 `logout()` 在**调用时同步求值** header `Bearer ${localStorage.getItem('accessToken')}`；提前调用即可让 header 带有效 token。
- `api/interceptor.ts:66`、`store/index.ts:71` 的 request 拦截器会在 microtask 读 `getToken()` 覆盖，但同批次 token 仍在，覆盖为同一有效值，不破坏。
- 仍为 fire-and-forget（不 await），"立即退出、不阻塞"的既有体验不变。
- 静态自查：`user` store 该文件无其他 logout 调用点；改动仅调整语句顺序，无新增依赖/作用域变化。**AI 未编译，待用户重编 web。**

**重测要点（19.3 后续）**：重编 web 后，A/B 双用户登录 → A 登出 → ①日志应出现 `[DelegationService] invalidated delegations …, rows>=1`（不再是 `len=4 / literal 'null'`）；②查 `uctoo_session` A 的委托 `valid=false`、B 仍 `true`；③B 继续对话无 401/403。再按 §18.4/18.5 补 shared 策略、老 token、cron 与能力解析核表。

---

## 20. P1 闸口复核 · 第二轮（2026-11-25 10:55，用户重编 web 后 A/B 双用户实测）

日志源：同一 `agentskills-runtime-20261125-092027.log`（runtime 未重启，本轮窗口 = 行 6272–15057，10:47–10:55）。用户操作：Chrome 登 demo(A) / Edge 登 test1(B) → 双账号同时聊天均有回复 → 登出 A → B 继续聊天正常。DB 由 AI 用 psql 直连 `uctoo` 实查（独立第三路径，非 Navicat）。

### 20.1 AC-P1-3 撤销隔离 —— ✅ 通过（日志 + 查库双证据）

**日志侧（修复生效，不再是 `Bearer null`）**：
| 时刻 | 事件 | 判据 |
|---|---|---|
| 10:47:55 | `[TokenManager] Token removed … u:acca5836…` + `[DelegationService] invalidated delegations …, rows=2` | B 登出其历史委托，撤 2 行 |
| 10:48:24 | demo 登录 `issued delegation=72c77be7… instance=01012391…`，`policy=per_user`，写 `u:505cf909…` | A 重新登录签发 |
| 10:48:35 | test1 登录 `issued delegation=beeff842… instance=259cc38b…`，写 `u:acca5836…` | B 重新登录签发 |
| 10:51:47 | `[TokenManager] Token removed … u:505cf909…` + `invalidated delegations …, rows=4` | **A 登出**，撤 A 名下 4 行 |
| 10:52:07+ | B `Token valid, userId: acca5836…`，getUserMenuTree 得 44 权限，流式对话/工具正常 | **B 登出后继续操作，无 401/403** |

- 全程无 `invalidation on logout failed`；新增窗口真实 HTTP 401/403 = **0**（grep 命中均为毫秒数/行号误报）。
- 上轮的 `len=4 / literal 'null'` 缺陷在本轮**两次登出请求中均未出现**（`Bearer null` 消失）；窗口内剩余 2 次 `literal null`（10:15:54 / 10:48:10）均为 WebMCP 公开路由 `tools/list`、`cancel` 的未登录请求，非登出，属正常。

**查库侧（`uctoo_session` where `delegation_id IS NOT NULL`，psql 实查）**：
| 用户 | 委托行 | valid |
|---|---|---|
| A-demo | `231649d9`/`416b3652`/`72c77be7`/`cc4618ba`（instance 均 `01012391…`） | 4 行全 `f` ✅ A 登出连带撤销 |
| B-test1 | `a77f69fd`/`b9e5a9f3` | `f`（B 10:47 自己登出撤销） |
| B-test1 | `beeff842`（instance `259cc38b…`，本轮在用） | **`t`** ✅ A 登出未影响 B |

汇总：`A-demo valid=f ×4`；`B-test1 valid=f ×2, valid=t ×1`。instance_id 跨登录稳定且 A/B 互异（AC-P1-1 再次坐实）。

**结论**：AC-P1-3 四项判据（A 登出触发撤销、A valid=false、B valid=true、B 无 401/403）**全部满足**，19.2 的前端登出缺陷经重编 web 后确认修复。

### 20.2 AC-P1-2 兼容性 / AC-P1-4 能力解析 —— ⬜ 本轮仍未覆盖

用户本轮只做 A/B 登录+聊天+登出，未构造：shared 策略切换、老 token（无 dlg/ins/aty）请求、cron 链路、能力解析核表（`*`/`tool:*`/三段式/非法串）。这四项仍待补测。

### 20.3 闸口结论

- AC-P1-1 ✅、AC-P1-5 ✅、AC-P1-3 ✅（本轮新增通过）。
- AC-P1-2 / AC-P1-4 ⬜ 未测。
- 按 §10.3 六项判据，仍有 2 项未覆盖 ⇒ **P1 全量闸口暂不打开**；但委托核心链路（签发 + 撤销隔离 + 脱敏）已全部实证通过，剩余两项为兼容性/纯函数静态项。请用户按 §18.4/18.5 补测后回传，即可判 P1 闸口并解锁 P2。

---

## 21. runtime 重启 + 旧 token 兼容性复核（2026-11-25 11:18）

新日志源：`logs/agentskills-runtime-20261125-110258.log`（11:02:58 启动 → 11:18 仍在写，3910 行；runtime 人工停止后重启）。用户操作：demo(上轮已登出) 重新登录 + 聊天 → test1(上轮**未登出**，沿用旧 JWT) 直接聊天 → 均正常收到回复 → test1 登出。

### 21.1 事件与判据

| 项 | 证据 | 结论 |
|---|---|---|
| AC-P1-5 脱敏跨重启 | 新格式 `accessToken received, len=…, fingerprint=…` 21 次，旧完整 JWT 0 次 | ✅ 保持 |
| AC-P1-1 签发（demo 重登） | `11:04:20 policy=per_user`、`issued delegation=fe88ea88… instance=01012391…`、`Token set u:505cf909…`（不下发前端） | ✅ 保持，instance 跨重启仍 `01012391…` |
| **旧 token 跨重启验签（AC-P1-2 部分）** | test1 旧 JWT（上轮 10:48 签发、runtime 已重启）在 `11:05:19`、`11:16:00` 两次 `Token valid, userId=acca5836…`，聊天/工具正常，**无 401/403** | ✅ JWT 验签不依赖进程内状态，老 token 跨重启可用 |
| AC-P1-3 撤销（test1 登出） | `11:16:02 Token removed u:acca5836…` + `invalidated delegations …, rows=1` | ✅ 重启后撤销链路仍生效 |
| 缺陷回归 | `literal 'null'` 0 次 | ✅ Bearer null 缺陷未复发 |

**查库（psql 直连 `uctoo_session`，delegation_id 非空）**：demo 本轮新签发 `fe88ea88` 仍 `valid=t`（未登出）；test1 本轮登出把在用委托 `beeff842` 置 `valid=f`（对应 rows=1）；两用户 instance_id 依旧 `01012391…` / `259cc38b…` 稳定互异。与日志一致。

### 21.2 对闸口的影响

本轮**部分覆盖 AC-P1-2**：实证了"老 token 跨 runtime 重启验签通过、走原 RBAC、无 401/403"这一子场景。AC-P1-2 剩余子项（shared 策略切换、cron/AIP 链路）与 AC-P1-4 能力解析核表仍未构造。AC-P1-1/3/5 继续保持通过。

**P1 全量闸口仍不打开**（AC-P1-2 未全覆盖、AC-P1-4 未测），P2 继续阻塞。核心委托链路（签发/撤销/脱敏/旧 token 兼容）已全部实证稳健。

### 21.3 重要观察（非缺陷，机制说明）

test1 旧 JWT 跨重启可用，但重启清空了进程内 `TokenManager` 的 `u:{userId}` 委托 token 槽——重启后至 test1 主动登出前，其出站 HttpTool 的委托注入情况本轮未取证（`No delegated token` / `Auto-injected Authorization` 均 0 次命中，说明这段窗口没有触发出站工具调用）。若要求在"重启后不重登"场景下委托出站仍可用，需另测一次 agent 触发 HttpTool 并核对槽是否在登录时恢复；此为 P3/加固项，不影响当前 P1 判据。

---

## 22. AC-P1-4 静态核表 + AC-P1-2 剩余项可测性判定（2026-11-25 13:20）

用户指示：测试场景不知如何构造的项，能自动测则测、不能则据实记录、不在此耽搁、继续后续开发。据此对本轮仅剩的两项做处置。

### 22.1 AC-P1-4 能力解析核表 —— ✅ 静态核表通过（纯函数，逐用例推演）

依据源码 `src/core/agent/agent_definition.cj:75-129`（`normalizeCapability` → `parse`，无外部依赖、无副作用），对照 §10.3-5 / T-09 逐用例推演。T-09 的验收方式本就是核表，无需编译运行：

| 输入 | normalizeCapability 结果 | parse → (resource, action) | toString | 判定 |
|---|---|---|---|---|
| `*` | `*:*:*` | (`*:*`, `*`) | `*:*:*` | ✅ 通配归一化 |
| `/*`（旧通配） | `*:*:*` + warn（`:84`） | (`*:*`, `*`) | `*:*:*` | ✅ legacy 归一化 |
| `tool:*` | `tool:*:*`（`:94-95`） | (`tool:*`, `*`) | `tool:*:*` | ✅ |
| `menu:*` | `menu:*:*`（`:94-95`） | (`menu:*`, `*`) | `menu:*:*` | ✅ |
| `database.uctoo.crontab:read`（两段存量） | 原样（`:97`） | (`database.uctoo.crontab`, `read`) | 原样 | ✅ 存量不漂移 |
| `a:b:c`（三段） | 原样（`:106`） | (`a:b`, `c`) | `a:b:c` | ✅ 三段折叠/还原一致 |
| `  *  `（首尾空格） | trimAscii 后 `*` → `*:*:*` | (`*:*`, `*`) | `*:*:*` | ✅ |
| `read`（单段非通配） | `None`（`:108-109`） | — | — | ✅ 默认拒绝 |
| `a:b:c:d`（四段） | `None` | — | — | ✅ 非法拒绝 |
| `tool:`（action 空） | `None`（`:91-92`） | — | — | ✅ 空段拒绝 |
| `:read`（resource 空） | `None`（`:91-92`） | — | — | ✅ 空段拒绝 |
| `a::c`（三段中段空） | `None`（`:103-104`） | — | — | ✅ 依赖 split 保留空段，代码已显式 isEmpty 校验 |

**边界说明**：`:103-104` 对三段各段做了 `isEmpty()` 显式校验，证明实现预期 `String.split(":")` 保留空段；若仓颉标准库运行时丢弃空段，`a::c` 会退化为两段被误接受——此为纯静态核表无法覆盖的运行时语义，标注为"待编译后单测确认"，但不属于 §10.3 要求的四个标准用例，不构成本项阻塞。

**结论**：AC-P1-4 五个规定用例（`*` / 旧通配 / `tool:*` / 三段式 / 非法串）全部静态推演正确。

### 22.2 AC-P1-2 剩余项（shared 策略 / cron / AIP）—— ⬜ 无法由 AI 自动构造，据实记录

| 子项 | 能否自动构造 | 原因 / 现有证据 |
|---|---|---|
| 老 token 跨重启验签 | ✅ 已实证 | §21：test1 旧 JWT 在 runtime 重启后两次 `Token valid`、聊天正常、无 401/403 |
| shared 策略切换 | ❌ 不能 | 需改生产库 `agents.instantiation_policy='shared'` → 重新登录 → 核对响应仍含 agent 三元组 → **改回 per_user**。涉及生产库写操作 + 双端登录 + 回滚，AI 不擅动；静态代码已核对（`UctooUserAuthController.cj:224-225` `policy != "shared"` 走 per_user，否则走旧 `agent_service` 路径，分流逻辑清晰） |
| cron 链路 | ❌ 不能 | 需真实定时调度触发 agent 执行并观察出站鉴权；历史/本轮日志里 cron 痕迹均为「内置任务注册」`sync-periodic-scan (cron='0 0 */5 * * *')` 与菜单树构建、前端查询 crontab表，**无真实调度触发 agent 的委托链路记录** |
| AIP 互联链路 | ❌ 不能 | 需 AIP 互联对端发起交互请求；日志里 AIP 痕迹均为菜单注册（`buildTree ... aip_interaction_*`），无真实互联请求 |

**无反向证据**：三个编译后日志（053138 / 092027 / 110258）真实 HTTP 401/403 均为 0（grep 命中皆为毫秒数/行号误报）。但「未出现拒绝」≠「链路已跑通」，不能据此判定通过。

### 22.3 处置与闸口表述

- AC-P1-1 / AC-P1-3 / AC-P1-5 已实证；AC-P1-4 静态核表通过；AC-P1-2 的老 token 子项已实证，shared/cron/AIP 三项 AI 无法自动构造、已据实记录。
- 按用户「不在此耽搁、继续后续开发」的明确指示，**继续推进 P2 编码（静态落盘）**；P1 闸口的 shared/cron/AIP 人工实测项保持「未实测」状态，不冒充通过，待用户在具备条件时补测。
- P2 产物一律标注「静态落盘，待人工 cjpm build + 闸口最终确认」，不宣称完成。

# 23. P2 物化审计编码落盘（2026-11-25，AI 侧静态，待人工编译）

> 状态：**静态落盘，未编译**。P1 闸口的 shared/cron/AIP 三项仍为「未实测」，P2 按用户指示不越闸口提前编码，产物不宣称完成。

## 23.1 本轮改动清单

| 任务 | 文件 | 改动 | 区域 |
|---|---|---|---|
| T-19 | `src/app/dao/uctoo/AgentInstanceDAO.cj` | 定制区新增 `upsertMaterializedInstance`（`INSERT … ON CONFLICT (agent_def_id, owner_user_id) DO UPDATE`，复活软删除行）+ `findAgentInstanceByDefOwner` | endregion 后 |
| T-19 | `src/app/services/uctoo/AgentInstanceService.cj` | 自定义引入区加 `DelegationIdUtil` import；定制区加 `materialize(defId, ownerId, reason)`：派生 instance_id → upsert → 失败返回空串不阻断 | 两处非覆盖区 |
| T-20 | `src/app/services/lrt/long_task_api_service.cj` | import 加 `AgentInstanceService`；`submitTask` 建根任务成功后、回调插件前调 `materialize(agentId, userId, "lrt_submit")` | import + submitTask §2b |
| T-21 | `src/app/services/uctoo/OperateLogService.cj` | `recordLog`/`recordApiLog` 加 3 个命名可选参数（`agentInstanceId`/`delegationId`/`actorTypeValue`，默认空串），空串转 None 写三列 | 定制区 |
| T-21 | `src/app/core/middleware/OperateLogMiddleware.cj` | 新增 `localString(req,key)` 私有助手（?Any→as String→空串归一）；handle 读 3 个 locals 并带名传入 recordApiLog | 全文 |
| T-22 | `tasks.md` / `design.md` | 勘误作废：operate_log 无 owner_user_id 列，不纳入 owner 谓词清单；**代码零改动** | 文档 |

## 23.2 设计依据与决策

1. **物化触发点选 LRT 提交（submitTask）**：三入口（HTTP Controller / WebMCP route / agent 工具）全汇聚于此，`agentId`(defId) 与 `userId`(人类) 入口即齐；纯聊天用户不经过 → 满足 T-20「只聊天用户无实例行、干活用户恰好 1 行」。备选「首条持久记忆 checkpoint」被否——`saveCheckpoint` 每轮聊天都触发（WebMCPProtocol:1723/2103），会违反验收。
2. **upsert 用 ON CONFLICT 而非先查后插**：`UNIQUE(def,owner)` 索引（全表唯一，不含 deleted_at）保证并发幂等；DO UPDATE 里 `deleted_at = null` 实现软删除后重新干活自动复活。三列 `status/config_override/memory_scope` 有 DDL DEFAULT，不显式插入以规避 `::json` 参数化 cast 风险。
3. **T-21 走 HTTP 链路 locals 直传，不动 resolveAuditActorType**：后者服务插件/MCP 链路（无委托 token），按其 userType 推断口径；HTTP 委托链路的 actorType 由 P1 写入的 `locals["actorType"]`（aty claim）直传，职责分离、既有调用点零改动。`creator` 仍写人类（决策 5/REQ-6.4），执行者另记三列。
4. **T-22 伪任务勘误**：operate_log 表结构（`sql/uctooDB.sql:6169-6185` + 增量 DDL）确认无 `owner_user_id`；`PermissionUtils.buildOwnershipPredicate`（:64-68）会拼 `owner_user_id = …`，若加入必报 SQL 错误。人类可见 agent 代建数据由 creator=人类满足，无需 owner 谓词。

## 23.3 静态自查（AI 侧，已做）

- **包依赖**：`AgentInstanceService` import `magic.app.utils.auth.DelegationIdUtil`；grep `utils/auth/` 无反向 import services.uctoo（P1 已解除该环），单向边安全。`lrt → services.uctoo` 边本已存在（同 import 段其余 4 个 Service），未新增包环。
- **API arity**：`DelegationIdUtil.deriveInstanceId(defId, userId)` 两位置参数对齐；`upsertMaterializedInstance(instanceId, defId, ownerId, reason)` 四位置参数对齐；`materialize` 三位置参数对齐；`recordApiLog` 唯一调用点（Middleware）已按名传全 3 个命名参数；`recordLog` 其余 6 处调用点只传 7 位置参数、用默认值。
- **命名参数**：3 个新参数声明带 `!` 且有默认值，调用处带名无 `!`——符合仓颉规则。
- **词法**：4 个改动 .cj 文件花括号配平 0；DAO/Service region/endregion 各 1；单行字符串无反斜杠、无内联引号插值。
- **PO 字段**：`agentInstanceId`/`delegationId`/`actorType` 与 `OperateLogPO.cj:58-65` 一致；uuid 列空串统一转 None 写 NULL（沿用 creator 的防线）。

# 37. 最新独立 runtime/web 测试复核：HTML 用例未走完 LRT，进度卡 0% 成因（2026-11-28 17:34~17:48，AI 侧只读）

> 取证源：
> - `logs/agentskills-runtime-20261128-173459.log`（17:34:59 启动，复核时仍在写入，末条 17:48:18）；
> - `logs/startup-trace.txt`：`plugins loaded=10, failed=0, skipped=4`；
> - 按 `.env` 的 `DATABASE_URL` 只读查询开发库 `127.0.0.1:5432/uctoo`；
> - 用例：`specs/agent-rbac-delegation-v1/审计四元组实测测试用例.html` 场景 A。
>
> 测试任务：`9687ed2e-7b1a-4ce0-a53e-91da01e70866`。

## 37.1 结论

**场景 A 被正确触发，但没有走完长程任务；当前停在首回合中途。** 具体：

- HTML 用例的 **P2 审计判据已满足**：17:39:48 有一次 `host.db execute`（`UPDATE agent_tasks SET payload`），`operate_log` 对应 1 行，四元组齐全（`creator=505cf909…`、`agent_instance_id=01012391…`、`delegation_id=e125b0c2…`、`actor_type=agent_instance`）。
- 但用例的 **业务目标未达成**：目标是把统计结果写入 `agent_loop_metrics`，17:39 后该表新增行数为 **0**；日志中 `host.db execute` 只有 LRT 自身 payload 回写，没有 `agent_loop_metrics` insert。
- LRT 自身也未闭环：无 `宿主回合结束`、无 `goal_achieved` / `review_required`；`agent_tasks.status=1`，`payload.completed_steps=0 / total_steps=0`、`current_step=''`；回合产物目录 `output/rounds/9687ed2e…/` 为空。
- 左下角进度卡显示 0% 是**真实事件字段**，不是界面 bug：宿主只发了 `0/0` 的占位进度事件。

## 37.2 用例步骤逐条核对

| 用例环节 | 期望 | 实测 | 判定 |
|---|---|---|---|
| 前置：最新编译版 | 无致命错误，plugins loaded=10 / failed=0 | `startup-trace.txt`：10 / 0 / 4 | ✅ |
| 前置：重新登录并签发委托 | `[DelegationService] issued delegation=…` | 命中 1 次 | ✅ |
| 前置：保持登录 | 全程不登出、不重启 | 委托槽有效，审计三列落值 | ✅ |
| 场景 A：以 `/lrt` 开头 | 命中长程任务路由 | `:3302` 17:39:30 命中，goal 与用例原文一致 | ✅ |
| 提交即物化 | `materialized instance=… reason=lrt_submit` | `:3303` 17:39:30，`01012391…` | ✅ |
| 宿主状态机 | `status 0 -> 1` | `:3306` 17:39:31 | ✅ |
| 插件规划 | 生成任务树 | 已写 payload，但 `constraints=["LLM 解析不可用，已降级为最小骨架"]`、`sub_goals=[]`、`skill_sequence=[]`、`model=""` | ⚠️ 降级为骨架，无真实步数 |
| 首回合推进 | `Run Step` 多次 + 工具调用 | `Run Step` 6 次（17:39:31~17:39:57），LLM 请求/响应正常（`deepseek-flash` 多次有 `Response body`），`file_search` 秒级返回且结果带 `skippedLargeFiles` | ✅ 旧的首回合卡点已解除 |
| 写审计 | `host.db` 出现 `method=execute` | `:3501~3506` 17:39:48 `operation=execute, subOp=update, table=agent_tasks`，`affected=1`；日志实际格式为 `method=host.db` + `actualParams.operation`，用例中的 `method=execute` 字串匹配不到 | ✅（日志格式差异，非缺失） |
| 业务写入 | `agent_loop_metrics` 新增行 | 0 行 | ❌ |
| 回合完成 | `宿主回合结束 ok=true artifacts=N` | 0 次；产物目录为空 | ❌ |
| 进度卡 | 显示进度并随回合推进 | 停在 0% | ❌（见 §37.3） |

## 37.3 进度卡 0% 的三层成因

1. **提交事件硬编码 0/0**：`long_task_api_service.cj:229-232` 提交成功即推
   `pushProgressUpdate(taskId, sessionId, agentId, 0, 0, "长程任务已提交，宿主执行器接管", …)`。
2. **`LrtEventBridge.computePercent(0, 0)` 返回 `0.0`**（`lrt_event_bridge.cj:465-470`），并写入事件字段 `progressPercent=0`（`:221`）。前端 `LrtProgressCard.vue:124-127` 优先取 `progressPercent`，于是渲染 0%。
3. **后续没有真实进度事件**：规划降级导致 `total_steps=0`，payload 的 `completed_steps/total_steps` 一直 0/0；插件侧 `progress_update` 中继未被触发，回合结束事件因回合未完成也未发出。因此 0% 一直不被刷新。

> 也就是说，0% 表达的是「宿主已知进度为 0」，不是「任务没有执行」。首回合其实跑了 6 个 ReAct 步骤和多次工具调用。

## 37.4 当前真正卡点：`cli_execute` 的 psql 不返回

- 17:40:08 模型输出 `cli_execute`，命令为 `psql postgresql://… -A -t -c "SELECT status,count(*) …" -c … -c …`，`timeout: 60`、`capture_output: true`。
- 日志停在该工具的 `Executing / Wrapped command via cmd.exe` 三行，之后到 17:48:18 只有普通 HTTP 中间件日志，**没有第 7 次 `Run Step`、没有工具结果、没有 `[CliTool] Command execution failed`**。
- 复核时 `cmd.exe`（PID 696）与 `psql`（PID 16032）自 17:40:08 起仍存活；`pg_stat_activity` 中没有来自该 psql 的活动/等待查询，说明卡在客户端等待态，不是慢 SQL 或数据库锁。
- 代码侧风险点：`cli_tool.cj:380-396` 的 `executeWithCapture` 先 `subProcess.wait(timeout:)`，再无条件 `stdoutFuture.get()` / `stderrFuture.get()`。若子进程未被终止、管道未关闭，`get()` 会无限等待；`SubProcess.wait` 的契约只保证超时抛 `TimeoutException`，不负责回收子进程。这与上一轮 `file_search` 的「工具调用不返回」属同一类问题，只是这次落在 `cli_execute`。

## 37.5 建议（本轮未改代码）

| 优先级 | 修复 | 目标 |
|---|---|---|
| P0 | `cli_execute` 超时后必须终止子进程（含 cmd.exe 子进程树）并关闭 stdout/stderr 管道；`get()` 也要带超时或改成带超时的 future 等待 | 消除首回合无限卡住 |
| P0 | LRT 回合执行对单次工具调用加外层硬超时与失败回传，避免任一工具拖死整个回合 | 保证回合终态可达 |
| P1 | 提交事件不要写 `progressPercent=0`，改为未知态（不带该字段/null），前端显示「已提交/执行中」；宿主在关键节点推真实进度，回合结束事件带实际步数 | 消除误导性 0% |
| P1 | 修 `lrt-plan` 的 LLM 解析降级，或降级时给出最小骨架步数（如 1）而不是 0 | 使进度有分母 |
| P2 | 引导/约束 agent 用 LRT 插件白名单内的 `host.db execute` 写 `agent_loop_metrics`，而不是让模型自己拼 `psql` 命令行 | 绕开不稳定的 cli_execute 路径 |

## 37.6 发布链提醒

本轮独立 runtime 已包含 11-28 的 `file_search` 大文件跳过、状态机 `0 -> 1`、提交即推进度、审计四元组、`secret_unavailable` 健康快照等修复（日志 marker 均可见）；但 PC 安装包中的 runtime 仍是 11-25 旧产物，需重新编译 runtime、重生成 tarball、`pnpm build:pc` 后才会同步。

---

# 38. 2026-11-29 重编后复核：一次 DNS 瞬时失败，随后普通聊天与 LRT 首回合均通过

> 取证源：`logs/agentskills-runtime-20261129-124455.log`（12:44:55 启动）+ psql 只读查库。AI 只读，未改代码/未写库。

## 38.1 12:47:09 普通聊天失败：DNS 瞬时解析失败，非 L0/L2 回归

- 日志 3318/3320/3322：第 1 步 `Failed to resolve address api.deepseek.com.`，重试 1 次仍失败，task `438e688d…` 置 status=3。
- 同实例随后 `ChannelProbe` 在 12:53~12:54 探测 `deepseek` 健康为 `ok`，`llm_channel` 查得 `base_url=https://api.deepseek.com`、`api_key` 非空、`health.ok=true`。本机 `nslookup` 与 `curl`（含 `--noproxy '*'`）均正常返回。
- 判据：12:47 的失败是**一次性 DNS 解析失败**，不是密钥空、不是 base_url 配错、也不是 L0/L2 超时兜底引入；模型请求还没发出去就失败了。

## 38.2 12:55:16 普通聊天成功

- 日志 5053 返回完整 `<answer>`，5065 `AgentResponseStatus.Success`，5067 task `e2ec9249…` status=2。

## 38.3 12:56~12:58 LRT 首回合首次真正闭环

任务 `5fb9d9c0-0901-4ed3-b349-38b359506f81`（目标：统计 `agent_tasks` 待处理数写入 `agent_loop_metrics`）：

| 判据 | 证据 | 结论 |
|---|---|---|
| 触发/物化/状态 | `materialized … reason=lrt_submit`、`宿主推进状态 0 -> 1` | ✅ |
| 工具链不再卡死 | 多次 `cli_execute`：`cmd /c dir`、`psql --version`、`psql -f 01/02/03_*.sql` 均有结果，Run Step 持续推进 | ✅ L0/L2 生效 |
| 业务写入 | 日志含 `INSERT 0 1`；查库 `agent_loop_metrics where session_id=taskId` 为 1 行，`pending_task_count=48` | ✅ |
| 产物 | `宿主回合结束: taskId=5fb9…, round=1, ok=true, artifacts=5, summary=round 1 已产出并登记 5 个产物`；查库 `long_running_task_artifact` 5 行 | ✅ |
| 插件回写 | 12:58:31 `host.db update agent_tasks.payload`，写入 `host_round=1` 与 `host_last_artifacts` | ✅ |

## 38.4 仍未闭环的显示层问题（非本轮根因）

- 查库 `agent_tasks.status=1`，`payload.completed_steps=0 / total_steps=0`；插件规划仍是「LLM 解析不可用，已降级为最小骨架」、`sub_goals=[]`。
- 因此进度卡仍可能停在 0%——这是 §37.3 的既有显示层成因，不是工具阻塞，也不是聊天失败。

## 38.5 安全提醒（新增，待修）

- `src/model/openai/chat.cj:266` 以 INFO 打印 `Headers: ${header.toString()}`，日志 5273/5336 等处出现明文 `Authorization: Bearer …`。建议后续改为脱敏输出（只留前缀/指纹），本轮未改代码。

---

# 36. LRT 两项修复（状态机 + 进度卡）实测复核（2026-11-28 10:31~10:52，AI 侧只读复核）

> 取证源：新实例 `logs/agentskills-runtime-20261128-103104.log`（10:31:04 启动）+ psql 只读查库。
> 用户人工重编 runtime 并重跑测试，**人工确认左下角进度卡已正确显示**。本节复核上一轮两项修复（状态机卡死 + 进度卡不显示）是否生效。

## 36.1 判据逐条核对

| 判据 | 实测证据 | 结论 |
|---|---|---|
| 委托签发 | `10:40:02 [DelegationService] issued delegation=54d2c518…` | ✅ |
| LRT 触发（/lrt 前缀） | `10:41:05 [WebMCPProtocol] 命中长程任务路由` | ✅ |
| 物化幂等 | `10:41:05 [AgentInstanceService] materialized instance=01012391… reason=lrt_submit` | ✅ |
| **状态机 0→1（状态机修复核心）** | `10:41:06 [LrtHostExecutor] 宿主推进状态: taskId=7ffebb96…, 0 -> 1`；查库 status=1 | ✅ 修复生效（历史首次，此前永久卡 0）|
| **进度卡显示（进度卡修复核心）** | 用户人工确认卡片正确显示；提交点 2c 段无 info 日志（设计如此），SSE 连接 `10:41:04` 建立、sessionId `27a7ca4a…` 与任务 payload 同键 | ✅ 修复生效 |
| 插件规划（曾 100% 超时） | `10:41:19 [LongTaskApiService] 插件规划完成: taskId=7ffebb96…`（不再 Request timeout） | ✅ 异步化后响应恢复 |
| 审计四元组（回归） | 查库测试窗内 module=plugin/tool 写审计 `total=1, with_inst=1`（10:41:14 的 host.db execute update） | ✅ 仍落值，未回归 |
| 首回合执行 | `10:41:06` 发起 DeepSeek 模型调用 → `10:41:10` 返回 → `10:41:11~13` 执行 cli_execute/file_search 工具 | ✅ 确实开跑 |
| 任务目标完成（写入 agent_loop_metrics） | 查库本轮 `agent_loop_metrics` 新增 **0 行**；产物目录空；无 `<answer>`、无"宿主回合结束"、无 `awaiting_review`/终态 | ❌ 未完成（见 36.3）|

## 36.2 判定

**上一轮两项修复均已生效并通过验收**：
1. **状态机卡死修复**：status 从 0 推进到 1，"宿主推进状态 0 -> 1"日志出现，历史首次打破永久卡 0；且**未**自行置 2，符合 spec 5.6.1 交付纪律。
2. **进度卡不显示修复**：非 HTML 产物型任务（本次仍是写库型）提交后卡片正确显示，用户人工确认——解耦产物形态的目标达成。
3. **附带改善**：插件规划由 60s 超时变为正常完成，说明上一轮把 `plan()` 改 spawn 异步消除了提交阻塞。

## 36.3 据实标注：任务目标本身未完成（非本次两项修复的回归）

- 首回合 agent（task `425501ce…`）在 `10:41:13` 执行完一批工具后**再无活动**：无第 2 轮模型调用、无 `<answer>`、产物目录空、`agent_loop_metrics` 零写入、任务 status 停 1、`awaiting_review` 为空。
- 全日志无 ERROR/Exception，`10:41:19` 后只剩插件 reconcile 与通道探活心跳 —— 判定为**首回合 ReAct 执行中途停滞**（agent 侧），不是状态机/进度卡修复引入，也不是 RPC 超时（本次 RPC 已恢复）。
- 因此本次**不能判"任务跑完"**，只能判"两项修复点各自生效"。任务目标未闭环单独立项，建议下一步查首回合 agent 为何在工具调用后停步（cli_execute/file_search 结果回填或步数预算）。

## 36.4 遗留

- 终态交棒链（`handoffToReviewOnRpcFailure`）本轮未触发——因为 RPC 未超时，且回合也没走到验核阶段。该兜底仍属"已落盘但未实证"，需一次真正触发 execute 超时的场景再验。
- L2（修 vendored `plugin_runtime.cj` 恢复插件 10 类细粒度事件）仍未做，见 `design-review-20261128-progress-card-driver.md`。

# 35. 审计四元组实测通过 · P2 闸口可开（2026-11-28 08:12~08:22，AI 侧只读复核）

> 取证源：新实例 `logs/agentskills-runtime-20261128-080643.log`（08:06:43 启动）+ psql 只读查库。
> 用户按本工程 `审计四元组实测测试用例.html` 完成一轮人工测试，AI 逐条核对判据。

## 35.1 三条前提全部满足（手册 §3/§4）
1. **委托签发**：`08:12:41 [DelegationService] issued delegation=1b67ad16-e1d1-4622-805e-5e1ac0d55e73 instance=01012391-160d-5ffc-8b0a-18d337a0d19b for human user`。用户先重新登录，槽就绪。
2. **LRT 触发**：`08:13:30 [WebMCPProtocol] 命中长程任务路由: goal=统计 agent_tasks …写入 agent_loop_metrics …`（`/lrt` 前缀生效，验证 §29/§30）。
3. **真实写操作**：`08:13:42 [CordisHostServices][host.db] operation='execute', table='agent_tasks', subOp='update'`，且 `actualParams.userId=505cf909-…`（人类 id）。这是关键——上轮全是 query，本轮命中 execute 打点分支。
4. **物化**：`08:13:30 [AgentInstanceService] materialized instance=01012391… reason=lrt_submit`（幂等，同一派生 id）。

## 35.2 手册四条验核 SQL —— 全部通过
- **SQL A**（08:12 起 module=plugin/tool）：`total=1, with_instance=1, with_delegation=1, with_actor=1` —— 写审计行三列 100% 落值。
- **SQL B**（明细 1 行）：
  | 列 | 实测值 | 判据 |
  |---|---|---|
  | creator | `505cf909-5e0e-4dde-b215-74274d2cc548` | ✅ 人类 id（REQ-6.4）|
  | agent_instance_id | `01012391-160d-5ffc-8b0a-18d337a0d19b` | ✅ = 派生实例，与物化表一致 |
  | delegation_id | `1b67ad16-e1d1-4622-805e-5e1ac0d55e73` | ✅ 非空，与 issued 日志一致 |
  | actor_type | `agent_instance` | ✅ per_user 策略 aty claim |
  - 行：`id=67607190-40d5-48cf-8526-3a06643c89d3 | plugin | update | 08:13:42`。
- **SQL C**（按 delegation_id 圈选）：1 行，同批次唯一动作，四列一致（REQ-6.3 圈选能力成立）。
- **SQL D**（物化表）：仍 2 行，creator 均为人类 id，deleted_at 均 NULL，未被本轮影响。
- 附加：全库 `agent_instance_id IS NOT NULL` 计数 = **1**，即本轮唯一一条非 NULL，非历史偶发污染。

## 35.3 判定：审计四元组实证通过 —— P2 闸口可开
- T-21（审计四元组落值）从 §31.2 的「全库 0 行」翻转为「1 行完整落值、四列全对」；T-19/T-20 物化与幂等见 §33。
- 至此 P2 三任务（T-19/T-20 物化幂等、T-21 四元组、T-22 归属口径勘误）全部有实证/静态结论，**P2 闸口按手册判据可开**（待用户确认；若按 P1 全量闸口未开的整体口径，则为 P2 任务完成、闸口开启与否随整体节奏）。
- 触发写库的表是 `agent_tasks.payload`（plan 骨架 update）而非指令里举例的 `agent_loop_metrics`——判据是「发生一次 operation=execute 写」，成立即可，不苛求具体表。

## 35.4 据实标注的两个非 P2 问题（不并入判定）
1. **LRT 状态机仍未闭环**：`agent_tasks.status=0`（pending，updated_at 停在 08:13:30）；`08:14:30 [LongTaskApiService] 插件规划失败（不阻断提交）: Request timeout`。与 §34 同一类外部超时（规划/验核链路），不影响审计四元组落值，单独立项。
2. **日志脱敏隐患**：agent 用 `cli_execute` 读 `.env` 后，把其中的明文凭证（DB 口令、模型/平台 API key、各类 TOKEN）随响应体写进了 INFO 日志。非 P2 回归，属日志脱敏面，建议后续对 `cli_execute` 结果落日志做正则脱敏。

# 34. LRT 完成度复核 + 左下角进度浮窗机制研究（2026-11-27 13:20~13:40）

## 34.1 任务 7c14c924 是否执行完成（日志 + 查库）
- **执行层：首回合完成**。13:20:37 `[LrtHostExecutor] 宿主回合结束: ok=true, artifacts=4`；4 个产物落盘（round-1.md / 检索取证台账.md / 淮海战役语文试题-独立解答报告.html 46KB / tools/），HTML 已经 SSE 推动进对话；`long_running_task_artifact` 4 行登记 `verification_status=pending`。
- **状态机层：未闭环**。查库 `agent_tasks.status=0`（pending，未推进到 1/2），`agent_verification_records` 该任务 0 行；13:21:38 `[LrtHostExecutor] 插件验核触发失败: Request timeout`。
- 定性：**活干完了（交付物已产出），流程没走完**。这是设计使然（spec 5.6.1 规则 5：执行器不得自宣完成，须用户经 lrt-deliver 确认才置 status=2）；但本次连 `review_required` 终态事件都未推出（验核触发 Request timeout），导致用户无法进入确认/评审环节。非 P2 回归，属验核链路外部超时。

## 34.2 左下角「长程任务运行中」浮窗：不是本轮新增，早已存在
- 组件 `apps/web-admin/src/components/LrtProgressCard.vue`（文件 modified 2026-09-23，git 首次入库 2026-10-13 push batch 5/6）；订阅层 `src/composables/useLrtEvent.ts`（modified 2026-11-23 23:00，RC-H 会话修正 + T-017 tool_call 转交）。用户"不记得开发过"合理——它平时 `visible=false` 不显示，只有收到 lrt_event 才浮出，这是首次真正跑通 LRT 才被看到。

### 触发与显示条件
- 挂载：`App.vue:914` 全局挂载 → 任何页面都可显示；CSS `position:fixed; left:16px; bottom:16px; z-index:1500; width:360px`。
- 显示条件：`visible = tasks.length > 0`，即**收到第一条带 lrtTaskId 的 lrt_event 即显示**；"1 进行中" = 非终态任务数（activeCount）。

### 工作/运行机制（端到端）
1. 后端执行：插件侧 `skills/long-running-task/src/lrt_event_emitter.cj` emit 10 种事件（step_start/step_complete/step_failed/checkpoint_saved/progress_update/subtask_dispatched/subtask_completed/goal_achieved/review_required/monitor_alert）→ 宿主 `LrtEventBridge.dispatch` → `SSEConnectionManager.pushMessage(sessionId, "lrt_event", wire)`（`lrt_event_bridge.cj:456`，SSE 管理器在 `WebMCPController.cj:136` 注入）。
2. 前端订阅：`useLrtEvent.ts` 用原生 EventSource 连 `GET /events?sessionId=<聊天会话>&fromTail=1`（只收新事件不回放），按聊天会话集合逐个订阅（App.vue fixedSessionId + views/chat 动态 session）；收到 `lrt_event` → `window.postMessage({type:'next-sdk:lrt-event'})` 广播。
3. 卡片消费：`LrtProgressCard.vue` `window.addEventListener('message')` → `applyEvent` 按 lrtTaskId 聚合状态；`decideTerminal` 映射：goal_achieved→success（10s 后自动消失）、review_required→review（保留，提示"待评审"）、step_failed+willRetry→warning（非终态）、step_failed 不重试→failed（保留）、monitor_alert→warning、其余→running；× 手动 dismiss。
4. 本次为何一直"运行中"：验核触发 Request timeout → 插件未 emit goal_achieved/review_required → 卡片只收到运行中事件，无终态，故不消失也不转"待评审"。日志层 grep `LrtEventBridge/lrt_event` 0 命中是因投递日志为 debug 级被 INFO 过滤（前端确实收到，否则卡片不显示）。

## 34.3 与 P2 闸口的关系
本项属 LRT 进度可视化链路，与审计四元组（§33）正交，不改变 P2 闸口结论（仍不开，待 T-21 写操作查库复验）。

# 33. 重编重启后 LRT 复核：物化幂等实证通过，T-21 未覆盖（2026-11-27 13:11~13:19）

## 33.1 环境与实例
- 新实例 `agentskills-runtime-20261127-060833.log`（06:08:33 启动，用户重编重启）。
- 启动正常：plugins loaded=10 / failed=0；T-21 返工代码无启动期致命错误 → **上轮编译错误已修复且部署生效**。
- 单用户场景：demo（u:505cf909…），Token valid 51 次；test1（acca5836…）仅 2 次残留校验，无实质交互。

## 33.2 符合开发预期（日志 + 查库直接证据）

1. **/lrt 触发 LRT 成功**（验证 §29/§30 触发契约）：13:11:02 WebMCP `completion/complete` → 13:11:04 `[WebMCPProtocol] 命中长程任务路由: goal=…淮海战役语文试题…`。
2. **P2 物化成功**：13:11:05 `[AgentInstanceService] materialized instance=01012391-160d-5ffc-8b0a-18d337a0d19b reason=lrt_submit`，`[LongTaskApiService] agent_instance materialized: taskId=7c14c924…`，派生 id 与委托 claim 一致。
3. **★幂等性首次实证通过（§24.2 补充判据）**：本次是 demo 第二次提交同类 LRT（首次见 §26 21:50），物化 id 仍为 01012391（同一 (def,owner) 派生值）；查库 `agent_instance` **仍恰好 2 行，未新增第 3 行** → 同一 (def,owner) 重复提交行数恒 1，upsert 幂等得到运行时实证。
4. **物化表正确性（§24.2/§24.4）**：2 行 id=派生值、creator=人类 id、`materialized_reason=lrt_submit`、`deleted_at` 均 NULL。
5. **无 utf8 编码错误**：上一轮 §31 暴露的 host.db `Invalid utf8 byte sequence` 本次 0 次。
6. **ERROR 5 条全为外网 WebFetch 检索失败**（bing/sogou/qq/duckduckgo），非 P2 回归。

## 33.3 未覆盖 / 无法判定（据实标注，不冒充通过）

1. **T-21 审计四元组：查库仍 0 行落值，但本轮未触发该链路**。
   - 查库：`operate_log` 中 `created_at >= '2026-11-27 01:26' AND module IN ('plugin','tool')` 的行数 = **0**（全库 plugin=301、tool=174 行，三列全 NULL）。
   - 根因（源码证据）：本次 LRT 后台 host.db 操作 3 次**全是 `operation=query`（读）**，无 execute 写操作；`recordPluginLog` 仅在 `cordis_host_services.cj:487` 的 `if (operation == "execute")` 分支调用 → 本次测试**根本没走到 T-21 注入点**。这是测试场景未覆盖，**不是 T-21 修复失败的证据**。
   - 验证前提：须让 agent 执行一次 host.db 写（insert/update/delete）或 MCP open/call 写操作，才会产生 module=plugin/tool 的审计行。
2. **架构约束（新发现，需关注）**：本次 runtime 重启后全程无委托签发日志（`issued|delegat` 计数 0；对比上一份日志 00:30/00:38 有 issued）。用户复用浏览器旧 access_token 访问，**未在本次实例重新登录** → 委托 token（内存态 `TokenManager["u:"+userId]` 槽，重启清空）未签发。即使本次有写操作，T-21 helper 也可能取不到四元组而降级 NULL。
   - 含义：T-21 返工方案的可靠性依赖「用户在本次 runtime 实例内登录过（触发委托签发）」。闭闸口测试须**重启后重新登录**再执行写操作。
3. **软删复活（§24.2）**：`deleted_at` 均 NULL，无软删场景，未验证。

## 33.4 判定与下一步
- P0/P1/P2 物化链路：**符合预期**，且幂等性首次实证通过。
- T-21 审计四元组：**本轮未覆盖，不能判通过**；叠加「重启后未重新登录→委托槽空」约束。
- **P2 闸口仍不开**。闭闸口最小验证集：
  1. 重启后**重新登录**（触发委托签发，确认日志出现 `[DelegationService] issued`）；
  2. 让 agent 执行**一次 host.db 写操作**（operation=execute）或 MCP open/call 写；
  3. 按 §32.5 SQL 查库，确认 module=plugin/tool 行的三列非空、creator=人类。

# 32. T-21 返工：审计四元组改从服务端委托 token 注入（2026-11-27 01:26，静态落盘）

## 32.1 返工根因（复核 §31.2）
- 委托身份只存在于**服务端**：`JWTUtil.generateDelegationToken` 写 `dlg/ins/def/aty` claim，`DelegationService.cj:138-144` 把该 token 存入 `TokenManager["u:"+userId]`；而前端 HTTP 请求带普通 `access_token`（只有 user/session）。原 T-21 落点 `OperateLogMiddleware` 从前端 token 读三列 → 恒空串 → DB 全 NULL。
- 写三列的链路（HTTP 中间件）拿不到四元组；真正执行 agent 写操作的链路（`recordPluginLog`/`recordMcpCallLog`）能拿到人类 userId 却没写三列。

## 32.2 改动（仅 1 个 .cj；调用点零改动）
文件 `src/app/services/uctoo/OperateLogService.cj`：
1. 自定义引入区（region 外，不会被 crudgen 覆盖）新增 3 个 import：`magic.app.utils.auth.JWTUtil`、`magic.tool.TokenManager`、`magic.config.Config as AppConfig`。
2. 定制区新增私有静态 `resolveDelegationTuple(userId): (String, String, String)`：以 `TokenManager.getInstance().getToken("u:"+userId)` 取服务端委托 token → `ti.isValid()` → `JWTUtil(AppConfig.jwtSecret, 172800, 604800).verifyToken(...)` → 校验 `p.userId == userId`（防跨用户串号）且 `p.instanceId` 非空 → 返回 `(instanceId, delegationId, actorType)`；否则返回空串三元组（老 token / 非委托写操作降级为 NULL）。
3. `recordPluginLog` / `recordMcpCallLog` 各调一次 helper，把三元组以命名参数 `agentInstanceId:/delegationId:/actorTypeValue:` 透传给 `recordLog`。creator 仍是人类 userId；`cordis_host_services.cj:488/615`、`McpOpenService.cj:87/120` 四处调用点**零改动**（helper 内部按 userId 反查）。
- `AppConfig.jwtSecret` 与 `main.cj:531` 签发时同源，验签密钥一致；有效期参数不影响 verifyToken。

## 32.3 静态自查（已做）
- 3 元组解构/返回：工程先例 `sub_agent_dispatch_service.cj:50`、`long_task_api_service.cj:102`。
- `recordLog` 签名 7 位置 + 3 命名参数，两处调用 arity 全对齐；命名参数带名无 `!`。
- 循环依赖：`JWTUtil`/`token_manager`/`config` 均不反向 import `magic.app.services`（grep 确认）。
- `OperateLogService.cj` 花括号/圆括号配平 0、region/endregion 各 1；新增行无单行字符串反斜杠风险。
- 降级路径：token 缺失/过期/普通 token/跨用户不一致 → 三列 NULL，行为与既有 34479 行一致，不破坏 87 Controller 与双身份语义。

## 32.4 待人工验证（未编译、未实测）
1. 独立 cmd `cjpm build` 回传日志（AI 未编译）。
2. 重编后以 `/lrt` 跑一次 LRT 任务，让 agent 产生 host.db 写操作。
3. 查库复验 SQL（见 §32.5）确认三列非空。

## 32.5 复验 SQL（只读）
```sql
-- A. agent 写操作是否落了四元组（重编重跑后应有 >0 行）
SELECT count(*) AS total_agent_rows,
       count(agent_instance_id) AS with_instance,
       count(delegation_id) AS with_delegation,
       count(actor_type) AS with_actor
FROM operate_log
WHERE created_at >= '2026-11-27 01:26'
  AND module IN ('plugin','tool');

-- B. 抽看最近 5 条四元组明细（creator 应=人类 id，三列应非空）
SELECT id, module, operate, creator, agent_instance_id, delegation_id, actor_type, created_at
FROM operate_log
WHERE agent_instance_id IS NOT NULL
ORDER BY created_at DESC LIMIT 5;

-- C. 按 delegation_id 圈选一次委托的全部动作（REQ-6.3）
SELECT operate, route, creator, agent_instance_id, actor_type, created_at
FROM operate_log
WHERE delegation_id = '<从 B 取一个 delegation_id>'
ORDER BY created_at;

-- D. 物化表不受影响（仍应 2 行、creator=人类）
SELECT id, owner_user_id, materialized_reason, creator, deleted_at FROM agent_instance;
```

# 31. 自主查库验证（2026-11-27 01:20，用户授权读 .env + 只读查询）

- 连接：`postgresql://postgres:***@127.0.0.1:5432/uctoo`（取自 runtime 根目录 `.env` 的 `DATABASE_URL`），psql 16.8，**全程只读**。
- 结论：**§24.2 物化全部通过；§24.3 审计四元组实证失败（全库 0 行落值）；§24.4 归属口径通过**。P2 闸口**不开**，须先修 T-21。

## 31.1 §24.2 物化正确性 / 幂等 / 软删复活 —— 通过
- `agent_instance` 恰好 2 行，与两次 LRT 一一对应：

| id | owner_user_id | reason | creator | first_materialized_at | deleted_at |
|---|---|---|---|---|---|
| 01012391-160d-5ffc-8b0a-18d337a0d19b | 505cf909…(demo) | lrt_submit | 505cf909…(人类) | 2026-11-26 21:50:39+08 | NULL |
| 259cc38b-8466-546f-a770-b50e5c94bfeb | acca5836…(test1) | lrt_submit | acca5836…(人类) | 2026-11-27 01:10:31+08 | NULL |

- id = `deriveInstanceId(def,userId)` 派生值（与日志/委派 claim 三方一致）；`agent_def_id` 同为 4dfc6252…；`creator` = 人类 id（REQ-6.4 ✓）。
- **幂等**：按 (def,owner) 分组各组 rows=1、active_rows=1；唯一索引 `uk_agent_instance_def_owner (agent_def_id, owner_user_id)` 存在 → 重复 submit 走 `ON CONFLICT DO UPDATE` 不增行（结构保证）。
- **软删复活**：DDL/DAO `DO UPDATE SET deleted_at=NULL` 已核对（§23）；两行当前 deleted_at 均 NULL、状态 active。注：真实"软删后再物化"场景未人工构造，此项为结构+代码静态确认，非动态实测。

## 31.2 §24.3 审计四元组落值 —— 失败（关键）
- 全库 `operate_log` 34,479 行：`count(agent_instance_id)=0 / count(delegation_id)=0 / count(actor_type)=0`；P2 部署后（21:00 起）134 行同样全 0。三列存在但**一行未落值**。
- 对照：`creator` 正常落值（如 01:10:31 `/webmcp/mcp` 行 creator=acca5836…），证明中间件顺序、locals 读取链路本身通畅。

**根因（源码证据链）**：
1. `JWTUtil.cj:34-49` `generateAccessToken` 只写 `user`/`session` 两个 claim，**无** `dlg/ins/def/aty`；`:68-90` `generateDelegationToken` 才写四元组 claim，且 `:66` 注释明确"委托 token 由服务端内部持有，不写入登录响应"。
2. `DeserializeUserMiddleware.cj:148-155` 从 payload 读 `instanceId/actorType/delegationId` 写 locals；前端 HTTP 请求带的是普通 access token → 这些 claim 为空串 → locals 写空串。
3. `OperateLogMiddleware.cj:39-41,55-63` 读到空串 → 归一为 `""` → `recordApiLog` → `recordLog:952-954` 空串转 `None` 写 NULL。
4. agent 的委托身份只存在于服务端内部链路（`DelegationService` 签发的 token），从不出现在前端 HTTP 请求里；而 `recordPluginLog:1049-1071`（插件/agent 执行链路）当前用 `resolveAuditActorType(userId, pluginId)` 按 userType 推断 actor_type，**未**传 `agent_instance_id/delegation_id`。→ 设计上唯一能拿到四元组的链路（插件执行）没写三列，写三列的链路（HTTP 中间件）拿不到四元组。**T-21 落点选错**。

**修复方向（未改码，待拍板）**：四元组应从服务端委托链路注入审计——在 `recordPluginLog`（`cordis_host_services.cj:488/615` 调用处）或执行上下文透传 delegation 身份，传入三列；HTTP 中间件保留现状（人类请求本就 actor_type=human，可考虑默认写 'human' 而非 NULL 以满足 REQ-6.2）。属 P2 返工，不并入本轮通过项。

## 31.3 §24.4 归属口径 —— 通过
- `PermissionUtils.hasOwnerUserColumn` 未加入 `operate_log`（T-22 作废，无非法 SQL 风险）；LRT 产物表 creator=agent 帐号、owner_user_id=人类的双身份语义未变（agent-user-dual-identity FR-2）。

## 31.4 闸口判定
- P2 闸口**不开**：§24.3 实证失败。§24.2 通过、§24.4 通过、"重复提交行数恒 1"由唯一索引结构保证（未做重复提交动态实测）。
- 建议：先修 T-21 落点（见 31.2），编译后重跑一次 LRT，再按本 §31.2 同一 SQL 复查三列非空。

# 30. /lrt 前缀触发 LRT + P2 第二次物化复核（2026-11-27 01:10~01:16）

## 30.1 现象
- 用户反馈：改以 `/lrt` 前缀对话后"看起来触发了长程任务"，但对话界面停在「智能体回复已触发长程任务」，无其他界面变化，怀疑后台在跑。
- 复核对象：`agentskills-runtime-20261126-214611.log`（同实例未重启），新增交互在 01:10:30。

## 30.2 结论：符合开发预期（不是缺陷）
- **§29 根因得到验证**：01:10:30 的请求消息以 `/lrt ` 开头（`"role":"user","content":"/lrt 请使用长程任务技能…"`），`extractLrtGoal` 命中前缀。上一轮以「请使用长程任务技能…」开头（无前缀）未命中，本轮加前缀即命中——证明问题在**触发契约**，不是 P2 回归，也不是 bug。
- **路由完整**：`01:10:31.003 [WebMCPProtocol] 命中长程任务路由: goal=…`。
- **P2 第二次物化（关键增量）**：
  - `01:10:31.376 [AgentInstanceService] materialized instance=259cc38b-8466-546f-a770-b50e5c94bfeb def=4dfc6252… reason=lrt_submit`
  - `01:10:31.376 [LongTaskApiService] agent_instance materialized: taskId=4d2ba803… instance=259cc38b…`
  - **`materialized` 从 1 次增至 2 次**：这是 test1（u:acca5836）首次物化，与 21:50 demo（u:505cf909，instance=01012391…）互异；委派日志 `instance=259cc38b…` 出现 2 次且与物化 id 完全一致，再次验证 `deriveInstanceId(def,userId)` 确定性派生。
  - 无 `materialize failed/rejected/exception` 痕迹。
- **后台异步执行确凿**：`submitTask` → spawn 首回合 → 产物落盘 `skills/long-running-task/output/rounds/4d2ba803…/` 共 4 个文件（`00-回合进度与产物索引.md` 4.1KB / `01-检索原始证据台账.md` 11.3KB / `02-分析报告-黎曼猜想是否被AI证明.md` 13.6KB / `round-1.md` 3.6KB）；`01:15:51 [LongTaskApiService] 首回合已执行并触发验核`。

## 30.3 "界面停留在已触发回复"是设计如此（有源码依据）
- `long_task_api_service.cj:233` 注释：`spawn 异步：提交接口必须快速返回 taskId，不能等一整个回合跑完`；`:252-261` 响应体 `status=1, firstRoundTriggered=true` 立即回。
- `long_task_api_service.cj:240` 注释直言：`用户在 Web 端只会看到"提交成功 + 一条 step_start"，之后就没有下文了。`
- 日志佐证：`01:10:31.490 [WebMCPController] Real stream completed`，随后 chat 的 completion 流结束；`01:11:00 Events replay connection closed`；grep `host.event|step_start|progress_update|goal_achieved` 推送到该 SSE 会话的记录为 0。
- 进度产物走 `skills/long-running-task/output/rounds/` 文件 + `crontab_log`（经 `LrtTraceLog`，README §`/progress/:taskId`、`/trace` 接口），**不回写到聊天流**。所以"对话界面无变化 + 后台在跑"正是 fire-and-forget 语义，符合预期。
- 判定：**不是 bug**；若产品期望聊天窗内看到进度，属后续体验增强，非 P2 范围。

## 30.4 两个非 P2 问题（据实标注，不并入判定）
- `01:10:31.484 [LrtPluginClient] invoke 异常: The stream write error` + `插件规划失败（不阻断提交）`：L3 插件 host.db 桥接层写入问题（§26 已记录同类），源码 `:218-229` 明确规划失败不阻断提交，`01:10:31.490` 提交成功、后续首回合照常执行——不影响物化与 LRT 主链路。
- `01:15:51 [LrtHostExecutor] 插件验核触发失败: reason=invoke exception: The stream write error`：同一桥接层问题，验核走降级；首回合已执行标记仍正常打出。
- WebFetch 外网 TLS 握手失败（bing / arxiv）、HttpTool `Parameter 'method' is required`：外部依赖/既存问题。
- `Invalid utf8 byte sequence` 累计仍 3 条，**本轮未新增**；ERROR 中无 P2 改动文件相关。

## 30.5 判据覆盖增量与缺口
- 新增覆盖：§24.2「双用户各物化一行」——demo 与 test1 各 1 行、id 互异、与派生 id 一致（日志侧已能证明；DB 侧行数仍需查库确认）。
- 仍缺（日志无法证实，需查库）：幂等（重复提交行数恒 1）、软删复活、审计四元组 `agent_instance_id/delegation_id/actor_type` 的 DB 落值。
- **P2 闸口仍不单方面开**：核心物化已双用户实测通过，待 §24.2~24.4 查库项确认。

# 29. LRT 未触发根因分析（2026-11-27 00:55，test1 明示用 LRT 仍走普通 ReAct）

## 29.1 现象与取证
- 用户反馈：test1 帐号明示采用 lrt 长程任务技能执行任务，但"好像还是没有正确触发长程任务"。
- 取证：`logs/agentskills-runtime-20261126-214611.log` 00:42:34 第 17057 行 `completion/complete`（test1 u:acca5836，sessionId=adc2acdd）。提取的完整用户输入：
  > 「请使用长程任务技能，也就是lrt技能，先查询有关黎曼猜想被人工智能证明了的相关新闻，然后分析这些新闻的置信度…」
- 事实：本次 `materialized` 仍为 1（仅 21:50 demo 那次），`LongTaskApiService`/`submitTask`/`handleLongRunningTaskRoute` 执行日志为 0；agent 于 00:49:49 以 `AgentResponseStatus.Success` 普通 ReAct 完成（task bfeac89c），未走 LRT。

## 29.2 根因（有源码 + 日志双重确定依据，非猜测）
**根因 1（主因）：用户输入不符合路径 A 的显式前缀契约。**
- 源码 `WebMCPProtocol.cj:54`：`LRT_TRIGGER_PREFIXES = ["长程任务:", "长程任务：", "/lrt"]`；`:2181-2197 extractLrtGoal` 要求 `text.trimAscii()` 后 `startsWith(prefix)`，且注释明确「前缀必须在开头，句中出现'长程任务'四个字不算」。
- 调用点 `:2034`：`if (let Some(goal) <- extractLrtGoal(userMessage))` 才走 `handleLongRunningTaskRoute`。
- 用户这句话以「请使用…」开头，不以任何触发前缀开头 ⇒ `extractLrtGoal` 返回 None ⇒ 直接落入普通 ReAct（`agent.asyncChat`）。**这是设计如此（副作用强，触发权交用户），不是 P2 引入的 bug。**

**根因 2（次因）：路径 B（模型自然语言调 lrt 工具）本次未走通，且卡在 get_skill_content 超时。**
- 模型确实先尝试读技能文档：00:42:48 `Frontend tool invoked: get_skill_content with args: [(skillName, "long-running-task")]`，`tool_call pushed … timeoutMs=120000`。
- 但前端未回传结果：00:44:48 `tool_call timed out, toolName=get_skill_content`（120s 到时），`get_skill_content 是否返回内容` 检索为空 → 模型没拿到技能说明，也就没有据它去调用 `long-running-task` 工具；`Frontend tool invoked: long-running-task` 类调用全程为 0。
- 附带证据：completion 请求体内 `params.tools` 为空（前端工具是注册在 SSE 通道上的另一条链，不在这条 body 里），模型依赖 `get_skill_content`+`execute_skill` 路径，而前者超时打断了链路。

## 29.3 判定与建议
- **不是 P2 回归**：P2 五项改动与此完全无关；系统行为符合 `extractLrtGoal` 的既定契约。
- **是产品可用性问题**：用户口语化地说"使用长程任务技能/lrt 技能"，系统不认；只有严格前缀才认。且 fallback 路径 B 又被 `get_skill_content` 120s 超时卡死。
- **立即可用的正确用法**（告知用户复测）：消息以 `长程任务：` 或 `/lrt` 开头，例如 `长程任务：查询黎曼猜想…并分析置信度`。§26 demo 那次成功即因走了该前缀。
- **可选修复建议（待用户拍板，未改码）**：
  1. 扩 `LRT_TRIGGER_PREFIXES`：增加「请使用长程任务」「用长程任务」「lrt 技能」等开头变体（需评估误触发面，注释里刻意收窄是有考量的）。
  2. 单独排查 `get_skill_content` 前端工具 120s 超时（前端为何不回 tool-result），这会让所有"先读技能再执行"的链路都受影响，比 LRT 触发更普遍。
  3. 若走路径 B，考虑在模型 system prompt 里强化"长程任务技能 → 直接调 long-running-task 工具"，而非依赖 get_skill_content 二跳。



## 28.1 取证源与用户疑问
- 用户 00:37 反馈：又与智能体进行一轮对话，并登录 test1 用户与智能体对话，问「是否足够覆盖判据」。
- 取证源：`agentskills-runtime-20261126-214611.log`（同一实例，21:46 启动未重启），尾部到 00:37:48。

## 28.2 本轮确有真实双用户交互（区别于 §27 空轮次）
- 两次新 `completion/complete`：00:19:31（sessionId=fb54ed41…，demo u:505cf909）、00:31:02（sessionId=adc2acdd…，test1 u:acca5836）；全量 userId 分布 demo 39 次 / test1 9 次，test1 有 `Token set for session: u:acca5836…`。
- **会话隔离符合预期（关键）**：`SSEEventBridge 已初始化/已清理` 严格按 sessionId 分槽——demo 全程 fb54ed41（00:19:33 初始化 → 00:26:25 清理），test1 全程 adc2acdd（00:31:03 初始化 → 00:35:01 清理），两者不交叉、无串号、无复用对方槽；`AgentPersistenceEventHandler updated task … status=2` + `检查点已保存` + `session checkpoint saved` 成对落盘。
- **双用户实例派生互异**：00:30:36 `[DelegationService] issued delegation=c0d48c2e… instance=259cc38b…`（test1），与 demo 的 `instance=01012391…` 不同 → `deriveInstanceId(def,userId)` 按用户派生，符合 REQ-5 身份隔离（委托态）。
- **无新 P2/P1 回归错误**：新增 4 条 ERROR 全是 `WebFetchTool` 外网检索失败（bing/duckduckgo 搜索淮海战役/深圳展会），与 §26 的 utf8 错误（仍 3 条、未新增）同属非 P2 问题；本轮无登出撤销请求。

## 28.3 判据覆盖评估（回答用户「是否足够」）
**本轮覆盖到的：**
- P0/P1 会话隔离（双用户、双 sessionId、SSE 分槽、checkpoint 分区）——**充分**。
- 委托签发实例派生互异——**覆盖**。

**本轮未覆盖、仍不能判通过的（关键，不因"对话正常"而放过）：**
- **P2-T19/T20 物化**：两轮 `completion/complete` 均为**普通 ReAct 聊天**（00:19 demo 问淮海战役、00:31 test1 问深圳展会），`NR>=13292` 段 grep `materialized|LongTaskApiService|handleLongRunningTaskRoute` = **0**，未提交 LRT → 不触发物化属设计预期，但也意味着 §24.2 的「双用户各自干活各有一条实例行、幂等、软删复活」**本轮没测到**。至今物化实证仅 §26 那 1 次（demo，21:50:39）。
- **P2-T21 审计四元组 DB 落值**：仍无查库证据。
- **P1 登出撤销跨用户**：本轮无登出，仍靠 §25 的 09:22 旧证据。

## 28.4 判定与下一步
- 双用户对话场景本身**符合开发预期、无回归**；但它与 P2 判据正交——普通聊天按设计不物化，故**不足以覆盖 P2 闸口**。
- 要闭 P2 闸口仍需：① 让 demo 与 test1 **各提交一次 LRT 任务**（消息带「长程任务：」前缀），查 `agent_instance` 确认各 1 行、id=派生值、creator=人类、reason=lrt_submit；② 重复提交验证幂等；③ 查 `operate_log` 四元组。查库 SQL 已可在 §24.2~24.3 基础上给出。



## 27.1 取证源与现象
- 用户 2026-11-27 00:14 反馈「测试了最新版本应用，请复核日志是否符合预期」。
- 取证源：仍是 `agentskills-runtime-20261126-214611.log`（同一实例，21:46 启动未重启），体积由上一轮 740KB 增至 1.6MB，尾部到 00:15:02。

## 27.2 复核结论：本轮日志**没有可判定的新测试动作**
- **无新用户交互**：22:00 之后 `completion/complete` / `tools/register` / `tools/call` / `tool-result` / `WebMCP request body` / `AgentPersistenceEventHandler` / `CheckpointManager 检查点` 计数**全部为 0**。全天最后一次实质交互停在 21:50:01 的 `completion/complete`（即上一轮 §26 已复核的那次 LRT 任务），未产生新任务。
- **增量全是后台定时刷屏**：新增约 7500 行中 `ChannelRegistry.load` 3933、`ChannelProbe.probeHealthAll`（跳过未配置密钥通道）2508、`PluginDiscoveryService` 1755，另有每小时 `EvaluationExecutor`/`EvaluationEngine`（Evaluated 0 agents）、`SyncScanJob` 周期扫描、`MetricsReportHandler`、`HealthCheckHandler`。这些是空闲期守护任务，非功能测试。
- **唯一非后台事件**：22:07:20 `Events replay connection closed` + 22:07:24 `Events replay connection established: sessionId=fb54ed41…, lastEventId=0` —— 前端 SSE 断线重连（reconnectable），属正常心跳恢复，不是新任务，也未触发物化/审计。
- **关键计数与上轮一致、无回归**：`materialized` 仍 1 次（21:50:39 那条）、`Invalid utf8` 仍 3 次（21:50:48）、委托签发/登出撤销仍 0、userId 仅 u:505cf909 一个、ERROR 仍 9 条且时间戳全在 21:50~21:59。**没有任何新的 P2 或 P1 行为可复核。**

## 27.3 判定与建议
- 本轮**不产生新的符合/不符合预期结论**——不是失败，是日志侧无测试输入。上一轮 §26 的判定（P2 物化实测通过、闸口待查库）继续有效。
- 需向用户确认：若确实做了新测试，可能打到了别的实例/端口（本次 runtime 未重启，仍是 21:46 实例）或请求未到达本日志文件；请提供测试时间点或对应日志文件，再复核。



## 26.1 背景与取证源
- 用户 2026-11-26 晚反馈：重编最新版、明确指定用长程任务技能完成一次工作（淮海战役语文试题检索+独立解答），要求复核是否符预期。
- 取证源：`apps/agentskills-runtime/logs/agentskills-runtime-20261126-214611.log`（21:46:11 启动 ~ 22:16:51）。AI 只读日志，未编译未实测。

## 26.2 P2 物化路径：已实际触发，参数全部符合预期（关键结论）
- **T-20 触发点生效**：21:50:39.728 `[AgentInstanceService] materialized instance=01012391-160d-5ffc-8b0a-18d337a0d19b def=4dfc6252-97ed-4f90-9518-617461ac11af reason=lrt_submit`，紧接 `[LongTaskApiService] agent_instance materialized: taskId=ae6424fc-53cd-440e-9ce7-269fd67a7580 instance=01012391…`。
  - `reason=lrt_submit` 符合设计；instance id 与 P1 委托签发的 `instance=01012391…` **完全一致** → 证明 `DelegationIdUtil.deriveInstanceId(def,userId)` 确定性派生，物化与委托指向同一实例（design §3.2）。
  - 全程仅 1 次物化（grep `materialized` = 1），本次只有 1 个 LRT 任务提交 → 数量吻合。
- **触发链完整**：`completion/complete`(21:50:01) → LRT goal 识别 → submitTask 建根任务 ae6424fc → 物化 → `host.db` 插件读写 agent_tasks（whitelist/owner 谓词 `creator=505cf909 OR owner_user_id…` 正常）→ `首回合已执行并触发验核`(21:59:23)。编排层全程未报错。
- 结论：**§24.2 中「干活用户提交 LRT 后物化发生、reason/id/def 正确」一项，本轮日志已实证通过**；幂等（重复提交行数恒 1）与软删复活仍需查库确认。

## 26.3 本轮范围说明（非缺陷，据实标注）
- 本次为**单用户**（仅 u:505cf909 demo 超管）提交 LRT，无第二次任务提交、无登出、无委托签发日志 → 幂等、软删复活、审计四元组 DB 落值、跨用户隔离本轮日志均无法证实（非失败，是场景未覆盖）。
- `sidSource=fallback, strict=false` WARN 仍在 initialize/未认证阶段出现，符合兼容期预期（同 §25.2）。

## 26.4 LRT 执行链路的 utf8 错误：与 P2 改动无关，但需单独关注
- 21:50:48 `CordisHostServices][host.db] db error: Invalid utf8 byte sequence`，发生在 `UPDATE agent_tasks SET payload=?`，payload 为含中文的 goal 文本（`任务目标：查找…淮海战役…`）。全日志 3 次（同一错误+包装），历史三份日志均为 0 → 本轮新暴露。
- 归属判定：该错误在 **L3 插件 host.db 桥接层写 `agent_tasks.payload`** 时产生（ CordisHostServices），**不在 P2 改动的 5 个文件内**（T-19 DAO/Service、T-20 submitTask 仅在建任务后加物化调用，不碰 payload 序列化；T-21 审计）。故不计入 P2 失败。
- 后续影响：21:59:23 `LrtPluginClient invoke 异常: The stream write error` + `LrtHostExecutor 插件验核触发失败`，根因链含外网 TLS 写超时（`WebFetchTool`/`[MainAgent]` 多次 TLS handshake/timeout，bing 检索失败）——属外部网络 + 插件桥接编码问题，非 P2 回归。
- 建议：单独立项排查 host.db 参数序列化对中文/特殊字符（如弯引号「"」）的 utf8 处理；本次不并入 P2 闸口判定。

## 26.5 判定
- **P2 核心成果（惰性物化）本轮实测通过**：T-20 触发、T-19 幂等 upsert 落库（日志侧参数与派生 id 全对），编译启动正常，无 P2 引入的致命错误。
- 幂等/软删复活/审计四元组 DB 落值仍需查库（§24.2 后两项、§24.3）；P2 闸口可在查库确认后开。
- utf8/验核失败另立问题单，不阻塞 P2 判定。



## 25.1 背景与取证源
- 用户 2026-11-26 反馈：重编并运行最新版程序，用两个浏览器 + 两个帐号同时测试「最新功能一切正常」，要求复核 runtime 日志是否符合开发预期。
- 取证源：`apps/agentskills-runtime/logs/agentskills-runtime-20261126-021528.log`（02:15:28 启动 ~ 09:57:32，跨 9:20/9:56 两轮双用户操作）。AI 只读日志，未编译未实测。

## 25.2 符合预期的部分（日志有直接证据）
- **编译/启动成功**：新实例正常启动（日志持续写入至 09:57）；插件 loaded=10 failed=0 skipped=4、plugin routes success=3 failed=0 → P2 的 5 个 .cj 改动未引入启动期致命错误。
- **P1 委托签发互异、双用户身份独立**：4 次 `DelegationService issued`，delegation id 各不相同（d5989885…/0ba52818…/8fb8c4d4…/6850eec6…）；绑定人类 u:505cf909（demo 超管）/ u:acca5836（test1）两个不同 userId，符合 REQ-5。
- **会话隔离双键正常**：`completion/complete` 仅出现两组 sessionId（58e89147… / f396ee2a…）且与两个人类身份分槽对应；`SSEEventBridge 已初始化/已清理 sessionId=…, requestId=…` 正常配对（130002、216563、358600、361911），无跨用户串号、无 `MISSING_SESSION_ID`/空 sid 断言。
- **会话键兜底符合兼容期设计**：`会话隔离键缺失，已兜底: sidSource=fallback, strict=false` 全部出现在 `initialize` 握手/未认证 public 路由阶段（此时尚无 sid），`tools/register` 请求已带 `params.sessionId`。严格模式默认关 + WARN 属预期，非缺陷。
- **登出撤销生效**：09:22:00 `[TokenManager] Token removed for session: u:acca5836…` + `DelegationService invalidated delegations for human user, rows=2`；紧接着另一用户 u:505cf909 仍持有效 token 继续请求 → 符合 §18/P1「一家登出不影响另一家」。
- **工具注册/操作闭环正常**：全天 33 次 `tools/register`、4 次 `completion/complete`；`Registered frontend tool` + `Synced frontend tool to Agent ToolManager` 成组；`AgentPersistenceEventHandler updated task … status=2 (completed)` 4 次、`CheckpointManager 检查点已保存` + `WebMCPProtocol stream: session checkpoint saved` 成对落盘 → 会话历史分区写入未报错。
- **日志脱敏合规**：`accessToken received, len=…, fingerprint=…`；未见明文 token/完整 userId 写入日志（userId 仅出现在鉴权中间态 INFO，属既有行为，非本轮改动）。

## 25.3 本轮日志无法证实 / 未被触发的部分（据实标注，不冒充通过）
- **P2-T19/T20 物化路径本轮未被触发**：全天 grep `materialized` / `insert into agent_instance` / `[LongTaskApiService]` 均无命中。日志中 4 次 task completed 均为 `Agent 'MainAgent' completed` 的**普通 ReAct 聊天任务**（用户消息为「我是管理员 demo 帐号，可以聊天吗？」「淮海战役语文试题」等），**未走 LRT `submitTask`**（`extractLrtGoal`/`handleLongRunningTaskRoute` 仅出现在 system prompt 文本里，非执行日志）。委托日志中的 `instance=01012391…/259cc38b…` 是 P1 `DelegationIdUtil.deriveInstanceId` 派生值（写 claim），**不是 P2 物化落库证据**。
  - 结论：本轮「一切正常」验证的是 P0/P1 会话隔离 + 委托 + 审计链（creator=人类）未因 P2 改动回归；**§24.2 的物化验收（只干活用户有行、幂等、软删复活、派生 id）本轮测试场景未覆盖**，仍需按 §24.2 查库实测。
- **P2-T21 审计四元组的 DB 落值日志不可见**：`recordLog` 走 `ORM.executor().insertOperateLog` 不打逐行日志，日志无法证明 `agent_instance_id/delegation_id/actor_type` 三列已写对。需按 §24.3 查库。
- **非功能性噪声（与本次功能无关，不影响判定）**：启动期 RetryManager 对 test-generator 3 个 agent 文件重试失败（syncAll total:115 success:61 failed:3）；WebFetch/HttpTool 多次 TLS 握手失败（weather.com.cn/wttr.in/bing/baidu/21cnjy，外网可达性问题）；TieredMemory.search shortMemory failed（embedding 未配置）；ChannelService.listChannels 两次 connection 失败（探活）。均为既有外部依赖/配置问题，非 P2 改动引入。

## 25.4 判定
- P0/P1 链路：本轮双用户实测 + 日志复核**符合开发预期**，无回归。
- P2 编码：编译通过（启动成功）为已确认；**物化与审计四元组的运行时正确性本轮日志不足以判定**，闸口暂不开，待按 §24.2~24.3 查库实测后再定。

## 24.1 前置

- [ ] 人工独立 cmd `cjpm build` 回传日志（AI 未编译）；如有报错按日志逐条修（先确认行号在当前磁盘仍存在）
- [ ] P1 闸口的 shared/cron/AIP 三项人工实测项（§22.2）另择时补测，不构成本组编译阻塞

## 24.2 物化（T-19/T-20）

- [ ] 只聊天用户：`select count(*) from agent_instance where owner_user_id='<人类id>'` = 0（纯聊天不触发物化）
- [ ] 干活用户：提交一个 LRT 任务后同上查询 = 1，且 `id` = `UUID.sha1('<defId>|<userId>')` 派生值、`materialized_reason='lrt_submit'`、`creator` = 人类 id
- [ ] 幂等：同一 (def, 人类) 再提交 N 个任务，行数恒 1，`last_active_at`/`materialized_reason` 刷新而非新增行
- [ ] 软删除复活：手动把该行 `deleted_at` 置非 null 后再提交，行被复用且 `deleted_at` 回 null、status='active'

## 24.3 审计四元组（T-21）

- [ ] 委托态 HTTP 请求（agent 代操作）后查 `operate_log`：`creator` = 人类 id、`agent_instance_id` = 派生实例 id、`delegation_id` = 本次委托、`actor_type='agent_instance'` 四列齐全
- [ ] 人类自身普通请求：前三列写 NULL（老 token 无 claim），`creator` = 人类 id，既有列表页行为不变
- [ ] 按 `delegation_id` 圈选：`select * from operate_log where delegation_id='<dlg>'` 能检出该委托期完整动作链（REQ-6.3）
- [ ] 插件/MCP 链路（无 HTTP locals）：`recordPluginLog`/`recordMcpCallLog` 三列 NULL，`actor_type` 仍按 userType 写入 params JSON（既有行为不变）

## 24.4 归属口径（T-22/T-23）

- [ ] `PermissionUtils.hasOwnerUserColumn` 清单**未**加入 operate_log（T-22 作废），行级权限查询无 `invalid input syntax` 报错
- [ ] LRT 产物表 creator 保持双身份语义（agent 帐号）、owner_user_id = 人类（agent-user-dual-identity FR-2 既有行为未变）

## 24.5 闸口判定

- 24.2~24.4 全部通过 + 编译无错 → P2 闸口可开，进入 P3；任一项失败按日志/查库逐条修。
---

# 39. P3 能力交集编码落盘 + T-30 验证清单（2026-12-01~12-03，AI 侧静态，**未编译、未实测**）

> 本轮性质：P3 五个任务（T-25/T-26/T-27/T-28/T-29）+ 前置 T-31 全部编码落盘，
> 并**实际执行了 T-31 迁移脚本**（DML 已落库、已查库自检）。
> **代码未编译**（工程红线：AI 不跑 `cjpm build`），**未做任何运行时实测**。
> §39.5 是待人工执行的 T-30 验证清单。

## 39.1 本轮改动清单（13 个代码文件 + 2 个配置文件）

**新增 5 个**

| 文件 | 规模 | 职责 |
|---|---|---|
| `src/app/services/uctoo/EffectivePermissionResolver.cj` | 482 行 | T-25/T-26 核心：能力交集求交 + DENY_LIST + 60s 缓存 + 双触发失效入口 + 路由→表名映射 |
| `src/app/services/uctoo/AgentToolPermissionGate.cj` | ~165 行 | T-28 工具级闸门，实现 `AgentCapabilityProvider`；复用 `TokenManager` 解析委托三元组 |
| `src/app/services/uctoo/AgentCapabilityCacheInvalidator.cj` | ~82 行 | 缓存失效推导集中点（角色变更 / 能力编辑 → 反查受影响用户） |
| `src/tool/agent_capability_provider.cj` | 36 行 | T-28 依赖注入接口（打破 `magic.tool` → `magic.app` 反向依赖） |
| `sql/incremental/20261121_agent_capability_migrate.sql` | — | T-31 幂等归一化 DML + 三段自检 SQL |

**修改 8 个**

| 文件 | 改动点 |
|---|---|
| `src/app/middlewares/auth/RequirePermissionMiddleware.cj` | T-27：新增 `effectivePermissionResolver: Option<...>` 构造参数（默认 `None` 兼容旧装配）；`handle()` 内追加 `checkAgentInstanceIntersection`，拒绝返 `errno 40303` |
| `src/tool/tool_dispatcher.cj` | T-28：新增 `agentCapabilityProvider` 构造参数（第 4 参，默认 `None`）；`dispatchInternal` 插入「1.5」交集判定；`getAvailableTools` 同步过滤（口径一致） |
| `src/app/main.cj` | 组合根装配：创建唯一 `_effectivePermissionResolver` 实例 → 注入中间件 + 注入 `AgentToolPermissionGate`；HTTPS 分支 init 补初始化 |
| `src/config/config.cj` | T-29：新增 `public static func parseBoolEnv(name, fallback): Bool` |
| `src/app/services/uctoo/UserHasRolesService.cj` | 角色关联变更后失效缓存；新增 `findByRoleId` |
| `src/app/services/uctoo/RoleHasPermissionService.cj` | 角色授权变更后按 roleId 反查受影响用户并失效缓存 |
| `src/app/services/uctoo/AgentsService.cj` | agent 能力编辑（`agents.permissions`）后失效该 def 的缓存 |
| `src/app/dao/uctoo/UserHasRolesDAO.cj` | 定制区新增 `findUserHasRolesByRoleId(roleId)` |

**配置 2 个**：`.env`（备份 `.env.backup-p3-20261203-175822`）、`.env.example` —— 追加
`AGENT_PERMISSION_INTERSECTION_ENFORCE=false` + shadow mode 语义说明。

## 39.2 关键设计决策与实测依据

### 39.2.1 design §4.5 初稿映射假设被实测证伪（本轮最重要的发现）

初稿假设：存量声明 `database.uctoo.<table>:<action>` → 三段式 `uctoo:<table>:<action>`。
**实测证伪三点**：

1. 库内 `permissions` 表**不存在任何** `uctoo:<table>:<action>` 形态权限名
   （`uctoo:` 前缀只有 i18 / lang / permissions / uctoo_role / uctoo_user 五个模块的按钮权限）；
2. RBAC 侧真实存在的是**纯表名权限**（type=1），库内 110 条 `database.*`；
   13 项存量声明的 resource **100% 命中**；
3. RBAC 侧**没有**表级 `:read/:write/:execute` 粒度 —— action 维度由 type=3 的
   API 路由权限（`/api/v1/uctoo/entity/add` 等）承载。

**量化后果（已实测验证）**：若照初稿迁移，6 个 agent 中 **5 个**的声明精确命中数为 **0**，
MainAgent 仅剩 `database.uctoo.agent_skills` **1 项** ⇒ P3 enforce 一开，存量 agent 被近乎全量拒绝。

**采用的实际语义**：**resource 即 RBAC 权限名，action 为标注维度** ——
agent 声明 `database.uctoo.agents:read` 与人类被授予 `database.uctoo.agents` 视为同一能力。
（design.md §4.5.1 已同步勘误）

### 39.2.2 RBAC 侧「无前缀继承」是硬事实

`PermissionsDAO.findPermissionsByNames`（`:464-469`）是 `IN (...)` 精确匹配；
`PermissionsService.collectPermissionWithParents` 是**子 → 父**方向，不是父 → 子。
⇒ 授权 `database.uctoo` **不会**放行 `database.uctoo.agents`。
`EffectivePermissionResolver.rbacGrants` 已按此实现（精确 + `*` + 尾缀 `*` 通配，无前缀猜测）。

### 39.2.3 复用既有基础设施，而非另建映射表

| 既有资产 | 位置 | 本轮用法 |
|---|---|---|
| `ToolPermissionRegistry` | `src/tool/tool_permission.cj:247` | 工具是否已注册 → 决定能否映射为 `tool:<name>` |
| `PermissionChecker` | `magic.tool` | 工具级第一道闸（人类 RBAC），本轮在其**之上**叠加交集判定 |
| `ToolDispatcher.dispatchInternal` | `src/tool/tool_dispatcher.cj:105` | 工具执行的统一入口，在 permissionChecker 之后插入「1.5」 |
| `OperateLogService.resolveDelegationTuple` | `src/app/services/uctoo/OperateLogService.cj:933` | 委托三元组解析（P2-T21 已实证），本轮工具闸门**逐字复用同语义** |
| `DelegationService` 缓存范式 | `src/app/utils/auth/DelegationService.cj` | `HashMap` + `Mutex` + TTL 毫秒 + `HashMap.add` 同 key 覆盖（生产验证过） |

### 39.2.4 包依赖红线 ⇒ 必须走接口注入

`magic.tool` **不得**直接依赖 `magic.app.services.uctoo`
（`ToolDispatcher` 既有注释明确；cjpm 编译期报包循环依赖，见 test-report §12）。
⇒ 接口 `AgentCapabilityProvider` 声明在 `magic.tool`，实现在 `magic.app.services.uctoo`，
由组合根（`main.cj`）注入。与既有 `PermissionProvider` 同构。

### 39.2.5 shadow 开关读的是**进程环境**，不是 `.env` 文件

`Config.parseBoolEnv` → `magic.utils.getEnv` → 读进程环境变量；
`.env` 由 `main()` 首行 `AppConfig.env.load(...)`（`main.cj:1176-1178`）一次性载入进程环境。
⇒ **改 `.env` 须重启才生效**（与 `LLM_CHANNEL_AUTO_SWITCH` 的既有语义一致，已写进 `parseBoolEnv` 注释）。

### 39.2.6 判定顺序（短路）

```
deny_list → agent_not_declared → rbac_missing / intersection → 放行
```

日志 `denied_by` 取值：`deny_list` / `agent_not_declared` / `rbac_missing` / `intersection` /
`no_permission_mapping`；shadow 模式下追加 `(shadow)` 后缀。

## 39.3 T-31 存量迁移：**脚本已实际执行**（DML 已落库）

### 39.3.1 脚本形态

`sql/incremental/20261121_agent_capability_migrate.sql`：
头部大段注释说明「映射规则与 design §4.5 初稿不同」及三条实测证伪；
主体是一条**幂等归一化 UPDATE**（`WITH decl / resolved / normalized / changed / rebuilt` 五段 CTE），
逐项判定「resource 与 RBAC 侧表名权限不等值」的声明并改写；
**解析失败的原样保留**（fail-closed，不静默放行）；尾部三段注释式自检 SQL。

### 39.3.2 执行与自检结果（只读查询回传）

| 自检项 | 结果 |
|---|---|
| 3.1 形态分布 | 全部为「RBAC 权限名 + 冒号 + action」两段形态 |
| 3.2 完整率 | `total_decl=13` / `mapped_decl=13`（**100%**） |
| 3.3 非法形态声明 | `n=0` |
| 未映射声明数 | `n=0` |

### 39.3.3 数据完好性（迁移前后无变化）

| 表 | 行数 |
|---|---|
| `agents`（未软删） | 6 |
| `permissions` | 441 |
| `role_has_permission` | 54 |

### 39.3.4 据实标注

- 本次迁移是**校验型**的：存量 13 项声明已合规，**0 行被改写**（幂等 UPDATE 命中 0 行）。
  这与「预期有改写」不矛盾 —— 结论是存量数据本来就符合修订后的映射规则。
- **`loaddbinfo` 尚未执行**（需人工）：本次迁移**未改表结构**，只改数据，
  故 loaddbinfo 的必要性仅在于让 `agents` 表的列元数据保持同步（影响有限），
  但为口径一致仍建议人工执行一次。
- 库内实测数据（供人工复核用，只读）：
  - `agents.permissions` 列是 **json 类型**（非 text），PO 里落为 json 数组字符串；
  - 6 个 agent 共 **13 项去重声明**，**100% 是冒号两段式**；
  - `agent_skills.permissions` 是 varchar 且**无数据**；
  - `role_has_permission.permission_name` 是 **text**（不 join permissions 表），54 行 55 个去重权限名；
  - `uctoo_role.deleted_at` 与 `role_has_permission.deleted_at` 存的是**空串**而非 NULL
    ⇒ join 过滤必须去掉该条件，否则结果为空；
  - `agents` 表**无专属 API 权限**（`/api/v1/uctoo/agents%` 在 permissions 表 0 条），
    crudweb 通用 CRUD 走 `/api/v1/uctoo/entity/*`（8 条 type=3 权限，注册用户全被授予）
    ⇒ 路由→表名映射**不能**靠 permissions 表反查，只能按路由段直接取表名。

## 39.4 静态自查（本轮修掉的编译级问题）

工程红线要求「改完做同族全域 grep」。本轮自查发现并修复 **4 个会直接导致编译失败的问题**：

| # | 问题 | 位置 | 修法 |
|---|---|---|---|
| 1 | **同名类歧义**：`f_orm.*` 传递引入 `f_config.Config`，与 `magic.config.Config` 同名 ⇒ 裸名 `Config.` 会报 `ambiguous use of 'Config'`。同包 `magic.app.services.uctoo` 内 3 个文件 `import f_orm.*`（AgentsService / UserHasRolesService / RoleHasPermissionService） | `AgentToolPermissionGate.cj:84,158`、`RequirePermissionMiddleware.cj:183` | 统一改 `import magic.config.{Config as AppConfig}` + `AppConfig.`（项目既有先例：`CosConfig.cj` / `MailConfig.cj` / `OperateLogService.cj:10`） |
| 2 | **`private let` 未在所有 init 路径初始化**：`Application` 有两个独立 init 分支（HTTP / HTTPS），HTTPS 分支**未**初始化 `_effectivePermissionResolver`，但其 `setupMiddlewares()` 会用 | `main.cj` HTTPS init | 抽出 `private static func createEffectivePermissionResolver()`，两个分支共用；HTTP 分支的 `EffectivePermissionResolver(...)` 直写也改为调该工厂 |
| 3 | **跨包类型未导入**：`AgentCapabilityCacheInvalidator` 用了 `UserHasRolesPO`（在 `magic.app.models.uctoo`）但无 import | `AgentCapabilityCacheInvalidator.cj` | 补 `import magic.app.models.uctoo.UserHasRolesPO` |
| 4 | `Config.parseBoolEnv` 缺「读的是进程环境 / 改 .env 须重启」的说明 | `config.cj` | 补完整文档注释 |

另修正：中间件包 `magic.app.middlewares.auth` 已核查**无** `import f_orm.*`（无歧义风险），
但仍统一改用 `AppConfig` 别名以防御同包后续新增 import。

### 39.4.1 本轮核对的 API 依据（红线：查不到即停）

| API | 依据位置 |
|---|---|
| `TokenManager.getInstance()` / `getToken()` / `TokenInfo.accessToken` / `isValid()` | `src/tool/token_manager.cj:49,60,13,34` |
| `ToolPermissionRegistry.getPermission(toolName): ?ToolPermission` | `src/tool/tool_permission.cj:247` |
| `JWTUtil.verifyToken(token): Option<JWTPayload>` | `src/app/utils/auth/JWTUtil.cj:135` |
| `JWTPayload.userId / delegationId / instanceId / actorType` | `src/app/utils/auth/JWTUtil.cj:236,241,242,244` |
| `APIResult<T>` 有 `success` + `data: ?T`（**不是元组**） | `src/app/core/response/` |
| `JsonValue.parse` + `JsonUtils.asJsonArray` + `arr.getItems()` + `JsonUtils.toString` | `src/jsonable/json_utils.cj`（同 `LlmRouteRuleController:850` 用法） |
| `HashMap.add` 同 key 覆盖 / `HashMap.remove(key)` / `for ((k,v) in map)` 迭代 | `DelegationService`（生产验证）/ `CacheManager.cj:311` |
| `String.size`（**无** `getLength()`）、`String.indexOf` 返回 `Option<Int64>` | 标准库；仓颉无 `getOrThrow` 先例，故用 `match` |
| `toLower()` 需 `import std.unicode.UnicodeStringExtension`；`toAsciiLower()` 是 String 内置成员 | 标准库（ASCII 场景优先用内置版） |
| `LogUtils.warn(msg)` / `LogUtils.info(name, msg)` 双参数形式均存在 | `src/log/log_utils.cj` |

### 39.4.2 明确的已知缺口（据实标注，不掩盖）

- `JsonUtils.parseStringArray` **不存在**（初稿误用）→ 已改 `JsonValue.parse` 路径。
- `jsonArrayToStringArray` 是 `DataMapper` 的 **private** 方法，不可跨类调用 → 未用。
- `AgentsService.getById` / `AgentInstanceService.getById` 返回 `APIResult<T>` → 已按 `success`+`data` 改写。
- `updateRoleHasPermissionStatus` 返回 `Bool`（非 Int64）→ 已按 Bool 处理。

## 39.5 T-30 验证清单（**待人工执行**，可执行判据）

### 39.5.0 前置

- [ ] **人工独立 cmd `cjpm build` 回传日志**（AI 未编译）。本轮改动 13 个文件，其中
      `EffectivePermissionResolver.cj` / `AgentToolPermissionGate.cj` / `AgentCapabilityCacheInvalidator.cj`
      为**新增**，若报错优先看这三个文件。
- [ ] 若报错是 `ambiguous use of 'Config'` —— 说明还有**漏改的裸名 `Config.`**，
      全仓搜 `Config.parseBoolEnv` / `Config.jwtSecret` 定位（见 §39.4 第 1 条）。
- [ ] 若报错是「属性未初始化 / 未完成初始化」—— 检查 `main.cj` 两个 init 是否都调了
      `Application.createEffectivePermissionResolver()`（见 §39.4 第 2 条）。
- [ ] `loaddbinfo`（T-31 后建议执行一次，尽管本次未改表结构）。
- [ ] 重启 runtime（`.env` 的 shadow 开关在启动时载入，改 `.env` 必须重启）。

### 39.5.1 零回归（**最高优先级 —— 不过此项则 P3 全部作废**）

- [ ] **人类管理员**用 web-admin 正常操作：`config` 表增删改查、`entity` 通用 CRUD、
      用户/角色/权限管理 —— **零 403**（`errno 40303` 出现次数 = 0）。
- [ ] **人类管理员**调用工具（聊天里让 agent 用 file/http 工具）—— 零「Tool denied by capability intersection」。
- [ ] **agent_service 主体**（`instantiation_policy=shared` 的系统级 agent）路径 —— 零 403。
- [ ] **老 token**（不带 `ins`/`dlg`/`def`/`aty` claim）访问 —— 行为与接入前一致。
- [ ] **cron / LRT 链路** —— 无 403/401 异常。
- [ ] **AIP 互联端点** —— 无 403/401 异常。
- [ ] web-admin 前端 —— **本工程范围内零改动**：委托 token 不下发、SSE 键不变。
      `git status --short -- apps/web-admin` 中的 config/entity 组件改动（含新增 `src/utils/config-form.ts`）
      属 system-config-sync-v1 的正确测试改动，不计入本项、不要求回退。

### 39.5.2 shadow 模式观察（`AGENT_PERMISSION_INTERSECTION_ENFORCE=false`，**当前默认**）

- [ ] 启动后日志出现 `AGENT_PERMISSION_INTERSECTION_ENFORCE` 相关判定记录；
      `grep "denied_by=.*(shadow)" logs/*.log` 有命中或明确 0 命中（两种都算通过，
      取决于存量 agent 是否真的访问了受限资源）。
- [ ] **shadow 下 `errno 40303` 出现次数必须为 0**（shadow 只记日志不拦截）。
- [ ] 日志格式抽样（每类至少一条）：
      - `[EffectivePermissionResolver] denied_by=deny_list user=… def=… required=…`
      - `[EffectivePermissionResolver] denied_by=agent_not_declared …`
      - `[EffectivePermissionResolver] denied_by=rbac_missing …`
      - `[EffectivePermissionResolver] denied_by=intersection …`
      - `[RequirePermissionMiddleware] denied_by=…(shadow) user=… def=… required=…`
      - `[AgentToolPermissionGate] denied_by=…(shadow) tool=… required=…`
- [ ] `required=` 取值形态核对：路由级应形如 `database.uctoo.<table>:read|write|execute`
      （**不是**初稿假设的 `uctoo:<table>:<action>`）；工具级应形如 `tool:<name>`。
- [ ] **shadow 期一周**统计：`denied_by=intersection` 涉及的权限名清单 → 据此补映射表
      → 才可进入 enforce（design §4.5 第 4 步）。

### 39.5.3 enforce 后三类越权 403（`AGENT_PERMISSION_INTERSECTION_ENFORCE=true`，**需重启**）

前置：先备份 `.env`，改开关为 `true`，重启 runtime。

| # | 用例 | 操作 | 期望判据 |
|---|---|---|---|
| E1 | **能力未声明** | 用一个 `agents.permissions` 里**不含**目标表的 agent，走该表路由（如 `POST /api/v1/uctoo/entity/add` 作用于未声明表） | HTTP 403 + `errno=40303`；日志 `denied_by=agent_not_declared` |
| E2 | **人类无授权** | 人类用户本身没有该表权限，但 agent 声明了 → 求交为空 | HTTP 403 + `errno=40303`；日志 `denied_by=rbac_missing` 或 `intersection` |
| E3 | **工具级越权** | agent 声明里没有目标工具，但请求触发该工具 | 工具响应含 `Tool denied by capability intersection: <tool>`；日志 `[AgentToolPermissionGate] denied_by=… tool=… required=tool:<name>` |
| E4 | **映射不到工具** | 调用 `ToolPermissionRegistry` 未注册的工具 | 同上；日志 `denied_by=no_permission_mapping`（fail-closed） |

### 39.5.4 角色变更 → 缓存失效

- [ ] 场景：agent 声明了 `database.uctoo.agents`；人类 A 有该权限 → 放行。
- [ ] 操作：**移除** A 的该角色授权（`role_has_permission` 增删，或 `user_has_roles` 解绑），
      **不重启**。
- [ ] 期望：**≤60s 内**（设计上是立即失效，实测允许一个 TTL 窗口）该 agent 的对应请求转为 403
      + `denied_by=rbac_missing`/`intersection`。
- [ ] 日志应出现 `[EffectivePermissionResolver] cache invalidated by user=…` 或
      `[AgentCapabilityCacheInvalidator] role auth changed roleId=… invalidated N user(s)`。
- [ ] 反向：重新授权后同样 ≤60s 内恢复放行。

### 39.5.5 agent 能力编辑 → 缓存失效

- [ ] 操作：在 web-admin 的 agent 定义里改 `permissions`（增删一项能力），**不重启**。
- [ ] 期望：≤60s 内生效；日志出现
      `[EffectivePermissionResolver] cache invalidated by def=…`。
- [ ] 期望：新增能力后原本 403 的请求转放行；删除能力后原本放行的转 403。

### 39.5.6 DENY_LIST 硬拒绝

- [ ] 期望：命中 DENY_LIST 的请求 **无论 enforce 开关如何**，
      日志均为 `denied_by=deny_list`（shadow 期带 `(shadow)` 后缀）。
- [ ] DENY_LIST 覆盖项：`user:password`（改密码）、`user:authorization`（授权）、
      `user:delete`（删帐号）、`payment`（支付）、`system:config:write`（系统配置写入）、
      `permissions:write`（权限表写入）。
- [ ] 判据说明：DENY_LIST 判定按「required 精确等于」或「以冒号+条目结尾」或「段级包含」，
      故 `uctoo_user:password` 这类形态也会命中 `user:password`。

### 39.5.7 存量 agent 不被全量拒绝（**P3 闸口的核心判据**）

- [ ] 库内自查（只读 SQL）：
      `select count(DISTINCT p) from agents a, lateral jsonb_array_elements_text(a.permissions::jsonb) p where a.deleted_at is null;`
      —— 期望 13。
- [ ] 库内自查（只读 SQL）：
      `select distinct p from agents a, lateral jsonb_array_elements_text(a.permissions::jsonb) p where a.deleted_at is null and not exists (select 1 from permissions pm where pm.permission_name = split_part(p, ':', 1));`
      —— **期望返回 0 行**（全部声明的 resource 都能在 permissions 表找到同名权限）。
- [ ] 运行时判据：以 6 个存量 agent 逐一触发一次常规业务动作，
      **期望没有一个 agent 因「能力交集」被全量拒绝**（`denied_by=agent_not_declared` 不应成片出现）。
- [ ] 量化判据：shadow 期一周内，`denied_by=intersection` 的**总请求数占比**应 < 5%；
      超过则说明映射表仍有缺口，**不得开 enforce**。

### 39.5.8 回归：P0/P1/P2 未被 P3 破坏

- [ ] P0：A/B 双浏览器并发聊天，SSE 不串、`tool_call` 回传不串、token 键各自 `u:{userId}`。
- [ ] P1：A 登出 → A 的委托全失效、B 的委托仍 `valid=t`；B 继续聊天无 401/403。
- [ ] P2：`agent_instance` 行数、幂等、`operate_log` 四元组仍正确。

## 39.6 闸口判定

- **当前判定：P3 闸口未开**（2026-12-04 09:20 更新，编译与零回归已完成）。
  - 编码面：T-25~T-29 + T-31 **已落盘**（T-31 脚本**已执行并查库自检通过**）。
  - 编译面：✅ **已通过** —— 用户 2026-12-04 确认 `cjpm build` 成功、runtime 已启动（443 端口）。
    期间 6 轮语法/类型错误全部修复（§39.7~§39.12）。
  - 运行面：✅ **shadow 零回归已实测** —— `scripts/tc/verify_p3_intersection.py`
    **15 PASS / 0 FAIL**（含人类路径 40303 计数 = 0、存量声明 13 项、未映射 0）；
    基础回归 24/1(允许降级)/0、扩展回归 18/0/3 均与历史基线一致。见 §39.13。
  - enforce 开关：**仍为 `false`**（shadow mode），这是**正确的默认值** ——
    §39.5.7 的库侧判据已满足（13 项声明、0 未映射），但**运行时判据**
    （一周 shadow `denied_by=intersection` 占比 < 5%）与 E1~E4 越权实测尚未完成。
- **解锁条件**：
  1. 人工 `cjpm build` 通过（本轮 13 个文件）；
  2. §39.5.1 零回归**全绿**（尤其人类路径 `errno 40303` 出现次数 = 0）；
  3. §39.5.2 shadow 观察满一周，日志中的 `denied_by` 分布符合预期；
  4. §39.5.3~39.5.6 在 enforce=true 下全部通过；
  5. §39.5.7 存量 agent 不被全量拒绝。
- **不在本轮范围（留档）**：`chat.cj:266` 明文打印 Authorization 头；
  `cli_execute` 读 .env 明文凭证落日志；LRT 首回合 ReAct 停步未查；
  L2 vendored `plugin_runtime.cj` 未做；C 方案 f_orm `toMap()` 治本（上游 fountain 议题）。


## 39.7 首次人工 `cjpm build` 回传：1 处语法错误已修（2026-12-03）

> 用户按工程红线在独立 cmd 执行 `cjpm build`，并把 `build.log` 回传。
> 这是 P3 编码落盘后**首次真实编译反馈**。

### 39.7.1 错误原文

```
error: expected ',' or ')', found '='
  ==> src/tool/tool_dispatcher.cj:34:66:
34 |  agentCapabilityProvider: Option<AgentCapabilityProvider> = None<AgentCapabilityProvider>
   |                                                            ^ expected ',' or ')' here
Error: failed to compile package `magic.tool`, return code is 1
Error: cjpm build failed
```

编译在 `magic.tool` 包中断；此前 `libs/jsonrpc` / `libs/cordis-cj/cordis_host` 等依赖包已编译通过。

### 39.7.2 根因：仓颉可选参数的语法是 `name!: T = default`

仓颉**支持**参数默认值，但**必须**在参数名后加 `!` 标记为可选参数；
调用时用**命名实参**（`name: value`，**不带** `!`）。初稿漏了 `!`，写成普通参数带默认值 ⇒ 语法错误。

| 写法 | 合法性 | 依据 |
|---|---|---|
| `name: T = v` | ❌ 语法错误 | 本次 `build.log` |
| `name!: T = v` | ✅ 合法 | 全仓 1172 处构造器先例，如 `Logger(path, minLevel!: LogLevel = LogLevel.INFO)` |
| 调用 `f(name: v)` | ✅ 合法 | `installer/src/cmd/context.cj:47`：`Logger(path, minLevel: LogLevel.INFO)` |
| 调用 `f(name!: v)` | ❌ 不合法 | 先例中调用从不带 `!` |

> **方法论教训**：排查时一度误判为「仓颉不支持默认参数」，先改成「删默认值 + 所有调用点显式传参」。
> 全仓扫描发现 1000+ 合法先例后纠正为上述正确写法 —— **先查全仓先例再下语言层面的结论**。

### 39.7.3 修法（2 个文件）

| 文件 | 改动 |
|---|---|
| `src/tool/tool_dispatcher.cj:34` | `agentCapabilityProvider: Option<...> = None<...>` → `agentCapabilityProvider!: Option<...> = None<...>`（补 `!`，保留默认 None 与向后兼容） |
| `src/app/main.cj:607` | 第 4 个参数由位置传参 `Some(AgentToolPermissionGate(...))` → 命名实参 `agentCapabilityProvider: Some(...)`（带 `!` 的参数必须命名传） |

`ToolDispatcher.init(...)` 静态方法仍只传 3 个参数，默认值 `None` 自动生效 —— 原设计意图（兼容旧装配）不变。

### 39.7.4 全仓复查

用脚本解析所有 `.cj` 的函数/构造器参数区，精确匹配「不带 `!` 的 `name: T = v`」：
**命中 0 处** ⇒ 无同类残留。

### 39.7.5 非阻塞警告（不是错误，无需处理）

| 警告 | 来源 | 说明 |
|---|---|---|
| `profile.build.lto` 仅支持 Linux/OHOS | 构建配置 | 当前 Windows 构建忽略该项，既有配置 |
| `unused function: check_Int_0` / `check_String_1` | `libs/jsonrpc/src/types.cj:7` `@Derive[ToString]` 宏展开产物 | 编译器宏生成代码的自检函数，非业务代码 |
| `unused function: allServicesRegistered` | `libs/cordis-cj/cordis_host/src/plugin_host.cj:642` | 既有 vendored 代码 |

### 39.7.6 当前状态

- ✅ 语法错误已按仓颉正确语法修复，全仓无同类残留。
- ⏳ **未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑 `cjpm build` 并把新日志回传。
- ⚠️ 首次编译只暴露语法错误；语法修复后**可能继续暴露类型错误**（如包循环、类型不匹配），
  在下一份日志回来前，**P3 闸口仍不开**，`enforce` 仍为 `false`。
- ℹ️ 这次失败与 `system-config-sync-v1` 的 f_orm NULL 修复**无关** ——
  `libs/fountain/f_orm` 在本次编译中已通过（依赖包先于 `magic.tool` 编译）。


## 39.8 第二轮人工 `cjpm build`：`unterminated block comment` 已修（2026-12-04 00:14）

### 39.8.1 错误原文

```
error: unterminated block comment
  ==> src/app/services/uctoo/AgentToolPermissionGate.cj:31:1:
31  |   /**
164 | | }   unterminated block comment

error: unterminated block comment
  ==> src/app/services/uctoo/EffectivePermissionResolver.cj:335:5:
335 |       /**
482 | | }   unterminated block comment

2 errors generated, 2 errors printed.
Error: failed to compile package `magic.app.services.uctoo`, return code is 1
```

上一轮的 `magic.tool` 语法错误**已消除**（编译推进到 `magic.app.services.uctoo` 包）。

> 日志中的中文显示为乱码，是**构建日志的编码渲染问题**（UTF-8 源码按系统 locale 输出），
> 不影响编译；仓颉按 UTF-8 读取源码，且 UTF-8 中文字节不可能出现 ASCII `/*` 序列。

### 39.8.2 根因：仓颉块注释**支持嵌套**，注释正文里的 `/*` 开启了新一层

这是本轮最反直觉的发现。多数语言（C/Java）的 `/* ... */` 不嵌套，
但仓颉**支持嵌套块注释** —— 因此写在文档注释正文里的 `/*` 会被词法器当作新一层注释开始，
使最外层注释一直无法闭合，编译器把报错定位到该注释的起始行。

| 文件 | 行 | 原文片段 |
|---|---|---|
| `AgentToolPermissionGate.cj` | 38 | `` `PermissionChecker`：…（精确 + `*` / `/*` / 前缀通配） `` |
| `EffectivePermissionResolver.cj` | 338 | `` 通用 CRUD 路由是 `/api/v1/uctoo/entity/*`， `` |
| `EffectivePermissionResolver.cj` | 339 | `` 专属路由（如 `/api/v1/uctoo/agents/*`） `` |
| `EffectivePermissionResolver.cj` | 398 | `` 通配语义（`*` 全通、`/*` API 通配、…） `` |

### 39.8.3 修法（4 行注释文字，零逻辑改动）

| 文件 | 改动 |
|---|---|
| `AgentToolPermissionGate.cj:38` | `\`/*\`` → `` 根路径通配(`/` 后接 `*`) `` |
| `EffectivePermissionResolver.cj:338-339` | `` /api/v1/uctoo/entity/* `` / `` /api/v1/uctoo/agents/* `` → `` `/api/v1/uctoo/entity/` 后接通配符 `` / `` `/api/v1/uctoo/agents/` 后接通配符 `` |
| `EffectivePermissionResolver.cj:398` | `` \`/*\` API 通配 `` → `` `/` 后接 `*` 的 API 通配 `` |

**语义完全不变**，只是避开词法嵌套。

### 39.8.4 全仓复查

写词法扫描器（正确处理行注释 `//`、字符串字面量、块注释嵌套）检查：

| 范围 | 结果 |
|---|---|
| 本次改动/新增的 **43 个 `.cj` 文件** | 未闭合块注释 **0 处**；注释内嵌套 `/*` **0 处**；括号计数异常 **0 处** |
| 两处报错文件 | 注释 depth 由 1 / 3 归零至 **0** |

> 全仓扫描另报 44 个未闭合文件，均为 vendored 库的特殊字符串语法导致的扫描器误报
> （这些库在本次编译中已先行通过），与本批改动无关。

### 39.8.5 状态

- ✅ 两处块注释已修，本批文件静态检查全绿。
- ⏳ **仍未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑 `cjpm build` 并回传新日志。
- ⚠️ 这已是连续第二轮语法错误。语法层清完后，下一轮可能暴露**类型/包依赖错误**
  （如循环依赖、类型不匹配、方法签名不符）。**P3 闸口仍不开**，`enforce` 仍为 `false`。


## 39.9 第三轮人工 `cjpm build`：嵌套类 + 三元运算符已修（2026-12-04 00:43）

### 39.9.1 错误原文（3 个）

```
error: unexpected class declaration in class body
  ==> src/app/services/uctoo/EffectivePermissionResolver.cj:102:13
84  | public class EffectivePermissionResolver {   ~ in class
102 |     private class CacheEntry {                ^ unexpected class declaration

error: expected '.', '(', '[', '{' or '?' after '?'
  ==> src/app/services/uctoo/AgentToolPermissionGate.cj:118:39
118 |    return isEnforceEnabled() ? false : true

error: expected operator or end of expression, found ':'
  ==> 同上 118:47
```

块注释错误已消除，编译继续推进；本轮暴露的是**两类仓颉语言限制**。

### 39.9.2 修法

| # | 问题 | 位置 | 修法 |
|---|---|---|---|
| 1 | **仓颉不允许在 class 体内声明 class** | `EffectivePermissionResolver.cj:102` | `private class CacheEntry` **提到文件顶层**（line 42，与既有 `private class CapabilityEntry` 并列）；引用点 `EffectivePermissionResolver.CacheEntry(...)` → `CacheEntry(...)`（line 445）。顶层 `private` = 仅本文件可见，与原可见性等价 |
| 2 | **仓颉不支持 C 风格三元运算符 `cond ? a : b`**（产生 2 个错误） | `AgentToolPermissionGate.cj:118` | `return isEnforceEnabled() ? false : true` → `return if (isEnforceEnabled()) { false } else { true }` |
| 3 | 同上（**编译器尚未走到该包，一并修掉**） | `RequirePermissionMiddleware.cj:142` | `return isIntersectionEnforceEnabled() ? false : true` → `return if (isIntersectionEnforceEnabled()) { false } else { true }` |

### 39.9.3 依据（仓内先例，红线：查不到即停）

| 结论 | 依据 |
|---|---|
| 顶层 `private class` 合法且同文件可用 | 本文件 `CapabilityEntry`（line 22）/`DelegationService.cj:33` `DelegationCacheEntry` 等 10+ 先例 |
| `return if (...) { a } else { b }` 合法 | `SkillRoutes.cj:590`、`plugin/cordis_host_services.cj:1099`、`agent_executor/dsl/execution_op.cj:173` 等先例 |
| 三元运算符确实不支持 | `src/app/services/bridge/char_delta_splitter.cj:18` 明确记录「仓颉不支持三元运算符 cond ? a : b，必须用 if-else 表达式替代」 |

### 39.9.4 复查

- `EffectivePermissionResolver.cj`：顶层类 2 个（`CapabilityEntry` / `CacheEntry`），类体内 **0 个**嵌套类型声明；`CacheEntry` 全部 3 处引用一致。
- 两个三元运算符文件：`cond ? a : b` 模式 **0 处**残留。
- 3 个文件括号配对全通过（花括号 105/105、35/35、102/102；圆括号 185/185、50/50、197/197）。
- `RequirePermissionMiddleware.cj` 粗检报 4 处 `/*` 均在**行注释或字符串**内（`// 检查是否有全部权限（/*）`、`"/*"` 字面量），非块注释嵌套，属误报。

### 39.9.5 状态

- ✅ 本轮 3 个错误已修（2 类语言限制 + 1 处预先排查的同族残留）。
- ⏳ **仍未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑并回传日志。
- ⚠️ 连续三轮均为**语法层**错误，且每轮只暴露当前包。语法清完后可能进入**类型/包依赖层**错误。
  **P3 闸口仍不开**，`enforce` 仍为 `false`。


## 39.10 第四轮人工 `cjpm build`：JSON 包混用已修（2026-12-04 02:10）

### 39.10.1 错误原文（5 个，同根因）

```
error: 'parse' is not a member of class 'JsonValue'
  ==> src/app/services/uctoo/EffectivePermissionResolver.cj:224:44
224 |   let parsed = JsonValue.parse(perms)

error: enum pattern is not matched          (225:29, 227:37)
error: undeclared identifier 'arr' / 's'    (226:38, 228:44)
```

**语法层已全部清除**（编译继续停在同一包，但已进类型检查阶段）。
后 4 个是第一个错误的**连锁反应**：`parsed` 类型解析失败 ⇒ 后续 `asJsonArray(parsed)` /
`toString(item)` 的类型推断全部失效。

### 39.10.2 根因：两个 `JsonValue` 是不同类型，不能混用

| 类型 | 包 | `parse(String)` |
|---|---|---|
| `jsonvalue.JsonValue`（自定义 enum） | `libs/jsonvalue`，`import jsonvalue.JsonValue` | ✅ 有（`libs/jsonvalue/src/jsonvalue.cj:59`） |
| `stdx.encoding.json.JsonValue`（标准库） | `import stdx.encoding.json.JsonValue` | ❌ **没有** |

`EffectivePermissionResolver.cj` 导入的是**后者**，却调用了**前者**的 `parse` ⇒ 编译错误。
原注释声称「与 `LlmRouteRuleController:850` 用法一致」也是**错的**：
该处是从已解析的 `JsonObject` 用 `obj.get(...)` 取值，根本没有 `parse` 调用。

### 39.10.3 修法

改用标准库流式解析，直接读成字符串数组，绕开两个包的类型冲突：

```cangjie
import stdx.encoding.json.stream.JsonReader

let reader = JsonReader(perms)
let items = reader.readValue<ArrayList<String>>()
for (s in items) { result.add(s) }
```

- 删除 `import stdx.encoding.json.JsonValue` 与 `import magic.jsonable.JsonUtils`（本文件仅此一处使用）。
- 更新注释，明确记录「`JsonValue.parse` 属于 `jsonvalue` 包，不是 stdx 成员，两者不可混用」。
- `readValue` 失败抛异常 ⇒ 仍在原 `try/catch` 内，fail-closed 语义不变。

**依据（红线：查不到即停）**：
`JsonReader(String)` 构造见 `libs/activemq4cj/src/client/activemq_rest_client.cj:82`；
`readValue<ArrayList<String>>()` 见 `libs/json4cj/src/test/manual_stream_test.cj:162`；
`readValue<Array<String>>()` 的生产先例见 `libs/cordis-cj/cordis_core/src/message.cj:45`。

### 39.10.4 全仓复查

- 真正调用 `JsonValue.parse` 的文件只有 3 个（`plugin_adapter` / `cordis_host_services` /
  `external_plugin_route_gateway`），**均正确 import `jsonvalue.JsonValue`**，无同类混用。
- 另 3 个 grep 命中为误匹配：`maskJsonValue(parsed)`、`fromJsonValue(parsedYaml)`、
  以及 `CrudPluginGenerator` 里 `sb.append(...)` 的**生成代码字符串**。
- 修复文件括号配对全通过（花括号 103/103、圆括号 181/181）。

### 39.10.5 状态

- ✅ 5 个类型错误已修（同根因 1 处）。
- ⏳ **仍未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑并回传日志。
- ⚠️ 前四轮：2 轮语法（可选参数 / 块注释）+ 1 轮语法（嵌套类 / 三元运算符）+ 1 轮类型（JSON 包混用）。
  下一轮可能继续暴露**类型错误**。P3 闸口仍不开，`enforce` 仍为 `false`。


## 39.11 第五轮人工 `cjpm build`：`JsonReader(String)` 构造器签名已修（2026-12-04 03:15）

### 39.11.1 错误原文

```
error: mismatched types
  ==> src/app/services/uctoo/EffectivePermissionResolver.cj:225:45:
225 |   let reader = JsonReader(perms)
    |                           ^^^^^ expected 'Interface-InputStream', found 'Struct-String'
1 error generated, 1 error printed.
Error: failed to compile package `magic.app.services.uctoo`, return code is 1
```

上一轮的 `JsonValue.parse` 包混用已消除；本轮进入**构造器参数类型**检查。

### 39.11.2 根因：上一轮修法引用的「`JsonReader(String)` 先例」是误判

上一轮把 `libs/activemq4cj/src/client/activemq_rest_client.cj:82` 的 `JsonReader(response.body)`
误读为「String 构造」。实际上 `response.body` 是 **InputStream**；
`libs/json4cj/src/test/manual_stream_test.cj:161` 传的是 **ByteBuffer**：
```cangjie
let buf = ByteBuffer()
unsafe { buf.write(jsonStr.rawData()) }
let reader = JsonReader(buf)
```
⇒ `JsonReader` 只接受 `InputStream` / `ByteBuffer`，**不接受 String**。

### 39.11.3 修法（1 个文件，3 行）

| 位置 | 改动 |
|---|---|
| `EffectivePermissionResolver.cj:9` | 新增 `import std.io.ByteBuffer` |
| `:225` | `let reader = JsonReader(perms)` → `let buffer = ByteBuffer(perms.toArray())` + `let reader = JsonReader(buffer)` |
| `:211-214` | 注释更新为「`JsonReader` 只接受 InputStream / ByteBuffer，不接受 String；先 `ByteBuffer(perms.toArray())`」 |

**依据（红线：查不到即停）**：
`libs/jsonvalue/src/jsonvalue.cj:59-62` 的 `JsonValue.parse(json: String)` 实现即
```cangjie
let buffer = ByteBuffer(json.toArray())
let reader = JsonReader(buffer)
```
该库是本项目直接依赖（`cjpm.toml:71 jsonvalue = { path = "./libs/jsonvalue" }`），必然编译通过。
`String.toArray()` 无需额外导入（jsonvalue.cj 的 import 列表中无 unicode 扩展）。

**fail-closed 语义不变**：`readValue<ArrayList<String>>()` 抛异常仍由原 `try/catch (e: Exception)` 捕获并返回空列表。

### 39.11.4 全仓复查

全仓 `JsonReader(` 调用点 25 处逐一核查：
- 本文件 1 处 ⇒ 已改为 ByteBuffer；
- `activemq_rest_client.cj:82` ⇒ InputStream（`response.body`），合法；
- `jsonrpc/src/message.cj:20/33` ⇒ `ByteBuffer(bytes)`，合法；
- 其余 21 处均为各测试文件里的 `JsonReader(buf)` / `JsonReader(buf2)`，buf 为 ByteBuffer，合法。

**无其它 `JsonReader(String)` 误用**。修复文件括号配对全通过（花括号 103/103、圆括号 185/185）。

### 39.11.5 状态

- ✅ 构造器类型错误已修，本轮改动零逻辑变更（只换解析入口的入参形态）。
- ⏳ **仍未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑并回传日志。
- ⚠️ 五轮累计：3 轮语法（可选参数 / 块注释嵌套 / 嵌套类+三元运算符）+ 2 轮类型（JSON 包混用 / 构造器参数类型）。
  下一轮可能继续暴露类型/泛型错误。**P3 闸口仍不开**，`enforce` 仍为 `false`。


## 39.12 第六轮人工 `cjpm build`：又一个漏写 `!` 的默认参数已修（2026-12-04 04:26）

### 39.12.1 错误原文

```
error: expected ',' or ')', found '='
  ==> src/app/middlewares/auth/RequirePermissionMiddleware.cj:39:74:
39 |   effectivePermissionResolver: Option<EffectivePermissionResolver> = None<EffectivePermissionResolver>
   |                                                                    ^ expected ',' or ')' here
1 error generated, 1 error printed.
Error: failed to compile package `magic.app.middlewares.auth`, return code is 1
```

与 §39.7 完全同类：可选参数漏写 `!`。这次在**另一个包**，故上一轮"全仓 0 残留"的结论是**扫描器缺陷导致的假阴性**。

### 39.12.2 为什么上一轮扫描漏了（重要教训）

上一轮扫描正则为 `\b(func|init)\s+(?:name)?...\(` —— **要求 `init` 后至少有一个空白字符**。
而本处是 `public init(`（紧跟左括号，无空白）⇒ 未进入参数区检查。

修正后的扫描器匹配三类声明头，参数区按顶层逗号切分（忽略尖括号/圆括号/方括号内的逗号）：

| 声明类型 | 正则 |
|---|---|
| 普通 init | `\binit\s*\(` |
| 自由函数/成员方法 | `\bfunc\s+name(?:<...>)?\s*\(` |
| 主构造器 | `\b(?:class\|struct)\s+Name(?:<...>)?\s*\(` |

### 39.12.3 修法（2 个文件）

| 文件 | 改动 |
|---|---|
| `RequirePermissionMiddleware.cj:39` | `effectivePermissionResolver: Option<...> = None<...>` → `effectivePermissionResolver!: Option<...> = None<...>`（补 `!`，保留默认 None 与旧装配兼容） |
| `src/app/main.cj:538` | 第 4 参由位置传参 `Some(this._effectivePermissionResolver)` → 命名实参 `effectivePermissionResolver: Some(this._effectivePermissionResolver)` |

`RequirePermissionMiddleware` 全仓仅 1 个实例化点（`main.cj:531`），已同步。

### 39.12.4 复查（本轮加严）

| 检查 | 结果 |
|---|---|
| 全仓不带 `!` 的默认参数（修正后扫描器，含主构造器） | **0 处** |
| P3 改动/新增的 43 个 `.cj` 文件综合模式扫描（三元运算符 / `JsonReader(String)` / `JsonValue.parse` 包混用 / 嵌套类型声明） | 命中均经人工核实为**正则误报**（`?Any` 可空类型声明、`JsonReader(buffer)` 的 buffer 为 ByteBuffer、`cordis_host_services` 正确 import `jsonvalue.JsonValue`），**无新增真实问题** |
| 两文件括号配对 | `RequirePermissionMiddleware.cj` 102/102、197/197；`main.cj` 348/348、684/684，全通过 |

### 39.12.5 状态

- ✅ 本轮 1 个语法错误已修，并修复了扫描器的假阴性根因。
- ⏳ **仍未重编**（工程红线：AI 不跑 `cjpm build`）⇒ 请人工重跑并回传日志。
- ⚠️ 六轮累计：4 轮语法（两次可选参数 `!` / 块注释嵌套 / 嵌套类+三元运算符）+ 2 轮类型（JSON 包混用 / `JsonReader` 构造器）。
  按前六轮规律，**每轮只暴露当前包**，下一轮可能继续暴露新包的新错误。**P3 闸口仍不开**，`enforce` 仍为 `false`。


## 39.13 编译通过后首次运行验证（2026-12-04 09:10，shadow 模式）

> runtime 已成功编译并启动；新增只读验证脚本 `scripts/tc/verify_p3_intersection.py`。
> 原始输出：`scripts/tc/out/p3-after-compile.txt`。

| 组 | 用例 | 判据 | 实测 |
|---|---|---|---|
| 零回归 | Z-1~Z-4 | 人类管理员访问 config/sync/tools/agents 无 P3 拒绝（errno 40303） | 4 PASS |
| 零回归 | Z-5 | 日志中 40303 计数 = 0 | PASS（0 次） |
| shadow | S-1~S-4 | enforce=false；shadow 日志可观测；40303=0；resolver 装配痕迹 | 4 PASS |
| 存量映射 | D-1 | 存量声明 distinct = 13 | PASS |
| 存量映射 | D-2 | 未映射声明 = 0（闸口核心判据） | PASS |
| 存量映射 | D-3 | 主体分布 per_user=6（无 agent_instance ⇒ 求交路径不可达，shadow 期预期） | PASS |
| 日志形态 | L-1~L-3 | required 无三段式误用；DENY_LIST 六项齐全；工具 fail-closed 落点存在 | 3 PASS |

**合计 15 PASS / 0 FAIL / 0 SKIP。**

### 判据口径修正

首跑 Z-1/Z-4 报 HTTP 403 + `errno 40301`（「您没有权限访问该config/agents」）。核实：
`RequirePermissionMiddleware.cj:88` 的 40301 是**既有 RBAC 拒绝**，
P3 改动只在 `:84` **新增** 40303 分支、未触碰 40301；
§39.5.1 原文判据是「`errno 40303` 出现次数 = 0」而非「HTTP 不 403」。
故将 Z 组判据修正为「无 40303」—— 回到规格口径，非掩盖问题。

### 同步回归

- `tc_runner.py`：24 PASS / 1 FAIL（TC-C4，允许的降级）/ 0 SKIP —— 与基线一致。
- `tc_runner_ext.py`：18 PASS / 0 FAIL / 3 SKIP（PERF 环境阻塞）—— 与基线一致。
- `verify_f_orm_nullable.py`：10 PASS / 1 FAIL；F-5 是既有缺陷
  （`CompanyDAO.findOrgMembers` 的 `u.nickname` 列不存在，2026-10-13 起就如此），非 P3/f_orm 回归。

### 闸口判定

编译 ✅、零回归 ✅、存量映射 ✅ 三项已满足；**闸口仍未开** —— 待：
1. shadow 观察满一周，`denied_by=intersection` 占比 < 5%；
2. E1~E4 越权用例在 `enforce=true` 下实测（需改 `.env` + 重启 + agent_instance token）；
3. P0/P1/P2 浏览器回归（SSE 不串号、登出撤销委托、四元组幂等）。

脚本末尾已打印上述人工清单；按红线脚本不执行改配置/重启/浏览器操作。

---

# 40. demo 登录 token 复测（2026-12-04 12:32，shadow 模式，AI 侧只读实测）

> 本轮性质：按用户要求，使用 `log/demo-token.txt` 中 demo 用户的登录 token，
> 对当前运行实例做一次**只读**复测（不写库、不改配置、不重启、不登出）。
> 手段：`scripts/tc/verify_p3_intersection.py --token <token>` + psql 只读查询 + 日志 grep。
> 取证源：`logs/agentskills-runtime-20261204-085454.log`（运行时实例，12:33 仍在写）。

## 40.1 测试对象与身份核验

| 项 | 实测值 | 结论 |
|---|---|---|
| 服务 | `magic.app.exe` 监听 443（HTTPS），`/api/v1/uctoo/webmcp/health` → `{"status":"ok","service":"webmcp"}` | ✅ 运行实例在线 |
| token claims | 仅 `user=505cf909-5e0e-4dde-b215-74274d2cc548`、`session=6976ceef-c8dc-49d5-ba7b-907c41282694`、`iat/exp`（2026-12-04 09:24:06 ~ 2026-12-24 09:24:06） | ✅ 人类 JWT，**无 `dlg/ins/def/aty`**，符合 REQ-1.4 / REQ-9.1「委托 token 不下发前端」 |
| `session` claim 落库 | `uctoo_session` 中 `id=6976ceef…` 行 `valid=t`、`delegation_id` 为空 | ✅ 人类会话与委托会话分离（REQ-5.1） |
| 鉴权链路 | 12:32:17 日志 `Token valid, userId: 505cf909…` | ✅ token 有效 |

## 40.2 P3 脚本复跑结果（shadow）

运行 `verify_p3_intersection.py`：**12 PASS / 3 FAIL / 0 SKIP**，其中 3 个 FAIL 为**环境误报**（见 §40.3）。

| 组 | 结果 | 实测 |
|---|---|---|
| Z-1~Z-4 零回归 | 4 PASS | 4 个端点均无 `errno 40303`；`config`/`agents` 返回 `40301` 属既有 RBAC，不计入 P3 |
| Z-5 / S-3 | PASS | 全日志 `40303` 计数 = **0**（grep 确认） |
| S-1 | PASS | `.env` `AGENT_PERMISSION_INTERSECTION_ENFORCE=false` |
| S-2 | PASS | `denied_by=*(shadow)` 命中 0 次（当前无 `agent_instance` 流量，符合 §39.5.2「0 命中也算通过」） |
| L-1~L-3 | 3 PASS | 无 `required=uctoo:<table>:<action>` 误用；DENY_LIST 六项齐全；工具闸门文件落盘 |
| D-1~D-3 | 脚本 FAIL → 人工复核 PASS | 见 §40.3 |

## 40.3 D 组 FAIL 定性：psql 输出编码导致的误报（非数据问题）

脚本 `q()` 用 `subprocess.run(text=True)` 读取 psql 输出，在 Python 3.14（UTF-8 模式）下无法解码
psql 以 GBK 输出中文提示（`UnicodeDecodeError: 'utf-8' codec can't decode byte 0xd0`），
导致查询结果为空、D-1~D-3 判 `?`/`无数据`。

改用 `PGCLIENTENCODING=UTF8` 直查，结果与 §39.13 基线一致：

| 用例 | 判据 | 实测 |
|---|---|---|
| D-1 | 存量声明 distinct = 13 | **13** ✅ |
| D-2 | 未映射声明 = 0 | **0** ✅（P3 闸口核心判据仍满足） |
| D-3 | 主体分布可知 | **per_user=6** ✅ |

> 建议（未改脚本）：`q()` 增加 `encoding="utf-8", errors="replace"` 或设置 `PGCLIENTENCODING`，
> 否则该脚本在中文 Windows 下 D 组恒为假失败。

## 40.4 P1 委托凭据（日志 + 查库双证据）

| 验收点 | 实测 |
|---|---|
| 委托签发 | 09:04~09:17 共 7 次 `[DelegationService] issued delegation=… instance=01012391-160d-5ffc-8b0a-18d337a0d19b`，实例 id 稳定且为派生值（§L1207 等） |
| token 键分离 | `[TokenManager] Token set for session: u:505cf909-5e0e-4dde-b215-74274d2cc548, user: agent_instance:01012391…`（L1206-L1207）→ 取 token 键为 `u:{userId}`，与 SSE 会话键来源分离，符合 REQ-9.1 |
| 登出撤销 | 09:24:03 `Token removed for session: u:505cf909…` + `[DelegationService] invalidated delegations for human user, rows=8`（L5016/L5017）→ 撤销即时且按人类作用域，符合 REQ-5.2/5.3 |
| 登出后重签 | 09:24:07 重新 `Token set …` 并签发 `7927ea68-7956-479b-b07b-e1b82f2b22c4`（L5029/L5030） |
| 委托行有效性 | `uctoo_session` 中 demo 的 24 条委托行仅最新 `7927ea68…` 为 `valid=t`，其余 23 条均 `f`；最新行 `instance_id=01012391…` |

> 结论：demo 的当前登录态对应委托 `7927ea68…` 有效，登录-签发-登出撤销的闭环与历史实测一致。

## 40.5 P2 物化与审计四元组（查库）

| 验收点 | 实测 |
|---|---|
| `agent_instance` | 2 行：demo `01012391…` / test1 `259cc38b…`；`agent_def_id=4dfc6252…`、`materialized_reason=lrt_submit`、`creator`=各自人类 id、`deleted_at` 为空 | ✅ 与 §31.1 一致，无回归 |
| `operate_log` 四元组 | `where agent_instance_id is not null` 共 **8 行**，`agent_instance_id`/`delegation_id`/`actor_type` 三列**计数均为 8**（无 NULL） | ✅ T-21 落值保持 |
| 抽样明细 | module=plugin、`creator=505cf909…`（人类）、`agent_instance_id=01012391…`、`delegation_id=d3f35bd4…`、`actor_type=agent_instance` | ✅ 四元组语义正确（REQ-6.1/6.4） |

## 40.6 本轮新发现：能力缓存被“任务状态更新”过度失效（非闸口阻塞项）

- 现象：09:43 一次**普通 MainAgent 对话**（未编辑 agent 能力、未变更角色）中即出现
  `[EffectivePermissionResolver] cache invalidated by def=4dfc6252-97ed-4f90-9518-617461ac11af, keys=0`（L6074）。
- 根因链（源码）：`agent_persistence_event_handler.cj:161` 在任务状态变更（running/completed）时调用
  `AgentsService().update(...)`；`AgentsService.cj:193-196` 在 `update` 成功后**无条件**
  `invalidateCapabilityCache(entityId)`。
- 影响：T-25 设计口径是「角色变更 / 能力编辑」双触发失效 + 60s 缓存；现状是每次任务状态流转都会打掉该 def 的全部缓存，
  缓存命中率显著下降（功能上为安全方向，只会多查库，不产生越权）。
- 定性：**与 design/T-25 口径不一致的偏差，不阻塞 P3 闸口**，建议后续把失效触发收窄到“能力字段实际变更”或由独立入口触发。

## 40.7 本轮未覆盖（不得据此宣称通过）

| 项 | 原因 |
|---|---|
| E1~E4 enforce 越权用例 | 需 `ENFORCE=true` + 重启 + `agent_instance` 主体；当前 shadow，且全日志无 `denied_by`、无工具调用记录，求交路径运行时不可达 |
| C1/C2 缓存失效动态用例 | 未构造角色解绑/能力编辑场景 |
| P0/P1/P2 浏览器回归 | 本轮未复跑；沿用 §25/§28/§35 历史证据 |
| 登出撤销的“A 不影响 B” | 本轮不执行登出（会作废 demo 当前委托），沿用 §20/§25 证据 |

> 另：`agents/list`、`config`、`entity`、`operate_log`、`agent_instance` 等返回 `40301` 为既有 RBAC 拒绝
> （demo 虽有全局 `*` 但控制器层另有权限判定），与 P3 的 `40303` 无关，不计入回归。

## 40.8 闸口判定（不变）

- 本轮复测**未改变闸口结论**：编译 ✅、shadow 零回归 ✅、存量映射 ✅ 依旧成立；
- P3 闸口仍**不开**，`AGENT_PERMISSION_INTERSECTION_ENFORCE` 仍为 `false`（正确默认值）；
- 解锁仍需 §39.5.3~39.5.8 的 enforce 越权实测、缓存失效动态用例与 P0/P1/P2 浏览器回归。

---

# 41. test1 普通用户登录 token 复测（2026-12-04 13:25，shadow 模式，AI 侧只读实测）

> 本轮性质：使用 `log/demo-token.txt` 中 test1（普通用户）的登录 token 对同一运行实例复测。
> 与 §40（demo 超管）形成**超管 / 普通用户**对照。
> 手段与红线同一：`verify_p3_intersection.py --token` + psql 只读查询 + 日志 grep；不写库、不改配置、不重启、不登出。
> 取证源：`logs/agentskills-runtime-20261204-085454.log`（13:31 后仍在写）。

## 41.1 身份核验

| 项 | 实测值 | 结论 |
|---|---|---|
| token claims | 仅 `user=acca5836-eba4-454b-9a95-a772758271f3`、`session=42ba6ade-b8ed-4acb-b8b6-3c6d32800d18`、`iat/exp`（2026-12-04 13:25:45 ~ 2026-12-24 13:25:45） | ✅ 人类 JWT，**无 `dlg/ins/def/aty`**，符合 REQ-1.4 / REQ-9.1 |
| `session` claim 落库 | `uctoo_session` 中 `id=42ba6ade…` 行 `valid=t`、`delegation_id` 为空 | ✅ 人类会话与委托会话分离（REQ-5.1） |
| 角色/权限 | 1 个角色 `6352fad7…`、44 项权限（`getUserMenuTree` 日志 L12490-L12497） | ✅ 普通用户样本（无全局 `*`） |

## 41.2 P3 脚本复跑结果（shadow）

`verify_p3_intersection.py`：**12 PASS / 3 FAIL / 0 SKIP**，D-1~D-3 仍为 psql 编码误报（同 §40.3）。

| 组 | 结果 | 实测 |
|---|---|---|
| Z-1~Z-4 | 4 PASS | 4 个端点均无 `errno 40303` |
| Z-5 / S-3 | PASS | 全日志 `40303` 计数 = **0** |
| S-1 | PASS | `.env` `AGENT_PERMISSION_INTERSECTION_ENFORCE=false` |
| S-2 | PASS | `denied_by=*(shadow)` / `AgentToolPermissionGate` 命中 0 次（无 agent_instance 流量） |
| D-1~D-3 | 脚本 FAIL → 人工复核 PASS | 直查仍为 **13 / 0 / 6**（同 §40.3） |
| L-1~L-3 | 3 PASS | 与 §40.2 一致 |

## 41.3 普通用户路径实测（与 demo 的对照）

| 端点 | test1（普通用户） | demo（超管，§40） | 判定 |
|---|---|---|---|
| `GET /api/v1/uctoo/config/list` | 403 `errno=40301 no permission` | 403 `errno=40301` | ✅ 既有 RBAC，均非 40303 |
| `GET /api/v1/uctoo/sync/summary` | 403 `errno=40301 no permission` | 200 | ✅ 权限差异符合角色配置 |
| `GET /api/v1/tools/list` | 403 `errno=40301 no permission` | 200 | ✅ 同上 |
| `GET /api/v1/uctoo/agents/list` | 403 `errno=40301 no permission` | 403 `errno=40301` | ✅ 均非 40303 |
| `GET /api/v1/uctoo/llm_channel/catalog` | **200** | — | ✅ 有权限路由正常 |
| `GET /api/v1/uctoo/i18/format` | **200** | — | ✅ 有权限路由正常 |
| `POST /api/v1/uctoo/permissions/user/menu` | **200** | — | ✅ 有权限路由正常 |

> 探测备注：`GET /api/v1/uctoo/permissions/user/menu` 返回 HTTP 500 + `errno 50000`，
> 是该路由实际为 **POST**（前端与日志 L5181/L12631 均为 POST）时的入参解析失败，属探测方法差异，**非本工程回归**；改 POST 后 200。

## 41.4 P1 委托凭据（test1）

| 验收点 | 实测 |
|---|---|
| 登录签发 | 13:25:46 `[TokenManager] Token set for session: u:acca5836…, user: agent_instance:259cc38b…`（L12367） |
| 委托 id / 实例 | 紧接 `[DelegationService] issued delegation=56f16067-ee5c-4610-b492-9ddc71184282 instance=259cc38b-8466-546f-a770-b50e5c94bfeb`（L12368） |
| 与 demo 互异 | test1 实例 `259cc38b…` ≠ demo `01012391…`；两者均等于各自 `agent_instance` 表行 id | ✅ REQ-2 派生规则成立 |
| 委托行有效性 | DB：`56f16067…` `valid=t`；同用户另有 2 条 11-27 的 `valid=t`（期间未登出，符合 REQ-5.2「登出才批量失效」），更早 3 条为 `f` |
| token 键分离 | 取 token 键 `u:acca5836…`，与 SSE 会话键来源分离 | ✅ REQ-9.1 |

## 41.5 P2 物化与审计（test1）

| 验收点 | 实测 | 判定 |
|---|---|---|
| `agent_instance` | 1 行：`259cc38b…`、`agent_def_id=4dfc6252…`、`materialized_reason=lrt_submit`、`creator=acca5836…`、`deleted_at` 空 | ✅ 与 §31.1 一致，无回归 |
| `operate_log` 总量 | test1 名下 319 行，**全部 `module=api`**（人类请求，四元组列为 NULL） | ✅ 人类请求语义符合 REQ-6.4 |
| 四元组样本 | test1 的 `plugin`/`tool` 行 = **0**；全库四元组仍 8 行且全属 demo（`01012391…`） | ⚠️ **无样本，非失败**：test1 尚无经审计的 agent 写操作 |

## 41.6 P0 菜单/身份隔离

- 13:25:47 `getUserMenuTree` 全程 `userId: acca5836…`，1 角色 / 44 权限 / 44 条 Added permission（L12486-L12497 起），未出现 demo 的 `505cf909` 或 `*` 通配。
- 13:25 之后日志无 ` ERROR `、无 `40303`、无工具闸门拒绝。

## 41.7 本轮未覆盖（不得据此宣称通过）

| 项 | 原因 |
|---|---|
| E1~E4 enforce 越权用例 | 需 `ENFORCE=true` + 重启 + `agent_instance` 主体；当前 shadow，无 `denied_by` 样本 |
| E2 候选场景（test1） | test1 的 RBAC **不含 `database.uctoo.agents`**，而 agent 声明含该项；enforce 下由 agent_instance 访问 agents 表按设计应命中 `rbac_missing`/`intersection`，待实测 |
| C1/C2 缓存失效动态用例 | 未构造角色解绑/能力编辑 |
| P0/P1/P2 浏览器回归 | 未复跑；沿用历史证据 |
| 跨用户登出隔离 | 本轮不执行登出（会作废 test1 当前委托） |

## 41.8 闸口判定（不变）

- 本轮 test1 复测**未改变闸口结论**：shadow 零回归 ✅、存量映射 ✅、P1/P2 基线 ✅ 在普通用户下同样成立；
- P3 闸口仍**不开**，`AGENT_PERMISSION_INTERSECTION_ENFORCE` 仍为 `false`；
- 解锁仍需 §39.5.3~39.5.8 的 enforce 越权实测（可直接用 test1 作为 E2 样本）、缓存失效动态用例与 P0/P1/P2 浏览器回归。

---

# 42. 未覆盖场景人工测试手册（2026-12-04 14:20）

> 依据：第 40/41 节的双用户复测只覆盖 shadow 零回归与库侧自查，未触发求交路径。
> 本手册把 §39.5 里剩余项转成可照做的动作；**不执行登出以外的破坏性操作前先备份**。

## 42.0 先分清哪条请求才会走 P3（最容易测错的地方）

| 层级 | 触发条件 | 怎么测 |
|---|---|---|
| 路由级（E1/E2） | **请求 JWT 的 `actorType=agent_instance`**，即请求里带委托 token。人类浏览器 token 只走 RBAC，**永远测不到 P3** | 必须让 agent 在其工具/HTTP 调用链路里用服务端委托 token 访问目标路由 |
| 工具级（E3/E4） | `AgentToolPermissionGate` 从服务端 `TokenManager["u:"+userId]` 取委托身份（见 `AgentToolPermissionGate.cj:78-95`） | 登录后用人类 token 调 `POST /api/v1/tools/<toolName>` 或在聊天里让 agent 调工具，均会经过闸门 |

另注：`GET /api/v1/tools/list` 直接读 `ToolPermissionRegistry`（`ToolRoutes.cj:114`），**不经过** `ToolDispatcher.getAvailableTools`，所以 Z-3 的 200 不能证明工具清单过滤生效。

## 42.1 通用前置（每轮 enforce 测试）

1. 备份：`cp .env .env.backup-p3-manual-<日期>`。
2. 改 `AGENT_PERMISSION_INTERSECTION_ENFORCE=true` → **人工独立 cmd 重启 runtime**（改文件不重启无效，§39.2.5）。
3. demo、test1 分别在浏览器**重新登录**，日志确认 `[DelegationService] issued delegation=…`；确认 `agent_instance` 已有各自实例行（demo `01012391…`、test1 `259cc38b…`；没有就让该用户提交一次 `/lrt` 任务触发物化）。
4. 记下日志当前行数，便于按增量 grep。
5. 测完：改回 `false` → 再重启一次，恢复到 shadow。

## 42.2 E1 能力未声明 → 40303

- **样本**：`sdd-researcher` / `sdd-tester` 只声明 `database.uctoo.long_running_task_artifact:write`，未声明 `database.uctoo.agents`（库内已核实）。
- **动作**：让该 agent 用委托 token 调 `GET /api/v1/uctoo/agents/list`（或 `POST /api/v1/uctoo/agents/add`）。
- **期望**：HTTP 403、`errno=40303`；日志 `[EffectivePermissionResolver] denied_by=agent_not_declared ... required=database.uctoo.agents:read`。
- **反例**：用人类 token 直接 curl 同一路径 → 走 RBAC，结果不能作为 E1 判据。

## 42.3 E2 人类无授权（test1 是现成样本）

- **依据**：test1 的 44 项权限**不含** `database.uctoo.agents`，而 MainAgent 声明含该项；demo 有全局 `*`。
- **动作**：test1 登录后，让 agent 用委托 token 访问 `GET /api/v1/uctoo/agents/list`；同样动作在 demo 下做对照。
- **期望**：test1 → 403 / `errno=40303`，日志 `denied_by=rbac_missing` 或 `intersection`；demo → 放行。两者同时成立才说明求交是按人取交集，不是全量拒绝。

## 42.4 E3 工具级越权

- **动作**：从 `GET /api/v1/tools/list` 选一个 agent 声明里没有的工具，在 test1 聊天里让 agent 调它；或直接 `POST /api/v1/tools/<toolName>`。
- **期望**：响应含 `Tool denied by capability intersection: <tool>`；日志 `[AgentToolPermissionGate] denied_by=… tool=<name> required=tool:<name>`。

## 42.5 E4 未注册工具 fail-closed

- **动作**：`POST /api/v1/tools/not_a_real_tool`。
- **期望**：被拒；日志 `denied_by=no_permission_mapping`（E3/E4 都在 enforce 下必须真拒绝，shadow 下只记日志）。

## 42.6 C1 角色变更 → 缓存 60s 失效

1. 先让某用户有 `database.uctoo.agents` 授权，agent 请求放行。
2. web-admin 解绑该用户的角色授权（或删 `role_has_permission` 对应行），**不重启**。
3. ≤60s 内重试：应转 403/40303；日志出现 `cache invalidated by user=…` 或 `AgentCapabilityCacheInvalidator … invalidated N user(s)`。
4. 反向重新授权，≤60s 内应恢复放行。用测试用户，改完还原。

## 42.7 C2 agent 能力编辑 → 缓存 60s 失效

1. web-admin 编辑 agent 的 `permissions`（如给 `sdd-researcher` 加 `database.uctoo.agents:read`），不重启。
2. ≤60s 内重试对应请求：新增后放行；删除后转 403；日志 `cache invalidated by def=…`。
3. 改完还原，避免污染 T-31 的「13 项声明 / 0 未映射」基线。

## 42.8 DENY_LIST 六项运行时（目前只有静态通过）

六项：`user:password`、`user:authorization`、`user:delete`、`payment`、`system:config:write`、`permissions:write`。
用 agent_instance 主体在 web-admin/API 上分别做改密码、授权、删帐号、支付、系统配置写入、权限表写入；**不要猜路由**，以实际操作触发。判据：无论 enforce 开关，日志均出现 `denied_by=deny_list`（shadow 期带 `(shadow)`）且请求被拒。

## 42.9 P0/P1/P2 浏览器回归（本轮未复跑）

- **P0**：A/B 双浏览器并发聊天 → SSE 事件不串、tool_call 回传不串、token 键各自 `u:{userId}`（判据见 §9.3）。
- **P1**：A 登出 → A 名下委托全 `valid=f`、B 的委托仍 `valid=t` 且继续聊天无 401/403（判据见 §20/§25）。注意这会作废当前委托，放在最后做。
- **P2**：同一用户提交两次同类 LRT → `agent_instance` 行数不增；agent 写操作后 `operate_log` 四元组非空（判据见 §31/§35）。

## 42.10 §39.5.1 其余零回归项

`agent_service`（shared 策略）、不带 `dlg/ins/def/aty` 的老 token、cron/LRT 链路、AIP 互联端点各走一次，确认无 403/401。
另：§39.5.1「web-admin 零改动」仅约束本工程范围（委托 token 不下发、SSE 键不变）。`git status --short -- apps/web-admin` 当前 9 改 + 1 新增均为 config/entity 组件测试改动，属 system-config-sync-v1 的正确行为，**不构成 P3 偏离**，无需豁免或回退。

## 42.11 shadow 一周与闸口

保持 `false` 一周，每天统计 `grep 'denied_by=intersection' logs/*.log | wc -l` 占请求总数比例，要求 **<5%**；据此补映射后再开 enforce。E1~E4 全绿、C1/C2 通过、六项 DENY_LIST 有运行时样本、存量 6 个 agent 无成片 `agent_not_declared`，才可开 P3 闸口。

## 42.12 非阻塞但需单独跟进

- `verify_p3_intersection.py` 的 D 组在中文 Windows 下因 psql 输出编码误报，建议给 `q()` 加 `encoding="utf-8", errors="replace"` 或设 `PGCLIENTENCODING=UTF8`（§40.3）。
- §40.6 的能力缓存被任务状态更新过度失效，偏离 T-25 设计口径，安全方向、不阻塞闸口。
- `verify_f_orm_nullable.py` 的 F-5（组织成员接口 500）仍存在，属独立缺陷，不计入 P3。

**推荐执行顺序**：E1/E2 → E3/E4 → C1/C2 → DENY_LIST → P0/P1/P2 → shadow 一周统计。
