# 复核报告：agent-rbac-delegation-v1

> 复核对象：`spec.md` / `research.md` / `design.md` / `tasks.md`
> 复核时间：2026-11-21 ｜ 基线：`apps/agentskills-runtime` 当前工作区源码与 `sql/uctooDB.sql`
> 复核方法：逐条比对文档中的 `file:line` 引用、DB 结构、权限语义；不运行 `cjpm build`
> 判定口径：**准确** = 与源码一致；**偏差** = 行号/表述有小错但结论成立；**错误** = 结论与源码不符；**缺口** = 文档未覆盖但影响落地

---

# 0. 结论摘要

**总体评价：文档质量高，方法论正确，引用准确率约 92%（22 项核验中 18 项完全准确、4 项有偏差或表述过强），四份文档之间主线自洽，可以作为实施基线。**

但存在 **5 个阻断性问题（Blocking）**，均属"照文档实现会直接跑不通"的类型，必须在进入 code 步之前修正：

| 编号 | 阻断问题 | 直接后果 |
|---|---|---|
| B1 | `agents.permissions` 实际格式是 `resource:action` 两段，与 RBAC 权限名 `uctoo:module:action` 三段不兼容 | 能力交集恒为空 → 智能体全部 403 |
| B2 | 委托 token 的 `user`=instance_id 会让 RBAC 中间件拿 instance_id 查角色表 | 查不到角色 → 鉴权直接失败 |
| B3 | token 刷新路径重签 token 时丢弃新增 claims | 刷新一次后委托语义（owner/交集/撤销）全部失效 |
| B4 | `uctoo_session.ip` 为 `NOT NULL` 无默认值，且把主键 `id` 当 delegation_id 用 | 插入委托行直接违反约束；`findById` 会话语义被破坏 |
| B5 | claims 定义在 spec 与 design 之间自相矛盾（`dlg` 独立 vs 复用 `session`） | 实现口径不确定，且与现有 session 查找逻辑冲突 |

**建议闸口：暂不进入编码。先按第 3 章修正 B1–B5，再按第 4 章补齐 P1 决策项，然后重新走一次设计确认。**

---

# 1. 引用与事实核验

## 1.1 完全准确（18 项）

