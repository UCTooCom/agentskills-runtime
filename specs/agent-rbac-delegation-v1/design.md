# 设计方案：RBAC 委托式智能体身份与权限

> SDD 工程：`agent-rbac-delegation-v1` · design 步 · 2026-11-21 · **v1.4（进入编码版）**
> 已确认决策：能力交集 / 复用 `agents.permissions` / 默认 `per_user` / 先修串号再上委托
> / **locals 主体仍是人类** / **parse 支持三段式** / **claims 收敛(user=人类+dlg+ins)** / **委托 token 服务端内部持有**
> / **SSE 传输键固定 `webmcp-default`；token 键由 per-agent `AgentSessionContext` 派生，不进 `WebMCPToolContext`**。
> v1.2 变更：并入 review B1–B5 的字段级修正、runtime 日志核对、completion/前端交叉结论。
> v1.3 变更（据 `review-v2.md` + 二次 grep 核实）：解 B6 双键冲突、R1 存量权限迁移、R2 通配符规范化、R4 `SessionContext` 废弃、R3 测试骨架。
> v1.4 变更（编码前架构复核）：v1.3 的 `getTokenKey()` 仍挂在全局默认绑定上，A/B 并发会取到最后请求的 userId，AC-9 token 隔离不成立。用户拍板改为复用 LRT 工厂范式，把 per-agent `AgentSessionContext` 注入 `HttpTool`；`WebMCPToolContext` 不再承担 token 键职责。
>
> **v1.5 勘误**：本文 §2.0 / F-a / F-b / §2.4 中「SSE 键固定 `webmcp-default`」的前提已随聊天页改造失效。当前活跃链路是 `useWebmcpChatRuntime` → POST `completion/complete`（body 携带独立 `sessionId`）→ 消费响应流；真并发实测证明固定键会串号。v1.5 保留 v1.4 的 protocol 分实例 + token 键来源分离，把 SSE/事件桥/任务归属统一改为按前端 sid 隔离。本文历史推演保留作决策记录，不再作为实现依据；实现口径以 `test-report.md §3E` 为准。
>
> **v1.6 勘误（2026-11-24，P1 编码期实测）**：
> ① **§3.2 instance_id 派生改法**：原写「用 `stdx.crypto.digest.SHA1` 手写标准 UUIDv5(namespace = `agent_def_id`, name = user)」。实测工程内 `f_util.UUID.sha1(String)`（`libs/fountain/f_util/src/uuid.cj:352-376`）只做 `SHA1(value)` 加 version/variant 位重排，**不接受 namespace**，且 `UUID.values` 为 private（`uuid.cj:37`），`UUID.parse(defId)` 后取不到 namespace 字节。实现改为复用 `UUID.sha1(defId + "|" + userId)`，仍是确定性 version-5 形状 UUID，满足 T-12「A/B 不同、稳定、可复现」三条验收；不与外部 UUIDv5 生成器互操作，故不做字节级标准对齐。
> ② **§3.3 签发时点后移**：原写「在 `autoLoginMainAgent` 内调 `DelegationService.issue`」。实测该时点 `authorizeAndEnd` 尚未建会话，拿不到真实 sessionId。实现改为：Controller 只做策略分流（per_user 返回 defId、不签发共享 agent token；shared 保留旧 D3），实际签发移到 `AuthorizeUtil.authorizeAndEnd` 建会话成功之后，`session` claim 因此写入真实 session id，且不进登录响应。

---

# 1. 设计总览

## 1.1 四条原则如何落到设计

| 用户原则 | 设计落点 |
|---|---|
| ① 统一受控于 RBAC | RBAC 主体永远是人类（`user` claim = 人类 id）；agent 不成为独立授权对象；权限名沿用 `permissions` 表三段式 |
| ② 不显著增加复杂度 | 零新权限表、零新主体类型、零角色继承；只加 1 个"委托"概念；87 个 Controller 零改动 |
| ③ 人类先登录 | 委托签发入口只接受已认证人类 JWT；无 `user`(人类) 不签发；委托 token 服务端内部持有 |
| ④ 不越权、接续人类 | 有效权限 = `[RBAC(人类) ∩ agents.permissions(def)] − DENY_LIST`；`creator` 仍记人类、执行者另记 `agent_instance_id` |

## 1.2 三层模型（沿用 design-v2，补齐串号层）

```
定义层  agents（1 行/agent，共享）
        ├─ instantiation_policy='per_user'（默认）
        └─ permissions json = 能力声明（三段式权限名数组，含通配符）
              │ UUIDv5(def_id, owner_user_id)
              ▼
实例层  agent_instance（惰性，0 行起；仅干过活的用户有行）
              │ 人类登录时签发委托
              ▼
凭据层  JWT claims(user=人类, session=真实会话, dlg=委托id, ins=实例,
                   def, aty, esc)  ← 服务端内部持有，不下发前端
        + uctoo_session 委托行（可撤销）
              │
会话层（v1.4 键源分离，见 §2.0/§2.4）
        ├─ SSE 传输键 = "webmcp-default"（前后端写死，供 SSE 订阅 + 工具调用 tool_call 推送）
        └─ token 键   = "u:{userId}"（由 per-agent AgentSessionContext.userId 派生，供 TokenManager 存取）
        两键来源必须分离：WebMCPToolContext.getSessionId() 只返回 SSE 键供推送；
        HttpTool 从自身实例持有的 AgentSessionContext 取 userId，不读全局绑定
        protocol 实例 = "u:{userId}" → per-user 独立 WebMCPProtocol 实例（各自持独立 AgentSessionContext）
```

