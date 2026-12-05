# 需求规格：智能体 RBAC 委托体系

> SDD 工程：`agent-rbac-delegation-v1` · spec 步 · 2026-11-21 · **v1.4（进入编码版）**
> 依据：`research.md`（含附录 C 二次复核）、`review-v2.md`；权限命名与模型依据 `docs/uctoo-v4/user-permission-system.md`。
> v1.2 变更：并入 `review.md` 的 B1–B5/I1–I10 处置、runtime 日志核对、completion/前端交叉结论。
> v1.3 变更：B6 双键分离（SSE 键 `webmcp-default` / token 键 `u:{userId}`）、R1 存量能力迁移、R2 通配符规范化、R4 废弃 `SessionContext`。
> v1.4 变更：编码前复核发现 `WebMCPToolContext` 只有全局默认绑定，v1.3 的 `getTokenKey()` 无法做到并发隔离；改为 per-agent `AgentSessionContext` 注入 `HttpTool`，SSE 键仍固定。`WebMCPToolContext` 不再承担 token 职责。
>
> **v1.5 勘误（真并发实测后）**：本文 v1.3/v1.4 关于「SSE 传输键固定 `webmcp-default`」的结论只对旧 `useTinyRobotChat` 路径成立。当前聊天页 `views/chat/index.vue` 已改用 `useWebmcpChatRuntime`：每浏览器实例生成独立 UUID 并随 POST body 发送，且直接消费 POST 响应流。REQ-4.1 中「SSE 键保持 `webmcp-default`」由 v1.5 修订为 **SSE 键取前端 POST body 的 `sessionId`**；token 键仍由 per-agent `AgentSessionContext` 派生，二者继续来源分离。详见 `test-report.md §3E`。

---

# 1. 组件定位

## 1.1 核心职责

本组件负责在既有 RBAC 上签发、校验、撤销"人类→智能体"的委托，使智能体以受限身份接续人类任务，且权限不越人类、不外溢职责、不触碰高危动作。

## 1.2 核心输入

| 输入 | 来源 | 内容 |
|---|---|---|
| 已认证的人类 JWT | `DeserializeUserMiddleware` 写入的 `req.locals["userId"]`/`sessionId` | 人类主体 id、真实会话 id |
| agent 定义 | `agents` 表 | `id`、`permissions`（三段式能力声明）、`instantiation_policy` |
| agent 请求 | WebMCP / API 调用 | 携带人类 JWT；委托 token 由服务端内部持有 |
| 登出信号 | `AuthorizeUtil.logout` | 人类用户 id |

## 1.3 核心输出

| 输出 | 目标 | 内容 |
|---|---|---|
| 委托 token | 服务端内部（`TokenManager` 按 sessionId 持有，**不下发前端**） | JWT claims：`user`(=人类id)、`session`(真实会话)、`dlg`、`ins`、`def`、`aty`、`esc` |
| 有效权限集合 | `RequirePermissionMiddleware` | `[RBAC(user) ∩ capabilities(def)] − DENY_LIST` |
| 委托 session 行 | `uctoo_session` | `delegation_id`、`instance_id`、`valid` |
| 归因四元组 | `operate_log` | `creator`(=人类) + `agent_instance_id` + `delegation_id` + `actor_type` |

## 1.4 职责边界

**不做**：
- 不新建权限体系、不引入第二套权限名、不做角色继承。
- 不给 agent 实例分配独立角色；RBAC 授权对象永远是人类。
- 不改菜单/按钮前端权限逻辑本身；不改行级 `RowLevelPermissionMiddleware`。
- 不改 AIP 互联专用 `aip-agent-secret-key` 体系。
- 不在本工程实现敏感动作 `esc` 的人工确认 UI（仅保留 claim 扩展点，DENY_LIST 为硬拒绝）。
- 不实现委派子智能体（用户已明确排除）。
- **不改动前端 web-admin 任何文件**（委托 token 服务端内部持有）。

---

# 2. 领域术语

**人类主体（Human Principal）**
: 已登录的 `uctoo_user` 行（`user_type='human'`），是 RBAC 的唯一授权对象；由委托 token 的 `user` claim 承载，也是 `req.locals["userId"]` 的值。