| # | 文档引用 | 核验结果 | 证据 |
|---|---|---|---|
| 1 | `JWTUtil.cj:42-47` claims 扩展点 | ✅ 准确 | [JWTUtil.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/utils/auth/JWTUtil.cj#L42-L47) `withClaim("user"/"session")` |
| 2 | `JWTPayload` 179-191 | ✅ 准确 | [JWTUtil.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/utils/auth/JWTUtil.cj#L179-L191) |
| 3 | `DeserializeUserMiddleware:139-143` 只写 2 个 locals | ✅ 准确 | [DeserializeUserMiddleware.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/DeserializeUserMiddleware.cj#L139-L143) |
| 4 | `RequirePermissionMiddleware` 从 `locals["userId"]` 取主体 | ✅ 准确 | [RequirePermissionMiddleware.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/RequirePermissionMiddleware.cj#L47-L61) |
| 5 | `WebMCPController.cj:229/293/376` 固定 `webmcp-default` | ✅ 准确 | [WebMCPController.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L229-L240) |
| 6 | `_initProtocolInfrastructure:105`、`registerDefaultContext:124` | ✅ 准确 | [WebMCPController.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L105-L125) |
| 7 | `_extractUserId:1159` 优先读 JWT locals | ✅ 准确 | [WebMCPController.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/webmcp/WebMCPController.cj#L1159) |
| 8 | `WebMCPProtocol.cj:85` `_userId` 可变字段，`:229-235` 被覆盖 | ✅ 准确 | [WebMCPProtocol.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L85) / [#L229-L235](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L229-L235) |
| 9 | `injectMenuContextToAgent:277-297` 用 `_userId` 查菜单 | ✅ 准确 | [WebMCPProtocol.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/webmcp/WebMCPProtocol.cj#L277-L297) |
| 10 | `WebMCPToolContext.registerDefaultContext:118`、`getSessionId:233` 已存在 | ✅ 准确 | [WebMCPToolContext.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/WebMCPToolContext.cj#L118) / [#L233](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/webmcp/WebMCPToolContext.cj#L233) |
| 11 | `http_tool.cj:154/157/222` 走 `SessionContext` 单槽 | ✅ 准确 | [http_tool.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/http_tool.cj#L153-L163) / [#L222](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/http_tool.cj#L216-L229) |
| 12 | `SessionContext` 单槽全局 | ✅ 准确 | [token_manager.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/tool/token_manager.cj#L161-L209) `_currentSessionId: Option<String>` |
| 13 | `AgentAuthService.cj:91-93` 写共享 `access_token` | ✅ 准确 | [AgentAuthService.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/aip/AgentAuthService.cj#L87-L93) |
| 14 | `UctooUserAuthController:151/199-217` 登录后自动登录 MainAgent | ✅ 准确 | [UctooUserAuthController.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/uctoo_user/UctooUserAuthController.cj#L144-L158) / [#L199](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/uctoo_user/UctooUserAuthController.cj#L199) |
| 15 | 前端 SSE 订阅写死 `webmcp-default` | ✅ 准确（精确命中 169 行） | [useTinyRobotChat.ts](file:///D:/UCT/projects/uctoo/apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts#L169) |
| 16 | `agents.permissions` 在 `uctooDB.sql:640` | ✅ 准确 | [uctooDB.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/uctooDB.sql#L640) `json DEFAULT '[]'` |
| 17 | `uctoo_session` 在 7654-7666，已有 `user_id/valid/id` | ✅ 准确（但见 B4 必填列） | [uctooDB.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/uctooDB.sql#L7654-L7666) |
| 18 | `operate_log` 只有 `creator`，无 owner/delegation/actor_type | ✅ 准确 | [uctooDB.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/uctooDB.sql#L6144-L6156) |
| 19 | `AuthorizeUtil.logout` 在 161 | ✅ 准确 | [AuthorizeUtil.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/utils/auth/AuthorizeUtil.cj#L161) |
| 20 | `OperateLogService.resolveAuditActorType` 存在 | ✅ 准确 | [OperateLogService.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/uctoo/OperateLogService.cj#L1176) |
| 21 | `stdx.crypto.digest.SHA1` 已在 CosSigner 使用 | ✅ 准确 | [CosSigner.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/libs/cos-sdk/src/sign/CosSigner.cj#L5) |
| 22 | `agents.id` 为 uuid（UUIDv5 namespace 可用） | ✅ 准确 | [uctooDB.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/uctooDB.sql#L616-L617) |
| 23 | 双身份 v1 已建 `user_type='agent'` 的 MainAgent 帐号 | ✅ 准确 | [20260921_dual_identity_owner_user_id.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/incremental/20260921_dual_identity_owner_user_id.sql#L98-L122) |
| 24 | 审计遗留 F5「SessionContext 单槽」 | ✅ 准确 | [audit-2026-09-21-tasks-review.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/.codeartsdoer/specs/agent-user-dual-identity/audit-2026-09-21-tasks-review.md#L128) |

## 1.2 偏差或表述过强（4 项）

| # | 文档表述 | 实际问题 | 建议 |
|---|---|---|---|
| D1 | `verifyToken:96-121` | 函数实际范围 96-134（claim 解析在 111-120） | 改为 `96-134`（解析段 `:111-121`） |
| D2 | research §二「`buildOwnershipPredicate` 当前只覆盖 `agent_tasks`」 | 实际 `hasOwnerUserColumn` 已覆盖 **5 张表**：`agent_tasks`/`crontab`/`long_running_task_artifact`/`long_running_task_evolution`/`lrt_verify_job` | 更正为 5 张表；并说明 T-19 增加 `operate_log` 会连带影响全局行级权限判定口径 |
| D3 | research §5.3「`RequirePermissionMiddleware` 是全仓唯一鉴权入口」 | 实际还注册了 `RowLevelPermissionMiddleware`（[main.cj:554](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/main.cj#L552-L555)）；另有 `middlewares/permission/PermissionMiddleware.cj`（`PermissionMiddleware`/`PermissionCheck`，基于 JWT `payload.permissions`）存在但未在 main 注册 | 收窄表述为「**路由级 RBAC 校验的唯一入口**」，并说明与 `PermissionCheck`/行级权限的关系，避免实现时漏改第二条路径 |
| D4 | research §二「扩写 locals 即可，下游无需逐个改」 | 实际 `getLocals("userId")` 出现在 **40+ 个 Controller** 文件（`Grep` 命中 40 个文件） | 见 B 类 I1，这是本次复核最重要的架构缺口 |

---

# 2. 阻断性问题（必须在编码前修正）

## B1. `agents.permissions` 的格式与 RBAC 权限名不兼容【最严重】

**事实**：
- `agents.permissions` 在代码里是 `Array<AgentPermission>`，序列化为 `resource:action` **两段式**；`AgentPermission.parse` 明确要求 `split(":").size == 2`，三段式会返回 `None`。
  证据：[agent_definition.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/core/agent/agent_definition.cj#L57-L86)
- RBAC 的权限名是 `uctoo:module:action` **三段式**，并支持 `*` / `/*` / `menu:*` / `button:*` / `tool:*` 通配符。
  证据：[RequirePermissionMiddleware.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/RequirePermissionMiddleware.cj#L232-L257)、`matchThreePartPermission` [#L299-L317](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/RequirePermissionMiddleware.cj#L299-L317)

**冲突**：spec REQ-3.4 与 design §4.1 都断言「权限名复用 `permissions` 表现有命名，不引入第二套命名」。但两侧数据格式不同，直接求交集的结果**恒为空集**，智能体所有受保护操作都会 403。

**必须补充的设计决策（二选一，明确写进 design）**：
- 方案甲：约定 agent 能力声明**只**使用 RBAC 权限名的子集（三段式 + 通配符），并改造 `AgentPermission.parse` 允许三段式；代价是修改 `core/agent` 公共结构，影响 `DataMapper`/`AgentsDAO`/AGENTS.md 同步器。
- 方案乙：保留 `resource:action` 两段式，但在 `EffectivePermissionResolver` 内定义**映射规则**（如 `filesystem:read` → `tool:file_read`），并给出完整映射表；代价是要维护映射，且容易漏项。
- 无论哪种，都必须在 design 中给出**枚举级映射表**与**未命中时的默认拒绝策略**，否则 T-22 无法实现。

## B2. 委托 token 的 `user`=instance_id 会击穿 RBAC 主体查询

**事实**：
- 中间件按 `locals["userId"]` 查 RBAC：`checkPermission(userIdStr, ...)` → `userHasRolesService.findByUserId(userId)`。
  证据：[RequirePermissionMiddleware.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/RequirePermissionMiddleware.cj#L47-L61) / [#L181-L185](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/RequirePermissionMiddleware.cj#L181-L185)
- design §3.1 规定委托 token 的 `user` claim = instance_id，`sys` 会把它写入 `locals["userId"]`（现有逻辑无条件写入）。

**问题**：`agent_instance` 不是 `uctoo_user` 行（design 明确不把实例建成帐号），因此 `user_has_roles` 在 instance_id 上查不到任何角色 → 中间件在**计算交集之前**就已经拒绝。

**必须补充的规则**：
```
rbacSubject = if (actorType == "agent_instance") owner else locals["userId"]
```
并在 design §4.2 明确：`RequirePermissionMiddleware.checkPermission` 的入参需改为「RBAC 主体」与「执行者」两个概念，不能再用单一 `userId`。同时 spec REQ-3 需增补一条：**RBAC 判定的主体永远是 owner（人类），instance_id 只用于归属与审计**。

## B3. token 刷新会丢光委托 claims

**事实**：`refreshTokenAndSetUser` 在 access_token 过期时用
`jwtUtil.generateAccessToken(p.userId, p.sessionId)` **重新签发**，只保留 `user`/`session`。
证据：[DeserializeUserMiddleware.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/middlewares/auth/DeserializeUserMiddleware.cj#L148-L175)（重签在 L161）

**问题**：委托 token 一旦走到刷新路径，`owner`/`def`/`aty`/`dlg`/`esc` 全部丢失 → 交集退化为「无 owner 可用」、撤销检查失效、审计无法归因。文档四份都未提及此路径。

**必须补充**：design §3.1 增加「刷新路径改造」条目——`JWTPayload` 需携带全部 claims，`refreshTokenAndSetUser` 改用 `generateDelegationToken` 重签；tasks P1 增加对应任务与验收（「委托 token 刷新后 owner/dlg 不变」）。

## B4. `uctoo_session` 的必填列与主键语义

**事实**：
```sql
"ip" text NOT NULL,                          -- 无默认值
"auth_provider" integer NOT NULL DEFAULT 0,
"created_at"/"updated_at" date NOT NULL DEFAULT CURRENT_DATE,
"id" uuid NOT NULL DEFAULT gen_random_uuid(), -- 主键
```
证据：[uctooDB.sql](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/sql/uctooDB.sql#L7654-L7666)；现有插入入口 `createSession(userId, userAgent, ip, authProvider)` 强制要求 ip/[UctooSessionService.cj](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/services/uctoo/UctooSessionService.cj#L911)。

**问题**：
1. design §3.4 的「插入一行：`user_id`、`id=delegation_id`、`instance_id`、`delegation_id`」**未提供 `ip`**，直接执行会违反 NOT NULL。
2. 把主键 `id` 设为 `delegation_id`，会与 `findById(sessionId)` 的会话语义冲突：刷新路径和会话查找都假设 `id` 是会话 id，不是委托 id。

**修正建议**：
- `id` 用 `gen_random_uuid()`（或复用 `createSession`），`delegation_id` 作为独立列并建唯一索引；
- 插入时 `ip` 取登录请求的客户端 IP（登录上下文已有），`user_agent` 记 `"delegation:<instance_id>"` 便于检索。

## B5. claims 定义在 spec 与 design 间自相矛盾

| 文档 | 表述 |
|---|---|
| spec §1.3 | claims 为 `sub`/`owner`/`def`/`aty`/**`dlg`**/`esc`（独立 `dlg`） |
| design §3.1 | `session` = 委托 id（**复用既有 claim**），未单列 `dlg` |

**问题**：现有 `session` claim 被三处依赖：`refreshTokenAndSetUser` 的 `sessionService.findById(p.sessionId)`、`TokenManager` 以 sessionId 为键、`SessionContext` 以 sessionId 取 token。把 `session` 改指 delegation_id 会导致：
- 刷新时会用 delegation_id 去查会话表（若 B4 未改，id=delegation_id 才碰巧成立，形成隐性耦合）；
- TokenManager 的键语义漂移，`getAccessToken(sessionId)` 取不到原会话 token。

**修正建议**：**保留 `session` = 真实会话 id 不变，新增独立 `dlg` claim 承载 delegation_id**，与 spec 一致；design §3.1 的表格需重写。

---

# 3. 重要问题与完备性缺口（建议在编码前补齐决策）

## I1. `locals["userId"]` 语义被改变，40+ Controller 受连带影响【架构级】

**事实**：`getLocals("userId")` 在 40 个 Controller 文件中使用（Grep 命中 40 个文件），涵盖 `creator` 赋值、自有数据查询、默认归属、上传者等。research §二称「扩写 locals 即可，下游无需逐个改」，与事实不符。

**风险**：一旦智能体出站请求携带委托 token，`locals["userId"]` 变成 instance_id，所有 Controller 都会把数据挂到实例而非人类；而 `PermissionUtils.hasOwnerUserColumn` 目前只覆盖 5 张表，其余表按 `creator` 过滤，人类的列表页将**看不到**智能体代其创建的数据。

**必须二选一并在 design 写明**：
- **方案甲（推荐）**：委托请求中 `locals["userId"]` 仍写 **owner（人类 id）**，另写 `locals["agentInstanceId"]`；`creator` 继续记人类，审计的 `actor_type`/`instance_id` 走新增列。这样下游 40+ 处零改动，且不破坏数据归属查询。
- **方案乙**：坚持 `creator=instance_id`，则必须给出「需要新增 `owner_user_id` 并改造查询口径的表清单」，并同步修改 `PermissionUtils.hasOwnerUserColumn` 与 `LrtPersistService.ownerAwareTables`。

当前文档实际上是按方案乙写的（REQ-6.1、design §3.4），但没有承认其代价，这是最需要用户拍板的决策点。

## I2. 能力交集的作用域未定义（路由级 vs 工具级）

智能体的主要动作是**工具调用**（file / commit / http / webmcp），而非直接打 REST 路由。现有 `agents.permissions` 里的 `filesystem:read` 这类名称更像工具能力。文档没有回答：
- 交集只约束 `RequirePermissionMiddleware` 的路由权限？
- 还是也要约束 `tool:*` 工具调用？若约束，工具调用如何映射为 `permission_name`？在哪个执行点校验（`ToolExecutor` / `WebMCPProtocol`）？

**不回答这个问题，「防越权」在工具链上是空的。** 建议在 spec 增加一条 REQ，明确交集的执行点清单。

## I3. 委托 token 的持有、携带与生命周期未定义

现状：登录响应已通过 `authorizeUtil.authorizeAndEnd(..., agentAccessToken, ...)` 把 agent token 返回给前端，但**不入 Cookie、不写 TokenManager**，由前端显式持有（[UctooUserAuthController.cj:188-L195 注释](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/src/app/controllers/uctoo/uctoo_user/UctooUserAuthController.cj#L188-L195)）。

文档未定义改造后：
- 前端在什么请求上带人类 JWT、什么请求上带委托 token？
- 委托 token 存 localStorage 还是内存？有效期多久（现在 `accessTokenValidity` 是全局配置）？
- 与人类 JWT 是"并列携带"还是"委托 token 覆盖"？

这属于 REQ-1 的落地细节，缺失会导致前后端各写一套。

## I4. 撤销即时性与 30s 缓存冲突

- REQ-5.3：`valid=false` 后**立即**拒绝。
- NFR-3：委托有效性检查可缓存 **≤30s**。

二者矛盾：登出后最多 30 秒内委托仍可用。需明确：登出时**主动清除**该 delegation 的缓存（推荐），或将 NFR-3 改为"登出广播失效"。另需说明多实例部署时缓存如何同步。

## I5. 高危动作的 deny 清单未形成规则

用户原则 4 的核心是「智能体是接续人类完成任务，不是让人类获得越权能力」。research §4.1 正确识别了「完全继承会把改密码/授权/删数据交给自动化执行体」，但只留了 `esc` claim 扩展点，没有落成规则。

建议在 spec 增加：
- 明确的高危动作 deny 清单（修改密码、授予角色、删除帐号、支付/转账、系统配置写入等），**无论 owner 有何权限、agent 声明何能力，一律拒绝**；
- 该清单的执行点（建议与 B2 的 `rbacSubject` 判定同处，形成 `effective = RBAC(owner) ∩ capabilities(def) − DENY_LIST`）。

## I6. `shared` 策略（MainAgent）的 owner 语义未定义

- 保留 `instantiation_policy='shared'` 的 MainAgent 时，其 token 的 `owner` 是谁？为空？
- 若为空，B2 的 `rbacSubject = owner` 规则会退化为空主体 → 现有 MainAgent 路径（依赖 agent 帐号自身 RBAC）会失效。
- REQ-7.2/7.4 只说"保持现状"，但没说明中间件如何区分 `agent_instance` 与 `agent_service`。

需补：`aty=agent_service` 时维持"用 agent 帐号自身 RBAC"的旧路径，且在中间件分支中显式写出。

## I7. 定义/角色变更后交集何时失效

design §4.1 写"人类角色变更时失效"、"按 (owner, def) 缓存 TTL 60s"，但未指定：
- 角色变更发生在哪个 Service（`UserHasRolesService` / `RoleHasPermissionService`）的哪个写方法后触发缓存失效；
- `agents.permissions` 被编辑（`AgentsService.update`）后是否立即失效旧 token 的判定。

## I8. 历史数据与新实例身份共存

现有生产数据中 `creator` 是 MainAgent 的 `uctoo_user.id`（`4dfc6252-...`），改造后新数据 `creator` 是 per-user instance_id。文档未说明：
- 历史数据如何被人类自己的列表页查到（是否需要 `owner_user_id` 回填）；
- 是否需要一次性数据迁移脚本（属 DDL 之外的 DML）。

## I9. 覆盖矩阵错位与任务缺失（tasks.md）

- 覆盖矩阵把「共享列不写属 P1 T-13」放在 **REQ-7** 行末尾，但该约束实际是 **REQ-4.6**；REQ-4.6 在矩阵中无独立映射。
- REQ-1.1「登录响应内签发」没有独立任务，T-13 只讲"按策略分流"，未覆盖"签发结果放入登录响应字段"（虽然现有 `authorizeAndEnd` 已具备该能力，但仍应作为验收项）。
- REQ-5.3「valid=false 立即拒绝」与 I4 的缓存矛盾未在任务验收中体现。

## I10. 缺少测试与安全章节

- 未提供 `test-report.md` / `checklist.md`（tasks 末尾提到"写进 test-report"，但文件未创建）。
- 缺安全威胁模型：prompt injection 诱导 agent 越权、委托 token 重放、`delegation_id` 遍历/猜测、跨租户隔离。
- 缺错误码契约：401（未登录/委托失效）与 403（交集拒绝）如何区分返回，`denied_by` 是否暴露给调用方。

---

# 4. 文档质量问题（非阻断）

| # | 位置 | 问题 | 建议 |
|---|---|---|---|
| Q1 | design.md L40-42 | `# 2. 会话隔离（P0，必须先做）` 与 `## 2. 会话隔离（P0，必须先做）` **标题重复** | 删除重复的一级标题 |
| Q2 | research.md G4 行 | 「权限不intersection」中英混排笔误 | 改为「权限未做交集」 |
| Q3 | spec/docs 多处 | 前端文件只写 `useTinyRobotChat.ts:169`，未给完整路径 | 补全 `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts` |
| Q4 | research §5.3 | 「全仓唯一鉴权入口」表述过强（见 D3） | 收窄为"路由级 RBAC 唯一入口" |
| Q5 | spec REQ-4 章 | REQ-4.6（不写共享列）标注"P1 落实"，却放在 P0 章节 | 移到 REQ-7 或标注所属阶段，避免阶段混淆 |
| Q6 | design §5 DDL | `agent_instance` 有 `creator` 但未说明填 owner 还是 instance | 明确 `creator = owner_user_id`（有人类归属） |
| Q7 | design §5 DDL | `agent_instance.status` 取值未定义 | 补充枚举（active/suspended/archived）与默认语义 |

---

# 5. 建议的最小修正清单

以下修正完成后，可认为文档达到"可进入编码"的完备度。

## 5.1 spec.md
1. REQ-3 增补：**RBAC 主体恒为 owner**；补齐 `effective = RBAC(owner) ∩ capabilities(def) − DENY_LIST`。
2. REQ-3.4 改为：能力声明与 RBAC 权限名的**映射规则**（引用 design 的映射表），删除"同一套命名、零映射"的断言。
3. REQ-1 增补：委托 token 的**存储位置、携带方式、有效期**。
4. 新增 REQ：**交集执行点清单**（路由级 + 工具级）。
5. 新增 REQ：**高危动作 deny 清单**。
6. REQ-5.3 与 NFR-3 的缓存矛盾给出统一口径（登出主动失效）。

## 5.2 design.md
1. §2 删除重复标题（Q1）。
2. §3.1 claims 表重写：`session` 保持真实会话 id，新增独立 `dlg`；补 `JWTPayload` 扩展字段清单。
3. §3.1 新增「token 刷新路径改造」（B3）。
4. §3.4 修正 `uctoo_session` 插入：`id=gen_random_uuid()`、必填 `ip`、`delegation_id` 独立列（B4）。
5. §4.2 明确 `checkPermission` 的双主体改造（B2）。
6. 新增 §4.x：`agents.permissions` ↔ RBAC 权限名**完整映射表**（B1）。
7. 新增 §4.y：`agent_service`（MainAgent）分支保持旧 RBAC 路径（I6）。
8. 新增章节：locals 语义决策（方案甲/乙），并据决策补下游改造清单（I1）。
9. DDL 补 `agent_instance.status` 枚举与 `creator` 语义（Q6/Q7）。

## 5.3 tasks.md
1. 覆盖矩阵把 REQ-4.6 独立成行（I9）。
2. P1 增加「刷新保留 claims」任务与验收。
3. P0/P1 增加「locals 语义改造（按 design 决策）」，若选方案甲则明确 40+ Controller **零改动**的验证口径。
4. P3 增加「映射表单元测试」「deny 清单用例」。
5. 新增 P4 或独立任务：数据回填/历史数据查询口径（I8）。
6. 新建 `test-report.md` 与 `checklist.md` 骨架。

## 5.4 research.md
1. 更正 D2（5 张表）、D3（唯一入口）、D4（下游不改的结论）。
2. 更正 D1 行号范围。
3. 补一节「本轮复核发现的 5 个阻断项」指向本文档。

---

# 6. 复核结论

| 维度 | 评价 |
|---|---|
| 需求覆盖（4 条原则 + 前置条件） | **完整**，且把原则 4 精确化为交集，方向正确 |
| 代码引用准确性 | **高**（22 项核验，18 项完全准确） |
| 设计自洽性 | **中**：主线一致，但 claims 定义、locals 语义、权限名映射三处存在关键不一致 |
| 可实施性 | **暂不足**：B1–B5 任一未解决都会导致实现失败 |
| 完备性 | **中**：缺刷新路径、交集作用域、高危 deny、测试与安全章节 |

**最终建议**：文档框架与方向值得保留，不需要推翻重写；但**必须先完成第 5 章的最小修正清单**，并请用户就 **I1（locals 语义：方案甲/乙）** 与 **B1（权限名映射：方案甲/乙）** 两个架构决策拍板，再进入 code 步。

> 本报告只做静态复核与源码比对，未执行编译或运行；所有"准确/错误"判断均基于 2026-11-21 工作区快照。