---

# 2. 会话隔离（P0，必须先做）

> **2026-11-21 设计修正**：初稿把问题简化为"把固定的 `webmcp-default` 换成 per-user key"。
> 编码前 grep 核实后确认此假设**错误**，并按本节修正。修正依据均为磁盘源码实测，非推断。

### 2.0 编码前核实到的事实（推翻初稿假设）

| # | 事实 | 证据 |
|---|---|---|
| F-a | 前端聊天主链路的 SSE 订阅**写死** `webmcp-default` | `useTinyRobotChat.ts:169` `?sessionId=webmcp-default&fromTail=1` |
| F-b | 前端那个随机 UUID（`useWebmcpChatRuntime.ts:339` `crypto.randomUUID()`）是 **LRT 会话 id**，不是 WebMCP SSE key，不参与 SSE 订阅 | `useTinyRobotChat.ts` 用固定 key；UUID 走 `addLrtSession` |
| F-c | 后端 protocol 实例、SSE 推送、工具上下文默认绑定**全是单一 `webmcp-default`** | `WebMCPController.cj:229/376`、`WebMCPToolContext.cj:118-135`；日志 `:1871/1942/1985` 全部 `webmcp-default` |
| F-d | 真正的串号点是 `WebMCPProtocol._userId` 这个**可变字段**被后到请求覆盖 | `WebMCPProtocol.cj:85` `private var _userId`；`:229-235` `setSessionInfo` 覆写；`injectMenuContextToAgent:293` 用它查菜单 |
| F-e | `WebMCPToolContext` 的栈/默认绑定改造（Ch0.5）只保证"工具推送不串 SSE 连接"，**不隔离用户身份** | `WebMCPToolContext.cj:40-58` 注释自述 |
| F-f | `WebMCPToolContext.getSessionId(): ?String` **已存在**（`:233`），无需新增 | 实测 grep |
| F-g | `http_tool` token 注入仍走全局单槽 `SessionContext.getAccessToken()` | `http_tool.cj:154/157/222` |
| F-h | 日志实证 `completion/complete` 流式对话主链路 model=`deepseek:deepseek-flash`；菜单查询走人类 id `505cf909…`（151 项） | `20261117-201443.log:1943/1907` |
| F-i（v1.3/B6） | `WebMCPToolHelper.executeToolCall:42/51/74` 用 `ctx.getSessionId()` **既做 tool_call 的 SSE 推送键**，又（在 http_tool 路径）做 token 查询键——一个键身兼两职 | `WebMCPToolHelper.cj:42,51,74` `sseManager.pushMessage(sessionId,"tool_call",…)`；`http_tool.cj:157` |
| F-j（v1.3/B6） | `TokenManager` 以传入 sessionId 为键、`setToken` 直接 `add` 覆盖；`SessionContext.setCurrentSession`（`token_manager.cj:174`）**全仓无调用方**，即 `SessionContext` 恒为 None，http_tool 目前实际取不到 token | `token_manager.cj:53-58,161-209`；全仓 grep `setCurrentSession` 仅定义处 |
| F-k（v1.4 新增，推翻 v1.3 token 落点） | `WebMCPToolContext` 的 `_stack` **全仓无 `setSessionContext` 调用方**，恒为空；真正生效的只有全局单槽 `_defaultBinding`。因此 v1.3 的 `getTokenKey()` 在 A/B 并发下仍取到最后请求的 userId，token 隔离不成立 | 全仓 grep `setSessionContext(` 仅命中 `WebMCPToolContext.cj:102` 定义与注释；`WebMCPController.cj:124` 只调 `registerDefaultContext` |

**结论**：初稿"把 protocol key 改成 per-user"会把前端写死的 `webmcp-default` 订阅与后端新 key 对不上，
导致**全部流式事件丢失**。必须换方案。
**v1.3 追加结论（B6）**：`review-v2` 建议"把 `registerDefaultContext` 参数改成 `u:{userId}`、不影响 SSE"是**错的**——
`getSessionId()` 同时被 `WebMCPToolHelper.cj:74` 用于 tool_call 的 SSE 推送，改键会让工具调用结果推到 `u:{userId}` 通道、
前端（订阅 `webmcp-default`）永远收不到。因此 SSE 键必须保持 `webmcp-default`。

**v1.4 追加结论（编码前复核）**：v1.3 把 token 键放进同一个全局默认绑定，仍是 last-write-wins，
不能支撑 A/B 并发。token 键改由 per-agent `AgentSessionContext` 派生：`WebMCPProtocol` 按用户分实例、
每实例持自己的 `_sessionContext`，`HttpTool` 在注册时拿到该实例引用。SSE 键与 token 键因此**来源分离**，
而不是在同一个单例里换字段名。

### 2.1 修正后的改造原则

SSE **传输通道键**与**用户身份隔离**是两件事，必须解耦：

1. **SSE 通道键保持 `webmcp-default`**（前后端都不改）——这是传输管道，前端订阅写死，改了就断流。
   注：`webmcp-completion/spec.md §5.5` 的"禁止硬编码 key"针对独立 StreamableHTTP 客户端场景；UCToo 是单页嵌入式聊天，
   本工程保留传输 key、按用户分 protocol 实例，实质满足其"不同用户独立 Agent 实例"要求（research 附录 C.3）。
