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
 * AgentInstancePO - agent_instance表持久化对象
 * 
 * 对应数据库表: agent_instance
 * 遵循UCTOO V4 ORM规范
 */
@DataAssist[fields]
@QueryMappersGenerator["agent_instance"]
public class AgentInstancePO {
        @ORMField['id']
    public var id: String = ""

        @ORMField['agent_def_id']
    public var agentDefId: String = ""

        @ORMField['owner_user_id']
    public var ownerUserId: String = ""

        @ORMField['status']
    public var status: String = ""

        @ORMField['display_name']
    public var displayName: Option<String> = None<String>

        @ORMField['config_override']
    public var configOverride: Option<String> = None<String>

        @ORMField['memory_scope']
    public var memoryScope: Option<String> = None<String>

        @ORMField['materialized_reason']
    public var materializedReason: Option<String> = None<String>

        @ORMField['first_materialized_at']
    public var firstMaterializedAt: Option<DateTime> = None<DateTime>

        @ORMField['last_active_at']
    public var lastActiveAt: Option<DateTime> = None<DateTime>

        @ORMField['creator']
    public var creator: Option<String> = None<String>

        @ORMField['created_at']
    public var createdAt: DateTime = DateTime.now()

        @ORMField['updated_at']
    public var updatedAt: DateTime = DateTime.now()

        @ORMField['deleted_at']
    public var deletedAt: Option<DateTime> = None<DateTime>

    public init() {}

    public init(
                id: String,
                agentDefId: String,
                ownerUserId: String,
                status: String,
                displayName: Option<String>,
                configOverride: Option<String>,
                memoryScope: Option<String>,
                materializedReason: Option<String>,
                firstMaterializedAt: Option<DateTime>,
                lastActiveAt: Option<DateTime>,
                creator: Option<String>,
                createdAt: DateTime,
                updatedAt: DateTime,
                deletedAt: Option<DateTime>
    ) {
                this.id = id
                this.agentDefId = agentDefId
                this.ownerUserId = ownerUserId
                this.status = status
                this.displayName = displayName
                this.configOverride = configOverride
                this.memoryScope = memoryScope
                this.materializedReason = materializedReason
                this.firstMaterializedAt = firstMaterializedAt
                this.lastActiveAt = lastActiveAt
                this.creator = creator
                this.createdAt = createdAt
                this.updatedAt = updatedAt
                this.deletedAt = deletedAt
    }

    /// 序列化为 JsonValue
    public func toJsonValue(): JsonValue {
        var map = HashMap<String, JsonValue>()
        map.add("id", this.id.toJsonValue())
        map.add("agent_def_id", this.agentDefId.toJsonValue())
        map.add("owner_user_id", this.ownerUserId.toJsonValue())
        map.add("status", this.status.toJsonValue())
        map.add("display_name", optionToJsonValue(this.displayName))
        map.add("config_override", optionToJsonValue(this.configOverride))
        map.add("memory_scope", optionToJsonValue(this.memoryScope))
        map.add("materialized_reason", optionToJsonValue(this.materializedReason))
        map.add("first_materialized_at", optionToJsonValue(this.firstMaterializedAt))
        map.add("last_active_at", optionToJsonValue(this.lastActiveAt))
        map.add("creator", optionToJsonValue(this.creator))
        map.add("created_at", this.createdAt.toJsonValue())
        map.add("updated_at", this.updatedAt.toJsonValue())
        map.add("deleted_at", optionToJsonValue(this.deletedAt))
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
}
