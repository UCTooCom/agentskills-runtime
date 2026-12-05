# 任务分解：system-config-sync-v1

> SDD 工程：`system-config-sync-v1`（系统配置单一真相源与分层投影 · `.env` ↔ `config` 表同步治理）· task 步 · 2026-11-30 · **v1.4（第三方复核后四次修订基线）**
> 输入依据：派单底稿 `_brief.md`（事实与用户拍板决策，不改写、不推翻）、`review.md`（第三方复核报告第九节 N1~N7、第十节 N8 + N2 撤回，以及第十一节 N9/N10（N11 仅涉及 design）、第十二节 N12/N13/N14 + 主 agent v1.4 修订决策表）、`spec.md`（10 条 REQ-SCFG-001 ~ 010、61 条 EARS 验收）、`design.md` v1.4（P0~P3 分期、12 项复用清单、5 条交接项决策 D1~D5、11 个安全校验点 S1~S11、13 条风险 K1~K13、12 条防回退判据 G1~G12）、模板 `templates/tasks-template.md`、写作规范 `agents/sdd-task-planner.md`。
> 边界声明：本文只做**任务拆分（WHAT to do）**，不改需求范围、不写实现代码。所有类名、字段名、SQL、接口路径均引自 `design.md`，编码步须先按开发规范核实再落地。
> 需求编号体系：`REQ-SCFG-001` ~ `REQ-SCFG-010`，与 research / spec / design / tasks 四步一致引用。
> 分期主干：**准备动作 → P0（001→002→003→004→005，010 与 002 同期）→ P1（006/007）→ P2（008）→ P3（009）→ 全局收口**，严格遵循 design D5 依赖链。
> 工程红线：**AI 不运行 `cjpm build`**，编译由人工在独立 cmd 执行并回传日志；**仓颉代码须用 cangjie-coder 技能**；DB 变更只给增量脚本，人工执行。

---

## 开发规范（全任务强制遵守）

1. **语言与工具绑定**：仓颉（`.cj`）改动一律用 `cangjie-coder` 技能（查阅 → 检索 → 编辑 → 写入），每处改动前先 grep 工程内既有 import / 同类实现 / 官方技能，确认 API 存在；查不到即停并报告，禁止凭印象写 API。前端 `env-generator.ts`（TS）→ web-coder / fullstack-codegen；管理页前端 → web-coder。
2. **复用优先（铁律 9 / 14）**：先回答"能不能复用"再决定"新建"。本工程**必须复用**下列既有设施，禁止重新实现第三套：`SyncManager`（编排）、`SyncHandler`（接口契约，不加新方法）、`SyncContext`（防循环）、`SyncInterceptor`（AOP 骨架）、`SyncScanJob` + `SchedulerEngine`（定时）、`/sync/*`（手工 API）、`EnvFileService`（原子/批量写）、`ConfigValidator`（校验）、`ConfigPO.envKey`（幂等键）、`llm_channel` 专用解析路径。design §1.1 已给出 12 项复用清单，任务只做 key 级适配与注册。
3. **新增列的复用不成立理由**：每条新增列都必须在 design §4.3 / spec §6.4 已给出的理由框架内落地，编码步不得删改理由。`last_synced_at` 语义与值保留不变（CMP-2），新列并存不替换。
4. **DB 变更流程（铁律 14）**：增量脚本落 `sql/incremental/`，幂等（`IF NOT EXISTS`）、禁 `DROP`/`CREATE TABLE`；【人工】执行后依次 `loaddbinfo` → `crudgen`/`plugingen` → `crudweb` 重新生成五层结构；新列读写代码写在 `//#endregion AutoCreateCode` 之后的自定义区；宿主路由补 `permissions` + `role_has_permission` 登记，否则 403。
5. **编译约束（硬）**：AI 不运行 `cjpm build`、不做类型检查/lint；所有"出口闸口"任务只写静态检查与人工验证口径，**编译与日志回传由人工在独立 cmd 完成**，未回传前不得标记构建通过（G12）。
6. **敏感值底线（用户硬约束）**：`.env` 是敏感配置唯一真相源，`config` 表所有值列对敏感项一律 `***`；禁止掩码回写 `.env`；禁止配置治理触碰 `llm_channel`（读/写/迁移/删除次数恒为 0）。敏感判定唯一定义点为 `SensitiveKeyRule`，12 关键词写死（design D3）。
7. **生成规则**：类名 PascalCase、方法 camelCase、常量 UPPER_SNAKE_CASE、列名 snake_case；分层遵循 design §2.1（Controller 只做参数与鉴权、Service 承载业务、Model 承载 ORM、Route 只声明路径）；统一错误响应与软删除约定。
8. **分期闸门**：每组出口闸口通过（人工编译回传 + 静态核查 + 冒烟口径写入 test-report）后才进入下一期；P1 依赖 P0 全完成，P2 依赖 REQ-SCFG-003，P3 依赖 REQ-SCFG-002 + REQ-SCFG-003。
9. **人工/AI 分工显式标注**：凡 DB 执行、编译、生产库核对等动作以【人工】标注；AI 只产出脚本、代码改动与验证口径，不冒充执行通过。
10. **进度与留痕**：多轮修订须在"修订记录"留痕；验证结果统一写入 `specs/system-config-sync-v1/test-report.md`（由 test 步承接），本文不冒充实测通过。
11. **语言标签（逐任务）**：每条**编码任务**的任务块内必须带 `- **语言**：` 行，取值 `cangjie` / `web` / `app`，与任务总览表的"执行角色"一致（`cangjie-coder`→`cangjie`、`web-coder`→`web`）。非编码任务（DB 执行、编译、闸口验证、文档复核）不加语言标签。

---

## 任务总览

状态图例：`[ ]` 待开始 / `[进行中]` / `[已完成]` / `[阻塞]`。执行角色：`cangjie-coder`（仓颉）/ `web-coder`（前端 TS）/ `人工`（DB、编译、核对）/ `AI 文档`。语言列标注该任务的编码语言（`cangjie` / `web` / `app`），与任务块内的 `- **语言**：` 一一对应；`—` 表示非编码任务（DB 执行、编译、闸口验证、文档复核）。

### 准备动作（DDL 与底层设施，先于 REQ-SCFG-001，不依赖任何 REQ）

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-001 | 新增列复用不成立理由复核 + 存量 `env_key` 一次性确认查询 + 留档 | REQ-003/006（§6.4） | §4.3 / K7 | 人工 + cangjie-coder | cangjie | [ ] | 核对结论 + 索引/重复查询留档 |
| T-002 | 编写增量 DDL 脚本（8 列 + 回填 + 既有索引确认） | REQ-003/006（§6.4） | §4.2 / §4.4 | cangjie-coder | cangjie | [已完成] | `sql/incremental/20261130_config_sync_metadata.sql` |
| T-003 | 【人工】执行 DDL + 重跑脚手架 + 权限登记 | CMP-4（§4.4） | §4.6 / 铁律 14 | 人工 | — | [ ] | 生成物 + 权限记录 |
| T-004 | `EnvFileService` 扩展：唯一 tmp + 写互斥 + `removeEnvKeys` | REQ-005（§5.5） | §3.5 / K2 | cangjie-coder | cangjie | [已完成] | 改造后的 `EnvFileService.cj` |

### P0（001 → 002 → 003 → 004 → 005，010 与 002 同期）

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-005 | `ConfigWriteSource.cj` 值对象（枚举 + Item + Result） | REQ-001（§5.1） | §3.1.1 / §5.1 | cangjie-coder | cangjie | [已完成] | `ConfigWriteSource.cj` |
| T-006 | `ConfigWriteGateway` 骨架 + `write()` 四环节强制顺序 + 错误码 | REQ-001（§5.1） | §3.1.1 / §3.1.2 / §3.1.4 | cangjie-coder | cangjie | [已完成] | `ConfigWriteGateway.cj` 骨架 |
| T-007 | Gateway 声明层提交 + 投影刷新 + 审计（真值/掩码写值规则） | REQ-001/003（§5.1/§5.3） | §3.1.2 / §3.1.3 / §7.4 | cangjie-coder | cangjie | [已完成] | Gateway 单键写通链路 |
| T-008 | `SensitiveKeyRule.cj` 单点规则（12 关键词 + 掩码 + 掩码识别） | REQ-002/010（§5.2/§5.10） | D3 / §7.1 S1·S6 / §7.3 | cangjie-coder | cangjie | [已完成] | `SensitiveKeyRule.cj` |
| T-009 | 堵明文缺口：`ConfigService.updateConfigByKey` 转纯转发 | REQ-002（§5.2） | §7.1 S2 / K4 / E4 | cangjie-coder | cangjie | [已完成] | 改造后的 `ConfigService.cj` |
| T-010 | 删除散落敏感判定副本，判定统一到单点 | REQ-002（§5.2） | D3 / §7.1 S4 / G10 | cangjie-coder | cangjie | [已完成] | `ConfigSyncHandler.cj` 去重 |
| T-011 | `llm_channel` 边界门：`LLM_CHANNEL_*` 拒绝 + 全链路零引用 | REQ-010（§5.10） | §7.1 S10 / §7.2 / G8 | cangjie-coder | cangjie | [已完成] | 边界校验 + 静态核查证据 |
| T-012 | 三态列接入投影 + 状态机单向流转 + `reconcileStartup()` 实现（P0） | REQ-003（§5.3） | §3.6 / §4.2 | cangjie-coder | cangjie | [已完成] | 三态读写与流转实现 + `reconcileStartup()` 方法（在既有 `ConfigSyncHandler` 类中新增静态方法） |
| T-013 | `declared_hash`（SHA-256 真值）+ 敏感键变更检测 | REQ-003/002（§5.3/§5.2） | §3.1.3 / §3.2.3 | cangjie-coder | cangjie | [已完成] | 指纹计算与比对逻辑 |
| T-014 | 管理页 CRUD 入口收敛（add/edit/del → Gateway） | REQ-004（§5.4） | §3.8 #3 / §5.4 | cangjie-coder | cangjie | [已完成] | 改造后的 `ConfigController.cj` |
| T-015 | API/批量/导入入口收敛（key/:key、batch、import → Gateway） | REQ-004（§5.4） | §3.8 #4·#5 / §5.4 | cangjie-coder | cangjie | [已完成] | 改造后的 Controller/Route |
| T-016 | CLI 入口收敛（set/unset/sync from-env） | REQ-004（§5.4） | §3.8 #6·#7 / §5.6 / CMP-5 | cangjie-coder | cangjie | [已完成] | 改造后的 `config_cli.cj` |
| T-017 | PC `env-generator` 增量 merge（D2）+ 3 处落盘点 | REQ-004（§5.4） | D2 / §3.7 / K6 / G4 | web-coder | web | [已完成] | merge helper + 落盘改造 |
| T-018 | 启动单链路 + 清理 `[STARTUP-DIAG]` 调试输出 | REQ-004/006（§5.4/§5.6） | §3.2.5 / E7 / K3 / G7 | cangjie-coder | cangjie | [已完成] | 改造后的 `main.cj` |
| T-019 | `Gateway.writeBatch`：批量校验 + 一次提交 + 失败回退 | REQ-005（§5.5） | §3.1.1 / §8.3 / E5 | cangjie-coder | cangjie | [已完成] | 批量写通链路 |
| T-020 | `batchUpdateConfigs` 转 `Gateway.writeBatch`（修伪批量） | REQ-005（§5.5） | §7.1 S3 / K5 | cangjie-coder | cangjie | [已完成] | 改造后的批量方法 |
| T-021 | P0 出口闸口（编译回传 + 明文扫描 + 旁路核查 + 并发冒烟 + 启动全量对账判据） | REQ-001~005/010 | §9.1 / G1~G12 | 人工 + AI 文档 | — | [验证口径已就绪/待人工] | 验证口径 = `test-cases.md` §1(TC-00) + §2(A 组)；报告 = `test-report.md`（含 `pending_restart=true AND env_key IS NOT NULL` 行数=0 且连续两次重启后仍为 0）；历史 `operate_log` 决策已拍板 A（零删改，见 `operate-log-history-cleanup.md` §3.2），该项不再阻塞 |

### P1（006/007，依赖 P0 全完成）

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-022 | `ConfigSyncHandler <: SyncHandler` 契约落地 + key 级适配 | REQ-006（§5.6） | E1 / §3.2.1 / D4 | cangjie-coder | cangjie | [已完成] | 改造后的 `ConfigSyncHandler.cj`（人工编译通过 12-01） |
| T-023 | `syncFromFileSystem` + `detectChanges`（真值指纹）+ `syncToFileSystem` 投影校准 | REQ-006/007/002（§5.6/§5.7/§5.2） | §3.2.2~§3.2.4 / K1 / S7 | cangjie-coder | cangjie | [已完成] | 三方向同步实现（含 Deleted 跳过约定与 handler 级 Startup 分支）；引用 T-012 的 `reconcileStartup()`（人工编译通过 12-01） |
| T-024 | `SyncInterceptor` 扩展：认 `ConfigDAO`/`ConfigPO` + `envKey` 反查 | REQ-006（§5.6） | E2/E3 / §3.3 / K10 | cangjie-coder | cangjie | [已完成] | 改造后的 `SyncInterceptor.cj`（人工编译通过 12-01） |
| T-025 | `SyncManager.setupHandlers()` 注册 config + 旧链路退役 | REQ-006（§5.6） | §3.4 / §3.2.5 / G7 | cangjie-coder | cangjie | [已完成] | `SyncManager.cj` 新增 `registerHandler()` + `main.cj` 组合根注入（注册点偏离见 test-report §6；人工编译通过 12-01） |
| T-026 | `SyncContext` 防循环接入（投影写/回写零递归） | REQ-007（§5.7） | R3 / §3.2.4 / G6 | cangjie-coder | cangjie | [静态核对通过] | 防循环接入实现 |
| T-027 | 定时扫描覆盖 config（复用 `SyncScanJob`，新增任务=0） | REQ-007（§5.7） | R5 / §9.1 P1 | cangjie-coder | cangjie | [静态核对通过] | 定时覆盖核对证据 |
| T-028 | 手工 `/sync/*` API 扩展 `entityType=config` | REQ-007（§5.7） | R6 / §5.3 / K9 | cangjie-coder | cangjie | [代码完成/待编译] | 新增 `ConfigSyncStatus.cj` + `SyncService`/`SyncController` config 分支（见 test-report §7） |
| T-029 | P1 出口闸口（编译 + agents/skills 回归 + 双链路=0 + 递归=0） | REQ-006/007 | §9.1 / CMP-3 / G6·G7 | 人工 + AI 文档 | — | [验证口径已就绪/待人工] | 验证口径 = `test-cases.md` §3(B 组 TC-B1~B5)；报告 = `test-report.md` |

### P2（008，依赖 REQ-SCFG-003）

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-030 | `HotRefreshRegistry.cj` 白名单（4 键）+ 判定标准（3 条件） | REQ-008（§5.8） | D1 / §6.1 | cangjie-coder | cangjie | [代码完成/待编译] | `HotRefreshRegistry.cj`（见 test-report §8） |
| T-031 | 4 个 reload 闭包 + `setEnv` 真值注入（敏感项从声明层取值） | REQ-008/002（§5.8/§5.2） | D1 白名单表 / S7 | cangjie-coder | cangjie | [代码完成/待编译] | `Config.reloadChannelProbeSetting` + Gateway 接入 + 探活调度每轮重读（见 §8） |
| T-032 | 热刷新状态流转：成功清标记 / 失败保留 / 黑名单维持待重启 | REQ-008/003（§5.8/§5.3） | §3.6 / D1 | cangjie-coder | cangjie | [代码完成/待编译] | `ConfigProjectionWriter.markEffective()`（见 §8） |
| T-033 | P2 出口闸口（编译 + 4 键不重启生效 + 失败保留待测重启） | REQ-008 | §9.1 P2 | 人工 + AI 文档 | — | [验证口径已就绪/待人工] | 验证口径 = `test-cases.md` §4(C 组 TC-C1~C4)；报告 = `test-report.md` |

