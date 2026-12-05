# 技术设计：系统配置单一真相源与分层投影（`.env` ↔ `config` 表同步治理）

> SDD 工程：`system-config-sync-v1` · design 步 · 2026-11-30 · **v1.4（第三方复核后四次修订基线）**
> 输入依据：派单底稿 `_brief.md`（事实与用户拍板决策，不改写、不推翻）、`review.md`（第三方复核报告第九/十节 N1~N8、第十一节 N9~N11、第十二节 N12/N13/N14 与主 agent v1.4 修订决策表）、`spec.md`（10 条 REQ-SCFG-001 ~ REQ-SCFG-010、61 条 EARS 验收）、`research.md`（调研结论与代码证据）、模板 `templates/design_template.md`、原则 `templates/design-principles.md`、写作规范 `agents/sdd-design-writer.md`。
> 边界声明：本文只写**技术方案（HOW）**，不改需求范围（WHAT）。类名、字段名、SQL、接口路径均为实现设计，须与工程既有命名风格一致；DB 脚本只做增量建议，实际执行与编译由人工完成，本文不运行任何编译或数据库命令。
> 需求编号体系：`REQ-SCFG-001` ~ `REQ-SCFG-010`，与 research / spec / design / tasks 四步一致引用。

---

# 一、需求与存量功能关系分析

> 本章对应设计模板的「需求与存量功能关系分析」：已实现 / 需扩展 / 需新增 三张对比表 + 存量详细分析 + 复用结论。

## 1.1 已实现能力（复用清单）

> 铁律：任何"新建"决策前先回答"能不能复用"。下表逐项给出复用度与复用方式，依据均为磁盘源码实测。

| # | 已实现能力 | 代码依据 | 复用度 | 复用方式 |
|---|---|---|---|---|
| R1 | `SyncManager` 编排核心（单例、`syncFromFileSystem`/`syncToFileSystem`/`syncAll`、重试、拓扑排序） | `src/app/services/sync/SyncManager.cj:14-20,29-34,60-137` | 100% | 原样复用编排骨架；仅增加 config handler 注册，不改 `syncAll` 主循环 |
| R2 | `SyncHandler` 接口契约（entityType/basePath/fileExtension/dependencies + 4 方法） | `src/app/services/sync/handler/SyncHandler.cj:6-19` | 100% | 新 handler 实现该接口，不新增接口方法（避免波及既有两个 handler，先例 `SyncManager.cj:155-178`） |
| R3 | `SyncContext` 防循环（ThreadLocal enter/exit/isPresent） | `src/app/services/sync/context/SyncContext.cj:5-35`；`SyncManager.cj:71-84`；`SyncInterceptor.cj:22-24` | 100% | Gateway 写投影时进入 SyncContext，AOP 不二次触发；同步回写同理 |
| R4 | `SyncInterceptor` AOP 骨架（切点 `magic.app.dao.uctoo.*` 的 `insert*\|update*`） | `src/app/services/sync/interceptor/SyncInterceptor.cj:12-47` | 部分（约 70%） | 切点已覆盖 `ConfigDAO`，只需扩展类型识别与 ID 提取 |
| R5 | `SyncScanJob` 定时扫描 + `SchedulerEngine` 注册 | `src/app/services/sync/job/SyncScanJob.cj:8-28`；`src/app/services/crontab/SchedulerEngine.cj:159-162`（cron `0 0 */5 * * *`） | 100% | 原样复用；handler 列表含 config 即自动覆盖，新增扫描任务数为 0 |
| R6 | `/sync/*` 手工同步 API 5 个端点 | `src/app/routes/uctoo/sync/SyncRoute.cj:31-61`（summary/status/from-fs/to-fs/all/logs/health） | 100% | URL 不变，仅扩展 `entityType=config` |
| R7 | `EnvFileService` 原子/批量写、备份恢复 | `src/app/services/uctoo/EnvFileService.cj:100-121,142-208,210-234,251-262` | 部分（约 80%） | `writeEnvKeyValues()` 作为唯一声明层提交设施；tmp 固定名须修正 |
| R8 | `ConfigPO.envKey` 键与 db_info 元数据登记流程 | `src/app/models/uctoo/ConfigPO.cj:59`；`ConfigSyncHandler.cj:86`；`ConfigService.cj:1013` | 100% | 直接承接为 key 级幂等键，不另造 UUID（见决策 D4） |
| R9 | `last_synced_at` 列及其既有语义 | `sql/public202609152318.sql:17346,17368` | 100% | 保留不动；新列并存，不替换（CMP-2） |
| R10 | 敏感判定与掩码思路（转大写 contains + `***` + `is_sensitive` + `config_type='password'`） | `src/app/services/uctoo/ConfigSyncHandler.cj:254-273,71-74,139-143` | 部分（约 60%） | 规则与掩码值复用，但实现上移为单点规则类，删除散落副本（MNT-2） |
| R11 | `llm_channel` 密钥真相源与解析路径 | `src/utils/secret_crypto.cj:29`；`src/model/model_manager.cj:134-137`；`src/plugin/cordis_host_services.cj:173` | 100% | 原样复用，边界零触碰（SEC-3） |
| R12 | `Config` 进程内配置对象与 4 个探活 `static var` | `src/config/config.cj:276,282,292,301`；`EnvWrapper.load` `:33-61` | 部分（约 50%） | P2 通过注册 reload 闭包复用其可变性，不新建配置对象 |

**复用度概览**：12 项基础设施中 8 项可 100% 复用、4 项需改造后复用，整体复用度约 **88%**；无一项需要"全新自研引擎"。

## 1.2 需扩展能力（改造型）

| # | 扩展对象 | 现状 | 必须扩展的理由 | 交付形态 |
|---|---|---|---|---|
| E1 | `SyncHandler` 契约落地 | 既有 handler 是"单实体单文件/单 ID"（`SyncManager.cj:60-89`、`SyncInterceptor.cj:83-97`） | config 是"单 `.env` 文件承载 N 个 key"，基数不同 | 在既有 `ConfigSyncHandler` 上补全 `: SyncHandler` 契约（以 env_key 为最小同步单位，不改接口），不新建、不替换该类 |
| E2 | `SyncInterceptor.determineEntityType()` | 只认 `AgentsDAO`/`AgentSkillsDAO`（`SyncInterceptor.cj:63-71`） | 不认 `ConfigDAO`，config 写库不触发投影同步 | 增加 `ConfigDAO → "config"` 分支 |
| E3 | `SyncInterceptor.extractIdFromArgs()` | 只认 `AgentsPO`/`AgentSkillsPO` 的 `id`（`SyncInterceptor.cj:83-97`） | config 的幂等键是 `envKey`，insert 返回的是 UUID，不能当 source_path | 新增从 `ConfigPO.envKey` 提取（insert/update 都从入参 PO 取） |
| E4 | `ConfigService` 写入路径 | `updateConfigByKey()` 写 `.env` + 明文写库（`ConfigService.cj:1011-1048`，缺口在 `:1037`） | 与"敏感值 `.env` 唯一真相源"硬约束直接冲突 | 改为纯转发 Gateway，删除明文赋值 |
| E5 | `ConfigService.batchUpdateConfigs()` | 逐条调用 `updateConfigByKey`（`ConfigService.cj:1050-1063`） | 伪批量，N 次读改写放大并发丢更新 | 改为一次 `Gateway.writeBatch()` → 一次 `writeEnvKeyValues()` |
| E6 | `EnvFileService.atomicWriteFile()` | tmp 路径固定 `"${path}.tmp"`（`EnvFileService.cj:252`） | 并发写者共用 tmp，原子写在并发下不成立 | 唯一 tmp 路径 + 进程内写互斥 |
| E7 | `main.cj` 启动链路 | `SyncManager` 与 `ConfigSyncHandler.startupSync()` 两条并行 spawn（`main.cj:279/285-300/303-310`） | 双链路并存导致状态冲突 | 删除独立 spawn，config 由 `syncAll` 统一覆盖 |
| E8 | PC `env-generator` | 3 处 `fs.writeFileSync` 全量覆盖（`env-generator.ts:245,259,294`） | 抹掉模板未声明的键，且是隐藏多主来源 | 改为增量 merge，runtime 侧经 Gateway 提交 |
| E9 | `[STARTUP-DIAG]` 调试输出（共 26 处） | `main.cj` 20 处：`278,280,288,290,304,319,462,464,472,474,488,503,727,793,828,835,838,913,982,987`；`ConfigSyncHandler.cj` 6 处：`50,52,57,77,96,106` | 生产代码残留 println，违反日志规范（MNT-3/G11） | 删除或降级为 `LogUtils.debug`；判据：26 处残留数=0 |

## 1.3 需新造能力（新建清单）

| # | 新造对象 | 承担需求 | 为什么复用不成立 | 最小形态 |
|---|---|---|---|---|
| N1 | `ConfigWriteGateway` 单一写入门 | REQ-SCFG-001 / REQ-SCFG-002 / REQ-SCFG-004 / REQ-SCFG-005 | 现状 6+ 入口各自实现写逻辑，全仓无统一收口点 | 1 个类 + 1 个内部接口，3 个写方法（write / writeBatch / unset） |
| N2 | `SensitiveKeyRule` 敏感判定单点 | REQ-SCFG-002 / REQ-SCFG-010 | 判定私有于 `ConfigSyncHandler.cj:267-273`，API/CLI 路径绕过 | 1 个规则类，12 关键词写死，单一定义点 |
| N3 | config 表同步/生效元数据列 | REQ-SCFG-003 / REQ-SCFG-006 | `last_synced_at` 只有时间，无唯一键、无状态机、无幂等键；`value` 单列无法并存声明值与生效值 | 8 个增量列 + 既有唯一索引确认（含审计/指纹列，见 §4.2；索引已存在，不新建） |
| N4 | config 的 `SyncHandler` 实现与注册 | REQ-SCFG-006 / REQ-SCFG-007 | 既有 handler 基数不匹配，且 config 未注册 | `ConfigSyncHandler <: SyncHandler` + `setupHandlers()` 注册 |
| N5 | `HotRefreshRegistry` 热刷新白名单 | REQ-SCFG-008 | 进程内 Config 启动期读取，改 `.env` 不重启不生效（`model_manager.cj:131`） | 白名单注册表 + reload 闭包，P2 交付 |
| N6 | PC 侧增量 merge helper | REQ-SCFG-004 | 现状只有全量 `generate()`，无合并语义 | TS 合并函数 + 3 处落盘点改造 |
| N7 | `sql/incremental/` 增量 DDL + 权限登记 | 铁律 9/14、CMP-4 | 无现成列可复用，须增量补列，禁止重建表 | 1 个幂等增量脚本（IF NOT EXISTS，无 DROP） |

## 1.4 存量详细分析（关键事实，带代码依据）

### 1.4.1 两套同步机制并存，config 没接进要复用的那套

- 要复用的那套：`SyncManager.setupHandlers()` 只注册 `agent` 与 `agent_skill`（`SyncManager.cj:36-58`，注册点 `:51-52`），启动经 `initialize()`（`main.cj:279/463`）后异步 `syncAll(TriggerSource.Startup)`（`main.cj:303-310/486-490`）。
- config 那套：`ConfigSyncHandler` 独立手写、不实现 `SyncHandler`、未注册（`ConfigSyncHandler.cj:33-36`），由 `main.cj:285-300/469-484` 单独 spawn `startupSync()`，与 `syncAll` 构成两条并行链路。
- 表结构印证：`agents`/`agent_skills` 有 `source_path`/`sync_status`/`last_sync_at`（`sql/public202609152318.sql:15446-15448,9328-9330`，类型分别为 `varchar(512)`、`varchar(32) DEFAULT 'pending'`、`timestamptz(6)`）；config 表只有 `last_synced_at`（同文件 `:17346`），无三件套。
- `ConfigSyncHandler.scheduledSync()`（`:172-248`）全仓无调用点，是死代码（MNT-4）。

### 1.4.2 多主来源（6+ 入口）与 4 个生效域

写入口清单（收敛范围，逐项在 §3.8 给出改法）：人工改 `.env`；PC `env-generator` 三处全量写；`/config/add|edit|batch|import`（`ConfigRoute.cj:27-29,55-56`，`ConfigController.cj:73/880-941/1015`）；`POST /api/v1/uctoo/config/key/:key`（`ConfigRoute.cj:58`、`ConfigController.cj:830-864`）；CLI `set`/`unset`/`export`/`import`/`sync`（`config_cli.cj:26-35,111-140,166,201-220`）；`ConfigSyncHandler.startupSync()`（`ConfigSyncHandler.cj:38-113`）。

4 个生效域：`.env` 声明层、`config` 展示层、进程内 Config 快照、`llm_channel` 密钥域（`secret_crypto.cj:29`、`model_manager.cj:134-137`），彼此无生效状态标注。

### 1.4.3 所谓"时间戳 LWW"名不副实

`ChangeDetector.cj:46` 文件侧时间戳取 `DateTime.now()` 而非真实 mtime；`:48-78` 判定变更时**只比对路径是否存在于另一侧**，`modTime` 仅写入 `FileChange.lastModified` 记录，无任何大小比较；`SyncManager.syncAll()`（`:106-137`）因此每轮把所有文件判为 `Modified`/`Created` 并全量 upsert。这是"文件即真相源 + 数据库投影"的单向覆盖，不是双向冲突检测。**本工程不照搬该逻辑**（见 §2.2）。

### 1.4.4 敏感值现状与核心缺口

`ConfigSyncHandler.cj:254-260` `resolveConflict()` 对敏感 key 返回 `***`；`:267-273` `isSensitiveKey()` 转大写后 contains 匹配关键词；落库写掩码并置 `is_sensitive=true`/`config_type='password'`（`:71-74,139-143`）。方向正确，但 `ConfigService.updateConfigByKey()` 在 `ConfigService.cj:1037` 直接 `entity.value = Some(value)` 明文写库，API（`:864`）/CLI（`:118,:133`）/伪批量（`:1054`）全走此路径——这是 REQ-SCFG-002 要堵的核心缺口。

### 1.4.5 `.env` 写入非并发安全

`writeEnvKeyValue()`（`:142-173`）读-改-写无锁；`writeEnvKeyValues()`（`:175-208`）是现成的批量合并设施但未被使用；`atomicWriteFile()`（`:251-262`）tmp 固定名 `"${path}.tmp"`（`:252`），并发写共用同一 tmp。

---

# 二、增量设计方案

> 本章对应设计模板的「增量设计方案」：实现模型 / 接口设计 / 数据模型 / 进度与可观测 / 人在回路 / 防回退约束。
> 其后 1–10 节为通用设计模板正文（设计概述 / 系统架构 / 详细设计 / 数据设计 / API 设计 / 接口设计 / 安全设计 / 性能设计 / 部署设计 / 附录）。

## 2.1 设计目标与原则

| 用户原则 | 设计落点 |
|---|---|
| ① 复用优先，不新造第三套同步引擎 | 以 `SyncManager` 为唯一编排底座；4 类复用骨架不动，只做 key 级适配与注册 |
| ② 敏感值 `.env` 唯一真相源 | 真值只写 `.env`；`config` 表所有值列对敏感项一律 `***`；禁止掩码回写 |
| ③ 超越 LWW 的最佳实践 | 单一写入门 + 分层投影 + 生效状态一等公民 + 批量写合并；冲突在源头消失 |
| ④ 铁律 9/14 | 补列逐项给出复用不成立论证；DB 变更走增量脚本 + 权限登记，禁重建表 |

设计原则遵循 `design-principles.md`：Controllers 只做参数与鉴权、Services 承载业务、Models 承载 ORM 映射、Routes 只声明路径；类名 PascalCase、方法 camelCase、常量 UPPER_SNAKE_CASE、列名 snake_case；新增代码写在 `//#endregion AutoCreateCode` 之后的自定义区，生成区内改动会被 crudgen 覆盖。

## 2.2 架构主干：一向写入 + 多向投影

```
                    ┌───────────────────────── 写入来源（多主，全部收敛） ─────────────────────────┐
                    │ 人工改 .env │ PC env-generator │ 管理页 CRUD │ API /key/:key │ CLI set/unset │
                    │              │ import/batch    │              │               │ 启动灌入      │
                    └──────────────┴────────┬─────────┴──────────────┴───────────────┴──────┬────────┘
                                           │ 统一转发（WriteSource 标识来源）
                                           ▼
                    ┌──────────────────────────────────────────────────────────────────┐
                    │              ConfigWriteGateway（单一写入门，REQ-SCFG-001）              │
                    │  ① 输入校验 → ② 敏感判定(单点) → ③ 批量合并原子写 .env → ④ 投影刷新  │
                    └───────┬───────────────────────────────────┬────────────────────────┘
                            │ 真值（唯一可写）                   │ 投影（只读语义）
                            ▼                                   ▼
              ┌──────────────────────────┐        ┌──────────────────────────────────────┐
              │ .env（声明层 / durable truth）│        │ 分层投影                              │
              │ 敏感真实值只存在于此         │        │ ├─ config 表（展示投影：真值/掩码+三态） │
              └────────────┬─────────────┘        │ ├─ 进程内 Config（生效投影，可 watch）   │
                           │ FS→DB 投影             │ └─ llm_channel（密钥真相源，边界隔离）  │
                           ▼                       └──────────────────────────────────────┘
              ┌──────────────────────────────────────────────┐
              │ SyncManager 编排底座（复用，REQ-SCFG-006 / REQ-SCFG-007）        │
              │  ├─ ConfigSyncHandler <: SyncHandler（key 级）  │
              │  ├─ SyncContext 防循环（写投影不二次同步）        │
              │  ├─ SyncInterceptor AOP 认 ConfigDAO/ConfigPO   │
              │  ├─ SyncScanJob 定时（cron 0 0 */5 * * *）      │
              │  └─ /sync/* 手工 API（entityType=config）       │
              └──────────────────────────────────────────────┘
```

