# 研究文档：智能体帐号与权限体系（RBAC 委托式重构）

> SDD 工程：`agent-rbac-delegation-v1` · 研究步 · 2026-11-21 · **v1.2（二次复核版）**
> 代码行号基于 2026-11-21 工作区快照；DB 基线以 `sql/uctooDB.sql` 为准。
> 本次只做设计与落盘，不运行 `cjpm build`（人工独立 cmd 编译），涉及 DB 变更只写增量脚本、不代执行。
> v1.2 变更：并入第三方复核 `review.md` 的核实结论、runtime 日志一致性核对、两个 completion 工程与 web-admin 前端交叉核查；新增附录 C。

---

# 用户原始需求

- 目标： redesign 智能体帐号与权限体系，达到"超出业界最佳实践"。
- 关键约束（用户原话）：
  1. "智能体帐号和权限应和人类帐号一样，统一受控于 RBAC 权限系统。"
  2. "不能显著增加人类帐号和智能体帐号以及权限系统的复杂度。人类和人工智能都应能简单清晰的理解和配置整套帐号和权限系统。"
  3. "人类帐号必须先登录后才能使用智能体功能，即智能体帐号登录存在和人类帐号登录的前置时序关系。"
  4. "研究一下智能体帐号是否可以复用人类帐号的登录权限……智能体就继承了和所登录人类帐号一致的权限集合。这样是否更加科学合理？……智能体是接续人类帐号自动化完成任务的定位，而不是人类帐号通过使用智能体获得了新的越权的能力。"
  5. 前提："智能体系统已经完成了多用户实例的前置开发支持，即多人类用户同时使用智能体，不会导致串号。"
- 范围：身份模型、委托凭据、权限判定、会话隔离、归因审计。
- 非范围：AIP 互联专用 `aip-agent-secret-key` 体系、角色继承、前端菜单权限逻辑本身、多模态聊天渲染。

---

# 研究结果

## 一、现状与定位

### 1.1 与既有工程的关系

| 既有资产 | 状态 | 本工程关系 |
|---|---|---|
| `.codeartsdoer/specs/agent-user-dual-identity/spec.md + design.md` (v1) | 已落地：`creator`/`owner_user_id` 双列、`AgentAuthService` 本地自动登录 | 保留，不推翻 |
| 同目录 `design-v2.md`（DAI：可推导实例 ID + 委托 token + 能力交集，2026-10-23） | **完全未实现**：全仓搜不到 `instantiation_policy` / `agent_instance` / `EffectivePermissionResolver` / `delegation_id` | 本工程把它从设计稿变成实施基线，并补齐它没解决的串号前提 |
| 同目录 `audit-2026-09-21-tasks-review.md` | 指出 F5 局限："`SessionContext` 是单槽全局，多会话并发以最后绑定者为准，需待会话隔离改造一并解决" | 本工程把该局限升级为**前置 P0** |
| `docs/uctoo-v4/user-permission-system.md` | RBAC3 权威文档：`uctoo_user → user_has_roles → uctoo_role → role_has_permission → permissions` | 直接复用，不另立权限体系 |
| `.codeartsdoer/specs/webmcp-completion` / `webmcp-new-completion` | WebMCP 对话/SSE/会话规格；前端 userId 优先级文档与代码有漂移 | 作为对话链路基线，差异见附录 C.3 |

**结论**：本工程不是新建一套权限系统，而是在现有 RBAC 上加一层"委托（delegation）"，并把 v2 的设计缺口与审计遗留的串号缺陷一并补齐。

### 1.2 现状与目标的关键差异

| 维度 | 现状（2026-11-21，日志已复核） | 目标 |
|---|---|---|
| 谁在使用智能体 | 登录时自动登录**系统级单例 MainAgent**（`UctooUserAuthController.cj:151/199-217`）；日志实证 `agentId=4dfc6252…`、`agentUserId=8803ed58…` 两个不同 UUID | 每个人类派生自己的 agent 身份，同一人重复登录身份稳定，不同人不同 |
| agent 权限来源 | agent token 的 `sub` 是 agent 帐号的 `uctoo_user.id`；`RequirePermissionMiddleware` 查的是**该单例帐号**的 RBAC 权限，与登录人类无关 | 权限来自登录人类（`user` claim 承载人类 id），且受 agent 声明能力封顶 |
| 人类登录前置 | 自动登录确实发生在人类口令校验之后（`:151`），日志 `AgentAutoLogin` 行完整；但 agent 身份不携带 owner 语义 | 委托 token 必须带人类主体，无已认证人类 JWT 不签发 |
| 多用户并发 | WebMCP 三重单例：`webmcp-default` protocol（`WebMCPController.cj:229/376`）+ SSE key（前端 `useTinyRobotChat.ts:169` 写死）+ 工具默认绑定（`WebMCPToolContext.cj:118`）；真正的身份串号点是 `WebMCPProtocol._userId` 可变字段被覆盖（`:85/229-235`）；agent token 写共享 `uctoo_user.access_token`（`AgentAuthService.cj:91-93`） | SSE 通道键保持 `webmcp-default` 不动；protocol 按 userId 分实例；身份从 JWT 显式贯穿；token 不落共享行 |
| 数据归属 | 日志实证：菜单查询走人类 id `505cf909…`（151 项权限、11 个根菜单），写入侧 `creator` 语义需与之一致 | **`creator` 继续记人类**（方案甲，见 §六决策 5），执行者改记 `agent_instance_id`；87 个 Controller 零改动 |
| 撤销 | JWT 无状态；`uctoo_session` 无委托列（`sql/uctooDB.sql:7654-7666`） | 委托可单独撤销，人类登出连带失效自己名下委托 |
| 审计 | `operate_log` 只有 `creator`，无 owner/委托/执行者维度 | `creator`(人类) + `agent_instance_id`(执行者) + `delegation_id` 三元组可圈选 |