**智能体定义（Agent Definition）**
: `agents` 表中的一行，描述人格、模型、工具与能力声明；被多个实例共享，不随登录复制。

**智能体实例（Agent Instance）**
: 从 `(agent 定义 id, 人类主体 id)` 确定性派生的身份，ID = `UUIDv5(def_id, owner_user_id)`；默认不落库，产生持久状态时才惰性物化到 `agent_instance` 表；由 `ins` claim / `locals["agentInstanceId"]` 承载。

**委托（Delegation）**
: 人类主体把自身 RBAC 权限的一部分，在限定能力边界内授予智能体实例的一次授权；以 token claims + `uctoo_session` 行表示，可被单独撤销；由 `dlg` claim 承载。

**能力声明（Capability Declaration）**
: `agents.permissions` 中记录的权限名列表，与 `permissions` 表同名（三段式，含通配符）；是智能体可用权限的上限。

**有效权限（Effective Permission）**
: `[RBAC权限(user) ∩ 能力声明(def)] − DENY_LIST` 的结果；智能体执行任何受保护操作时实际使用的权限集合。

**DENY_LIST（高危动作硬拒绝清单）**
: 无论人类主体有何权限、agent 声明何能力，一律不允许自动化执行的高危动作集合（改密码、授予角色、删除帐号、支付/转账、系统配置写入等）；见 §5。

**归因四元组（Attribution Quadruple）**
: `creator`（归属者 = 人类，保持既有语义）、`agent_instance_id`（执行者 = instance_id）、`delegation_id`（授权批次）、`actor_type`（主体类型），共同回答"谁指使哪个智能体在哪次授权下干了什么"。

**会话隔离（Session Isolation）**
: 每个并发用户拥有独立的 WebMCP Protocol 实例与 token 查找键，任一用户的身份/上下文/凭据不被另一用户覆盖；SSE 传输通道键保持 `webmcp-default` 不变。

---

# 3. 角色与边界

## 3.1 核心角色

| 角色 | 职责 |
|---|---|
| 人类用户（各 RBAC 角色） | 登录、使用智能体、配置 agent 能力；权限由既有 RBAC 决定 |
| 系统管理员 | 在既有角色/权限页配置人类权限；在 agent 定义页配置三段式能力声明 |
| MainAgent（系统级服务帐号） | 后台 cron / AIP 等无人类归属任务的执行者；`aty=agent_service`，保留现状走 agent 帐号自身 RBAC |
| Runtime 鉴权链路 | 签发/校验委托、计算交集与 deny、写审计 |
| AIP 互联端点 | 使用专用密钥，与本地委托并行，互不混用 |

## 3.2 上下文图

```plantuml
@startuml
actor "人类用户" as Human
actor "系统管理员" as Admin
participant "WebMCP / API" as Entry
participant "DeserializeUserMiddleware" as Deser
participant "DelegationService" as Deleg
participant "RequirePermissionMiddleware" as Perm
database "RBAC 五表" as RBAC
database "uctoo_session" as Session
database "agents / agent_instance" as AgentDB
database "operate_log" as Audit

Human -> Entry : 登录 + 携带人类 JWT 的请求
Admin -> AgentDB : 配置 agents.permissions（三段式能力声明）
Admin -> RBAC : 配置角色权限（既有流程，不变）
Entry -> Deser : 解析 JWT（userId=人类 不变）
Deser -> Deleg : 校验委托有效性(dlg)
Deleg -> Session : 查 valid / owner
Entry -> Perm : 受保护操作
Perm -> RBAC : 查 RBAC(user=人类)
Perm -> AgentDB : 查 capabilities(def)（三段式）
Perm -> Perm : 交集 − DENY_LIST 后放行/拒绝
Perm -> Audit : 写 creator(人类)+instance+delegation+actorType
@enduml
```

---

# 4. 功能需求（EARS）

## REQ-1 人类登录前置