**为什么比 LWW 双向同步更优**：LWW 的前提是"存在两个都可写的真相源，事后比较时间戳选新者"。本工程把写入收敛到唯一门之后，`.env` 是唯一可写声明层，`config` 表、进程内快照都是**只读投影**——两个投影之间不存在可写的冲突面，因此不需要冲突裁决，冲突在源头消失。对照 `ChangeDetector.cj:46` 的既有缺陷：文件侧时间戳取 `DateTime.now()`、且不参与变更判定，导致每轮全量 upsert；若 config 照搬，就会出现"管理页看到的生效状态由扫描时刻决定"的假象。本设计以 `declared_value`/`effective_value`/`pending_restart` 三个独立状态维度表达"是否已生效"，`last_sync_at`/`last_synced_at` 仅作审计时间戳，**永不参与状态判定**（EARS-SCFG-003-06）。

## 2.3 分层投影职责

| 层 | 载体 | 允许写入 | 敏感值形态 | 状态责任 |
|---|---|---|---|---|
| 声明层 | `.env`（`EnvFileService.getEnvFilePath()`） | 仅 Gateway，经 `writeEnvKeyValues()` 一次原子提交 | 真实值 | 无状态，只存值 |
| 展示投影 | `config` 表 | 仅 Gateway / config handler 投影写（均在 SyncContext 内） | `***` + `is_sensitive=true` | `declared_value`/`effective_value`/`pending_restart`/`sync_status`/`last_sync_at` |
| 生效投影 | 进程内 `Config` 静态对象 | P2 由 `HotRefreshRegistry` 经 reload 闭包更新 | 真实值来自声明层，禁止从展示层掩码取值 | 与展示投影 `effective_value` 对齐 |
| 密钥真相源 | `llm_channel` | 不属本组件，零触碰 | 加密存储 | 保持原解析路径 |

**设计澄清（不改写需求）**：`spec.md §6.1` 中"敏感项的声明值为真实值"指的是**声明层 `.env` 持有真值**这一归属关系；落到 `config` 表（展示投影）时，`declared_value`/`effective_value` 对敏感项一律写掩码，以满足 REL-1、SEC-1、SEC-4"展示投影明文出现次数恒为 0"。三态判定通过 `pending_restart` 与 `declared_hash`（§4.2）完成，不要求展示投影持有真值。该口径不削弱任何一条 EARS 验收。

## 2.4 写入时序（四类关键路径）

**A. 单键写入（非敏感）**
```
入口 → Gateway.write(envKey, value, source, operatorId)
     → ① ConfigValidator.validate（复用既有校验）
     → ② SensitiveKeyRule.isSensitive=false
     → ③ EnvFileService.writeEnvKeyValue（唯一 tmp + 互斥）
     → ④ SyncContext.enter → ConfigDAO.update（declared/effective=真值, pending=false,
        sync_status=synced, declared_hash=SHA256(value), write_source=source, last_sync_at/last_synced_at=now）
        → SyncContext.exit → HotRefreshRegistry 判定（可热刷新则 reload，否则保持 pending）
     → 返回 ConfigWriteResult（生效状态明确）
```

**B. 单键写入（敏感，堵缺口路径）**
```
入口（API/CLI/管理页）→ Gateway.write
     → ② isSensitive=true，且拒绝 value == SENSITIVE_MASK（禁止掩码回写）
     → ③ .env 写真值
     → ④ config 表写 value/declared_value/effective_value 全为 "***"，is_sensitive=true，
        config_type='password'，declared_hash=SHA256(真值)
     → 生效投影（P2）只从 .env 取真值，不从掩码取值
     → 返回 展示侧只见掩码
```

**C. 批量写入（REQ-SCFG-005）**
```
入口 → Gateway.writeBatch(items) → 对全部 item 先做 ①+②（一次性校验+敏感判定）
     → 组装 HashMap<envKey, value> → EnvFileService.writeEnvKeyValues() 一次原子提交
     → 成功后批量刷新投影（同一 SyncContext 内，按 env_key 逐键 upsert）
     → 任一步失败：backupEnvFile/restoreBackup 回滚 .env，投影整体不写（EARS-SCFG-005-05）
```

**D. 投影同步失败（EARS-SCFG-001-03 异常场景 3）**
```
声明层已提交、投影刷新失败 → 保留 .env 新值，config 行 sync_status='pending'，
declared_hash 已更新，pending_restart=true → 返回"已保存，待同步"，由 SyncScanJob 下轮补齐
```

## 2.5 模块划分与文件落点

| 模块 | 文件落点（新增/改造） | 职责 |
|---|---|---|
| 单一写入门 | 新增 `src/app/services/uctoo/ConfigWriteGateway.cj` | 校验→敏感判定→原子写→投影刷新；批量合并 |
| 敏感规则单点 | 新增 `src/app/services/uctoo/SensitiveKeyRule.cj` | 12 关键词大写 contains；掩码常量；掩码识别 |
| 写入来源枚举 | 新增 `src/app/services/uctoo/ConfigWriteSource.cj` | `WriteSource` 枚举 + `ConfigWriteItem`/`ConfigWriteResult` |
| 写入门适配 | 改造 `ConfigService.cj:1011-1063` | `updateConfigByKey`/`batchUpdateConfigs` 转纯转发 |
| config handler | 改造 `ConfigSyncHandler.cj` 实现 `SyncHandler` | key 级 detect/sync；敏感掩码逻辑移出 |
| 类型识别 | 改造 `SyncInterceptor.cj:63-71,83-97` | 认 `ConfigDAO`/`ConfigPO`，按 `envKey` 反查 |
| 注册 | 改造 `SyncManager.cj:29-58` | `setupHandlers()` 增加 config handler；`initialize` 增加 env 路径 |
| `.env` 设施 | 改造 `EnvFileService.cj:142-208,247-262` | 唯一 tmp + 写互斥 + `removeEnvKeys` |
| 热刷新 | 新增 `src/app/services/uctoo/HotRefreshRegistry.cj`（P2） | 白名单 + reload 闭包 |
| PC 合并 | 改造 `apps/pc-client/electron/modules/env-generator.ts` | 增量 merge helper + 3 处落盘点 |
| 启动链路 | 改造 `src/app/main.cj:275-315` | 删除独立 config spawn，保留单一 `syncAll` |
| 增量 DDL | 新增 `sql/incremental/20261130_config_sync_metadata.sql` | 8 列幂等补列 + 索引确认 + 权限登记 |

## 2.6 spec 交接项 5 条——逐条决策（本设计给出确定口径）

> 以下 5 条是 spec 步明确要求 design 给出决策的交接项，tasks 步须按此落任务。

### D1 热刷新适用边界（REQ-SCFG-008）

**判定标准（必须同时满足 3 条）**：
1. **有可变承载**：该键在进程内 `Config` 中以 `public static var` 或 `mut prop` 持有，且可提供可重复调用的 reload 闭包——`Config.cj:276,282,292,301` 的 4 个探活键均为 `static var`，满足；只读 `static let` 持有者不满足。
2. **无启动期固化依赖**：变更不重建连接池、监听端口、证书、认证上下文，不修改进程外资源。
3. **非敏感键（首批）**：敏感键的热刷新涉及真值从声明层重载，P2 首批不纳入，维持"待重启"；**本期不扩展敏感键热刷新**，待后续单独立项验证 `setEnv` 真值注入链路后再逐个加入白名单。

**首批白名单（4 个键，写死）**：

| env_key | 承载变量 | 代码依据 | reload 动作 |
|---|---|---|---|
| `CHANNEL_PROBE_INTERVAL_SEC` | `Config.channelProbeInterval` | `src/config/config.cj:276` | `setEnv(key, realValue)` → 由 `reloadChannelProbeSettings()` 内调 `parseIntEnv(key, 3600)` 刷新 |
| `CHANNEL_PROBE_FAIL_THRESHOLD` | `Config.channelProbeFailThreshold` | `src/config/config.cj:282` | `setEnv` → `parseIntEnv(key, 3)` |
| `CHANNEL_PROBE_FAIL_WINDOW_SEC` | `Config.channelProbeFailWindow` | `src/config/config.cj:292` | `setEnv` → `parseIntEnv(key, 7200)` |
| `CHANNEL_PROBE_HISTORY_THROTTLE_SEC` | `Config.channelProbeHistoryThrottle` | `src/config/config.cj:301` | `setEnv` → `parseIntEnv(key, 60)` |

**reload 落点（跨类不可直调 private）**：`Config.parseIntEnv` 在 `src/config/config.cj:345` 是 `private static`，外部类不可直接调用。改造方式为**在 `src/config/config.cj` 内新增 `public static func reloadChannelProbeSettings()`**，内部调用现有 private `parseIntEnv` 一次性刷新上表 4 个白名单键；`HotRefreshRegistry` 的 reload 闭包统一调用该 public 方法，**不跨类直调 private**（`parseIntEnv` 保持 private 不变）。

**探活调度改造（首键真正可热生效的前提）**：`main.cj:1085-1097` 的 `startChannelProbeScheduler()` 现把 `intervalSeconds = AppConfig.channelProbeInterval` 固化进闭包，即使 reload 改了 `Config.channelProbeInterval`，运行中的循环仍用旧值。改造为**每轮读取** `AppConfig.channelProbeInterval`（在 sleep 前取值），不固化在闭包。其余 3 个白名单键（threshold/window/throttle）已在 `channel_service.cj:561-609` 实时读取，改造后 4 键均可热生效。**边界说明：4 个探活键热刷新可用以本次探活调度改造完成为前提；未改造前 `CHANNEL_PROBE_INTERVAL_SEC` 仅更新配置值、不重启不生效。本期不扩展敏感键热刷新。**

**必须重启黑名单（规则 + 典型清单）**：
- 连接/端口类：`DATABASE_URL`、`*_DSN`、`PORT`、`LISTEN_ADDR`、`HOST`、`BACKEND_URL`（决定 HTTP/HTTPS 监听模式，`env-generator.ts:216-234`）、`SYNC_AGENT_BASE_PATH`、`SYNC_SKILL_BASE_PATH`、`ENV_FILE_PATH`。
- 认证/密钥类：命中 D3 敏感清单的全部键（含 `AUTH_CORE_SECRET`、`JWT_*`、`TOKEN_ISSUER`、`TOKEN_AUDIENCE`）、`SSL_*` 与证书路径。
- 结构类：任何以 `static let` 只读持有、且无 reload 闭包的键。
- 边界类：`LLM_CHANNEL_*` 前缀（由 REQ-SCFG-010 禁止配置治理触碰，直接拒绝写入而非标记为待重启）。

**判定流程**：Gateway 写 success → `HotRefreshRegistry.canHotRefresh(envKey)` → 命中则执行 reload（调用 `Config.reloadChannelProbeSettings()`，由方法内部刷新 4 键）；reload 成功才置 `effective_value=declared_value`、`pending_restart=false`（EARS-SCFG-008-02）；未命中或 reload 失败则保留原 `effective_value` 与 `pending_restart=true`（EARS-SCFG-008-04/05），管理页显示"已保存，需重启生效"。**`pending_restart` 与 `sync_status` 是两个正交维度**：前者表"生效投影是否已采用新值"，后者表"展示投影是否已同步"，不得混用。

### D2 PC env-generator 增量 merge 规则（REQ-SCFG-004 P0）

**"模板声明键"界定**：`generate()` 与 `generateForWebAdmin()`（`env-generator.ts:185-213,270-283`）中显式 `lines.push("KEY=VALUE")` 的键（取 `=` 左侧 trim 结果），以及 `runtime/.env.example` 中声明的键；模板中整行注释（`#` 开头）不参与键集合。

**"运行时新增键"界定**：目标 `.env` 基线中存在、但不属于模板声明键集合的键（包括人工写入、Gateway 写入、历史遗留键）。

**合并规则（顺序执行）**：
1. **基线读取**：以目标 `.env` 现状为基线（对应 `EnvFileService.readAllEnvValues()` 语义），保留其行序、注释与未声明键原文。
2. **只补缺失键，已有非空值一律不覆盖**：仅对基线中**缺失**的模板键（或基线已有但值为空的键）写入模板默认值；基线中**已有非空值**的键（无论是否模板声明）一律**原样保留、不覆盖**；模板未声明键**原样保留，一个不删**（EARS-SCFG-004-03/04）。空值可由模板补齐。
3. **敏感键保护（无需 TS 侧清单）**：因规则 2"已有非空值不覆盖"，基线中的真实密钥天然被保留，模板默认值只可能写入缺失键，不会把真密钥覆盖成 `uctoo` 之类默认值（与"敏感值 `.env` 唯一真相源"一致）。**不引入跨语言敏感清单**：敏感判定唯一源永久留在 Cangjie `SensitiveKeyRule`，PC 侧不感知、不判定敏感性（MNT-2）。
4. **PC 侧只做本地增量 merge**：Electron 进程无法跨语言、跨进程调用 Cangjie 侧写入门，故 PC 侧仅用本地 merge helper 按 `writeEnvKeyValues()` 等价语义一次性原子落盘；**不新增任何后端 merge HTTP 端点**（避免鉴权与权限登记范围扩大）。PC 侧无 Gateway 模板合并 API 可依赖，也不存在该 API 的消费者（N6）。
5. **投影补齐**：PC 先写 `.env` 再拉起 runtime；runtime 启动时经 `syncAll(Startup)` + `.env` 指纹检测补齐 `config` 投影，补偿 PC 侧未走 Gateway 的投影刷新（时序成立：PC 写在前、runtime 读在后）。
6. **幂等**：重复执行 merge，未声明键集合与模板键集合均不变（差集为 0）。

**改造落点**：`generateAndSave`（`env-generator.ts:245`）、`generateForRuntime`（`:259`）、`generateAndSaveForWebAdmin`（`:294`）三处 `fs.writeFileSync(envFile, content)` 全量覆盖，全部替换为本地 merge helper（只补缺失键 / 空值补齐 / 保留未声明键）。注释 `:201-203` 所记录的"每次启动全量重写会抹掉未声明键"问题随本决策关闭。原"runtime 目标文件必须经 Cangjie 侧模板合并 API 落盘"的表述作废——该跨进程调用不成立，投影改由规则 5 的 runtime 启动补齐；Gateway 契约中不保留任何模板合并 API（N6）。

### D3 敏感命名判定清单固化（REQ-SCFG-002 / REQ-SCFG-010）

**权威依据**：`src/app/services/uctoo/ConfigSyncHandler.cj:267-273`——`let k = key.toAsciiUpper()` 后逐项 `k.contains(关键词)`。**写死清单（按源码顺序，12 项）**：

| # | 关键词 | # | 关键词 |
|---|---|---|---|
| 1 | `API_KEY` | 7 | `ACCESS_KEY` |
| 2 | `SECRET` | 8 | `AUTH_CORE` |
| 3 | `PASSWORD` | 9 | `ENCRYPTION_KEY` |
| 4 | `PASSWD` | 10 | `ENC_KEY` |
| 5 | `TOKEN` | 11 | `DATABASE_URL` |
| 6 | `PRIVATE_KEY` | 12 | `CONNECTION_URL` |

**规则写死**：
- 大小写不敏感：判定前统一 `toAsciiUpper()`；原键名大小写不变。
- 位置不敏感：`contains` 命中即敏感，含前后缀（例：`MY_API_KEY_2`、`DB_PASSWORD_NEW` 均命中）；不做全等匹配。
- 命中即：`.env` 写真值；`config` 表 `value`/`declared_value`/`effective_value` 全写 `SENSITIVE_MASK = "***"`；`is_sensitive=true`、`config_type='password'`。
- 禁止掩码回写：`value == SENSITIVE_MASK` 且命中敏感 → Gateway 直接拒绝（SEC-2）。
- 单点维护：`SensitiveKeyRule.isSensitive(key)` 是**唯一定义点**（MNT-2）；删除 `ConfigSyncHandler.cj:267-273` 私有副本与任何入口散落副本；`resolveConflict()` 保留但改为调用该规则。
- 覆盖率 100% 可测：用 12 个关键词 × {全大写、全小写、混合大小写、带前后缀} 四组用例遍历全部入口，断言非声明层明文出现次数为 0。

**已知偏差记录**：**早期版本误记 11，v1.2 已统一更正为 12；本设计以源码 12 项为准**（`_brief.md` 与 `research.md` 自 v1.2 起均为 12 项，不存在与设计的冲突）。源码 `ConfigSyncHandler.cj:269-272` 实际为 **12 个**（`PASSWD` 与 `PASSWORD` 并列、`CONNECTION_URL` 与 `DATABASE_URL` 并列），一项不删，确保判定覆盖率 100%；该历史计数偏差列入 §9 K8 备案，不视为需求范围变更。

### D4 幂等键取值来源（REQ-SCFG-006）

**决策**：直接以 `env_key` 作为 config handler 的幂等键与伪 `source_path`，**不另行生成 UUID**。
- `config.source_path` 列值 = `env_key` 原值（例：`CHANNEL_PROBE_INTERVAL_SEC`），注释标明"伪路径：非文件系统路径，等于 env_key"；与 `agents.source_path` 的真实文件路径语义区分但列类型对齐（`varchar(512)`）。
- `SyncContext.entityId`、`syncToFileSystem(entityId)` 入参、`SyncInterceptor` 派发 ID 均为 `env_key`。
- `SyncInterceptor.extractEntityId(result)` 对 `insertConfig` 返回的 UUID **不得直接采用**（否则 `source_path` 变成 UUID，同一 key 每次插入都换 ID，幂等失效）；insert 与 update 统一从 `funcInfo.args[0]` 的 `ConfigPO.envKey` 提取。
- **唯一索引已存在（事实更正）**：`config.env_key` 的唯一索引 `idx_config_env_key` **已经存在**，无需新增——证据 `sql/public202609152318.sql:61001-61003`、`sql/uctooDB.sql:2035`、`sql/incremental/config_table_extension.sql:49`，谓词为 `WHERE env_key IS NOT NULL`（**含软删行**，即 `deleted_at` 非空的键也占唯一位）。此前"DDL 无实际唯一索引"的结论系事实错误，已更正。增量脚本只做"确认既有索引存在"（`SELECT to_regclass('public.idx_config_env_key');`），**不新建任何唯一索引**；幂等唯一性由既有索引保证（EARS-SCFG-006-04/REL-5）。
- **软删键复用取定：复活软删行**（不 DROP、不改索引谓词）：`Gateway.set()` 遇 `env_key` 已存在（含 `deleted_at` 非空）⇒ 先查含软删行 → 清 `deleted_at` → 更新值，**不新插行**；配套 `findConfigByEnvKey` 需提供"含软删"查询变体。理由：项目红线禁 DROP 重建，不动索引谓词即不动 CMP-4 口径。
- 既有主键 `id`（uuid）继续保留作行主键，不承担同步幂等职责。