### P3（009，依赖 REQ-SCFG-002 + REQ-SCFG-003）

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-034 | 三态查询 API 返回字段（declaredValue/effectiveValue/pendingRestart/syncStatus） | REQ-009（§5.9） | §5.5 | cangjie-coder | cangjie | [代码完成/待编译] | ConfigPO 三态字段经 sanitizeForDisplay 出响应（蛇形口径，见 test-report §9） |
| T-035 | `toSafeVO()` 敏感项只读（全字段掩码 + editable=false + 禁掩码回传） | REQ-009/002（§5.9/§5.2） | §7.1 S8 / G3 | cangjie-coder | cangjie | [代码完成/待编译] | `ConfigService.sanitizeForDisplay()`（见 §9） |
| T-036 | 管理页前端三态渲染 + 差异标注 + 敏感只读控件 | REQ-009（§5.9） | §5.5 / EARS-009-01~06 | web-coder | web | [代码完成] | `config-table.vue` 三态列 + 差异标注 + 敏感行拦截（见 §9） |
| T-037 | P3 出口闸口（编译 + 响应无明文 + sensitive=true 不可编辑） | REQ-009 | §9.1 P3 / SEC-4 | 人工 + AI 文档 | — | [自动化已执行并回归/**通过**] | 验证口径 = `test-cases.md` §5(D 组 TC-D1~D6) + §5.2(SEC-2)；报告 = `test-report.md`。2026-12-02 自动化执行命中**缺陷 A**（errno 未映射 HTTP 状态码）；缺陷 A 已于 18:00~18:20 修复、20:20~20:47 编译并回归通过（TC-D4/TC-D5/TC-E-SEC2 全绿，EX-01 HTTP=403+40301、EX-21 三条映射全绿）；TC-D5 原恒判 SKIP，已补自建前置使其真正执行。剩余：TC-D6 页面渲染仍需人工看一眼 |

### 全局收口

| 编号 | 任务 | 关联需求(spec §) | 关联设计(design §) | 执行角色 | 语言 | 状态 | 预计产出 |
|---|---|---|---|---|---|---|---|
| T-038 | 全量 DFX 验证（PERF/REL/SEC/MNT/CMP 五类逐条验证或豁免） | spec §4 全部 | §8 / §9.3 | 人工 + AI 文档 | — | [自动化已执行并回归/**部分通过**·第 4 缺陷已按 A 修复·**已编译·已实测通过**] | DFX 验证表 = `test-cases.md` §6（27 条目，含 ✅ 静态通过标记与 ⬜ 待人工标记）。2026-12-02 自动化执行命中**缺陷 A**（errno 未映射状态码）与**缺陷 B**（MNT-2 失败写入 `sync_log` 无留痕），两者已修并回归通过（扩展执行器 18 PASS / 0 FAIL / 3 SKIP，3 SKIP 为 PERF 环境阻塞）；**顺带发现第 4 个既有缺陷**：f_orm `toMap()` 读 NULL 时间列抛异常 ⇒ `/sync/summary` 的 config 块恒为 0、`/sync/status/config` 对 7 个 `last_sync_at IS NULL` 的键 404（根因 `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:966`）。**2026-12-02 用户拍板方案 A**（调用侧 SQL 兜底）并已实施：`ConfigSyncStatus.cj` 两条 SQL 全列 `coalesce` 兜底 + 汇总改为单行聚合（`count(*) filter` 分桶）+ 新增 `asInt32`/`saturateToInt32`；TC-B4 判据已补强（`config.total > 0` 且等于库内实际行数）。**2026-12-03 00:41~01:05 已编译并实测通过**：用户 12-02 23:07 人工编译（产物 mtime 23:07 > 源码 21:48）、23:24 启动 runtime（pid 20668）；`config.total` 0→**66**、`config.synced` 0→**66**、三个 NULL 键 404→**200**（`lastSyncAt` 不出现）、服务端日志 0 次 `getConfigSummary failed`/`getConfigStatus failed`（全日志 error/exception 0 命中）、基础 **24 PASS/1 FAIL**（唯一 FAIL 仍是 §17.5 允许降级的 TC-C4，无新增失败）、扩展 **18 PASS/0 FAIL/3 SKIP**、收尾基线 8 项全一致（TC%=0、存量 66、全表 83、`.env` TC_=0 等）—— 详见 `test-report.md` §20.7；PERF-1~3 需机器空闲后重跑 |
| T-039 | 文档一致性复核（spec/design/tasks 无漂移 + 矩阵回填 + 修订留痕） | 全部 | 全文 | AI 文档 | — | [ ] | 复核记录 |

**任务总数：39 条**（准备 4 / P0 17 / P1 8 / P2 4 / P3 4 / 全局收口 2），低于铁律 15 的 40 条上限。

---

## 任务依赖关系图

```
【准备动作】（互不依赖，均须在 P0 编码前完成）
T-001（复用理由复核+存量核对）
   └─> T-002（增量 DDL 脚本）─> T-003【人工执行+脚手架+权限】
T-004（EnvFileService 唯一 tmp+互斥+removeEnvKeys）  ← 与 T-001~T-003 可并行

【P0 主链：严格 001→002→003→004→005，010 与 002 同期】
T-005（值对象）→ T-006（Gateway 骨架+四环节）→ T-007（声明层提交+投影+审计）   ← REQ-001
                                      │
        ┌─────────────────────────────┼─────────────────────────────┐
        │                             │                             │
   T-008（敏感单点规则）          T-012（三态+状态机+reconcileStartup 实现，在既有 ConfigSyncHandler 类中新增静态方法）          T-019（writeBatch 一次提交）
        ├─> T-009（堵明文缺口）        └─> T-013（declared_hash）     └─> T-020（修伪批量）
        ├─> T-010（删散落副本）
        └─> T-011（llm_channel 边界，REQ-010 与 002 同期）
        │                             │                             │
        └──────────┬──────────────────┴─────────────────────────────┘
                   ▼
        T-014（CRUD 收敛）→ T-015（API/批量/导入）→ T-016（CLI）→ T-017（PC merge）→ T-018（启动单链路）  ← REQ-004
                   └──────────────────────┬─────────────────────────────┘
                                          ▼
                              T-021【P0 出口闸口】
                                          │（P0 全部完成）

【P1：依赖 T-021】
T-022（handler 契约+key 级）→ T-023（三方向同步）→ T-024（Interceptor）→ T-025（注册+旧链路退役）
                                      │
T-026（SyncContext 防循环）→ T-027（定时）→ T-028（手工 API）
                   └──────────────────┬──────────────────┘
                                      ▼
                           T-029【P1 出口闸口】

【P2：依赖 REQ-003（T-012/T-013）与 T-021，不必等 P1】
T-030（白名单+判定）→ T-031（4 reload 闭包）→ T-032（状态流转）→ T-033【P2 出口闸口】

【P3：依赖 REQ-002（T-008/T-009）与 REQ-003（T-012），不必等 P1/P2】
T-034（三态 API）→ T-035（toSafeVO 只读）→ T-036（前端渲染）→ T-037【P3 出口闸口】

【全局收口】
T-038（DFX 全量验证）← 依赖 T-021/T-029/T-033/T-037
   └─> T-039（文档一致性复核）

关键路径：T-001→T-002→T-003→T-005→T-006→T-007→T-008→T-009→T-012→T-014→…→T-021→T-022→…→T-029→T-038→T-039
可并行：T-004 与准备链并行；T-011（REQ-010）与 T-009/T-010 并行；P2 链与 P1 链并行；P3 链与 P1/P2 并行。
阻塞点：T-003（人工 DDL 未执行则三态列不可用，T-012 起全部阻塞）；T-021/T-029/T-033/T-037（人工编译未回传则不得进入下一期）。
```

---

## 任务详细说明（按编号展开）

### 准备动作

#### T-001 新增列复用不成立理由复核 + 存量 `env_key` 一次性确认查询 + 留档
- **语言**：`cangjie`
- **目标**：落实铁律 9（新增列须写复用不成立理由）与 D4/K7 的一次性确认，为 T-002 增量脚本提供事实基线。关联 REQ-SCFG-003/006，design §4.3、spec §6.4、风险 K7。
- **输入**：design §4.2（8 列 + 索引确认）、§4.3（复用不成立论证）、spec §6.4；基线 DDL `sql/public202609152318.sql:17325-17348,17359,17368`；既有唯一索引证据 `sql/public202609152318.sql:61001-61003`、`sql/uctooDB.sql:2035`、`sql/incremental/config_table_extension.sql:49`。
- **步骤**：1）逐列复核 design §4.3 的 5 组复用不成立理由（`source_path`/`sync_status`/`last_sync_at` 对 `last_synced_at`；三态列对 `value`；`declared_hash` 对时间戳/掩码；`write_source` 对 `creator`；**唯一索引已确认存在，无需新增/重建**——证据 `sql/public202609152318.sql:61001-61003`、`sql/uctooDB.sql:2035`、`sql/incremental/config_table_extension.sql:49`），确认理由齐备且与 spec §6.4 一致；2）【人工】执行一次性确认查询并留档：`SELECT to_regclass('public.idx_config_env_key');` 与 `SELECT env_key, count(*) FROM public.config WHERE env_key IS NOT NULL GROUP BY env_key HAVING count(*) > 1;`；3）事实基线：唯一索引 `idx_config_env_key` 已存在（谓词 `WHERE env_key IS NOT NULL` 含软删行），"去重"前提不成立，本任务不作为 T-002 的阻塞项；4）仅当查询显示索引缺失（生产库未应用 `config_table_extension.sql`）时，才恢复"先去重、后建索引"流程，并【人工】确认处理方案。
- **产出物**：复用理由复核结论；索引存在性与重复值两条确认查询的留档结果（仅索引缺失时附去重清单）。
- **验收**：5 组复用不成立理由逐条有结论且与 design/spec 无矛盾；两条确认查询已执行并留档；索引存在时不新建/重建唯一索引、不作为 T-002 前置阻塞。
- **风险**：K7（软删键复活路径与既有唯一索引谓词的兼容风险）——索引谓词 `WHERE env_key IS NOT NULL` 含软删行，复活逻辑须按 T-002/T-022 执行；复用理由若被删改将违反铁律 9。

#### T-002 编写增量 DDL 脚本（8 列 + 回填 + 既有索引确认）
- **语言**：`cangjie`
- **目标**：产出幂等增量脚本，为 Gateway、三态与同步编排提供物理列。关联 REQ-SCFG-003/006，design §4.2/§4.4、CMP-4、G9。
- **输入**：T-001 复核结论；design §4.4 脚本样例；`sql/incremental/` 既有风格（`goai2026_p1_verification_records.sql`）；既有唯一索引证据见 T-001 输入。
- **步骤**：1）新建 `sql/incremental/20261130_config_sync_metadata.sql`；2）`BEGIN` + 8 个 `ADD COLUMN IF NOT EXISTS`（`source_path`/`sync_status`/`last_sync_at`/`declared_value`/`effective_value`/`pending_restart`/`declared_hash`/`write_source`），类型与注释严格照 design §4.2，**本期维持 8 列，不新增 `operator_id`、不新建审计表**（N2 撤回扩表，操作人审计复用既有 `sync_log.creator`）；3）存量行回填**分两步、顺序不可颠倒**（N4）：① **先标敏感**——`UPDATE config SET is_sensitive=true WHERE env_key ILIKE ANY (ARRAY['%API_KEY%','%SECRET%','%PASSWORD%','%PASSWD%','%TOKEN%','%PRIVATE_KEY%','%ACCESS_KEY%','%AUTH_CORE%','%ENCRYPTION_KEY%','%ENC_KEY%','%DATABASE_URL%','%CONNECTION_URL%']);`（按 D3 的 12 关键词，覆盖关键词命中但历史 `is_sensitive` 为 NULL/false 的行）；② **后洗值**——`value`/`declared_value`/`effective_value` 用 `CASE WHEN is_sensitive THEN '***' ELSE value END` 洗三列（敏感行统一置 `***`，非敏感行 `declared_value=value`、`effective_value=value`），同时 `pending_restart=false`、`source_path=env_key`、`sync_status='synced'`、`write_source='manual_file'`；`write_source='manual_file'` 即 `WriteSource.ManualFileEdit.toDbValue()`（N3），与枚举映射对齐、不新增 `Legacy`；`declared_hash` 留空由首次 `detectChanges()` 补齐（不在 SQL 伪造）；4）**执行后核查 SQL**（N4）：按 12 关键词检索 `env_key` 且 `is_sensitive IS NOT TRUE` 的行，输出清单供【人工】确认，确认后补标敏感并按步骤②补洗值（预期结果为空）；5）确认既有唯一索引 `idx_config_env_key` 存在（证据见 T-001），**不新建、不重建任何唯一索引**（不写 `idx_config_env_key_active`）；6）`COMMIT`；7）绝不写 `DROP`/`CREATE TABLE`；8）软删键复活路径（`Gateway.set()` 约定，在 T-007/T-022 落地）：遇 `env_key` 已存在（含 `deleted_at` 非空）⇒ 查询含软删行 → 清 `deleted_at` → 更新值；`findConfigByEnvKey` 须提供"含软删"查询变体。
- **产出物**：`sql/incremental/20261130_config_sync_metadata.sql`。
- **验收**：脚本含 `IF NOT EXISTS`、`DROP`/`CREATE TABLE` 出现次数为 0；8 列与 design §4.2 逐列一致（**无 `operator_id`、无审计表 DDL**）；`last_synced_at` 不被删除或改写；回填两步顺序为①标敏感②洗值（步骤①在步骤②之前，顺序颠倒即判不通过）；敏感行三列均为 `***`、非敏感行 `declared_value=effective_value=value` 且 `pending_restart=false`、`write_source='manual_file'`（与 `ManualFileEdit.toDbValue()` 一致）；执行后核查 SQL 已写入脚本，12 关键词命中但 `is_sensitive IS NOT TRUE` 的行清单已输出并经人工确认补标补洗（预期空集）；`idx_config_env_key_active` 等新建唯一索引语句出现次数为 0；`declared_hash` 无 SQL 伪造。
- **风险**：K7（软删键复活路径与既有唯一索引谓词的兼容风险）——既有索引 `WHERE env_key IS NOT NULL` 含软删行，`Gateway.set()` 复活软删键须按步骤 7 执行；`declared_hash` 纯 SQL 回填会导致敏感键变更检测失真。

#### T-003 【人工】执行 DDL + 重跑脚手架 + 权限登记
- **目标**：按铁律 14 完成 DB 变更与五层结构生成，使新列可被 ORM 读写。关联 CMP-4，design §4.6；本期 DDL 维持 8 列，不新增表/列（N2 撤回 `operator_id` 扩表），审计复用既有 `sync_log`，权限无需新增。
- **输入**：T-002 脚本；T-001 一次性确认查询留档结果。
- **步骤**：1）【人工】在目标库执行增量脚本；2）【人工】依次 `loaddbinfo` → `crudgen`/`plugingen` → `crudweb` 重生成 Models/DAO/Route/Controller（命令统一 `cjpm run --skip-build --name <包名> --run-args "<参数>"`）；3）新列读写代码写在 `//#endregion AutoCreateCode` 之后自定义区；4）权限无需新增：本次不新增路由，`/api/v1/uctoo/config/*` 权限已由 `sql/incremental/config_permissions.sql` 登记，执行后核对既有记录未被破坏即可（若 crudgen 重生成 `database.uctoo.config` 节点须核对既有权限记录）；5）核对升级前后行数与内容一致（CMP-1）、`last_synced_at` 语义不变（CMP-2）、敏感行（含新列）无明文（REL-1）。
- **产出物**：已执行的 DB 变更；重生成的五层代码；权限核对记录。
- **验收**：CMP-4（脚本无重建表）；CMP-1 存量行零丢失；CMP-2 既有时间戳语义不变；REL-1 敏感行无明文（含新列）；**无新增表/列、`operator_id` 出现次数=0、未新建审计表**（N2）；无新增路由、权限核对完成且无 403（权限无需新增，仅核对 `config_permissions.sql` 既有记录）。
- **风险**：crudgen 生成后编译报 `@DAO` 一堆错（见 `docs/uctoo-v4/crud-generator-v2.md`）；`loaddbinfo` 命令行模式有未修复的已知问题（见工具文档顶部说明），必要时退到 Web 端「数据库管理 → 加载数据库信息」。

#### T-004 `EnvFileService` 扩展：唯一 tmp + 写互斥 + `removeEnvKeys`
- **语言**：`cangjie`
- **目标**：为 Gateway 声明层提交提供并发安全的底层设施。虽归属 REQ-SCFG-005 的并发安全范畴，但作为 Gateway 单键写（T-007）依赖的基础设施前置完成。关联 REQ-SCFG-005，design §3.5、K2、REL-4。
- **输入**：`EnvFileService.cj:142-208,210-234,247-262`；design §3.5、`SyncManager.cj:4` 的 `Mutex` import 先例。
- **步骤**：1）新增 `private static let envWriteMutex = Mutex()`，包住 `writeEnvKeyValue`/`writeEnvKeyValues`/`removeEnvKeys`/`atomicWriteFile` 整段；2）`atomicWriteFile()` 的 tmp 由固定 `"${path}.tmp"` 改为 `"${path}.tmp-${毫秒时间戳}-${进程内单调计数器}"`（计数器由 mutex 保护），保留 `rename(..., overwrite: true)`；3）新增 `removeEnvKeys(path, keys)`：读全文 → 解析 → 删匹配行 → 序列化 → `atomicWriteFile`，供 `Gateway.unset()` 真删键行；4）保留 `backupEnvFile`/`restoreBackup`；5）不碰 `readAllEnvValues`/`parseEnvFile`/`serializeEnvFile` 既有语义（CMP-2/5）。
- **产出物**：改造后的 `EnvFileService.cj`（新增 `removeEnvKeys`、唯一 tmp、写互斥）。
- **验收**：K2（并发无 tmp 冲突）；REL-4（并发零丢更新）；`removeEnvKeys` 真删键行而非写空字符串；既有读写语义不变。
- **风险**：`std.sync.Mutex` 可用性须先 grep 核实（design §3.5 给出 `SyncManager.cj:4` 先例）；mutex 临界区只含 `.env` I/O，避免拖累 PERF-1（≤200ms）。

### P0

#### T-005 `ConfigWriteSource.cj` 值对象（枚举 + Item + Result）
- **语言**：`cangjie`
- **目标**：建立写入来源标识与写结果契约，供 Gateway 与各入口统一引用。关联 REQ-SCFG-001，design §3.1.1、§5.1、SEC-5/MNT-5。
- **输入**：T-003 生成物；design §3.1.1 类设计。
- **步骤**：1）新增 `src/app/services/uctoo/ConfigWriteSource.cj`；2）`WriteSource` 枚举 9 值（`ManualFileEdit`/`PcEnvGenerator`/`AdminCrud`/`Api`/`Cli`/`Import`/`Batch`/`Startup`/`SyncJob`）；3）**定义 `toDbValue(): String`（N3）**：DB 字符串统一小写、共 9 值（补齐 DB 列注释原先缺失的 `sync_job`）——`api`/`cli`/`admin_crud`/`pc_env_generator`/`import`/`batch`/`manual_file`/`startup`/`sync_job`；所有写库点只取 `toDbValue()` 结果，**禁止直接存枚举名**（消除 T-007 旧口径）；4）与 `sync_log.sync_source`（`business`/`sync_system`/`manual`/`startup`）建立对照映射（取值域不同但同源可追溯）：`business` ← `Api`/`Cli`/`Import`/`Batch`/`AdminCrud`/`PcEnvGenerator`（用户入口 `creator`=UUID、PC 入口 `creator`=NULL）；`sync_system` ← `SyncJob`/config handler 投影写/`SyncInterceptor` 触发的投影校准（`creator`=NULL）；`manual` ← `ManualFileEdit`（人工改 `.env` 经指纹检测发现，`creator`=NULL）；`startup` ← `Startup`（启动投影与 `reconcileStartup()`，`creator`=NULL）；5）逐一标注每个枚举值的实际产生入口：`Api`←`POST /config/key/:key`（T-015）、`Cli`←CLI `config set/unset`（T-016）、`Import`←`/config/import`（T-015）、`Batch`←`/config/batch`（T-015/T-020）、`Startup`←`syncAll(Startup)` 与 `reconcileStartup()`（T-018/T-023）、`SyncJob`←`SyncScanJob` 定时投影（T-027）；无新产生入口的 `PcEnvGenerator`/`ManualFileEdit`/`AdminCrud` **保留为历史/兼容值**（分别对应 PC 旧写入记录、存量回填 `manual_file` 与人工改 `.env` 历史记录、`env_key IS NULL` 的 UI 表内 CRUD 历史值），不得悬空删除，也不得写成"枚举有值但永不产生"；6）`ConfigWriteItem`（`envKey`/`value`）；7）`ConfigWriteResult`（`envKey`/`declaredValue`/`effectiveValue`/`pendingRestart`/`sensitive`/`syncStatus`/`message`），展示形态字段对敏感项为 `***`；8）命名遵循 PascalCase/camelCase。
- **产出物**：`ConfigWriteSource.cj`（枚举 + `toDbValue()` 映射 + `sync_source` 对照 + 入口标注 + Item/Result）。
- **验收**：枚举值与 design §3.1.1 一致（9 值）；`toDbValue()` 输出 9 个小写 DB 字符串逐项可核（含 `sync_job`），无直接存枚举名；4 类 `sync_source` 对照映射齐备；9 个枚举值逐一有产生入口或历史/兼容保留说明；`write_source='manual_file'` 回填值经 `toDbValue()` 与 `ManualFileEdit` 对齐；`ConfigWriteResult` 可表达"已生效/需重启生效"；无敏感真值字段泄漏风险。
- **风险**：`WriteSource` 若遗漏入口将导致 SEC-5/MNT-5 覆盖不全（须与 T-014~T-018 对齐）。

#### T-006 `ConfigWriteGateway` 骨架 + `write()` 四环节强制顺序 + 错误码
- **语言**：`cangjie`
- **目标**：建立唯一受理点的骨架与强制处理环节，落实"前序失败即中止"。关联 REQ-SCFG-001，design §3.1.1/§3.1.2/§3.1.4、EARS-001-01~05。
- **输入**：T-005 值对象；T-004 `EnvFileService`；design §3.1.2 四环节、§3.1.4 错误码。
- **步骤**：1）新增 `src/app/services/uctoo/ConfigWriteGateway.cj`；2）声明依赖注入构造（`envFileService`/复用 `ConfigValidator`/`executorProvider: () -> ConfigDAO`）；3）实现 `write(envKey, value, source, operatorId)` 的四环节顺序：①校验（复用 `ConfigValidator` + `envKey` 非空/无换行/无 `=` 防注入）→②敏感判定（调 `SensitiveKeyRule.isSensitive`，T-008 提供）→③声明层提交（T-007）→④投影刷新（T-007）；4）**`operatorId` 审计落点（N2 撤回扩表）**：不新增 `operator_id` 列，操作人写既有 `sync_log.creator`——用户入口（API/CLI/管理页）传用户 UUID，PC/启动/定时入口传 `NULL`（`None`），`creator` 是 `uuid` 列（`uctooDB.sql:7366`），**不可写 `"sync_system"` 等非 UUID 字符串**；5）错误码 `40001/40301/40901/50001/50002` 按 design §3.1.4 落点；6）**复用 `sync_log` 前先修三处既有缺陷**（design §7.4.3，纳入本任务）：① `SyncLogService.cj:36` 把 `creator` 写死为 `"sync_system"`（uuid 列写非 UUID 会触发 SQL 异常并被 catch 吞掉、日志静默丢失）→ 给 `createLog` 增 `creator: Option<String>` 参数，用户入口传 UUID、非用户入口传 `None`；② `createLog` 当前无调用点（仅 `SyncRoute` 构造 service）→ 在 Gateway 环节④与 config handler 投影成功/失败处显式接入（T-007/T-023 承接具体接入点），审计写失败 try/catch 不影响主流程；③ `SyncLogService.cj:118` 按 `status='error'` 查失败，与 DDL 注释 `success/failed` 冲突 → 统一为 `failed` 并同步改查询，历史 `status='error'` 数据以兼容查询口径一并覆盖（`status IN ('failed','error')` 过渡查询）；7）骨架阶段允许 ②③ 先以桩调用，T-007/T-008 完成后接通。
- **产出物**：`ConfigWriteGateway.cj` 骨架（含 `write` 主流程）+ 修复后的 `SyncLogService.cj`（`createLog` 增 `creator` 参数、`status` 口径统一 `failed`）。
- **验收**：EARS-001-01/02（唯一受理点，静态核查旁路数=0）；EARS-001-03（前序失败即中止用例）；错误码齐全；调用 `ConfigValidator` 而非自研校验；EARS-001-04/SEC-5（操作人可追溯）：按 `source_path=env_key` 可在 `sync_log` 检索到本次写入的操作人与结果，`creator` 用户入口为 UUID、PC/启动/定时为 NULL；三处缺陷已修（`createLog` 含 `creator: Option<String>`，非用户入口不写 `"sync_system"`，`status` 统一 `failed` 且历史 `'error'` 兼容可查，`createLog` 有显式调用点）。
- **风险**：环节顺序若被打乱将违反 EARS-001-03；校验逻辑若重造将违反复用优先（须复用 `ConfigValidator`）。

#### T-007 Gateway 声明层提交 + 投影刷新 + 审计（真值/掩码写值规则）
- **语言**：`cangjie`
- **目标**：接通 Gateway 环节③④，使写入真正落到 `.env` 与 `config` 投影并记录审计。关联 REQ-SCFG-001/003，design §3.1.2/§3.1.3/§7.4、S9。
- **输入**：T-004（唯一 tmp/互斥/`removeEnvKeys`）、T-006（骨架）、T-008（敏感判定）、T-012（三态列）。
- **步骤**：1）环节③：单键走 `EnvFileService.writeEnvKeyValue`，`unset` 走 `removeEnvKeys`，写前 `backupEnvFile`、失败 `restoreBackup` 回退；2）环节④：`SyncContext.enter(...)` → 按 `env_key` upsert `config` 行 → `SyncContext.exit()`；3）按 design §3.1.3 写值规则：非敏感键 `.env`/`value`/`declared_value` 写真值、`effective_value` 旧值或真值、`pending_restart` 依热刷新结果；敏感键 `.env` 写真值，`value`/`declared_value`/`effective_value` 全写 `***`、`is_sensitive=true`、`config_type='password'`、`declared_hash=SHA256(真值)`；4）写 `write_source=source.toDbValue()`（**禁止直接存枚举名**，9 值小写映射见 T-005；回填 `manual_file` 与枚举 `ManualFileEdit.toDbValue()` 对齐）、`sync_status`、`last_sync_at`/`last_synced_at=now`；操作人**不写 config 表新列**，改为写 `sync_log.creator`（用户入口传用户 UUID；PC/启动/定时传 `NULL`，不可写 `"sync_system"` 等非 UUID 字符串）；5）环节④显式接入 `sync_log` 审计（成功/失败各一条，`entity_type=config`、`source_path=env_key`、`operation=create/update/delete`、`direction=fs_to_db`、`status=success/failed`、`sync_source` 对齐 `business/sync_system/manual/startup`、`message`/`error_detail` **禁拼真值**），审计写失败 try/catch 不影响主流程；此处承接 T-006 已修的三处既有缺陷：① `createLog` 已带 `creator: Option<String>`，用户入口传 UUID、PC/启动/定时传 `None`（不写 `"sync_system"` 等非 UUID 字符串），② `createLog` 由本环节④与 config handler 投影成功/失败处（T-023）显式调用、不再无调用点，③ `status` 统一 `success/failed`、历史 `status='error'` 数据以兼容查询口径覆盖；6）**失败消息脱敏子项**：`ConfigValidator.cj:62/74/85/104/144/148` 共 6 处失败消息拼接 `${value}`（review 第九节仅列 3 处，实际 6 处），写入 `sync_log.error_detail` 或返回调用方前**必须脱敏**——对敏感键只记错误码 + 规则名、禁止携带真值；7）返回 `ConfigWriteResult` 含生效状态。
- **产出物**：Gateway 单键写通链路（`.env` + `config` 投影 + `sync_log` 审计 + 失败消息脱敏）。
- **验收**：EARS-001-04/05（审计与生效状态返回）：按 `source_path=env_key` 可在 `sync_log` 检索到本次写入的操作人与结果（`creator` 用户入口为 UUID、PC/启动/定时为 NULL）；SEC-5（`write_source` 经 `toDbValue()` + `sync_log` 审计覆盖 100%，无枚举名直存）；EARS-002-01（敏感真值只在声明层）；`sync_log.message`/`error_detail` 真值出现次数=0（6 处 `${value}` 已脱敏）；审计写失败不影响主流程；投影写在 `SyncContext` 内（REL-6 基础）。
- **风险**：敏感键若误写真值到 config 将直接违反用户硬约束（REL-1/SEC-1）；投影刷新失败时须保留 `.env` 新值并置 `sync_status='pending'`（design §2.4 D 路径）。

#### T-008 `SensitiveKeyRule.cj` 单点规则（12 关键词 + 掩码 + 掩码识别）
- **语言**：`cangjie`
- **目标**：建立敏感判定唯一定义点，堵住判定散落与掩码回写。关联 REQ-SCFG-002/010，design D3、§7.1 S1·S6、§7.3、G10、K8。
- **输入**：`ConfigSyncHandler.cj:267-273` 源码（12 关键词权威依据）；design D3。
- **步骤**：1）新增 `src/app/services/uctoo/SensitiveKeyRule.cj`；2）写死 12 关键词（按源码顺序：`API_KEY`/`SECRET`/`PASSWORD`/`PASSWD`/`TOKEN`/`PRIVATE_KEY`/`ACCESS_KEY`/`AUTH_CORE`/`ENCRYPTION_KEY`/`ENC_KEY`/`DATABASE_URL`/`CONNECTION_URL`）；3）`isSensitive(key)`：先 `toAsciiUpper()` 再逐项 `contains`（大小写/位置不敏感，命中前后缀）；4）定义 `SENSITIVE_MASK = "***"`（与既有值一致）；5）掩码识别：`value == SENSITIVE_MASK` 且命中敏感 → Gateway 环节②直接拒绝（S6/SEC-2）；6）`CHANNEL_PROBE_*` 探活参数不属密钥、不纳入禁用（D1 白名单边界）。
- **产出物**：`SensitiveKeyRule.cj`。
- **验收**：EARS-002-04/05（判定单点，位置数=1）；K8（12 项一项不删，brief/research 的"11"为笔误）；12 关键词 × {全大写/全小写/混合/带前后缀} 四组用例覆盖；掩码回写被拒。
- **风险**：按 11 项实现将漏判（K8）；`toAsciiUpper()` 与 `contains` API 可用性须先 grep 核实（cangjie-coder 规范）。

#### T-009 堵明文缺口：`ConfigService.updateConfigByKey` 转纯转发
- **语言**：`cangjie`
- **目标**：关闭 research 新发现一的核心缺口（`ConfigService.cj:1037` 明文写库）。关联 REQ-SCFG-002，design §7.1 S2、K4、E4。
- **输入**：T-008（`SensitiveKeyRule`）、T-006/T-007（Gateway）；`ConfigService.cj:1011-1048`。
- **步骤**：1）删去 `entity.value = Some(value)` 明文赋值（`:1037`）；2）`updateConfigByKey()` 改为纯转发 `Gateway.write(envKey, value, source=Api或Cli, operatorId)`；3）API（`ConfigController.cj:864`）、CLI（`config_cli.cj:118/133`）经该路径的写入自动改为"声明层真值 + 投影掩码"；4）敏感项投影一律 `***`（复用 T-007 写值规则），不再落明文；5）删除或委托 `ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`，第二套明文同步、无调用点）：优先删除；若保留则改为委托 `ConfigSyncHandler`/Gateway，不得再出现 `entity.value = Some(value)` 直接落库。
- **产出物**：改造后的 `ConfigService.cj`（含第二套同步实现清理）。
- **验收**：EARS-002-01/03（明文落库尝试被拦截，展示侧仅见掩码）；EARS-002-04（统一判定）；G2（全表扫描 `is_sensitive=true` 行明文出现次数=0）；API/CLI 写入敏感键后 config 表无明文；`syncFromEnvFile()` 第二套明文同步已删除或委托、明文落库路径数=0。
- **风险**：遗漏 `:1037` 任一调用路径将留缺口；`source` 标识须准确传入，否则 SEC-5 覆盖不全。

#### T-010 删除散落敏感判定副本，判定统一到单点
- **语言**：`cangjie`
- **目标**：落实 MNT-2"敏感判定单点"，消除各入口私有副本。关联 REQ-SCFG-002，design D3、§7.1 S4、G10。
- **输入**：T-008；`ConfigSyncHandler.cj:267-273`（私有 `isSensitiveKey`）；`ConfigService.cj:1124-1129`（第二套掩码）、`:942-985`（调用点）。
- **步骤**：1）删除 `ConfigSyncHandler.cj:267-273` 私有 `isSensitiveKey` 实现；2）`resolveConflict()` 保留但改为调用 `SensitiveKeyRule.isSensitive`；3）静态检索全仓 `contains("API_KEY")`-类实现，确认除 `SensitiveKeyRule` 外位置数=0；4）删除任何入口自行实现的副本；5）统一第二套掩码：删除或委托 `ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`，"前 4 + `****` + 后 4"）到 `SensitiveKeyRule.mask()`，全仓掩码统一为 `***`，消除 `******`/`abcd****wxyz`；其调用点 `getConfigByKey`/`getConfigsByGroup`/`getAllConfigs`（`:942-985`）同步改为单点掩码。
- **产出物**：去重后的 `ConfigSyncHandler.cj` / `ConfigService.cj` + 静态检索证据。
- **验收**：EARS-002-05（判定实现位置数=1）；G10（散落副本数=0）；`resolveConflict()` 行为不变（仍返回掩码）；MNT-2（敏感判定实现位置数=1、掩码实现位置数=1，响应无 `******`/`abcd****wxyz`）。
- **风险**：`ConfigSyncHandler` 将在 P1（T-022）被大改，本任务只做"判定去私有化"，避免与 P1 改造冲突（改造时继续引用单点规则）。

#### T-011 `llm_channel` 边界门（A 块）+ N8 审计中间件脱敏与历史排查（B 块）：`LLM_CHANNEL_*` 拒绝 + 全链路零引用
- **语言**：`cangjie`
- **目标**：与 REQ-002 同期上线敏感边界，杜绝"闸门已开但还漏明文/越界"窗口。关联 REQ-SCFG-010，design §7.1 S10、§7.2、G8、D1 边界类。
- **输入**：T-006/T-008（Gateway 环节②）；design §7.2。
- **步骤**：
  - **A 块（`llm_channel` 边界门 / REQ-010，原步骤 1~6）**：1）Gateway 环节②对 `LLM_CHANNEL_*` 前缀直接拒绝，返回错误码 `40301`（越界，须走通道专用路径）；2）配置治理全链路（Gateway / config handler / Interceptor / Controller / CLI / PC merge）不 import、不引用 `LlmChannelDAO`/`LlmChannelService`/`secret_crypto` 中任何密钥读写 API；3）静态检索上述引用数须为 0；4）`*_API_KEY` 类配置键只按 D3 敏感规则处理，不作为通道密钥真相源；5）通道密钥解析继续走既有专用路径（`secret_crypto.cj:29`、`model_manager.cj:134-137`、`cordis_host_services.cj:173`），本工程不改；6）P0 顺带修（与 T-018 对齐）：`src/config/config.cj:54` 的 `Config.env.load()` 返回串只记 key/计数、不拼 `key=value` 明文，`src/cli/skill_cli.cj:32` 不打印该明细；K11 表述修正为"实际泄漏点是 skill CLI，Web 启动路径 `main.cj:1138` 丢弃返回值未打印"。
  - **B 块（N8 审计中间件脱敏 + 历史排查，原步骤 7~8）**：7）**审计中间件请求体脱敏（N8/P0，与 T-038 承接）**：证据链 `OperateLogMiddleware.cj:26` 无条件取全量 query+body、`:93-95` 把 `req.body` 原文以 `_body` 写入参数串，`OperateLogService.cj:982` 原样落库，`operate_log.params text NOT NULL`（`uctooDB.sql:6174`）无长度限制无脱敏，中间件全局挂载（`main.cj:538-541`）覆盖全部 `/config/*` 写接口；取 A+B 组合修复——① 对配置写入路由（`/uctoo/config/` 下 `add|edit|del|key|batch|import`）**不再记录 `_body` 原文**，改记字段名+掩码或 `{}`（路由级记录），② 中间件内按 `SensitiveKeyRule` 对 JSON/表单字段脱敏（敏感键置 `***`），**复用单点规则、不新增第二判定点**（MNT-2）；权威审计为 Gateway 写的 `sync_log`（T-007），`operate_log` 对配置路由降级为无 body 路由级记录；8）**历史数据清理 = 待人工决策项（不写成已定方案）**：上线前排查 `operate_log` 中 `route LIKE '%/uctoo/config/%'` 且 `params` 可能含真值的行，能识别的按敏感键掩码，无法识别的删除/归档涉及**审计完整性 vs 密钥泄漏权衡**，标注为【人工】待拍板，本任务只输出排查清单与决策选项，不替用户决定。
  - **两块独立性**：A 块与 B 块可独立勾选、独立声明完成度；**改中间件是否重跑通道边界用例：否；反之亦然**（改通道边界是否重跑中间件脱敏用例：否）；互不强制重跑对方用例。
- **产出物**：
  - **A 块**：边界校验实现 + 零引用静态核查证据 + 日志明文修复（K11）。
  - **B 块**：审计中间件脱敏改造（A+B 组合）+ 历史数据排查清单与待人工决策标注。
- **验收**：
  - **A 块**：EARS-010-01~05（边界不动、零触碰、配置键非密钥来源、专用路径、两类边界区分）；SEC-3（触碰次数=0）；G8（无相关 import）；K11 校准：`config.cj:54` 只记 key/计数、`skill_cli.cj:32` 不打印明细，日志明文次数=0。
  - **B 块**：N8：通过 `/config/key/:key` 写入敏感键后 `operate_log.params` 真值出现次数=0（含 `/config/batch`、`/config/import` 批量写入），`sync_log` 可按 `source_path=env_key` 检索到本次写入与操作人，SEC-1/REL-1 范围明确包含审计表（`operate_log`/`sync_log`）；脱敏复用 `SensitiveKeyRule` 单点（判定实现位置数仍为 1）；历史 `operate_log` 数据处置已拍板选 **A（零删改，2026-12-02）**，见 `operate-log-history-cleanup.md` §3.2，无擅自删除/归档方案。
  - **独立性**：A/B 两块分别勾选、独立声明完成度；改中间件不重跑通道边界用例，反之亦然。
- **风险**：**A 块**：误把 `CHANNEL_PROBE_*` 当密钥禁用将破坏 D1 白名单；K11 若仅在 Web 侧核查将漏掉 skill CLI 的真实泄漏点，须按 A 块步骤 6 两端一并修。**B 块**：中间件脱敏若新增第二判定点将违反 MNT-2；历史 `operate_log` 清理涉及审计完整性 vs 密钥泄漏权衡，保持"待人工决策"、不得擅自删除/归档。两块风险相互独立，一块受阻不影响另一块声明完成度。

#### T-012 三态列接入投影 + 状态机单向流转 + `reconcileStartup()` 实现
- **语言**：`cangjie`
- **目标**：让"改了到底生没生效"可判定，禁止仅凭时间戳推断。关联 REQ-SCFG-003，design §3.6、§4.2、EARS-003-01~06。
- **输入**：T-003（三态列就绪）、T-007（投影写）；design §3.6 状态机。
- **步骤**：1）投影 upsert 写入 `declared_value`/`effective_value`/`pending_restart`，三者独立可查询；2）状态只在 `declared → effective` 或 `declared → pending_restart` 间单向流转（禁止从 `effective` 无依据回退）；3）声明值更新但生效值未同步时置 `pending_restart=true`；4）生效值仅在投影刷新成功后更新为声明值（EARS-003-03）；5）`pending_restart` 与 `sync_status` 保持正交（前者表生效投影，后者表展示投影同步）；6）三态判定绝不读取 `last_sync_at`/`last_synced_at`（EARS-003-06/G5）；7）启动对账（**进入 handler 的键，即有变更键**）：`TriggerSource.Startup` 同步时**进入 handler 的键（即有变更键）** 一律 `effective_value = declared_value`、`pending_restart = false`（`main()` 启动早期已 `Config.env.load()`，声明值即生效值），删除"敏感键首批恒 `true`"的期望，正交关系不变（EARS-003-05/S7），落点在 `syncFromFileSystem` 的 Startup 分支（T-023）；8）**启动全量对账（N1，无变更存量键）**：因 `SyncManager.cj:113-116` 只对 `detectChanges()` 产出的 changes 调 handler，指纹未变的存量键不进 handler、`pending_restart` 会残留上一运行期的 `true`，故增加 `ConfigSyncHandler.reconcileStartup()`，**实现并入本任务 T-012（P0）**：**在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`**——该类现网已存在（`ConfigSyncHandler.cj:33`，含 `startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()`/`resolveConflict()`/`isSensitiveKey()` 等既有成员），**本任务不得替换、重建或裁剪该类既有成员**（T-010 要删私有 `isSensitiveKey`、T-018 要清理该类 6 处 `[STARTUP-DIAG]` 并移除 `startupSync()` 调用链，均在该既有类上操作）；执行 `UPDATE config SET effective_value=declared_value, pending_restart=false WHERE env_key IS NOT NULL`（敏感键两列均为 `***`，语句不引入真值），调用点在启动编排完成后的 `main.cj`（T-018 步骤 6，P0）；**不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**，与步骤 7 的 Startup 分支**互补**（分支覆盖有变更键、`reconcileStartup()` 覆盖指纹未变存量键）；保持 `SyncManager` **零改动**、CMP-3 零回归（不取改 `SyncManager` 全量投影、不取 `detectChanges()` 强制全量 Modified）；9）**关键竞态约束（步骤与验收均须满足）**：`syncAll(Startup)` 是异步 spawn（`main.cj:303-315`），`reconcileStartup()` 必须**在所有启动投影完成后执行或与之串行化**（等待启动 `syncAll` 完成再调用，或纳入同一串行编排），否则后续逐键投影会把 `pending_restart` 重新置 `true`、N1 修了也白修。
- **产出物**：三态读写与状态机实现（含启动对账规则、全量对账调用约定与竞态串行口径），含 `reconcileStartup()` 方法（在既有 `ConfigSyncHandler` 类中新增的静态方法，既有成员保持不变）。
- **验收**：EARS-003-01~04/06（三态独立、分歧标记、刷新后更新、待重启文案、禁时间戳推断）；三列可独立查询；K1/G5（`DateTime.now()` 参与状态判定次数=0）；启动对账：`TriggerSource.Startup` 后**进入 handler 的有变更键** `effective_value=declared_value`、`pending_restart=false`，"敏感键首批恒 true"期望已删除；指纹未变存量键由 `reconcileStartup()` 覆盖；**N1**：`reconcileStartup()` 实现在本任务 T-012（P0）、由 `main.cj` 在启动编排完成后调用，`WHERE env_key IS NOT NULL` 覆盖指纹未变存量键（含敏感键），`SyncManager` 零改动、CMP-3 零回归；**竞态验收**：`reconcileStartup()` 与异步 `syncAll(Startup)` 串行化（或在其全部投影完成后执行），重启后 `env_key IS NOT NULL` 行中 `pending_restart=true` 的存量键数=0，且**连续两次重启后仍为 0**，无"全量对账后再被逐键投影置回 true"的时序用例失败。
- **风险**：把时间戳当状态源将重演 `ChangeDetector.cj:46` 缺陷（K1）；`pending_restart` 与 `sync_status` 混用会破坏正交语义；竞态：全量对账若早于异步 `syncAll` 的逐键投影完成，会被随后投影重新置 `true`（必须串行化）。

#### T-013 `declared_hash`（SHA-256 真值）+ 敏感键变更检测
- **语言**：`cangjie`
- **目标**：在不落明文前提下支持敏感键变更检测与热刷新判定。关联 REQ-SCFG-003/002，design §3.1.3、§3.2.3、§4.2。
- **输入**：T-012（三态列）、T-008（敏感判定）；design §3.2.3。
- **步骤**：1）Gateway 写入时计算 `declared_hash = SHA256(真值)`（敏感键用真值算、config 表只存指纹）；2）投影写库时填入 `declared_hash`；3）`detectChanges()` 比对 `declared_hash` 与 `.env` 真值指纹（P1 T-023 接入），不使用 `DateTime.now()` 参与变更判定；4）存量行指纹由首次扫描补齐（design §4.4 提示不在 SQL 伪造）。
- **产出物**：指纹计算与比对逻辑。
- **验收**：EARS-003-06（禁时间戳推断）；敏感键 `declared_hash` 存在且 config 表无明文；首次扫描补齐存量指纹且不新增重复行（REL-5）。
- **风险**：SHA-256 API 可用性须 grep 核实；指纹若用掩码计算将导致敏感键变更检测永久失真。

#### T-014 管理页 CRUD 入口收敛（add/edit/del → Gateway）
- **语言**：`cangjie`
- **目标**：收敛管理页写入入口，禁止Controller 直接写库。关联 REQ-SCFG-004，design §3.8 #3、§5.4。
- **输入**：T-007（Gateway 单键写）、T-009（明文缺口已堵）；`ConfigRoute.cj:27-29`、`ConfigController.cj:73`。
- **步骤**：1）`/config/add`、`/config/edit`、`/config/del` 三个入口按 `env_key` 分支：`env_key` 为 NULL 的存量 UI 配置项（如 seed `upload`/`wechat`，`sql/public202609152318.sql:17374-17375`）**保留表内 CRUD**（原样走 ORM），`env_key` 非空才走 `Gateway.write/unset(source=AdminCrud)`；2）保持两类路径原响应结构（CMP-5/6）；3）走 Gateway 的分支 `write_source` 记为 `admin_crud`；4）静态核查非空 `env_key` 路径不再直接 `ORM.executor().updateConfig/insertConfig` 写值（NULL 分支除外）。
- **产出物**：改造后的 `ConfigController.cj`。
- **验收**：EARS-004-01/02/06（入口转发、覆盖、跨入口一致）；G1（非空 `env_key` 旁路数=0）；原响应结构不变；分支正确：`env_key` 为 NULL 的存量 UI 配置项保留表内 CRUD、非空才走 Gateway。
- **风险**：响应结构若变动将破坏管理页兼容（CMP-5/6）；`del` 须走 `unset`（真删键行 + 软删标记）。

#### T-015 API/批量/导入入口收敛（key/:key、batch、import → Gateway）
- **语言**：`cangjie`
- **目标**：收敛接口侧写入入口，消除明文与伪批量。关联 REQ-SCFG-004，design §3.8 #4·#5、§5.4、S2/S3。
- **输入**：T-014（Controller 收敛范式）、T-019（writeBatch）、`ConfigController.cj:830-864,880-941,1015`。
- **步骤**：1）`POST /config/key/:key` 转 `Gateway.write(source=Api)`（不再直调 `ConfigService.updateConfigByKey` 写库）；2）`/config/batch`、`/config/import` 转 `Gateway.writeBatch()`（一次原子提交）；3）保持原响应结构（CMP-5）；4）`write_source` 分别记 `api`/`batch`/`import`。
- **产出物**：改造后的 Controller/Route。
- **验收**：EARS-004-01/02/06；EARS-005-01/02（批量提交次数=1）；G1（旁路=0）；API 写敏感键后 config 表无明文。
- **风险**：批量入口若仍走逐条写将放大并发丢更新（K5）；须与 T-020 同步核对。

#### T-016 CLI 入口收敛（set/unset/sync from-env）
- **语言**：`cangjie`
- **目标**：收敛命令行写入口并保持老命令兼容。关联 REQ-SCFG-004，design §3.8 #6·#7、§5.6、CMP-5。
- **输入**：T-004（`removeEnvKeys`）、T-007/T-019（Gateway）、`config_cli.cj:111-140,201-220`。
- **步骤**：1）`config set` 转 `Gateway.write(source=Cli)`；2）`config unset` 转 `Gateway.unset`，改为真删 `.env` 键行（现状写空字符串 `config_cli.cj:133`）；3）`config sync from-env` 内部改为经 `SyncManager.syncFromFileSystem("config", ...)` / `syncAll` 触发，保留命令名与输出文案（`:207-215`）；其返回值来源改为同步框架 `magic.app.services.sync.model.SyncResult` / 重命名后的 `ConfigSyncReport`（T-022），不再依赖旧 `manualSyncFromEnv()` 的同名 `SyncResult`，`config_cli.cj:209-215` 按新类型字段读取输出；4）未知方向仍返回原提示（`:216-218`），静默行为变更数=0；5）可选新增 `to-fs`/`all` 方向。
- **产出物**：改造后的 `config_cli.cj`。
- **验收**：EARS-004-01/02；CMP-5（老命令输出不变）；G1（旁路=0）；`unset` 后 `.env` 键行真移除；R3：`config sync from-env` 返回来源为框架 `SyncResult` / `ConfigSyncReport`，输出文案不变。
- **风险**：老命令文案若改动将破坏 CMP-5；`sync from-env` 单键同步须显式传 env_key（K9）。

#### T-017 PC `env-generator` 增量 merge（D2）+ 3 处落盘点
- **语言**：`web`
- **目标**：关闭 PC 客户端全量重写 `.env` 这一隐藏多主来源，禁止抹掉模板未声明键。关联 REQ-SCFG-004，design D2、§3.7、K6、G4、E8。
- **输入**：D2 合并规则；`env-generator.ts:185-213,216-234,236-297`；design §3.7。
- **步骤**：1）新增 TS `merge helper`：`parseTemplateKeys()` 提取模板声明键（`lines.push("KEY=VALUE")` 左侧 + `runtime/.env.example`，整行注释不参与）；2）`mergeIncremental(基线, 模板)` 按决策表口径：基线读取（保留行序/注释/未声明键）→ **只补缺失键、空值可由模板补，已有非空值一律不覆盖** → 一次提交；不引入敏感判定、不引入跨语言敏感清单；3）PC 侧只做本地增量 merge 并落盘（不跨进程调用 Cangjie），投影由 runtime 启动时 `syncAll(Startup)` + `.env` 指纹检测补齐（PC 先写 `.env` 再拉起 runtime，时序成立）；web-admin 目标用同一 merge helper 保留未声明键；4）三处 `fs.writeFileSync` 全量覆盖（`:245`/`:259`/`:294`）全部替换；5）**不新增 HTTP 端点**、不做跨语言敏感清单，敏感判定唯一源永久留在 Cangjie `SensitiveKeyRule`；6）幂等：重复执行 merge 差集=0。
- **产出物**：merge helper + 3 处落盘改造后的 `env-generator.ts`（无新增后端端点）。
- **验收**：EARS-004-03/04（未声明键丢失数=0、`writeFileSync` 全量写=0）；G4（merge 前后未声明键差集=0）；已有非空值不被覆盖、缺失键/空值由模板补；EARS-004-06（跨入口一致）；新增 HTTP 端点数=0、跨语言敏感清单数=0；投影由 runtime `syncAll(Startup)` + `.env` 指纹检测补齐。
- **风险**：K6（全量重写抹键）；已移除 TS 敏感清单，无跨语言漂移风险（MNT-2 单点在 `SensitiveKeyRule`）；跨进程 tmp 竞争残余风险由"PC 先写 `.env` 再拉起 runtime"时序约束规避；web-admin 目标若不在 Gateway 管辖范围须至少应用 merge helper。

#### T-018 启动单链路 + 清理 `[STARTUP-DIAG]` 调试输出
- **语言**：`cangjie`
- **目标**：消除启动阶段双链路，清理生产调试打印。关联 REQ-004/006，design §3.2.5、E7、K3、G7、MNT-3/4。
- **输入**：`main.cj:275-315`；`ConfigSyncHandler.cj:38-252`；design §3.2.5。
- **步骤**：1）删除 `main.cj:285-300` 的独立 `ConfigSyncHandler.startupSync()` spawn，仅保留 `syncAll(Startup)`（`:303-315`）；2）`startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()`/`ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`）从"独立写库"改为委托 `SyncManager`/Gateway 或直接删除（MNT-4 死代码，与 T-009 对齐）；3）清理 `[STARTUP-DIAG]` println，**清单补全为 26 处**：`main.cj` 20 处（278,280,288,290,304,319,462,464,472,474,488,503,727,793,828,835,838,913,982,987）+ `ConfigSyncHandler.cj` 6 处（50,52,57,77,96,106），删除或降级 `LogUtils.debug`；4）敏感掩码能力由 `SensitiveKeyRule` + Gateway 承接（T-008/T-010 已完成）；5）P0 顺带修（与 T-011 对齐）：`src/config/config.cj:54` 的 `Config.env.load()` 返回串只记 key/计数、不拼 `key=value` 明文，`src/cli/skill_cli.cj:32` 不打印该明细（实际泄漏点是 skill CLI，Web 启动路径 `main.cj:1138` 丢弃返回值）；6）**N1 全量对账调用点**：在启动编排完成后的 `main.cj` 调用 `ConfigSyncHandler.reconcileStartup()`（**方法实现在 T-012/P0，本任务仅调用**），执行 `UPDATE config SET effective_value=declared_value, pending_restart=false WHERE env_key IS NOT NULL`；因 `syncAll(Startup)` 为异步 spawn（`main.cj:303-315`），该调用须与所有启动投影**串行化**（或待其全部完成后再执行），否则后续逐键投影会把 `pending_restart` 重新置 `true`。
- **产出物**：改造后的 `main.cj`、`ConfigSyncHandler.cj`、`skill_cli.cj` 与 `config.cj`（含 `reconcileStartup()` 串行化调用点）。
- **验收**：EARS-006-08/G7（启动仅一条编排路径，独立 spawn 数=0）；EARS-006-07（旁路链路数=0）；MNT-3/G11（26 处 `[STARTUP-DIAG]` 诊断打印残留数=0）；PERF-4（不阻塞启动）；第二套明文同步 `syncFromEnvFile()` 已清理；日志明文次数=0；N1：`main.cj` 已调用 `reconcileStartup()`（实现在 T-012/P0，本任务仅调用），且该调用与异步 `syncAll(Startup)` 串行化（不在其逐键投影完成前执行）；启动完成后 `pending_restart=true AND env_key IS NOT NULL` 的行数=0，且**连续两次重启后仍为 0**。
- **风险**：删除 spawn 后须确认 `syncAll` 已覆盖 config（否则启动投影缺失）；K3 打印清理须全面检索，避免残留。

#### T-019 `Gateway.writeBatch`：批量校验 + 一次提交 + 失败回退
- **语言**：`cangjie`
- **目标**：修正伪批量与并发丢更新，落实"批量写合并 + 原子提交"。关联 REQ-SCFG-005，design §3.1.1、§8.3、E5、EARS-005-01~06。
- **输入**：T-004（唯一 tmp/互斥/`writeEnvKeyValues`）、T-007（单键写范式）、T-008（敏感判定）；design §2.4 C 路径、§8.3。
- **步骤**：1）在 `ConfigWriteGateway` 实现 `writeBatch(items, source, operatorId)`；2）对全部 item 一次性执行环节①校验 + ②敏感判定（与单键共用同一环节，保证语义一致）；3）组装 `HashMap<envKey, value>` → `EnvFileService.writeEnvKeyValues()` 一次原子提交（在 `envWriteMutex` 内）；4）成功后同一 `SyncContext` 内按 `env_key` 逐键批量 upsert 投影；5）任一步失败：`backupEnvFile`/`restoreBackup` 回退 `.env`，投影整体不写（EARS-005-05）；6）PERF-2：50 键批量提交次数=1、端到端（含 DB upsert）耗时 ≤ max(500ms, 3 × 单键耗时)。
- **产出物**：批量写通链路。
- **验收**：EARS-005-01~06（一次提交、并发零丢、tmp 隔离、整体回退、批量/单条语义一致）；REL-3（半写残留=0）；PERF-2。
- **风险**：若逐键调用 `writeEnvKeyValue` 将退化为伪批量（K5）；回退须同时覆盖 `.env` 与投影，避免半写。

#### T-020 `batchUpdateConfigs` 转 `Gateway.writeBatch`（修伪批量）
- **语言**：`cangjie`
- **目标**：关闭 research 新发现二的伪批量路径。关联 REQ-SCFG-005，design §7.1 S3、K5、E5。
- **输入**：T-019；`ConfigService.cj:1050-1063`。
- **步骤**：1）`ConfigService.batchUpdateConfigs()` 删除逐条调用 `updateConfigByKey` 的循环（`:1053-1058`）；2）改为一次 `Gateway.writeBatch(items, source, operatorId)`；3）`write_source` 记为 `batch`；4）静态核对该路径不再出现 N 次读改写。
- **产出物**：改造后的 `ConfigService.cj` 批量方法。
- **验收**：EARS-005-01/02（提交次数=1）；K5（逐条写次数=0）；EARS-005-06（与单条语义一致）。
- **风险**：遗漏其他批量调用点将放大并发丢更新；须与 T-015（`/config/batch`、`/config/import`）同步核对。

#### T-021 P0 出口闸口（编译回传 + 明文扫描 + 旁路核查 + 并发冒烟）
- **目标**：P0 进入 P1 前的强制闸门，只写验证口径，不冒充通过。关联 REQ-001~005/010，design §9.1、G1~G12。
- **输入**：P0 全部任务产出（T-001~T-020）。
- **步骤**：1）【人工】独立 cmd 执行编译并回传日志（AI 不运行 `cjpm build`）；2）敏感明文扫描：全表扫描 `is_sensitive=true` 行，明文出现次数=0（G2），**审计表纳入范围**——经 `/config/key/:key`、`/config/batch`、`/config/import` 写入敏感键后 `operate_log.params` 真值出现次数=0、`sync_log.message`/`error_detail` 真值出现次数=0；`.env` 掩码出现次数=0（G3）；3）入口旁路静态核查：直接写 `.env`/`updateConfig/insertConfig` 路径数=0（G1），第 10 类"审计中间件请求体持久化"按 T-011 脱敏；4）敏感判定位置数=1（G10，脱敏复用 `SensitiveKeyRule`）；`llm_channel` 零引用（G8）；5）`[STARTUP-DIAG]` 残留数=0（G11）；6）唯一 tmp + 并发冒烟口径（并发写零丢更新，REL-4）；7）审计可追溯：`sync_log` 可按 `source_path=env_key` 检索到本次写入与操作人（SEC-5）；8）**N1 启动全量对账判据**：`reconcileStartup()` 由 T-012（P0）实现、由 T-018 在启动编排完成后串行化调用，启动完成后 `pending_restart=true AND env_key IS NOT NULL` 的行数=0，且**连续两次重启后仍为 0**（防竞态偶发）；9）结果写入 `test-report.md`，未回传编译日志前不得标记 P0 完成（G12）。
- **产出物**：P0 验证口径 + test-report 草案。
- **验收**：G1/G2/G3/G8/G10/G11 全部为 0；人工编译日志已回传；并发冒烟用例已列入待人工执行；N1：启动完成后 `pending_restart=true AND env_key IS NOT NULL` 的行数=0，且**连续两次重启后仍为 0**；历史 `operate_log` 数据处置已拍板选 **A（零删改）**，决策记录已回填 `operate-log-history-cleanup.md` §3.2。
- **风险**：未编译即宣称完成（G12）——本任务只记录口径；K2 并发问题须在人工冒烟中实测。

### P1

#### T-022 `ConfigSyncHandler <: SyncHandler` 契约落地 + key 级适配
- **语言**：`cangjie`
- **目标**：让 config 作为受管实体接入既有编排，以 key 为最小同步单位，不新增接口方法。关联 REQ-SCFG-006，design E1、§3.2.1、D4。
- **输入**：T-021（P0 出口通过）、T-003（三件套列就绪）；`SyncHandler.cj:6-19`；design §3.2.1。
- **步骤**：1）**在既有类上补全契约（N9/v1.3，v1.4 更正）**：`ConfigSyncHandler` 类现网已存在（`ConfigSyncHandler.cj:33`），本任务**不新建、不替换该类**，而是在既有类上声明 `public class ConfigSyncHandler <: SyncHandler`，补全 8 个成员（4 prop：`entityType`/`basePath`/`fileExtension`/`dependencies`；4 func：`buildFilePath`/`syncFromFileSystem`/`syncToFileSystem`/`detectChanges`，见 `SyncHandler.cj:6-19`），**不得删除或裁剪 T-010/T-018 已改造的既有成员**；2）在既有类的基础上实现/补齐 8 个成员（契约见 `SyncHandler.cj:6-19`），**不新增接口方法**；3）key 级适配：把 `env_key` 伪装成 `sourcePath`/`entityId`，`detectChanges()` 为每个变更 key 生成 `magic.app.services.sync.model.FileChange(sourcePath=env_key, entityType="config")`；4）幂等键用 `env_key`（D4），不生成 UUID；5）敏感判定继续引用 `SensitiveKeyRule`（T-010 已去私有副本）；6）类型重命名（R3）：旧 `ConfigSyncHandler.SyncDetail`/`SyncResult` 重命名为 `ConfigSyncDetail`/`ConfigSyncReport`，让出 `magic.app.services.sync.model.SyncResult`/`FileChange` 契约名，消除同包重名冲突；并适配 `config_cli.cj:209-215` 的输出读取（改用新 report 类型字段，命令输出文案不变，与 T-016 对齐）；7）软删键复活配套：`findConfigByEnvKey` 提供"含软删"查询变体，供 `Gateway.set()` 遇已存在 `env_key`（含 `deleted_at` 非空）时清 `deleted_at` 后更新值（T-002 步骤 7）。
- **产出物**：改造后的 `ConfigSyncHandler.cj`（实现 `SyncHandler`，旧类型已重命名）+ `config_cli.cj` 输出适配。
- **验收**：EARS-006-03/04（key 级单位、幂等键唯一性=100%）；R2（接口零新增方法）；D4（`source_path=env_key` 伪路径）；R3：旧 `SyncDetail`/`SyncResult` 本地定义已重命名为 `ConfigSyncDetail`/`ConfigSyncReport`，`config_cli.cj:209-215` 已适配新 report 类型，编译无同名冲突；"含软删"查询变体可用。
- **风险**：E1（单实体单文件假设 vs 单文件多 key 基数不匹配）；若改 `SyncHandler` 接口将波及既有 agent/skill handler（CMP-3）。

#### T-023 `syncFromFileSystem` + `detectChanges`（真值指纹）+ `syncToFileSystem` 投影校准
- **语言**：`cangjie`
- **目标**：实现 key 级三方向同步，禁止照搬时间戳缺陷与掩码回写。关联 REQ-006/007/002，design §3.2.2~§3.2.4、K1、S7。
- **输入**：T-022（handler 契约）、T-013（`declared_hash`）、`EnvFileService.readAllEnvValues`；design §3.2.2~§3.2.4。
- **步骤**：1）`syncFromFileSystem(sourcePath=envKey, context)`：`normalizedId = env_key`（不调用 `ChangeDetector.normalizePath`）→ 读 `.env` 真值 → 敏感判定计算 `displayValue`/`declaredHash` → 按 `env_key` 反查 upsert → 写 `sync_status='synced'`、`last_sync_at`/`last_synced_at=now`、三态；仅同步失败异常置 `sync_status='error'`（不含 Deleted 变更）；`TriggerSource.Startup` 时三态按启动对账写 `effective_value=declared_value`、`pending_restart=false`（`main()` 启动早期已 `Config.env.load()`），删除"敏感键首批恒 `true`"期望；2）`detectChanges()`：比对 `declared_hash` 与真值指纹判 Created/Modified，不存在的行判 Deleted（仅作变更类型识别，按方案 A 对 config 跳过）；**绝不使用 `DateTime.now()` 参与判定**（K1/G5），`lastModified` 仅记录扫描时刻或 `UnixEpoch` 且不参与判定；3）`syncToFileSystem(entityId=envKey, context)` 语义重定义为"投影校准"：不一致时重新 FS→DB 投影，识别到掩码 `***` 一律跳过回写并写审计（EARS-002-02/S7），非敏感键改值须走 `Gateway.write()`；4）方案 A（写死）：`SyncManager.cj:118-124` 的 `ChangeType.Deleted` 只处理 agent，**删除变更对 config 跳过**（不记 error、不标 `sync_status='error'`），显式删除仅由 `Gateway.unset()` 负责；不改 `SyncManager`，CMP-3 零回归成立；5）所有 DB 写在既有 `SyncContext` 内（REL-6）；6）**启动全量对账（N1，引用 T-012/P0 已实现的 `reconcileStartup()`）**：`reconcileStartup()` 已由 T-012（P0）实现，本任务不重复实现，仅保留 handler 级 `syncFromFileSystem` 的 Startup 分支（覆盖有变更键）并引用 T-012 方法（该方法执行 `UPDATE config SET effective_value=declared_value, pending_restart=false WHERE env_key IS NOT NULL`，敏感键两列均为 `***`、语句不引入真值），覆盖 `SyncManager.cj:113-116` 只对 changes 调 handler 导致"指纹未变存量键不进 handler"的盲区，与步骤 1 的 Startup 分支**互补**（分支覆盖有变更键、T-012 方法覆盖无变更存量键）；调用点放在启动编排完成后的 `main.cj`（T-018 步骤 6，P0）；**不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**；保持 `SyncManager` 零改动、CMP-3 零回归（不取改 `SyncManager` 或 `detectChanges()` 强制全量 Modified 方案）；7）**关键竞态约束（步骤与验收均须满足）**：`syncAll(Startup)` 是异步 spawn（`main.cj:303-315`），`reconcileStartup()` 必须**在所有启动投影完成后执行或与之串行化**（等待启动 `syncAll` 完成再调用，或纳入同一串行编排），否则后续逐键投影会把 `pending_restart` 重新置 `true`、N1 修了也白修。
- **产出物**：三方向同步实现（含 Deleted 跳过约定与 handler 级 Startup 分支）；引用 T-012 的 `reconcileStartup()`（本任务不重复实现）。
- **验收**：EARS-006-03/04/05、EARS-007-01/07、EARS-002-02/03、EARS-004-05；K1/G5（`DateTime.now()` 判定次数=0）；G3（掩码回写次数=0）；REL-6（递归次数=0）；启动对账：`TriggerSource.Startup` 后**进入 handler 的键（有变更键）** `effective_value=declared_value`、`pending_restart=false`；全量部分由 `reconcileStartup()` 覆盖；方案 A：删除变更对 config 跳过、无 Deleted 记 error 期望，`SyncManager` 零改动（CMP-3 零回归）；**N1**：`reconcileStartup()` 由 T-012 实现、本任务正确引用（不重复实现），由 `main.cj` 在启动编排完成后调用，`WHERE env_key IS NOT NULL` 覆盖指纹未变存量键（含敏感键），与 Startup 分支互补；**竞态验收**：`reconcileStartup()` 与异步 `syncAll(Startup)` 串行化（或在其全部投影完成后执行），重启后 `pending_restart=true` 的存量键数=0，且**连续两次重启后仍为 0**，无"全量对账后被逐键投影置回 true"的时序失败。
- **风险**：照搬 `ChangeDetector.cj:46` 时间戳缺陷会导致每轮全量 upsert（K1）；`syncToFileSystem` 若写真值回 `.env` 将破坏单一写入门。

#### T-024 `SyncInterceptor` 扩展：认 `ConfigDAO`/`ConfigPO` + `envKey` 反查
- **语言**：`cangjie`
- **目标**：让展示层 config 写操作被既有 AOP 识别并触发投影同步。关联 REQ-SCFG-006，design E2/E3、§3.3、K10。
- **输入**：T-022；`SyncInterceptor.cj:12-97`；design §3.3。
- **步骤**：1）`determineEntityType()` 增加 `if (className.contains("ConfigDAO")) { return "config" }`，既有 agent/skill 分支不变；2）`extractIdFromArgs()` 增加 `ConfigPO` 分支，返回 `po.envKey`（insert/update 通用）；3）insert 路径特判：`after()` 中 `extractEntityId(result)` 对 `insertConfig` 返回的 UUID **忽略**，当 `entityType == "config"` 时直接走 `extractIdFromArgs(funcInfo.args)` 取 `ConfigPO.envKey`（D4/K10）；4）识别失败不静默：`determineEntityType` 返回空且类名含 `Config` 时写 `LogUtils.error("SyncInterceptor", ...)` 并记审计（EARS-006-06）。
- **产出物**：改造后的 `SyncInterceptor.cj`。
- **验收**：EARS-006-05/06（写库触发投影同步、识别失败可查）；K10（幂等键不漂移为 UUID）；EARS-006-04（幂等唯一性=100%）。
- **风险**：UUID 被误当 `source_path` 会使同一 key 每次插入换 ID、幂等失效（K10）；切点已覆盖 `ConfigDAO`（R4），只需扩展识别，勿改切点。

#### T-025 `SyncManager.setupHandlers()` 注册 config + 旧链路退役
- **语言**：`cangjie`
- **目标**：把 config handler 注册进唯一编排底座，统一启动/定时/手工三条路径。关联 REQ-SCFG-006/007，design §3.4、§3.2.5、G7、R1。
- **输入**：T-022（handler）、T-018（启动单链路）；`SyncManager.cj:29-58,106-137`；design §3.4。
- **步骤**：1）`initialize(agentBasePath, skillBasePath, envFilePath)` 增第三参 `envFilePath`（取 `getEnv("ENV_FILE_PATH")` 或 `EnvFileService().getEnvFilePath()`）；2）`setupHandlers()` 增加 `handlers.add("config", ConfigSyncHandler(envFilePath: envFilePath))`；3）`syncAll()` 主循环不改（R1），config 自动纳入启动/定时/手工；4）`dependencies` 返回 `[]`，`TopologySorter` 不改；5）核对 agents/agent_skills 既有行为零回归（CMP-3）；6）旧链路退役与 T-018 对齐（独立 spawn 数=0）；7）方案 A（写死）：`ChangeType.Deleted` 分支（`SyncManager.cj:118-124`）保持原样只处理 agent，删除变更对 config 跳过、不记 error，显式删除仅由 `Gateway.unset()` 负责，`SyncManager` 不为 config 增加删除处理，CMP-3 零回归成立。
- **产出物**：改造后的 `SyncManager.cj`（仅注册点扩展）+ `main.cj` 初始化调用。
- **验收**：EARS-006-01/02/07/08、EARS-007-03/04（三条路径覆盖、无并行独立链路）；CMP-3（既有同步回归通过率=100%）；G7（新造第三套引擎/双链路数=0）；方案 A：删除变更对 config 跳过、无 Deleted 记 error 期望，`SyncManager` 的 `ChangeType.Deleted` 分支零改动。
- **风险**：修改 `syncAll` 主循环会破坏 CMP-3（禁止）；`envFilePath` 取值须与 `EnvFileService` 一致，否则 handler 读不到 `.env`。

#### T-026 `SyncContext` 防循环接入（投影写/回写零递归）
- **语言**：`cangjie`
- **目标**：复用既有防循环上下文阻止同步递归。关联 REQ-SCFG-007，design R3、§3.2.4、G6。
- **输入**：T-007（Gateway 投影写已在 `SyncContext` 内）、T-023（`syncToFileSystem` 回写）；`SyncContext.cj:5-35`。
- **步骤**：1）核对 Gateway 投影写进入 `SyncContext.enter/exit`（T-007 已实现）；2）核对 config handler 的 `syncToFileSystem` 回写在 `SyncManager.syncToFileSystem()` 已建立的 `SyncContext`（`:91-104`）内；3）埋点统计同步调用深度，确认二次同步次数=0（EARS-007-01/02）；4）不修改 `SyncContext` 实现本身（100% 复用）。
- **产出物**：防循环接入实现 + 埋点验证口径。
- **验收**：EARS-007-01/02（递归次数=0、二次同步=0）；REL-6；G6。
- **风险**：投影写在 `SyncContext` 外将触发 AOP 二次同步导致死循环；`SyncContext` 为 ThreadLocal，跨线程场景须核对。

#### T-027 定时扫描覆盖 config（复用 `SyncScanJob`，新增任务=0）
- **语言**：`cangjie`
- **目标**：把配置纳入既有定时扫描，不另建任务。关联 REQ-SCFG-007，design R5、§9.1 P1。
- **输入**：T-025（config handler 已注册）；`SyncScanJob.cj:8-28`、`SchedulerEngine.cj:159-162`（cron `0 0 */5 * * *`）。
- **步骤**：1）确认 handler 列表含 config 后 `SyncScanJob` 自动覆盖（不改 `SyncScanJob` 代码）；2）确认 `SchedulerEngine` 注册点保持 `sync-periodic-scan` 单一任务；3）核对单轮配置同步耗时不超既有周期预算（PERF-5）；4）旧 `ConfigSyncHandler.scheduledSync()` 死代码已由 T-018 移除。
- **产出物**：定时覆盖核对证据。
- **验收**：EARS-007-03/04（既有扫描覆盖 config、新增扫描任务数=0）；MNT-4（死代码路径数=0）；PERF-5（无周期漂移）。
- **风险**：另建扫描任务将违反 EARS-007-04；`detectChanges()` 若用时间戳会导致每轮全量 upsert、开销膨胀（T-023 已规避）。

#### T-028 手工 `/sync/*` API 扩展 `entityType=config`
- **语言**：`cangjie`
- **目标**：让既有手工同步接口支持 config 的从声明层同步、向展示层同步与全量同步。关联 REQ-SCFG-007，design R6、§5.3、K9。
- **输入**：T-025（handler 注册）；`SyncRoute.cj:31-61`；design §5.3。
- **步骤**：1）URL 保持不变，仅扩展 `entityType=config`：`/sync/summary` 汇总含 config；`/sync/status/:entityType` 支持 config 返回三态；`/sync/from-fs` body/query 传 `entityType=config` + `sourcePath=<env_key>`；`/sync/to-fs/:entityType/:entityId` 的 `:entityId` 传 `env_key` 执行投影校准；`/sync/all` 无需参数自动覆盖；`/sync/logs`/`health` 不变；2）因 `SyncManager.syncFromFileSystem()` 空 `sourcePath` 只同步第一个 change（K9，`SyncManager.cj:64-70`），单键手工同步**必须显式传 env_key**，文档化该约束；全量走 `/sync/all`；3）返回的 `SyncResult`/`SyncStatus` 可核验（EARS-007-06）；4）不修改 `SyncManager` 既有逻辑（CMP-3）。
- **产出物**：5 端点扩展实现 + 传参约束文档。
- **验收**：EARS-007-05/06（三方向均返回可核验结果）；EARS-007-07（同步不绕过敏感门与写入门）；CMP-3。
- **风险**：K9（空 `sourcePath` 只同步首个 change）——须文档化显式传参；不得改 `SyncManager` 既有逻辑。

#### T-029 P1 出口闸口（编译 + agents/skills 回归 + 双链路=0 + 递归=0）
- **目标**：P1 进入 P2 前的强制闸门。关联 REQ-006/007，design §9.1、CMP-3、G6/G7。
- **输入**：P1 全部任务产出（T-022~T-028）。
- **步骤**：1）【人工】独立 cmd 编译并回传日志；2）执行既有 agents/agent_skills 同步回归用例集（CMP-3，通过率=100%）；3）双链路数=0（G7）、递归次数=0（G6）、新增扫描任务数=0（EARS-007-04）；4）`determineEntityType`/`extractIdFromArgs` 识别用例（含 insert UUID 特判）通过；5）手工三方向同步结果可核验；6）方案 A 核对：`ChangeType.Deleted` 对 config 跳过、无删除变更记 error 期望、显式删除仅由 `Gateway.unset()` 负责、`SyncManager` 零改动（CMP-3 零回归成立）；7）**N1 验收**：重启后执行 T-012 实现的 `reconcileStartup()`，核对 `env_key IS NOT NULL` 行中 `pending_restart=true` 的存量键数=0（含指纹未变存量键与敏感键），且**连续两次重启后仍为 0**，并断言 `reconcileStartup()` 与异步 `syncAll(Startup)` 串行化、未被随后逐键投影置回 `true`；8）写入 test-report，未回传编译前不得标记通过（G12）。
- **产出物**：P1 验证口径 + test-report 草案。
- **验收**：CMP-3 回归通过；G6/G7 为 0；人工编译日志已回传；方案 A：删除变更对 config 跳过、`SyncManager` 零改动、CMP-3 零回归；N1：`reconcileStartup()` 由 T-012（P0）实现、本任务仅验收引用，重启后 `pending_restart=true` 的存量键数=0，且**连续两次重启后仍为 0**、全量对账与启动投影串行化。
- **风险**：CMP-3 回归不通过说明改动波及既有 handler，须回退相关改动；K1 时间戳缺陷若被引入将在定时扫描暴露。

### P2

#### T-030 `HotRefreshRegistry.cj` 白名单（4 键）+ 判定标准（3 条件）
- **语言**：`cangjie`
- **目标**：建立热刷新适用边界的单一注册表。关联 REQ-SCFG-008，design D1、§6.1。依赖 REQ-SCFG-003（T-012/T-013）与 P0 出口（T-021），不必等 P1。
- **输入**：D1 判定标准与白名单表；`main.cj:1085-1097`、`src/config/config.cj:345`、`channel_service.cj:561-609`；design §6.1。
- **步骤**：1）新增 `src/app/services/uctoo/HotRefreshRegistry.cj`；2）`canHotRefresh(envKey)` 判定须同时满足 3 条件：有可变承载（`public static var`/`mut prop` 且可提供可重复调用的 reload 闭包）、无启动期固化依赖（不重建连接池/端口/证书/认证上下文）、非敏感键（首批）；3）首批白名单写死 4 键：`CHANNEL_PROBE_INTERVAL_SEC`/`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`；其中 `CHANNEL_PROBE_INTERVAL_SEC` 须由 T-031 改造 `startChannelProbeScheduler()` 每轮取值后才可热生效，其余 3 键在 `channel_service.cj:561-609` 已实时读取；4）必须重启黑名单按 D1 规则（连接/端口类、认证/密钥类含全部 D3 敏感键与 `AUTH_CORE_SECRET`/`JWT_*`/`TOKEN_ISSUER`/`TOKEN_AUDIENCE`、`SSL_*`、结构类 `static let`、`LLM_CHANNEL_*` 边界类直接拒绝而非标待重启）；5）`pending_restart` 与 `sync_status` 保持正交。
- **产出物**：`HotRefreshRegistry.cj`。
- **验收**：EARS-008-05/06（非白名单维持待重启、不改键语义）；4 白名单键与 D1 一致（`CHANNEL_PROBE_INTERVAL_SEC`/`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`）；`LLM_CHANNEL_*` 走拒绝（T-011）；校准：白名单登记不等于热生效，首键依赖 T-031 调度改造、其余 3 键已实时读取。
- **风险**：把敏感键纳入首批白名单会破坏敏感单向门（D1 条件 3 禁止）；误将 `CHANNEL_PROBE_*` 当密钥禁用将破坏白名单。

#### T-031 4 个 reload 闭包 + `setEnv` 真值注入（敏感项从声明层取值）
- **语言**：`cangjie`
- **目标**：使 4 个白名单键（`CHANNEL_PROBE_INTERVAL_SEC`/`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`）改值不重启即生效。关联 REQ-008/002，design D1 白名单表、S7。
- **输入**：T-030（白名单）；T-007（Gateway 写 `.env` 真值）；`main.cj:1085-1097`（探活调度循环）、`src/config/config.cj:345`（`private static parseIntEnv`）、`channel_service.cj:561-609`（其余 3 键实时读取）。
- **步骤**：1）改动点①：把 `main.cj:1085-1097` 的 `startChannelProbeScheduler()` 改为**每轮读取** `AppConfig.channelProbeInterval`（在 `sleep` 前取值），不得把 `intervalSeconds` 固化进闭包，使 `CHANNEL_PROBE_INTERVAL_SEC` 真正可热生效；2）改动点②：在 `src/config/config.cj` 内新增 `public static func reloadChannelProbeSettings()`，内部调现有 `private static parseIntEnv` 刷新 4 个白名单键（`Config.channelProbeInterval`=默认 3600、`channelProbeFailThreshold`=3、`channelProbeFailWindow`=7200、`channelProbeHistoryThrottle`=60），**不跨类直调 `private parseIntEnv`**；3）4 键 reload 闭包改为调用该 public 方法，可重复调用，真值只从 `.env` 声明层取（`EnvFileService.readEnvValue`），绝不从展示投影掩码取值（S7/EARS-008-03）；4）其余 3 键（`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`）在 `channel_service.cj:561-609` 已实时读取，可热生效，无需额外调度改造；5）敏感键首批不纳入、本期不扩展（以 R5 完成为前提），维持待重启；6）复用进程内 `Config` 的 `static var` 可变性，不新建配置对象（R12）。
- **产出物**：`startChannelProbeScheduler()` 每轮取值改造 + `config.cj` 的 `reloadChannelProbeSettings()` + 4 键 reload 闭包。
- **验收**：EARS-008-01/02/03（不重启生效、生效值=声明值、敏感项真值只从声明层）；4 键改值实测生效；不新增/重命名配置键（EARS-008-06）；R5：`startChannelProbeScheduler()` 每轮读取 `AppConfig.channelProbeInterval`，`config.cj` 提供 `public static reloadChannelProbeSettings()` 且无跨类直调 `private parseIntEnv`。
- **风险**：从掩码取值覆盖运行时将污染真值（S7）；`setEnv` 真值注入链路须先 grep 核实 API；若不改调度循环，`CHANNEL_PROBE_INTERVAL_SEC` 改值仍用旧闭包值，D1 首键热生效为假。

#### T-032 热刷新状态流转：成功清标记 / 失败保留 / 黑名单维持待重启
- **语言**：`cangjie`
- **目标**：确保热刷新不改变状态语义、失败不误报。关联 REQ-008/003，design §3.6、D1 判定流程。
- **输入**：T-030/T-031；T-012（三态状态机）。
- **步骤**：1）Gateway 写成功 → `HotRefreshRegistry.canHotRefresh(envKey)` → 命中执行 reload；2）reload 成功才置 `effective_value = declared_value`、`pending_restart=false`（EARS-008-02）；3）未命中或 reload 失败 → 保留原 `effective_value` 与 `pending_restart=true`（EARS-008-04/05），管理页显示"已保存，需重启生效"；4）状态流转方向仍为 `declared → effective` 或 `declared → pending_restart`（§3.6），禁止无依据回退；5）不借热刷新引入键语义变更（EARS-008-06）；6）启动对账：`TriggerSource.Startup` 路径下**进入 handler 的键（有变更键）** `effective_value = declared_value`、`pending_restart = false`（`main()` 启动早期已 `Config.env.load()`），删除"敏感键首批恒 `true`"期望，`pending_restart` 与 `sync_status` 正交关系不变；全量覆盖由 `reconcileStartup()` 承担。
- **产出物**：热刷新状态流转实现（含启动对账）。
- **验收**：EARS-008-02/04/05、EARS-003-05（刷新成功清标记）；失败用例保留原值与待重启；`pending_restart` 与 `sync_status` 正交；启动对账：`TriggerSource.Startup` 后 `effective_value=declared_value`、`pending_restart=false`，无敏感键首批恒 true 残留。
- **风险**：失败时误清 `pending_restart` 会误报已生效（EARS-008-04）；状态回退将破坏 §3.6 单向流转约束。

#### T-033 P2 出口闸口（编译 + 4 键不重启生效 + 失败保留待测重启）
- **目标**：P2 进入 P3 前的强制闸门。关联 REQ-008，design §9.1 P2。
- **输入**：P2 全部任务产出（T-030~T-032）。
- **步骤**：1）【人工】独立 cmd 编译并回传日志；2）4 个白名单键（`CHANNEL_PROBE_INTERVAL_SEC`/`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`）改值后不重启生效用例；3）非白名单键与敏感键维持"待重启"用例；4）热刷新失败保留原值/待重启用例；5）敏感项运行时真值更新而展示仍为掩码用例；6）R5 校准：`CHANNEL_PROBE_INTERVAL_SEC` 用例须确认 `startChannelProbeScheduler()` 每轮读 `AppConfig.channelProbeInterval`、其余 3 键经 `channel_service.cj:561-609` 实时读取，`reloadChannelProbeSettings()` 为 `config.cj` 内 public 方法且无跨类直调 private `parseIntEnv`；7）写入 test-report，未回传编译前不得标记通过（G12）。
- **产出物**：P2 验证口径 + test-report 草案。
- **验收**：4 键不重启生效；失败保留待测重启；人工编译日志已回传；R5：4 键名单固定且首键靠每轮取值生效、reload 落点在 `config.cj` 内 public 方法。
- **风险**：`setEnv` 真值注入若未生效将表现为"改了不重启仍不生效"，须定位链路而非放行。

### P3

#### T-034 三态查询 API 返回字段（declaredValue/effectiveValue/pendingRestart/syncStatus）
- **语言**：`cangjie`
- **目标**：让管理页可读取三态展示数据。关联 REQ-SCFG-009，design §5.5。依赖 REQ-002（T-008/T-009）与 REQ-003（T-012），不必等 P1/P2。
- **输入**：T-012（三态列）、T-008（敏感判定）；design §5.5 响应样例。
- **步骤**：1）`GET /config/key/:key` 与列表接口响应增加 `declaredValue`/`effectiveValue`/`pendingRestart`/`syncStatus`/`sensitive`/`editable` 字段；2）非敏感键返回真值与三态；3）`pending_restart=true` 时文案/状态为"已保存，需重启生效"；4）原字段保留（CMP-5/6）；5）展示数据源于展示投影（EARS-009-06）。
- **产出物**：响应字段扩展实现。
- **验收**：EARS-009-01/02/06（三态同时呈现、待重启文案、与投影一致）；原字段保留；CMP-6（存量行展示不报错）。
- **风险**：三态字段若由时间戳推导将违反 EARS-003-06；原字段删除将破坏 CMP-5/6。

#### T-035 `toSafeVO()` 敏感项只读（全字段掩码 + editable=false + 禁掩码回传）
- **语言**：`cangjie`
- **目标**：保证管理页响应无敏感明文且敏感项只读。关联 REQ-009/002，design §7.1 S8、G3、SEC-4。
- **输入**：T-034（三态响应）、T-008（敏感判定）；design §5.5 敏感项样例。
- **步骤**：1）展示路径统一 `toSafeVO()`：敏感项 `value`/`declaredValue`/`effectiveValue` 全为 `***`、`sensitive=true`、`editable=false`；2）禁止把掩码值作为写入值回传（EARS-009-04/G3）；3）管理页响应体不含任何敏感真值（EARS-009-05）；4）敏感项编辑请求一律拒绝并提示"该项只读"；5）掩码口径统一（与 T-010 对齐）：`ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`）委托 `SensitiveKeyRule.mask()` 或删除，`getConfigByKey`/`getConfigsByGroup`/`getAllConfigs`（`:942-985`）响应一律 `***`，不得出现 `******`/`abcd****wxyz`。
- **产出物**：安全展示 VO 实现 + 掩码口径统一。
- **验收**：EARS-009-03/04/05（只读、掩码不作写入值、明文次数=0）；SEC-4；G3（掩码回写次数=0）；MNT-2（敏感判定/掩码实现位置数=1，响应无 `******`/`abcd****wxyz`，全部为 `***`）。
- **风险**：`toSafeVO` 遗漏某响应路径将导致敏感明文泄漏（SEC-4）；掩码若被前端回传将触发 T-008 的掩码拒绝（S6）。

#### T-036 管理页前端三态渲染 + 差异标注 + 敏感只读控件
- **语言**：`web`
- **目标**：在前端呈现三态、差异与敏感只读语义。关联 REQ-SCFG-009，design §5.5、EARS-009-01~06。
- **输入**：T-034/T-035（响应字段与安全 VO）；design §5.5。
- **步骤**：1）配置列表/详情渲染 `declaredValue`/`effectiveValue`/`pendingRestart` 三态并标注两者差异；2）`pending_restart=true` 显示"已保存，需重启生效"；3）`sensitive=true` 行渲染只读控件、仅展示掩码，禁止编辑入口；4）前端不回传掩码作写入值（与 T-035 后端约束呼应）；5）展示异常数为 0（CMP-6，含未完成同步的存量行）。
- **产出物**：管理页前端展示改造。
- **验收**：EARS-009-01~06；EARS-002-06（敏感项只读标记）；CMP-6（存量行展示不报错）；响应无明文。
- **风险**：前端若缓存/回传掩码将破坏 G3；差异标注逻辑须以三态为准而非时间戳。

#### T-037 P3 出口闸口（编译 + 响应无明文 + sensitive=true 不可编辑）
- **目标**：P3 进入全局收口前的强制闸门。关联 REQ-009，design §9.1 P3、SEC-4。
- **输入**：P3 全部任务产出（T-034~T-036）。
- **步骤**：1）【人工】独立 cmd 编译并回传日志；2）抓取管理页响应体断言明文出现次数=0（SEC-4）；3）`sensitive=true` 行编辑请求被拒用例；4）三态展示与投影一致性用例；5）存量行展示无异常（CMP-6）；6）写入 test-report，未回传编译前不得标记通过（G12）。
- **产出物**：P3 验证口径 + test-report 草案。
- **验收**：响应无敏感明文；敏感项不可编辑；人工编译日志已回传。
- **风险**：前端独立发布路径若未走后端安全 VO，可能导致展示泄漏，须端到端核对。

### 全局收口

#### T-038 全量 DFX 验证（PERF/REL/SEC/MNT/CMP 五类逐条验证或豁免）
- **目标**：逐条闭环 spec §4 的 25 条 DFX 约束，已验证或明确豁免。关联 spec §4 全部，design §8、§9.3。
- **输入**：各期出口闸口（T-021/T-029/T-033/T-037）的验证口径；spec §4.1~§4.5。
- **步骤**：1）性能 PERF-1~5：单键 P99≤200ms、批量端到端（含 DB upsert）≤ max(500ms, 3×单键)、状态查询 P99≤100ms、不阻塞启动、定时不超预算，逐条给出压测/对比口径；2）可靠 REL-1~6：明文零落库（**含审计表 `operate_log`/`sync_log`**，写敏感键后 `operate_log.params` 真值出现次数=0、`sync_log.message`/`error_detail` 真值出现次数=0）、域间最终一致、半写=0、并发零丢、同步幂等、零递归；3）安全 SEC-1~5：敏感判定覆盖=100%、掩码零回写、密钥域零触碰、管理页只读、审计覆盖=100%（**按 `source_path=env_key` 可在 `sync_log` 检索到操作人与结果**，审计中间件脱敏见 T-011）；4）可维护 MNT-1~5：入口收敛=100%（**入口清单含第 10 类"审计中间件 `operate_log.params` 请求体持久化"**）、判定单点（脱敏复用 `SensitiveKeyRule`，不新增第二判定点）、调试输出清理、死代码移除、来源可追溯；5）兼容 CMP-1~6：存量零丢失、`last_synced_at` 语义保留、既有实体零回归、增量变更、老命令兼容、存量行展示不报错；6）逐条标注"已验证/豁免+理由"，不得留空；7）对齐 G1~G12 防回退判据全部为 0；8）**历史 `operate_log` 数据清理为待人工决策项**：仅记录排查清单与"审计完整性 vs 密钥泄漏"权衡，未拍板前不得标"已清理/已定方案"。
- **产出物**：DFX 验证表（25 条逐条结论）。
- **验收**：spec §4 全部 DFX 有结论；G1~G12 全部满足；人工实测口径齐备；SEC-1/REL-1/MNT-1 范围含审计表与第 10 类入口；历史数据清理已拍板选 **A（零删改）**并留档，不再保留"待人工决策"标注。
- **风险**：K11（`Config.env.load():54` 明文经 `skill_cli.cj:32` 打印）不豁免，已由 T-011/T-018 在 P0 顺带修复（只记 key/计数、不打印明细）；Web 启动路径丢弃返回值未打印，实际泄漏点仅 skill CLI。未验证项不得标"已验证"。

#### T-039 文档一致性复核（spec/design/tasks 无漂移 + 矩阵回填 + 修订留痕）
- **目标**：确保三份文档与最终实现一致，覆盖矩阵无游离。关联全部需求，design 全文。
- **输入**：spec.md / design.md / tasks.md；T-038 DFX 验证表。
- **步骤**：1）逐条核对 10 条 REQ-SCFG 的需求编号、分期、EARS 编号在三份文档一致（spec 附索引 61 条 ↔ design §10.2 ↔ 本文覆盖矩阵）；2）核对 design D1~D5 决策（4 键白名单、PC merge 规则、12 关键词、`env_key` 幂等键、P0 顺序）在任务中均有承接；3）**核对 design §3.8 入口清单 10 类在任务中均有承接**，其中第 10 类"审计中间件请求体持久化（`operate_log.params`）"须核对 T-011/T-038 的脱敏与验收口径；4）核对 39 条任务无游离（每条至少承接一条 REQ/DFX/验收）；5）回填覆盖矩阵与验收清单勾选状态；6）修订留痕；7）确认本文未写实现代码、未改需求范围、**T-001~T-039 编号与任务总数 39 不变、10 REQ/61 EARS 矩阵不变、DDL 仍 8 列**；8）确认历史 `operate_log` 数据清理在文档中是"待人工决策"口径，未被写成已定方案。
- **产出物**：复核记录 + 更新后的矩阵/清单/修订记录。
- **验收**：三份文档无漂移；10 条 REQ 全覆盖、61 条 EARS 全覆盖；无游离任务；无任何占位符残留。
- **风险**：文档漂移会导致编码步按过期描述实现；发现漂移须回到对应文档步修正后再复核。

---

## 需求覆盖追踪矩阵

### 按 REQ 汇总（10 条）

| REQ | 主题 | 分期 | 覆盖任务 | 覆盖状态 | 备注 |
|---|---|---|---|---|---|
| REQ-SCFG-001 | 单一配置写入门 | P0 | T-005/T-006/T-007/T-014~T-018/T-021 | 全覆盖 | Gateway 唯一受理 + 全入口收敛 + 出口闸口 |
| REQ-SCFG-002 | 敏感值单向门 | P0 | T-007/T-008/T-009/T-010/T-013/T-023/T-035 | 全覆盖 | 12 关键词单点 + 堵明文缺口 + 掩码禁回写 |
| REQ-SCFG-003 | 生效状态一等公民 | P0 | T-001/T-002/T-003/T-007/T-012/T-013/T-032 | 全覆盖 | 三态列 + 指纹检测 + 禁时间戳推断 |
| REQ-SCFG-004 | 配置写入口收敛 | P0 | T-014/T-015/T-016/T-017/T-018/T-021/T-023 | 全覆盖 | 10 类入口（第 10 类审计中间件请求体持久化由 T-011/T-038 承接）+ PC merge + 启动单链路 |
| REQ-SCFG-005 | 批量写合并与原子提交 | P0 | T-004/T-019/T-020/T-015/T-021 | 全覆盖 | 唯一 tmp + 写互斥 + 一次提交 + 修伪批量 |
| REQ-SCFG-006 | config 接入既有同步编排 | P1 | T-001/T-002/T-003/T-018/T-022/T-023/T-024/T-025/T-029 | 全覆盖 | 复用 SyncManager，key 级适配，`env_key` 幂等 |
| REQ-SCFG-007 | 防循环、定时与手工同步覆盖 | P1 | T-023/T-025/T-026/T-027/T-028/T-029 | 全覆盖 | 复用 SyncContext/SyncScanJob//sync/* |
| REQ-SCFG-008 | 生效状态热刷新 | P2 | T-012/T-013/T-030/T-031/T-032/T-033 | 全覆盖 | 4 键白名单 + 判定 3 条件 + 失败保留 |
| REQ-SCFG-009 | 管理页三态展示与敏感只读 | P3 | T-008/T-009/T-012/T-034/T-035/T-036/T-037 | 全覆盖 | 三态响应 + toSafeVO + 只读控件 |
| REQ-SCFG-010 | `llm_channel` 密钥真相源边界 | P0 | T-008/T-011/T-021 | 全覆盖 | 与 002 同期上线，零触碰 + 零引用 |

### 61 条 EARS 逐条映射

| EARS 编号 | 覆盖任务 | 覆盖状态 | 备注（design 落点） |
|---|---|---|---|
| EARS-SCFG-001-01 | T-006/T-007 | 全覆盖 | §2.2/§3.1 唯一受理 |
| EARS-SCFG-001-02 | T-014~T-020/T-021 | 全覆盖 | §3.8 收敛判据、G1 |
| EARS-SCFG-001-03 | T-006 | 全覆盖 | §3.1.2 四环节顺序 |
| EARS-SCFG-001-04 | T-007 | 全覆盖 | §7.4 审计 |
| EARS-SCFG-001-05 | T-005/T-006/T-034 | 全覆盖 | §3.1.1 Result、§5.5 |
| EARS-SCFG-002-01 | T-007/T-009 | 全覆盖 | §2.3/§3.1.3、S5 |
| EARS-SCFG-002-02 | T-008/T-023/T-035 | 全覆盖 | D3、S6/S7、G3 |
| EARS-SCFG-002-03 | T-023 | 全覆盖 | S7 跳过掩码回写 |
| EARS-SCFG-002-04 | T-008/T-014~T-016 | 全覆盖 | S1、§3.8 全入口转发 |
| EARS-SCFG-002-05 | T-008/T-010 | 全覆盖 | D3 单点、G10 |
| EARS-SCFG-002-06 | T-035/T-036 | 全覆盖 | §5.5 editable=false |
| EARS-SCFG-003-01 | T-012 | 全覆盖 | §4.2 三态列、§3.6 |
| EARS-SCFG-003-02 | T-012 | 全覆盖 | §3.6 declared→pending_restart |
| EARS-SCFG-003-03 | T-007/T-012 | 全覆盖 | §3.1.3/§3.6 刷新后更新 |
| EARS-SCFG-003-04 | T-012/T-034/T-036 | 全覆盖 | §3.6/§5.5 待重启文案 |
| EARS-SCFG-003-05 | T-032 | 全覆盖 | §3.6 reload 成功清标记 |
| EARS-SCFG-003-06 | T-012/T-013 | 全覆盖 | §2.2、K1/G5 禁时间戳推断 |
| EARS-SCFG-004-01 | T-014~T-018 | 全覆盖 | §3.8 全入口转 Gateway |
| EARS-SCFG-004-02 | T-014~T-018 | 全覆盖 | §3.8 映射表 9 项 |
| EARS-SCFG-004-03 | T-017 | 全覆盖 | D2 规则 1/2、G4 |
| EARS-SCFG-004-04 | T-017 | 全覆盖 | D2 规则 4 禁全量覆盖 |
| EARS-SCFG-004-05 | T-023 | 全覆盖 | §3.2.2 幂等投影 |
| EARS-SCFG-004-06 | T-008/T-014~T-017 | 全覆盖 | S1、§3.1.2 |
| EARS-SCFG-005-01 | T-019 | 全覆盖 | §3.1.1 writeBatch、§8.3 |
| EARS-SCFG-005-02 | T-004/T-019 | 全覆盖 | §3.5 writeEnvKeyValues 一次提交 |
| EARS-SCFG-005-03 | T-004/T-019 | 全覆盖 | §8.3 写互斥与合并 |
| EARS-SCFG-005-04 | T-004 | 全覆盖 | §3.5 唯一 tmp、K2 |
| EARS-SCFG-005-05 | T-019 | 全覆盖 | §8.2 REL-3 回滚 |
| EARS-SCFG-005-06 | T-006/T-019 | 全覆盖 | §3.1.2 批量与单条共用环节 |
| EARS-SCFG-006-01 | T-025 | 全覆盖 | §3.4 注册进 SyncManager |
| EARS-SCFG-006-02 | T-025/T-027/T-028 | 全覆盖 | §3.4 三路径覆盖 |
| EARS-SCFG-006-03 | T-022/T-023 | 全覆盖 | §3.2.1 key 级适配 |
| EARS-SCFG-006-04 | T-022/T-024 | 全覆盖 | D4 env_key 幂等+唯一索引 |
| EARS-SCFG-006-05 | T-024 | 全覆盖 | §3.3 AOP 认 ConfigDAO/ConfigPO |
| EARS-SCFG-006-06 | T-024 | 全覆盖 | §3.3 识别失败日志 |
| EARS-SCFG-006-07 | T-018/T-025 | 全覆盖 | §3.2.5 旧链路退役 |
| EARS-SCFG-006-08 | T-018/T-025 | 全覆盖 | E7 删独立 spawn |
| EARS-SCFG-007-01 | T-026 | 全覆盖 | R3/§3.2.4 防循环 |
| EARS-SCFG-007-02 | T-026 | 全覆盖 | G6 零递归 |
| EARS-SCFG-007-03 | T-027 | 全覆盖 | R5 SyncScanJob 统一覆盖 |
| EARS-SCFG-007-04 | T-025/T-027 | 全覆盖 | §3.4 handler 列表含 config |
| EARS-SCFG-007-05 | T-028 | 全覆盖 | §5.3 /sync/* 扩展 |
| EARS-SCFG-007-06 | T-028 | 全覆盖 | §5.3 返回 SyncResult/Status |
| EARS-SCFG-007-07 | T-023/T-026 | 全覆盖 | S7/§3.2.4 不绕过约束 |
| EARS-SCFG-008-01 | T-030/T-031 | 全覆盖 | D1 白名单+§3.6 reload |
| EARS-SCFG-008-02 | T-032 | 全覆盖 | §3.6 effective=declared |
| EARS-SCFG-008-03 | T-031 | 全覆盖 | S7+D1 真值只从声明层 |
| EARS-SCFG-008-04 | T-032 | 全覆盖 | §3.6 失败保留 |
| EARS-SCFG-008-05 | T-030/T-032 | 全覆盖 | D1 黑名单维持待重启 |
| EARS-SCFG-008-06 | T-030/T-031 | 全覆盖 | §2.1 不改键语义 |
| EARS-SCFG-009-01 | T-034/T-036 | 全覆盖 | §5.5 三态响应 |
| EARS-SCFG-009-02 | T-034/T-036 | 全覆盖 | §5.5 待重启文案 |
| EARS-SCFG-009-03 | T-035/T-036 | 全覆盖 | §5.5 editable=false |
| EARS-SCFG-009-04 | T-035 | 全覆盖 | S8+G3 禁掩码回传 |
| EARS-SCFG-009-05 | T-035/T-037 | 全覆盖 | S8 toSafeVO 无明文 |
| EARS-SCFG-009-06 | T-034/T-036 | 全覆盖 | §5.5 展示源于投影 |
| EARS-SCFG-010-01 | T-011 | 全覆盖 | §7.2 llm_channel 地位不动 |
| EARS-SCFG-010-02 | T-011/T-021 | 全覆盖 | S10、G8 零触碰 |
| EARS-SCFG-010-03 | T-008/T-011 | 全覆盖 | D3+§7.2 按配置敏感值处理 |
| EARS-SCFG-010-04 | T-011 | 全覆盖 | §7.2 专用解析路径 |
| EARS-SCFG-010-05 | T-011 | 全覆盖 | §2.3/§7.2 两类边界区分 |

**覆盖结论**：10 条 REQ-SCFG 全部全覆盖；61 条 EARS 验收条件逐条映射、全覆盖，无部分覆盖、无未覆盖、无游离任务。其中出口闸口任务（T-021/T-029/T-033/T-037）与全局收口任务（T-038/T-039）承接 DFX 与终验约束，不直接映射功能 EARS，但均落在 REQ 汇总的验证环节内，不属于游离任务。

---

## 验收检查清单（终验）

- [ ] 全部 spec 功能需求有对应实现并通过其验收条件：10 条 REQ-SCFG-001~010 全覆盖，61 条 EARS 逐条通过。
- [ ] DFX 约束（PERF-1~5 / REL-1~6 / SEC-1~5 / MNT-1~5 / CMP-1~6）已逐条验证或标注豁免（豁免见 T-038；K11 不豁免，已由 T-011/T-018 在 P0 修复）。
- [ ] 复用项未被重新实现：`SyncManager`/`SyncHandler`/`SyncContext`/`SyncInterceptor`/`SyncScanJob`/`/sync/*`/`EnvFileService`/`ConfigValidator`/`ConfigPO.envKey`/`llm_channel` 专用路径均复用（design §1.1），未新造第三套同步引擎（G7）。
- [ ] 敏感值底线：config 表敏感明文出现次数=0（G2），`.env` 掩码出现次数=0（G3），`llm_channel` 触碰次数=0（G8），敏感判定定义点=1（G10/MNT-2，掩码统一为 `***`，无 `******`/`abcd****wxyz`）；审计表纳入 SEC-1/REL-1 范围：写敏感键后 `operate_log.params` 真值出现次数=0（含 `/config/batch`、`/config/import`）、`sync_log.message`/`error_detail` 真值出现次数=0（6 处 `${value}` 已脱敏），`status` 统一 `failed`、历史 `'error'` 兼容可查，脱敏复用 `SensitiveKeyRule` 单点。
- [ ] 审计可追溯：按 `source_path=env_key` 可在 `sync_log` 检索到本次写入的操作人与结果（`creator` 用户入口为 UUID、PC/启动/定时为 NULL，非 UUID 字符串出现次数=0）；历史 `operate_log` 数据处置已拍板选 **A（零删改）**并留档（审计完整性 vs 密钥泄漏的权衡由人工拍板决定，AI 未擅自删除/归档）。
- [ ] 入口收敛：design §3.8 的 10 类入口全部有承接——非空 `env_key` 的写入入口经 Gateway、旁路数=0（G1/MNT-1），第 10 类"审计中间件请求体持久化"按 T-011/T-038 脱敏（`operate_log.params` 真值出现次数=0）；`env_key` 为 NULL 的存量 UI 配置项保留表内 CRUD；PC env-generator 未声明键丢失数=0（G4），新增 HTTP 端点数=0、跨语言敏感清单数=0。
- [ ] 三态与生效状态：`declared_value`/`effective_value`/`pending_restart` 可独立查询；`DateTime.now()` 参与状态判定次数=0（G5）；`TriggerSource.Startup` 后**进入 handler 的键（有变更键）** `effective_value=declared_value`、`pending_restart=false`；全量覆盖由 `reconcileStartup()` 承担；`reconcileStartup()` 全量对账覆盖指纹未变存量键（含敏感键）、与异步 `syncAll(Startup)` 串行化，重启后 `pending_restart=true` 的存量键数=0，且**连续两次重启后仍为 0**（防竞态偶发），`reconcileStartup()` 实现在 T-012（P0）、T-018 仅调用，`SyncManager` 零改动/CMP-3 零回归；4 白名单键不重启生效（`CHANNEL_PROBE_INTERVAL_SEC`/`CHANNEL_PROBE_FAIL_THRESHOLD`/`CHANNEL_PROBE_FAIL_WINDOW_SEC`/`CHANNEL_PROBE_HISTORY_THROTTLE_SEC`），失败保留待测重启。
- [ ] DB 变更合规：增量脚本幂等、`DROP`/`CREATE TABLE` 次数=0（G9）；8 列 `ADD COLUMN IF NOT EXISTS`（**不新增 `operator_id`/审计表**）+ 敏感回填两步（①按 12 关键词标敏感 → ② `CASE WHEN is_sensitive THEN '***' ELSE value END` 洗三列，顺序不可颠倒）+ 执行后核查 SQL（12 关键词命中但 `is_sensitive IS NOT TRUE` 清单人工确认）+ 既有 `idx_config_env_key` 确认（不新建/重建唯一索引）；`write_source='manual_file'` 与 `ManualFileEdit.toDbValue()` 对齐；`last_synced_at` 语义不变；`loaddbinfo → crudgen/plugingen → crudweb` 已执行；权限已由 `config_permissions.sql` 登记，只需核对、无需新增。
- [ ] 编译 / 类型检查 / lint 通过（人工确认）：四个出口闸口均已回传人工独立 cmd 编译日志，AI 未运行 `cjpm build`（G12）。
- [ ] 既有回归：agents/agent_skills 同步零回归（CMP-3）；老 CLI 命令兼容（CMP-5）；存量行展示不报错（CMP-6）。
- [ ] 调试打印清理：26 处 `[STARTUP-DIAG]`（`main.cj` 20 处 + `ConfigSyncHandler.cj` 6 处）残留数=0（G11/MNT-3）；`config.cj:54`/`skill_cli.cj:32` 日志明文次数=0；死代码路径数=0（MNT-4，含第二套同步 `syncFromEnvFile()`）。
- [ ] spec / design / tasks 三份文档与最终实现一致（无漂移）：需求编号、分期、D1~D5 决策、61 条 EARS 映射一致（T-039）。
- [ ] 本文无任何占位符残留，任务总数 39 条（≤40），无游离任务。

---

## 修订记录 / 多轮迭代

| 日期 | 轮次 | 触发来源 | 改动文件清单 | 验证结果 |
|---|---|---|---|---|
| 2026-11-30 | 1（初始版本） | SDD 文档步（task 子 agent 派单） | `specs/system-config-sync-v1/tasks.md`（新建） | 基于 `_brief.md`/`spec.md`/`design.md` 建立首版任务分解：准备 4 + P0 17 + P1 8 + P2 4 + P3 4 + 全局收口 2 共 39 条；10 条 REQ、61 条 EARS 全覆盖映射；依赖 DAG 与验收清单齐备。待人工编码步执行并回传编译日志。 |
| 2026-11-30 | 2（v1.1） | 第三方复核 review.md + 主 agent 决策表 | `specs/system-config-sync-v1/tasks.md`（仅修订本文件） | 按 R1~R6 与决策表修订：T-001 降为一次性确认查询留档、T-002 改 8 列+敏感洗 `***` 回填+既有索引确认并补软删键复活路径、T-003 权限无需新增；T-012/T-023/T-032 增启动对账；T-016/T-022 处理 `SyncResult` 重命名与 CLI 适配；T-023/T-025/T-029 写死 Deleted 方案 A；T-030/T-031/T-033 补探活每轮取值与 `reloadChannelProbeSettings()`；T-009/T-010/T-011/T-014/T-017/T-018/T-035 完成入口分支、第二套同步/掩码清理、PC 本地 merge 与 26 处日志清单；头部删除 design 写死行数、修订记录新增本行。T-001~T-039 编号与任务总数 39 不变，10 条 REQ / 61 条 EARS 追踪矩阵不变，无占位符残留。 |
| 2026-11-30 | 3（v1.2） | 第三方复核 review.md 第九/十节 + 主 agent v1.2 决策表 | `specs/system-config-sync-v1/tasks.md`（仅修订本文件） | 按 N1/N2/N3/N4/N5/N8 修订：N1 在 T-012/T-023 增 `reconcileStartup()` 全量对账（覆盖指纹未变存量键、与 syncFromFileSystem 的 Startup 分支互补），并在 T-012/T-018/T-023/T-029 的步骤与验收写死"与异步 `syncAll(Startup)` 串行化/在其全部投影完成后执行"的竞态约束（保持 SyncManager 零改动、CMP-3 零回归）；N2 撤回扩表：T-002/T-003 维持 8 列不新增 `operator_id`/审计表、权限无需新增，T-006/T-007 改 `operatorId` 为写 `sync_log.creator`（用户 UUID，PC/启动/定时 NULL）、验收改为按 `source_path=env_key` 可检索操作人与结果，并补三处既有缺陷修复（`createLog` 增 `creator: Option<String>`、接入调用点、`status` 统一 `failed` 且历史 `error` 兼容），T-007 补 6 处 `ConfigValidator` `${value}` 脱敏；N3 T-005 增 `WriteSource.toDbValue()` 全 9 值小写映射（含 `sync_job`）与 `sync_log.sync_source` 对照及逐值入口标注，T-002/T-007 回填与写入统一走 `toDbValue()`；N4 T-002 回填拆两步（①标敏感 ②洗三列）+ 执行后核查 SQL；N5 T-001 改"唯一索引已确认存在，无需新增/重建"；N8 T-011/T-038 增审计中间件 `_body` 脱敏（A+B 组合、复用 `SensitiveKeyRule`）、历史 `operate_log` 数据清理标注"待人工决策"、SEC-1/REL-1/MNT-1 范围含审计表，T-021 增审计表真值扫描、T-039 增第 10 类入口核对；终验清单与 REQ-004 备注同步。版本标记升 v1.2、输入依据对齐 design v1.2（S1~S11/K1~K13）。T-001~T-039 编号与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 仍 8 列，用户三条硬约束与 v1.1 取定不变，无占位符残留。 |
| 2026-11-30 | 4（v1.3） | 第三方复核 review.md 第十一节 + 主 agent v1.3 决策表 | `specs/system-config-sync-v1/tasks.md`（仅修订本文件） | 按 N9/N10 修订：N9 阶段纠偏——`reconcileStartup()` 方法实现并入 T-012（P0），T-012 同时建立 `ConfigSyncHandler.cj` 最小类骨架（只含该静态方法与必要构造），依据为 `ConfigSyncHandler` 原定 T-022（P1）才建、类骨架不提前则 T-018（P0）调用时类不存在、P0 编译必失败；T-018 改为"方法实现在 T-012/P0，本任务仅调用"并保留串行化约束；T-023 删除实现声明、改为引用 T-012 方法且只保留 handler 级 Startup 分支；T-022 补"骨架由 T-012（P0）建立、本任务补全为完整 `SyncHandler`（4 个契约方法）"；P0/P1 分期表与依赖 DAG 的 T-012/T-021/T-023 描述同步对齐；T-021 步骤/验收补 N1 判据"启动完成后 `pending_restart=true AND env_key IS NOT NULL` 行数=0，且连续两次重启后仍为 0"；全文清除 2 处旧时序措辞、统一为"不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行"；T-012/T-018/T-021/T-023/T-029 及终验清单的 N1 判据补"连续两次重启后仍为 0"（防竞态偶发）。N10——T-011 内部分为 A 块（`llm_channel` 边界门 / REQ-010，原步骤 1~6）与 B 块（N8 审计中间件脱敏 + 历史排查，原步骤 7~8），步骤/产出物/验收/风险按 A/B 标注分组并注明"改中间件是否重跑通道边界用例：否；反之亦然"，两块可独立勾选、独立声明完成度，不新增任务编号。版本标记升 v1.3、输入依据补 review.md 第十一节 N9/N10 并对齐 design.md v1.3。T-001~T-039 编号与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 仍 8 列，历史 `operate_log` 数据仍"待人工决策"，用户三条硬约束与 v1.1/v1.2 取定不变，无占位符残留。 （**v1.4 更正**：'最小类骨架'前提与源码不符——`ConfigSyncHandler` 类早已存在，详见 v1.4 行） |
| 2026-11-30 | 5（v1.4） | 第三方复核 review.md 第十二节 + 主 agent v1.4 决策表 | `specs/system-config-sync-v1/tasks.md`（仅修订本文件） | 按 N12/N13/N14 修订：**N12 事实更正**——`ConfigSyncHandler` 类现网已存在（`ConfigSyncHandler.cj:33`，含 `startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()`/`resolveConflict()`/`isSensitiveKey()` 等既有成员），v1.3 的"该类原定 T-022（P1）才建、若不提前建最小骨架则 T-018（P0）调用时类不存在、P0 编译必失败"前提与源码不符，本轮删除该错误论据并把"建立最小类骨架"改为"在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`"：T-012 总览行产出物、依赖 DAG 行、T-012 步骤 8、产出物四处落点同步改写，并明确本任务**不得替换、重建或裁剪该类既有成员**（T-010 删私有 `isSensitiveKey`、T-018 清理该类 6 处 `[STARTUP-DIAG]` 并移除 `startupSync()` 调用链，均在该既有类上操作）；T-022 步骤 1 改为"在既有类上补全契约（N9/v1.3，v1.4 更正）：不新建、不替换该类，在既有类上声明 `public class ConfigSyncHandler <: SyncHandler` 并补全 8 个成员（4 prop + 4 func），不得删除或裁剪 T-010/T-018 已改造的既有成员"，步骤 2 措辞相应改为"在既有类的基础上实现/补齐 8 个成员"；阶段结论本身不变（方法实现 = P0 / T-012、调用 = P0 / T-018 步骤 6、完整 `SyncHandler` 契约 = P1 / T-022），DDL 仍 8 列、分期与任务编号不变。**N13 措辞限定**——凡指 handler 内 `syncFromFileSystem` 的 Startup 分支（只在 handler 被调用即有变更键时生效）的"所有键/全部键"，一律改为"进入 handler 的键（即有变更键）"：T-012 步骤 7、T-012 验收、T-023 验收、T-032 步骤 6、终验清单"三态与生效状态"条五处落点同步收窄，并注明指纹未变存量键由 `reconcileStartup()` 全量覆盖，二者互补关系保持可辨。**N14 标题一致性**——T-012 详情标题补全为"三态列接入投影 + 状态机单向流转 + `reconcileStartup()` 实现"，与任务总览行一致。版本标记升 v1.4、输入依据补 review.md 第十二节 N12/N13/N14 并对齐 design.md v1.4。T-001~T-039 编号与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 仍 8 列，历史 `operate_log` 数据仍"待人工决策"，用户三条硬约束与 v1.1/v1.2/v1.3 取定不变，阶段归属与串行化口径不变，无占位符残留。 |

| 2026-12-02 | 6（v1.5） | 用户拍板「历史 `operate_log` 选 A 不动」+ 上一轮自动化测试暴露 3 个真缺陷 | `specs/system-config-sync-v1/operate-log-history-cleanup.md`（§3.2 决策记录回填 + 文首状态 + §3/§4 留档改写）、`specs/system-config-sync-v1/tasks.md`（本文件：T-011 B 块验收、T-021 总览行/验收、T-038 验收、终验清单「审计可追溯」条） | ①`operate_log` 历史处置**已闭环**：选 A（零删改、不删除/不掩码/不归档），决策记录写入 `operate-log-history-cleanup.md` §3.2（含遗留风险声明），T-021 该判据由"待人工决策"改为"已拍板"，不再阻塞；T-011 B 块的"新增写入明文次数=0"口径**不放宽**。②上一轮自动化测试的 3 个真缺陷（errno 未映射 HTTP 状态码 / 失败写入 `sync_log` 无留痕 / `/config/key/:key` 缺空值守卫）按业界最佳实践修复，修复结论回填 `test-report.md` §18.3。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |

| 2026-12-02 | 7（v1.6） | 上一轮自动化暴露的 3 个真缺陷（缺陷 A errno 未映射 HTTP 状态码 / 缺陷 B 失败写入 `sync_log` 无留痕 / 缺陷 C `/config/key/:key` 缺空值守卫）按业界最佳实践修复 + 用户选择「先不编译，先做文档回填与快照同步」 | `src/app/core/response/APIResponse.cj`、`src/app/services/uctoo/ConfigWriteValueGuard.cj`（新建）、`src/app/services/uctoo/ConfigWriteGateway.cj`、`src/app/services/uctoo/ConfigService.cj`、`src/app/controllers/uctoo/config/ConfigController.cj`、`apps/web-admin/src/views/database/uctoo/config/components/config-table.vue`、`specs/system-config-sync-v1/test-cases.md`（§6 加指向 + 新增 §7）、`specs/system-config-sync-v1/test-report.md`（新增 §19、§18.6 第 4 条改为已闭环） | ①**缺陷 A**：`APIResult` 增**带默认值的可选字段** `errno: ?String`（纯增量：既有 3 个 init 重载、无扩展、无 JSON 序列化，4577 处引用零影响）→ Service 失败时同时填 `errno`（结构化）与 `reason`（保留「错误码: 原因」文本以兼容 CLI 打印）→ Controller 新增 `configErrnoStatus()`（40001→400 / 40301→403 / 40901→409，其余兜底 500 不猜语义）与 `respondConfigError()`（无 errno 时走调用方兜底，保证 R-4 改绑等业务拒绝行为不变），改造 8 处失败出口；前端 7 处 catch 补 `errmsg` 兜底（否则 400 分支下 `interceptor.ts` 把 `data.message` 置 undefined ⇒ 显示「未知错误」）。②**缺陷 B**：Gateway 新增 `failWithAudit()`，`write()` 8 处早退、`writeBatch()` 整批拒绝与逐项、`unset()` 5 处早退全部写 `status='failed'` + `error_detail`；批量成功路径补写逐项审计；脱敏三条保证（`error_detail` 只由固定文案 + 键名构成、creator 经 `uuidRegex` 归一非 UUID 降 NULL、审计写失败被 try/catch 吞掉不阻塞主流程）。③**缺陷 C**：新建 `ConfigWriteValueGuard.cj` 把空值判定抽成**唯一判定点** `rejectEmptyConfigValue(incoming, stored)`，Gateway 环节①（`.env` 声明值口径）与 Service 直调路径（`config` 表展示值口径）共用 ⇒ 两条入口口径必然一致；保留「本来无值 ⇒ 只改元数据不动 `.env`」原行为；读表失败降级为空串不堵死写入。④**验证状态**：代码修改完成 + 逐条静态自检通过（类型签名同构核对、`sqlBind` 同包可达、同名符号无冲突、失败文案无真值泄漏、`err_str` 取值范围确认、`creator` 归一确认），但**未编译、未跑用例回归** —— `build_watcher.py` 进程未运行（`watcher.log` 末次动作停在 2026-12-01 22:43），`cjpm` 按红线只能由沙箱外 watcher 触发。复测清单见 `test-cases.md` §7.3。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |

| 2026-12-02 | 8（v1.7） | 用户人工编译 + 启动 runtime（20:07 编译 / 20:17:45 启动 pid 8784）后要求复测三个缺陷 | `specs/system-config-sync-v1/test-report.md`（§19.5 改「已编译已回归」、§19.6 补实测对照、新增 §20 第 4 缺陷）、`specs/system-config-sync-v1/test-cases.md`（§7 全部更新）、`specs/system-config-sync-v1/tasks.md`（本文件：T-037/T-038 状态 + 本行）、`apps/agentskills-runtime/scripts/tc/tc_runner.py`（TC-D5 自建 editable=false 前置 + 原值未变断言）、`apps/agentskills-runtime/scripts/tc/tc_runner_ext.py`（EX-21② 同上）、`apps/agentskills-runtime/scripts/tc/README.md`（结果与前置说明） | ①**三个缺陷全部修复并实测通过**：基础执行器 **24 PASS / 1 FAIL / 0 SKIP**（唯一 FAIL 为允许降级的 TC-C4）、扩展执行器 **18 PASS / 0 FAIL / 3 SKIP**（3 SKIP 为 PERF，采样时 CPU 93~98% 满载）—— 上一轮的 3 个失败（TC-D4、EX-01、EX-21）**全部转绿**；EX-04 实测 `status=failed`+`error_detail` 非空无真值+`creator=505cf909-…` 非空；EX-20 实测管理页与 key 直调**两条路径均 HTTP=400 + CONFIG_VALUE_EMPTY**、`.env` 原值均不变。②**收尾核查与基线完全一致**：`config` 表 `TC%`=0、存量 66、全表 83、存量 pending_restart=0、`.env` `TC_` 键 0、非测试键 59、`CHANNEL_PROBE_INTERVAL_SEC`=3600；清理 DELETE 82 行表数据 + 82 个 `.env` 键。③**补齐一处用例覆盖盲区**：TC-D5/EX-21② 原恒判「不适用」（库中 `editable=false` 行数为 0 ⇒ 40901 映射路径从未真正执行），改为在缺前置时自建 `TC_` 测试键并置 `editable=false`，并追加「原值未变」断言 ⇒ TC-D5 由 SKIP 转 PASS、EX-21 三条映射全覆盖。④**顺带发现第 4 个既有缺陷（非本轮引入）**：f_orm `toMap()`（`libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:966`）按列 `typeName` 分派取值，驱动把可空的 `config.last_sync_at`（timestamptz）标成非空类型 ⇒ 值 NULL 时 `get<DateTime>()` 抛异常 ⇒ `mapList()` 全批失败 ⇒ `/sync/summary` 的 config 块恒为 `{synced:0,pending:0,failed:0,total:0}`（库侧实为 66 行全 synced）、`/sync/status/config` 对 7 个 `last_sync_at IS NULL` 的键返回 404；定性为既有缺陷（修复前日志 `agentskills-runtime-20261202-134928.log` 里 `getConfigSummary failed` 已有 5 次），**不影响本轮三个缺陷的验证结论**，修复方案 A/B/C 见 `test-report.md` §20.3，**待拍板**；另记 TC-B4 判据偏松（对 `config.total=0` 属假阴性）需补断言。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |

| 2026-12-02 | 9（v1.8） | 用户拍板第 4 个缺陷走**方案 A**（调用侧 SQL 兜底），要求先改 `ConfigSyncStatus` 两条 SQL | `src/app/services/sync/status/ConfigSyncStatus.cj`（两条 SQL + `asInt32`/`saturateToInt32`）、`apps/agentskills-runtime/scripts/tc/tc_runner.py`（TC-B4 判据补强）、`specs/system-config-sync-v1/test-report.md`（§20.3 改「已实施」、新增 §20.4 实施记录 / §20.5 复测清单 / §20.6 遗留事项）、`specs/system-config-sync-v1/tasks.md`（本文件：T-038 状态 + 本行） | ①**根因再挖深一层**（比 §20.2 更精确）：pgsql 驱动的 `ColumnInfo.typeName` 由 `cangjieTypeName(oid)`（`libs/pgsql-driver/src/value.cj:118`）产生，**只按列 OID 查表、完全不带可空信息**（`ColumnInfo.nullable` 恒 `true`，同文件 `:108`）⇒ `timestamptz`(OID 1184) 一律报 `"DateTime"` ⇒ f_orm `toMap()` 走**会抛**的 `get<DateTime>()` 而非 `getOrNull<DateTime>()` ⇒ 该列值为 NULL 即抛；`mapList()` 逐行 `toMap()` ⇒ **一行坏则整批抛**。这也解释了原代码为何已给 `sync_status`/`declared_value`/`effective_value`/`is_sensitive` 加 `coalesce`——**前人踩过同一坑，唯独漏了 `last_sync_at` 与 `pending_restart`**。②**实施**：`getConfigStatus()` 的 SQL 补 `pending_restart`/`env_key` 的 `coalesce`，`last_sync_at` 改 `coalesce(last_sync_at,'epoch'::timestamptz)` + 新增 `(last_sync_at is null) as last_sync_at_absent` 标记列，仓颉侧仅在标记为假时赋值 `lastSyncAt` ⇒「本来就没有」还原为 `None`、对外语义不变；`getConfigSummary()` 整条重写为**单行聚合**（`count(*)::int` + 4 个 `count(*) filter (where coalesce(sync_status,'pending')=...)::int` + `coalesce(max(last_sync_at),'epoch'::timestamptz)` + `(max(last_sync_at) is null)`），仓颉侧循环分桶改为直读聚合结果；新增 `asInt32()`（`count(*)::int` 走 PG `integer`/OID 23 ⇒ 驱动报 `"Int32"`）与 `saturateToInt32()`（`Int64→Int32` 饱和窄化，避免溢出抛异常拖垮 `/sync/summary`）。③**为何汇总要改单行聚合而非只加 coalesce**：原实现「取 66 行 + 仓颉侧循环」会**放大 `mapList()` 的「一行坏全批抛」效应**（1 行 NULL ⇒ 66 行全废、`total=0`），改单行聚合后只回一行、NULL 不再影响其他行，内存搬运由 O(行数) 降为 O(1)。④**SQL 层实测（编译前已在真实库验证）**：新汇总 SQL 返回 `66|66|0|0|0|2026-12-02 20:39:25+08|f`（total=66、synced=66）；新单键 SQL 对 `last_sync_at IS NULL` 的 `TOKLENS_API_KEY` 返回 `…|1970-01-01 08:00:00+08|t`（epoch 哨兵 + absent=t ⇒ 还原为 None）；列类型链逐段核实 `integer`(23)→`"Int32"`、`timestamptz`(1184)→`"DateTime"`、`boolean`(16)→`"Bool"`；键名核对 15 个读取键 ↔ 15 个 SQL 别名完全对齐。⑤**顺带排查**：库内有 **17 行 `env_key IS NULL`**（历史遗留无键配置行）⇒ 单键 SQL 的 `env_key` 也补 `coalesce`（虽被 WHERE 排除仍按同一原则兜底）；`src/` 下全部 5 处 `mapList()` 调用已排查，`ConfigWriteMetadata`/`ConfigWriteValueGuard`/`ConfigProjectionWriter` 的 SELECT 列均已 `coalesce`（安全），`CompanyDAO.findOrgMembers` 的 `u.nickname` 在 `uctoo_user` 表中不存在（独立既有问题，本轮不处理）。⑥**验证状态**：**代码已落地，未编译未回归** —— `build_watcher.py` 进程不在运行（`watcher.log` 末次动作停在 2026-12-01 22:43），`cjpm` 按红线只能由用户在机器上编译；复测清单见 `test-report.md` §20.5。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |
| 2026-12-03 | 10（v1.9） | 用户人工编译完成（2026-12-02 23:07，`target/release/bin/magic.app.exe` mtime 23:07 > 源码改动 21:48）并于 23:24 启动 runtime（新 pid 20668，旧 pid 8784 已停），要求复测 | `specs/system-config-sync-v1/test-report.md`（§20.4.5 改「已编译·已回归」、**新增 §20.7 复测实测结果**）、`specs/system-config-sync-v1/test-cases.md`（§7.2 T-038 行备注改为实测结论）、`specs/system-config-sync-v1/tasks.md`（本文件：T-038 总览行状态与备注、修订记录新增本行） | 第 4 缺陷（A 方案）**实测通过**：`/sync/summary` 的 `config.total` 0→**66**、`config.synced` 0→**66**（库内实际 66，一致）；`/sync/status/config` 对三个 `last_sync_at IS NULL` 的键（`TOKLENS_API_KEY`/`UCTOO_API_SKILL_DIR`/`FIRECRAWL_DEFAULT_LIMIT`）由 **404→200** 且 `lastSyncAt` 字段不出现，非 NULL 对照键 `CHANNEL_PROBE_INTERVAL_SEC` 仍 200 且 `lastSyncAt` 有值（无回归）；服务端日志 `getConfigSummary failed`/`getConfigStatus failed` 各 **0 次**（全日志 error/exception 0 命中）；基础回归 **24 PASS/1 FAIL/0 SKIP**（唯一 FAIL 仍是 §17.5 允许降级的 TC-C4，无新增失败）、扩展回归 **18 PASS/0 FAIL/3 SKIP**（3 SKIP 仍为 PERF 组环境阻塞）；收尾基线 10 项全一致（`config` TC%=0、存量 66、全表 83、`pending_restart=true`=0、软删=0、`env_key IS NULL`=17、`.env` TC_=0、`.env` 非测试键=59、探活键 3600/7200），清理动作 = `DELETE 82` 行 config 测试行 + `.env` 回滚到测试前基线（回滚前核对差异 100% 为新增 `TC_*`、非 TC_ 差异 0）。TC-B4 判据补强后**修复前如实 FAIL、修复后 PASS**，该用例自此具备真实回归价值。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |
| 2026-12-03 | 11（v1.10） | 用户要求为 **C 方案（治本改 f_orm `toMap()`）**产出可提交给上游 fountain 的完整提案文档，以了解上游作者的考虑 | `specs/system-config-sync-v1/f_orm-null-value-proposal.md`（**新建**，对外技术提案）、`specs/system-config-sync-v1/test-report.md`（§20.6 遗留事项「C 方案」行补立项状态与文档指向） | 提案文档已产出，**结论全部以代码坐标为据**（14 条证据索引 E1~E14）：① 根因三层拆解——协议事实（PG RowDescription 不含列级可空约束、DataRow 含行级 NULL 位图）→ 驱动层（`cangjieTypeName(oid)` 只按 OID 映射、报 JDBC 风格非可空变体名；`ColumnInfo.nullable` 因协议限制恒 `true`；但**驱动取值层完全正确、清白**）→ f_orm 层（`toMap()` 按 `typeName` 字符串选 `get`/`getOrNull`，误判非空即调会抛的 `get<T>()`；`mapList()` 逐行转换 ⇒ 一行坏整批抛）；② 证伪「现有 `SqlNullable*`/`Option<T>` 分支可救」——该分支在全仓**只出现在 `toMap()` 里**，真实驱动一律报 JDBC 风格名 ⇒ 事实上的死分支；且 `ColumnInfo.nullable` 被 f_orm 完全忽略（唯一读 `.nullable` 的 `QueryMapper.cj:85` 读的是 PO 映射元数据 `DataType.nullable`）；③ 证伪「缺测试是偶然」——`mapList`/`toMap` 在 f_orm 全部测试中**命中数 0**；④ 揭示 f_orm 内部**两套不一致的 NULL 语义**（PO 路径安全 vs 原生 SQL 路径整批作废）；⑤ 5 个候选方案 C-1~C-5，推荐 **C-1（`toMap()` 改 NULL 安全：裸值+`None`，向后兼容）+ C-2（`mapList()` 逐行容错）** 为 P0、**C-3（驱动侧把 `ColumnInfo.nullable` 做实）** 为 P1，并附伪补丁与 `f_mockdb` 免数据库回归用例建议；⑥ **8 个待问上游作者的问题**（typeName 契约是否成文 / `nullable` 定位 / 列级不可得故须行级判定是否被接受 / 是否计划把 map 值改为 `Option<T>` / fail-fast 是否有意 / 未知 typeName 直接抛是否合适 / 走 issue 还是直接 PR / 测试覆盖为 0 是否有意留白）。已在线核对**上游 master（2026-12-03）** `toMap()` 的 `DateTime`/`SqlNullableTimestamp` 两分支**逐字未变** ⇒ 问题在上游当前状态同样成立（非 vendored 快照过时导致）。本文含内部标识，**不随开源快照仓发布**。任务编号 T-001~T-039 与任务总数 39 不变，10 条 REQ / 61 条 EARS 矩阵不变，DDL 不变。 |

> 后续每轮修复/复核按"日期 | 轮次 | 触发来源 | 改动文件清单 | 验证结果"格式追加，并注明 P0/P1/P2 问题表与防回归锚点。
