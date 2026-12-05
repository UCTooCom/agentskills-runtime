/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.controllers.uctoo.webmcp

import magic.app.services.webmcp.WebMCPProtocol
import magic.app.services.webmcp.MenuDataProvider
import magic.app.core.http.{HttpRequest, HttpResponse}
import magic.core.skill.SkillManager
import magic.skill.parallel.SkillAutoInjector
import magic.core.model.ChatModel
import magic.core.agent.{AgentDefinition, AgentLoadManager}
import magic.log.LogUtils
import magic.tool.webmcp.{SSEConnectionManager, PendingToolCallManager, FrontendToolRegistry, WebMCPToolContext}
import magic.tool.GetSkillContentTool
import magic.app.services.bridge.{LrtEventBridge, SddEventBridge}
import http_lib.server.{WebSocketConn, ConnectionController, WebSocketOpcode}
import http_lib.message.{HttpRequest as LibHttpRequest, HttpResponse as LibHttpResponse}
import http_lib.core.HttpStatus
import http_lib.connection.Connection
import stdx.encoding.json.{JsonObject, JsonString, JsonBool, JsonValue, JsonArray, JsonInt}
import std.time.DateTime
import std.time.*
import std.sync.{AtomicBool, Mutex}
import f_util.UUID
import std.collection.{HashMap, ArrayList}
import std.convert.Parsable
import magic.utils.getEnv

/**
 * WebMCP WebSocket 控制器
 * 处理 /api/v1/uctoo/webmcp/mcp 端点的 WebSocket 连接
 * 实现与前端 webmcp-sdk 的通信
 */
public class WebMCPController {
    /// /events 长连接的心跳次数上限：120 * 15s = 30 分钟。
    /// 到点即主动关闭，由客户端带 lastEventId 重连，避免连接与心跳协程泄漏。
    public static let EVENTS_HEARTBEAT_MAX_TICKS: Int64 = 120

    /// 单次重连回放的条数上限（传给 SSEConnectionManager.replayEvents）。
    /// 与 SSEEventLog.REPLAY_MAX 默认值一致，显式写出是为了让上限在调用点可见。
    public static let REPLAY_MAX_FRAMES: Int64 = 200

    /// 回放写帧的分批粒度：每写满这么多帧让出一次（sleep 极短），
    /// 使内核/前端有机会把已到达的帧消费掉，而不是被一整批数据瞬间灌满。
    /// 配合 SSEEventLog.REPLAY_MAX（条数上限）共同防止重连回放把浏览器标签页打爆
    /// （2026-10-02 实测：2048 帧一次性回放 → 前端 Out of Memory）。
    public static let REPLAY_FLUSH_BATCH: Int64 = 50

    private let _skillManager: SkillManager
    private let _chatModel: ChatModel
    private let _agentLoadManager: AgentLoadManager
    private var _sessions = HashMap<String, WebMCPProtocol>()
    // 自动注入器：随控制器创建一次，注入到每个 WebMCPProtocol 实例（漂移修复激活点）
    private var _skillAutoInjector: ?SkillAutoInjector = None

    // WebMCP 工具链路基础设施（单例，所有会话共享）
    private let _sseConnectionManager = SSEConnectionManager()
    private let _pendingToolCallManager = PendingToolCallManager()
    private let _frontendToolRegistry = FrontendToolRegistry()
    private let _menuDataProvider = MenuDataProvider()

    public init(skillManager: SkillManager, chatModel: ChatModel, agentLoadManager: AgentLoadManager) {
        this._skillManager = skillManager
        this._chatModel = chatModel
        this._agentLoadManager = agentLoadManager
        let autoInjector = SkillAutoInjector.create(_skillManager)
        this._skillAutoInjector = Some(autoInjector)
        // 漂移修复：注册到 GetSkillContentTool，使其 get_skill_content 去重（T097）生效
        GetSkillContentTool.setAutoInjector(autoInjector)

        // 启动超时清理定时任务
        startCleanupTask()
    }

    private func getMainAgentDef(): ?AgentDefinition {
        _agentLoadManager.getMainAgent()
    }

    /**
     * 设置 CORS 响应头
     * 注意：当使用 credentials 时，不能使用通配符 *，需要回显请求的 Origin
     */
    private func setCorsHeaders(req: HttpRequest, res: HttpResponse): HttpResponse {
        let origin = req.header("Origin")
        // 在 credentials 模式下，必须回显具体 origin 而不是使用 *
        let allowOrigin = if (let Some(o) <- origin) {
            o
        } else {
            "*"
        }
        res.header("Access-Control-Allow-Origin", allowOrigin)
           .header("Access-Control-Allow-Credentials", "true")
        return res
    }

    /**
     * 初始化 WebMCPProtocol 的基础设施注入
     * 包括：SSE 连接管理器、待处理工具调用管理器、前端工具注册表、菜单数据提供者
     * 同时设置 WebMCPToolContext 全局单例的会话上下文
     *
     * @param protocol WebMCP 协议处理器
     * @param sessionId 会话 ID
     * @param userId 用户 ID（用于菜单数据查询）
     */
    private func _initProtocolInfrastructure(protocol: WebMCPProtocol, sessionId: String, userId: String): Unit {
        // 注入基础设施到 Protocol
        protocol.setInfrastructure(_sseConnectionManager, _pendingToolCallManager, _frontendToolRegistry)
        protocol.setMenuDataProvider(_menuDataProvider)
        // 漂移修复：将自动注入器交给 Protocol，使其 buildAgentSystemPrompt 能注入常驻技能完整内容
        if (let Some(inj) <- _skillAutoInjector) {
            protocol.setSkillAutoInjector(inj)
        }
        protocol.setSessionInfo(sessionId, "", userId)

        // 设置 WebMCPToolContext 全局单例的会话上下文
        // （供 WebMCPToolHelper.executeToolCall 使用）
        //
        // Ch0.5：改用 registerDefaultContext 而非 setSessionContext。
        // 本方法是**幂等的"当前会话挂载"**（每次请求都会走一遍），
        // 若走 setSessionContext 会把绑定栈逐次请求堆满；
        // registerDefaultContext 只刷新默认绑定，栈深度恒为 0。
        // 需要请求作用域隔离的嵌套场景（如同一请求内并发子任务）
        // 才使用 setSessionContext + endSessionContext 配对。
        WebMCPToolContext.instance.registerDefaultContext(
            sessionId,
            _sseConnectionManager,
            _pendingToolCallManager
        )

        // Ch9.2：把 SSE 连接管理器注入长程任务事件桥。
        // 长程任务是**后台长跑**的，没有"当前请求"可依附，因此这里一次性注入、
        // 长期持有（与 SSEEventBridge 的「每请求 init/clear」不同）；
        // 推送时按 sessionId 取具体连接，连接不存在则只走 WebSocket 通道。
        // attachSSEManager 内部幂等，重复调用无副作用。
        LrtEventBridge.attachSSEManager(_sseConnectionManager)

        // T-12：SDD 六步进度事件走同一条 SSE 通道（同样是后台长跑，无"当前请求"可依附）。
        // 缺这一行时 sdd_* 事件只能走 WebSocket 广播，聊天区（SSE）收不到进度。
        SddEventBridge.attachSSEManager(_sseConnectionManager)

        // 将用户菜单数据注入 Agent system prompt
        // 让大模型知道用户有权限访问的页面列表，从而引导用户通过前端工具操作页面
        protocol.injectMenuContextToAgent()
    }