---

## 二、已有可复用基础设施盘点

- **JWT 扩展点**：`src/app/utils/auth/JWTUtil.cj:42-47` 已用 `withClaim(name, value: String)`；`verifyToken:96-134`（claim 解析在 `:111-121`）与 `JWTPayload:179-191` 是唯一解析入口。→ 新增 claim 只改一处，老 token 缺 claim 返回空串即向后兼容。
- **路由级 RBAC 唯一入口**：`src/app/middlewares/auth/RequirePermissionMiddleware.cj`，从 `req.locals["userId"]` 取主体查 RBAC。注意另有 `RowLevelPermissionMiddleware`（`main.cj:554-555`，行级 `entity` 权限）与未注册的 `PermissionMiddleware`（基于 JWT `payload.permissions`）——本工程只改路由级入口，行级入口保持不动，见附录 C.2 的 D3。
- **身份注入中间件**：`src/app/middlewares/auth/DeserializeUserMiddleware.cj:139-143` 只写 `userId`/`sessionId` 两个 locals。→ 补写 `agentInstanceId`/`agentDefId`/`actorType`/`delegationId`；**`userId` 仍写人类 id**，这是 87 个 Controller 零改动的关键（见 §六决策 5）。
- **会话撤销载体**：`uctoo_session`（`sql/uctooDB.sql:7654-7666`）已有 `user_id/valid/id`。⚠️ 注意 `ip text NOT NULL` 无默认值、`id` 是主键——插入委托行必须给 `ip`、主键用 `gen_random_uuid()`，`delegation_id` 另设独立列（review B4）。
- **能力声明载体**：`agents.permissions`（json，`sql/uctooDB.sql:640`）已存在，语义正是"这个 agent 能做什么"。⚠️ 现格式是两段式 `resource:action`（`AgentPermission.parse:69-79` 硬性要求 `split(":").size == 2`），与 RBAC 三段式不兼容——须改造 parse 支持三段式（review B1，见 §六决策 6）。
- **Token 存储**：`TokenManager` 本身已经是 `HashMap<sessionId, TokenInfo>` + 互斥锁（`token_manager.cj:39-100`），**天然支持多会话**。⚠️ 修正：初稿称"串号根源只在 `SessionContext` 单槽"不完整——`SessionContext` 只影响 http_tool 出站 token；**真正的身份串号**在 `WebMCPProtocol._userId` 可变字段（`WebMCPProtocol.cj:85/229-235`）。两者都要处理，且不可混淆。→ 详见 design §2.0。
- **owner 归属谓词**：`src/app/utils/PermissionUtils.cj:57-62` 的 `hasOwnerUserColumn` 实际覆盖 **5 张表**：`agent_tasks`/`crontab`/`long_running_task_artifact`/`long_running_task_evolution`/`lrt_verify_job`（初稿误写"只覆盖 agent_tasks"）。`buildOwnershipPredicate` 为 `(creator = ? OR owner_user_id = ?)`。→ 本工程若给 `operate_log` 加 owner 语义，需同步此清单（T-19）。
- **确定性 ID 可行性**：`stdx.crypto.digest.SHA1` 已在 `libs/cos-sdk/src/sign/CosSigner.cj` 使用，stdx 1.1.3 动态库已就位 → UUIDv5 无新依赖。
- **系统级 agent 帐号**：`uctoo_user.user_type='agent'` + `agent_id` 回指（`sql/incremental/20260921_dual_identity_owner_user_id.sql:98-122`）已落地。→ 保留，用于后台 cron / AIP 等"无人类归属"执行者（`aty=agent_service` 走旧 RBAC 路径）。

---

## 三、能力缺口分析

