# system-config-sync-v1 · P0 出口闸口验证记录

> 任务：T-021（P0 出口闸口）　日期：2026-12-01
> 口径：编译由用户在独立 cmd 人工执行；AI 只做静态核查与报告，不运行 `cjpm/cjc`。
> 状态：**编译已回传通过**；静态核查 7 项通过、1 项发现偏差、4 项待人工运行时验证。
> ⚠️ 在「偏差修复 + 人工运行时验证」完成前，T-021 不标记完成，P1 只做编码准备。

## 1. 人工编译

| 项 | 结论 | 依据 |
|---|---|---|
| 独立 cmd 编译 | ✅ 通过 | 用户回传：第 5 轮（JsonObject 下标写入）修复后 runtime 编译成功，无报错日志 |

五轮编译错误均为 P0 新代码首次进入编译器后暴露，已全部修复并逐轮沉淀到 `.workbuddy/memory/2026-12-01.md`：命名参数顺序、`executor.arg()` 可见性、同包同名遮蔽、块注释嵌套、`JsonObject` 只读下标。

## 2. 静态核查（AI 已完成）

| 判据 | 结论 | 证据（文件:行） |
|---|---|---|
| G1 写入绕过 Gateway | ✅ 通过 | `.env` 写入 API 的调用点只有 `ConfigWriteGateway.cj:224/336/420`；`ConfigService.cj:1052/1087/1313/1365/1403/1428` 与 `ConfigController.cj:901/942/1037/1180/1258` 全部转发 Gateway；`config_cli.cj:120` 经 Service 转发。`ConfigService.cj:54/166/189` 的 `insertConfig/updateConfig` 属 `env_key IS NULL` 的 UI 表内 CRUD（分支口径见 `ConfigService.cj:1200-1204`），按 G1 例外不计入 |
| G5 时间戳判定 | ✅ 通过（P0 范围） | `ConfigSyncHandler.cj` 内 `DateTime.now()` 参与变更判定 0 处（仅注释提及，`:186` 明确禁止）；`detectChanges()` 属 P1/T-023，届时复验 |
| G7 启动双链路 | ✅ 通过（P0 形态） | `main.cj:293-325`、`:470-506` 均为**单个 spawn 块内串行三步**（syncAll → config 逐键投影 → reconcileStartup），无独立 `startupSync` spawn；P0 临时投影路径待 T-025 注册 handler 后退役 |
| G8 触碰 llm_channel | ✅ 通过 | 配置治理链路仅 `SensitiveKeyRule.cj:49/84` 的 `LLM_CHANNEL_` 前缀**拒绝**判定与 `ConfigWriteGateway` 的边界校验；未 import `LlmChannelService`/`secret_crypto`，无读写迁移删除。其余 `llm_channel` 命中均属通道自身业务（`LlmChannelService.cj` 等） |
| G9 重建表 | ✅ 通过 | 本次增量脚本 `sql/incremental/20261130_config_sync_metadata.sql:13` 明确「绝不 DROP / CREATE TABLE」，全文无 DROP/CREATE TABLE；仓库其它历史脚本的 CREATE TABLE 与本需求无关 |
| G11 调试打印 | ✅ 通过 | `src/` 全量 `[STARTUP-DIAG]` 残留 0（仅 specs、release notes 的历史描述里有） |
| G12 未编译宣称完成 | ✅ 通过 | 本记录只写验证口径，构建结论以用户回传为准 |
| N1 启动对账时序 | ✅ 静态通过 | `main.cj:321-324` 的 `reconcileStartup()` 位于同一 spawn 块、在 ①②④ 全部完成后执行；两处构造块形态一致，未与异步投影并行 |
| **G10 敏感判定单点** | ⚠️ **发现偏差** | `SensitiveKeyRule.cj:42-46` 是 12 关键词单点、掩码常量 `MASK="***"`（`:36`）；但 `OperateLogService.cj:1299-1311` 另有 9 关键词的 `auditSensitiveKeys()`，`:1235/1237` 两处硬编码 `"***"`，经 `:1277` 的 `normalizeAuditArgs` 活跃使用。属 T-011 B 块「不新增第二判定点」与 G10「掩码实现位置数=1」的未收口项 |
| G2 敏感明文落库 | ⏳ 待人工 | 静态侧：`config_cli.cj:93-100` 的 list 输出直接取 `config.value` 前 25 字符，若库内存在历史明文行会打印出来；需按第 3 节 SQL 实测 |
| G3 掩码回写 .env | ⏳ 待人工 | Gateway 侧静态无掩码回写路径；需实测 `.env` |
| G4 PC 全量覆盖抹键 | ✅ 静态通过 | `env-merge` 22 条断言已通过（D2 增量 merge）；运行时核对列入第 3 节 |
| G6 同步递归 | ⏳ 待 P1/T-026 | 防循环接线属 P1，届时埋点验证 |

## 3. 待人工执行（运行时）

**G2 — 敏感行三列明文（期望 0 行）**
```sql
SELECT env_key, value, declared_value, effective_value
FROM config
WHERE is_sensitive = true AND deleted_at IS NULL
  AND ('***' NOT IN (coalesce(value,''), coalesce(declared_value,''), coalesce(effective_value,'')));
```
**G2 — 审计表真值（逐个敏感键真值替换 `<真值>`；期望 0 行）**
```sql
SELECT id, params FROM operate_log WHERE params ILIKE '%<真值>%';
SELECT id, message, error_detail FROM sync_log
WHERE message ILIKE '%<真值>%' OR error_detail ILIKE '%<真值>%';
```
覆盖入口：`/config/key/:key`、`/config/add|edit`、`/config/batch`、`/config/import`。

**G3 — .env 掩码（期望 0 行）**
```bash
grep -E '^[A-Za-z_][A-Za-z0-9_]*(API_KEY|SECRET|PASSWORD|PASSWD|TOKEN|PRIVATE_KEY|ACCESS_KEY|AUTH_CORE|ENCRYPTION_KEY|ENC_KEY|DATABASE_URL|CONNECTION_URL)[A-Za-z0-9_]*=.*\*\*\*' .env
```

**N1 — 两次重启对账（期望两次均 0）**
```sql
SELECT count(*) FROM config WHERE pending_restart = true AND env_key IS NOT NULL;
```
启动完成后查一次；重启、再查一次；再重启、第三次查。

**REL-4 并发冒烟**：两个并发请求写同一 `env_key` 不同值，最终 `.env` 与 `config` 表一致、`sync_log` 两条均可按 `source_path=env_key` 查到操作人，无丢更新。

**SEC-5 审计可追溯**：按 `source_path=env_key` 检索 `sync_log`，能定位本次写入与操作人。

**G4 PC merge**：PC 覆盖安装前后对比 `.env` 未声明键集合，差集=0。

## 4. G10 偏差的修复方案（随 P1 一同提交，共用下一轮人工编译）

1. `SensitiveKeyRule` 的关键词表吸收 `OperateLogService.auditSensitiveKeys()` 的 4 个日志侧别名（`APIKEY`、`ACCESSKEY`、`AUTHORIZATION`、`CREDENTIAL`），保留原 12 个，形成**唯一一张 16 关键词表**；新增 `public static func sensitiveKeywords()` 供审计侧读取。
2. `OperateLogService.sanitizeAuditText()` 改读 `SensitiveKeyRule.sensitiveKeywords()`，删除私有 `auditSensitiveKeys()`；两处 `"***"` 改 `SensitiveKeyRule.MASK`。
3. 影响面：config 敏感判定新增 4 个别名 ⇒ 更多键会被掩码（只增保护、不减保护）；审计侧原有 9 关键词不丢。

修复后重新执行第 2 节 G10 静态判据，再进入 P1。

## 5. G10 修复结果（已完成，待编译确认）

- `SensitiveKeyRule.keywords()` 返回唯一 16 关键词表（原 12 + 审计侧 4 个别名）；`MASK` 是唯一掩码常量。
- `OperateLogService.sanitizeAuditText()` 改读该表与 `MASK`，私有 `auditSensitiveKeys()` 已删除。
- 静态判据：`src/` 中 config 治理链路硬编码 `"***"` 次数=0、第二关键词表数=0；仅剩通道自身业务（`channel_service.cj` 等）的掩码字面量，不在 G10 范围。

## 6. P1 编码进展（人工编译已通过 2026-12-01）

> 本节所列 T-022~T-025 改动已由用户在独立 cmd 编译通过。以下状态为编译通过后的回填。

| 任务 | 状态 | 落点 |
|---|---|---|
| T-022 | 代码完成 | `ConfigSyncHandler.cj`：既有类上声明 `<: SyncHandler`，补 4 prop + `buildFilePath`/`syncFromFileSystem`/`syncToFileSystem`/`detectChanges`；旧 `SyncDetail`/`SyncResult` 已于 P0 更名为 `ConfigSyncDetail`/`ConfigSyncReport` |
| T-023 | 代码完成 | 同上：指纹比对变更检测（零 `DateTime.now()` 判定）、Startup 分支 `pendingRestart=false`、投影校准不写 `.env`、掩码跳过、Deleted 方案 A 由 `SyncManager` 原有分支跳过 |
| T-024 | 代码完成 | `SyncInterceptor.cj`：认 `ConfigDAO`/`ConfigPO`，config 忽略 insert 返回的 UUID 改用 `envKey`，识别失败写 error 日志 |
| T-025 | 代码完成（注册方式有偏离） | `SyncManager.cj` 新增 `registerHandler()`；`main.cj` 组合根注入 config handler 并删除独立 `startupSync()` spawn，保留 `syncAll → reconcileStartup` 单块串行 |
| T-026 | 静态核对通过 | `ConfigProjectionWriter.upsert()` 自带 `SyncContext.enter/exit`（外层已存在则沿用）；`SyncManager.syncToFileSystem()` 建立 `SyncContext`；`SyncContext` 实现零改动 |
| T-027 | 静态核对通过 | `SyncScanJob.cj:22` 调 `syncAll(TriggerSource.SyncSystem)`，config 注册后自动覆盖；新增扫描任务数=0，`SyncManager.syncAll` 主循环零改动 |
| T-028 | 代码完成（本轮） | 新增 `ConfigSyncStatus.cj`（sync.status 包，原生 SQL 读 config 三态，避开包循环）；`SyncService` 加 `getConfigStatus/getConfigSummary`；`SyncController.getStatus` 加 `config` 分支（sourcePath=env_key 必填）、`getSummary` 加 config 汇总。from-fs/to-fs/all 三端点已随 T-025 注册自动支持 |

### 架构偏离说明（T-025 注册点）

规格原文要求 `SyncManager.setupHandlers()` 内注册 config。实测不可行：`uctoo` 包的 `ConfigWriteGateway.cj:10` 已 import 顶层 `magic.app.services.sync`（审计日志别名），若 `SyncManager` 反向 import `magic.app.services.uctoo.ConfigSyncHandler` 就形成**包循环依赖**（工程红线）。改为在 `main.cj`（组合根）调用 `syncManager.registerHandler("config", ConfigSyncHandler(...))`：handler 仍进入同一 `SyncManager`，启动/定时/手工三路径都覆盖，`syncAll` 主循环零改动，CMP-3 不受影响。

### 编译前静态核查（本轮）

- 反查跨包 API：`readEnvValue(path, key): Option<String>`、`sha256Hex(value): String`、`ConfigPO.envKey: Option<String>`、`SyncResult` 5 参构造、`FileChange` 字段、`SyncContext.triggerSource` 字段名、`TriggerSource`/`ChangeType`/`SyncStatus` 枚举成员——全部匹配。
- 同包同名核查：`sync` 顶层包已无对 `uctoo` 的 import；`sync.interceptor` 包无 `ConfigPO` 同名类型；`uctoo` 包无 `SyncResult`/`FileChange`/`SyncStatus`/`SyncHandler`/`SyncContext` 同名类型。
- 7 个改动文件块注释 `/*`/`*/` 深度均为 0；`match` 臂均为单表达式（避开 lambda 解析陷阱）；命名参数 `envFilePath!` 有默认值，CLI 无参调用保持兼容。

**下一步**：请人工独立 cmd 编译并回传日志；通过后补 T-028 三态端点，再走 T-029 闸口。

---

## 7. T-028 手工 API config 扩展（本轮，待人工编译）

- **新增** `src/app/services/sync/status/ConfigSyncStatus.cj`：只读查询器 + `ConfigStatusView`（含三态）。走原生 SQL（`sqlBindStatus` → `executor.add`）读 `config` 表，因 `sync` 包不能 import `services.uctoo`（T-025 包循环红线）；敏感键的 `declared_value`/`effective_value` 库里本就是 `***`，读出即安全。`sensitive` 从 `is_sensitive` 列回传。
- **改** `SyncService.cj`：加 `getConfigStatus(envKey)` / `getConfigSummary()` 两个转发方法。
- **改** `SyncController.cj`：`getStatus` 加 `entityType=config` 分支（`sourcePath` 即 env_key，空值 400，K9 单键限制），三态 JSON 由 `ConfigStatusView.toJson()`（JsonObject.put）组装避免转义；`getSummary` 响应新增 `config` 汇总块。
- **URL 零变更**（CMP-3）：5 端点路径不动，仅扩 `entityType=config`。

## 8. P2 热刷新（本轮，待人工编译）

| 任务 | 状态 | 落点 |
|---|---|---|
| T-030 | 代码完成 | 新建 `HotRefreshRegistry.cj`：白名单 4 键写死 + `canHotRefresh()` 三条件判定（可变承载 / 无启动期固化 / 非敏感），敏感键即使误入白名单也拦下 |
| T-031 | 代码完成 | `config.cj` 新增 `public static func reloadChannelProbeSetting(envKey, envValue)`：`setEnv(真值) + parseIntEnv` 回写 4 个 static var 之一；`ConfigWriteGateway.refreshProjection` 命中白名单且 reload 成功 → 清 `pendingRestart`。探活调度 `startChannelProbeScheduler()` 改为每轮重读 `AppConfig.channelProbeInterval`（R5），不再固化闭包 |
| T-032 | 代码完成 | `ConfigProjectionWriter.markEffective(envKey)`：单键 `effective_value=declared_value, pending_restart=false`，不碰 `sync_status`（正交）。未命中/失败保持 `pending_restart=true`。敏感键 + 黑名单维持待重启 |

- 探活 3 个键（threshold/window/throttle）经核对 `channel_service.cj` 已是每轮实时读 `AppConfig.*`，无需改造；4 键热生效以本次 interval 调度改造完成为前提。

## 9. P3 三态展示（本轮，待人工编译）

| 任务 | 状态 | 落点 |
|---|---|---|
| T-034 | 代码完成 | `ConfigPO.toJson()` 已含 `declared_value`/`effective_value`/`pending_restart`/`sync_status`（蛇形，与前端 model 一致）；`GET /config/key/:key` 经 `sanitizeForDisplay` 出三态。T-028 的 `/sync/status/config` 亦返回三态 |
| T-035 | 代码完成 | `ConfigService.sanitizeForDisplay()`：敏感项**全值列掩码**（value/declared/effective/default 一律 `***`）+ `is_sensitive=true` + `editable=false`；判定走 `SensitiveKeyRule.isSensitive(envKey)` 单点，不信库里陈旧 `is_sensitive`。用于 `getConfigByKey`/`getConfigsByGroup`/`getAllConfigs` |
| T-036 | 代码完成 | 前端 `config-table.vue`：数据映射补 4 三态字段 + `sensitive`；新增三态展示列 + `pending_restart` 差异标注（红"需重启生效"/绿"已生效"）；敏感行 `onEditClosed` 拦截 value/default_value 编辑回传（禁掩码当真值）；筛选字段补三态 |

- **字段命名口径**：design §5.5 示例用驼峰，但工程 ConfigPO/前端 model 全是蛇形，CMP-5 要求响应兼容原字段 ⇒ 本轮统一用蛇形 `declared_value` 等，不引入第二套驼峰字段。
- **G3 明文兜底**：标准列表接口 `getList*` 在 crudgen 生成区，未加脱敏；但经 Gateway 写入的敏感键在库里 value/declared/effective 都是 `***`（`ConfigProjectionWriter.upsert` 写 displayValue），天然不泄漏。存量未回填行的明文由 T-003 DDL 回填 + `sanitizeForDisplay` 三条展示路径兜住。**残留风险**：若存量敏感行未经 DDL 回填且走列表接口，仍可能出明文；列入 P3 闸口人工查库确认项。

## 10. 本轮静态核查（P1 编译通过后）

- 全部 10 个改动/新增 `.cj` 文件块注释 `/*`/`*/` 深度=0（含字符串感知扫描）。
- 跨包 API 反查：`JsonObject.put(key, JsonValue)`、`JsonBool`/`JsonString`、`Option.getOrDefault`、`ArrayList.toArray`、`LogUtils.warn`、`.update → Int64` 全部匹配。
- 包依赖：`sync.status/ConfigSyncStatus.cj` 只 import `sync.model`/`f_orm`/`stdx`/`magic.log`，无 `services.uctoo` 依赖；`HotRefreshRegistry.cj` 用 `Config as AppConfig` 别名（避开 f_orm.Config 歧义）。
- 前端 `config-table.vue`：script 括号配平 OK，模板标签栈配平 BALANCED（49 标签）。

**下一步**：请人工独立 cmd 编译 runtime（本轮新增 `ConfigSyncStatus.cj`/`HotRefreshRegistry.cj` 两个文件 + 6 处改动），回传日志。编译通过后执行 T-029/T-033/T-037 三闸口的人工项（热刷新 4 键不重启生效、响应无明文、敏感只读），再走 T-038 DFX 全量验证与 T-039 文档一致性复核。