### D5 P0 内部排序（REQ-SCFG-001 前置）

**依赖链**：`REQ-SCFG-001 → REQ-SCFG-002 → REQ-SCFG-003 → REQ-SCFG-004 → REQ-SCFG-005`，`REQ-SCFG-010` 与 `REQ-SCFG-002` 同期（敏感边界必须随闸门一起上线，不能出现"闸门已开但还漏明文"的窗口）；`REQ-SCFG-006` / `REQ-SCFG-007`（P1）依赖 P0 全部完成；`REQ-SCFG-008`（P2）依赖 `REQ-SCFG-003`；`REQ-SCFG-009`（P3）依赖 `REQ-SCFG-002` + `REQ-SCFG-003`。

**P0 任务顺序（tasks 步按此细化）**：
1. 增量 DDL 与 `loaddbinfo → crudgen/plugingen → crudweb`（准备动作，先于网关可运行，不依赖 REQ-SCFG-001）。
2. **REQ-SCFG-001** `ConfigWriteGateway` 骨架 + `WriteSource` 枚举 + `ConfigWriteResult`。
3. **REQ-SCFG-002** `SensitiveKeyRule` 单点前移 + 堵 `ConfigService.cj:1037` 明文缺口。
4. **REQ-SCFG-010** `llm_channel` 边界校验（禁止 `LLM_CHANNEL_*` 入口、静态检索零引用）。
5. **REQ-SCFG-003** 三态列接入投影（声明值/生效值/待重启可独立查询）。
6. **REQ-SCFG-004** 入口收敛（含 PC env-generator 增量 merge 与启动单链路）。
7. **REQ-SCFG-005** 批量合并 + 唯一 tmp + 写互斥。
8. P0 出口闸口：人工编译回传 + 敏感明文扫描 + 入口旁路静态核查 + 并发冒烟。

---

# 1. 设计概述

## 1.1 设计目标

把系统配置从"多主写入 + 数据库单向镜像"改造为"**单一写入门 + 分层投影**"，一次解决三个已核实的结构性问题：

| 问题 | 现状证据 | 目标状态 |
|---|---|---|
| 写入多主、密钥可能被覆盖 | 6+ 个写入口（`.env` 手工 / PC `env-generator` / 管理页 CRUD / `/config/key/:key` / CLI `set`·`unset` / `startupSync`）各写各的 | 全部收敛到 `ConfigWriteGateway` 唯一受理 |
| 敏感值有明文落库旁路 | `ConfigService.cj:1037` 绕过掩码直接写库；`OperateLogMiddleware.cj:93-95` 把请求体原文写入 `operate_log.params` | 敏感值只在声明层 `.env` 存在，其余投影一律 `***` |
| "改了没生效"不可见 | `config` 表只有 `last_synced_at` 单一时间戳，无状态机、无幂等键 | 补三态列（`declared_value` / `effective_value` / `pending_restart`），生效状态可查 |

## 1.2 设计取向

- **复用优先，不新造第三套同步引擎**：接入既有 `SyncManager` / `SyncHandler` / `SyncContext` / `SyncScanJob` / `/sync/*` 体系，整体复用度约 **88%**（详见 §一 的复用清单）。
- **冲突在源头消失，而非事后裁决**：`.env` 是唯一可写声明层，`config` 表与进程内 `Config` 均为只读投影，两投影间不存在可写冲突面，因此不需要 LWW 冲突消解。
- **密钥真相源不动**：`llm_channel` 仍是通道密钥的唯一真相源，本工程零触碰其边界（REQ-SCFG-010）。
- **零静默降级**：契约校验不通过即本步失败、不落库、不推进（见 `contracts/stage_contracts.json`）。

## 1.3 文档导读

| 章 | 内容 | 主要读者 |
|---|---|---|
| 一 | 存量能力复用清单与复用度、复用不成立论证 | 评审、架构 |
| 二 | 增量方案主干（实现模型 / 写入时序 / 模块落点 / 5 条交接项决策） | 编码 |
| 1–2 | 设计概述与系统架构（本章及下章） | 全员 |
| 3 | 8 个模块级详细设计（Gateway / handler / AOP / 编排 / 文件服务 / 状态机 / PC / 入口映射） | 编码 |
| 4 | 数据设计（8 列定义、复用不成立论证、增量 DDL） | 编码、DB |
| 5–6 | API 设计、内部/外部接口汇总 | 前后端 |
| 7 | 安全设计（敏感单向门、审计复用、边界校验） | 评审、安全 |
| 8 | 性能与可靠性落实（对应 spec DFX） | 评审 |
| 9 | 分期落地、部署设计、风险与已知偏差、防回退约束 | 评审、闸口 |
| 10 | 附录（真实实现文件清单、覆盖结论） | 全员 |

---

# 2. 系统架构

## 2.1 分层与职责

系统按"**声明层 → 生效层 → 展示层**"三层组织，每层的写入权限严格单向：

```
┌─────────────────────────────────────────────────────────────────────┐
│ 声明层（唯一可写）                                                  │
│   .env 文件  ── 真实值，敏感密钥只存在于此                            │
│   写入路径：ConfigWriteGateway（唯一受理）→ EnvFileService 原子提交    │
└───────────────┬─────────────────────────────────────────────────────┘
                │ FS→DB 投影（单向，只读投影）
                ▼
┌─────────────────────────────────────────────────────────────────────┐
│ 展示层（只读投影）                                                  │
│   config 表  ── 非敏感=镜像值；敏感=`***`；含三态列                  │
│   写入路径：SyncManager 编排 → ConfigSyncHandler（key 级批量）        │
└───────────────┬─────────────────────────────────────────────────────┘
                │ 通知（生效投影，可 watch）
                ▼
┌─────────────────────────────────────────────────────────────────────┐
│ 生效层                                                              │
│   进程内 Config 快照  ── 真实值，支持热刷新（首批 4 键白名单）       │
│   边界隔离：llm_channel 通道密钥真相源（本工程零触碰）               │
└─────────────────────────────────────────────────────────────────────┘
```

## 2.2 关键组件与既有落点

| 组件 | 角色 | 既有落点（复用/扩展/新增） |
|---|---|---|
| `ConfigWriteGateway` | 唯一写入门：校验 → 敏感判定 → 批量合并原子写 → 投影刷新 → 审计 | **新增**（§3.1） |
| `SensitiveKeyRule` | 敏感判定单点，12 关键词 | **新增**，替代两套既有掩码实现（§3.1.3、§7.2） |
| `ConfigSyncHandler` | key 级批量 handler，接入既有编排 | **既有类上扩展**（P0 在既有类中新增 `reconcileStartup()`；P1 在既有类上补全 `implements SyncHandler` 与 8 个契约成员，不做破坏性替换，§3.2） |
| `SyncManager` / `SyncContext` / `SyncScanJob` / `/sync/*` | 编排、防循环、定时、手工同步 | **复用 100%**，仅扩 `entityType=config`（§一 R1/R3/R5/R6） |
| `SyncInterceptor` | AOP 触发投影回写 | **扩展**：认 `ConfigDAO` / `ConfigPO`（§3.3） |
| `EnvFileService` | `.env` 原子读写 | **扩展**：唯一 tmp + 写互斥 + `removeEnvKeys`（§3.5） |
| `ConfigService` / `ConfigController` | 既有 CRUD 与 API | **改造**：转发 Gateway，明文写库缺口堵住（§3.8） |
| PC `env-generator` | PC 启动时铺 `.env` | **改造**：增量 merge，不覆盖已有非空值（§3.7） |

## 2.3 启动期与运行期链路

**启动期**：`Config.env.load()` 读 `.env` → 加载 DB 镜像 → `syncAll(Startup)` **异步** spawn 逐键投影 → 投影全部完成后**串行**执行 `reconcileStartup()` 全量对账（清 `pending_restart`，补指纹未变键的盲区）。两者**不得并行**——并行会导致对账结果被后续逐键投影覆盖（v1.3 / N9）。

**运行期**：写请求 → Gateway → `.env` 原子提交 → 投影刷新（`config` 表 upsert + 进程内快照）→ `sync_log` 记操作人与结果。探活与聊天失败经 `ChannelService.applyOutcome` 回写通道健康状态（与本工程配置链路解耦，仅共享 `.env` 读取面）。

---

# 3. 详细设计（模块级）

## 3.1 ConfigWriteGateway（单一写入门）

### 3.1.1 类设计

```
public class ConfigWriteGateway {
    private let envFileService: EnvFileService
    private let validator: ConfigValidator          // 复用既有校验器
    private let executorProvider: () -> ConfigDAO   // 构造注入，便于测试

    public init(envFileService: EnvFileService, executorProvider: () -> ConfigDAO)

    public func write(envKey: String, value: String, source: WriteSource, operatorId: String?): APIResult<ConfigWriteResult>
    public func writeBatch(items: Array<ConfigWriteItem>, source: WriteSource, operatorId: String?): APIResult<Array<ConfigWriteResult>>
    public func unset(envKey: String, source: WriteSource, operatorId: String?): APIResult<ConfigWriteResult>
}
```

`operatorId` 为**可选**：API/CLI/管理页等用户入口传用户 UUID（写入 `sync_log.creator`）；PC / 启动 / 定时入口传 `None`（写 NULL）。`sync_log.creator` 是 `uuid` 列（`uctooDB.sql:7366`），**禁止写入非 UUID 字符串**（缺陷修复见 §7.4）。

配套值对象（新增 `ConfigWriteSource.cj`）：

```
public enum WriteSource {
    | ManualFileEdit | PcEnvGenerator | AdminCrud | Api | Cli | Import | Batch | Startup | SyncJob
}

public class ConfigWriteItem {
    public var envKey: String = ""
    public var value: String = ""
    public init() {}
}

public class ConfigWriteResult {
    public var envKey: String = ""
    public var declaredValue: String = ""     // 展示形态：敏感项为 ***
    public var effectiveValue: String = ""    // 展示形态：敏感项为 ***
    public var pendingRestart: Bool = false
    public var sensitive: Bool = false
    public var syncStatus: String = "pending" // pending / synced / error
    public var message: String = ""
    public init() {}
}
```

**`WriteSource.toDbValue(): String` 映射（N3）**：定义在 `ConfigWriteSource.cj`，DB 字符串统一**小写**，共 9 值（补齐 DB 列注释原先缺失的 `sync_job`）；所有写库点只取 `toDbValue()` 结果，**禁止直接存枚举名**（消除 T-007"直接存枚举"的口径冲突）。

| 枚举值 | `toDbValue()` | 实际产生入口 | 说明 |
|---|---|---|---|
| `Api` | `api` | `POST /config/key/:key`（§3.8 #5） | 用户入口，`operatorId`=用户 UUID |
| `Cli` | `cli` | CLI `config set/unset`（§3.8 #6） | 用户入口，`operatorId`=用户 UUID |
| `Import` | `import` | `/config/import`（§3.8 #4） | 用户入口 |
| `Batch` | `batch` | `/config/batch`（§3.8 #4） | 用户入口 |
| `Startup` | `startup` | `syncAll(Startup)` 投影与 `reconcileStartup()`（§3.2.2/§3.6） | 非用户入口，`operatorId`=`None` |
| `SyncJob` | `sync_job` | `SyncScanJob` 定时投影（§3.4） | 补齐 DB 注释缺失值；非用户入口，`operatorId`=`None` |
| `PcEnvGenerator` | `pc_env_generator` | 当前无新产生入口 | 保留（历史/兼容）：兼容既有 DB 值与 PC 旧写入记录；现行 PC 侧只做本地 merge、不写 config 投影（D2 规则 4），不悬空 |
| `ManualFileEdit` | `manual_file` | 当前无 Gateway 直接产生入口 | 保留（历史/兼容）：用于 §4.4 存量回填与"人工直接改 `.env`"历史记录；回填值经 `toDbValue()` 与该枚举值对齐，不新增 `Legacy` |
| `AdminCrud` | `admin_crud` | 管理页 `/config/add`、`/config/edit`、`/config/del` 且 `env_key` 非空时走 Gateway 的分支（T-014） | 用户入口，`operatorId`=用户 UUID；`env_key` 为 NULL 的存量 UI 配置项保留表内 CRUD、不经 Gateway、不写 `config.write_source` |

**与 `sync_log.sync_source` 的对照映射**（取值域不同但同源可追溯：`sync_source` 是审计类别，`write_source` 是写入技术入口）：

| `sync_log.sync_source` | 对应 `WriteSource` | 说明 |
|---|---|---|
| `business` | `Api` / `Cli` / `Import` / `Batch` / `AdminCrud` / `PcEnvGenerator` | 业务请求触发的配置写入；用户入口 `creator`=UUID，PC 入口 `creator`=NULL |
| `sync_system` | `SyncJob` / config handler 投影写 / `SyncInterceptor` 触发的投影校准 | 同步框架内部触发，`creator`=NULL |
| `manual` | `ManualFileEdit` | 人工改 `.env` 经指纹检测发现并投影，`creator`=NULL |
| `startup` | `Startup` | 启动投影与 `reconcileStartup()`，`creator`=NULL |

每次写入同时落 `config.write_source`（按行展示来源，无需 join）与一条 `sync_log`（历史审计 + 操作人 + 失败详情，§7.4），二者不是重复建设。

### 3.1.2 四环节强制顺序（EARS-SCFG-001-03）

1. **校验**：`validator.validate(configType, validationRule, value)`；新键无 `configType`/`validationRule` 时缺省 `configType='string'`、无校验规则则跳过规则校验；同时校验 `envKey` 非空、不含换行与 `=`（防止 `.env` 行注入）。
2. **敏感判定**：`SensitiveKeyRule.isSensitive(envKey)`；命中时拒绝掩码入参；边界校验拒绝 `LLM_CHANNEL_*`。
3. **声明层提交**：单键走 `writeEnvKeyValue`，批量走 `writeEnvKeyValues`，unset 走新增 `removeEnvKeys`；写前 `backupEnvFile`，失败 `restoreBackup` 整体回退。
4. **投影刷新**：`SyncContext.enter(...)` → 按 `env_key` upsert `config` 行（遇已存在行含软删行时按 D4 复活：查含软删行 → 清 `deleted_at` → 更新值，不新插行）→ `SyncContext.exit()`；随后调用 `HotRefreshRegistry`（P2）。任一前序失败即中止，不跳步。**环节④ 末尾显式接入 `sync_log` 审计写入**（成功/失败各落一条，字段映射见 §7.4；审计写失败用 try/catch 吞掉，不影响主流程结果）。

### 3.1.3 数据流与状态写入规则

| 键类型 | `.env` | `config.value` | `declared_value` | `effective_value` | `pending_restart` | `declared_hash` |
|---|---|---|---|---|---|---|
| 非敏感 | 真值 | 真值 | 真值 | 旧值或真值（热刷新成功即真值） | 热刷新成功→false，否则 true | SHA256(真值) |
| 敏感 | 真值 | `***` | `***` | `***` | 启动时经对账置 false（§3.6）；运行期写入维持 true（黑名单，待重启） | SHA256(真值) |

`declared_hash` 使敏感键也能在不落明文的前提下做变更检测（§3.2.3）。**启动对账（R2）**：handler 内 Startup 分支只对**进入 handler 的键（即有变更键）**生效，一律 `effective_value = declared_value`、`pending_restart = false`（含非白名单与敏感键）；指纹未变的存量键由 `reconcileStartup()` 全量对账覆盖（§3.2.2/§3.6）；两者合起来构成"所有键启动后均复位"的最终效果。敏感键恒待重启的例外说法作废（详见 §3.6）。

### 3.1.4 错误码（对齐 `design-principles.md` 错误响应格式）

| errno | 含义 | 触发环节 |
|---|---|---|
| `40001` | 参数/格式错误（含 `envKey` 非法、值为掩码） | ①/② |
| `40301` | 越界：`LLM_CHANNEL_*` 前缀，须走通道专用路径 | ② |
| `40901` | 配置项不可编辑（`editable=false`） | ① |
| `50001` | `.env` 写入失败（已回退） | ③ |
| `50002` | 投影刷新失败（`.env` 保留新值，`sync_status='pending'`） | ④ |

## 3.2 ConfigSyncHandler 适配 SyncHandler（key 级批量）

### 3.2.1 契约落地

改造既有 `src/app/services/uctoo/ConfigSyncHandler.cj`（**在既有类上追加父类型与契约成员，不重建、不替换该类**，其既有成员 `startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()` 等按 §3.2.5 退役或委托），在类声明上追加 `SyncHandler` 父类型（`public class ConfigSyncHandler <: SyncHandler`），实现接口全部 8 个成员（4 prop + 4 func，`SyncHandler.cj:6-19`）：

```
public prop entityType: String { get() { "config" } }
public prop basePath: String { get() { envFileService.getEnvFilePath() } }
public prop fileExtension: String { get() { ".env" } }
public prop dependencies: Array<String> { get() { [] } }
public func buildFilePath(sourcePath: String): String { envFileService.getEnvFilePath() }
public func syncFromFileSystem(sourcePath: String, context: SyncContext): magic.app.services.sync.model.SyncResult
public func syncToFileSystem(entityId: String, context: SyncContext): magic.app.services.sync.model.SyncResult
public func detectChanges(): Array<magic.app.services.sync.model.FileChange>
```

