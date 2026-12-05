# 文档复核报告与决策建议：system-config-sync-v1

> 复核对象：`gate-research.md`（实为 `research.md`）/ `spec.md` / `design.md` / `tasks.md`（另有派单底稿 `_brief.md`）
> 复核日期：2026-11-30 · 复核角色：独立复核（不参与原四份文档写作）
> 复核方式：逐条回查文档中的代码引用与数据库 DDL 证据，重点校验"按文档实现是否可编译、可执行、可验收"。
> 结论性质：**闸口建议，不替代用户最终决策**。
> **第二轮复核（v1.1 修订后）见第九节**：首轮 R1~R6 已全部关闭；本轮新增 N1~N7，其中 N1/N2/N3/N4 建议在确认闸口与执行 DDL 前完成 v1.2 小修。
> **第三轮复核（结合既有审计表）见第十节**：`uctooDB.sql` 已有 `sync_log` / `operate_log` 审计表。结论：**撤回 N2 的"新增 operator_id 列"建议**，改为复用 `sync_log`（本期 DDL 维持 8 列）；同时新增更严重的 **N8：`operate_log.params` 会明文记录配置写入请求体，直接违反 REL-1/SEC-1**。
> **第四轮复核（v1.2 修订后）见第十一节**：R1~R6、N1~N8 已实质落到 v1.2 文档；仍发现 1 项阻塞性**阶段归属倒置**（N9）与 2 项低风险漂移（N10/N11），建议 N9 修复后再确认闸口。
> **第五轮复核（v1.3 修订后）见第十二节**：N9/N10/N11 已全部关闭；新增 1 项中风险事实漂移 **N12**（`ConfigSyncHandler` 类早已存在，"最小类骨架"前提与事实不符）与 2 项低风险项（N13/N14），建议 v1.4 措辞纠正后关闸。

---

## 一、总体结论（闸口建议）

**不建议现在直接确认四份文档进入编码。建议先完成一轮文档修订（v1.1），再审阅确认。**

- 四份文档骨架完整、编号体系统一（`REQ-SCFG-001~010`、61 条 EARS 逐条映射）、追踪矩阵无游离任务，复用方向与用户硬约束一致。
- 但存在 **6 组阻塞性错误/缺口**，其中 3 组属于"按文档实现会直接失败"的事实错误：
  1. `config.env_key` 唯一索引**已存在**，文档结论相反（影响 DDL、T-001、K7）；
  2. 启动后 `pending_restart` **没有清零路径**，会导致所有配置永久显示"需重启生效"；
  3. `ConfigSyncHandler` 同包自定义 `SyncResult` 与同步框架 `SyncResult` **重名**，T-022 无法编译。
- 另有 3 组范围/可行性缺口：Deleted 语义不可实现、热刷新首键不可热生效、入口收敛一刀切与若干遗漏写/掩码路径。
- 修订完成前，**仅建议并行启动 T-004**（`EnvFileService` 唯一 tmp + 写互斥 + `removeEnvKeys`），它不依赖上述争议点。

---

## 二、已核实属实的关键引用（抽样）

以下引用经逐条打开源码/DDL 核对，与文档一致，可作为后续编码的可靠依据：

| 文档结论 | 证据 | 结论 |
|---|---|---|
| 敏感判定 12 关键词（非 11） | `src/app/services/uctoo/ConfigSyncHandler.cj:267-273` | 属实 |
| `updateConfigByKey` 明文写库缺口 | `src/app/services/uctoo/ConfigService.cj:1011-1048`，缺口在 `:1037` | 属实 |
| 伪批量逐条写 | `ConfigService.cj:1050-1063`（`:1053-1058`） | 属实 |
| `.env` 固定 tmp 名 | `src/app/services/uctoo/EnvFileService.cj:251-262`（`:252`） | 属实 |
| 批量写设施 | `EnvFileService.cj:175-208` | 属实 |
| 只注册 agent / agent_skill | `src/app/services/sync/SyncManager.cj:36-58`（`:51-52`） | 属实 |
| 空 sourcePath 只同步首个 change | `SyncManager.cj:60-70` | 属实 |
| AOP 只认 AgentsDAO/AgentSkillsDAO | `src/app/services/sync/interceptor/SyncInterceptor.cj:63-97` | 属实 |
| 文件侧时间戳取 `DateTime.now()` 且不参与判定 | `src/app/services/sync/detector/ChangeDetector.cj:46,48-78` | 属实 |
| 定时任务与注册点 | `src/app/services/sync/job/SyncScanJob.cj:8-28`；`SchedulerEngine.cj:159-162` | 属实 |
| `/sync/*` 精确 URL | `src/app/routes/uctoo/sync/SyncRoute.cj:31-61` | 属实 |
| `/config/*` 路由行号 | `ConfigRoute.cj:27-29,55-58` | 属实 |
| CLI `unset` 写空串 | `src/cli/config_cli.cj:133` | 属实 |
| PC 三处全量覆盖 | `apps/pc-client/electron/modules/env-generator.ts:245,259,294` | 属实 |
| agents/agent_skills 三件套 | `sql/public202609152318.sql:9328-9330,15446-15448` | 属实 |

---

## 三、必须修正（阻塞编码）

### R1 唯一索引事实错误 + 软删键复用 + 存量明文回填（最高优先）

**错误陈述**：design D4 / K7 / research §4.3 称 `config.env_key` "注释声称唯一但 DDL 无实际唯一索引"。

**事实**：唯一索引已存在，三处证据：

- `sql/public202609152318.sql:61001-61003`
  `CREATE UNIQUE INDEX "idx_config_env_key" ON "public"."config" ... WHERE env_key IS NOT NULL;`
- `sql/uctooDB.sql:2035`
  `CREATE UNIQUE INDEX "idx_config_env_key" ON "config" ("env_key") WHERE (env_key IS NOT NULL);`
- `sql/incremental/config_table_extension.sql:48-49` 明确创建该索引。

**连带后果与修订要求**：

1. `design §4.4` 新增 `idx_config_env_key_active` 属重复索引，应删除该步骤，改为"确认既有索引存在"。
2. `tasks T-001` 的"存量 env_key 重复核对"前提不成立（索引在则不可能重复），应降级为一次性确认查询。
3. `K7` 风险描述需重写，不应再作为"幂等唯一性无 DB 保障"的风险。
4. **软删键无法复用**：既有索引谓词为 `env_key IS NOT NULL`（包含 `deleted_at` 非空行）。`Gateway.unset()` 软删后再 `set` 同一 key，`insertConfig` 必撞唯一索引。设计必须明确二选一：
   - 复活软删行（按 `env_key` 查含软删行，清 `deleted_at` 后 update），并规定 `findConfigByEnvKey` 需配套"含软删"查询；或
   - 调整索引谓词为 `WHERE deleted_at IS NULL AND env_key IS NOT NULL`（需 DROP/重建旧索引，须明确允许并评估 CMP-4 口径）。
5. **存量明文回填清洗**：DDL 目前 `declared_value = value`，会把历史明文（由 `ConfigService.cj:1037` 造成）复制进新列，违反 REL-1。回填必须：
   - `is_sensitive = true` 的行：`value` / `declared_value` / `effective_value` 统一置 `***`；
   - `declared_hash` 不在 SQL 伪造，留空由首次 `detectChanges()` 补齐。

**涉及文档**：`research.md` §4.3；`design.md` D4、§4.4、K7；`tasks.md` T-001、T-002。

---

### R2 启动后 `pending_restart` 永不清零（状态机缺启动对账）

**问题**：`design §3.6` 仅在"热刷新成功"时置 `pending_restart = false`。进程重启后所有声明值实际上都已生效，但 `syncFromFileSystem` 若仍按"非白名单 → true"写入，管理页将**永久显示"需重启生效"**；敏感键"首批恒 true"更严重。

**修订要求**：

- 增加启动对账规则：`TriggerSource.Startup` 时，所有键 `effective_value = declared_value`、`pending_restart = false`（因 `main()` 在启动早期已 `Config.env.load()`）。
- 在 `design §3.6` 状态机、`§3.2.2` 写入规则、`tasks T-023` 中同步落点。
- 明确 `pending_restart` 与 `sync_status` 的正交关系不受影响。

**涉及文档**：`design.md` §3.6、§3.2.2；`tasks.md` T-012、T-023、T-032。

---

### R3 `SyncResult` 同名冲突，T-022 无法编译