2. **用户身份不放在共享可变字段里**，改为"每次请求从 JWT 解析 → 贯穿整条调用链的显式上下文"。
3. **protocol 实例按用户身份隔离**，每个实例持有自己的 `_userId`，互不覆盖。
4. **（v1.4）SSE 键与 token 键来源分离**：`getSessionId()` 只服务 SSE 推送（返回 `webmcp-default`），
   token 查询走 `HttpTool` 自身持有的 per-agent `AgentSessionContext`（派生 `u:{userId}`）。
   绝不让全局单例的一个键身兼两职（否则要么串号、要么断流）。

### 2.2 方案 A（推荐）：_sessions 按 userId 分实例，SSE 通道不变

```
_sessions: HashMap<String, WebMCPProtocol>
  key = deriveUserKey(req) = "u:" + req.locals["userId"]        ← 只按用户，不按会话
  value = 该用户专属的 WebMCPProtocol 实例（独立 _userId）

SSE 传输（v1.4 键源分离）：
  protocol.setSessionInfo("webmcp-default", "", userId)         ←第三个参数改真实 userId
  WebMCPToolContext.registerDefaultContext("webmcp-default", sseMgr, pendingMgr)
                                                               ←仍为 3 参；只服务 tool_call 的 SSE 推送
  HttpTool(sessionContext: protocol._sessionContext)            ←per-agent 注入，token 键从实例自身取
  SSEEventBridge.initialize(..., "webmcp-default")              ←不变
```

- 每个用户拿到自己的 `WebMCPProtocol`，`_userId` 不再被他人覆盖 → 菜单注入、agent 构造、审计归属都不串。
- SSE 事件仍推到 `webmcp-default`，前端订阅无需改动 → 流式不丢。
- `_extractUserId(req)`（`WebMCPController.cj:1159-1183`）已是"JWT locals 优先 → query → header"，
  **天然防伪造**；但为杜绝歧义，`deriveUserKey` 直接读 `req.locals["userId"]`，不经 query/header 降级。
- 会话淘汰：按 `u:` 前缀维度清理，超时逻辑沿用现有 cleanup。

**风险与缓解**：
- 同一用户多标签页会共用同一 protocol 实例（会话上下文仍共享）→ P0 只解决"跨用户串号"，"同用户多标签串会话"列为已知限制，留待 P2 按 LRT sessionId 再细分。
- `_sessions` 目录随用户数增长 → 复用现有超时清理；必要时加 LRU 上限。

### 2.3 方案 B（备选，改动面更大）：身份显式贯穿调用链

若要求"同用户多标签也隔离"，则不依赖 protocol 实例字段，把 userId 作为显式参数从 `handleMessage`
传到 agent 构造、工具执行、审计写入。涉及 `WebMCPProtocol` 大量方法签名与下游调用点，风险高，
本阶段不推荐，留作 P2+ 演进。

### 2.4 token 获取链路（v1.4 键源分离，解 B6 + F-k）

**问题（B6/F-k）**：同一个键被两处消费且诉求相反：
- `WebMCPToolHelper.cj:74` 用 `WebMCPToolContext.getSessionId()` 做 SSE 推送键 → 必须 `webmcp-default`；
- `http_tool.cj:157` 需要 per-user 的 token 键 → v1.3 想放进同一个单例，但该单例只有全局默认绑定（F-k），
  A/B 并发仍会 last-write-wins。

**方案：键源分离**（沿用 LRT 工具注入范式，四处代码改动）

| # | 文件 | 改动 |
|---|---|---|
| 1 | `src/core/agent_session_context.cj` | 已有 per-agent 上下文（userId/sessionId/agentId），无需改动；`WebMCPProtocol.setSessionInfo` 每次请求刷新它（`:235`） |
| 2 | `src/tool/http_tool.cj` | 增加 `sessionContext!: ?AgentSessionContext = None` 命名可选构造参数，实例持有该引用；`invoke` 内由 `userId` 派生 `tokenKey = "u:" + userId`，交 `TokenManager.getAccessToken(tokenKey)`；删 `SessionContext` 死代码回退 |
| 3 | `src/tool/builtin_tools_registry.cj` | `registerAll` / `registerHttpTools` 增 `sessionContext!: ?AgentSessionContext = None`；`HttpTool(sessionContext: sessionContext)` |
| 4 | `src/skill/skill_aware_agent.cj:67` | `BuiltinToolsRegistry.registerAll(_toolManager, sessionContext: Some(_sessionContext))`；每个 agent 的 ToolManager 注册的是持有自身上下文的 HttpTool 实例 |

- `WebMCPToolContext` **不加** `tokenKey`/`getTokenKey()`，保持 3 参 `registerDefaultContext`，只服务 tool_call 的 SSE 推送。
- **R4 落实**：`SessionContext` 全仓无 `setCurrentSession` 调用方（F-j），恒为 None，是死代码。
  **删除** http_tool 里"SessionContext 降级回退 + 告警"分支；取不到 `tokenKey` 时打一条明确日志并按无 token 处理。
- 依赖方向：已核实 `src/core/**/*.cj` 不 import `magic.tool`，`http_tool` 引 `magic.core.AgentSessionContext` 不成环；
  LRT 工厂（`skill_aware_agent.cj:85-92` / `lrt_tool_factory.cj:16-21`）已验证同类注入可行。
