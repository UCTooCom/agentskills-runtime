/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.models.uctoo

//#region AutoCreateCode

import std.time.DateTime
import f_orm.macros.{QueryMappersGenerator, ORMField}
import f_data.macros.DataAssist
import f_data.{ObjectData, Data, DataConversionFlag, ObjectFields, MutableField, DataObject, f_data_tryFromData}
import f_orm.*
import json4cj.JsonValueSerializable
import stdx.encoding.json.{JsonValue, JsonObject, JsonArray, JsonString, JsonInt, JsonFloat, JsonBool, JsonNull}

/**
 * ConfigPO - config表持久化对象
 * 
 * 对应数据库表: config
 * 遵循UCTOO V4 ORM规范
 */
@DataAssist[fields]
@QueryMappersGenerator["config"]
public class ConfigPO {
        @ORMField['id']
    public var id: String = ""

        @ORMField['name']
    public var name: String = ""

        @ORMField['parent_id']
    public var parentId: Option<String> = None<String>

        @ORMField['component']
    public var component: String = ""

        @ORMField['key']
    public var key: String = ""

        @ORMField['value']
    public var value: Option<String> = None<String>

        @ORMField['status']
    public var status: Int32 = 0

        @ORMField['creator']
    public var creator: Option<String> = None<String>

        @ORMField['created_at']
    public var createdAt: DateTime = DateTime.now()

        @ORMField['updated_at']
    public var updatedAt: DateTime = DateTime.now()

        @ORMField['deleted_at']
    public var deletedAt: Option<DateTime> = None<DateTime>

        @ORMField['env_key']
    public var envKey: Option<String> = None<String>

        @ORMField['config_group']
    public var configGroup: Option<String> = None<String>

        @ORMField['config_type']
    public var configType: Option<String> = None<String>

        @ORMField['is_sensitive']
    public var isSensitive: Option<Bool> = None<Bool>

        @ORMField['default_value']
    public var defaultValue: Option<String> = None<String>

        @ORMField['validation_rule']
    public var validationRule: Option<String> = None<String>

        @ORMField['description']
    public var description: Option<String> = None<String>

        @ORMField['display_order']
    public var displayOrder: Option<Int32> = None<Int32>

        @ORMField['editable']
    public var editable: Option<Bool> = None<Bool>

        @ORMField['last_synced_at']
    public var lastSyncedAt: Option<DateTime> = None<DateTime>

        @ORMField['source_path']
    public var sourcePath: Option<String> = None<String>

        @ORMField['sync_status']
    public var syncStatus: Option<String> = None<String>

        @ORMField['last_sync_at']
    public var lastSyncAt: Option<DateTime> = None<DateTime>

        @ORMField['declared_value']
    public var declaredValue: Option<String> = None<String>

        @ORMField['effective_value']
    public var effectiveValue: Option<String> = None<String>

        @ORMField['pending_restart']
    public var pendingRestart: Option<Bool> = None<Bool>

        @ORMField['declared_hash']
    public var declaredHash: Option<String> = None<String>

        @ORMField['write_source']
    public var writeSource: Option<String> = None<String>

    public init() {}

    public init(
                id: String,
                name: String,
                parentId: Option<String>,
                component: String,
                key: String,
                value: Option<String>,
                status: Int32,
                creator: Option<String>,
                createdAt: DateTime,
                updatedAt: DateTime,
                deletedAt: Option<DateTime>,
                envKey: Option<String>,
                configGroup: Option<String>,
                configType: Option<String>,
                isSensitive: Option<Bool>,
                defaultValue: Option<String>,
                validationRule: Option<String>,
                description: Option<String>,
                displayOrder: Option<Int32>,
                editable: Option<Bool>,
                lastSyncedAt: Option<DateTime>,
                sourcePath: Option<String>,
                syncStatus: Option<String>,
                lastSyncAt: Option<DateTime>,
                declaredValue: Option<String>,
                effectiveValue: Option<String>,
                pendingRestart: Option<Bool>,
                declaredHash: Option<String>,
                writeSource: Option<String>
    ) {
                this.id = id
                this.name = name
                this.parentId = parentId
                this.component = component
                this.key = key
                this.value = value
                this.status = status
                this.creator = creator
                this.createdAt = createdAt
                this.updatedAt = updatedAt
                this.deletedAt = deletedAt
                this.envKey = envKey
                this.configGroup = configGroup
                this.configType = configType
                this.isSensitive = isSensitive
                this.defaultValue = defaultValue
                this.validationRule = validationRule
                this.description = description
                this.displayOrder = displayOrder
                this.editable = editable
                this.lastSyncedAt = lastSyncedAt
                this.sourcePath = sourcePath
                this.syncStatus = syncStatus
                this.lastSyncAt = lastSyncAt
                this.declaredValue = declaredValue
                this.effectiveValue = effectiveValue
                this.pendingRestart = pendingRestart
                this.declaredHash = declaredHash
                this.writeSource = writeSource
    }

