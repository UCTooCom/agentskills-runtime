/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.*
import std.time.DateTime
import magic.log.LogUtils
import magic.app.services.sync.handler.SyncHandler
import magic.app.services.sync.context.SyncContext
import magic.app.services.sync.model.{SyncResult, FileChange, SyncStatus, ChangeType, TriggerSource}

/**
 * 逐键同步明细。
 *
 * ⚠️ `envValue` 只放**展示形态**（敏感键为 `***`），绝不放真值 ——
 * 本对象会进 CLI 输出与日志（K11：日志明文次数=0）。
 *
 * 类型名 `ConfigSyncDetail`（原名 `SyncDetail`）：R3 口径要求把本包内的两个
 * 旧类型改名，让出 `SyncResult` 这个契约名给同步框架
 * （`magic.app.services.sync.model.SyncResult`），避免同名不同义。
 */
public class ConfigSyncDetail {
    public var envKey: String = ""
    public var envValue: String = ""
    public var dbValue: String = ""
    public var syncAction: String = ""
    public var success: Bool = true
    public var errorMessage: Option<String> = None<String>

    public init() {}
}

/**
 * 一次同步的汇总结果。
 *
 * ⚠️ 类型名 `ConfigSyncReport`（原名 `SyncResult`）：与同步框架契约类型
 * `magic.app.services.sync.model.SyncResult` 同名不同义，本工程按 R3 口径改名让出契约名。
 * 字段名（`successCount`/`totalCount`/`failedCount`/`details`/`envKey`）保持不变，
 * 因此 CLI 的输出读取（`config_cli.cj`）不受改名影响（CMP-5）。
 */
public class ConfigSyncReport {
    public var totalCount: Int32 = 0
    public var successCount: Int32 = 0
    public var failedCount: Int32 = 0
    public var details: ArrayList<ConfigSyncDetail> = ArrayList<ConfigSyncDetail>()

    public init() {}
}

/**
 * 配置同步处理器 —— `.env`（声明层）↔ `config` 表（展示投影）之间的投影器。
 *
 * ## 本类的历史包袱与现状
 *
 * 改造前本类自己读-改-写 `.env`、自己 `updateConfig`/`insertConfig` 写库，
 * 是「多主来源」之一，且敏感判定用的是私有副本 `isSensitiveKey()`。
 *
 * 现在的口径：
 *
 * - **敏感判定与掩码**统一走 `SensitiveKeyRule`（全工程唯一判定点，T-010）；
 * - **展示投影写入**统一走 `ConfigProjectionWriter`（三态列 + 指纹一次写全，T-012）；
 * - **`.env` 写入**（用户发起的那类写）统一走 `ConfigWriteGateway`（单一写入门，T-007）。
 *
 * 本类剩下的职责只有一件：**把 `.env` 的真值投影进 `config` 表**（FS→DB 方向）。
 *
 * ## 与 `reconcileStartup()` 的分工
 *
 * - 逐键投影（`startupSync()` / `scheduledSync()`）：覆盖**有变更的键**；
 * - `reconcileStartup()`：一次性全量复位，覆盖**指纹未变的存量键**
 *   （`SyncManager` 主循环只对 `detectChanges()` 产出的 changes 调 handler，
 *   指纹未变的存量键不进 handler，其 `pending_restart` 会残留上一运行期的 `true`）。
 *
 * 两者**互补**，不是二选一。
 */
public class ConfigSyncHandler <: SyncHandler {
    private let envFileService = EnvFileService()
    private let envFilePath_: String

    /**
     * 构造处理器。
     *
     * 参数:
     *   - envFilePath: `.env` 绝对路径；留空时取 `EnvFileService` 的默认路径。
     *     `SyncManager.setupHandlers()` 注册时会显式传入，CLI/启动期的无参调用保持兼容。
     */
    public init(envFilePath!: String = "") {
        // 不读实例字段：用局部实例取默认路径，避开构造器内访问未初始化成员的编译限制。
        this.envFilePath_ = if (envFilePath.isEmpty()) {
            EnvFileService().getEnvFilePath()
        } else {
            envFilePath
        }
    }