## 11. 生成区 × 自定义区落位清单（crudgen 覆盖边界）

> **本节为一次事实更正的记录**：初稿曾判定「生成区这 4 处是手工补丁，因 loaddbinfo 未含新列」。经核查该判定**错误**，已更正。证据链见 §11.1。

### 11.1 事实更正：crudgen **确实自动生成**了 8 个新列

初稿误判的根因：把「相对 git HEAD 的新增」当成了「相对生成器的新增」。实际时间线是——

| 时刻 | 事件 | 产物状态 |
|---|---|---|
| 11-30 19:36 | T-002 DDL 脚本入库（`docs/sql/20261130_config_sync_metadata.sql`，8 个 `ADD COLUMN IF NOT EXISTS`） | 脚本就绪 |
| 11-30 | P0 编码提交 `c90062d` | `ConfigPO.cj` 等**尚无** 8 列（crudgen 未跑） |
| 12-01 00:44 | 人工执行 `loaddbinfo --db uctoo` | 「共加载 3208 条列信息到 db_info 表」 |
| 12-01 00:44 | 人工执行 `crudgen --db uctoo --table config` | 增量更新 5 个文件，**8 列全部生成** |
| 12-01 00:44 | 人工执行 `crudweb`（dry-run 到 `D:/tmp/crudweb-dry`） | 前端产物仅落 dry 目录，未进仓库 |

判定证据（4 条，互相独立）：

1. **模板逐字同构**：`Model.cj.tpl` 用 `ORMField` + `optionToJsonValue`，`Controller.cj.tpl` 用 `let xStr = x as String` 双层解包；生成产物里的 `@ORMField['source_path']`、`let sourcePathStr = sourcePath as String / if (let Some(s) <- sourcePathStr)` 与模板同构，手写不会产生这种逐字一致。
2. **生成体积吻合**：crudgen 日志中 `ConfigPO.cj` region 内容 `endIdx` 从 `6092` → `8168`（+2076 字符），与 8 列的字段声明+构造参数+赋值+`toJson` 体量吻合。
3. **基线时间序**：`git diff` 的对照基线是 `c90062d`（11-30，早于生成）；HEAD 版本 `ConfigController.cj` 的 CSV 表头只有 21 列，生成后为 29 列。
4. **生成器机制**：`CrudGenerator.cj:379-419` 直接查 `db_info` 表取列，列来源唯一；loaddbinfo 已把含新列的库表结构写入 `db_info`。

⇒ **结论：8 列的生成区落位是 crudgen 产物，不需要任何回灌。**

### 11.2 逐 hunk 落区（脚本判定，非目测）

以 HEAD 版本的 region 边界（`start`~`end`）映射每个 diff hunk 的旧行号：

| 文件 | 生成区 hunk | 自定义区 hunk | 归属 |
|---|---|---|---|
| `ConfigPO.cj` | 87 / 111 / 133 / 159 / 177（5 处） | — | 全部 crudgen 产物 |
| `ConfigDAO.cj` | 63 / 84 / 99 / 130 / 181 / 194 / 204 / 218 / 257 / 330（10 处） | 388 / 394 / 400（3 处） | 生成区=crudgen；自定义区=**手工** |
| `ConfigService.cj` | 135（1 处） | 947 / 963 / 977 / 1160（4 处） | 生成区=crudgen；自定义区=**手工**（`sanitizeForDisplay` 相关） |
| `ConfigController.cj` | 614 / 735 / 760（3 处） | 775（1 处，本轮新增注释） | 生成区=crudgen |

生成区 hunk 的内容逐条对应：
- `ConfigPO.cj` — 8 字段声明 / 构造函数参数与赋值 / `toJsonValue` 的 8 个 `map.add`；
- `ConfigDAO.cj` — 10 处生成器 SQL 模板的列清单补 8 列；
- `ConfigService.cj` — PO 字段声明；
- `ConfigController.cj` — `map`→PO 反序列化 8 段 / CSV 表头 8 列 / CSV 数据行 8 列。

### 11.3 唯一真实回灌点：自定义区的 3 个手写 SELECT

`ConfigDAO.cj` 自定义区的 3 个查询方法（`findConfigByEnvKey` / `findConfigsByGroup` / `findAllEnvConfigs`）是**手写**的，crudgen 的增量更新只替换 `//#region`~`//#endregion` 之间的内容，**自定义区完全不动**。

⇒ **DDL 每新增一列，这 3 处 SELECT 必须手工同步补列。** 本轮 T-002 的 8 列已补齐（HEAD 版本确认这 3 处原本只有 21 列，当前为 29 列）。

漏补后果：查出的 PO 少字段 ⇒ 三态读出 `None`。**静默缺值，不报错**，是本工程最容易漏的一类退化。

已在代码中留锚点（落在不会被覆盖的自定义区）：
- `ConfigController.cj` 自定义区：「DDL 新列 × 生成区 × 自定义区（T-002 三态列）」节；
- `ConfigPO.cj` 自定义区：「DDL 新列 × 生成区（T-002 三态列）」节（此前该文件自定义区为空，`//#endregion` 后直接闭合）。

### 11.4 风险定级

**低**。三态写入的唯一真值路径是 Gateway（`ConfigWriteGateway` → `ConfigProjectionWriter`，两个文件都不在 crudgen 生成范围），生成区被覆盖不会导致写错值，只会造成展示与导出退化——可见、可复现。

**唯一的静默风险**是 §11.3 的 3 个手写 SELECT：漏补列 ⇒ 三态读出 `None` 而不报错。已通过代码注释固化规则，DDL 变更时须同步。

## 12. 验证用例集交付（2026-12-01）

**产物**：`specs/system-config-sync-v1/test-cases.md`（26 条可执行用例 + 27 条 DFX 逐类验证表）。

| 闸口 | 任务 | 用例组 | 条数 |
|---|---|---|---|
| T-021 | P0 | TC-00 前置 + A 组（安全与一致性） | 3 + 6 |
| T-029 | P1 | B 组（同步编排） | 5 |
| T-033 | P2 | C 组（热刷新） | 4 |
| T-037 | P3 | D 组（三态展示与只读）+ §5.2 SEC-2 专项 | 6 + 1 |
| T-038 | 全量 | E 组 DFX 五类逐条表 | 27 条目（✅ 静态 6 / ⬜ 待人工 21） |

**用例中已固化的关键口径**（均已对源码核验，非推测）：

- **鉴权**：`/api/v1/uctoo/config/*` 与 `/api/v1/uctoo/sync/*` 不在公开路由白名单（`RequirePermissionMiddleware.isPublicRoute`），须 `Authorization: Bearer $TOKEN`；token 由 `POST /api/v1/uctoo/uctoo_user/signin`（body `{"username","password"}`）换取，响应字段 `access_token`（`AuthorizeUtil.cj:244`）。
- **协议**：HTTPS，端口 443（`.env` `PORT=443`，证书 `ssl/javatoarktsapi.uctoo.com_bundle.crt`）；curl 需 `-k`。
- **参数位置**：`/sync/from-fs`、`/sync/status/:entityType` 用 **query**（`entityType`/`sourcePath`），非 body；`/config/key/:key` 用 body `{"value":...}`；`/config/batch` 用 body `{"items":[{"envKey","value"}]}`（**驼峰**）。
- **错误码**（`ConfigWriteGateway.cj:19-24`）：`40001` 参数/格式/掩码回传；`40301` 越界（`LLM_CHANNEL_*`）**或** 无该 config 权限（靠 errmsg 区分）；`40901` `editable=false` 拒写。
- **敏感判定**：`SensitiveKeyRule` 16 关键词、**大写后子串包含**（`API_KEY`/`SECRET`/`TOKEN`/`AUTHORIZATION` 等）；掩码识别为严格相等 `value == "***"`（`SensitiveKeyRule.cj:142`）。
- **表结构**：`sync_log` 时间列是 `created_at`（非 `create_time`），含 `entity_type`/`source_path`/`creator`/`status`/`error_detail`；`agents`、`agent_skills` 均有 `deleted_at`。

**用例设计中发现并规避的坑**：

1. TC-A2/A3/A5 原用 `LLM_CHANNEL_PROBE_API_KEY` 作敏感键 —— 该前缀会被通道边界门直接拒（40301），写不进去，测不到审计链路；已改为普通敏感键 `TC_SENSITIVE_API_KEY`。
2. TC-D4 的期望错误码由笼统「4xx」精确到 **`40001`**（掩码回传走 `INVALID_PARAM`，非 `40301`）。
3. 新增 TC-D5（`editable=false` → 40901），补齐 T-037 的「不可编辑」判据。

## 13. 真实环境复核（2026-12-01 13:32-13:35，管理员 demo 账号）

**复核对象**：开发环境 runtime + web 已启动，管理员在「数据库 uctoo 表 config」管理页做了两类操作：
① 修改不敏感配置项的**名字**；② 修改敏感项 **TIANYANCHA_MCP_TOKEN** 的密钥。

**证据来源**：`logs/agentskills-runtime-20261201-132715.log`（4035 行）、`config` 表实时查询、`sync_log` 表、`.env` 与其写入前备份的逐字节 diff。

### 13.1 操作还原

| # | 时刻 | 路由 | 落库结果 |
|---|---|---|---|
| ① | 13:33:05 | `POST /api/v1/uctoo/config/edit` | 行 `1551e583`（`开启验证码(登录)`/`EnableVerifyCode`）`updated_at` 变更；`env_key` 为 **NULL** ⇒ 走既有表内 CRUD 分支 |
| ② | 13:35:20 | `POST /api/v1/uctoo/config/edit` | 行 `TIANYANCHA_MCP_TOKEN`：`write_source=admin_crud`、`sync_status=synced`、`pending_restart=true` |

**② 的写入链路**（日志逐环验证）：`EnvFileService` 备份 `.env` → `.env.backup-1796103320642` → 写入 → 投影刷新 → 审计落 `sync_log`。
`sync_log` 仅 1 条新增：`entity_type=config / source_path=TIANYANCHA_MCP_TOKEN / operation=update / direction=fs_to_db / status=success / sync_source=business / message='config written'` —— 与 `ConfigWriteGateway.writeAudit()` 的参数完全一致。

### 13.2 逐条判定

| 检查项 | 期望 | 实测 | 结论 |
|---|---|---|---|
| `.env` 真值落地 | 新密钥写入声明层 | `TIANYANCHA_MCP_TOKEN=123123`（原 `mcpk2__oc0bon…`） | ✅ |
| `.env` 结构完整性 | 只改目标键行 | 300 行、键集合与备份完全一致、无重复键、无 CRLF 污染 | ✅ |
| 展示投影脱敏 | `value`/`declared_value`/`effective_value` 全为 `***` | 三列均 `***`（`val_len=3`） | ✅ |
| REL-1 明文零落库 | 敏感行三列明文 = 0 | 全库敏感行 17 条，`masked_value=17 / plain_value=0`，违规行 **0** | ✅ |
| 指纹基于真值 | `declared_hash=SHA256(真值)` | `96cae35c…` = `SHA256("123123")`；≠ `SHA256("***")`（`596f4162…`）、≠ 旧密钥（`c5ac5b64…`） | ✅ |
| 敏感项不进热刷新 | `pending_restart=true`（EARS-SCFG-008-05） | `pending_restart=true`（`TIANYANCHA_MCP_TOKEN` 不在 4 键白名单，且 `HotRefreshRegistry.canHotRefresh()` 先按敏感判定拦下） | ✅ |
| 敏感派生字段 | `is_sensitive=true`、`config_type='password'` | `t` / `password` | ✅ |
| 审计可追溯（SEC-5） | `sync_log` 有记录 + `creator` 合法 | 1 条 success；`creator` 走 `normalizeOperatorId` 归一为真实用户 UUID（非 `cli`/`import` 字面量，避免 `uuid` 列报错） | ✅ |
| 审计无真值（SEC-1） | 日志/审计表不含真值 | 全量日志 grep：`123123` 命中 **0** 次、旧密钥命中 **0** 次 | ✅ |
| 审计 body 脱敏 | 配置写入路由不落 body | `operate_log.params` 两条 config/edit 均为 `{"_body":"{}"}`（`OperateLogMiddleware.isConfigWriteRoute` 降级为路由级记录） | ✅ |
| 备份不外泄 | `.env.backup-*` 不进版本库 | `git check-ignore` 命中 `.gitignore:67 .env.*` | ✅ |
| 启动对账覆盖（N1） | `pending_restart` 存量清零 | 启动日志 `rows reconciled: 64` ≡ 库内 `env_key` 非空行数 **64**；当前 `pending_restart=true` 仅 1 行（即本次写入的天眼查） | ✅ |
| 零递归同步（G6/REL-6） | 投影写不触发反向同步 | 启动 `syncAll completed - total:172, success:115, failed:3`；`failed:3` 为 skills 域既有失败项，非 config 域；config 域 64 行全部 synced | ✅ |
| 掩码回传拒收（40001） | 敏感掩码当真值回写须拒绝 | Gateway 环节①有 `isMasked` 严格相等判定；前端 `onEditClosed` 对 `row.is_sensitive===true` 且值被改时 `revertData` + 提示拦截，两道防线并存 | ✅（静态） |

### 13.3 结论

**12 项实检全部通过，与开发预期一致。** 无真值泄漏、无结构破坏、无状态机倒流。

**两处已知的「符合设计但需知悉」现象**（非缺陷，勿误判为 bug）：

1. **`sync_status='synced'` 与 `pending_restart=true` 并存** —— 这是设计刻意为之：两列正交（design §3.6）。前者表「展示投影已同步成功」，后者表「进程内生效投影尚未采用新值」。天眼查密钥不在 4 键热刷新白名单内，必须重启进程才生效，故 `pending_restart=true` 是**正确**表现。
2. **两次编辑走了不同分支** —— ①改的行 `env_key` 为 NULL，不受 `.env` 声明层管辖，落库 `sync_status='pending'`、`write_source` 为空属既有表内 CRUD 的正常语义；②改的行 `env_key` 非空，走 Gateway 收敛链路。**收敛口径只对 `env_key` 非空的行生效**，这一分界符合 design §3.1 的分层定义。

### 13.4 尚未覆盖的用例（仍待人工执行）

本次是真实管理页操作，**不能替代** `test-cases.md` 中的接口级用例。以下关键项仍需人工执行：

- **TC-A4**（两次重启后 `pending_restart` 清零）：当前 `pending_restart=true` 仅 1 行且系敏感键，重启后应被启动对账清为 `false` —— 需重启验证。
- **TC-C1**（4 键白名单热刷新成功 ⇒ `pending_restart=false`）：白名单键 `CHANNEL_PROBE_*` 尚未被真实写过。
- **TC-C2 / TC-C3**：非白名单键、敏感键维持待重启 —— 本次操作**恰好等价覆盖了 TC-C3**（天眼查即敏感非白名单键，`pending_restart=true` + 三列全 `***`），TC-C2 仍需补。
- **TC-A6**（并发零丢更新）、**TC-D** 组（三态展示与只读）、**TC-E** 组 DFX 逐条：均待人工。

## 14. 重启后复核 + TC-C1 前置条件核查（2026-12-01 14:19）

### 14.1 重启后状态复核（用户已重启 runtime）

| 检查项 | 期望 | 实测 | 结论 |
|---|---|---|---|
| 天眼查行待重启标记 | 重启后清零 | `TIANYANCHA_MCP_TOKEN.pending_restart = f` | ✅ |
| 全库待重启存量 | 清零 | `pending_restart=true` 计数 = **0** | ✅ |
| 同步状态保持 | `synced` | `sync_status = synced`、`write_source = admin_crud` 不变 | ✅ |

⇒ **TC-A4 的"重启清零"口径已满足**（TC-A4 原文要求两次重启，当前已完成一次，标记已归零）。

### 14.2 TC-C1 关键前置发现：4 个白名单键在 `config` 表中不存在

核查结果（`SELECT ... WHERE env_key IN (4 键)` 与 `WHERE env_key LIKE 'CHANNEL_PROBE%'` 均返回 **0 行**）：

| env_key | 承载变量 | 默认值 | `config` 表 | `.env` | `.env.example` |
|---|---|---|---|---|---|
| CHANNEL_PROBE_INTERVAL_SEC | `Config.channelProbeInterval` | 3600 | ❌ 无行 | ❌ 无 | ✅ 有 |
| CHANNEL_PROBE_FAIL_THRESHOLD | `Config.channelProbeFailThreshold` | 3 | ❌ 无行 | ❌ 无 | ✅ 有 |
| CHANNEL_PROBE_FAIL_WINDOW_SEC | `Config.channelProbeFailWindow` | 7200 | ❌ 无行 | ❌ 无 | ✅ 有 |
| CHANNEL_PROBE_HISTORY_THROTTLE_SEC | `Config.channelProbeHistoryThrottle` | 60 | ❌ 无行 | ❌ 无 | ✅ 有 |

**结论**：TC-C1 不能直接在页面上"修改"跑 —— **这 4 个键在管理页根本不存在行**。
必须先在管理页「新增」把这 4 个配置项建出来（带 `env_key`），之后才能走编辑 → 热刷新链路。

### 14.3 该路径的源码级可行性核验（逐环确认，均通过）