- agent token 写共享行（`AgentAuthService.cj:91-93`）：本地委托路径不再写 `uctoo_user.access_token`，
  Interconnection 路径保留（属 P1，P0 不动）。
- token 键与 `_sessions` 的 protocol 键同为 `u:{userId}`，语义一致但对象不同：前者是 `TokenManager` 的键，
  后者是 protocol 实例的键；二者各自从 userId 派生，不共享同一个可变变量。

---

# 3. 委托凭据（P1）

## 3.1 JWT claims 扩展（v1.2 收敛：解决 review B2/B5）

复用 `JWTUtil.generateAccessToken` 的 `withClaim(String)`（`JWTUtil.cj:42-47`），新增：

| claim | 含义 | 示例 | 备注 |
|---|---|---|---|
| `user` | **RBAC 主体 = 已认证人类 id**（不再写 instance_id） | `<human_user_id>` | 复用既有 claim；解决 B2 |
| `session` | 真实会话 id（不改为委托 id） | `<real_session_id>` | 复用既有 claim；解决 B5 |
| `dlg` | 委托 id（**独立新增**） | `<delegation_id>` | 解决 B5；撤销判定键 |
| `ins` | 执行者 = instance_id（**独立新增**） | `UUIDv5(...)` | 审计用，不参与 RBAC |
| `def` | agent 定义 id | `<agent_def_id>` | |
| `aty` | 主体类型 | `agent_instance` / `agent_service` | 分支判定 |
| `esc` | 需人工确认的动作（保留扩展点，本期不实现 UI） | `["delete","export"]` | DENY_LIST 本期硬拒绝 |

**关键约定**：
- `user` = 人类 id，`session` = 真实会话 id，二者语义与老 token 一致 → 刷新路径、TokenManager 键语义都不漂移。
- 不再单设 `owner` claim（与 `user` 冗余，双主体易混淆）；人类归属由 `user` 唯一承载。
- `JWTPayload`（`JWTUtil.cj:179-191`）增加对应字段；`verifyToken:111-121` 解析，缺 claim 返回空串 → 老 token 零影响。
- `DeserializeUserMiddleware.setUserToLocals:139-143`：
  - `locals["userId"]` **仍写 `p.userId`（人类）**——87 个 Controller 零改动的关键（决策 5）。
  - 新增 `locals["agentInstanceId"]` / `agentDefId` / `actorType` / `delegationId`（从 `ins`/`def`/`aty`/`dlg` 读）。

## 3.2 instance_id 派生

```
instance_id = UUIDv5(namespace = UUID.parse(agent_def_id), name = user)
```

- 实现：`stdx.crypto.digest.SHA1`（已在 `libs/cos-sdk/src/sign/CosSigner.cj` 使用 → 无新依赖）取 SHA1(namespace_bytes ‖ name_bytes) 前 16 字节，置 version=5、variant=10x。
- 落库时显式写入派生值，不用 `gen_random_uuid()`；物化入口唯一，按 `UNIQUE(def, owner)` 幂等 upsert。

## 3.3 委托签发入口

`UctooUserAuthController.autoLoginMainAgent`（`:199-217`）改为按策略分流：

- `per_user`（默认）→ 调 `DelegationService.issue(agentDefId, humanUserId)`：算 instance_id → 签委托 token → 建委托 session 行 → 存入 `TokenManager`。
- `shared` → 保持现有单例路径（系统级/AIP/后台 cron 需要，`aty=agent_service` 走旧 RBAC）。
- 签发失败不得阻断人类登录（保留现有"失败绝不阻断"红线，`:147`）。
- **委托 token 不写入登录响应**（`authorizeAndEnd` 的 `agentAccessToken` 字段逐步废弃但不删，前端本就未使用）。

## 3.4 委托撤销与 session 插入（v1.2 修正：解决 review B4）

**插入委托行**（`uctoo_session`，`sql/uctooDB.sql:7654-7666`）：

```sql
-- id 用 gen_random_uuid()（主键，不复用 delegation_id）
-- ip 为 NOT NULL 无默认值，必须显式给值（登录请求客户端 IP；取不到沿用现有 'unknown' 口径）
INSERT INTO uctoo_session (id, user_id, ip, user_agent, auth_provider,
                           delegation_id, instance_id, valid)
VALUES (gen_random_uuid(), $human_user_id, $client_ip,
        'delegation:' || $instance_id::text, 0,
        $delegation_id, $instance_id, true);
```

- `delegation_id` 是**独立列**（`uuid`），建部分唯一索引 `WHERE deleted_at IS NULL`；不再把主键 `id` 当委托 id。
- `ip` 取登录请求客户端 IP，取不到时沿用日志实证的 `unknown`（`20261117-201443.log:1412`），不违反 NOT NULL。
- `user_agent = 'delegation:<instance_id>'` 便于检索。

**撤销**：
- `AuthorizeUtil.logout` 增加 `invalidateDelegationsForUser(userId)`：把该 user 名下委托行 `valid=false`，并主动清除这些 `delegation_id` 的有效性缓存（REQ-5.3 即时性优先于 NFR-3 的 30s 缓存）。
- 中间件对 `aty=agent_instance` 的 token 增加委托有效性检查，按 `delegation_id` 缓存 30s（登出主动清）。
- 多实例部署：缓存为进程内，登出广播失效由 `valid=false` + 短 TTL 兜底；跨租户按 owner 作用域隔离。

