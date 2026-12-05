# system-config-sync-v1 现状调研报告（Research）

> 阶段：SDD 六步流水线第 1 步（研究）。feature_name: `system-config-sync-v1`；中文题名：系统配置单一真相源与分层投影（`.env` ↔ `config` 表同步治理）；日期：2026-11-30。
> 输入依据：主 agent 派单上下文包 `_brief.md`（已核实事实底稿，本报告不改写、不推翻）+ 模板 `templates/research-template.md` + 规范 `agents/sdd-researcher.md` + 8 个关键源文件逐条回查。
> 边界声明：本报告只写**研究结论**（现状、证据、问题定性、复用/扩展判断），不写需求规格（REQ 正文由 spec 步产出）、不写实现方案（类/字段/SQL/API 细节由 design 步产出）。所有结论尽量附 `文件:行号` 证据。
> 修订记录：v1.1 / 2026-11-30 / 来源"第三方复核 review.md + 主 agent 决策表"——纠正 R1 唯一索引事实、补充第二套实现与掩码发现、补全 `[STARTUP-DIAG]` 清单为 26 处。
> 修订记录：v1.2 / 2026-11-30 / 来源"第三方复核 review.md 第九/十节 + 主 agent v1.2 决策表"——新增"既有审计设施现状"调研发现与结论（`sync_log` / `operate_log` 设施复用、`operate_log.params` 明文旁路）。
> 修订记录：v1.3 / 2026-11-30 / 来源"第三方复核 review.md 第十一节 + 主 agent v1.3 决策表"——仅同步版本标记；N9（阶段归属纠偏）/ N10（任务粒度）/ N11（关键词归因漂移）均属 design / tasks 落点，本文调研内容不变。
> 修订记录：v1.4 / 2026-11-30 / 来源"第三方复核 review.md 第十二节 + 主 agent v1.4 决策表"——仅同步版本标记；N12（`ConfigSyncHandler` 类早已存在，"最小类骨架"前提与源码不符）/ N13（Startup 分支措辞限定）/ N14（标题与决策底稿一致性）均属 design / tasks 落点，本文调研内容不变。

---

# 用户原始需求

- **目标**：治理 `.env` 文件与 `config` 表的配置同步混乱现状，建立"单一真相源 + 分层投影"的配置管理体系。用户原话："系统已经有一套文件系统数据库双向同步机制…希望复用这套机制，类似 agents 表和 agent_skills 表已实现的方案，而不是再新造一套机制。"
- **范围（In Scope）**：复用现有 `SyncManager` + `SyncHandler` 双向同步机制承接 config 同步；收敛多写入口；敏感值单向门；生效状态一等公民；批量写合并；接入定时扫描与手工同步 API；`llm_channel` 密钥真相源边界保持不变。
- **非范围（Out of Scope）**：不新造第三套同步引擎；不改变 `llm_channel` 作为大模型通道密钥唯一真相源的地位（用户硬约束）；不编码、不测试、不运行 `cjpm build`（本次仅文档步）。
- **关键约束**：
  1. 复用优先——用户明确拒绝"再新造一套机制"。
  2. 敏感配置项 `.env` 为唯一真相源——`*_API_KEY`/`*_SECRET`/`*_TOKEN` 等只在 `.env` 存真实值，`config` 表存掩码 `***` 供展示；禁止掩码回写 `.env`，禁止 `config` 表成为敏感值写入源（用户闸口选择，硬约束）。
  3. 追求超越业界最佳实践——目标不是简单 LWW 双向同步，而是"单一写入门 + 分层投影 + 生效状态一等公民 + 批量写合并"，把冲突在源头消除而非事后用 LWW 裁决。
  4. 文档落 `specs/{feature_name}/`（用户指定），禁止落 `.codeartsdoer/specs/`。
  5. 表/列复用优先（铁律 9）：新增列必须在 spec/design 写明复用不成立的理由；DB 变更走 `loaddbinfo → crudgen/plugingen → crudweb`，补 `sql/incremental/` 增量 DDL + 权限登记（铁律 14）。

---

# 研究结果

## 一、现状与定位

### 1.1 与既有相关工程的关系：两套同步机制并存，config 没有接进要复用的那套

系统中**同时存在两套独立的文件—数据库同步链路**，二者互不隶属、并行启动：

- **要复用的那套（agent / agent_skills）**：以 `SyncManager` 为编排核心，`SyncManager.setupHandlers()` 只注册了 `agent` 与 `agent_skill` 两个 handler（`src/app/services/sync/SyncManager.cj:36-58`，其中 `:51-52` 为注册点），并持有 `RetryManager`/`ConflictResolver`/`TopologySorter`（`SyncManager.cj:18-20`）。启动经 `SyncManager.initialize(...)`（`src/app/main.cj:279` 与 HTTPS 分支 `src/app/main.cj:463`），随后异步 `syncAll(TriggerSource.Startup)`（`main.cj:303-310`、`main.cj:486-490`）。
- **config / .env 现状（独立手写）**：`ConfigSyncHandler` 是一个独立类（`src/app/services/uctoo/ConfigSyncHandler.cj:33-274`），**不实现 `SyncHandler` 接口、未注册进 `SyncManager`**，自己持有 `EnvFileService`（`ConfigSyncHandler.cj:34`）并用 `ORM.executor()` 直连数据库（`ConfigSyncHandler.cj:51`）。启动由 `main.cj` 单独 `spawn` 一个 `ConfigSyncHandler().startupSync()`（`main.cj:285-300` 与 HTTPS 分支 `main.cj:469-484`），与上面的 `syncAll` 构成**两条并行链路**。`main.cj:283-284` 注释明确：配置同步失败不再等价于 runtime 起不来，与 `syncAll` 的 spawn 写法一致。

表结构上也印证了"没接进去"：

