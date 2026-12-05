/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import magic.app.utils.auth.JWTUtil
// 同包存在 `import f_orm.*` 的文件（AgentsService / UserHasRolesService /
// RoleHasPermissionService），f_orm 会传递引入 f_config.Config，与
// magic.config.Config 同名 ⇒ 裸名 `Config.` 会报 "ambiguous use of 'Config'"。
// 统一用别名 AppConfig（项目既有先例：CosConfig.cj / MailConfig.cj）。
import magic.config.{Config as AppConfig}
import magic.log.LogUtils
import magic.tool.{TokenManager, ToolPermissionRegistry, AgentCapabilityProvider}

/**
 * 委托身份三元组（instanceId / delegationId / actorType）。
 * 与 OperateLogService.resolveDelegationTuple 同语义，供工具级闸门复用。
 */
public struct DelegationIdentity {
    public let instanceId: String
    public let delegationId: String
    public let actorType: String

    init(instanceId: String, delegationId: String, actorType: String) {
        this.instanceId = instanceId
        this.delegationId = delegationId
        this.actorType = actorType
    }
}

/**
 * 工具级能力交集闸门（P3-T28，design §4.2）
 *
 * ## 为什么复用既有 PermissionChecker 而不是另建映射
 *
 * 仓库已有完整的工具级权限基础设施：
 *   - `ToolPermissionRegistry`：20+ 内置工具的 permissionPath / 敏感级别 / 二次确认
 *   - `PermissionChecker`：按 userId 校验工具权限（精确 + `*` / 根路径通配(`/` 后接 `*`) / 前缀通配）
 *   - `ToolDispatcher.dispatchInternal`：所有工具执行的统一入口，已调用 permissionChecker
 *
 * 因此本闸门**不重复造工具→权限的映射表**，只在既有检查之上叠加一层
 * 「agent 声明能力 ∩ 人类 RBAC」的交集判定（agent_instance 主体专有）。
 *
 * ## 命名空间映射
 *
 * 工具权限的 permissionPath 是 API 路径（`/api/v1/tools/fs/read`），
 * 与 agent 声明的表名权限（`database.uctoo.agents`）是**不同命名空间**。
 * 故工具级判定统一映射到 `tool:<tool_name>` 形态：
 *   - 优先取工具定义自带的 permission 字段（若未来补充三段式）；
 *   - 否则按 `tool:<tool_name>` 构造；
 *   - agent 声明侧用 `tool:*`（该类工具全通）或 `tool:<name>` 精确声明来覆盖。
 *
 * ## fail-closed
 *
 * 映射不到工具（ToolPermissionRegistry 未注册）→ 记
 * `denied_by=no_permission_mapping` 并拒绝（design §4.3）。
 */
public class AgentToolPermissionGate <: AgentCapabilityProvider {
    private let resolver: EffectivePermissionResolver

    public init(resolver: EffectivePermissionResolver) {
        this.resolver = resolver
    }

    /**
     * 实现 AgentCapabilityProvider：供 ToolDispatcher 注入调用。
     */
    public func checkToolCapability(userId: String, toolName: String): Bool {
        return checkToolPermission(userId, toolName)
    }

    /**
     * 从服务端持有的委托 token 解析委托身份。
     *
     * 委托 token（含 dlg/ins/def/aty claims）只在 TokenManager 的
     * `u:{userId}` 槽里；前端 HTTP 请求带的是普通 access_token（只有
     * user/session claim），拿不到委托身份 —— 与 P2-T21 的处理一致。
     *
     * 返回的 actorType 为空串表示**不是委托主体**（人类直连 / 老 token）。
     */
    public static func resolveIdentity(userId: String): DelegationIdentity {
        if (userId.isEmpty()) {
            return DelegationIdentity("", "", "")
        }
        let tokenOpt = TokenManager.getInstance().getToken("u:" + userId)
        if (let Some(ti) <- tokenOpt) {
            if (ti.isValid()) {
                let jwtUtil = JWTUtil(AppConfig.jwtSecret, 172800, 604800)
                if (let Some(p) <- jwtUtil.verifyToken(ti.accessToken)) {
                    // p.userId == userId 校验防跨用户串号
                    if (p.userId == userId && !p.instanceId.isEmpty()) {
                        return DelegationIdentity(p.instanceId, p.delegationId, p.actorType)
                    }
                }
            }
        }
        return DelegationIdentity("", "", "")
    }

    /**
     * 工具级能力判定。
     *
     * @param userId 人类用户 id
     * @param toolName 工具名
     * @return true = 放行；false = 拒绝
     */
    public func checkToolPermission(userId: String, toolName: String): Bool {
        // 1. 非委托主体 → 直接放行（人类 / agent_service 行为不变）
        let identity = AgentToolPermissionGate.resolveIdentity(userId)
        if (identity.actorType != "agent_instance") {
            return true
        }

        // 2. 工具 → 权限名映射（fail-closed）
        let required = mapToolToPermission(toolName)
        if (required.isEmpty()) {
            LogUtils.info("[AgentToolPermissionGate] denied_by=no_permission_mapping tool=${toolName}")
            return if (isEnforceEnabled()) { false } else { true }
        }

        // 3. 求交
        let defId = resolver.resolveAgentDefId(identity.instanceId, "")
        let result = resolver.resolve(userId, defId, required)
        if (result.allowed) {
            LogUtils.info("[AgentToolPermissionGate] allowed tool=${toolName} required=${required} via=intersection")
            return true
        }

        // 4. shadow mode：只记日志不拦截
        if (!isEnforceEnabled()) {
            LogUtils.info("[AgentToolPermissionGate] denied_by=${result.deniedBy}(shadow) tool=${toolName} required=${required}")
            return true
        }
        LogUtils.info("[AgentToolPermissionGate] denied_by=${result.deniedBy} tool=${toolName} required=${required}")
        return false
    }

    /**
     * 工具名 → 三段式权限名。
     *
     * 规则（design §4.2）：
     *   1. 工具已在 ToolPermissionRegistry 注册 → 视为该工具有权限语义，
     *      映射为 `tool:<tool_name>`；
     *   2. 未注册 → 返回空串（调用方 fail-closed 拒绝）。
     */
    public static func mapToolToPermission(toolName: String): String {
        if (toolName.isEmpty()) {
            return ""
        }
        let permOpt = ToolPermissionRegistry.getPermission(toolName)
        if (permOpt.isNone()) {
            return ""
        }
        return "tool:${toolName}"
    }

    /**
     * P3-T29 shadow mode 开关：AGENT_PERMISSION_INTERSECTION_ENFORCE。
     * 默认 false（只记日志不拦截）。
     */
    private func isEnforceEnabled(): Bool {
        AppConfig.parseBoolEnv("AGENT_PERMISSION_INTERSECTION_ENFORCE", false)
    }
}
