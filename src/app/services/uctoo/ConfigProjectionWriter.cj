/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.{HashMap, ArrayList}
import std.time.DateTime
import f_orm.*
import magic.app.models.uctoo.ConfigPO
import magic.app.services.sync.context.SyncContext
import magic.app.services.sync.model.{SyncDirection, TriggerSource}
import magic.log.LogUtils

/**
 * `config` 表「展示投影」的统一写入器。
 *
 * ## 定位
 *
 * 配置项有三层落点，职责互不重叠：
 *
 * | 层 | 载体 | 真值归属 |
 * |---|---|---|
 * | 声明层 | `.env` | ✅ 唯一归属 |
 * | 展示投影 | `config` 表 | ❌ 敏感项只存 `***` |
 * | 生效投影 | 进程内 Config | 由热刷新 / 重启更新 |
 *
 * 本类只负责**展示投影**的写入，把三态列（`declared_value` /
 * `effective_value` / `pending_restart`）、指纹列（`declared_hash`）与
 * 同步元数据（`source_path` / `sync_status` / `last_sync_at` / `write_source`）
 * 在**同一处**写全，避免出现「值更新了但三态没跟上」这类半截状态。
 *
 * ## 为什么用原生 SQL 而不是 DAO
 *
 * 三态列与指纹列由 `sql/incremental/20261130_config_sync_metadata.sql` 新增，
 * `ConfigPO` / `ConfigDAO` 要等 crudgen 重生成后才有对应字段。
 * 走原生 SQL（`ON CONFLICT` 幂等 upsert）可以让本工程在 DDL 落地后立即可用，
 * 不被代码生成节奏卡住；重生成完成后二者语义一致（都是按 `env_key` 幂等写）。
 *
 * ## 软删键复活
 *
 * 唯一索引 `idx_config_env_key` 的谓词是 `WHERE env_key IS NOT NULL`（**含软删行**），
 * 所以同一个 `env_key` 若曾被软删，直接 insert 会撞唯一索引。
 * 故此处用 `ON CONFLICT (env_key) DO UPDATE` 并显式 `deleted_at = null` ——
 * 复活软删行，而不是新插一行、也不是 DROP 索引改谓词（D4）。
 *
 * ⚠️ `ON CONFLICT` 的冲突目标必须**带上索引谓词**：
 * `ON CONFLICT (env_key) WHERE env_key IS NOT NULL DO UPDATE`。
 * 少写这个 `WHERE` 时，PostgreSQL 无法推断出部分唯一索引
 * `idx_config_env_key`，会直接报
 * `there is no unique or exclusion constraint matching the ON CONFLICT specification`。
 *
 * ## 无状态
 *
 * 本类无实例状态，所有方法都是静态的，可安全并发调用。
 */
public class ConfigProjectionWriter {
    public init() {}