- `agents` / `agent_skills` 具备同步三件套 `source_path` / `sync_status` / `last_sync_at`（`sql/public202609152318.sql:15446-15448`、`:9328-9330`；列注释见 `:15479-15481`、`:9383-9385`，其中 `source_path` 注释为"作为同步的首要数据唯一标识"）。
- `config` 表只有 `last_synced_at` 一列（`sql/public202609152318.sql:17346`），注释为"config表与.env文件最后一致的时间"（`sql/public202609152318.sql:17368`），**没有** `source_path` / `sync_status` / `last_sync_at`，因此承载不了 handler 模型所需的 `source_path` 语义唯一标识与状态机（注意：`env_key` 列本身已有唯一索引 `idx_config_env_key`，见 4.3；此处缺的是 handler 模型的文件路径标识与同步状态列）。

**定性**：`SyncManager` 那套是"已落地、有编排、有防循环、有定时与手工入口"的成熟机制；config 那套是"独立手写、单向灌入、定时死代码、手工入口残缺"的半成品。本次是**把 config 接入既有机制并收敛入口**，不是从零建同步引擎，也不是在现有两套之外新增第三套。

### 1.2 本质区别（决定不能简单复用）：对比表

| 维度 | agent / agent_skills（要复用的） | config / .env（现状） | 证据 |
|---|---|---|---|
| 真身 | `SyncManager` + `SyncHandler` 接口，handler 有 `entityType`/`dependencies`/`basePath` 抽象 | `ConfigSyncHandler` 独立手写，不实现接口 | `SyncManager.cj:14-20,36-58`；`ConfigSyncHandler.cj:33-36` |
| 注册 | `setupHandlers()` add `agent`/`agent_skill` | 未注册，自己用 `EnvFileService` + `ORM.executor()` | `SyncManager.cj:51-52`；`ConfigSyncHandler.cj:34,51` |
| 启动 | `main.cj:279/463` initialize + 异步 `syncAll(Startup)` | `main.cj:285-289/469-473` 独立 `startupSync()`，两条并行链路 | `main.cj:279,463,303-310,285-300,469-484` |
| db→fs 方向 | `SyncInterceptor` AOP 拦截 `magic.app.dao.uctoo.*` 的 `insert*\|update*`，`determineEntityType()` 只认 `AgentsDAO`/`AgentSkillsDAO`，`extractIdFromArgs()` 只认 `AgentsPO`/`AgentSkillsPO`，`SyncContext.isPresent()` 防循环 | 不走 AOP；`ConfigService.updateConfigByKey()` 自己写 `.env` + 写库 | `SyncInterceptor.cj:12,22-24,63-71,83-97`；`ConfigService.cj:1011-1048` |
| 定时 | `SyncScanJob` 注册 `sync-periodic-scan`，cron `0 0 */5 * * *`（每 5 小时） | `ConfigSyncHandler.scheduledSync()` 已写但**全 src 无调用点**，等于死代码 | `SyncScanJob.cj:8-14`；`SchedulerEngine.cj:159-162`；`ConfigSyncHandler.cj:172-248`；全量检索 `scheduledSync` 仅命中定义处 |
| 手工 API | `SyncRoute.cj`：`/sync/from-fs`(:41)、`/sync/to-fs/:entityType/:entityId`(:46)、`/sync/all`(:51)、`/sync/summary`(:31)、`/sync/status/:entityType`(:36) | `config_cli.cj` 的 `config sync` 只支持 `from-env`（`:201-220`，默认方向 `:202`，非法方向 `:216-218`） | `SyncRoute.cj:31-52`；`config_cli.cj:201-220` |
| 表字段 | `source_path`/`sync_status`/`last_sync_at` | 仅 `last_synced_at` | `sql/public202609152318.sql:15446-15448,9328-9330,17346` |
| 变更检测 | `ChangeDetector` 按路径比对生成 `FileChange`，但文件时间戳取 `DateTime.now()`（见 1.5） | `startupSync` 逐条 `findConfigByEnvKey` 后 upsert | `ChangeDetector.cj:23-84`；`ConfigSyncHandler.cj:48-107` |

**复用判断**：编排骨架（`SyncManager`）、防循环（`SyncContext`）、AOP 拦截、定时扫描、手工 API、`EnvFileService` 原子写均可复用；但 handler 契约是"一个实体一个文件 / 一个实体 ID"（`SyncManager.cj:60-89` 按 `sourcePath` 同步单个实体，`SyncInterceptor.cj:83-97` 从入参提取单个 PO 的 `id`），而 config 是"一个 `.env` 文件承载 N 个 key"，这一**基数差异**决定了必须做 key 级批量适配，不能原样照搬。

### 1.3 六个写入口（多主来源）

现状存在 6 个能改变配置值的入口，彼此不知道对方存在，是"多主来源"的根因：

1. **人工直接改 `.env`**：外部行为，无代码入口，绕过一切校验与写库。
2. **PC 客户端 `env-generator` 每次启动全量重写 `.env`**：源码注释直言"generateForRuntime() 每次启动都会全量重写 `.env`，不在模板里声明的键会被抹掉"（`apps/pc-client/electron/modules/env-generator.ts:201-203`），实际落盘为 `fs.writeFileSync(envFile, content)` 全量覆盖（`env-generator.ts:236-248`）；另有 releaseDir 与 webAdminDir 两处 `.env` 生成（`env-generator.ts:253-260`、`:288-295`）。这是**隐藏的最强多主来源**，且会抹掉模板未声明的 key。
3. **管理页通用 CRUD `/config/edit`**：`ConfigRoute.cj:28` → `ConfigController.cj:73` 的 `edit`，底层走 `service.updateMultiple`/`service.update`/`service.updateWithPermission`（`ConfigController.cj:113,163,165`），**只改 config 表，不回写 `.env`**。
4. **`POST /api/v1/uctoo/config/key/:key`**：`ConfigRoute.cj:58` → `ConfigController.cj:830-864`（`:864` 以 `channel="api"` 调用）→ `ConfigService.updateConfigByKey()`（`ConfigService.cj:1011-1048`），这条**会写 `.env` + 写库**。
5. **CLI `config set` / `config unset`**：`config_cli.cj:111-125` 的 `setCommand`（`:118` 以 `channel="cli"` 调用）与 `:127-140` 的 `unsetCommand`（`:133`）同样落到 `ConfigService.updateConfigByKey()`，即也写 `.env` + 写库。
6. **`ConfigSyncHandler.startupSync()` 启动时 `.env → config` 单向灌入**：`ConfigSyncHandler.cj:38-113`，由 `main.cj:285-300/469-484` 触发，只写库不写 `.env`。

