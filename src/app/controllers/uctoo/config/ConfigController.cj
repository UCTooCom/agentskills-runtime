/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.controllers.uctoo.config

// ========== 自定义引入区域（在此区域添加自定义import，不会被覆盖）==========
import magic.app.services.uctoo.ConfigUpdateItem
import magic.app.services.uctoo.ConfigMetadataVO
// 错误码 → HTTP 状态码映射要引用错误码常量本身，避免在两处各写一份字面量。
import magic.app.services.uctoo.ConfigWriteErrno
// `String.toLower()` 是 std.unicode 提供的扩展函数，必须显式导入才能调用
import std.unicode.UnicodeStringExtension

// ========== 自动生成代码区域（以下代码会被自动生成覆盖）==========
//#region AutoCreateCode

import magic.app.core.http.{HttpRequest, HttpResponse}
import magic.app.core.response.{APIError, APIResult}
import magic.app.models.uctoo.ConfigPO
import magic.app.services.uctoo.ConfigService
import std.collection.{HashMap, Map, ArrayList}
import std.convert
import stdx.encoding.json.{JsonValue, JsonObject, JsonString, JsonInt, JsonFloat, JsonBool, JsonArray}
import magic.app.core.PermissionLevel
import magic.app.utils.PermissionUtils
import magic.log.LogUtils

public class ConfigController {
    private var service: ConfigService

    public init(service: ConfigService) {
        this.service = service
    }