- **REQ-1.1（Event-driven）** When 人类用户通过口令完成登录，the Runtime shall 在该登录链路内、服务端内部签发对应 agent 定义的委托 token（不放入登录响应给前端）。
- **REQ-1.2（Unwanted）** If 请求未通过人类身份认证（无有效人类 JWT 或 locals 无 userId），then the Runtime shall 拒绝签发任何委托 token，并返回 401。
- **REQ-1.3（Ubiquitous）** The 委托 token 的 `user` claim shall 指向已认证人类用户 id；不得为 instance_id 或 agent 帐号 id。
- **REQ-1.4（Ubiquitous）** The 委托 token shall 不通过登录响应下发前端；前端链路始终保持"只携带人类 JWT"。
- **验收**：未登录请求直接调智能体端点 → 401；日志无委托签发记录；前端 network 面板无委托 token 字段。

## REQ-2 身份可推导且 per-user

- **REQ-2.1（Ubiquitous）** The 智能体实例 ID shall 按 `UUIDv5(namespace=agent_def_id, name=owner_user_id)` 确定性派生，不依赖数据库序列。
- **REQ-2.2（Event-driven）** When 同一人类用户重复登录，the Runtime shall 产生相同的 instance_id。
- **REQ-2.3（Event-driven）** When 不同人类用户登录，the Runtime shall 产生不同的 instance_id。
- **REQ-2.4（State-driven）** While 实例尚未产生任何持久化产物，the Runtime shall 不在 `agent_instance` 表写入该实例行。
- **REQ-2.5（Event-driven）** When 实例首次提交长程任务/写第一条长期记忆/首次定制配置，the Runtime shall 以幂等 upsert 物化该实例行并记录 `materialized_reason`。
- **验收**：A/B 分别登录得到不同且稳定的 instance_id；只聊天不干活的用户库中无实例行。

## REQ-3 权限交集与高危拒绝（核心）

- **REQ-3.1（Ubiquitous）** The 智能体 effective permission shall 等于 `[RBAC权限(user) ∩ capabilities(def)] − DENY_LIST`。
- **REQ-3.2（Event-driven）** When 人类用户缺少某权限，the Runtime shall 拒绝智能体执行该权限对应的操作，即使 agent 定义声明了该能力。
- **REQ-3.3（Event-driven）** When agent 定义未声明某能力，the Runtime shall 拒绝智能体执行该操作，即使人类用户拥有该权限。
- **REQ-3.4（Ubiquitous）** The 权限名 shall 复用 `permissions` 表现有命名（`uctoo:module:action` 三段式，含 `*`/`/*`/`tool:*` 通配符语义），不引入第二套命名；`agents.permissions` 的 `AgentPermission.parse` shall 接受三段式（决策 6）。
- **REQ-3.8（Ubiquitous，v1.3/R2）** The 能力声明通配符 shall 在 parse 内统一规范化为三段式谓词：`*`→`*:*:*`、`/*`→`*:*:*`（记 warning）、`tool:*`→`tool:*:*`、`menu:*`→`menu:*:*`；规范化失败 shall 默认拒绝。
- **REQ-3.9（Ubiquitous，v1.3/R1）** Where 存量 `agents.permissions` 使用点分两段（`database.uctoo.agents:read`）或冒号两段（`filesystem:read`），the Runtime shall 在 P3 enforce 前完成向三段式的迁移或映射（design §4.5）；未映射项 shall 默认拒绝并列为待人工确认，不得静默放行。
- **REQ-3.5（Optional）** Where 能力交集处于 shadow mode，the Runtime shall 只记录本应拒绝的调用而不实际拦截。
- **REQ-3.6（Ubiquitous）** If 某动作命中 DENY_LIST，then the Runtime shall 一律拒绝，无论 RBAC 与能力声明如何；日志记 `denied_by=deny_list`（shadow mode 下记 `deny_list(shadow)`）。
- **REQ-3.7（Ubiquitous）** The RBAC 判定的主体 shall 恒为委托 token 的 `user`（人类），instance_id 仅用于归属与审计，不参与 RBAC 主体查询。
- **验收**：人类无 `commit` 写权限时 agent 写 commit 被拒；agent 未声明 `tool:commit` 时同样被拒；人类有且 agent 声明但动作命中 DENY_LIST 时仍被拒；日志分别记 `denied_by=intersection` / `deny_list`。

## REQ-4 会话隔离（P0 前提，2026-11-21 修正）

