# 二次复核报告（v1.2）：agent-rbac-delegation-v1

> 复核对象：`spec.md` / `research.md` / `design.md` / `tasks.md`（v1.2，2026-11-21）
> 复核依据：上一轮 `review.md` 的 5 个阻断项 + 10 个完备性缺口 + 7 个质量问题；`src` 源码现状；`logs` 运行日志；`_db`/SQL；`apps/web-admin` 前端；`.codeartsdoer/specs/webmcp-completion`、`webmcp-new-completion`
> 复核方式：静态比对，不执行 `cjpm build`

---

# 0. 结论：**有条件通过**

**v1.2 修订质量高，上一轮 5 个阻断项（B1–B5）已全部实质性解决，10 个完备性缺口解决 9 个，四份文档之间主线自洽。可以进入编码阶段，但需先补 1 个新的设计决策（token 存储键，见 B6），并将 2 项残留清单纳入计划。**

| 判定 | 范围 |
|---|---|
| ✅ 可以开始编码 | P0（会话隔离）——前提是先确认 B6 的键口径 |
| ⚠️ 有条件开始 | P1 委托凭据——必须先解决 B6 |
| 📌 需补计划项 | R1 存量 `agents.permissions` 迁移、R2 通配符边界、R3 test-report/checklist |

---

# 1. 上一轮问题处置核对

## 1.1 阻断项 B1–B5：全部已解决

