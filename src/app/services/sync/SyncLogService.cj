package magic.app.services.sync

import std.collection.ArrayList
import std.time.DateTime
import f_orm.*
import f_orm.sql.Pagination
import magic.app.dao.uctoo.SyncLogDAO
import magic.app.models.uctoo.SyncLogPO
import magic.log.LogUtils

public class SyncLogService {
    public init() {}

    /**
     * 写一条同步日志。
     *
     * `creator` 固定写 `None`（SQL NULL）：本方法面向同步框架内部触发
     * （定时扫描、启动投影），没有自然人操作人。
     * **不要**在此写死非 UUID 字符串 —— `sync_log.creator` 是 `uuid` 列
     * （`sql/uctooDB.sql:7366`），写入非 UUID 会被 DB 拒绝，
     * 且异常被 catch 吞掉后日志会**静默丢失**（这是本方法的历史缺陷）。
     * 需要记录操作人的场景请用 `createLogWithCreator()`。
     */
    public func createLog(
        entityType: String,
        sourcePath: String,
        operation: String,
        direction: String,
        status: String,
        message: Option<String>,
        errorDetail: Option<String>,
        syncSource: String,
        durationMs: Option<Int32>
    ): String {
        this.createLogWithCreator(
            entityType: entityType,
            sourcePath: sourcePath,
            operation: operation,
            direction: direction,
            status: status,
            message: message,
            errorDetail: errorDetail,
            syncSource: syncSource,
            durationMs: durationMs,
            creator: None<String>
        )
    }

    /**
     * 写一条同步日志（可指定操作人）。
     *
     * 参数:
     *   - creator: 操作人 UUID；非用户入口（PC/启动/定时）传 `None`
     *
     * 其余参数同 `createLog()`。
     *
     * 返回:
     *   - String: 新记录 id；失败返回空串（失败原因已打日志，不抛出）
     */
    public func createLogWithCreator(
        entityType!: String,
        sourcePath!: String,
        operation!: String,
        direction!: String,
        status!: String,
        message!: Option<String>,
        errorDetail!: Option<String>,
        syncSource!: String,
        durationMs!: Option<Int32>,
        creator!: Option<String>
    ): String {
        try {
            let po = SyncLogPO()
            po.entityType = entityType
            po.sourcePath = sourcePath
            po.operation = operation
            po.direction = direction
            po.status = status
            po.message = message
            po.errorDetail = errorDetail
            po.syncSource = syncSource
            po.durationMs = durationMs
            po.creator = creator
            po.createdAt = Some(DateTime.now())
            po.updatedAt = Some(DateTime.now())
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.insertSyncLog(po)
            }
            return ""
        } catch (e: Exception) {
            LogUtils.error("SyncLogService.createLog failed: ${e.message}")
            return ""
        }
    }

    public func getLogById(id: String): Option<SyncLogPO> {
        try {
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.findSyncLogById(id)
            }
            return None
        } catch (_: Exception) {
            return None
        }
    }

    public func getLogsByEntityType(entityType: String, page: Int64, size: Int64): Pagination<SyncLogPO> {
        try {
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.findSyncLogByDynamicCondition(
                    "entity_type = '${entityType}'",
                    "created_at DESC",
                    page,
                    size
                )
            }
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        } catch (_: Exception) {
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        }
    }

    public func getLogsBySourcePath(sourcePath: String, page: Int64, size: Int64): Pagination<SyncLogPO> {
        try {
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.findSyncLogByDynamicCondition(
                    "source_path = '${sourcePath}'",
                    "created_at DESC",
                    page,
                    size
                )
            }
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        } catch (_: Exception) {
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        }
    }

    public func getRecentLogs(page: Int64, size: Int64): Pagination<SyncLogPO> {
        try {
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.findSyncLogByDynamicCondition(
                    "",
                    "created_at DESC",
                    page,
                    size
                )
            }
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        } catch (_: Exception) {
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        }
    }

    /**
     * 查失败日志。
     *
     * 口径统一为 DDL 注释的 `failed`（`sql/uctooDB.sql:7372`
     * `COMMENT ON COLUMN "sync_log"."status" IS '状态: success, failed'`），
     * 并**兼容历史 `error` 数据**：早期实现写死查询 `status = 'error'`，
     * 而写入侧用的是 `failed` —— 两边对不上，失败日志一直是查不出来的。
     * 这里用 `IN ('failed','error')` 同时覆盖两种历史写法。
     */
    public func getFailedLogs(page: Int64, size: Int64): Pagination<SyncLogPO> {
        try {
            let syncLogDAO = ORM.executor() as SyncLogDAO
            if (let Some(dao) <- syncLogDAO) {
                return dao.findSyncLogByDynamicCondition(
                    "status in ('failed', 'error')",
                    "created_at DESC",
                    page,
                    size
                )
            }
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        } catch (_: Exception) {
            return Pagination<SyncLogPO>(page: page, size: size, rows: 0, list: ArrayList<SyncLogPO>())
        }
    }
}