| # | 缺口 | 证据 | 待建 |
|---|---|---|---|
| G1 | **多用户串号（P0 前提不成立）** | 三重单例：protocol/SSE/工具默认绑定全是 `webmcp-default`（前端 `useTinyRobotChat.ts:169` 也写死）；身份串号真因是 `WebMCPProtocol._userId` 可变字段被覆盖（`:85/229-235`）；`SessionContext` 单槽只影响出站 token；agent token 写共享行 | SSE key 保持 `webmcp-default` 不动；protocol 按 userId 分实例；身份从 JWT 显式贯穿；`http_tool` 从已存在的 `WebMCPToolContext.getSessionId()` 取；委托 token 不写共享列 |
| G2 | agent 身份非 per-user | `UctooUserAuthController.cj:151/199-217` 单例；DB 仅 1 行 agent 帐号 | 从 `(agent_def_id, owner_user_id)` 确定性派生 instance_id，惰性物化 |
| G3 | token 无委托语义 | `JWTUtil.cj:42-47` 仅 `user`/`session` | 扩 `user`(=人类)/`session`(真实会话)/`dlg`/`ins`/`def`/`aty`/`esc` claims |
| G4 | 权限未做交集 | `RequirePermissionMiddleware` 按 token 主体查 RBAC；agent token → 单例 agent 帐号权限 | `有效权限 = RBAC(owner) ∩ 能力声明(def) − DENY_LIST` |
| G5 | 无法单独撤销 | `uctoo_session` 无委托列 | 2 列 + 登出连带失效 + 登出主动清缓存 |
| G6 | 审计缺委托维度 | `operate_log` 仅 `creator` | 3 列（含 `agent_instance_id`）+ `resolveAuditActorType` 按 actorType |
| G7 | 能力声明未接线 | `agents.permissions` 未参与任何判定 | 交集 resolver 读取该列；先改造 `AgentPermission.parse` 支持三段式 |
| G8 | **权限名格式不兼容（二次复核新增）** | `AgentPermission.parse:69-79` 只认两段式；RBAC 是三段式 + 通配符 | 改造 parse 支持三段式（决策 6），否则交集恒空 |
| G9 | **刷新路径丢 claims（二次复核新增）** | `DeserializeUserMiddleware.cj:161` `generateAccessToken(p.userId, p.sessionId)` 重签只留两 claim | 委托 token 服务端内部短生命、不进前端 refresh 路径；若未来需刷新须保留全部 claims |
| G10 | **交集作用域未定义（二次复核新增）** | 智能体主要动作是工具调用，不止 REST 路由 | spec 明确执行点清单（路由级 + 工具级），见 REQ-8 |
| G11 | **高危动作无 deny 规则（二次复核新增）** | 初稿只留 `esc` 扩展点 | 明确 DENY_LIST（改密码/授权/删帐号/支付/系统配置写入等），一律拒绝 |
| G12 | **前端/文档漂移（二次复核新增）** | `webmcp-new-completion/spec.md §1.6` 写 query 优先，代码 `_extractUserId:1159` 是 JWT 优先；前端 `agentAccessToken` 从未使用 | 本工程按代码的服务端权威口径；委托 token 服务端内部使用、前端零改动 |

---

## 四、核心判断：回答问题 4

### 4.1 三种候选对比

| 方案 | 权限来源 | 能否防"借智能体越权" | 代价 | 评价 |
|---|---|---|---|---|
| A. 现状：agent 自有帐号权限 | 单例 agent 帐号的 RBAC | ❌ 与登录人类无关，一旦给 agent 帐号授权即成共享提权通道 | 0 | 必须废弃 |
| B. 纯 OBO / 完全继承 | 人类 RBAC 全部权限 | ✅ 不越人类 | 低 | 仍把人类的改密码、授权角色、删数据等管理权交给自动化执行体；prompt injection 破坏面 = 人类本人 |
| C. 能力交集（推荐） | 人类 RBAC ∩ `agents.permissions` − DENY_LIST | ✅ 不越人类且 ≤ agent 职责，再减去绝对不允许自动化的高危动作 | 低（复用现有列与权限名） | 管理员只需在原有"角色"里配人类权限、在 agent 定义里勾能力；两边用同一套权限名，理解成本几乎不变 |

### 4.2 明确结论

**"复用人类登录权限"这个方向是对的，但"继承一致权限集合"必须精确化为"以人类 RBAC 权限为上限、以 agent 声明能力为边界、再减去高危动作的交集"。** 这不是缩水，而是把"智能体是接续人类自动化完成任务，而不是让人类获得越权能力"这条原则写成可执行的算法：

```
有效权限(agent) = [ RBAC权限(owner 人类) ∩ 能力声明(agents.permissions) ] − DENY_LIST
```