**问题**：`src/app/services/uctoo/ConfigSyncHandler.cj:13-33` 在同包内自定义了 `SyncDetail` 与 `SyncResult`。而 `SyncHandler` 契约要求 `syncFromFileSystem` / `syncToFileSystem` / `detectChanges` 返回 `magic.app.services.sync.model.{SyncResult, FileChange}`。实现接口时必然重名冲突。

**连带影响**：`src/cli/config_cli.cj:209-215` 依赖旧 `manualSyncFromEnv()` 的 `SyncResult`（`successCount/totalCount/failedCount/details/envKey`），T-016 要求保持命令输出兼容，必须一并适配。

**修订要求**：

- 在 design 明确：重命名本地类型（如 `ConfigSyncReport` / `ConfigSyncDetail`），或迁移到独立文件并改用 `SyncBatchResult`；
- `tasks T-022` 增加"旧 report 类型迁移 + `config_cli` 输出适配"子项；
- `tasks T-016` 明确 `config sync from-env` 的新返回值来源。

**涉及文档**：`design.md` §3.2.1、§3.2.5；`tasks.md` T-016、T-022。

---

### R4 `Deleted` 变更语义不可实现

**问题**：`SyncManager.cj:118-124` 对 `ChangeType.Deleted` 只调用 `offlineDeletedAgent`，非 agent 实体直接 `continue`，handler 收不到调用。而 `design §3.2.3` 称 config 走"记录 + 状态标 error"，同时又声明"不修改 `SyncManager`、CMP-3 零回归"，二者矛盾。

**修订要求（二选一，必须写死）**：

- 方案 A（推荐，改动最小）：接受"删除变更对 config 跳过"，删除 design 中"记录 + 标 error"表述，并在 spec/design 明示"显式删除仅由 `Gateway.unset()` 负责"；
- 方案 B：小幅扩展 `SyncManager.offlineDeletedAgent` 支持 config（按 `env_key` 标 `sync_status='error'`），同时放弃"零改动 SyncManager"的说法，并补充 CMP-3 回归范围。

**涉及文档**：`design.md` §3.2.3；`tasks.md` T-023、T-025、T-029；`spec.md` 5.6/5.7 相关表述。

---

### R5 热刷新首键不可热生效 + 私有 API 不可调用

**问题一**：`main.cj:1085-1097` 在 `startChannelProbeScheduler()` 中把 `intervalSeconds = AppConfig.channelProbeInterval` 固化进闭包。即使 hot refresh 改了 `Config.channelProbeInterval`，运行中的探活循环仍用旧值 → D1 白名单首键 `CHANNEL_PROBE_INTERVAL_SEC` "不重启生效"为假。

**问题二**：D1 reload 拟调用 `Config.parseIntEnv(...)`，但该方法在 `src/config/config.cj:345` 是 `private static`，跨类不可访问。

**修订要求**：

- 改造探活调度循环为每轮重读（如 `sleep(Duration.second * AppConfig.channelProbeInterval)`），或提供可唤醒机制；
- reload 逻辑放回 `config.cj` 内（新增 `public static func reloadChannelProbeSettings()`），或开放 `parseIntEnv`；
- `tasks T-031` 增加上述两处改动点；
- 修正后其余 3 个白名单键（threshold/window/throttle）已在 `channel_service.cj:561-609` 实时读取，可热生效。

**涉及文档**：`design.md` D1；`tasks.md` T-030、T-031、T-033。

---

### R6 入口收敛与范围完备性缺口

1. **`/config/add|edit|del` 一刀切转 Gateway 会失败**：存量 UI 配置（如 seed `upload`/`wechat`，`sql/public202609152318.sql:17374-17375`）`env_key` 为 NULL，无键可写 `.env`。需明确分支：`env_key` 为空 → 保留表内 CRUD；非空 → Gateway。涉及 `design §3.8 #3`、`tasks T-014`。
2. **遗漏明文写库路径**：`ConfigService.syncFromEnvFile()`（`ConfigService.cj:1131-1166`）读 `.env` 后直接 `entity.value = Some(value)` 落库、无敏感掩码。虽当前无调用点，但 G1 静态核查会命中，且属"第二套同步实现"。需在 T-009/T-018 中删除或改为委托 handler。
3. **第二套掩码实现**：`ConfigService.maskSensitiveValue()`（`ConfigService.cj:1124-1129`）采用"前 4 + `****` + 后 4"格式，被 `getConfigByKey` / `getConfigsByGroup` / `getAllConfigs`（`:942-985`）使用。这与 D3 的 `SENSITIVE_MASK = "***"` 冲突：
   - 破坏 MNT-2"敏感判定实现位置数=1"；
   - 响应可能出现 `******`（对 `***` 再次掩码）或 `abcd****wxyz`，与 `design §5.5` 示例不一致。
   - 需纳入 T-010 / T-035，统一为 `***`（或明确"部分掩码"策略并同步修改 spec SEC-4 与 design 示例）。
4. **`[STARTUP-DIAG]` 清单不全**：实际 26 处，文档仅列 11 处。除 `main.cj:278,280,288,290,304` 与 `ConfigSyncHandler.cj:50,52,57,77,96,106` 外，还有 `main.cj:319,462,464,472,474,488,503,727,793,828,835,838,913,982,987`。MNT-3 / G11"残留数=0"按现有清单不可达。需补全清单，或将 MNT-3 范围限定为"配置同步相关"并明确排除项。
5. **PC 跨进程机制未定义**：Electron 进程无法直接调用 Cangjie `ConfigWriteGateway.mergeTemplate()`（不同语言、不同进程）。`design D2 规则 4` 与 `tasks T-017` 的落盘路径不成立。需决策：
   - 推荐：PC 侧仅做本地增量 merge；投影由 runtime 启动时 `syncAll(Startup)` + `.env` 指纹检测补齐（PC 先写 `.env` 再拉起 runtime，时序成立）；
   - 或：新增后端 merge HTTP 端点（需鉴权、需新增权限登记，范围扩大）。
6. **spec 自身两处需校准**：
   - `EARS-SCFG-004-02` / `MNT-1` 把"人工直接改 `.env`"计入"必须经写入门"，该入口本质不可拦截（design 也改用指纹检测），验收必然失败。需在 spec 中给出豁免措辞。
   - `PERF-2`"50 键批量 ≤ 单键 1.5 倍"包含 50 次 DB upsert，基本不可达。建议放宽（如 `≤ max(500ms, 3×单键)`）或明确计量口径（仅 `.env` 提交 vs 端到端）。

**涉及文档**：`design.md` §3.8、D2、§5.5；`tasks.md` T-009、T-010、T-014、T-017、T-018、T-035；`spec.md` 5.4、4.1、4.4。

---

## 四、三个待定项的决策建议

### 4.1 `Config.env.load():54` 明文日志是否豁免

**建议：不豁免，纳入 P0 顺带修复。**

- 事实链：`src/config/config.cj:54` 将 `key=value` 拼入返回串；`src/cli/skill_cli.cj:31-32` 把该返回串整体写入 `LogUtils.info`，确会输出明文密钥。
- 补充修正：K11 的表述"启动日志可能含明文"不精确——Web 启动路径（`main.cj:1138`）丢弃返回值未打印，实际泄漏点在 skill CLI。
- 修复方式：`config.cj:54` 只记录 key 或计数（不拼 value）；`skill_cli.cj:32` 不打印明细。
- 归入 `tasks T-011`（安全边界）或 T-018 的安全顺带项，成本极低、风险极小。

### 4.2 P2 是否扩展敏感键热刷新

**建议：本期不扩展。**

- 维持首批 4 个非敏感探活键；且必须先完成 R5 才能让 4 键真正可用。
- 敏感真值热注入涉及 `setEnv` 真值注入链路、密钥生命周期与审计，收益低、风险高。
- 若后续要做，应单独立项并明确"仅从声明层取真值"的验证用例，不并入本期 P2。

### 4.3 PC 侧 TS 敏感清单与 `SensitiveKeyRule` 的同源机制

**建议：不引入跨语言清单，改写 D2 合并规则。**

- 将 D2 改为"**只补充缺失键，已有非空值一律不覆盖（空值可由模板补）**"。
  - 满足 `EARS-SCFG-004-03`（未声明键一个不删）；
  - 天然保护基线中的真实密钥，无需 TS 侧已知敏感清单；
  - 敏感判定唯一源永久留在 Cangjie `SensitiveKeyRule`，从根上消除漂移。
