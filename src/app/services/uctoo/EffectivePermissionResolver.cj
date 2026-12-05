/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.uctoo

import std.collection.{ArrayList, HashMap, HashSet}
import std.sync.Mutex
import std.time.DateTime
import std.io.ByteBuffer
import std.unicode.UnicodeStringExtension
import stdx.encoding.json.stream.JsonReader
import magic.core.agent.AgentPermission
import magic.log.LogUtils

/**
 * 权限交集条目：agent 声明的一项能力（归一后）。
 *
 * 归一后形态 = `<RBAC 权限名>:<action>`，其中 `<RBAC 权限名>` 是库内
 * permissions 表中真实存在的权限名（实测为 type=1 的纯表名权限，
 * 如 `database.uctoo.agents`），`action` 是标注维度（read/write/execute）。
 */
private class CapabilityEntry {
    /** 归一后的 RBAC 权限名（与库内 permissions.permission_name 逐字相等） */
    let resource: String
    /** 动作维度标注；`*` 表示不限动作 */
    let action: String
    /** 原始声明（用于日志定位） */
    let raw: String

    init(resource: String, action: String, raw: String) {
        this.resource = resource
        this.action = action
        this.raw = raw
    }
}

/**
 * 权限缓存条目。
 * 仓颉不允许在 class 体内声明 class，故此类型提到文件顶层
 * （`private` 顶层声明仅本文件可见，与原先的可见性等价）。
 */
private class CacheEntry {
    let permissions: HashSet<String>
    let expiresAt: Int64

    init(permissions: HashSet<String>, expiresAt: Int64) {
        this.permissions = permissions
        this.expiresAt = expiresAt
    }
}

/**
 * 有效权限判定结果。
 *
 * - `allowed`：是否放行
 * - `deniedBy`：拒绝原因（deny_list / intersection / no_permission_mapping /
 *   agent_not_declared / rbac_missing）；放行时为空串
 * - `required`：被要求的权限名
 */
public struct EffectivePermissionResult {
    public let allowed: Bool
    public let deniedBy: String
    public let required: String

    init(allowed: Bool, deniedBy: String, required: String) {
        this.allowed = allowed
        this.deniedBy = deniedBy
        this.required = required
    }
}

/**
 * 有效权限解析器（P3-T25 / T-26，design §4.1）
 *
 * 算法（短路顺序）：
 *   1. 命中 DENY_LIST            → 拒绝，denied_by=deny_list
 *   2. agent 未声明该能力        → 拒绝，denied_by=agent_not_declared
 *   3. 人类 RBAC 不含该权限      → 拒绝，denied_by=rbac_missing
 *   4. 交集为空                  → 拒绝，denied_by=intersection
 *   5. 否则放行
 *
 * 【映射规则：实测库结构后确定，与 design §4.5 初稿不同】
 *   design 初稿假设存量声明 `database.uctoo.<table>:<action>` 应迁移为
 *   三段式 `uctoo:<table>:<action>`。实测该假设不成立：
 *     - 库内 permissions 表不存在任何 `uctoo:<table>:<action>` 形态的权限名
 *       （uctoo: 前缀只有 i18/lang/permissions/uctoo_role/uctoo_user 五个模块）；
 *     - RBAC 侧真实存在的是**纯表名权限**（type=1），且 13 项存量声明的
 *       resource 100% 命中；
 *     - RBAC 侧无表级 :read/:write/:execute 粒度，action 维度由 type=3 的
 *       API 路由权限承载；`findPermissionsByNames` 是 `IN (...)` 精确匹配，
 *       **无前缀继承**。
 *   故本解析器按「**resource 即 RBAC 权限名、action 为标注维度**」求交：
 *   agent 声明 `database.uctoo.agents:read` 与人类被授予
 *   `database.uctoo.agents` 视为**同一能力**（resource 精确相等即可）。
 *   详见 sql/incremental/20261121_agent_capability_migrate.sql 头部说明。
 *
 * 缓存：按 (user, def) 缓存 60s；双触发失效——角色变更 / agent 能力编辑。
 */
public class EffectivePermissionResolver {
    /** 缓存 TTL（毫秒） */
    private static let CACHE_TTL_MS: Int64 = 60000

    /**
     * DENY_LIST（P3-T26）：命中一律硬拒绝，不因 intersection 结果而放行。
     * 判定按「资源名」精确匹配或后缀匹配，大小写不敏感。
     */
    private static let DENY_LIST: ArrayList<String> = ArrayList<String>([
        "user:password",       // 改密码
        "user:authorization",   // 授权
        "user:delete",         // 删帐号
        "payment",             // 支付
        "system:config:write", // 系统配置写入
        "permissions:write"    // 权限表写入
    ])

    private static let _cache = HashMap<String, CacheEntry>()
    private static let _cacheMutex = Mutex()

