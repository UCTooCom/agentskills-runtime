/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.dao.uctoo

// ========== 自定义引入区域（在此区域添加自定义import，不会被覆盖）==========

// ========== 自动生成代码区域（以下代码会被自动生成覆盖）==========
//#region AutoCreateCode

import std.collection.*
import std.time.DateTime
import f_orm.*
import f_orm.macros.*
import f_orm.sql.{Pagination, SqlPartial}
import magic.app.models.uctoo.AgentInstancePO
import magic.log.LogUtils

/**
 * AgentInstanceDAO - agent_instance数据访问接口
 *
 * 提供agent_instance表的标准CRUD操作，遵循UCTOO V4 ORM规范
 *
 * 设计原则：
 * 1. DAO层只负责数据访问，不包含业务逻辑
 * 2. 所有查询方法不过滤软删除数据，返回完整数据集
 * 3. 软删除数据的显示/过滤由Service层或API使用方根据业务需求决定
 * 4. 使用 setSql 方法构建查询，避免 FROM().WHERE().first() 的问题
 */
@DAO
public interface AgentInstanceDAO <: RootDAO {
    prop executor: SqlExecutor

    // ==================== 插入操作 ====================

    /**
     * 插入agent_instance（id由数据库自动生成UUID）
     * @param entity AgentInstancePO对象
     * @return 插入成功返回生成的ID，失败返回空字符串
     */
    func insertAgentInstance(entity: AgentInstancePO): String {
        executor.setSql('''
            insert into agent_instance(
                agent_def_id,
                owner_user_id,
                status,
                display_name,
                config_override,
                memory_scope,
                materialized_reason,
                first_materialized_at,
                last_active_at,
                creator,
                created_at,
                updated_at,
                deleted_at
            ) values(
${arg(entity.agentDefId)},
                ${arg(entity.ownerUserId)},
                ${arg(entity.status)},
                ${arg(entity.displayName)},
                ${arg(entity.configOverride)},
                ${arg(entity.memoryScope)},
                ${arg(entity.materializedReason)},
                ${arg(entity.firstMaterializedAt)},
                ${arg(entity.lastActiveAt)},
                ${arg(entity.creator)},
                ${arg(entity.createdAt)},
                ${arg(entity.updatedAt)},
                ${arg(entity.deletedAt)}
            )
            returning id
        ''').singleFirst<String>() ?? ""
    }

    // ==================== 单条查询 ====================

    /**
     * 根据ID查询agent_instance
     * @param id agent_instanceID
     * @return agent_instance对象（Option类型）
     */
    func findAgentInstanceById(id: String): Option<AgentInstancePO> {
        executor.setSql('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance where id = ${arg(id)}
        ''').first<AgentInstancePO>()
    }

    // ==================== 更新操作 ====================

    /**
     * 更新agent_instance
     * @param entity agent_instance对象
     * @return 影响行数
     */
    func updateAgentInstance(entity: AgentInstancePO): Int64 {
        executor.setSql('''
            update agent_instance set
                agent_def_id = ${arg(entity.agentDefId)},
                owner_user_id = ${arg(entity.ownerUserId)},
                status = ${arg(entity.status)},
                display_name = ${arg(entity.displayName)},
                config_override = ${arg(entity.configOverride)},
                memory_scope = ${arg(entity.memoryScope)},
                materialized_reason = ${arg(entity.materializedReason)},
                first_materialized_at = ${arg(entity.firstMaterializedAt)},
                last_active_at = ${arg(entity.lastActiveAt)},
                creator = ${arg(entity.creator)},
                deleted_at = ${arg(entity.deletedAt)},
                updated_at = ${arg(DateTime.now())}
            where id = ${arg(entity.id)}
        ''').update
    }

    // ==================== 删除操作 ====================

    /**
     * 软删除agent_instance
     * @param id agent_instanceID
     * @return 影响行数
     */
    func softDeleteAgentInstanceById(id: String): Int64 {
        executor.setSql('''
            update agent_instance set deleted_at = ${arg(DateTime.now())} where id = ${arg(id)}
        ''').update
    }

    /**
     * 恢复软删除的agent_instance
     * @param id agent_instanceID
     * @return 影响行数
     */
    func restoreAgentInstanceById(id: String): Int64 {
        executor.setSql('''
            update agent_instance set deleted_at = null where id = ${arg(id)}
        ''').update
    }

    /**
     * 硬删除agent_instance
     * @param id agent_instanceID
     * @return 影响行数
     */
    func deleteAgentInstanceById(id: String): Int64 {
        executor.setSql('''
            delete from agent_instance where id = ${arg(id)}
        ''').delete
    }

    // ==================== 列表查询 ====================

    /**
     * 分页查询所有agent_instance
     * @param page 页码（从1开始）
     * @param size 每页大小
     * @return 分页结果
     */
    func findAllAgentInstancePage(page: Int64, size: Int64): Pagination<AgentInstancePO> {
        executor.page<AgentInstancePO>('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance order by created_at desc
        ''', size, page: page)
    }