- 若业务坚持"模板覆盖同名键"语义，则采用：
  - 单一 JSON 清单（如 `config/sensitive_keys.json`）作为唯一源；
  - 构建期生成 TS 常量与 Cangjie 常量（或 Cangjie 启动读取）；
  - CI/静态检查断言两侧一致。
- 不推荐"文档约定 + 两处手写"（无法防漂移），也不推荐 TS 自行判定敏感性（会成为第二定义点，违反 MNT-2）。

---

## 五、两个人工阻塞项的处理建议

### 5.1 存量 `env_key` 是否有重复需核对

**建议：降级为"一次性确认"，不作为独立阻塞项。**

- 因唯一索引已存在（见 R1），若索引生效则不可能存在重复值。
- 仍建议执行并留档一条查询：
  - 确认索引：`SELECT to_regclass('public.idx_config_env_key');`
  - 确认重复：`SELECT env_key, count(*) FROM public.config WHERE env_key IS NOT NULL GROUP BY env_key HAVING count(*) > 1;`
- 若查询显示索引缺失（说明生产库未应用 `config_table_extension.sql`），再恢复"先去重、后建索引"流程。

### 5.2 增量 DDL 人工执行 + `loaddbinfo → crudgen → 权限登记`

**建议：先修订文档（R1）再执行；执行内容与顺序如下。**

1. 执行前备份 `permissions`、`role_has_permission` 与线上 `config` 表数据。
2. DDL 内容：8 个 `ADD COLUMN IF NOT EXISTS` + 存量回填（敏感行洗成 `***`）+ **不新建唯一索引**（既有 `idx_config_env_key` 已满足幂等唯一性）。
3. 若决定支持"软删后复用 key"，先按 R1 方案确定"复活软删行"或"调整索引谓词"，再写脚本；不得只新增一个重复索引。
4. 执行后依次 `loaddbinfo → crudgen/plugingen → crudweb`；新列读写代码写在 `//#endregion AutoCreateCode` 之后。
5. 权限登记：本次**不新增路由**，`/api/v1/uctoo/config/*` 权限已由 `sql/incremental/config_permissions.sql` 登记，执行后核对即可，无需新增；若 crudgen 重生成 `database.uctoo.config` 节点，需核对既有记录不被破坏。
6. 升级核对：CMP-1 行数与内容、CMP-2 `last_synced_at` 语义、REL-1 敏感行无明文（含新列）。

---

## 六、非阻塞小错（修订时顺手修正）

| # | 位置 | 问题 | 修正 |
|---|---|---|---|
| 1 | `design §3.2.1`、`tasks T-022` | `SyncHandler` 成员数写"6 个"，实际 8 个（4 prop + 4 func，`SyncHandler.cj:6-19`） | 改为 8 个 |
| 2 | `design §4.2` | "现有 20 列"，实际 21 列（`sql:17325-17347`） | 改为 21 列 |
| 3 | `design N3`、§4.2 标题 | "9 个增量列"，实为 8 列 + 1 索引 | 改为"8 列 + 索引确认" |
| 4 | `design §1.1` | 复用度"约 78%"，按明细计算约 88% | 校算或改为"约 88%" |
| 5 | `design §4.4` | 回填 `write_source='legacy'` 不在 `WriteSource` 9 值枚举内 | 补 `Legacy` 值或改用 `manual_file` |
| 6 | `design §3.2.3` | `FileChange.lastModified` 是非 `Option` 的 `DateTime`，"留空"不可实现 | 明确写扫描时刻或 `UnixEpoch`，并声明不参与判定 |
| 7 | `tasks.md` 头部 | 称 design "958 行"，实际 960 行 | 改为 960 行或删除行数 |
| 8 | `design §3.2.2` | 新建行未说明 `name`/`key`/`component`（`component NOT NULL`，`sql:17329`）的赋值规则 | 明确 `name=key=env_key`、`component` 默认值、`config_group='other'` |
| 9 | `design §3.1.2` | 新键无 `configType`/`validationRule` 时如何校验未定义 | 明确缺省 `configType='string'`、无规则则跳过规则校验 |
| 10 | `design §8.3` | 唯一 tmp 仅进程内互斥，PC 与 runtime 跨进程写仍可能竞争 | 补充跨进程残余风险说明（或 PC 写入时序约束） |

---

## 七、建议的下一步（执行顺序）

1. 按 R1~R6 修订 `research.md` / `spec.md` / `design.md` / `tasks.md`（纯文档，不动代码）。
2. 修订完成后重新提交闸口确认；确认后进入编码。
3. 可并行启动的唯一编码项：**T-004**（`EnvFileService` 唯一 tmp + 写互斥 + `removeEnvKeys`），不依赖上述争议点。
4. T-001 / T-002 / T-003 必须等 R1 定稿后执行（索引口径、软删复用、存量明文清洗会直接影响脚本内容）。
5. 待定项按本文第四节结论落定：env 日志不豁免；P2 不扩展敏感键热刷新；PC 合并改为"只补缺不覆盖已有非空值"。

---

## 八、复核结论一句话

四份文档方向正确、证据基础扎实，但当前版本存在"唯一索引事实错误、启动状态不复位、类型重名不可编译、Deleted 语义落空、热刷新首键失效、入口与清单不全"六类缺陷，**建议先修订再确认闸口**；其中 T-004 可立即并行开工。

---

# 九、第二轮复核记录（v1.1 修订后）

> 复核对象版本：`research.md` / `spec.md` / `design.md` / `tasks.md` 均已标注 **v1.1（2026-11-30，第三方复核后修订基线）**。
> 复核重点：首轮 R1~R6 是否真正关闭、修订是否引入新矛盾。

## 9.0 本轮结论

**v1.1 质量明显提升，首轮 R1~R6 已全部关闭。建议再做一次 v1.2 小修（N1~N4），随后确认闸口进入编码。**

- **N1、N2 必须在执行 T-003（人工 DDL）之前定稿**：N1 是功能正确性缺陷，N2 会改变 DDL 列数（若增加 `operator_id`）。
- N3/N4 影响 DDL 回填与 SEC-5 验收口径，建议同批修订。
- N5~N7 为措辞/判据一致性小项，可顺手修。
- T-004 仍可继续并行开工，不受本轮问题影响。

## 9.1 首轮问题关闭情况

| 首轮项 | 状态 | 复核证据 |
|---|---|---|
| R1 唯一索引事实错误 | ✅ 已关闭 | research §4.3 `:213-215`、design §4.3 `:589`、§4.4 `:598`、K7 `:860`、tasks T-001 `:159-165`、T-002 `:167-173` 均改为"既有索引、只确认不新建"；软删复用取定"复活软删行"（design D4 `:279`）；DDL 回填已含敏感行洗 `***`（design `:620-630`） |
| R2 启动后 `pending_restart` 不复位 | ⚠️ **部分关闭** | design §3.1.3 `:358`、§3.2.2 步骤 6 `:398`、§3.6 `:501-502` 已补"Startup 全量复位"规则；但实现落点只在 `syncFromFileSystem` 内，仅覆盖"有变更的键"，未覆盖"启动时无变更的存量键"——见 **N1** |
| R3 `SyncResult` 同名冲突 | ✅ 已关闭 | design §3.2.1 `:387` 取定改名 `ConfigSyncDetail`/`ConfigSyncReport` 并适配 `config_cli.cj:209-215`；tasks T-016 `:284`、T-022 `:336` 已落验收 |
| R4 `Deleted` 语义不可实现 | ✅ 已关闭 | design §3.2.3 `:419` 明确"方案 A：对 config 跳过，不记 error、不改状态"，删除与 CMP-3 矛盾表述；tasks T-023 同步 |
| R5 热刷新首键不可热生效 | ✅ 已关闭 | design D1 `:221-223` 新增 `reloadChannelProbeSettings()` 与"每轮读取 interval"；tasks T-031 `:409-410` 增改动点与验收 |
| R6 入口收敛/范围缺口 | ✅ 已关闭 | design §3.8 #3 `:538` 增加 `env_key` NULL 分支；`syncFromEnvFile` 删除/委托（design `:434`、T-009 `:228`）；`maskSensitiveValue` 统一为 `***`（T-010 `:236`）；`[STARTUP-DIAG]` 更正为 26 处（main 20 + handler 6，G11 `:881`、T-038 `:581`）；PC 改为本地 merge 不调 Gateway（D2 `:243`、T-017 `:292`）；spec 增加人工改 `.env` 豁免（`:223`、`:432`）并放宽 PERF-2（`:184`） |