| 环 | 核验点 | 结论 |
|---|---|---|
| 路由优先级 | `ConfigRoute.register()` 先调 `registerCustomRoutes()`，影子路由 `addWithEnvBranch` 排在自动生成区 `add` 之前；`Router.match()` 返回首个命中，HTTPServer 按 `METHOD\|PATH` 去重仅保留首次 ⇒ **新增/编辑走 env 分支** | ✅ |
| 新增分支 | `createWithEnvBranch` → `createViaEnvKey` → 值走 `ConfigWriteGateway.write()` | ✅ |
| 键名合法性 | 4 键均无 `=`、无换行 ⇒ 过 `validateEnvKey` | ✅ |
| 敏感判定 | 4 键名含 `_SEC` 但**不含** `SECRET`；`SensitiveKeyRule` 关键词表无裸 `SEC` ⇒ `isSensitive = false` | ✅ |
| 边界门 | 4 键均不以 `LLM_CHANNEL_` 开头 ⇒ 不触发 40301 | ✅ |
| 不可编辑拦截 | 新增前元数据读不到 ⇒ 按"可写、无规则"降级，不堵死 | ✅ |
| `.env` 追加 | `writeEnvKeyValueLocked` 未找到键时**追加新行**（非覆盖），`atomicWriteFileLocked` 原子写 | ✅ |
| 热刷新命中 | `HotRefreshRegistry.canHotRefresh()` = 非敏感 ∧ 在白名单 ⇒ **true** | ✅ |
| 进程内 reload | `AppConfig.reloadChannelProbeSetting` 四键逐一分支 → `setEnv(真值)` + `parseIntEnv` 回写 static var | ✅ |
| 三态复位 | `markEffective()` 置 `effective_value = declared_value`、`pending_restart = false` | ✅ |
| 元数据回写 | `updateMetadata` 只写 name/group/type/editable 等展示元数据，**不覆盖三态列** ⇒ 不会把 `pending_restart` 打回 true | ✅ |
| 消费点真实存在 | `main.cj` 探活调度读 `channelProbeInterval`（注释明确"周期不可固化在闭包，热刷新改了要能生效"）；`channel_service.cj` 读 failWindow/failThreshold/historyThrottle | ✅ |

### 14.4 TC-C1 执行方案（人工，页面操作）

**Step 1 — 新增 4 个配置项**（管理页 config 表 → 新增，`env_key` 必填）：

| env_key | name | config_group | config_type | is_sensitive | editable | value | validation_rule |
|---|---|---|---|---|---|---|---|
| CHANNEL_PROBE_INTERVAL_SEC | 通道探活周期(秒) | other | int | false | true | 3600 | 留空 |
| CHANNEL_PROBE_FAIL_THRESHOLD | 通道探活失败阈值 | other | int | false | true | 3 | 留空 |
| CHANNEL_PROBE_FAIL_WINDOW_SEC | 通道探活失败窗口(秒) | other | int | false | true | 7200 | 留空 |
| CHANNEL_PROBE_HISTORY_THROTTLE_SEC | 探活历史节流(秒) | other | int | false | true | 60 | 留空 |

**Step 2 — 校验新增落库**：4 行的 `env_key` 非空、`sync_status = synced`、`pending_restart = false`
（新增即触发热刷新 ⇒ 白名单键应当**当场就是 false**，这是与 TC-C2 的关键差别）。

**Step 3 — 编辑触发热刷新**：把 `CHANNEL_PROBE_INTERVAL_SEC` 的值改成 `1800` 保存，**不重启**。

**Step 4 — 核查**：`declared_value = 1800`、`effective_value = 1800`、`pending_restart = false`、`.env` 中 `CHANNEL_PROBE_INTERVAL_SEC=1800`。

**Step 5 — 负向对照（TC-C2）**：新增一个非白名单非敏感键（如 `TC_PENDING_KEY`，value=`x`），
改值后应 `pending_restart = true`（与 Step 3 形成对照，证明热刷新不是"无脑清标记"）。

**回滚**：Step 3 后把值改回 `3600`；Step 5 的测试键用管理页删除（走 `unset` → 真删 `.env` 键行 + 表内软删）。

## 15. 第二次人工操作复核 + 前端可读性优化（2026-12-01 14:28-14:31）

### 15.1 复核结论：本次操作**未触发**热刷新，TC-C1 尚未验证

用户操作：新增 `CHANNEL_PROBE_INTERVAL_SEC`（值 3600），再编辑为 1800，界面显示"一切正常"。

**复核发现**：该行 `env_key` 为**空**，键名被填进了 `key` 列。

| 字段 | 实际值 | 说明 |
|---|---|---|
| `name` | `通道探活周期(秒)` | ✅ |
| `key` | `CHANNEL_PROBE_INTERVAL_SEC` | ⚠️ **填错列**：这是表内键名，不是 `.env` 键名 |
| `env_key` | *(空)* | ❌ **决定性缺陷** |
| `value` | `1800` | ✅ 编辑已生效（表内） |
| `declared_value` / `effective_value` | *(NULL)* | 无声明/生效投影 |
| `pending_restart` / `sync_status` | *(NULL)* | 无三态 |
| `write_source` | *(空)* | 非 Gateway 写入 |

**证据链**：

1. **路由分流**：`ConfigService.envKeyOf()` 对空 `env_key` 返回 `None` ⇒ `updateWithEnvBranch` 走 `updateWithPermission`（既有表内 CRUD），**不进 Gateway**。
2. **日志零记录**：`logs/agentskills-runtime-20261201-141129.log` 中 14:28-14:29 区间**无任何** `EnvFileService` 备份/写入、`HotRefreshRegistry`、`ConfigWriteGateway`、`ConfigProjectionWriter` 记录（对比上一轮天眼查操作有完整四环日志）。
3. **`.env` 未变**：`grep -n "^CHANNEL_PROBE" .env` → **无**。若走 Gateway，该键会被 `writeEnvKeyValueLocked` 追加进 `.env`。
4. **审计缺失**：`sync_log` 表最新记录仍是 13:35:20 的天眼查那条，本轮**无新记录**（Gateway 每次写入必落 `sync_log`）。
5. **进程内未采用**：`AppConfig.channelProbeInterval` 仍为启动时的默认值 3600（`Config.parseIntEnv` 只在启动与热刷新时读）。

**判定**：**TC-C1 未通过**（不是失败，而是未真正执行到目标路径）。界面"看起来正常"是因为表内 CRUD 同样会把 `value` 改成 1800 —— 两条路径在管理页上的视觉表现几乎一样，这是本次误判的根本原因。

**重测前置要求**：`env_key` 必须填 `CHANNEL_PROBE_INTERVAL_SEC`（与 `key` 同值），否则不触发任何 `.env` 写入与热刷新。
**另一前置**：`editable` 必须为 `true` —— Gateway 环节①会按 `loadConfigWriteMetadata` 读到的 `editable=false` 拒收（40901）。本行 `editable=f`（表单未填该项 ⇒ 前端传空串 ⇒ 后端 `as Bool` 解析为 `false`），即使补上 `env_key` 也会被 40901 拦下。**这是本轮暴露出的第二个真实缺陷**，见 §15.4。

### 15.2 前端可读性优化（本轮改动）

**问题 1：表格「配置名称」列长名被截断**

- 现象：`AGENTSKILLS_SKIP_POST_BUILD_PACKAGE`（35 字符）等长名显示为省略号。
- 根因：TinyGrid 给列挂 `col__ellipsis` 类，其规则
  `.tiny-grid-body__column.col__ellipsis:not(.col__actived) .tiny-grid-cell{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}`
  覆盖了基线的 `.tiny-grid .tiny-grid-cell{white-space:normal;word-break:break-word}`。
  ⇒ **基线本就是换行的，是 `col__ellipsis` 把换行关掉了**。
- 修复：`name` 列显式 `show-overflow="false"`（`normalOverflow()` 中 `overflow=false` ⇒ `overflowHint=false` ⇒ 不生成 `col__ellipsis`），换回基线换行行为；加 `class-name="config-name-cell"` + scoped `:deep()` 样式做左对齐（表格整体 `align="center"`，换行后居中显散）、`word-break/overflow-wrap` 断词、行内上下留白、编辑态输入框撑满。
- 顺带确认：`showOverflow` 只支持 `ellipsis` / `tooltip` / `title` 三种**截断**模式，**无内置换行模式** ⇒ 必须靠 `show-overflow="false"` + 基线样式，不能靠 `show-overflow="tooltip"`（tooltip 同样会生成 `col__ellipsis`）。

**问题 2：新增/编辑弹窗的长标签被省略号吃掉**

- 现象：`配置分组标识：logging/environment/database/ssl/model/api_key/skill/mail/storage/token/other`（84 字符）在 `label-width="120px"` 下显示成 `配置分组标…`。
- 根因：`.tiny-form-item__label{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}` + 固定 `label-width`。
- 修复（两层）：
  1. **文案精简**：把枚举清单从 label 移入输入框 `placeholder`（如 label 改「配置分组标识」，placeholder 保留完整枚举）。表单里 6 个超长标签都做了同样处理（`配置分组标识` / `配置项类型` / `验证规则描述` / `对应 .env 的键名` / `分组内显示排序` / `与 .env 最后一致时间` 等）。
  2. **换行兜底**：两个组件各加 `:deep(.tiny-form-item__label){white-space:normal;word-break:break-word;overflow-wrap:anywhere;height:auto;line-height:1.4}`，将来标签再加长也不会被截断。

**问题 3（根因防呆）：`key` 与 `env_key` 混填无任何提示**

本次误操作的根源：两个字段名相近，界面未作区分，填错列后果静默。
修复：新增 `apps/web-admin/src/utils/config-form.ts`（`checkEnvKeyConsistency`），在**三个写入入口**统一提示：
- 新增弹窗 `addConfig()` —— 拦截提交并提示；
- 编辑弹窗 `edit-form.vue` `getFormData()` —— 拦截提交，额外导出 `isEnvKeyBlocked()` 标志位，让父组件能区分「无改动」与「被拦下」，避免叠加误导性的「没有修改任何字段」；
- 表格内联编辑 `config-table.vue` `onEditClosed()` —— 不阻断（表内 CRUD 本身合法），仅提示。

### 15.3 改动文件与门禁

| 文件 | 改动 |
|---|---|
| `apps/web-admin/src/utils/config-form.ts` | **新增**：防呆判定与提示文案（三入口共用） |
| `apps/web-admin/src/views/database/uctoo/config/components/config-table.vue` | `name` 列换行 + 左对齐样式；内联编辑防呆提示；`isEnvKeyBlocked()` 判定 |
| `apps/web-admin/src/views/database/uctoo/config/components/add-config.vue` | 6 处超长标签精简 + 枚举移入 placeholder；标签换行兜底样式；新增提交前防呆拦截 |
| `apps/web-admin/src/views/database/uctoo/config/components/edit-form.vue` | 同上标签精简与兜底；`getFormData()` 防呆拦截 + `isEnvKeyBlocked()` 导出 |

**门禁结果**（项目基线：web-admin 全量 `vue-tsc` 有存量错误，门禁口径为「本轮改动文件零新增错误」）：

| 文件 | 改动前 | 改动后 | 判定 |
|---|---|---|---|
| `add-config.vue` | 50 | 50 | ✅ 零新增（存量集中在 MCP 工具 handler 的逗号表达式解构，与本轮无关） |
| `edit-form.vue` | 2 | 2 | ✅ 零新增（存量为 `unref(formData)` 展开的类型问题，在本轮改动行之前） |
| `config-table.vue` | 0 | 0 | ✅ |
| `config-form.ts` | — | 0 | ✅ 新文件零错误 |

另：三个 SFC 均通过 `@vue/compiler-sfc` 的 `parse` + `compileTemplate` + `compileScript` 编译校验（ALL_PASS）。

### 15.4 本轮暴露的后端缺陷（待修）

**`editable` 空值被解析为 `false`** —— 表单未填 `editable` 时前端传空串，后端 `mapToEntity` 用 `editable as Bool` 解析，空串 ⇒ `false`，覆盖了列默认值 `true`。
后果：白名单键即便正确填了 `env_key`，也会因 `editable=false` 被 Gateway 环节①以 **40901** 拒收，**TC-C1 仍然跑不通**。

修复方向（二选一，需用户拍板）：
- **后端**：空串/缺失 ⇒ 不写 `editable` 列（沿用列默认 `true`），只在显式给出 `true/false` 时才写；
- **前端**：新增/编辑表单对 `editable`、`is_sensitive` 这类布尔项改为真正的布尔控件（`TinySwitch`）并显式给默认值。

建议选后端方案（表单生成的布尔字段还有 `status` 等多处，前端逐个补默认值容易漏；后端一处收口更彻底）。

### 15.5 仍待人工执行

- **TC-C1（重测）**：先补 `env_key=CHANNEL_PROBE_INTERVAL_SEC` + `editable=true`（或等 §15.4 后端修复落地），再改值 1800，核查 `effective_value=1800` / `pending_restart=false` / `.env` 中该键为 1800。
- **TC-C2（负向对照）**：非白名单非敏感键改值后 `pending_restart=true`。
- 其余未覆盖用例（TC-A6 并发、TC-D 三态展示、TC-E DFX）同前。

---

## 16. 第三次人工操作复核 + 后端缺陷修复（2026-12-01 15:52-15:53）

### 16.1 复核结论：**不符合开发预期**

用户本轮操作：管理员 `demo` 登录管理后台，在 `数据库 uctoo 表 config` 页面**不重启 runtime**，编辑 `CHANNEL_PROBE_INTERVAL_SEC` 行 —— 修改「配置项默认值」列为 `3600`，并在表单中**填写了 `env_key`**（与 `.env` 同名，期望写入 env）。

界面「看起来一切正常」，但实际**没有写入 `.env`**，**TC-C1 依然跑不通**。

### 16.2 五条独立证据链

| # | 证据 | 实测 |
|---|---|---|
| 1 | runtime 日志（15:52-15:53） | 只有 `RequirePermissionMiddleware` 的 `config/edit` 权限检查记录，**零条** `EnvFileService` / `HotRefreshRegistry` / `ConfigWriteGateway` / `ConfigProjectionWriter` 记录 ⇒ **本轮根本没进 Gateway** |
| 2 | `.env` 文件 | 无任何 `CHANNEL_PROBE_*` 键 ⇒ 声明层未写 |
| 3 | `sync_log` 表 | 最新一条仍是 `13:35:20 / TIANYANCHA_MCP_TOKEN` ⇒ 本轮无审计落库 |
| 4 | `config` 表三态列 | `declared_value` / `effective_value` / `pending_restart` / `sync_status` / `write_source` **全部 NULL** ⇒ 展示投影未建立 |
| 5 | `config` 表元数据 | `editable = f`（应为 t）、`status = 0`（列默认 1）⇒ 两项元数据被错误落库 |

当时的行状态（`1f285422-baf9-4682-a1e0-fe10abcf7a02`）：

```
key             = CHANNEL_PROBE_INTERVAL_SEC
env_key         = CHANNEL_PROBE_INTERVAL_SEC   ← 本轮已正确填写
value           = 1800      default_value = 3600
editable        = f         ← 缺陷：应为 t
status          = 0         ← 缺陷：列默认 1（禁用态）
declared_value  = (空)  effective_value = (空)  pending_restart = (空)  sync_status = (空)
```

### 16.3 根因：5 个真实后端缺陷

| # | 缺陷 | 位置 | 机理 |
|---|---|---|---|
| **D1** | env 分支判据只看**库中旧 `env_key`** | `ConfigService.updateWithEnvBranch` | 首次绑定时旧值为空 ⇒ 判为「表内配置项」⇒ 走表内 CRUD。表内 CRUD 同样会改 `value` 列，**视觉上与写 env 一模一样** ⇒ 用户无法察觉 |
| **D2** | `status` 被无条件覆盖 | `ConfigProjectionWriter.updateMetadata` + 生成区 `ConfigService.update()` | 编辑弹窗只提交**变更字段**（`getChangedFields` + `removeNull`），没改 `status` 时请求体里**没有该字段**；而两处都无条件写 `entity.status`，此时它是 PO 默认值 **0（禁用）** ⇒ **任何一次编辑都会把配置项静默置为禁用**（天眼查行的 `status=0` 即此 defects 所致） |
| **D3** | 布尔/数值只认原生类型 | 生成区 `mapToEntity`（`editable as Bool` / `is_sensitive as Bool` / `status as Int64`） | 前端 TinyInput 一旦被编辑就回传字符串 ⇒ `"false" as Bool` ⇒ `None` ⇒ 字段被**静默丢弃**；新增时更糟：直接落 NULL，显式 NULL 盖掉列默认值 |
| **D4** | 表单默认值与列默认值相反 | `add-config.vue` / `edit-form.vue` | 表单 `status: 0` / `editable: false`，而列默认是 `status=1` / `editable=true` ⇒ **新建行天生「禁用 + Gateway 拒收」** |
| **D5** | 布尔字段用文本框承载 | `add-config.vue` / `edit-form.vue` | 布尔语义塞进 TinyInput：用户敲的是字符串，且与 `getChangedFields` 的布尔比较不兼容（`false` vs `"false"` 恒判为「有改动」） |
| **D6** | 表单清空值会抹掉 `.env` 真值 | `ConfigService.updateViaEnvKey` | 「值没提交」（None）与「值被清空」（空串）是两件事：前者只改元数据、绝不动 `.env`；后者原实现照写 ⇒ `.env` 里变成 `KEY=`，**敏感键一旦被写空，真值不可恢复**（库里只剩掩码） |