- 人类没有的权限 → agent 一定没有（防提权，满足原则 1/4）。
- agent 定义没声明的能力 → 即便人类有也不给（防自动化执行体拿到人类的管理权）。
- 高危动作（改密码、授角色、删帐号、支付、系统配置写入）→ 即便人类有、agent 也声明了，仍然拒绝（防 prompt injection 把管理自动化）。
- 没有已认证的人类 token → 不签发委托（满足原则 3 的时序）。
- 权限名沿用 `docs/uctoo-v4/user-permission-system.md` 的既有命名（`uctoo:uctoo_user:add`、`tool:xxx`、`/*` 等），不引入第二套权限语言（满足原则 2）；`AgentPermission.parse` 改造为接受三段式即可（决策 6）。

### 4.3 复杂度测算

- 新增 RBAC 主体类型：**0**（主体仍只有 `uctoo_user`，agent 实例不作为独立授权对象）。
- 新增权限表 / 角色继承：**0**。
- 新增 DB 结构：agents 1 列 + uctoo_session 2 列 + operate_log 4 列 + 1 张惰性实例表（仅活跃用户有行）。
- 新增运行时概念：**1 个**——"委托"（token claims + 一行 session 记录）。
- 管理员视角变化：角色管理页不变；agent 定义页多一个"能力权限"多选（复用现有权限下拉，三段式权限名）。
- **下游改造**：87 个 `getLocals("userId")` 调用点零改动（决策 5：`userId` 仍写人类 id）；交集只在鉴权中间件一处挂载。

---

## 五、推荐工程方案

### 5.1 总体形态

在现有 RBAC 之上增加**委托层**，不新建权限系统；先修 P0 会话隔离，再上委托身份，最后开能力交集（shadow mode 先行）。

### 5.2 核心编排草图

```
[前置] 人类口令登录（已有，UctooUserAuthController）
   ↓ 验过人类 JWT
① 会话隔离：SSE key 保持 webmcp-default（前端写死不可改）；
   protocol 按 "u:{userId}" 分实例，_userId 不被覆盖；
   身份从 JWT locals 显式贯穿；http_tool 从 WebMCPToolContext.getSessionId() 取 token
   ↓
② 签发委托 token（复用 JWTUtil，服务端内部持有，不下发前端）
   user=人类id（RBAC主体） session=真实会话id  dlg=委托id
   ins=instance_id（执行者） def=agent定义id  aty=agent_instance  esc=扩展点
   ↓
③ 建委托 session 行（uctoo_session + delegation_id/instance_id，ip 必填）
   ↓
④ 服务端内部携带委托 token 出站 → DeserializeUserMiddleware 写 locals
   userId=人类id（不变！）+ agentInstanceId/actorType/delegationId（新增）
   → RequirePermissionMiddleware 按人类主体查 RBAC，再算交集与 deny 清单
   ↓
⑤ 写操作归因：creator=人类id（不变）/ agent_instance_id=instance / delegation_id=本次
   ↓
⑥ 人类登出 → 该 owner 名下所有委托 valid=false + 主动清缓存（其他用户不受影响）
```

### 5.3 复用决策（复用优先，逐条给出新建理由）

| 复用对象 | 方式 |
|---|---|
| `uctoo_user` / `uctoo_role` / `user_has_roles` / `role_has_permission` / `permissions` | 原样复用，人类侧 RBAC 完全不动 |
| `agents.permissions` | 复用为 agent 能力声明；不新建"能力角色"表；仅改造 `parse` 支持三段式 |
| `uctoo_session` | 复用并加 2 列；理由：已有 valid/user_id 语义，委托只是多一个维度，新建表会重复撤销逻辑 |
| `JWTUtil` / `DeserializeUserMiddleware` / `RequirePermissionMiddleware` | 复用并在原位置扩展；理由：路由级 RBAC 唯一入口，旁路会造成两套口径 |
| `PermissionUtils` | 复用 `buildOwnershipPredicate` 扩展表清单 |
| `TokenManager` | 原样复用（已按 sessionId 隔离）；只需让调用方显式传 sessionId |

**确需新建的最小集合及理由**：
- `agent_instance` 表：语义与 `agents`（定义）正交，且需要 `(def, owner)` 唯一约束与惰性物化元数据；复用 `agents` 会撞 `uk_agents_source_path` 并让 AGENTS.md 同步器误伤（design-v2 §7.4 已实证）。
- `uctoo_session` 2 列、`operate_log` 4 列：属既有表扩展，非新表。
- `agents.instantiation_policy` 1 列：策略必须挂在定义上，shared/per_user 两种场景不能一刀切。

### 5.4 需新建的最小文件集合（预期，design 步细化）

- 增量 DDL：`sql/incremental/20261121_agent_delegation_rbac.sql`
- `AgentInstanceService`（惰性物化 + UUIDv5）
- `EffectivePermissionResolver`（交集计算 + 短缓存 + DENY_LIST）
- `DelegationService`（签发 / 撤销 / 校验）
- 会话隔离改造：`WebMCPController`、`SessionContext` 调用链
- SDD 后续四份文档：`spec.md` / `design.md` / `tasks.md` / `test-report.md` / `checklist.md`

