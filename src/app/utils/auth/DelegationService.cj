/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.utils.auth

import std.collection.{HashMap, ArrayList}
import std.sync.Mutex
import std.time.DateTime
import f_orm.*
import magic.log.LogUtils
import magic.tool.{TokenManager, TokenInfo}
import magic.app.dao.uctoo.UctooSessionDAO

/**
 * 委托凭据签发结果（P1-T13）。
 * token 由服务端内部持有，调用方不得写入登录响应或下发前端。
 */
public class DelegationResult {
    public let delegationId: String
    public let instanceId: String
    public let sessionRowId: String
    public let token: String

    public init(delegationId: String, instanceId: String, sessionRowId: String, token: String) {
        this.delegationId = delegationId
        this.instanceId = instanceId
        this.sessionRowId = sessionRowId
        this.token = token
    }
}

/** 委托有效性缓存条目（TTL 30s，登出主动清） */
private class DelegationCacheEntry {
    let valid: Bool
    let userId: String
    let expiresAt: Int64

    init(valid: Bool, userId: String, expiresAt: Int64) {
        this.valid = valid
        this.userId = userId
        this.expiresAt = expiresAt
    }
}

/**
 * 委托服务：签发 / 校验 / 撤销（P1-T13，design §3.3~§3.4）
 *
 * 身份模型：user claim 始终是人类 id；agent 只体现为 dlg/ins/aty claims，
 * 不成为独立 RBAC 主体。委托 token 写入 TokenManager 的 u:{userId} 键，
 * 使后续 HttpTool 以委托身份调用 Web API；该键与 SSE 传输键来源分离。
 *
 * 包归属说明：本类放在 magic.app.utils.auth，与 JWTUtil / DelegationIdUtil 同包，
 * 仓颉同包自动可见、无需 import。委托会话落库通过 UctooSessionDAO 的
 * SqlExecutor 扩展方法完成。注意 AuthorizeUtil 已迁至 services.uctoo
 * （它需 import 6 个 Service，放本包会形成 utils.auth -> services.uctoo 环）。
 */
public class DelegationService {
    private static let CACHE_TTL_MS: Int64 = 30000
    // 进程内 token 槽有效期；JWT 自身过期时间由 JWTUtil 的 accessTokenValidity 决定，
    // 后续如需严格一致可由组合根注入该值（本期保持配置零改动）。
    private static let TOKEN_TTL_MS: Int64 = 86400000
    private static let _validityCache = HashMap<String, DelegationCacheEntry>()
    private static let _userDelegations = HashMap<String, ArrayList<String>>()
    private static let _cacheMutex = Mutex()

    public init() {}

    private static func nowMillis(): Int64 {
        (DateTime.now() - DateTime.UnixEpoch).toMilliseconds()
    }

    /** 记录一次成功签发到进程内索引（自带加锁，避免在 try/catch 中手动 unlock） */
    private static func rememberIssued(delegationId: String, userId: String): Unit {
        _cacheMutex.lock()
        _validityCache.add(
            delegationId,
            DelegationCacheEntry(true, userId, DelegationService.nowMillis() + CACHE_TTL_MS)
        )
        if (let Some(ids) <- _userDelegations.get(userId)) {
            ids.add(delegationId)
        } else {
            let ids = ArrayList<String>()
            ids.add(delegationId)
            _userDelegations.add(userId, ids)
        }
        _cacheMutex.unlock()
    }