调研另发现 brief 未单列、**实际存在的同类写入口**：`ConfigRoute.cj:27` 的 `/config/add`、`:55` 的 `/config/batch`（→ `ConfigController.cj:880-941` → `ConfigService.batchUpdateConfigs()`）、`:56` 的 `/config/import`（→ `ConfigController.cj:1015` 的 `importConfigHandler`），它们同样改 config 表且不回写 `.env`；这些入口与第 3 类同属"数据库侧多主"，是入口收敛范围必须一并覆盖的对象。

### 1.4 四个生效域

配置的"值"目前分散在 4 个域，彼此没有生效状态标注，用户无法判断"改了到底生没生效"：

1. **`.env` 文件（durable truth）**：路径由 `getEnv("ENV_FILE_PATH")` 决定，缺省为工作目录下 `.env`（`EnvFileService.cj:42-51`）。
2. **`config` 表（展示/管理视图）**：`sql/public202609152318.sql:17325` 建表，`last_synced_at` 仅记录"最后一致时间"（`:17368`），无声明值/生效值/待重启区分。
3. **进程内 Config 快照（runtime 读进程环境变量）**：运行期通过 `getEnv(envVarName)` 取值（`src/model/model_manager.cj:131`），因此**改 `.env` 不重启进程不会生效**；`model_manager.cj:134-144` 注释说明 legacy provider 的 `XXX_API_KEY` 已下线、真实密钥走通道注册表路径，返回值在未生效时降级为空串。
4. **`llm_channel` 表（大模型通道密钥专用真相源，加密存储）**：`src/utils/secret_crypto.cj:29` 明确"密文以 base64 存 `llm_channel.api_key` 列"；`src/model/model_manager.cj:134-137` 明确"真相源已迁到 `llm_channel.api_key`（加密列，web 界面配置）"；`src/plugin/cordis_host_services.cj:173` 描述"按通道 code 解析密钥明文：`llm_channel.secret_ref` → 环境变量 / 直接值"；`ConfigSyncHandler.cj:255` 注释也指明"统一真相源是大模型通道的 `llm_channel` 表 / 进程环境变量"。该域地位不动，config 不得触碰。

### 1.5 "基于时间戳的 LWW"名不副实：ChangeDetector.cj:46 证据链

brief 定性"时间戳 LWW 名不副实"已被源码完整证实，证据链如下：

- **文件侧时间戳不是真实 mtime**：`ChangeDetector.cj:46` 为 `fileSourcePaths.add(normalizedPath, DateTime.now())`（agent 声明文件）；技能侧同样写法见 `ChangeDetector.cj:109`。取的是扫描当下的 `DateTime.now()`，不是文件系统修改时间。
- **数据库侧时间戳才是真实库时间**：`ChangeDetector.cj:30-40` 构建 `dbSourcePaths`，值为 `agent.updatedAt`（`:37`）；技能侧见 `ChangeDetector.cj:93-104`（`:100` 用 `skill.updatedAt`）。
- **关键：时间戳根本不参与"是否变更"的判定**：`ChangeDetector.cj:48-67` 遍历 `fileSourcePaths`，只以路径是否在 `dbSourcePaths` 中存在作判断——存在即 `Modified`（`:54`），不存在即 `Created`（`:62`）；`ChangeDetector.cj:68-78` 反过来库有文件无即 `Deleted`。`dbModTime`/`modTime` 仅被写入 `FileChange.lastModified`（`:55,:63,:74`）作为记录，**没有任何 `modTime > dbModTime` 的比较**。

**结论**：所谓 LWW 在本工程里并没有"比较两侧时间戳选新者"的冲突裁决逻辑；每次扫描所有文件都会被判为 `Modified`/`Created`，继而 `SyncManager.syncAll()` 把全部文件 upsert 回库（`SyncManager.cj:106-137`）。这是"文件即真相源 + 数据库投影"的单向覆盖模型，不是双向冲突检测。design 步据此应说明：config 采用"单一写入门 + 投影"正是为了不照搬这一缺陷。

### 1.6 敏感值处理现状

现有敏感值保护集中在 `ConfigSyncHandler`，机制为"识别 + 掩码 + 标记"：

- `ConfigSyncHandler.cj:254-260` 的 `resolveConflict()`：命中敏感 key 一律返回 `"***"`（`:256-258`），非敏感才返回 `envValue`（`:259`）。
- `ConfigSyncHandler.cj:267-273` 的 `isSensitiveKey()`：命中 `API_KEY`/`SECRET`/`PASSWORD`/`PASSWD`/`TOKEN`/`PRIVATE_KEY`/`ACCESS_KEY`/`AUTH_CORE`/`ENCRYPTION_KEY`/`ENC_KEY`/`DATABASE_URL`/`CONNECTION_URL` 等（`:269-272`）。
- 落库时：新增实体敏感值写 `"***"`（`ConfigSyncHandler.cj:87,:151`），并置 `isSensitive=true`、`configType="password"`（`:71-74,:140-143,:90,:154`）；`dualWrite()` 写 `.env` 用真实 value、写库用掩码（`ConfigSyncHandler.cj:125,:139,:151`）。方法注释记录了 2026-10-14 复盘背景（`ConfigSyncHandler.cj:262-266`）。
- 设计意图注释：敏感密钥绝不落明文进 config 表，统一真相源是 `llm_channel` 表 / 进程环境变量（`ConfigSyncHandler.cj:255`）。

**定性**：该"敏感值掩码且永不反向写 `.env`"的安全底线方向正确、必须保留；**但覆盖面不完整**——详见 1.8 的新发现事实一；此外 `ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`）是第二套掩码实现（前 4 + `****` + 后 4），与本套 `***` 口径冲突（见 1.8-9）。

