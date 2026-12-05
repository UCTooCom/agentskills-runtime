/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.{HashMap, ArrayList}
import std.regex.Regex
// 同包 uctoo 下也有 crudgen 生成的 SyncLogService（无 createLogWithCreator），
// 裸名会解析到同包那个 ⇒ 用别名明确指向 sync 包的审计日志服务。
import magic.app.services.sync.{SyncLogService as SyncLogWriter}
import magic.log.LogUtils

/**
 * 系统配置写入错误码。
 *
 * 对齐 `design-principles.md` 错误响应格式。错误码只在此定义一处，
 * 调用方按 `errno` 分支处理，不要匹配错误文案。
 */
public class ConfigWriteErrno {
    /** 参数/格式错误（含 envKey 非法、值为掩码）。 */
    public static let INVALID_PARAM: String = "40001"
    /** 越界：`LLM_CHANNEL_*` 前缀，须走通道专用路径。 */
    public static let LLM_CHANNEL_FORBIDDEN: String = "40301"
    /** 配置项不可编辑（editable=false）。 */
    public static let NOT_EDITABLE: String = "40901"
    /** `.env` 写入失败（已回退）。 */
    public static let ENV_WRITE_FAILED: String = "50001"
    /** 投影刷新失败（`.env` 保留新值，sync_status='pending'）。 */
    public static let PROJECTION_FAILED: String = "50002"

    public init() {}
}

/**
 * 写入结果载体：同时承载业务结果与错误码。
 *
 * 用它而不是 `APIResult`：后者只有 `success` / `data` / `reason` 三个字段，
 * 装不下 design §3.1.4 要求的 5 类错误码；也不想为此改 `APIResult` 的公共契约
 * （会影响全工程几十个调用点）。Gateway 内部用本类型，
 * 对外由各 Controller 按既有 API 格式包装。
 */
public class ConfigWriteOutcome {
    /** 是否成功。 */
    public var success: Bool = false
    /** 单键写入结果（`write()` / `unset()` 成功时有效）。 */
    public var result: Option<ConfigWriteResult> = None<ConfigWriteResult>
    /**
     * 批量写入结果（`writeBatch()` 成功时有效，逐项一条）。
     *
     * 与 `result` 分开而不是共用一个 `Any` 字段：两个字段各自类型确定，
     * 调用方不必做运行期类型判断，编译器就能挡住"把批量结果当单键用"这类误用。
     */
    public var batchResults: Option<ArrayList<ConfigWriteResult>> = None<ArrayList<ConfigWriteResult>>
    /** 错误码（失败时有效，见 `ConfigWriteErrno`）。 */
    public var errno: String = ""
    /** 错误说明（失败时有效；不得拼接真值）。 */
    public var reason: String = ""

    public init() {}

    /**
     * 构造成功结果。
     *
     * 参数:
     *   - result: 写入结果
     */
    public static func ok(result: ConfigWriteResult): ConfigWriteOutcome {
        let o = ConfigWriteOutcome()
        o.success = true
        o.result = Some(result)
        o
    }

    /**
     * 构造失败结果。
     *
     * 参数:
     *   - errno: 错误码
     *   - reason: 错误说明
     */
    public static func fail(errno: String, reason: String): ConfigWriteOutcome {
        let o = ConfigWriteOutcome()
        o.success = false
        o.errno = errno
        o.reason = reason
        o
    }
}