    /**
     * 按 `env_key` 幂等写入一行展示投影（三态列 + 指纹 + 同步元数据一次写全）。
     *
     * ## 三态语义（design §3.6）
     *
     * - `declared_value`：声明层（`.env`）的值，敏感键写掩码 `***`；
     * - `effective_value`：生效投影的值，**仅在投影刷新成功后**才更新为声明值；
     * - `pending_restart`：声明值已变、生效投影尚未采用 ⇒ `true`。
     *
     * 状态只在 `declared → effective` 或 `declared → pending_restart` 之间**单向**流转，
     * 禁止从 `effective` 无依据回退（EARS-003-04/06）。
     *
     * ## `pending_restart` 与 `sync_status` 正交
     *
     * - `pending_restart` 表「生效投影是否已采用新值」；
     * - `sync_status` 表「展示投影本身是否已同步成功」。
     *
     * 两者互不推导，启动对账只重置前者、不动后者。
     *
     * ## 三态判定绝不读时间戳
     *
     * 本方法的所有状态取值都由入参显式给出（`pendingRestart` / `syncStatus`），
     * **不**依据 `last_sync_at` / `last_synced_at` 推断（EARS-003-06 / G5）。
     * `last_sync_at` 只作为「同步动作发生时刻」的记录。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - displayValue: 展示形态的值（敏感键传 `***`，非敏感键传真值）
     *   - declaredHash: 真值指纹（`SHA256(真值)` 十六进制串）
     *   - sensitive: 该键是否敏感
     *   - writeSource: 写入来源（`WriteSource.toDbValue()` 的 DB 形态）
     *   - pendingRestart: 生效投影是否尚未采用新值
     *   - syncStatus: 展示投影同步状态（synced / pending / error）
     *   - operatorId: 操作人 UUID；非 UUID 的来源标识与无操作人场景传 `None`
     *
     * 返回:
     *   - Bool: 投影是否写入成功
     */
    public static func upsert(
        envKey!: String,
        displayValue!: String,
        declaredHash!: String,
        sensitive!: Bool,
        writeSource!: String,
        pendingRestart!: Bool,
        syncStatus!: String,
        operatorId!: Option<String>
    ): Bool {
        try {
            let now = DateTime.now()
            let configType = if (sensitive) { "password" } else { "string" }
            let executor = ORM.executor()

            // 用 SyncContext 包裹：让 AOP 拦截器识别出「这是同步框架内部的投影写」，
            // 从而跳过「投影写完再触发一次反向同步」的回环（REL-6）。
            // 若当前线程已在外层 SyncContext 内，则沿用外层上下文，不覆盖也不退出。
            let outerPresent = SyncContext.isPresent()
            if (!outerPresent) {
                SyncContext.enter(SyncContext(
                    TriggerSource.Business,
                    SyncDirection.FileSystemToDB,
                    "config",
                    envKey
                ))
            }

            try {
                executor.setSql('''
                    insert into config(
                        name, parent_id, component, "key", value, status, creator,
                        created_at, updated_at, deleted_at, env_key,
                        config_group, config_type, is_sensitive, default_value,
                        validation_rule, description, display_order, editable,
                        last_synced_at,
                        source_path, sync_status, last_sync_at,
                        declared_value, effective_value, pending_restart,
                        declared_hash, write_source
                    ) values(
                        ${sqlBind(executor, envKey)}, null, '', ${sqlBind(executor, envKey)},
                        ${sqlBind(executor, displayValue)}, 1, ${sqlBind(executor, operatorId)},
                        ${sqlBind(executor, now)}, ${sqlBind(executor, now)}, null, ${sqlBind(executor, envKey)},
                        'other', ${sqlBind(executor, configType)}, ${sqlBind(executor, sensitive)}, null,
                        null, null, 0, true,
                        ${sqlBind(executor, now)},
                        ${sqlBind(executor, envKey)}, ${sqlBind(executor, syncStatus)}, ${sqlBind(executor, now)},
                        ${sqlBind(executor, displayValue)}, ${sqlBind(executor, displayValue)}, ${sqlBind(executor, pendingRestart)},
                        ${sqlBind(executor, declaredHash)}, ${sqlBind(executor, writeSource)}
                    )
                    on conflict (env_key) where env_key is not null do update set
                        value = excluded.value,
                        config_type = excluded.config_type,
                        is_sensitive = excluded.is_sensitive,
                        deleted_at = null,
                        last_synced_at = excluded.last_synced_at,
                        source_path = excluded.source_path,
                        sync_status = excluded.sync_status,
                        last_sync_at = excluded.last_sync_at,
                        declared_value = excluded.declared_value,
                        effective_value = excluded.effective_value,
                        pending_restart = excluded.pending_restart,
                        declared_hash = excluded.declared_hash,
                        write_source = excluded.write_source,
                        updated_at = excluded.updated_at
                ''').update
            } finally {
                if (!outerPresent) {
                    SyncContext.exit()
                }
            }
            true
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Failed to upsert projection for ${envKey}: ${e.message}")
            false
        }
    }

    /**
     * 读出全部配置行已存的真值指纹（`env_key` → `declared_hash`）。
     *
     * ## 用途
     *
     * 变更检测：比对 `.env` 真值指纹与库内指纹。
     * 敏感键在库里存的是掩码 `***`，**只有指纹能让它参与"变没变"的判定**。
     *
     * ## 退化行为
     *
     * 读不到 / 查询失败时返回**空表**，调用方据此按"全部视为已变更"处理 ——
     * 退化行为与改造前一致（宁可多写一次，不可漏同步）。
     *
     * 返回:
     *   - HashMap<String, String>: `env_key` → `declared_hash`
     */
    public static func findDeclaredHashes(): HashMap<String, String> {
        let result = HashMap<String, String>()
        try {
            let executor = ORM.executor()
            let rows = executor.setSql('''
                select env_key, coalesce(declared_hash, '') as declared_hash
                from config
                where env_key is not null and deleted_at is null
            ''').mapList()
            for (row in rows) {
                let envKey = ConfigProjectionWriter.asText(row.get("env_key"))
                if (envKey.isEmpty()) {
                    continue
                }
                let hash = ConfigProjectionWriter.asText(row.get("declared_hash"))
                if (hash.isEmpty()) {
                    continue
                }
                result[envKey] = hash
            }
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Failed to load declared hashes: ${e.message}")
        }
        result
    }