    /**
     * 处理 WebSocket 连接（使用 HttpRequest 和 HttpResponse）
     */
    public func handleConnection(req: HttpRequest, res: HttpResponse): Unit {
        // 直接返回初始化响应（兼容 streamableHttp 协议）
        let toolsCapabilities = JsonObject()
        toolsCapabilities.put("list", JsonBool(true))
        toolsCapabilities.put("invoke", JsonBool(true))
        
        let capabilities = JsonObject()
        capabilities.put("tools", toolsCapabilities)
        capabilities.put("streaming", JsonBool(true))
        capabilities.put("sessionPersistence", JsonBool(true))
        
        let serverInfo = JsonObject()
        serverInfo.put("name", JsonString("WebMCP Server"))
        serverInfo.put("version", JsonString("1.0.0"))
        
        let result = JsonObject()
        result.put("sessionId", JsonString(UUID.random().toString()))
        result.put("protocolVersion", JsonString("2025-11-25"))
        result.put("capabilities", capabilities)
        result.put("serverInfo", serverInfo)
        
        // 使用 JSON-RPC 格式包装结果（符合 WebMCP SDK 期望）
        let response = JsonObject()
        response.put("jsonrpc", JsonString("2.0"))
        response.put("result", result)
        
        res.status(200)
           .header("Content-Type", "application/json")
           .json(response.toJsonString())
    }
    
    /**
     * 处理 HTTP POST 请求（streamableHttp 协议支持）
     * 支持前端通过 streamableHttp 类型连接 WebMCP 端点
     */
    public func handleStreamableHttp(req: HttpRequest, res: HttpResponse): Unit {
        LogUtils.info("WebMCP streamable HTTP request received")
        
        let body = req.body
        LogUtils.info("WebMCP request body length: ${body.size}")
        if (body.isEmpty()) {
            LogUtils.warn("WebMCP request body is empty")
            setCorsHeaders(req, res)
            res.status(400)
               .header("Content-Type", "application/json")
               .send("{\"error\": \"Empty request body\"}")
            return
        }

        LogUtils.info("WebMCP request body: ${body}")

        // 设置 CORS 头部
        setCorsHeaders(req, res)
           .header("Access-Control-Allow-Methods", "POST, OPTIONS")
           .header("Access-Control-Allow-Headers", "*")
        
        try {
            let (method, requestId) = parseMethodAndId(body)
            // T-G1/T-G4：会话隔离键统一在此解析一次（通知与正式请求同源）。
            // 客户端没传 sid 时不再落到全局固定键 webmcp-default —— 那正是
            // 2026-11-22 多用户串号的根因（review §9 / D1）。
            let (sessionId, sidMissing) = resolveSessionKey(body, req)
            if (sidMissing && isStrictSessionEnabled()) {
                LogUtils.error("[WebMCPController] 严格模式：客户端未提供 sessionId，返回 400 MISSING_SESSION_ID")
                sendMissingSessionId(res)
                return
            }
            if (method.startsWith("notifications/")) {
                LogUtils.info("WebMCP notification early return: ${method}, skipping protocol initialization")
                // 通知不参与协议初始化，但 notifications/cancelled 必须落地到会话的取消标志，
                // 否则前端点了「停止」后端 agent 仍会照常跑完（spec §4.3 / §5.2.1 规则 4）。
                // 此前这里直接 return，取消信号被静默丢弃，是本条链路断掉的第一环。
                // 这里在返回前把通知转交给会话绑定的 Protocol，复用其既有的取消处理。
                dispatchNotificationToSession(body, _extractUserId(req), deriveUserKey(req), sessionId)
                if (requestId.isSome()) {
                    let resultObj = JsonObject()
                    resultObj.put("success", JsonBool(true))
                    resultObj.put("message", JsonString("Notification received"))
                    let responseObj = JsonObject()
                    responseObj.put("jsonrpc", JsonString("2.0"))
                    responseObj.put("result", resultObj)
                    responseObj.put("id", requestId.getOrThrow())
                    res.status(200).json(responseObj.toString())
                } else {
                    res.status(204).send("")
                }
                return
            }

            // v1.5：SSE/回放通道使用前端独立 sessionId；protocol 实例仍按已认证用户隔离。
            let protocolKey = deriveUserKey(req)
            // 从请求头或查询参数获取用户 ID（用于菜单数据查询）
            let userId = _extractUserId(req)
            let protocol = if (_sessions.contains(protocolKey)) {
                let p = _sessions.get(protocolKey).getOrThrow()
                // 已存在会话也更新用户上下文（确保菜单数据基于当前用户）
                _initProtocolInfrastructure(p, sessionId, userId)
                p
            } else {
                let p = WebMCPProtocol(_skillManager, _chatModel, getMainAgentDef())
                _initProtocolInfrastructure(p, sessionId, userId)
                _sessions.add(protocolKey, p)
                p
            }
            
            // 解析请求中的 stream 参数
            let isStream = parseStreamFlag(body)
            
            if (isStream) {
                // v24 真流式：劫持 POST /mcp 连接，SSE 事件（reasoning-start/delta/end、
                // response.output_text.delta、response.completed）实时写入该连接，
                // 前端从 fetch 响应流增量解析，实现真正的流式思维链。
                // 恢复说明：此前因"连接劫持导致后续请求 body 丢失 → 400"改走非劫持模式，
                // 但 v21 已查明该 400 的真正根因是 http_lib request.cj 的 copyTo 参数顺序 bug
                // （bodyRead 误传为 srcStart，多段读取时越界），与连接劫持无关，已修复。
                LogUtils.info("WebMCP streaming response requested (real-stream hijack mode)")
                handleStreamableHttpRealStream(req, res, body)
                return
            } else {
                // 非流式响应：同步处理
                let response = protocol.handleMessage(body)
                LogUtils.debug("WebMCP streamable HTTP response: ${response}")
                
                // 设置状态码并发送 JSON 响应
                res.status(200)
                   .header("Content-Type", "application/json")
                
                // 处理空响应（JSON-RPC 通知不需要响应）
                if (response.isEmpty()) {
                    // 对于真正的通知（无 id），返回 204 No Content
                    res.status(204).send("")
                } else {
                    res.json(response)
                }
            }
        } catch (e: Exception) {
            LogUtils.error("WebMCP streamable HTTP error: ${e.message}")
            res.status(500)
               .header("Content-Type", "application/json")
               .json("{\"error\": \"${e.message}\"}")
        }
    }

    /**
     * 把通知转交给会话绑定的 Protocol 实例处理
     *
     * 只消费 handleMessage 的**副作用**（notifications/cancelled →
     * WebSocketSessionManager.cancelAgent），不消费其返回值——
     * 通知该返回什么由调用方按 HTTP 层语义决定，协议层不参与。
     *
     * v1.5：SSE 会话 ID 使用前端在通知体里携带的 sessionId（与 completion 同源），
     * protocol 实例键仍按已认证用户隔离（protocolKey = deriveUserKey(req)）。
     * 这样「停止」取消标志打在该用户、该浏览器实例的 protocol 会话上，不串到并发的另一路。
     */
    private func dispatchNotificationToSession(body: String, userId: String, protocolKey: String, sessionId: String): Unit {
        let protocol = if (_sessions.contains(protocolKey)) {
            let p = _sessions.get(protocolKey).getOrThrow()
            _initProtocolInfrastructure(p, sessionId, userId)
            p
        } else {
            let p = WebMCPProtocol(_skillManager, _chatModel, getMainAgentDef())
            _initProtocolInfrastructure(p, sessionId, userId)
            _sessions.add(protocolKey, p)
            p
        }
        protocol.handleMessage(body)
    }
    