**类型改名（消解同名冲突，R3）**：`ConfigSyncHandler.cj:13-33` 原在同包自定义 `SyncDetail` 与 `SyncResult`，与 `SyncHandler` 契约要求的 `magic.app.services.sync.model.SyncResult/FileChange` **同包同名**，实现接口时必然冲突、T-022 无法编译。取定把本地类型重命名为 **`ConfigSyncDetail` / `ConfigSyncReport`**，让出 `SyncResult`/`FileChange` 名字给同步框架契约类型；接口方法签名一律使用框架全限定类型（如上）。`config_cli.cj:209-215` 原依赖旧 `manualSyncFromEnv()` 返回的 `SyncResult`（`successCount/totalCount/failedCount/details/envKey`），改为读取新 `ConfigSyncReport` 的同名字段并适配输出（T-016/T-022）。

**关键适配**：接口原假设"一个实体一个文件、一个实体 ID"，config 是"一文件 N key"。适配方式是**把 env_key 伪装成 sourcePath / entityId**：`SyncManager.syncFromFileSystem(et, change.sourcePath, change.sourcePath, trigger)`（`SyncManager.cj:126`）传入的 `sourcePath` 直接就是 env_key；`detectChanges()` 为每个变更 key 生成一个 `FileChange(sourcePath=env_key, entityType="config")`。

### 3.2.2 syncFromFileSystem（FS→DB 投影）

1. `normalizedId = sourcePath`（即 env_key，不调用 `ChangeDetector.normalizePath`，避免把 env_key 当路径规范化）。
2. 从 `.env` 读取该 key 的真实值（`EnvFileService.readEnvValue()`，`:123-140`）。不存在 → `sync_status='error'` 并返回失败。
3. `SensitiveKeyRule.isSensitive(key)` → 计算 `displayValue = sensitive ? "***" : realValue`，`declaredHash = SHA256(realValue)`。
4. 以 `env_key` 反查 `config` 行（`findConfigByEnvKey`，既有 `ConfigService.cj:1013` 用法；该方法需提供"含软删"查询变体以支撑 D4 复活软删行）：存在则更新，不存在则插入（`source_path=env_key`、`is_sensitive`、`config_type` 依规则）。新建行的 NOT NULL 列赋值规则：`name = key = env_key`、`component` 取表默认值、`config_group='other'`（`component` 为 NOT NULL，`sql:17329`）。
5. 写 `sync_status='synced'`、`last_sync_at=now`、`last_synced_at=now`（保留既有语义）、`write_source=trigger 映射`、`declared_value`/`effective_value`/`pending_restart` 按 §3.1.3 规则。
6. **启动对账（R2）**：当 `trigger == TriggerSource.Startup` 时，**进入 handler 的键（即有变更键）**一律写 `effective_value = declared_value`、`pending_restart = false`（`main()` 启动早期已 `Config.env.load()`，声明值即生效值）；本分支只覆盖有变更键，指纹未变的存量键由 `reconcileStartup()` 全量对账覆盖（互补，见本节 N1 说明）。规则覆盖非白名单键与敏感键，避免重启后管理页永久显示"需重启生效"。`pending_restart` 与 `sync_status` 正交关系不变。
7. 返回框架 `SyncResult(true, "config", envKey, SyncStatus.Synced, ...)`；异常 → `sync_status='error'` + `SyncStatus.Error`。

**接口外的一次性全量对账（N1）**：上述步骤 6 的 Startup 分支只在 handler 被调用到时生效，但 `SyncManager.cj:113-116` 主循环**只对 `detectChanges()` 产出的 changes 调 handler**——启动时指纹未变（`declared_hash == SHA256(真值)`）的存量键不会进入 handler，其 `pending_restart` 会保留上一运行期写入的 `true`，R2 症状在"无变更键"上复发。故在 `syncAll(Startup)` 主循环之外增加**一次性全量对账** `ConfigSyncHandler.reconcileStartup()`（不作为 handler 内步骤、与 changes 是否为空无关，但时序上必须等异步投影全部完成后串行执行，见下文）：

```
UPDATE config SET effective_value = declared_value, pending_restart = false WHERE env_key IS NOT NULL;
```

- 敏感键同样适用（`declared_value`/`effective_value` 两列均为 `***`，语句不引入真值）。
- **阶段归属（v1.3/N9 纠偏，v1.4/N12 事实更正）**：`reconcileStartup()` 的**方法本体属 P0**，实现并入 **T-012（P0）**；调用点在启动编排完成后的 `main.cj`（T-018 步骤 6，P0）。**T-012 在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`**（该类现网已存在，`ConfigSyncHandler.cj:33`，含 `startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()`/`resolveConflict()`/`isSensitiveKey()` 等既有成员，**不得替换或重建该类**）；**T-022（P1）在既有类上补全 `implements SyncHandler` 与 8 个契约成员（4 prop + 4 func），不做破坏性替换**。阶段结论不变：方法实现=P0、调用=P0（T-018 步骤 6）、完整契约=P1。T-023（P1）只保留 handler 级 `syncFromFileSystem` 的 Startup 分支（覆盖有变更键），不再"实现 `reconcileStartup()`"，改为引用 T-012 已实现的方法。
- **调用与投影的时序**：**不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**。否则先被复位的 `pending_restart` 会被随后完成的投影再次置 `true`，N1 以"偶发竞态"形式复发。
- 与本方法内的 Startup 分支**互补**：前者覆盖"有变更键"的逐键投影，后者覆盖"指纹未变存量键"的全量复位；两者都执行后，所有 `env_key IS NOT NULL` 的行均无"永久待重启"。
- **保持 `SyncManager` 零改动、CMP-3 零回归**：不取"改 `SyncManager` 在 Startup 时对 config 全量投影"方案，也不取"`detectChanges()` 在 Startup 强制全量 Modified"方案（放大首启写入量）。

### 3.2.3 detectChanges（基于真值指纹，不照搬时间戳缺陷）

```
let envValues = envFileService.readAllEnvValues(envPath)        // 真值集合
let rows = executor.findAllEnvConfigs()                         // 投影集合（含 source_path/declared_hash）
for (envKey, realValue) in envValues {
    let hash = SHA256(realValue)
    match (row by envKey) {
        case Some(row) where row.declaredHash != hash => Created/Modified（sourcePath=envKey）
        case None => Created（sourcePath=envKey）
        case _ => 跳过
    }
}
for row in rows where row.sourcePath 非空且 envValues 不含 row.envKey => Deleted（sourcePath=envKey）
```

- **绝不使用 `DateTime.now()` 参与变更判定**（对标 `ChangeDetector.cj:46` 缺陷）；`FileChange.lastModified` 是框架契约中**非 Option 的 `DateTime`**，"留空"不可实现——写扫描时刻（`DateTime.now()`，无真实 mtime 时写 `DateTime.UnixEpoch`），**仅作记录、不参与任何变更判定**。
- 敏感键同样可检测：比对 `declared_hash` 而非掩码文本。
- **Deleted 变更对 config 跳过（方案 A，R4）**：`SyncManager.cj:118-124` 的 `ChangeType.Deleted` 仅调用 `offlineDeletedAgent`（只处理 agent），非 agent 实体直接 `continue`，handler 收不到调用。因此删除变更对 config **不产生任何动作，不记 error、不改 `sync_status`**（原"记录并置错误状态"的处理方式作废，与"零改动 SyncManager / CMP-3 零回归"矛盾的写法一并删除）。显式删除仅由 `Gateway.unset()` 负责（写软删标记 + 从 `.env` 移除键行）。上文伪代码中的 `Deleted` 仅表示 `detectChanges()` 可产出该变更类型，实际不会被派发给 config handler。

### 3.2.4 syncToFileSystem（DB→投影校准，禁止反向写真值）

config 的 `syncToFileSystem(entityId, context)` **语义重定义为"投影校准"**，不是把 config 表值写回 `.env`：
1. 以 `entityId`（env_key）读 config 行；若 `sync_status='pending'` 或 `declared_hash` 与 `.env` 真值指纹不一致 → 重新执行 FS→DB 投影（复用 §3.2.2）。
2. **敏感键一律不回写 `.env`**：识别到掩码 `***` 时直接跳过并写审计（EARS-SCFG-002-02/SEC-2）。
3. 非敏感键若确需改值，调用方必须走 `Gateway.write()`，不允许在本方法内直接写 `.env`（保持单一写入门）。
4. 本方法内所有 DB 写都在 `SyncManager.syncToFileSystem()` 已建立的 `SyncContext` 中（`:91-104`），AOP 不二次触发（REL-6）。

### 3.2.5 旧链路退役

- `startupSync()`（`:38-113`）、`dualWrite()`（`:115-170`）、`scheduledSync()`（`:172-248`）、`manualSyncFromEnv()`（`:250-252`）从"独立写库"改为"委托 `SyncManager` 同步"或直接删除；`main.cj:285-300` 的独立 spawn 删除，仅保留 `syncAll`（`main.cj:303-315`）。
- 敏感掩码能力由 `SensitiveKeyRule` + Gateway 承接，旧私有实现删除（MNT-2）。
- **旧 report 类型迁移（R3）**：`SyncDetail`/`SyncResult` 更名为 `ConfigSyncDetail`/`ConfigSyncReport`（§3.2.1）；`config_cli.cj:209-215` 的输出改从新 `ConfigSyncReport`（`successCount/totalCount/failedCount/details/envKey` 同名字段）取得，命令输出文案保持兼容（CMP-5）。
- **删除第二套同步实现（R6）**：`ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`）读 `.env` 后直接 `entity.value = Some(value)` 明文落库、无敏感掩码、且当前无调用点，属"第二套同步实现"（G1 静态核查会命中）；删除该方法，或改为委托 config handler 的 `syncFromFileSystem` 走 Gateway 掩码投影，消除第二套实现。

## 3.3 SyncInterceptor 扩展

```
private func determineEntityType(className: String): String {
    if (className.contains("ConfigDAO")) { return "config" }     // 新增
    if (className.contains("AgentsDAO")) { return "agent" }
    if (className.contains("AgentSkillsDAO")) { return "agent_skill" }
    return ""
}

private func extractIdFromArgs(args: Array<Any>): String {
    let entity = args[0]
    match (entity as ConfigPO) {
        case Some(po) => return po.envKey.getOrThrow()            // 新增，insert/update 通用
        case None => ()
    }
    ... 既有 AgentsPO / AgentSkillsPO 分支不变 ...
}
```

**insert 路径特判**：`after()` 中 `extractEntityId(result)` 对 `insertConfig` 会拿到 UUID 字符串（`SyncInterceptor.cj:73-79`），对 config 必须**忽略该返回值**，始终走 `extractIdFromArgs(funcInfo.args)` 取 `ConfigPO.envKey`；否则 D4 幂等键被破坏。建议在 `after()` 中先算 `entityType`，当 `entityType == "config"` 时直接调用 `extractIdFromArgs` 分支。

**识别失败不静默漏同步**（EARS-SCFG-006-06）：`determineEntityType` 返回空且类名含 `Config` 时，写 `LogUtils.error("SyncInterceptor", "unrecognized config write: ${className}")` 并记录审计。

## 3.4 SyncManager 注册与编排

```
public static func initialize(agentBasePath: String, skillBasePath: String, envFilePath: String): SyncManager {
    let manager = SyncManager()
    manager.setupHandlers(agentBasePath, skillBasePath, envFilePath)
    instance_ = Some(manager)
    return manager
}

public func setupHandlers(agentBasePath: String, skillBasePath: String, envFilePath: String): Unit {
    ... 既有路径校验不变 ...
    handlers.add("agent", AgentSyncHandler(agentBasePath, skillBasePath: skillBasePath))
    handlers.add("agent_skill", AgentSkillSyncHandler(skillBasePath))
    handlers.add("config", ConfigSyncHandler(envFilePath: envFilePath))   // 新增，D4 幂等键
    initialized = true
}
```

- `main.cj:279/463` 的 `initialize()` 调用补第三参 `envFilePath`（由 `getEnv("ENV_FILE_PATH")` 或 `EnvFileService().getEnvFilePath()` 取得，依据 `EnvFileService.cj:42-51`）。
- `syncAll()` 主循环不改（`:106-137`），config 自动纳入启动/定时/手工三条路径（EARS-SCFG-006-02）。
- `dependencies` 返回 `[]`，`TopologySorter` 无需调整；config 不依赖 agent 同步结果。
- **兼容约束**：`agents`/`agent_skills` 既有行为零回归（CMP-3），不修改其 handler 与 `ChangeDetector` 逻辑。

## 3.5 EnvFileService 扩展

1. **写互斥**：新增 `private static let envWriteMutex = Mutex()`（`std.sync.Mutex`，`SyncManager.cj:4` 已有同款 import 先例），包住 `writeEnvKeyValue`/`writeEnvKeyValues`/`removeEnvKeys`/`atomicWriteFile` 整段。
2. **唯一 tmp 路径**：`atomicWriteFile()`（`:251-262`）由固定 `"${path}.tmp"` 改为 `"${path}.tmp-${毫秒时间戳}-${进程内单调计数器}"`（时间戳取法借鉴 `backupEnvFile()` 的 `(DateTime.now() - DateTime.UnixEpoch).toMilliseconds()`，`:212-213`；计数器由 `envWriteMutex` 保护）。`rename(..., overwrite: true)`（`:255`）保留。
3. **新增 `removeEnvKeys(path, keys)`**：读全文→解析→删除匹配 key 的行→序列化→`atomicWriteFile`，供 `Gateway.unset()` 使用（`config unset` 现状写空字符串 `config_cli.cj:133`，改为真正移除键行）。
4. **保留** `backupEnvFile()`/`restoreBackup()`（`:210-234`）作批量回滚设施。
5. **不碰** `readAllEnvValues()`/`parseEnvFile()`/`serializeEnvFile()` 既有语义（CMP-2/5）。

## 3.6 生效状态机（REQ-SCFG-003）

```
        Gateway 写入声明层
               │
               ▼
        declared_value 更新（敏感项写掩码）
        declared_hash = SHA256(真值)
               │
               ├─ TriggerSource.Startup（启动对账·有变更键）──► effective_value = declared_value, pending_restart = false
               │                                      （syncFromFileSystem 内，仅进入 handler 的有变更键，含非白名单与敏感键）
               ├─ reconcileStartup()（启动全量对账·一次性；P0/T-012，与异步投影串行）──► effective_value = declared_value, pending_restart = false
               │                                      （WHERE env_key IS NOT NULL；覆盖指纹未变的存量键，含敏感键）
               ├─ 热刷新命中且 reload 成功 ──► effective_value = declared_value, pending_restart = false
               │                                （状态：effective）
               └─ 未命中 / reload 失败 ──► 保留旧 effective_value, pending_restart = true
                                            （状态：declared → pending_restart）
```

- **启动对账（R2）**：`TriggerSource.Startup` 同步时，**进入 handler 的键（即有变更键）** `effective_value = declared_value`、`pending_restart = false`（`main()` 在启动早期已 `Config.env.load()`，声明值即生效值）；该规则覆盖非白名单键与敏感键，解决"重启后管理页永久显示需重启生效"的问题；敏感键恒待重启的例外说法作废。全量覆盖（指纹未变的存量键）由下一条 `reconcileStartup()` 承担，两者互补。
- **启动全量对账（N1，阶段归属 v1.3/N9 纠偏为 P0）**：`SyncManager.cj:113-116` 只对 changes 调 handler，`detectChanges()` 指纹未变的存量键不会进入 `syncFromFileSystem`；故在启动编排完成后的 `main.cj` 另调一次性 `ConfigSyncHandler.reconcileStartup()`，执行 `UPDATE config SET effective_value = declared_value, pending_restart = false WHERE env_key IS NOT NULL`（敏感键两列均为 `***`）。**方法本体属 P0：实现并入 T-012（P0），调用在 T-018 步骤 6（P0）；T-012 在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`（该类已存在，不新建、不替换），T-022（P1）在既有类上补全 `implements` 与 8 个契约成员，不做破坏性替换**；T-023（P1）仅保留 handler 级 Startup 分支、不再重复实现该方法。时序上**不塞进 handler、不依赖 changes 是否为空，但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**；与上述 Startup 分支互补。`SyncManager` 保持零改动、CMP-3 零回归，不取"强制全量 Modified"方案。
- 状态只在 `declared → effective` 或 `declared → pending_restart` 之间单向流转；禁止从 `effective` 无依据回退（EARS-SCFG-003-04/06）。
- `pending_restart=true` 时管理页持续显示"已保存，需重启生效"（EARS-SCFG-003-04、EARS-SCFG-009-02）。
- 生效值仅在投影刷新成功后更新为声明值（EARS-SCFG-003-03）；失败时保留原值并维持待重启（EARS-SCFG-008-04）。
- 三态列均可独立查询（EARS-SCFG-003-06）。
- **`pending_restart` 与 `sync_status` 正交关系不变**：前者表"生效投影是否已采用新值"，后者表"展示投影是否已同步"；启动对账只重置前者，不动后者（D1）。

## 3.7 PC env-generator 改造（P0）

`env-generator.ts` 改造为"先合并、后落盘"：
```
模板内容 generate() ──► parseTemplateKeys() ──► 模板键值 Map
目标 .env 现状 ─────────────────────────────────► 基线 Map
                       mergeIncremental(基线, 模板)
                              │ 规则见 D2（只补缺失键 / 空值可补 / 已有非空值不覆盖 / 保留未声明键 / 一次提交）
                              ▼
                  runtime + web-admin: 本地 merge helper 落盘（PC 跨进程不调 Gateway）
                              │
                              ▼
                  runtime 启动 syncAll(Startup) + .env 指纹检测 ──► 补齐 config 投影
```
三处调用点（`:245`、`:259`、`:294`）全部替换为本地 merge helper。**PC 侧不引入任何跨语言敏感清单**（不生成 TS 常量、不做构建期双端同步）：靠"只补缺失键、已有非空值一律不覆盖"天然保护基线真实密钥，敏感判定唯一源永久留在 Cangjie `SensitiveKeyRule`（MNT-2）。PC 先写 `.env` 再拉起 runtime，投影由 runtime 启动补齐，不新增 HTTP 端点。