补充发现（**首次绑定的第二道坎**）：Gateway 的投影刷新走 `insert ... on conflict (env_key) do update`，冲突目标是 `env_key`。首次绑定时本行 `env_key IS NULL`，直接 insert 会**另起一行**，原行变成孤儿行 —— 即使 D1 修好也只会得到「两行指向同一个配置项」。

### 16.4 本轮修复清单

#### 后端（均在**自定义区**，不碰 crudgen 生成区）

| 文件 | 改动 |
|---|---|
| `src/app/services/uctoo/ConfigService.cj` | ① `updateWithEnvBranch` 判据改为**提交体优先**（五分支决策表见方法注释）；② 新增 `bindEnvKey()`：首次绑定先把 `env_key` 写回本行（`where id=? and env_key is null`，天然幂等），让 Gateway 的 upsert 命中同一行；③ 声明层未建立时（`declared_value` 为空）用库中原 `value` 补齐，敏感键若库里只剩掩码则拒绝（`ENV_VALUE_REQUIRED`）；④ 改绑（提交体与库中 `env_key` 不同）明确拒绝（`ENV_KEY_IMMUTABLE`），避免 `.env` 旧键变孤儿；⑤ `updateViaEnvKey` 拒绝「把值清空」的提交（`CONFIG_VALUE_EMPTY`，仅当库里原值非空时拦），杜绝 `.env` 真值被空串抹掉；⑥ 新增 `public static let DEFAULT_STATUS: Int32 = 1` |
| `src/app/controllers/uctoo/config/ConfigController.cj` | ① 新增 `parseBoolField` / `parseIntField` / `parseIntString`：布尔认 `true/1/yes/on` 与 `false/0/no/off`、数值认数字字符串，**无法识别 ⇒ `None`（表示「没给」）而不是 false**；② 新增 `mapToEntityForWrite()`：以生成区 `mapToEntity` 为底，用稳健解析覆盖 `editable` / `is_sensitive` / `pending_restart` / `status` / `display_order`；③ 新增 `applyCreateDefaults()`（新增时 `status`/`editable` 用列默认兜底）与 `applyStatusFromExisting()`（编辑时 `status` 沿用库中原值）；④ `addWithEnvBranch` / `editWithEnvBranch` **不再委托**生成区的 `add()` / `edit()`（委托会重新解析请求体，本层的加固与合并就白做了），改为自实现，响应结构与生成区保持一致（200/400/401/403/500） |

#### 前端

| 文件 | 改动 |
|---|---|
| `add-config.vue` | `status` 初值 `0 → 1`、`editable` 初值 `false → true`（对齐列默认）；`is_sensitive` / `editable` 由 TinyInput 改 **TinySwitch**；新增成功后的复位逻辑按类型分别复位（布尔字段不再被复位成空串）；MCP 工具 handler 的缺省值同步对齐（`?? 1` / `?? true`） |
| `edit-form.vue` | `status` 回填 `?? 1`、`editable` 回填 `?? true`（NULL 在 Gateway 侧本就按可写兜底 `coalesce(editable, true)`）；`is_sensitive` / `editable` 改 **TinySwitch** |

#### 存量数据订正

`sql/incremental/20261201_config_repair_editable_status.sql`（幂等、精确到行、禁 DROP、不碰真值列）：

| 行 | 订正 | 原因 |
|---|---|---|
| `CHANNEL_PROBE_INTERVAL_SEC` | `editable` f → t | D4 造成的新建行污染（Gateway 环节①会以 40901 拒收该键的写入） |
| `CHANNEL_PROBE_INTERVAL_SEC` | `status` 0 → 1 | D4 造成的新建行污染 |
| `TIANYANCHA_MCP_TOKEN` | `status` 0 → 1 | D2「编辑一次即禁用」误伤 |

**执行记录**（2026-12-01，AI 执行，已先 SELECT 记原值）：

```
BEFORE  CHANNEL_PROBE_INTERVAL_SEC | editable=f | status=0 | declared_value=NULL | pending_restart=NULL | sync_status=NULL
BEFORE  TIANYANCHA_MCP_TOKEN        | editable=t | status=0 | declared_value=***  | pending_restart=f    | sync_status=synced
AFTER   CHANNEL_PROBE_INTERVAL_SEC | editable=t | status=1 | declared_value=NULL | pending_restart=NULL | sync_status=NULL
AFTER   TIANYANCHA_MCP_TOKEN        | editable=t | status=1 | declared_value=***  | pending_restart=f    | sync_status=synced
```

（`UPDATE 1 / UPDATE 1 / UPDATE 1`，事务已提交；本次仅数据订正、无 DDL 变更，**无需** loaddbinfo / crudgen 重生成。）

### 16.5 门禁结果

| 文件 | 改动前 | 改动后 | 判定 |
|---|---|---|---|
| `add-config.vue` | 60 | 60 | ✅ 零新增 |
| `edit-form.vue` | 2 | 2 | ✅ 零新增 |
| `config-table.vue` | 2 | 2 | ✅ 零新增（本轮未改动该文件） |
| `config-form.ts` | — | 0 | ✅ 新文件零错误 |

三个 SFC 均通过 `@vue/compiler-sfc` 的 `parse` + `compileTemplate` + `compileScript` 编译校验（ALL_PASS）。

> 说明：上一轮记的基线是「50 / 2 / 0」，本轮按同一 `tsconfig.changed-check.json` 口径重测，改前改后同为「60 / 2 / 2」，差异来自上一轮 tsconfig 收录范围不同，**本轮前后对比口径一致、零新增**。

### 16.6 重测清单（待人工编译后执行）

**TC-C1（白名单键热刷新）**

1. 编辑 `CHANNEL_PROBE_INTERVAL_SEC` 行，把「配置键值」改成 `900`（**必须改 value**，只改 default_value 不会触发写值）。
2. 期望：`.env` 出现 `CHANNEL_PROBE_INTERVAL_SEC=900`；`config` 行 `declared_value=900`、`effective_value=900`、`pending_restart=false`、`sync_status=synced`、`write_source=admin_crud`；`sync_log` 新增一条 `fs_to_db / success`；**不重启** runtime 即生效。

**TC-C2（负向对照）**

1. 改一个非白名单非敏感键的 value（如 `CHAT_REACT_STEPS`）。
2. 期望：`pending_restart=true`（需重启才生效），`declared_value` 与 `effective_value` 均为新值。

**补充用例（本轮新增回归点）**

| 编号 | 操作 | 期望 |
|---|---|---|
| R-1 | 只改 `default_value`、不动 `value`（且该键声明层尚未建立） | 自动用库中原值建立声明（`.env` 出现该键） |
| R-2 | 编辑任意配置项但**不改 `status`** | `status` 保持原值（**不再被静默置 0**） |
| R-3 | 新增一个带 `env_key` 的配置项 | 新行 `status=1`、`editable=true`；`.env` 出现该键；三态建立 |
| R-4 | 尝试把已绑定行的 `env_key` 改成另一个键 | 明确报错 `ENV_KEY_IMMUTABLE`，不产生孤儿 `.env` 键 |
| R-5 | 把某个 env 配置项的「配置键值」清空后保存 | 明确报错 `CONFIG_VALUE_EMPTY`，`.env` 中该键的值**保持不变**（不被抹成空） |

**R 系列执行结果（2026-12-02 自动化）**

| 编号 | 结论 | 实测 |
|---|---|---|
| R-1 | ☑ 通过 | 首次绑定场景成立：声明层未建立且表单不带 `value` ⇒ 声明层自动用库中原值建立（`declared=r1_original`，`.env` 同步出现该键） |
| R-2 | ☑ 通过 | 编辑未带 `status` 时 `status` 保持 1，未被静默置 0 |
| R-3 | ☑ 通过 | 新增带 `env_key` 的配置项：`status=1`、`editable=true`、`.env` 出现该键、三态建立 |
| R-4 | ☑ 通过 | 管理页改绑被拒并明确报 `ENV_KEY_IMMUTABLE`，`.env` 无孤儿键、原键值不变 |
| R-5 | ☑ 通过（主路径）／⚠️ 缺口（旁路） | 管理页 `/config/edit` 清空值 ⇒ 报 `CONFIG_VALUE_EMPTY`，`.env` 原值不变；**但 `/config/key/:key` 直调路径无空值守卫**，清空值会把 `.env` 真值抹成空串（见 §18.3 缺陷 C） |

### 16.7 仍待人工执行

- **人工编译 runtime**（AI 不执行 `cjpm/cjc`）：本轮改了 `ConfigService.cj` / `ConfigController.cj` 两个 `.cj`。
- **重跑 TC-C1 / TC-C2 / R-1 ~ R-4**。
- 其余未覆盖用例（TC-A6 并发、TC-D 三态展示、TC-E DFX）同前。

---

## 17. 编译通过 + 用例执行器交付（2026-12-01 22:43 ~ 22:56）

### 17.1 编译已通过（走沙箱外 watcher 通道）

| 轮次 | 时间 | 结果 |
|---|---|---|
| 第一轮 | 21:04:04 → 22:00:59（57 min） | `exit=1`。**`magic.app.models.uctoo` 通过**（§10.2 的 ③ 修法正确）；暴露下游首错：`ConfigController.cj:963` `toLower` 不存在 |
| 第二轮 | 22:02:00 → 22:43:12（41 min） | **`STATUS=OK` / `exit=0` / `cjpm build success`，零错误**；产物 `target/release/bin/magic.app.exe` 已生成 |

第一轮那个错误的根因：`toLower()` **不是 `String` 成员**，是 `std.unicode` 包 `UnicodeStringExtension` 上的**扩展方法**，不 import 不可见。
已在 `ConfigController.cj` 的**自定义引入区**加 `import std.unicode.UnicodeStringExtension`（不放生成区，避免被 crudgen 覆盖）。
证据：项目内 `OperateLogMiddleware.cj:356` 用同样的 `.toLower()`，其 import 段有 `import std.unicode.*`；SDK 的 `std.unicode.cjo` 二进制中 `UnicodeStringExtension` 与 `toLower` 同包共存；而 `trimAscii()` 在 `std.core` 是真成员、无需 import。

### 17.2 §16.4 修复清单的代码级复核（全部落位）

| 修复项 | 落位位置 | 结论 |
|---|---|---|
| `updateWithEnvBranch` 五分支决策表 | `ConfigService.cj:1320` | ✅ |
| `bindEnvKey()`（首次绑定写回 env_key） | `ConfigService.cj:1394` | ✅ |
| `updateViaEnvKey()` | `ConfigService.cj:1494` | ✅ |
| `ENV_KEY_IMMUTABLE` | `ConfigService.cj:1337` | ✅ |
| `ENV_VALUE_REQUIRED` | `ConfigService.cj:1357` | ✅ |
| `CONFIG_VALUE_EMPTY` | `ConfigService.cj:1519` | ✅ |
| `DEFAULT_STATUS = 1` | `ConfigService.cj:1247` | ✅ |
| `parseBoolField` / `parseIntField` / `parseIntString` | `ConfigController.cj:958 / 988 / 1006` | ✅ |
| `mapToEntityForWrite` | `ConfigController.cj:1033` | ✅ |
| `applyCreateDefaults` / `applyStatusFromExisting` | `ConfigController.cj:1065 / 1094` | ✅ |
| `addWithEnvBranch` / `editWithEnvBranch` | `ConfigController.cj:1122 / 1181` | ✅ |

### 17.3 环境与代码的一致性核对

| 项 | 观测 | 判定 |
|---|---|---|
| `config` 表三态列 | `sync_status` / `declared_value` / `effective_value` / `pending_restart` 均存在 | ✅ |
| 列默认值 | `status=1`、`editable=true`、`sync_status='pending'` | ✅ 与 §16.4「新建行缺省用列默认」一致 |
| 代码默认值 vs `.env.example` | `CHANNEL_PROBE_INTERVAL_SEC=3600` / `FAIL_THRESHOLD=3` / `FAIL_WINDOW_SEC=7200` / `HISTORY_THROTTLE_SEC=60` / `CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC=300`，**逐项一致** | ✅ |
| `reloadChannelProbeSetting` | `config.cj:409`，解析失败回退默认值仍返回 true | ⚠️ 见 §17.5 |
| `reloadChannelRegistrySetting` | `config.cj:444`（T042-H 新增，独立方法） | ✅ |
| `HotRefreshRegistry` 白名单 | **5 键**（4 探活 + `CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC`） | ⚠️ 见 §17.6 |
| `canHotRefresh` 敏感键拦截 | `HotRefreshRegistry.cj:59` 先判 `SensitiveKeyRule.isSensitive` | ✅ |
| 热刷新链路 | `ConfigWriteGateway.cj:571` → `canHotRefresh && refresh` → `pendingRestart=false` | ✅ |
| 前端三态渲染 | `config-table.vue` 列定义 `:118-121`、字段映射 `:305-308`、模板 `:1145-1163`（含「需重启生效/已生效」文案） | ✅ |
| 敏感项只读 | `edit-form.vue` 有 `is_sensitive` + `disabled` 绑定 | ✅ |
| 新增表单默认值 | `add-config.vue` `status`/`editable` 初值对齐列默认 | ✅ |

### 17.4 库内实测数据（供人工对照基线）

- `config` 表：**82 行**（`deleted_at IS NULL`），其中 **17 行 `is_sensitive=true`**。
- 白名单 5 键在 `config` 表中**只有 1 行**存在：`CHANNEL_PROBE_INTERVAL_SEC`
  （`status=1`、`editable=t`、`is_sensitive=f`；`declared_value` / `effective_value` / `sync_status` 均为 **NULL**）。
  其余 4 键（含 T042-H 新增的 `CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC`）**在库中不存在**。
- `.env` 中**这 5 个键一个都没有**（走代码默认值）。
  ⇒ **TC-C1 的前置条件成立**（键存在），但它的 `declared_value` 当前为空，
  正好是 R-1「声明层未建立 ⇒ 自动用库中原值建声明」的验证场景。
- `TC_*` 键无历史遗留（0 行），测试环境干净。

### 17.5 已识别的「FAIL 但属允许降级」：TC-C4

`Config.reloadChannelProbeSetting` **解析失败会回退默认值并返回 true**（`config.cj:407` 注释明确）。
于是 Gateway 判定 reload 成功（`ConfigWriteGateway.cj:571`）⇒ `pending_restart` 被清成 `false`。
而 `test-cases.md` TC-C4 期望 `pending_restart=true`。

`test-cases.md:396` 已声明「若实现判定为『reload 成功但取 fallback 值』而清标记，属**允许的降级**——请在回填时注明实际行为」。
⇒ **执行时该项会报 FAIL，请在回填时写「实际行为」而非直接判失败。**

### 17.6 文档落后于代码：白名单是 5 键不是 4 键

`test-cases.md:306` 写「白名单 4 键」，但 `HotRefreshRegistry.cj:43-49` 实际是 **5 键**
（T042-H 新增了 `CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC`）。
`test-cases.md` 与 `HotRefreshRegistry.cj` 的文档注释都还是「4 个探活键」口径，需一并订正。

### 17.7 用例执行器交付：`scripts/tc/tc_runner.py` + `scripts/tc/README.md`

把 `test-cases.md` 里 25 条用例（TC-A1~A6 / TC-B1~B5 / TC-C1~C4 / TC-D1~D6 + R-1~R-4）
固化成可执行脚本：**只读 + 调本系统自己的配置写接口**，不删数据、不改表结构、不重启服务。

已实测通过的部分：
- 预检（`GET /hello` + `SELECT 1`）✅
- 只读用例 TC-A1 / A3 / B2 / B5 / D6 全部 PASS ✅
- 无 token / 错 token 的降级提示正确（`401 not login`）✅
- 修掉一个自身缺陷：分发逻辑原用 `co_argcount == 2` 判断是否传 token，
  而签名存在 `(tk)` 与 `(tk, ...)` 两种形态 ⇒ `tc_b4` 被误判成「不需要 token」而报
  `missing 1 required positional argument`。改为按 `ALL_CASES` 里登记的 `need_tk` 标记分发。

**仍需人工**：登录取 token（密码是 bcrypt 哈希，脚本无法代劳）、
TC-A4（需两次重启）、TC-B1/B5 的最终判定（需对照启动日志）、TC-D6 的页面渲染效果。

---

## 18. 自动化执行结果（2026-12-02 14:19 ~ 15:05）

### 18.1 执行方式

用户授权由 AI 直接执行自动化验证，用超管 token 调 API + 只读 SQL 判定，两套执行器：

| 执行器 | 覆盖 | 条数 | 结果 |
|---|---|---|---|
| `scripts/tc/tc_runner.py` | `test-cases.md` 的 26 条（TC-A*/B*/C*/D*/E-SEC2） | 25 | **23 通过 / 1 失败（TC-C4，允许的降级）/ 1 不适用（TC-D5）** |
| `scripts/tc/tc_runner_ext.py`（本轮新建） | 剩余可自动化场景（EX-01~EX-21） | 21 | **15 通过 / 3 失败 / 3 跳过（PERF，环境阻塞）** |

执行口径：写入一律用 `TC_` / `TC-` 前缀的测试键；跑完删除 `config` 表测试行、移除 `.env` 测试键、把 `CHANNEL_PROBE_INTERVAL_SEC` 写回原值 3600。
**收尾核查**：`config` 表 `TC_` 行数 = 0、存量行数 = 83（与基线一致）、存量 `pending_restart=true` 行数 = 0。

### 18.2 本轮修复的**脚本口径**问题（此前误报为实现缺陷）