## 3.5 token 刷新路径（v1.2 新增：解决 review B3）

- 前端 `refreshTokenAndSetUser`（`DeserializeUserMiddleware.cj:148-175`）的 `generateAccessToken(p.userId, p.sessionId)`（`:161`）**只刷新人类 JWT，不触及委托 token**——委托 token 服务端内部持有、短生命、不进该路径（决策 8）。
- 因此 `user`/`session` 语义保持与刷新路径一致，不会出现"刷新后委托 claims 丢失"。
- 若未来委托 token 需要刷新：须在 `JWTPayload` 携带全部 claims，并改用 `generateDelegationToken` 重签，禁止回落到 `generateAccessToken`（会丢 `dlg`/`ins`/`aty`/`def`）。此条列为扩展约束，本期不实现。

---

# 4. 权限交集（P3，shadow mode 先行）

## 4.1 算法（v1.2：加入 DENY_LIST 与双触发缓存失效）

```
effective = [ capabilities(def) ∩ rbacPermissions(user) ] − DENY_LIST
```

判定顺序（短路）：

1. `aty != agent_instance` → 直接走原 RBAC / 旧 agent_service 路径（不进 resolver）。
2. 命中 `DENY_LIST` → 拒绝，`denied_by=deny_list`。
3. `rbacPermissions(user)`（user = 人类）：复用 `RequirePermissionMiddleware` 现有链路（user_has_roles → role_has_permission → permissions），含通配符。
4. `capabilities(def)`：读 `agents.permissions` json 三段式权限名（`AgentPermission.parse` 已改造支持三段式 + 通配符）。
5. 求交 → 不在交集中拒绝，`denied_by=intersection`；在交集中放行。

- 新增 `EffectivePermissionResolver.resolve(ownerUserId, agentDefId)`，按 `(user, def)` 缓存（TTL 60s）。
- **缓存失效双触发**（解决 review I7）：
  - 人类角色变更：在 `UserHasRolesService` / `RoleHasPermissionService` 的写方法后按 `user` 失效。
  - agent 能力编辑：在 `AgentsService.update` 写 `permissions` 后按 `def` 失效。
- 通配符处理与 `docs/uctoo-v4/user-permission-system.md` 一致：`*` / `/*` / `menu:*` / `tool:*`。
- `DENY_LIST` 以常量集中在 resolver，命中只记日志不返回前端。

## 4.2 落点与执行点（解决 review I2）

- **路由级**：挂在 `RequirePermissionMiddleware.checkPermission` 内：`aty=agent_instance` 时先算 effective，再判断 required permission 是否在交集中。
- **工具级**：agent 主要动作是工具调用（file / commit / http / webmcp），在工具执行入口把工具名映射为三段式 `permission_name`（如 `tool:file_read`）后走同一 effective 判定。映射规则：
  - 优先取工具定义自带的 `permission` 字段（三段式）；
  - 无该字段时按 `tool:<tool_name>` 构造；
  - 映射不到时**默认拒绝**（fail-closed），日志记 `denied_by=no_permission_mapping`。
- shadow mode：`config` 开关 `AGENT_PERMISSION_INTERSECTION_ENFORCE=false` 时只记日志不拦截，日志带 `denied_by=intersection(shadow)` / `deny_list(shadow)`。
- 人类 token 路径与行级 `RowLevelPermissionMiddleware` 均完全绕过 resolver，零性能影响。

## 4.3 未命中策略

- 权限名映射未命中、能力声明解析失败、`def` 不存在 → 一律**默认拒绝**（fail-closed），不降级为放行。
- 日志必须记录 `user`/`def`/`required`/`denied_by`，便于 shadow 期调参。

## 4.4 通配符规范化（v1.3/R2）

`AgentPermission` 仍是 `resource:action` 两字段结构，`*`/`/*`/`menu:*`/`tool:*` 的 `split(":")` 结果段数不一（1/1/2/2），
须在 `AgentPermission.parse` 内**统一规范化为三段式谓词**再参与交集：

| 声明写法 | 规范化结果 | 语义 |
|---|---|---|
| `*` | `*:*:*` | 全通（仅系统级 agent 可用；per_user agent 声明此项时按 deny 清单再过滤） |
| `/*` | `*:*` → 视为 `*:*:*` | 兼容旧写法，等同全通，记 warning 日志 |
| `tool:*` | `tool:*:*` | 该资源下所有 action |
| `menu:*` | `menu:*:*` | 菜单类资源全 action |
| `uctoo:agent_skills:read`（三段） | 原样 | 精确权限名，直接匹配 |
| `database.uctoo.agents:read`（点分存量，见 R1） | 见 §4.5 迁移，不在此规范化 |

- 规范化函数 `normalizeCapability(raw): String` 在 `AgentPermission.parse` 内单点实现，T-09 必须对 `*`/`/*`/`tool:*`/三段式各写一个用例。
- 通配符的**匹配方向**：capability 的 `*` 匹配 RBAC required 的任意段；RBAC 侧的 `*` 沿用 `RequirePermissionMiddleware.matchThreePartPermission`（`:299-317`）。

## 4.5 存量能力声明迁移（v1.3/R1，P3 enforce 前必须完成）