首轮第六节 10 条非阻塞小错：第 1~10 项均已修正（8 成员、21 列、8 列+索引确认、复用度、`manual_file`、`lastModified` 写扫描时刻、960 行、`component`/`name`/`key` 赋值、`configType` 缺省、跨进程残余风险）。**仅 T-001 步骤 1 残留一处旧措辞，见 N5。**

## 9.2 本轮新增问题（N1~N7）

### N1【高·功能正确性】启动对账只覆盖"有变更的键"，未覆盖"无变更的存量键"

**问题**：v1.1 把"Startup 时全部键 `effective_value=declared_value`、`pending_restart=false`"写在 `ConfigSyncHandler.syncFromFileSystem()` 内（design `:398`）。但 `SyncManager.syncAll()` 只对 `detectChanges()` 产出的变更条目调用 handler；**启动时指纹未变的键不会进入 handler**，其 `pending_restart` 会保留上一次运行期写入的 `true`（非热刷新键普遍如此，敏感键更是恒 true），导致每次重启后管理页仍永久显示"需重启生效"——R2 的症状在"无变更键"上复发。

**判定依据**：`SyncManager.cj:106-137` 主循环为"遍历 changes → 调 handler"；`detectChanges()`（design `:403-415`）在 `declared_hash == SHA256(真值)` 时 `跳过`。

**修订要求（三选一，必须写死并落到 T-012/T-023）**：
1. 推荐：启动阶段在 `syncAll(Startup)` 之前/之后增加**一次性全量对账**（如 `ConfigSyncHandler.reconcileStartup()`：`UPDATE config SET effective_value=declared_value, pending_restart=false WHERE env_key IS NOT NULL`，敏感键同样适用，因两列均为 `***`）；
2. 或：`SyncManager` 在 `Startup` 触发时对 config handler 额外调用"全量投影"（需改 SyncManager，放弃 CMP-3"零改动"表述）；
3. 或：`detectChanges()` 在 `Startup` 时强制把所有存量行作为 `Modified` 返回（会放大首启写入量，不推荐）。

**影响文档**：`design.md` §3.2.2、§3.6；`tasks.md` T-012、T-023。

### N2【高·SEC-5 验收不可达】`operatorId` 无落点

> **第三轮修订（见 10.2）**：本条的"问题发现"成立，但"新增 `operator_id` 列"的处置建议已被撤回——应复用既有 `sync_log` 审计表，本期 DDL 维持 8 列。以下为历史记录，处置以第十节为准。

**问题**：设计多处要求"每次写入记录 `write_source` + `operatorId`"（design §4.1 Audit `:561`、§7.3 S9 `:779`、§7.4 `:795`、T-007 步骤 4 `:212`、T-006 验收 `:214`），但：
- `config` 表新增列只有 8 个，**没有 `operator_id`**（design §4.2 `:563-576`）；
- 没有新增审计表/审计写入落点；
- `ConfigWriteResult` 也不含 operator 字段。

因此 SEC-5 / MNT-5 / EARS-SCFG-001-04 的"操作人可追溯"在当前设计下**无持久化载体，验收无法执行**。

**修订要求（二选一）**：
1. 推荐：`config` 表增加 `operator_id varchar(64)`（增量列变为 9 个），Gateway 环节④写入；同步更新 §4.2、§4.3 复用理由、T-002 DDL 与 T-003 执行清单、§4.1 Audit 语义；
2. 或：明确审计落点为既有审计/操作日志链路（需给出表名/接口与查询验证方式），并把 EARS-001-04 验收改为"审计日志可检索到 operatorId"。

**注意**：该决策会改变 DDL 内容，**必须在 T-003 人工执行前定稿**。

### N3【中·SEC-5 可验证性】`write_source` 枚举值 ↔ 数据库字符串无映射

**问题**：
- `WriteSource` 枚举为 9 个 PascalCase 值（design `:322-324`，含 `SyncJob`）；
- §4.2 列注释只列 8 个小写值（`api/cli/admin_crud/pc_env_generator/import/batch/manual_file/startup`，design `:576`），缺 `sync_job`；
- DDL 回填写 `write_source='manual_file'`（`:629`），但枚举值是 `ManualFileEdit`；T-007 步骤 4 又写 `write_source=source`（直接存枚举），与 §4.2 的口径冲突；
- `PcEnvGenerator` / `ManualFileEdit` / `AdminCrud` 在当前收敛方案下可能没有实际写入点（PC 走本地 merge、人工改动由扫描发现），存在"枚举有值但永不产生"的情况。

**修订要求**：在 design 明确 `WriteSource → DB 字符串` 的映射函数（如 `toDbValue(): String`），补齐 `sync_job`，并逐一标注每个枚举值的实际产生入口；删除无产生入口的枚举值或说明其用途。T-002/T-007/T-005 同步该口径。

### N4【中·REL-1】敏感回填仅按 `is_sensitive=true` 判断，关键词命中但标记缺失的行会保留明文

**问题**：DDL 回填 `CASE WHEN "is_sensitive" = true THEN '***' ELSE "value" END`（design `:624-626`）。若存量行 `env_key` 命中 12 关键词但 `is_sensitive` 为 NULL/false（历史入口或手工 `config/add` 造成），明文会被复制进 `declared_value`/`effective_value`，违反 REL-1/SEC-1，且纯 SQL 无法表达关键词规则。

**修订要求**：
- T-002 增加**执行后核查 SQL**：按关键词（`API_KEY`/`SECRET`/`PASSWORD`/`PASSWD`/`TOKEN`/`PRIVATE_KEY`/`ACCESS_KEY`/`AUTH_CORE`/`ENCRYPTION_KEY`/`ENC_KEY`/`DATABASE_URL`/`CONNECTION_URL`）检索 `env_key`，凡 `is_sensitive IS NOT TRUE` 的行输出清单，人工确认后置 `is_sensitive=true` 并把三列洗为 `***`；
- 或在 DDL 中追加：`UPDATE config SET is_sensitive=true WHERE env_key ILIKE ANY (ARRAY['%API_KEY%', ...])`，再执行洗值 `UPDATE`（须保证顺序：先标敏感，后洗值）。

### N5【低】T-001 步骤 1 残留旧措辞

`tasks.md:162` 仍把"唯一索引对'仅注释声称唯一'"列为复用理由复核项，与 v1.1 已纠正的事实冲突，易误导执行者。建议改为"唯一索引对'是否已存在/是否需新建'（已确认存在，无需新增）"。

### N6【低】`mergeTemplate` 是无实现、无消费者的死 API

design §3.1.1 `:315` 与 §9 模块清单 `:669` 声明 `ConfigWriteGateway.mergeTemplate(...)`，但：
- D2 明确 PC 侧不调用（`:243`）；
- runtime 侧没有任务实现或使用（`tasks.md` 中无 `mergeTemplate` 相关任务）；
- 启动/扫描路径均不使用模板合并。

建议从 Gateway API 与模块清单中删除，或补一条任务说明其唯一使用方；否则会形成"文档有 API、代码无实现"的漂移。

### N7【低】收敛判据与掩码判据的例外/口径未对齐

- design §3.8 #3 `:538` 保留 `env_key IS NULL` 的 UI 配置表内 CRUD，但 design 的 MNT-1/G1 判据 `:546`/`:871` 未列出该例外；tasks 已在 `:270`、`:576` 写明。建议 design 同步，避免静态核查误报。
- design G10 `:880` 只覆盖"敏感判定副本数=0"，未含"掩码实现点=1"；T-010 `:238` 已要求统一掩码。建议 G10 补"掩码实现位置数=1"。

## 9.3 本轮闸口建议

1. **v1.2 必改（关闸前置）**：N1、N2、N3、N4。其中 N2 涉及 DDL 列数，必须早于 T-003 人工执行。
2. **随修订顺手**：N5、N6、N7。
3. **可继续并行**：T-004（`EnvFileService` 唯一 tmp + 写互斥 + `removeEnvKeys`），与本轮问题无耦合。
4. 修订完成后，四份文档可确认并进入编码；T-001/T-002/T-003 在 N1~N4 定稿后再执行。

## 9.4 本轮复核一句话

v1.1 已把首轮六类阻塞缺陷全部改到位，文档可执行性显著提升；但"启动对账覆盖面"（N1）与"审计操作人落点"（N2）仍是两处会在实现阶段返工、且会改动 DDL 的实质缺口，建议 v1.2 小修后再正式确认闸口。