---

## 六、关键设计决策与风险

1. **权限算法**：取交集再减 deny 清单（推荐），不取"完全一致"的 OBO。原因见 §4.2。
2. **能力载体**：复用 `agents.permissions`（推荐），不新建能力角色表。原因见 §5.3。
3. **默认实例化策略**：`per_user`（推荐，因用户明确要求多用户不串号）；保留 `shared` 给系统级/AIP 场景。
4. **实施顺序**：先 P0 会话隔离 → 委托凭据 → 能力交集（shadow mode）。理由：串号未修时上委托，身份会被串掉，验证结果不可信。
5. **【二次复核新增决策】locals 主体语义**：委托请求中 `locals["userId"]` **仍写 owner 人类 id**，另写 `locals["agentInstanceId"]` 供审计；`creator` 继续记人类（方案甲）。理由：87 个 Controller 读 `userId` 写 creator、查自有数据，改成 instance_id 会全面破坏归属查询；日志实证菜单查询本就走人类 id `505cf909…`。方案乙（creator=instance_id）需改 87 处 + 数据迁移，代价不可接受。
6. **【二次复核新增决策】权限名映射**：改造 `AgentPermission.parse`（`agent_definition.cj:69-79`）接受三段式 RBAC 权限名（含 `*` 通配），能力声明直接填 RBAC 名（方案甲，零映射表）。理由：延续决策 2"复用 agents.permissions 零新表"；映射表方案易漏项、复杂度上升。代价是动 `core/agent` 公共结构，须回归 `DataMapper`/`AgentsDAO`/AGENTS.md 同步器。
7. **【二次复核新增决策】claims 收敛**：`user` claim 承载人类 id（不再单设 `owner`，避免双主体歧义）；新增独立 `dlg`（委托 id）、`ins`（instance_id）；`session` 保持真实会话 id 不变。理由：一步同时解决 review B2（RBAC 查不到 instance_id）、B5（claims 自相矛盾），且 `session` 语义不被污染。
8. **【二次复核新增决策】委托 token 生命周期**：服务端内部持有、短生命、不进入前端 `refreshTokenAndSetUser` 路径；前端始终只带人类 JWT。理由：日志/代码实证前端 `agentAccessToken` 从未使用，下发反而增加重放面；同时从根源消除 review B3。
9. **风险——能力交集会"缩权"**：某些原本能跑的动作会突然 403。缓解：先只记录不拦截（shadow mode）一周，再开拦截。
10. **风险——AIP 兼容**：互联模式继续用 `aip-agent-secret-key`，本地委托继续用 config `jwtSecret`，两者不混；`aty=agent_service` 走旧 RBAC 路径。
11. **红线**：不运行 `cjpm build`（人工独立 cmd 编译后回传日志）；DDL 由人工执行；不做 `DROP TABLE` 验证。

---

## 七、后续步骤指引

- **spec 步**：固化 9 条 REQ——委托时序、身份可推导、权限交集（含 DENY_LIST 与执行点）、会话隔离、可撤销（登出清缓存）、三元组审计、兼容降级、委托 token 生命周期、locals 语义；每条带 EARS 验收。
- **design 步**：细化 JWT claims、session 键推导、交集 resolver 落点、DDL、改造点 file:line 清单、三阶段迁移。
- **tasks 步**：按 P0 会话隔离 / P1 委托凭据 / P2 审计与物化 / P3 交集分组拆分，每组 ≤ 12 条。
- **闸口**：本 research 与 spec 落盘后请用户确认关键决策，再进入 design/code。

---

# 附录 A：本研究直接复用的关键文件索引