    /** 注入的服务（组合根传入，避免本类自行 new 造成环） */
    private let userHasRolesService: UserHasRolesService
    private let roleHasPermissionService: RoleHasPermissionService
    private let agentsService: AgentsService
    private let agentInstanceService: AgentInstanceService

    public init(
        userHasRolesService: UserHasRolesService,
        roleHasPermissionService: RoleHasPermissionService,
        agentsService: AgentsService,
        agentInstanceService: AgentInstanceService
    ) {
        this.userHasRolesService = userHasRolesService
        this.roleHasPermissionService = roleHasPermissionService
        this.agentsService = agentsService
        this.agentInstanceService = agentInstanceService
    }

    private static func nowMillis(): Int64 {
        (DateTime.now() - DateTime.UnixEpoch).toMilliseconds()
    }

    private static func cacheKey(userId: String, agentDefId: String): String {
        "${userId}|${agentDefId}"
    }

    /**
     * 判断某项能力是否命中 DENY_LIST。
     * 规则：required 精确等于某条目，或以 `:<条目>` 结尾（如 `uctoo_user:password`
     * 命中 `user:password` 的场景由调用方保证前缀语义，此处按段级包含判定）。
     */
    private static func isDenied(required: String): Bool {
        let lower = required.toLower()
        for (item in DENY_LIST) {
            let target = item.toLower()
            if (lower == target) {
                return true
            }
            // 后缀段匹配：required 以 ":<target>" 结尾
            if (lower.endsWith(":" + target)) {
                return true
            }
            // 段级包含：required 的任一段与 target 的末段同名且 target 含段分隔
            if (target.contains(":") && lower.contains(target)) {
                return true
            }
        }
        false
    }

    /**
     * 归一化 agent 声明的能力列表。
     * 形如 `database.uctoo.agents:read` → resource=`database.uctoo.agents`、
     * action=`read`；`tool:*` 之类通配由 AgentPermission.parse 归一。
     * 解析失败（非法串）直接跳过 —— 调用方按「未声明」处理，即 fail-closed。
     */
    private static func parseCapabilities(rawList: ArrayList<String>): ArrayList<CapabilityEntry> {
        let result = ArrayList<CapabilityEntry>()
        for (raw in rawList) {
            if (let Some(perm) <- AgentPermission.parse(raw)) {
                result.add(CapabilityEntry(perm.resource, perm.action, raw))
            } else {
                LogUtils.warn("[EffectivePermissionResolver] capability parse failed (ignored, fail-closed): ${raw}")
            }
        }
        result
    }

    /**
     * 读取人类用户的 RBAC 权限名集合（复用 RequirePermissionMiddleware 的链路：
     * user_has_roles → role_has_permission → permission_name）。
     */
    private func rbacPermissionsOf(userId: String): HashSet<String> {
        let result = HashSet<String>()
        let userRoles = userHasRolesService.findByUserId(userId)
        if (userRoles.isEmpty()) {
            return result
        }
        let roleIds = ArrayList<String>()
        for (ur in userRoles) {
            roleIds.add(ur.roleId)
        }
        let perms = roleHasPermissionService.findByRoleIds(roleIds)
        for (p in perms) {
            result.add(p.permissionName)
        }
        return result
    }

    /**
     * 读取 agent 定义声明的能力列表（agents.permissions json 数组）。
     *
     * permissions 列在库中是 json 类型，PO 里落为 json 数组字符串
     * （形如 `["a:b","c:d"]`）。`JsonReader` 只接受 InputStream / ByteBuffer，
     * **不接受 String** ⇒ 先 `ByteBuffer(perms.toArray())` 再 `readValue<ArrayList<String>>()`
     * （与 `libs/jsonvalue/src/jsonvalue.cj:59-62` 的 `JsonValue.parse(String)` 实现一致）。
     * 另外：`JsonValue.parse` 属于 `jsonvalue` 包的自定义枚举，**不是** stdx 标准库
     * `stdx.encoding.json.JsonValue` 的成员，两者不可混用。
     */
    private func declaredCapabilitiesOf(agentDefId: String): ArrayList<String> {
        let result = ArrayList<String>()
        let res = agentsService.getById(agentDefId)
        if (!res.success) {
            return result
        }
        if (let Some(a) <- res.data) {
            if (let Some(perms) <- a.permissions) {
                try {
                    let buffer = ByteBuffer(perms.toArray())
                    let reader = JsonReader(buffer)
                    let items = reader.readValue<ArrayList<String>>()
                    for (s in items) {
                        result.add(s)
                    }
                } catch (e: Exception) {
                    LogUtils.warn("[EffectivePermissionResolver] parse permissions json failed (fail-closed): ${e.message}")
                    return ArrayList<String>()
                }
            }
        }
        return result
    }