    /**
     * 真流式 HTTP 响应（P2-3.3）
     *
     * 利用 http_lib ConnectionController 劫持连接，实现真流式 HTTP 响应。
     * SSE 事件通过 conn.write+flush 逐步推送，最后写入 MCP JSON-RPC 响应。
     *
     * 仓颉规范约束（已复核 design.md D-5/D-7）：
     * 1. spawn 闭包捕获语义：仓颉 spawn { ... } 创建新协程，
     *    闭包内引用的 req、res、body、controller、conn、sessionId 等应为 let 不可变绑定；
     *    若需在协程间共享可变状态（如停止标志），必须使用 AtomicBool / Ref<T> 等线程安全容器，
     *    禁止直接捕获 var。
     * 2. 连接生命周期：劫持连接后，主请求处理流程不得再操作 res
     *    （此时由 conn.write() 直接写入裸字节流）。
     *    conn.write() + conn.flush() 必须成对调用，确保 SSE 事件立即送达浏览器缓冲区。
     * 3. 异常不外泄：spawn 块内的异常必须捕获并记录日志，
     *    禁止让异常逃逸导致协程静默崩溃（无错误堆栈）。
     * 4. SSE 事件通过 SSEConnectionManager 注册的 sessionId→writer 回调推送，
     *    writer = message => conn.write(message) + conn.flush()。
     *
     * 异常映射：
     * - 连接劫持失败（req.connection 为 None）→ 降级调用 handleStreamableHttp 假流式分支
     * - conn.write 异常 → 记录 error 日志，关闭连接
     *
     * 注意：本方法需要 http_lib ConnectionController 的底层 API 支持。
     * 当前实现为架构占位，具体 conn.write/flush 调用需根据实际 http_lib 版本确认。
     */
    public func handleStreamableHttpRealStream(req: HttpRequest, res: HttpResponse, body: String): Unit {
        LogUtils.info("WebMCP real stream HTTP request received")

        // 前置条件检查：body 为空时返回 400
        if (body.isEmpty()) {
            LogUtils.warn("WebMCP real stream request body is empty")
            setCorsHeaders(req, res)
            res.status(400)
               .header("Content-Type", "application/json")
               .send("{\"error\": \"Empty request body\"}")
            return
        }

        // 设置 CORS 头部
        setCorsHeaders(req, res)
           .header("Access-Control-Allow-Methods", "POST, OPTIONS")
           .header("Access-Control-Allow-Headers", "*")

        // 解析方法和 ID
        let (method, requestId) = parseMethodAndId(body)

        // T-G1/T-G4：真流式分支同样必须先解析会话隔离键，
        // 且与 handleStreamableHttp 走**完全相同**的派生规则（否则两个入口落不同槽）。
        let (sessionId, sidMissing) = resolveSessionKey(body, req)
        if (sidMissing && isStrictSessionEnabled()) {
            LogUtils.error("[WebMCPController] 严格模式：客户端未提供 sessionId，返回 400 MISSING_SESSION_ID")
            sendMissingSessionId(res)
            return
        }

        // notifications/* 方法提前返回（非流式，无需劫持连接）
        if (method.startsWith("notifications/")) {
            LogUtils.info("WebMCP real stream notification early return: ${method}")
            // 与 handleStreamableHttp 对齐：notifications/cancelled 必须先落到会话的
            // 取消标志上，否则真流式分支里正在跑的 agent 收不到停止信号。
            dispatchNotificationToSession(body, _extractUserId(req), deriveUserKey(req), sessionId)
            if (requestId.isSome()) {
                let resultObj = JsonObject()
                resultObj.put("success", JsonBool(true))
                resultObj.put("message", JsonString("Notification received"))
                let responseObj = JsonObject()
                responseObj.put("jsonrpc", JsonString("2.0"))
                responseObj.put("result", resultObj)
                responseObj.put("id", requestId.getOrThrow())
                res.status(200).json(responseObj.toString())
            } else {
                res.status(204).send("")
            }
            return
        }

        // 获取 SSE 会话 ID、protocol 实例键和用户 ID
        // v1.5：SSE 键取前端独立 sessionId；protocol 按已认证用户分实例，避免 _userId 被后到请求覆盖。
        // sessionId 已在上面由 resolveSessionKey 统一解析（含请求头 / 身份派生兜底）。
        let protocolKey = deriveUserKey(req)
        let userId = _extractUserId(req)

        // 初始化或获取 protocol 实例
        let protocol = if (_sessions.contains(protocolKey)) {
            let p = _sessions.get(protocolKey).getOrThrow()
            _initProtocolInfrastructure(p, sessionId, userId)
            p
        } else {
            let p = WebMCPProtocol(_skillManager, _chatModel, getMainAgentDef())
            _initProtocolInfrastructure(p, sessionId, userId)
            _sessions.add(protocolKey, p)
            p
        }

        // 真流式实现：通过 http_lib ConnectionController 劫持 POST /webmcp/mcp 连接，
        // 写入 SSE 响应头，注册 sessionId→writer 回调到 SSEConnectionManager，
        // 调用 protocol.handleCompletionCompleteStream 异步执行，
        // SSE 事件在执行过程中通过 writer 回调实时 conn.write+flush 推送到前端，
        // 最后写入 MCP JSON-RPC 2.0 响应并关闭连接。
        //
        // 参考 handleSSE（第 722-794 行）的连接劫持模式。
        //
        // 仓颉规范约束：
        // 1. spawn 闭包捕获：req、res、body、conn 等应为 let 不可变绑定；
        //    线程间共享可变状态必须使用 AtomicBool / Ref<T> 等线程安全容器。
        // 2. 连接生命周期：劫持连接后，主请求处理流程不得再操作 res
        //    （此时由 conn.write() 直接写入裸字节流）。
        // 3. conn.write() + conn.flush() 必须成对调用，确保 SSE 事件立即送达浏览器缓冲区。
        // 4. 异常不外泄：spawn 块内的异常必须捕获并记录日志，
        //    禁止让异常逃逸导致协程静默崩溃。
        match (req.connection) {
            case Some(conn) =>
                // === 真流式分支：劫持连接 ===
                let controller = ConnectionController(conn)

                // 连接级写锁：保证 heartbeat 协程、connected 事件、实时 writer 回调对同一个 conn 的
                // write+flush 串行化，避免 "Socket is already writing: concurrent write is not allowed"
                // 引发的 TLS 写失败（浏览器侧表现为 net::ERR_SSL_PROTOCOL_ERROR，重连也必死）。
                let writeLock = Mutex()
                let writeSSE = { message: String =>
                    writeLock.lock()
                    try {
                        conn.write(unsafe { message.rawData() })
                        conn.flush()
                        true
                    } catch (e: Exception) {
                        false
                    } finally {
                        writeLock.unlock()
                    }
                }

                // v26 韧性：每轮 agent 运行开始时先清空事件缓冲（在写 SSE 头之前），
                // 使 /events 回放范围收敛到当前轮次，并彻底避免「/events 在 reset 前抢连导致回放上轮残留事件」的竞态。
                _sseConnectionManager.resetBuffer(sessionId)

                // 写入 SSE 响应头（Content-Type: text/event-stream）
                // 参考 handleSSE 第 743 行，不声明 chunked，用 Connection: close 让浏览器按裸字节流模式解析
                let sseHeader = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n"
                controller.write(unsafe { sseHeader.rawData() })
                req.takenOver = true

                LogUtils.info("[WebMCPController] Real stream connection hijacked: sessionId=${sessionId}")

                // 注册 sessionId→writer 回调到 SSEConnectionManager
                // writer 回调：将 SSE 消息字符串写入连接并 flush
                // 注意：此处**不**捕获写入异常——连接断开时让异常向外传播，
                // 由 SSEConnectionManager.pushMessage 捕获并精确移除该失效订阅，
                // 避免旧实现中「静默吞掉异常 → 持续向已关闭 socket 写入 → 刷屏 Socket is already closed」的问题。
                let realSubId = _sseConnectionManager.registerConnection(sessionId, { message: String =>
                    writeSSE(message)
                })

                // 推送 connected 事件，通知前端 SSE 连接已建立
                writeSSE("event: connected\ndata: {\"sessionId\":\"${sessionId}\"}\n\n")

                // 启动 SSE 心跳保活协程（每 15 秒推送 ": ping\n\n"）
                // 参考 handleSSE 第 760-772 行的心跳保活模式
                let stopHeartbeat = AtomicBool(false)
                spawn {
                    while (!stopHeartbeat.load()) {
                        sleep(Duration.second * 15)
                        if (stopHeartbeat.load()) {
                            break
                        }
                        if (!writeSSE(": ping ${DateTime.now()}\n\n")) {
                            LogUtils.info("[WebMCPController] Real stream heartbeat failed, connection closed: sessionId=${sessionId}")
                            break
                        }
                    }
                }

                // 调用 protocol.handleCompletionCompleteStream 异步执行
                // 执行过程中 SSE 事件通过注册的 writer 回调实时 conn.write+flush 推送到前端
                // 方法返回最终的 MCP JSON-RPC 2.0 响应字符串
                var streamResponse = ""
                var streamSucceeded = false
                try {
                    // 解析请求体为 JsonObject
                    let jsonObj = JsonValue.fromStr(body)
                    if (jsonObj is JsonObject) {
                        let obj = jsonObj.asObject()
                        streamResponse = protocol.handleCompletionCompleteStream(obj)
                        streamSucceeded = true
                        LogUtils.debug("[WebMCPController] Real stream response: ${streamResponse}")
                    } else {
                        LogUtils.error("[WebMCPController] Real stream: invalid JSON body")
                        // 通过 pushMessage 推送（自动缓冲 + 转发到所有活跃订阅者）
                        _sseConnectionManager.pushMessage(sessionId, "response.failed", "{\"error\":\"Invalid JSON body\"}")
                    }
                } catch (e: Exception) {
                    LogUtils.error("[WebMCPController] Real stream error: ${e.message}")
                    // 通过 pushMessage 推送（自动缓冲 + 转发）
                    let errorMsg = e.message
                    _sseConnectionManager.pushMessage(sessionId, "response.failed", "{\"error\":\"${errorMsg}\"}")
                }

                // 停止心跳保活协程
                stopHeartbeat.store(true)

                // 流式完成后，写入最终的 MCP JSON-RPC 2.0 响应
                // 响应格式：event: response.completed\ndata: ${MCP响应}\n\n
                // v26 改为经由 pushMessage：既转发到实时订阅者，也写入环形缓冲，
                // 使断线后连接的客户端可通过 GET /events 回放拿到最终答复。
                if (streamSucceeded && !streamResponse.isEmpty()) {
                    let pushed = _sseConnectionManager.pushMessage(sessionId, "response.completed", streamResponse)
                    if (pushed) {
                        LogUtils.info("[WebMCPController] Real stream completed: sessionId=${sessionId}")
                    } else {
                        LogUtils.info("[WebMCPController] Real stream completed (no live connection, buffered for replay): sessionId=${sessionId}")
                    }
                }

                // 仅注销本真实流式连接的订阅（不影响可能并存的 /events 重连订阅）
                _sseConnectionManager.unregister(sessionId, realSubId)
                try {
                    conn.close()
                } catch (e: Exception) {
                    LogUtils.warn("[WebMCPController] Real stream connection close failed: ${e.message}")
                }

            case None =>
                // === 降级分支：连接不可劫持，降级为 handleStreamableHttp 假流式 ===
                // 参考 spec 5.4.3.2 "连接劫持失败 → 降级为 spawn + res.send() 假流式"
                LogUtils.warn("[WebMCPController] Real stream: connection not hijackable, falling back to handleStreamableHttp")
                handleStreamableHttp(req, res)
        }
    }
    
