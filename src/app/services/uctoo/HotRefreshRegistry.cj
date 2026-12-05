/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import magic.config.{Config as AppConfig}
import magic.log.LogUtils

/**
 * 配置热刷新注册表（system-config-sync-v1 / P2，REQ-008）。
 *
 * ## 判定标准（design §6.1 D1，3 条件同时满足）
 *
 * 1. 有可变承载：键在进程内 `Config` 以 `static var` 持有，且 reload 可重复调用；
 * 2. 无启动期固化依赖：变更不重建连接池/端口/证书，不改进程外资源；
 * 3. 非敏感键（首批）：敏感键维持"待重启"，本期不纳入。
 *
 * ## 首批白名单（4 个探活键 + 1 个注册表轮询键，写死）
 *
 * | env_key | 承载变量 | 默认值 |
 * |---|---|---|
 * | CHANNEL_PROBE_INTERVAL_SEC | Config.channelProbeInterval | 3600 |
 * | CHANNEL_PROBE_FAIL_THRESHOLD | Config.channelProbeFailThreshold | 3 |
 * | CHANNEL_PROBE_FAIL_WINDOW_SEC | Config.channelProbeFailWindow | 7200 |
 * | CHANNEL_PROBE_HISTORY_THROTTLE_SEC | Config.channelProbeHistoryThrottle | 60 |
 * | CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC | Config.channelRegistryRefreshInterval | 300 |
 *
 * ## reload 落点（避免跨类直调 private）
 *
 * `Config.parseIntEnv` 是 private，外部不可直调。这里统一调 public 的
 * `AppConfig.reloadChannelProbeSetting(envKey, envValue)` / `AppConfig.reloadChannelRegistrySetting(...)`，
 * 由它内部完成 `setEnv(真值) + parseIntEnv` 并回写 static var。
 *
 * ## 状态流转（design §3.6）
 *
 * - reload 成功 → `ConfigProjectionWriter.markEffective()` 清标记，返回 true；
 * - 未命中白名单 / reload 失败 → 保留原 effective_value 与 pending_restart=true，
 *   返回 false（管理页显示"已保存，需重启生效"）；
 * - `pending_restart` 与 `sync_status` 正交，本类不碰后者。
 */
public class HotRefreshRegistry {
    /** 首批白名单，写死（判定条件 1+2）。 */
    private static let WHITELIST: Array<String> = [
        "CHANNEL_PROBE_INTERVAL_SEC",
        "CHANNEL_PROBE_FAIL_THRESHOLD",
        "CHANNEL_PROBE_FAIL_WINDOW_SEC",
        "CHANNEL_PROBE_HISTORY_THROTTLE_SEC",
        "CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC"
    ]

    public init() {}

    /**
     * 是否可热刷新（判定条件 1+2+3 全满足）。
     *
     * 敏感键即便误入白名单也在此拦下（条件 3：首批不纳入敏感键）。
     */
    public static func canHotRefresh(envKey: String): Bool {
        if (SensitiveKeyRule.isSensitive(envKey)) {
            return false
        }
        for (key in WHITELIST) {
            if (key == envKey) {
                return true
            }
        }
        false
    }

    /**
     * 执行热刷新：注入真值 → reload 进程内 Config → 成功则清生效标记。
     *
     * 调用方必须先过 `canHotRefresh()`；本方法对非白名单键直接返回 false
     * （防御性：即使调用方漏判也不会误刷新）。
     *
     * 参数:
     *   - envKey: 白名单键名
     *   - realValue: 声明层真值（不进任何日志）
     *
     * 返回:
     *   - Bool: reload 成功且生效投影已复位
     */
    public static func refresh(envKey: String, realValue: String): Bool {
        // 热刷新失败不能影响主写入链路（EARS-SCFG-008-05）：
        // 任何异常都吞掉并返回 false，由调用方保留 pending_restart=true。
        try {
            if (!canHotRefresh(envKey)) {
                return false
            }
            let ok = match (envKey) {
                // 注册表轮询周期走自己的 reload 入口（探活键与注册表键是两套参数）。
                case "CHANNEL_REGISTRY_REFRESH_INTERVAL_SEC" =>
                    AppConfig.reloadChannelRegistrySetting(envKey, realValue)
                case _ => AppConfig.reloadChannelProbeSetting(envKey, realValue)
            }
            if (!ok) {
                LogUtils.warn("HotRefreshRegistry: reload rejected for ${envKey}")
                return false
            }
            let cleared = ConfigProjectionWriter.markEffective(envKey)
            if (!cleared) {
                // reload 成功但投影复位失败：进程已生效、库里仍标待重启。
                // 不回滚进程值（值正确），仅记日志；下次对账会纠正标记。
                LogUtils.warn("HotRefreshRegistry: reload ok but markEffective failed for ${envKey}")
            }
            true
        } catch (e: Exception) {
            LogUtils.error("HotRefreshRegistry: refresh failed for ${envKey}: ${e.message}")
            false
        }
    }
}