    // ── SyncHandler 契约（T-022）─────────────────────────────────────

    public prop entityType: String {
        get() { "config" }
    }

    /** config 是「一文件 N key」，basePath 返回 `.env` 文件路径本身。 */
    public prop basePath: String {
        get() { envFilePath_ }
    }

    /** `.env` 没有独立文件后缀，契约要求返回非空字符串。 */
    public prop fileExtension: String {
        get() { ".env" }
    }

    public prop dependencies: Array<String> {
        get() { [] }
    }

    /**
     * 契约要求的实现：config 的 sourcePath 就是 env_key，不拼文件路径。
     * 返回 `.env` 路径，供调用方记录来源，不参与键名解析。
     */
    public func buildFilePath(sourcePath: String): String {
        envFilePath_
    }

    /**
     * 启动全量对账（一次性）—— 把所有配置行的「生效投影」复位为「声明值」。
     *
     * ## 为什么需要这一步（N1）
     *
     * `SyncManager.syncAll()` 的主循环**只对 `detectChanges()` 产出的 changes 调 handler**，
     * 指纹未变的存量键不会进入 handler。上一运行期写入留下的 `pending_restart = true`
     * 会一直残留，重启后管理页仍显示"需重启生效"。
     *
     * ## 与 handler 级 Startup 分支互补
     *
     * - handler 级 Startup 分支（`syncFromFileSystem`，P1/T-023）：覆盖**进入 handler 的有变更键**；
     * - 本方法：覆盖**指纹未变的存量键**。
     *
     * 两者都执行后，所有 `env_key IS NOT NULL` 的行均无"永久待重启"。
     *
     * ## 时序约束（关键，踩了会偶发失效）
     *
     * `syncAll(Startup)` 是异步 spawn，**本方法必须在它的逐键投影全部完成后串行执行**
     * （完成回调 / 显式等待），**不得与之并行** ——
     * 否则先被复位的 `pending_restart` 会被随后完成的投影再次置 `true`，N1 以竞态形式复发。
     *
     * ## 不动的东西
     *
     * - 不动 `sync_status`（与 `pending_restart` 正交，D1）；
     * - 不动 `value` 列（展示投影的值由 upsert 负责）；
     * - 不引入真值（敏感键两列本就都是 `***`）。
     *
     * 返回:
     *   - Bool: 对账是否成功
     */
    public static func reconcileStartup(): Bool {
        let affected = ConfigProjectionWriter.reconcileEffective()
        if (affected < 0) {
            LogUtils.error("ConfigSyncHandler", "Startup reconcile failed")
            return false
        }
        LogUtils.info("ConfigSyncHandler", "Startup reconcile finished, rows reconciled: ${affected}")
        true
    }

    // ── SyncHandler 三方向实现（T-023）───────────────────────────────