| 用途 | 文件 | 备注 |
|---|---|---|
| 权限模型权威 | `docs/uctoo-v4/user-permission-system.md` | RBAC3、权限命名、通配符 |
| 双身份 v1 | `.codeartsdoer/specs/agent-user-dual-identity/spec.md` | creator/owner 语义 |
| 双身份 v2（未实现） | 同目录 `design-v2.md` | DAI 设计基线 |
| 缺陷审计 | 同目录 `audit-2026-09-21-tasks-review.md` | F5 串号局限 |
| JWT | `src/app/utils/auth/JWTUtil.cj` | claims 扩展点 `withClaim:42-47`；`verifyToken:96-134`；重签在 `DeserializeUserMiddleware.cj:161` |
| 身份注入 | `src/app/middlewares/auth/DeserializeUserMiddleware.cj` | locals 扩展点 `:139-143` |
| 权限判定 | `src/app/middlewares/auth/RequirePermissionMiddleware.cj` | 路由级交集挂载点；行级另有 `RowLevelPermissionMiddleware` |
| 能力格式 | `src/core/agent/agent_definition.cj:69-79` | `AgentPermission.parse` 两段式，须改造 |
| 会话/token | `src/tool/token_manager.cj` | TokenManager 已按 sessionId 隔离；SessionContext 单槽仅影响出站 token |
| WebMCP 身份串号真因 | `src/app/services/webmcp/WebMCPProtocol.cj` | `_userId` 可变字段 `:85/229-235` |
| 前端 SSE key 写死 | `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useTinyRobotChat.ts:169` | `?sessionId=webmcp-default`，不可改 |
| 前端请求 token | `apps/web-admin/src/lib/webmcp-sdk/packages/next-remoter/src/composable/useWebmcpChatRuntime.ts:143-144` | 只带人类 JWT；`agentAccessToken` 前端全文未使用 |
| 工具上下文会话 API | `src/tool/webmcp/WebMCPToolContext.cj` | `getSessionId(): ?String` 已存在（`:233`） |
| 自动登录 | `src/app/services/aip/AgentAuthService.cj` | 共享 access_token 写入点 `:91-93` |
| WebMCP 会话 | `src/app/controllers/uctoo/webmcp/WebMCPController.cj` | `webmcp-default` 根因；`_extractUserId:1159` 已 JWT 优先 |
| 能力列 | `sql/uctooDB.sql:640` | `agents.permissions` json |
| 会话表 | `sql/uctooDB.sql:7654-7666` | `uctoo_session`，`ip NOT NULL`、`id` 主键 |
| 行归属谓词 | `src/app/utils/PermissionUtils.cj:57-62` | `hasOwnerUserColumn` 覆盖 5 张表 |

---

# 附录 B：2026-11-21 编码前核实修正（重要）

进入 code 步前按 cangjie-coder 红线"编码前必须有确定依据"做了 grep 核实，结果**推翻初稿的会话隔离假设**。
用户闸口决策：**先修正设计、暂不编码**。四处文档已按本节同步。

| 初稿假设 | 核实结果 | 修正 |
|---|---|---|
| 把固定 `webmcp-default` 换成 per-user key | 前端 SSE 订阅写死 `webmcp-default`（`useTinyRobotChat.ts:169`），改后端 key 会导致流式事件全丢 | SSE 通道键保持 `webmcp-default`；只隔离身份，不动传输管道 |
| 串号根源是 `SessionContext` 单槽 | `SessionContext` 只影响 http_tool 出站 token；真正身份串号是 `WebMCPProtocol._userId` 可变字段被覆盖（`:85/229-235`） | protocol 按 userId 分实例 + 身份显式贯穿 + http_tool 改用 `WebMCPToolContext.getSessionId()` |
| `WebMCPToolContext` 需新增 currentSessionId API | 已有 `getSessionId(): ?String`（`:233`） | 直接复用，不新增 |
| 前端随机 UUID 是 SSE 会话 key | 它是 LRT 会话 id（`addLrtSession`），SSE 用固定 key | 两者解耦，前端不改 |

**遗留取舍**：
- P0 只解决"跨用户身份串号"；"同用户多标签共用 protocol 实例（会话上下文共享）"列为已知限制，留待 P2 按 LRT sessionId 细分。
- `http_tool`（`magic.tool` 包）直接 import `WebMCPToolContext`（`magic.tool.webmcp` 包）前必须先 grep 确认无反向依赖成环；若有环改参数透传。
- 本阶段不编码；待用户确认修正后的 design 再进入 code 步。

---

# 附录 C：2026-11-21 二次复核（review / 日志 / completion / 前端）

## C.1 第三方复核 `review.md` 的处置

用户提供 `review.md`（第三方 coding agent 静态复核），人工评估有参考价值。本工程**逐条 grep 核实后处置**：