**核实到的存量格式比 `review-v2` 预估的更复杂**：不止 `filesystem:read` 这种冒号两段式，
根目录 `AGENTS.md:21-27` 实际用的是**点分两段式** `database.uctoo.agents:read` / `database.uctoo.agent_skills:write` 等。
两种存量格式都无法直接匹配三段式 RBAC 名（`uctoo:database:...`），若迁移遗漏，P3 enforce 后存量 agent 会被**全量拒绝**。

**迁移策略（P3 enforce 前置任务 T-31）**：
1. 盘点：grep 全仓 `agents.permissions` 列 seed、`AGENTS.md`、`skills/*/AGENTS.md` 的 `permissions:` 段，列出全部存量声明。
2. 分类映射（**2026-12-01 实测后修订；初稿假设已被证伪，见下方「勘误」**）：
   - `filesystem:read` / `commit:write` 等冒号两段 → 按工具级映射（§4.2）对应到 `tool:<name>`。
   - `database.uctoo.<table>:read|write|execute`（点分存量） → **resource 即 RBAC 权限名，action 为标注维度**（见勘误）。
   - 无法映射的存量声明 → 默认不授予（fail-closed），并列入待人工确认清单，**不允许静默放行**。
3. DML 迁移脚本落 `sql/incremental/20261121_agent_capability_migrate.sql`（幂等），执行后 `loaddbinfo`。
4. shadow 期（T-29）先观察 `denied_by=intersection` 日志里的存量权限名，据此补齐映射表，再开 enforce。

### 4.5.1 勘误：初稿「点分 → 三段式」映射假设已被实测证伪（2026-12-01）

> 本节为实测后对上文第 2 条中 `database.uctoo.<table>:<action>` → `uctoo:<table>:<action>`
> 这一条映射规则的**作废与替换**。下文「勘误」小节优先于原正文。

**证伪依据（对生产库 `permissions` / `role_has_permission` / `agents` 三表的只读实测）**：

| # | 初稿假设 | 实测事实 | 后果 |
|---|---|---|---|
| 1 | 迁移后权限名为 `uctoo:<table>:<action>` | 库内 `permissions` 表**不存在任何** `uctoo:<table>:<action>` 形态的权限名；`uctoo:` 前缀只覆盖 i18 / lang / permissions / uctoo_role / uctoo_user 五个**模块按钮**权限 | 迁移产出的权限名在 RBAC 侧**永远匹配不到** |
| 2 | RBAC 侧存在表级 `:<action>` 粒度 | RBAC 侧真实存在的是**纯表名权限**（type=1），如 `database.uctoo.agents`（库内 110 条 `database.*`）；**没有**表级 `:read/:write/:execute` 粒度 | action 维度在 RBAC 侧**不存在对应物** |
| 3 | 13 项存量声明的 resource 能映射到三段式 | 13 项声明的 resource **100% 命中**库内**纯表名权限**（实测逐项核对） | resource 侧本就无需转换，只需保留原形 |

**关键补充事实（决定了「无前缀继承」不能想当然）**：
`PermissionsDAO.findPermissionsByNames`（`:464-469`）是 `IN (...)` **精确匹配**，
且 `PermissionsService.collectPermissionWithParents` 是**子 → 父**方向（非父 → 子）。
⇒ 授权 `database.uctoo` **不会**放行 `database.uctoo.agents`，前缀继承在 RBAC 侧**不存在**。

**修订后的映射语义（已落进 `EffectivePermissionResolver` 与迁移脚本）**：

> **resource 即 RBAC 权限名；action 为标注维度。**
> agent 声明 `database.uctoo.agents:read` 与人类被授予 `database.uctoo.agents`
> 视为**同一能力** —— 求交时 resource 精确相等即命中。

**若照初稿执行迁移的量化后果（已实测验证，故必须修订）**：
按初稿映射规则，6 个 agent 中 **5 个**的声明精确命中数为 **0**；
MainAgent 仅剩 `database.uctoo.agent_skills` **1 项**可命中。
⇒ P3 enforce 一开，存量 agent 会被**近乎全量拒绝**。

**落地物**：
- 迁移脚本：`sql/incremental/20261121_agent_capability_migrate.sql`（幂等归一化 UPDATE，含三段自检 SQL）
- 解析器：`src/app/services/uctoo/EffectivePermissionResolver.cj`（`parseCapabilities` / `resourceMatches` / `rbacGrants`）
- 实测记录：test-report.md §39.3


---

# 5. 数据模型变更（增量 DDL）

> 落 `sql/incremental/20261121_agent_delegation_rbac.sql`，幂等、禁 DROP、执行后 `loaddbinfo`。