    /**
     * 取 agent 实例对应的定义 id。
     * 优先用入参 agentDefId；为空时按 instanceId 反查 agent_instance 表。
     */
    public func resolveAgentDefId(instanceId: String, agentDefId: String): String {
        if (!agentDefId.isEmpty()) {
            return agentDefId
        }
        if (instanceId.isEmpty()) {
            return ""
        }
        let res = agentInstanceService.getById(instanceId)
        if (res.success) {
            if (let Some(i) <- res.data) {
                return i.agentDefId
            }
        }
        return ""
    }

    /**
     * 核心判定：给定人类用户与 agent 定义，判断 required 权限是否放行。
     *
     * @param userId 人类用户 id（决策 5：creator/user 始终是人类）
     * @param agentDefId agent 定义 id
     * @param required 需要的权限名（RBAC 侧权限名，或 tool:<name> 形态）
     */
    public func resolve(userId: String, agentDefId: String, required: String): EffectivePermissionResult {
        // 1. DENY_LIST 短路
        if (EffectivePermissionResolver.isDenied(required)) {
            LogUtils.info("[EffectivePermissionResolver] denied_by=deny_list user=${userId} def=${agentDefId} required=${required}")
            return EffectivePermissionResult(false, "deny_list", required)
        }

        // 2. 取 agent 声明能力
        let declared = parseCapabilities(declaredCapabilitiesOf(agentDefId))
        if (declared.isEmpty()) {
            LogUtils.info("[EffectivePermissionResolver] denied_by=agent_not_declared user=${userId} def=${agentDefId} required=${required}")
            return EffectivePermissionResult(false, "agent_not_declared", required)
        }

        // 3. 取人类 RBAC 权限（带 60s 缓存）
        let rbac = rbacPermissionsWithCache(userId, agentDefId)

        // 4. 求交：agent 声明中存在 resource 命中 required 的项，
        //    且该 RBAC 权限名也在人类权限集合中
        var capabilityHit = false
        for (cap in declared) {
            if (!EffectivePermissionResolver.resourceMatches(cap.resource, required)) {
                continue
            }
            capabilityHit = true
            if (EffectivePermissionResolver.rbacGrants(rbac, cap.resource)) {
                LogUtils.info("[EffectivePermissionResolver] allowed user=${userId} def=${agentDefId} required=${required} via=${cap.raw}")
                return EffectivePermissionResult(true, "", required)
            }
        }

        let deniedBy = if (!capabilityHit) { "agent_not_declared" } else { "intersection" }
        LogUtils.info("[EffectivePermissionResolver] denied_by=${deniedBy} user=${userId} def=${agentDefId} required=${required}")
        return EffectivePermissionResult(false, deniedBy, required)
    }

    /**
     * agent 声明的 resource 与所需权限是否指同一能力。
     *
     * 两种 required 形态：
     * 1. **表名权限名**（如 `database.uctoo.agents`）—— 路由级判定时，
     *    由 resolve() 先把路由映射成表名再传入。
     * 2. **工具级权限名**（如 `tool:file_read`）—— 直接字符串比对。
     *
     * 匹配规则：
     * - 精确相等 → 命中
     * - 声明侧为 `*`（全通）→ 命中
     * - 声明侧为 `<resource>:*`（该资源全动作）→ 命中
     * - 声明侧 `tool:*` 覆盖 `tool:xxx`
     */
    private static func resourceMatches(capResource: String, required: String): Bool {
        if (capResource == required) {
            return true
        }
        if (capResource == "*" || capResource == "*:*") {
            return true
        }
        // 声明 `database.uctoo.agents:*` 覆盖 `database.uctoo.agents:read`
        if (capResource.endsWith(":*") && capResource.size >= 2) {
            let prefix = capResource[0..(capResource.size - 2)]
            if (required.startsWith(prefix)) {
                return true
            }
        }
        // 声明 `tool:*` 覆盖 `tool:xxx`
        if (capResource == "tool:*" && required.startsWith("tool:")) {
            return true
        }
        false
    }

    /**
     * 把路由路径映射为对应的表名权限名（`database.uctoo.<table>`）。
     *
     * 【实测事实】crudweb 生成的通用 CRUD 路由是 `/api/v1/uctoo/entity/` 后接通配符，
     * 而具体表的专属路由（如 `/api/v1/uctoo/agents/` 后接通配符）**并未**登记进
     * permissions 表（实测 agents 表的 API 权限为 0 条）。因此路由→表的
     * 映射无法靠 permissions 表反查，只能按路由段直接取表名。
     *
     * 映射规则：取路由中 `/uctoo/` 之后的第一段作为表名。
     *   `/api/v1/uctoo/agents/add`   → `agents`
     *   `/api/v1/uctoo/entity/:id`    → `entity`
     * 映射不成立时返回空串，调用方按 fail-closed 处理。
     */
    public static func tableNameOfRoute(routePattern: String): String {
        let marker = "/uctoo/"
        let idx = match (routePattern.indexOf(marker)) {
            case Some(i) => i
            case None => -1
        }
        if (idx < 0) {
            return ""
        }
        let rest = routePattern[(idx + marker.size)..routePattern.size]
        if (rest.isEmpty()) {
            return ""
        }
        let seg = rest.split("/")
        if (seg.size == 0) {
            return ""
        }
        let first = seg[0]
        if (first.isEmpty() || first.startsWith(":")) {
            return ""
        }
        return first
    }