> 修正依据：编码前 grep 核实。SSE 传输通道与用户身份隔离必须解耦——前端 SSE 订阅写死
> `webmcp-default`（`useTinyRobotChat.ts:169`），改传输 key 会断流；真正串号点是
> `WebMCPProtocol._userId` 可变字段被后到请求覆盖（`WebMCPProtocol.cj:85/229-235`）。

- **REQ-4.1（Ubiquitous）** The SSE 传输通道 key shall 保持 `webmcp-default`，前后端均不得改为 per-user key（前端订阅写死，改动即断流）。
- **REQ-4.2（Ubiquitous）** The `WebMCPProtocol` 实例 shall 按已认证用户 id 分实例（`u:{userId}`），每个实例持有独立 `_userId`，不得被其他用户的请求覆盖。
- **REQ-4.3（Ubiquitous）** The 用户身份 shall 从 `DeserializeUserMiddleware` 验签后的 `req.locals["userId"]` 获取（不可被 query/`X-User-Id` 伪造），并显式传入 protocol 与 agent 构造链。`webmcp-new-completion/spec.md §1.6.2` 的"query 优先"为过期描述，以本条为准。
- **REQ-4.4（Ubiquitous，v1.4 修订）** The `http_tool` 出站 token shall 从自身实例持有的 per-agent `AgentSessionContext.userId` 派生 `u:{userId}` 后查 `TokenManager`；**不得**读 `WebMCPToolContext.getSessionId()`（该键恒为 `webmcp-default`，只供 SSE 推送），也**不得**依赖 `WebMCPToolContext` 的全局默认绑定（A/B 并发下 last-write-wins）。`SessionContext` 全仓无赋值方，属死代码，shall 删除其回退分支而非保留。
- **REQ-4.5（Unwanted）** If 用户 A 与用户 B 并发发起请求，then the Runtime shall 保证各自的 `_userId`、菜单上下文、agent 实例、token、任务归属互不被对方覆盖。
- **REQ-4.6（Ubiquitous）** The 委托 token shall 不写入 `uctoo_user.access_token` 等共享列（P1 落实，独立验收项）。
- **已知限制（P0 范围内不解决）**：同一用户的多个标签页共用同一 protocol 实例，会话上下文仍共享；留待 P2 按 LRT sessionId 细分。
- **验收**：A/B 并发聊天 30 分钟，SSE 事件不串会话、菜单不含对方数据、`_userId` 各自稳定、`creator/owner_user_id` 各自正确。

## REQ-5 委托可撤销（登出即时）

- **REQ-5.1（Event-driven）** When 委托 token 签发，the Runtime shall 在 `uctoo_session` 写入一条带 `delegation_id`/`instance_id` 的有效记录（`id` 用 `gen_random_uuid()`，`ip` 必填）。
- **REQ-5.2（Event-driven）** When 人类用户登出，the Runtime shall 将该用户名下所有委托记录置 `valid=false`，并**主动清除**这些 `delegation_id` 的有效性缓存。
- **REQ-5.3（Unwanted）** If 某委托记录 `valid=false` 或其缓存已被清除，then the Runtime shall 立即拒绝携带该 `delegation_id` 的 token 继续访问受保护资源（不留 NFR-3 的 30s 窗口）。
- **REQ-5.4（Unwanted）** If 用户 A 登出，then the Runtime shall 不影响用户 B 的委托有效性。
- **验收**：A 登出后其 agent token 立即 401；B 的 agent token 仍可用。

## REQ-6 归因四元组审计

- **REQ-6.1（Ubiquitous）** The 智能体写操作审计 shall 同时记录 `creator`=人类 id（保持既有语义）、`agent_instance_id`=instance_id、`delegation_id`=本次委托、`actor_type`=主体类型。
- **REQ-6.2（Ubiquitous）** The `actor_type` shall 区分 `human`/`agent_instance`/`agent_service`/`system`。
- **REQ-6.3（Event-driven）** When 按 `delegation_id` 查询，the Runtime shall 能圈选出该次委托期间的全部操作。
- **REQ-6.4（Ubiquitous）** The `creator` shall 保持为已认证人类 id，使既有 87 个 Controller 的归属查询与列表页行为不变（决策 5）。
- **验收**：一次登录会话内 agent 的所有动作可按 delegation_id 完整检出；人类自身列表页可见 agent 代其创建的数据。