## 3.8 入口收敛映射表（REQ-SCFG-004）

| # | 入口（现状） | 代码依据 | 改造后调用 | 备注 |
|---|---|---|---|---|
| 1 | 人工直接改 `.env` | 外部行为 | 下轮 `SyncScanJob` 经 config handler detectChanges 投影 | 无法拦截，靠指纹检测补投影 |
| 2 | PC `generateAndSave` / `generateForRuntime` / `generateForWebAdmin` | `env-generator.ts:245/259/294` | 本地 merge helper（只补缺失键 / 空值可补 / 不覆盖已有非空值） | D2，P0 必改；PC 跨进程不调 Gateway，投影由 runtime 启动补齐 |
| 3 | `/config/add`、`/config/edit`、`/config/del` | `ConfigRoute.cj:27-29`；`ConfigController.cj:73` | `env_key` 非空 → Controller 转 `Gateway.write/unset`；`env_key` 为 NULL → **保留表内 CRUD** | 存量 UI 配置项（如 seed `upload`/`wechat`，`sql:17374-17375`）`env_key` 为 NULL，无键可写 `.env`，须保留表内 CRUD；非空键才走 Gateway 写 `.env`，与"展示投影不得作为真值来源"不矛盾 |
| 4 | `/config/batch`、`/config/import` | `ConfigRoute.cj:55-56`；`ConfigController.cj:880-941/1015` | `Gateway.writeBatch()` | 一次原子提交 |
| 5 | `POST /config/key/:key` | `ConfigRoute.cj:58`；`ConfigController.cj:830-864` | `Gateway.write(source=Api)` | 不再直接调 `ConfigService.updateConfigByKey` 写库 |
| 6 | CLI `config set` / `unset` | `config_cli.cj:111-140` | `Gateway.write/unset(source=Cli)` | `unset` 改为真删键行 |
| 7 | CLI `config sync from-env` | `config_cli.cj:201-220` | 转 `SyncManager.syncFromFileSystem("config", ...)` / `syncAll` | 保留命令名与输出格式（CMP-5），可扩展 `to-fs`/`all` 方向 |
| 8 | `ConfigSyncHandler.startupSync()` | `main.cj:285-300` | 删除独立 spawn，由 `syncAll(Startup)` 覆盖 | 消除双链路（EARS-SCFG-006-08） |
| 9 | `ConfigService.updateConfigByKey()` / `batchUpdateConfigs()` | `ConfigService.cj:1011-1063` | 转纯转发 Gateway | 堵 `:1037` 明文缺口、修伪批量 |
| 10 | **审计中间件 `operate_log.params`**（P0 旁路） | `OperateLogMiddleware.cj:26` 取全量 query+body、`:93-95` 写 `_body` 原文；`OperateLogService.cj:982` 原样落库；`params text NOT NULL`（`uctooDB.sql:6174`）；全局挂载 `main.cj:538-541` | 配置写入路由（`/uctoo/config/` 下 `add|edit|del|key|batch|import`）**不记 `_body` 原文**（改记字段名+掩码或 `{}`）+ 中间件按 `SensitiveKeyRule` 对 JSON/表单字段脱敏（A+B 组合，§7.4.5） | 权威审计为 `sync_log`；`operate_log` 对配置路由降级为路由级记录（无 body）；历史数据清理**待人工决策**；验收：写敏感键后 `params` 真值出现次数=0（含 batch/import） |

**收敛判据（MNT-1）**：静态检索 `ConfigService`/`ConfigController`/`config_cli`/`env-generator` 中直接 `ORM.executor().updateConfig/insertConfig` 写值路径数须为 0（Gateway 与 config handler 投影写除外，且后者在 SyncContext 内）。**例外**：`env_key IS NULL` 的存量 UI 配置表内 CRUD（§3.8 #3，如 seed `upload`/`wechat`）按既有设计保留表内 CRUD，不计入旁路数；`sync_log` 写入与审计中间件记录属审计路径，不计入配置写值路径。

---

# 4. 数据设计

## 4.1 逻辑数据模型

| 对象 | 语义 | 关键约束 |
|---|---|---|
| ConfigItem | 配置项（对应 config 表一行 + `.env` 一个键） | env_key 全局唯一且稳定；同一键跨入口指向同一项 |
| Declaration | 声明层真值（`.env`） | 敏感真值唯一归属；非敏感真值可镜像到投影 |
| Projection | 展示投影（config 表） | 敏感值只存掩码；不得成为真值来源 |
| EffectiveState | 三态（declared/effective/pending_restart） | 可独立查询；不由时间戳推导 |
| SyncMeta | source_path/sync_status/last_sync_at | 对齐 agents 三件套；`env_key` 作幂等键 |
| Audit | **复用既有 `sync_log`**（`uctooDB.sql:7355-7389`）：`source_path=env_key`、`creator`=用户 UUID、`status=success/failed`、`error_detail` | 每次写入在 `sync_log` 落一条，可按 `source_path=env_key` 检索操作人与结果（SEC-5/MNT-5）；本期不新增审计列/表（N2 撤回扩表） |

## 4.2 config 表补列字段定义（8 列 + 索引确认）

> 基线：`sql/public202609152318.sql:17325-17347` 现有 21 列。下表 8 列为新增（幂等唯一索引 `idx_config_env_key` 已存在，只做确认、不新建，见 D4 / §4.4），类型与 agents/agent_skills 三件套对齐，列注释按工程风格写。

| # | 列名 | 类型 | 默认/约束 | 注释（COMMENT） | 需求 |
|---|---|---|---|---|---|
| 1 | `source_path` | `varchar(512)` | NULL | 同步首要数据唯一标识；config 为伪路径，值等于 env_key | REQ-SCFG-006 / D4 |
| 2 | `sync_status` | `varchar(32)` | `DEFAULT 'pending'` | 配置投影同步状态：pending/synced/error | REQ-SCFG-006 |
| 3 | `last_sync_at` | `timestamptz(6)` | NULL | 最近一次投影同步时间（与 agents 对齐） | REQ-SCFG-006 |
| 4 | `declared_value` | `varchar` | NULL | 声明值展示形态；敏感项固定为 `***` | REQ-SCFG-003 |
| 5 | `effective_value` | `varchar` | NULL | 生效值展示形态；敏感项固定为 `***` | REQ-SCFG-003 |
| 6 | `pending_restart` | `bool` | `DEFAULT false` | 声明值与生效值不一致且需重启时为 true | REQ-SCFG-003 |
| 7 | `declared_hash` | `varchar(64)` | NULL | 声明真值的单向指纹（SHA-256），用于敏感键变更检测，不落明文 | REQ-SCFG-002 / §3.2.3 |
| 8 | `write_source` | `varchar(32)` | NULL | 最近一次写入来源（DB 字符串统一小写，共 9 值）：api/cli/admin_crud/pc_env_generator/import/batch/manual_file/startup/sync_job；由 `WriteSource.toDbValue()` 生成，详见 §3.1.1 | REQ-SCFG-001 / SEC-5 |
| — | `idx_config_env_key`（既有，非新增） | — | `UNIQUE(env_key) WHERE env_key IS NOT NULL`（含软删行） | 已存在，只确认不新建；幂等唯一性由既有索引 + D4"复活软删行"保证 | REQ-SCFG-006 / D4 |

**本期维持 8 列（N2 撤回扩表）**：不新增 `operator_id`、不新建审计表；操作人/结果/失败详情审计复用既有 `sync_log`（字段映射与三处既有缺陷修复见 §7.4）。`config.write_source` 列保留：按行展示来源无需 join `sync_log`；`sync_log` 承担历史审计 + 操作人 + 失败详情，二者职责不同，不算重复建设。

**保留列不改**：`last_synced_at`（`:17346`，注释"config表与.env文件最后一致的时间"）语义与值均不变（CMP-2）；`value`（`:17331`）继续作为既有展示值列，与新增三态列并存，P0 期间 `value` 与 `declared_value` 对非敏感键保持一致，敏感键同为 `***`。`id`（uuid 主键）、`created_at`/`updated_at`/`deleted_at` 均不动。

## 4.3 复用不成立论证（铁律 9）

| 新增项 | 尝试复用的现有列 | 为什么不成立 |
|---|---|---|
| `source_path` / `sync_status` / `last_sync_at` | `last_synced_at`（`sql:17346`） | 它是单一标量时间戳，只记"最后一致时间"，无唯一键、无状态机、无幂等键；handler 模型需要"文件→实体"首要标识 + `pending/synced/error` 状态机 + 幂等键，标量时间承载不了（spec §6.4 已论证） |
| `declared_value` / `effective_value` / `pending_restart` | `value`（`sql:17331`） | `value` 是单列，无法同时表达"声明值"与"生效值"两个并存且可能不一致的语义，也没有任何"待重启"信号；三态需要独立维度 |
| `declared_hash` | `last_synced_at` / `value` | 时间戳不是值指纹，无法检测"手动改 `.env` 但内容未变时间变了"或反向；`value` 对敏感项是掩码，无法做真值比对；只有单向指纹能在不落明文前提下检测敏感键变更 |
| `write_source` | `sync_log.creator` / `config.last_synced_at` | `config` 表现有列无 `creator`，`last_synced_at` 记"何时"；SEC-5/MNT-5 要求每次写入可追溯来源标识，补 `write_source` 承载"从哪个入口"，操作人复用 `sync_log.creator` |
| `operator_id`（**本期不新增**） | `sync_log.creator`（uuid，`uctooDB.sql:7366`） | 操作人审计由既有 `sync_log` 承载，无需在 `config` 表新增列；N2 已撤回扩表，DDL 维持 8 列。复用前须修 `SyncLogService.cj:36` 写死非 UUID 值等三处缺陷（§7.4） |
| `env_key` 唯一索引 | —— | 事实更正：`idx_config_env_key` 已存在（`sql:61001-61003`、`uctooDB.sql:2035`、`config_table_extension.sql:49`），无需新增；故本项不构成"复用不成立"的新增项，§4.2 已改为"索引确认"。幂等唯一性由既有索引保证，软删键复用按 D4"复活软删行"处理 |

## 4.4 增量 DDL 脚本建议

**路径**：`sql/incremental/20261130_config_sync_metadata.sql`（遵循 `sql/incremental/` 既有脚本命名与 BEGIN/COMMIT 风格，样例 `sql/incremental/goai2026_p1_verification_records.sql`）。

```sql
-- system-config-sync-v1：config 表同步/生效元数据增量 DDL
-- 遵循铁律 9/14：幂等 IF NOT EXISTS；禁止 DROP / CREATE 表；执行后 loaddbinfo → crudgen/plugingen → crudweb
-- 唯一索引 idx_config_env_key 已存在（谓词 WHERE env_key IS NOT NULL，含软删行）；本脚本只确认、不新建
BEGIN;

ALTER TABLE "public"."config"
    ADD COLUMN IF NOT EXISTS "source_path" varchar(512) COLLATE "pg_catalog"."default",
    ADD COLUMN IF NOT EXISTS "sync_status" varchar(32) COLLATE "pg_catalog"."default" DEFAULT 'pending'::character varying,
    ADD COLUMN IF NOT EXISTS "last_sync_at" timestamptz(6),
    ADD COLUMN IF NOT EXISTS "declared_value" varchar COLLATE "pg_catalog"."default",
    ADD COLUMN IF NOT EXISTS "effective_value" varchar COLLATE "pg_catalog"."default",
    ADD COLUMN IF NOT EXISTS "pending_restart" bool DEFAULT false,
    ADD COLUMN IF NOT EXISTS "declared_hash" varchar(64) COLLATE "pg_catalog"."default",
    ADD COLUMN IF NOT EXISTS "write_source" varchar(32) COLLATE "pg_catalog"."default";

COMMENT ON COLUMN "public"."config"."source_path" IS '同步首要数据唯一标识；config 为伪路径，值等于 env_key';
COMMENT ON COLUMN "public"."config"."sync_status" IS '配置投影同步状态：pending/synced/error';
COMMENT ON COLUMN "public"."config"."last_sync_at" IS '最近一次投影同步时间';
COMMENT ON COLUMN "public"."config"."declared_value" IS '声明值展示形态；敏感项固定为***';
COMMENT ON COLUMN "public"."config"."effective_value" IS '生效值展示形态；敏感项固定为***';
COMMENT ON COLUMN "public"."config"."pending_restart" IS '声明值与生效值不一致且需重启时为true';
COMMENT ON COLUMN "public"."config"."declared_hash" IS '声明真值的SHA-256指纹，用于变更检测，不落明文';
COMMENT ON COLUMN "public"."config"."write_source" IS '最近一次写入来源标识';

-- 存量回填分两步、顺序不可颠倒（N4）：先按 D3 的 12 关键词标敏感，再按 is_sensitive 洗三列。
-- 步骤①：先标敏感（关键词命中但 is_sensitive 为 NULL/false 的历史行必须先补齐标记）
UPDATE config SET is_sensitive=true WHERE env_key ILIKE ANY (ARRAY['%API_KEY%','%SECRET%','%PASSWORD%','%PASSWD%','%TOKEN%','%PRIVATE_KEY%','%ACCESS_KEY%','%AUTH_CORE%','%ENCRYPTION_KEY%','%ENC_KEY%','%DATABASE_URL%','%CONNECTION_URL%']);

-- 步骤②：后洗值——敏感行 value/declared_value/effective_value 统一洗成 ***；非敏感行 declared_value=value、
--         effective_value=value、pending_restart=false；declared_hash 不在 SQL 伪造，留空由首次 detectChanges() 补齐
UPDATE "public"."config"
   SET "source_path" = "env_key",
       "value"           = CASE WHEN "is_sensitive" THEN '***' ELSE "value" END,
       "declared_value"  = CASE WHEN "is_sensitive" THEN '***' ELSE "value" END,
       "effective_value" = CASE WHEN "is_sensitive" THEN '***' ELSE "value" END,
       "pending_restart" = false,
       "sync_status" = 'synced',
       "write_source" = 'manual_file'
 WHERE "env_key" IS NOT NULL AND "source_path" IS NULL;
-- 注：回填 write_source='manual_file' 即 WriteSource.ManualFileEdit.toDbValue()，不新增 Legacy 枚举值

COMMIT;

-- 执行后核查 SQL（N4）：按 12 关键词检索仍未被标敏感的行，输出清单人工确认后补标并洗值。
-- 预期：结果为空；非空则逐行确认是否确为敏感键，确认后执行步骤①+②补齐。
SELECT env_key, is_sensitive, value, declared_value, effective_value
  FROM public.config
 WHERE env_key IS NOT NULL
   AND is_sensitive IS NOT TRUE
   AND (env_key ILIKE '%API_KEY%' OR env_key ILIKE '%SECRET%' OR env_key ILIKE '%PASSWORD%'
     OR env_key ILIKE '%PASSWD%' OR env_key ILIKE '%TOKEN%' OR env_key ILIKE '%PRIVATE_KEY%'
     OR env_key ILIKE '%ACCESS_KEY%' OR env_key ILIKE '%AUTH_CORE%' OR env_key ILIKE '%ENCRYPTION_KEY%'
     OR env_key ILIKE '%ENC_KEY%' OR env_key ILIKE '%DATABASE_URL%' OR env_key ILIKE '%CONNECTION_URL%')
 ORDER BY env_key;

-- 既有唯一索引确认（一次性留档，不作为 DDL 步骤，不阻塞执行）：
--   SELECT to_regclass('public.idx_config_env_key');
--   SELECT env_key, count(*) FROM public.config WHERE env_key IS NOT NULL GROUP BY env_key HAVING count(*) > 1;
-- 唯一索引已由既有脚本建立，禁止新建 idx_config_env_key_active（重复索引）；软删键复用按 D4"复活软删行"处理。
```

> 注意：① 回填**顺序不可颠倒**——若只按 `is_sensitive=true` 洗值，关键词命中但标记缺失的历史行会把明文复制进 `declared_value`/`effective_value`（REL-1 破功）；必须先跑步骤①标敏感、再跑步骤②洗三列，并以上述核查 SQL 的输出清单人工确认兜底。② `declared_hash` 回填需从 `.env` 真值计算，不能在纯 SQL 中伪造；**留空**由首次 `detectChanges()` 补齐（首次扫描将存量行判为 Modified，幂等 upsert 不新增行）。③ 存量重复核对降级为"一次性确认查询 + 留档"（见索引确认两条 SELECT），仅当查询显示索引缺失（说明生产库未应用 `config_table_extension.sql`）时才恢复"先去重、后建索引"流程（该降级取定见 `_brief.md` v1.1 决策表"两个人工阻塞项取定"）。

## 4.5 数据关系与约束

- `config.env_key` ↔ `.env` 键：1:1，幂等键；`source_path` 与 `env_key` 同值（伪路径）。
- `config` ↔ `llm_channel`：**无关联、无外键、无引用**；配置治理不得读写通道密钥（SEC-3）。
- 软删除：`deleted_at` 沿用既有约定；`Gateway.unset()` 置 `deleted_at` 并从 `.env` 删除键行。
- **唯一性（既有索引）**：`idx_config_env_key` 已存在，谓词 `WHERE env_key IS NOT NULL` **含软删行**；重复同步 upsert 不新增行（REL-5）。因软删行仍占唯一位，`Gateway.set()` 同键复用须走 D4"复活软删行"（查含软删行 → 清 `deleted_at` → 更新值），不新插行。

## 4.6 DB 变更流程约束（铁律 14）