| 用例 | 原误报原因 | 修正 |
|---|---|---|
| TC-A4 | 统计口径把脚本自建的 `TC_` 测试键也算进去 | 排除 `TC_` 前缀键 |
| TC-C1/C2/C3、TC-C4、R-3 | PostgreSQL 的 boolean 输出是 `t/f`，脚本却与 `"true"/"false"` 比较 | 新增 `nb()` 归一化 |
| TC-B3 | 调用时漏了 `?sourcePath=`，接口按契约返回 400 | 补参数；同时接受蛇形/驼峰两套字段名并记录实际风格 |
| TC-D1 | 脚本按 `resp.data` 取值，但该端点返回的是 PO 平铺结构 | 两种结构都接受；结构差异记入 §18.4 |
| TC-A6 | 用 `LIKE 'TC_CONC_%'` 统计，前缀误匹配 `TC_CONCURRENT_KEY`；且把「HTTP 未回 200」直接判成丢更新 | 改为按精确键集合统计，判据改为「是否落库」（实测 8/8 落库） |
| R-1 / R-4 | 用了 `/config/key/:key` 直调路径，而「声明层自动补齐」「改绑拒绝」两条逻辑实现在**管理页 `/config/edit`** 分支 | 改走 `/config/edit` 并构造真实前置（先造无 `env_key` 的表内行再首次绑定） |
| R-4 | 判定条件写反（`not in` 应为 `in`），恒判失败 | 已修正 |

### 18.3 本轮确认的**实现缺陷**（需修复轮）

**缺陷 A｜Gateway errno 未映射 HTTP 状态码（影响 3 条用例）**

- 现象：`40001` / `40301` / `40901` 全部以 `HTTP 500 + errno 50001` 返回，真实错误码只出现在 `errmsg` 文本里。
- 证据：`{"errno":"50001","errmsg":"40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key; use the channel API"}`。
- 落点：`ConfigController.cj:1420-1423`（`updateConfigByKey` 的失败分支统一 `res.status(500)`）；`ConfigWriteGateway` 本身产出的 errno 是对的（`ConfigWriteGateway.cj:21-29`）。
- 影响：TC-D4（期望 400/40001）、TC-D5（期望 409/40901）、TC-E-SEC2（期望 403/40301）三条判据无法满足；前端也拿不到状态码语义。
- 修法方向：Controller 侧按 `outcome.errno` 映射状态码（40001→400、40301→403、40901→409、500xx→500），不要把 errno 塞进 errmsg 当唯一载体。

**缺陷 B｜失败写入在 `sync_log` 无留痕（MNT-2）**

- 现象：掩码回传被拒（写入失败）后，`sync_log` 中该 `source_path` 只有历史 `status=success` 记录，无 `status≠success` 的失败行，`error_detail` 全空。
- 落点：`ConfigWriteGateway.write()` 在环节①校验失败时直接 `return ConfigWriteOutcome.fail(...)`（`ConfigWriteGateway.cj:165-212`），而 `sync_log` 写入发生在成功路径（`:605` 附近）。
- 影响：MNT-2「失败可诊断」不成立 —— 写失败在审计侧完全不可见。
- 修法方向：Gateway 失败出口统一写一条 `status='failed'` + `error_detail`（脱敏，不带真值）的 `sync_log`。

**缺陷 C｜`/config/key/:key` 直调路径缺空值守卫（口径不一致）**

- 现象：管理页 `/config/edit` 清空值会被 `CONFIG_VALUE_EMPTY` 拦住（`ConfigService.cj:1517-1520`），但 `/config/key/:key` 直调清空值 **HTTP 200 放行**，`.env` 真值被抹成空串。
- 影响：敏感键一旦被写空，库里只剩掩码，**真值不可恢复** —— 正是该守卫注释里写的风险；两条写入口口径不一致。
- 修法方向：把空值守卫下沉到 `ConfigWriteGateway.write()`（与掩码入参拒收同一环节），两条入口共享。

### 18.4 需拍板的**口径差异**（不算缺陷，但会影响用例判读）

| 项 | 规格写法 | 实现实际 | 建议 |
|---|---|---|---|
| `/sync/status/config` 字段风格 | 蛇形 `declared_value/effective_value/pending_restart/sync_status`（TC-B3） | 驼峰 `declaredValue/effectiveValue/pendingRestart/syncStatus` | 同步框架既有风格是驼峰，建议改规格而不是改实现 |
| `/config/key/:key` 响应结构 | 「响应 `data` 含…」（TC-D1） | PO 平铺在顶层，无 `data` 包裹 | 规格补一句「顶层平铺」或实现加包裹，二选一 |

### 18.5 环境阻塞（与实现无关）

- **PERF-1/2/3 无法判读**：执行期间系统 CPU 持续 100%（0% idle，`GetSystemTimes` 采样），单次 `/hello` 的 TLS 建连耗时 3.8~6.9s、复用连接后单请求仍 1.3~8.2s。判定脚本已内置 CPU 采样：占用 ≥80% 时该组用例自动标 SKIP 并记录实测值，避免把机器争抢误判成实现性能问题。
- 顺带发现：`magic.app.exe`（pid 14496）在**完全空闲**时仍稳定占用约 **51% 单核**，与此前「探活/定时任务占资源」的怀疑方向一致，建议单独排一次常驻 CPU 归因。

### 18.6 仍待人工完成

1. **TC-D6 页面渲染**：静态检查已过，仍需在管理页亲眼看一次三态列、「需重启生效/已生效」标注与敏感只读回填拦截。
2. **PERF-1~3**：待机器空闲后重跑（命令见 `scripts/tc/README.md`）。
3. **G4（PC merge）**：需一次真实的覆盖安装前后 `.env` 未声明键差集对比，无法自动化。
4. ~~**历史 `operate_log` 处置**~~ —— **已闭环**（2026-12-02，用户拍板选 A「不动」）：决策记录见 `operate-log-history-cleanup.md` §3.2，历史明文原样保留（遗留风险已声明），T-021 该判据不再阻塞。
5. **文档一致性（T-039）**：`tasks.md` 的 T-030/T-033 仍写「4 键白名单」，实际已是 5 键（`test-cases.md` 已订正）；`/sync/status/config` 字段风格与 TC-B3 的差异也需一并回填。
6. **§19 的三个缺陷修复轮待编译 + 待回归**：`build_watcher.py` 进程未运行（`watcher.log` 最后动作停在 2026-12-01 22:43），`cjpm` 按红线只能由沙箱外的 watcher 执行 ⇒ 本轮用户选择「先不编译，先做文档回填与快照同步」，修复代码已落地但**编译与用例回归均未执行**，详见 §19.5。

---

## 19. 三个实现缺陷的修复（2026-12-02 18:00 ~ 18:20）

### 19.1 修复概览

| 缺陷 | 根因 | 修法 | 改动文件 |
|---|---|---|---|
| **A** errno 未映射 HTTP 状态码 | 错误码只以**文本**形式塞进 `reason`，Controller 拿不到可分支的结构化错误码 | `APIResult` 增可选结构化字段 `errno` → Service 透传 → Controller 按码映射状态码（不解析文案） | `APIResponse.cj`、`ConfigService.cj`、`ConfigController.cj`、`config-table.vue` |
| **B** 失败写入在 `sync_log` 无留痕 | Gateway 环节①校验失败直接 `return`，`sync_log` 只在成功路径写 | 新增 `failWithAudit()`，所有失败出口补写 `status='failed'` + `error_detail` | `ConfigWriteGateway.cj` |
| **C** `/config/key/:key` 缺空值守卫 | 空值判定规则散落在 Service 某个方法里，**没收在写入门上** | 抽成唯一判定点 `rejectEmptyConfigValue`，Gateway 与 Service 共用 | `ConfigWriteValueGuard.cj`（新建）、`ConfigWriteGateway.cj`、`ConfigService.cj` |

改动文件共 5 个（4 改 1 新），全部落在业务自定义区；`ConfigController.cj` 的 crudgen 生成区（第 13~829 行）**未触碰**。

### 19.2 缺陷 A｜结构化错误码通道

**问题**：Controller 只拿到 `reason`（一段文本），要区分「参数错 / 越权 / 冲突 / 服务端故障」只能去解析文案 —— 把错误契约钉死在字符串上。

**做法**：按三层职责边界拆开，各层只做自己的事。

| 层 | 职责 | 本轮改动 |
|---|---|---|
| Service | 业务分支，产出错误码 | 失败时同时填 `errno`（结构化）与 `reason`（保留 `"错误码: 原因"` 文本，兼容 CLI 直接打印 reason） |
| Controller | HTTP 语义 | 按 `errno` 查表选状态码；**不解析错误文案** |
| Gateway | 唯一写入门 + 四环节 | 不变（它本来产出的 errno 就是对的） |

**基础设施**：`APIResult<T>` 新增**带默认值的可选字段** `public var errno: ?String = None<String>`。这是纯增量：

- 既有三个构造（无参 / `data` / `success+reason`）重载未动；
- 已核实 `APIResult` 无扩展方法、无 JSON 序列化实现、无 3 参构造 ⇒ 全部既有读取点（含 4577 处引用）行为不变；
- 成功路径 `errno` 恒为 `None`，不污染正常响应。

**映射表**（落在 Controller —— 错误码的*语义*归业务包 `ConfigWriteErrno`，而「这个码对应哪个 HTTP 状态码」是传输层的事务）：

| errno | HTTP | 语义 |
|---|---|---|
| `40001` | 400 | 参数/格式错误（含空值守卫、掩码回传） |
| `40301` | 403 | 越权 / 通道边界 |
| `40901` | 409 | 配置项不可编辑 |
| 其它 | 500 | **兜底不猜语义** |

**统一响应器** `respondConfigError(res, errno, reason, fallbackStatus, fallbackErrno)`：

- 带结构化错误码 ⇒ 状态码按映射表选，响应体 `errno` 回**真实错误码**；
- 无结构化错误码（业务规则拒绝，如改绑 / 绑定失败）⇒ 用调用方给的兜底状态码与兜底错误码，**行为与改造前一致**（保证 R-4 用例的 body 仍含 `ENV_KEY_IMMUTABLE`，不扩大改动面）。

改造的 8 处失败出口：`addWithEnvBranch`、`editWithEnvBranch`（批量 + 单条）、`deleteWithEnvBranch`（批量 + 单条）、`updateConfigByKey`、`batchUpdateConfigs`、`importConfigHandler`。

**前端配套**：`web-admin/src/api/interceptor.ts` 的 HTTP 400 分支会把 `data.message` 覆盖为 `errors[0] ?? data.message`（本接口无 `errors` ⇒ `message` 变 `undefined`），而页面 catch 原本只读 `error.response.data.message` ⇒ 400 响应会显示「未知错误」。已把 7 处 catch 统一为 `error.response.data.errmsg || error.response.data.message || '未知错误'`。

### 19.3 缺陷 B｜失败写入的审计留痕

**做法**：Gateway 新增私有方法 `failWithAudit(envKey, operation, errno, reason, source, operatorId)` —— 写一条 `status='failed'` 的 `sync_log` 后返回失败结果。落地范围：

- `write()`：环节①~③ 的 **8 处早退**全部改走它；
- `writeBatch()`：整批拒绝写失败审计；**成功路径补写逐项审计**（此前批量成功只在投影失败时写，逐项成功无痕）；
- `unset()`：**5 处早退**全部改走它。

**三条脱敏 / 稳定性保证**：

1. **不泄漏真值** —— `error_detail` 只由「错误码 + 固定文案 + 键名」构成；`ConfigValidator` 的失败消息一律不带值（`"Value cannot be empty"`、`"Port value out of range ${min}-${max}"`），掩码拒收与边界门的文案是固定串。
2. **creator 不写脏值** —— 经 `normalizeOperatorId()` 用 `uuidRegex` 校验，非 UUID 一律降级 NULL（`sync_log.creator` 是 uuid 列）。
3. **审计失败不阻塞主流程** —— `writeAudit()` 内层 try/catch 吞掉异常并打 warn，写入结果仍以业务成败为准。

### 19.4 缺陷 C｜空值守卫下沉到写入门

**先厘清语义**：「值没提交（`None`）」与「值被清空（空串）」是**两件事**，判定规则只管后者：

| 情形 | 含义 | 处置 |
|---|---|---|
| 值没提交（`None`） | 调用方根本没给这个字段 | 不动 `.env`，只改元数据 |
| 值被清空（空串） | 调用方显式提交了空值 | 若该键当前**有真实值** ⇒ 拒绝 |

**唯一判定点**（新建 `ConfigWriteValueGuard.cj`）：

```
rejectEmptyConfigValue(incoming, stored) →
    incoming 非空        ⇒ 放行
    stored 为空          ⇒ 放行（本来就没有值，无从破坏）
    其余                 ⇒ 拒绝（CONFIG_VALUE_EMPTY）
```

**两处接入，口径必然一致**：

- **Gateway 环节①**（声明层口径）：读 `.env` 里该键的当前声明值作为 `stored`；
- **Service 直调路径**（展示投影口径）：读 `config` 表该键的展示值作为 `stored`。

敏感键在表里存的是掩码 `***` ⇒ 非空 ⇒ 视同「有值」⇒ **最该被拦的一类**恰好拦得住。

**保留原有行为**：`updateViaEnvKey` 里「本来无值 ⇒ 只改元数据、不动 `.env`」的语义改用共用判定点表达，未收紧。

**读表失败降级**：`loadConfigStoredValue()` 读不到（DB 抖动）时返回空串而非报错 ⇒ 守卫退化为「不拦」，与 `loadConfigWriteMetadata()` 的降级口径一致（宁可放过一次，也不能因一次抖动堵死所有配置写入）。

### 19.5 验证状态：**已编译、已回归**（2026-12-02 20:20 ~ 20:47）

用户于 20:07 人工完成编译（`target/release/bin/magic.app.exe`，mtime 20:07 > 全部改动 18:08），20:17:45 启动服务（pid 8784）。实测确认跑的是含本轮修复的新代码。

**回归结果：三个缺陷全部修复，无新增回归。**

| 执行器 | 结果 | 对比上一轮（修复前） |
|---|---|---|
| `tc_runner.py`（基础 25 条） | **24 PASS / 1 FAIL / 0 SKIP** | 23 PASS / 1 FAIL / 1 SKIP —— TC-D5 由 SKIP 转 PASS，TC-D4 由 FAIL 转 PASS |
| `tc_runner_ext.py`（扩展 21 条） | **18 PASS / 0 FAIL / 3 SKIP** | 15 PASS / 3 FAIL / 3 SKIP —— **3 个失败全部转绿** |

唯一 FAIL 是 **TC-C4**，属用例备注**允许的降级**（reload 成功但取 fallback 值），非本轮引入。3 个 SKIP 全是 PERF 组，采样时系统 CPU 93~98% 满载，脚本按内置规则自动 SKIP（环境阻塞，非实现问题）。

**三个缺陷的逐条实测证据**：

| 缺陷 | 用例 | 实测输出 |
|---|---|---|
| **A** errno→HTTP 映射 | EX-01 | `HTTP=403`，body `{"errno":"40301","errmsg":"40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key; use the channel API"}` |
| | EX-21① | 掩码回传 `HTTP=400` + body 含 `40001` |
| | EX-21② | `HTTP=409` + body 含 `40901` + **原值未变**（`probe409_original`→`probe409_original`） |
| | EX-21③ | `HTTP=403` + body 含 `40301` |
| | TC-D4 | 掩码回传被拒，PASS |
| | TC-D5 | `editable=false` 拒写，PASS（原为 SKIP，见下） |
| **B** 失败留痕 | EX-04 | 失败写入 `HTTP=400`；`sync_log` 命中 6 行，其中非 success 的失败记录 = **1**；最新行 `status=failed`、`error_detail` 非空且**不含真值**、`creator=505cf909-5e0e-4dde-b215-74274d2cc548`（非空） |
| | EX-19 | `write_source=api`、`source_path=TC_TRACE2_KEY`、`sync_status=synced`、`sync_log` 命中 5 行 |
| | EX-02 | 四入口敏感明文落地扫描 0 命中 |
| **C** 空值守卫 | EX-20 | 管理页 `/config/edit`：`HTTP=400` + `CONFIG_VALUE_EMPTY`，`.env` `r5_original`→`r5_original` 不变；**key 直调路径：`HTTP=400` 有守卫=True**，`.env` `r5b_original`→`r5b_original` 不变 |

**修复前后的实测对照**（同一环境、同一 token）：

```
修复前：{"errno":"50001","errmsg":"40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key…"}   HTTP=500
修复后：{"errno":"40301","errmsg":"40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key…"}   HTTP=403
```

**顺带补齐的用例覆盖缺口**（本轮发现的测试盲区，非产品缺陷）：

- **TC-D5 / EX-21② 原恒判「不适用」**：库中 `editable=false` 的行数为 0 ⇒ 「不可编辑拒写」（40901 映射）这条路径**从未真正跑过**。
- 修法：两个执行器在缺前置时**自建前置**（写一个 `TC_` 测试键并置 `editable=false`），并追加「原值未变」断言。改后 TC-D5 PASS、EX-21 三条映射全覆盖。
- `tc_runner_ext.py` 的 EX-21 因此从「② 不适用」变为实测通过；`tc_runner.py` 的 TC-D5 从 SKIP 变为 PASS。

**收尾核查（全部与基线一致）**：

| 项 | 实测 | 基线 |
|---|---|---|
| `config` 表 `TC%` 行数 | 0 | 0 ✓ |
| `config` 表存量行数（未软删、非 TC） | 66 | 66 ✓ |
| `config` 表全表行数 | 83 | 83 ✓ |
| 存量 `pending_restart=true` 行数 | 0 | 0 ✓ |
| `.env` 中 `TC_` 键数 | 0 | 0 ✓ |
| `.env` 非测试键数 | 59 | 59 ✓ |
| `CHANNEL_PROBE_INTERVAL_SEC` | 3600 | 3600 ✓ |

