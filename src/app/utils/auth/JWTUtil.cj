/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.utils.auth

import std.time.DateTime
import std.collection.HashMap
import jwt4cj.{JWT, Algorithm, JWTVerifier, DecodedJWT}
import magic.log.LogUtils

/**
 * JWT工具类
 * 
 * 提供JWT Token的生成和验证功能
 * 使用jwt4cj库实现标准的JWT功能,与backend项目保持一致
 */
public class JWTUtil {
    private let secretKey: String
    private let accessTokenValidity: Int64  // 秒
    private let refreshTokenValidity: Int64  // 秒
    
    public init(secretKey: String, accessTokenValidity: Int64, refreshTokenValidity: Int64) {
        this.secretKey = secretKey
        this.accessTokenValidity = accessTokenValidity
        this.refreshTokenValidity = refreshTokenValidity
    }
    
    /**
     * 生成access_token
     * @param userId 用户ID
     * @param sessionId 会话ID
     * @return access_token字符串
     */
    public func generateAccessToken(userId: String, sessionId: String): String {
        try {
            // 计算过期时间 - 使用Duration.second
            let now = DateTime.now()
            let expiresAt = now + Duration.second * accessTokenValidity
            
            // 使用jwt4cj生成JWT token
            // Payload结构: { user: userId, session: sessionId }
            let token = JWT.create()
                .withClaim("user", userId)
                .withClaim("session", sessionId)
                .withIssuedAt(now)
                .withExpiresAt(expiresAt)
                .sign(Algorithm.HMAC256(secretKey))
            
            token
        } catch (e: Exception) {
            // 这里失败 ≠ 用户没权限，返回空 token 后前端拿到 "" 会被判成 401（"密码错误"），
            // 很容易把人往密码/session 方向带偏。加密库本身炸掉也走这里：
            // stdx 的 opensslFFI 只认 libcrypto-3-x64.dll，系统装的是 OpenSSL 4.x 时加载失败，
            // 符号解析异常 → 落到这个 catch → 空 token → 401。
            // 诊断见 skills/uctoo-dev-manual/specs/runtime-openssl-dll-guide.md。
            LogUtils.error("generateAccessToken FAILED-TO-SIGN (returning empty token, caller will see 401): ${e.message}")
            ""
        }
    }
    
    /**
     * 生成委托 token（P1-T10 / design §3.1）
     *
     * user/session 仍写人类主体与真实会话，委托信息放独立 claim，
     * 保证刷新路径与 TokenManager 的 u:{userId} 键语义不漂移。
     * 委托 token 由服务端内部持有，不写入登录响应。
     */
    public func generateDelegationToken(
        userId: String,
        sessionId: String,
        delegationId!: String,
        instanceId!: String,
        defId!: String,
        actorType!: String,
        esc!: String = ""
    ): String {
        try {
            let now = DateTime.now()
            let expiresAt = now + Duration.second * accessTokenValidity
            let token = JWT.create()
                .withClaim("user", userId)
                .withClaim("session", sessionId)
                .withClaim("dlg", delegationId)
                .withClaim("ins", instanceId)
                .withClaim("def", defId)
                .withClaim("aty", actorType)
                .withClaim("esc", esc)
                .withIssuedAt(now)
                .withExpiresAt(expiresAt)
                .sign(Algorithm.HMAC256(secretKey))
            token
        } catch (e: Exception) {
            // 与 generateAccessToken 同口径：签名失败返回空串，由调用方按签发失败处理，
            // 绝不阻断人类登录。
            LogUtils.error("generateDelegationToken FAILED-TO-SIGN (returning empty token): ${e.message}")
            ""
        }
    }

    /**
     * 生成refresh_token
     * @param userId 用户ID
     * @param sessionId 会话ID
     * @return refresh_token字符串
     */
    public func generateRefreshToken(userId: String, sessionId: String): String {
        try {
            // 计算过期时间
            let now = DateTime.now()
            let expiresAt = now + Duration.second * refreshTokenValidity
            
            // 使用jwt4cj生成JWT token
            let token = JWT.create()
                .withClaim("user", userId)
                .withClaim("session", sessionId)
                .withIssuedAt(now)
                .withExpiresAt(expiresAt)
                .sign(Algorithm.HMAC256(secretKey))
            
            token
        } catch (e: Exception) {
            // 同 generateAccessToken：加密库（stdx opensslFFI → libcrypto-3-x64.dll）加载失败
            // 与业务校验失败都会走这里，详见
            // skills/uctoo-dev-manual/specs/runtime-openssl-dll-guide.md。
            LogUtils.error("generateRefreshToken FAILED-TO-SIGN (returning empty token): ${e.message}")
            ""
        }
    }
    