    /**
     * 分页查询agent_instance列表（按创建者）
     * @param creator 创建者ID
     * @param page 页码（从1开始）
     * @param size 每页大小
     * @return 分页结果
     */
    func findAgentInstanceByCreatorPage(creator: String, page: Int64, size: Int64): Pagination<AgentInstancePO> {
        executor.page<AgentInstancePO>('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance where creator = ${arg(creator)} order by created_at desc
        ''', size, page: page)
    }

    /**
     * 查询所有agent_instance（不分页）
     * @return agent_instance列表
     */
    func listAllAgentInstance(): ArrayList<AgentInstancePO> {
        executor.setSql('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance order by created_at desc
        ''').list<AgentInstancePO>()
    }

    /**
     * 批量查询agent_instance
     * @param ids ID列表
     * @return agent_instance列表
     */
    func findAgentInstanceByIds(ids: ArrayList<String>): ArrayList<AgentInstancePO> {
        if (ids.isEmpty()) {
            return ArrayList<AgentInstancePO>()
        }
        executor.setSql('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance where id ${IN(ids)}
        ''').list<AgentInstancePO>()
    }

    // ==================== 统计操作 ====================

    /**
     * 统计创建者的agent_instance数量
     * @param creator 创建者ID
     * @return 数量
     */
    func countAgentInstanceByCreator(creator: String): Int64 {
        executor.setSql('''
            select count(*) from agent_instance where creator = ${arg(creator)}
        ''').first<Int64>() ?? 0
    }

    /**
     * 统计所有agent_instance数量
     * @return 数量
     */
    func countAllAgentInstance(): Int64 {
        executor.setSql('''
            select count(*) from agent_instance
        ''').first<Int64>() ?? 0
    }


    /**
     * 分页查询agent_instance列表（带过滤条件）
     * @param link 链接模糊查询
     * @param description 描述模糊查询
     * @param deletedAt 软删除筛选 (null: 未删除, "not_null": 已删除, None: 不过滤)
     * @param page 页码（从1开始）
     * @param size 每页大小
     * @return 分页结果
     */
    func findAgentInstanceByFilterPage(link: ?String, description: ?String, deletedAt: ?String, page: Int64, size: Int64): Pagination<AgentInstancePO> {
        let sql = StringBuilder()
        sql.append("select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance where 1=1")

        if (let Some(linkVal) <- link) {
            if (linkVal != "") {
                sql.append(" and link like ${arg('%' + linkVal + '%')}")
            }
        }

        if (let Some(descVal) <- description) {
            if (descVal != "") {
                sql.append(" and description like ${arg('%' + descVal + '%')}")
            }
        }

        // 处理 deleted_at 筛选
        if (let Some(deletedAtVal) <- deletedAt) {
            if (deletedAtVal == "null") {
                // 未删除的数据
                sql.append(" and deleted_at is null")
            } else if (deletedAtVal == "not_null") {
                // 已删除的数据（回收站）
                sql.append(" and deleted_at is not null")
            }
        }

        sql.append(" order by created_at desc")

        executor.page<AgentInstancePO>(sql.toString(), size, page: page)
    }

    /**
     * 批量软删除agent_instance
     * @param ids ID列表
     * @return 影响行数
     */
    func batchSoftDeleteAgentInstance(ids: ArrayList<String>): Int64 {
        if (ids.isEmpty()) {
            return 0
        }
        executor.setSql('''
            update agent_instance set deleted_at = ${arg(DateTime.now())} where id ${IN(ids)}
        ''').update
    }

    /**
     * 批量硬删除agent_instance
     * @param ids ID列表
     * @return 影响行数
     */
    func batchDeleteAgentInstance(ids: ArrayList<String>): Int64 {
        if (ids.isEmpty()) {
            return 0
        }
        executor.setSql('''
            delete from agent_instance where id ${IN(ids)}
        ''').delete
    }

    /**
     * 动态条件查询agent_instance（支持完整查询操作符）
     *
     * @param whereClause WHERE 子句字符串（不包含 WHERE 关键字）
     * @param orderByClause ORDER BY 子句字符串（不包含 ORDER BY 关键字）
     * @param page 页码（从1开始）
     * @param size 每页大小
     * @return 分页结果
     *
     * 使用示例：
     * - whereClause: "name LIKE '%test%' AND status = 'active'"
     * - orderByClause: "created_at DESC, name ASC"
     */
    func findAgentInstanceByDynamicCondition(whereClause: String, orderByClause: String, page: Int64, size: Int64): Pagination<AgentInstancePO> {
        let sql = StringBuilder()
        sql.append("select id, agent_def_id, owner_user_id, status, display_name, config_override, memory_scope, materialized_reason, first_materialized_at, last_active_at, creator, created_at, updated_at, deleted_at from agent_instance")

        if (!whereClause.isEmpty()) {
            sql.append(" where ${whereClause}")
        }

        if (!orderByClause.isEmpty()) {
            sql.append(" order by ${orderByClause}")
        } else {
            sql.append(" order by created_at desc")
        }

        executor.page<AgentInstancePO>(sql.toString(), size, page: page)
    }

    /**
     * 使用 f_orm Condition API 查询agent_instance
     *
     * @param whereClause WHERE 子句字符串
     * @param orderByClause ORDER BY 子句字符串
     * @param page 页码（从1开始）
     * @param size 每页大小
     * @return 分页结果
     */
    func findAgentInstanceByCondition(whereClause: String, orderByClause: String, page: Int64, size: Int64): Pagination<AgentInstancePO> {
        let fromClause = executor.FROM<AgentInstancePO>()

        // 应用 WHERE 条件
        if (!whereClause.isEmpty()) {
            fromClause.WHERE(whereClause)
        }

        // 应用 ORDER BY
        if (!orderByClause.isEmpty()) {
            fromClause.ORDER_BY { => orderByClause }
        } else {
            fromClause.ORDER_BY { => "created_at DESC" }
        }

        // 执行分页查询
        fromClause.page<AgentInstancePO>(size, page: page)
    }

    /**
     * 清空回收站（硬删除所有已软删除的agent_instance）
     * @return 影响行数
     */
    func emptyRecycleBinAgentInstance(): Int64 {
        executor.setSql('''
            delete from agent_instance where deleted_at is not null
        ''').delete
    }

//#endregion AutoCreateCode
// ========== 定制开发方法（在此区域添加自定义方法）==========

    // ---------- 惰性物化（P2-T19/T20，design §3.2 / §5）----------
    // 说明：按 UNIQUE(def, owner) 幂等 upsert。instance id 用派生值（DelegationIdUtil），
    //      不依赖数据库序列；重复触发只刷新 last_active_at / materialized_reason，不产生新行。
    //      采用 INSERT ... ON CONFLICT DO UPDATE 原生 SQL，参数全部走 arg()，与委托会话插入同构。

    /**
     * 幂等物化 agent_instance：存在则刷新，不存在则插入。
     * @param instanceId 派生的实例 id（DelegationIdUtil.deriveInstanceId）
     * @param defId agent 定义 id
     * @param ownerId 归属人类 id
     * @param reason 物化原因（如 lrt_submit / first_memory / first_config）
     * @return 实例 id（成功），失败返回空串
     */
    func upsertMaterializedInstance(
        instanceId: String,
        defId: String,
        ownerId: String,
        reason: String
    ): String {
        // status / config_override / memory_scope 三列 DDL 均有 DEFAULT，不显式插入，
        // 避免 json 类型转换（::json）在参数化 SQL 里的兼容风险。
        executor.setSql('''
            insert into agent_instance(
                id, agent_def_id, owner_user_id, materialized_reason,
                first_materialized_at, last_active_at, creator,
                created_at, updated_at
            ) values(
                ${arg(instanceId)},
                ${arg(defId)},
                ${arg(ownerId)},
                ${arg(reason)},
                ${arg(DateTime.now())},
                ${arg(DateTime.now())},
                ${arg(ownerId)},
                ${arg(DateTime.now())},
                ${arg(DateTime.now())}
            )
            on conflict (agent_def_id, owner_user_id) do update set
                status = 'active',
                materialized_reason = excluded.materialized_reason,
                last_active_at = excluded.last_active_at,
                deleted_at = null,
                updated_at = excluded.updated_at
            returning id
        ''').singleFirst<String>() ?? ""
    }

    /** 按 (def, owner) 查是否已物化（幂等判定 / 审计用） */
    func findAgentInstanceByDefOwner(defId: String, ownerId: String): Option<AgentInstancePO> {
        executor.setSql('''
            select id, agent_def_id, owner_user_id, status, display_name, config_override,
                   memory_scope, materialized_reason, first_materialized_at, last_active_at,
                   creator, created_at, updated_at, deleted_at
            from agent_instance
            where agent_def_id = ${arg(defId)} and owner_user_id = ${arg(ownerId)}
              and deleted_at is null
        ''').first<AgentInstancePO>()
    }
}