    /**
     * FS→DB：把 `.env` 中一个键的真值投影进 `config` 表。
     *
     * `sourcePath` 就是 env_key（不调用 `ChangeDetector.normalizePath`）。
     * 启动触发时声明值即生效值，`pending_restart=false`；其余触发写 `true`。
     */
    public func syncFromFileSystem(sourcePath: String, context: SyncContext): SyncResult {
        let envKey = sourcePath
        let pending = match (context.triggerSource) {
            case TriggerSource.Startup => false
            case _ => true
        }
        try {
            let realOpt = envFileService.readEnvValue(envFilePath_, envKey)
            match (realOpt) {
                case Some(real) => this.projectOneKey(envKey, real, writeSourceOf(context.triggerSource), pending)
                case None => SyncResult(false, "config", envKey, SyncStatus.Error, "env_key not found in .env: ${envKey}")
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncHandler.syncFromFileSystem failed for ${envKey}: ${e.message}")
            ConfigProjectionWriter.markSyncError(envKey)
            SyncResult(false, "config", envKey, SyncStatus.Error, e.message)
        }
    }

    /**
     * DB→投影校准：**不写 `.env`**。
     *
     * 指纹一致则直接返回成功；不一致时重新走一次 FS→DB 投影，把库里的展示投影校准回来。
     * 读到掩码 `***` 时跳过（掩码不是可信真值，写回去会污染 `.env` 之外的投影）。
     */
    public func syncToFileSystem(entityId: String, context: SyncContext): SyncResult {
        let envKey = entityId
        try {
            if (!envFileService.envFileExists(envFilePath_)) {
                return SyncResult(false, "config", envKey, SyncStatus.Error, ".env not found")
            }
            let realOpt = envFileService.readEnvValue(envFilePath_, envKey)
            match (realOpt) {
                case Some(real) => this.calibrateOneKey(envKey, real)
                // 方案 A：删除变更不派发给 config handler，此处按成功跳过，不记 error、不标 sync_status
                case None => SyncResult(true, "config", envKey, SyncStatus.Synced, "Skip deleted key: ${envKey}")
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncHandler.syncToFileSystem failed for ${envKey}: ${e.message}")
            SyncResult(false, "config", envKey, SyncStatus.Error, e.message)
        }
    }

    /**
     * 变更检测：比对 `.env` 真值指纹与库内 `declared_hash`。
     *
     * 不调用 `DateTime.now()` 参与判定；`FileChange.lastModified` 只是契约必填的记录字段。
     * Deleted 变更会产出但按方案 A 由 `SyncManager` 跳过（不派发给 config handler）。
     */
    public func detectChanges(): Array<FileChange> {
        let changes = ArrayList<FileChange>()
        try {
            if (!envFileService.envFileExists(envFilePath_)) {
                return changes.toArray()
            }
            let envValues = envFileService.readAllEnvValues(envFilePath_)
            let storedHashes = ConfigProjectionWriter.findDeclaredHashes()
            for ((key, value) in envValues) {
                let stored = storedHashes.get(key) ?? ""
                let hash = ConfigValueFingerprint.sha256Hex(value)
                if (stored == hash) {
                    continue
                }
                let change = FileChange()
                change.path = key
                change.sourcePath = key
                change.entityType = "config"
                change.changeType = if (stored.isEmpty()) { ChangeType.Created } else { ChangeType.Modified }
                changes.add(change)
            }
            for ((key, _) in storedHashes) {
                if (envValues.get(key).isNone()) {
                    let change = FileChange()
                    change.path = key
                    change.sourcePath = key
                    change.entityType = "config"
                    change.changeType = ChangeType.Deleted
                    changes.add(change)
                }
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncHandler.detectChanges failed: ${e.message}")
        }
        changes.toArray()
    }

    private func projectOneKey(envKey: String, realValue: String, source: WriteSource, pendingRestart: Bool): SyncResult {
        if (this.projectKey(envKey, realValue, source, pendingRestart)) {
            return SyncResult(true, "config", envKey, SyncStatus.Synced, "Projected from .env: ${envKey}")
        }
        ConfigProjectionWriter.markSyncError(envKey)
        SyncResult(false, "config", envKey, SyncStatus.Error, "Projection failed for ${envKey}")
    }

    private func calibrateOneKey(envKey: String, realValue: String): SyncResult {
        if (SensitiveKeyRule.isMasked(realValue)) {
            LogUtils.warn("ConfigSyncHandler", "Skip masked value in calibration: ${envKey}")
            return SyncResult(false, "config", envKey, SyncStatus.Error, "Masked value is not a trusted source: ${envKey}")
        }
        let storedHashes = ConfigProjectionWriter.findDeclaredHashes()
        let hash = ConfigValueFingerprint.sha256Hex(realValue)
        if ((storedHashes.get(envKey) ?? "") == hash) {
            return SyncResult(true, "config", envKey, SyncStatus.Synced, "Projection already consistent: ${envKey}")
        }
        this.projectOneKey(envKey, realValue, WriteSource.SyncJob, true)
    }

    private func writeSourceOf(trigger: TriggerSource): WriteSource {
        match (trigger) {
            case TriggerSource.Startup => WriteSource.Startup
            case TriggerSource.Manual => WriteSource.Cli
            case _ => WriteSource.SyncJob
        }
    }

    /**
     * 启动期投影：把 `.env` 全量投影进 `config` 表。
     *
     * 启动期 `main()` 早期已 `Config.env.load()`，**声明值即生效值** ⇒ `pending_restart=false`。
     *
     * 返回:
     *   - ConfigSyncReport: 投影汇总
     */
    public func startupSync(): ConfigSyncReport {
        this.projectEnvValues(WriteSource.Startup, false)
    }

    /**
     * CLI `config sync from-env`：手工把 `.env` 重投影进 `config` 表。
     *
     * CLI 是独立进程：它改了 `.env`，但运行中的 runtime 不会因此重载进程环境变量 ⇒
     * `pending_restart=true`（需重启生效）。
     *
     * 返回:
     *   - ConfigSyncReport: 投影汇总
     */
    public func manualSyncFromEnv(): ConfigSyncReport {
        this.projectEnvValues(WriteSource.Cli, true)
    }

    /**
     * 双写：写 `.env` + 刷新展示投影。
     *
     * 写入门已收敛到 `ConfigWriteGateway`：`.env` 写入、投影刷新、审计三件事
     * 由 Gateway 一次完成，本方法不再自己读-改-写 `.env`、也不再直接写库。
     *
     * 参数:
     *   - envKey: 键名
     *   - value: 真实值
     *
     * 返回:
     *   - ConfigSyncReport: 单键结果
     */
    public func dualWrite(envKey: String, value: String): ConfigSyncReport {
        let result = ConfigSyncReport()
        result.totalCount = 1
        let detail = ConfigSyncDetail()
        detail.envKey = envKey
        detail.envValue = SensitiveKeyRule.maskIfSensitive(envKey, value)
        detail.syncAction = "dualWrite"

        let outcome = ConfigWriteGateway().write(envKey, value, WriteSource.Api, None<String>)
        if (outcome.success) {
            detail.success = true
            result.successCount = 1
        } else {
            detail.success = false
            detail.errorMessage = Some("${outcome.errno}: ${outcome.reason}")
            result.failedCount = 1
        }
        result.details.add(detail)
        result
    }

    /**
     * 定时同步：把 `.env` 中与库内不一致的键重新投影。
     *
     * ## 变更判定走**真值指纹**，不走展示文本
     *
     * 敏感键在 `config` 表里存的是 `***`，拿它和 `.env` 真值比文本**永远不相等** ——
     * 按文本判会让每个周期都把全部敏感键重写一遍（`last_synced_at` / `updated_at` 持续翻动）。
     * 改比 `declared_hash`（`SHA256(真值)`）后，敏感键也能正确识别"没变"。
     *
     * ⚠️ 判定**绝不使用 `DateTime.now()`**（对标 `ChangeDetector.cj:46` 的时间戳 LWW 缺陷）。
     *
     * 返回:
     *   - ConfigSyncReport: 投影汇总（只含发生变化的键）
     */
    public func scheduledSync(): ConfigSyncReport {
        let result = ConfigSyncReport()
        try {
            let envPath = envFileService.getEnvFilePath()
            if (!envFileService.envFileExists(envPath)) {
                return result
            }
            let envValues = envFileService.readAllEnvValues(envPath)
            let storedHashes = ConfigProjectionWriter.findDeclaredHashes()
            for ((key, envValue) in envValues) {
                let hash = ConfigValueFingerprint.sha256Hex(envValue)
                let stored = storedHashes.get(key) ?? ""
                if (stored == hash) {
                    continue
                }
                let detail = ConfigSyncDetail()
                detail.envKey = key
                detail.envValue = SensitiveKeyRule.maskIfSensitive(key, envValue)
                detail.syncAction = "scheduledUpdate"
                result.totalCount++
                if (this.projectKey(key, envValue, WriteSource.SyncJob, true)) {
                    detail.success = true
                    result.successCount++
                } else {
                    detail.success = false
                    detail.errorMessage = Some("projection refresh failed")
                    result.failedCount++
                }
                result.details.add(detail)
            }
            if (result.totalCount > 0) {
                LogUtils.info("ConfigSyncHandler", "Scheduled sync: ${result.successCount}/${result.totalCount} updated")
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncHandler", "Scheduled sync failed: ${e.message}")
        }
        result
    }

    /**
     * 冲突消解 —— 敏感键一律返回统一掩码。
     *
     * 敏感密钥绝不落明文进 `config` 表（真值唯一归属是 `.env` 与大模型通道的 `llm_channel` 表）。
     *
     * 参数:
     *   - envKey: 键名
     *   - envValue: `.env` 里的真值
     *   - dbValue: 库里的值
     *
     * 返回:
     *   - String: 敏感键返回 `***`；否则返回 `envValue`
     */
    public func resolveConflict(envKey: String, envValue: String, dbValue: String): String {
        if (SensitiveKeyRule.isSensitive(envKey)) {
            return SensitiveKeyRule.MASK
        }
        envValue
    }

    /**
     * 把 `.env` 里的全部键投影进 `config` 表（三态列 + 指纹一并写入）。
     *
     * 参数:
     *   - source: 写入来源
     *   - pendingRestart: 生效投影是否尚未采用新值
     *
     * 返回:
     *   - ConfigSyncReport: 投影汇总（逐键明细）
     */
    private func projectEnvValues(source: WriteSource, pendingRestart: Bool): ConfigSyncReport {
        let result = ConfigSyncReport()
        try {
            let envPath = envFileService.getEnvFilePath()
            LogUtils.info("ConfigSyncHandler", "Config sync: checking .env file at: ${envPath}")
            if (!envFileService.envFileExists(envPath)) {
                LogUtils.warn("ConfigSyncHandler", ".env file not found: ${envPath}")
                return result
            }
            let envValues = envFileService.readAllEnvValues(envPath)
            LogUtils.info("ConfigSyncHandler", "Read ${envValues.size} config items from .env file")
            for ((key, value) in envValues) {
                let detail = ConfigSyncDetail()
                detail.envKey = key
                detail.envValue = SensitiveKeyRule.maskIfSensitive(key, value)
                detail.syncAction = "project"
                result.totalCount++
                if (this.projectKey(key, value, source, pendingRestart)) {
                    detail.success = true
                    result.successCount++
                } else {
                    detail.success = false
                    detail.errorMessage = Some("projection refresh failed")
                    result.failedCount++
                }
                result.details.add(detail)
            }
            LogUtils.info("ConfigSyncHandler", "Config sync completed: ${result.successCount}/${result.totalCount} succeeded")
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncHandler", "Config sync failed: ${e.message}")
        }
        result
    }

    /**
     * 单键投影：把 `.env` 的真值写进 `config` 表展示投影。
     *
     * 三态列（`declared_value` / `effective_value` / `pending_restart`）与指纹列
     * （`declared_hash`）在同一次 upsert 里写全，避免"值更新了但三态没跟上"的半截状态。
     *
     * 参数:
     *   - envKey: 键名
     *   - realValue: `.env` 里的真值
     *   - source: 写入来源
     *   - pendingRestart: 生效投影是否尚未采用新值
     *
     * 返回:
     *   - Bool: 投影是否成功
     */
    private func projectKey(envKey: String, realValue: String, source: WriteSource, pendingRestart: Bool): Bool {
        let sensitive = SensitiveKeyRule.isSensitive(envKey)
        let displayValue = SensitiveKeyRule.maskValue(realValue, sensitive)
        let hash = ConfigValueFingerprint.sha256Hex(realValue)
        ConfigProjectionWriter.upsert(
            envKey: envKey,
            displayValue: displayValue,
            declaredHash: hash,
            sensitive: sensitive,
            writeSource: source.toDbValue(),
            pendingRestart: pendingRestart,
            syncStatus: "synced",
            operatorId: None<String>
        )
    }
}