    /**
     * 由路由与 HTTP 方法推导「表名权限 + 动作」形态的 required。
     *
     * 动作推导（对齐 crudweb 的 entity 路由语义）：
     *   - `add`   → write
     *   - `edit`  → write
     *   - `del` / `empty-recycle-bin` → execute
     *   - `export` → read
     *   - 其余（`:id` / `:limit/:page` 等读取路由）→ read
     */
    public static func requiredFromRoute(routePattern: String): String {
        let table = tableNameOfRoute(routePattern)
        if (table.isEmpty()) {
            return ""
        }
        var action = "read"
        if (routePattern.endsWith("/add") || routePattern.endsWith("/edit")) {
            action = "write"
        } else if (routePattern.endsWith("/del") || routePattern.endsWith("/empty-recycle-bin")) {
            action = "execute"
        }
        return "database.uctoo.${table}:${action}"
    }

    /**
     * 人类权限集合是否授予了某个 resource。
     * 精确匹配 + 通配语义（`*` 全通、`/` 后接 `*` 的 API 通配、`menu:*`、`tool:*`）。
     * 注意：RBAC 侧**无前缀继承**（PermissionsDAO.findPermissionsByNames 是
     * `IN (...)` 精确匹配），故不把 `database.uctoo` 视为覆盖
     * `database.uctoo.agents`。
     */
    private static func rbacGrants(rbac: HashSet<String>, resource: String): Bool {
        if (rbac.contains(resource)) {
            return true
        }
        if (rbac.contains("*")) {
            return true
        }
        for (p in rbac) {
            if (p.endsWith("*")) {
                let prefix = p[0..(p.size - 1)]
                if (resource.startsWith(prefix)) {
                    return true
                }
            }
        }
        false
    }

    /**
     * 取人类 RBAC 权限集合（带 60s 缓存，key = user|def）。
     * def 维度参与 key 是为了在 agent 能力变更时能一并失效。
     */
    private func rbacPermissionsWithCache(userId: String, agentDefId: String): HashSet<String> {
        let key = EffectivePermissionResolver.cacheKey(userId, agentDefId)
        EffectivePermissionResolver._cacheMutex.lock()
        if (let Some(entry) <- EffectivePermissionResolver._cache.get(key)) {
            if (entry.expiresAt > EffectivePermissionResolver.nowMillis()) {
                EffectivePermissionResolver._cacheMutex.unlock()
                return entry.permissions
            }
        }
        EffectivePermissionResolver._cacheMutex.unlock()

        // 缓存未命中或已过期 → 实时查询并回填
        let perms = rbacPermissionsOf(userId)
        EffectivePermissionResolver._cacheMutex.lock()
        EffectivePermissionResolver._cache.add(
            key,
            CacheEntry(perms, EffectivePermissionResolver.nowMillis() + EffectivePermissionResolver.CACHE_TTL_MS)
        )
        EffectivePermissionResolver._cacheMutex.unlock()
        return perms
    }

    /**
     * 缓存失效：按用户（角色变更触发）。
     */
    public static func invalidateByUser(userId: String): Unit {
        _cacheMutex.lock()
        let keys = ArrayList<String>()
        for ((k, _) in _cache) {
            if (k.startsWith("${userId}|")) {
                keys.add(k)
            }
        }
        for (k in keys) {
            _cache.remove(k)
        }
        _cacheMutex.unlock()
        LogUtils.info("[EffectivePermissionResolver] cache invalidated by user=${userId}, keys=${keys.size}")
    }

    /**
     * 缓存失效：按 agent 定义（能力编辑触发）。
     */
    public static func invalidateByDef(agentDefId: String): Unit {
        _cacheMutex.lock()
        let keys = ArrayList<String>()
        for ((k, _) in _cache) {
            if (k.endsWith("|${agentDefId}")) {
                keys.add(k)
            }
        }
        for (k in keys) {
            _cache.remove(k)
        }
        _cacheMutex.unlock()
        LogUtils.info("[EffectivePermissionResolver] cache invalidated by def=${agentDefId}, keys=${keys.size}")
    }
}