### 1.7 `.env` 写入是读-改-写，非并发安全

- 单 key 写 `writeEnvKeyValue()`（`EnvFileService.cj:142-173`）：读全文（`:144`）→ 解析（`:145`）→ 定位改一行或追加（`:147-165`）→ 序列化（`:166`）→ `atomicWriteFile()`（`:167`）。整个过程无锁，多 key 共用同一文件，并发写必然互相覆盖（后写者基于过期快照覆盖先写者结果）。
- 批量写 `writeEnvKeyValues()`（`EnvFileService.cj:175-208`）：一次性把多个 key 的改动合并后再 `serializeEnvFile()` + `atomicWriteFile()`（`:201-202`），是抵消上述风险的现成基础设施。
- 落盘 `atomicWriteFile()`（`EnvFileService.cj:251-262`）：写临时文件（`:252-253`）→ `rename(..., overwrite: true)`（`:255`）→ 异常时回退直接写并清理临时文件（`:256-261`）。**调研新发现**：临时路径是固定的 `"${path}.tmp"`（`:252`），并发写者共用同一 tmp 文件，"原子写"在并发下并不成立（详见 1.8）。
- 事务性：`ConfigService.updateConfigByKey()` 对 `.env` 写失败有 backup/restore 回滚（`ConfigService.cj:1029-1035`），但写库失败（`:1039`）不回滚 `.env`；`ConfigSyncHandler.dualWrite()` 先写 `.env`（`:125`）后写库（`:145/:159`），写库失败同样无回滚。二者都**不是跨文件与数据库的原子事务**。

### 1.8 调研新发现的事实（brief 未列，供后续 spec/design 处置）

1. **敏感值掩码存在绕过路径（最高优先级）**：`ConfigService.updateConfigByKey()` 在 `ConfigService.cj:1037` 直接 `entity.value = Some(value)` 把明文写进 config 表，**未调用 `isSensitiveKey()`、`resolveConflict()` 做任何掩码**。而入口 4/5（`ConfigController.cj:864`、`config_cli.cj:118`）与批量入口（`ConfigService.cj:1054`）都走这条路径。后果：一个由 `startupSync()` 建成掩码行的敏感 key（`ConfigSyncHandler.cj:87`），经 API/CLI 更新后会被明文覆盖，`config` 表沦为敏感值写入源——与用户"敏感值 `.env` 唯一真相源、config 表只存掩码"的硬约束直接冲突。
2. **批量写名不副实**：`ConfigService.batchUpdateConfigs()`（`ConfigService.cj:1050-1063`）是 `for` 循环逐条调用 `updateConfigByKey()`（`:1053-1058`），完全未用 `writeEnvKeyValues()`（`EnvFileService.cj:175-208`）。N 个 key 触发 N 次读-改-写与 N 次写库，既是 1.7 并发丢更新的放大器，也无批量原子性。
3. **临时文件固定名**：`atomicWriteFile()` 的 tmp 路径恒为 `"${path}.tmp"`（`EnvFileService.cj:252`），并发写共用，削弱原子写保证。
4. **生产代码遗留调试输出**：共 **26 处** `println("[STARTUP-DIAG]...")` 调试行——`main.cj` 20 处（`278,280,288,290,304,319,462,464,472,474,488,503,727,793,828,835,838,913,982,987`）+ `ConfigSyncHandler.cj` 6 处（`50,52,57,77,96,106`），其中 `ConfigSyncHandler.cj:50-52` 打印"obtaining ORM.executor()"等诊断信息。MNT-3 / G11 的"残留数=0"须覆盖全部 26 处（原 11 处清单不完整）。
5. **入口数量多于 brief 的 6 个**：`/config/add`（`ConfigRoute.cj:27`）、`/config/batch`（`ConfigRoute.cj:55`）、`/config/import`（`ConfigRoute.cj:56`）与 CLI `unset`（`config_cli.cj:127-140`）均为写 config 表且不回写 `.env` 的入口，收敛范围需覆盖。
6. **`scheduledSync()` 的双重问题**：除无调用点（死代码）外，其实现每次全量比对（`ConfigSyncHandler.cj:179-240`）使用 `findAllEnvConfigs()`（`:181`），与 `startupSync()` 逐条 `findConfigByEnvKey`（`:64`）口径不一致；且 `scheduledSync()` 中新建实体的敏感值走 `resolvedValue`（`:205,:221`），而 `resolveConflict()` 对敏感值返回 `***`（`:256-258`），此处与其余路径一致但依赖调用方自觉。
7. **手工同步 API 的精确路径**：`SyncRoute.cj` 实际为 `/sync/from-fs`（`SyncRoute.cj:41`）、`/sync/to-fs/:entityType/:entityId`（`SyncRoute.cj:46`）、`/sync/all`（`SyncRoute.cj:51`），brief 以方法名表述，此处给出精确 URL 供 spec/design 引用。
8. **第二套 `.env→config` 同步实现**：`ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`）读 `.env` 后直接 `entity.value = Some(value)` 明文落库、无敏感掩码；当前全 src 无调用点，但与 `ConfigSyncHandler.startupSync()` 构成并存的第二套实现，属"第二套同步实现"缺口（review R6-2），设计中应删除或改为委托统一 handler。
9. **第二套敏感掩码实现**：`ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`）采用"前 4 + `****` + 后 4"格式，被 `getConfigByKey` / `getConfigsByGroup` / `getAllConfigs`（`ConfigService.cj:942-985`）使用；与 `ConfigSyncHandler` 的 `***`（`ConfigSyncHandler.cj:256-258`）口径冲突，破坏"敏感判定实现位置数=1"，且可能出现双重掩码 `******` 或 `abcd****wxyz`；需统一为 `***`。

### 1.9 既有审计设施现状（第三轮新发现，原 research 未覆盖）