    /**
     * 验证Token
     * @param token Token字符串
     * @return 验证成功返回JWTPayload，失败返回None
     */
    public func verifyToken(token: String): Option<JWTPayload> {
        // v12 修复：前置 null/空值检查，避免 "null" 字符串传入 verifier 导致错误日志噪音
        // 根因：前端未登录时 Authorization header 为 "Bearer null"，token 解析为字符串 "null"
        if (token.isEmpty() || token == "null" || token == "undefined") {
            LogUtils.warn("verifyToken skipped: token is empty or literal 'null'/'undefined'")
            return None<JWTPayload>
        }
        try {
            // 使用jwt4cj验证token
            let verifier = JWT.require(Algorithm.HMAC256(secretKey))
                .build()
            
            let decoded: DecodedJWT = verifier.verify(token)
            
            // 提取payload数据
            let userId = decoded.getClaim("user").asString()
            let sessionId = decoded.getClaim("session").asString()
            let issuedAt = decoded.getIssuedAt()
            let expiresAt = decoded.getExpiresAt()

            // 委托 claims 为可选：老 token 缺这些 claim 时一律返回空串，
            // 保证老 token 验签行为与刷新路径零变化（design §3.1 / T-10）。
            let claims = decoded.getClaims()
            func readClaim(name: String): String {
                if (let Some(claim) <- claims.get(name)) {
                    return claim.asString()
                }
                return ""
            }

            // 转换时间戳
            let timestamp = dateTimeToTimestamp(issuedAt)
            let expiry = dateTimeToTimestamp(expiresAt)

            let result = JWTPayload(
                userId, sessionId, timestamp, expiry,
                delegationId: readClaim("dlg"),
                instanceId: readClaim("ins"),
                defId: readClaim("def"),
                actorType: readClaim("aty"),
                esc: readClaim("esc")
            )
            Some<JWTPayload>(result)
        } catch (e: Exception) {
            // v5 实测修复：完整输出 token 格式诊断信息，便于前端定位 token 截断/格式问题（日志 3 处 → 1 处）
            // 仓颉不支持三元运算符，改用 if-else 表达式
            let tokenParts = token.split(".")
            let tokenPreview = if (token.size > 20) {
                token[0..20] + "..."
            } else {
                token
            }
            LogUtils.error("verifyToken failed: ${e.message} (token parts: expected 3, got ${tokenParts.size}; first 20 chars: ${tokenPreview})")
            None<JWTPayload>
        }
    }
    
    /**
     * 从Token中提取用户ID
     * @param token Token字符串
     * @return 用户ID
     */
    public func getUserIdFromToken(token: String): ?String {
        if (let Some(payload) <- verifyToken(token)) {
            Some<String>(payload.userId)
        } else {
            None<String>
        }
    }
    
    /**
     * 从Token中提取会话ID
     * @param token Token字符串
     * @return 会话ID
     */
    public func getSessionIdFromToken(token: String): ?String {
        if (let Some(payload) <- verifyToken(token)) {
            Some<String>(payload.sessionId)
        } else {
            None<String>
        }
    }
    
    // ==================== 辅助方法 ====================
    
    /**
     * DateTime转时间戳(秒)
     */
    private func dateTimeToTimestamp(dt: DateTime): Int64 {
        // 获取Unix时间戳(秒) - 使用ofEpoch的反向计算
        let epoch = DateTime.ofEpoch(second: 0, nanosecond: 0)
        let duration = dt - epoch
        // Duration转秒数
        duration.toSeconds()
    }
}

/**
 * JWT Payload数据结构
 */
public class JWTPayload {
    public let userId: String
    public let sessionId: String
    public let timestamp: Int64
    public let expiry: Int64
    // 委托身份（可选）：老 token 缺 claim 时为空串，下游按 actorType 空串走原 RBAC 路径
    public let delegationId: String
    public let instanceId: String
    public let defId: String
    public let actorType: String
    public let esc: String

    // 新增字段全部为带默认值的命名参数，老代码的 4 参构造零改动继续可用
    public init(
        userId: String,
        sessionId: String,
        timestamp: Int64,
        expiry: Int64,
        delegationId!: String = "",
        instanceId!: String = "",
        defId!: String = "",
        actorType!: String = "",
        esc!: String = ""
    ) {
        this.userId = userId
        this.sessionId = sessionId
        this.timestamp = timestamp
        this.expiry = expiry
        this.delegationId = delegationId
        this.instanceId = instanceId
        this.defId = defId
        this.actorType = actorType
        this.esc = esc
    }
}