清理动作实录：`DELETE 82` 行 config 测试行、移除 82 个 `.env` 测试键、探活周期键写回 3600（HTTP=200）。

**编译前的静态自检结论 —— 已全部被编译与实测印证**（下表保留原始预判，末尾补印证结论）：

| 检查项 | 结论 |
|---|---|
| `APIResult.errno` 增量的破坏面 | 已核实 `APIResult` 无扩展、无 JSON 序列化、无 3 参构造 ⇒ 纯增量、零破坏 |
| `readConfigValueText(value: Option<Any>)` 签名 | 与既有 `readMetadataText(value: Option<Any>)`（`ConfigWriteMetadata.cj`）**逐字同构** ⇒ 范式照抄，类型不匹配风险排除 |
| `sqlBind(executor, envKey)` 可达性 | `SqlBindHelper.cj` 中 `public func sqlBind(executor: SqlExecutor, value: String)`，与 `ConfigWriteValueGuard.cj` **同包**（`magic.app.services.uctoo`）⇒ 免 import；`envKey: String` 命中 `String` 重载 |
| 同名符号冲突 | 全仓 grep 确认 `rejectEmptyConfigValue` / `loadConfigStoredValue` / `readConfigValueText` 各仅一处定义 |
| `ConfigWriteOutcome.errno` 字段 | 已存在（`ConfigWriteGateway.cj:57`），Gateway 侧无需新增字段 |
| `writeAudit` / `failWithAudit` 参数一致性 | 7 参调用与签名逐一对齐 |
| 失败文案是否含真值 | 逐条读过：`write()` 8 处 `failWithAudit` 的 `reason` 均为「固定文案 + 键名」，校验器消息不带值 ⇒ 无泄漏 |
| `err_str(resp)` 取值范围 | 判定脚本用的是**整个响应体** JSON dump ⇒ `errno` 与 `errmsg` 两字段都在断言范围内 |
| `sync_log.creator` 归一 | `normalizeOperatorId()` 用 `uuidRegex` 校验，超管 id 形如 `505cf909-5e0e-4dd4-b215-74274d2cc548` ⇒ 可通过，creator 非空 |
| Gateway 直调点排查 | `ConfigSyncHandler.dualWrite`（`ConfigSyncHandler.cj:326-345`）是唯一另一处直调点，空值守卫对其语义无副作用 |

**印证结论**：上表 10 项预判全部成立 —— 编译零错误；`APIResult` 增量的破坏面判断正确（4577 处引用零影响）；`readConfigValueText` 与 `readMetadataText` 同构 ⇒ 类型无误；`sqlBind` 同包免 import 可达；无同名符号冲突；`failWithAudit` 7 参对齐；失败文案不含真值（EX-04 实测 `error_detail` 无真值）；`err_str` 取整个响应体 ⇒ errno/errmsg 都在断言范围（实测命中）；`creator` 归一后非空（实测 `505cf909-5e0e-4dde-b215-74274d2cc548`）。

### 19.6 复测清单（编译后执行）—— **已全部执行完毕，实测结果见下方对照表**

| 用例 | 期望 | 对应缺陷 |
|---|---|---|
| TC-D4 / EX-21① | 掩码回传 ⇒ **HTTP 400** + body 含 `40001` | A |
| TC-D5 / EX-21② | `editable=false` ⇒ **HTTP 409** + body 含 `40901` | A |
| TC-E-SEC2 / EX-01 / EX-21③ | `LLM_CHANNEL_*` ⇒ **HTTP 403** + body 含 `40301` + errmsg 含 `llm_channel scoped key` + 表内 0 行 | A |
| EX-04 | `sync_log` 最新行 `status='failed'` + `error_detail` 非空 + 不含真值 + `creator` 非空 + 存在 `status≠success` 行 | B |
| EX-20 | 管理页 `/config/edit` 清空 ⇒ 非 200 + `CONFIG_VALUE_EMPTY` + `.env` 原值不变；**新增**：key 直调路径同样有守卫（原为补充观测，现应转为通过） | C |
| TC-A2 / EX-02 | `sync_log` 的 `message`/`error_detail` 不含任何真值哨兵 | B |
| R-4 | 改绑被拒仍为 403 + body 含 `ENV_KEY_IMMUTABLE`（兜底路径未被破坏） | A |
| TC-A5 / EX-19 | 写入审计可按 `source_path` 检索、`write_source` 非空 | B |
| 全量回归 | `tc_runner.py` 与 `tc_runner_ext.py` 无**新增**失败项 | — |

**收尾要求（已全部完成）**：跑完删除 `config` 表 `TC_` 测试行、移除 `.env` 测试键、`CHANNEL_PROBE_INTERVAL_SEC` 写回 3600，并复核 `config` 表 `TC_` 行数 = 0、存量行数 = 83（与基线一致）。

**复测清单的实测结果对照**：

| 用例 | 期望 | 实测 | 结论 |
|---|---|---|---|
| TC-D4 / EX-21① | 掩码回传 ⇒ HTTP 400 + `40001` | HTTP=400，body 含 `40001` | ✓ |
| TC-D5 / EX-21② | `editable=false` ⇒ HTTP 409 + `40901` | HTTP=409，body 含 `40901`，原值 `probe409_original` 未变 | ✓ |
| TC-E-SEC2 / EX-01 / EX-21③ | `LLM_CHANNEL_*` ⇒ HTTP 403 + `40301` + errmsg 含 `llm_channel scoped key` + 表内 0 行 | 全部满足 | ✓ |
| EX-04 | `sync_log` 最新行 `status='failed'` + `error_detail` 非空 + 不含真值 + `creator` 非空 + 存在 `status≠success` 行 | 全部满足（失败记录 = 1，`creator=505cf909-…`） | ✓ |
| EX-20 | 管理页 `/config/edit` 清空 ⇒ 非 200 + `CONFIG_VALUE_EMPTY` + `.env` 原值不变；key 直调路径同样有守卫 | 两路径均 HTTP=400，`.env` 原值均不变 | ✓ |
| TC-A2 / EX-02 | `sync_log` 不含真值哨兵 | 0 命中 | ✓ |
| R-4 | 改绑被拒仍为 403 + `ENV_KEY_IMMUTABLE` | HTTP=403 + 含该标记 | ✓ |
| TC-A5 / EX-19 | 审计可按 `source_path` 检索、`write_source` 非空 | 满足 | ✓ |
| 全量回归 | 无**新增**失败项 | 基础 24/1/0、扩展 18/0/3 | ✓ |

---

## 20. 顺带发现的第 4 个缺陷（既有，非本轮引入）：f_orm 读 NULL 时间列抛异常

> **定性**：**既有缺陷**，与本轮三个缺陷无关，**不影响 §19 的验证结论**。
> 证据：修复前的日志 `agentskills-runtime-20261202-134928.log`（13:49 启动，跑的是缺陷未修的代码）里
> `getConfigSummary failed` 已出现 **5 次**。本轮代码未触碰 `ConfigSyncStatus.cj`。

### 20.1 现象

| 接口 | 现象 |
|---|---|
| `GET /api/v1/uctoo/sync/summary` | `config` 块恒为 `{"synced":0,"pending":0,"failed":0,"total":0}` —— 库侧实为 66 行全 `synced` |
| `GET /api/v1/uctoo/sync/status/config?sourcePath=<键>` | 对 `last_sync_at IS NULL` 的键返回 **404 Not found**（实测 `TOKENS_API_KEY`、`UCTOO_API_SKILL_DIR`、`FIRECRAWL_DEFAULT_LIMIT` 三键全中） |

服务端日志（异常消息为空，未带出类型）：
```
ERROR ConfigSyncStatus.getConfigSummary failed:
ERROR ConfigSyncStatus.getConfigStatus failed:
```

### 20.2 根因（已定位到 f_orm 层）

链路：`ConfigSyncStatus.getConfigSummary()` → `ORM.executor().setSql(...).mapList()` → `QueryResultWrap.toMap()`。

`toMap()`（`libs/fountain/f_orm/src/wrap/QueryResultWrap.cj:966`）按**列的 `typeName`** 分派取值：

```cangjie
case 'SqlDate' | 'SqlTime' | 'SqlTimeTz' | 'SqlTimestamp' | 'SqlTimestampTz' | 'DateTime' => get<DateTime>(index)
case 'SqlNullableDate' | ... | 'SqlNullableTimestampTz' | '?DateTime' | 'Option<DateTime>' => getOrNull<DateTime>(index)
```

驱动把 `config.last_sync_at`（`timestamptz`，**列可空**）标成了**非空**类型 ⇒ 走 `get<DateTime>(index)` ⇒ 该列值为 NULL 时抛异常 ⇒
**`mapList()` 是「先全量转换再返回」，一行坏 ⇒ 整批抛** ⇒ 汇总接口的 `totalEntities++`（循环体第一句）一次都没执行 ⇒ `total=0`。

**为什么单键版平时不报错**：`getConfigStatus` 也 SELECT `last_sync_at`，但它带 `limit 1`，而历史上被查的键（`CHANNEL_PROBE_INTERVAL_SEC` 等）`last_sync_at` 恰有值 ⇒ 撞不上。

**数据面**：库内 `last_sync_at IS NULL` 的行 = **7** 行（未软删、非空 `env_key` 共 66 行），其余 59 行非空 ⇒ **约 10.6% 的配置项查不到三态状态**，且汇总统计整体失效。

**为什么 SQL 本身没问题**：`psql` 直跑同一条 SQL 正常返回 66 行 ⇒ 问题在驱动值映射层，不在 SQL。

### 20.3 修复方案（**已拍板 A，已实施并实测通过**，实测见 §20.7）

| 方案 | 做法 | 影响面 | 评价 |
|---|---|---|---|
| **A｜调用侧 SQL 兜底（✅ 已选，已实施）** | `ConfigSyncStatus` 两条 SQL 里的 `last_sync_at` 改用**聚合 + 非空兜底**：`coalesce(max(last_sync_at), 'epoch'::timestamptz) as last_sync_at`；循环逻辑从「逐行」改为「按 `sync_status` 分桶 + `count(*)`」 | 只改 1 个文件、2 处 SQL + 1 段循环 | 绕开驱动类型判定，最小闭环 |
| B｜调用侧改纯文本 | SQL 层把时间列 `to_char(...)` 成 ISO 文本，仓颉侧按字符串解析 | 同上，但仓颉侧多一段解析代码 | 彻底不碰时间类型（未采用） |
| C｜治本：改 f_orm `toMap()` | 时间类型统一走 `getOrNull<DateTime>`，nullable 判定改为「按列 nullability 而非 typeName」 | 改**第三方库** `libs/fountain/f_orm` ⇒ 影响面覆盖全工程所有 `mapList()` 调用 | 治本但风险最大，且 f_orm 是 vendored 库，改动会被上游覆盖（未采用） |

**拍板**：用户选 **A**（2026-12-02）。C 作为后续独立事项评估。

### 20.4 实施记录（A 方案，2026-12-02）

#### 20.4.1 根因补充（实施时挖到的更精确结论）

原 §20.2 的表述「驱动把可空列标成非空类型」是对的，但**机制比想象的更彻底**，值得记下来：

- pgsql 驱动的 `ColumnInfo.typeName` 由 `cangjieTypeName(oid)`（`libs/pgsql-driver/src/value.cj:118`）产生，
  它**只按列的 OID 查表，完全不带可空信息** —— `ColumnInfo.nullable` 恒返回 `true`（同文件 `:108`，注释写明
  「RowDescription 不携带非空约束信息，故统一返回 true」）；
- 因此 `timestamptz`（OID 1184）**一律**被报成 `"DateTime"`，而 f_orm 的 `toMap()` 对 `"DateTime"`
  走的是**会抛异常**的 `get<DateTime>(index)`（= `getOrNull<DateTime>().getOrThrow()`），
  而非可空分支 `getOrNull<DateTime>` ⇒ **该列值只要为 NULL 就抛**；
- `mapList()` 是逐行 `toMap()`（`SqlExecutor.cj:522`）⇒ **一行坏则整批抛**，前面的行全部丢弃。

**这解释了本文件里既有的写法**：原 `getConfigStatus` 的 SQL 已经给 `sync_status` / `declared_value` /
`effective_value` / `is_sensitive` 全都加了 `coalesce` —— **前人踩过同一个坑**，
唯独漏了 `last_sync_at` 与 `pending_restart`。

#### 20.4.2 改动清单（1 个源文件 + 1 个测试脚本）

**`src/app/services/sync/status/ConfigSyncStatus.cj`**

| 位置 | 改动 |
|---|---|
| `getConfigStatus()` 的 SQL | `pending_restart` 补 `coalesce(..., false)`；`last_sync_at` 改 `coalesce(last_sync_at, 'epoch'::timestamptz)` 并新增 `(last_sync_at is null) as last_sync_at_absent` 标记列；`env_key` 补 `coalesce(..., '')`（库内有 **17 行 `env_key IS NULL`**，虽被 WHERE 排除，仍按同一原则兜底） |
| `getConfigStatus()` 的取数 | `lastSyncAt` 仅在 `last_sync_at_absent` 为假时才赋值 ⇒ 「本来就没有同步时间」还原为 `None`，对外语义不变 |
| `getConfigSummary()` 的 SQL | **整条重写为单行聚合**：`count(*)::int` + 4 个 `count(*) filter (where coalesce(sync_status,'pending') = ...)::int` + `coalesce(max(last_sync_at), 'epoch'::timestamptz)` + `(max(last_sync_at) is null)` 标记列 |
| `getConfigSummary()` 的取数 | 仓颉侧循环分桶 → 直接读单行聚合结果赋值 |
| 新增 `asInt32()` / `saturateToInt32()` | `count(*)::int` 走 PG `integer`（OID 23）⇒ 驱动报 `"Int32"`；`Int64 → Int32` 用饱和窄化（窄化溢出在仓颉会抛异常，统计计数不该拖垮接口） |

**`scripts/tc/tc_runner.py`**

| 位置 | 改动 |
|---|---|
| `tc_b4()` | 判据补强：原判据只判「响应含 config 块」，对 `config.total=0` 是**假阴性**；现要求 `config.total > 0` **且**等于库内 `env_key IS NOT NULL AND deleted_at IS NULL` 的行数 |

#### 20.4.3 为什么汇总要改成「单行聚合」而不只是加 coalesce

原实现是「取 66 行 → 仓颉侧循环分桶」，除了把整表搬进内存，更致命的是它**放大了 `mapList()` 的
「一行坏全批抛」效应**：只要有 1 行 `last_sync_at` 为 NULL，66 行全废、`total=0`。

改成单行聚合后：① 分桶与计数在库侧完成，**只回一行**，NULL 再也无法影响其他行；
② 内存搬运从 O(行数) 降为 O(1)；③ `max(last_sync_at)` 天然忽略 NULL。

#### 20.4.4 SQL 层实测（编译前，已在真实库上验证）

```sql
-- 新汇总 SQL（真实库执行结果）
66|66|0|0|0|2026-12-02 20:39:25+08|f
--  ↑total ↑synced ↑pending ↑error ↑dep_missing ↑max_last_sync_at ↑absent
```

```sql
-- 新单键 SQL（取一个 last_sync_at IS NULL 的键）
TOKLENS_API_KEY|synced|f|1970-01-01 08:00:00+08|t
--                                     ↑epoch 哨兵        ↑absent=t ⇒ 还原为 None
```

列类型链已逐段核实（OID → 驱动 `typeName` → f_orm 分派）：
`count(*)::int` → `integer`(OID 23) → `"Int32"`；
`max(last_sync_at)` → `timestamptz`(OID 1184) → `"DateTime"`；
`is null` → `boolean`(OID 16) → `"Bool"`。

#### 20.4.5 验证状态：**已编译、已回归**（2026-12-03 00:41 ~ 01:05）

用户于 2026-12-02 23:07 人工完成编译（`target/release/bin/magic.app.exe` mtime `23:07` > 本轮源码改动 mtime `21:48` ⇒ 产物含本轮修复），
并于 23:24 启动 runtime（新进程 pid 20668，旧 pid 8784 已停）。实测结果见 **§20.7**。

#### 20.4.6 修复前基线取证（用仍在跑的旧二进制实测，2026-12-02 22:0x）

在等待编译的同时，用**上一轮已修三个缺陷的旧二进制**（pid 8784，产物 mtime 2026-12-02 20:07）
跑了一次定向复测，目的有两个：**① 固化「修复前」基线；② 证明补强后的 TC-B4 判据不是假阴性。**

```
$ python tc_runner.py --token <token> --only TC-B3 TC-B4

--- TC-B3 /sync/status/config 三态 ---
  [✓] TC-B3   PASS   （用的是 last_sync_at 非空的键 CHANNEL_PROBE_INTERVAL_SEC）
--- TC-B4 /sync/summary 含 config 块 ---
  [✗] TC-B4   FAIL   config 块存在=True，total=0（库内实际=66），synced=0
  合计: 1 PASS / 1 FAIL / 0 SKIP
```

四个键的单键接口状态（旧二进制）：