    public func add(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userId = req.getLocals("userId")
            if (userId.isNone()) {
                res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                return
            }

            let userIdStr = userId.getOrThrow() as String
            if (let Some(str) <- userIdStr) {
                if (str.isEmpty()) {
                    res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                    return
                }

                let body = parseBody(req)
                if (let Some(b) <- body) {
                    let entity = mapToEntity(b)
                    let result = service.createWithPermission(entity, str)
                    if (result.success) {
                        if (result.data.isSome()) {
                            let data = result.data.getOrThrow()
                            res.status(200).json(data.toJson())
                        } else {
                            res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"创建失败\"}")
                        }
                    } else {
                        let reason = result.reason ?? "创建失败"
                        res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
                    }
                } else {
                    res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
                }
            } else {
                res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                return
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func edit(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let body = parseBody(req)
            if (let Some(b) <- body) {
                let ids = b.get("ids")
                let id = b.get("id")

                let deletedAt = b.get("deleted_at")
                let isRestore = if (let Some(da) <- deletedAt) {
                    let daStr = da as String
                    if (let Some(s) <- daStr) {
                        s == "0"
                    } else {
                        false
                    }
                } else {
                    false
                }

                if (let Some(idsVal) <- ids) {
                    let idsStrOpt = idsVal as String
                    if (let Some(idsStr) <- idsStrOpt) {
                        let idArray = parseIdsArray(idsStr)

                        if (isRestore) {
                            let result = service.restoreMultiple(idArray)
                            if (result.success) {
                                res.status(200).json("{\"desc\":\"恢复成功\"}")
                            } else {
                                let reason = result.reason ?? "批量恢复失败"
                                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
                            }
                        } else {
                            let entities = ArrayList<ConfigPO>()
                            for (idStr in idArray) {
                                let entity = mapToEntity(b)
                                entity.id = idStr
                                entities.add(entity)
                            }

                            let result = service.updateMultiple(entities)
                            if (result.success) {
                                if (let Some(data) <- result.data) {
                                    let sb = StringBuilder()
                                    sb.append("[")
                                    let size = data.size
                                    for (i in 0..size) {
                                        sb.append(data[i].toJson())
                                        if (i < size - 1) {
                                            sb.append(",")
                                        }
                                    }
                                    sb.append("]")
                                    res.status(200).json(sb.toString())
                                } else {
                                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"批量更新失败\"}")
                                }
                            } else {
                                let reason = result.reason ?? "批量更新失败"
                                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
                            }
                        }
                    } else {
                        res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"IDs参数格式错误\"}")
                    }
                } else {
                    if (let Some(idVal) <- id) {
                        let idStrOpt = idVal as String
                        if (let Some(idStr) <- idStrOpt) {
                            if (isRestore) {
                                let result = service.restore(idStr)
                                if (result.success) {
                                    if (let Some(data) <- result.data) {
                                        res.status(200).json(data.toJson())
                                    } else {
                                        res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"恢复失败\"}")
                                    }
                                } else {
                                    let reason = result.reason ?? "恢复失败"
                                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
                                }
                            } else {
                                let entity = mapToEntity(b)
                                let editUserId = req.getLocals("userId")
                                var editUserIdStr = ""
                                if (let Some(u) <- editUserId) {
                                    let sOpt = u as String
                                    if (let Some(s) <- sOpt) { editUserIdStr = s }
                                }
                                let result = if (editUserIdStr.isEmpty()) {
                                    service.update(idStr, entity)
                                } else {
                                    service.updateWithPermission(idStr, entity, editUserIdStr)
                                }
                                if (result.success) {
                                    if (let Some(data) <- result.data) {
                                        res.status(200).json(data.toJson())
                                    } else {
                                        res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"更新失败\"}")
                                    }
                                } else {
                                    let reason = result.reason ?? "更新失败"
                                    res.status(403).json("{\"errno\":\"40301\",\"errmsg\":\"${reason}\"}")
                                }
                            }
                        } else {
                            res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"ID参数格式错误\"}")
                        }
                    } else {
                        res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"缺少ID参数\"}")
                    }
                }
            } else {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func delete(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let body = parseBody(req)
            if (let Some(b) <- body) {
                let id = b.get("id")
                let ids = b.get("ids")
                let forceOpt = b.get("force")
                let force = parseForce(forceOpt)

                if (let Some(idsVal) <- ids) {
                    let idsStrOpt = idsVal as String
                    if (let Some(idsStr) <- idsStrOpt) {
                        let idArray = parseIdsArray(idsStr)
                        let result = service.deleteMultiple(idArray, force)
                        if (result.success) {
                            res.status(200).json("{\"desc\":\"删除成功\"}")
                        } else {
                            let reason = result.reason ?? "批量删除失败"
                            res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
                        }
                    } else {
                        res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"IDs参数格式错误\"}")
                    }
                } else if (let Some(idVal) <- id) {
                    let idStrOpt = idVal as String
                    if (let Some(idStr) <- idStrOpt) {
                        let delUserId = req.getLocals("userId")
                        var delUserIdStr = ""
                        if (let Some(u) <- delUserId) {
                            let sOpt = u as String
                            if (let Some(s) <- sOpt) { delUserIdStr = s }
                        }
                        let result = if (delUserIdStr.isEmpty()) {
                            service.delete(idStr, force)
                        } else {
                            service.deleteWithPermission(idStr, force, delUserIdStr)
                        }
                        if (result.success) {
                            res.status(200).json("{\"desc\":\"删除成功\"}")
                        } else {
                            let reason = result.reason ?? "删除失败"
                            res.status(403).json("{\"errno\":\"40301\",\"errmsg\":\"${reason}\"}")
                        }
                    } else {
                        res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"ID参数格式错误\"}")
                    }
                } else {
                    res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"缺少ID参数\"}")
                }
            } else {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func getSingle(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let id = req.pathParam("id")

            if (let Some(idVal) <- id) {
                let userId = req.getLocals("userId")
                var userIdStr = ""
                if (let Some(u) <- userId) {
                    let sOpt = u as String
                    if (let Some(s) <- sOpt) { userIdStr = s }
                }
                let result = if (userIdStr.isEmpty()) {
                    service.getById(idVal)
                } else {
                    service.getByIdWithPermission(idVal, userIdStr)
                }

                if (result.success) {
                    if (let Some(data) <- result.data) {
                        res.status(200).json(data.toJson())
                    } else {
                        res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"未找到该config\"}")
                    }
                } else {
                    res.status(403).json("{\"errno\":\"40301\",\"errmsg\":\"您没有权限访问该config\"}")
                }
            } else {
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"缺少ID参数\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func getManyWithPathParams(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let currentPageParam = req.queryParam("currentPage")
            let pageSizeParam = req.queryParam("pageSize")

            let limitParam = req.pathParam("limit")
            let pageParam = req.pathParam("page")

            let pageSize = if (let Some(ps) <- pageSizeParam) {
                Int32.parse(ps)
            } else if (let Some(l) <- limitParam) {
                Int32.parse(l)
            } else {
                Int32(10)
            }

            let currentPage = if (let Some(cp) <- currentPageParam) {
                Int32.parse(cp)
            } else if (let Some(p) <- pageParam) {
                Int32.parse(p)
            } else {
                Int32(1)
            }

            if (pageSize > 1000) {
                res.status(400).json(APIError("40004", "请求数量不能超过1000条").toJson())
                return
            }

            let sortParam = req.queryParam("sort")
            let filterParam = req.queryParam("filter")

            let sortStr = if (let Some(s) <- sortParam) { s } else { "" }
            var filterStr = ""
            if (let Some(f) <- filterParam) {
                let decodedFilter = f.replace("%7B", "{")
                    .replace("%7D", "}")
                    .replace("%22", "\"")
                    .replace("%3A", ":")
                    .replace("%2C", ",")
                    .replace("+", " ")
                filterStr = decodedFilter
            }

            let userId = req.getLocals("userId")
            var userIdStr = ""
            if (let Some(u) <- userId) {
                let sOpt = u as String
                if (let Some(s) <- sOpt) { userIdStr = s }
            }

            let (entities, total) = if (userIdStr.isEmpty()) {
                service.getListWithFilter(
                    currentPage,
                    pageSize,
                    sortStr,
                    filterStr
                )
            } else {
                service.getListWithPermission(
                    currentPage,
                    pageSize,
                    sortStr,
                    filterStr,
                    userIdStr
                )
            }

            let totalPage = if (pageSize > 0) {
                Int32((total + Int64(pageSize) - 1) / Int64(pageSize))
            } else {
                Int32(0)
            }

            var entitiesJson = ""
            for (e in entities) {
                if (entitiesJson.isEmpty()) {
                    entitiesJson = e.toJson()
                } else {
                    entitiesJson = entitiesJson + "," + e.toJson()
                }
            }
            res.status(200).json("{\"currentPage\":${currentPage},\"totalCount\":${total},\"totalPage\":${totalPage},\"configs\":[${entitiesJson}]}")
        } catch (e: Exception) {
            res.status(500).json(APIError("50000", e.message).toJson())
        }
    }

    public func getManyWithSkip(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let limitParam = req.pathParam("limit")
            let pageParam = req.pathParam("page")
            let skipParam = req.pathParam("skip")

            let limitNum = if (let Some(l) <- limitParam) {
                Int32.parse(l)
            } else {
                Int32(10)
            }

            let pageNum = if (let Some(p) <- pageParam) {
                Int32.parse(p)
            } else {
                Int32(1)
            }

            let skipNum = if (let Some(s) <- skipParam) {
                Int32.parse(s)
            } else {
                Int32(0)
            }

            if (limitNum > 1000) {
                res.status(400).json(APIError("40004", "请求数量不能超过1000条").toJson())
                return
            }

            let sortParam = req.queryParam("sort")
            let filterParam = req.queryParam("filter")

            let sortStr = if (let Some(s) <- sortParam) { s } else { "" }
            let filterStr = if (let Some(f) <- filterParam) { f } else { "" }

            let userId = req.getLocals("userId")
            var userIdStr = ""
            if (let Some(u) <- userId) {
                let sOpt = u as String
                if (let Some(s) <- sOpt) { userIdStr = s }
            }

            let (entities, total) = if (userIdStr.isEmpty()) {
                service.getListWithSkip(pageNum - 1, limitNum, skipNum, sortStr, filterStr)
            } else {
                service.getListWithSkipWithPermission(pageNum - 1, limitNum, skipNum, sortStr, filterStr, userIdStr)
            }

            let totalPage = if (limitNum > 0) {
                Int32((total + Int64(limitNum) - 1) / Int64(limitNum))
            } else {
                Int32(0)
            }

            var entitiesJson = ""
            for (e in entities) {
                if (entitiesJson.isEmpty()) {
                    entitiesJson = e.toJson()
                } else {
                    entitiesJson = entitiesJson + "," + e.toJson()
                }
            }
            res.status(200).json("{\"currentPage\":${pageNum},\"totalCount\":${total},\"totalPage\":${totalPage},\"skip\":${skipNum},\"configs\":[${entitiesJson}]}")
        } catch (e: Exception) {
            res.status(500).json(APIError("50000", e.message).toJson())
        }
    }

    public func emptyRecycleBinConfig(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userId = req.getLocals("userId")
            if (userId.isNone()) {
                res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                return
            }

            let result = service.emptyRecycleBinConfig()
            if (result.success) {
                res.status(200).json("{\"desc\":\"清空回收站成功\"}")
            } else {
                let reason = result.reason ?? "清空回收站失败"
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    private func parseBody(req: HttpRequest): ?Map<String, Any> {
        try {
            let body = req.body

            if (body.isEmpty()) {
                return None<Map<String, Any>>
            }

            let jsonValue = JsonValue.fromStr(body)
            if (!(jsonValue is JsonObject)) {
                return None<Map<String, Any>>
            }

            let jsonObj = jsonValue.asObject()
            let map = HashMap<String, Any>()

            for ((key, value) in jsonObj.getFields()) {
                let anyValue = jsonValueToAny(value)
                map.add(key, anyValue)
            }

            return Some<Map<String, Any>>(map)
        } catch (e: Exception) {
            return None<Map<String, Any>>
        }
    }

    private func jsonValueToAny(value: JsonValue): Any {
        if (value is JsonString) {
            return value.asString().getValue()
        } else if (value is JsonInt) {
            return value.asInt().getValue()
        } else if (value is JsonFloat) {
            return value.asFloat().getValue()
        } else if (value is JsonBool) {
            return value.asBool().getValue()
        } else {
            return ""
        }
    }

    private func mapToEntity(map: Map<String, Any>): ConfigPO {
        let entity = ConfigPO()
        if (let Some(id) <- map.get("id")) {
            let idStr = id as String
            if (let Some(s) <- idStr) {
                entity.id = s
            }
        }
        if (let Some(name) <- map.get("name")) {
            let nameStr = name as String
            if (let Some(s) <- nameStr) {
                entity.name = s
            }
        }
        if (let Some(parentId) <- map.get("parent_id")) {
            let parentIdStr = parentId as String
            if (let Some(s) <- parentIdStr) {
                entity.parentId = Some<String>(s)
            }
        }
        if (let Some(component) <- map.get("component")) {
            let componentStr = component as String
            if (let Some(s) <- componentStr) {
                entity.component = s
            }
        }
        if (let Some(key) <- map.get("key")) {
            let keyStr = key as String
            if (let Some(s) <- keyStr) {
                entity.key = s
            }
        }
        if (let Some(value) <- map.get("value")) {
            let valueStr = value as String
            if (let Some(s) <- valueStr) {
                entity.value = Some<String>(s)
            }
        }
        if (let Some(status) <- map.get("status")) {
            let statusInt = status as Int64
            if (let Some(v) <- statusInt) {
                entity.status = Int32(v)
            }
        }
        if (let Some(creator) <- map.get("creator")) {
            let creatorStr = creator as String
            if (let Some(s) <- creatorStr) {
                entity.creator = Some<String>(s)
            }
        }
        if (let Some(createdAt) <- map.get("created_at")) {
        }
        if (let Some(updatedAt) <- map.get("updated_at")) {
        }
        if (let Some(deletedAt) <- map.get("deleted_at")) {
            // DateTime类型, 由数据库处理
        }
        if (let Some(envKey) <- map.get("env_key")) {
            let envKeyStr = envKey as String
            if (let Some(s) <- envKeyStr) {
                entity.envKey = Some<String>(s)
            }
        }
        if (let Some(configGroup) <- map.get("config_group")) {
            let configGroupStr = configGroup as String
            if (let Some(s) <- configGroupStr) {
                entity.configGroup = Some<String>(s)
            }
        }
        if (let Some(configType) <- map.get("config_type")) {
            let configTypeStr = configType as String
            if (let Some(s) <- configTypeStr) {
                entity.configType = Some<String>(s)
            }
        }
        if (let Some(isSensitive) <- map.get("is_sensitive")) {
            let isSensitiveBool = isSensitive as Bool
            if (let Some(v) <- isSensitiveBool) {
                entity.isSensitive = Some<Bool>(v)
            }
        }
        if (let Some(defaultValue) <- map.get("default_value")) {
            let defaultValueStr = defaultValue as String
            if (let Some(s) <- defaultValueStr) {
                entity.defaultValue = Some<String>(s)
            }
        }
        if (let Some(validationRule) <- map.get("validation_rule")) {
            let validationRuleStr = validationRule as String
            if (let Some(s) <- validationRuleStr) {
                entity.validationRule = Some<String>(s)
            }
        }
        if (let Some(description) <- map.get("description")) {
            let descriptionStr = description as String
            if (let Some(s) <- descriptionStr) {
                entity.description = Some<String>(s)
            }
        }
        if (let Some(displayOrder) <- map.get("display_order")) {
            let displayOrderInt = displayOrder as Int64
            if (let Some(v) <- displayOrderInt) {
                entity.displayOrder = Some<Int32>(Int32(v))
            }
        }
        if (let Some(editable) <- map.get("editable")) {
            let editableBool = editable as Bool
            if (let Some(v) <- editableBool) {
                entity.editable = Some<Bool>(v)
            }
        }
        if (let Some(lastSyncedAt) <- map.get("last_synced_at")) {
            // DateTime类型, 由数据库处理
        }
        if (let Some(sourcePath) <- map.get("source_path")) {
            let sourcePathStr = sourcePath as String
            if (let Some(s) <- sourcePathStr) {
                entity.sourcePath = Some<String>(s)
            }
        }
        if (let Some(syncStatus) <- map.get("sync_status")) {
            let syncStatusStr = syncStatus as String
            if (let Some(s) <- syncStatusStr) {
                entity.syncStatus = Some<String>(s)
            }
        }
        if (let Some(lastSyncAt) <- map.get("last_sync_at")) {
            // DateTime类型, 由数据库处理
        }
        if (let Some(declaredValue) <- map.get("declared_value")) {
            let declaredValueStr = declaredValue as String
            if (let Some(s) <- declaredValueStr) {
                entity.declaredValue = Some<String>(s)
            }
        }
        if (let Some(effectiveValue) <- map.get("effective_value")) {
            let effectiveValueStr = effectiveValue as String
            if (let Some(s) <- effectiveValueStr) {
                entity.effectiveValue = Some<String>(s)
            }
        }
        if (let Some(pendingRestart) <- map.get("pending_restart")) {
            let pendingRestartBool = pendingRestart as Bool
            if (let Some(v) <- pendingRestartBool) {
                entity.pendingRestart = Some<Bool>(v)
            }
        }
        if (let Some(declaredHash) <- map.get("declared_hash")) {
            let declaredHashStr = declaredHash as String
            if (let Some(s) <- declaredHashStr) {
                entity.declaredHash = Some<String>(s)
            }
        }
        if (let Some(writeSource) <- map.get("write_source")) {
            let writeSourceStr = writeSource as String
            if (let Some(s) <- writeSourceStr) {
                entity.writeSource = Some<String>(s)
            }
        }
        return entity
    }


    private func parseForce(forceOpt: ?Any): Bool {
        if (let Some(f) <- forceOpt) {
            let fInt64 = f as Int64
            if (let Some(v) <- fInt64) {
                v == 1
            } else {
                let fInt32 = f as Int32
                if (let Some(v) <- fInt32) {
                    v == 1
                } else {
                    let fStr = f as String
                    if (let Some(s) <- fStr) {
                        s == "true" || s == "1"
                    } else {
                        false
                    }
                }
            }
        } else {
            false
        }
    }

    private func parseIdsArray(idsStr: String): ArrayList<String> {
        let idArray = ArrayList<String>()
        if (idsStr.isEmpty()) {
            return idArray
        }
        try {
            let jsonValue = JsonValue.fromStr(idsStr)
            if (jsonValue is JsonArray) {
                let arr = jsonValue.asArray()
                for (item in arr.getItems()) {
                    if (item is JsonString) {
                        let jsonStr = item.asString()
                        let val = jsonStr.getValue()
                        if (!val.isEmpty()) {
                            idArray.add(val)
                        }
                    } else if (item is JsonObject) {
                        let obj = item.asObject()
                        if (let Some(idsObj) <- obj.get("ids")) {
                            if (idsObj is JsonArray) {
                                let idsArr = idsObj.asArray()
                                for (subItem in idsArr.getItems()) {
                                    if (subItem is JsonString) {
                                        let jsonStr = subItem.asString()
                                        let val = jsonStr.getValue()
                                        if (!val.isEmpty()) {
                                            idArray.add(val)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } else if (jsonValue is JsonObject) {
                let obj = jsonValue.asObject()
                if (let Some(idsVal) <- obj.get("ids")) {
                    if (idsVal is JsonArray) {
                        let idsArr = idsVal.asArray()
                        for (item in idsArr.getItems()) {
                            if (item is JsonString) {
                                let jsonStr = item.asString()
                                let val = jsonStr.getValue()
                                if (!val.isEmpty()) {
                                    idArray.add(val)
                                }
                            }
                        }
                    } else if (idsVal is JsonString) {
                        let jsonStr = idsVal.asString()
                        let val = jsonStr.getValue()
                        if (!val.isEmpty()) {
                            idArray.add(val)
                        }
                    }
                }
            }
        } catch (e: Exception) {
            let parts = idsStr.split(",")
            for (part in parts) {
                let trimmed = part.trimAscii()
                if (!trimmed.isEmpty() && trimmed != "[" && trimmed != "]" && trimmed != "{" && trimmed != "}") {
                    idArray.add(trimmed)
                }
            }
        }
        return idArray
    }

    private func parseLimit(limit: ?String): Int32 {
        if (let Some(l) <- limit) {
            Int32.parse(l)
        } else {
            10
        }
    }

    private func parsePage(page: ?String): Int32 {
        if (let Some(p) <- page) {
            Int32.parse(p)
        } else {
            1
        }
    }

    public func export(req: HttpRequest, res: HttpResponse): Unit {
        try {
            // 获取所有config数据
            let (entities, _) = service.getList(1, 1000)

            // 构建CSV内容
            let sb = StringBuilder()
            // 写入CSV头部
            sb.append("id,name,parent_id,component,key,value,status,creator,created_at,updated_at,deleted_at,env_key,config_group,config_type,is_sensitive,default_value,validation_rule,description,display_order,editable,last_synced_at,source_path,sync_status,last_sync_at,declared_value,effective_value,pending_restart,declared_hash,write_source\n")

            // 写入数据行
            for (entity in entities) {
                sb.append("\"" + "${entity.id}" + ",")
                sb.append("\"" + "${entity.name}" + ",")
                sb.append(if (let Some(v) <- entity.parentId) { "\"" + v + "\"," } else { "" })
                sb.append("\"" + "${entity.component}" + ",")
                sb.append("\"" + "${entity.key}" + ",")
                sb.append(if (let Some(v) <- entity.value) { "\"" + v + "\"," } else { "" })
                sb.append("${entity.status}")
                sb.append(",")
                sb.append(if (let Some(v) <- entity.creator) { "\"" + v + "\"," } else { "" })
                sb.append("\"" + "${entity.createdAt.toString()}" + ",")
                sb.append("\"" + "${entity.updatedAt.toString()}" + ",")
                sb.append(if (let Some(v) <- entity.deletedAt) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.envKey) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.configGroup) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.configType) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.isSensitive) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.defaultValue) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.validationRule) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.description) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.displayOrder) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.editable) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.lastSyncedAt) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.sourcePath) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.syncStatus) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.lastSyncAt) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.declaredValue) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.effectiveValue) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.pendingRestart) { "\"" + v.toString() + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.declaredHash) { "\"" + v + "\"," } else { "" })
                sb.append(if (let Some(v) <- entity.writeSource) { "\"" + v + "\"," } else { "" })
                sb.append("\n")
            }

            // 设置响应头
            res.header("Content-Type", "text/csv")
            res.header("Content-Disposition", "attachment; filename=config_export.csv")
            res.status(200).send(sb.toString())
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"" + e.message + "\"}")
        }
    }


