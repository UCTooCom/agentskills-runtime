# 实施检查清单：agent-rbac-delegation-v1

> v1.7（2026-11-24 P0 全量闸口打开）· 每阶段完成后逐项打勾；未打勾项不得宣称该阶段完成。
> 编译由人工独立 cmd 完成；AI 侧只做静态核对并如实标注"待人工编译/实测"。
> ✅ AC-4 / AC-9 普通聊天 SSE（chat §8.1）+ tool_call / token 键派生（test-report §9）均已实测覆盖，
> **P0 全量闸口已打开，P1 解锁**。日志 accessToken 明文（§8.4）纳入 P1 脱敏验收。

## 通用（每阶段强制）

- [ ] 每处仓颉改动前已 grep 到确定依据（import 先例 / 同类实现 / 官方文档），无依据处已停并报告
- [ ] 未运行 `cjpm build` / `cjpm run`（交人工独立 cmd）
- [ ] DB 变更落 `sql/incremental/`，幂等、禁 DROP，人工执行后 `loaddbinfo`
- [ ] 改完做"同族全域 grep"：扫整份 `src/` 而非报错单点，反查本文件其它跨包 API 签名
- [ ] 编译日志回传后登记到 `test-report.md`，按日志逐条修（先确认报错行号在当前磁盘仍存在）

## P0 会话隔离

- [x] T-01 依赖方向 grep：`src/core` 不反向 import `magic.tool`；`AgentSessionContext` 注入先例（LRT）已核实
- [x] T-02 `deriveUserKey(req)` 直读 `req.locals["userId"]`，不走 query/header 降级
- [x] T-03 `_sessions` 三处 key 改为 `deriveUserKey(req)`
- [x] T-04（历史）SSE 键固定方案已被 T-33 取代；真并发实测证明固定键会串号（§3D）
- [x] T-06 `HttpTool` 持有 per-agent `AgentSessionContext`（命名可选构造参数）；`builtin_tools_registry` 透传；`skill_aware_agent` 注入；删 `SessionContext` 死代码回退；`WebMCPToolContext` 不改
- [x] T-33（v1.5）`deriveSessionKey(body, req)` 从 POST body/params 提取前端 UUID；SSE reset/register/push/unregister、`setSessionInfo`、取消通知全部改用它；`registerDefaultContext` 仍 3 参
- [x] T-34（v1.5）`SSEEventBridge` 按 sid 分槽 + 事件从 agent 反查 sid；`clear(sessionId)` 只清本槽；`SkillAwareAgent.sessionId` 只读暴露；`WebMCPProtocol` 3 处 clear 传参
- [x] T-35（v1.5）`activeTasks` 键改 `s:{sid}|{agentName}`，同名 MAIN agent 并发不覆盖 taskId
- [x] T-07/T-32 冒烟用例写进 test-report（§3 + §9）；**人工实测通过**：SSE 不丢 + tool_call 回传不串 + 各自 `AgentSessionContext` 派生不同 token 键
      > v1.7 收口（2026-11-24）：webmcp 全量实测 54 次 tool-result、0 新增超时、11 个 sid；两个不同人类 id 的 `u:` tokenKey。见 test-report §9。
- [x] **T-33~T-35 补测（v1.6 收窄版）**：① C6 正向续史（`loaded` 日志已验证）；② C7 双入口一致（用户实测两入口）；③ A/B 前端 WebMCP tool_call 结果不串（§9.1）；④ A/B 出站 HttpTool 派生 `u:{A}`/`u:{B}` token 键（§9.2）。
- [x] **P0 闸口：已打开**（2026-11-24，四项证据齐全，见 test-report §9.3）→ 进入 P1

## P1 委托凭据

> v1.8（2026-11-24）：T-08~T-17 编码已落盘、静态自查通过。
> **待人工执行 DDL + 独立 cmd 编译 + A/B 签发撤销实测**，P1 闸口未开。

