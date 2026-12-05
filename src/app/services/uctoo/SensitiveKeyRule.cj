/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

/**
 * 敏感配置键判定与掩码规则 —— 全工程唯一判定点（Single Source of Truth）。
 *
 * 背景（2026-10-14 复盘 / system-config-sync-v1 立项）：
 * 敏感判定此前散落多处且口径不一 —— `ConfigSyncHandler.isSensitiveKey()`（私有）、
 * `ConfigService.maskSensitiveValue()`（第二套掩码实现，格式为 前4+****+后4），
 * 导致同一把密钥在不同链路被写成不同形态。本类把这三件事收敛到一处：
 *
 *   1. **判定**：哪些键算敏感（12 关键词，与既有 `ConfigSyncHandler` 口径逐字一致，
 *      不扩大也不缩小范围，避免行为漂移）。
 *   2. **掩码**：敏感值在展示投影（`config` 表、API 响应、日志）中一律写成 `***`。
 *   3. **掩码识别**：判断一个值是不是"已经是掩码"，防止把 `***` 当成真值再写回去
 *      （这是最危险的一种错：一次误操作就会把真实密钥覆盖成 `***`）。
 *
 * 判定规则（大小写不敏感，键名转大写后做子串包含匹配）：
 *
 * ```
 * API_KEY / SECRET / PASSWORD / PASSWD / TOKEN / PRIVATE_KEY
 * ACCESS_KEY / AUTH_CORE / ENCRYPTION_KEY / ENC_KEY
 * DATABASE_URL / CONNECTION_URL
 * ```
 *
 * 边界约定：
 * - `LLM_CHANNEL_*` 前缀**不**由本类判定敏感，而是由 `ConfigWriteGateway` 显式拒绝
 *   （走大模型通道专用路径，见 REQ-SCFG-010）；两件事职责不同，不要混在一起。
 * - 敏感判定**只认键名**，不认值 —— 值的形态由掩码规则处理。
 * - 本类无状态、纯函数，可安全并发调用。
 */
public class SensitiveKeyRule {
    /** 敏感键统一掩码形态。展示投影、API 响应、日志一律用它，禁止其它形态。 */
    public static let MASK: String = "***"

    /**
     * 12 个敏感关键词（全大写）。与既有 `ConfigSyncHandler.isSensitiveKey()` 逐字一致。
     * 判定方式为「键名转大写后子串包含」，故 `MY_API_KEY_2` 这类后缀派生键同样命中。
     */
    private static let sensitiveKeywords: Array<String> = [
        "API_KEY", "SECRET", "PASSWORD", "PASSWD", "TOKEN", "PRIVATE_KEY",
        "ACCESS_KEY", "AUTH_CORE", "ENCRYPTION_KEY", "ENC_KEY",
        "DATABASE_URL", "CONNECTION_URL",
        // 以下 4 个是审计文本里的紧凑别名（OperateLogService 原有清单），
        // 并入单点后 G10「敏感判定位置数=1」才成立；判定仍是大写子串包含。
        "APIKEY", "ACCESSKEY", "AUTHORIZATION", "CREDENTIAL"
    ]

    /** 返回唯一关键词表（审计脱敏复用，防止再出现第二份清单）。 */
    public static func keywords(): Array<String> {
        sensitiveKeywords
    }

    /** 大模型通道专用配置前缀，禁止经通用配置入口写入（REQ-SCFG-010）。 */
    public static let LLM_CHANNEL_PREFIX: String = "LLM_CHANNEL_"

    public init() {}

    /**
     * 判断键名是否敏感。
     *
     * 参数:
     *   - key: 配置键名（`.env` 中的键名 / `config.env_key`）
     *
     * 返回:
     *   - Bool: 命中任一敏感关键词即为 true
     */
    public static func isSensitive(key: String): Bool {
        let upper = key.toAsciiUpper()
        for (keyword in sensitiveKeywords) {
            if (upper.contains(keyword)) {
                return true
            }
        }
        false
    }

    /**
     * 判断键名是否属于大模型通道专用配置（`LLM_CHANNEL_*` 前缀）。
     *
     * 这类键的真值来源是 `llm_channel` 表与其密钥链路，
     * 不得经通用配置写入门（`ConfigWriteGateway`）写入。
     *
     * 参数:
     *   - key: 配置键名
     *
     * 返回:
     *   - Bool: 以 `LLM_CHANNEL_` 开头（大小写不敏感）即为 true
     */
    public static func isLlmChannelKey(key: String): Bool {
        key.toAsciiUpper().startsWith(LLM_CHANNEL_PREFIX)
    }

    /**
     * 把真值转成展示形态：敏感键返回 `***`，非敏感键原样返回。
     *
     * 参数:
     *   - key: 配置键名
     *   - value: 真实值
     *
     * 返回:
     *   - String: 展示用的值
     */
    public static func maskIfSensitive(key: String, value: String): String {
        if (isSensitive(key)) {
            return MASK
        }
        value
    }

    /**
     * 把真值转成展示形态（已知敏感性时直接用，省去一次关键词匹配）。
     *
     * 参数:
     *   - value: 真实值
     *   - sensitive: 该键是否敏感
     *
     * 返回:
     *   - String: 展示用的值
     */
    public static func maskValue(value: String, sensitive: Bool): String {
        if (sensitive) {
            return MASK
        }
        value
    }

    /**
     * 判断一个值是否已经是掩码形态。
     *
     * 用于「拒收掩码入参」校验：若调用方把展示形态的 `***` 当真值回写，
     * 会把真实密钥覆盖掉 —— 必须在写入门拦截。
     *
     * 参数:
     *   - value: 待判断的值
     *
     * 返回:
     *   - Bool: 等于统一掩码 `***` 即为 true
     */
    public static func isMasked(value: String): Bool {
        value == MASK
    }
}