| 编号 | 处置 | 证据 |
|---|---|---|
| **B1** 权限名两段 vs 三段不兼容 | ✅ 已解决：选择"改造 `AgentPermission.parse` 支持三段式 + 通配符，非法串默认拒绝"，并明确 `capabilities(def)` 读三段式 | spec [REQ-3](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/spec.md#L139-L148)；design [#L203](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L203)、[#L295](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L295)；tasks [T-09](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/tasks.md#L48)（含回归 DataMapper/AgentsDAO/AGENTS.md 同步器） |
| **B2** `user`=instance_id 击穿 RBAC 主体 | ✅ 已解决：`user` 改回人类 id，instance 走独立 `ins` claim；`locals["userId"]` 仍写人类，新增 4 个 agent locals | spec REQ-3.7；design [#L125-L139](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L125-L139)；tasks [T-11](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/tasks.md#L50) |
| **B3** 刷新路径丢 claims | ✅ 已解决：明确"委托 token 不进前端刷新链路"，`refreshTokenAndSetUser` 只刷新人类 JWT；并留"未来刷新须用 `generateDelegationToken`"约束 | spec [REQ-9.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/spec.md#L200)；design [#L184-L186](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L184-L186)；tasks [T-17](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/tasks.md#L56) |
| **B4** `uctoo_session.ip` 必填 + 主键语义 | ✅ 已解决：`id=gen_random_uuid()`、`ip` 显式给值、`delegation_id` 独立列、`user_agent='delegation:<instance>'` | design [#L161-L174](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L161-L174)；tasks [T-14](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/tasks.md#L53) |
| **B5** claims 定义自相矛盾 | ✅ 已解决：`session` 保持真实会话 id，新增独立 `dlg` + `ins`，明确"不设 `owner`（与 `user` 冗余）" | design [#L119-L136](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L119-L136) |

## 1.2 完备性 I1–I10：解决 9 项

| 编号 | 状态 | 说明 |
|---|---|---|
| I1 locals 语义 / 87 Controller | ✅ | 决策 5：`locals["userId"]`=人类，`creator`=人类，执行者存 `agentInstanceId`；历史数据无需回填（design L283） |
| I2 交集作用域 | ✅ | spec REQ-8 明确路由级 + 工具级（file/commit/http/webmcp），工具名映射三段式，未命中 fail-closed |
| I3 token 存储/携带/生命周期 | ✅ | REQ-9：服务端 `TokenManager` 持有、不下发前端、短生命、自动续签 |
| I4 撤销 vs 缓存 | ✅ | 登出置 `valid=false` 且**主动清缓存**，不再留 30s 窗口；tasks T-16 |
| I5 高危 deny 清单 | ✅ | spec §5 新增 6 类硬拒绝，design/tasks T-26 落地 |
| I6 shared/MainAgent 分支 | ✅ | REQ-7.2：`aty=agent_service` 走 agent 帐号自身 RBAC 旧路径 |
| I7 缓存失效触发点 | ✅ | 登出（T-16）、角色变更（T-30 验收）；缓存按 `(actor, def)` 60s |
| I8 历史数据 | ✅（有保留） | 方案甲下 `creator` 一直是人类，无需回填；仅 pre-change 的 MainAgent 数据保持原状（非回归） |
| I9 任务矩阵 | ✅ | REQ-4.6 已独立成行（[tasks L97](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/tasks.md#L97)） |
| I10 威胁模型/错误码 | ◐ 部分 | 威胁模型与 401/403 契约已补（spec §7、L248）；`test-report.md`/`checklist.md` **仍未创建**（tasks 只写"待人工执行"） |

---

# 2. 新发现的问题

## B6（新阻断项）委托 token 的**存储键**与取用键不一致

这是 v1.2 唯一需要在编码前补决策的问题，且会直接导致 P1 失败或跨用户串号。

**文档中的两处表述**：
1. design §2.4：`http_tool` 改为从 `WebMCPToolContext.instance.getSessionId()` 取 sessionId，再 `TokenManager.getAccessToken(sessionId)`。
   [design L105-L109](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L105-L109)
2. design §2.3：为避免前端断流，`WebMCPToolContext.registerDefaultContext("webmcp-default", ...)` **保持 `webmcp-default`**。
   [design L82-L83](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L82-L83)；`_sessions` 才改成 `u:{userId}`（[L291](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/agent-rbac-delegation-v1/design.md#L291)）

**源码事实**：
- `registerDefaultContext` 的 `sessionId` 参数就是工具上下文对外暴露的会话键（[WebMCPToolContext.cj:118](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/WebMCPToolContext.cj#L118-L120)）；Controller 传入的是固定值 `"webmcp-default"`（[WebMCPController.cj:124](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L105-L125)）。
- `TokenManager` 以传入的 `sessionId` 为键，`setToken` 会直接 `add` 覆盖（[token_manager.cj:53-L58](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/token_manager.cj#L53-L58)）。
- 补充事实：`SessionContext.setCurrentSession`（[token_manager.cj:174](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/token_manager.cj#L161-L209)）**全仓无调用方**，即当前 `SessionContext` 恒为 `None`，`http_tool` 实际从未取到 token。

**冲突后果（二选一，都会出问题）**：
- 若委托 token 按**真实会话 id** 存 → `getSessionId()` 返回 `"webmcp-default"`，取不到 → 工具调用无 Authorization。
- 若委托 token 按 `"webmcp-default"` 存 → **所有用户共用一个键**，后登录者覆盖先登录者 → 正是本项目要消灭的串号。

**必须补充的设计决策**（建议写进 design §2.4 / §3.3 与 REQ-9.1）：
1. `TokenManager` 的键统一为 `u:{userId}`（与 `_sessions` 一致），或统一为真实 auth `sessionId`；
2. `WebMCPToolContext` 的绑定必须能暴露**同一个键**——要么把 `registerDefaultContext` 的第一个参数改为 `u:{userId}`（这不影响 SSE，因为 SSE 的通道键由 `SSEConnectionManager`/`SSEEventBridge` 独立持有），要么给 `SessionBinding` 增加 `authSessionId` 字段；
3. 明确 `getSessionId()` 不再返回 `"webmcp-default"`，或新增 `getTokenKey()` 专门用于 token 查询。

> 建议：把"SSE 通道键"与"token/上下文键"彻底拆成两个概念，不要复用同一个 `sessionId` 参数。这是 v1.2 最需要补的一处。

## R1（残留，需纳入 P3 前计划）存量 `agents.permissions` 未迁移

`AgentPermission.parse` 改造成"接受三段式"后，**数据库与 AGENTS.md 里已有的两段式声明**（如 `filesystem:read`）依然存在，但它们无法匹配三段式 RBAC 名（`tool:file_read`），交集仍为空。T-09 只覆盖"能解析"，未覆盖"存量声明迁移/映射"。

**建议**：在 P3（enforce 前）增加一项：盘点现有 agent 定义中的两段式能力，逐项迁移为三段式；或由 `EffectivePermissionResolver` 内置一张两段→三段兼容映射表。当前 shadow 默认关闭（`AGENT_PERMISSION_INTERSECTION_ENFORCE=false`），所以不阻断 P0/P1，但 **P3 enforce 前必须完成**，否则所有存量 agent 会被全量拒绝。

## R2（细节）通配符在两段结构中的落位未定义

`AgentPermission` 仍是 `resource:action` 两字段结构。对 `*`、`/*`、`menu:*`、`tool:*` 这类声明，`split(":")` 分别得到 1/1/2/2 段，行为不一致。design 只写"支持三段式 + 通配符"，T-09 验收也无法客观判定。

**建议**：在 design 明确 4 种通配符的规范化规则（例如统一展开为三段式前缀），并在 T-09 增加 `*`/`/*` 两个用例。

## R3（文档）`test-report.md` / `checklist.md` 仍未创建

目录当前只有 spec/research/design/tasks/review 五份文件。tasks 中 T-07/T-18/T-24/T-30 均写"写进 test-report，待人工执行"。这不阻断编码，但建议在 code 启动时先建两个空骨架，避免验收记录无处落。

## R4（清理）`SessionContext` 回退分支是死代码

design §2.4 写"`SessionContext` 降级为 null 时的回退并打告警"，但该单例从未被赋值（无 `setCurrentSession` 调用方）。保留回退会给实现者造成"它可能有效"的误导。**建议明确标注废弃并删除回退分支。**

---

# 3. 运行日志一致性核对

样本：`logs/agentskills-runtime-20261117-201443.log`（11/17 20:14 起）

| 核对项 | 日志证据 | 与设计是否一致 |
|---|---|---|
| 只有一个 MainAgent 定义被加载 | L272/L275 `Loaded agent: MainAgent (MAIN)`、`Main agent loaded` | ✅ 与"改造前单例"现状一致 |
| WebMCP 解析到固定 agent UUID | L1057 `resolved agent UUID=4dfc6252-97ed-4f90-9518-617461ac11af for MainAgent` | ✅ 与 `4dfc6252…` 双身份 v1 帐号一致 |
| 是否存在委托/instance 行为 | 无 `delegation`/`ins` 相关日志 | ✅ 符合"委托尚未实现"的预期 |
| 是否有跨用户串号证据 | 日志为单用户会话，未见多 userId 交替 | ⚠️ 日志不足以证明多用户安全，P0 必须靠 T-07 的 A/B 并发用例实测 |
| 401/403 | 仅命中菜单项 `403`（`Found child menu 403`），非鉴权失败 | ✅ 无回归 |
| agent token 自动注入 | 未见 `Auto-injected Authorization`、未见 `TokenManager Token set` | ⚠️ 与源码一致（`SessionContext` 从未设置），但说明**当前出站调用实际无 token**，B6 必须解决后才会生效 |

**结论**：日志与"单例 MainAgent + 无委托 + 无出站 token 注入"的代码现状完全吻合，没有发现与 v1.2 设计冲突的运行行为；但日志**不能替代** P0 的多用户并发验证。

---

# 4. 前端影响结论：确认零改动

| 核查项 | 结果 | 证据 |
|---|---|---|
| 前端是否消费 `agent_access_token` | **否**，`apps/web-admin/src` 全目录 0 匹配 | Grep `agent_access_token|agentAccessToken|agentToken|agent_user_id` 无结果 |
| 全局请求携带哪个 token | 只携带 `getToken()`（人类 JWT） | [interceptor.ts:59-L72](file:///D:/UCT/projects/uctoo/apps/web-admin/src/api/interceptor.ts#L59-L72) |
| SSE 订阅键 | 写死 `webmcp-default` | [useTinyRobotChat.ts:169](file:///D:/UCT/projects/uctoo/apps/web-admin/src/composables/useTinyRobotChat.ts#L145-L170) |
| 工具调用下行通道 | `connectSSE(sessionId)` 用后端返回的 sessionId | [App.vue:376-L400](file:///D:/UCT/projects/uctoo/apps/web-admin/src/App.vue#L376-L400) |

**结论**：v1.2 的"委托 token 不下发前端 + SSE 键保持 `webmcp-default`"决策与前端现状完全兼容，**web-admin 确实零改动**，REQ-9.4 成立。前提是 B6 解决时不要改动 SSE 通道键。

---

# 5. 进入编码的闸口清单

## 必须先完成（阻塞）
- [ ] **B6**：确定 token 存储键与取用键统一口径，并写入 design §2.4/§3.3、REQ-9.1、tasks T-06/T-13 验收；同时把"SSE 通道键"与"token 键"拆成两个概念。

## 建议同步补齐（不阻塞 P0，阻塞 P3）
- [ ] **R1**：存量 `agents.permissions` 两段式声明的迁移/兼容映射，列入 P3 前置任务。
- [ ] **R2**：4 种通配符的规范化规则 + T-09 增加用例。
- [ ] **R4**：标注 `SessionContext` 废弃，删除回退分支。

## 可以立即启动
- [ ] P0（T-01 ~ T-07）：`_sessions` 改 `u:{userId}`、`setSessionInfo` 写真实 userId、SSE 键不变、A/B 并发冒烟。P0 不依赖委托 token，只要 B6 的键决策不推翻 `u:{userId}` 方向即可并行。
- [ ] 建 `test-report.md` / `checklist.md` 骨架（R3）。

---

# 6. 总评

| 维度 | v1 | v1.2 |
|---|---|---|
| 需求覆盖 | 完整 | **完整**（新增 REQ-8/9、威胁模型、错误码） |
| 设计自洽 | 中（3 处冲突） | **良**（B1–B5 全解，仅剩 B6 一处键冲突） |
| 可实施性 | 不足 | **基本可实施**（补 B6 即可） |
| 完备性 | 中 | **良**（缺存量迁移与测试骨架） |

**一句话结论：v1.2 已达到"补一个 B6 决策即可开始编码"的水准；建议先花一次修改确认 B6，然后直接启动 P0。**

> 本报告为静态复核，未执行编译与运行时并发测试；所有判断基于 2026-11-21 工作区快照。