| 编号 | review 断言 | 核实结果 | 处置 |
|---|---|---|---|
| B1 | `agents.permissions` 两段式 vs RBAC 三段式，交集恒空 | ✅ 成立（`agent_definition.cj:69-79`） | 决策 6：改造 `parse` 支持三段式 |
| B2 | token `user`=instance_id 击穿 RBAC 主体查询 | ✅ 成立（中间件 `locals["userId"]` 查角色） | 决策 7：`user` 承载人类 id |
| B3 | 刷新重签丢 claims | ✅ 成立（`DeserializeUserMiddleware.cj:161`） | 决策 8：服务端内部短生命，不进 refresh |
| B4 | `uctoo_session.ip NOT NULL`；`id` 主键当 delegation_id | ✅ 成立（`uctooDB.sql:7654-7666`） | design §3.4 改写：id 用 `gen_random_uuid()`、ip 必填 |
| B5 | claims 在 spec/design 间矛盾（`dlg` vs 复用 `session`） | ✅ 成立 | 决策 7：独立 `dlg`，`session` 保持真实会话 id |
| D1 | `verifyToken` 行号范围 | ✅ 成立 | §二已改为 `96-134`（解析 `111-121`） |
| D2 | `hasOwnerUserColumn` 覆盖 5 张表 | ✅ 成立（`PermissionUtils.cj:57-62`） | §二已更正 |
| D3 | 非唯一鉴权入口 | ✅ 成立（`main.cj:554-555` 行级中间件） | §二收窄为"路由级唯一入口" |
| D4 | `getLocals("userId")` 影响 40+ Controller | ✅ 成立，实测 **87 个文件** | 决策 5：方案甲，零改动 |
| I1 | locals 语义双方案 | ✅ 成立 | 决策 5：方案甲（人类） |
| I2 | 交集作用域未定义 | ✅ 成立 | spec 新增 REQ-8 执行点清单 |
| I3 | 委托 token 携带/生命周期未定义 | ✅ 成立 | 决策 8 + REQ-9 |
| I4 | 撤销即时性 vs 30s 缓存矛盾 | ✅ 成立 | REQ-5.5 登出主动清缓存 |
| I5 | 高危动作 deny 清单缺失 | ✅ 成立 | REQ-3.6 + design DENY_LIST |
| I6 | shared 策略 owner 语义 | ✅ 成立 | REQ-7.2 + design：aty=agent_service 走旧 RBAC |
| I7 | 交集缓存失效触发点 | ✅ 成立 | design §4.1：角色变更/能力编辑双触发 |
| I8 | 历史数据共存 | 部分成立：方案甲下 `creator` 一直是人类，**历史数据天然兼容**，无需回填 | 采纳方案甲后此缺口基本消解 |
| I9 | 覆盖矩阵错位 | ✅ 成立 | tasks 覆盖矩阵 REQ-4.6 独立成行 |
| I10 | 缺测试与安全章节 | ✅ 成立 | 新建 `test-report.md` / `checklist.md` |
| Q1-Q7 | 文档质量（重复标题/中英混排/路径/枚举等） | ✅ 成立 | 四份文档已同步修正 |

## C.2 runtime 日志一致性核对

核对对象：`apps/agentskills-runtime/logs/agentskills-runtime-20261117-201443.log`（最近一次完整人类登录 + 对话）。

| 设计对现状的描述 | 日志证据 | 一致性 |
|---|---|---|
| 人类登录后自动登录 MainAgent（原则 3 时序） | `20:16:44 [AgentAutoLogin] 人类账号 demo@uctoo.com 登录成功，主 agent 同步登录：agentId=4dfc6252…, agentUserId=8803ed58…`（:1411）；`[SigninTiming] agentAutoLogin=9503ms`（:1421） | ✅ 一致 |
| SSE 通道固定 `webmcp-default` | `Events replay connection established: sessionId=webmcp-default`（:1871）、`Real stream connection hijacked`（:1942）、`SSEEventBridge 已初始化`（:1985） | ✅ 一致 |
| protocol 单例、MainAgent 单例 | `resolved agent UUID=4dfc6252… for MainAgent`（:1057/1179）、`created agent`（:1146/1270） | ✅ 一致 |
| 菜单权限走人类 id | `[MenuDataProvider] Got 151 permissions for userId=505cf909…`（:1907/1939/1974） | ✅ 一致，印证决策 5 |
| `completion/complete` 对话主链路 | `20:17:01 WebMCP handling completion/complete request (stream)`（:1943），model=`deepseek:deepseek-flash` | ✅ 一致 |
| token 不写共享列 / 委托 claims | 日志无 `Token refreshed`、无 `delegation`、`valid=false` 相关行 | ✅ 一致（委托体系尚未实现，符合现状描述） |
| 会话创建 ip | `createSession called: userId=505cf909…, ip=unknown`（:1412） | ⚠️ 现状 ip 会写 `unknown`；委托行插入按 B4 填真实登录 IP 或沿用该口径，不违反 NOT NULL |

**结论**：当前版本智能体行为与代码/文档所描述的设计**一致、无冲突**。日志未出现多用户并发场景，故"不串号"前提仍未得到运行验证——这正是 P0 的必要性依据，不可把"设计上已隔离"当作"实测已通过"。日志另暴露两个文档未记录的细节（`agentId` 与 `agentUserId` 是两个 UUID、`ip=unknown`），已补入 §1.2 与 C.2。

## C.3 completion 工程与 web-admin 前端交叉核查

### （1）SSE sessionId 规范冲突 → 场景不同，本工程保留传输 key

`webmcp-completion/spec.md §5.5` 规定"每个 WebMCP 连接必须生成唯一 sessionId，不得使用硬编码值"、"不得使用 webmcp-default"。但 web-admin 前端 `useTinyRobotChat.ts:169` 实际订阅写死 `?sessionId=webmcp-default&fromTail=1`。

**判定**：该规范针对"独立 StreamableHTTP 客户端会话"场景（每个客户端自建会话）；UCToo 是"嵌入式单页聊天 + 服务端推送"场景，前端只有一条 SSE 订阅。两者场景不同，直接照搬规范改 key 会导致流式事件全丢（附录 B 已实证）。

