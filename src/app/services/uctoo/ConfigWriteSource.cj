/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

/**
 * 配置写入来源枚举 —— `config.write_source` 列的取值域。
 *
 * 与 `sync_log.sync_source` 的区别（两者同源可追溯，但职责不同）：
 * - `write_source`：记录「这次写入从哪个技术入口来」，**按行**存在 `config` 表上，
 *   管理页无需 join 就能显示来源。
 * - `sync_log.sync_source`：记录「这次操作的审计类别」（business / sync_system / manual / startup），
 *   存在审计表里，是历史与操作人的权威载体。
 *
 * **所有写库点只取 `toDbValue()` 的结果，禁止直接存枚举名** —— 枚举名是 PascalCase，
 * DB 约定是全小写，直接存枚举名会造成两个入口写出的值不一致、无法比对。
 */
public enum WriteSource {
    /** 人工直接改 `.env`（历史记录 / 存量回填值）。当前无 Gateway 直接产生入口，保留用于存量与兼容。 */
    | ManualFileEdit
    /** PC 客户端 `env-generator` 写入。PC 侧现行只做本地 merge、不写 config 投影，保留用于兼容既有 DB 值。 */
    | PcEnvGenerator
    /** 管理页表内 CRUD（`env_key` 为 NULL 的存量 UI 配置项）。当前无新产生入口，保留用于兼容。 */
    | AdminCrud
    /** API 入口：`POST /config/key/:key` 等。 */
    | Api
    /** CLI 入口：`config set` / `config unset`。 */
    | Cli
    /** 导入入口：`/config/import`。 */
    | Import
    /** 批量入口：`/config/batch`。 */
    | Batch
    /** 启动期投影：`syncAll(Startup)` 与 `reconcileStartup()`。非用户入口。 */
    | Startup
    /** 定时同步任务：`SyncScanJob` 触发的投影。非用户入口。 */
    | SyncJob
}

/**
 * 写入来源 → DB 字符串映射（9 值，全小写）。
 *
 * 补齐了 DB 列注释原先缺失的 `sync_job`；`admin_crud` / `pc_env_generator` /
 * `manual_file` 三个值当前无新产生入口，属历史/兼容保留，不得因"暂时没人用"就删掉
 * —— 存量数据里已有这些值，删枚举会让历史行的语义无处对照。
 */
extend WriteSource {
    /**
     * 转为写入 `config.write_source` 的 DB 字符串。
     *
     * 返回:
     *   - String: 全小写来源标识
     */
    public func toDbValue(): String {
        match (this) {
            case WriteSource.ManualFileEdit => "manual_file"
            case WriteSource.PcEnvGenerator => "pc_env_generator"
            case WriteSource.AdminCrud => "admin_crud"
            case WriteSource.Api => "api"
            case WriteSource.Cli => "cli"
            case WriteSource.Import => "import"
            case WriteSource.Batch => "batch"
            case WriteSource.Startup => "startup"
            case WriteSource.SyncJob => "sync_job"
        }
    }

    /**
     * 转为 `sync_log.sync_source` 的审计类别。
     *
     * 返回:
     *   - String: business / sync_system / manual / startup
     */
    public func toSyncSource(): String {
        match (this) {
            case WriteSource.ManualFileEdit => "manual"
            case WriteSource.Startup => "startup"
            case WriteSource.SyncJob => "sync_system"
            case _ => "business"
        }
    }
}

/**
 * 写入来源 —— 枚举与既有调用点字符串之间的映射。
 *
 * 既有代码用 `channel: String` 传来源（实际取值 `"api"` / `"cli"` / `"import"`），
 * 收敛到 Gateway 时需要一个确定的口径，不能各处随手造字符串。
 */
public class ConfigWriteSource {
    public init() {}

    /**
     * 把既有调用点的 `channel` 字符串映射为 `WriteSource`。
     *
     * 参数:
     *   - channel: 来源标识（大小写不敏感）
     *
     * 返回:
     *   - WriteSource: 映射结果；无法识别时按 `Api` 处理（用户入口语义最接近）
     */
    public static func fromChannelTag(channel: String): WriteSource {
        let tag = channel.toAsciiLower()
        match (tag) {
            case "api" => WriteSource.Api
            case "cli" => WriteSource.Cli
            case "import" => WriteSource.Import
            case "batch" => WriteSource.Batch
            case "admin_crud" => WriteSource.AdminCrud
            case "pc_env_generator" => WriteSource.PcEnvGenerator
            case "manual_file" => WriteSource.ManualFileEdit
            case "startup" => WriteSource.Startup
            case "sync_job" => WriteSource.SyncJob
            case _ => WriteSource.Api
        }
    }
}

/**
 * 单键写入项（批量写入口用）。
 */
public class ConfigWriteItem {
    /** `.env` 键名。 */
    public var envKey: String = ""
    /** 真实值（非展示形态）。 */
    public var value: String = ""

    public init() {}

    /**
     * 构造函数。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - value: 真实值
     */
    public init(envKey: String, value: String) {
        this.envKey = envKey
        this.value = value
    }
}

/**
 * 单键写入结果。
 *
 * **展示形态约定**：`declaredValue` / `effectiveValue` 对敏感键一律是 `***`，
 * 绝不携带真值 —— 本对象会直接进 API 响应与审计消息。
 */
public class ConfigWriteResult {
    /** `.env` 键名。 */
    public var envKey: String = ""
    /** 声明值展示形态（敏感项为 `***`）。 */
    public var declaredValue: String = ""
    /** 生效值展示形态（敏感项为 `***`）。 */
    public var effectiveValue: String = ""
    /** 声明值尚未生效、需重启时才为 true。 */
    public var pendingRestart: Bool = false
    /** 该键是否为敏感键。 */
    public var sensitive: Bool = false
    /** 投影同步状态：pending / synced / error。 */
    public var syncStatus: String = "pending"
    /** 结果说明（不得拼接真值）。 */
    public var message: String = ""
    /** 写入来源（DB 字符串形态，全小写）。 */
    public var writeSource: String = ""

    public init() {}

    /**
     * 构造函数。
     *
     * 参数:
     *   - envKey: `.env` 键名
     */
    public init(envKey: String) {
        this.envKey = envKey
    }
}