    /**
     * 把 `mapList()` 返回的 `Any` 值转成字符串。
     *
     * 列可能是可空的（驱动按 `Option<String>` 回填），故两种形态都要认。
     *
     * 参数:
     *   - value: map 取出的值
     *
     * 返回:
     *   - String: 字符串形态；无法识别时返回空串
     */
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

    /**
     * 启动全量对账：把所有 `env_key IS NOT NULL` 的行复位为「声明值即生效值」。
     *
     * ## 为什么需要这一步（N1）
     *
     * `SyncManager.syncAll()` 的主循环**只对 `detectChanges()` 产出的 changes 调 handler**，
     * 指纹未变的存量键不会进入 handler。于是上一运行期写入留下的
     * `pending_restart = true` 会一直残留，重启后管理页仍显示"需重启生效"。
     *
     * 本方法是一次性全量复位，覆盖「指纹未变的存量键」这一盲区，
     * 与 handler 内 `TriggerSource.Startup` 分支（「进入 handler 的有变更键」）**互补**。
     *
     * ## 安全边界
     *
     * - 语句不引入真值：敏感键的 `declared_value` / `effective_value` 两列本就都是 `***`；
     * - 不动 `sync_status`（与 `pending_restart` 正交，D1）；
     * - 不动 `value` 列（展示投影的值由 upsert 负责）；
     * - 不读任何时间戳来推断状态。
     *
     * ## 时序约束（关键）
     *
     * 必须在异步 `syncAll(Startup)` 的**逐键投影全部完成后**串行执行，
     * 否则先被复位的 `pending_restart` 会被随后完成的投影再次置 `true`，
     * N1 以"偶发竞态"形式复发。
     *
     * 返回:
     *   - Int64: 被复位的行数；失败返回 -1
     */
    public static func reconcileEffective(): Int64 {
        try {
            let executor = ORM.executor()
            executor.setSql('''
                update config set
                    effective_value = declared_value,
                    pending_restart = false
                where env_key is not null
            ''').update
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Startup reconcile failed: ${e.message}")
            -1
        }
    }

    /**
     * 只更新展示元数据（**绝不碰 `value` / 三态 / 指纹**）。
     *
     * ## 为什么单独开一个方法
     *
     * 管理页 CRUD 收敛（T-014）后，`env_key` 非空的配置项走 Gateway 写值：
     * 值只经 `.env` → Gateway → 投影这一条路。但管理页表单除值之外还带
     * 名称、分组、描述、展示顺序等**展示元数据**，这些仍然要落 `config` 表。
     *
     * 既有 DAO 的 `updateConfig(entity)` 会把整行所有列一起写，
     * 其中包含 `value` —— 直接用它会把**真值**写进 `config` 表（敏感键明文泄漏），
     * 也等于绕过了 Gateway 的掩码。本方法因此只写元数据列，值列完全不进 SET 子句。
     *
     * ## 合并语义
     *
     * 与既有 `ConfigService.update()` 的合并口径保持一致：
     * 空串字段不覆盖、`None` 字段不覆盖（表单没填的字段保持库中原值）。
     *
     * ## 刻意不写的列
     *
     * - `value` / `declared_value` / `effective_value` / `pending_restart` / `declared_hash`：
     *   值与三态归 Gateway 与投影写入口；
     * - `is_sensitive`：敏感判定唯一源是 `SensitiveKeyRule`，不接受表单覆盖；
     * - `config_type`：由 Gateway 按敏感性派生（`password` / `string`），避免两处打架。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - entity: 表单实体（只取其中的展示元数据字段）
     *
     * 返回:
     *   - Bool: 是否写入成功（无对应行也算失败，由调用方决定是否报错）
     */
    public static func updateMetadata(envKey!: String, entity!: ConfigPO): Bool {
        try {
            let executor = ORM.executor()
            let sets = ArrayList<String>()
            if (entity.name.size > 0) {
                sets.add("name = ${sqlBind(executor, entity.name)}")
            }
            if (entity.parentId.isSome()) {
                sets.add("parent_id = ${sqlBind(executor, entity.parentId)}")
            }
            if (entity.component.size > 0) {
                sets.add("component = ${sqlBind(executor, entity.component)}")
            }
            if (entity.key.size > 0) {
                sets.add("\"key\" = ${sqlBind(executor, entity.key)}")
            }
            sets.add("status = ${sqlBind(executor, entity.status)}")
            if (entity.configGroup.isSome()) {
                sets.add("config_group = ${sqlBind(executor, entity.configGroup)}")
            }
            if (entity.defaultValue.isSome()) {
                sets.add("default_value = ${sqlBind(executor, entity.defaultValue)}")
            }
            if (entity.validationRule.isSome()) {
                sets.add("validation_rule = ${sqlBind(executor, entity.validationRule)}")
            }
            if (entity.description.isSome()) {
                sets.add("description = ${sqlBind(executor, entity.description)}")
            }
            if (entity.displayOrder.isSome()) {
                sets.add("display_order = ${sqlBind(executor, entity.displayOrder)}")
            }
            if (entity.editable.isSome()) {
                sets.add("editable = ${sqlBind(executor, entity.editable)}")
            }
            sets.add("updated_at = ${sqlBind(executor, DateTime.now())}")

            let setClause = String.join(sets.toArray(), delimiter: ", ")
            let affected = executor.setSql(
                "update config set ${setClause} where env_key = ${sqlBind(executor, envKey)} and env_key is not null"
            ).update
            affected > 0
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Failed to update metadata for ${envKey}: ${e.message}")
            false
        }
    }