    /**
     * 为已认证人类签发 agent 委托。
     * @param defId agent 定义 id
     * @param userId 人类用户 id（RBAC 主体）
     * @param sessionId 真实会话 id（委托链路中不改写）
     * @param clientIp 登录客户端 IP，取不到传空串（本方法回退 "unknown"）
     * @param jwtUtil JWT 工具实例（同包，无需 import）
     * @return 失败返回 None，调用方须按"不阻断人类登录"处理
     */
    public func issue(
        defId: String,
        userId: String,
        sessionId: String,
        clientIp: String,
        jwtUtil: JWTUtil
    ): ?DelegationResult {
        if (defId.isEmpty() || userId.isEmpty()) {
            LogUtils.warn("[DelegationService] issue rejected: empty defId or userId")
            return None<DelegationResult>
        }

        try {
            let instanceId = DelegationIdUtil.deriveInstanceId(defId, userId)
            let delegationId = DelegationIdUtil.newDelegationId()
            // generateDelegationToken 的后 5 个形参是命名参数（声明带 !），必须带名调用
            let token = jwtUtil.generateDelegationToken(
                userId, sessionId,
                delegationId: delegationId,
                instanceId: instanceId,
                defId: defId,
                actorType: "agent_instance"
            )
            if (token.isEmpty()) {
                LogUtils.error("[DelegationService] issue failed: delegation token sign returned empty")
                return None<DelegationResult>
            }

            let ip = if (clientIp.isEmpty()) { "unknown" } else { clientIp }
            // insertDelegationSession 全为位置参数，按声明顺序调用
            let sessionRowId = ORM.executor().insertDelegationSession(
                userId, delegationId, instanceId, ip, "delegation:${instanceId}"
            )
            if (sessionRowId.isEmpty()) {
                LogUtils.error("[DelegationService] issue failed: delegation session insert returned empty id")
                return None<DelegationResult>
            }

            // 覆盖人类登录 token 属设计预期：委托期内 HttpTool 以 agent 身份出网。
            // TokenInfo 全为位置参数，按声明顺序调用
            TokenManager.getInstance().setToken(
                "u:" + userId,
                TokenInfo(
                    token, "", userId, "agent_instance:${instanceId}",
                    DelegationService.nowMillis() + DelegationService.TOKEN_TTL_MS
                )
            )

            DelegationService.rememberIssued(delegationId, userId)
            LogUtils.info("[DelegationService] issued delegation=${delegationId} instance=${instanceId} for human user")
            // DelegationResult 全为位置参数
            Some(DelegationResult(delegationId, instanceId, sessionRowId, token))
        } catch (e: Exception) {
            LogUtils.error("[DelegationService] issue exception: ${e.message}")
            None<DelegationResult>
        }
    }

    /**
     * 校验委托是否仍然有效。先读 30s 进程内缓存，未命中再查库。
     * 委托 id 为空（老 token / shared 策略）一律返回 false，由调用方走原 RBAC 路径。
     */
    public func isValid(delegationId: String): Bool {
        if (delegationId.isEmpty()) {
            return false
        }
        let now = DelegationService.nowMillis()
        DelegationService._cacheMutex.lock()
        if (let Some(entry) <- DelegationService._validityCache.get(delegationId)) {
            if (entry.expiresAt > now) {
                let cached = entry.valid
                DelegationService._cacheMutex.unlock()
                return cached
            }
        }
        DelegationService._cacheMutex.unlock()

        let sessionOpt = ORM.executor().findDelegationSession(delegationId)
        let valid = match (sessionOpt) {
            case Some(session) => session.valid
            case None => false
        }
        let cacheUserId = match (sessionOpt) {
            case Some(session) => session.userId
            case None => ""
        }

        DelegationService._cacheMutex.lock()
        // 缓存条目 init 全为位置参数
        DelegationService._validityCache.add(
            delegationId,
            DelegationCacheEntry(valid, cacheUserId, now + DelegationService.CACHE_TTL_MS)
        )
        DelegationService._cacheMutex.unlock()
        valid
    }

    /** 撤销单个委托：置库行 valid=false，并同步清有效性缓存与 token 槽 */
    public func revoke(delegationId: String): Bool {
        if (delegationId.isEmpty()) {
            return false
        }
        let rows = ORM.executor().invalidateDelegationById(delegationId)
        DelegationService._cacheMutex.lock()
        if (let Some(entry) <- DelegationService._validityCache.get(delegationId)) {
            let userId = entry.userId
            DelegationService._validityCache.add(
                delegationId,
                DelegationCacheEntry(false, userId, DelegationService.nowMillis() + DelegationService.CACHE_TTL_MS)
            )
            if (!userId.isEmpty()) {
                TokenManager.getInstance().removeToken("u:" + userId)
            }
        }
        DelegationService._cacheMutex.unlock()
        LogUtils.info("[DelegationService] revoked delegation=${delegationId}, rows=${rows}")
        rows > 0
    }

    /**
     * 人类登出：撤销其名下全部委托，清有效性缓存与 token 槽。
     * 即时性优先于 30s TTL（REQ-5.3）。
     */
    public func invalidateForUser(userId: String): Int64 {
        if (userId.isEmpty()) {
            return 0
        }
        let rows = ORM.executor().invalidateDelegationsForUser(userId)

        DelegationService._cacheMutex.lock()
        if (let Some(ids) <- DelegationService._userDelegations.get(userId)) {
            for (id in ids) {
                DelegationService._validityCache.add(
                    id,
                    DelegationCacheEntry(false, userId, DelegationService.nowMillis() + DelegationService.CACHE_TTL_MS)
                )
            }
            // 用新空表替换，避免依赖 ArrayList.clear 的可见性
            DelegationService._userDelegations.add(userId, ArrayList<String>())
        }
        DelegationService._cacheMutex.unlock()

        TokenManager.getInstance().removeToken("u:" + userId)
        LogUtils.info("[DelegationService] invalidated delegations for human user, rows=${rows}")
        rows
    }
}