---

# 十、第三轮复核（结合既有审计表，复核 review.md 结论的合理性/必要性）

> 触发：用户指出 `uctooDB.sql` 已有审计表，应评估复用而非新建。
> 复核范围：`sql/uctooDB.sql` 中与配置写入相关的审计设施；`review.md` 第九节全部结论的必要性。

## 10.0 本轮结论

用户判断成立，且比预想更有价值：

1. **已有两套可复用审计设施**：
   - `sync_log`（`uctooDB.sql:7355-7389`）：`entity_type` / `source_path` / `operation` / `direction` / `status` / `message` / `error_detail` / `sync_source` / `duration_ms` / `creator`，并有完整 `SyncLogPO/DAO/Service/Route/Controller` 与 `/api/v1/uctoo/sync_log` 查询 API。
   - `operate_log`（`uctooDB.sql:6169-6197`）：`module` / `operate` / `route` / `params` / `ip` / `method` / `creator`，由 `OperateLogMiddleware` 对所有 API 请求自动写入。
2. **撤回 N2 的"新增 `operator_id` 列"建议**：本期 DDL 维持 **8 列**，操作人审计复用到 `sync_log.creator`。N2 的"问题发现"仍成立（当前设计确实没有 operator 持久化落点），但处置方案应改为"补齐 `sync_log` 写入"，而非扩表。
3. **新增 N8（P0，比 N2 更严重）**：`OperateLogMiddleware` 会把每个 API 请求的请求体原文写入 `operate_log.params`（`OperateLogMiddleware.cj:26,93-95`；`OperateLogService.cj:982`），因此通过 `/config/key/:key`、`/config/edit`、`/config/batch`、`/config/import` 写入敏感键时，**明文密钥会直接落进 `operate_log` 表**，违反 REL-1/SEC-1。原四份文档与 review 前两轮均未识别这条旁路。
4. **其余意见复核**：R1/R3/R4/R5、N1、N3、N4 均有必要性，保留；N5/N6/N7 为可选项；决策三项（env 日志不豁免、P2 不扩展、PC 不引跨语言清单）结论不变。
5. **闸口建议更新**：v1.2 需修 N1 + N8 + N3/N4 + N2（复用 `sync_log`）。N2 不再阻塞 DDL；N8 不改变 DDL，但会改变入口清单与验收口径。

## 10.1 review.md 逐条意见的必要性复核

| 编号 | 原意见 | 本轮判定 | 复核说明 |
|---|---|---|---|
| R1 | 唯一索引事实错误 + 软删复用 + 明文回填 | **必要，保留** | 属事实错误，与审计表无关；不修会重复建索引并引发明文回填 |
| R2/N1 | 启动 `pending_restart` 不复位 | **必要，保留** | 功能正确性缺陷；审计表无法替代状态本身 |
| R3 | `SyncResult` 同名冲突 | **必要，保留** | 不修无法编译 |
| R4 | `Deleted` 语义落空 | **必要，保留** | 与 CMP-3 直接矛盾，必须取定 |
| R5 | 热刷新首键失效 | **必要，保留** | 影响 P2 验收；与审计无关 |
| R6 | 入口/清单/掩码/日志等缺口 | **必要，保留并扩展** | 入口清单需新增"审计中间件"这一类（见 N8）；其余子项仍成立 |
| N2 | `operatorId` 无落点 | **发现成立，方案修订** | 改复用 `sync_log`；不新增列/表（见 10.2） |
| N3 | `WriteSource` 与 DB 字符串无映射 | **必要，保留并强化** | 映射还需对齐 `sync_log.sync_source` 既有枚举（business/sync_system/manual/startup） |
| N4 | 敏感回填依赖 `is_sensitive=true` | **必要，保留** | 存量明文清洗依赖它；与审计表无关 |
| N5 | T-001 残留旧措辞 | 可选 | 文档一致性 |
| N6 | `mergeTemplate` 死 API | 可选（建议删） | 不影响正确性，但违反最小设计 |
| N7 | MNT-1/G1/G10 判据口径 | 可选 | 静态核查易误报，建议对齐 |
| 决策1 | `Config.env.load` 日志不豁免 | **必要** | 真实泄漏点在 `skill_cli.cj:32` |
| 决策2 | P2 不扩展敏感键热刷新 | **合理** | 与审计无关，维持 |
| 决策3 | PC 不引跨语言敏感清单 | **合理** | 复用 `sync_log` 与该结论不冲突 |

**额外结论**：`config.write_source` 这一列是否有必要保留？——**建议保留**。理由：规格要求"每条展示投影可追溯到写入来源"（`spec.md:817`），按行直接展示无需 join `sync_log`；`sync_log` 承担"历史审计 + 操作人 + 失败详情"，二者职责不同，不算重复建设。同理，不新增审计表、不新增 `operator_id` 列。

## 10.2 N2 修订：复用 `sync_log`（不建表、不加列）

### 10.2.1 字段映射（Gateway 每次写入落一条）

| `sync_log` 字段 | 配置写入取值 | 说明 |
|---|---|---|
| `entity_type` | `config` | 扩展既有注释（agent/agent_skill）即可，无需 DDL |
| `source_path` | `env_key` | 与 config 投影伪路径一致 |
| `operation` | `create` / `update` / `delete`（`unset`） | 复用既有枚举语义 |
| `direction` | `fs_to_db` | 声明层（`.env`）→ 投影（config） |
| `status` | `success` / `failed` | **注意**：`sync/SyncLogService.cj:118` 现在按 `status='error'` 查失败，需统一为 `failed` 或同步改查询 |
| `message` | `config write via api/cli/pc/sync; sensitive=true/false` | **禁止拼接真值** |
| `error_detail` | 错误码 + 脱敏消息 | **禁止拼接真值**（见 10.2.2） |
| `sync_source` | `business` / `sync_system` / `manual` / `startup` | 与 `WriteSource` 对齐映射（一并解决 N3） |
| `duration_ms` | 写入门耗时 | 可空 |
| `creator` | API/CLI 传用户 UUID；PC/启动/定时传 NULL | **uuid 列**，不可写 `"sync_system"` 等非 UUID 字符串 |

### 10.2.2 复用前必须修的三处既有缺陷

1. **`creator` 被写死且非法**：`src/app/services/sync/SyncLogService.cj:36` 固定 `po.creator = Some("sync_system")`，而 `sync_log.creator` 是 `uuid` 类型（`uctooDB.sql:7366`），写非 UUID 会触发 SQL 异常并被 `catch` 吞掉，表现为"日志静默丢失"。需给 `createLog` 增加 `creator: Option<String>` 参数；非用户入口传 `None`（写 NULL）。
2. **`createLog` 无调用点**：该服务目前未被任何 handler 调用（仅 `SyncRoute` 构造了 service）。复用时应在 Gateway 环节④与 config handler 投影失败/成功处显式接入；失败不影响主流程（沿用 try/catch）。
3. **错误消息含真值**：`ConfigValidator` 的失败消息拼接了 `${value}`（`ConfigValidator.cj:74,85,104`）。若 Gateway 把该消息写进 `error_detail` 或返回给调用方，敏感值会二次泄漏。写入 `sync_log` 前必须脱敏（对敏感键只记错误码与规则名）。

### 10.2.3 对文档的落点

- `design.md` §4.1/§7.3 S9/§7.4：审计落点改为 `sync_log`，删除任何"新增审计列/表"的暗示；说明 `config.write_source` 与 `sync_log` 的分工。
- `design.md` §4.2：**保持 8 列**（不新增 `operator_id`）。
- `tasks.md` T-007：步骤 4 的 `operatorId` 改为"写 `sync_log`（`creator`）"；验收改为"按 `source_path=env_key` 可在 `sync_log` 检索到操作人与结果"。
- `tasks.md` T-005/T-002：不受影响（枚举仍 9 值，DDL 仍 8 列）。

## 10.3 N8【P0·新增】`operate_log.params` 明文记录配置写入请求体

### 10.3.1 证据链

- `OperateLogMiddleware.cj:26`：`let params = getRequestParams(req)`，无条件取全部 query + 请求体。
- `OperateLogMiddleware.cj:93-95`：`params.add("_body", req.body)`，**请求体原文**进入参数串。
- `OperateLogService.cj:982`：`operateLog.params = params`，原样落库。
- `operate_log.params` 为 `text NOT NULL`（`uctooDB.sql:6174`），无长度限制、无脱敏。
- 中间件全局挂载（`main.cj:538-541`），覆盖 `/api/v1/uctoo/config/*` 全部写接口。