```sql
-- 1) agent 实例化策略（默认 per_user，系统级/AIP 显式设 shared）
ALTER TABLE "public"."agents"
  ADD COLUMN IF NOT EXISTS "instantiation_policy" varchar(20) NOT NULL DEFAULT 'per_user';
COMMENT ON COLUMN "public"."agents"."instantiation_policy" IS
  'shared-全体共用单例(aty=agent_service)；per_user-每人派生独立归属实例(aty=agent_instance)';

-- 2) 惰性物化载体
CREATE TABLE IF NOT EXISTS "public"."agent_instance" (
  "id" uuid NOT NULL,
  "agent_def_id" uuid NOT NULL,
  "owner_user_id" uuid NOT NULL,
  "status" varchar(20) NOT NULL DEFAULT 'active',
  "display_name" varchar(100),
  "config_override" json DEFAULT '{}'::json,
  "memory_scope" varchar(20) DEFAULT 'user',
  "materialized_reason" varchar(64),
  "first_materialized_at" timestamptz,
  "last_active_at" timestamptz,
  "creator" uuid,
  "created_at" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "deleted_at" timestamptz,
  PRIMARY KEY ("id")
);
COMMENT ON COLUMN "public"."agent_instance"."status" IS 'active-启用；suspended-暂停；archived-归档';
COMMENT ON COLUMN "public"."agent_instance"."creator" IS '创建人=owner_user_id（有人类归属），非 instance_id';
CREATE UNIQUE INDEX IF NOT EXISTS "uk_agent_instance_def_owner"
  ON "public"."agent_instance" ("agent_def_id", "owner_user_id");
CREATE INDEX IF NOT EXISTS "idx_agent_instance_owner"
  ON "public"."agent_instance" ("owner_user_id");

-- 3) 委托撤销载体（复用 uctoo_session，只加两列）
ALTER TABLE "public"."uctoo_session"
  ADD COLUMN IF NOT EXISTS "delegation_id" uuid,
  ADD COLUMN IF NOT EXISTS "instance_id" uuid;
CREATE UNIQUE INDEX IF NOT EXISTS "uk_uctoo_session_delegation"
  ON "public"."uctoo_session" ("delegation_id") WHERE deleted_at IS NULL AND delegation_id IS NOT NULL;

-- 4) 审计四元组（creator 保持人类语义，执行者另记 agent_instance_id）
ALTER TABLE "public"."operate_log"
  ADD COLUMN IF NOT EXISTS "agent_instance_id" uuid,
  ADD COLUMN IF NOT EXISTS "delegation_id" uuid,
  ADD COLUMN IF NOT EXISTS "actor_type" varchar(16);
CREATE INDEX IF NOT EXISTS "idx_operate_log_delegation"
  ON "public"."operate_log" ("delegation_id");
```

**复用说明**：`uctoo_user`/RBAC 五表/`permissions`/`agents.permissions` 全部原样复用；新表仅 `agent_instance`，理由是定义与实例正交且需 `(def,owner)` 唯一约束（`design-v2 §7.4` 已实证复用 `agents` 会撞唯一索引并被同步器误伤）。
**历史数据兼容**：方案甲下 `creator` 一直是人类 id，历史数据天然可被原列表页查询，无需回填（review I8 基本消解）。

---

# 6. 改造点清单（file:line）

| # | 位置 | 改动 | 阶段 |
|---|---|---|---|
| 1 | `WebMCPController.cj:229/293/376` | `_sessions` key：`webmcp-default` → `deriveUserKey(req)`（`u:{userId}`，直读 locals） | P0 |
| 2 | 同文件 `_initProtocolInfrastructure:105-144` | SSE key 仍传 `webmcp-default`；`setSessionInfo` 第三参改真实 userId；`registerDefaultContext` 保持 3 参（只服务 tool_call 推送） | P0 |
| 3 | `WebMCPProtocol.cj:85/229-235` | 每实例独立 `_userId` 与 `_sessionContext`，不再被后到请求覆盖（靠分实例实现，字段本身不改） | P0 |
| 4 | `src/tool/webmcp/WebMCPToolContext.cj` | **不改**（v1.4 撤销 v1.3 的 `tokenKey`/`getTokenKey()`/4 参重载计划；全局单例不可承载 per-user token） | P0 |
| 4b | `http_tool.cj` + `builtin_tools_registry.cj` + `skill_aware_agent.cj:67` | 复用 LRT 注入范式：HttpTool 持有 per-agent `AgentSessionContext`，由 userId 派生 `u:{userId}` 查 TokenManager；删 `SessionContext` 死代码回退 | P0 |
| 5 | `src/core/agent/agent_definition.cj:69-79` | `AgentPermission.parse` 支持三段式 + 通配符（决策 6） | P1 |
| 6 | `src/app/services/aip/AgentAuthService.cj:48-101` | 增加 `delegateForOwner`；本地委托不写共享 access_token | P1 |
| 7 | `src/app/utils/auth/JWTUtil.cj:34/96/179` | claims 扩展（`user`/`session` 语义不变 + `dlg`/`ins`/`def`/`aty`/`esc`）+ 解析 + 老 token 兼容 | P1 |
| 8 | `src/app/middlewares/auth/DeserializeUserMiddleware.cj:139-143` | `userId` 仍写人类；补写 `agentInstanceId`/`agentDefId`/`actorType`/`delegationId` | P1 |
| 9 | `src/app/controllers/uctoo/uctoo_user/UctooUserAuthController.cj:199-217` | 按 strategy 分流签发；委托 token 不进登录响应 | P1 |
| 10 | `src/app/utils/auth/AuthorizeUtil.cj` | 登出连带撤销委托 + 主动清缓存 | P1 |
| 11 | `src/app/middlewares/auth/RequirePermissionMiddleware.cj` | 交集判定 + DENY_LIST + shadow mode（`aty=agent_instance` 分支） | P3 |
| 12 | 新增 `EffectivePermissionResolver` | 交集计算 + 缓存双失效 + DENY_LIST + 工具级映射 | P3 |
| 13 | 新增 `AgentInstanceService` | UUIDv5 + 幂等物化 | P2 |
| 14 | `src/app/services/uctoo/OperateLogService.cj::resolveAuditActorType` | 按 actorType 区分；写 creator(人类)+agent_instance_id+delegation_id | P2 |
| 15（已勘误作废） | `src/app/utils/PermissionUtils.cj:57-62` | 原要求 owner 谓词清单补 `operate_log`；实测该表无 `owner_user_id` 列（§5 DDL 只加三列），补入会生成非法 SQL。T-21 已用 creator=人类 + 新三列满足"人类可见 agent 代建数据"，故不改动 PermissionUtils | P2（作废） |
| 16 | LRT 链路 `long_task_api_service.cj` 等 | creator 保持人类、透传 instance_id / delegation_id | P2 |
| 17 | 工具执行入口（file/commit/http/webmcp 工具） | 工具名映射三段式 permission_name + effective 判定 | P3 |
| 18 | 工具级映射未命中日志 | `denied_by=no_permission_mapping`，fail-closed | P3 |
| 19（v1.3/R2） | `AgentPermission.parse` 内新增 `normalizeCapability` | `*`/`/*`/`tool:*`/三段式统一规范化（§4.4）；T-09 各写用例 | P1 |
| 20（v1.3/R1） | `sql/incremental/20261121_agent_capability_migrate.sql` | 存量点分/冒号两段能力声明迁移为三段式（§4.5） | P3 前置 |