- [x] T-08 增量 DDL 落盘 `sql/incremental/20261121_agent_delegation_rbac.sql`（幂等、禁 DROP）；**待人工执行 + loaddbinfo**
- [x] T-09 `AgentPermission.parse` 三段式 + `normalizeCapability`（全通/旧通配/`tool:*`/`menu:*`/三段式/非法串），非法串默认拒绝
- [x] T-10 claims 扩展（`dlg`/`ins`/`def`/`aty`/`esc`）+ 老 token 缺 claim 返回空串；`JWTPayload` 新字段带默认值，老 4 参构造零改动
- [x] T-11 `locals["userId"]` 仍写人类；补 `agentInstanceId`/`agentDefId`/`actorType`/`delegationId`（87 Controller 零改动）
- [x] T-12~T-14 复用 `f_util.UUID.sha1` 派生 instance_id（有意偏离标准 UUIDv5，见 design §3.2 勘误）+ `DelegationService` + 委托 session 插入（DAO 定制区原生 SQL，id/ip/delegation_id 按 §3.4）
- [x] T-15 策略分流（per_user 建会话后签发委托 / shared 保留旧 D3），失败不阻断登录、委托 token 不进响应
- [x] T-16 登出撤销 + 主动清有效性缓存 + 清 `u:{userId}` token 槽
- [x] T-17 刷新路径复核：两处 `generateAccessToken` 均不触及委托 token，无需改码
- [x] AC-P1-5 日志脱敏（§8.4）：`DeserializeUserMiddleware.cj:40` accessToken 明文书指纹、`WebMCPController.cj:826` 连接 token 回显改摘要；委托链路复核干净（test-report §16）。**2026-11-25 重编 runtime 后实测通过**：新格式 `accessToken received, len=…, fingerprint=…` 45 次、完整 JWT 0 次（§19.1）
- [x] AC-P1-1 签发实证（2026-11-25 日志，test-report §17/§20）：per_user 分流、委托写 `u:` 槽、instance_id 跨会话稳定且跨用户互异（demo `01012391…` / test1 `259cc38b…`）、delegation_id 每次登录更新
- [x] **AC-P1-3 撤销隔离实证（2026-11-25 §20）**：修复前端登出 `Bearer null` 缺陷（store logout 调 API 提前到 clearToken 之前，§19.2/19.4）后重编 web，A/B 双用户实测——A 登出触发 `invalidated delegations rows=4`、psql 查库 A 4 行委托全 `valid=f`、B 本轮委托 `beeff842` 仍 `valid=t`、B 继续聊天无 401/403
- [ ] P1 闸口：人工编译 + A/B 签发撤销验证（**未全开**）— 编译/DDL/AC-P1-1/AC-P1-3/AC-P1-5 均通过；**仅剩** 10.3 的 AC-P1-2 兼容性（shared 策略/老 token/cron）与 AC-P1-4 能力解析核表（§18.4/18.5），补测回传后即可判闸口解锁 P2

## P2 物化审计

> 2026-11-25 编码静态落盘（§23/§24）；2026-11-28 三任务实证完成（§35），P2 闸口按手册判据可开。

- [x] T-19 `AgentInstanceService.materialize` 幂等 upsert（DAO `ON CONFLICT (def,owner)` + 派生 id + 软删除复活），静态自查通过
- [x] T-20 物化触发点接在 `submitTask`（三入口汇聚、纯聊天不触发），静态自查通过
- [x] T-21 审计四元组**返工落盘 + 实证通过**（test-report §32/§35）：改从服务端 `TokenManager["u:"+userId]` 委托 token 解析三元组，`recordPluginLog`/`recordMcpCallLog` 透传三列；调用点零改动。2026-11-28 查库实证：1 行写审计四列全对（creator=人类、instance=派生、delegation 非空、actor_type=agent_instance），全库非 NULL 计数=1，§31.2 失败根因已闭环
- [x] T-22 勘误作废（operate_log 无 owner_user_id 列，不纳入 owner 谓词），代码零改动，tasks.md/design.md 已标注
- [x] T-23 归属口径核对：LRT 产物表 creator 沿用双身份语义（agent 帐号）、owner_user_id=人类；REQ-6 四元组作用域为 operate_log 审计表，不冲突，无需改 LRT 产物表 creator
- [x] §24.2 物化查库实证通过（2026-11-27 §31.1）：双用户各 1 行、id 派生、creator 人类、reason=lrt_submit、唯一索引保证幂等
- [x] §24.2 幂等**运行时实证**通过（2026-11-27 §33.2）：demo 第二次提交同类 LRT，物化 id 仍 01012391、查库仍恰好 2 行未新增 → upsert 幂等实证
- [x] §24.4 归属口径查库复核通过（§31.3）
- [x] **P2 闸口：三任务实证完成，按手册判据可开**（2026-11-28 §35，待用户确认）— 物化幂等（§31.1/§33.2）、归属口径（§31.3）、审计四元组首次真实落值四列全对（§35.2，SQL A/B/C/D 全通过）均成立。两个非 P2 问题单独立项：LRT 状态机未闭环（规划 Request timeout，§35.4.1）、cli_execute 读 .env 明文凭证落日志（§35.4.2）

