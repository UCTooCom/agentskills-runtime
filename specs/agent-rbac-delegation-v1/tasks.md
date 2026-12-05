# 任务分解：agent-rbac-delegation-v1

> SDD 工程：`agent-rbac-delegation-v1` · task 步 · 2026-11-21 · **v1.5（真并发串号修复）**
> 已确认闸口：能力交集 / 复用 agents.permissions / 默认 per_user / 先修串号再上委托
> / locals 主体仍是人类 / parse 支持三段式 / claims 收敛 / 委托 token 服务端内部持有 / token 键由 per-agent 上下文派生。
> v1.5 修正：SSE 键由「固定 webmcp-default」改为「前端 POST body 的独立 sessionId」；见 §P0 T-33~T-35。
> 分组：P0 会话隔离 → P1 委托凭据 → P2 物化审计 → P3 交集。每组独立可验证。
> 工程红线：不运行 cjpm build；仓颉改动须先有确定依据；DDL 人工执行。
> v1.2 变更：并入 review B1–B5/I1–I10 的任务与验收；新增 REQ-8/REQ-9 覆盖；覆盖矩阵错位已修正。
> v1.3 变更：B6 双键分离（T-06 重写 + T-04/T-32 验收）、R1 存量迁移（T-31）、R2 通配符用例（T-09）、R4 删死代码、R3 测试骨架。
> v1.4 变更：编码前复核发现全局默认绑定无法隔离 token（F-k），用户拍板改用 LRT 注入范式；T-04/T-06/T-32 重写。

---

## 开发规范（全任务强制遵守）

1. 仓颉代码：每处改动前先 grep 工程内既有 import / 同类实现 / 官方技能，确认 API 存在；查不到即停并报告，禁止凭印象写 API。
2. DB：增量脚本落 `sql/incremental/`，幂等（`IF NOT EXISTS`）、禁 DROP，人工执行后 `loaddbinfo`。
3. 编译：由人工独立 cmd `cjpm build`，回传日志后再判断是否进入下一组；AI 不运行编译。
4. 日志：L3 stdout 是 stdio RPC 独占，诊断走 stderr；多行正文单行转义。
5. 兼容：老 token、`shared`/`agent_service`、AIP 互联端点、cron 链路必须回归无 403/401 异常；前端 web-admin 零改动。

---

## P0 会话隔离（前提，必须先做）— 2026-11-21 按核实事实修正

> 初稿假设"把 webmcp-default 换成 per-user key"只推翻了一半：旧 `/events` 订阅确实写死该 key，
> 但当前聊天页 `useWebmcpChatRuntime` 每个浏览器实例生成独立 UUID 并随 POST 发送，且直接消费响应流。
> v1.4 方案（protocol 分实例 + token 键由 per-agent context 派生）保留；
> v1.5 追加：SSE/事件桥/任务归属统一改用前端传来的 sid，修复真并发串号。
> 用户闸口已确认，本组进入编码（用 cangjie-coder；AI 不跑编译）。

