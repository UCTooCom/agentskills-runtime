# SDD 派单上下文包 — system-config-sync-v1

> 本文件是主 agent 派单用的事实底稿，不是六步阶段产物。四个子 agent 以此为准，禁止凭印象改写事实。

## 工程元信息

- feature_name: `system-config-sync-v1`
- 中文题名: 系统配置单一真相源与分层投影（`.env` ↔ `config` 表同步治理）
- 需求编号前缀: `REQ-SCFG`（如 `REQ-SCFG-001`）
- 输出目录: `D:\UCT\projects\uctoo\apps\agentskills-runtime\specs\system-config-sync-v1\`
- 日期: 2026-11-30
- 阶段范围: research / spec / design / tasks（本次只做文档步，不编码、不测试）

## 用户已拍板的决策（硬约束，不得推翻）

1. **复用优先**：复用现有 `SyncManager` + `SyncHandler` 双向同步机制（agents / agent_skills 那套），不新造第三套同步引擎。用户明确："系统已经有一套文件系统数据库双向同步机制…希望复用这套机制，类似 agents 表和 agent_skills 表已实现的方案，而不是再新造一套机制。"
2. **敏感配置项：`.env` 为唯一真相源**（用户在闸口选择）：`*_API_KEY` / `*_SECRET` / `*_TOKEN` 等只在 `.env` 存真实值；`config` 表存掩码 `***` 供展示；禁止把掩码回写 `.env`，禁止 `config` 表成为敏感值写入源。
3. **追求超越业界最佳实践的方案**：不是简单 LWW 双向同步，目标是"单一写入门 + 分层投影 + 生效状态一等公民 + 批量写合并"。

## 已核实的关键事实（带代码依据，禁止改写）

### 事实 1：系统里现有两套同步机制，config 没接进要复用的那套

| 维度 | agent / agent_skills（要复用的） | config / .env（现状） |
|---|---|---|
| 真身 | `src/app/services/sync/SyncManager.cj` + `SyncHandler` 接口 | `src/app/services/uctoo/ConfigSyncHandler.cj`（独立手写） |
| 注册 | `SyncManager.setupHandlers()` add `agent` / `agent_skill` 两个 handler | 未注册进 SyncManager，自己用 `EnvFileService` + `ORM.executor()` 读写 |
| 启动 | `main.cj:279/463` `SyncManager.initialize(...)` + 异步 `syncAll(TriggerSource.Startup)` | `main.cj:287-289/471-473` 独立 `ConfigSyncHandler.startupSync()`，两条并行链路 |
| db→fs | `src/app/services/sync/interceptor/SyncInterceptor.cj` AOP 拦截 `magic.app.dao.uctoo.*` 的 `insert*|update*`，`determineEntityType()` 只认 `AgentsDAO`/`AgentSkillsDAO`，`extractIdFromArgs()` 只认 `AgentsPO`/`AgentSkillsPO`；`SyncContext.isPresent()` 防循环 | 不走 AOP；`ConfigService.updateConfigByKey()`（`ConfigService.cj:1011-1048`）自己写 `.env` + 写库 |
| 定时 | `src/app/services/sync/job/SyncScanJob.cj`，`SchedulerEngine.cj:161` 注册 `sync-periodic-scan`，cron `0 0 */5 * * *`（每 5 小时） | `ConfigSyncHandler.scheduledSync()` 写了但**无注册点**，等于死代码 |
| 手工 API | `SyncController.cj` + `SyncRoute.cj`：`/api/v1/uctoo/sync/*`（syncFromFileSystem / syncToFileSystem / syncAll） | `ConfigCLI.syncCommand`（`config_cli.cj:201`）只支持 `from-env` |
| 表字段 | `agents` / `agent_skills` 有 `source_path` / `sync_status` / `last_sync_at`（见 `sql/public202609152318.sql:9328-9330,15446-15448`） | `config` 表只有 `last_synced_at`（同文件 `:17346`，注释"config表与.env文件最后一致的时间"），**没有** source_path / sync_status / last_sync_at |

### 事实 2：所谓"基于时间戳的 LWW"在 agent 那套里名不副实

`src/app/services/sync/detector/ChangeDetector.cj:46`：`fileSourcePaths.add(normalizedPath, DateTime.now())` —— 文件修改时间取的是 `DateTime.now()`，不是真实 mtime。后果：每次扫描都判定为变更，`syncAll` 把全部文件 upsert 回库。这是"文件即真相源 + 数据库投影"模型，不是真正的双向冲突检测。design 步要说明：config 采用"单一写入门 + 投影"正是为了避免照搬这个缺陷。

### 事实 3：6 个写入口（多主来源）

1. 人工直接改 `.env`
2. PC 客户端 `apps/pc-client/electron/modules/env-generator.ts` 每次启动重写 `.env`（隐藏的多主来源）
3. 管理页通用 CRUD `/config/edit`（改 config 表，**不回写 .env**）
4. `POST /api/v1/uctoo/config/key/:key` → `ConfigService.updateConfigByKey()`（`ConfigRoute.cj:58`、`ConfigController.cj:830-864`）—— 这条会写 `.env` + 写库
5. CLI `config set` → `ConfigService.updateConfigByKey()`
6. `ConfigSyncHandler.startupSync()` 启动时 `.env → config` 单向灌入

### 事实 4：4 个生效域

- `.env` 文件（durable truth）
- `config` 表（展示/管理视图）
- 进程内 Config 快照（runtime 读进程环境变量，改 `.env` 不重启不生效）
- `llm_channel` 表（大模型通道密钥的专用真相源，加密存储）

### 事实 5：敏感值处理现状

`ConfigSyncHandler.cj:254-273`：`isSensitiveKey()` 命中 `API_KEY` / `SECRET` / `PASSWORD` / `TOKEN` / `PRIVATE_KEY` / `ACCESS_KEY` / `DATABASE_URL` 等，`resolveConflict()` 一律返回 `***`；`dualWrite()` / `startupSync()` 写库时对敏感 key 存 `***`。这是必须保留的安全底线。

### 事实 6：`.env` 写入是读-改-写，非并发安全

`EnvFileService.cj:142-173` `writeEnvKeyValue()` + `:251-262` `atomicWriteFile()`（tmp + rename）。多 key 共用同一文件，批量写必须合并成一次 `writeEnvKeyValues()`（`:175-208`）提交，否则并发丢更新。

### 事实 7：SDD 铁律相关

- 文档落 `specs/{feature_name}/`，禁 `.codeartsdoer/specs/`（用户已指定 specs 目录）。
- 铁律 9：表/列复用优先；新增列必须在 spec/design 写明复用不成立的理由。本工程拟给 config 表补 `source_path` / `sync_status` / `last_sync_at`（与 agents 对齐）——需要论证：现有 `last_synced_at` 只记时间、无状态无唯一键，承载不了 handler 模型所需的状态机与幂等键。
- 铁律 14：DB 变更走 `loaddbinfo` → `crudgen`/`plugingen` → `crudweb`，补 `sql/incremental/` 增量 DDL + 权限登记。
- 编译约束：AI 不跑 `cjpm build`，人工编译回传。

## research 步新发现（必须纳入 spec/design/tasks，勿遗漏）

1. **`ConfigService` 绕过敏感掩码明文写库**（`ConfigService.cj:1037` 直接 `entity.value = Some(value)`）：API(`ConfigController.cj:864`)/CLI(`config_cli.cj:118`)/batch(`ConfigService.cj:1054`) 全走此路径，与"敏感值 `.env` 唯一真相源、config 只存掩码"硬约束直接冲突——这是 REQ-SCFG-002 要堵的核心缺口。
2. **伪批量**：`ConfigService.batchUpdateConfigs()`(`:1050-1063`) 逐条调用 `updateConfigByKey`，未用 `writeEnvKeyValues()`(`EnvFileService.cj:175-208`)，放大并发丢更新——REQ-SCFG-005 的依据。
3. **临时文件竞争**：`EnvFileService.atomicWriteFile()` tmp 路径固定 `"${path}.tmp"`(`:252`)，并发写者共用，原子写在并发下不成立——REQ-SCFG-005 必须解决。
4. **写入口比 6 个更多**：`/config/add`(ConfigRoute.cj:27)、`/config/batch`(:55)、`/config/import`(:56)、CLI `unset`(config_cli.cj:127-140) 也写 config 表不回写 `.env`，收敛范围需覆盖（REQ-SCFG-004）。
5. **PC env-generator 全量重写会抹掉模板未声明的 key**（`env-generator.ts:201-203` 注释 + `:245` 落盘）——REQ-SCFG-004 的 P0 必改项。
6. **生产代码遗留 `[STARTUP-DIAG]` println**：`main.cj:278,280,288,290,304` 与 `ConfigSyncHandler.cj:50,52,57,77,96,106`——可维护性/日志规范问题。
7. **手工 API 精确 URL**：`/sync/from-fs`(SyncRoute.cj:41)、`/sync/to-fs/:entityType/:entityId`(:46)、`/sync/all`(:51)、`/sync/summary`(:31)、`/sync/status/:entityType`(:36)。

## 统一需求编号体系（四个子 agent 必须一致引用）

| 编号 | 需求主题 | 分期 |
|---|---|---|
| REQ-SCFG-001 | 单一写入门 ConfigWriteGateway：所有配置写入必须经统一入口 | P0 |
| REQ-SCFG-002 | 敏感值单向门：`.env` 唯一真相源，config 表只存掩码，禁止反向写入 | P0 |
| REQ-SCFG-003 | 生效状态一等公民：declared / effective / pending_restart 三态建模 | P0 |
| REQ-SCFG-004 | 配置写入口收敛：6 个入口全部改走 Gateway，含 PC env-generator | P0 |
| REQ-SCFG-005 | 批量写合并 + `.env` 原子提交：多 key 共用文件一次提交 | P0 |
| REQ-SCFG-006 | config 接入 SyncManager：实现 SyncHandler、注册、AOP 拦截 ConfigDAO | P1 |
| REQ-SCFG-007 | 复用 SyncContext 防循环 + 定时扫描 + 手工同步 API 覆盖 config | P1 |
| REQ-SCFG-008 | 生效状态热刷新：进程内 Config 支持 watch，解决"改了不重启不生效" | P2 |
| REQ-SCFG-009 | 管理页展示 declared/effective/pending_restart，敏感项只读 | P3 |
| REQ-SCFG-010 | `llm_channel` 密钥真相源边界：config 不触碰通道密钥 | P0 |

## 设计主干（design 步据此展开，不得改方向）

- **原则**：把"双向同步"改成"一向写入 + 多向投影"，冲突在源头消失，而非事后用 LWW 解决。
- **分层**：`.env` = 声明层（durable truth）；`config` 表 = 带元数据的只读投影；进程内 Config = 生效投影（可 watch）；`llm_channel` = 密钥专用真相源。
- **单一写入门**：`ConfigWriteGateway.write(key, value, source)` 统一做校验 → 敏感判定 → 原子写 `.env` → 刷新投影。6 个入口全部收敛。
- **写合并**：批量变更合并成一次 `writeEnvKeyValues()` 原子提交。
- **生效状态**：config 表增 `declared_value` / `effective_value` / `pending_restart`，管理页可显示"已保存，需重启生效"。
- **复用**：SyncManager 编排、SyncContext 防循环、SyncScanJob 定时、`/sync/*` 手工 API、`EnvFileService` 原子写。
- **必须扩展**：`SyncHandler` 假设"一个实体一个文件"，config 是"一个文件 N 个 key"，需要 key 级批量适配；`SyncInterceptor.determineEntityType()` / `extractIdFromArgs()` 要认 `ConfigDAO` / `ConfigPO` 并按 `env_key` 反查。
- **边界**：PC `env-generator` 重写 `.env` 与 Gateway 打架，P0 必须一起改；`llm_channel` 密钥真相源地位不动。

## spec 步交接项（design 必须给出决策，tasks 必须落任务）

1. **热刷新适用边界**（REQ-SCFG-008）：design 需给出判定标准——哪些键可热刷新、哪些必须重启。建议：只有被进程内 Config 对象读取且支持运行时变更的键（如探活 4 个 env）可热刷新；涉及连接池/监听端口/认证密钥等启动期固化的键维持"待重启"。
2. **PC env-generator 增量合并口径**（REQ-SCFG-004 P0）：design 需定义"模板声明键 vs 运行时新增键"的界定规则——建议以 `.env` 现状为基线做增量 merge（只覆盖模板声明的键，保留其余键），而非全量重写。
3. **敏感命名判定清单固化**（REQ-SCFG-002/010）：以源码为准——`ConfigSyncHandler.isSensitiveKey()`（`ConfigSyncHandler.cj:267-273`，转大写后 contains 匹配）实际为 **12 个**关键词（`API_KEY`/`SECRET`/`PASSWORD`/`PASSWD`/`TOKEN`/`PRIVATE_KEY`/`ACCESS_KEY`/`AUTH_CORE`/`ENCRYPTION_KEY`/`ENC_KEY`/`DATABASE_URL`/`CONNECTION_URL`），design 已写死为唯一定义点（brief 早期记 11 为笔误，已更正）。
4. **幂等键取值来源**（REQ-SCFG-006）：design 数据模型决策——建议直接以 `env_key` 作为 config handler 的幂等键/伪 source_path，不另行生成 UUID。
5. **P0 内部排序**：REQ-SCFG-001（单一写入门）是 002/003/004/005 的前置，tasks 按此依赖细化。

## 各子 agent 的写作分工

- **research**：现状调研报告，把上面事实展开为可追溯的调研结论 + 代码证据 + 问题定性。模板 `templates/research-template.md`。
- **spec**：6 节组件定位模板 + EARS 语法；逐条展开 REQ-SCFG-001~010 + DFX 五类约束。模板 `templates/spec_template.md` + `templates/ears-format.md`。只写 WHAT 不写 HOW。
- **design**：存量对比表 + 实现模型；展开架构、模块、数据模型、API、安全、分期。模板 `templates/design_template.md` + `templates/design-principles.md`。
- **tasks**：P0~P3 任务分解 + 需求覆盖追踪矩阵 + 验收清单 + 修订记录。模板 `templates/tasks-template.md`。

---

## v1.1 修订决策表（2026-11-30，基于第三方 `review.md`，主 agent 已抽样复核）

> `review.md` 的 R1~R6、三个待定项、两个人工阻塞项、10 条非阻塞小错**全部采纳**。以下为统一取定，四份文档禁止出现彼此矛盾的口径。

### R1 唯一索引事实错误（最高优先）

- **新事实（覆盖原文错误结论）**：`config.env_key` 唯一索引**已经存在**。证据：`sql/public202609152318.sql:61001-61003`、`sql/uctooDB.sql:2035`、`sql/incremental/config_table_extension.sql:49`，谓词为 `WHERE env_key IS NOT NULL`（含软删行）。原"注释声称唯一但 DDL 无索引"是错的。
- **软删键复用取定**：采用**复活软删行**（不 DROP、不改索引谓词）。`Gateway.set()` 遇 `env_key` 已存在（含 `deleted_at` 非空）⇒ 查含软删行 → 清 `deleted_at` → 更新值；`findConfigByEnvKey` 需提供"含软删"查询变体。理由：项目红线禁 DROP 重建、不动索引谓词即不动 CMP-4 口径。
- **DDL 取定**：8 个 `ADD COLUMN IF NOT EXISTS` + 回填 + **确认既有索引存在**，不新增任何唯一索引。
- **存量明文回填取定**：`is_sensitive=true` 行的 `value`/`declared_value`/`effective_value` 一律 `***`；非敏感行 `declared_value=value`、`effective_value=value`、`pending_restart=false`；`declared_hash` 不在 SQL 伪造，留空由首次 `detectChanges()` 补齐；回填 `write_source` 用现有枚举值 `manual_file`（不新增 `Legacy`）。
- **T-001 降级**：从"人工阻塞项（去重）"降为"一次性确认查询 + 留档"：`SELECT to_regclass('public.idx_config_env_key');` 与 `SELECT env_key, count(*) FROM public.config WHERE env_key IS NOT NULL GROUP BY env_key HAVING count(*) > 1;`。仅当索引缺失才恢复"先去重后建索引"。
- **K7 重写**：不再写"幂等唯一性无 DB 保障"，改为"软删键复活路径与既有唯一索引谓词的兼容风险"。

### R2 启动后 `pending_restart` 永不清零

- 增加**启动对账规则**：`TriggerSource.Startup` 同步时，所有键 `effective_value = declared_value`、`pending_restart = false`（`main()` 启动早期已 `Config.env.load()`，声明值即生效值）。敏感键"首批恒 true"删除。
- 落点：`design §3.6` 状态机、`§3.2.2` 写入规则、`tasks T-012/T-023/T-032`。
- `pending_restart` 与 `sync_status` 正交关系不变。

### R3 `SyncResult` 同名冲突

- 旧 `ConfigSyncHandler.SyncDetail/SyncResult` 重命名为 `ConfigSyncDetail/ConfigSyncReport`，让出 `SyncHandler` 契约所需的 `magic.app.services.sync.model.SyncResult/FileChange` 名字。
- `tasks T-022` 增加"旧 report 类型迁移 + `config_cli.cj:209-215` 输出适配"子项；`T-016` 明确 `config sync from-env` 的新返回值来源。

### R4 Deleted 变更语义

- **取定方案 A**（评审推荐）：接受"删除变更对 config 跳过"——`SyncManager.cj:118-124` 的 `ChangeType.Deleted` 只处理 agent，且"零改动 SyncManager / CMP-3 零回归"成立。
- 删除 design 中"记录 + 标 error"表述；spec/design 明示"显式删除仅由 `Gateway.unset()` 负责"。不采用方案 B。

### R5 热刷新首键不可热生效

- **探活调度改造**：`main.cj:1085-1097` 的 `startChannelProbeScheduler()` 改为**每轮读取** `AppConfig.channelProbeInterval`（在 sleep 前取值），不固化在闭包。
- **reload 落点**：在 `src/config/config.cj` 内新增 `public static func reloadChannelProbeSettings()`，内部调用现有 `private static parseIntEnv` 刷新 4 个白名单键；design D1 的 reload 调该 public 方法，不跨类直调 private。
- `tasks T-031` 增加上述两处改动点；T-030/T-033 同步校准。其余 3 键（`channel_service.cj:561-609`）已实时读取，可热生效。

### R6 入口收敛与范围完备性

1. `/config/add|edit|del` 分支：`env_key` 为 NULL 的存量 UI 配置项（如 seed `upload`/`wechat`）**保留表内 CRUD**；非空才走 Gateway。`design §3.8 #3` / `tasks T-014` 写死。
2. `ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`）明文落库且无调用点：在 `T-009/T-018` 删除或改为委托 handler，消除"第二套同步实现"。
3. 第二套掩码 `ConfigService.maskSensitiveValue()`（`:1124-1129`，`前4+****+后4`）与 D3 的 `***` 冲突：**统一为 `***`**，删除或改为委托 `SensitiveKeyRule.mask()`；纳入 `T-010/T-035`。`spec SEC-4` 与 `design §5.5` 示例同步为 `***`（不得出现 `******` 或 `abcd****wxyz`）。
4. `[STARTUP-DIAG]` 清单**补全为 26 处**：`main.cj` 20 处（278,280,288,290,304,319,462,464,472,474,488,503,727,793,828,835,838,913,982,987）+ `ConfigSyncHandler.cj` 6 处（50,52,57,77,96,106）。MNT-3/G11 目标"残留数=0"覆盖 26 处。
5. PC 跨进程：**取评审推荐**——PC 只做本地增量 merge（只补缺失键/空值可由模板补），投影由 runtime 启动 `syncAll(Startup)` + `.env` 指纹检测补齐；不新增 HTTP 端点、不做跨语言敏感清单。
6. spec 校准：`EARS-SCFG-004-02`/`MNT-1` 给"人工直接改 `.env`"豁免措辞（不可拦截，靠指纹检测发现）；`PERF-2` 改为 `≤ max(500ms, 3×单键)`，计量口径明确为"端到端含 DB upsert"。

### 三个待定项取定

- `Config.env.load():54` 明文日志：**不豁免，P0 顺带修**。`config.cj:54` 只记 key/计数，`skill_cli.cj:32` 不打印明细；K11 表述修正为"实际泄漏点是 skill CLI（Web 启动路径丢弃返回值）"；归入 T-011/T-018。
- P2 敏感键热刷新：**本期不扩展**，维持 4 个非敏感探活键，且以 R5 完成为前提。
- PC TS 敏感清单：**不引入跨语言清单**，D2 改为"只补缺失键，已有非空值一律不覆盖（空值可由模板补）"，敏感判定唯一源永久留在 Cangjie `SensitiveKeyRule`。

### 两个人工阻塞项取定

- 存量重复核对：降为一次性确认查询（见 R1），不阻塞 DDL；索引缺失才恢复去重流程。
- DDL 执行顺序：备份 → 8 列 ADD IF NOT EXISTS + 敏感洗 `***` 回填 + 索引确认 → `loaddbinfo` → `crudgen/plugingen` → `crudweb`；本次不新增路由，权限已由 `config_permissions.sql` 登记，只需核对；升级核对 CMP-1/CMP-2/REL-1。

### 非阻塞小错（10 条全部采纳）

1. `SyncHandler` 成员数 8 个（4 prop + 4 func，`SyncHandler.cj:6-19`）；2. config 表 21 列；3. "8 列 + 索引确认"而非"9 列"；4. 复用度改"约 88%"（或删具体数值）；5. `write_source` 回填用 `manual_file`；6. `FileChange.lastModified` 非 Option，写扫描时刻且不参与判定；7. tasks 头部 design 行数删除（避免漂移）；8. 新键 `name=key=env_key`、`component` 默认值、`config_group='other'`（NOT NULL 约束）；9. 缺省 `configType='string'`、无规则跳过规则校验；10. 补跨进程 tmp 竞争残余风险（PC 先写 `.env` 再拉起 runtime 的时序约束）。

### 修订纪律

- 版本号统一升至 **v1.1**，各文档修订记录新增一行（日期 2026-11-30，来源"第三方复核 review.md + 主 agent 决策表"）。
- 禁止引入新需求编号或改变 REQ-SCFG-001~010、61 条 EARS 的编号体系（校准措辞可以，增删条目需说明）。
- 四份文档只改措辞/事实/落点，**不改用户三条硬约束**（复用 SyncManager / 敏感 `.env` 唯一真相源 / 单一写入门+分层投影）。

---

## v1.2 修订决策表（2026-11-30，基于 review.md 第九节 N1~N7 与第十节 N8 + N2 撤回）

> 主 agent 已逐条回查源码/DDL：`SyncManager.cj:113-116` 只对 changes 调 handler（N1 成立）；`operate_log.params text NOT NULL`（`uctooDB.sql:6174`）+ `OperateLogMiddleware.cj:93-95` 写 `_body` 原文（N8 成立）；`sync_log.creator uuid` 但 `SyncLogService.cj:36` 写死 `"sync_system"`、`status` 注释 `failed` 而查询 `:118` 用 `error`（N2 配套缺陷成立）；`ConfigValidator.cj:62/74/85/104/144/148` 失败消息拼 `${value}`（N2 配套项成立）。全部采纳，以下取定四份文档必须一致。

### N1【高·功能正确性】启动对账覆盖面

- **取定方案 1（推荐）**：在 `syncAll(Startup)` 之外增加**一次性全量对账** `ConfigSyncHandler.reconcileStartup()`，执行 `UPDATE config SET effective_value=declared_value, pending_restart=false WHERE env_key IS NOT NULL`（敏感键同样适用，两列均为 `***`）。调用点放在启动编排完成后的 `main.cj`，与 `syncAll(Startup)` 解耦。
- 保持 `SyncManager` **零改动**、CMP-3 零回归（不取方案 2）。不取方案 3（强制全量 Modified，放大首启写入）。
- 原写在 `syncFromFileSystem` 内的 Startup 分支**保留**（覆盖有变更键），`reconcileStartup()` 补的是"指纹未变的存量键"这一盲区，二者互补叙述清楚。
- 落点：design §3.2.2 / §3.6；tasks T-012 / T-023。

### N2 + N8【审计设施：复用 `sync_log`，堵 `operate_log` 明文旁路】

- **N2 撤回扩表**：本期 DDL **维持 8 列**，不新增 `operator_id`、不新建审计表。操作人审计复用 `sync_log.creator`。
- **复用 `sync_log` 字段映射**（Gateway 每次写入落一条）：`entity_type=config`（扩展注释，无 DDL）、`source_path=env_key`、`operation=create/update/delete(unset)`、`direction=fs_to_db`、`status=success/failed`、`message` 与 `error_detail` **禁止拼真值**（只记来源/敏感标记/错误码+规则名）、`sync_source` 对齐 `business/sync_system/manual/startup`、`duration_ms` 可空、`creator` 传用户 UUID（PC/启动/定时传 NULL，不可写非 UUID 字符串）。
- **复用前必修三处既有缺陷**（纳入任务）：① `SyncLogService.cj:36` `creator` 写死 `"sync_system"` 非 UUID 会被 catch 吞掉 → `createLog` 增 `creator: Option<String>` 参数、非用户入口传 `None`；② `createLog` 现在无调用点 → Gateway 环节④ 与 config handler 投影成功/失败处显式接入，失败不影响主流程（try/catch）；③ `SyncLogService.cj:118` 查 `status='error'` 但 DDL 注释是 `success/failed` → 统一为 `failed` 并同步改查询。
- **`config.write_source` 列保留**（评审 10.1 结论）：按行展示来源无需 join `sync_log`；`sync_log` 承担历史审计+操作人+失败详情，二者职责不同，不算重复建设。
- **N8 取 A+B 组合**：① `OperateLogMiddleware` 对配置写入路由（`/uctoo/config/` 下 `add|edit|del|key|batch|import`）**不再记录 `_body` 原文**，改记字段名+掩码或 `{}`；② 中间件内按 `SensitiveKeyRule` 对 JSON/表单字段脱敏（复用单点规则，不新增第二判定点）；③ `Gateway` 写 `sync_log` 作权威审计，`operate_log` 对配置路由降级为路由级记录（无 body）。
- **历史数据清理 = 待人工决策项**：上线前排查 `operate_log` 中 `route LIKE '%/uctoo/config/%'` 且 `params` 可能含真值的行；能识别的按敏感键掩码，无法识别的"删除/归档"涉及审计完整性 vs 密钥泄漏权衡，**文档标注为待人工拍板，不替用户决定**。
- **验收补充**：写入敏感键后 `operate_log.params` 真值出现次数=0（含 batch/import）；`sync_log` 可按 `source_path=env_key` 检索到本次写入与操作人；SEC-1/REL-1 范围明确包含审计表。
- 落点：design §4.1 / §7.3 S9 / §7.4 / §3.8 入口表第 10 类；spec SEC-1 / REL-1 / MNT-1；tasks T-006 / T-007 / T-011 / T-038 / T-039。

### N3【中】`WriteSource` 枚举 ↔ DB 字符串映射

- 在 design 明确 `toDbValue(): String` 映射，补齐 `sync_job`（现有 9 值枚举 → DB 列注释 8 值缺 `sync_job`）；DB 字符串统一小写：`api/cli/admin_crud/pc_env_generator/import/batch/manual_file/startup/sync_job`。
- 与 `sync_log.sync_source`（`business/sync_system/manual/startup`）建立对照映射，说明二者取值域不同但同源可追溯。
- 逐一标注每个枚举值的实际产生入口；无产生入口的值（`PcEnvGenerator`/`ManualFileEdit`/`AdminCrud` 在当前收敛方案下）说明保留理由（历史/兼容）或删除，禁止"枚举有值但永不产生"的悬空。
- 回填 `write_source='manual_file'` 与枚举 `ManualFileEdit` 通过 `toDbValue()` 对齐，消除 T-007 "直接存枚举" 的口径冲突。
- 落点：design §3.1.x 枚举定义 / §4.2；tasks T-002 / T-005 / T-007。

### N4【中·REL-1】敏感回填不能只靠 `is_sensitive=true`

- DDL 按顺序执行两步：① `UPDATE config SET is_sensitive=true WHERE env_key ILIKE ANY (ARRAY['%API_KEY%','%SECRET%','%PASSWORD%','%PASSWD%','%TOKEN%','%PRIVATE_KEY%','%ACCESS_KEY%','%AUTH_CORE%','%ENCRYPTION_KEY%','%ENC_KEY%','%DATABASE_URL%','%CONNECTION_URL%'])`（先标敏感）；② `CASE WHEN is_sensitive THEN '***' ELSE value END` 洗三列（后洗值）。
- T-002 增加**执行后核查 SQL**：按 12 关键词检索 `env_key`，凡 `is_sensitive IS NOT TRUE` 的行输出清单，人工确认后补标并洗值。
- 落点：design §4.4；tasks T-002。

### N5 / N6 / N7【低·顺手修】

- N5：tasks T-001 步骤 1 旧措辞"唯一索引对'仅注释声称唯一'"改为"唯一索引已确认存在，无需新增/重建"。
- N6：删除 `ConfigWriteGateway.mergeTemplate()` 死 API（design §3.1.1 / §9 模块清单），D2 已明确 PC 不调、无其他消费者；不要留"文档有 API、代码无实现"的漂移。
- N7：design MNT-1/G1 判据补 `env_key IS NULL` 的 UI 配置表内 CRUD 例外（tasks 已有）；design G10 判据补"掩码实现位置数=1"（与 T-010 对齐）。

### v1.2 修订纪律

- 版本号统一升至 **v1.2**，各文档修订记录新增一行（2026-11-30，来源"第三方复核 review.md 第九/十节 + 主 agent v1.2 决策表"）。
- EARS 仍 61 条、REQ 仍 001~010、T 仍 T-001~039，编号不增不减；SEC-1/REL-1/MNT-1 只扩"范围/判据"措辞，不新增编号。
- **DDL 仍 8 列**（N2 撤回扩表），这是本轮最重要的跨文档一致性约束。
- 历史 `operate_log` 数据处置保留为"待人工决策"，不得在文档中写成已定方案。
- 用户三条硬约束与 v1.1 全部取定不变。

---

## v1.3 修订决策表（2026-11-30，基于 review.md 第十一节 N9 + N10 + N11）

> 主 agent 已逐条回查文档落点：`reconcileStartup()` 实现写在 T-023（P1，`tasks.md:342`）、调用写在 T-018 步骤 6（P0，`tasks.md:300`）、P0 出口闸口在 T-021（`tasks.md:321`，要求人工编译回传）⇒ 按序执行到 P0 闸口时方法尚不存在、编译必失败（N9 成立）；design §3.2.2 `:434` 与 §3.6 `:549` 写"与 `syncAll(Startup)` 解耦"，tasks T-012/T-018/T-023 写"必须串行化"⇒ 口径冲突（N9 配套成立）；T-011 主题为 `llm_channel` 边界门却承载 N8 审计脱敏+历史排查整套验收（`tasks.md:241-248`，N10 成立）；design `:270` 与 K8 `:958` 仍称 brief/research 记 11 关键词，而两份文档已更正为 12（N11 成立）。四项全部采纳，以下取定必须一致。

### N9【高·阻塞 P0 闸口】阶段纠偏 + 串行化口径 + 判据补强

- **阶段纠偏（必改，取"并入 T-012"方案）**：`reconcileStartup()` 的**方法实现提前到 P0**——并入 T-012（三态列接入，本就承担"启动对账规则 + 全量对账调用约定"），T-012 同时建立 `ConfigSyncHandler.cj` **最小类骨架**（只含该静态方法与必要构造，先让类在 P0 存在）；T-022（P1）再把该骨架补全为完整 `SyncHandler` 实现（4 个契约方法）。T-023（P1）**只保留** handler 级 `syncFromFileSystem` 的 Startup 分支（覆盖有变更键），删除其中"实现 `reconcileStartup()`"的声明，改为引用 T-012 已实现的方法。
  - ⚠️ **v1.4 更正（见下方 v1.4 决策表 N12）**：本条"建立最小类骨架"的前提**与源码不符**——`ConfigSyncHandler` 类现网早已存在（`ConfigSyncHandler.cj:33`）。v1.4 起口径改为"**在既有类中新增 `reconcileStartup()` 静态方法，T-022 在既有类上补全契约、不做破坏性替换**"。下方"补充依赖依据"一条同样作废。
- 主 agent 补充依赖依据：评审只说"实现提前"，但 `ConfigSyncHandler` 类本身原定 T-022（P1）才建；若不同步提前类骨架，T-018（P0）调用 `ConfigSyncHandler.reconcileStartup()` 时类不存在，编译仍失败——这是本次阶段纠偏能否成立的关键，必须写进 tasks 步骤与 design 阶段表。
  - ⚠️ **v1.4 作废（见下方 v1.4 决策表 N12）**：本条论据不成立（类已存在），已从 design/tasks 正文删除；阶段结论（实现 P0、调用 P0）本身仍有效，只是"类骨架提前"不再是其前提。
  - 不取"新增一条 P0 任务"方案（会破坏 T-001~T-039 编号与任务总数 39 的跨文档约束）。
- **design §9 阶段表同步**：把"启动全量对账"及其验收"重启后 `pending_restart=true` 存量键数=0"从 **P0 行**归属（原写在 P1 行 `:943`）改到 P0，P1 行删除该项；design §9 明确 `reconcileStartup()` 方法本体属 P0。
- **口径统一（必改）**：design §3.2.2 `:434`、§3.6 `:549` 的"与 `syncAll(Startup)` **解耦**"改写为"**不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**"。全文删除任何可被读成"并行没关系"的措辞；与 tasks T-012/T-018/T-023 既有的串行化要求对齐。
- **判据补强**：design G 表（或 §9 P0 验收）补一条可核查判据——"启动完成后 `pending_restart=true AND env_key IS NOT NULL` 的行数=0，且**连续两次重启后仍为 0**"（防竞态偶发）；tasks T-012/T-018/T-021/T-023/T-029 的 N1 验收口径同步补"连续两次重启"表述。

### N10【低·任务粒度】T-011 拆分为两个可独立勾选的验收块

- 取最小改动方案：**不新增任务编号**（保持 T-001~T-039 与总数 39 不变），在 T-011 内部明确标注 **A 块（`llm_channel` 边界门 / REQ-010，原步骤 1~6）** 与 **B 块（N8 审计中间件脱敏 + 历史排查，原步骤 7~8）** 两个**可独立勾选、可独立声明完成度**的验收块，产出物与验收分别列出 A/B，注明"改中间件是否重跑通道边界用例：否，反之亦然"。
- 不取"新增 T-011a/T-011b"方案（会破坏编号体系与覆盖矩阵）。
- 落点：tasks T-011（步骤/产出物/验收/风险）。

### N11【低·陈述漂移】关键词归因更正

- design `:270` 与 K8 `:958` 的"派单描述与 research 文本记作 11 个关键词"改为"**早期版本误记 11，v1.2 已统一更正为 12；本设计以源码 12 项为准**"，删除对现有 `_brief.md`/`research.md` 的错误归因（两者 v1.2 起均为 12）。
- 落点：design §3.1.x（`:270`）与 K8（`:958`）。

### v1.3 修订纪律

- 版本号统一升至 **v1.3**；research/spec 本轮无实质内容变更，仅在文首修订记录加一行"v1.3 同步版本标记（N9/N10/N11 仅涉及 design/tasks，本文内容不变）"；design/tasks 修订记录各加一行（2026-11-30，来源"第三方复核 review.md 第十一节 + 主 agent v1.3 决策表"）。
- EARS 仍 61 条、REQ 仍 001~010、T 仍 T-001~039，编号不增不减；SEC-1/REL-1/MNT-1 不动。
- **DDL 仍 8 列**、历史 `operate_log` 数据仍"待人工决策"、用户三条硬约束与 v1.1/v1.2 全部取定不变。
- N9 是本轮唯一实质改动；改完须跨文档复核"实现阶段=P0、调用阶段=P0、类骨架阶段=P0、§9 阶段表归属=P0、解耦措辞=0"五项一致。

---

## v1.4 修订决策表（第五轮复核 · 2026-11-30）

> 来源：第三方复核 review.md 第十二节（N12/N13/N14）+ 主 agent 逐条回查源码/文档落点。
> 主 agent 已回查源码确认：`ConfigSyncHandler.cj:33` 已是 `public class ConfigSyncHandler`，现存成员含 `startupSync()`(:38)、`dualWrite()`(:115)、`scheduledSync()`(:172)、`manualSyncFromEnv()`(:250)、`resolveConflict()`(:254)、`isSensitiveKey()`(:267) ⇒ **N12 的"类早已存在"事实成立**，文档"最小类骨架"前提确实与源码相反。三项全部采纳。

### N12（中·事实漂移，可能误导实现）"最小类骨架"前提不成立

- **事实**：`ConfigSyncHandler` 类在现网代码里早已存在（`src/app/services/uctoo/ConfigSyncHandler.cj:33`），P0 起点该类即已具备。v1.3 写的"该类原定 T-022（P1）才建、若不提前建最小骨架则 T-018（P0）调用时类不存在、编译必失败"**这一论据不成立**。
- **风险**（若照字面执行）：实现者会把现有类替换成"只含静态方法的最小骨架"，从而删掉 T-010（P0 删私有 `isSensitiveKey`、改 `resolveConflict`）与 T-018（P0 清理该类 6 处 `[STARTUP-DIAG]`、移除 `startupSync()` 调用链）要操作的成员；T-018 步骤 2 的"把 `startupSync()/dualWrite()/scheduledSync()/manualSyncFromEnv()` 改为委托或删除"也将失去意义。
- **取定（唯一方案，不改分期、不改 DDL、不改任务编号）**：
  1. design/tasks 的"建立最小类骨架"统一改为"**在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`（P0，T-012）**"，并**删除**"该类原定 T-022 才建、类不存在则编译失败"的论据。
  2. **保留正确的阶段结论不变**：方法实现 = P0（T-012）、调用 = P0（T-018 步骤 6）、完整 `SyncHandler` 契约（4 prop + 4 func）= P1（T-022）——但 T-022 的表述改为"**在既有类上补全 `implements` 与 8 个成员，不做破坏性替换**"。
  3. `_brief.md` v1.3 决策表同步更正该前提，避免决策底稿继续传播错误事实。

### N13（低·措辞过宽）Startup 分支被写成"所有键/全部键"

- **事实**：design §3.2.2 步骤 6 写"所有键一律"、§3.6 状态图箭头写"全部键含非白名单与敏感键"，但该分支只在 handler 被调用（有变更键）时生效；全量覆盖由 `reconcileStartup()` 承担（相邻 N1 说明已澄清）。
- **取定**：design `:514`、`:630`、`:639`、`:474` 与 tasks T-012 步骤 7、T-023 验收、T-032 步骤 6、终验清单中凡指"handler 内 Startup 分支"的"所有键/全部键"，一律改为"**进入 handler 的键（即有变更键）**"；凡指 `reconcileStartup()` 全量对账的"所有键"**保持不变**（那是对的）。两者必须能一眼区分。

### N14（低·一致性）标题与决策底稿残留旧前提

- tasks T-012 详情标题（`tasks.md:268`）补全为"三态列接入投影 + 状态机单向流转 + `reconcileStartup()` 实现"，与任务总览行（`:52`）一致。
- `_brief.md` v1.3 决策表的"类原定 P1 才建"前提随 N12 一并更正。

### v1.4 修订纪律

- 版本号统一升至 **v1.4**；research/spec 本轮无实质内容变更，仅同步版本标记行；design/tasks 修订记录各加一行（2026-11-30，来源"第三方复核 review.md 第十二节 + 主 agent v1.4 决策表"）。
- EARS 仍 61 条、REQ 仍 001~010、T 仍 T-001~039，编号不增不减。
- **DDL 仍 8 列**、历史 `operate_log` 数据仍"待人工决策"、用户三条硬约束与 v1.1/v1.2/v1.3 全部取定不变。
- 本轮唯一实质改动是 N12；N13/N14 为措辞与标题一致性。改完须跨文档复核"最小类骨架措辞残留=0 / 错误论据残留=0 / handler 内 Startup 分支与 reconcileStartup 全量对账的措辞已可区分"三项。