---

# 7. 三阶段迁移

| 阶段 | 交付 | 新增行 | 收益 | 闸口 |
|---|---|---|---|---|
| P0 会话隔离 | SSE key 不动 + protocol 按 userId 分实例 + **token 键由 per-agent 上下文派生** + tool_call 仍走 SSE 键 | 0 | 跨用户身份不串、流式不丢、工具调用不丢、token 不串 | 人工独立 cmd 编译 + 并发冒烟 |
| P1 委托凭据 | claims、委托签发/撤销、策略分流、parse 三段式 + 通配符规范化 | 1 行/委托 | 身份可推导、可撤销、人类主体一等公民 | 人工编译 + A/B 签发验证 |
| P2 物化审计 | agent_instance、审计四列、LRT 透传 | 仅活跃用户 | 可圈选"某次委托干了什么" | 人工编译 + 审计查询 |
| P3 交集 | **存量能力迁移（前置）** + resolver + DENY_LIST + shadow mode → enforce | 0 | 越权面收敛到交集、存量 agent 不被全量拒绝 | shadow 观察一周后开 |

**兼容**：老 token 缺 claim 走原路径；`shared` 策略（`aty=agent_service`）保持现状走 agent 帐号自身 RBAC；AIP 互联用专用密钥；系统级 agent 帐号保留；前端零改动。

---

# 8. 风险与缓解

| 风险 | 缓解 |
|---|---|
| P0 改造面涉及 SSE/WebSocket/工具调用链，回归成本高 | 分阶段，P0 单独编译验证后再上 P1 |
| **B6 双键串味**：把 token 键误设成 `webmcp-default` 会串号，误设成 `u:{userId}` 给 SSE 会断 tool_call | `getSessionId()` 只用于 SSE；token 键从 per-agent `AgentSessionContext` 派生（v1.4）；冒烟用例覆盖"工具调用有回传"和"token 不串" |
| 全局单例无法承载 per-user token（F-k） | v1.4 撤销 `getTokenKey()` 方案；`WebMCPToolContext` 不加 token 字段，HttpTool 用实例注入的上下文；依赖方向已 grep 核实不成环 |
| 能力交集"缩权"导致既有动作 403 | shadow mode 先行，观察后再 enforce |
| **存量能力声明未迁移致全量拒绝（R1）** | P3 enforce 前完成点分/冒号两段 → 三段式迁移（§4.5），shadow 期据日志补映射表 |
| 工具级映射漏项 | fail-closed + `denied_by=no_permission_mapping` 日志，shadow 期补全 |
| 前端 SSE 订阅写死 `webmcp-default` | 传输 key 前后端都保持不变；只隔离 protocol 实例里的身份，不动 SSE 通道 |
| 同用户多标签共用 protocol 实例（会话上下文共享） | P0 已知限制，不解决；P2 按 LRT sessionId 再细分 |
| 委托 claims 刷新丢失 | 委托 token 不进前端 refresh 路径；未来刷新须用 `generateDelegationToken` |
| `uctoo_session` 必填列 / 主键误用 | id 用 `gen_random_uuid()`、ip 显式给值、delegation_id 独立列 |
| protocol 实例数随用户增长 | 复用现有超时 cleanup，必要时加 LRU 上限 |
| UUIDv5 落库写错导致错位 | 物化入口唯一 + `UNIQUE(def,owner)` 幂等 upsert |
| 人工编译未做就宣称完成 | 明确标注"需人工编译验证"，不冒充构建通过 |

---

# 9. 工程红线

- 不运行 `cjpm build` / `cjpm run`（用户独立 cmd 编译后回传日志）。
- DB 变更只写增量脚本，由人工执行；执行后 `loaddbinfo`。
- 所有仓颉代码改动须先有确定依据（工程内 import 先例 / 同类实现 / 官方文档），查不到即停。
- 编译通过前不得标记 code 步完成；测试步只报静态检查与人工验证口径。
- 版本口径：v1.2 只修文档；**v1.3 起按本设计进入 code 步的 P0 会话隔离编码**（用 cangjie-coder 技能，编码前逐处核实 API 依据），仍不改前端 web-admin、不运行编译。