## REQ-7 兼容与降级

- **REQ-7.1（Ubiquitous）** The 无新增 claims 的老 token shall 继续按现有路径解析，行为不变。
- **REQ-7.2（Ubiquitous）** The `instantiation_policy='shared'` 的 agent（含 MainAgent）shall 保持单例行为，其 token 以 `aty=agent_service` 走**agent 帐号自身 RBAC** 的旧路径；委托有效性检查与交集仅对 `aty=agent_instance` 生效。
- **REQ-7.3（Ubiquitous）** The AIP 互联模式 shall 继续使用 `aip-agent-secret-key`，不并入本地委托密钥。
- **REQ-7.4（Ubiquitous）** The agent 服务帐号 shall 保留，用于无人类归属的后台任务。
- **验收**：既有登录、AIP 互联端点、cron 链路回归无 403/401 异常；MainAgent 行为不变。

## REQ-8 交集执行点清单

- **REQ-8.1（Ubiquitous）** The 能力交集 shall 在**路由级** `RequirePermissionMiddleware.checkPermission` 挂载：当 `aty=agent_instance` 时，对受保护 REST 路由执行 effective 判定。
- **REQ-8.2（Ubiquitous）** The 能力交集 shall 在**工具级**执行点覆盖 agent 的主要动作（file / commit / http / webmcp 工具调用）；工具调用须映射为三段式 `permission_name`（如 `tool:file_read`）后再判定，映射点须在 design 明确。
- **REQ-8.3（Ubiquitous）** The 人类 token 路径 shall 完全绕过 resolver，零性能影响。
- **REQ-8.4（Ubiquitous）** The 行级 `RowLevelPermissionMiddleware` 不在本工程改造范围，其 `entity` 权限保持现状。
- **验收**：路由级越权用例与工具级越权用例均被拒（shadow mode 下均记录）。

## REQ-9 委托 token 生命周期与持有

- **REQ-9.1（Ubiquitous，v1.4 修订）** The 委托 token shall 由服务端签发后按 **token 键 `u:{userId}`** 存入 `TokenManager`，供出站工具调用从 per-agent `AgentSessionContext.userId` 派生取用；**该键来源须与 SSE 传输键 `webmcp-default` 分离**——`getSessionId()` 只返回 SSE 键供 `WebMCPToolHelper` 推送 tool_call，不得用于取 token；全局单例绑定不得作为 token 键来源。token 不下发前端、不写 Cookie、不写 `uctoo_user.access_token`。
- **REQ-9.2（Ubiquitous）** The 委托 token shall 为短生命；前端的 `refreshTokenAndSetUser`（`DeserializeUserMiddleware.cj:148-175`）只刷新人类 JWT，不触及委托 token。
- **REQ-9.3（Event-driven）** If 委托 token 过期，then the Runtime shall 在有人类登录上下文时于服务端内部重新签发，不得要求前端参与。
- **REQ-9.4（Ubiquitous）** The web-admin 前端代码 shall 零改动（决策 8；`useWebmcpChatRuntime.ts` 只带人类 JWT）。
- **验收**：前端无委托 token 存储/传递；委托过期后工具调用由服务端自动续签成功；人类登出后委托不再续签。

---

# 5. DENY_LIST（高危动作硬拒绝清单）

> 原则 4 的硬边界：智能体是接续人类完成任务，不是让人类通过智能体获得新的、或把高危管理动作自动化。
> 本清单**无论 owner 权限多大、agent 声明多少能力，一律拒绝**；本期只做硬拒绝，不实现 `esc` 人工确认 UI。

| 高危动作 | 三段式权限名（示例） | 说明 |
|---|---|---|
| 修改自己/他人密码 | `uctoo:uctoo_user:update_password` | 凭据类操作不允许自动化 |
| 授予/撤销角色 | `uctoo:user_has_roles:*`、`uctoo:role_has_permission:*` | 授权是人类的显式决策 |
| 删除/停用帐号 | `uctoo:uctoo_user:delete` | 破坏性身份操作 |
| 支付/转账 | `uctoo:payment:*` | 资金类操作 |
| 系统配置写入 | `uctoo:config:*`、`uctoo:llm_channel:*` | 全局配置不允许 agent 修改 |
| 权限表本身写入 | `uctoo:permissions:*`、`uctoo:role:*` | 防止自我提权 |