    /**
     * 软删除展示投影行（`deleted_at = now`）。
     *
     * `Gateway.unset()` 的语义是「真删 `.env` 键行 + config 软删」
     * （design §6.1 `unset` 行），本方法负责后半句。
     *
     * 只软删、不硬删：唯一索引 `idx_config_env_key` 的谓词含软删行，
     * 保留软删行意味着该 `env_key` 仍占唯一位；后续重新写入同一键时
     * 由 `upsert()` 走 `ON CONFLICT ... DO UPDATE` 复活该行（不新增重复行，REL-5）。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *
     * 返回:
     *   - Bool: 是否标记成功（库里没有该键也算成功 —— 声明层已删干净即可）
     */
    public static func softDeleteByEnvKey(envKey: String): Bool {
        try {
            let executor = ORM.executor()
            executor.setSql('''
                update config set
                    deleted_at = ${sqlBind(executor, DateTime.now())},
                    updated_at = ${sqlBind(executor, DateTime.now())}
                where env_key = ${sqlBind(executor, envKey)} and deleted_at is null
            ''').update
            true
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Failed to soft delete projection for ${envKey}: ${e.message}")
            false
        }
    }

    /**
     * 把已有投影行标记为同步失败（design §3.2.2 步骤 7）。
     *
     * 只改 `sync_status`，**不碰 value / declared_value / effective_value** ——
     * 投影失败时保留最后一次成功的值，避免把空值或真值写进展示投影。
     * 库里没有该键时也算成功（无行可标）。
     */
    /**
     * 单键生效投影复位（P2 热刷新成功后调用）。
     *
     * 与 `reconcileEffective()` 的整表复位不同，本方法只清一个键：
     * 热刷新命中白名单且 reload 成功后，把该键的
     * `effective_value = declared_value`、`pending_restart = false`（design §3.6）。
     * 两个字段与 `sync_status` 正交，本方法不碰后者。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *
     * 返回:
     *   - Bool: 是否命中并更新了一行
     */
    public static func markEffective(envKey: String): Bool {
        try {
            let executor = ORM.executor()
            let affected = executor.setSql('''
                update config set
                    effective_value = declared_value,
                    pending_restart = false
                where env_key = ${sqlBind(executor, envKey)} and deleted_at is null
            ''').update
            affected > 0
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter.markEffective failed for ${envKey}: ${e.message}")
            false
        }
    }

    public static func markSyncError(envKey: String): Bool {
        try {
            let executor = ORM.executor()
            executor.setSql('''
                update config set
                    sync_status = 'error',
                    updated_at = ${sqlBind(executor, DateTime.now())}
                where env_key = ${sqlBind(executor, envKey)} and deleted_at is null
            ''').update
            true
        } catch (e: Exception) {
            LogUtils.error("ConfigProjectionWriter", "Failed to mark sync error for ${envKey}: ${e.message}")
            false
        }
    }
}