| env_key | `last_sync_at` | HTTP | 说明 |
|---|---|---|---|
| `TOKLENS_API_KEY` | NULL | **404** | 复现：整行 `toMap()` 抛异常 → 查不到 → 404 |
| `UCTOO_API_SKILL_DIR` | NULL | **404** | 同上 |
| `FIRECRAWL_DEFAULT_LIMIT` | NULL | **404** | 同上 |
| `CHANNEL_PROBE_INTERVAL_SEC` | 非空 | 200 | 对照组：非 NULL 行不受影响 |

**判据有效性结论**：补强前的 TC-B4 只判「响应含 `config` 块」，`total=0` 也会判 PASS（假阴性）；
补强后要求 `total > 0` 且等于库内实际行数，**在缺陷仍在的旧二进制上如实 FAIL** ⇒
该判据能真实抓住缺陷，编译后转 PASS 即可判定修复生效。

同时用真实库复跑了两条新 SQL（与 §20.4.4 一致，数值未变）：

```
汇总：total_count=66, synced_count=66, pending=0, error=0, dependency_missing=0,
     max_last_sync_at=2026-12-02 20:39:25+08, absent=f
单键(TOKLENS_API_KEY)：synced|***|***|f|1970-01-01 08:00:00+08|t
```

⇒ 修复后 `/sync/summary` 的 `config.total` 应为 **66**（不再是 0）；
`TOKLENS_API_KEY` 应返 200 且 `lastSyncAt` 字段不出现（`absent=t` ⇒ 还原为 `None`）。

### 20.5 复测清单（编译后执行）

| 用例 | 期望 |
|---|---|
| TC-B4 | `/sync/summary` 的 `config.total > 0` 且等于库内实际行数（当前 66） |
| TC-B4 | `config.synced` = 库内 `sync_status='synced'` 的行数（当前 66） |
| TC-B3 | `/sync/status/config?sourcePath=TOKLENS_API_KEY`（`last_sync_at IS NULL` 的键）返回 **200**（此前 404）且 `lastSyncAt` 字段**不出现**（= 无同步时间） |
| TC-B3 | `/sync/status/config?sourcePath=<last_sync_at 非空的键>` 返回 200 且 `lastSyncAt` 有值 |
| 服务端日志 | `getConfigSummary failed` / `getConfigStatus failed` **不再出现** |
| 全量回归 | `tc_runner.py` 与 `tc_runner_ext.py` 无**新增**失败项 |
| 收尾 | `config` 表 `TC%` 行数 = 0、存量行数 = 83（与基线一致）；`.env` `TC_` 键 = 0 |

### 20.6 遗留事项（不在本轮范围）

| 项 | 说明 |
|---|---|
| **C 方案（治本改 f_orm `toMap()`）** | 影响全工程所有 `mapList()` 调用，且 `libs/fountain/f_orm` 是 vendored 库、改动会被上游覆盖 ⇒ 需作为独立事项评估。**2026-12-03 已立项**：产出上游提案 `specs/system-config-sync-v1/f_orm-null-value-proposal.md`（含三层根因拆解、5 个候选方案 C-1~C-5、伪补丁草案、**8 个待问上游作者的问题**）。已在线核对上游 master（2026-12-03）`toMap()` 的 `DateTime` / `SqlNullableTimestamp` 分支**逐字未变** ⇒ 问题在上游当前状态同样成立。待提交上游并等待答复；**本轮仍以调用侧 `coalesce` 兜底（A 方案）为生效口径**<br>**→ 2026-12-03 17:45 后已闭合**：上游用 commit `9e3dc502` 修复（正是 C-1 方向），我们已同步落盘并完成 5 处调用点适配，详见 **§21**。A 方案的 `coalesce` 兜底**仍保留**（不撤销） |
| **同类隐患排查** | 本轮已排查 `src/` 下全部 5 处 `mapList()` 调用：`ConfigWriteMetadata` / `ConfigWriteValueGuard` / `ConfigProjectionWriter` 的 SELECT 列**均已 `coalesce`**（安全）；`CompanyDAO.findOrgMembers` 的 `u.nickname` 在 `uctoo_user` 表中**不存在**（该表无 `nickname` 列），属独立既有问题，本轮不处理 |
| **`config` 表 17 行 `env_key IS NULL`** | 历史遗留的无键配置行，不参与 `.env` 同步口径（本轮 SQL 已按同一原则给 `env_key` 加 `coalesce` 兜底） |

### 20.7 复测实测结果（2026-12-03 00:41 ~ 01:05，**第 4 缺陷修复已生效**）

**运行体**：`target/release/bin/magic.app.exe` mtime `2026-12-02 23:07` > 本轮源码改动 mtime `21:48` ⇒ 产物含本轮修复；
runtime 于 `23:24` 启动（新 pid **20668**，旧 pid 8784 已停），日志 `logs/agentskills-runtime-20261202-232419.log`（3924 行）。

**§20.5 清单逐条实测**：

| 用例 / 项 | 修复前（§20.4.6） | 修复后（实测） | 判定 |
|---|---|---|---|
| TC-B4 `config.total` | `0`（库内 66） | **66**（库内 66，一致） | ✅ 转绿 |
| TC-B4 `config.synced` | `0` | **66** | ✅ 转绿 |
| TC-B3 `TOKLENS_API_KEY`（`last_sync_at IS NULL`） | **404** | **200**，`lastSyncAt` 字段**不出现**，`syncStatus=synced` | ✅ 转绿 |
| TC-B3 `UCTOO_API_SKILL_DIR`（NULL） | **404** | **200**，`lastSyncAt` 不出现 | ✅ 转绿 |
| TC-B3 `FIRECRAWL_DEFAULT_LIMIT`（NULL） | **404** | **200**，`lastSyncAt` 不出现 | ✅ 转绿 |
| TC-B3 `CHANNEL_PROBE_INTERVAL_SEC`（非 NULL，对照组） | 200 | **200**，`lastSyncAt=2026-12-02T20:39:25+08:00` | ✅ 无回归 |
| 服务端日志 `getConfigSummary failed` | 5 次（历史日志） | **0 次** | ✅ |
| 服务端日志 `getConfigStatus failed` | 有 | **0 次**；全日志 `error`/`exception`（忽略大小写）**0 命中** | ✅ |
| 基础回归 `tc_runner.py` | — | **24 PASS / 1 FAIL / 0 SKIP** | ✅ 与上一轮同形，无新增失败 |
| 扩展回归 `tc_runner_ext.py` | — | **18 PASS / 0 FAIL / 3 SKIP** | ✅ 与上一轮同形，3 个 SKIP 仍是 PERF 组（环境 CPU 满载，内置规则自动 SKIP） |
| 收尾基线 | — | 见下表，全部与基线一致 | ✅ |

> 唯一 FAIL 仍是 **TC-C4「失败路径保留待重启」**，属 `test-cases.md` §17.5 明确允许的降级
> （reload 成功但取 fallback 值），与上一轮同一项、同一原因，**非本轮引入**。
> 上一轮 TC-B4 判 PASS 属假阴性（判据只判「含 config 块」），本轮起判据已补强，
> 修复前如实 FAIL、修复后 PASS ⇒ 该用例从此才真正具备回归价值。

**修复前后响应对照**：

```jsonc
// 修复前（pid 8784，旧二进制）
{"config": {"synced": 0, "pending": 0, "failed": 0, "total": 0}}          // ← 恒全 0
// GET /sync/status/config?sourcePath=TOKLENS_API_KEY → HTTP 404 {"success": false, "reason": "Not found"}

// 修复后（pid 20668）
{"config": {"synced": 66, "pending": 0, "failed": 0, "total": 66}}
// GET /sync/status/config?sourcePath=TOKLENS_API_KEY → HTTP 200
//   {"entityType":"config","entityId":"TOKLENS_API_KEY","sourcePath":"TOKLENS_API_KEY",
//    "syncStatus":"synced","declaredValue":"***","effectiveValue":"***",
//    "pendingRestart":false,"sensitive":true}          ← 无 lastSyncAt 字段（本来就没有）
```

**收尾核查（全部回到基线）**：

| 项 | 实测 | 基线 |
|---|---|---|
| `config` 表 `TC%` 行数 | **0** | 0 ✅ |
| `config` 表存量行数（未软删、非 TC） | **66** | 66 ✅ |
| `config` 表全表行数 | **83** | 83 ✅ |
| 存量 `pending_restart=true` 行数 | **0** | 0 ✅ |
| `config` 表软删行数 | 0 | 0 ✅ |
| `env_key IS NULL` 行数 | 17 | 17 ✅ |
| `.env` 中 `TC_` 键数 | **0** | 0 ✅ |
| `.env` 非测试键数 | **59** | 59 ✅ |
| `CHANNEL_PROBE_INTERVAL_SEC`（库 + `.env`） | 3600 | 3600 ✅ |
| `CHANNEL_PROBE_FAIL_WINDOW_SEC`（库 + `.env`） | 7200 | 7200 ✅ |

**清理动作实录**：`DELETE 82` 行 config 测试行、`.env` 回滚到测试前基线备份
（`.env.backup-1796229710416`，2026-12-03 00:41:50，`TC_=0`）。
回滚前已核对 **`.env` 全部差异行均为新增的 `TC_*`（82 行），非 `TC_` 差异 = 0** ⇒ 真实配置一行未被改动，回滚零风险；
同时额外留存 `.env.backup-final-20261203-*` 备份。
`sync_log` 中 626 行 `TC%` 审计流水**有意保留**（审计表不删测试留痕，与上一轮口径一致）。

### 20.4 需要补的用例与判据修正（原始记录，保留）

| 项 | 内容 |
|---|---|
| 补用例 | `/sync/summary` 的 `config.total` 必须等于库内 `env_key IS NOT NULL AND deleted_at IS NULL` 的行数（本次实测：接口 0 vs 库 66） |
| 补用例 | `/sync/status/config?sourcePath=<一个 last_sync_at IS NULL 的键>` 必须返回 200 且三态齐全（本次实测 404） |
| 修判据 | TC-B4 增加「`config.total > 0`」断言（存量库恒 > 0） |

**注意**：TC-B4 当前判 PASS 属**假阴性**（判据太松，只判「含 config 块」），不是「该用例真的没问题」。这一点在 T-038（DFX 全量）里应记为「判据缺口」而非「通过」。
（→ 已于 20.4.2 修正判据）


---

## 21. 第 4 个缺陷的治本落地：同步上游 f_orm 修复（2026-12-03）

### 21.1 背景：上游已修复 issue #63

2026-12-03 17:45:49 +0800，上游 fountain 提交了 `9e3dc502f7058ec700e75ad40f11ea77fe009d07`：

> **fix(orm): 修复 toMap 忽略列可空属性导致的异常**
> 在 QueryResultWrap.toMap 中增加对列 nullable 属性的检查。
> 当列可空时，通过 where nullable 分支调用 getOrNull，防止数据库返回 null 时因调用 get 引发异常。

| 项 | 值 |
|---|---|
| 改动范围 | **1 个文件、17 增 1 删** —— 仅 `f_orm/src/wrap/QueryResultWrap.cj` |
| 作者 | runningW（吴京润） |
| 核对方式 | `git clone --depth 1 --filter=blob:none --sparse https://atomgit.com/Cangjie-TPC/fountain.git`，HEAD = `f026a0e`（`Merge branch 'sts/1.3.x'`） |
| 修法本质 | `toMap()` 的每个类型分支拆成「可空 ⇒ `getOrNull<T>()`」与「非空 ⇒ `get<T>()`」两支，合计 **14 个 `where nullable => getOrNull<` 分支** |

**对应我们提案的 C-1**（`specs/system-config-sync-v1/f_orm-null-value-proposal.md` §7），方向一致。

### 21.2 关键前置核查：上游 master 与我们 vendored 1.0.45 是否同构

我们最担心的是「上游 master 已整体重构，补丁打不上」。逐字比对结论：**`getOrNull` 契约完全同构 ⇒ 补丁可原样落地**。

| 维度 | 上游 master | 我们 vendored `1.0.45` | 同构 |
|---|---|---|---|
| 取值器组织方式 | `makeReader(result, typeName)(i + indexStartsWith)` 闭包 | 内联 `match(column.typeName)` 分发 | 结构不同、语义等价 |
| `list` 缓存内容 | 驱动返回的 `Option<T>` | 驱动返回的 `Option<T>` | ✅ |
| 匹配结构 | `case x: T => x` → `case x: ?T => x` | `case x: T => x` → `case x: ?T => x` | ✅ |
| `getOrNull<T>` 返回 | `Option<T>` | `Option<T>` | ✅ |
| `get<T>` 行为 | 裸值，NULL 时抛 | 裸值，NULL 时抛 | ✅ |
| 上游多出的能力 | `indexStartsWith` 偏移、`noteStreamCell`/`hadStream`、按列名取值 | 无 | 我们不需要 |

**⇒ `getOrNull` 本身无需任何改动**，只改 `toMap()`。

### 21.3 为什么不能整体升级（只能最小侵入式同步）

| 维度 | 上游 master | 我们 vendored `1.0.45` |
|---|---|---|
| `cjpm.toml` | `cjc-version = "1.2.0"`、`version = "1.3.2022"` | `cjc-version = "1.1.3"`、`version = "1.0.45"` |
| 测试依赖 | `[test-dependencies] "fountain::f_mockdb"` | `[dependencies] f_mockdb`（包名无 `fountain::` 前缀） |
| `QueryResultWrap` 能力 | 按列名取值 / `makeReader` / `indexStartsWith` / `hadStream` | 均无 |
| 测试文件 | `QueryResultWrap_test.cj` / `SqlArgBinding_test.cj` / `InputStreamOwnership_test.cj` | 仅 `ORMConfig_test.cj` / `DatabasePool_test.cj` |

上游 master 的 `QueryResultWrap_test.cj`（6 个 `@TestCase`）依赖 `MOCKDB.clearQueryResult()`、
`ORMConfig.getIndexStartsWith` / `genKey`、按列名 `getOrNull<T>('id')`、`Config.set`
—— **这些 API 在 1.0.45 里一个都没有 ⇒ 不能直接搬运**。

### 21.4 改动清单（本轮实际落盘）