## P3 交集

> v1.8（2026-12-03）：T-25~T-29 编码已落盘 + T-31 脚本**已实际执行**并查库自检通过。
> **未编译、未实测**；P3 闸口未开。T-30 验证清单见 test-report.md §39.5。

- [x] T-31 **前置**：存量能力声明盘点 + 映射 + 幂等 DML
      → **脚本已执行**（`sql/incremental/20261121_agent_capability_migrate.sql`）。
      自检：声明 13 项、映射 13 项（100%）、非法形态 0、未映射 0；
      数据无损（agents 6 行 / permissions 441 行 / role_has_permission 54 行）。
      **映射规则已勘误**：design §4.5 初稿「点分→三段式」被实测证伪
      （库内不存在 `uctoo:<table>:<action>` 权限名），改为
      「**resource 即 RBAC 权限名、action 为标注维度**」（design.md §4.5.1）。
      待人工：`loaddbinfo`（本次未改表结构，必要性有限）
- [x] T-25/T-26 resolver + DENY_LIST + 双触发缓存失效
      → `EffectivePermissionResolver.cj`（482 行）：短路顺序 deny_list →
      agent_not_declared → rbac_missing/intersection；60s 缓存（HashMap+Mutex+TTL）；
      失效入口 `invalidateByUser` / `invalidateByDef`，推导集中到 `AgentCapabilityCacheInvalidator`
- [x] T-27 仅 `agent_instance` 挂 resolver，人类/`agent_service` 绕过
      → `RequirePermissionMiddleware` 新增 `Option<EffectivePermissionResolver>` 构造参数
      （默认 `None` 兼容旧装配）；仅 `locals["actorType"]=="agent_instance"` 才判定；
      拒绝返 `errno 40303`
- [x] T-28 工具级映射 + fail-closed
      → `AgentToolPermissionGate.cj` + `src/tool/agent_capability_provider.cj` 接口
      （避免 `magic.tool` → `magic.app` 包循环依赖）+ `tool_dispatcher.cj` 两处接入
      （`dispatchInternal` 执行点 + `getAvailableTools` 清单，口径一致）；
      复用既有 `ToolPermissionRegistry`，未注册工具 → `denied_by=no_permission_mapping`
- [x] T-29 shadow mode 默认关
      → `Config.parseBoolEnv` + `.env`/`.env.example` 的 `AGENT_PERMISSION_INTERSECTION_ENFORCE=false`
      （`.env` 已备份 `.env.backup-p3-20261203-175822`）；shadow 日志带 `(shadow)` 后缀
- [x] T-30 验证清单已写进 test-report §39.5（8 小节、含可执行判据与只读 SQL）
- [x] **人工编译**：用户 2026-12-04 确认 `cjpm build` 成功、runtime 已启动；6 轮语法/类型错误全清（§39.7~§39.12）
- [x] **零回归实测**：2026-12-04 09:10 `verify_p3_intersection.py` 15 PASS；人类路径 `errno 40303` 计数 = 0；基础回归 24/1/0、扩展回归 18/0/3 与基线一致（§39.13）
      ⚠️ `agent_service`/老 token/cron/AIP 的独立压测仍待人工补（当前库内无 `agent_instance` 主体，求交路径 shadow 期不可达）
- [ ] shadow 观察一周 → 据 `denied_by` 日志补映射 → 才开 enforce
- [ ] P3 闸口：enforce 后越权 403、存量 agent 不被全量拒绝（`denied_by=intersection` 占比 < 5%）

## 前端（本工程范围外）

- [ ] 确认 web-admin 本工程范围内零改动（委托 token 不下发、SSE 键不变）；config/entity 组件改动属 system-config-sync-v1 的正确测试改动，不计入本项