| ID | 任务 | 依赖 | 验收 |
|---|---|---|---|
| T-01 | grep 确认依赖方向：`src/core` 不 import `magic.tool`（HttpTool 引 `magic.core.AgentSessionContext` 不成环）；确认 `AgentSessionContext` 已在 SkillAwareAgent 构造时注入、LRT 工厂已有同类先例 | — | 附 grep 证据与结论 |
| T-02 | 在 `WebMCPController` 新增 `deriveUserKey(req)` = `"u:" + req.locals["userId"]`（直读 locals，不经 query/header 降级）；复用现有 `_extractUserId(req)`（`:1159` 已优先读 JWT locals） | — | 同用户得同 key；不同用户不同 key；query/header 伪造无效 |
| T-03 | `_sessions` key 从固定 `webmcp-default` 改为 `deriveUserKey(req)`：`handleStreamableHttp:229`、`handleStreamableHttpRealStream:376`、`dispatchNotificationToSession:293` 三处同步 | T-02 | A/B 并发各持独立 `WebMCPProtocol` 实例 |
| T-04（v1.4，已被 T-33 取代） | 当时设计 SSE 传输 key 保持 `webmcp-default`；真并发实测证明该取舍不成立（§3D），v1.5 改按前端 sid 隔离 | T-03 | 历史项，不再作为验收口径 |
| T-05 | 核实 `injectMenuContextToAgent:277-297` 与 `:2360` 的菜单查询随实例独立 `_userId` 生效，不再跨用户串菜单（日志实证现走人类 id `505cf909…`） | T-03 | A 的菜单不含 B 的数据 |
| T-06（v1.4 重写/B6+F-k） | `http_tool.cj` 增 `sessionContext!: ?AgentSessionContext = None` 构造参数并持有实例；`invoke` 从 `userId` 派生 `u:{userId}` 查 `TokenManager`；`builtin_tools_registry.cj` 增带 context 的重载；`skill_aware_agent.cj:67` 注入 `Some(_sessionContext)`；**删除 `SessionContext` 死代码回退分支**。`WebMCPToolContext` 不改 | T-01 | 每个 agent 实例的 HttpTool 持有自己的 context；A/B 并发各取 `u:{A}`/`u:{B}`；取不到 token 时有明确日志而非静默 |
| T-33（v1.5） | `WebMCPController` 新增 `deriveSessionKey(body, req)`，从 POST body 顶层/params 提取前端 UUID；resetBuffer/registerConnection/pushMessage/unregister/`setSessionInfo`/取消通知全部改用它；`registerDefaultContext` 仍 3 参 | T-03 | 两浏览器并发各注册到独立 sessionId；`/events?sessionId=<UUID>` 可回放本会话事件 |
| T-34（v1.5） | `SSEEventBridge` 状态按 sid 分槽；事件处理器从 `evt.agent` 反查 sid；`clear(sessionId)` 只清本槽；`SkillAwareAgent` 暴露只读 `sessionId`；`WebMCPProtocol` 3 处 clear 传 `_sessionId` | T-33 | 并发 reasoning/tool-call 事件只推给自己的连接，先结束的一路不清掉另一路 |
| T-35（v1.5） | `AgentPersistenceEventHandler.activeTasks` 键由 `agentName` 改为 `s:{sid}|{agentName}`，非 SkillAwareAgent 回退 `a:{agentName}` | T-34 | 同名 MAIN agent 并发时两个 task 各自闭环，无“答串任务” |
| T-07 | P0 并发冒烟用例文档（A/B 同时聊天 30 分钟：SSE 流式不串/不丢、**tool_call 工具回传不串**、菜单不串、`_userId` 稳定、token 取本会话） | T-01~T-06、T-33~T-35 | 写进 test-report，待人工执行 |

**P0 闸口**：人工独立 cmd 编译 + 并发冒烟通过后，才进入 P1。
**已知限制**：同用户多标签共用 protocol 实例（会话上下文共享）不在 P0 解决，留待 P2。

---

## P1 委托凭据