1. 人工执行 `sql/incremental/20261130_config_sync_metadata.sql`（本设计不执行）。
2. 执行后依次 `loaddbinfo → crudgen/plugingen → crudweb` 重新生成 Models/DAO/Route/Controller。
3. 新列的读写代码写在 `//#endregion AutoCreateCode` 之后的自定义区；生成区内改动会被覆盖。
4. 补权限登记（config 表相关 `permissions` 记录如需调整，参照 `sql/incremental/observability_timeline_permissions.sql` 写法）。
5. CMP-4 判据：脚本中 `DROP`/`CREATE TABLE` 出现次数为 0。

---

# 5. API 设计

## 5.1 ConfigWriteGateway 内部接口（Cangjie 契约）

| 方法 | 入参 | 返回 | 语义 |
|---|---|---|---|
| `write` | `envKey, value, source, operatorId: String?` | `APIResult<ConfigWriteResult>` | 单键写入，4 环节强制顺序 |
| `writeBatch` | `items[], source, operatorId: String?` | `APIResult<Array<ConfigWriteResult>>` | 批量校验+敏感判定，一次 `.env` 提交 |
| `unset` | `envKey, source, operatorId: String?` | `APIResult<ConfigWriteResult>` | 真删 `.env` 键行 + config 软删 |

`operatorId` 用户入口传 UUID、PC/启动/定时传 `None`；三个方法均在环节④接入 `sync_log` 审计（§7.4）。**模板合并死 API 已删除**（N6：PC 不调、无消费者，D2 由本地 merge helper 承担）；相应结果值对象一并删除，Gateway 仅保留上述三个写方法。

## 5.2 config handler 接入 SyncManager 的调用链

```
管理页 /config/edit ──► ConfigController.edit ──► ConfigWriteGateway.write ──► .env + config 投影
                                                      │（投影写在 SyncContext 内，AOP 跳过）
启动 ──► main.cj:279 initialize(..., envFilePath) ──► setupHandlers() add "config"
     ──► syncAll(Startup) ──► ConfigSyncHandler.detectChanges() ──► 每 key 一个 FileChange
                            ──► syncFromFileSystem(envKey, context) ──► 投影 upsert

ConfigDAO.update* ──► SyncInterceptor.after() ──► determineEntityType=config
                   ──► extractIdFromArgs → ConfigPO.envKey
                   ──► spawn SyncManager.syncToFileSystem("config", envKey, Business)
                   ──► ConfigSyncHandler.syncToFileSystem → 投影校准（不写 .env）
```

## 5.3 `/sync/*` 复用与边界

| 方法 | 路径（保持 URL 不变） | config 扩展方式 |
|---|---|---|
| GET | `/api/v1/uctoo/sync/summary` | 汇总中自动包含 `entityType=config` 的状态 |
| GET | `/api/v1/uctoo/sync/status/:entityType` | `entityType=config` 返回 config 投影状态（含三态） |
| POST | `/api/v1/uctoo/sync/from-fs` | body/query 传 `entityType=config` + `sourcePath=<env_key>`；全量用 `/sync/all` |
| POST | `/api/v1/uctoo/sync/to-fs/:entityType/:entityId` | `:entityType=config`、`:entityId=<env_key>`，执行投影校准 |
| POST | `/api/v1/uctoo/sync/all` | 无需参数，handler 列表含 config 即自动覆盖 |
| GET | `/api/v1/uctoo/sync/logs` / `health` | 不变 |

**已知限制（不修改既有代码）**：`SyncManager.syncFromFileSystem()` 在 `sourcePath` 为空时只同步第一个 change（`:64-70`），因此 config 的单键手工同步**必须显式传 env_key**；全量走 `/sync/all`。该限制列入 §9 风险，不在本工程改 `SyncManager` 既有逻辑（CMP-3）。

## 5.4 `/config/*` 边界划分

| 路径 | 改造前 | 改造后 | 响应兼容 |
|---|---|---|---|
| `POST /config/add` | 直接写 config 表 | 转 `Gateway.write` | 保持原响应结构 |
| `POST /config/edit` | 只改 config 表 | 转 `Gateway.write`（真值写 `.env`） | 保持原响应结构 |
| `POST /config/del` | 只改 config 表 | 转 `Gateway.unset` | 保持原响应结构 |
| `POST /config/batch` | `batchUpdateConfigs` 逐条写 | 转 `Gateway.writeBatch` | 保持原响应结构 |
| `POST /config/import` | 直接写 config 表 | 转 `Gateway.writeBatch` | 保持原响应结构 |
| `GET /config/key/:key` | 返回 ConfigPO JSON | 增加 `declaredValue`/`effectiveValue`/`pendingRestart`/`syncStatus` 字段；敏感项全掩码 | 原字段保留（CMP-5/6） |
| `POST /config/key/:key` | `ConfigService:1037` 明文写库 | 转 `Gateway.write(source=Api)` | 保持原响应结构 |
| `GET /config/metadata` 等 | 不变 | 不变 | 不变 |

**边界原则**：`/config/*` 负责"受理用户意图 + 展示"，`Gateway` 负责"真值写入 + 敏感判定 + 投影刷新"；`/sync/*` 负责"编排同步触发"，三条路径最终汇聚到同一 Gateway / config handler，不出现第四条写路径。

## 5.5 管理页三态查询（P3，REQ-SCFG-009）

`GET /config/key/:key` 与列表接口返回体（敏感项字段均为 `***`）：
```json
{
  "data": {
    "envKey": "CHANNEL_PROBE_INTERVAL_SEC",
    "value": "3600",
    "declaredValue": "3600",
    "effectiveValue": "3600",
    "pendingRestart": false,
    "syncStatus": "synced",
    "sensitive": false,
    "editable": true
  }
}
```
敏感项示例（运行期写入、未热刷新后的状态）：`{"envKey":"AUTH_CORE_SECRET","value":"***","declaredValue":"***","effectiveValue":"***","pendingRestart":true,"sensitive":true,"editable":false}`；启动对账（§3.6）后同类键的 `pendingRestart` 为 `false`。管理页对 `sensitive=true` 的行渲染只读控件，禁止回传掩码作写入值（EARS-SCFG-009-03/04）。

**掩码格式统一（R6）**：`ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`）原用"前 4 + `****` + 后 4"格式，被 `getConfigByKey`/`getConfigsByGroup`/`getAllConfigs`（`:942-985`）使用，与 D3 的 `SENSITIVE_MASK = "***"` 冲突——既破坏 MNT-2"敏感判定实现位置数=1"，又可能出现对 `***` 二次掩码的全星号串，或"前 4 + 星号 + 后 4"的第二种格式。取定：**删除该方法或改为委托 `SensitiveKeyRule.mask()`**，全链路掩码统一为 `***`；上述示例及各接口响应中禁止出现全星号串、"前 4 + 星号 + 后 4"等第二种掩码格式（T-010/T-035）。

## 5.6 CLI 兼容

`config sync from-env` 保留命令名与输出文案（`config_cli.cj:207-215`），内部改为经 `SyncManager` 触发 config 投影同步；其返回值来源为更名后的 **`ConfigSyncReport`**（`successCount/totalCount/failedCount/details/envKey` 同名字段，原 `SyncResult` 已让名给框架契约类型，见 §3.2.1）。可选新增 `to-fs`/`all` 方向，未知方向仍返回原提示（`:216-218`），静默行为变更为 0（CMP-5）。

---

# 6. 接口设计（内部/外部汇总）

## 6.1 内部接口

| 接口 | 定义点 | 关键约束 |
|---|---|---|
| `ConfigWriteGateway` | 新增 `ConfigWriteGateway.cj` | 所有配置写入的唯一入口；4 环节顺序不可跳 |
| `SensitiveKeyRule.isSensitive(key)` | 新增 `SensitiveKeyRule.cj` | 敏感判定唯一定义点；12 关键词写死 |
| `HotRefreshRegistry.canHotRefresh/refresh` | 新增 `HotRefreshRegistry.cj`（P2） | 白名单 4 键；reload 闭包可重复调用 |
| `SyncHandler`（既有，不改） | `SyncHandler.cj:6-19` | config 实现全部 8 个成员（4 prop + 4 func），不加新方法 |
| `SyncContext`（既有，不改） | `SyncContext.cj:5-35` | Gateway 投影写、同步回写均进入上下文 |
| `EnvFileService.writeEnvKeyValues/removeEnvKeys` | `EnvFileService.cj:175-208` + 新增 | 批量一次提交；唯一 tmp + 写互斥 |

## 6.2 外部接口

- HTTP：`/sync/*`（5 个既有端点 + config 范围扩展）、`/config/*`（URL 不变，内部转 Gateway，响应增三态字段）。
- CLI：`config set/unset/sync`（保留命令名），新增方向可选。
- PC：`env-generator` 三处落盘点改为 merge helper；runtime 侧经 Gateway。
- 数据库：增量 DDL 脚本（人工执行）；`llm_channel` 无接口暴露给配置治理。

---

# 7. 安全设计

## 7.1 敏感值单向门的强制校验点

| # | 强制校验点 | 代码落点 | 拦截的问题 |
|---|---|---|---|
| S1 | `Gateway.write/writeBatch/unset` 统一调用 `SensitiveKeyRule.isSensitive` | `ConfigWriteGateway.cj` | 所有入口判定一致（EARS-SCFG-002-04/05） |
| S2 | `ConfigService.updateConfigByKey()` 改为纯转发，**删除** `entity.value = Some(value)`（`ConfigService.cj:1037`） | `ConfigService.cj:1011-1048` | 堵住 API/CLI/batch 明文落库缺口（research 新发现一） |
| S3 | `batchUpdateConfigs()` 转 `Gateway.writeBatch`，删除逐条调用（`:1053-1058`） | `ConfigService.cj:1050-1063` | 修伪批量与并发丢更新（research 新发现二） |
| S4 | `ConfigSyncHandler` 私有 `isSensitiveKey`（`:267-273`）删除，改引用单点规则 | `ConfigSyncHandler.cj` | MNT-2 判定单点 |
| S5 | 投影写库时，敏感键 `value`/`declared_value`/`effective_value` 一律 `SENSITIVE_MASK`，`config_type='password'` | `ConfigWriteGateway` + `ConfigSyncHandler` | REL-1/SEC-1/SEC-4 明文零落库 |
| S6 | `.env` 写入前断言：命中敏感且 `value == "***"` → 拒绝 | `ConfigWriteGateway` 环节② | SEC-2 禁止掩码回写 |
| S7 | `config handler.syncToFileSystem` 读到掩码一律跳过回写 | `ConfigSyncHandler.syncToFileSystem` | EARS-SCFG-002-02 禁止展示投影作真值源 |
| S8 | 管理页响应统一 `toSafeVO()`：敏感项全字段掩码、`editable=false` | `ConfigController` 展示路径 | SEC-4 / EARS-SCFG-009-05 |
| S9 | 写入审计复用 `sync_log`：`source_path=env_key`、`creator`=用户 UUID（PC/启动/定时 NULL）、`status=success/failed`、`error_detail` 禁拼真值 | `ConfigWriteGateway` 环节④ + config handler 投影成功/失败处 | SEC-5 / MNT-5 覆盖率 100%；`config.write_source` 列保留仅供按行展示 |
| S10 | `LLM_CHANNEL_*` 前缀直接拒绝写入 | `ConfigWriteGateway` 环节② | SEC-3 / REQ-SCFG-010 边界 |
| S11 | `Config.env.load()` 明文日志**不豁免、P0 顺带修**：`config.cj:54` 只记录 key 或计数（不拼 value），`skill_cli.cj:32` 不打印明细 | `src/config/config.cj:54`、`src/cli/skill_cli.cj:32` | 消除 skill CLI 明文密钥输出（K11；Web 启动路径 `main.cj:1138` 丢弃返回值未打印，实际泄漏点在 skill CLI） |

## 7.2 `llm_channel` 边界

- 配置治理全链路（Gateway / config handler / Interceptor / Controller / CLI / PC merge）**不 import、不引用** `LlmChannelDAO`/`LlmChannelService`/`secret_crypto` 中任何密钥读写 API；静态检索计数为 0（SEC-3）。
- `*_API_KEY` 类配置键只按 D3 敏感规则处理（`.env` 真值 + config 掩码），**不得**作为通道密钥真相源（EARS-SCFG-010-03/04）。注意：`CHANNEL_PROBE_*` 是探活参数而非密钥，不在禁用范围（D1 白名单）。
- 通道密钥解析继续走既有专用路径（`secret_crypto.cj:29`、`model_manager.cj:134-137`、`cordis_host_services.cj:173`），本工程不改变其存储与解析方式。

## 7.3 敏感清单单点与掩码规则

见 D3。禁止任何入口自行实现 `contains` 判定；`SensitiveKeyRule` 是唯一定义点。掩码常量 `SENSITIVE_MASK = "***"` 与 `ConfigSyncHandler.cj:257` 既有值一致，不引入新占位格式。

## 7.4 审计与可追溯（复用 `sync_log` + 堵 `operate_log` 明文旁路）

### 7.4.1 两表分工与列职责

- **`sync_log`（权威审计）**：`uctooDB.sql:7355-7389`。每次配置写入落一条，承载来源 + 操作人 + 结果 + 失败详情；可按 `source_path=env_key` 检索到本次写入与操作人。
- **`operate_log`（路由级记录）**：`uctooDB.sql:6169-6197`，由 `OperateLogMiddleware` 全局挂载（`main.cj:538-541`）自动写入。对配置写入路由（`/uctoo/config/` 下 `add|edit|del|key|batch|import`）**降级为路由级记录，不记 body 原文**，不作为配置审计的真相源（N8）。
- **`config.write_source` 列保留**：按行展示来源无需 join `sync_log`；`sync_log` 承担历史审计 + 操作人 + 失败详情，二者职责不同，不算重复建设。本期 DDL 维持 **8 列**，不新增 `operator_id`（N2 撤回扩表）。

### 7.4.2 `sync_log` 字段映射（Gateway 每次写入落一条）

| 字段 | 配置写入取值 | 说明 |
|---|---|---|
| `entity_type` | `config` | 扩展既有注释（agent/agent_skill）即可，**无 DDL** |
| `source_path` | `env_key` | 与 config 投影伪路径一致（D4） |
| `operation` | `create` / `update` / `delete`（`unset`） | 复用既有枚举语义 |
| `direction` | `fs_to_db` | 声明层 `.env` → 展示投影 config |
| `status` | `success` / `failed` | 统一 DDL 注释口径，**不用 `error`** |
| `message` | 如 `config write via api/cli/pc/sync; sensitive=true/false` | 只记来源/敏感标记，**禁止拼接真值** |
| `error_detail` | 错误码 + 脱敏消息（错误码 + 规则名） | **禁止拼接真值**，见 7.4.4 |
| `sync_source` | `business` / `sync_system` / `manual` / `startup` | 与 `WriteSource.toDbValue()` 对照映射见 §3.1.1；取值域不同但同源可追溯 |
| `duration_ms` | 写入门耗时 | 可空 |
| `creator` | API/CLI/管理页传用户 UUID；PC/启动/定时传 NULL（`None`） | uuid 列（`uctooDB.sql:7366`），不可写非 UUID 字符串 |

用户 ID 由 Controller 从 `req.getLocals("userId")` 取得（`ConfigController.cj:832-841`）后透传 Gateway 的 `operatorId`；非用户入口显式传 `None`。

### 7.4.3 复用前必须修的三处既有缺陷（纳入任务）

1. **`creator` 写死且非法**：`SyncLogService.cj:36` 固定 `po.creator = Some("sync_system")`，而 `sync_log.creator` 为 `uuid`（`uctooDB.sql:7366`），写非 UUID 会触发 SQL 异常并被 `catch` 吞掉，表现为"日志静默丢失"。修法：`createLog` 增 `creator: Option<String>` 参数，非用户入口传 `None`，用户入口传 UUID。
2. **`createLog` 无调用点**：该服务目前未被任何 handler 调用（仅 `SyncRoute` 构造了 service）。修法：Gateway 环节④与 config handler 投影成功/失败处显式接入；审计写失败不影响主流程（try/catch）。
3. **失败状态口径冲突**：`SyncLogService.cj:118` 按 `status='error'` 查失败，DDL 注释为 `success/failed`。修法：统一为 `failed` 并同步改查询（§7.4.2 映射表已取 `failed`）。

### 7.4.4 失败消息脱敏

`ConfigValidator.cj:62/74/85/104/144/148` 共 **6 处**失败消息拼接 `${value}`（review 第九节仅列 3 处，实际为 6 处）。写入 `error_detail` 或返回调用方前**必须脱敏**：对敏感键只记错误码 + 规则名，禁止携带真值。

### 7.4.5 `operate_log.params` 明文旁路修复（N8）

- **证据链**：`OperateLogMiddleware.cj:26` 无条件取全量 query + 请求体，`:93-95` 把 `req.body` 原文以 `_body` 写入参数串，`OperateLogService.cj:982` 原样落库；`params text NOT NULL`（`uctooDB.sql:6174`）无长度限制、无脱敏；中间件全局挂载（`main.cj:538-541`），覆盖全部 `/config/*` 写接口。即使 `config` 投影全是 `***`，该表仍可能保存完整密钥，SEC-1/REL-1 实际不成立。
- **修复取 A+B 组合**：① `OperateLogMiddleware` 对配置写入路由（`/uctoo/config/` 下 `add|edit|del|key|batch|import`）**不再记录 `_body` 原文**，改记字段名 + 掩码或 `{}`；② 中间件内按 `SensitiveKeyRule` 对 JSON/表单字段脱敏（敏感键置 `***`），**复用单点规则，不新增第二判定点**（MNT-2）。与 `sync_log` 权威审计互补：配置路由的 `operate_log` 降级为无 body 的路由级记录。
- **历史数据清理 = 待人工决策**：上线前排查 `operate_log` 中 `route LIKE '%/uctoo/config/%'` 且 `params` 可能含真值的行；能识别的按敏感键掩码，无法识别的"删除/归档"涉及**审计完整性 vs 密钥泄漏权衡**，标注为**待人工拍板**，本文不替用户决定。
- **验收补充**：写敏感键后 `operate_log.params` 真值出现次数 = 0（含 `/config/batch`、`/config/import`）；`sync_log` 可按 `source_path=env_key` 检索到本次写入与操作人；SEC-1/REL-1 范围明确包含审计表。