### 10.3.2 为什么现有判据抓不到

- G1 只静态检索"`.env`/`updateConfig/insertConfig`"写路径，`operate_log.params` 不属于配置写库；
- G2 只扫描 `config` 表 `is_sensitive=true` 行；
- REL-1/SEC-1 的原验收只覆盖 `.env` 与 `config` 表，未覆盖审计表。

因此即使 `config` 投影全是 `***`，**`operate_log` 仍可能保存完整密钥**，SEC-1 实际不成立。

### 10.3.3 修复方案（建议 A + B 组合）

- **A（推荐，最小改动）**：`OperateLogMiddleware` 对配置写入路由（`/uctoo/config/` 下的 `add|edit|del|key|batch|import`）不再记录 `_body` 原文；改记"字段名 + 掩码"或仅记 `{}`。
- **B（纵深防御）**：若保留请求体记录，则在中间件内按 `SensitiveKeyRule` 对 JSON/表单字段脱敏（仅敏感键置 `***`）。复用单点规则，不新增第二套判定。
- **C**：由 Gateway 写 `sync_log` 作为权威审计，`operate_log` 对配置路由降级为"路由级记录（无 body）"。与 10.2 的 `sync_log` 方案天然互补。

### 10.3.4 历史数据与验收

- **历史清理**：上线前需排查 `operate_log` 中 `route LIKE '%/uctoo/config/%'` 且 `params` 可能含真值的行；能识别的按敏感键掩码，无法识别的评估删除/归档（审计完整性 vs 密钥泄漏，需人工决策）。
- **验收补充**：
  1. 通过 `/config/key/:key` 写入敏感键后，`operate_log.params` 中真实值出现次数=0；
  2. 通过 `/config/batch`、`/config/import` 批量写入后同样为 0；
  3. `sync_log` 可按 `source_path=env_key` 检索到本次写入与操作人。

### 10.3.5 文档落点

- `spec.md`：SEC-1/REL-1 的"声明层外"范围明确包含审计表 `operate_log`；MNT-1 入口清单新增"审计中间件请求体持久化"一类。
- `design.md` §3.8：入口表增加第 10 类"审计中间件 `operate_log.params`"；§7.4 审计章节说明两表分工。
- `tasks.md`：T-011 或 T-038 增加"中间件脱敏 + 历史清理 + 验收"；T-039 一致性核对加入该入口。

## 10.4 本轮对 review.md 结论的净变化

| 项 | 变化 |
|---|---|
| N2 | **方案撤回**"新增 `operator_id` 列"；改为复用 `sync_log`；**不再阻塞 DDL** |
| N2 严重度 | 由"高·阻塞 DDL"降为"中·低成本关闭" |
| 新增 N8 | "高·P0"，需并入 v1.2；不改 DDL，但改入口清单/验收 |
| R6 | 入口清单范围扩大（增加审计中间件），结论仍成立 |
| R1/R3/R4/R5/N1/N3/N4 | 不变，仍为必要项 |
| N5/N6/N7 | 不变，可选 |
| 三项待定决策 | 不变 |

## 10.5 第三轮闸口建议

1. **v1.2 必改**：N1（启动全量对账）、N8（`operate_log` 明文旁路）、N2（复用 `sync_log` 的落点与 `creator` 修复）、N3（枚举映射，含 `sync_log.sync_source`）、N4（敏感回填核查）。
2. **不再需要为审计新增表或新增列**；本期 DDL 保持 8 列，可在 N1/N8 方案定稿后执行 T-003。
3. N5/N6/N7 随修订顺手处理。
4. T-004 继续并行；T-001/T-002/T-003 在 N8 的入口/验收口径补入文档后再执行。

## 10.6 第三轮一句话

review 的发现总体必要，但 N2 的"扩表"处置属于过度设计——既有 `sync_log` 正好覆盖"来源 + 操作人 + 结果 + 失败详情"，直接复用即可；真正被前两轮遗漏、且比 N2 更紧迫的是 `operate_log.params` 的明文旁路（N8），它会让"敏感值零明文"在审计表上破功。

---

# 十一、第四轮复核（v1.2 修订后：验收修订完备性）

> 复核对象：`research.md`（v1.2）、`spec.md`（v1.2）、`design.md`（v1.2）、`tasks.md`（v1.2）、`_brief.md`（v1.2 决策表）。
> 复核方法：按第九/十节提出的 N1~N8 与 R1~R6 逐条回查文档落点，并交叉核对"设计描述 ↔ 任务阶段归属 ↔ 验收判据"三者是否自洽。
> 复核性质：只做文档静态复核，不改代码、不跑编译。

## 11.0 本轮结论

**v1.2 已把 R1~R6 与 N1~N8 全部落到文档，修订方向正确、证据链完整，可在修复 N9 后确认闸口。**

- **实质关闭**：R1~R6、N1~N8 均有明确落点，且不再是"建议"口吻，而是写死为规则/SQL/验收项。
- **阻塞项 1 个（N9）**：`reconcileStartup()` 的**实现落在 P1（T-023）、调用落在 P0（T-018）**，P0 闸口（T-021）会因调用不存在的方法而无法编译；同时 design 写"解耦"、tasks 写"必须串行化"，两处口径冲突。
- **低风险 2 个**：N10（N8 全部塞进 T-011，任务范围与验收混杂）、N11（design 仍称 brief/research 记 11 个关键词，而两份文档已更正为 12）。
- **可并行/可执行**：T-004、T-001、T-002 不依赖 N9；T-003 的人工 DDL 可以执行（8 列已定稿，不含 `operator_id`）。

## 11.1 逐项关闭验证