| ID | 任务 | 依赖 | 验收 |
|---|---|---|---|
| T-08 | 增量 DDL：`agents.instantiation_policy`（默认 per_user）+ `uctoo_session` 两列（`delegation_id` 部分唯一索引）+ `agent_instance` 表（status/creator 注释）+ `operate_log` 四列，按 design §5 | — | 脚本幂等可执行，人工执行后 loaddbinfo |
| T-09 | `AgentPermission.parse`（`agent_definition.cj:69-79`）支持三段式 + 通配符，**默认拒绝**格式非法串（review B1）；新增 `normalizeCapability`：`*`→`*:*:*`、`/*`→`*:*:*`(warning)、`tool:*`→`tool:*:*`、`menu:*`→`menu:*:*`（v1.3/R2）；回归 DataMapper/AgentsDAO/AGENTS.md 同步器 | — | 三段式、`*`/`/*`/`tool:*` 各一用例均规范化正确；非法串拒绝 |
| T-10 | `JWTUtil` 扩展：`generateDelegationToken` + claims 解析（`user`/`session` 语义不变 + `dlg`/`ins`/`def`/`aty`/`esc`）+ `JWTPayload` 新字段，老 token 缺 claim 返回空串 | — | 老 token 验过行为不变；新 claims 可解析 |
| T-11 | `DeserializeUserMiddleware.setUserToLocals:139-143`：`userId` 仍写人类（`p.userId`，决策 5）；补写 `agentInstanceId`/`agentDefId`/`actorType`/`delegationId` | T-10 | 下游 locals 可取 5 字段；`userId` 为人类 id（87 Controller 零改动） |
| T-12 | 新增 `UUIDv5` 派生工具（SHA1，依据 `CosSigner.cj`），实现 `instanceId = UUIDv5(defId, humanUserId)` | T-10 | A/B 不同且稳定；可复现 |
| T-13 | 新增 `DelegationService`：issue（算 id → 签 token → 建 session 行 → 存 TokenManager）/ validate（查 valid + 清缓存）/ revoke（置 invalid） | T-10/T-12 | 委托可单独撤销；委托 token 不写共享列、不下发前端 |
| T-14 | `uctoo_session` 委托行插入按 design §3.4：`id=gen_random_uuid()`、`ip` 显式给值（取不到用 `unknown`）、`user_agent='delegation:<instance>'`、`delegation_id` 独立列（review B4） | T-08/T-13 | 插入不违反 NOT NULL；`findById(id)` 会话语义不被破坏 |
| T-15 | `UctooUserAuthController.autoLoginMainAgent:199-217` 按 `instantiation_policy` 分流：per_user → DelegationService；shared → 原路径（`aty=agent_service`）；失败不阻断登录；委托 token 不进登录响应 | T-08/T-13 | 默认 per_user 签发委托；shared 保持单例；登录响应无委托字段 |
| T-16 | `AuthorizeUtil.logout` 增加 `invalidateDelegationsForUser(userId)`：置 `valid=false` + 主动清 `delegation_id` 缓存（review I4 即时性） | T-13 | A 登出自己立即失效，B 不受影响；缓存同步清除 |
| T-17 | token 刷新路径核对：`refreshTokenAndSetUser:161` 只刷新人类 JWT、不触及委托 token；记录"未来刷新须用 generateDelegationToken"扩展约束（review B3） | T-10 | 人类 JWT 刷新后委托语义不受影响；前端零改动 |
| T-18 | P1 验证清单：A/B 登录得不同稳定 instance_id、库中 0 新行、登出撤销隔离与缓存清除、三段式能力解析、AIP/cron 回归、前端无委托字段 | T-08~T-17 | 写进 test-report，待人工执行 |

**P1 闸口**：人工编译 + A/B 签发与撤销验证通过。

---

## P2 惰性物化与审计

| ID | 任务 | 依赖 | 验收 |
|---|---|---|---|
| T-19 | 新增 `AgentInstanceService.materialize`（幂等 upsert，写 `materialized_reason`，`UNIQUE(def,owner)`） | T-08/T-12 | 重复触发不产生重复行；id 为派生值 |
| T-20 | 物化触发点：LRT 提交 / 第一条持久记忆 / 首次定制配置（选型按现有代码可插入点确定） | T-19 | 只聊天用户无实例行；干活用户恰好 1 行 |
| T-21 | `OperateLogService.resolveAuditActorType` 按 actorType 区分 human/agent_instance/agent_service/system，写 `creator`(人类不变) + `agent_instance_id` + `delegation_id` | T-11 | 审计可按委托圈选；creator 仍是人类（决策 5） |
| T-22（**已勘误作废，不落代码**） | 原要求 `PermissionUtils.hasOwnerUserColumn` 清单补 `operate_log`；实测 operate_log **无 `owner_user_id` 列**（DDL 只加 `agent_instance_id`/`delegation_id`/`actor_type` 三列，见 design §5 / uctooDB.sql），加入会让 `buildOwnershipPredicate` 生成 `owner_user_id = …` 的非法 SQL（review.md D2 已标偏差）。真实需求"人类列表页可见 agent 代建数据"由 T-21 的 creator 保持人类 + operate_log 新三列满足，无需 owner 谓词。**不改动 PermissionUtils。** | T-21 | 代码零改动，文档勘误（test-report §24） |
| T-23 | LRT 链路透传 instance_id / delegation_id，creator 保持人类（先 grep 现有 creator/owner 透传点；未做则补，注意调度驱动入口） | T-13 | 四处归属表口径一致 |
| T-24 | P2 验证清单：物化行数、审计圈选 SQL、LRT 四表归属一致、历史数据查询兼容 | T-19~T-23 | 写进 test-report，待人工执行 |

---

## P3 能力交集