---

# 8. 性能与可靠性设计（对应 DFX）

## 8.1 性能目标落实

| DFX | 目标 | 设计落点 |
|---|---|---|
| PERF-1 | 单键 P99 ≤ 200ms | Gateway 单键一次 `.env` 读改写 + 一次 upsert；写互斥临界区只含 `.env` I/O |
| PERF-2 | 50 键批量 ≤ max(500ms, 3×单键)（spec 校准口径，计量为端到端含 DB upsert） | `writeEnvKeyValues()` 一次提交（`:175-208`），投影批量 upsert 在同一 SyncContext 内完成 |
| PERF-3 | 状态查询 P99 ≤ 100ms | 三态列落在 config 表单行查询，无跨文件读取 |
| PERF-4 | 不阻塞启动 | `syncAll(Startup)` 沿用异步 spawn（`main.cj:303-315`），删除额外 config spawn 反而减少启动开销；P0 的 `reconcileStartup()`（T-012）挂在该异步投影的完成回调 / 显式等待之后串行执行，仍在后台任务链内、不占用主线程启动路径（与"不得并行"约束不冲突） |
| PERF-5 | 定时扫描不超预算 | `detectChanges()` 基于 `declared_hash` 比对，不做无意义全量 upsert；不引入 `DateTime.now()` 判定 |

## 8.2 可靠性落实

| DFX | 目标 | 设计落点 |
|---|---|---|
| REL-1 | 敏感明文零落库（含审计表） | S5 + §4.2 全部值列掩码；§7.4.5 中间件脱敏 + `operate_log.params` 真值出现次数=0；全表扫描断言覆盖 `config` 与 `operate_log` |
| REL-2 | 1 个同步周期内投影一致 | `sync_status='pending'` 由 `SyncScanJob`（每 5 小时）下轮补齐；写入成功即时刷新为主 |
| REL-3 | 半写状态为零 | `backupEnvFile`/`restoreBackup` 回滚 + 投影在 `.env` 成功后才写（EARS-SCFG-005-05） |
| REL-4 | 并发零丢更新 | 写互斥 + 唯一 tmp + 批量一次提交（§3.5） |
| REL-5 | 同步幂等 | `env_key` 作幂等键 + 部分唯一索引 + upsert（D4） |
| REL-6 | 零递归同步 | `SyncContext` 防循环（R3 + §3.4） |

## 8.3 并发写入模型

```
Gateway.writeBatch ──► envWriteMutex.lock
                       ├─ readAllEnvValues（基线）
                       ├─ 合并所有 key（后写覆盖先写，按到达顺序）
                       ├─ serialize + atomicWriteFile（唯一 tmp）
                       └─ envWriteMutex.unlock
                    ──► SyncContext.enter ──► 批量投影 upsert ──► exit
```

- 唯一 tmp 路径避免并发写者互相覆盖（修 `EnvFileService.cj:252` 缺陷）；`rename(overwrite: true)`（`:255`）在互斥保护下对每个写者都是原子的。
- 失败回滚：`backupEnvFile` 在锁内创建，写失败时 `restoreBackup` 恢复；投影不写。
- **跨进程残余风险**：`envWriteMutex` 是**进程内**互斥，只能挡住同一 runtime 进程内的并发写；PC（Electron）与 runtime 是**两个进程**，进程内互斥拦不住两者同时写同一 `.env`。残余风险靠**时序约束**规避：PC 先写 `.env` 再拉起 runtime，runtime 启动后由 `syncAll(Startup)` + `.env` 指纹检测读取 PC 写的结果；运行期 PC 不再并发写 runtime 的 `.env`。若未来出现运行期 PC 与 runtime 并发写，需引入文件锁（flock）等跨进程互斥机制。

---

# 9. 分期落地、部署设计、风险与已知偏差

## 9.1 分期落地映射表（P0~P3 ↔ REQ）

| 分期 | 需求 | 交付内容 | 关键改造点 | 出口闸口 |
|---|---|---|---|---|
| **P0** | REQ-SCFG-001 / REQ-SCFG-002 / REQ-SCFG-003 / REQ-SCFG-004 / REQ-SCFG-005 / REQ-SCFG-010 | 单一写入门、敏感单向门、三态列、入口收敛（含 PC merge）、批量原子提交、`llm_channel` 边界、启动全量对账（`reconcileStartup()` 方法本体属 P0） | 增量 DDL；Gateway；SensitiveKeyRule；ConfigService 转发；三处 PC 落盘点；唯一 tmp + 互斥；启动删独立 spawn；`reconcileStartup()` 实现（**在既有 `ConfigSyncHandler` 类中新增静态方法**，T-012；调用在 T-018 步骤 6；T-022/P1 在既有类上补全 `implements` 与 8 个契约成员，不做破坏性替换） | 人工编译回传；敏感明文扫描=0；旁路静态核查=0；并发冒烟无丢更新；启动完成后 `pending_restart=true AND env_key IS NOT NULL` 的行数=0，且连续两次重启后仍为 0 |
| **P1** | REQ-SCFG-006 / REQ-SCFG-007 | config 接入 SyncManager；key 级 handler；AOP 认 ConfigDAO/ConfigPO；防循环；定时；手工 API | 在既有 `ConfigSyncHandler` 类上补全 `implements SyncHandler` 与 8 个契约成员（4 prop + 4 func），不做破坏性替换；`SyncInterceptor` 扩展；`SyncManager.setupHandlers()` 注册；`/sync/*` 扩展 | 既有 agents/skills 回归通过；双链路数=0；递归数=0 |
| **P2** | REQ-SCFG-008 | 生效状态热刷新（首批 4 个非敏感探活键白名单；本期不扩展敏感键热刷新） | `HotRefreshRegistry`；`reloadChannelProbeSettings()` 统一刷新 4 键；探活调度每轮重读 interval；`setEnv` 真值注入 | 4 白名单键改值不重启生效（以 R5 探活调度改造完成为前提）；失败保留待测重启 |
| **P3** | REQ-SCFG-009 | 管理页三态展示与敏感只读 | `toSafeVO()`；三态字段；只读控件 | 响应无敏感明文；`sensitive=true` 行不可编辑 |

## 9.2 风险与已知偏差

| # | 风险/偏差 | 证据 | 影响 | 缓解/处置 |
|---|---|---|---|---|
| K1 | **ChangeDetector 时间戳缺陷**（文件侧取 `DateTime.now()`、不参与变更判定，每轮全量 upsert） | `ChangeDetector.cj:46,48-78` | 若照搬会导致配置变更检测失真、定时扫描开销膨胀 | config `detectChanges()` 基于 `declared_hash` 真值指纹，禁用 `DateTime.now()` 判定；既有 agent 链路因 CMP-3 不改，列为遗留风险 |
| K2 | **tmp 文件固定名竞争** | `EnvFileService.cj:252` | 并发写者共用 `${path}.tmp`，原子写不成立 | 唯一 tmp 路径（毫秒时间戳+单调计数器）+ 写互斥；`rename(overwrite:true)` 保留 |
| K3 | **遗留 `[STARTUP-DIAG]` println（共 26 处）** | `main.cj` 20 处：`278,280,288,290,304,319,462,464,472,474,488,503,727,793,828,835,838,913,982,987`；`ConfigSyncHandler.cj` 6 处：`50,52,57,77,96,106` | 生产日志污染、可维护性差（MNT-3/G11） | 全部删除或降级 `LogUtils.debug`；判据：26 处检索关键字残留数=0 |
| K4 | 敏感值明文写库缺口 | `ConfigService.cj:1037` | 与用户硬约束直接冲突 | S2 删除明文赋值，转 Gateway 掩码投影 |
| K5 | 伪批量 + 逐条写放大丢更新 | `ConfigService.cj:1050-1063` | N 次读改写、无原子性 | S3 转 `Gateway.writeBatch()` 一次提交 |
| K6 | PC 全量重写抹掉模板外 key | `env-generator.ts:201-203,245,259,294` | 隐藏多主来源、配置丢失 | D2 增量 merge，P0 必改 |
| K7 | **软删键复活路径与既有唯一索引谓词的兼容风险** | 既有 `idx_config_env_key` 谓词 `WHERE env_key IS NOT NULL`（含软删行，`sql:61001-61003` / `uctooDB.sql:2035` / `config_table_extension.sql:49`） | `Gateway.unset()` 软删后 set 同一 key，`insertConfig` 会撞唯一索引（软删行仍占唯一位） | 按 D4"复活软删行"（查含软删行 → 清 `deleted_at` → 更新值），不 DROP、不改索引谓词；`findConfigByEnvKey` 提供"含软删"变体；不新建任何重复索引 |
| K8 | 敏感关键词计数偏差（历史） | 早期版本误记 11，v1.2 已统一更正为 12（`_brief.md` / `research.md` 自 v1.2 起均为 12）；源码 `ConfigSyncHandler.cj:269-272` 实为 12 | 若按 11 实现会漏判定 | 以源码 12 项为准（D3），一项不删；历史计数偏差在此备案 |
| K9 | `SyncManager.syncFromFileSystem` 空 `sourcePath` 只同步第一个 change | `SyncManager.cj:64-70` | 单键手工同步必须显式传 env_key | `/sync/from-fs` 文档化传参；全量走 `/sync/all`；不改既有逻辑（CMP-3） |
| K10 | `ConfigDAO` 写库 AOP 触发的 UUID 被误当 sourcePath | `SyncInterceptor.cj:73-79,83-97` | 幂等键漂移 | insert/update 统一从 `ConfigPO.envKey` 提取（D4、§3.3） |
| K11 | `Config.env.load()` 日志打印 `[ENV Set] key=value`，**实际泄漏点是 skill CLI**（Web 启动路径丢弃返回值未打印） | `src/config/config.cj:54`；`src/cli/skill_cli.cj:31-32`；Web 路径 `main.cj:1138` | `config.cj:54` 把 `key=value` 拼入返回串，`skill_cli.cj:32` 将该串整串写入 `LogUtils.info`，确会输出明文密钥；Web 启动路径丢弃返回值未打印 | **不豁免，P0 顺带修**：`config.cj:54` 只记 key 或计数（不拼 value），`skill_cli.cj:32` 不打印明细（S11/T-011/T-018） |
| K12 | DB 变更须人工执行、编译须人工回传 | 铁律 14、编译约束 | 文档步无法自证构建通过 | 本设计只给增量脚本建议；明确标注"需人工编译验证"，不冒充构建通过 |
| K13 | `operate_log` 历史行可能已有密钥明文 | `OperateLogMiddleware.cj:26,93-95`；`uctooDB.sql:6174` | 修复写入侧后历史数据仍可能泄密 | 上线前排查 `route LIKE '%/uctoo/config/%'` 且 `params` 含真值的行；能识别的按敏感键掩码，无法识别的删除/归档涉及审计完整性 vs 密钥泄漏权衡——**待人工拍板**，本文不替用户决定（§7.4.5） |

## 9.3 防回退约束（必写，逐条给出判据）

| # | 禁止复现的问题 | 判据 |
|---|---|---|
| G1 | 配置写入绕过 Gateway | 静态检索 `ConfigService`/`ConfigController`/`config_cli`/`env-generator` 中直接写 `.env` 或 `updateConfig/insertConfig` 的路径数=0（Gateway 与 SyncContext 内投影写除外；`env_key IS NULL` 的 UI 配置表内 CRUD 按 §3.8 #3 保留，不计入） |
| G2 | 敏感明文落库（含审计表） | 全表扫描 `is_sensitive=true` 行，`value`/`declared_value`/`effective_value` 明文出现次数=0；写敏感键后 `operate_log.params` 真值出现次数=0（含 `/config/batch`、`/config/import`）；`sync_log.message`/`error_detail` 真值出现次数=0 |
| G3 | 掩码回写 `.env` | `.env` 敏感键值中出现 `***` 的次数=0 |
| G4 | PC 全量覆盖抹键 | merge 前后未声明键集合差集=0 |
| G5 | 用时间戳推断生效状态 | config `detectChanges()` 中 `DateTime.now()` 参与变更判定的次数=0；`pending_restart` 不由时间戳推导 |
| G6 | 同步递归 | 埋点统计同步调用深度，二次同步次数=0 |
| G7 | 新造第三套同步引擎 / 启动双链路 | `main.cj` 中 config 相关同步触发点仅经 `SyncManager` 一处；独立 `startupSync` spawn 数=0 |
| G8 | 触碰 `llm_channel` | 配置治理链路对通道密钥读/写/迁移/删除次数=0；无相关 import |
| G9 | 重建表 | 增量脚本中 `DROP`/`CREATE TABLE` 出现次数=0；`last_synced_at` 语义与值不变 |
| G10 | 散落敏感判定副本 | `SensitiveKeyRule` 之外 `contains("API_KEY")`-类实现位置数=0；**掩码实现位置数=1**（统一 `SENSITIVE_MASK = "***"`，与 T-010 对齐） |
| G11 | 生产调试打印残留 | 生产代码 `[STARTUP-DIAG]` 关键字残留数=0（覆盖 26 处：main.cj 20 + ConfigSyncHandler.cj 6） |
| G12 | 未人工编译即宣称完成 | 所有阶段状态以"人工编译回传"为准，文档步不标记构建通过 |

## 9.4 部署设计

> 本节对应设计模板的「部署设计」。本工程为**源码装 runtime + PC 客户端安装包**双形态部署，配置链路改造的部署影响集中在 `.env` 与 `config` 表两处。

### 9.4.1 部署形态与本工程的影响面

| 形态 | 部署物 | 本工程改动落点 | 部署注意事项 |
|---|---|---|---|
| **源码装 runtime** | `apps/agentskills-runtime` 编译产物 + 仓库内 `.env` | `.env` 结构不变（仅新增 4 个探活键）；`config` 表新增 8 列 | `.env` 缺新键时走 `Config` 默认值兜底（默认 3600/3/7200/60），不阻塞启动 |
| **PC 客户端安装包** | NSIS 安装包（`apps/pc-client/electron-builder.json`，`oneClick=false`、允许改安装目录） | `electron/modules/env-generator.ts` 三处 `fs.writeFileSync`（`:245`/`:259`/`:294`）改为增量 merge | PC 每次启动会重写 `.env`，**必须先完成 P0 的 merge 改造**，否则会抹掉模板未声明的键（K6） |

**关键顺序约束**：PC 先写 `.env` 再拉起 runtime，该时序是跨进程 tmp 竞争（§8.3）的唯一防线。**PC 侧只做本地增量 merge，不新增 HTTP 端点、不引入跨语言敏感清单**——敏感判定唯一源永久留在 Cangjie 侧 `SensitiveKeyRule`（D2、MNT-2）。

### 9.4.2 数据库变更部署顺序

```
【人工】1) 执行 sql/incremental/20261130_config_sync_metadata.sql
          （8 列 ADD COLUMN IF NOT EXISTS + 敏感回填两步 + 既有 idx_config_env_key 确认）
              ↓
【人工】2) loaddbinfo → crudgen / plugingen → crudweb   （重生成五层结构）
              ↓
【人工】3) 核对 permissions / role_has_permission 登记（本次不新增路由，仅核对既有 config 权限未被破坏）
              ↓
【人工】4) 独立 cmd 环境编译 runtime（AI 不运行 cjpm build），回传编译日志
              ↓
【人工】5) 部署 → 启动 → 验收：启动完成后 pending_restart=true AND env_key IS NOT NULL 行数=0（连续两次重启仍为 0）
```

- **DDL 幂等**：全部 `ADD COLUMN IF NOT EXISTS`，`DROP`/`CREATE TABLE` 出现次数=0（G9）。
- **回填顺序不可颠倒**：先按 12 关键词标 `is_sensitive=true`，再 `CASE WHEN is_sensitive THEN '***' ELSE value END` 洗三列；顺序颠倒会把敏感值写进新列。
- **编译与 DDL 均为人工动作**（K12、G12）：文档步只给脚本与顺序，不冒充构建通过。

### 9.4.3 回退策略

| 场景 | 回退动作 | 判据 |
|---|---|---|
| Gateway 改造引入回归 | 回滚 runtime 代码版本；`.env` 保持现状（Gateway 只写不改既有键语义） | 启动正常、`config` 投影可正常读取 |
| `config` 表新列引发既有查询异常 | 新列可空且有默认值，**不删列**；必要时暂停 AOP 投影（`SyncInterceptor` 对 config 短路） | 既有 CRUD 与 agents/skills 同步回归通过（CMP-3） |
| PC merge 改造未完成即发版 | **禁止发版**——PC 全量重写会抹掉未声明键（K6/G4） | merge 前后未声明键差集=0 |
| 探活 4 键配置不当导致探活过频 | `.env` 设 `CHANNEL_PROBE_INTERVAL_SEC=3600`（默认已是 3600）；必要时调大该值 | `UPDATE llm_channel` 日增量回归常态区间 |

### 9.4.4 可观测与上线核对

- **上线前**：静态核查 Gateway 外旁路数=0（G1）；`operate_log.params` 敏感真值出现次数=0（含 `/config/batch`、`/config/import`）；敏感行三列明文出现次数=0（G2）。
- **上线后**：观察 `sync_log` 中 `entity_type=config` 的记录是否按预期产生（`source_path=env_key`、`status=success/failed`、`creator` 为用户 UUID 或 NULL）；观察 `config.sync_status` 是否停留在 `pending`（投影链路异常信号）。
- **历史数据**：`operate_log` 中既有的敏感真值历史行处置**待人工拍板**（K13）——审计完整性 vs 密钥泄漏的权衡不由本设计代决。

---

# 10. 附录

## 10.1 引用的真实实现文件清单