**处置**：design §2 明确写清"传输 key 与身份隔离解耦"——SSE 通道保持 `webmcp-default`，用户身份按 `u:{userId}` 分 protocol 实例，实质满足规范 §5.5.2"不同用户独立 Agent 实例"的要求。此偏差登记为**已知设计取舍**，不是疏漏。

### （2）userId 传递优先级：文档与代码漂移 → 以代码为准

`webmcp-new-completion/spec.md §1.6.2` 写"查询参数 `?userId` > 请求头 `X-User-Id` > JWT Token"。但代码 `WebMCPController.cj:1159-1183` 的 `_extractUserId` 实际是"JWT locals 优先 → query 降级 → header 降级 → 空串"。`JWTAuthMiddleware.cj` 存在但与本链路的 `DeserializeUserMiddleware` 不是同一条。

**判定**：文档描述的是旧调试路径，代码已按安全口径收敛。本工程按**代码的服务端权威口径**设计（REQ-4.3：身份不可被 query/header 伪造）。该 completion 文档应另行标注"已完成 JWT 优先改造"，但不属本工程改动范围。

### （3）委托 token 前端携带 → 服务端内部使用，前端零改动

核查 web-admin 前端 `useWebmcpChatRuntime.ts`：所有 WebMCP POST 只在 `:143-144` 带人类 JWT（`Bearer ${token}`）；`agentAccessToken` 在前端全文零引用；sessionId 仅用于 LRT 会话与请求体透明透传。

**判定**：委托 token 不应下发前端——下发反而新增 localStorage/重放面，且前端根本没有使用场景。本工程决策 8 定为"服务端内部签发、短生命、按 sessionId 存 TokenManager 供出站工具调用"，前端代码**零改动**。这同时从根源消除 review B3（前端 refresh 路径碰不到委托 token）。

**需补进本工程的地方**：spec 新增 REQ-9 明确委托 token 的持有方、携带方式、生命周期；design §3 增加"委托 token 不入登录响应、前端零改动"条目；tasks 增加对应验收。已完成。

---

# 附录 D：2026-11-21 三次复核（review-v2 → v1.3 进入编码）

第三方 `review-v2.md` 判定"有条件通过、B1–B5 全解、I 缺 9/10、仅剩 B6 一处键冲突"。逐条核实后处置：

| 编号 | review-v2 断言 | 核实结果 | 处置（v1.3） |
|---|---|---|---|
| B6 | token 存储键与取用键不一致，建议"改 `registerDefaultContext` 参数为 `u:{userId}`，不影响 SSE" | ✅ 冲突成立；❌ **修复建议有误**：`WebMCPToolHelper.cj:42/51/74` 也用 `ctx.getSessionId()` 做 tool_call 的 SSE 推送键，改成 `u:{userId}` 会让工具回传推到前端未订阅的通道 | 采用**双键分离**：`getSessionId()` 保持 `webmcp-default`（SSE/工具推送），新增 `getTokenKey()` 返回 `u:{userId}`（token）；design §2.4 + REQ-4.4/9.1 + T-06/T-32 |
| B6 补 | `SessionContext.setCurrentSession` 全仓无调用方 | ✅ 成立，仅 `token_manager.cj:174` 定义处 | R4：删除 http_tool 里的 `SessionContext` 死代码回退分支（T-06） |
| R1 | 存量 `agents.permissions` 两段式未迁移 | ✅ 成立，且比预估复杂：根 `AGENTS.md:21-27` 是**点分两段**（`database.uctoo.agents:read`），与冒号两段并存 | §4.5 + T-31：盘点 → 人工确认映射 → 幂等 DML；P3 enforce 前置，未映射默认拒绝 |
| R2 | 通配符在两段结构中落位未定义 | ✅ 成立（`*`/`/*`/`tool:*` 的 split 段数 1/1/2/2 不一） | §4.4 + REQ-3.8 + T-09：`normalizeCapability` 统一规范化为三段式谓词，各写用例 |
| R3 | test-report/checklist 未创建 | ✅ 成立 | 建两份骨架（本轮） |
| 日志 | 单用户会话、无委托、无出站 token 注入 | ✅ 与代码现状一致；`SessionContext` 恒 None 解释"当前出站实际无 token" | 不作为多用户安全证明，P0 靠 T-07/T-32 并发冒烟实测 |

**review-v2 日志/前端结论**：前端零改动确认（`apps/web-admin/src` 无 `agentAccessToken`，`interceptor.ts:59-72` 只带人类 JWT，SSE 写死 `webmcp-default`）——与 v1.2 决策一致，本工程不改任何前端文件。

**v1.3 结论**：文档已达"补完 B6 即可开始编码"的水准；本轮据闸口进入 code 步 P0（会话隔离），使用 cangjie-coder 技能，仍未运行 `cjpm build`（人工独立 cmd 编译回传）。