| 项 | 判定 | 文档证据 |
|---|---|---|
| R1 唯一索引/软删复用/明文回填 | ✅ 关闭 | design §4.3/§4.4 保持"既有索引只确认不新建"；DDL 回填已分两步（先标敏感、后洗值）见 [design.md §4.4](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L664-L692)；tasks T-001/T-002 同步 |
| R2/N1 启动对账覆盖面 | ✅ 规则已补齐 ⚠️ 阶段归属有误 | 方法、SQL、调用点、互补关系见 [design.md §3.2.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L427-L436) 与 [§3.6](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L538-L549)；tasks T-012/T-018/T-023 均有验收口径——**但阶段归属见 N9** |
| R3 `SyncResult` 同名冲突 | ✅ 关闭 | 改名 `ConfigSyncDetail`/`ConfigSyncReport` 已在 design §3.2.1 与 T-016/T-022 验收固化 |
| R4 `Deleted` 语义 | ✅ 关闭 | design §3.2.3 取"方案 A：对 config 跳过"，T-023 验收含该约定 |
| R5 热刷新首键 | ✅ 关闭 | design D1 增 `reloadChannelProbeSettings()` 与"每轮读取 interval"，T-031 有改动点与验收 |
| R6 入口收敛/范围 | ✅ 关闭 | design §3.8 已扩为 10 类入口，第 10 类即审计中间件，见 [design.md §3.8](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L585)；MNT-1/G1 例外口径同步见 [§3.8 收敛判据](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L587) 与 [G1](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L969) |
| N2 审计落点改用 `sync_log` | ✅ 关闭 | 字段映射、两表分工、三处既有缺陷修复见 [design.md §7.4](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L852-L892)；[§4.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L617-L632) 明确维持 8 列、不新增 `operator_id`；tasks T-002/T-003/T-007 同步；`creator` 为 uuid、禁写 `"sync_system"` 已写入 T-007 步骤 4 |
| N3 `WriteSource` 映射 | ✅ 关闭 | `toDbValue()` 9 值小写映射 + 逐值产生入口见 [design.md §3.1.1](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L345-L357)；DB 列注释补 `sync_job` 见 [§4.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L617)；T-005/T-007 均改为"只取 `toDbValue()`、禁止直存枚举名" |
| N4 敏感回填关键词核查 | ✅ 关闭 | DDL 追加"先标敏感（12 关键词 ILIKE）→ 后洗值"与执行后核查 SQL，见 [design.md §4.4](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L664-L692)；[T-002 步骤 3/4 与验收](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L170-L172) 已把顺序颠倒判为不通过 |
| N5 T-001 旧措辞 | ✅ 关闭 | T-001 步骤 1 已改为"唯一索引已确认存在，无需新增/重建"并附三处证据，见 [tasks.md T-001](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L162) |
| N6 `mergeTemplate` 死 API | ✅ 关闭 | Gateway 仅保留三个写方法，删除说明见 [design.md §3.1.1](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L730)；全文再无 `mergeTemplate` 设计声明 |
| N7 MNT-1/G1/G10 口径 | ✅ 关闭 | MNT-1 已列 `env_key IS NULL` 例外（[design.md :587](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L587)）；G1 同步例外（[:969](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L969)）；G10 增"掩码实现位置数=1"（[:978](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L978)） |
| N8 `operate_log.params` 明文旁路 | ✅ 关闭 | design 入口表第 10 类 + §7.4.5（A+B 修复、历史清理待人工拍板），见 [design.md §7.4.5](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L887-L892)；spec REL-1/SEC-1 范围含审计表（[spec.md :196-212](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/spec.md#L196-L212)）；tasks T-011/T-038/T-039 承接（[T-011](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L244-L246)） |

**版本一致性**：`research.md` / `spec.md` / `design.md` / `tasks.md` 均标注 v1.2，`_brief.md` 含 v1.2 决策表（[brief :189-236](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/_brief.md#L189-L236)）；research 新增"既有审计设施"调研（[research :124-129](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/research.md#L124-L129)），与 design 的证据链一致。**未发现 R1~R6/N1~N8 的遗留旧表述**（除 N11 一处归因漂移）。

## 11.2 本轮新增问题

### N9【高·阻塞 P0 闸口 + 口径冲突】`reconcileStartup()` 实现落在 P1、调用落在 P0

**问题链**：

1. `reconcileStartup()` 的**方法实现**写在 **T-023**，而 T-023 属 **P1**（[tasks.md P1 表](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L66-L68)）。
2. 但**调用点**写在 **T-018 步骤 6**，T-018 属 **P0**（[tasks.md T-018](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L300)），且 P0 闸口 T-021 要求"人工编译回传"。
3. 结果：按任务顺序执行到 T-018 时，`main.cj` 调用的方法尚不存在 → **P0 阶段无法编译通过**，T-021 闸口必然失败；若为绕开而临时注释调用，则 P0 出口时 REQ-SCFG-003（三态，P0）的重启复位缺陷仍然存在。
4. design §9 的阶段表把"启动全量对账"归入 **P1**（[design.md :943](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L943)），与 tasks 的 P0 调用点互相矛盾。

**同时存在口径冲突**：

- design 写"调用点放在启动编排完成后的 `main.cj`，与 `syncAll(Startup)` **解耦**"（[design.md :434](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L434)），同章 [§8 PERF-4](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L905) 又明确 `syncAll(Startup)` 是**异步 spawn**。
- tasks 则要求"该调用须与所有启动投影**串行化**（或待其全部完成后再执行）"（[T-018 步骤 6](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L300)、[T-023 验收](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L392)）。

也就是说：**异步 spawn + "解耦"表述 = 存在竞态窗口**。若 `reconcileStartup()` 与逐键投影并行，随后被投影重新置 `pending_restart=true` 的行无法排除，N1 会以"偶发"形式复发。这是实现阶段极易踩空、且难以在验收中稳定复现的缺陷。

**修订要求（建议全采纳）**：

1. **阶段纠偏（必改）**：把 `reconcileStartup()` 的实现**提前到 P0**——最省改动是并入 T-012（三态列接入，本就承担"启动对账规则 + 全量对账调用约定"），或新增一条 P0 任务；T-023 只保留 handler 级 Startup 分支。
2. **design 阶段表同步**：把"启动全量对账 + 重启后 `pending_restart=true` 存量键数=0"从 [§9 P1 行](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L943) 移入 P0 行，避免两处归属不一致。
3. **口径统一**：design §3.2.2 把"**解耦**"改写为"**不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 的逐键投影全部完成后串行执行（完成回调 / 显式等待），不得与之并行**"。删除任何可被读成"并行没关系"的措辞。
4. **判据补强**：在 design G 表或 §9 P0 验收中补一条可核查判据——"启动完成后 `pending_restart=true` 且 `env_key IS NOT NULL` 的行数=0"，并注明"连续两次重启后仍为 0"（防竞态偶发）。

### N10【低·任务粒度与验收混杂】N8 全部塞进与主题无关的 T-011

T-011 的原主题是 `llm_channel` 边界门（REQ-010），但 v1.2 把 N8 的"中间件脱敏 + 历史数据排查"整段并入其步骤 7/8 与产出物/验收（[tasks.md T-011](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L244-L246)）。一个任务同时承载 EARS-010 边界与 N8 安全修复两套验收，导致：

- 回归边界不清（改了中间件是否要重跑通道边界用例？反向亦然）；
- 完成度无法独立声明（一半完成时任务状态只能二选一）。

**建议**：拆为 T-011a（`llm_channel` 边界）/ T-011b（审计中间件脱敏 + 历史排查清单），或至少在任务内明确"两个可独立勾选的验收块"。不影响正确性，属可执行性优化。

### N11【低·陈述漂移】design 仍把"11 个关键词"归因给 brief/research

design 两处仍称"派单描述与 research 文本记作 11 个关键词"（[design.md :270](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L270)、[K8 :958](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L958)），但 v1.2 的 `_brief.md` 已明确"早期记 11 为笔误，已更正为 12"（[brief :109](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/_brief.md#L109)），`research.md` 也已是 12 项（[research :95](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/research.md#L95)）。该归因已过期，易让执行者误以为上游文档仍与设计冲突。

**建议**：改为"早期版本误记 11，v1.2 已统一更正为 12；本设计以源码 12 项为准"，K8 同步删除对现有 brief/research 的错误归因。

## 11.3 本轮闸口建议

| 顺序 | 动作 | 说明 |
|---|---|---|
| 1 | 修 **N9**（阶段纠偏 + 串行化口径 + 判据） | 唯一阻塞项；不改会导致 P0 编译失败或 N1 竞态复发 |
| 2 | 顺手修 N10、N11 | 文档层面即可完成，不影响 DDL |
| 3 | 可立即并行：T-004、T-001、T-002 | 与 N9 无耦合 |
| 4 | T-003 人工 DDL 可执行 | 8 列已定稿，无 `operator_id`、无审计表变更；执行后按 N4 核查 SQL 留档 |
| 5 | 全部完成后确认闸口，进入编码 | T-021 的 P0 闸口要求"人工编译回传 + 明文扫描 + 旁路核查 + 并发冒烟" |

## 11.4 本轮一句话

v1.2 把前面三轮的所有实质缺陷都写成了可执行的规则、SQL 与验收项，文档质量已经达到可编码水平；唯一还会让 P0 直接失败的是"`reconcileStartup()` 的实现在 P1、调用在 P0"这一阶段倒置，以及随之而来的"解耦 vs 串行化"竞态口径——把这两处对齐，本工程即可关闸进入编码。

---

# 十二、第五轮复核（v1.3 修订后：阶段纠偏与任务粒度）

> 复核对象：`research.md`（v1.3）、`spec.md`（v1.3）、`design.md`（v1.3）、`tasks.md`（v1.3）、`_brief.md`（含 v1.3 决策表）。
> 复核方法：逐条回查第十一节 N9/N10/N11 的文档落点，并交叉核对"设计阶段表 ↔ 任务步骤/验收 ↔ 源码现状"三者是否自洽。
> 复核性质：只做文档静态复核，不改代码、不跑编译。

## 12.0 本轮结论

**N9/N10/N11 已全部关闭，四份文档版本一致（v1.3），任务编号与矩阵无漂移，可在完成一处 v1.4 措辞纠正（N12）后确认闸口进入编码。**

- **关闭情况**：N9（阶段归属 + 串行化口径 + 判据）已按"实现/调用/类骨架全部归 P0 + 必须串行"写死；N10（T-011 拆 A/B 块）已落实且未新增任务编号；N11（关键词归因）已改为"早期误记 11、v1.2 起统一为 12"。
- **新增 1 项中风险（N12）**：`ConfigSyncHandler` 类**在现网代码里早已存在**（`src/app/services/uctoo/ConfigSyncHandler.cj:33`，含 `startupSync()` 等），但 v1.3 文档称"该类原定 T-022（P1）才建、需在 P0 建最小类骨架，否则类不存在导致编译失败"。该前提与事实不符；若实现者照"最小类骨架"字面执行，可能把现有类替换成骨架，删掉 T-010/T-018 仍要操作的成员。**阶段归属本身（P0）无需回退**，只需把"类骨架"改为"在既有类中新增静态方法"。
- **新增 2 项低风险**：N13（`syncFromFileSystem` 的 Startup 分支措辞写"所有键/全部键"，实际只覆盖进入 handler 的有变更键）、N14（T-012 详情标题未含 `reconcileStartup()`；`_brief.md` 决策表仍保留"类原定 P1 才建"的旧前提）。
- **可执行性**：T-001/T-002/T-003（DDL）与 T-004 不受 N12~N14 影响，可立即执行；N12 仅影响 T-012/T-018/T-022 的实现措辞，不改变 DDL 与分期。

## 12.1 N9 / N10 / N11 关闭验证

| 项 | 判定 | 文档证据 |
|---|---|---|
| N9-1 实现归 P0 | ✅ 关闭 | `reconcileStartup()` 方法本体明确"属 P0、并入 T-012"（[design.md §3.2.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L517-L527)、[§3.6](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L640)）；`tasks T-012` 步骤 8 与产出物均含该方法（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L272-L273)） |
| N9-2 调用归 P0 | ✅ 关闭 | 调用点写死在 `main.cj`、`T-018 步骤 6`（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L326-L327)）；`T-023` 已删除"实现"声明、改为引用（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L372-L373)） |
| N9-3 §9 阶段表归 P0 | ✅ 关闭 | P0 行已含"启动全量对账（`reconcileStartup()` 方法本体属 P0）"，P1 行已无该项（[design.md §9.1](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L1033-L1034)） |
| N9-4 串行化口径 | ✅ 关闭 | "不塞进 handler、不依赖 changes 是否为空；但必须在异步 `syncAll(Startup)` 逐键投影全部完成后串行执行、不得与之并行"已写入 design §3.2.2/§3.6/§8 PERF-4 与 tasks T-012/T-018/T-023/T-029；全文已无"与 `syncAll(Startup)` 解耦"表述 |
| N9-5 判据补强 | ✅ 关闭 | P0 出口与 T-012/T-018/T-021/T-023/T-029 均含"启动完成后 `pending_restart=true AND env_key IS NOT NULL` 行数=0，且连续两次重启后仍为 0"（[design.md §9.1 P0 出口](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L1033)、[tasks.md T-021](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L349-L355)） |
| N10 T-011 拆 A/B | ✅ 关闭 | 步骤/产出物/验收/风险均按 A 块（REQ-010）/B 块（N8）分组，注明"改中间件不重跑通道边界用例、反之亦然"，两块可独立勾选；未新增任务编号（[tasks.md T-011](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L251-L266)） |
| N11 关键词归因 | ✅ 关闭 | design §3.1.3 改为"早期版本误记 11、v1.2 已统一更正为 12、以源码 12 项为准"（[design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L275)）；K8 同步（[design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L1049)） |

