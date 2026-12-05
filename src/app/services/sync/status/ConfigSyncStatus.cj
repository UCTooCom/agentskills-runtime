/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.sync.status

import std.time.DateTime
import stdx.encoding.json.{JsonObject, JsonString, JsonBool}
import f_orm.*
import magic.app.services.sync.model.SyncStatusSummary
import magic.log.LogUtils

/**
 * config 投影状态的只读查询器（system-config-sync-v1 / T-028）。
 *
 * ## 为什么要单独一个类而不是塞进 SyncStatusManager
 *
 * `SyncStatusManager` 既有方法走 DAO（AgentsDAO / AgentSkillsDAO）读实体；
 * config 的三态列是 T-003 增量 DDL 新增，`ConfigPO` 的对应字段要等 crudgen
 * 重生成才有，且 DAO 方法无 `public`（包内可见）。为避免 sync 包 import
 * `services.uctoo`（会与 uctoo → sync 形成包循环，T-025 已踩过），本类走
 * 原生 SQL 读 config 表，与 `ConfigWriteMetadata` 的做法同构。
 *
 * ## 三态字段口径（design §3.1.3 / §5.5）
 *
 * - `declared_value` / `effective_value` 对敏感键本就是 `***`，读出即掩码，安全；
 * - `pending_restart` 标"生效投影是否已采用新值"，与 `sync_status` 正交；
 * - 查询带 `deleted_at is null`，软删键视为不存在。
 */
public class ConfigSyncStatus {
    public init() {}

    /**
     * 按 env_key 返回单键三态；库中无对应行（或软删）返回 `None`。
     *
     * ## 为什么每个可空列都要 `coalesce`（踩坑记录，2026-12-02）
     *
     * pgsql 驱动的 `ColumnInfo.typeName` 只按列 OID 映射类型
     * （见 `libs/pgsql-driver/src/value.cj` 的 `cangjieTypeName`），
     * **完全不带可空信息**；f_orm 的 `toMap()` 又对每一列都调用**会抛异常**的
     * `get<T>(index)`（= `getOrNull<T>().getOrThrow()`）。两者叠加的后果是：
     *
     * - SELECT 出的列只要有一行是 NULL，`mapList()` 在该行直接抛异常；
     * - `mapList()` 是逐行 `toMap()`，**一行坏则整批抛**（前面已读的行全部丢弃）。
     *
     * `config` 表所有列在 DDL 里都可空，所以这里每列都必须用 `coalesce` 兜底。
     * `last_sync_at` 用 `epoch` 当哨兵，再用 `... is null` 标记列把
     * 「本来就没有同步时间」还原成 `None`，不改变原有对外语义。
     *
     * 参数:
     *   - envKey: `.env` 键名（即 `/sync/status/config?sourcePath=<env_key>` 的 sourcePath）
     */
    public func getConfigStatus(envKey: String): Option<ConfigStatusView> {
        try {
            let executor = ORM.executor()
            let rows = executor.setSql('''
                select coalesce(env_key, '') as env_key,
                       coalesce(sync_status, 'pending') as sync_status,
                       coalesce(declared_value, '') as declared_value,
                       coalesce(effective_value, '') as effective_value,
                       coalesce(pending_restart, false) as pending_restart,
                       coalesce(last_sync_at, 'epoch'::timestamptz) as last_sync_at,
                       (last_sync_at is null) as last_sync_at_absent,
                       coalesce(is_sensitive, false) as is_sensitive
                from config
                where env_key = ${sqlBindStatus(executor, envKey)} and deleted_at is null
                limit 1
            ''').mapList()
            for (row in rows) {
                let view = ConfigStatusView()
                view.entityId = ConfigSyncStatus.asText(row.get("env_key"))
                view.sourcePath = view.entityId
                view.syncStatus = ConfigSyncStatus.asText(row.get("sync_status"))
                if (view.syncStatus.isEmpty()) {
                    view.syncStatus = "pending"
                }
                view.declaredValue = ConfigSyncStatus.asText(row.get("declared_value"))
                view.effectiveValue = ConfigSyncStatus.asText(row.get("effective_value"))
                view.pendingRestart = ConfigSyncStatus.asBool(row.get("pending_restart"))
                view.sensitive = ConfigSyncStatus.asBool(row.get("is_sensitive"))
                // 哨兵 epoch 只是为了让驱动能安全取值；标记列为真表示本来就没有同步时间。
                if (!ConfigSyncStatus.asBool(row.get("last_sync_at_absent"))) {
                    view.lastSyncAt = ConfigSyncStatus.asDateTime(row.get("last_sync_at"))
                }
                return Some(view)
            }
            None<ConfigStatusView>
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncStatus.getConfigStatus failed: ${e.message}")
            None<ConfigStatusView>
        }
    }

