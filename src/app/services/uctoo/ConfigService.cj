/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

// ========== 自定义引入区域（在此区域添加自定义import，不会被覆盖）==========


// ========== 自动生成代码区域（以下代码会被自动生成覆盖）==========
//#region AutoCreateCode

import std.collection.*
import std.time.DateTime
import f_orm.*
import magic.app.models.uctoo.ConfigPO
import magic.app.dao.uctoo.ConfigDAO
import magic.app.core.response.APIResult
import magic.app.core.query.{RequestParserService, ParsedQuery, CompositeCondition, FieldCondition, QueryOperator, LogicOperator, QueryValue, SortCondition}
import magic.app.core.{PermissionLevel, PermissionConfig, hasPermission}
import magic.app.utils.PermissionUtils
import magic.log.LogUtils

/**
 * ConfigService - config服务类
 *
 * 提供config相关的业务逻辑处理，遵循UCTOO V4 ORM规范
 * 使用DAO层进行数据访问
 */
public class ConfigService {
    private func getExecutor(): SqlExecutor {
        ORM.executor()
    }

    // 查询参数解析服务
    private let requestParser = RequestParserService()

    public init() {}

    /**
     * 创建config
     * @param entity ConfigPO对象
     * @param creatorId 创建者ID
     * @return 创建结果
     */
    public func create(entity: ConfigPO, creatorId: String): APIResult<ConfigPO> {
        try {
            entity.createdAt = DateTime.now()
            entity.updatedAt = DateTime.now()
            
            if (entity.creator.isNone()) {
                entity.creator = Some(creatorId)
            }
            
            let id = getExecutor().insertConfig(entity)
            
            if (!id.isEmpty()) {
                entity.id = id
                return APIResult<ConfigPO>(entity)
            } else {
                return APIResult<ConfigPO>(false, "数据库操作失败")
            }
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    /**
     * 更新config（无权限检查）
     * @param entityId ID
     * @param entity ConfigPO对象
     * @return 更新结果
     */
    public func update(entityId: String, entity: ConfigPO): APIResult<ConfigPO> {
        try {
            let existing = getExecutor().findConfigById(entityId)
            
            if (existing.isNone()) {
                return APIResult<ConfigPO>(false, "config不存在")
            }
            
            let existingEntity = existing.getOrThrow()
            
            // 合并字段：只更新entity中非默认值的字段
                        if (entity.name.size > 0) {
                existingEntity.name = entity.name
            }
            if (entity.parentId.isSome()) {
                existingEntity.parentId = entity.parentId
            }
            if (entity.component.size > 0) {
                existingEntity.component = entity.component
            }
            if (entity.key.size > 0) {
                existingEntity.key = entity.key
            }
            if (entity.value.isSome()) {
                existingEntity.value = entity.value
            }
            existingEntity.status = entity.status
            if (entity.creator.isSome()) {
                existingEntity.creator = entity.creator
            }
            if (entity.deletedAt.isSome()) {
                existingEntity.deletedAt = entity.deletedAt
            }
            if (entity.envKey.isSome()) {
                existingEntity.envKey = entity.envKey
            }
            if (entity.configGroup.isSome()) {
                existingEntity.configGroup = entity.configGroup
            }
            if (entity.configType.isSome()) {
                existingEntity.configType = entity.configType
            }
            if (entity.isSensitive.isSome()) {
                existingEntity.isSensitive = entity.isSensitive
            }
            if (entity.defaultValue.isSome()) {
                existingEntity.defaultValue = entity.defaultValue
            }
            if (entity.validationRule.isSome()) {
                existingEntity.validationRule = entity.validationRule
            }
            if (entity.description.isSome()) {
                existingEntity.description = entity.description
            }
            if (entity.displayOrder.isSome()) {
                existingEntity.displayOrder = entity.displayOrder
            }
            if (entity.editable.isSome()) {
                existingEntity.editable = entity.editable
            }
            if (entity.lastSyncedAt.isSome()) {
                existingEntity.lastSyncedAt = entity.lastSyncedAt
            }
            if (entity.sourcePath.isSome()) {
                existingEntity.sourcePath = entity.sourcePath
            }
            if (entity.syncStatus.isSome()) {
                existingEntity.syncStatus = entity.syncStatus
            }
            if (entity.lastSyncAt.isSome()) {
                existingEntity.lastSyncAt = entity.lastSyncAt
            }
            if (entity.declaredValue.isSome()) {
                existingEntity.declaredValue = entity.declaredValue
            }
            if (entity.effectiveValue.isSome()) {
                existingEntity.effectiveValue = entity.effectiveValue
            }
            if (entity.pendingRestart.isSome()) {
                existingEntity.pendingRestart = entity.pendingRestart
            }
            if (entity.declaredHash.isSome()) {
                existingEntity.declaredHash = entity.declaredHash
            }
            if (entity.writeSource.isSome()) {
                existingEntity.writeSource = entity.writeSource
            }

            
            // 设置更新时间和ID
            existingEntity.updatedAt = DateTime.now()
            existingEntity.id = entityId
            
            let rows = getExecutor().updateConfig(existingEntity)
            
            if (rows > 0) {
                return APIResult<ConfigPO>(existingEntity)
            } else {
                return APIResult<ConfigPO>(false, "更新失败")
            }
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    /**
     * 批量更新config
     * @param entities config列表
     * @return 更新结果
     */
    public func updateMultiple(entities: ArrayList<ConfigPO>): APIResult<ArrayList<ConfigPO>> {
        try {
            let updatedEntities = ArrayList<ConfigPO>()

            for (entity in entities) {
                entity.updatedAt = DateTime.now()
                let rows = getExecutor().updateConfig(entity)

                if (rows > 0) {
                    updatedEntities.add(entity)
                }
            }

            if (updatedEntities.size > 0) {
                return APIResult<ArrayList<ConfigPO>>(updatedEntities)
            } else {
                return APIResult<ArrayList<ConfigPO>>(false, "批量更新失败")
            }
        } catch (e: Exception) {
            return APIResult<ArrayList<ConfigPO>>(false, e.message)
        }
    }

    /**
     * 删除config（无权限检查）
     * @param entityId ID
     * @param force 是否强制删除（true: 硬删除，false: 软删除）
     * @return 删除结果
     */
    public func delete(entityId: String, force: Bool): APIResult<Bool> {
        try {
            let existing = getExecutor().findConfigById(entityId)
            
            if (existing.isNone()) {
                return APIResult<Bool>(false, "config不存在")
            }
            
            let rows: Int64
            if (force) {
                rows = getExecutor().deleteConfigById(entityId)
            } else {
                rows = getExecutor().softDeleteConfigById(entityId)
            }
            
            if (rows > 0) {
                return APIResult<Bool>(true)
            } else {
                return APIResult<Bool>(false, "删除失败")
            }
        } catch (e: Exception) {
            return APIResult<Bool>(false, e.message)
        }
    }

    /**
     * 批量删除config
     * @param ids configID列表
     * @param force 是否强制删除（true: 硬删除，false: 软删除）
     * @return 删除结果
     */
    public func deleteMultiple(ids: ArrayList<String>, force: Bool): APIResult<Bool> {
        try {
            let rows: Int64
            if (force) {
                rows = getExecutor().batchDeleteConfig(ids)
            } else {
                rows = getExecutor().batchSoftDeleteConfig(ids)
            }

            if (rows > 0) {
                return APIResult<Bool>(true)
            } else {
                return APIResult<Bool>(false, "批量删除失败")
            }
        } catch (e: Exception) {
            return APIResult<Bool>(false, e.message)
        }
    }

    /**
     * 恢复软删除的config
     * @param entityId configID
     * @return 恢复结果
     */
    public func restore(entityId: String): APIResult<ConfigPO> {
        try {
            let rows = getExecutor().restoreConfigById(entityId)

            if (rows > 0) {
                let result = getExecutor().findConfigById(entityId)
                if (let Some(entity) <- result) {
                    return APIResult<ConfigPO>(entity)
                } else {
                    return APIResult<ConfigPO>(false, "恢复后查询失败")
                }
            } else {
                return APIResult<ConfigPO>(false, "恢复失败")
            }
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    /**
     * 批量恢复软删除的config
     * @param ids configID列表
     * @return 恢复结果
     */
    public func restoreMultiple(ids: ArrayList<String>): APIResult<Bool> {
        try {
            var rows: Int64 = 0
            for (id in ids) {
                rows = rows + getExecutor().restoreConfigById(id)
            }

            if (rows > 0) {
                return APIResult<Bool>(true)
            } else {
                return APIResult<Bool>(false, "批量恢复失败")
            }
        } catch (e: Exception) {
            return APIResult<Bool>(false, e.message)
        }
    }

    /**
     * 根据ID获取config（无权限检查）
     * @param entityId ID
     * @return config对象
     */
    public func getById(entityId: String): APIResult<ConfigPO> {
        try {
            let result = getExecutor().findConfigById(entityId)
            
            if (let Some(entity) <- result) {
                return APIResult<ConfigPO>(entity)
            } else {
                return APIResult<ConfigPO>(false, "未找到该config")
            }
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    /**
     * 获取config列表（分页）
     * @param page 页码
     * @param pageSize 每页大小
     * @return config列表和总数
     */
    public func getList(page: Int64, pageSize: Int64): (ArrayList<ConfigPO>, Int64) {
        try {
            let pagination = getExecutor().findAllConfigPage(page, pageSize)
            return (pagination.list, pagination.rows)
        } catch (e: Exception) {
            return (ArrayList<ConfigPO>(), 0)
        }
    }

    /**
     * 获取config列表（分页，支持排序和过滤，无权限过滤）
     *
     * 支持完整的 Prisma 风格查询：
     * - 排序：sort="-created_at,id"
     * - 过滤：filter={"name":{"contains":"test"},"status":{"equals":"active"}}
     * - 条件组合：filter={"AND":[{"name":{"contains":"test"}},{"status":{"equals":"active"}}]}
     *
     * @param page 页码（从1开始）
     * @param pageSize 每页大小
     * @param sort 排序参数（如 "-created_at,id"）
     * @param filter 过滤条件（JSON字符串）
     * @return config列表和总数
     */
    public func getListWithFilter(
        page: Int32,
        pageSize: Int32,
        sort: String,
        filter: String
    ): (ArrayList<ConfigPO>, Int64) {
        try {
            // 1. 解析查询参数
            let parsedQuery = requestParser.parseQuery(filter, sort, Int64(page), Int64(pageSize))

            // 2. 构建 WHERE 条件
            var whereClause = ""
            if (let Some(filterCondition) <- parsedQuery.filter) {
                whereClause = buildWhereClause(filterCondition)
            }

            // 3. 构建 ORDER BY 子句
            let orderByClause = buildOrderByClause(parsedQuery.sort)

            // 4. 执行查询
            let pagination = getExecutor().findConfigByCondition(
                whereClause,
                orderByClause,
                parsedQuery.page,
                parsedQuery.pageSize
            )

            return (pagination.list, pagination.rows)
        } catch (e: Exception) {
            return (ArrayList<ConfigPO>(), 0)
        }
    }

    /**
     * 构建WHERE子句字符串
     *
     * 将组合条件转换为SQL WHERE子句
     */
    private func buildWhereClause(composite: CompositeCondition): String {
        let sb = StringBuilder()

        // 处理字段条件
        let fieldConditions = composite.fieldConditions
        for (fieldCondition in fieldConditions) {
            if (sb.size > 0) {
                match (composite.logic) {
                    case LogicOperator.And => sb.append(" AND ")
                    case LogicOperator.Or => sb.append(" OR ")
                    case LogicOperator.Not => sb.append(" AND ")
                }
            }
            sb.append(buildFieldClause(fieldCondition))
        }

        // 处理嵌套组合条件
        let compositeConditions = composite.compositeConditions
        for (nestedComposite in compositeConditions) {
            if (sb.size > 0) {
                match (composite.logic) {
                    case LogicOperator.And => sb.append(" AND ")
                    case LogicOperator.Or => sb.append(" OR ")
                    case LogicOperator.Not => sb.append(" AND ")
                }
            }
            let nestedClause = buildWhereClause(nestedComposite)
            if (!nestedClause.isEmpty()) {
                sb.append("(${nestedClause})")
            }
        }

        // 处理 NOT 逻辑操作符
        match (composite.logic) {
            case LogicOperator.Not =>
                if (sb.size > 0) {
                    return "NOT(${sb.toString()})"
                } else {
                    return sb.toString()
                }
            case _ =>
                return sb.toString()
        }
    }

    /**
     * 构建单个字段条件的SQL子句
     */
    private func buildFieldClause(fieldCondition: FieldCondition): String {
        let field = fieldCondition.field
        let op = fieldCondition.op
        let value = fieldCondition.value

        match (op) {
            case QueryOperator.Equals => buildEqualsClause(field, value)
            case QueryOperator.Not => buildNotClause(field, value)
            case QueryOperator.Lt => buildLtClause(field, value)
            case QueryOperator.Lte => buildLteClause(field, value)
            case QueryOperator.Gt => buildGtClause(field, value)
            case QueryOperator.Gte => buildGteClause(field, value)
            case QueryOperator.Contains => buildContainsClause(field, value)
            case QueryOperator.StartsWith => buildStartsWithClause(field, value)
            case QueryOperator.EndsWith => buildEndsWithClause(field, value)
            case QueryOperator.In => buildInClauseWrapper(field, value, true)
            case QueryOperator.NotIn => buildInClauseWrapper(field, value, false)
            case QueryOperator.IsSet => buildIsSetClause(field, value)
            case QueryOperator.Between => buildBetweenClauseWrapper(field, value, true)
            case QueryOperator.NotBetween => buildBetweenClauseWrapper(field, value, false)
        }
    }

    private func buildEqualsClause(field: String, value: QueryValue): String {
        if (value.isNull()) {
            return "${field} IS NULL"
        }

        if (let Some(v) <- value.stringValue) {
            return "${field} = '${v}'"
        } else if (let Some(v) <- value.intValue) {
            return "${field} = ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} = ${v}"
        } else if (let Some(v) <- value.boolValue) {
            return "${field} = ${v}"
        }
        return ""
    }

    private func buildNotClause(field: String, value: QueryValue): String {
        if (value.isNull()) {
            return "${field} IS NOT NULL"
        }

        if (let Some(v) <- value.stringValue) {
            return "${field} != '${v}'"
        } else if (let Some(v) <- value.intValue) {
            return "${field} != ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} != ${v}"
        } else if (let Some(v) <- value.boolValue) {
            return "${field} != ${v}"
        }
        return ""
    }

    private func buildLtClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.intValue) {
            return "${field} < ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} < ${v}"
        }
        return ""
    }

    private func buildLteClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.intValue) {
            return "${field} <= ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} <= ${v}"
        }
        return ""
    }

    private func buildGtClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.intValue) {
            return "${field} > ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} > ${v}"
        }
        return ""
    }

    private func buildGteClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.intValue) {
            return "${field} >= ${v}"
        } else if (let Some(v) <- value.floatValue) {
            return "${field} >= ${v}"
        }
        return ""
    }