/**
 * 配置写入唯一入口（Single Write Gateway）。
 *
 * ## 为什么要有这一层
 *
 * 此前配置写入散落在 6+ 个入口（管理页 CRUD、`POST /config/key/:key`、`/config/batch`、
 * `/config/import`、CLI `config set/unset`、PC `env-generator`），每个入口各自写
 * `.env` + 写 `config` 表，导致：
 *
 * - **多主来源**：同一逻辑配置散在多个副本里，谁最后写谁赢，冲突语义无法定义；
 * - **密钥泄漏**：部分路径绕过掩码，明文直接进 `config` 表；
 * - **状态不可知**：管理页看不出「改了到底生没生效」。
 *
 * 本类是唯一的写入门：**所有写入必须经过 `write()` / `writeBatch()` / `unset()`**，
 * 四环节强制顺序执行，任一环节失败即中止。
 *
 * ## 四环节（design §3.1.2）
 *
 * ```
 * ① 校验      → 格式/校验规则/editable
 * ② 敏感判定  → SensitiveKeyRule + LLM_CHANNEL_* 边界门
 * ③ 声明层提交 → 写 .env（真值唯一归属），失败整体回退
 * ④ 投影刷新  → 更新 config 表展示投影 + 三态 + sync_log 审计
 * ```
 *
 * 环节④的审计写入失败用 try/catch 吞掉，不影响主流程结果（审计不是主链路）。
 *
 * ## 分层投影
 *
 * - `.env` = **声明层**，真值唯一归属；
 * - `config` 表 = **展示投影**，敏感项只存 `***`，绝不成为真值来源；
 * - 进程内 Config = **生效投影**，由热刷新机制（后续期次）更新。
 *
 * 因此 `config` 表里的 `value` 字段对敏感键永远是 `***`，
 * 管理页读它不会泄漏密钥，也不会被误当真值回写。
 */
public class ConfigWriteGateway {
    /**
     * UUID 形态校验：只有符合 UUID 形态的标识才允许写进 `uuid` 列
     * （`config.creator` / `sync_log.creator`）。
     */
    private static let uuidRegex = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    private let envFileService: EnvFileService
    private let validator: ConfigValidator

    public init() {
        this.envFileService = EnvFileService()
        this.validator = ConfigValidator()
    }

    /**
     * 构造（注入依赖，便于测试）。
     *
     * 参数:
     *   - envFileService: `.env` 文件服务
     *   - validator: 配置值校验器
     */
    public init(envFileService: EnvFileService, validator: ConfigValidator) {
        this.envFileService = envFileService
        this.validator = validator
    }

    /**
     * 写入单个配置项。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - value: 真实值（非展示形态）
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID；PC/启动/定时等非用户入口传 `None`
     *
     * 返回:
     *   - ConfigWriteOutcome: 写入结果或错误码
     */
    public func write(envKey: String, value: String, source: WriteSource, operatorId: Option<String>): ConfigWriteOutcome {
        // 声明层路径：环节① 的空值守卫要读 `.env` 里的现值，先取好路径。
        let envPath = this.envFileService.getEnvFilePath()

        // ---------- 环节①：校验 ----------
        let formatCheck = this.validateEnvKey(envKey)
        if (!formatCheck.isEmpty()) {
            return this.failWithAudit(envKey, "update", ConfigWriteErrno.INVALID_PARAM, formatCheck, source, operatorId)
        }

        // 元数据（`config_type` / `validation_rule` / `editable`）。
        // 读不到（DB 抖动 / 新键）时按「可写、无规则」降级，不堵死写入。
        let metadata = loadConfigWriteMetadata(envKey)
        var metaEditable: Bool = true
        var metaConfigType: String = "string"
        var metaValidationRule: Option<String> = None<String>
        if (let Some(meta) <- metadata) {
            metaEditable = meta.editable
            metaConfigType = meta.configType
            metaValidationRule = meta.validationRule
        }

        // 不可编辑拦截：`editable=false` 的配置项任何写入入口都拒绝（40901）。
        if (!metaEditable) {
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.NOT_EDITABLE,
                "Config ${envKey} is marked as not editable", source, operatorId)
        }

        // 空值守卫：提交空串 + 声明层当前有真实值 ⇒ 拒绝。
        //
        // 「值被清空」是不可恢复的破坏：敏感键一旦被写空，`.env` 里的真值消失，
        // 而 `config` 表里只剩掩码 `***`，**没有任何地方还留着原文**。
        // 要清空一个配置项请走删除（管理页删除 / `config unset`）。
        //
        // 放在值校验之前：空串对任何 `config_type` 都会校验失败，
        // 先报「值被清空」比报「值类型不合法」更贴近用户的真实动作。
        // 判定规则只有一份（`rejectEmptyConfigValue`），与 Service 层同源。
        if (value.isEmpty()) {
            if (let Some(reason) <- rejectEmptyConfigValue(value, this.declaredValueOf(envPath, envKey))) {
                return this.failWithAudit(envKey, "update", ConfigWriteErrno.INVALID_PARAM, reason, source, operatorId)
            }
        }