    /**
     * config 全量同步状态汇总（按 sync_status 分桶）。
     *
     * design §5.3：`/sync/summary` 汇总中自动包含 config 状态。
     *
     * ## 为什么用「单行聚合」而不是「取全部行在仓颉侧分桶」
     *
     * 原实现是 `select sync_status, last_sync_at from config`（66 行）后在仓颉侧
     * 循环分桶。除了把整表搬进内存，更致命的是它踩了 `mapList()` 的坑：
     * 驱动按列 OID 报类型（不看可空性）+ f_orm `toMap()` 对每列用会抛的
     * `get<T>()` ⇒ **任意一行 `last_sync_at` 为 NULL 就整批抛异常**，
     * 汇总结果直接退化成全 0（实测 7/66 行 NULL 时 `total=0`）。
     *
     * 改法：把分桶与计数全部下沉到 SQL，**只回一行**：
     * - `count(*) filter (where ...)` 在库侧按 `sync_status` 分桶计数；
     * - `max(last_sync_at)` 取全表最近同步时间，用 `epoch` 哨兵 + `is null`
     *   标记列区分「本来就没有」（`max` 本身会忽略 NULL，但全表皆 NULL 时仍为 NULL）。
     *
     * 这样既消除了 NULL 触发的整批抛异常，也把 O(行数) 的内存搬运降为 O(1)。
     */
    public func getConfigSummary(): SyncStatusSummary {
        let summary = SyncStatusSummary()
        try {
            let executor = ORM.executor()
            let rows = executor.setSql('''
                select count(*)::int as total_count,
                       count(*) filter (where coalesce(sync_status, 'pending') = 'synced')::int as synced_count,
                       count(*) filter (where coalesce(sync_status, 'pending') = 'pending')::int as pending_count,
                       count(*) filter (where coalesce(sync_status, 'pending') = 'error')::int as error_count,
                       count(*) filter (where coalesce(sync_status, 'pending') = 'dependency_missing')::int as dependency_missing_count,
                       coalesce(max(last_sync_at), 'epoch'::timestamptz) as max_last_sync_at,
                       (max(last_sync_at) is null) as max_last_sync_at_absent
                from config
                where env_key is not null and deleted_at is null
            ''').mapList()
            for (row in rows) {
                summary.totalEntities = ConfigSyncStatus.asInt32(row.get("total_count"))
                summary.syncedCount = ConfigSyncStatus.asInt32(row.get("synced_count"))
                summary.pendingCount = ConfigSyncStatus.asInt32(row.get("pending_count"))
                summary.failedCount = ConfigSyncStatus.asInt32(row.get("error_count"))
                summary.dependencyMissingCount = ConfigSyncStatus.asInt32(row.get("dependency_missing_count"))
                // 哨兵 epoch 只是为了让驱动能安全取值；标记列为真表示全表都没有同步时间。
                if (!ConfigSyncStatus.asBool(row.get("max_last_sync_at_absent"))) {
                    summary.lastSyncAt = ConfigSyncStatus.asDateTime(row.get("max_last_sync_at"))
                }
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigSyncStatus.getConfigSummary failed: ${e.message}")
        }
        summary
    }

    // ---------- 原生 SQL 结果映射（Any → 具体类型） ----------

    /** 把 `mapList()` 的 `Any` 值转成字符串。 */
    private static func asText(value: Option<Any>): String {
        match (value) {
            case Some(raw) =>
                match (raw) {
                    case s: String => s
                    case o: Option<String> =>
                        match (o) {
                            case Some(s) => s
                            case None => ""
                        }
                    case _ => ""
                }
            case None => ""
        }
    }

    /** 把布尔列转成 Bool，无法识别时按 `false`（未刷新）。 */
    private static func asBool(value: Option<Any>): Bool {
        match (value) {
            case Some(raw) =>
                match (raw) {
                    case b: Bool => b
                    case o: Option<Bool> =>
                        match (o) {
                            case Some(b) => b
                            case None => false
                        }
                    case _ => false
                }
            case None => false
        }
    }

    /**
     * 把整数列转成 `Int32`，无法识别时按 0。
     *
     * 汇总 SQL 里的计数列都用 `count(*)::int` 显式转成 PG 的 `integer`
     * （OID 23 ⇒ 驱动报 `"Int32"`）。
     *
     * ## 两种形态都要认（上游 f_orm 修复后的必然结果）
     *
     * f_orm 上游 commit `9e3dc502` 让 `toMap()` 按 `ColumnInfo.nullable` 选访问器：
     * 可空列走 `getOrNull<T>()`。而 **PostgreSQL 协议不携带列级 NOT NULL 约束**
     * （`RowDescription` 没有这一项），故我们的驱动对所有列一律上报
     * `nullable = true`（见 `libs/pgsql-driver/src/value.cj`）。
     * ⇒ map 里的值**一律是 `Option<T>`**，不再是裸 `Int32`。
     *
     * 两种形态都匹配，是为了兼容：
     * - 修复前的 vendored 副本（裸值）；
     * - 未来驱动若能拿到真实可空性（非可空列仍走 `get<T>()` ⇒ 裸值）。
     *
     * `Int64 → Int32` 的窄化在溢出时仓颉会抛异常，而这里只是统计计数，
     * 宁可钳位也不能让整个 `/sync/summary` 挂掉，故用饱和转换。
     */
    private static func asInt32(value: Option<Any>): Int32 {
        match (value) {
            case Some(raw) =>
                match (raw) {
                    case i: Int32 => i
                    case i: Int64 => ConfigSyncStatus.saturateToInt32(i)
                    case o: Option<Int32> =>
                        match (o) {
                            case Some(i) => i
                            case None => 0
                        }
                    case o: Option<Int64> =>
                        match (o) {
                            case Some(i) => ConfigSyncStatus.saturateToInt32(i)
                            case None => 0
                        }
                    case _ => 0
                }
            case None => 0
        }
    }

    /** `Int64 → Int32` 的饱和窄化：超出范围钳到边界，而不是抛溢出异常。 */
    private static func saturateToInt32(value: Int64): Int32 {
        // `Int32.Max` / `Int32.Min` 可用（`libs/activemq4cj` 的测试代码已在用
        // `Int32.Min.toString()`），此处显式转成 Int64 再比较，避免字面量推断歧义。
        if (value > Int64(Int32.Max)) {
            return Int32.Max
        }
        if (value < Int64(Int32.Min)) {
            return Int32.Min
        }
        Int32(value)
    }

    /** 把时间列转成 `Option<DateTime>`。 */
    private static func asDateTime(value: Option<Any>): Option<DateTime> {
        match (value) {
            case Some(raw) =>
                match (raw) {
                    case d: DateTime => Some(d)
                    case o: Option<DateTime> => o
                    case _ => None
                }
            case None => None
        }
    }
}

/**
 * config 单键的完整状态视图（含三态）。
 *
 * 之所以不扩展 `SyncEntityStatus`：它是 sync 框架既有契约（design §6.1「不改」），
 * 加字段会影响 agent/agent_skill 两类的既有响应面。这里用独立视图类隔离。
 */
public class ConfigStatusView {
    public var entityType: String = "config"
    public var entityId: String = ""
    public var sourcePath: String = ""
    public var syncStatus: String = "pending"
    public var lastSyncAt: Option<DateTime> = None
    public var declaredValue: String = ""
    public var effectiveValue: String = ""
    public var pendingRestart: Bool = false
    public var sensitive: Bool = false

    public init() {}

    public func toJson(): String {
        let obj = JsonObject()
        obj.put("entityType", JsonString(entityType))
        obj.put("entityId", JsonString(entityId))
        obj.put("sourcePath", JsonString(sourcePath))
        obj.put("syncStatus", JsonString(syncStatus))
        obj.put("declaredValue", JsonString(declaredValue))
        obj.put("effectiveValue", JsonString(effectiveValue))
        obj.put("pendingRestart", JsonBool(pendingRestart))
        obj.put("sensitive", JsonBool(sensitive))
        match (lastSyncAt) {
            case Some(ts) => obj.put("lastSyncAt", JsonString(ts.toString()))
            case None => ()
        }
        obj.toJsonString()
    }
}

/** Service 层原生 SQL 的参数绑定（同 ConfigWriteMetadata / SqlBindHelper 口径）。 */
private func sqlBindStatus(executor: SqlExecutor, value: String): String {
    executor.add(value)
    '?'
}