| 用途 | 文件（file:line） | 本文引用点 |
|---|---|---|
| 编排核心 | `src/app/services/sync/SyncManager.cj:14-137,155-178` | R1、§3.4、K9 |
| Handler 契约 | `src/app/services/sync/handler/SyncHandler.cj:6-19` | R2、§3.2.1 |
| 防循环 | `src/app/services/sync/context/SyncContext.cj:5-35` | R3、§3.2.4 |
| AOP 拦截 | `src/app/services/sync/interceptor/SyncInterceptor.cj:12-97` | R4、§3.3、K10 |
| 变更检测缺陷 | `src/app/services/sync/detector/ChangeDetector.cj:46,48-78` | §1.4.3、K1 |
| 定时扫描 | `src/app/services/sync/job/SyncScanJob.cj:8-28`；`src/app/services/crontab/SchedulerEngine.cj:159-162` | R5 |
| 手工 API | `src/app/routes/uctoo/sync/SyncRoute.cj:31-61` | R6、§5.3 |
| `.env` 设施 | `src/app/services/uctoo/EnvFileService.cj:100-121,142-208,210-234,247-262` | R7、§3.5、K2 |
| 独立同步（退役对象） | `src/app/services/uctoo/ConfigSyncHandler.cj:13-33,33-273` | R3、R10、E9、§3.2.1/§3.2.5、K3、K8 |
| 写入口/缺口 | `src/app/services/uctoo/ConfigService.cj:1011-1063` | E4/E5、S2/S3、K4/K5 |
| 第二套同步与掩码 | `src/app/services/uctoo/ConfigService.cj:1124-1129,1131-1166,942-985` | §3.2.5、§5.5（R6） |
| 路由 | `src/app/routes/uctoo/config/ConfigRoute.cj:27-58`；`src/app/controllers/uctoo/config/ConfigController.cj:73,830-864,880-941,1015` | §1.4.2、§5.4 |
| CLI | `src/cli/config_cli.cj:26-35,111-140,201-220` | §1.4.2、§5.6 |
| 配置对象/热刷新 | `src/config/config.cj:33-61,54,276,282,292,301,345` | R12、D1、S11、K11 |
| 探活实时读取 | `src/model/channel/channel_service.cj:561-609` | D1（R5） |
| CLI 明文日志 | `src/cli/skill_cli.cj:31-32` | S11、K11 |
| CLI 返回值来源 | `src/cli/config_cli.cj:209-215` | R3、§3.2.1、§5.6 |
| 进程内取值 | `src/model/model_manager.cj:131,134-137` | §1.4.2、§7.2 |
| PC 生成器 | `apps/pc-client/electron/modules/env-generator.ts:185-213,216-234,236-297` | E8、D2、K6 |
| 表结构基线 | `sql/public202609152318.sql:9328-9330,15446-15448,17325-17347,17359,17368,61001-61003` | R9、§4.2/4.3、K7 |
| 唯一索引证据 | `sql/uctooDB.sql:2035`；`sql/incremental/config_table_extension.sql:49` | D4、§4.2/4.3/4.4、K7 |
| 增量脚本样例 | `sql/incremental/goai2026_p1_verification_records.sql`、`sql/incremental/observability_timeline_permissions.sql` | §4.4/4.6 |
| 密钥真相源边界 | `src/utils/secret_crypto.cj:29`；`src/plugin/cordis_host_services.cj:173` | R11、§7.2 |
| 启动链路 | `src/app/main.cj:275-315,463,469-490,538-541,1085-1097,1138` | E7、D1（R5）、§3.2.2（N1 全量对账调用点，P0/T-012，与异步投影串行）、§3.4、K3、K11 |
| 启动对账盲区证据 | `src/app/services/sync/SyncManager.cj:113-116` | §3.2.2、§3.6（N1） |
| `sync_log` 审计表 | `sql/uctooDB.sql:7355-7389`（`creator` uuid `:7366`） | §4.1、§7.4.1/7.4.2 |
| `sync_log` 既有缺陷 | `src/app/services/sync/SyncLogService.cj:36,118` | §4.3、§7.4.3 |
| `operate_log` 审计表 | `sql/uctooDB.sql:6169-6197`（`params text NOT NULL` `:6174`） | §7.4.1/7.4.5（N8） |
| 审计中间件 | `src/app/core/middleware/OperateLogMiddleware.cj:26,93-95`；`src/app/services/uctoo/OperateLogService.cj:982`；挂载点 `main.cj:538-541` | §3.8 #10、§7.4.5（N8） |
| 校验错误消息拼真值 | `src/app/services/uctoo/ConfigValidator.cj:62,74,85,104,144,148` | §7.4.4（N2） |

## 10.2 需求与 EARS 验收覆盖追踪矩阵（61 条，一一对应）

| EARS 编号 | 设计落点 | 验收方式 |
|---|---|---|
| EARS-SCFG-001-01 | §2.2、§3.1、§3.8（Gateway 唯一受理） | 静态核查旁路数=0 |
| EARS-SCFG-001-02 | §3.8 收敛判据、G1 | 静态核查第二条通路数=0 |
| EARS-SCFG-001-03 | §3.1.2 四环节顺序 | 前序失败即中止用例 |
| EARS-SCFG-001-04 | §7.4.2 `sync_log`（`source_path=env_key`、`creator`=用户 UUID、`write_source` 对照 `sync_source`） | 按 `source_path` 检索审计记录，核对操作人与结果 |
| EARS-SCFG-001-05 | §3.1.1 ConfigWriteResult、§5.5 生效状态 | 响应断言状态字段 |
| EARS-SCFG-002-01 | §2.3、§3.1.3、S5 | 扫描非声明层真值次数=0 |
| EARS-SCFG-002-02 | D3、S6/S7、G3 | `.env` 掩码出现次数=0 |
| EARS-SCFG-002-03 | S7（syncToFileSystem 跳过掩码回写） | 掩码当值写入被拒 |
| EARS-SCFG-002-04 | S1、§3.8 全入口转发 | 遍历入口判定一致性 |
| EARS-SCFG-002-05 | D3（SensitiveKeyRule 单点）、G10 | 判定实现位置数=1 |
| EARS-SCFG-002-06 | §5.5 管理页 editable=false | 响应断言只读语义 |
| EARS-SCFG-003-01 | §4.2 三态列、§3.6 状态机 | 三列独立查询 |
| EARS-SCFG-003-02 | §3.6（declared→pending_restart） | 写入后查询待重启标记 |
| EARS-SCFG-003-03 | §3.1.3、§3.6（刷新后才更新） | 刷新前后比对 |
| EARS-SCFG-003-04 | §3.6、§5.5（"已保存，需重启生效"） | 管理页文案断言 |
| EARS-SCFG-003-05 | §3.6（reload 成功清标记） | 热刷新用例 |
| EARS-SCFG-003-06 | §2.2、K1/G5（禁时间戳推断） | 检索判定逻辑 |
| EARS-SCFG-004-01 | §3.8 全入口转 Gateway | 逐入口静态核查 |
| EARS-SCFG-004-02 | §3.8 映射表 9 项 | 覆盖数=全部已识别入口 |
| EARS-SCFG-004-03 | D2 规则 1/2、G4 | merge 前后未声明键差集=0 |
| EARS-SCFG-004-04 | D2 规则 4（禁全量覆盖） | 检索 `writeFileSync` 全量写=0 |
| EARS-SCFG-004-05 | §3.2.2（以声明层为准幂等投影） | 重复启动不覆盖真值 |
| EARS-SCFG-004-06 | S1（统一判定）、§3.1.2 | 跨入口同键结果一致 |
| EARS-SCFG-005-01 | §3.1.1 writeBatch、§8.3 | 提交次数=1 |
| EARS-SCFG-005-02 | §3.5（writeEnvKeyValues 一次提交） | 埋点提交次数 |
| EARS-SCFG-005-03 | §8.3 写互斥与合并 | 并发写后全量断言 |
| EARS-SCFG-005-04 | §3.5 唯一 tmp、K2 | 并发无 tmp 冲突 |
| EARS-SCFG-005-05 | §8.2 REL-3（backup/restore 回滚） | 注入失败断言半写=0 |
| EARS-SCFG-005-06 | §3.1.2（批量与单条共用 ①② 环节） | 同键批量/单条结果比对 |
| EARS-SCFG-006-01 | §3.4 注册进 SyncManager | 无并行独立链路 |
| EARS-SCFG-006-02 | §3.4（syncAll 覆盖启动/定时/手工） | 三路径均覆盖 config |
| EARS-SCFG-006-03 | §3.2.1 key 级适配 | 每 key 一个 FileChange |
| EARS-SCFG-006-04 | D4（env_key 幂等键 + 既有唯一索引确认 + 软删复活） | 幂等唯一性=100%；软删键复用不撞唯一索引 |
| EARS-SCFG-006-05 | §3.3 AOP 认 ConfigDAO/ConfigPO | 写库触发投影同步 |
| EARS-SCFG-006-06 | §3.3 识别失败日志 | 异常记录可查 |
| EARS-SCFG-006-07 | §3.2.5 旧链路退役 | 旁路链路数=0 |
| EARS-SCFG-006-08 | E7、§3.2.5（删独立 spawn） | 启动仅一条编排路径 |
| EARS-SCFG-007-01 | R3、§3.2.4（SyncContext 防循环） | 递归次数=0 |
| EARS-SCFG-007-02 | G6 | 二次同步次数=0 |
| EARS-SCFG-007-03 | R5（SyncScanJob 统一覆盖） | 新增扫描任务数=0 |
| EARS-SCFG-007-04 | §3.4（handler 列表含 config） | 调度注册核对 |
| EARS-SCFG-007-05 | §5.3 /sync/* 扩展 | 三方向均返回可核验结果 |
| EARS-SCFG-007-06 | §5.3 返回 SyncResult/Status | 结果可核验 |
| EARS-SCFG-007-07 | S7、§3.2.4（同步不绕过敏感门与写入门） | 同步路径不直接写 .env |
| EARS-SCFG-008-01 | D1 白名单 + §3.6 reload + 探活调度每轮重读 | 4 键不重启生效（R5 改造完成后） |
| EARS-SCFG-008-02 | §3.6（effective=declared） | 刷新后两值一致 |
| EARS-SCFG-008-03 | S7 + D1（敏感项真值只从声明层） | 运行时真值更新、展示仍掩码 |
| EARS-SCFG-008-04 | §3.6 失败保留、EARS-SCFG-003-05 | 失败后原值与待重启保留 |
| EARS-SCFG-008-05 | D1 黑名单（非白名单键维持待重启） | 未命中键提示需重启 |
| EARS-SCFG-008-06 | §2.1（只治理写入→生效，不改键语义） | 不新增/重命名键 |
| EARS-SCFG-009-01 | §5.5 三态响应 | 三字段同时呈现 |
| EARS-SCFG-009-02 | §5.5（"已保存，需重启生效"） | 文案断言 |
| EARS-SCFG-009-03 | §5.5 editable=false + 只读控件 | 敏感项不可编辑 |
| EARS-SCFG-009-04 | S8 + G3 | 掩码不作写入值 |
| EARS-SCFG-009-05 | S8（toSafeVO 无明文） | 响应体明文次数=0 |
| EARS-SCFG-009-06 | §5.5 展示源于展示投影 | 三态与投影一致 |
| EARS-SCFG-010-01 | §7.2（llm_channel 地位不动） | 存储/解析方式不变 |
| EARS-SCFG-010-02 | S10、G8 | 触碰次数=0 |
| EARS-SCFG-010-03 | D3 + §7.2（密钥类键按配置敏感值处理） | 不作为通道密钥来源 |
| EARS-SCFG-010-04 | §7.2（解析走专用路径） | 不并入同步链路 |
| EARS-SCFG-010-05 | §2.3 分层 + §7.2（两类边界区分） | 规则不混用 |

**覆盖结论**：10 条 REQ-SCFG-001 ~ REQ-SCFG-010 全部有设计落点；61 条 EARS 验收条件逐条映射，无遗漏（编号不增不减）。另：SEC-1/REL-1 范围明确包含审计表（§7.4.5、G2）；`EARS-SCFG-001-04` 的操作人审计落点改为 `sync_log.creator`（§7.4.2）；启动全量对账补 `pending_restart` 盲区（§3.2.2/§3.6，N1），其阶段归属按 v1.3/N9 纠偏为**实现=P0（T-012，在既有 `ConfigSyncHandler` 类中新增静态方法）、调用=P0（T-018 步骤 6）、完整 `SyncHandler` 契约=P1（T-022 在既有类上补全，不做破坏性替换）、§9 阶段表归属=P0**，且调用必须在异步 `syncAll(Startup)` 逐键投影全部完成后串行执行、不得与之并行（§8 PERF-4、§3.2.2、§3.6）。

## 10.3 变更历史

| 版本 | 日期 | 作者 | 变更说明 |
|---|---|---|---|
| 1.0 | 2026-11-30 | sdd-design-writer（design 子 agent） | 基于 `_brief.md` / `spec.md` / `research.md` 建立首版技术设计：存量对比、架构主干、5 条交接项决策、数据/API/安全/分期设计、61 条 EARS 覆盖矩阵、风险与防回退约束 |
| 1.1 | 2026-11-30 | sdd 文档修订子 agent | 来源"第三方复核 review.md + 主 agent 决策表"：R1 唯一索引事实更正 + 软删键复活 + 存量明文回填；R2 启动对账；R3 类型改名消解同名冲突；R4 Deleted 对 config 跳过；R5 探活调度每轮重读 + reload 落点；R6 入口分支 / 第二套同步与掩码清理 / PC 只补缺不覆盖；三个待定项与 10 条小错一并修正。REQ-SCFG-001~010 与 61 条 EARS 编号不变，用户三条硬约束不变 |
| 1.2 | 2026-11-30 | sdd 文档修订子 agent | 来源"第三方复核 review.md 第九/十节 + 主 agent v1.2 决策表"：N1 启动一次性全量对账 `reconcileStartup()`（补指纹未变存量键盲区，SyncManager 零改动）；N2 撤回扩表、DDL 维持 8 列、审计复用 `sync_log`（含字段映射、三处既有缺陷修复、失败消息脱敏）；N3 `WriteSource.toDbValue()` 映射补齐 `sync_job` 并对齐 `sync_log.sync_source`；N4 敏感回填 DDL 拆两步 + 执行后核查 SQL；N5 仅 tasks 措辞（design 不改）；N6 删除 `mergeTemplate()` 死 API；N7 MNT-1/G1 补 `env_key IS NULL` 例外、G10 补掩码实现位置数=1；N8 入口表增审计中间件第 10 类、`operate_log.params` 脱敏 A+B 修复、历史数据清理标注待人工决策。REQ-SCFG-001~010 与 61 条 EARS 编号不变，DDL 仍 8 列，用户三条硬约束与 v1.1 全部取定不变 |
| 1.3 | 2026-11-30 | sdd 文档修订子 agent | 来源"第三方复核 review.md 第十一节 + 主 agent v1.3 决策表"：N9（本轮唯一阻塞项）阶段纠偏——`reconcileStartup()` 实现/调用/类骨架全部归 P0（T-012 实现方法并建立 `ConfigSyncHandler.cj` 最小类骨架，T-022/P1 补全为完整 `SyncHandler`；T-018 步骤 6 调用；T-023/P1 仅保留 handler 级 Startup 分支并引用 T-012 方法），§9 阶段表"启动全量对账"及其验收由 P1 移入 P0，调用时序口径改为"不塞进 handler、不依赖 changes，但必须在异步 `syncAll(Startup)` 逐键投影全部完成后串行执行、不得与之并行"，P0 验收补"启动完成后 `pending_restart=true AND env_key IS NOT NULL` 行数=0 且连续两次重启后仍为 0"判据，§8 PERF-4/§10 覆盖结论/§10.1 启动链路引用点同步对齐；N11 关键词归因更正为"早期版本误记 11、v1.2 已统一更正为 12、以源码 12 项为准"，删除对现有 brief/research 的错误归因。REQ-SCFG-001~010 与 61 条 EARS 编号不变，DDL 仍 8 列，用户三条硬约束与 v1.1/v1.2 全部取定不变，历史 `operate_log` 数据仍待人工决策（**v1.4 更正**："最小类骨架"前提与源码不符——`ConfigSyncHandler` 类早已存在，详见 v1.4 行） |
| 1.4 | 2026-11-30 | sdd 文档修订子 agent | 来源"第三方复核 review.md 第十二节 + 主 agent v1.4 决策表"：N12（本轮唯一实质项）事实更正——`ConfigSyncHandler` 类现网早已存在（`ConfigSyncHandler.cj:33`，含 `startupSync()`/`dualWrite()`/`scheduledSync()`/`manualSyncFromEnv()`/`resolveConflict()`/`isSensitiveKey()` 等既有成员），故 §3.2.2、§3.6、§9.1、§10.2 的"建立 `ConfigSyncHandler.cj` 最小类骨架"统一改为"**在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`（P0，T-012），不得替换或重建该类**"，T-022（P1）改为"在既有类上补全 `implements SyncHandler` 与 8 个契约成员（4 prop + 4 func），不做破坏性替换"，并删除"该类原定 T-022 才建、类不存在则编译失败"的错误论据；阶段结论不变（方法实现=P0、调用=P0/T-018 步骤 6、完整契约=P1、§9 阶段表归属=P0）；N13 措辞限定——凡指 handler 内 Startup 分支的"所有键/全部键"改为"**进入 handler 的键（即有变更键）**"（§3.1.3、§3.2.2 步骤 6、§3.6 状态图与状态机说明），凡指 `reconcileStartup()` 全量对账的"所有键"保持不变，两者互补关系显式写明。REQ-SCFG-001~010 与 61 条 EARS 编号不变，DDL 仍 8 列，用户三条硬约束与 v1.1/v1.2/v1.3 全部取定不变，历史 `operate_log` 数据仍待人工决策，§9 阶段表归属仍 P0，串行化口径不变 |