    /**
     * 解析请求体中的 stream 标志
     */
    private func parseStreamFlag(body: String): Bool {
        try {
            let jsonValue = JsonValue.fromStr(body)
            // v24 修复：前端 _chatViaWebMCP 直接 POST JsonObject（{method, params:{stream:true}}），
            // 此前只解析 JsonArray 包装格式，JsonObject 恒返回 false → isStream 恒为 false
            // → 请求永远走阻塞分支，SSE 事件无法增量推送（表现为接口一直"待处理"，
            // 思维链和正文最后一次性返回渲染）。
            if (jsonValue is JsonObject) {
                let obj = jsonValue.asObject()
                let params = obj.get("params")
                if (params.isSome() && params.getOrThrow() is JsonObject) {
                    let paramsObj = params.getOrThrow().asObject()
                    let stream = paramsObj.get("stream")
                    if (stream.isSome() && stream.getOrThrow() is JsonBool) {
                        return stream.getOrThrow().asBool().getValue()
                    }
                }
            }
            if (jsonValue is JsonArray) {
                let arr = jsonValue.asArray()
                if (arr.size() > 0) {
                    let item = arr.get(0)
                    if (item.isSome() && item.getOrThrow() is JsonObject) {
                        let obj = item.getOrThrow().asObject()
                        let params = obj.get("params")
                        if (params.isSome() && params.getOrThrow() is JsonObject) {
                            let paramsObj = params.getOrThrow().asObject()
                            let stream = paramsObj.get("stream")
                            if (stream.isSome() && stream.getOrThrow() is JsonBool) {
                                return stream.getOrThrow().asBool().getValue()
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return false
    }
    
    private func parseMethodAndId(body: String): (String, ?JsonValue) {
        try {
            let jsonValue = JsonValue.fromStr(body)
            if (jsonValue is JsonArray) {
                let arr = jsonValue.asArray()
                if (arr.size() > 0) {
                    let item = arr.get(0)
                    if (item.isSome() && item.getOrThrow() is JsonObject) {
                        let obj = item.getOrThrow().asObject()
                        let method = obj.get("method")
                        let methodStr = if (method.isSome() && method.getOrThrow() is JsonString) {
                            method.getOrThrow().asString().getValue()
                        } else {
                            ""
                        }
                        let requestId = obj.get("id")
                        return (methodStr, requestId)
                    }
                }
                return ("", None<JsonValue>)
            } else if (jsonValue is JsonObject) {
                let obj = jsonValue.asObject()
                let method = obj.get("method")
                let methodStr = if (method.isSome() && method.getOrThrow() is JsonString) {
                    method.getOrThrow().asString().getValue()
                } else {
                    ""
                }
                let requestId = obj.get("id")
                return (methodStr, requestId)
            } else {
                return ("", None<JsonValue>)
            }
        } catch (_: Exception) {
            return ("", None<JsonValue>)
        }
    }
    
    /**
     * 处理 WebSocket 连接（使用 http_lib HttpRequest）
     */
    public func handleConnection(req: LibHttpRequest): LibHttpResponse {
        LogUtils.info("WebMCP WebSocket connection attempt")

        match (req.connection) {
            case Some(conn) =>
                let controller = ConnectionController(conn)
                try {
                    controller.upgradeToWebSocket(req)
                } catch (ex: Exception) {
                    return LibHttpResponse.text(HttpStatus.BAD_REQUEST, "WebSocket upgrade failed: ${ex.message}")
                }

                let wsConn = WebSocketConn(conn)
                let sessionId = UUID.random().toString()

                LogUtils.info("WebMCP WebSocket connection established, sessionId: ${sessionId}")

                let userId = _extractUserIdFromRequest(req)

                let protocol = WebMCPProtocol(_skillManager, _chatModel, getMainAgentDef())
                _initProtocolInfrastructure(protocol, sessionId, userId)
                _sessions.add(sessionId, protocol)

                handleMessageLoop(wsConn, sessionId, protocol)

                _sessions.remove(sessionId)
                LogUtils.info("WebMCP WebSocket session closed: ${sessionId}")
                return LibHttpResponse.empty(HttpStatus.OK)
            case None =>
                return LibHttpResponse.text(HttpStatus.INTERNAL_SERVER_ERROR, "Connection hijack not supported")
        }
    }

    /**
     * 处理消息循环
     */
    private func handleMessageLoop(websocket: WebSocketConn, sessionId: String, protocol: WebMCPProtocol): Unit {
        var buffer = ""

        var msgOpt = websocket.readMessage()
        while (true) {
            match (msgOpt) {
                case Some(msg) =>
                    if (msg.isText()) {
                        let message = msg.text()
                        LogUtils.debug("WebMCP received text message: ${message}")
                        buffer = buffer + message
                        buffer = processMessages(buffer, websocket, protocol)
                    } else if (msg.isBinary()) {
                        LogUtils.error("WebMCP received binary message (unsupported)")
                        websocket.writeText("{\"error\": \"Binary messages not supported\"}\n")
                    } else if (msg.isClose()) {
                        LogUtils.info("WebMCP WebSocket close frame received")
                        break
                    } else if (msg.isPing()) {
                        websocket.writePong(msg.data)
                    }
                case None =>
                    LogUtils.error("WebMCP WebSocket connection closed")
                    break
            }
            msgOpt = websocket.readMessage()
        }
    }

    /**
     * 处理消息缓冲区中的完整消息
     */
    private func processMessages(buffer: String, websocket: WebSocketConn, protocol: WebMCPProtocol): String {
        var content = buffer
        var pos: Int64 = 0
        
        while (pos < content.size) {
            // 查找消息分隔符（换行符）
            let newlinePos = content.indexOf("\n", pos)
            
            if (newlinePos.isSome()) {
                let np = newlinePos.getOrThrow()
                let message = content[pos..np].trimAscii()
                pos = np + 1
                
                if (!message.isEmpty()) {
                    processMessage(message, websocket, protocol)
                }
            } else {
                // 没有找到完整消息，返回剩余内容
                return content[pos..]
            }
        }
        
        return ""
    }

    /**
     * 处理单条消息
     */
    private func processMessage(message: String, websocket: WebSocketConn, protocol: WebMCPProtocol): Unit {
        try {
            let response = protocol.handleMessage(message)
            LogUtils.debug("WebMCP sending response: ${response}")

            if (!response.isEmpty()) {
                websocket.writeText("${response}\n")
            }
        } catch (e: Exception) {
            LogUtils.error("WebMCP message processing error: ${e.message}")
            let errorResponse = "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32603,\"message\":\"${e.message}\"}}\n"
            websocket.writeText(errorResponse)
        }
    }

    /**
     * 获取活跃会话数量
     */
    public func getActiveSessionCount(): Int32 {
        return Int32(_sessions.size)
    }
    
    /**
     * 处理客户端短码解析请求（/client 端点）
     *
     * 前端 TinyRemoter 在收到以 "/" 开头的识别码（如 /abc123）时，
     * 会调用 `${agentRoot}client?sessionId=xxx` 解析短码为完整的 sessionId。
     *
     * 请求格式：GET /api/v1/uctoo/webmcp/client?sessionId=abc123
     * 响应格式：{ "data": { "sessionId": "完整的sessionId" } }
     */
    public func handleClientRequest(req: HttpRequest, res: HttpResponse): Unit {
        // 设置 CORS 头部
        setCorsHeaders(req, res)
           .header("Access-Control-Allow-Methods", "GET, OPTIONS")
           .header("Access-Control-Allow-Headers", "*")

        let sessionIdOpt = req.queryParam("sessionId")
        let sessionId = if (let Some(id) <- sessionIdOpt) { id } else { "" }

        LogUtils.info("WebMCP client request received, sessionId param: ${sessionId}")

        if (sessionId.isEmpty()) {
            res.status(400)
               .header("Content-Type", "application/json")
               .json("{\"error\": \"Missing sessionId parameter\"}")
            return
        }

        // 在当前实现中，直接返回传入的 sessionId 作为完整 sessionId
        // 后续可以扩展为短码到完整 sessionId 的映射机制
        let responseJson = """
            {
                "data": {
                    "sessionId": "${sessionId}"
                }
            }
            """

        LogUtils.debug("WebMCP client response: ${responseJson}")

        res.status(200)
           .header("Content-Type", "application/json")
           .json(responseJson)
    }

    /**
     * 处理远程控制请求
     * 用于生成扫码连接的二维码数据，支持移动端扫码连接到 WebMCP 会话
     */
    public func handleRemoteRequest(req: HttpRequest, res: HttpResponse): Unit {
        LogUtils.info("WebMCP remote request received")
        
        // 获取查询参数中的 sessionId
        let sessionIdOpt = req.queryParam("sessionId")
        let sessionId = if (let Some(id) <- sessionIdOpt) { id } else { UUID.random().toString() }
        
        // 生成远程连接令牌（有效期内可用）
        let token = UUID.random().toString()
        let now = DateTime.now()
        let epoch = DateTime.ofEpoch(second: 0, nanosecond: 0)
        let duration = now - epoch
        let expiresAt = duration.toSeconds() * 1000 + 300000 // 5分钟过期（毫秒）
        
        // 构建远程连接信息
        let responseJson = 
            """
            {
                "success": true,
                "sessionId": "${sessionId}",
                "token": "${token}",
                "expiresAt": ${expiresAt},
                "remoteUrl": "/api/v1/uctoo/webmcp/mcp?sessionId=${sessionId}&token=${token}",
                "message": "Remote control token generated successfully"
            }
            """
        
        // 脱敏（AC-P1-5）：responseJson 含 remoteUrl 里的连接 token，禁止整段回显到日志。
        // 调试取证改记 sessionId / 指纹 / 过期时间，业务响应体本身不变。
        LogUtils.debug("WebMCP remote response generated, sessionId=${sessionId}, tokenLen=${token.size}, tokenFingerprint=${token.hashCode().toString()}, expiresAt=${expiresAt}")
        
        res.status(200)
           .header("Content-Type", "application/json")
           .json(responseJson)
    }

    /**
     * 处理工具调用结果回传（/tool-result 端点）
     *
     * 前端在执行完工具调用后，通过此端点回传执行结果。
     * 请求格式：
     * ```json
     * {
     *   "callId": "call_xxx",
     *   "result": "{\"success\":true,...}",
     *   "error": null
     * }
     * ```
     *
     * 处理流程：
     * 1. 解析请求体中的 callId 和 result
     * 2. 调用 _pendingToolCallManager.handleResult(callId, result) 唤醒等待的线程
     * 3. 返回成功响应
     */
    public func handleToolResult(req: HttpRequest, res: HttpResponse): Unit {
        LogUtils.info("WebMCP tool-result request received")

        // 设置 CORS 头部
        setCorsHeaders(req, res)
           .header("Access-Control-Allow-Methods", "POST, OPTIONS")
           .header("Access-Control-Allow-Headers", "*")

        let body = req.body
        if (body.isEmpty()) {
            res.status(400)
               .header("Content-Type", "application/json")
               .send("{\"error\": \"Empty request body\"}")
            return
        }

        try {
            // 解析请求体
            let jsonValue = JsonValue.fromStr(body)
            if (!(jsonValue is JsonObject)) {
                res.status(400)
                   .header("Content-Type", "application/json")
                   .send("{\"error\": \"Invalid JSON format\"}")
                return
            }
            let obj = jsonValue.asObject()

            // 提取 callId
            let callIdOpt = obj.get("callId")
            if (callIdOpt.isNone()) {
                res.status(400)
                   .header("Content-Type", "application/json")
                   .send("{\"error\": \"Missing 'callId' field\"}")
                return
            }
            let callIdVal = callIdOpt.getOrThrow()
            if (!(callIdVal is JsonString)) {
                res.status(400)
                   .header("Content-Type", "application/json")
                   .send("{\"error\": \"Invalid 'callId' field type\"}")
                return
            }
            let callId = callIdVal.asString().getValue()

            // 提取 result（如果有 error，将 error 作为结果）
            var resultStr = ""
            let resultOpt = obj.get("result")
            if (resultOpt.isSome()) {
                let resultVal = resultOpt.getOrThrow()
                if (resultVal is JsonString) {
                    resultStr = resultVal.asString().getValue()
                } else {
                    resultStr = resultVal.toString()
                }
            } else {
                let errorOpt = obj.get("error")
                if (errorOpt.isSome()) {
                    let errorVal = errorOpt.getOrThrow()
                    if (errorVal is JsonString) {
                        resultStr = "{\"error\":\"${errorVal.asString().getValue()}\"}"
                    } else {
                        resultStr = "{\"error\":${errorVal.toString()}}"
                    }
                } else {
                    resultStr = "{}"
                }
            }

            // 调用 PendingToolCallManager 唤醒等待的线程
            let handled = _pendingToolCallManager.handleResult(callId, resultStr)
            if (handled) {
                LogUtils.info("[WebMCPController] Tool result handled: callId=${callId}")
                let responseJson = "{\"success\":true,\"callId\":\"${callId}\",\"message\":\"Tool result processed\"}"
                res.status(200)
                   .header("Content-Type", "application/json")
                   .json(responseJson)
            } else {
                LogUtils.warn("[WebMCPController] Tool result not found (maybe timed out): callId=${callId}")
                let responseJson = "{\"success\":false,\"callId\":\"${callId}\",\"message\":\"Tool call not found or already completed\"}"
                res.status(404)
                   .header("Content-Type", "application/json")
                   .json(responseJson)
            }
        } catch (e: Exception) {
            LogUtils.error("[WebMCPController] Tool result processing error: ${e.message}")
            res.status(500)
               .header("Content-Type", "application/json")
               .json("{\"error\": \"${e.message}\"}")
        }
    }

    /**
     * 处理 SSE 连接（/sse 端点）
     *
     * 前端通过 EventSource 连接此端点，接收 Agent 推送的工具调用指令。
     * 连接建立后，将 sessionId 和 writer 注册到 SSEConnectionManager。
     *
     * 查询参数：
     * - sessionId: 会话 ID（必填，与 MCP 会话 ID 一致）
     */
    public func handleSSE(req: HttpRequest, res: HttpResponse): Unit {
        LogUtils.info("WebMCP SSE connection request received")

        let sessionIdOpt = req.queryParam("sessionId")
        if (sessionIdOpt.isNone()) {
            res.status(400)
               .header("Content-Type", "application/json")
               .send("{\"error\": \"Missing 'sessionId' query parameter\"}")
            return
        }
        let sessionId = sessionIdOpt.getOrThrow()

        match (req.connection) {
            case Some(conn) =>
                let controller = ConnectionController(conn)
                // 连接级写锁：串行化 heartbeat / connected / 实时 writer 回调的 write+flush，
                // 杜绝 concurrent write is not allowed → TLS 写失败 → 浏览器 ERR_SSL_PROTOCOL_ERROR。
                let writeLock = Mutex()
                let writeSSE = { message: String =>
                    writeLock.lock()
                    try {
                        conn.write(unsafe { message.rawData() })
                        conn.flush()
                        true
                    } catch (e: Exception) {
                        false
                    } finally {
                        writeLock.unlock()
                    }
                }
                // v18修复：去掉裸写的 Transfer-Encoding: chunked 头，改用 SSE 标准的裸 keep-alive 字节流
                // 根因：原裸写 chunked 头但后续 conn.write()+flush() 从不按 chunked 分块格式封装
                //       （每块需 \r\n<块大小>\r\n 前缀 + \r\n 后缀，结束需 0\r\n\r\n），
                //       浏览器按 chunked 解析时遇到裸 SSE 字节 → 非法分块 → net::ERR_INVALID_CHUNKED_ENCODING
                // 修复：SSE 是无限流，不应声明 chunked（除非每块手动封装）。改用 Connection: close 让
                //       浏览器按"读到连接关闭即响应结束"的裸字节流模式解析，避免分块编码校验失败。
                controller.write(unsafe { "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n".rawData() })
                req.takenOver = true

                let sseSubId = _sseConnectionManager.registerConnection(sessionId, { message: String =>
                    // 写入失败返回 false，由 pushMessage 精确移除该失效订阅
                    writeSSE(message)
                })

                LogUtils.info("[WebMCPController] SSE connection registered: sessionId=${sessionId}")

                writeSSE("event: connected\ndata: {\"sessionId\":\"${sessionId}\"}\n\n")

                spawn {
                    while (true) {
                        sleep(Duration.second * 15)
                        if (!writeSSE(": ping ${DateTime.now()}\n\n")) {
                            LogUtils.info("[WebMCPController] SSE connection closed: sessionId=${sessionId}")
                            _sseConnectionManager.unregister(sessionId, sseSubId)
                            break
                        }
                    }
                }

            case None =>
                LogUtils.warn("[WebMCPController] SSE connection not available, falling back to res.send")
                // v18修复：fallback 分支同样不声明 chunked，且只 send 一次完整响应避免重复写头/分块
                res.status(200)
                   .header("Content-Type", "text/event-stream")
                   .header("Cache-Control", "no-cache")
                   .header("X-Accel-Buffering", "no")
                   .header("Connection", "close")
                setCorsHeaders(req, res)

                // fallback 无法劫持连接做无限流，只能返回单次初始事件；后续实时事件依赖主分支的 conn.write()
                LogUtils.warn("[WebMCPController] SSE fallback: connection not hijackable, real-time events will not be pushed (use main branch instead)")
                _sseConnectionManager.registerConnection(sessionId, { message: String =>
                    LogUtils.info("[WebMCPController] SSE fallback register (events will not be delivered without hijackable connection): ${message}")
                    true
                })

                LogUtils.info("[WebMCPController] SSE connection registered (fallback): sessionId=${sessionId}")

                let initEvent = "event: connected\ndata: {\"sessionId\":\"${sessionId}\"}\n\n"
                res.send(initEvent)
        }
    }

    /**
     * 可重连 SSE 事件端点（GET /api/v1/uctoo/webmcp/events）
     *
     * 断线续传的核心。配合 SSEConnectionManager 的环形缓冲 + 单调 eventId 使用：
     *   1. 先注册一个实时 writer（后续新事件经此实时推送到本连接）
     *   2. 再回放缓冲中 id > lastEventId 的历史事件（断线期间错过的部分）
     *   3. 保持连接（15s 心跳保活），直到对端关闭或本轮 agent 运行结束
     *
     * 客户端约定：
     *   - 请求 query：sessionId（默认 webmcp-default）、lastEventId（已收到的最大事件 id，默认 0）
     *   - 每个 SSE 帧都带 "id: N"，客户端按 id 去重，断线后携最后 id 重连即可续传
     *   - 收到 event: response.completed / response.failed / abort 即本轮结束，客户端可主动关闭
     *
     * 与 handleSSE 的差异：handleSSE 是「工具调用指令」通道（前端 EventSource 长连），
     * 本端点是「agent 运行事件」的**可重连回放**通道，专为 POST 真流式中断后的续传设计。
     */
    public func handleEventsReplay(req: HttpRequest, res: HttpResponse): Unit {
        LogUtils.info("[WebMCPController] Events replay (reconnectable SSE) request received")

        setCorsHeaders(req, res)
           .header("Access-Control-Allow-Methods", "GET, OPTIONS")
           .header("Access-Control-Allow-Headers", "*")

        // T-G2：/events 与 POST 必须落到**同一个**会话槽，否则回放缓冲与实时事件对不上号。
        // 旧实现自行 `?? "webmcp-default"`，与 POST 的派生规则各走各的 ——
        // 2026-11-22 事故里两个用户的回放缓冲因此互串（review §9 / D1、D3）。
        // 这里复用与 POST 完全相同的派生函数（含 Mcp-Session-Id 头与身份派生兜底）。
        let (sessionId, sidMissing) = resolveSessionKey("", req)
        if (sidMissing && isStrictSessionEnabled()) {
            LogUtils.error("[WebMCPController] 严格模式：/events 未提供 sessionId，返回 400 MISSING_SESSION_ID")
            sendMissingSessionId(res)
            return
        }

        var lastEventId: Int64 = 0
        let lastOpt = req.queryParam("lastEventId")
        if (let Some(s) <- lastOpt) {
            try {
                lastEventId = Int64.parse(s)
            } catch (_: Exception) {
                lastEventId = 0
            }
        }

        // fromTail=1：本轮「首次连接」语义——只接收连接之后产生的新事件，不回放历史缓冲。
        // 目的：避免把上一轮（或其它并发运行）遗留在缓冲里的事件回放进本轮显示
        // （表现为「显示出上一轮的结果」），更避免被回放到的 response.completed 提前终止
        // 本轮事件流（表现为「新一轮内容完全不显示」）。断线续传时前端不带 fromTail，
        // 而是携带 lastEventId，仍走回放补发路径。
        var fromTail = false
        let fromTailOpt = req.queryParam("fromTail")
        if (let Some(v) <- fromTailOpt) {
            if (v == "1" || v == "true") {
                fromTail = true
            }
        }

        match (req.connection) {
            case Some(conn) =>
                let controller = ConnectionController(conn)
                // 连接级写锁：串行化 heartbeat / connected / 实时 writer 回调 / 回放循环的 write+flush，
                // 杜绝 concurrent write is not allowed → TLS 写失败 → 浏览器 ERR_SSL_PROTOCOL_ERROR（重连必死）。
                let writeLock = Mutex()
                let writeSSE = { message: String =>
                    writeLock.lock()
                    try {
                        conn.write(unsafe { message.rawData() })
                        conn.flush()
                        true
                    } catch (e: Exception) {
                        false
                    } finally {
                        writeLock.unlock()
                    }
                }
                // SSE 头 + retry 提示（浏览器 EventSource 用；本场景前端用 fetch 自行维护 lastEventId 重连）
                let sseHeader = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\nretry: 3000\r\n\r\n"
                controller.write(unsafe { sseHeader.rawData() })
                req.takenOver = true

                // 1. 先注册实时 writer（后续新事件经此实时推送）
                let subId = _sseConnectionManager.registerConnection(sessionId, { message: String =>
                    writeSSE(message)
                })

                // 2. 回放断线期间错过的事件（客户端侧按 id 去重，故此处直接回放 id>lastEventId 全量即可）
                //    fromTail 时跳过回放：本轮首次连接只要「连接之后」的新事件，避免回放上轮残留。
                var missed = ArrayList<String>()
                if (!fromTail) {
                    missed = _sseConnectionManager.replayEvents(sessionId, lastEventId,
                        maxFrames: WebMCPController.REPLAY_MAX_FRAMES)
                }
                var replayIdx: Int64 = 0
                for (frame in missed) {
                    if (!writeSSE(frame)) {
                        LogUtils.warn("[WebMCPController] Events replay write failed")
                        _sseConnectionManager.unregister(sessionId, subId)
                        return
                    }
                    replayIdx++
                    // 分批让出：每 REPLAY_FLUSH_BATCH 帧睡 2ms，避免在一个协程里连续写满
                    // socket 发送缓冲，前端一次性收到整批 → 渲染队列堆积 → 内存飙升。
                    if (replayIdx % WebMCPController.REPLAY_FLUSH_BATCH == 0) {
                        sleep(Duration.millisecond * 2)
                    }
                }
                LogUtils.info("[WebMCPController] Events replay connection established: sessionId=${sessionId}, lastEventId=${lastEventId.toString()}, replayed=${missed.size.toString()}")

                // 3. 保活心跳（防止代理/浏览器因空闲关闭连接）
                //
                // 心跳必须有**次数上限**。对端断开后，内核发送缓冲往往还能让
                // `conn.write` 继续"成功"一段时间甚至一直成功，于是这个协程和它
                // 持有的连接永远不会退出。前端每次重连都会新开一条 /events，
                // 泄漏逐条累积，最终把 HTTP 服务的可用连接耗光 ——
                // 表现为前端新请求 `net::ERR_TIMED_OUT`（见 web/log/web_connection.md）。
                // 到点后主动收摊：注销订阅 + 关闭连接，让客户端带 lastEventId 重连。
                spawn {
                    var ticks: Int64 = 0
                    while (ticks < WebMCPController.EVENTS_HEARTBEAT_MAX_TICKS) {
                        sleep(Duration.second * 15)
                        if (!writeSSE(": ping ${DateTime.now()}\n\n")) {
                            LogUtils.info("[WebMCPController] Events replay connection closed: sessionId=${sessionId}")
                            _sseConnectionManager.unregister(sessionId, subId)
                            break
                        }
                        ticks++
                    }
                    if (ticks >= WebMCPController.EVENTS_HEARTBEAT_MAX_TICKS) {
                        LogUtils.info("[WebMCPController] Events replay heartbeat budget exhausted, closing: sessionId=${sessionId}")
                        _sseConnectionManager.unregister(sessionId, subId)
                        try {
                            conn.close()
                        } catch (_: Exception) {
                        }
                    }
                }
                // 注意：方法在此返回后，连接仍由 req.takenOver 持有，实时 writer + 心跳协程维持推送；
                // writer 或心跳写失败时会注销 subId，连接最终由对端关闭。

            case None =>
                LogUtils.warn("[WebMCPController] Events replay: connection not hijackable")
                res.status(200)
                   .header("Content-Type", "application/json")
                   .json("{\"error\":\"Events replay requires a hijackable connection\"}")
        }
    }

    /**
     * 会话隔离键（sid）来源标记。
     *
     * 用途有二：
     *   1. 兜底时 WARN 输出，定位「到底是谁没传 sid」；
     *   2. 严格模式判定——只有 body / header / params / query 四个来源才算
     *      「客户端确实提供了 sid」；identity（身份派生）与 fallback（未认证兜底）
     *      都属于「客户端没提供」，严格模式下必须拒绝。
     */
    public static let SID_SOURCE_BODY: String = "body"
    public static let SID_SOURCE_HEADER: String = "header"
    public static let SID_SOURCE_PARAMS: String = "params"
    public static let SID_SOURCE_QUERY: String = "query"
    public static let SID_SOURCE_IDENTITY: String = "identity"
    public static let SID_SOURCE_FALLBACK: String = "fallback"

    /**
     * 严格模式开关：环境变量 `WEBMCP_STRICT_SESSION`。
     *
     * 开（1 / true / on / yes）→ 客户端未提供 sid 时直接 400 `MISSING_SESSION_ID`；
     * 关（默认，兼容期）→ 已认证落 `u:{userId}`（同用户级共享，绝不跨用户），
     * 未认证落 `webmcp-default`，两者都打 WARN 并计入可观测日志。
     */
    private func isStrictSessionEnabled(): Bool {
        match (getEnv("WEBMCP_STRICT_SESSION")) {
            case Some(v) => isTruthyEnvFlag(v)
            case None => false
        }
    }

    /**
     * 环境变量布尔判定（仅识别 1/true/on/yes，兼容大小写与首尾空白）。
     */
    private func isTruthyEnvFlag(raw: String): Bool {
        let t = raw.trimAscii().toAsciiLower()
        t == "1" || t == "true" || t == "on" || t == "yes"
    }

    /**
     * 标识符脱敏（仅用于日志取证）。
     *
     * 只输出 hashCode，**绝不打印原始 userId / token / accessToken**。
     * 目的是让「同一次会话在日志里能对上号」，而不是泄露身份。
     */
    private func maskIdentifier(raw: String): String {
        if (raw.isEmpty()) {
            return "none"
        }
        raw.hashCode().toString()
    }

    /**
     * 从 JSON 对象取顶层 `sessionId`（非空才有效）。
     */
    private func topLevelSessionId(obj: JsonObject): String {
        jsonStringValue(obj.get("sessionId"))
    }

    /**
     * 从 JSON 对象取 `params.sessionId`（非空才有效）。
     */
    private func paramsSessionId(obj: JsonObject): String {
        if (let Some(p) <- obj.get("params")) {
            if (p is JsonObject) {
                return jsonStringValue(p.asObject().get("sessionId"))
            }
        }
        return ""
    }

    /**
     * 会话隔离键解析（v1.9 / T-G1 / T-C1）。
     *
     * 取值优先级（定稿，**缺一不可地按序命中即返回**）：
     *   1. body 顶层 `sessionId`
     *   2. `Mcp-Session-Id` 请求头（标准 MCP 会话头，多端契约）
     *   3. body `params.sessionId`
     *   4. query `sessionId`
     *   5. 已认证身份派生 `u:{userId}` —— **绝不跨用户**
     *   6. 未认证兜底 `webmcp-default` —— 全局固定键，仅未认证请求可用
     *
     * 2026-11-22 真并发事故（review §9 / D1）根因：旧实现缺第 2、5 两级，
     * 客户端一旦传空 sid 就回退全局常量 `webmcp-default`，两个不同用户的请求
     * 因此落进同一个事件桥槽与回放缓冲 → 正文/思维链互相串。
     *
     * 返回：(会话键, 来源标记)。
     */
    private func deriveSessionKeyDetailed(body: String, req: HttpRequest): (String, String) {
        var bodySid = ""
        var paramsSid = ""
        try {
            let jsonValue = JsonValue.fromStr(body)
            if (jsonValue is JsonObject) {
                let obj = jsonValue.asObject()
                bodySid = topLevelSessionId(obj)
                paramsSid = paramsSessionId(obj)
            } else if (jsonValue is JsonArray) {
                // 批量请求：取首项（与 parseMethodAndId 的口径保持一致）
                let arr = jsonValue.asArray()
                if (arr.size() > 0) {
                    if (let Some(item) <- arr.get(0)) {
                        if (item is JsonObject) {
                            let obj = item.asObject()
                            bodySid = topLevelSessionId(obj)
                            paramsSid = paramsSessionId(obj)
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        if (!bodySid.isEmpty()) {
            return (bodySid, WebMCPController.SID_SOURCE_BODY)
        }
        // 标准 MCP 会话头。http_lib 的 header() 大小写敏感（DeserializeUserMiddleware
        // 对 Authorization / authorization 各试一次即为证），故两种写法都试。
        if (let Some(h) <- req.header("Mcp-Session-Id")) {
            if (!h.isEmpty()) {
                return (h, WebMCPController.SID_SOURCE_HEADER)
            }
        }
        if (let Some(h) <- req.header("mcp-session-id")) {
            if (!h.isEmpty()) {
                return (h, WebMCPController.SID_SOURCE_HEADER)
            }
        }
        if (!paramsSid.isEmpty()) {
            return (paramsSid, WebMCPController.SID_SOURCE_PARAMS)
        }
        if (let Some(s) <- req.queryParam("sessionId")) {
            if (!s.isEmpty()) {
                return (s, WebMCPController.SID_SOURCE_QUERY)
            }
        }
        // 身份派生兜底：同一用户的不同请求最坏共享一个槽，但**绝不跨用户**。
        let userKey = deriveUserKey(req)
        if (!userKey.isEmpty()) {
            return (userKey, WebMCPController.SID_SOURCE_IDENTITY)
        }
        // 未认证兜底：全局固定键。跨用户风险仍在，故必须打 WARN 且受严格模式约束。
        return ("webmcp-default", WebMCPController.SID_SOURCE_FALLBACK)
    }

    /**
     * 会话隔离键解析 + 兜底可观测性（v1.9 / T-G1 / T-G4）。
     *
     * 返回：(会话键, 客户端是否未提供 sid)
     * - 落到 identity / fallback 即视为「客户端未提供 sid」，打 WARN，
     *   输出 sidSource 与脱敏 userIdHash，**不打印 token / 原始 userId**。
     */
    private func resolveSessionKey(body: String, req: HttpRequest): (String, Bool) {
        let (key, source) = deriveSessionKeyDetailed(body, req)
        let missing = (source == WebMCPController.SID_SOURCE_IDENTITY || source == WebMCPController.SID_SOURCE_FALLBACK)
        if (missing) {
            let userKey = deriveUserKey(req)
            LogUtils.warn("[WebMCPController] 会话隔离键缺失，已兜底: sidSource=${source}, userIdHash=${maskIdentifier(userKey)}, strict=${isStrictSessionEnabled()}")
        }
        (key, missing)
    }

    /**
     * 严格模式下缺 sid 的统一响应（400 / MISSING_SESSION_ID）。
     */
    private func sendMissingSessionId(res: HttpResponse): Unit {
        res.status(400)
           .header("Content-Type", "application/json")
           .send("{\"error\":\"MISSING_SESSION_ID\",\"message\":\"sessionId is required: body.sessionId / Mcp-Session-Id header / params.sessionId / query.sessionId\"}")
    }

    private func jsonStringValue(v: ?JsonValue): String {
        if (let Some(value) <- v) {
            if (value is JsonString) {
                return value.asString().getValue()
            }
        }
        return ""
    }

    /**
     * v1.4：从验签后的 req.locals["userId"] 派生 protocol 实例键（`u:{userId}`）。
     * 直读 locals，不走 query/header 降级——客户端自报的 userId 不得污染实例归属。
     * 无已认证用户时返回空串，交由上层鉴权拦截。
     */
    private func deriveUserKey(req: HttpRequest): String {
        if (let Some(u) <- req.getLocals("userId")) {
            if (let Some(userId) <- (u as String)) {
                if (!userId.isEmpty()) {
                    return "u:" + userId
                }
            }
        }
        return ""
    }

    /**
     * 从 HttpRequest 中提取用户 ID
     * 优先级：鉴权中间件解析的登录用户 > 查询参数 userId > 请求头 X-User-Id > 空字符串
     *
     * 修复说明（2026-09-21）：此前只认查询参数与自定义头，从不读取
     * DeserializeUserMiddleware 校验 JWT 后写入 req.locals["userId"] 的登录用户，
     * 导致 WebMCP 聊天即使携带合法 token，_userId 仍为空串；叠加"未登录拦截"后
     * 表现为"用户已登录却被提示请先登录"。
     * 登录用户被放在最高优先级：客户端自报的 userId 不得覆盖已认证身份，避免冒用。
     */
    private func _extractUserId(req: HttpRequest): String {
        // 1. 鉴权中间件（DeserializeUserMiddleware）解析出的登录用户——唯一可信来源
        if (let Some(u) <- req.getLocals("userId")) {
            if (let Some(userId) <- (u as String)) {
                if (!userId.isEmpty()) {
                    return userId
                }
            }
        }
        // 2. 查询参数
        let queryOpt = req.queryParam("userId")
        if (queryOpt.isSome()) {
            let userId = queryOpt.getOrThrow()
            if (!userId.isEmpty()) {
                return userId
            }
        }
        // 3. 请求头
        let headerOpt = req.header("X-User-Id")
        if (headerOpt.isSome()) {
            return headerOpt.getOrThrow()
        }
        // 4. 默认空字符串
        return ""
    }

    /**
     * 从 http_lib HttpRequest 中提取用户 ID
     * 通过请求头获取用户 ID（用于菜单数据查询）
     * 实际用户 ID 也可通过 WebSocket 消息传递
     */
    private func _extractUserIdFromRequest(req: LibHttpRequest): String {
        match (req.headers.get("x-user-id")) {
            case Some(userId) => userId
            case None => ""
        }
    }

    /**
     * 启动超时清理定时任务
     * 每 5 分钟清理一次 PendingToolCallManager 中的超时条目
     * 防止长时间等待的工具调用占用内存
     */
    private func startCleanupTask(): Unit {
        spawn {
            LogUtils.info("[WebMCPController] Cleanup task started, running every 5 minutes")
            while (true) {
                try {
                    // 睡眠 5 分钟
                    sleep(Duration.minute * 5)
                    // 清理超时条目
                    _pendingToolCallManager.cleanupTimedOut()
                } catch (e: Exception) {
                    LogUtils.error("[WebMCPController] Cleanup task error: ${e.message}")
                }
            }
        }
    }
}