        // 值校验：`configType` + `validationRule`（design §3.1.2 环节①）。
        // 校验失败消息已脱敏（ConfigValidator 内一律不带值）。
        let valueCheck = this.validator.validate(metaConfigType, metaValidationRule, value)
        if (!valueCheck.isValid) {
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.INVALID_PARAM,
                "Config ${envKey} failed validation: ${valueCheck.errorMessage.getOrDefault({ => "invalid value" })}",
                source, operatorId)
        }

        // 掩码入参拒收：把展示形态当真值回写会直接毁掉真实密钥。
        let sensitive = SensitiveKeyRule.isSensitive(envKey)
        if (sensitive && SensitiveKeyRule.isMasked(value)) {
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.INVALID_PARAM,
                "Config ${envKey} expects a real value, not the masked form", source, operatorId)
        }

        // ---------- 环节②：敏感判定 + 边界门 ----------
        if (SensitiveKeyRule.isLlmChannelKey(envKey)) {
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.LLM_CHANNEL_FORBIDDEN,
                "Config ${envKey} is an llm_channel scoped key; use the channel API", source, operatorId)
        }

        // ---------- 环节③：声明层提交 ----------
        if (!this.envFileService.envFileExists(envPath)) {
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_ENV_FILE_NOT_FOUND: ${envPath}", source, operatorId)
        }

        let backupPath = this.envFileService.backupEnvFile(envPath)
        let writeOk = this.envFileService.writeEnvKeyValue(envPath, envKey, value)
        if (!writeOk) {
            if (let Some(bp) <- backupPath) {
                this.envFileService.restoreBackup(bp, envPath)
            }
            return this.failWithAudit(
                envKey, "update", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_WRITE_FAILED: Failed to write .env file", source, operatorId)
        }

        // ---------- 环节④：投影刷新 ----------
        let result = ConfigWriteResult(envKey)
        result.sensitive = sensitive
        result.writeSource = source.toDbValue()
        result.declaredValue = SensitiveKeyRule.maskValue(value, sensitive)

        let projectionOk = this.refreshProjection(envKey, value, source, operatorId, result)
        if (!projectionOk) {
            result.syncStatus = "pending"
            result.pendingRestart = true
            result.message = "Declaration written to .env, but projection refresh failed"
            // 声明层已写成功，不回退（回退会丢掉用户刚写的新值）；
            // 投影失败只把 sync_status 标 pending，由下次投影补齐。
            this.writeAudit(envKey, "update", "failed", source, operatorId,
                "projection refresh failed", None<String>)
            return ConfigWriteOutcome.ok(result)
        }

        result.syncStatus = "synced"
        result.pendingRestart = true
        result.effectiveValue = result.declaredValue
        result.message = "Config ${envKey} written"
        this.writeAudit(envKey, "update", "success", source, operatorId, "config written", None<String>)
        ConfigWriteOutcome.ok(result)
    }

    /**
     * 批量写入配置项（一次原子提交）。
     *
     * 任一项校验失败即整批拒绝（不部分写入）；声明层一次提交，
     * 投影层逐项刷新。
     *
     * 参数:
     *   - items: 待写入项
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID；非用户入口传 `None`
     *
     * 返回:
     *   - ConfigWriteOutcome: `result` 为逐项结果数组
     */
    public func writeBatch(items: Array<ConfigWriteItem>, source: WriteSource, operatorId: Option<String>): ConfigWriteOutcome {
        if (items.isEmpty()) {
            return ConfigWriteOutcome.fail(ConfigWriteErrno.INVALID_PARAM, "No config items to write")
        }

        // 声明层路径：环节① 的空值守卫要读 `.env` 里的现值，先取好路径。
        let envPath = this.envFileService.getEnvFilePath()

        // ---------- 环节①②：先整批校验，任一不合格即整批拒绝 ----------
        for (item in items) {
            let formatCheck = this.validateEnvKey(item.envKey)
            if (!formatCheck.isEmpty()) {
                return this.failWithAudit(item.envKey, "update", ConfigWriteErrno.INVALID_PARAM, formatCheck, source, operatorId)
            }
            if (SensitiveKeyRule.isLlmChannelKey(item.envKey)) {
                return this.failWithAudit(
                    item.envKey, "update", ConfigWriteErrno.LLM_CHANNEL_FORBIDDEN,
                    "Config ${item.envKey} is an llm_channel scoped key; use the channel API", source, operatorId)
            }
            // 空值守卫：与单键 `write()` 同一判定点（EARS-005-06：批量与单条语义一致）。
            if (item.value.isEmpty()) {
                if (let Some(reason) <- rejectEmptyConfigValue(item.value, this.declaredValueOf(envPath, item.envKey))) {
                    return this.failWithAudit(item.envKey, "update", ConfigWriteErrno.INVALID_PARAM, reason, source, operatorId)
                }
            }
            if (SensitiveKeyRule.isSensitive(item.envKey) && SensitiveKeyRule.isMasked(item.value)) {
                return this.failWithAudit(
                    item.envKey, "update", ConfigWriteErrno.INVALID_PARAM,
                    "Config ${item.envKey} expects a real value, not the masked form", source, operatorId)
            }
            // 与单键 `write()` 共用同一套环节①：不可编辑拦截 + 值校验。
            // 批量与单条语义必须一致（EARS-005-06）。
            let metadata = loadConfigWriteMetadata(item.envKey)
            var metaEditable: Bool = true
            var metaConfigType: String = "string"
            var metaValidationRule: Option<String> = None<String>
            if (let Some(meta) <- metadata) {
                metaEditable = meta.editable
                metaConfigType = meta.configType
                metaValidationRule = meta.validationRule
            }
            if (!metaEditable) {
                return this.failWithAudit(
                    item.envKey, "update", ConfigWriteErrno.NOT_EDITABLE,
                    "Config ${item.envKey} is marked as not editable", source, operatorId)
            }
            let valueCheck = this.validator.validate(metaConfigType, metaValidationRule, item.value)
            if (!valueCheck.isValid) {
                return this.failWithAudit(
                    item.envKey, "update", ConfigWriteErrno.INVALID_PARAM,
                    "Config ${item.envKey} failed validation: ${valueCheck.errorMessage.getOrDefault({ => "invalid value" })}",
                    source, operatorId)
            }
        }

        // ---------- 环节③：声明层一次提交 ----------
        if (!this.envFileService.envFileExists(envPath)) {
            return this.failWithAudit(
                items[0].envKey, "update", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_ENV_FILE_NOT_FOUND: ${envPath}", source, operatorId)
        }

        let backupPath = this.envFileService.backupEnvFile(envPath)
        let values = HashMap<String, String>()
        for (item in items) {
            values[item.envKey] = item.value
        }
        let writeOk = this.envFileService.writeEnvKeyValues(envPath, values)
        if (!writeOk) {
            if (let Some(bp) <- backupPath) {
                this.envFileService.restoreBackup(bp, envPath)
            }
            return this.failWithAudit(
                items[0].envKey, "update", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_WRITE_FAILED: Failed to write .env file", source, operatorId)
        }

        // ---------- 环节④：投影刷新（逐项） ----------
        let results = ArrayList<ConfigWriteResult>()
        for (item in items) {
            let result = ConfigWriteResult(item.envKey)
            let sensitive = SensitiveKeyRule.isSensitive(item.envKey)
            result.sensitive = sensitive
            result.writeSource = source.toDbValue()
            result.declaredValue = SensitiveKeyRule.maskValue(item.value, sensitive)
            if (this.refreshProjection(item.envKey, item.value, source, operatorId, result)) {
                result.syncStatus = "synced"
                result.pendingRestart = true
                result.effectiveValue = result.declaredValue
                result.message = "Config ${item.envKey} written"
                this.writeAudit(item.envKey, "update", "success", source, operatorId, "config written", None<String>)
            } else {
                result.syncStatus = "pending"
                result.pendingRestart = true
                result.message = "Declaration written to .env, but projection refresh failed"
                this.writeAudit(item.envKey, "update", "failed", source, operatorId,
                    "projection refresh failed", None<String>)
            }
            results.add(result)
        }

        let outcome = ConfigWriteOutcome()
        outcome.success = true
        outcome.batchResults = Some(results)
        outcome
    }

    /**
     * 删除配置项（真正移除 `.env` 中的键行）。
     *
     * 与 `write()` 不同：删除不写 `***`、不更新三态值，
     * 只移除声明层的键行并把展示投影标记为已删除。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID；非用户入口传 `None`
     *
     * 返回:
     *   - ConfigWriteOutcome: 写入结果或错误码
     */
    public func unset(envKey: String, source: WriteSource, operatorId: Option<String>): ConfigWriteOutcome {
        let formatCheck = this.validateEnvKey(envKey)
        if (!formatCheck.isEmpty()) {
            return this.failWithAudit(envKey, "delete", ConfigWriteErrno.INVALID_PARAM, formatCheck, source, operatorId)
        }
        if (SensitiveKeyRule.isLlmChannelKey(envKey)) {
            return this.failWithAudit(
                envKey, "delete", ConfigWriteErrno.LLM_CHANNEL_FORBIDDEN,
                "Config ${envKey} is an llm_channel scoped key; use the channel API", source, operatorId)
        }
        // 不可编辑拦截：删除也是写操作，`editable=false` 的配置项同样受约束
        // （否则「不可编辑」只挡改值不挡删除，语义被绕过）。
        let metadata = loadConfigWriteMetadata(envKey)
        if (let Some(meta) <- metadata) {
            if (!meta.editable) {
                return this.failWithAudit(
                    envKey, "delete", ConfigWriteErrno.NOT_EDITABLE,
                    "Config ${envKey} is marked as not editable", source, operatorId)
            }
        }

        let envPath = this.envFileService.getEnvFilePath()
        if (!this.envFileService.envFileExists(envPath)) {
            return this.failWithAudit(
                envKey, "delete", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_ENV_FILE_NOT_FOUND: ${envPath}", source, operatorId)
        }

        let backupPath = this.envFileService.backupEnvFile(envPath)
        let removeOk = this.envFileService.removeEnvKeys(envPath, [envKey])
        if (!removeOk) {
            if (let Some(bp) <- backupPath) {
                this.envFileService.restoreBackup(bp, envPath)
            }
            return this.failWithAudit(
                envKey, "delete", ConfigWriteErrno.ENV_WRITE_FAILED,
                "CONFIG_WRITE_FAILED: Failed to remove key from .env file", source, operatorId)
        }

        let result = ConfigWriteResult(envKey)
        result.sensitive = SensitiveKeyRule.isSensitive(envKey)
        result.writeSource = source.toDbValue()
        result.declaredValue = ""
        result.effectiveValue = ""
        result.pendingRestart = false
        // 展示投影同步软删（design §6.1 `unset` 行：真删 .env 键行 + config 软删）。
        // 声明层已删干净是主结果，投影软删失败只记审计、不回退 `.env`。
        let projectionOk = ConfigProjectionWriter.softDeleteByEnvKey(envKey)
        if (projectionOk) {
            result.syncStatus = "synced"
            result.message = "Config ${envKey} removed"
        } else {
            result.syncStatus = "pending"
            result.message = "Key removed from .env, but projection soft delete failed"
        }
        this.writeAudit(envKey, "delete", "success", source, operatorId, "config removed", None<String>)
        ConfigWriteOutcome.ok(result)
    }

    /**
     * 校验 `.env` 键名格式。
     *
     * 键名会直接拼进 `.env` 文件行，含换行或 `=` 会造成行注入
     * （一个键名伪装成两行配置）。
     *
     * 参数:
     *   - envKey: 键名
     *
     * 返回:
     *   - String: 空串表示合法；否则为错误说明
     */
    private func validateEnvKey(envKey: String): String {
        if (envKey.isEmpty()) {
            return "envKey must not be empty"
        }
        if (envKey.contains("\n") || envKey.contains("\r")) {
            return "envKey must not contain line breaks"
        }
        if (envKey.contains("=")) {
            return "envKey must not contain '='"
        }
        ""
    }

    /**
     * 归一化操作人 id —— 只有 UUID 形态才允许落 `creator`（uuid 列）。
     *
     * ## 为什么需要
     *
     * `config.creator` 与 `sync_log.creator` 都是 `uuid` 列，而调用方的
     * `operatorId` 来源五花八门：管理页/API 传真实用户 UUID，CLI 传 `"cli"`、
     * 导入传 `"import"`。把 `"cli"` 直接写进 uuid 列会被 PostgreSQL 拒绝
     * （`invalid input syntax for type uuid`），该异常若发生在事务里会连带
     * 回滚整条写入 —— 表现为「配置写不进去」，且报错信息与根因完全对不上。
     *
     * 既有 `SyncLogService.createLog()` 写死 `"sync_system"` 就是同一个坑：
     * 异常被 catch 吞掉，日志静默丢失。
     *
     * 口径：非 UUID 的来源标识一律降级为「无操作人」（NULL），
     * 来源信息由 `write_source` / `sync_source` 列承载，不靠 `creator` 表达。
     *
     * 参数:
     *   - operatorId: 原始操作人标识
     *
     * 返回:
     *   - Option<String>: UUID 形态返回原值；否则返回 `None`
     */
    public static func normalizeOperatorId(operatorId: Option<String>): Option<String> {
        match (operatorId) {
            case Some(raw) =>
                let trimmed = raw.trimAscii()
                if (trimmed.isEmpty() || !ConfigWriteGateway.uuidRegex.find(trimmed).isSome()) {
                    return None<String>
                }
                Some(trimmed)
            case None => None<String>
        }
    }

    /**
     * 刷新 `config` 表展示投影。
     *
     * 实际写入委托 `ConfigProjectionWriter.upsert()`（三态列 + 指纹 + 同步元数据
     * 在同一处写全，避免「值更新了但三态没跟上」的半截状态）。
     *
     * 用原生 SQL（`ON CONFLICT` 幂等 upsert）而非 DAO，原因是新列
     * （declared_value / effective_value / pending_restart / declared_hash /
     * write_source / source_path / sync_status / last_sync_at）在
     * `ConfigPO` 里要等 crudgen 重生成后才有对应字段；
     * 走原生 SQL 可让本工程在 DDL 落地后立即可用，不被生成节奏卡住。
     *
     * 软删键复用：唯一索引 `idx_config_env_key` 的谓词是 `WHERE env_key IS NOT NULL`
     * （**含软删行**），所以同一个 env_key 若曾被软删，直接 insert 会撞唯一索引。
     * 故此处用 `ON CONFLICT (env_key) DO UPDATE` 并显式 `deleted_at = null` —— 复活软删行，
     * 而不是新插一行、也不是 DROP 索引改谓词。
     *
     * 参数:
     *   - envKey: 键名
     *   - value: 真实值
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID
     *   - result: 写入结果载体（回填三态）
     *
     * 返回:
     *   - Bool: 投影是否刷新成功
     */
    private func refreshProjection(
        envKey: String,
        value: String,
        source: WriteSource,
        operatorId: Option<String>,
        result: ConfigWriteResult
    ): Bool {
        try {
            let sensitive = SensitiveKeyRule.isSensitive(envKey)
            let displayValue = SensitiveKeyRule.maskValue(value, sensitive)
            let hash = ConfigValueFingerprint.sha256Hex(value)

            let ok = ConfigProjectionWriter.upsert(
                envKey: envKey,
                displayValue: displayValue,
                declaredHash: hash,
                sensitive: sensitive,
                writeSource: source.toDbValue(),
                // 运行期写入后进程内 Config 尚未采用新值 ⇒ 待重启生效。
                // 热刷新命中并 reload 成功后才由后续期次改写为 false（design §3.6）。
                pendingRestart: true,
                syncStatus: "synced",
                operatorId: ConfigWriteGateway.normalizeOperatorId(operatorId)
            )
            if (!ok) {
                return false
            }

            result.declaredValue = displayValue
            result.effectiveValue = displayValue
            result.pendingRestart = true
            // P2/T-031：热刷新命中白名单且 reload 成功 ⇒ 生效投影已采用新值，
            // 清掉待重启标记。未命中/失败保持 true（管理页提示需重启）。
            if (HotRefreshRegistry.canHotRefresh(envKey) && HotRefreshRegistry.refresh(envKey, value)) {
                result.pendingRestart = false
            }
            true
        } catch (e: Exception) {
            LogUtils.error("ConfigWriteGateway", "Failed to refresh projection for ${envKey}: ${e.message}")
            false
        }
    }

    /**
     * 失败出口统一处理：**先留痕，再返回失败**。
     *
     * ## 为什么失败也要写审计
     *
     * 修复前只有成功路径写 `sync_log`，于是「写入被拒」这件事在库里查无实据 ——
     * 运维只知道配置没生效，却不知道是被 `editable=false` 挡了、
     * 被 `LLM_CHANNEL_*` 边界门挡了，还是掩码回传被拒了。
     * MNT-2「失败可诊断」因此不成立。
     *
     * 现在每个失败出口都写一条 `status='failed'` 的审计：
     * - `source_path` = env_key（可按键检索）；
     * - `error_detail` = `错误码: 原因`（**不含真值** —— 失败原因一律由固定文案
     *   与键名拼成，校验器消息也不带值）；
     * - `creator` = 操作人 UUID（非 UUID 来源降级为 NULL，由 `sync_source` 承载来源）。
     *
     * 审计写失败不影响主流程（`writeAudit` 内部 try/catch 吞掉）。
     *
     * 参数:
     *   - envKey: 键名（作为 `source_path`）
     *   - operation: create / update / delete
     *   - errno: 错误码
     *   - reason: 错误说明（不得拼接真值）
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID；非用户入口传 `None`
     *
     * 返回:
     *   - ConfigWriteOutcome: 失败结果（`success=false`）
     */
    private func failWithAudit(
        envKey: String,
        operation: String,
        errno: String,
        reason: String,
        source: WriteSource,
        operatorId: Option<String>
    ): ConfigWriteOutcome {
        this.writeAudit(envKey, operation, "failed", source, operatorId,
            "config write rejected", Some("${errno}: ${reason}"))
        ConfigWriteOutcome.fail(errno, reason)
    }

    /**
     * 读声明层（`.env`）里某个键的当前值。
     *
     * 空值守卫的判据之一：`.env` 是配置真值的唯一归属，
     * 「这个键现在有没有真实值」以它为准。
     *
     * 参数:
     *   - envPath: `.env` 文件路径
     *   - envKey: 键名
     *
     * 返回:
     *   - String: 当前声明值；键不存在或值为空时返回空串
     */
    private func declaredValueOf(envPath: String, envKey: String): String {
        if (!this.envFileService.envFileExists(envPath)) {
            return ""
        }
        match (this.envFileService.readEnvValue(envPath, envKey)) {
            case Some(v) => v
            case None => ""
        }
    }

    /**
     * 写一条 `sync_log` 审计。
     *
     * 审计失败不影响主流程结果（用 try/catch 吞掉）。
     *
     * 参数:
     *   - envKey: 键名（作为 `source_path`）
     *   - operation: create / update / delete
     *   - status: success / failed
     *   - source: 写入来源
     *   - operatorId: 操作人 UUID；非用户入口传 `None`
     *   - message: 说明（不得拼接真值）
     *   - errorDetail: 失败详情（不得拼接真值）
     */
    private func writeAudit(
        envKey: String,
        operation: String,
        status: String,
        source: WriteSource,
        operatorId: Option<String>,
        message: String,
        errorDetail: Option<String>
    ): Unit {
        try {
            let service = SyncLogWriter()
            service.createLogWithCreator(
                entityType: "config",
                sourcePath: envKey,
                operation: operation,
                direction: "fs_to_db",
                status: status,
                message: Some(message),
                errorDetail: errorDetail,
                syncSource: source.toSyncSource(),
                durationMs: None<Int32>,
                creator: ConfigWriteGateway.normalizeOperatorId(operatorId)
            )
        } catch (e: Exception) {
            LogUtils.warn("ConfigWriteGateway", "Audit write failed for ${envKey}: ${e.message}")
        }
    }
}