第三轮复核（`review.md` 第九、十节）回查 `sql/uctooDB.sql` 与审计链路后发现：系统**已有两套可复用审计设施**，原四份文档与前两轮评审均未识别。现状如下：

1. **`sync_log`：完整的同步审计设施**：`sql/uctooDB.sql:7355-7385` 建表，字段含 `entity_type` / `source_path` / `operation` / `direction` / `status` / `message` / `error_detail` / `sync_source` / `duration_ms` / `creator`（`uuid` 类型，`:7366`）/ `created_at` 等；配套完整的 `SyncLogPO` / `SyncLogDAO` / `SyncLogService` / `SyncRoute` / `SyncController` 与 `/api/v1/uctoo/sync_log` 查询 API。DDL 注释将 `entity_type` 限定为 `agent`/`agent_skill`（`:7373`）、`status` 限定为 `success`/`failed`（`:7377`）、`sync_source` 限定为 `business`/`sync_system`/`manual`/`startup`（`:7380`）——config 接入属注释语义扩展，无需 DDL 变更。
2. **`operate_log`：全局请求体审计**：`sql/uctooDB.sql:6169-6197` 建表，`params` 为 `text NOT NULL`（`:6174`），无长度限制、无脱敏；由 `OperateLogMiddleware` 全局挂载（`src/app/main.cj:538-541`）对所有 API 请求自动写入——`OperateLogMiddleware.cj:26` 的 `getRequestParams(req)` 无条件收集全部 query + 请求体，`:93-95` 把请求体原文写入 `_body`，`OperateLogService.cj:982` 将 `params` 原样落库。
3. **`sync_log` 复用前必修的三处既有缺陷**：① `SyncLogService.cj:36` 把 `creator` 写死为 `Some("sync_system")`，非 UUID 字符串写入 `uuid` 列（`uctooDB.sql:7366`）触发 SQL 异常并被 `catch` 吞掉（`:44-47`），表现为"日志静默丢失"；② `SyncLogService.cj:118` 按 `status='error'` 查失败，与 DDL 注释的 `failed`（`uctooDB.sql:7377`）不一致；③ `createLog`（`SyncLogService.cj:14`）当前全 src 无调用点（仅 `SyncRoute` 构造了 service），复用须显式接入。
4. **校验失败消息含明文真值**：`ConfigValidator.cj:62/74/85/104/144/148` 的失败消息直接拼接 `${value}`；写入 `sync_log.error_detail` 或个人错误详情前必须脱敏（对敏感键只记错误码与规则名）。

**调研结论（第三轮新增）**：`operate_log.params` 是"敏感值零明文"的旁路——即使 `config` 投影所有敏感项均为 `***`，通过 `/config/key/:key`、`/config/edit`、`/config/batch`、`/config/import` 写入敏感键时，`OperateLogMiddleware` 仍会把完整请求体原文写进 `operate_log.params`，审计表照样保存完整密钥；既有四份文档与前两轮评审均未识别这条旁路（`review.md` §10.3）。据此确认方向：**审计设施复用而非新建**——本期 DDL 维持 8 列，不新增 `operator_id` 列、不新建审计表；复用 `sync_log` 承载操作人（`creator`）/结果（`status`）/失败详情（`error_detail`），`config.write_source` 列保留做按行来源展示，二者职责不同、不算重复建设（`review.md` §10.1/§10.2）。

---

## 二、已有可复用基础设施盘点

> 仅列与本次任务强相关的部分；"复用方式"只作方向判断，具体实现由 design 步细化。

### 2.1 编排核心：SyncManager
- `src/app/services/sync/SyncManager.cj`：单例 + `initialize()` + `setupHandlers()`（`:14-58`）；`syncFromFileSystem`/`syncToFileSystem` 统一封装 `SyncContext.enter/exit` 与 `retryManager.executeWithRetry`（`:60-104`）；`syncAll()` 按 `TopologySorter.sort` 顺序遍历 handler 做全量同步（`:106-137`）；`getHandler`/`getRegisteredEntityTypes` 供外部查询（`:139-145`）。
- 复用方式：**改造后复用**——编排、重试、拓扑排序可原样承接；只需增加 config handler 注册，并适配"一文件多 key"基数（见 4.4）。

### 2.2 防循环与 AOP 拦截
- `src/app/services/sync/context/SyncContext`（经 `SyncManager.cj:7,71-84` 与 `SyncInterceptor.cj:8,22-24` 使用）：`SyncContext.isPresent()` 阻止同步回写再次触发同步，是 config 写库路径防循环的现成机制。
- `src/app/services/sync/interceptor/SyncInterceptor.cj:12-47`：AOP 切点 `magic.app.dao.uctoo.*` 的 `insert*|update*`，`after()` 中先判 `SyncContext.isPresent()`（`:22-24`），再按 `determineEntityType()`（`:63-71`）派发，异步 `spawn` 调 `syncToFileSystem()`（`:49-61`）。
- 复用方式：**改造后复用**——切点已覆盖 `ConfigDAO`（因 `magic.app.dao.uctoo.*` 通配），但 `determineEntityType()`/`extractIdFromArgs()` 目前不认 `ConfigDAO`/`ConfigPO`（`:63-71,83-97`），必须扩展（见 4.4）。

### 2.3 定时扫描与手工同步 API
- `src/app/services/sync/job/SyncScanJob.cj:8-28`：任务名 `sync-periodic-scan`（`:10`），cron `0 0 */5 * * *`（`:14`），`run()` 调 `SyncManager.syncAll()`（`:18-28`）。
- `src/app/services/crontab/SchedulerEngine.cj:159-162`：注册点 `ticktockInstance.addOrReplaceTask(SyncScanJob())`，注释记录"此前无注册点导致定时扫描从未运行"。
- `src/app/routes/uctoo/sync/SyncRoute.cj:31-61`：已提供 summary/status/from-fs/to-fs/all/logs/health 手工 API。
- 复用方式：**原样复用 + 范围扩展**——任务与路由骨架不动，只需让 handler 列表包含 config，即可让定时与手工 API 自动覆盖 config。