    private func buildContainsClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.stringValue) {
            return "${field} LIKE '%${v}%'"
        }
        return ""
    }

    private func buildStartsWithClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.stringValue) {
            return "${field} LIKE '${v}%'"
        }
        return ""
    }

    private func buildEndsWithClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.stringValue) {
            return "${field} LIKE '%${v}'"
        }
        return ""
    }

    private func buildInClauseWrapper(field: String, value: QueryValue, isIn: Bool): String {
        if (let Some(arr) <- value.arrayValue) {
            return buildInClause(field, arr, isIn)
        }
        return ""
    }

    private func buildIsSetClause(field: String, value: QueryValue): String {
        if (let Some(v) <- value.boolValue) {
            if (v) {
                return "${field} IS NOT NULL"
            } else {
                return "${field} IS NULL"
            }
        }
        return ""
    }

    private func buildBetweenClauseWrapper(field: String, value: QueryValue, isBetween: Bool): String {
        if (let Some(arr) <- value.arrayValue) {
            if (arr.size >= 2) {
                return buildBetweenClause(field, arr[0], arr[1], isBetween)
            }
        }
        return ""
    }

    private func buildInClause(field: String, values: ArrayList<QueryValue>, isIn: Bool): String {
        let sb = StringBuilder()
        sb.append("${field} ")
        if (!isIn) {
            sb.append("NOT ")
        }
        sb.append("IN (")

        let size = values.size
        for (i in 0..size) {
            if (i > 0) {
                sb.append(", ")
            }
            let v = values[i]
            if (let Some(s) <- v.stringValue) {
                sb.append("'${s}'")
            } else if (let Some(n) <- v.intValue) {
                sb.append("${n}")
            } else if (let Some(f) <- v.floatValue) {
                sb.append("${f}")
            }
        }

        sb.append(")")
        return sb.toString()
    }


    /**
     * 构建BETWEEN子句
     */
    private func buildBetweenClause(field: String, v1: QueryValue, v2: QueryValue, isBetween: Bool): String {
        let sb = StringBuilder()
        sb.append("${field} ")

        if (!isBetween) {
            sb.append("NOT ")
        }
        sb.append("BETWEEN ")

        if (let Some(s) <- v1.stringValue) {
            sb.append("'${s}'")
        } else if (let Some(n) <- v1.intValue) {
            sb.append("${n}")
        } else if (let Some(f) <- v1.floatValue) {
            sb.append("${f}")
        }

        sb.append(" AND ")

        if (let Some(s) <- v2.stringValue) {
            sb.append("'${s}'")
        } else if (let Some(n) <- v2.intValue) {
            sb.append("${n}")
        } else if (let Some(f) <- v2.floatValue) {
            sb.append("${f}")
        }

        return sb.toString()
    }

    /**
     * 构建ORDER BY子句
     */
    private func buildOrderByClause(sort: ArrayList<SortCondition>): String {
        if (sort.isEmpty()) {
            return "created_at DESC"
        }

        let sb = StringBuilder()
        let size = sort.size

        for (i in 0..size) {
            let condition = sort[i]
            if (sb.size > 0) {
                sb.append(", ")
            }
            sb.append("${condition.field} ${if (condition.ascending) { "ASC" } else { "DESC" }}")
        }

        return sb.toString()
    }

    /**
     * 获取config列表（带跳过参数，带权限过滤）
     *
     * 支持完整的 Prisma 风格查询
     *
     * @param page 页码（从0开始）
     * @param pageSize 每页大小
     * @param skip 跳过条数
     * @param sort 排序参数
     * @param filter 过滤条件
     * @param userId 用户ID
     * @return config列表和总数
     */
    public func getListWithSkipWithPermission(
        page: Int32,
        pageSize: Int32,
        skip: Int32,
        sort: String,
        filter: String,
        userId: String
    ): (ArrayList<ConfigPO>, Int64) {
        try {
            if (PermissionUtils.hasWildcardPermission(userId)) {
                return getListWithSkip(page, pageSize, skip, sort, filter)
            }

            let (permFilter, permParams) = PermissionUtils.appendPermissionFilter(userId, "config")

            if (permFilter == "1=1" || permFilter.isEmpty()) {
                return getListWithSkip(page, pageSize, skip, sort, filter)
            }

            let parsedQuery = requestParser.parseQuery(filter, sort, Int64(page), Int64(pageSize))

            var whereClause = ""
            if (let Some(filterCondition) <- parsedQuery.filter) {
                whereClause = buildWhereClause(filterCondition)
            }

            if (whereClause.isEmpty()) {
                whereClause = permFilter
            } else {
                whereClause = "(${whereClause}) AND ${permFilter}"
            }

            let orderByClause = buildOrderByClause(parsedQuery.sort)

            let pageNum = if (pageSize > 0) { (skip / pageSize) + 1 } else { Int32(1) }
            let pagination = getExecutor().findConfigByCondition(
                whereClause,
                orderByClause,
                Int64(pageNum),
                Int64(pageSize)
            )

            return (pagination.list, pagination.rows)
        } catch (e: Exception) {
            return (ArrayList<ConfigPO>(), 0)
        }
    }

    /**
     * 获取config列表（带跳过参数，无权限过滤）
     *
     * 支持完整的 Prisma 风格查询
     *
     * @param page 页码（从0开始）
     * @param pageSize 每页大小
     * @param skip 跳过条数
     * @param sort 排序参数
     * @param filter 过滤条件
     * @return config列表和总数
     */
    public func getListWithSkip(
        page: Int32,
        pageSize: Int32,
        skip: Int32,
        sort: String,
        filter: String
    ): (ArrayList<ConfigPO>, Int64) {
        try {
            // 1. 解析查询参数
            let parsedQuery = requestParser.parseQuery(filter, sort, Int64(page + 1), Int64(pageSize))

            // 2. 构建 WHERE 条件
            var whereClause = ""
            if (let Some(filterCondition) <- parsedQuery.filter) {
                whereClause = buildWhereClause(filterCondition)
            }

            // 3. 构建 ORDER BY 子句
            let orderByClause = buildOrderByClause(parsedQuery.sort)

            // 4. 执行查询（带跳过参数）
            let pagination = getExecutor().findConfigByCondition(
                whereClause,
                orderByClause,
                parsedQuery.page,
                parsedQuery.pageSize
            )

            return (pagination.list, pagination.rows)
        } catch (e: Exception) {
            return (ArrayList<ConfigPO>(), 0)
        }
    }

    /**
     * 获取所有config列表（分页）
     * @param page 页码
     * @param pageSize 每页大小
     * @return config列表和总数
     */
    public func getAllList(
        page: Int32,
        pageSize: Int32
    ): (ArrayList<ConfigPO>, Int64) {
        let pagination = getExecutor().findAllConfigPage(
            Int64(page + 1),
            Int64(pageSize)
        )

        return (pagination.list, pagination.rows)
    }

    /**
     * 批量获取config
     * @param ids ID列表
     * @return config列表
     */
    public func getByIds(ids: ArrayList<String>): ArrayList<ConfigPO> {
        getExecutor().findConfigByIds(ids)
    }

    /**
     * 统计用户的config数量
     * @param userId 用户ID
     * @return config数量
     */
    public func countByUser(userId: String): Int64 {
        getExecutor().countConfigByCreator(userId)
    }

    /**
     * 统计所有config数量
     * @return config数量
     */
    public func countAll(): Int64 {
        getExecutor().countAllConfig()
    }

    /**
     * 获取config列表（带过滤条件）
     * @param page 页码（从1开始）
     * @param pageSize 每页大小
     * @param link 链接模糊查询
     * @param description 描述模糊查询
     * @param deletedAt 软删除筛选 (null: 未删除, "not_null": 已删除, None: 不过滤)
     * @return config列表和总数
     */
    public func getFilteredList(
        page: Int64,
        pageSize: Int64,
        link: ?String,
        description: ?String,
        deletedAt: ?String
    ): (ArrayList<ConfigPO>, Int64) {
        let pagination = getExecutor().findConfigByFilterPage(
            link,
            description,
            deletedAt,
            page,
            pageSize
        )

        return (pagination.list, pagination.rows)
    }

    /**
     * 清空回收站（硬删除所有已软删除的config）
     * @return 删除结果
     */
    public func emptyRecycleBinConfig(): APIResult<Bool> {
        try {
            let rows = getExecutor().emptyRecycleBinConfig()

            if (rows > 0) {
                return APIResult<Bool>(true)
            } else {
                return APIResult<Bool>(false, "回收站为空")
            }
        } catch (e: Exception) {
            return APIResult<Bool>(false, e.message)
        }
    }

    // ==================== 行级权限集成方法（每个表都需要的标准化代码） ====================

    public func createWithPermission(entity: ConfigPO, creatorId: String): APIResult<ConfigPO> {
        let result = create(entity, creatorId)
        if (result.success) {
            if (result.data.isSome()) {
                let data = result.data.getOrThrow()
                if (!data.id.isEmpty()) {
                    PermissionUtils.autoGrantCreatorPermission(creatorId, data.id, "config")
                }
            }
        }
        return result
    }

    public func getByIdWithPermission(entityId: String, userId: String): APIResult<ConfigPO> {
        try {
            let (hasPermission, reason) = PermissionUtils.checkReadPermission(userId, entityId, "config")
            if (!hasPermission) {
                return APIResult<ConfigPO>(false, reason)
            }
            return getById(entityId)
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    public func getListWithPermission(
        page: Int32,
        pageSize: Int32,
        sort: String,
        filter: String,
        userId: String
    ): (ArrayList<ConfigPO>, Int64) {
        try {
            if (PermissionUtils.hasWildcardPermission(userId)) {
                return getListWithFilter(page, pageSize, sort, filter)
            }

            let (permFilter, permParams) = PermissionUtils.appendPermissionFilter(userId, "config")

            if (permFilter == "1=1" || permFilter.isEmpty()) {
                return getListWithFilter(page, pageSize, sort, filter)
            }

            let parsedQuery = requestParser.parseQuery(filter, sort, Int64(page), Int64(pageSize))

            var whereClause = ""
            if (let Some(filterCondition) <- parsedQuery.filter) {
                whereClause = buildWhereClause(filterCondition)
            }

            if (whereClause.isEmpty()) {
                whereClause = permFilter
            } else {
                whereClause = "(${whereClause}) AND ${permFilter}"
            }

            let orderByClause = buildOrderByClause(parsedQuery.sort)

            let pagination = getExecutor().findConfigByCondition(
                whereClause,
                orderByClause,
                parsedQuery.page,
                parsedQuery.pageSize
            )

            return (pagination.list, pagination.rows)
        } catch (e: Exception) {
            return (ArrayList<ConfigPO>(), 0)
        }
    }

    public func updateWithPermission(entityId: String, entity: ConfigPO, userId: String): APIResult<ConfigPO> {
        try {
            let (hasPermission, reason) = PermissionUtils.checkWritePermission(userId, entityId, "config")
            if (!hasPermission) {
                return APIResult<ConfigPO>(false, reason)
            }
            return update(entityId, entity)
        } catch (e: Exception) {
            return APIResult<ConfigPO>(false, e.message)
        }
    }

    public func deleteWithPermission(entityId: String, force: Bool, userId: String): APIResult<Bool> {
        try {
            let (hasPermission, reason) = PermissionUtils.checkWritePermission(userId, entityId, "config")
            if (!hasPermission) {
                return APIResult<Bool>(false, reason)
            }
            return delete(entityId, force)
        } catch (e: Exception) {
            return APIResult<Bool>(false, e.message)
        }
    }

//#endregion AutoCreateCode
// ========== 定制开发方法（在此区域添加自定义方法）==========

    private let envFileService = EnvFileService()
    private let configValidator = ConfigValidator()


    public func getConfigByKey(envKey: String): APIResult<ConfigPO> {
        try {
            let result = getExecutor().findConfigByEnvKey(envKey)
            match (result) {
                case Some(entity) =>
                    APIResult<ConfigPO>(sanitizeForDisplay(entity))
                case None =>
                    APIResult<ConfigPO>(false, "Config not found for env_key: ${envKey}")
            }
        } catch (e: Exception) {
            APIResult<ConfigPO>(false, "Failed to get config by key: ${e.message}")
        }
    }

    public func getConfigsByGroup(group: String): APIResult<ArrayList<ConfigPO>> {
        try {
            let configs = getExecutor().findConfigsByGroup(group)
            for (config in configs) {
                sanitizeForDisplay(config)
            }
            APIResult<ArrayList<ConfigPO>>(configs)
        } catch (e: Exception) {
            APIResult<ArrayList<ConfigPO>>(false, "Failed to get configs by group: ${e.message}")
        }
    }

    public func getAllConfigs(): APIResult<ArrayList<ConfigPO>> {
        try {
            let configs = getExecutor().findAllEnvConfigs()
            for (config in configs) {
                sanitizeForDisplay(config)
            }
            APIResult<ArrayList<ConfigPO>>(configs)
        } catch (e: Exception) {
            APIResult<ArrayList<ConfigPO>>(false, "Failed to get all configs: ${e.message}")
        }
    }

    public func getConfigMetadata(): APIResult<ArrayList<ConfigMetadataVO>> {
        try {
            let configs = getExecutor().findAllEnvConfigs()
            let metadataList = ArrayList<ConfigMetadataVO>()
            for (config in configs) {
                let vo = ConfigMetadataVO()
                vo.envKey = config.envKey.getOrThrow()
                vo.name = config.name
                vo.configGroup = config.configGroup.getOrThrow()
                vo.configType = config.configType.getOrThrow()
                vo.isSensitive = match (config.isSensitive) { case Some(v) => v; case None => false }
                vo.defaultValue = config.defaultValue
                vo.validationRule = config.validationRule
                vo.description = config.description
                vo.displayOrder = match (config.displayOrder) { case Some(v) => v; case None => 0 }
                vo.editable = match (config.editable) { case Some(v) => v; case None => true }
                metadataList.add(vo)
            }
            APIResult<ArrayList<ConfigMetadataVO>>(metadataList)
        } catch (e: Exception) {
            APIResult<ArrayList<ConfigMetadataVO>>(false, "Failed to get config metadata: ${e.message}")
        }
    }

    /**
     * 按 env_key 更新配置 —— **纯转发 `ConfigWriteGateway`**。
     *
     * 改造前本方法自己写 `.env` + 直接 `entity.value = Some(value)` 写库，
     * 其中 `entity.value` 写的是**明文**：敏感键的密钥会绕过掩码直接落进
     * `config` 表（这是 system-config-sync-v1 立项时定位的核心缺口）。
     * 现在写值一律经 Gateway，敏感键只写 `***`。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - value: 真实值
     *   - operatorId: 操作人 id
     *   - channel: 写入来源标识（如 "api" / "cli" / "import"）
     *
     * 返回:
     *   - APIResult<ConfigPO>: 更新后的配置行；失败时 `success=false` 且 `reason` 含错误码
     */
    public func updateConfigByKey(envKey: String, value: String, operatorId: String, channel: String): APIResult<ConfigPO> {
        let gateway = ConfigWriteGateway()
        let source = ConfigWriteSource.fromChannelTag(channel)
        // 空值守卫 —— 与管理页 `/config/edit` **同一判定点**。
        //
        // 修复前这条直调入口**完全没有**这道闸：提交 `{"value": ""}` 会 HTTP 200 放行，
        // 把 `.env` 里的真值抹成空串 —— 敏感键一旦被写空，真值**永久不可恢复**
        //（`config` 表里只剩掩码 `***`，没有任何地方还留着原文）。
        //
        // 判据取展示投影里的现值（表里存的就是当前值的展示形态，敏感键为 `***`）；
        // 声明层（`.env`）那一侧由 Gateway 环节① 再兜一次，两边都过才放行。
        if (let Some(reason) <- rejectEmptyConfigValue(value, loadConfigStoredValue(envKey))) {
            let failure = APIResult<ConfigPO>(false, reason)
            failure.errno = Some(ConfigWriteErrno.INVALID_PARAM)
            return failure
        }
        let outcome = gateway.write(envKey, value, source, Some(operatorId))
        if (!outcome.success) {
            // 错误码单独走 `errno` 字段（结构化），`reason` 保持「错误码: 原因」文本
            // 以兼容既有消费方（CLI 直接打印 reason）。
            let failure = APIResult<ConfigPO>(false, "${outcome.errno}: ${outcome.reason}")
            failure.errno = Some(outcome.errno)
            return failure
        }
        match (outcome.result) {
            case Some(_) =>
                let executor = getExecutor()
                match (executor.findConfigByEnvKey(envKey)) {
                    case Some(entity) => APIResult<ConfigPO>(entity)
                    case None => APIResult<ConfigPO>(false, "Config not found for env_key: ${envKey}")
                }
            case None =>
                APIResult<ConfigPO>(false, "Config write returned no result for env_key: ${envKey}")
        }
    }

    /**
     * 批量更新配置 —— **转发 `ConfigWriteGateway.writeBatch()`**。
     *
     * 改造前这是"伪批量"：逐条调用 `updateConfigByKey`，即每个键各自
     * 读-改-写一次 `.env`、各自落一次库。中途失败还会留下"前几个键已写、
     * 后几个键没写"的半截状态。现在改为一次原子提交（任一项校验不过则整批拒绝）。
     *
     * 参数:
     *   - items: 待更新项
     *   - operatorId: 操作人 id
     *   - channel: 写入来源标识
     *
     * 返回:
     *   - APIResult<ArrayList<ConfigPO>>: 更新后的配置行
     */
    public func batchUpdateConfigs(items: ArrayList<ConfigUpdateItem>, operatorId: String, channel: String): APIResult<ArrayList<ConfigPO>> {
        let gateway = ConfigWriteGateway()
        let source = ConfigWriteSource.fromChannelTag(channel)
        let writeItems = ArrayList<ConfigWriteItem>()
        for (item in items) {
            writeItems.add(ConfigWriteItem(item.envKey, item.value))
        }
        let outcome = gateway.writeBatch(writeItems.toArray(), source, Some(operatorId))
        if (!outcome.success) {
            let failure = APIResult<ArrayList<ConfigPO>>(false, "${outcome.errno}: ${outcome.reason}")
            failure.errno = Some(outcome.errno)
            return failure
        }
        let executor = getExecutor()
        let results = ArrayList<ConfigPO>()
        for (item in items) {
            match (executor.findConfigByEnvKey(item.envKey)) {
                case Some(entity) => results.add(entity)
                case None => ()
            }
        }
        APIResult<ArrayList<ConfigPO>>(results)
    }

    public func exportConfig(format: String): APIResult<String> {
        try {
            let configs = getExecutor().findAllEnvConfigs()
            if (format == "env") {
                let sb = StringBuilder()
                for (config in configs) {
                    let key = config.envKey.getOrThrow()
                    let value = config.value.getOrThrow()
                    sb.append(key + "=" + value + "\n")
                }
                APIResult<String>(sb.toString())
            } else {
                let sb = StringBuilder()
                sb.append("{")
                var first = true
                for (config in configs) {
                    if (!first) {
                        sb.append(",")
                    }
                    let key = config.envKey.getOrThrow()
                    let value = config.value.getOrThrow()
                    sb.append("\"" + key + "\":\"" + value + "\"")
                    first = false
                }
                sb.append("}")
                APIResult<String>(sb.toString())
            }
        } catch (e: Exception) {
            APIResult<String>(false, "Failed to export config: ${e.message}")
        }
    }

    public func importConfig(data: String, format: String, operatorId: String): APIResult<Bool> {
        try {
            if (format == "env") {
                let lines = envFileService.parseEnvFile(data)
                let items = ArrayList<ConfigUpdateItem>()
                for (line in lines) {
                    if (line.isKeyValue()) {
                        if (let Some(k) <- line.key) {
                            if (let Some(v) <- line.value) {
                                let item = ConfigUpdateItem()
                                item.envKey = k
                                item.value = v
                                items.add(item)
                            }
                        }
                    }
                }
                let r = batchUpdateConfigs(items, operatorId, "import")
                // 失败原因与错误码**透传**：此前这里只取 `r.success`，
                // 把批量失败的原因整个吞掉，调用方只看到「导入失败」四个字，
                // 既无法定位是哪一项被拒，也没有错误码可映射状态码。
                if (!r.success) {
                    let failure = APIResult<Bool>(false, r.reason ?? "导入失败")
                    failure.errno = r.errno
                    return failure
                }
                APIResult<Bool>(true)
            } else {
                APIResult<Bool>(false, "Import format not supported: ${format}")
            }
        } catch (e: Exception) {
            APIResult<Bool>(false, "Failed to import config: ${e.message}")
        }
    }

    /**
     * 敏感值掩码 —— **委托 `SensitiveKeyRule`（单点规则）**。
     *
     * 改造前本方法是第二套掩码实现（格式为 前4 + `****` + 后4，短值则 `******`），
     * 与 `SensitiveKeyRule.MASK`（`***`）并存，导致同一把密钥在不同链路
     * 被写成不同形态、无法统一比对，也留下了"掩码还能被反推部分原文"的口子。
     * 现统一为 `***`，且不再自行实现掩码算法。
     *
     * 参数:
     *   - value: 待掩码的值
     *
     * 返回:
     *   - String: 统一掩码 `***`
     */
    public func maskSensitiveValue(value: String): String {
        SensitiveKeyRule.MASK
    }

    /**
     * 展示投影脱敏 —— 敏感项**全字段掩码**（P3 / T-035，REQ-009）。
     *
     * ## 为什么不能只掩码 `value`
     *
     * P0 的三个展示方法只把 `value` 改成 `***`，而 `declared_value` /
     * `effective_value` / `default_value` 原样返回。这三列对敏感键在库里本应是
     * `***`（Gateway upsert 写入），但存量行可能残留明文（T-003 DDL 回填前），
     * 一旦原样出响应就是明文泄漏（SEC-4/G3）。故展示层统一再兜一层：
     * 敏感项的**所有值列**一律 `***`，且 `editable=false`（管理页渲染只读控件），
     * `is_sensitive=true` 显式回传供前端判定。
     *
     * ## 敏感判定单点（MNT-2）
     *
     * 用 `SensitiveKeyRule.isSensitive(envKey)` 判定，不信库里的 `is_sensitive`
     * （该列可能陈旧）。掩码值统一取 `SensitiveKeyRule.MASK`。
     *
     * 参数:
     *   - entity: 已从 DAO 读出的 ConfigPO（原地脱敏后返回）
     *
     * 返回:
     *   - ConfigPO: 脱敏后的实体（同一对象）
     */
    private func sanitizeForDisplay(entity: ConfigPO): ConfigPO {
        let envKey = entity.envKey.getOrDefault({ => "" })
        let sensitive = SensitiveKeyRule.isSensitive(envKey)
            || (match (entity.isSensitive) { case Some(v) => v; case None => false })
        if (!sensitive) {
            return entity
        }
        let mask = SensitiveKeyRule.MASK
        entity.value = Some(mask)
        entity.declaredValue = Some(mask)
        entity.effectiveValue = Some(mask)
        entity.defaultValue = Some(mask)
        entity.isSensitive = Some(true)
        // 敏感项不可编辑：禁止把掩码回传当写入值（EARS-SCFG-009-03/04）。
        entity.editable = Some(false)
        entity
    }

    // ==================== 配置写入入口收敛（T-014 / T-015 / T-016） ====================
    //
    // ## 为什么要放在「定制开发方法」区而不是自动生成区
    //
    // `ConfigService.cj` / `ConfigController.cj` / `ConfigRoute.cj` 的
    // `//#region AutoCreateCode` 区会被 crudgen **增量覆盖**：
    // T-003 重跑 `loaddbinfo → crudgen` 时，config 表的 PO / DAO / Service /
    // Controller / Route 五层都会重新生成。写在自动生成区里的收敛逻辑会被冲掉，
    // 且**没有任何编译错误**（行为悄悄退回旧口径）。
    //
    // 因此本工程的收敛改造一律落在自定义区：
    // - Service：本区（业务分支 + 转发 Gateway）；
    // - Controller：本区新增 handler，NULL 分支直接回调既有 handler（响应结构零变动）；
    // - Route：本区注册「影子路由」抢在自动生成路由之前命中（Router.match 取首个命中）。
    //
    // ## 分支口径（design §3.8 #3）
    //
    // - `env_key` **非空** → 值走 `ConfigWriteGateway`（真值写 `.env`，敏感项只存 `***`）；
    // - `env_key` **为 NULL** → 存量 UI 配置项（如 seed `upload`/`wechat`）保留表内 CRUD，
    //   原样走既有 ORM，不进 Gateway、不写 `config.write_source`。

    /**
     * `config.status` 的「启用」取值（1 启用 / 0 禁用）。
     *
     * 与 `config.status` 列的 DDL 默认值一致。
     * 表单层用它兜底：**表单没带 `status` 时不能落 0** ——
     * 0 是「禁用」，把它当缺省值等于「改一次表单就禁用一个配置项」。
     */
    public static let DEFAULT_STATUS: Int32 = 1

    /**
     * 取实体上的有效 `env_key`（空串视同没有）。
     *
     * 参数:
     *   - entity: 配置实体
     *
     * 返回:
     *   - Option<String>: 非空 `env_key`；缺省或空串返回 `None`
     */
    private static func envKeyOf(entity: ConfigPO): Option<String> {
        let raw = entity.envKey.getOrDefault({ => "" })
        if (raw.isEmpty()) {
            None<String>
        } else {
            Some(raw)
        }
    }

    /**
     * 管理页新增（`/config/add`）—— 按 `env_key` 分支。
     *
     * 参数:
     *   - entity: 表单实体
     *   - creatorId: 操作人
     *
     * 返回:
     *   - APIResult<ConfigPO>: 新增后的配置行
     */
    public func createWithEnvBranch(entity: ConfigPO, creatorId: String): APIResult<ConfigPO> {
        let envKey = ConfigService.envKeyOf(entity)
        if (envKey.isSome()) {
            return this.createViaEnvKey(envKey.getOrThrow(), entity, creatorId)
        }
        this.createWithPermission(entity, creatorId)
    }

    /**
     * 管理页修改（`/config/edit`）—— 按 `env_key` 分支。
     *
     * ## 判据（2026-12-01 修复 D1：首次绑定进不了 Gateway）
     *
     * 改造前只看**库中存量行**的 `env_key`：`env_key` 为空 ⇒ 走表内 CRUD。
     * 于是「用户在表单里第一次填上 `env_key`」这个动作永远进不了 Gateway ——
     * `.env` 没写、三态没建、审计没落，而界面看上去一切正常
     * （表内 CRUD 同样会改 `value` 列，视觉上无法区分）。
     *
     * 现在判据以**提交体**为先：
     *
     * | 提交体 `env_key` | 库中 `env_key` | 走向 |
     * |---|---|---|
     * | 非空 | 空 | **首次绑定**：先把 `env_key` 落到本行，再走 Gateway |
     * | 非空 | 与提交体相同 | 正常 env 分支（写 `.env` + 三态 + 审计） |
     * | 非空 | 与提交体不同 | **拒绝改绑**（避免 `.env` 旧键变孤儿） |
     * | 空 | 非空 | 正常 env 分支（表单没带该字段，按库中绑定写值） |
     * | 空 | 空 | 表内 CRUD（既有行为不变） |
     *
     * ## 首次绑定为什么要先「落 env_key」再走 Gateway
     *
     * Gateway 的投影刷新走 `insert ... on conflict (env_key) do update`，
     * 冲突目标是 `env_key`。本行原本 `env_key IS NULL`，直接 insert 会**另起一行**，
     * 原行变成「有配置名、没有 env 绑定」的孤儿行，两行指向同一个配置项。
     * 故先 `bindEnvKey()` 把 `env_key` 写回本行，upsert 才会命中同一行。
     *
     * 参数:
     *   - entityId: 行 id
     *   - entity: 表单实体
     *   - userId: 操作人（空串表示不做行级权限校验）
     *
     * 返回:
     *   - APIResult<ConfigPO>: 修改后的配置行
     */
    public func updateWithEnvBranch(entityId: String, entity: ConfigPO, userId: String): APIResult<ConfigPO> {
        let existing = getExecutor().findConfigById(entityId)
        if (existing.isNone()) {
            return APIResult<ConfigPO>(false, "config不存在")
        }
        let existingRow = existing.getOrThrow()
        let storedKey = ConfigService.envKeyOf(existingRow)
        let submittedKey = ConfigService.envKeyOf(entity)

        // 判据：提交体优先；表单没带 `env_key` 时沿用库中绑定。
        var effectiveKey = storedKey
        if (let Some(submitted) <- submittedKey) {
            if (let Some(stored) <- storedKey) {
                if (stored != submitted) {
                    // 改绑会让 `.env` 旧键失去归属、投影行与 `.env` 对不上，
                    // 且旧键的真值无处可取（可能被掩码覆盖）⇒ 明确拒绝。
                    return APIResult<ConfigPO>(false,
                        "ENV_KEY_IMMUTABLE: env_key 不可修改（当前绑定 ${stored}）。如需更换，请删除该配置项后重新新增。")
                }
            }
            effectiveKey = Some(submitted)
        }

        if (let Some(key) <- effectiveKey) {
            // 声明层尚未建立时（首次绑定；或已绑定但从未经 Gateway 写过，
            // 三态列为空），表单没带 `value` 就用库中原值补上，把 `.env` 的键行建起来。
            //
            // 判据用 `declared_value` 是否为空，而不是「是否首次绑定」——
            // 后者会漏掉「行已绑定、声明层却没这个键」的半截状态
            // （2026-12-01 实测的探活键行正是这种：env_key 已填、三态全空）。
            let declared = existingRow.declaredValue.getOrDefault({ => "" })
            if (entity.value.isNone() && declared.isEmpty()) {
                let current = existingRow.value.getOrDefault({ => "" })
                if (!current.isEmpty()) {
                    // 敏感键在库里只存掩码 `***`，拿它写 `.env` 会毁掉真值 ⇒ 拒绝。
                    if (SensitiveKeyRule.isSensitive(key) && SensitiveKeyRule.isMasked(current)) {
                        return APIResult<ConfigPO>(false,
                            "ENV_VALUE_REQUIRED: 首次绑定敏感配置项需要填写真实值（不能提交掩码）")
                    }
                    entity.value = Some(current)
                }
            }
            if (storedKey.isNone()) {
                if (!this.bindEnvKey(entityId, key)) {
                    return APIResult<ConfigPO>(false,
                        "ENV_KEY_BIND_FAILED: 绑定 env_key 失败（可能已被其他配置项占用）")
                }
            }
            return this.updateViaEnvKey(entityId, key, entity, userId)
        }

        // 表内 CRUD：`env_key` 两边都空，行为与改造前一致。
        if (userId.isEmpty()) {
            return this.update(entityId, entity)
        } else {
            return this.updateWithPermission(entityId, entity, userId)
        }
    }

    /**
     * 首次绑定：把 `env_key` 写回本行（仅当本行尚未绑定）。
     *
     * - 条件里带 `env_key is null` ⇒ 天然幂等，已绑定的行走不到这里；
     * - 唯一索引 `idx_config_env_key` 冲突时抛异常 ⇒ 返回 false，由调用方转错误码；
     * - 只改 `env_key` 与 `updated_at`，不碰 `value` / 三态 / 指纹
     *   （值与三态归 Gateway 与投影写入口）。
     *
     * 参数:
     *   - entityId: 行 id
     *   - envKey: `.env` 键名
     *
     * 返回:
     *   - Bool: 是否绑定成功
     */
    private func bindEnvKey(entityId: String, envKey: String): Bool {
        try {
            let executor = getExecutor()
            let affected = executor.setSql(
                "update config set env_key = ${sqlBind(executor, envKey)}, updated_at = ${sqlBind(executor, DateTime.now())} where id = ${sqlBind(executor, entityId)} and env_key is null"
            ).update
            affected > 0
        } catch (e: Exception) {
            LogUtils.error("ConfigService", "Failed to bind env_key for ${entityId}: ${e.message}")
            false
        }
    }

    /**
     * 管理页删除（`/config/del`）—— 按 `env_key` 分支。
     *
     * 参数:
     *   - entityId: 行 id
     *   - force: 是否强制删除（true 硬删、false 软删）
     *   - userId: 操作人（空串表示不做行级权限校验）
     *
     * 返回:
     *   - APIResult<Bool>: 是否删除成功
     */
    public func deleteWithEnvBranch(entityId: String, force: Bool, userId: String): APIResult<Bool> {
        let existing = getExecutor().findConfigById(entityId)
        let envKey = match (existing) {
            case Some(row) => ConfigService.envKeyOf(row)
            case None => None<String>
        }
        if (envKey.isSome()) {
            return this.deleteViaEnvKey(entityId, envKey.getOrThrow(), force, userId)
        }
        if (userId.isEmpty()) {
            this.delete(entityId, force)
        } else {
            this.deleteWithPermission(entityId, force, userId)
        }
    }

    /**
     * 新增（`env_key` 非空分支）：值走 Gateway，元数据单独落。
     *
     * 值没给时**不写 `.env`**（避免把既有真值覆盖成空串），
     * 只保证展示投影行存在。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - entity: 表单实体
     *   - creatorId: 操作人
     *
     * 返回:
     *   - APIResult<ConfigPO>: 新增后的配置行
     */
    private func createViaEnvKey(envKey: String, entity: ConfigPO, creatorId: String): APIResult<ConfigPO> {
        let valueOpt = entity.value
        if (valueOpt.isSome()) {
            // 空值守卫：同一判定点。若该 env_key 已有真实值，
            // 用空串「新增」同样会把声明层真值抹掉 ⇒ 与改值路径一致地拒绝。
            if (let Some(reason) <- rejectEmptyConfigValue(valueOpt.getOrDefault({ => "" }), loadConfigStoredValue(envKey))) {
                let failure = APIResult<ConfigPO>(false, reason)
                failure.errno = Some(ConfigWriteErrno.INVALID_PARAM)
                return failure
            }
            let outcome = ConfigWriteGateway().write(
                envKey,
                valueOpt.getOrDefault({ => "" }),
                WriteSource.AdminCrud,
                Some(creatorId)
            )
            if (!outcome.success) {
                let failure = APIResult<ConfigPO>(false, "${outcome.errno}: ${outcome.reason}")
                failure.errno = Some(outcome.errno)
                return failure
            }
        } else {
            let _ = ConfigProjectionWriter.upsert(
                envKey: envKey,
                displayValue: "",
                declaredHash: ConfigValueFingerprint.sha256Hex(""),
                sensitive: SensitiveKeyRule.isSensitive(envKey),
                writeSource: WriteSource.AdminCrud.toDbValue(),
                pendingRestart: true,
                syncStatus: "pending",
                operatorId: ConfigWriteGateway.normalizeOperatorId(Some(creatorId))
            )
        }
        let _ = ConfigProjectionWriter.updateMetadata(envKey: envKey, entity: entity)
        match (getExecutor().findConfigByEnvKey(envKey)) {
            case Some(row) => APIResult<ConfigPO>(row)
            case None => APIResult<ConfigPO>(false, "Config not found for env_key: ${envKey}")
        }
    }

    /**
     * 修改（`env_key` 非空分支）：值走 Gateway，元数据单独落。
     *
     * 表单没带 `value` 时**只更新元数据、不动 `.env`** ——
     * 否则一次只改名称的编辑会把真实密钥清空。
     *
     * 参数:
     *   - entityId: 行 id（行级权限校验用）
     *   - envKey: `.env` 键名
     *   - entity: 表单实体
     *   - userId: 操作人
     *
     * 返回:
     *   - APIResult<ConfigPO>: 修改后的配置行
     */
    private func updateViaEnvKey(entityId: String, envKey: String, entity: ConfigPO, userId: String): APIResult<ConfigPO> {
        if (!userId.isEmpty()) {
            let (hasPermission, reason) = PermissionUtils.checkWritePermission(userId, entityId, "config")
            if (!hasPermission) {
                return APIResult<ConfigPO>(false, reason)
            }
        }
        // 写前先看一眼库里已有的值：用来区分「用户把值清空了」（要拦）
        // 与「这个配置项本来就没有值」（不该拦）。
        let storedValue = match (getExecutor().findConfigByEnvKey(envKey)) {
            case Some(row) => row.value.getOrDefault({ => "" })
            case None => ""
        }
        let valueOpt = entity.value
        if (valueOpt.isSome()) {
            let raw = valueOpt.getOrDefault({ => "" })
            // 表单把值**清空**（提交空串）时拒绝写入，而不是把 `.env` 的真值抹成空。
            //
            // 「值没提交」（None）与「值被清空」（空串）是两件事：
            // 前者只改元数据、绝不动 `.env`（本方法原有的保护）；
            // 后者是用户显式提交的空值，若照写就会把声明层的真值清零 ——
            // 敏感键一旦被写空，真值**不可恢复**（库里只剩掩码）。
            // 要清空一个配置项请用删除（管理页删除 / `config unset`）。
            //
            // 判定规则只有一份（`rejectEmptyConfigValue`），与直调入口
            // `/config/key/:key`、Gateway 环节① 同源 ⇒ 三条入口口径必然一致。
            if (let Some(reason) <- rejectEmptyConfigValue(raw, storedValue)) {
                let failure = APIResult<ConfigPO>(false, reason)
                failure.errno = Some(ConfigWriteErrno.INVALID_PARAM)
                return failure
            }
            if (!raw.isEmpty()) {
                let outcome = ConfigWriteGateway().write(
                    envKey,
                    raw,
                    WriteSource.AdminCrud,
                    Some(userId)
                )
                if (!outcome.success) {
                    let failure = APIResult<ConfigPO>(false, "${outcome.errno}: ${outcome.reason}")
                    failure.errno = Some(outcome.errno)
                    return failure
                }
            }
        }
        let _ = ConfigProjectionWriter.updateMetadata(envKey: envKey, entity: entity)
        match (getExecutor().findConfigByEnvKey(envKey)) {
            case Some(row) => APIResult<ConfigPO>(row)
            case None => APIResult<ConfigPO>(false, "Config not found for env_key: ${envKey}")
        }
    }

    /**
     * 删除（`env_key` 非空分支）：真删 `.env` 键行 + config 软删。
     *
     * `force=true` 时在软删之后再硬删该行，保持既有 `del?force=true` 的语义。
     *
     * 参数:
     *   - entityId: 行 id（行级权限校验用）
     *   - envKey: `.env` 键名
     *   - force: 是否强制删除
     *   - userId: 操作人
     *
     * 返回:
     *   - APIResult<Bool>: 是否删除成功
     */
    private func deleteViaEnvKey(entityId: String, envKey: String, force: Bool, userId: String): APIResult<Bool> {
        if (!userId.isEmpty()) {
            let (hasPermission, reason) = PermissionUtils.checkWritePermission(userId, entityId, "config")
            if (!hasPermission) {
                return APIResult<Bool>(false, reason)
            }
        }
        let outcome = ConfigWriteGateway().unset(envKey, WriteSource.AdminCrud, Some(userId))
        if (!outcome.success) {
            let failure = APIResult<Bool>(false, "${outcome.errno}: ${outcome.reason}")
            failure.errno = Some(outcome.errno)
            return failure
        }
        if (force) {
            let _ = getExecutor().deleteConfigById(entityId)
        }
        APIResult<Bool>(true)
    }

    /**
     * 按 `env_key` 真删配置（CLI `config unset` 专用）。
     *
     * 与改造前的差别：此前 CLI 走 `updateConfigByKey(key, "")`，
     * 只是把值写成空串、`.env` 里的键行仍在；现在真正移除键行。
     *
     * 参数:
     *   - envKey: `.env` 键名
     *   - operatorId: 操作人标识（非 UUID 会被降级为无操作人）
     *   - channel: 来源标识（`cli` / `api` / `import` / `batch`）
     *
     * 返回:
     *   - APIResult<Bool>: 是否删除成功
     */
    public func unsetConfigByKey(envKey: String, operatorId: String, channel: String): APIResult<Bool> {
        let outcome = ConfigWriteGateway().unset(
            envKey,
            ConfigWriteSource.fromChannelTag(channel),
            Some(operatorId)
        )
        if (!outcome.success) {
            let failure = APIResult<Bool>(false, "${outcome.errno}: ${outcome.reason}")
            failure.errno = Some(outcome.errno)
            return failure
        }
        APIResult<Bool>(true)
    }
}
