/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.controllers.uctoo.uctoo_user

import magic.app.core.http.{HttpRequest, HttpResponse}
import magic.app.models.uctoo.{UctooUserPO, UserHasRolesPO}
import magic.app.services.uctoo.{UctooUserService, LoginLogService, SmsLogService, UserHasRolesService, AgentsService, AuthorizeUtil, AuthProvider}
import magic.app.services.aip.AgentAuthService
import magic.app.utils.auth.{BcryptUtil, JWTUtil}
import magic.log.LogUtils
import std.time.DateTime
import std.time.MonoTime
import std.collection.{HashMap, Map, ArrayList}
import stdx.encoding.json.{JsonValue, JsonObject, JsonString, JsonInt, JsonFloat, JsonBool, JsonArray}

/**
 * UctooUserAuthController - 用户认证控制器
 * 
 * 提供用户登录、注册、登出等认证功能
 */
public class UctooUserAuthController {
    private let userService: UctooUserService
    private let smsLogService: SmsLogService
    private let userHasRolesService: UserHasRolesService
    private let bcryptUtil: BcryptUtil
    private let authorizeUtil: AuthorizeUtil
    private let jwtUtil: JWTUtil
    
    // 默认注册用户角色 ID（普通用户角色）
    private static let DEFAULT_USER_ROLE_ID = "6352fad7-76ae-4911-ac7e-63cd33ba5083"
    
    public init(
        userService: UctooUserService,
        smsLogService: SmsLogService,
        userHasRolesService: UserHasRolesService,
        bcryptUtil: BcryptUtil,
        authorizeUtil: AuthorizeUtil,
        jwtUtil: JWTUtil
    ) {
        this.userService = userService
        this.smsLogService = smsLogService
        this.userHasRolesService = userHasRolesService
        this.bcryptUtil = bcryptUtil
        this.authorizeUtil = authorizeUtil
        this.jwtUtil = jwtUtil
    }
    
    /**
     * 用户登录
     * POST /api/v1/uctoo/uctoo_user/signin
     * 
     * 支持两种登录方式：
     * 1. 用户名 + 密码：{ "username": "xxx", "password": "xxx" }
     * 2. 邮箱 + 密码：{ "email": "xxx@example.com", "password": "xxx" }
     */
    public func signin(req: HttpRequest, res: HttpResponse): Unit {
        // 登录全链路计时（2026-10-03 新增）：
        // 历史故障表现为「帐号密码错误」，但 login_log 里每次都是 status=1（成功），
        // 真因是服务端耗时 8~35s 超过前端 15s 超时，浏览器提前取消了请求。
        // 这里把四个阶段耗时打出来，下次再出现慢登录可直接看日志定位。
        let tStart = MonoTime.now()
        try {
            // 获取客户端信息用于记录登录日志
            let clientIp = getClientIp(req)
            let userAgent = req.header("User-Agent") ?? ""
            let (browser, os) = parseUserAgent(userAgent)
            
            let body = req.body
            let jsonValue = JsonValue.fromStr(body)
            
            if (!(jsonValue is JsonObject)) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"请求格式错误\"}")
                return
            }
            
            let obj = jsonValue.asObject()
            
            // 获取用户名/邮箱和密码
            let username = getStringFromJson(obj, "username")
            let email = getStringFromJson(obj, "email")
            let password = getStringFromJson(obj, "password")
            
            // 支持用户名或邮箱登录
            let loginAccount = if (username.isEmpty()) { email } else { username }
            