### 2.4 EnvFileService 原子写与批量写
- `src/app/services/uctoo/EnvFileService.cj`：`writeEnvKeyValue()`(`:142-173`)、`writeEnvKeyValues()`(`:175-208`)、`backupEnvFile()`/`restoreBackup()`(`:210-234`)、`atomicWriteFile()`(`:251-262`)、`readAllEnvValues()`(`:100-121`)。
- 复用方式：**原样复用 + 修正**——批量提交统一走 `writeEnvKeyValues()`，tmp 文件固定名问题（`:252`）需处理；这是 6 个入口收敛后共用的唯一 `.env` 写入设施。

### 2.5 表结构与元数据基线
- `sql/public202609152318.sql:15446-15448`（agents）、`:9328-9330`（agent_skills）：`source_path`/`sync_status`/`last_sync_at` 三件套及注释（`:15479-15481,:9383-9385`）是 config 表对齐的现成模板。
- `src/app/services/uctoo/ConfigSyncHandler.cj:86` 与 `ConfigService.cj:1013` 显示 `ConfigPO` 已有 `envKey`/`key` 字段，可作为 `env_key` 反查的现成键。
- 复用方式：**改造复用**——config 表需要补齐状态列（复用不成立论证见 4.3），但 `ConfigPO.envKey` 与 db_info 元数据登记流程（`:22079` 等）可直接承接。

### 2.6 复用度小结

| 基础设施 | 路径 | 复用度 | 复用方式 |
|---|---|---|---|
| SyncManager 编排/重试/拓扑 | `SyncManager.cj:14-137` | 高 | 改造后复用（加 config handler） |
| SyncContext 防循环 | `SyncManager.cj:71-84`；`SyncInterceptor.cj:22-24` | 高 | 原样复用 |
| AOP 拦截 | `SyncInterceptor.cj:12-97` | 中 | 改造后复用（扩展类型识别） |
| 定时扫描 + 手工 API | `SyncScanJob.cj:8-28`、`SchedulerEngine.cj:161`、`SyncRoute.cj:31-61` | 高 | 原样复用 + 范围扩展 |
| EnvFileService 原子/批量写 | `EnvFileService.cj:142-208,251-262` | 高 | 原样复用 + 修正 tmp 名 |
| agents/agent_skills 表三件套 | `sql/public202609152318.sql:15446-15448,9328-9330` | 中 | 改造复用（config 对齐补列） |
| llm_channel 密钥真相源 | `secret_crypto.cj:29`；`model_manager.cj:134-137` | 高 | 原样复用，边界不动 |

---

## 三、能力缺口分析（已有 vs 待建）

| 缺口 | 现状（证据） | 待建（本工程范围，方向层面） | 复用/新建 |
|---|---|---|---|
| 统一写入门 | 6+ 个入口各自写，API/CLI 明文落库（`ConfigService.cj:1037`） | 单一写入口收敛所有写，敏感判定与掩码统一在此 | 新建写入门；复用 `EnvFileService` |
| 敏感值单向门 | `ConfigSyncHandler` 有掩码，但 API/CLI 路径绕过（`ConfigService.cj:1037`） | 所有入口强制敏感判定，config 表只存掩码，禁止反向写 | 复用 `isSensitiveKey`/`resolveConflict` 逻辑并前移 |
| 生效状态建模 | `config` 表仅 `last_synced_at`（`sql:17346,17368`） | 声明值/生效值/待重启三态可表达 | 新建列（复用不成立论证见 4.3） |
| config 接入 SyncManager | `ConfigSyncHandler` 独立、未注册（`ConfigSyncHandler.cj:33-36`） | 实现 `SyncHandler` 并注册进 `setupHandlers()` | 复用 `SyncManager` + `SyncHandler` |
| AOP 类型识别 | 只认 AgentsDAO/AgentSkillsDAO（`SyncInterceptor.cj:63-71,83-97`） | 认 `ConfigDAO`/`ConfigPO`，按 `env_key` 反查 | 改造复用 `SyncInterceptor` |
| 一文件多 key 适配 | handler 契约是单实体单文件（`SyncManager.cj:60-89`） | key 级批量 detect/sync 适配 | 扩展 `SyncHandler` 契约 |
| 批量原子提交 | `batchUpdateConfigs` 逐条写（`ConfigService.cj:1050-1063`） | 多 key 合并为一次 `writeEnvKeyValues()` | 复用 `EnvFileService.cj:175-208` |
| 定时覆盖 config | `scheduledSync` 死代码（全 src 无调用） | 由 `SyncScanJob` 统一覆盖，实质废除死代码 | 复用 `SyncScanJob` |
| 手工 API 覆盖 config | CLI 仅 `from-env`（`config_cli.cj:201-220`） | 复用 `/sync/*` 覆盖 config | 复用 `SyncRoute.cj` |
| PC env-generator 冲突 | 全量重写抹掉模板外 key（`env-generator.ts:201-203`） | 与写入门共存，不再静默覆盖 | 跨域协同改造（P0） |
| 进程内热生效 | `getEnv` 启动期读取，改 `.env` 不重启不生效（`model_manager.cj:131`） | 生效投影可 watch / 刷新 | 新建能力（P2） |
| 同步状态列 | config 表无 `source_path`/`sync_status`/`last_sync_at` | 对齐 agents 三件套 | 新建列（走铁律 14 流程） |
| 调试输出清理 | `STARTUP-DIAG` println 残留共 26 处（`main.cj` 20 + `ConfigSyncHandler.cj` 6，见 1.8-4） | 清理或降级为日志，覆盖全部 26 处 | 改造复用 |

---

## 四、推荐工程方案（研究层方向建议，非实现方案）

### 4.1 总体形态

一句话：把当前"config 独立手写同步 + 6 个多主写入口"改造为**以 `.env` 为唯一声明真相源、经单一写入门统一收口、以既有 `SyncManager` 为编排底座向 `config` 表/进程内快照投影**的治理体系。它与 `SyncManager` 那套是"复用底座 + 业务适配"关系，与现有 `ConfigSyncHandler`/`ConfigService` 的散写逻辑是"替换/收口"关系，不新增第三套引擎。