//#endregion AutoCreateCode

    // ==================== DDL 新列 × 生成区 × 自定义区（T-002 三态列） ====================
    //
    // 上方 `//#region AutoCreateCode` 区里与 8 个新列
    // （source_path / sync_status / last_sync_at / declared_value /
    //  effective_value / pending_restart / declared_hash / write_source）
    // 相关的落位——PO 字段声明、`map` → PO 反序列化、CSV 导出表头与数据行——
    //
    // **是 crudgen 从 db_info 自动生成的产物，不是手工代码。**
    //
    // - 生成时机：T-003 重跑 `loaddbinfo → crudgen` 之后（loaddbinfo 把库表
    //   结构写入 db_info，crudgen 以 db_info 为唯一列来源）；
    // - 增量机制：crudgen 只替换 `//#region` 与 `//#endregion` 之间的内容，
    //   **自定义区完全不动**；
    // - 因此这 8 列的生成区落位**不要手工维护** —— 下次重跑 crudgen 会被覆盖，
    //   手工改动既无意义也会被冲掉。
    //
    // ⚠️ 真正的回灌点在**自定义区**：`ConfigDAO.cj` 的 3 个自定义查询方法
    // （findConfigByEnvKey / findConfigsByGroup / findAllEnvConfigs）的 SELECT
    // 是手写的，crudgen 不管。**DDL 每次新增列，都必须手工同步这 3 处**。
    // 漏补的后果：该方法查出的 PO 少字段 ⇒ 三态读出 `None`（不是报错，是静默缺值）。
    //
    // 本轮（T-002 的 8 列）已同步补齐，核对清单见
    // `specs/system-config-sync-v1/test-report.md` §11。

    // ==================== 管理页写入入口收敛（T-014） ====================
    //
    // ## 为什么是「自定义区 + 影子路由」，而不是直接改自动生成区
    //
    // 本文件上方的 `//#region AutoCreateCode` 区会被 crudgen **增量覆盖**
    // （T-003 重跑 `loaddbinfo → crudgen` 时 config 表五层全部重新生成）。
    // 把收敛逻辑写在那里，重跑一次脚手架就会被静默冲掉 —— 不报错、行为却退回旧口径。
    //
    // 所以本轮的做法是：
    // - 业务分支写在 `ConfigService` 自定义区（本文件只调它）；
    // - 本区新增 handler，`env_key` 为空时**直接回调既有 handler**，
    //   ⇒ NULL 分支的请求路径与响应结构逐字节不变；
    // - `ConfigRoute` 自定义区把同路径的 handler 注册在自动生成路由**之前**，
    //   `Router.match()` 取首个命中 ⇒ 影子路由生效，自动生成的 handler 变为兜底。
    //
    // 分支口径（design §3.8 #3）：`env_key` 非空 → Gateway（真值写 `.env`）；
    // `env_key` 为 NULL → 存量 UI 配置项保留表内 CRUD。

    /**
     * 从请求体里取 `env_key`（空串视同没有）。
     *
     * 参数:
     *   - body: 已解析的请求体
     *
     * 返回:
     *   - Option<String>: 非空 `env_key`；缺省或空串返回 `None`
     */
    private func envKeyFromBody(body: Option<Map<String, Any>>): Option<String> {
        if (body.isNone()) {
            return None<String>
        }
        let map = body.getOrThrow()
        let anyValue = map.get("env_key")
        if (anyValue.isNone()) {
            return None<String>
        }
        let strOpt = anyValue.getOrThrow() as String
        if (strOpt.isNone()) {
            return None<String>
        }
        let key = strOpt.getOrThrow()
        if (key.isEmpty()) {
            None<String>
        } else {
            Some(key)
        }
    }

    /**
     * 取当前登录用户 id（取不到返回空串）。
     *
     * 参数:
     *   - req: 请求
     *
     * 返回:
     *   - String: 用户 id；未登录返回空串
     */
    private func currentUserId(req: HttpRequest): String {
        let userIdOpt = req.getLocals("userId")
        var userIdStr = ""
        match (userIdOpt) {
            case Some(u) =>
                match (u as String) {
                    case Some(s) => userIdStr = s
                    case None => ()
                }
            case None => ()
        }
        userIdStr
    }

    // ==================== 错误码 → HTTP 状态码映射 ====================
    //
    // ## 为什么需要这一层
    //
    // 修复前，本文件所有配置写入的失败出口一律 `HTTP 500 + errno 50001`，
    // 真实错误码只以文本形式塞在 `errmsg` 里
    // （如 `40301: Config LLM_CHANNEL_API_BASE is an llm_channel scoped key`）。
    // 后果有三：
    //
    // - 调用方无法按语义分支（400 参数错 / 403 越权 / 409 冲突），
    //   只能去解析错误文案 —— 把错误契约钉死在字符串上；
    // - 审计与监控看到的是「服务端故障」，实际是客户端请求有问题，误报警；
    // - 规格 §5.0.1 的错误码速查表（40001→400 / 40301→403 / 40901→409）形同虚设。
    //
    // ## 映射表为什么落在 Controller
    //
    // 错误码的**语义**归 `ConfigWriteErrno`（业务包），而「这个码对应哪个 HTTP
    // 状态码」是**传输层**的事务，所以映射表放在 Controller；
    // 但表里每一项都用 `ConfigWriteErrno` 的常量引用，不写字面量 ——
    // 将来新增错误码时，一眼就能看出「这个码还没配状态码」。
    //
    // 兜底：未登记的错误码一律 500（不猜语义）。

    /**
     * 配置写入错误码 → HTTP 状态码。
     *
     * @param errno 错误码
     * @return HTTP 状态码；未登记的错误码返回 500
     */
    private static func configErrnoStatus(errno: String): Int32 {
        if (errno == ConfigWriteErrno.INVALID_PARAM) {
            return 400
        }
        if (errno == ConfigWriteErrno.LLM_CHANNEL_FORBIDDEN) {
            return 403
        }
        if (errno == ConfigWriteErrno.NOT_EDITABLE) {
            return 409
        }
        500
    }

    /**
     * 配置写入失败的标准响应。
     *
     * - 带结构化错误码 ⇒ 状态码按 `configErrnoStatus()` 选，响应体的 `errno`
     *   回**真实错误码**（不再一律 50001）；
     * - 无结构化错误码（业务规则拒绝，如改绑 / 绑定失败）⇒ 用调用方给的兜底
     *   状态码与兜底错误码，行为与改造前一致。
     *
     * @param res 响应
     * @param errno 结构化错误码；`None` 表示无登记错误码
     * @param reason 错误说明（面向人）
     * @param fallbackStatus 无错误码时的兜底状态码
     * @param fallbackErrno 无错误码时的兜底错误码
     */
    private func respondConfigError(
        res: HttpResponse,
        errno: Option<String>,
        reason: String,
        fallbackStatus: Int32,
        fallbackErrno: String
    ): Unit {
        if (errno.isSome()) {
            let code = errno.getOrThrow()
            res.status(ConfigController.configErrnoStatus(code)).json(
                "{\"errno\":\"${code}\",\"errmsg\":\"${reason}\"}")
        } else {
            res.status(fallbackStatus).json(
                "{\"errno\":\"${fallbackErrno}\",\"errmsg\":\"${reason}\"}")
        }
    }

    // ==================== 表单字段解析加固（T-027） ====================
    //
    // ## 为什么要在 Controller 层补这一层
    //
    // crudgen 生成的 `mapToEntity` 用 `as Bool` / `as Int64` 解析表单字段，
    // **只认原生类型**。而前端 TinyInput 一旦被编辑就回传字符串：
    // `"false" as Bool` ⇒ `None` ⇒ 该字段被**静默丢弃**
    // （新增时更糟：字段直接落 NULL —— 显式 NULL 会盖掉列默认值）。
    //
    // 三个字段受害最深：
    //
    // | 字段 | 旧控件 | 危害 |
    // |---|---|---|
    // | `editable` | 文本框 | Gateway 环节①以 40901 拒收写入 ⇒ 白名单键永远写不进 `.env` |
    // | `is_sensitive` | 文本框 | 敏感标记不生效 |
    // | `status` | 数字文本框 | 「表单没提交 ⇒ PO 默认 0 ⇒ 写成禁用」 |
    //
    // `mapToEntity` 在自动生成区（重跑 crudgen 会被覆盖），
    // 故本层采用「生成区结果做底 + 稳健解析覆盖」的组合，**不动生成区**。

    /**
     * 稳健的布尔解析：原生布尔 / 字符串 / 数字都认。
     *
     * 语义要点：**无法识别 ⇒ `None`**（表示「表单没给这个值」），
     * 而不是 `false` —— 把「没给」当成「false」会把库里的真值覆盖掉。
     *
     * 参数:
     *   - raw: 请求体里取出的原始值
     *
     * 返回:
     *   - Option<Bool>: 解析结果；无法识别时返回 `None`
     */
    private func parseBoolField(raw: Option<Any>): Option<Bool> {
        if (raw.isNone()) {
            return None<Bool>
        }
        match (raw.getOrThrow()) {
            case b: Bool => Some<Bool>(b)
            case s: String =>
                let t = s.trimAscii().toLower()
                if (t == "true" || t == "1" || t == "yes" || t == "on") {
                    Some<Bool>(true)
                } else if (t == "false" || t == "0" || t == "no" || t == "off") {
                    Some<Bool>(false)
                } else {
                    None<Bool>
                }
            case i: Int64 => Some<Bool>(i == 1)
            case i32: Int32 => Some<Bool>(i32 == 1)
            case _ => None<Bool>
        }
    }

    /**
     * 稳健的整数解析：原生整数 / 数字字符串都认。
     *
     * 参数:
     *   - raw: 请求体里取出的原始值
     *
     * 返回:
     *   - Option<Int64>: 解析结果；无法识别时返回 `None`
     */
    private func parseIntField(raw: Option<Any>): Option<Int64> {
        if (raw.isNone()) {
            return None<Int64>
        }
        match (raw.getOrThrow()) {
            case i: Int64 => Some<Int64>(i)
            case i32: Int32 => Some<Int64>(Int64(i32))
            case s: String => ConfigController.parseIntString(s)
            case _ => None<Int64>
        }
    }

    /**
     * 数字字符串 → 整数（解析失败返回 `None`）。
     *
     * @param s 原始字符串
     * @return 解析结果；空串或非法数字返回 `None`
     */
    private static func parseIntString(s: String): Option<Int64> {
        let t = s.trimAscii()
        if (t.isEmpty()) {
            return None<Int64>
        }
        try {
            return Some<Int64>(Int64.parse(t))
        } catch (e: Exception) {
            return None<Int64>
        }
    }

    /**
     * 请求体 → 实体的映射（在生成区 `mapToEntity` 之上做加固）。
     *
     * 底稿用生成区的 `mapToEntity`（其余字段的映射规则完全沿用），
     * 只把**布尔与数值**字段换成稳健解析：
     *
     * - `editable` / `is_sensitive` / `pending_restart`：字符串也能解析；
     * - `status` / `display_order`：数字字符串也能解析。
     *
     * 参数:
     *   - map: 已解析的请求体
     *
     * 返回:
     *   - ConfigPO: 映射结果
     */
    private func mapToEntityForWrite(map: Map<String, Any>): ConfigPO {
        let entity = mapToEntity(map)
        if (let Some(v) <- parseBoolField(map.get("editable"))) {
            entity.editable = Some<Bool>(v)
        }
        if (let Some(v) <- parseBoolField(map.get("is_sensitive"))) {
            entity.isSensitive = Some<Bool>(v)
        }
        if (let Some(v) <- parseBoolField(map.get("pending_restart"))) {
            entity.pendingRestart = Some<Bool>(v)
        }
        if (let Some(v) <- parseIntField(map.get("status"))) {
            entity.status = Int32(v)
        }
        if (let Some(v) <- parseIntField(map.get("display_order"))) {
            entity.displayOrder = Some<Int32>(Int32(v))
        }
        entity
    }

    /**
     * 新增路径的缺省值兜底。
     *
     * 表单没带 `status` 时用列默认值（启用），**不能落 0** ——
     * 0 是「禁用」，把它当缺省值等于「新建一个配置项就是禁用状态」。
     * 表单没带 `editable` 时同样用列默认值（可写）：显式 NULL 会盖掉列默认值，
     * 且 Gateway 的 `coalesce(editable, true)` 只是兜底、不改库里的 NULL。
     *
     * 参数:
     *   - entity: 待写入的实体（原地修正）
     *   - body: 已解析的请求体
     */
    private func applyCreateDefaults(entity: ConfigPO, body: Map<String, Any>): Unit {
        if (body.get("status").isNone()) {
            entity.status = ConfigService.DEFAULT_STATUS
        }
        if (body.get("editable").isNone()) {
            entity.editable = Some<Bool>(true)
        }
    }

    /**
     * 编辑路径的 `status` 合并：**表单没带 `status` ⇒ 沿用库中原值**。
     *
     * ## 为什么必须合并
     *
     * 编辑弹窗只提交**变更字段**（`getChangedFields` + `removeNull`），
     * 没改 `status` 时请求体里根本没有这个字段。而：
     *
     * - `ConfigService.update()`（生成区）无条件执行 `existingEntity.status = entity.status`；
     * - `ConfigProjectionWriter.updateMetadata()` 无条件写 `status`；
     *
     * 两处的 `entity.status` 在「表单没带」时都是 PO 的默认值 **0（禁用）**，
     * 于是**任何一次编辑都会把配置项静默置为禁用**（2026-12-01 实测：
     * 探活键行与天眼查行的 `status` 都被写成 0）。
     *
     * 参数:
     *   - entity: 待写入的实体（原地修正）
     *   - body: 已解析的请求体
     *   - entityId: 行 id（用于读库中的原值）
     */
    private func applyStatusFromExisting(entity: ConfigPO, body: Map<String, Any>, entityId: String): Unit {
        if (body.get("status").isSome()) {
            return
        }
        let res = service.getById(entityId)
        if (res.success) {
            if (let Some(row) <- res.data) {
                entity.status = row.status
            }
        }
    }

    /**
     * 管理页新增（收敛版）—— `env_key` 非空走 Gateway，为空沿用既有表内 CRUD。
     *
     * 与改造前的差别（2026-12-01 T-027）：
     *
     * - 不再委托生成区的 `add()`（委托会重新解析请求体，
     *   本层做的字段加固与缺省合并就白做了）；
     * - 字段映射改用 `mapToEntityForWrite()`（布尔/数值字段认字符串）；
     * - 新增时 `status` / `editable` 用列默认值兜底，不再天生「禁用 + 不可编辑」。
     *
     * 响应结构与生成区 `add()` 保持一致（200 / 400 / 401 / 500）。
     *
     * 参数:
     *   - req: 请求
     *   - res: 响应
     */
    public func addWithEnvBranch(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userIdOpt = req.getLocals("userId")
            if (userIdOpt.isNone()) {
                res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                return
            }
            let userIdStr = currentUserId(req)
            if (userIdStr.isEmpty()) {
                res.status(401).json("{\"errno\":\"40100\",\"errmsg\":\"未登录或登录已过期\"}")
                return
            }
            let body = parseBody(req)
            if (body.isNone()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
                return
            }
            let b = body.getOrThrow()
            let entity = mapToEntityForWrite(b)
            applyCreateDefaults(entity, b)

            let envKey = this.envKeyFromBody(body)
            let result = if (envKey.isSome()) {
                service.createWithEnvBranch(entity, userIdStr)
            } else {
                service.createWithPermission(entity, userIdStr)
            }
            if (result.success) {
                if (result.data.isSome()) {
                    res.status(200).json(result.data.getOrThrow().toJson())
                } else {
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"创建失败\"}")
                }
            } else {
                let reason = result.reason ?? "创建失败"
                this.respondConfigError(res, result.errno, reason, 500, "50001")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    /**
     * 管理页修改（收敛版）—— `env_key` 非空走 Gateway，为空沿用既有表内 CRUD。
     *
     * 「恢复软删」不属于写值（不动 `.env`），仍走既有 handler。
     *
     * 与改造前的差别（2026-12-01 T-027）：
     *
     * - 不再委托生成区的 `edit()`（委托会重新解析请求体，本层的字段加固与
     *   `status` 合并就白做了 —— 而 `status` 合并正是「编辑一次就禁用一个
     *   配置项」这个缺陷的解药）；
     * - 字段映射改用 `mapToEntityForWrite()`；
     * - `status` 在表单没带时沿用库中原值。
     *
     * 参数:
     *   - req: 请求
     *   - res: 响应
     */
    public func editWithEnvBranch(req: HttpRequest, res: HttpResponse): Unit {
        let body = parseBody(req)
        if (body.isNone()) {
            res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
            return
        }
        let b = body.getOrThrow()

        // 恢复软删不是写值动作，沿用既有链路
        let deletedAt = b.get("deleted_at")
        let isRestore = if (let Some(da) <- deletedAt) {
            let daStr = da as String
            if (let Some(s) <- daStr) {
                s == "0"
            } else {
                false
            }
        } else {
            false
        }
        if (isRestore) {
            this.edit(req, res)
            return
        }

        let userIdStr = currentUserId(req)
        let idsVal = b.get("ids")
        if (let Some(idsRaw) <- idsVal) {
            let idsStrOpt = idsRaw as String
            if (let Some(idsStr) <- idsStrOpt) {
                let idArray = parseIdsArray(idsStr)
                let updated = ArrayList<ConfigPO>()
                for (idStr in idArray) {
                    let entity = mapToEntityForWrite(b)
                    entity.id = idStr
                    applyStatusFromExisting(entity, b, idStr)
                    let result = service.updateWithEnvBranch(idStr, entity, userIdStr)
                    if (!result.success) {
                        let reason = result.reason ?? "批量更新失败"
                        this.respondConfigError(res, result.errno, reason, 403, "40301")
                        return
                    }
                    if (result.data.isSome()) {
                        updated.add(result.data.getOrThrow())
                    }
                }
                let sb = StringBuilder()
                sb.append("[")
                let size = updated.size
                for (i in 0..size) {
                    sb.append(updated[i].toJson())
                    if (i < size - 1) {
                        sb.append(",")
                    }
                }
                sb.append("]")
                res.status(200).json(sb.toString())
                return
            }
            res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"IDs参数格式错误\"}")
            return
        }

        let idVal = b.get("id")
        if (let Some(idRaw) <- idVal) {
            let idStrOpt = idRaw as String
            if (let Some(idStr) <- idStrOpt) {
                let entity = mapToEntityForWrite(b)
                applyStatusFromExisting(entity, b, idStr)
                let result = service.updateWithEnvBranch(idStr, entity, userIdStr)
                if (result.success) {
                    if (result.data.isSome()) {
                        res.status(200).json(result.data.getOrThrow().toJson())
                    } else {
                        res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"更新失败\"}")
                    }
                } else {
                    let reason = result.reason ?? "更新失败"
                    this.respondConfigError(res, result.errno, reason, 403, "40301")
                }
                return
            }
            res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"ID参数格式错误\"}")
            return
        }
        this.edit(req, res)
    }

    /**
     * 管理页删除（收敛版）—— `env_key` 非空走 Gateway（真删键行 + 软删），为空沿用既有表内 CRUD。
     *
     * 参数:
     *   - req: 请求
     *   - res: 响应
     */
    public func deleteWithEnvBranch(req: HttpRequest, res: HttpResponse): Unit {
        let body = parseBody(req)
        if (body.isNone()) {
            this.delete(req, res)
            return
        }
        let b = body.getOrThrow()
        let force = parseForce(b.get("force"))
        let userIdStr = currentUserId(req)

        let idsVal = b.get("ids")
        if (let Some(idsRaw) <- idsVal) {
            let idsStrOpt = idsRaw as String
            if (let Some(idsStr) <- idsStrOpt) {
                let idArray = parseIdsArray(idsStr)
                for (idStr in idArray) {
                    let result = service.deleteWithEnvBranch(idStr, force, userIdStr)
                    if (!result.success) {
                        let reason = result.reason ?? "批量删除失败"
                        this.respondConfigError(res, result.errno, reason, 403, "40301")
                        return
                    }
                }
                res.status(200).json("{\"desc\":\"删除成功\"}")
                return
            }
            res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"IDs参数格式错误\"}")
            return
        }

        let idVal = b.get("id")
        if (let Some(idRaw) <- idVal) {
            let idStrOpt = idRaw as String
            if (let Some(idStr) <- idStrOpt) {
                let result = service.deleteWithEnvBranch(idStr, force, userIdStr)
                if (result.success) {
                    res.status(200).json("{\"desc\":\"删除成功\"}")
                } else {
                    let reason = result.reason ?? "删除失败"
                    this.respondConfigError(res, result.errno, reason, 403, "40301")
                }
                return
            }
            res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"ID参数格式错误\"}")
            return
        }
        this.delete(req, res)
    }

    public func getConfigs(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let group = req.queryParam("group")
            let result = if (group.isSome()) {
                service.getConfigsByGroup(group.getOrThrow())
            } else {
                service.getAllConfigs()
            }
            if (result.success) {
                if (result.data.isSome()) {
                    let data = result.data.getOrThrow()
                    let sb = StringBuilder()
                    sb.append("[")
                    for (i in 0..data.size) {
                        if (i > 0) { sb.append(",") }
                        sb.append(data[i].toJson())
                    }
                    sb.append("]")
                    res.status(200).json(sb.toString())
                } else {
                    res.status(200).json("[]")
                }
            } else {
                let reason = result.reason ?? "查询失败"
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func getConfigByKey(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let keyOpt = req.pathParam("key")
            if (keyOpt.isNone()) {
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"Missing key parameter\"}")
                return
            }
            let key = keyOpt.getOrThrow()
            let result = service.getConfigByKey(key)
            if (result.success) {
                if (result.data.isSome()) {
                    res.status(200).json(result.data.getOrThrow().toJson())
                } else {
                    res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"Config not found\"}")
                }
            } else {
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${result.reason ?? "查询失败"}\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func updateConfigByKey(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userIdOpt = req.getLocals("userId")
            var userIdStr = ""
            match (userIdOpt) {
                case Some(u) =>
                    match (u as String) {
                        case Some(s) => userIdStr = s
                        case None => ()
                    }
                case None => ()
            }
            let keyOpt = req.pathParam("key")
            if (keyOpt.isNone()) {
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"Missing key parameter\"}")
                return
            }
            let key = keyOpt.getOrThrow()
            let body = parseBody(req)
            if (body.isNone()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
                return
            }
            let b = body.getOrThrow()
            let valueOpt = b.get("value")
            if (valueOpt.isNone()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"Missing value field\"}")
                return
            }
            var value = ""
            match (valueOpt.getOrThrow() as String) {
                case Some(s) => value = s
                case None => ()
            }
            let result = service.updateConfigByKey(key, value, userIdStr, "api")
            if (result.success) {
                if (result.data.isSome()) {
                    res.status(200).json(result.data.getOrThrow().toJson())
                } else {
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"更新失败\"}")
                }
            } else {
                let reason = result.reason ?? "更新失败"
                this.respondConfigError(res, result.errno, reason, 500, "50001")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func batchUpdateConfigs(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userIdOpt = req.getLocals("userId")
            var userIdStr = ""
            match (userIdOpt) {
                case Some(u) =>
                    match (u as String) {
                        case Some(s) => userIdStr = s
                        case None => ()
                    }
                case None => ()
            }
            let bodyStr = req.body
            if (bodyStr.isEmpty()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
                return
            }
            let items = ArrayList<ConfigUpdateItem>()
            let rootJson = JsonValue.fromStr(bodyStr)
            if (!(rootJson is JsonObject)) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"Invalid request body\"}")
                return
            }
            let rootObj = rootJson.asObject()
            let itemsField = rootObj.get("items")
            match (itemsField) {
                case Some(itemsVal) =>
                    if (itemsVal is JsonArray) {
                        let arr = itemsVal.asArray()
                        for (i in 0..arr.size()) {
                            let item = arr[i]
                            if (item is JsonObject) {
                                let obj = item.asObject()
                                let ci = ConfigUpdateItem()
                                let ekField = obj.get("envKey")
                                match (ekField) {
                                    case Some(ekVal) =>
                                        if (ekVal is JsonString) {
                                            ci.envKey = ekVal.asString().getValue()
                                        }
                                    case None => ()
                                }
                                let vField = obj.get("value")
                                match (vField) {
                                    case Some(vVal) =>
                                        if (vVal is JsonString) {
                                            ci.value = vVal.asString().getValue()
                                        }
                                    case None => ()
                                }
                                items.add(ci)
                            }
                        }
                    } else {
                        res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"Invalid items format\"}")
                        return
                    }
                case None =>
                    res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"Missing items field\"}")
                    return
            }
            // 来源标识 `batch` ⇒ `config.write_source` 记 `batch`（T-015 步骤 4）。
            // 走 Gateway.writeBatch 一次原子提交，不再逐条读改写。
            let result = service.batchUpdateConfigs(items, userIdStr, "batch")
            if (result.success) {
                if (result.data.isSome()) {
                    let data = result.data.getOrThrow()
                    let sb = StringBuilder()
                    sb.append("[")
                    for (i in 0..data.size) {
                        if (i > 0) { sb.append(",") }
                        sb.append(data[i].toJson())
                    }
                    sb.append("]")
                    res.status(200).json(sb.toString())
                } else {
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"批量更新失败\"}")
                }
            } else {
                let reason = result.reason ?? "批量更新失败"
                this.respondConfigError(res, result.errno, reason, 500, "50001")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func getConfigMetadata(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let result = service.getConfigMetadata()
            if (result.success) {
                if (result.data.isSome()) {
                    let data = result.data.getOrThrow()
                    let sb = StringBuilder()
                    sb.append("[")
                    for (i in 0..data.size) {
                        if (i > 0) { sb.append(",") }
                        let vo = data[i]
                        sb.append("{\"envKey\":\"${vo.envKey}\",\"name\":\"${vo.name}\",\"configGroup\":\"${vo.configGroup}\",\"configType\":\"${vo.configType}\",\"isSensitive\":${vo.isSensitive},\"displayOrder\":${vo.displayOrder},\"editable\":${vo.editable}}")
                    }
                    sb.append("]")
                    res.status(200).json(sb.toString())
                } else {
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"查询失败\"}")
                }
            } else {
                let reason = result.reason ?? "查询失败"
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func exportConfigHandler(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let formatOpt = req.queryParam("format")
            let format = match (formatOpt) {
                case Some(f) => f
                case None => "json"
            }
            let result = service.exportConfig(format)
            if (result.success) {
                if (result.data.isSome()) {
                    res.status(200).json(result.data.getOrThrow())
                } else {
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"导出失败\"}")
                }
            } else {
                let reason = result.reason ?? "导出失败"
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${reason}\"}")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }

    public func importConfigHandler(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userIdOpt = req.getLocals("userId")
            var userIdStr = ""
            match (userIdOpt) {
                case Some(u) =>
                    match (u as String) {
                        case Some(s) => userIdStr = s
                        case None => ()
                    }
                case None => ()
            }
            let body = parseBody(req)
            if (body.isNone()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"提交数据格式错误\"}")
                return
            }
            let b = body.getOrThrow()
            let dataOpt = b.get("data")
            let formatOpt = b.get("format")
            var data = ""
            match (dataOpt) {
                case Some(d) =>
                    match (d as String) {
                        case Some(s) => data = s
                        case None => ()
                    }
                case None => ()
            }
            var format = "env"
            match (formatOpt) {
                case Some(f) =>
                    match (f as String) {
                        case Some(s) => format = s
                        case None => ()
                    }
                case None => ()
            }
            let result = service.importConfig(data, format, userIdStr)
            if (result.success) {
                res.status(200).json("{\"desc\":\"导入成功\"}")
            } else {
                let reason = result.reason ?? "导入失败"
                this.respondConfigError(res, result.errno, reason, 500, "50001")
            }
        } catch (e: Exception) {
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
}