    /// 序列化为 JsonValue
    public func toJsonValue(): JsonValue {
        var map = HashMap<String, JsonValue>()
        map.add("id", this.id.toJsonValue())
        map.add("name", this.name.toJsonValue())
        map.add("parent_id", optionToJsonValue(this.parentId))
        map.add("component", this.component.toJsonValue())
        map.add("key", this.key.toJsonValue())
        map.add("value", optionToJsonValue(this.value))
        map.add("status", this.status.toJsonValue())
        map.add("creator", optionToJsonValue(this.creator))
        map.add("created_at", this.createdAt.toJsonValue())
        map.add("updated_at", this.updatedAt.toJsonValue())
        map.add("deleted_at", optionToJsonValue(this.deletedAt))
        map.add("env_key", optionToJsonValue(this.envKey))
        map.add("config_group", optionToJsonValue(this.configGroup))
        map.add("config_type", optionToJsonValue(this.configType))
        map.add("is_sensitive", optionToJsonValue(this.isSensitive))
        map.add("default_value", optionToJsonValue(this.defaultValue))
        map.add("validation_rule", optionToJsonValue(this.validationRule))
        map.add("description", optionToJsonValue(this.description))
        map.add("display_order", optionToJsonValue(this.displayOrder))
        map.add("editable", optionToJsonValue(this.editable))
        map.add("last_synced_at", optionToJsonValue(this.lastSyncedAt))
        map.add("source_path", optionToJsonValue(this.sourcePath))
        map.add("sync_status", optionToJsonValue(this.syncStatus))
        map.add("last_sync_at", optionToJsonValue(this.lastSyncAt))
        map.add("declared_value", optionToJsonValue(this.declaredValue))
        map.add("effective_value", optionToJsonValue(this.effectiveValue))
        map.add("pending_restart", optionToJsonValue(this.pendingRestart))
        map.add("declared_hash", optionToJsonValue(this.declaredHash))
        map.add("write_source", optionToJsonValue(this.writeSource))
        return JsonObject(map)
    }

    /// 辅助方法：将 Option<T> 转换为 JsonValue
    private static func optionToJsonValue<T>(opt: Option<T>): JsonValue where T <: JsonValueSerializable<T> {
        if (let Some(v) <- opt) {
            return v.toJsonValue()
        } else {
            return JsonNull()
        }
    }

    /// 序列化为 JSON 字符串
    public func toJson(): String {
        return this.toJsonValue().toString()
    }

//#endregion AutoCreateCode

    // ==================== DDL 新列 × 生成区（T-002 三态列） ====================
    //
    // 上方 `//#region AutoCreateCode` 区里与 8 个新列
    // （source_path / sync_status / last_sync_at / declared_value /
    //  effective_value / pending_restart / declared_hash / write_source）
    // 相关的落位——8 个 `public var ... : Option<T>` 字段声明、构造函数参数与
    // 赋值、`toJsonValue()` 里的 `map.add` —— **是 crudgen 从 db_info 自动生成的
    // 产物，不是手工代码**。
    //
    // - 生成时机：T-003 重跑 `loaddbinfo → crudgen` 之后；
    // - 增量机制：crudgen 只替换 `//#region` 与 `//#endregion` 之间的内容；
    // - ⇒ 这部分**不要手工维护**，重跑 crudgen 会被覆盖。
    //
    // 真正的回灌点在**自定义区**（本 PO 无自定义方法，但同族的 `ConfigDAO.cj`
    // 有 3 个手写 SELECT 的自定义查询方法）：DDL 每次新增列都需手工同步它们，
    // 漏补的后果是查出的 PO 少字段 ⇒ 三态读出 `None`（静默缺值，不报错）。
    //
    // 核对清单见 `specs/system-config-sync-v1/test-report.md` §11。
}