### 4.2 核心编排草图（供后续 design 细化）

```
写入请求（API / CLI / 管理页 / PC env-generator / 人工改 .env）
        │
        ▼
[单一写入门] 校验 → 敏感判定 → 批量合并 → 原子写 .env
        │                                   │
        │                                   ▼
        │                          [分层投影]
        │                    ├─ config 表（只读视图/掩码/状态）
        │                    └─ 进程内 Config（生效投影，可 watch）
        │
        ▼
[SyncManager 编排] 注册 config handler → SyncContext 防循环
        ├─ SyncInterceptor AOP 拦截 ConfigDAO 写 → 回写 .env 投影
        ├─ SyncScanJob 定时扫描（复用 cron 0 0 */5 * * *）
        └─ /sync/* 手工 API 覆盖 config
边界：llm_channel 密钥真相源不动，config 不触碰通道密钥
```

### 4.3 复用决策（严守"优先复用"原则）

- **默认复用**：`SyncManager` 编排/重试/拓扑排序（`SyncManager.cj:14-137`）、`SyncContext` 防循环、`SyncInterceptor` AOP 骨架、`SyncScanJob` 定时、`SyncRoute` 手工 API、`EnvFileService` 原子写/批量写、`ConfigPO.envKey` 键、`llm_channel` 密钥真相源、db_info 元数据登记流程。
- **既有唯一索引事实（v1.1 纠正）**：`config.env_key` 的唯一索引 `idx_config_env_key` **已经存在**——证据 `sql/public202609152318.sql:61001-61003`、`sql/uctooDB.sql:2035`、`sql/incremental/config_table_extension.sql:49`；谓词为 `WHERE env_key IS NOT NULL`（**含软删行**）。因此"注释声称唯一但 DDL 无实际唯一索引"的判断不成立；config 补列 DDL 只需"确认既有索引存在"，不得新建重复索引，也不得 DROP/重建该索引（不动索引谓词即不动 CMP-4 口径）。
  - **衍生结论①（存量重复核对降级）**：因唯一索引已在，存量 `env_key` 重复核对从"人工阻塞项"降为"一次性确认查询 + 留档"：`SELECT to_regclass('public.idx_config_env_key');` 与 `SELECT env_key, count(*) FROM public.config WHERE env_key IS NOT NULL GROUP BY env_key HAVING count(*) > 1;`。仅当查询显示索引缺失（生产库未应用 `config_table_extension.sql`）才恢复"先去重、后建索引"流程。
  - **衍生结论②（软删键复活路径）**：索引谓词 `env_key IS NOT NULL` 包含 `deleted_at` 非空行，故 `Gateway.unset()` 软删后再 `set` 同一 key 会撞唯一索引（`insertConfig` 必失败）。设计须明确**复活软删行**路径：`set()` 遇 `env_key` 已存在（含软删）⇒ 查含软删行 → 清 `deleted_at` → 更新值；`findConfigByEnvKey` 需提供"含软删"查询变体。
- **确需新建/扩列及理由**：
  - `config` 表补 `source_path`/`sync_status`/`last_sync_at`（对齐 `agents` 三件套）——**复用不成立理由**：现有 `last_synced_at`（`sql:17346`）只是"最后一致时间"的单一标量，不具备文件标识、状态机与幂等键语义（`env_key` 本身已有唯一索引 `idx_config_env_key`，可直接作幂等键，见本节前文），承载不了 handler 模型所需的"文件→实体"标识与 `synced/pending/error` 状态；这是铁律 9 要求的论证，须在 spec/design 固化。
  - 生效状态字段（`declared_value`/`effective_value`/`pending_restart`）——**复用不成立理由**：现有 `value` 单列无法同时表达"声明值"与"生效值"，更无"待重启"信号，三态建模要求新维度。
  - `SyncHandler` 的 key 级批量适配——**复用不成立理由**：既有契约是"单实体单文件/单 ID"（`SyncManager.cj:60-89`、`SyncInterceptor.cj:83-97`），config 是"一文件 N key"，基数不同，无法原样复用。
  - 单一写入门——**复用不成立理由**：现状 6+ 入口各自实现写逻辑（`ConfigService.cj:1011-1048`、`env-generator.ts:245` 等），没有任何统一收口点，必须新建。

### 4.4 必须扩展点（复用不成立处）

1. `SyncHandler` 支持 config 的"一文件 N key"批量 detect/sync，按 `env_key` 作为 key 级唯一标识。
2. `SyncInterceptor.determineEntityType()`（`SyncInterceptor.cj:63-71`）与 `extractIdFromArgs()`（`:83-97`）增加 `ConfigDAO`/`ConfigPO` 识别，并按 `env_key` 反查（既有 `ConfigPO.envKey` 见 `ConfigSyncHandler.cj:86`、`ConfigService.cj:1013`）。
3. `SyncManager.setupHandlers()`（`SyncManager.cj:36-58`）注册 config handler，使 `syncAll`（`:106-137`）、定时与手工 API 自动覆盖。
4. 敏感掩码逻辑从 `ConfigSyncHandler`（`:254-273`）前移到统一写入门，堵住 `ConfigService.cj:1037` 明文落库缺口。
5. `EnvFileService.atomicWriteFile()`（`:252`）临时文件固定名问题需处理，配合批量写 `writeEnvKeyValues()`（`:175-208`）保证并发安全。

### 4.5 需新建的最小集合（调研建议，交 design 细化）

- 单一写入门（统一收口 6+ 入口，含 PC `env-generator`）。
- config 的 `SyncHandler` 实现与注册。
- config 表状态/生效字段的增量 DDL 与权限登记（`sql/incremental/`，遵循铁律 14）。
- 生效投影 watch 能力（P2）。

---

## 五、关键设计决策与风险