- 判定顺序：`命中 DENY_LIST → 拒绝` → `∩ 能力声明 → 拒绝` → `∈ RBAC(user) → 放行`。
- 清单以配置常量形式集中在 `EffectivePermissionResolver`，日志记 `denied_by=deny_list`，不暴露给前端。
- 后续如需放开某动作，须走显式设计变更（不得在 agent 能力勾选页放开）。

---

# 6. 非功能需求

- **NFR-1 复杂度**：不新增 RBAC 主体类型、不新增权限表、不引入角色继承；管理员配置界面变化仅限 agent 定义页增加一个三段式能力多选；**87 个 Controller 零改动**。
- **NFR-2 可理解性**：权限名、通配符语义、角色配置方式与 `docs/uctoo-v4/user-permission-system.md` 完全一致。
- **NFR-3 性能**：委托有效性检查按 `delegation_id` 短缓存（≤30s），仅在 `aty=agent_instance` 时执行；**登出主动清缓存**保证撤销即时（REQ-5.3 优先于本条）。多实例部署时缓存为进程内，登出广播失效由 `uctoo_session.valid=false` + 短 TTL 兜底。
- **NFR-4 安全**：委托 token 不得独立于人类登录存在；人类登出必须连带撤销；不落前端、不落共享列。
- **NFR-5 工程红线**：不运行 `cjpm build`；DB 变更只提供幂等增量脚本由人工执行；禁止 `DROP TABLE` 验证。

---

# 7. 安全威胁模型

| 威胁 | 缓解 |
|---|---|
| prompt injection 诱导 agent 越权 | 交集封顶 + DENY_LIST 硬拒绝（REQ-3.1/3.6） |
| 委托 token 重放 | 短生命 + `delegation_id` 可撤销 + 不下发前端（REQ-9） |
| `delegation_id` 遍历/猜测 | UUID 随机、按 owner 作用域校验、不暴露给前端 |
| 客户端伪造 userId 提权 | 身份只取 JWT 验签后的 locals（REQ-4.3） |
| 跨用户会话串号 | protocol 按 userId 分实例（REQ-4.2）+ 并发冒烟验收 |
| 跨租户隔离 | 委托按 owner 作用域，A 登出不影响 B（REQ-5.4） |

**错误码契约**：401 = 未登录 / 委托失效（`valid=false` 或缓存已清）；403 = 交集拒绝 / DENY_LIST 拒绝。`denied_by` 仅写日志，不返回前端。

---

# 8. 验收标准汇总

| 编号 | 验收点 | 关联 REQ |
|---|---|---|
| AC-1 | 未登录调用智能体端点返回 401 | REQ-1 |
| AC-2 | A/B 登录得到不同且稳定的 instance_id，库中实例行从 0 开始 | REQ-2 |
| AC-3 | 人类缺权 / agent 未声明 / 命中 DENY_LIST 三类越权均被拒 | REQ-3/8 |
| AC-4 | A/B 并发 30 分钟无串号（会话/菜单/token/归属） | REQ-4 |
| AC-5 | A 登出自己立即失效、B 不受影响、缓存同步清除 | REQ-5 |
| AC-6 | operate_log 可按 delegation_id 圈选完整动作链，creator 仍是人类 | REQ-6 |
| AC-7 | 老 token、shared/AgentService、AIP、cron 回归通过 | REQ-7 |
| AC-8 | 前端零改动；委托 token 不下发、不过 refresh、不落共享列 | REQ-9/4.6 |
| AC-9（v1.4/B6+F-k） | A/B 并发：SSE 流式不丢 **且** tool_call 工具回传不串；各自的 `AgentSessionContext` 派生不同 token 键 `u:{userId}`，token 不互覆盖；`getSessionId()` 始终为 `webmcp-default` | REQ-4.4/9.1 |
| AC-10（v1.3/R1/R2） | `*`/`/*`/`tool:*`/三段式能力声明规范化正确；存量点分声明完成迁移，P3 enforce 后存量 agent 不被全量拒绝 | REQ-3.8/3.9 |