            if (loginAccount.isEmpty() || password.isEmpty()) {
                // 记录登录失败日志
                LoginLogService.recordLoginFailed(loginAccount, clientIp, browser, os)
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"用户名/邮箱和密码不能为空\"}")
                return
            }
            
            // 1. 查询用户（优先按用户名查询，如果包含@则按邮箱查询）
            let tQuery = MonoTime.now()
            let user = if (loginAccount.contains('@')) {
                userService.findByEmail(loginAccount)
            } else {
                userService.findByUsername(loginAccount)
            }
            let msQuery = (MonoTime.now() - tQuery).toMilliseconds()
            
            if (user.isNone()) {
                // 记录登录失败日志
                LoginLogService.recordLoginFailed(loginAccount, clientIp, browser, os)
                res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"用户不存在\"}")
                return
            }
            
            let u = user.getOrThrow()
            
            // 检查是否为智能体帐号，智能体帐号不支持密码登录
            if (u.userType == "agent") {
                LoginLogService.recordLoginFailed(loginAccount, clientIp, browser, os)
                res.status(403).json("{\"errno\":\"AUTH-AGENT-001\",\"errmsg\":\"该帐号为智能体专用帐号，不支持密码登录\"}")
                return
            }
            
            // 2. 验证密码（bcrypt。历史上这是全链路最慢的一段，单独计时）
            let tBcrypt = MonoTime.now()
            let passwordOk = bcryptUtil.comparePassword(password, u.password)
            let msBcrypt = (MonoTime.now() - tBcrypt).toMilliseconds()
            
            if (!passwordOk) {
                // 记录登录失败日志
                LoginLogService.recordLoginFailed(loginAccount, clientIp, browser, os)
                res.status(400).json("{\"errno\":\"42007\",\"errmsg\":\"登录失败，用户名或密码错误\"}")
                return
            }
            
            // 检查用户状态
            if (u.status == 0) {
                // 记录登录失败日志
                LoginLogService.recordLoginFailed(loginAccount, clientIp, browser, os)
                res.status(403).json("{\"errno\":\"40302\",\"errmsg\":\"用户已被禁用\"}")
                return
            }
            
            // 3. 记录登录成功日志
            let tLog = MonoTime.now()
            LoginLogService.recordLoginSuccess(loginAccount, clientIp, browser, os, Some<String>(u.id))
            let msLog = (MonoTime.now() - tLog).toMilliseconds()
            
            // 4. 主 agent 无密码自动登录（D3）：人类账号登录成功即顺带把主 agent 也登录上。
            //    不区分人类账号的角色——只要口令校验通过就触发，agent 账号本身禁止口令登录，
            //    所以「人类登录成功」就是这里唯一可信的授权凭据。
            //    **失败绝不阻断人类登录**（见 autoLoginMainAgent 的红线注释）。
            //    已知边界：只覆盖本地口令登录这条路径。OAuth 回调走 302 重定向、没有 JSON 载体，
            //    agent token 无处安放，故不触发（需要时应在回调落地页再补一次显式调用）。
            let tAgent = MonoTime.now()
            let (agentToken, agentUserId, agentId, agentTtl, delegateDefId) = autoLoginMainAgent(loginAccount)
            let msAgent = (MonoTime.now() - tAgent).toMilliseconds()

            // 5. 授权登录（建会话 + 签 token + 写回响应）
            let tAuth = MonoTime.now()
            authorizeUtil.authorizeAndEnd(u, req, res, AuthProvider.Local, true,
                agentAccessToken: agentToken, agentUserId: agentUserId,
                agentId: agentId, agentTokenTtl: agentTtl,
                delegateOnLogin: !delegateDefId.isEmpty(), delegateDefId: delegateDefId)
            let msAuth = (MonoTime.now() - tAuth).toMilliseconds()
            
            let msTotal = (MonoTime.now() - tStart).toMilliseconds()
            LogUtils.info("SigninTiming",
                "account=${loginAccount} total=${msTotal}ms query=${msQuery}ms bcrypt=${msBcrypt}ms loginLog=${msLog}ms agentAutoLogin=${msAgent}ms authorize=${msAuth}ms")
            if (msTotal > 3000) {
                // 只报内部告警阈值。前端 axios 超时由前端配置决定，硬编码在这里会随前端调整而失真：
                // 2026-10-03 实测文案仍写着 15000ms，而前端早已放宽到 30 秒，排查时容易被误导。
                LogUtils.warn("SigninTiming",
                    "=== 登录耗时 ${msTotal}ms 超过 3s 内部告警阈值，最慢阶段 bcrypt=${msBcrypt}ms ===")
            }
            
        } catch (e: Exception) {
            LogUtils.error("Signin failed: ${e.message}")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /// 主 agent 无密码自动登录（D3）。
    ///
    /// 需求：人类账号通过登录接口登录成功后，**随即**自动登录主 agent 账号，且不区分
    /// 人类账号的角色——口令校验通过本身就是这里的授权凭据（agent 账号自身禁止口令
    /// 登录，见上面 signin 的 AUTH-AGENT-001，所以不存在「人类冒用 agent 口令」的路径）。
    ///
    /// 为什么绑的是主 agent 而不是「该用户自己的 agent」：主 agent（agent_type='MAIN'）
    /// 是系统级单例，与人类账号是多对一。人类一侧的身份靠自己那份 token；agent 一侧只
    /// 解决「以 agent 身份执行」的署名问题，任务归属由 `owner_user_id` 记真人
    /// （agent-user-dual-identity design D1），两者不冲突。
    ///
    /// 红线：
    ///   - **失败绝不阻断人类登录**。主 agent 缺失、未绑定 uctoo_user、status 不为 1、
    ///     签发异常，一律降级为空 token + 一条日志，人类登录照常成功。把 agent 侧的
    ///     故障透传成 500，等于让身份子系统的一次抖动挡住所有人进门。
    ///   - 主 agent 判据与 `GET /api/v1/uctoo/agents/main` 同款（agent_type='MAIN' 第一条）。
    ///   - 此处**不把 token 塞进 Cookie**，也不写进进程级 TokenManager：前者会让 agent
    ///     身份被后续请求默认携带，后者会留下无人清理的常驻状态。token 只随本次登录
    ///     响应返回，由前端显式持有。
    ///
    /// @param loginAccount 仅用于日志定位的人类登录名
    /// @return (agentToken, agentUserId, agentId, ttl, delegationDefId)
    ///         shared 策略走旧 D3 路径返回前四项；per_user（默认）只返回第五项 defId，
    ///         由 authorizeAndEnd 建好会话后签发委托 token（服务端持有，不进登录响应）。
    private func autoLoginMainAgent(loginAccount: String): (String, String, String, Int64, String) {
        let empty: (String, String, String, Int64, String) = ("", "", "", 0, "")
        try {
            // 过滤条件写法与 `GET /api/v1/uctoo/agents/main` 逐字一致，保证两处挑中的是同一条
            let mainFilter = "{\"agent_type\":{\"equals\":\"MAIN\"}}"
            let (agents, _) = AgentsService().getListWithFilter(1, 1, "", mainFilter)
            if (agents.size == 0) {
                LogUtils.warn("AgentAutoLogin",
                    "人类账号 ${loginAccount} 登录成功，但库中没有 MAIN 主 agent，跳过 agent 自动登录")
                return empty
            }
            let mainAgent = agents[0]
            let st: Int32 = mainAgent.status.getOrDefault({ => 0 })
            if (st != 1) {
                LogUtils.warn("AgentAutoLogin",
                    "主 agent ${mainAgent.id} 的 status=${st}（期望 1），跳过 agent 自动登录")
                return empty
            }

            // P1-T15 策略分流：默认 per_user 签发委托（aty=agent_instance，instance_id 按人派生）；
            // shared 保留旧单例路径（aty=agent_service，系统级/AIP/后台 cron 需要）。
            // 字段读不到时按默认值 per_user 处理，保证增量 DDL 未执行前也不走危险的共享单例分支。
            let policy = mainAgent.instantiationPolicy
            if (policy != "shared") {
                LogUtils.info("AgentAutoLogin",
                    "主 agent ${mainAgent.id} policy=${policy}，委托将在会话创建后签发（不下发前端）")
                return ("", "", "", 0, mainAgent.id)
            }

            let result = AgentAuthService().agentAutoLogin(mainAgent.id)
            if (!result.success) {
                let failReason = result.reason ?? "未知原因"
                LogUtils.warn("AgentAutoLogin",
                    "主 agent ${mainAgent.id} 自动登录失败（不阻断人类登录）：${failReason}")
                return empty
            }
            if (result.data.isNone()) {
                LogUtils.warn("AgentAutoLogin", "主 agent ${mainAgent.id} 自动登录返回空数据，跳过")
                return empty
            }
            let login = result.data.getOrThrow()
            let agentUserId = mainAgent.userId.getOrDefault({ => "" })
            LogUtils.info("AgentAutoLogin",
                "人类账号 ${loginAccount} 登录成功，主 agent 同步登录（shared）：agentId=${mainAgent.id}, agentUserId=${agentUserId}")
            return (login.accessToken, agentUserId, mainAgent.id, login.expiresIn, "")
        } catch (e: Exception) {
            LogUtils.error("AgentAutoLogin: 主 agent 自动登录异常（不阻断人类登录）: ${e.message}")
            return empty
        }
    }
    
    /**
     * 用户注册
     * POST /api/v1/uctoo/uctoo_user/signup
     */
    public func signup(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let body = req.body
            let jsonValue = JsonValue.fromStr(body)
            
            if (!(jsonValue is JsonObject)) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"请求格式错误\"}")
                return
            }
            
            let obj = jsonValue.asObject()
            
            // 获取注册信息
            let name = getStringFromJson(obj, "name")
            let username = getStringFromJson(obj, "username")
            let email = getStringFromJson(obj, "email")
            let password = getStringFromJson(obj, "password")
            let verifyCode = getStringFromJson(obj, "verifyCode")
            
            if (username.isEmpty() || email.isEmpty() || password.isEmpty()) {
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"用户名、邮箱和密码不能为空\"}")
                return
            }
            
            // 验证邮箱验证码
            if (verifyCode.isEmpty()) {
                res.status(400).json("{\"errno\":\"40005\",\"errmsg\":\"验证码不能为空\"}")
                return
            }
            
            let codeResult = smsLogService.verifyEmailCode(email, verifyCode, "register")
            if (!codeResult.success) {
                let reason = codeResult.reason ?? "验证码错误"
                res.status(400).json("{\"errno\":\"40006\",\"errmsg\":\"${reason}\"}")
                return
            }
            
            // 检查用户名是否已存在
            if (userService.findByUsername(username).isSome()) {
                res.status(400).json("{\"errno\":\"40003\",\"errmsg\":\"用户名已存在\"}")
                return
            }
            
            // 检查邮箱是否已存在
            if (userService.findByEmail(email).isSome()) {
                res.status(400).json("{\"errno\":\"40004\",\"errmsg\":\"邮箱已存在\"}")
                return
            }
            
            // 创建用户
            let user = UctooUserPO()
            user.name = if (name.isEmpty()) { username } else { name }
            user.username = username
            user.email = email
            user.password = bcryptUtil.hashPassword(password)
            user.authProvider = AuthProvider.Local
            user.status = 1
            user.createdAt = DateTime.now()
            
            LogUtils.info("UctooUserAuthController", "=== Signup: creating user with username=${username}, email=${email}, name=${user.name} ===")
            
            let result = userService.create(user, "")
            LogUtils.info("UctooUserAuthController", "=== Signup: create result success=${result.success}, reason=${result.reason} ===")
            
            if (result.success) {
                // 注册成功，分配默认角色
                LogUtils.info("UctooUserAuthController", "=== Signup: user created successfully, assigning default role ===")
                
                let userRole = UserHasRolesPO()
                userRole.userId = user.id
                userRole.roleId = DEFAULT_USER_ROLE_ID
                userRole.status = 1
                userRole.createdAt = DateTime.now()
                
                let roleResult = userHasRolesService.create(userRole, user.id)
                LogUtils.info("UctooUserAuthController", "=== Signup: role assignment result success=${roleResult.success}, reason=${roleResult.reason} ===")
                
                if (!roleResult.success) {
                    LogUtils.info("UctooUserAuthController", "=== Signup: role assignment failed, but continuing ===")
                }
                
                // 注册成功，返回成功信息（不自动登录）
                LogUtils.info("UctooUserAuthController", "=== Signup: success, returning result ===")
                res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"注册成功，请登录\"}")
            } else {
                let errMsg = "注册失败: ${result.reason}"
                LogUtils.error("UctooUserAuthController", "=== ${errMsg} ===")
                res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${errMsg}\"}")
            }
            
        } catch (e: Exception) {
            LogUtils.error("Signup failed: ${e.message}")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /**
     * 用户登出
     * POST /api/v1/uctoo/uctoo_user/logout
     */
    public func logout(req: HttpRequest, res: HttpResponse): Unit {
        try {
            // 获取用户信息
            let userId = req.getLocals("userId")
            let sessionId = req.getLocals("sessionId")
            
            if (userId is Option<Any>) {
                match (userId) {
                    case Some(uid) =>
                        let uidStr = uid as String
                        let sidStr = if (sessionId is Option<Any>) {
                            match (sessionId) {
                                case Some(sid) =>
                                    let s = sid as String
                                    if (let Some(str) <- s) { str } else { "" }
                                case None => ""
                            }
                        } else { "" }
                        
                        if (let Some(userIdStr) <- uidStr) {
                            // 执行登出
                            authorizeUtil.logout(userIdStr, sidStr, res)
                            res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"登出成功\"}")
                        } else {
                            res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"登出成功\"}")
                        }
                    case None =>
                        res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"登出成功\"}")
                }
            } else {
                res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"登出成功\"}")
            }
            
        } catch (e: Exception) {
            LogUtils.error("Logout failed: ${e.message}")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /**
     * 获取当前用户信息
     * GET /api/v1/uctoo/uctoo_user/me
     */
    public func me(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let user = req.getLocals("user")
            
            if (user is Option<Any>) {
                match (user) {
                    case Some(u) =>
                        let userPO = u as UctooUserPO
                        if (let Some(userObj) <- userPO) {
                            res.status(200).json(userObj.toJson())
                        } else {
                            res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"用户不存在\"}")
                        }
                    case None =>
                        res.status(403).json("{\"errno\":\"40300\",\"errmsg\":\"未登录\"}")
                }
            } else {
                res.status(403).json("{\"errno\":\"40300\",\"errmsg\":\"未登录\"}")
            }
            
        } catch (e: Exception) {
            LogUtils.error("Get user info failed: ${e.message}")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /**
     * 管理员重置密码
     * POST /api/v1/uctoo/uctoo_user/resetpassword
     * 
     * 管理员强制重置用户密码，无需验证旧密码
     * 参数：{ "email": "xxx@example.com", "new_password": "xxx" }
     */
    public func resetPassword(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let body = req.body
            LogUtils.info("ResetPassword", "=== Received body: [${body}] ===")
            LogUtils.info("ResetPassword", "=== Body length: ${body.size} ===")

            if (body.isEmpty()) {
                LogUtils.error("ResetPassword", "=== Body is empty! ===")
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"请求体为空\"}")
                return
            }

            let jsonValue = JsonValue.fromStr(body)
            LogUtils.info("ResetPassword", "=== JSON parsed, type check: isJsonObject=${jsonValue is JsonObject} ===")
            
            if (!(jsonValue is JsonObject)) {
                LogUtils.error("ResetPassword", "=== JSON is not JsonObject! ===")
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"请求格式错误\"}")
                return
            }
            
            let obj = jsonValue.asObject()
            LogUtils.info("ResetPassword", "=== JsonObject fields count: iterating to log keys ===")
            for ((key, value) in obj.getFields()) {
                if (value is JsonString) {
                    LogUtils.info("ResetPassword", "=== Field: ${key} = ${value.asString().getValue()} ===")
                } else {
                    LogUtils.info("ResetPassword", "=== Field: ${key} = (non-string type) ===")
                }
            }
            
            let email = getStringFromJson(obj, "email")
            let newPassword = getStringFromJson(obj, "new_password")
            LogUtils.info("ResetPassword", "=== Parsed email: [${email}], newPassword: [${newPassword}] ===")

            if (email.isEmpty() || newPassword.isEmpty()) {
                LogUtils.error("ResetPassword", "=== Parameter missing! email.isEmpty=${email.isEmpty()}, newPassword.isEmpty=${newPassword.isEmpty()} ===")
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"参数不完整，email和new_password不能为空\"}")
                return
            }

            let userResult = userService.findByEmail(email)
            LogUtils.info("ResetPassword", "=== findByEmail result: isNone=${userResult.isNone()} ===")
            if (userResult.isNone()) {
                res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"用户不存在\"}")
                return
            }

            if (let Some(u) <- userResult) {
                let newHash = bcryptUtil.hashPassword(newPassword)
                u.password = newHash
                u.updatedAt = DateTime.now()

                if (userService.update(u.id, u).success) {
                    LogUtils.info("ResetPassword", "=== Password reset success for user: ${email} ===")
                    res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"密码重置成功\"}")
                } else {
                    LogUtils.error("ResetPassword", "=== Password reset failed for user: ${email} ===")
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"密码重置失败\"}")
                }
            } else {
                res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"用户不存在\"}")
            }
        } catch (e: Exception) {
            LogUtils.error("ResetPassword", "=== Exception: ${e.message} ===")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /**
     * 检查Token
     * GET /api/v1/uctoo/uctoo_user/checktoken
     */
    public func checkToken(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let userId = req.getLocals("userId")
            
            if (userId is Option<Any>) {
                match (userId) {
                    case Some(uid) =>
                        res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"Token有效\"}")
                    case None =>
                        res.status(403).json("{\"errno\":\"40300\",\"errmsg\":\"Token无效\"}")
                }
            } else {
                res.status(403).json("{\"errno\":\"40300\",\"errmsg\":\"Token无效\"}")
            }
            
        } catch (e: Exception) {
            LogUtils.error("Check token failed: ${e.message}")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    /**
     * 通过邮箱验证码重置密码（忘记密码）
     * POST /api/v1/uctoo/uctoo_user/forgot-reset
     * 
     * 参数：{ "email": "xxx@example.com", "verifyCode": "123456", "newPassword": "xxx" }
     * 
     * 不需要登录，通过邮箱验证码验证身份后重置密码
     */
    public func forgotResetPassword(req: HttpRequest, res: HttpResponse): Unit {
        try {
            let body = req.body
            LogUtils.info("UctooUserAuthController", "=== ForgotResetPassword: body size=${body.size} ===")
            
            if (body.isEmpty()) {
                res.status(400).json("{\"errno\":\"40001\",\"errmsg\":\"请求体为空\"}")
                return
            }
            
            let jsonValue = JsonValue.fromStr(body)
            
            var jsonObj: JsonObject = JsonObject()
            if (jsonValue is JsonObject) {
                jsonObj = jsonValue.asObject()
            } else if (jsonValue is JsonArray) {
                let arr = jsonValue.asArray()
                if (arr.getItems().size > 0) {
                    let firstItem = arr.getItems()[0]
                    if (firstItem is JsonObject) {
                        jsonObj = firstItem.asObject()
                    }
                }
            }
            
            if (jsonObj.getFields().isEmpty()) {
                res.status(400).json("{\"errno\":\"40002\",\"errmsg\":\"请求格式错误\"}")
                return
            }
            
            let email = getStringFromJson(jsonObj, "email")
            let verifyCode = getStringFromJson(jsonObj, "verifyCode")
            let newPassword = getStringFromJson(jsonObj, "newPassword")
            
            LogUtils.info("UctooUserAuthController", "=== ForgotResetPassword: email=${email}, verifyCode=${verifyCode} ===")
            
            if (email.isEmpty() || verifyCode.isEmpty() || newPassword.isEmpty()) {
                res.status(400).json("{\"errno\":\"40003\",\"errmsg\":\"参数不完整，email、verifyCode、newPassword不能为空\"}")
                return
            }
            
            if (newPassword.size < 6) {
                res.status(400).json("{\"errno\":\"40004\",\"errmsg\":\"密码长度不能少于6位\"}")
                return
            }
            
            // 验证邮箱验证码
            let verifyResult = smsLogService.verifyEmailCode(email, verifyCode, "forgot_password")
            LogUtils.info("UctooUserAuthController", "=== ForgotResetPassword: verify result success=${verifyResult.success} ===")
            
            if (!verifyResult.success) {
                let errMsg = verifyResult.reason ?? "验证码验证失败"
                res.status(400).json("{\"errno\":\"40005\",\"errmsg\":\"${errMsg}\"}")
                return
            }
            
            // 查找用户
            let userResult = userService.findByEmail(email)
            if (userResult.isNone()) {
                res.status(404).json("{\"errno\":\"40401\",\"errmsg\":\"用户不存在\"}")
                return
            }
            
            if (let Some(user) <- userResult) {
                // 更新密码
                user.password = bcryptUtil.hashPassword(newPassword)
                user.updatedAt = DateTime.now()
                
                let updateResult = userService.update(user.id, user)
                if (updateResult.success) {
                    LogUtils.info("UctooUserAuthController", "=== ForgotResetPassword: password reset success for email=${email} ===")
                    res.status(200).json("{\"errno\":\"0\",\"errmsg\":\"密码重置成功，请登录\"}")
                } else {
                    let errMsg = updateResult.reason ?? "密码重置失败"
                    LogUtils.error("UctooUserAuthController", "=== ForgotResetPassword: update failed - ${errMsg} ===")
                    res.status(500).json("{\"errno\":\"50001\",\"errmsg\":\"${errMsg}\"}")
                }
            }
            
        } catch (e: Exception) {
            LogUtils.error("UctooUserAuthController", "=== ForgotResetPassword exception: ${e.message} ===")
            res.status(500).json("{\"errno\":\"50000\",\"errmsg\":\"${e.message}\"}")
        }
    }
    
    // ==================== 辅助方法 ====================
    
    /**
     * 获取客户端IP地址
     */
    private func getClientIp(req: HttpRequest): String {
        // 优先从 X-Forwarded-For 获取（经过代理）
        let xForwardedFor = req.header("X-Forwarded-For") ?? ""
        if (!xForwardedFor.isEmpty()) {
            // X-Forwarded-For 可能包含多个IP，取第一个
            let parts = xForwardedFor.split(",")
            if (parts.size > 0) {
                return parts[0].trimAscii()
            }
        }
        
        // 其次从 X-Real-IP 获取
        let xRealIp = req.header("X-Real-IP") ?? ""
        if (!xRealIp.isEmpty()) {
            return xRealIp.trimAscii()
        }
        
        // 最后从 Remote-Addr 获取
        let remoteAddr = req.header("Remote-Addr") ?? ""
        if (!remoteAddr.isEmpty()) {
            return remoteAddr.trimAscii()
        }
        
        return "127.0.0.1"
    }
    
    /**
     * 解析User-Agent，提取浏览器和操作系统信息
     */
    private func parseUserAgent(userAgent: String): (String, String) {
        let browser: String
        let os: String
        
        // 解析浏览器
        if (userAgent.contains("Edg")) {
            browser = "Edge"
        } else if (userAgent.contains("Chrome") && !userAgent.contains("Edg")) {
            browser = "Chrome"
        } else if (userAgent.contains("Firefox")) {
            browser = "Firefox"
        } else if (userAgent.contains("Safari") && !userAgent.contains("Chrome")) {
            browser = "Safari"
        } else if (userAgent.contains("Opera") || userAgent.contains("OPR")) {
            browser = "Opera"
        } else {
            browser = "Unknown"
        }
        
        // 解析操作系统
        if (userAgent.contains("Windows")) {
            os = "Windows"
        } else if (userAgent.contains("Mac OS X")) {
            os = "MacOS"
        } else if (userAgent.contains("Linux") && !userAgent.contains("Android")) {
            os = "Linux"
        } else if (userAgent.contains("Android")) {
            os = "Android"
        } else if (userAgent.contains("iPhone") || userAgent.contains("iPad") || userAgent.contains("iOS")) {
            os = "iOS"
        } else {
            os = "Unknown"
        }
        
        return (browser, os)
    }
    
    // 2026-10-03：签名支持「用户名或邮箱」两种登录方式，调用方固定会先读 username 再读 email，
    // 因此「username 键不存在」是邮箱登录的正常路径而非异常，原先用 INFO 打印会污染日志、
    // 并被误当成登录失败的根因。缺键一律静默返回空串，仅类型不符才记 debug。
    private func getStringFromJson(obj: JsonObject, key: String): String {
        let valueOpt = obj.get(key)
        if (valueOpt.isNone()) {
            return ""
        }
        if (let Some(value) <- valueOpt) {
            if (value is JsonString) {
                return value.asString().getValue()
            } else {
                LogUtils.debug("GetStringFromJson", "=== Key '${key}' value is not JsonString, type mismatch ===")
            }
        }
        ""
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
}