1. **决策（用户已拍板）**：复用 `SyncManager` 而非新造第三套引擎。原因：编排/防循环/定时/手工 API 已成熟（`SyncManager.cj:14-137` 等），新造成本高且违反用户硬约束。
2. **决策（用户已拍板）**：敏感值 `.env` 唯一真相源、config 表只存掩码。原因：既有 `ConfigSyncHandler` 掩码机制方向正确（`ConfigSyncHandler.cj:254-273`），且 `llm_channel` 已是密钥真相源（`secret_crypto.cj:29`、`model_manager.cj:134-137`）。
3. **决策（研究结论）**：config 采用"单一写入门 + 分层投影"而非照搬 agent 的 LWW。原因：`ChangeDetector.cj:46` 证明 agent 那套的时间戳不真实且不参与判定，是单向覆盖而非双向冲突检测；config 在源头消除冲突更优。
4. **风险（最高）**：`ConfigService.cj:1037` 明文落库绕过掩码，与用户硬约束直接冲突——缓解：写入门收口时强制敏感判定前移（见 4.4-4）。
5. **风险**：`batchUpdateConfigs()`（`ConfigService.cj:1050-1063`）逐条写 + `.tmp` 固定名（`EnvFileService.cj:252`）导致并发丢更新——缓解：批量合并 `writeEnvKeyValues()` + 修正 tmp 命名 + 可选文件锁。
6. **风险**：PC `env-generator` 全量重写会抹掉模板外 key（`env-generator.ts:201-203`）——缓解：P0 一并改造，与写入门共存而非静默覆盖。
7. **风险**：`config` 表补列涉及 DB 变更——缓解：按铁律 14 走 `loaddbinfo → crudgen/plugingen → crudweb` 并补 `sql/incremental/` 增量 DDL 与权限登记。
8. **约束**：本次只做文档步，不编码、不测试、不运行 `cjpm build`（人工编译回传）；文档落 `specs/system-config-sync-v1/`，禁止 `.codeartsdoer/specs/`。

---

## 六、后续步骤指引（交接给 spec / design / tasks）

- **下一步（需求规格 spec）**：基于本研究固化 brief 已定义编号体系 `REQ-SCFG-001`~`REQ-SCFG-010`——重点覆盖单一写入门(001)、敏感值单向门(002)、生效状态一等公民(003)、6+ 入口收敛(004)、批量写合并(005)、config 接入 SyncManager(006)、SyncContext/定时/手工 API 覆盖(007)、热刷新(008)、管理页展示(009)、`llm_channel` 边界(010)。本研究新发现的明文落库缺口与额外入口须在 spec 中体现为需求项。
- **再下一步（设计 design）**：细化架构、模块、数据模型（config 表补列与生效字段）、API（写入门契约、`/sync/*` 扩展）、安全（敏感判定前移）、分期（P0~P3）；并落实 4.3 的"复用不成立"论证与 4.4 的扩展点。
- **任务规划（tasks）**：按 P0（001/002/004/005/010，含 PC env-generator 协同与明文缺口修补）、P1（006/007）、P2（008）、P3（009）分层拆解，附需求覆盖追踪矩阵与验收清单。

---

# 附录 A：本研究直接复用的关键文件索引

| 用途 | 文件 | 备注 |
|---|---|---|
| 复用编排核心 | `src/app/services/sync/SyncManager.cj:14-137` | 改造后复用（加 config handler） |
| 复用防循环 | `src/app/services/sync/context/SyncContext`（经 `SyncManager.cj:71-84`、`SyncInterceptor.cj:22-24`） | 原样复用 |
| 扩展 AOP 拦截 | `src/app/services/sync/interceptor/SyncInterceptor.cj:12-97` | 改造后复用（认 ConfigDAO/ConfigPO） |
| LWW 缺陷证据 | `src/app/services/sync/detector/ChangeDetector.cj:46,109,48-78` | 研究结论依据，不复用其时间戳逻辑 |
| 复用定时扫描 | `src/app/services/sync/job/SyncScanJob.cj:8-28`；`src/app/services/crontab/SchedulerEngine.cj:159-162` | 原样复用 + 范围扩展 |
| 复用手工 API | `src/app/routes/uctoo/sync/SyncRoute.cj:31-61` | 原样复用 + 覆盖 config |
| 独立手写同步（替换对象） | `src/app/services/uctoo/ConfigSyncHandler.cj:33-274` | 掩码逻辑前移后收口；`scheduledSync` 死代码废除 |
| 写入口/缺口证据 | `src/app/services/uctoo/ConfigService.cj:1011-1063` | 明文落库与伪批量缺口 |
| 复用 `.env` 读写 | `src/app/services/uctoo/EnvFileService.cj:100-208,251-262` | 原样复用 + tmp 名修正 |
| 启动双链路证据 | `src/app/main.cj:279,285-300,303-310,463,469-484,486-490` | 现状依据 |
| 写入口路由证据 | `src/app/routes/uctoo/config/ConfigRoute.cj:27-58`；`src/app/controllers/uctoo/config/ConfigController.cj:73,830-864,880-941,1015` | 收敛范围依据 |
| CLI 入口证据 | `src/cli/config_cli.cj:111-140,201-220` | 收敛范围依据 |
| PC 多主来源证据 | `apps/pc-client/electron/modules/env-generator.ts:201-203,236-248,253-295` | P0 协同改造依据 |
| 表结构基线 | `sql/public202609152318.sql:9328-9330,9383-9385,15446-15448,15479-15481,17325,17346,17368` | config 补列与复用不成立论证依据 |
| 密钥真相源边界 | `src/utils/secret_crypto.cj:29`；`src/model/model_manager.cj:131-144`；`src/plugin/cordis_host_services.cj:173` | 原样复用，边界不动 |

---

**报告结论一句话**：系统已有成熟的 `SyncManager` 双向同步底座但 config 完全没接进去，反而形成 6+ 个多主写入口、4 个割裂生效域、敏感值明文落库缺口与非并发安全的 `.env` 读改写；复用该底座并做 key 级批量与敏感门扩展、把写入收敛到单一门，是成本最低且符合用户硬约束的方向。
