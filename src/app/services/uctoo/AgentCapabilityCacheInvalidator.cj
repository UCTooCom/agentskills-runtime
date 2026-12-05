/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import magic.app.models.uctoo.UserHasRolesPO
import magic.log.LogUtils

/**
 * 能力交集缓存失效触发器（P3-T25 双触发失效，design §4.1 / review I7）
 *
 * ## 为什么需要独立触发器
 *
 * EffectivePermissionResolver 的 60s 缓存必须能被两类变更立即打掉：
 *   1. **人类角色/授权变更** —— user_has_roles、role_has_permission 的增删改
 *      （影响 rbacPermissions(user)）
 *   2. **agent 能力编辑** —— agents.permissions 的写入（影响 capabilities(def)）
 *
 * 这两类写入分散在 UserHasRolesService / RoleHasPermissionService /
 * AgentsService 三个类里，若各自推导「谁受影响了」，会出现同一份推导逻辑
 * 散落三处、后续容易漏改的维护隐患。故把推导集中到本类，调用方只管调。
 *
 * ## 失效范围的推导
 *
 * - 角色关联变更（user_has_roles）：受影响的是**该行的 userId**。
 * - 角色授权变更（role_has_permission）：受影响的是**持有该角色的所有用户**
 *   （需按 roleId 反查 user_has_roles；查不到则保守地不做失效 ——
 *   缓存 60s 后自然过期，不影响正确性，只影响生效时效）。
 * - 能力编辑（agents.permissions）：受影响的是**该 agent 定义**，
 *   但缓存键是 `user|def`，不知道哪些 user 持有该 def，
 *   故按 def 后缀全量失效（缓存条目量级为「用户数 × 涉及 agent 数」，可控）。
 */
public class AgentCapabilityCacheInvalidator {
    private let userHasRolesService: UserHasRolesService

    public init(userHasRolesService: UserHasRolesService) {
        this.userHasRolesService = userHasRolesService
    }

    /**
     * 角色关联变更 → 失效该用户的缓存。
     */
    public func invalidateByUser(userId: String): Unit {
        if (userId.isEmpty()) {
            return
        }
        EffectivePermissionResolver.invalidateByUser(userId)
    }

    /**
     * 角色关联变更（从 user_has_roles 行读 userId）。
     */
    public func invalidateByUserHasRoles(userHasRoles: UserHasRolesPO): Unit {
        invalidateByUser(userHasRoles.userId)
    }

    /**
     * 角色授权变更 → 失效持有该角色的所有用户的缓存。
     */
    public func invalidateByRoleId(roleId: String): Unit {
        if (roleId.isEmpty()) {
            return
        }
        let users = userHasRolesService.findByRoleId(roleId)
        var count = 0
        for (u in users) {
            invalidateByUser(u.userId)
            count++
        }
        LogUtils.info("[AgentCapabilityCacheInvalidator] role auth changed roleId=${roleId}, invalidated ${count} user(s)")
    }

    /**
     * agent 能力编辑 → 失效该 def 的缓存。
     */
    public func invalidateByAgentDef(agentDefId: String): Unit {
        if (agentDefId.isEmpty()) {
            return
        }
        EffectivePermissionResolver.invalidateByDef(agentDefId)
    }
}