> **v1.6 修订（2026-12-03）**：T-25~T-29 编码已落盘 + T-31 脚本**已实际执行并查库自检通过**。
> **未编译、未实测**；P3 闸口未开。T-30 验证清单见 test-report.md §39.5。
> **T-31 映射规则勘误**：design §4.5 初稿「点分→三段式」映射已被实测证伪，
> 改为「**resource 即 RBAC 权限名、action 为标注维度**」，详见 design.md §4.5.1 与 test-report §39.2.1。

| ID | 任务 | 依赖 | 验收 | 状态 |
|---|---|---|---|---|
| T-25 | 新增 `EffectivePermissionResolver.resolve(user, def)`：读 `RBAC(人类) ∩ agents.permissions(def)`，含三段式通配符，缓存 60s + 双触发失效（角色变更/能力编辑） | T-08/T-11/T-09 | 两种越权用例均算 deny；角色/能力变更后缓存失效 | ✅ 编码落盘（待编译/实测） |
| T-26 | 实现 `DENY_LIST`（改密码/授权/删帐号/支付/系统配置写入/权限表写入），判定顺序：deny → ∩ 能力 → ∈ RBAC；日志 `denied_by=deny_list` | T-25 | 命中 DENY_LIST 一律拒绝；日志可区分 deny_list/intersection | ✅ 编码落盘（待编译/实测） |
| T-27 | `RequirePermissionMiddleware.checkPermission`：仅 `aty=agent_instance` 挂 resolver；人类/agent_service 绕过（review I6） | T-25/T-26 | 人类与 agent_service 路径零影响 | ✅ 编码落盘（待编译/实测） |
| T-28 | 工具级执行点：file/commit/http/webmcp 工具名映射三段式 `permission_name`（优先工具定义 `permission` 字段，无则 `tool:<name>`，映射不到 fail-closed）后走 effective 判定 | T-25 | 工具级越权被拒；未映射有 `denied_by=no_permission_mapping` 日志 | ✅ 编码落盘（复用 `ToolPermissionRegistry` + `AgentCapabilityProvider` 接口注入） |
| T-29 | shadow mode 开关 `AGENT_PERMISSION_INTERSECTION_ENFORCE`，默认 false 只记日志（`denied_by=intersection(shadow)` / `deny_list(shadow)`） | T-27/T-28 | 默认不拦截，日志完整 | ✅ 编码落盘（`.env` + `.env.example` 已加键，默认 false） |
| T-30 | P3 验证清单：shadow 观察项、enforce 后三类越权用例 403、角色变更缓存失效、DENY_LIST 硬拒绝 | T-25~T-29 | 写进 test-report，待人工执行 | ✅ 清单已写进 test-report §39.5（**一项未跑**） |
| T-31（v1.3/R1） | 存量能力迁移（**enforce 前置**）：grep 全仓 `agents.permissions` seed + `AGENTS.md:21-27` + `skills/*/AGENTS.md` 的 `permissions:`，盘点点分两段（`database.uctoo.agents:read`）与冒号两段（`filesystem:read`）声明；人工确认映射后落幂等 DML `sql/incremental/20261121_agent_capability_migrate.sql`，未映射项默认拒绝并列清单 | T-09 | 存量声明全部有映射或列入待确认；脚本幂等，执行后 loaddbinfo | ✅ **脚本已执行**（13/13 映射、非法 0、未映射 0、数据无损）；`loaddbinfo` 待人工 |
| T-32（v1.4/B6+F-k） | 键源分离专项用例：`getSessionId()` 恒 `webmcp-default`；A/B 的 HttpTool 各自持有 `AgentSessionContext`，派生 `u:{A}`/`u:{B}`；并发 tool_call 回传各自收到、无串通道；取不到 token 时有明确日志 | T-06/T-07 | 写进 test-report，待人工执行 | ✅ 已随 P0 闸口通过（test-report §9） |

**P3 闸口**：T-31 存量迁移完成 + shadow 观察一周后，才开 `AGENT_PERMISSION_INTERSECTION_ENFORCE=true`。

---

## 需求覆盖追踪矩阵