**版本与规模一致性**：`research.md` / `spec.md` / `design.md` / `tasks.md` 文首均为 v1.3（spec/research 仅同步版本标记，[spec.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/spec.md#L3-L5)、[research.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/research.md#L8)）；任务仍 T-001~T-039 共 39 条、REQ 10 条、EARS 61 条、DDL 8 列不变。

## 12.2 本轮新增问题

### N12【中·事实漂移，可能误导实现】`ConfigSyncHandler` 类早已存在，"最小类骨架"前提不成立

**证据（源码现状）**：`src/app/services/uctoo/ConfigSyncHandler.cj:33` 已是 `public class ConfigSyncHandler`，且现含 `startupSync()`（`:38`）、`dualWrite()`、`scheduledSync()`、`manualSyncFromEnv()`、私有 `isSensitiveKey()`/`resolveConflict()` 等成员——**P0 起点该类就已存在**。

**文档中的错误前提**：

- design §3.2.2 写"T-012 同时建立 `ConfigSyncHandler.cj` 最小类骨架（只含该静态方法与必要构造，先让类在 P0 存在、可编译）……依据：该类原定 T-022（P1）才建，若类骨架不提前，T-018（P0）调用时类不存在、P0 编译仍失败"（[design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L524)、[§3.6](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L640)、[§9.1](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L1033)、[§10.2](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L1225)）。
- tasks 同步写入同一前提：T-012 步骤 8/产出物（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L272-L273)）、T-022 步骤 1（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L363)）、v1.3 修订记录（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L636)）。

**风险**：若实现者按"建立最小类骨架（只含该静态方法与必要构造）"字面执行，会把现有 `ConfigSyncHandler` 替换为骨架，导致：

1. T-010（P0，删除私有 `isSensitiveKey`、改 `resolveConflict`）与 T-018（P0，清理该类 6 处 `[STARTUP-DIAG]`、移除 `startupSync()` 调用链）将操作在"已不存在的成员"上；
2. T-018 步骤 2 仍要求 `startupSync()/dualWrite()/scheduledSync()/manualSyncFromEnv()` "改为委托或删除"——若骨架提前删掉，该步骤失去意义；
3. 文档与源码事实不一致，T-039 一致性复核会误报/漏报。

**修订要求（不改分期、不改 DDL）**：

- 将 design/tasks 的"建立最小类骨架"统一改为"**在既有 `ConfigSyncHandler` 类中新增 `public static func reconcileStartup()`（P0，T-012）**"，删除"该类原定 T-022 才建、类不存在则编译失败"的论据（该论据不成立）。
- 保留正确的阶段结论：方法实现=P0（T-012）、调用=P0（T-018 步骤 6）、完整 `SyncHandler` 契约（4 prop + 4 func）=P1（T-022；在既有类上补全 `implements` 与成员，不做破坏性替换）。
- `_brief.md` 的 v1.3 决策表同步更正该前提，避免决策底稿继续传播错误事实。

**影响文档**：`design.md` §3.2.2 / §3.6 / §9.1 / §10.2；`tasks.md` T-012 / T-022 / v1.3 修订记录；`_brief.md` v1.3 决策表。

### N13【低·措辞过宽】Startup 分支被写成"所有键/全部键"

**问题**：design §3.2.2 步骤 6 写"当 `trigger == TriggerSource.Startup` 时，**所有键一律**写 `effective_value = declared_value`、`pending_restart = false`"（[design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L514)），§3.6 状态图箭头亦写"全部键含非白名单与敏感键"（[design.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/design.md#L629)）。但该分支只在 handler 被调用（即有变更键）时生效，全量覆盖由 `reconcileStartup()` 承担（同节 N1 说明已澄清）。

**建议**：把上述两处改为"**进入 handler 的键**（即有变更键）"，与相邻 N1 说明"分支覆盖有变更键、`reconcileStartup()` 覆盖指纹未变存量键"保持一致；不影响结论与实现。

### N14【低·一致性】标题与决策底稿残留旧前提

1. `tasks.md` T-012 详情标题仍为"三态列接入投影 + 状态机单向流转"（[tasks.md](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L268)），未含 `reconcileStartup()` 实现，与任务总览行（[:52](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/tasks.md#L52)）不一致。建议补全标题。
2. `_brief.md` v1.3 决策表仍写"`ConfigSyncHandler` 类本身原定 T-022（P1）才建……必须同步提前类骨架"（[:248](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/_brief.md#L248)、[:270](file:///D:/UCT/projects/uctoo/apps/agentskills-runtime/specs/system-config-sync-v1/_brief.md#L270)）。与 N12 同源，随 N12 一并更正。

## 12.3 本轮闸口建议

| 顺序 | 动作 | 说明 |
|---|---|---|
| 1 | 修 **N12**（措辞 + 删除错误论据） | 唯一需要动的实质项；不改分期/DDL/任务编号，属 v1.4 微修订 |
| 2 | 顺手修 N13、N14 | 纯措辞与标题一致性 |
| 3 | 可立即执行：T-004；T-001/T-002/T-003（人工 DDL） | 与 N12~N14 无耦合，DDL 仍 8 列、无 `operator_id`/审计表变更 |
| 4 | 修订后确认闸口，进入编码 | P0 出口仍按 T-021：人工编译回传 + 明文扫描 + 旁路核查 + 并发冒烟 + `pending_restart` 连续两次重启为 0 |

## 12.4 本轮一句话

v1.3 已把 N9 的阶段倒置与竞态口径彻底对齐，N10/N11 也已落实，文档达到可编码水平；唯一需要纠正的是"`ConfigSyncHandler` 类尚不存在"这一与源码事实相反的前提（N12）——把"建最小类骨架"改为"在既有类中新增静态方法"，本工程即可关闸。