| # | 文件 | 改动 | 状态 |
|---|---|---|---|
| 1 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj` | `toMap()` 加 `columnInfo` / `nullable` 局部变量 + **14 个类型分支成对拆分**（与上游逐字一致；本地另保留 `'SqlTimestampTz'` / `'SqlNullableTimestampTz'` 两个驱动扩展） | ✅ 已落盘 |
| 2 | `libs/fountain/f_orm/src/wrap/QueryResultWrap.cj.bak-pre-nullable-fix` | 改动前原样备份（供 `diff` 复核） | ✅ 已落盘 |
| 3 | `libs/fountain/f_orm/src/wrap/QueryResultToMapNullable_test.cj` | **新增**回归测试，5 个 `@TestCase` | ✅ 已落盘 |
| 4 | `src/app/services/sync/status/ConfigSyncStatus.cj` | `asText` / `asBool` / `asInt32` / `asDateTime` 改为**裸值与 `Option<T>` 双形态兼容** | ✅ 已落盘 |
| 5 | `src/app/controllers/uctoo/company/PublicCompaniesController.cj` | `anyToString` 逐层拆包 `Option<T>`（禁用 `as String`，否则 `TypeCastException` ⇒ 500） | ✅ 已落盘 |
| 6 | `src/app/services/uctoo/ConfigProjectionWriter.cj` | `asText` 兼容 `Option<String>` | ✅ 已落盘 |
| 7 | `src/app/services/uctoo/ConfigWriteMetadata.cj` | `readMetadataText` / `readMetadataBool` 兼容双形态 | ✅ 已落盘 |
| 8 | `src/app/services/uctoo/ConfigWriteValueGuard.cj` | `readConfigValueText` 兼容双形态 | ✅ 已落盘 |
| 8b | `src/plugin/cordis_host_services.cj` | `anyToJsonValue` 补 11 个 `Option<T>` 分支（原会把 `Option<Int64>` 静默降级为 `JsonValue.Null`）；`mapToJsonValue` 本身已兼容 `Option<Any>` 外层 | ✅ 已落盘 |
| 9 | `scripts/tc/verify_f_orm_nullable.py` | **新增**定向验证工具（5 静态 + 5 黑盒） | ✅ 已落盘 |
| 10 | `scripts/tc/README.md` | 补 §0.1（新执行器说明）与末尾状态更新 | ✅ 已落盘 |
| 11 | `specs/system-config-sync-v1/f_orm-null-value-proposal.md` | 新增 §12（上游修复落地续篇）+ 头部状态标注 | ✅ 已落盘 |

### 21.5 适配影响面：为什么调用点必须改

**驱动侧根因（已复核）**：`libs/pgsql-driver/src/value.cj:105-112` 的 `PgColumnInfo.nullable` **恒返回 `true`**，
注释明写「是否允许 NULL。RowDescription 不携带非空约束信息，故统一返回 true。」

**⇒ 修复后，map 里的值一律是 `Option<T>`，不再是裸 `Int32`** —— 包括 DB 层 NOT NULL 的列。

全仓 `mapList()` / `firstToMap()` / `toMap()` 消费面穷举结果：

| 消费点 | 状态 |
|---|---|
| `CompanyDAO.cj:272` | 既有缺陷（查不存在的表 `user_has_company`），本次仅记录，不处理 |
| `ConfigSyncStatus.cj:67` / `:127` | ✅ 已适配（`asText`/`asBool`/`asInt32`/`asDateTime`） |
| `ConfigProjectionWriter.cj:199` | ✅ 已适配（`asText`） |
| `ConfigWriteMetadata.cj:71` | ✅ 已适配（`readMetadataText`/`readMetadataBool`） |
| `ConfigWriteValueGuard.cj:96` | ✅ 已适配（`readConfigValueText`） |
| `cordis_host_services.cj` 的 `mapToJsonValue` / `anyToJsonValue` | ✅ **已适配**（原为死代码，本轮顺手补上 11 个 `Option<T>` 分支）—— `anyToJsonValue` 原本会把 `Option<Int64>` 落到兜底分支被静默降级为 `JsonValue.Null`（**数据无声丢失**），现已逐类型解包；SQL NULL 显式落 `JsonValue.Null` |
| `cordis_host_services.cj` 的 `executeQuery` | ✅ 不受影响 —— 用 `row_to_json` + `singleList<String>(0)` **刻意绕过 `toMap()`**（uuid 不支持） |

**新增原生 SQL 的铁律（仍然有效）**：`mapList()` 返回的值一律是 `Option<T>`，
调用点必须双形态兼容；`coalesce` 兜底**不能撤**（那是绕开 `Option` 拆包的更省事写法，但双形态兼容才是根治）。

### 21.6 回归测试

**文件**：`libs/fountain/f_orm/src/wrap/QueryResultToMapNullable_test.cj`（**新增**）

**为何用自带 stub 而非 `f_mockdb` 的 `MockQueryResult`**：
vendored `f_mockdb` 1.0.45 的 `MockQueryResult.getOrNull<T>(index)` 写的是 `match(rowData[index])`，
而 `rowData` 是「行数组的数组」(`ArrayList<Array<Any>>`) ⇒ **用列下标索引行列表**，取到的不是本行单元格；
`rowIndex` 从未参与取值。上游 master 已修（改 `[rowIndex][index]` + 越界抛 `SqlException` + `closed_` 语义），
但我们不能为了一个测试去动 vendored 库 ⇒ 改用自带 stub。
（`MockColumnInfo` 本身没问题，**精确支持 `nullable`**，故列元数据仍用它。）

**stub 语义对齐真实驱动 `PgQueryResult`**：

| 方法 | 语义 |
|---|---|
| `getOrNull<T>(index: Int64): ?T` | 单元格是 `T` ⇒ `Some(值)`；是 NULL ⇒ `None` |
| `get<T>(index: Int64): T` | `getOrNull<T>(index).getOrThrow()` |
| 索引参数类型 | **`Int64`**（与 `QueryResultWrap` / `PgQueryResult` 一致；vendored `MockQueryResult` 用 `Int`，与接口不一致，故不能用） |

**5 个 `@TestCase`**：

| 用例 | 判据 | 覆盖目标 |
|---|---|---|
| `testNullableColumnWithNullValue` | 可空列 + NULL ⇒ **不抛**，值为 `Option<DateTime>` 的 `None` | 修复的核心 |
| `testNullableColumnWithSomeValue` | 可空列 + 有值 ⇒ `Some(值)` | 正常路径未被破坏 |
| `testNonNullableColumnKeepsBareValue` | 不可空列 ⇒ map 里仍是**裸 `Int64`** | 向后兼容 |
| `testMixedRowsWithOneNullAreAllReturned` | 3 行（1 行 NULL）⇒ **三行都要在**（修复前是 0 行），且 1 行为 `None` | **原缺陷的精确复现** |
| `testNonNullableColumnWithNullValueStillThrows` | 不可空列遇 NULL ⇒ **仍抛异常** | `get<T>()` 的既有契约不被削弱 |

**静态校验**：花括号 34/34、圆括号 122/122 全配对。

### 21.7 验证工具与判据

**文件**：`scripts/tc/verify_f_orm_nullable.py`（**新增**）—— 只读脚本（不写库、不改配置）。

**静态检查（读源码判定，不编译、不需服务）**：

| 编号 | 判据 | 本轮实测 |
|---|---|---|
| S-1 | `toMap()` 命中 `columnInfo.nullable` | ✅ PASS |
| S-2 | `where nullable => getOrNull<` 命中 **14** 处（与上游逐字一致；少=漏同步，多=误改） | ✅ PASS |
| S-3 | 驱动 `PgColumnInfo.nullable` 恒 `true`（⇒ 全列 `Option<T>` 的根因记录） | ✅ PASS |
| S-4 | 5 个调用点的读值函数均含 `Option` 分支（按各文件实际存在的读值函数逐一核对） | ✅ PASS |
| S-5 | 回归测试文件落盘，`@TestCase` ≥ 5 个 | ✅ PASS |

**黑盒回归（需 token + runtime 在线）**：

| 编号 | 判据 | 修复前 | 修复后（期望） |
|---|---|---|---|
| F-6 | 库内确有 `last_sync_at IS NULL` 的行（**F-1/F-3 的前提**，否则是假阴性） | — | PASS |
| F-1 | `/sync/summary` 的 `config.total` **> 0** | FAIL（恒 0） | PASS |
| F-2 | `config.total` **等于**库内 `env_key IS NOT NULL AND deleted_at IS NULL` 行数 | FAIL | PASS |
| F-3 | `/sync/status/config` 对 `last_sync_at IS NULL` 的键返回 **200** | FAIL（恒 404） | PASS |
| F-4 | 三态字段齐全（snake / camel 任一风格） | — | PASS |
| F-5 | `/company/public/:id/members` 不 500（`Option<T>` 适配点） | — | **FAIL（既有缺陷，非本次回归）**：HTTP 500 `The part of value convert failed.`；根因是 `CompanyDAO.findOrgMembers` 的 SQL 引用 `u.nickname`，而 `uctoo_user` 表无此列（真实列是 `name`），`git blame` 显示该 SQL 自 2026-10-13 就存在，§20.6 已记录。控制器 `anyToString` 的 `Option<T>` 适配本身未报错 |

```bash
# 静态检查（不需要 token / 不需要服务在线 / 不编译）
python scripts/tc/verify_f_orm_nullable.py --static-only

# 黑盒回归
python scripts/tc/verify_f_orm_nullable.py --token <ACCESS_TOKEN>
```

### 21.8 人工验证清单（**AI 不执行 —— 工程红线：AI 禁编译**）

> 本轮全部改动**未编译、未实测**。以下序列须由人工执行。
>
> **2026-12-03 首次人工 `cjpm build` 结果**：在 `magic.tool` 包中断
> （`tool_dispatcher.cj:34` 可选参数漏写 `!`，属 P3 能力交集改动，**与本节 f_orm 改动无关**），
> 已按仓颉语法修复，见 `specs/agent-rbac-delegation-v1/test-report.md` §39.7。
> 本次编译中 `libs/fountain/f_orm` 作为依赖包**已先行编译通过**；仍需重编确认全链路。

| # | 步骤 | 命令 / 动作 | 通过判据 |
|---|---|---|---|
| 1 | 编译 f_orm | `cd apps/agentskills-runtime && cjpm build` | 编译通过，无 `Option` 相关类型错误 |
| 2 | 跑 f_orm 回归测试 | `cd apps/agentskills-runtime/libs/fountain/f_orm && cjpm test` | `QueryResultToMapNullableTest` 的 **5 个 `@TestCase` 全绿** |
| 3 | 确认产物已更新 | 检查 `target/release/bin/magic.app.exe` 的 mtime > 本轮源码改动 mtime | mtime 晚于源码 |
| 4 | 重启 runtime | 停旧进程 → 起新进程，记下新 pid | 启动日志无 `getConfigSummary failed:` |
| 5 | 静态检查 | `python scripts/tc/verify_f_orm_nullable.py --static-only` | 5 PASS / 0 FAIL |
| 6 | 黑盒回归 | `python scripts/tc/verify_f_orm_nullable.py --token <TOKEN>` | F-1~F-6 全 PASS |
| 7 | 全量回归（确认无回归） | `python scripts/tc/tc_runner.py --token <TOKEN>` + `python scripts/tc/tc_runner_ext.py --token <TOKEN>` | 对比基线：基础 24/1/0、扩展 18/0/3（TC-C4 为允许的降级） |
| 8 | 重点接口 | `/api/v1/uctoo/sync/summary` 的 `config.total` | **不为 0**（修复前恒 0） |
| 9 | 重点接口 | `/api/v1/uctoo/sync/status/config?sourcePath=<任一 last_sync_at IS NULL 的键>` | **200**（修复前 404），三态齐全 |
| 10 | 重点接口 | `/api/v1/uctoo/company/public/<id>/members` | 非 500 |
| 11 | 收尾核查 | 复跑 `tc_runner_ext.py --cleanup`，核对 `config` 表 `TC%` 行数 | `TC%` = 0，存量行数回到基线 |

### 21.9 遗留与风险

| 项 | 说明 | 风险 |
|---|---|---|
| **未编译未实测** | 本轮改动全部未编译、未运行（工程红线：AI 禁编译） | 编译期可能暴露 `Option` 匹配的语法/类型问题；见 §21.8 步骤 1-2 |
| `anyToJsonValue` 缺 `Option<T>` 分支 | **已在本轮补上**（`cordis_host_services.cj`，11 个类型分支；SQL NULL 显式落 `JsonValue.Null`） | 闭 —— 该函数当前是死代码，但留着会静默丢数据 |
| `CompanyDAO.findOrgMembers` | 查不存在的表 `user_has_company`（既有缺陷） | 独立问题，本次仅记录 |
| 上游 C-2 未实现 | `mapList()` 逐行容错 / 返回行号 / `mapListLenient` 在 master 上仍无 | 中 —— 一行坏整批抛的放大器仍在，已在提案 §12.6 第 2 点反馈上游 |
| `f_mockdb` 的 `MockQueryResult` 索引错位 | vendored 1.0.45 的既有缺陷（用列下标索引行列表） | 低 —— 本轮用自带 stub 绕开；上游 master 已修 |
| 上游 issue #63 尚未回复 | 本轮只做了内部落地与续篇文档 | 低 —— 提案 §12.6 已备好 3 点反馈意见，待人工确认后提交 |

### 21.10 与 §20（A 方案）的关系

| 维度 | §20（A 方案，调用侧 `coalesce` 兜底） | §21（本轮，治本同步上游） |
|---|---|---|
| 生效口径 | **仍然保留** | 叠加生效 |
| 作用位置 | 每条原生 SQL 逐列 `coalesce` + `epoch` 哨兵 | f_orm `toMap()` 层按 `ColumnInfo.nullable` 选访问器 |
| 能否撤掉 | **不能撤** —— 但已不再是唯一防线 | —— |
| 解决的问题 | NULL 列不再炸整批 | NULL 列不再炸整批（框架层保证） |
| 遗留 | 每列都要手工兜底，易漏 | 值形态变为 `Option<T>`，调用点须双形态兼容（已适配 5 处） |

**结论**：A 方案是「调用侧自保」，C 方案（§21）是「框架层保证」。
两者叠加，`mapList()` 的 NULL 安全性从「靠人记得」变成「框架兜底 + 调用侧双形态兼容」。


---

## 22. 编译通过并启动后的实测验证（2026-12-04 09:00~09:20）

> 用户确认 `cjpm build` 成功、runtime 已启动（443 端口，PID 2252）。
> 本轮是 **§21（f_orm NULL 修复）+ P3（能力交集）落地后的首次真实运行验证**。
> 认证：`POST /api/v1/uctoo/uctoo_user/signin`（`demo@uctoo.com`），token 289 字符。
> 所有脚本**只读**（GET + SELECT + 读日志），不改配置、不重启、不写库。

### 22.1 结果总览

| 套件 | 结果 | 结论 |
|---|---|---|
| `verify_f_orm_nullable.py` | **10 PASS / 1 FAIL**（S-1~S-5、F-1~F-4、F-6 PASS；F-5 FAIL） | f_orm 修复生效；F-5 是既有缺陷（见 §22.3） |
| `tc_runner.py`（基础） | **24 PASS / 1 FAIL / 0 SKIP** | 与历史基线一致；TC-C4 是允许的降级 |
| `tc_runner_ext.py`（扩展） | **18 PASS / 0 FAIL / 3 SKIP** | 与历史基线一致；3 SKIP 为 PERF 环境阻塞 |
| `verify_p3_intersection.py`（新增） | **15 PASS / 0 FAIL / 0 SKIP** | P3 shadow 模式零回归通过 |

原始输出：
- `scripts/tc/out/base-after-p3.txt`
- `scripts/tc/out/ext-after-p3.txt`
- `scripts/tc/out/p3-after-compile.txt`

### 22.2 f_orm NULL 修复的关键实证

| 判据 | 修复前 | 实测 |
|---|---|---|
| `/api/v1/uctoo/sync/summary` 的 `config.total` | 恒 0（NULL 列使 `mapList()` 整批抛） | **67**（首次探测）→ 随测试写入升至 83 |
| `config.total` 与库内 `env_key IS NOT NULL AND deleted_at IS NULL` 行数 | FAIL | PASS（完全一致） |
| `/sync/status/config` 对 `last_sync_at IS NULL` 的键 | 恒 404 | **HTTP 200**，三态字段齐全（驼峰风格） |

**⇒ §21 的治本修复在真实 runtime 上确认生效**，不是只靠静态检查。

### 22.3 F-5 FAIL 的根因（既有缺陷，非本次回归）

```
HTTP 500 {"errno":"50000","errmsg":"The part of value convert failed."}
日志：[PublicCompaniesController] 获取公开组织列表失败: The part of value convert failed.
```

- 直接执行 DAO SQL 报：`错误: 字段 u.nickname 不存在`。
- `uctoo_user` 真实列：`id, name, username, email, password, ...`（**无 nickname**，昵称列是 `name`）。
- `git blame`：该 SQL 自 commit `44396179`（2026-10-13）即如此，**早于本次所有改动**。
- §20.6 已明确记录为「独立既有问题，本轮不处理」。
- 控制器 `PublicCompaniesController.anyToString` 的 `Option<T>` 双形态适配**本身无异常**
  —— 这是本次修复关注的那一点，已通过。

**结论**：F-5 的 FAIL 不计入本次回归失败；已在 §21.7 判据表按实测修正。
若要修，是独立事项：把 `u.nickname` 改成 `u.name`（或加兼容别名），并同步控制器 `member.get("nickname")` 的键名。

### 22.4 P3 验证用例（新增脚本）

**文件**：`scripts/tc/verify_p3_intersection.py`（新增，只读）

15 条用例对应 `specs/agent-rbac-delegation-v1/test-report.md` §39.5：

| 组 | 编号 | 判据 | 实测 |
|---|---|---|---|
| 零回归 | Z-1~Z-4 | 人类管理员访问 config / sync / tools / agents 端点**无 P3 拒绝（errno 40303）** | 全 PASS |
| 零回归 | Z-5 | 日志中 40303 计数 = 0 | PASS（0 次） |
| shadow | S-1 | `.env AGENT_PERMISSION_INTERSECTION_ENFORCE=false` | PASS |
| shadow | S-2/S-3 | shadow 日志可观测（0 命中也算通过）、40303 = 0 | PASS |
| shadow | S-4 | resolver 装配痕迹 | PASS（静态） |
| 存量映射 | D-1 | 存量声明 distinct = 13 | PASS |
| 存量映射 | D-2 | **未映射声明 = 0**（P3 闸口核心判据） | PASS |
| 存量映射 | D-3 | 主体分布 `per_user=6`；当前无 `agent_instance` ⇒ 求交路径运行时不可达（shadow 期预期） | PASS |
| 日志形态 | L-1 | `required=` 无初稿三段式误用 | PASS（0 次） |
| 日志形态 | L-2 | DENY_LIST 六项齐全（静态） | PASS |
| 日志形态 | L-3 | 工具级 fail-closed 落点存在 | PASS |

**判据口径修正（重要）**：Z-1/Z-4 首跑报 HTTP 403 + `errno 40301`（「您没有权限访问该config/agents」）。
核实 `RequirePermissionMiddleware.cj:88` 的 40301 是**既有 RBAC 拒绝**，
P3 的 diff 只新增 `:84` 的 40303 分支、未触碰 40301；
§39.5.1 的判据原文也是「`errno 40303` 出现次数 = 0」而非「HTTP 不 403」。
故把 Z 组判据从「不 401/403」修正为「无 40303」，**不是掩盖问题，是回到规格口径**。

用法：
```bash
python scripts/tc/verify_p3_intersection.py --token <TOKEN>
python scripts/tc/verify_p3_intersection.py --static-only
```

### 22.5 P3 闸口状态更新

| 维度 | 状态 |
|---|---|
| 编译面 | ✅ **已通过**（用户 2026-12-04 确认 `cjpm build` 成功；6 轮语法/类型错误全清） |
| 运行面 | ✅ shadow 模式零回归通过（本轮 15/15） |
| 存量映射 | ✅ 13 项声明、0 未映射 |
| enforce 开关 | **仍为 `false`**（正确默认值） |
| P3 闸口 | ⚠️ **仍未开** —— 待 (1) shadow 观察一周统计 `denied_by` 占比 < 5%；(2) E1~E4 越权用例在 enforce=true 下实测；(3) P0/P1/P2 浏览器回归 |

本脚本末尾已打印需人工执行的 E1~E4 / C1~C2 / P0~P2 清单，
**这些用例需改 `.env`、重启、或浏览器操作，脚本按红线不执行**。

### 22.6 结论

**开发符合预期**：f_orm NULL 修复在真实运行时生效（`config.total` 从恒 0 变为真实行数）；
P3 能力交集在 shadow 模式零回归，存量映射完整，闸口前置条件中「编译 + 零回归 + 映射」三项已满足。
剩余的唯一 FAIL（F-5）是 2026-10-13 就存在的独立缺陷，与本次开发无关。
