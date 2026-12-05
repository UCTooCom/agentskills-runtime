package magic.app.services.sync

import magic.app.services.sync.model.{SyncResult, SyncBatchResult, TriggerSource, SyncStatusSummary, SyncEntityStatus}
import magic.app.services.sync.status.{SyncStatusManager, ConfigSyncStatus, ConfigStatusView}
import magic.log.LogUtils

public class SyncService {
    private let statusManager = SyncStatusManager()

    public init() {}

    public func syncFromFileSystem(entityType: String, sourcePath: String, entityId: String): SyncResult {
        match (SyncManager.instance) {
            case Some(manager) =>
                return manager.syncFromFileSystem(entityType, sourcePath, entityId, TriggerSource.Manual)
            case None =>
                let result = SyncResult()
                result.success = false
                result.entityType = entityType
                result.entityId = entityId
                result.message = "SyncManager not initialized"
                return result
        }
    }

    public func syncToFileSystem(entityType: String, entityId: String): SyncResult {
        match (SyncManager.instance) {
            case Some(manager) =>
                return manager.syncToFileSystem(entityType, entityId, TriggerSource.Manual)
            case None =>
                let result = SyncResult()
                result.success = false
                result.entityType = entityType
                result.entityId = entityId
                result.message = "SyncManager not initialized"
                return result
        }
    }

    public func syncAll(): SyncBatchResult {
        match (SyncManager.instance) {
            case Some(manager) =>
                return manager.syncAll(TriggerSource.Manual)
            case None =>
                let result = SyncBatchResult()
                return result
        }
    }

    public func getAgentStatus(sourcePath: String): Option<SyncEntityStatus> {
        return statusManager.getAgentStatus(sourcePath)
    }

    public func getAgentSkillStatus(sourcePath: String): Option<SyncEntityStatus> {
        return statusManager.getAgentSkillStatus(sourcePath)
    }

    public func getAgentSummary(): SyncStatusSummary {
        return statusManager.getAgentSummary()
    }

    public func getAgentSkillSummary(): SyncStatusSummary {
        return statusManager.getAgentSkillSummary()
    }

    // ---------- config 投影状态（T-028 / REQ-007） ----------

    /** 按 env_key 返回 config 单键三态；不存在返回 None。 */
    public func getConfigStatus(envKey: String): Option<ConfigStatusView> {
        return ConfigSyncStatus().getConfigStatus(envKey)
    }

    /** config 全量同步状态汇总。 */
    public func getConfigSummary(): SyncStatusSummary {
        return ConfigSyncStatus().getConfigSummary()
    }
}