| REQ | 任务 | 备注 |
|---|---|---|
| REQ-1 人类登录前置 | T-15/T-17 | 无认证不签发；委托不下发前端 |
| REQ-2 身份可推导 per-user | T-12/T-13/T-19/T-20 | UUIDv5 + 惰性物化 |
| REQ-3 权限交集与 deny | T-09/T-25/T-26/T-27/T-31 | 三段式 parse + 通配符规范化 + 存量迁移 + DENY_LIST + shadow |
| REQ-3.8/3.9（v1.3） | T-09/T-31 | 通配符规范化 + 存量点分声明迁移 |
| REQ-4 会话隔离 | T-01~T-07/T-17/T-32 | P0：SSE key 不变 + protocol 分实例 + token 键从 per-agent context 派生 |
| REQ-4.6 不写共享列 | T-13/T-14/T-17 | 独立验收（review I9 修正） |
| REQ-5 委托可撤销 | T-13/T-14/T-16 | session valid + 登出主动清缓存 |
| REQ-6 四元组审计 | T-11/T-21/T-22/T-23 | creator 人类 + instance + delegation + actorType |
| REQ-7 兼容降级 | T-09/T-10/T-15/T-17 | 老 token / shared / agent_service / AIP / cron |
| REQ-8 执行点清单 | T-27/T-28 | 路由级 + 工具级；行级不动 |
| REQ-9 token 生命周期 | T-06/T-13/T-15/T-17/T-32 | 服务端持有、token 键 `u:{userId}` 由 per-agent context 派生、短生命、不进 refresh、前端零改动 |
| 安全威胁模型 | T-14/T-16/T-26/T-28 | 重放/伪造/串号/跨租户/deny |

---

## 交付节奏

1. v1.1 已完成：research / spec / design / tasks 四份文档落盘。
2. 编码前 grep 核实推翻初稿会话隔离假设 → 四份文档已按事实修正（SSE key 不变 + protocol 分实例）；用户闸口决策"先修正设计、暂不编码"。
3. v1.2 二次复核：并入 `review.md` 5 阻断项 + 10 缺口 + 7 质量问题处置、runtime 日志一致性核对、completion/前端交叉结论；该轮只修 SDD 文档。
4. v1.3 三次复核：据 `review-v2.md` + 二次 grep 解 B6（**双键分离**，并纠正 review-v2 "改键不影响 SSE" 的误判——`WebMCPToolHelper.cj:74` 也用该键做 tool_call 推送）、R1 存量迁移、R2 通配符规范化、R4 死代码删除、R3 测试骨架。
5. v1.4 编码前架构复核：发现全局默认绑定无法承载 per-user token（`WebMCPToolContext` 栈无调用方）；用户拍板改用 LRT 注入范式，`HttpTool` 从实例持有的 `AgentSessionContext` 取 userId，撤销 v1.3 的 `getTokenKey()` 方案。
6. **用户闸口：文档修完即进 code 步**。仓颉代码用 cangjie-coder 技能编写（查阅→检索→编辑→写入），每处改动前核实 API 依据；按 P0 → P1 → P2 → P3 分组，每组完成先静态核对，交人工独立 cmd 编译回传。
7. test 步：只写静态检查 + 人工验证口径，不冒充构建/实测通过。
8. **第 10 轮（2026-11-28~11-29）**：P2 物化与审计四元组实测通过（§35），P2 闸口按判据可开；
   LRT 状态机与进度卡两项修复实测复核（§36）；LRT 首回合闭环复核（§38）。
9. **第 11 轮（2026-12-01~12-03）**：**P3 能力交集全组编码落盘 + T-31 迁移脚本实际执行**。
   - 编码：T-25/T-26（`EffectivePermissionResolver`）、T-27（中间件接入）、
     T-28（工具闸门 + `AgentCapabilityProvider` 接口注入）、T-29（shadow 开关）
     —— 共 13 个代码文件 + 2 个配置文件。
   - T-31：存量迁移脚本**已执行**，查库自检 13/13 映射、非法形态 0、未映射 0、
     数据无损（agents 6 / permissions 441 / role_has_permission 54）。
   - **design §4.5 初稿映射假设被实测证伪**（`uctoo:<table>:<action>` 在库内不存在），
     改为「resource 即 RBAC 权限名、action 为标注维度」，已回填 design.md §4.5.1。
   - 静态自查修掉 4 个编译级问题（`Config` 同名歧义 ×3、`private let` 未全路径初始化、
     跨包类型未导入、开关语义注释）。
   - **未编译、未实测**；T-30 清单写进 test-report §39.5；P3 闸口**未开**。
     详见 test-report.md §39。
