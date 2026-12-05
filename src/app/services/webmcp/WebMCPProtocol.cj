/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.app.services.webmcp

import magic.log.LogUtils
import magic.config.Config
import magic.core.skill.{Skill, SkillManager}
import magic.skill.parallel.SkillAutoInjector
import magic.core.model.{ChatModel, ChatRequest}
import magic.model.ModelManager
// 图片投递策略需要读通道申报的能力位（llm_channel.capabilities），真相在注册表而非前端。
import magic.model.channel.{ChannelRegistry, ChannelService}
import magic.core.message.{Message, MessageRole, Conversation}
import magic.skill.SkillAwareAgent
import magic.agent_executor.react.ReactExecutor
import magic.core.agent.{AgentRequest, AgentResponse, AgentCancelException, Attachment, AttachmentSummary}
import magic.plugin.multimodal.ParseDispatcher
import magic.plugin.multimodal.ParserRegistry
import magic.plugin.multimodal.AttachmentMeta
import magic.plugin.multimodal.{AttachmentParsed, AttachmentParsedEventBus}
import magic.plugin.multimodal.builtin.registerAllBuiltinParsers
import magic.core.agent.AgentDefinition
import magic.agent.memory.tiered.TieredMemory
import magic.interaction.EventHandlerManager
import magic.app.services.bridge.{AgentRuntimeBridge, CheckpointManager, WebSocketSessionManager, SSEEventBridge, MainAgentPromptResolver}
import magic.app.models.uctoo.AgentsPO
import magic.app.services.uctoo.AgentsService
import magic.tool.webmcp.{SSEConnectionManager, PendingToolCallManager, FrontendToolRegistry, FrontendToolDefinition, WebMCPToolContext, WebMCPToolHelper}
import magic.core.tool.{Tool, ToolParameter}
import magic.jsonable.TypeSchema
import f_util.UUID
import stdx.encoding.json.{JsonValue, JsonObject, JsonArray, JsonString, JsonInt, JsonFloat, JsonBool, JsonNull}
import std.core.StringBuilder
import std.collection.{HashMap, ArrayList}

import std.sync.AtomicBool

// Ch9：长程任务意图路由依赖
import magic.app.services.lrt.LongTaskApiService
import magic.core.AgentSessionContext
import std.env.getVariable
import magic.app.tools.LrtToolFactory

/**
 * 长程任务触发前缀（Ch9 意图路由）
 *
 * 模块级常量而非类字段：这些前缀是**协议约定**，不随实例变化。
 * 放在类里会成为每个 WebMCPProtocol 实例的一份拷贝。
 *
 * 含中英文冒号两种写法（`: ` 与 `：`），以及 `/lrt` 简写。
 * 顺序无关（都是 startsWith 判定），但保持"人类写法在前"便于阅读。
 */
let LRT_TRIGGER_PREFIXES: Array<String> = ["长程任务:", "长程任务：", "/lrt"]

/**
 * 前端登录页路径（web 项目上下文）。
 *
 * web-admin 的 VITE_CONTEXT=/vue-pro/、登录路由为 /login，故完整路径为 /vue-pro/login。
 * 与项目既有 FRONTEND_URL 约定拼接（见 CORSMiddleware），不新增配置项：
 *   dev  → http://localhost:3031/vue-pro/login
 *   prod → https://<部署域名>/vue-pro/login
 */
let FRONTEND_LOGIN_PATH: String = "/vue-pro/login"

/**
 * WebMCP 协议处理器
 * 实现 Model Context Protocol 核心协议处理逻辑
 * 参考: https://docs.opentiny.design/next-sdk/guide/mcp-host.html
 */
public class WebMCPProtocol {
    private var _skillManager: ?SkillManager
    private var _chatModel: ?ChatModel
    private var _agent: ?SkillAwareAgent
    private var _agentId: String = ""  // 存储 Agent 的真正 UUID（从数据库加载）
    private var _sessionId: String = ""
    private var _clientId: String = ""

    // WebMCP 工具链路基础设施（由 WebMCPController 注入）
    private var _sseConnectionManager: ?SSEConnectionManager = None
    private var _pendingToolCallManager: ?PendingToolCallManager = None
    private var _frontendToolRegistry: ?FrontendToolRegistry = None
    private var _menuDataProvider: ?MenuDataProvider = None
    // 当前用户 ID（由 setSessionInfo 设置，供 MenuDataProvider 查询用户菜单）
    private var _userId: String = ""
    // 是否要求登录后才可聊天：仅 web 聊天路径（3 参构造）为 true。
    // MCP/AIP 互联路径（2 参构造）的 userId 本来就为空，属正常身份，不能拦截。
    private var _loginRequired: Bool = false
    // 会话上下文（共享实例）：构造 agent 时注入同一引用，setSessionInfo 更新其字段，
    // 使长程任务等工具在每次请求都能拿到真实 userId / sessionId / agentId。
    private var _sessionContext: AgentSessionContext = AgentSessionContext(userId: "", sessionId: "", agentId: "")
    private var _skillAutoInjector: ?SkillAutoInjector = None

    /** 内置参考解析器仅注册一次（注册表自身幂等，这里仅为避免每条消息重复打日志）。 */
    private static var _parsersReady: Bool = false

    /**
     * 构造函数，接受可空类型的 SkillManager 和 ChatModel
     */
    public init(skillManager: ?SkillManager, chatModel: ?ChatModel) {
        this._skillManager = skillManager
        this._chatModel = chatModel
        
        if (skillManager.isSome() && chatModel.isSome()) {
            // 步数预算走独立的聊天档（Config.chatReactSteps，默认 600，env CHAT_REACT_STEPS）：
            // 聊天是主入口，探索型请求（读文件 + 探查 + 写产物）用普通档 30 步必撞顶；
            // 自主推进大型软件工程 spec 时 60 步也不够（见 Config.chatReactSteps 注释）。
            let executor = ReactExecutor(loop: Config.chatReactSteps)
            
            // 从数据库查询 MAIN agent
            let agentsService = AgentsService()
            let (agentList, _) = agentsService.getListWithFilter(1, 1, "", "{\"agent_type\":{\"equals\":\"MAIN\"}}")
            var agentId = "webmcp-skill-assistant"
            var agentName = "WebMCP Skill Assistant"
            
            if (agentList.size > 0) {
                let dbAgent = agentList[0]
                agentId = dbAgent.id
                agentName = dbAgent.name
                LogUtils.info("WebMCPProtocol: loaded MAIN agent from DB: ${agentName}, UUID=${agentId}")
            }
            
            this._agentId = agentId
            let memory = TieredMemory(agentId: agentId)
            // 注意：本 2 参构造仅由 McpController（agent 互联、空 userId）使用，
            // 不注入 lrtToolFactory —— 互联路径不应提交长程任务（避免空 userId 产生孤儿任务）。
            // 长程任务工具仅由 3 参构造（WebMCPController web 聊天路径）注入。
            this._agent = Some(SkillAwareAgent(
                skillManager: skillManager.getOrThrow(),
                sessionContext: this._sessionContext,
                model: chatModel.getOrThrow(),
                executor: executor,
                name: agentName,
                description: "An intelligent assistant that can use skills to help users through WebMCP protocol",
                memory: Some(memory),
                eventHandlerManager: None // v22修复：不再传 global，避免 agent_op 三层分发中 agent 层与 global 层重复触发（reasoning 推送两次）
            ))
        } else {
            this._agent = None
        }
    }

    public init(skillManager: ?SkillManager, chatModel: ?ChatModel, agentDef: ?AgentDefinition) {
        this._skillManager = skillManager
        this._chatModel = chatModel
        // web 聊天路径：未登录用户只给确定性提示，不调用模型。
        this._loginRequired = true
        
        if (skillManager.isSome() && chatModel.isSome()) {
            let executor = ReactExecutor(loop: Config.chatReactSteps)
            if (let Some(def) <- agentDef) {
                // 系统提示词一律来自可配置数据源：AGENTS.md（Agent 定义文件）→ agents 表 → config 表。
                // 代码内不硬编码任何策略性提示词文案，详见 MainAgentPromptResolver。
                let systemPrompt = MainAgentPromptResolver.resolve(agentDef, "WebMCPProtocol")
                let agentName = def.name
                let modelName = if (let Some(m) <- def.model) { m } else { "tokendance:mimo-v2.5" }
                let agentModel = if (modelName.contains(":")) {
                    ModelManager.createChatModel(modelName)
                } else {
                    chatModel.getOrThrow()
                }
                
                let agentsService = AgentsService()
                let (agentList, _) = agentsService.getListWithFilter(1, 1, "", "{\"name\":{\"equals\":\"${def.name}\"}}")
                if (agentList.size > 0) {
                    this._agentId = agentList[0].id
                    LogUtils.info("WebMCPProtocol: resolved agent UUID=${this._agentId} for ${def.name} from agents table (systemPrompt from AgentDefinition, length=${systemPrompt.size.toString()})")
                } else {
                    let bridge = AgentRuntimeBridge.instance
                    let createResult = bridge.createRuntimeAgent(def)
                    if (createResult.success) {
                        let runtimeIds = bridge.getAllRuntimeAgentIds()
                        for (id in runtimeIds) {
                            if (let Some(agent) <- bridge.getRuntimeAgent(id)) {
                                if (agent.name == def.name) {
                                    this._agentId = id
                                    break
                                }
                            }
                        }
                    }
                    LogUtils.info("WebMCPProtocol: agent ${def.name} not found in DB, created via AgentRuntimeBridge, UUID=${this._agentId}")
                }
                
                let memory = TieredMemory(agentId: this._agentId)
                this._agent = Some(SkillAwareAgent(
                    skillManager: skillManager.getOrThrow(),
                    sessionContext: this._sessionContext,
                    lrtToolFactory: Some(LrtToolFactory()),
                    model: agentModel,
                    executor: executor,
                    name: agentName,
                    description: def.description,
                    systemPrompt: systemPrompt,
                    memory: Some(memory),
                    eventHandlerManager: None // v22修复：不再传 global，避免 agent_op 三层分发中 agent 层与 global 层重复触发（reasoning 推送两次）
                ))
                LogUtils.info("WebMCPProtocol: created agent: name=${agentName}, UUID=${this._agentId}, systemPrompt length=${systemPrompt.size.toString()}")
            } else {
                LogUtils.warn("WebMCPProtocol: no AgentDefinition provided, querying agents table for MAIN agent")
                let agentsService = AgentsService()
                let (agentList, _) = agentsService.getListWithFilter(1, 1, "", "{\"agent_type\":{\"equals\":\"MAIN\"}}")
                var fallbackName = "WebMCP Skill Assistant"
                var fallbackPrompt = ""
                if (agentList.size > 0) {
                    let dbAgent = agentList[0]
                    fallbackName = dbAgent.name
                    this._agentId = dbAgent.id
                    LogUtils.info("WebMCPProtocol: found MAIN agent from database: ${fallbackName}, UUID=${this._agentId}")
                }
                // 同上一分支：提示词只从可配置数据源解析，代码内不写死文案。
                fallbackPrompt = MainAgentPromptResolver.resolve(None<AgentDefinition>, "WebMCPProtocol")

                
                let memory = TieredMemory(agentId: this._agentId)
                this._agent = Some(SkillAwareAgent(
                    skillManager: skillManager.getOrThrow(),
                    sessionContext: this._sessionContext,
                    lrtToolFactory: Some(LrtToolFactory()),
                    model: chatModel.getOrThrow(),
                    executor: executor,
                    name: fallbackName,
                    description: "An intelligent assistant that can use skills to help users through WebMCP protocol",
                    systemPrompt: fallbackPrompt,
                    memory: Some(memory),
                    eventHandlerManager: None // v22修复：不再传 global，避免 agent_op 三层分发中 agent 层与 global 层重复触发（reasoning 推送两次）
                ))
            }
        } else {
            this._agent = None
        }
    }

    public func setSessionInfo(sessionId: String, clientId: String, userId: String): Unit {
        this._sessionId = sessionId
        this._clientId = clientId
        this._userId = userId
        // 同步刷新共享会话上下文：构造 agent 时 userId 尚为空，此处才是最新的真实用户信息。
        // agent 与长程任务工具持有同一引用，更新后双方都能看到正确 userId / sessionId / agentId。
        this._sessionContext.update(userId: _userId, sessionId: _sessionId, agentId: this._agentId)
    }

    public func setSkillAutoInjector(injector: SkillAutoInjector): Unit {
        this._skillAutoInjector = Some(injector)
        LogUtils.info("[WebMCPProtocol] SkillAutoInjector injected")
    }

    /// 返回当前会话已解析的 agent id（构造期已从 agents 表解析并写入 _agentId）。
    /// WebMCPController 据此触发 agent 本地自动登录。
    public func getAgentId(): String {
        this._agentId
    }

    /**
     * 注入 WebMCP 工具链路基础设施
     * @param sseManager SSE 连接管理器
     * @param pendingManager 待处理工具调用管理器
     * @param frontendToolRegistry 前端工具注册表
     */
    public func setInfrastructure(sseManager: SSEConnectionManager, pendingManager: PendingToolCallManager, frontendToolRegistry: FrontendToolRegistry): Unit {
        this._sseConnectionManager = sseManager
        this._pendingToolCallManager = pendingManager
        this._frontendToolRegistry = frontendToolRegistry
    }

    /**
     * 注入菜单数据提供者
     * @param provider 菜单数据提供者
     */
    public func setMenuDataProvider(provider: MenuDataProvider): Unit {
        this._menuDataProvider = provider
    }

    /**
     * 将用户菜单数据注入 Agent system prompt
     *
     * 基于 MenuDataProvider 查询当前用户的菜单树，扁平化为页面路径列表，
     * 格式化为菜单信息字符串后追加到 Agent 的 system prompt 中。
     * 这样大模型就能知道用户有权限访问的页面列表，从而引导用户通过前端工具操作页面。
     * 应在 setSessionInfo 和 setMenuDataProvider 之后调用。
     */
    public func injectMenuContextToAgent(): Unit {
        // 检查依赖是否就绪
        // v5 实测修复：menuDataProvider/userId 未设置是配置缺失而非 bug，降级为 DEBUG 避免每次请求 WARN 噪声（日志 18 处）
        if (_menuDataProvider.isNone() || _userId.isEmpty()) {
            LogUtils.debug("[WebMCPProtocol] Cannot inject menu context: menuDataProvider or userId not set (optional, skipped)")
            return
        }
        if (_agent.isNone()) {
            LogUtils.debug("[WebMCPProtocol] Cannot inject menu context: agent not available (optional, skipped)")
            return
        }

        let menuProvider = _menuDataProvider.getOrThrow()
        let agent = _agent.getOrThrow()

        // 查询用户菜单树并扁平化
        let menuTree = menuProvider.getUserMenuTree(_userId)
        let flatItems = menuProvider.flattenMenuPaths(menuTree)

        if (flatItems.size == 0) {
            LogUtils.info("[WebMCPProtocol] No menu items for userId=${_userId}, system prompt unchanged")
            return
        }

        // 格式化菜单信息字符串
        let menuInfoBuilder = StringBuilder()
        menuInfoBuilder.append("\n\n## 用户可访问的页面菜单列表\n")
        menuInfoBuilder.append("以下是当前用户有权限访问的页面菜单。当用户需要操作某个页面时，")
        menuInfoBuilder.append("你可以引导用户通过前端注册的工具来操作这些页面。\n\n")
        for (item in flatItems) {
            if (item.path.isEmpty()) {
                menuInfoBuilder.append("- ${item.title}\n")
            } else {
                menuInfoBuilder.append("- ${item.title} (路由: ${item.path})\n")
            }
        }
        let menuInfo = menuInfoBuilder.toString()

        // 将菜单信息追加到 agent 的 system prompt
        let currentPrompt = agent.systemPrompt
        // 避免重复注入：检查是否已包含菜单标记
        if (!currentPrompt.contains("## 用户可访问的页面菜单列表")) {
            agent.systemPrompt = currentPrompt + menuInfo
            LogUtils.info("[WebMCPProtocol] Menu context injected into system prompt: ${flatItems.size.toString()} menu items")
        } else {
            // 已注入过，替换旧内容
            let marker = "## 用户可访问的页面菜单列表"
            let markerIdxOpt = currentPrompt.indexOf(marker)
            if (let Some(markerIdx) <- markerIdxOpt) {
                // 使用切片获取 marker 之前的内容
                let beforeMarker = currentPrompt[0..markerIdx]
                // 去除之前的换行
                var trimmed = beforeMarker
                while (trimmed.endsWith("\n") || trimmed.endsWith(" ")) {
                    let trimLen = trimmed.size
                    trimmed = trimmed[0..trimLen - 1]
                }
                agent.systemPrompt = trimmed + menuInfo
                LogUtils.info("[WebMCPProtocol] Menu context updated in system prompt: ${flatItems.size.toString()} menu items")
            } else {
                agent.systemPrompt = currentPrompt + menuInfo
                LogUtils.info("[WebMCPProtocol] Menu context injected into system prompt: ${flatItems.size.toString()} menu items")
            }
        }
    }

    /**
     * 处理客户端发送的消息
     */
    public func handleMessage(message: String): String {
        LogUtils.debug("WebMCP received message: ${message}")
        
        let jsonValue = JsonValue.fromStr(message)
        
        if (jsonValue is JsonObject) {
            return handleRequest(jsonValue.asObject())
        } else if (jsonValue is JsonArray) {
            let arr = jsonValue.asArray()
            let size = arr.size()
            if (size == 1) {
                let item = arr.get(0)
                if (item.isSome() && item.getOrThrow() is JsonObject) {
                    return handleRequest(item.getOrThrow().asObject())
                }
            }
            let results = ArrayList<String>()
            var i = 0
            while (i < size) {
                let item = arr.get(i)
                if (item.isSome() && item.getOrThrow() is JsonObject) {
                    results.add(handleRequest(item.getOrThrow().asObject()))
                } else {
                    results.add(createErrorResponse("Invalid item in batch request"))
                }
                i++
            }
            let sb = StringBuilder()
            sb.append("[")
            var j = 0
            while (j < results.size) {
                if (j > 0) { sb.append(",") }
                sb.append(results[j])
                j++
            }
            sb.append("]")
            return sb.toString()
        } else {
            LogUtils.error("Invalid JSON message format")
            return createErrorResponse("Invalid JSON message format")
        }
    }

    private func handleRequest(obj: JsonObject): String {
        let method = obj.get("method")
        
        if (method.isNone()) {
            return createErrorResponse("Missing or invalid 'method' field")
        }
        
        let methodValue = method.getOrThrow()
        
        if (!(methodValue is JsonString)) {
            return createErrorResponse("Invalid 'method' field type")
        }
        
        let methodStr = methodValue.asString().getValue()
        return handleMethod(methodStr, obj)
    }

    private func handleMethod(method: String, obj: JsonObject): String {
        LogUtils.debug("WebMCP handling method: ${method}")
        
        if (method == "initialize") {
            return handleInitialize(obj)
        } else if (method == "getTools" || method == "listTools" || method == "tools/list") {
            // 支持 MCP 协议标准方法名 listTools、tools/list 和向后兼容的 getTools
            return handleGetTools(obj)
        } else if (method == "invokeTool" || method == "tools/invoke" || method == "tools/call") {
            // 支持 MCP 协议标准方法名 tools/call 和向后兼容的 invokeTool、tools/invoke
            return handleInvokeTool(obj)
        } else if (method == "tools/register") {
            // WebMCP 扩展：前端注册工具到 Agent
            return handleToolsRegister(obj)
        } else if (method == "tools/unregister") {
            // WebMCP 扩展：前端注销工具
            return handleToolsUnregister(obj)
        } else if (method == "sendMessage") {
            return handleSendMessage(obj)
        } else if (method == "listSessions") {
            return handleListSessions(obj)
        } else if (method == "closeSession") {
            return handleCloseSession(obj)
        } else if (method == "completion/complete") {
            return handleCompletionComplete(obj)
        } else if (method == "skills/get_content") {
            return handleSkillsGetContent(obj)
        } else if (method == "notifications/cancelled" || method == "notifications/progress" || method == "notifications/message" || method == "notifications/initialized") {
            // MCP 协议通知方法，不需要返回响应
            // notifications/cancelled: 取消请求通知
            // notifications/progress: 进度通知  
            // notifications/message: 消息通知
            // notifications/initialized: 初始化完成通知
            LogUtils.info("WebMCP received notification: ${method}")
            return handleNotification(method, obj)
        } else {
            return createErrorResponse("Unknown method: ${method}")
        }
    }

    /**
     * 处理 MCP 通知方法
     * 通知方法通常不需要返回响应，但如果请求有 id，需要返回有效的 JSON-RPC 响应
     */
    private func handleNotification(method: String, obj: JsonObject): String {
        let requestId = obj.get("id")
        
        // 处理取消通知
        if (method == "notifications/cancelled") {
            if (!_sessionId.isEmpty()) {
                WebSocketSessionManager.instance.cancelAgent(_sessionId)
                LogUtils.info("WebMCP cancel notification processed for session: ${_sessionId}")
            }
        }
        
        // 如果有 requestId，说明是一个带响应的请求，返回成功响应
        if (requestId.isSome()) {
            let result = JsonObject()
            result.put("success", JsonBool(true))
            result.put("message", JsonString("Notification received"))
            return createSuccessResponse(result, requestId)
        }
        
        // 真正的通知（无 id），返回空字符串表示不需要响应
        // 注意：JSON-RPC 规范中，通知不应返回响应
        return ""
    }

    /**
     * 处理初始化请求
     */
    private func handleInitialize(obj: JsonObject): String {
        let requestId = obj.get("id")
        
        var clientId = ""
        
        // 尝试从顶层获取 clientId
        let cidOpt = obj.get("clientId")
        if (cidOpt.isSome()) {
            let cidJson = cidOpt.getOrThrow()
            if (cidJson is JsonString) {
                clientId = cidJson.asString().getValue()
            }
        }
        
        // 如果顶层没有，从 params 中获取
        if (clientId.isEmpty()) {
            let params = obj.get("params")
            if (params.isSome()) {
                let paramsVal = params.getOrThrow()
                if (paramsVal is JsonObject) {
                    let p = paramsVal.asObject()
                    let cidOpt2 = p.get("clientId")
                    if (cidOpt2.isSome()) {
                        let cidJson = cidOpt2.getOrThrow()
                        if (cidJson is JsonString) {
                            clientId = cidJson.asString().getValue()
                        }
                    }
                }
            }
        }
        
        this._clientId = clientId
        
        LogUtils.info("WebMCP session initialized for client: ${clientId}")
        
        // 构建 tools 能力对象（符合 MCP 协议标准格式）
        let toolsCapabilities = JsonObject()
        toolsCapabilities.put("list", JsonBool(true))
        toolsCapabilities.put("invoke", JsonBool(true))
        
        // 构建 capabilities 对象
        let capabilities = JsonObject()
        capabilities.put("tools", toolsCapabilities)
        capabilities.put("streaming", JsonBool(true))
        capabilities.put("sessionPersistence", JsonBool(true))
        
        // 构建 serverInfo 对象
        let serverInfo = JsonObject()
        serverInfo.put("name", JsonString("WebMCP Server"))
        serverInfo.put("version", JsonString("1.0.0"))
        
        // 构建结果对象（符合 MCP 协议标准）
        let result = JsonObject()
        result.put("sessionId", JsonString(_sessionId))
        result.put("protocolVersion", JsonString("2025-11-25"))
        result.put("capabilities", capabilities)
        result.put("serverInfo", serverInfo)
        
        // 使用 JSON-RPC 格式包装结果（符合 WebMCP SDK 期望）
        return createSuccessResponse(result, requestId)
    }
    
    /**
     * 获取所有工具（供外部调用）
     */
    public func getTools(): JsonArray {
        let toolArray = JsonArray()
        
        // 添加后端技能作为工具
        if (let Some(sm) <- _skillManager) {
            let skills = sm.availableSkills
            for (key in skills.keys()) {
                if (let Some(skill) <- skills.get(key)) {
                    if (sm.isSkillEnabled(key)) {
                        toolArray.add(skillToJson(skill))
                    }
                }
            }
        }
        
        return toolArray
    }
    
    /**
     * 将 Tool 转换为 MCP 协议格式的 JSON
     * @param tool 工具实例
     * @return MCP 格式的工具 JSON 对象
     */
    private func toolToJson(tool: Tool): JsonObject {
        let toolJo = JsonObject()
        toolJo.put("name", JsonString(tool.name))
        toolJo.put("description", JsonString(tool.description))
        
        // 构建 inputSchema
        let inputSchema = JsonObject()
        inputSchema.put("type", JsonString("object"))
        
        let properties = JsonObject()
        let required = ArrayList<JsonValue>()
        
        for (param in tool.parameters) {
            let paramJo = param.typeSchema.toJsonValue().asObject()
            if (!param.description.isEmpty()) {
                paramJo.put("description", JsonString(param.description))
            }
            properties.put(param.name, paramJo)
            required.add(JsonString(param.name))
        }
        
        if (!tool.parameters.isEmpty()) {
            inputSchema.put("properties", properties)
            inputSchema.put("required", JsonArray(required))
        }
        
        toolJo.put("inputSchema", inputSchema)
        return toolJo
    }
    
    /**
     * 处理获取工具列表请求
     */
    private func handleGetTools(obj: JsonObject): String {
        let requestId = obj.get("id")
        
        let toolArray = JsonArray()
        let addedToolNames = HashMap<String, Bool>()
        
        // 1. 添加后端技能作为工具
        if (let Some(sm) <- _skillManager) {
            let skills = sm.availableSkills
            let keys = skills.keys()
            for (key in keys) {
                if (let Some(skill) <- skills.get(key)) {
                    // 只返回启用的技能
                    if (sm.isSkillEnabled(key)) {
                        let toolJson = skillToJson(skill)
                        toolArray.add(toolJson)
                        addedToolNames.add(skill.name, true)
                    }
                }
            }
        }
        
        // 2. 添加内置工具（从 agent.toolManager）
        if (let Some(agent) <- _agent) {
            let builtinTools = agent.toolManager.tools
            for (tool in builtinTools) {
                if (!addedToolNames.contains(tool.name)) {
                    let toolJson = toolToJson(tool)
                    toolArray.add(toolJson)
                    addedToolNames.add(tool.name, true)
                    LogUtils.debug("[WebMCPProtocol] Added builtin tool: ${tool.name}")
                }
            }
        }
        
        // 3. 添加前端注册的工具（从 _frontendToolRegistry）
        if (let Some(registry) <- _frontendToolRegistry) {
            let frontendTools = registry.getAllTools()
            for (frontendTool in frontendTools) {
                if (!addedToolNames.contains(frontendTool.name)) {
                    let toolJson = JsonObject()
                    toolJson.put("name", JsonString(frontendTool.name))
                    toolJson.put("description", JsonString(frontendTool.description))
                    toolJson.put("inputSchema", frontendTool.inputSchema)
                    toolArray.add(toolJson)
                    addedToolNames.add(frontendTool.name, true)
                    LogUtils.debug("[WebMCPProtocol] Added frontend tool: ${frontendTool.name}")
                }
            }
        }
        
        LogUtils.info("[WebMCPProtocol] tools/list returning ${toolArray.size().toString()} tools")
        
        let result = JsonObject()
        result.put("tools", toolArray)
        
        return createSuccessResponse(result, requestId)
    }

    /**
     * 处理工具调用请求
     * 支持：后端技能、内置工具、前端注册工具
     */
    private func handleInvokeTool(obj: JsonObject): String {
        let requestId = obj.get("id")
        let params = obj.get("params")
        
        if (params.isNone()) {
            return createErrorResponse("Missing 'params' field", requestId)
        }
        
        let paramsVal = params.getOrThrow()
        if (!(paramsVal is JsonObject)) {
            return createErrorResponse("Invalid 'params' field type", requestId)
        }

        let paramsObj = paramsVal.asObject()

        // 兼容两种参数格式：
        // 1. WebMCP 扩展格式：toolName + args
        // 2. MCP 协议标准格式：name + arguments
        var toolNameStr = ""
        let toolNameOpt = paramsObj.get("toolName")
        let nameOpt = paramsObj.get("name")

        if (toolNameOpt.isSome()) {
            let toolNameVal = toolNameOpt.getOrThrow()
            if (toolNameVal is JsonString) {
                toolNameStr = toolNameVal.asString().getValue()
            }
        }

        // 如果 toolName 为空，尝试从 name 字段获取（MCP 标准格式）
        if (toolNameStr.isEmpty() && nameOpt.isSome()) {
            let nameVal = nameOpt.getOrThrow()
            if (nameVal is JsonString) {
                toolNameStr = nameVal.asString().getValue()
            }
        }

        if (toolNameStr.isEmpty()) {
            return createErrorResponse("Missing 'toolName' or 'name' field", requestId)
        }

        // 准备参数：优先使用 args，其次使用 arguments（MCP 标准格式）
        let argsMap = HashMap<String, JsonValue>()
        let argsOpt = paramsObj.get("args")
        let argumentsOpt = paramsObj.get("arguments")

        let argsSourceOpt = if (argsOpt.isSome()) {
            argsOpt
        } else {
            argumentsOpt
        }

        if (argsSourceOpt.isSome()) {
            let argsVal = argsSourceOpt.getOrThrow()
            if (argsVal is JsonObject) {
                let argsObj = argsVal.asObject()
                for ((key, value) in argsObj.getFields()) {
                    argsMap.add(key, value)
                }
            }
        }
        
        // 1. 首先查找后端技能
        if (let Some(sm) <- _skillManager) {
            let skillOpt = sm.getSkill(toolNameStr)
            
            if (skillOpt.isSome() && sm.isSkillEnabled(toolNameStr)) {
                LogUtils.info("WebMCP invoking skill: ${toolNameStr} with args: ${argsMap}")
                
                let result = try {
                    let skill = skillOpt.getOrThrow()
                    let skillResult = skill.execute(argsMap)
                    LogUtils.debug("Skill call result: ${skillResult}")
                    
                    // 返回符合 MCP 协议标准格式的响应
                    let content = JsonArray()
                    let textBlock = JsonObject()
                    textBlock.put("type", JsonString("text"))
                    textBlock.put("text", JsonString(skillResult))
                    content.add(textBlock)
                    
                    let resultObj = JsonObject()
                    resultObj.put("content", content)
                    resultObj.put("isError", JsonBool(false))
                    resultObj
                } catch (e: Exception) {
                    LogUtils.error("Skill call error: ${e.message}")
                    
                    // 返回符合 MCP 协议标准格式的错误响应
                    let content = JsonArray()
                    let textBlock = JsonObject()
                    textBlock.put("type", JsonString("text"))
                    textBlock.put("text", JsonString(e.message))
                    content.add(textBlock)
                    
                    let resultObj = JsonObject()
                    resultObj.put("content", content)
                    resultObj.put("isError", JsonBool(true))
                    resultObj
                }
                
                return createSuccessResponse(result, requestId)
            }
        }
        
        // 2. 查找内置工具（从 agent.toolManager）
        if (let Some(agent) <- _agent) {
            let toolOpt = agent.toolManager.findTool(toolNameStr)
            
            if (toolOpt.isSome()) {
                let tool = toolOpt.getOrThrow()
                LogUtils.info("WebMCP invoking builtin tool: ${toolNameStr} with args: ${argsMap}")
                
                let result = try {
                    let toolResponse = tool.invoke(argsMap)
                    LogUtils.debug("Builtin tool call result: ${toolResponse.content}")
                    
                    // 返回符合 MCP 协议标准格式的响应
                    let content = JsonArray()
                    let textBlock = JsonObject()
                    textBlock.put("type", JsonString("text"))
                    textBlock.put("text", JsonString(toolResponse.content))
                    content.add(textBlock)
                    
                    let resultObj = JsonObject()
                    resultObj.put("content", content)
                    resultObj.put("isError", JsonBool(toolResponse.isError))
                    resultObj
                } catch (e: Exception) {
                    LogUtils.error("Builtin tool call error: ${e.message}")
                    
                    // 返回符合 MCP 协议标准格式的错误响应
                    let content = JsonArray()
                    let textBlock = JsonObject()
                    textBlock.put("type", JsonString("text"))
                    textBlock.put("text", JsonString(e.message))
                    content.add(textBlock)
                    
                    let resultObj = JsonObject()
                    resultObj.put("content", content)
                    resultObj.put("isError", JsonBool(true))
                    resultObj
                }
                
                return createSuccessResponse(result, requestId)
            }
        }
        
        // 3. 查找前端注册的工具（从 _frontendToolRegistry）
        if (let Some(registry) <- _frontendToolRegistry) {
            let frontendTools = registry.getAllTools()
            for (frontendTool in frontendTools) {
                if (frontendTool.name == toolNameStr) {
                    LogUtils.info("WebMCP invoking frontend tool: ${toolNameStr} with args: ${argsMap}")
                    
                    // 通过 WebMCPToolHelper 执行前端工具调用
                    // 前端工具的调用需要通过 SSE 推送指令并等待结果
                    // 增加超时时间到 120 秒，支持复杂的前端操作（如数据库查询、文件上传等）
                    let result = try {
                        let toolResult = WebMCPToolHelper.executeToolCall(
                            toolNameStr,
                            argsMap,
                            120000,  // 默认 120 秒超时
                            ""
                        )
                        
                        // 返回符合 MCP 协议标准格式的响应
                        let content = JsonArray()
                        let textBlock = JsonObject()
                        textBlock.put("type", JsonString("text"))
                        textBlock.put("text", JsonString(toolResult.content))
                        content.add(textBlock)
                        
                        let resultObj = JsonObject()
                        resultObj.put("content", content)
                        resultObj.put("isError", JsonBool(toolResult.isError))
                        resultObj
                    } catch (e: Exception) {
                        LogUtils.error("Frontend tool call error: ${e.message}")
                        
                        // 返回符合 MCP 协议标准格式的错误响应
                        let content = JsonArray()
                        let textBlock = JsonObject()
                        textBlock.put("type", JsonString("text"))
                        textBlock.put("text", JsonString(e.message))
                        content.add(textBlock)
                        
                        let resultObj = JsonObject()
                        resultObj.put("content", content)
                        resultObj.put("isError", JsonBool(true))
                        resultObj
                    }
                    
                    return createSuccessResponse(result, requestId)
                }
            }
        }
        
        // 工具未找到
        LogUtils.warn("[WebMCPProtocol] Tool not found: ${toolNameStr}")
        return createErrorResponse("Tool not found: ${toolNameStr}", requestId)
    }

    /**
     * 处理发送消息请求（流式响应）
     */
    private func handleSendMessage(obj: JsonObject): String {
        let requestId = obj.get("id")
        let params = obj.get("params")
        
        if (params.isNone()) {
            return createErrorResponse("Missing 'params' field", requestId)
        }
        
        let paramsVal = params.getOrThrow()
        if (!(paramsVal is JsonObject)) {
            return createErrorResponse("Invalid 'params' field type", requestId)
        }
        
        let paramsObj = paramsVal.asObject()
        let message = paramsObj.get("message")
        
        if (message.isNone()) {
            return createErrorResponse("Missing 'message' field", requestId)
        }
        
        let messageVal = message.getOrThrow()
        if (!(messageVal is JsonString)) {
            return createErrorResponse("Invalid 'message' field type", requestId)
        }
        
        let messageStr = messageVal.asString().getValue()
        
        LogUtils.info("WebMCP sending message: ${messageStr}")
        
        // 检查是否需要流式响应
        let stream = paramsObj.get("stream")
        var isStream = true
        
        if (stream.isSome()) {
            let streamVal = stream.getOrThrow()
            if (streamVal is JsonBool) {
                isStream = streamVal.asBool().getValue()
            }
        }
        
        if (isStream) {
            // 流式响应 - 返回初始响应，后续通过事件发送
            let result = JsonObject()
            result.put("messageId", JsonString("msg_${requestId}"))
            result.put("streaming", JsonBool(true))
            result.put("status", JsonString("started"))
            return createSuccessResponse(result, requestId)
        } else {
            // 非流式响应 - WebMCP 协议不直接调用大模型，由前端 SDK 处理
            let result = JsonObject()
            result.put("messageId", JsonString("msg_${requestId}"))
            result.put("streaming", JsonBool(false))
            result.put("response", JsonString("WebMCP protocol does not support direct model calls"))
            return createSuccessResponse(result, requestId)
        }
    }

    /**
     * 处理工具注册请求（WebMCP 扩展）
     *
     * 前端通过 `tools/register` 方法注册工具到 Agent。
     * 请求格式：
     * ```json
     * {
     *   "method": "tools/register",
     *   "params": {
     *     "tools": [
     *       {
     *         "name": "tool_name",
     *         "title": "工具标题",
     *         "description": "工具描述",
     *         "inputSchema": { "type": "object", "properties": {...} },
     *         "route": "/page/route",
     *         "annotations": null
     *       }
     *     ]
     *   }
     * }
     * ```
     *
     * 处理流程：
     * 1. 解析 params.tools 数组
     * 2. 对每个工具，创建 FrontendToolDefinition 并存入 FrontendToolRegistry
     * 3. 同步调用 agent.addFrontendTool 将工具注册到 Agent ToolManager
     * 4. 返回成功响应（包含已注册的工具数量）
     */
    private func handleToolsRegister(obj: JsonObject): String {
        let requestId = obj.get("id")

        // 1. 检查基础设施是否已注入
        if (_frontendToolRegistry.isNone()) {
            LogUtils.error("[WebMCPProtocol] tools/register failed: FrontendToolRegistry not injected")
            return createErrorResponse("FrontendToolRegistry not available", requestId)
        }
        let registry = _frontendToolRegistry.getOrThrow()

        // 2. 解析 params.tools 数组
        let paramsOpt = obj.get("params")
        if (paramsOpt.isNone()) {
            return createErrorResponse("Missing 'params' field in tools/register request", requestId)
        }
        let paramsVal = paramsOpt.getOrThrow()
        if (!(paramsVal is JsonObject)) {
            return createErrorResponse("Invalid 'params' field type in tools/register request", requestId)
        }
        let paramsObj = paramsVal.asObject()

        // 兼容两种格式：
        // 1. params.tools: [...] — 批量注册（数组）
        // 2. params.tool: {...} — 单个注册（对象）
        // 3. params 直接是工具对象（无 tools/tool 包裹）
        let toolsArray = JsonArray()
        let toolsOpt = paramsObj.get("tools")
        if (toolsOpt.isSome()) {
            let toolsVal = toolsOpt.getOrThrow()
            if (toolsVal is JsonArray) {
                let arr = toolsVal.asArray()
                let arrSize = arr.size()
                var idx = 0
                while (idx < arrSize) {
                    let itemOpt = arr.get(idx)
                    if (itemOpt.isSome()) {
                        toolsArray.add(itemOpt.getOrThrow())
                    }
                    idx++
                }
            }
        }
        
        // 如果 tools 数组为空，尝试从 tool（单数）字段获取
        if (toolsArray.size() == 0) {
            let toolOpt = paramsObj.get("tool")
            if (toolOpt.isSome()) {
                let toolVal = toolOpt.getOrThrow()
                if (toolVal is JsonObject) {
                    toolsArray.add(toolVal)
                }
            }
        }
        
        // 如果仍然为空，尝试将 params 本身作为工具对象
        if (toolsArray.size() == 0) {
            // 检查 params 是否直接包含 name 字段（作为工具对象）
            if (paramsObj.get("name").isSome()) {
                toolsArray.add(paramsVal)
            }
        }
        
        if (toolsArray.size() == 0) {
            return createErrorResponse("No valid tools found in tools/register params (expected 'tools' array or 'tool' object)", requestId)
        }

        // 3. 遍历工具数组，逐个注册
        var registeredCount = 0
        let size = toolsArray.size()
        var i = 0
        while (i < size) {
            let toolItemOpt = toolsArray.get(i)
            if (toolItemOpt.isNone()) {
                i++
                continue
            }
            let toolItem = toolItemOpt.getOrThrow()
            if (!(toolItem is JsonObject)) {
                LogUtils.warn("[WebMCPProtocol] tools/register: tool[${i.toString()}] is not JsonObject, skipped")
                i++
                continue
            }
            let toolObj = toolItem.asObject()

            // 解析工具字段
            let name = _extractStringField(toolObj, "name")
            if (name.isEmpty()) {
                LogUtils.warn("[WebMCPProtocol] tools/register: tool[${i.toString()}] missing 'name', skipped")
                i++
                continue
            }
            let title = _extractStringField(toolObj, "title")
            let description = _extractStringField(toolObj, "description")
            let route = _extractStringField(toolObj, "route")

            // 解析 inputSchema（JsonObject）
            var inputSchema = JsonObject()
            let schemaOpt = toolObj.get("inputSchema")
            if (schemaOpt.isSome()) {
                let schemaVal = schemaOpt.getOrThrow()
                if (schemaVal is JsonObject) {
                    inputSchema = schemaVal.asObject()
                }
            }

            // 解析 annotations（可选 JsonObject）
            var annotations: ?JsonObject = None
            let annotationsOpt = toolObj.get("annotations")
            if (annotationsOpt.isSome()) {
                let annotationsVal = annotationsOpt.getOrThrow()
                if (annotationsVal is JsonObject) {
                    annotations = Some(annotationsVal.asObject())
                }
            }

            // 创建 FrontendToolDefinition 并存入 FrontendToolRegistry
            let toolDef = FrontendToolDefinition(
                name, title, description, inputSchema, route, annotations
            )
            registry.register(toolDef)
            LogUtils.info("[WebMCPProtocol] Registered frontend tool to registry: ${name}")

            // 同步注册到 Agent ToolManager（通过 agent.addFrontendTool）
            if (let Some(agent) <- _agent) {
                let titleOpt = if (title.isEmpty()) { None<String> } else { Some<String>(title) }
                let descOpt = if (description.isEmpty()) { None<String> } else { Some<String>(description) }
                let routeOpt = if (route.isEmpty()) { None<String> } else { Some<String>(route) }
                agent.addFrontendTool(name, titleOpt, descOpt, routeOpt, Some<JsonObject>(inputSchema))
                LogUtils.info("[WebMCPProtocol] Synced frontend tool to Agent ToolManager: ${name}")
            } else {
                LogUtils.warn("[WebMCPProtocol] Agent not available, tool '${name}' only registered to registry")
            }

            registeredCount++
            i++
        }

        // 4. 返回成功响应
        let result = JsonObject()
        result.put("registered", JsonInt(Int64(registeredCount)))
        result.put("message", JsonString("Successfully registered ${registeredCount.toString()} tool(s)"))
        LogUtils.info("[WebMCPProtocol] tools/register completed: ${registeredCount.toString()} tools registered")
        return createSuccessResponse(result, requestId)
    }

    /**
     * 处理工具注销请求（WebMCP 扩展）
     *
     * 前端通过 `tools/unregister` 方法注销工具。
     * 请求格式：
     * ```json
     * {
     *   "method": "tools/unregister",
     *   "params": {
     *     "names": ["tool_name1", "tool_name2"]
     *   }
     * }
     * ```
     */
    private func handleToolsUnregister(obj: JsonObject): String {
        let requestId = obj.get("id")

        // 解析 params.names 数组
        let paramsOpt = obj.get("params")
        if (paramsOpt.isNone()) {
            return createErrorResponse("Missing 'params' field in tools/unregister request", requestId)
        }
        let paramsVal = paramsOpt.getOrThrow()
        if (!(paramsVal is JsonObject)) {
            return createErrorResponse("Invalid 'params' field type in tools/unregister request", requestId)
        }
        let paramsObj = paramsVal.asObject()

        let namesOpt = paramsObj.get("names")
        if (namesOpt.isNone()) {
            return createErrorResponse("Missing 'names' field in tools/unregister params", requestId)
        }
        let namesVal = namesOpt.getOrThrow()
        if (!(namesVal is JsonArray)) {
            return createErrorResponse("Invalid 'names' field type in tools/unregister params", requestId)
        }
        let namesArray = namesVal.asArray()

        var unregisteredCount = 0
        let size = namesArray.size()
        var i = 0
        while (i < size) {
            let nameItemOpt = namesArray.get(i)
            if (nameItemOpt.isNone()) {
                i++
                continue
            }
            let nameItem = nameItemOpt.getOrThrow()
            if (!(nameItem is JsonString)) {
                i++
                continue
            }
            let toolName = nameItem.asString().getValue()

            // 从 FrontendToolRegistry 注销
            if (let Some(registry) <- _frontendToolRegistry) {
                registry.unregister(toolName)
            }

            // 从 Agent ToolManager 注销
            if (let Some(agent) <- _agent) {
                agent.removeFrontendTool(toolName)
            }
            LogUtils.info("[WebMCPProtocol] Unregistered frontend tool: ${toolName}")
            unregisteredCount++
            i++
        }

        let result = JsonObject()
        result.put("unregistered", JsonInt(Int64(unregisteredCount)))
        result.put("message", JsonString("Successfully unregistered ${unregisteredCount.toString()} tool(s)"))
        return createSuccessResponse(result, requestId)
    }

    /// 从 JsonObject 中提取字符串字段（缺失或类型不匹配返回空字符串）
    private func _extractStringField(obj: JsonObject, field: String): String {
        let valOpt = obj.get(field)
        if (valOpt.isNone()) {
            return ""
        }
        let val = valOpt.getOrThrow()
        if (val is JsonString) {
            return val.asString().getValue()
        }
        return ""
    }

    /**
     * 处理列出会话请求
     */
    private func handleListSessions(obj: JsonObject): String {
        let requestId = obj.get("id")
        
        let sessionObj = JsonObject()
        sessionObj.put("sessionId", JsonString(_sessionId))
        sessionObj.put("clientId", JsonString(_clientId))
        sessionObj.put("status", JsonString("active"))
        
        let sessions = JsonArray()
        sessions.add(sessionObj)
        
        let result = JsonObject()
        result.put("sessions", sessions)
        
        return createSuccessResponse(result, requestId)
    }

    /**
     * 处理关闭会话请求
     */
    private func handleCloseSession(obj: JsonObject): String {
        let requestId = obj.get("id")
        
        LogUtils.info("WebMCP session closed: ${_sessionId}")
        
        let result = JsonObject()
        result.put("success", JsonBool(true))
        result.put("message", JsonString("Session closed successfully"))
        
        return createSuccessResponse(result, requestId)
    }

    /**
     * 处理 completion/complete 请求
     * MCP 协议标准方法，用于完成对话并返回最终响应
     */
    /**
     * T036 / REQ-DMC-021：解析「聊天请求级」通道指定。
     *
     * 用户端聊天框切换器（design.md §9.1）把用户选中的通道随**每条请求**显式带来：
     *   params.model = "<channel>:<modelId>"
     * 优先级：请求级指定 > Agent `def.model` > 全局默认通道。
     *
     * 严格语义（V6）：必须是 `provider:model` 形式；不带 ":" 视为非法并忽略，**不猜通道**。
     * 无状态：只在本次请求生效，服务端不建会话态；进行中流式会话按 drain 语义不受影响（V4）。
     * 解析失败只降级、不报错：沿用原通道继续聊天，不让「切换器选错通道」把会话打挂。
     */
    private func resolveRequestChatModel(spec: String): Option<ChatModel> {
        if (spec.isEmpty()) {
            return None<ChatModel>
        }
        if (!spec.contains(":")) {
            LogUtils.warn("WebMCP 请求级 model 已忽略（非 provider:model 语义，不猜通道）：${spec}")
            return None<ChatModel>
        }
        try {
            let m = ModelManager.createChatModel(spec)
            LogUtils.info("WebMCP 请求级通道生效：${spec}")
            return Some(m)
        } catch (e: Exception) {
            // P1：请求级通道解析失败是可恢复降级（沿用默认通道继续聊天），按设计注释
            // "解析失败只降级、不报错"，降级为 WARN，避免把可恢复回退刷成 ERROR 噪音。
            LogUtils.warn("WebMCP 请求级通道解析失败，沿用默认通道：${spec}，原因：${e.message}")
            return None<ChatModel>
        }
    }

    /**
     * 图片投递策略：通道申报了原生视觉就直传，没申报就转交附件解析链（2026-10-16）。
     *
     * 【为什么必须分流，而不是"要么直传要么丢弃"】
     * 聊天框的上传入口已恒显（见前端 useMultimodal 的裁决），即"用户能不能传图"不由模型
     * 原生能力决定；但**怎么把图交给模型**必须尊重能力位 —— 把 image_url 硬塞给不支持视觉
     * 的网关，换来的不是"看不懂"，而是整个请求 400。另一头同样不能接受的是历史上那种
     * 「静默丢弃」：用户以为传了，模型其实没收到，还一本正经地胡编。
     *
     * 因此两条路径：
     *  - 申报了视觉（`capabilities` 含 `vision`，历史 seed 别名 `image`）→ 进 `AgentRequest.images`，
     *    以 OpenAI `image_url` 块直传，与既有行为完全一致；
     *  - 未申报 → 把每张图包成 `Attachment`，走既有 `<uploaded_files>` 解析链
     *    （ParserRegistry 可挂第三方图片理解技能/插件），并在消息里显式告诉智能体这条路该怎么走。
     *
     * 真相源是数据库 `llm_channel.capabilities`（advisory），不在前端副本、也不在代码常量里。
     */
    private func demoteImagesWhenNoNativeVision(
        channelSpec: String,
        message: String,
        images: ArrayList<String>,
        files: ArrayList<Attachment>
    ): (String, ArrayList<String>, ArrayList<Attachment>) {
        if (images.size == 0) {
            return (message, images, files)
        }
        let channelCode = this.requestChannelCode(channelSpec)
        if (this.channelDeclaresVision(channelCode)) {
            return (message, images, files)
        }

        let merged = ArrayList<Attachment>()
        for (f in files) {
            merged.add(f)
        }
        var seq: Int64 = 0
        for (url in images) {
            seq = seq + 1
            merged.add(Attachment(imageAttachmentName(url, seq), mimeOfDataUrl(url), url))
        }

        let sb = StringBuilder()
        sb.append(message)
        sb.append(buildVisionFallbackNotice(channelCode, Int64(images.size)))
        LogUtils.info("WebMCP multimodal: 通道「${channelCode}」未申报原生视觉能力，" +
            "${images.size} 张图片转交附件解析链（可由第三方图片理解技能/插件处理）")
        (sb.toString(), ArrayList<String>(), merged)
    }

    /**
     * 从请求级 "<channel>:<modelId>" 里取通道编码；未指定（空串 / 无冒号）时退回 DB 默认通道。
     * 语义与 `resolveRequestChatModel` 保持一致：前端不写 `channel:model` 就走默认通道。
     */
    private func requestChannelCode(spec: String): String {
        var code = ""
        if (spec.contains(":")) {
            match (spec.indexOf(":")) {
                case Some(i) => code = spec[0..i]
                case None => ()
            }
        }
        if (code.isEmpty()) {
            code = ChannelRegistry.shared().getDefaultCode()
        }
        code
    }

    /**
     * 通道是否申报了原生视觉能力。
     *
     * 能力位是 advisory 值：为空视为「未申报 ⇒ 不承诺」（保守，走插件链这一侧）；
     * 查不到该通道（未 reload / 已被删）时保持历史行为按原生处理，避免一次刷新窗口
     * 把所有人的图片都降级。
     */
    private func channelDeclaresVision(code: String): Bool {
        if (code.isEmpty()) {
            LogUtils.warn("WebMCP multimodal: 未能确定请求通道，按原生视觉处理（不降级）")
            return true
        }
        match (ChannelRegistry.shared().getChannel(code)) {
            case Some(s) =>
                if (s.capabilities.isEmpty()) {
                    return false
                }
                // 'vision' 是规范键（runtime_capability_collector 也按它判定）；
                // 'image' 是 20261006 种子实际写进库的历史别名，两者同义。
                s.capabilities.contains("vision") || s.capabilities.contains("image")
            case None =>
                LogUtils.warn("WebMCP multimodal: 通道「${code}」不在注册表，按原生视觉处理（不降级）")
                true
        }
    }

    /** dataURL → MIME（"data:image/png;base64,..." → "image/png"）；非 dataURL 返回空串。 */
    private func mimeOfDataUrl(url: String): String {
        if (!url.startsWith("data:")) {
            return ""
        }
        match (url.indexOf(";")) {
            // "data:" 占 0..4，MIME 从下标 5 起
            case Some(i) => url[5..i]
            case None => ""
        }
    }

    /** 内联图片的合成文件名（content 块不含 filename，这里按序号 + 真实格式后缀命名）。 */
    private func imageAttachmentName(url: String, seq: Int64): String {
        var ext = "bin"
        if (url.startsWith("data:image/png")) {
            ext = "png"
        } else if (url.startsWith("data:image/jpeg")) {
            ext = "jpg"
        } else if (url.startsWith("data:image/gif")) {
            ext = "gif"
        } else if (url.startsWith("data:image/webp")) {
            ext = "webp"
        }
        "inline-image-${seq}.${ext}"
    }

    /**
     * 未申报原生视觉时的告知块。
     *
     * 关键约束在最后一句：不允许智能体凭空描述图片内容 —— 这正是"假装看懂了"的根源。
     */
    private func buildVisionFallbackNotice(channelCode: String, imageCount: Int64): String {
        let sb = StringBuilder()
        sb.append("\n\n<vision_notice>\n")
        sb.append("当前通道「")
        sb.append(channelCode)
        sb.append("」未申报原生视觉能力，这 ")
        sb.append(imageCount.toString())
        sb.append(" 张图片没有以 image_url 方式直接送入模型，而是作为附件交给了解析链处理。\n")
        sb.append("请这样处理：\n")
        sb.append("1. 若解析链已产出图片内容（见上方 <uploaded_files>），直接基于它作答；\n")
        sb.append("2. 若没有可用的图片理解解析器，使用已安装的图片理解相关技能/插件处理这些附件；\n")
        sb.append("3. 若确实都没有，如实告知用户「当前通道不支持原生看图，需要安装图片理解插件或切换到支持视觉的通道」，绝不凭空描述图片内容。\n")
        sb.append("</vision_notice>")
        sb.toString()
    }

    /**
     * 把上传附件经宿主解析调度后并入用户消息（工程 `specs/multimodal-native-chat`，host-attach-core）。
     *
     * 解析本身委托给 `ParserRegistry` 中的解析器（内置参考解析器 + 未来的 doc-parser-plugins），
     * 本方法只负责：调度 → 拼 `<uploaded_files>` → 生成解析摘要 → 发布 `AttachmentParsed` 事件。
     * 调度永不抛异常，失败也会产出「内容无法解析」的告知块，因此这里无需 try。
     *
     * 返回 (合并后的消息文本, 本轮附件解析摘要)；摘要随 `AgentRequest` 透传给持久化层落库。
     */
    private func mergeIngestedFiles(userMessage: String, files: ArrayList<Attachment>): (String, AttachmentSummary) {
        this.ensureBuiltinParsers()
        if (files.size == 0) {
            return (userMessage, AttachmentSummary.empty())
        }
        let sb = StringBuilder()
        sb.append(userMessage)
        sb.append("\n\n<uploaded_files>\n")
        let metas = ArrayList<AttachmentMeta>()
        for (f in files) {
            let outcome = ParseDispatcher.dispatchWithMeta(f)
            for (p in outcome.parts) {
                sb.append("--- ")
                sb.append(p.source)
                sb.append(" ---\n")
                sb.append(p.text)
                sb.append("\n")
            }
            metas.add(outcome.meta)
        }
        sb.append("</uploaded_files>")

        // 附件元数据 JSON（供落库 + 事件消费）
        let arr = JsonArray()
        for (m in metas) {
            arr.add(m.toJsonValue())
        }
        let attachmentsJson = arr.toJsonString()

        let messageId = UUID.random().toString()
        let summary = AttachmentSummary(
            messageId,
            this._sessionId,
            Int64(metas.size),
            buildParseSummary(metas),
            attachmentsJson
        )
        // 发布 AttachmentParsed 事件（供 attachment-persistence / web-multimodal 消费）
        // 注意：AttachmentParsed.init 的形参均为位置参数（无 `!`），须按位置传值，不能用 `name = value`。
        AttachmentParsedEventBus.shared().publish(AttachmentParsed(
            this._sessionId,
            messageId,
            Int64(metas.size),
            summary.parseSummary,
            metas
        ))
        LogUtils.info("WebMCP multimodal: merged ${files.size} file(s) into user message, messageId=${messageId}")
        (sb.toString(), summary)
    }

    private func buildParseSummary(metas: ArrayList<AttachmentMeta>): String {
        if (metas.size == 0) {
            return "无附件"
        }
        let sb = StringBuilder()
        for (m in metas) {
            sb.append("[${m.filename}] status=${m.status}")
            if (!m.notice.isEmpty()) {
                sb.append(" note=${m.notice}")
            }
            sb.append("; ")
        }
        sb.toString()
    }

    /**
     * 只有附件、没有文字时的占位说明文本。
     *
     * 作用有二：① 让「本轮有没有内容」的判据成立（否则纯图片消息被当空消息丢掉）；
     * ② 让模型知道这一轮用户到底给了什么，而不是收到一张没有上下文的孤图。
     * 文案保持中性陈述，不替用户编造意图。
     */
    private func buildMediaOnlyPlaceholder(imageCount: Int64, fileCount: Int64): String {
        let sb = StringBuilder()
        sb.append("（用户本轮只上传了附件，未附加文字说明：")
        if (imageCount > 0) {
            sb.append(imageCount.toString())
            sb.append(" 张图片")
        }
        if (fileCount > 0) {
            if (imageCount > 0) {
                sb.append("、")
            }
            sb.append(fileCount.toString())
            sb.append(" 个文件")
        }
        sb.append("。请基于附件内容理解用户意图并回应。）")
        sb.toString()
    }

    private func ensureBuiltinParsers(): Unit {
        if (!WebMCPProtocol._parsersReady) {
            WebMCPProtocol._parsersReady = true
            registerAllBuiltinParsers(ParserRegistry.shared())
        }
    }

    private func handleCompletionComplete(obj: JsonObject): String {
        let requestId = obj.get("id")
        // T-H2：本轮请求标识 —— 供 SSE 事件桥做「同槽并发保护」与「定向清理」。
        let runRequestId = match (requestId) {
            case Some(v) => v.toJsonString()
            case None => ""
        }

        LogUtils.info("WebMCP handling completion/complete request")

        // 未登录拦截（web 聊天路径专用）：不调模型，直接返回带登录链接的确定性响应。
        // 判据是 _loginRequired 而非仅 _userId 为空 —— MCP/AIP 互联路径 userId 恒空，
        // 它们由 2 参构造创建，_loginRequired=false，不受影响。
        if (this._loginRequired && this._userId.isEmpty()) {
            return buildLoginRequiredResponse(requestId)
        }

        // 获取请求参数
        let params = obj.get("params")
        var userMessage = ""
        var systemMessage = ""  // 新增：存储 system 角色的消息内容
        var isStream = true  // 默认流式响应
        var requestModelSpec = ""  // T036：请求级通道指定（"<channel>:<modelId>"）
        // 多模态（specs/multimodal-native-chat，SDD R4 / T-MC-007）：
        // 随本轮 user 消息上行的图片与附件。此处是旧链路唯一的「content 拍平」断点修复点。
        var requestImages = ArrayList<String>()
        var requestFiles = ArrayList<Attachment>()

        if (params.isSome()) {
            let paramsVal = params.getOrThrow()
            if (paramsVal is JsonObject) {
                let paramsObj = paramsVal.asObject()

                // 检查 stream 参数
                let streamParam = paramsObj.get("stream")
                if (streamParam.isSome()) {
                    let streamVal = streamParam.getOrThrow()
                    if (streamVal is JsonBool) {
                        isStream = streamVal.asBool().getValue()
                    }
                }

                // T036 / REQ-DMC-021：聊天框切换器随请求带来的通道选择
                let modelParam = paramsObj.get("model")
                if (modelParam.isSome()) {
                    let modelVal = modelParam.getOrThrow()
                    if (modelVal is JsonString) {
                        requestModelSpec = modelVal.asString().getValue()
                    }
                }

                let messagesJson = paramsObj.get("messages")
                if (messagesJson.isSome()) {
                    let msgs = messagesJson.getOrThrow()
                    if (msgs is JsonArray) {
                        let msgsArray = msgs.asArray()
                        let size = msgsArray.size()
                        var i = 0
                        while (i < size) {
                            let msg = msgsArray.get(i)
                            if (msg.isSome()) {
                                let msgVal = msg.getOrThrow()
                                if (msgVal is JsonObject) {
                                    let msgObj = msgVal.asObject()
                                    let role = msgObj.get("role")
                                    let content = msgObj.get("content")

                                    if (role.isSome() && content.isSome()) {
                                        let roleStr = role.getOrThrow().toString().replace("\"", "")
                                        let contentVal = content.getOrThrow()
                                        var contentStr = ""
                                        // 多模态解析：content 既可能是字符串，也可能是
                                        // text / image_url / file 块数组（SDD §4 契约）。
                                        // 纯字符串时行为与历史完全一致（向后兼容）。
                                        let parsed = MultimodalContentParser.parse(contentVal)
                                        contentStr = parsed.text

                                        if (roleStr == "user") {
                                            // 被丢弃（超量 / 超大）的附件必须留痕并入消息，
                                            // 否则会退化成「用户以为传了、模型其实没收到」。
                                            userMessage = contentStr + parsed.renderNotices()
                                            // 逐条覆盖 ⇒ 最终保留的是**最后一条** user 消息的附件，
                                            // 避免多轮对话把历史图片重复注入当前轮。
                                            requestImages = parsed.images
                                            requestFiles = parsed.files
                                        } else if (roleStr == "system") {
                                            // 提取 system 角色的消息内容作为系统提示词
                                            systemMessage = contentStr
                                            LogUtils.info("WebMCP completion/complete received system message, length=${contentStr.size.toString()}")
                                        }
                                    }
                                }
                            }
                            i = i + 1
                        }
                    }
                }
            }
        }

        // 只有附件、没有文字时补一段占位说明。
        //
        // 【为什么必须有】两个原因，缺一个整条图片链路就是断的：
        // ① 下面的 `userMessage.isEmpty()` 是「本轮有没有内容要处理」的唯一判据，
        //    纯图片消息（用户不打字、只拖一张图）会让它成立，直接返回默认文本，
        //    图片被完全丢弃 —— 用户看到的是「发了一张图，AI 回一句无关的套话」。
        // ② 下游组装 content 块时，只要有图就会无条件产出 text 块（内容即这里的文本），
        //    空串 text 块在部分严格的 OpenAI 兼容网关上会 400，模型也无从判断这一轮输入是什么。
        if (userMessage.isEmpty() && (requestImages.size > 0 || requestFiles.size > 0)) {
            userMessage = buildMediaOnlyPlaceholder(Int64(requestImages.size), Int64(requestFiles.size))
        }

        // 图片投递策略分流：只有"模型原生看得见图"才走 image_url 直传，
        // 否则交给附件解析链（可被第三方图片理解技能/插件接管）—— 绝不静默丢弃。
        let (messageAfterVision, imagesAfterVision, filesAfterVision) =
            this.demoteImagesWhenNoNativeVision(requestModelSpec, userMessage, requestImages, requestFiles)
        userMessage = messageAfterVision
        requestImages = imagesAfterVision
        requestFiles = filesAfterVision

        LogUtils.debug("WebMCP completion/complete user message: ${userMessage}")

        // T036：请求级通道解析（一次解析，agent 分支与降级分支共用）
        let requestChatModel = resolveRequestChatModel(requestModelSpec)

        // 同步处理请求，返回完整响应
        var responseContent = "WebMCP server received your message."
        // v9 全链路根治：外层声明 reasoningContentStr，被 SkillAwareAgent 分支和降级分支共用赋值，最终转发到 completion 独立字段
        var reasoningContentStr = ""

        if (!userMessage.isEmpty()) {
            try {
                // 优先使用 SkillAwareAgent（支持技能调用）
                if (let Some(agent) <- _agent) {
                    LogUtils.info("WebMCPProtocol: agent name=${agent.name}, systemPrompt length=${agent.systemPrompt.size.toString()}")

                    // 合并系统提示词：前端 system 消息 + 后端技能知识库（含完整 instructions）
                    let backendSkillPrompt = buildAgentSystemPrompt(userMessage)
                    if (!systemMessage.isEmpty()) {
                        LogUtils.info("WebMCPProtocol: using system message from frontend, length=${systemMessage.size.toString()}, appending backend skill info")
                        agent.systemPrompt = systemMessage + "\n\n" + backendSkillPrompt
                    } else if (agent.systemPrompt.isEmpty()) {
                        agent.systemPrompt = backendSkillPrompt
                        LogUtils.info("WebMCPProtocol: set fallback systemPrompt, length=${backendSkillPrompt.size.toString()}")
                    } else {
                        // agent 已有系统提示词，追加技能知识库
                        agent.systemPrompt = agent.systemPrompt + "\n\n" + backendSkillPrompt
                    }
                    // 交付约束等策略性规则不在这里注入——它们属于 Agent 定义文件（AGENTS.md）
                    // 的内容，由 MainAgentPromptResolver 随 systemPrompt 一起带入。

                    // 加载历史上下文（用于多轮对话）
                    // T-H1 / REQ-UTC-13：按 (userId, sessionId) 分区读取。
                    // 旧实现只按 agentId 取「最近一条」→ 同一 MAIN agent 下所有用户共享历史。
                    let checkpointManager = CheckpointManager()
                    var conversation: ?Conversation = None
                    if (!_agentId.isEmpty()) {
                        if (let Some(historyMessages) <- checkpointManager.loadLatestCheckpoint(_agentId, _sessionId, _userId)) {
                            LogUtils.info("WebMCPProtocol: loaded ${historyMessages.size} historical messages for agent ${_agentId}, session ${_sessionId}")
                            if (historyMessages.size > 0) {
                                // 创建对话历史
                                conversation = Some(Conversation())
                                var i = 0
                                while (i < historyMessages.size - 1) {
                                    if (i + 1 < historyMessages.size) {
                                        conversation.getOrThrow().addChatRound(historyMessages[i], historyMessages[i + 1])
                                    }
                                    i = i + 2
                                }
                            }
                        }
                    }

                    // 创建 Agent 请求并处理
                    // 多模态：文档附件先经 host-attach-core 调度解析成文本并入消息，
                    // 图片以 dataURL 列表随请求下行，由 ChatModel 序列化为 image_url 块。
                    let (mergedMessage, attachmentSummary) = mergeIngestedFiles(userMessage, requestFiles)
                    let agentRequest = AgentRequest(mergedMessage, conversation: conversation,
                        images: requestImages, files: requestFiles, attachmentSummary: attachmentSummary,
                        toolInvokeTier: Some("chat"))

                    // v13修复：启动progress定时器，定期发送SSE progress通知，防止前端超时
                    // 根因：agent.chat同步执行ReAct循环可能耗时15分钟，前端resetTimeoutOnProgress需要progress通知才生效
                    let stopProgress = AtomicBool(false)
                    spawn {
                        while (!stopProgress.load()) {
                            sleep(Duration.second * 15)
                            if (!stopProgress.load() && _sseConnectionManager.isSome()) {
                                let sseMgr = _sseConnectionManager.getOrThrow()
                                if (!_sessionId.isEmpty() && sseMgr.hasConnection(_sessionId)) {
                                    sseMgr.pushMessage(_sessionId, "progress", "{\"progress\":1}")
                                }
                            }
                        }
                    }

                    // T036 / REQ-DMC-021：请求级通道覆盖（优先级 请求级 > def.model > 全局默认）
                    if (let Some(m) <- requestChatModel) {
                        agent.model = m
                    }

                    // v16 实时思维链：初始化SSEEventBridge，在ReAct执行过程中实时推送reasoning到SSE
                    // T-H2：登记本轮 requestId，同槽并发时不再覆盖分槽、不再重置计数
                    SSEEventBridge.instance.initialize(_sseConnectionManager, _sessionId, requestId: runRequestId)

                    // T-H2：agent.chat 抛异常时必须释放分槽，否则该 sid 会被「陈旧占用」
                    // 永久焊死，后续同槽请求一律被判并发冲突（表现为该用户聊天彻底不可用）。
                    //
                    // 仓颉异常层次：`Error` 与 `Exception` 是**平行基类**（各自 <: ToString），
                    // `agent.chat` 抛出的是 `Exception` 子类（ModelException / ToolException /
                    // AgentCancelException），故这里必须 catch `Exception`；
                    // `catch (e: Error)` 既捕不到业务异常，也不能 `throw`（throw 只接受 Exception 子类型）。
                    //
                    // finally 兜底：即使异常逃出本函数（外层还有 catch），分槽也一定被释放。
                    let agentResponse = try {
                        agent.chat(agentRequest)
                    } catch (e: Exception) {
                        stopProgress.store(true)
                        LogUtils.error("WebMCPProtocol: agent.chat 异常: session=${_sessionId}, requestId=${runRequestId}, err=${e.message}")
                        throw e
                    } finally {
                        // T-H2：按 requestId 定向清理，不会误删同槽并发那一轮的槽。
                        SSEEventBridge.instance.clear(_sessionId, requestId: runRequestId)
                    }

                    // T-H1 / REQ-UTC-13：本轮历史按 (userId, sessionId) 分区落库。
                    // 放在 clear 之后：此时 execution 已完整，且不影响事件推送。
                    try {
                        let savedId = checkpointManager.saveCheckpoint(
                            _agentId,
                            agentResponse.execution,
                            None<String>,
                            _sessionId,
                            _userId
                        )
                        if (!savedId.isEmpty()) {
                            LogUtils.info("WebMCPProtocol: session checkpoint saved, contextId=${savedId}")
                        }
                    } catch (e: Exception) {
                        LogUtils.warn("WebMCPProtocol: 保存会话历史失败（不影响本轮回复）: ${e.message}")
                    }

                    // 停止progress定时器
                    stopProgress.store(true)
                    responseContent = agentResponse.content
                    LogUtils.debug("WebMCP completion response (via SkillAwareAgent): ${responseContent}")

                    // v16 实时思维链：reasoning已在ReAct执行过程中通过SSEEventBridge实时推送到前端SSE
                    // 此处只需提取reasoningContentStr供completion响应独立字段转发（前端降级分支使用）
                    try {
                        let answerMsg = agentResponse.execution.chatRound.answer
                        if (let Some(r) <- answerMsg.reason) {
                            reasoningContentStr = r
                        }
                    } catch (_: Exception) {}

                    // 异步同步 Agent 状态到数据库
                    spawn {
                        try {
                            AgentRuntimeBridge.instance.syncToDatabase(agent.name, agent)
                        } catch (_: Exception) {}
                    }
                } else if (_chatModel.isSome()) {
                    // 降级到直接调用 ChatModel（不支持技能）
                    var cm = _chatModel.getOrThrow()
                    // T036：无 agent 的降级分支同样尊重请求级通道指定
                    if (let Some(m) <- requestChatModel) {
                        cm = m
                    }
                    let request = ChatRequest([Message(MessageRole.User, userMessage)], temperature: None, stop: None, tools: [])
                    let chatResponse = cm.create(request)
                    responseContent = chatResponse.message.content
                    LogUtils.debug("WebMCP completion response (direct model call): ${responseContent}")
                    // v9 全链路根治：降级分支也提取 reasoning 到独立变量，供 completion 转发
                    try {
                        if (let Some(r) <- chatResponse.message.reason) {
                            reasoningContentStr = r
                        }
                    } catch (_: Exception) {}
                } else {
                    responseContent = "Error: Chat model not available"
                }
            } catch (e: Exception) {
                // 仓颉异常层次：`Error` 与 `Exception` 是**平行基类**（各自 <: ToString），
                // `agent.chat` / `cm.create` 抛出的是 `Exception` 子类
                // （ModelException / ToolException / AgentCancelException …）。
                // 原来的 `catch (e: Error)` 捕不到任何业务异常 —— 一旦模型报错，
                // 异常会直接逃出本函数（既拿不到统一错误文案，也让上层失去兜底点）。
                // 故改为 catch `Exception`。
                LogUtils.error("WebMCP completion error: ${e.message}")
                // T042-E-③：聊天失败 ⇒ 回写通道健康。
                // 【为什么在这里回写】探活周期已降到 1 小时（只作兜底），
                // 「用户这次聊天为什么失败」是健康状态最准的信号 —— 用户正在用这个通道，
                // 失败就发生在通道上，不是推测出来的。
                // 通道 code 按精度取：请求级模型 > agent 当前模型 > 默认模型。
                var agentModel: Option<ChatModel> = None<ChatModel>
                if (let Some(a) <- this._agent) {
                    agentModel = Some(a.model)
                }
                ChannelService.shared().reportFailure(
                    ChannelService.shared().resolveChannelCode(
                        first: requestChatModel,
                        second: agentModel,
                        third: this._chatModel
                    ),
                    e.message
                )
                responseContent = "Error: Failed to generate response from model"
            }
        }

        // 返回符合 MCP 协议标准格式的响应
        let values = JsonArray()
        values.add(JsonString(responseContent))

        let completion = JsonObject()
        completion.put("values", values)
        completion.put("total", JsonInt(1))
        completion.put("hasMore", JsonBool(false))

        // v9 全链路根治：转发 reasoning_content 到 completion 独立字段
        // 根因：前端 _chatViaWebMCP 从 result.completion.values[0]（字符串）提取 reasoning_content 失败
        //       因 values[0] 是纯文本 answer，不含 reasoning_content 字段
        // 修复：把思维链内容作为 completion 的独立字段转发，前端从独立字段提取
        // reasoningContentStr 已在上方降级分支或 SkillAwareAgent 分支填充（统一外层变量）
        if (!reasoningContentStr.isEmpty()) {
            completion.put("reasoning_content", JsonString(reasoningContentStr))
        }

        let result = JsonObject()
        result.put("completion", completion)

        return createSuccessResponse(result, requestId)
    }

    /**
     * 异步流式处理 completion/complete 请求（P2-3.2）
     *
     * 使用 Agent.asyncChat 获取 AsyncAgentResponse，迭代 chunks 通过 SSEEventBridge
     * 实时推送 reasoning 和 content 增量。
     *
     * 仓颉规范约束（已复核 design.md D-4 迭代器副作用）：
     * 1. AsyncAgentResponse.next() 有累加副作用（buffer.append），
     *    迭代完成后 content 才可安全读取。
     * 2. next() 在迭代器耗尽时返回 None（非抛异常），见 async_agent_response.cj:102。
     * 3. next() 在 chunk.message.role != this.role 时 throw ModelException，
     *    在 AgentCancelException 时返回 None，在 Exception 时 throw。
     * 4. 调用方必须在 chunk.done == true 时主动 break 退出循环，
     *    或用 try-catch 包裹迭代循环。
     *
     * 异常映射：
     * - Agent.asyncChat 不支持 → 降级调用 handleCompletionComplete 同步分支
     * - 大模型 API 错误 → 返回 MCP error 响应，SSE 推送 response.failed
     * - 超时 → 返回 MCP error 响应（timeout）
     * - UnsupportedException（迭代器耗尽）→ 安全忽略，迭代正常结束
     * - ModelException（消息角色不一致）→ 记录 error 日志，降级为同步 chat()
     */
    public func handleCompletionCompleteStream(obj: JsonObject): String {
        let requestId = obj.get("id")
        // T-H2：本轮请求标识 —— 供 SSE 事件桥做「同槽并发保护」与「定向清理」。
        let runRequestId = match (requestId) {
            case Some(v) => v.toJsonString()
            case None => ""
        }

        LogUtils.info("WebMCP handling completion/complete request (stream)")

        // 未登录拦截（web 聊天路径专用）：短路发生在任何 SSE 事件桥注册之前，
        // 返回值由 WebMCPController 统一推成 response.completed，
        // 前端 eventStream.ts 从 result.completion.values 兜底渲染气泡。
        if (this._loginRequired && this._userId.isEmpty()) {
            return buildLoginRequiredResponse(requestId)
        }

        // 获取请求参数（与 handleCompletionComplete 共用解析逻辑）
        let params = obj.get("params")
        var userMessage = ""
        var systemMessage = ""
        var isStream = true
        var requestModelSpec = ""  // T036：请求级通道指定（"<channel>:<modelId>"）
        // 多模态：与同步分支保持一致的解析结果容器（SDD R4，流式分支不能漏）
        var requestImages = ArrayList<String>()
        var requestFiles = ArrayList<Attachment>()

        if (params.isSome()) {
            let paramsVal = params.getOrThrow()
            if (paramsVal is JsonObject) {
                let paramsObj = paramsVal.asObject()

                let streamParam = paramsObj.get("stream")
                if (streamParam.isSome()) {
                    let streamVal = streamParam.getOrThrow()
                    if (streamVal is JsonBool) {
                        isStream = streamVal.asBool().getValue()
                    }
                }

                // T036 / REQ-DMC-021：聊天框切换器随请求带来的通道选择
                let modelParam = paramsObj.get("model")
                if (modelParam.isSome()) {
                    let modelVal = modelParam.getOrThrow()
                    if (modelVal is JsonString) {
                        requestModelSpec = modelVal.asString().getValue()
                    }
                }

                let messagesJson = paramsObj.get("messages")
                if (messagesJson.isSome()) {
                    let msgs = messagesJson.getOrThrow()
                    if (msgs is JsonArray) {
                        let msgsArray = msgs.asArray()
                        let size = msgsArray.size()
                        var i = 0
                        while (i < size) {
                            let msg = msgsArray.get(i)
                            if (msg.isSome()) {
                                let msgVal = msg.getOrThrow()
                                if (msgVal is JsonObject) {
                                    let msgObj = msgVal.asObject()
                                    let role = msgObj.get("role")
                                    let content = msgObj.get("content")

                                    if (role.isSome() && content.isSome()) {
                                        let roleStr = role.getOrThrow().toString().replace("\"", "")
                                        let contentVal = content.getOrThrow()
                                    // 多模态解析（与同步分支同一契约，见 SDD §4）
                                    let parsed = MultimodalContentParser.parse(contentVal)
                                    var contentStr = parsed.text

                                        if (roleStr == "user") {
                                            userMessage = contentStr + parsed.renderNotices()
                                            requestImages = parsed.images
                                            requestFiles = parsed.files
                                        } else if (roleStr == "system") {
                                            systemMessage = contentStr
                                            LogUtils.info("WebMCP completion/complete stream received system message, length=${contentStr.size.toString()}")
                                        }
                                    }
                                }
                            }
                            i = i + 1
                        }
                    }
                }
            }
        }

        // 与同步分支同因同解：纯附件消息若不带文字，会被下面的空消息判据直接拦掉，
        // 附件等于白传。补占位说明后既过了判据，也让下游 text 块非空。
        if (userMessage.isEmpty() && (requestImages.size > 0 || requestFiles.size > 0)) {
            userMessage = buildMediaOnlyPlaceholder(Int64(requestImages.size), Int64(requestFiles.size))
        }

        // 图片投递策略分流（与同步分支同一套逻辑，见 demoteImagesWhenNoNativeVision 说明）
        let (messageAfterVision, imagesAfterVision, filesAfterVision) =
            this.demoteImagesWhenNoNativeVision(requestModelSpec, userMessage, requestImages, requestFiles)
        userMessage = messageAfterVision
        requestImages = imagesAfterVision
        requestFiles = filesAfterVision

        LogUtils.debug("WebMCP completion/complete stream user message: ${userMessage}")

        // 前置条件检查：userMessage 为空时返回默认响应
        if (userMessage.isEmpty()) {
            let values = JsonArray()
            values.add(JsonString("WebMCP server received your message."))
            let completion = JsonObject()
            completion.put("values", values)
            completion.put("total", JsonInt(1))
            completion.put("hasMore", JsonBool(false))
            let result = JsonObject()
            result.put("completion", completion)
            return createSuccessResponse(result, requestId)
        }

        // 前置条件检查：agent 不存在时降级为同步分支
        if (_agent.isNone()) {
            LogUtils.warn("WebMCPProtocol: agent not available, falling back to handleCompletionComplete")
            return handleCompletionComplete(obj)
        }

        let agent = _agent.getOrThrow()

        // T036 / REQ-DMC-021：请求级通道覆盖（优先级 请求级 > def.model > 全局默认）
        let requestChatModel = resolveRequestChatModel(requestModelSpec)
        if (let Some(m) <- requestChatModel) {
            agent.model = m
        }

        // 合并系统提示词：前端 system 消息 + 后端技能知识库
        let backendSkillPrompt = buildAgentSystemPrompt(userMessage)
        if (!systemMessage.isEmpty()) {
            LogUtils.info("WebMCPProtocol stream: using system message from frontend, length=${systemMessage.size.toString()}")
            agent.systemPrompt = systemMessage + "\n\n" + backendSkillPrompt
        } else if (agent.systemPrompt.isEmpty()) {
            agent.systemPrompt = backendSkillPrompt
            LogUtils.info("WebMCPProtocol stream: set fallback systemPrompt, length=${backendSkillPrompt.size.toString()}")
        } else {
            agent.systemPrompt = agent.systemPrompt + "\n\n" + backendSkillPrompt
        }
        // 策略性提示词（交付约束等）由 AGENTS.md 承载，随 agent.systemPrompt 一并带入，不在此注入。

        // 加载历史上下文（用于多轮对话）
        // T-H1 / REQ-UTC-13：按 (userId, sessionId) 分区读取。
        let checkpointManager = CheckpointManager()
        var conversation: ?Conversation = None
        if (!_agentId.isEmpty()) {
            if (let Some(historyMessages) <- checkpointManager.loadLatestCheckpoint(_agentId, _sessionId, _userId)) {
                LogUtils.info("WebMCPProtocol stream: loaded ${historyMessages.size} historical messages for agent ${_agentId}, session ${_sessionId}")
                if (historyMessages.size > 0) {
                    conversation = Some(Conversation())
                    var i = 0
                    while (i < historyMessages.size - 1) {
                        if (i + 1 < historyMessages.size) {
                            conversation.getOrThrow().addChatRound(historyMessages[i], historyMessages[i + 1])
                        }
                        i = i + 2
                    }
                }
            }
        }

        // 创建 Agent 请求（流式分支同样携带多模态，避免两条路径行为不一致）
        let (mergedMessage, attachmentSummary) = mergeIngestedFiles(userMessage, requestFiles)
        let agentRequest = AgentRequest(mergedMessage, conversation: conversation,
            images: requestImages, files: requestFiles, attachmentSummary: attachmentSummary,
            toolInvokeTier: Some("chat"))

        // 本轮开始：清掉上一轮残留的取消标志。
        // 取消标志（cancelFlags）是会话级的，不随某一轮执行结束而自动清除；
        // 上一轮点过「停止」后如果没走到清除点，新一轮会一进来就被判定为已取消，
        // 表现为「发一句话立刻返回空回复」。这里在启动本轮前统一清一次。
        if (!_sessionId.isEmpty()) {
            WebSocketSessionManager.instance.clearCancelFlag(_sessionId)
        }

        // 启动 progress 定时器（防止前端超时）
        let stopProgress = AtomicBool(false)
        spawn {
            while (!stopProgress.load()) {
                sleep(Duration.second * 15)
                if (!stopProgress.load() && _sseConnectionManager.isSome()) {
                    let sseMgr = _sseConnectionManager.getOrThrow()
                    if (!_sessionId.isEmpty() && sseMgr.hasConnection(_sessionId)) {
                        sseMgr.pushMessage(_sessionId, "progress", "{\"progress\":1}")
                    }
                }
            }
        }

        // 初始化 SSEEventBridge（在 ReAct 执行过程中实时推送 reasoning 到 SSE）
        // T-H2：登记本轮 requestId，同槽并发时不再覆盖分槽、不再重置计数
        SSEEventBridge.instance.initialize(_sseConnectionManager, _sessionId, requestId: runRequestId)

        // ── Ch9：长程任务意图路由（Ch0.5 遗留项在此落地）─────────────────
        // 用户以显式前缀表达"这是一个长程任务"时，不走普通 ReAct，
        // 改为提交到长程任务插件（规划 → 建调度 → 立即首回合）。
        //
        // 为什么用"显式前缀"而不是让模型自己判断：
        // 长程任务会写库、建 crontab、拉起后台长时间运行的回合循环，
        // 属于**副作用很强**的操作。让模型从任意一句"帮我做个研究"里
        // 自己推断，会出现"用户只是闲聊却被建了一条调度"的问题。
        // 显式前缀把触发权交回用户，代价是用户要多打四个字——
        // 相对"误触发"的代价，这个交换是划算的。
        if (let Some(goal) <- extractLrtGoal(userMessage)) {
            // T-H2：此分支提前返回，必须先释放本轮占用的分槽，
            // 否则该 sid 会一直被标记为「有在途运行」，后续同槽请求全部被判并发冲突。
            SSEEventBridge.instance.clear(_sessionId, requestId: runRequestId)
            stopProgress.store(true)
            return handleLongRunningTaskRoute(goal, requestId)
        }

        // 异步执行 agent.asyncChat，迭代 chunks 实时推送
        var responseContent = ""
        var reasoningContentStr = ""

        try {
            let asyncResponse = agent.asyncChat(agentRequest)

            // 迭代 chunks（仓颉规范 D-4：处理迭代器副作用）
            try {
                while (true) {
                    match (asyncResponse.next()) {
                        case Some(chunk) =>
                            // chunk 为正文增量字符串
                            responseContent = responseContent + chunk
                            // 通过 SSEEventBridge 推送正文增量（response.output_text.delta）
                            if (_sseConnectionManager.isSome()) {
                                let sseMgr = _sseConnectionManager.getOrThrow()
                                if (!_sessionId.isEmpty() && sseMgr.hasConnection(_sessionId)) {
                                    SSEEventBridge.instance.pushContentStream(sseMgr, _sessionId, chunk, 0)
                                }
                            }
                            // 协作式取消：前端点「停止」后经 notifications/cancelled 落到本会话的
                            // 取消标志，这里在每个正文增量处理完后立刻探测。一旦置位就停止迭代，
                            // 避免后端继续调模型 / 跑工具（此前 agent 必定跑完，用户点了停止照样烧 token）。
                            // 采用协作式而非强杀： AsyncAgentResponse.next() 是阻塞读，
                            // 只能在取到下一个 chunk 的间隙让出，对 LLM 流式场景已足够及时。
                            if (!_sessionId.isEmpty() && WebSocketSessionManager.instance.isCancelled(_sessionId)) {
                                LogUtils.info("WebMCP completion stream: cancel requested for session ${_sessionId}, stopping iteration")
                                break
                            }
                        case None =>
                            // 迭代器正常结束
                            break
                    }
                }
            } catch (e: AgentCancelException) {
                LogUtils.info("WebMCPProtocol stream: agent execution cancelled by user")
                responseContent = "Agent execution cancelled: ${e.reason}"
            } catch (e: Exception) {
                LogUtils.error("WebMCPProtocol stream: agent execution error: ${e.message}")
                // T042-E-③：流式聊天失败 ⇒ 同样回写通道健康（与同步分支同一入口）。
                // 流式是用户的主聊天入口，失败最常发生在这里。
                ChannelService.shared().reportFailure(
                    ChannelService.shared().resolveChannelCode(
                        first: requestChatModel,
                        second: Some(agent.model),
                        third: this._chatModel
                    ),
                    e.message
                )
                responseContent = "Error: Failed to generate response from model"
                // SSE 推送 response.failed
                if (_sseConnectionManager.isSome()) {
                    let sseMgr = _sseConnectionManager.getOrThrow()
                    if (!_sessionId.isEmpty() && sseMgr.hasConnection(_sessionId)) {
                        sseMgr.pushMessage(_sessionId, "response.failed", "{\"error\":\"${e.message}\"}")
                    }
                }
            }

            // 提取 reasoning_content（从 agentResponse.execution.chatRound.answer.reason）
            try {
                let execution = asyncResponse.execution
                if (let Some(answerMsg) <- execution.chatRound.answer.reason) {
                    reasoningContentStr = answerMsg
                }
            } catch (_: Exception) {}

            // T-H1 / REQ-UTC-13：本轮历史按 (userId, sessionId) 分区落库。
            // 流式路径的 execution 从 asyncResponse 取（与上面 reasoning 提取同一份对象）。
            try {
                let savedId = checkpointManager.saveCheckpoint(
                    _agentId,
                    asyncResponse.execution,
                    None<String>,
                    _sessionId,
                    _userId
                )
                if (!savedId.isEmpty()) {
                    LogUtils.info("WebMCPProtocol stream: session checkpoint saved, contextId=${savedId}")
                }
            } catch (e: Exception) {
                LogUtils.warn("WebMCPProtocol stream: 保存会话历史失败（不影响本轮回复）: ${e.message}")
            }

            LogUtils.debug("WebMCP completion stream response: ${responseContent}")
        } catch (e: Exception) {
            LogUtils.error("WebMCPProtocol stream: asyncChat failed: ${e.message}")
            // 降级为同步 chat()
            // T-H2：定向清理，避免误删同槽并发那一轮的槽。
            // 注意必须在调用 handleCompletionComplete **之前**清理 ——
            // 降级路径会用同一个 sid 重新 initialize，不先清会被判成「同槽并发冲突」。
            SSEEventBridge.instance.clear(_sessionId, requestId: runRequestId)
            stopProgress.store(true)
            return handleCompletionComplete(obj)
        } finally {
            // T-H2：无论正常结束、异常降级，还是非 Exception 的 Error 直接逃逸，
            // 分槽都一定被释放 —— 否则该 sid 会被「陈旧占用」永久焊死。
            // 按 requestId 定向清理，不会误删同槽并发那一轮的槽。
            SSEEventBridge.instance.clear(_sessionId, requestId: runRequestId)
            stopProgress.store(true)
        }

        // 异步同步 Agent 状态到数据库
        spawn {
            try {
                AgentRuntimeBridge.instance.syncToDatabase(agent.name, agent)
            } catch (_: Exception) {}
        }

        // 返回符合 MCP 协议标准格式的响应
        let values = JsonArray()
        values.add(JsonString(responseContent))

        let completion = JsonObject()
        completion.put("values", values)
        completion.put("total", JsonInt(1))
        completion.put("hasMore", JsonBool(false))

        // 转发 reasoning_content 到 completion 独立字段
        if (!reasoningContentStr.isEmpty()) {
            completion.put("reasoning_content", JsonString(reasoningContentStr))
        }

        let result = JsonObject()
        result.put("completion", completion)

        return createSuccessResponse(result, requestId)
    }

    // ── Ch9：长程任务意图路由 ────────────────────────────────────────

    /**
     * 从用户消息里识别长程任务意图，抽出目标原文
     *
     * 触发判据（tasks.md Ch9 / Ch0.5 §4.2 约定）：**用户显式前缀**。
     * 支持两种写法：
     *   - `长程任务: <目标>` / `长程任务：<目标>`（中英文冒号都认）
     *   - `/lrt <目标>`
     *
     * 返回 `Some(目标)` 表示"这是长程任务请求"；`None` 表示走普通 ReAct。
     *
     * 边界约定：
     * - 前缀后目标为空（用户只打了前缀没写目标）→ 返回 `None`，
     *   让这句话走普通对话，由模型自然回应"你想让我做什么"。
     *   这比在这里硬造一条没有目标的任务记录要好。
     * - 前缀必须在**开头**（trim 后）。句中出现"长程任务"四个字不算——
     *   那更可能是用户在提问"长程任务是什么"，而不是在提交任务。
     */
    private func extractLrtGoal(userMessage: String): ?String {
        let text = userMessage.trimAscii()
        if (text.isEmpty()) {
            return None
        }
        for (prefix in LRT_TRIGGER_PREFIXES) {
            if (text.startsWith(prefix)) {
                let goal = text[prefix.size..].trimAscii()
                if (goal.isEmpty()) {
                    LogUtils.info("[WebMCPProtocol] 检测到长程任务前缀但目标为空，按普通对话处理")
                    return None
                }
                return Some(goal)
            }
        }
        None
    }

    /**
     * 处理长程任务路由
     *
     * 调用宿主侧的 `LongTaskApiService.submitTask`（该服务内部会：
     * 建根任务 → 建 crontab 调度 → 回调插件规划 → 立即触发首回合），
     * 然后把结果按 completion 协议包装返回，使前端无需区分两条链路。
     *
     * 失败时**降级为一条普通文本回复**而不是抛错：
     * 用户看到"长程任务创建失败：<原因>"比看到一个 500 更有用。
     */
    private func handleLongRunningTaskRoute(goal: String, requestId: Option<JsonValue>): String {
        LogUtils.info("[WebMCPProtocol] 命中长程任务路由: goal=${goal}")

        // agentId：优先用当前会话绑定的 agent；缺省回退到技能名，
        // 保证 `lrt://<agentId>` 的路径段非空（SchedulerEngine 的 parsePath 要求）。
        // 注：2026-09-15 起长程任务的 crontab scheme 由 agent_execution:// 改为 lrt://，
        // 由 LrtPluginExecutor 承接（宿主不再置 status=2，符合 spec 5.6.1 规则 7）。
        var agentId = _agentId
        if (agentId.isEmpty()) {
            agentId = "long-running-task"
        }

        let service = LongTaskApiService()
        // sessionId 透传给插件侧：插件完成一轮后经 host.event 上报事件，
        // 宿主再按这个 sessionId 走 SSE 推给当前前端会话（Ch9.2 的实时进度通道）。
        // 为空时降级为只走 WebSocket 广播，不影响提交本身。
        let result = service.submitTask(
            goal,
            agentId,
            None<Int32>,
            None<String>,
            ArrayList<String>(),
            _userId,
            _sessionId,
            ""
        )

        let values = JsonArray()
        if (result.success) {
            let outText = match (result.data) {
                case Some(d) =>
                    let taskId = _readJsonString(d, "taskId")
                    let crontabId = _readJsonString(d, "crontabId")
                    "已提交长程任务。\n任务 ID：${taskId}\n调度 ID：${crontabId}\n" +
                        "系统已完成目标解析与规划，并立即触发首回合；后续回合由调度器按周期续跑。"
                case None => "已提交长程任务。"
            }
            values.add(JsonString(outText))
        } else {
            let reason = match (result.reason) {
                case Some(r) => r
                case None => "未知原因"
            }
            LogUtils.warn("[WebMCPProtocol] 长程任务提交失败: ${reason}")
            values.add(JsonString("长程任务创建失败：${reason}"))
        }

        let completion = JsonObject()
        completion.put("values", values)
        completion.put("total", JsonInt(1))
        completion.put("hasMore", JsonBool(false))

        let result2 = JsonObject()
        result2.put("completion", completion)
        return createSuccessResponse(result2, requestId)
    }

    /// 从 JsonObject 里读字符串字段（缺失/非字符串返回空串）
    private func _readJsonString(obj: JsonObject, key: String): String {
        let v = obj.get(key)
        if (v.isNone()) {
            return ""
        }
        let jv = v.getOrThrow()
        if (jv is JsonString) {
            return jv.asString().getValue()
        }
        ""
    }

    /**
     * 处理 skills/get_content 请求
     * MCP 方法：获取技能完整内容
     * 参数：name (技能名称), section (可选，章节)
     */
    private func handleSkillsGetContent(obj: JsonObject): String {
        let requestId = obj.get("id")
        LogUtils.info("WebMCP handling skills/get_content request")

        var skillName = ""
        var section = ""

        let params = obj.get("params")
        if (params.isSome()) {
            let paramsVal = params.getOrThrow()
            if (paramsVal is JsonObject) {
                let paramsObj = paramsVal.asObject()
                let nameOpt = paramsObj.get("name")
                if (nameOpt.isSome()) {
                    let nameVal = nameOpt.getOrThrow()
                    if (nameVal is JsonString) {
                        skillName = nameVal.asString().getValue()
                    }
                }
                let sectionOpt = paramsObj.get("section")
                if (sectionOpt.isSome()) {
                    let sectionVal = sectionOpt.getOrThrow()
                    if (sectionVal is JsonString) {
                        section = sectionVal.asString().getValue()
                    }
                }
            }
        }

        if (skillName.isEmpty()) {
            return createErrorResponse("Parameter 'name' is required", requestId)
        }

        if (let Some(sm) <- _skillManager) {
            match (sm.getSkill(skillName)) {
                case Some(skill) =>
                    let result = JsonObject()
                    result.put("name", JsonString(skill.name))
                    result.put("description", JsonString(skill.description))
                    if (let Some(license) <- skill.license) {
                        result.put("license", JsonString(license))
                    }
                    if (let Some(compatibility) <- skill.compatibility) {
                        result.put("compatibility", JsonString(compatibility))
                    }
                    result.put("skill_path", JsonString(skill.skillPath))
                    result.put("instructions", JsonString(skill.instructions))
                    LogUtils.info("WebMCP skills/get_content: returned skill '${skillName}', instructions length=${skill.instructions.size.toString()}")
                    return createSuccessResponse(result, requestId)
                case None =>
                    LogUtils.error("-WebMCP skills/get_content: skill '${skillName}' not found")
                    return createErrorResponse("Skill '${skillName}' not found", requestId)
            }
        } else {
            return createErrorResponse("SkillManager not available", requestId)
        }
    }

    /**
     * 构建 Agent 系统提示词（包含技能信息、前端工具、页面导航信息）
     *
     * 边界说明：本函数只装配**运行时动态数据**（当前装了哪些技能、前端注册了哪些工具、
     * 该用户能访问哪些菜单）——这些内容在运行时才存在，无法写进静态的 Agent 定义文件。
     * 任何**策略性 / 业务性提示词**（人格、交付约束、委派规则等）都必须写在
     * `AGENTS.md` 里由 MainAgentPromptResolver 带入，禁止在本文件或任何 .cj 中硬编码。
     *
     * 注入内容：
     * 1. 基础说明（http_request 工具使用）
     * 2. 后端技能知识库
     * 3. 前端注册的工具列表（来自 FrontendToolRegistry）
     * 4. 页面导航信息（来自 MenuDataProvider，基于当前用户 ID 查询的菜单树）
     */
    private func buildAgentSystemPrompt(userMessage: String): String {
        let skillInfoBuilder = StringBuilder()
        // v17: basePromptSection 已由 AGENTS.md 的 systemPrompt 提供，此处不再注入避免重复

        // 添加后端技能信息（仅 frontmatter，不注入正文 instructions）
        // 遵循 agentskills 开放标准的三段渐进式加载：
        //   第1段 frontmatter（此处注入）→ 第2段 get_skill_content 工具说明（此处注入）→ 第3段 完整内容（agent 按需调用工具获取）
        if (let Some(sm) <- _skillManager) {
            let skills = sm.availableSkills.values().toArray()
            if (!skills.isEmpty()) {
                // 第1段：仅注入 frontmatter（name + description），让 agent 知道有哪些技能可用
                skillInfoBuilder.append("【已安装的技能知识库】\n以下技能可用，如需使用请先调用 get_skill_content 工具获取完整说明（SOP 步骤、脚本接口等）。\n\n")
                for (skill in skills) {
                    skillInfoBuilder.append("- ")
                    skillInfoBuilder.append(skill.name)
                    skillInfoBuilder.append(": ")
                    skillInfoBuilder.append(skill.description)
                    skillInfoBuilder.append("\n")
                    // 仅 frontmatter，不注入 instructions 正文
                }
                skillInfoBuilder.append("\n")

                // v17: skillGuideSection 已迁至 AGENTS.md，此处不再注入
            }
        }

        // 漂移修复：自动注入驻留型技能完整 instructions（替代第3段"agent 主动调用工具获取"）
        // autoInjectEnabled=false 时不调用，退回原三段渐进式加载逻辑
        if (let Some(injector) <- _skillAutoInjector) {
            // 第1步：初始化阶段注入 always-on 技能（沿用既有自动注入策略）
            let initResult = injector.injectOnInitialization(_sessionId)
            if (!initResult.injectedContext.isEmpty()) {
                skillInfoBuilder.append(initResult.injectedContext)
                skillInfoBuilder.append("\n\n")
            }

            // 第2步：每轮用户消息阶段自动注入技能完整 instructions（沿用既有自动注入策略）
            // 支持 "/skillName" 显式指令与按任务描述自动匹配两种模式
            let userInjectResult = if (userMessage.startsWith("/")) {
                let parts = userMessage.split(" ")
                if (parts.size > 0) {
                    let skillName = parts[0][1..parts[0].size]
                    if (!skillName.isEmpty()) {
                        injector.injectExplicit(skillName, _sessionId)
                    } else {
                        injector.injectOnUserMessage(userMessage, _sessionId)
                    }
                } else {
                    injector.injectOnUserMessage(userMessage, _sessionId)
                }
            } else {
                injector.injectOnUserMessage(userMessage, _sessionId)
            }
            if (!userInjectResult.injectedContext.isEmpty()) {
                skillInfoBuilder.append(userInjectResult.injectedContext)
                skillInfoBuilder.append("\n\n")
            }
        }

        // 注入前端注册的工具列表
        if (let Some(registry) <- _frontendToolRegistry) {
            let frontendTools = registry.getAllTools()
            if (frontendTools.size > 0) {
                skillInfoBuilder.append("【前端可用工具】\n")
                skillInfoBuilder.append("以下工具由前端注册，调用时会通过 SSE 推送到前端执行，请根据用户需求选择合适的工具：\n\n")
                for (tool in frontendTools) {
                    skillInfoBuilder.append("### ${tool.name}\n")
                    if (!tool.title.isEmpty()) {
                        skillInfoBuilder.append("- 标题: ${tool.title}\n")
                    }
                    if (!tool.description.isEmpty()) {
                        skillInfoBuilder.append("- 描述: ${tool.description}\n")
                    }
                    if (!tool.route.isEmpty()) {
                        skillInfoBuilder.append("- 适用页面: ${tool.route}\n")
                    }
                    skillInfoBuilder.append("\n")
                }
            }
        }

        // 注入页面导航信息（基于当前用户 ID 查询的菜单树）
        if (let Some(menuProvider) <- _menuDataProvider) {
            if (!_userId.isEmpty()) {
                let menuTree = menuProvider.getUserMenuTree(_userId)
                if (menuTree.size > 0) {
                    skillInfoBuilder.append("【页面导航信息】\n")
                    skillInfoBuilder.append("当前用户可访问的页面菜单如下。当用户需要操作某个页面时，请引导用户使用前端注册的工具（通过 tools/list 可查看可用工具）来操作这些页面：\n\n")
                    _appendMenuTree(skillInfoBuilder, menuTree, 0)
                    skillInfoBuilder.append("\n")
                }
            }
        }

        return skillInfoBuilder.toString()
    }

    /// 递归将菜单树追加到 StringBuilder（带缩进）
    private func _appendMenuTree(builder: StringBuilder, items: ArrayList<MenuItem>, level: Int64): Unit {
        for (item in items) {
            // 缩进
            var indent = ""
            var i = 0
            while (i < level) {
                indent = indent + "  "
                i++
            }
            // 输出菜单项
            if (item.path.isEmpty()) {
                builder.append("${indent}- ${item.title}\n")
            } else {
                builder.append("${indent}- ${item.title} (path: ${item.path})\n")
            }
            // 递归子菜单
            if (item.children.size > 0) {
                _appendMenuTree(builder, item.children, level + 1)
            }
        }
    }

    /**
     * 将技能转换为 JSON 对象
     * 返回格式符合 MCP 协议标准，使用 inputSchema 字段
     */
    private func skillToJson(skill: Skill): JsonObject {
        let description = skill.description
        let name = skill.name
        
        // 构建 inputSchema（符合 MCP 协议标准）
        let properties = JsonObject()
        let metadata = skill.metadata
        let keys = metadata.keys()
        for (key in keys) {
            if (let Some(value) <- metadata.get(key)) {
                // 创建参数描述对象
                let paramObj = JsonObject()
                paramObj.put("type", JsonString("string"))
                paramObj.put("description", JsonString(value))
                properties.put(key, paramObj)
            }
        }
        
        let inputSchema = JsonObject()
        inputSchema.put("type", JsonString("object"))
        inputSchema.put("properties", properties)
        inputSchema.put("additionalProperties", JsonBool(false))
        
        let toolObj = JsonObject()
        toolObj.put("name", JsonString(name))
        toolObj.put("description", JsonString(description))
        toolObj.put("inputSchema", inputSchema)
        
        // 添加额外信息
        if (skill.license.isSome()) {
            toolObj.put("license", JsonString(skill.license.getOrThrow()))
        }
        
        if (skill.compatibility.isSome()) {
            toolObj.put("compatibility", JsonString(skill.compatibility.getOrThrow()))
        }
        
        return toolObj
    }

    /**
     * 将 JSON 值转换为字符串
     */
    private func valueToString(value: JsonValue): String {
        if (value is JsonString) {
            return value.asString().getValue()
        } else if (value is JsonInt) {
            return value.asInt().getValue().toString()
        } else if (value is JsonFloat) {
            return value.asFloat().getValue().toString()
        } else if (value is JsonBool) {
            return value.asBool().getValue().toString()
        } else if (value is JsonNull) {
            return "null"
        } else {
            return value.toString()
        }
    }

    /**
     * 未登录时的确定性响应：不调用模型，直接给出提示与登录页链接。
     *
     * 沿用既有 completion.values 结构 —— 前端 eventStream.ts 的 response.completed
     * 分支在本轮无文本 delta 时会把 values 拼成气泡，TinyRobotChat 的 linkify
     * 会把其中的登录 URL 渲染成可点击链接。链路两侧均已就位，无需前端改动。
     */
    private func buildLoginRequiredResponse(requestIdOpt: Option<JsonValue>): String {
        var baseUrl = "http://localhost:3031"
        if (let Some(url) <- getVariable("FRONTEND_URL")) {
            if (!url.isEmpty()) {
                baseUrl = url
            }
        }
        // FRONTEND_LOGIN_PATH 自带前导斜杠，baseUrl 若以斜杠结尾就去掉它，避免拼出双斜杠。
        let loginUrl = if (baseUrl.endsWith("/")) {
            baseUrl + "vue-pro/login"
        } else {
            baseUrl + FRONTEND_LOGIN_PATH
        }
        LogUtils.info("[WebMCPProtocol] login-required short-circuit, redirect to ${loginUrl}")

        let values = JsonArray()
        values.add(JsonString("请先登录后继续使用。登录链接：${loginUrl}"))
        let completion = JsonObject()
        completion.put("values", values)
        completion.put("total", JsonInt(1))
        completion.put("hasMore", JsonBool(false))
        let result = JsonObject()
        result.put("completion", completion)
        return createSuccessResponse(result, requestIdOpt)
    }

    /**
     * 创建成功响应
     */
    private func createSuccessResponse(result: JsonObject, requestIdOpt: Option<JsonValue>): String {
        let response = JsonObject()
        response.put("jsonrpc", JsonString("2.0"))
        response.put("result", result)
        
        if (requestIdOpt.isSome()) {
            response.put("id", requestIdOpt.getOrThrow())
        }
        
        return response.toString()
    }

    /**
     * 创建错误响应
     */
    private func createErrorResponse(message: String, requestIdOpt: Option<JsonValue>): String {
        let error = JsonObject()
        error.put("code", JsonInt(-32603))
        error.put("message", JsonString(message))
        
        let response = JsonObject()
        response.put("jsonrpc", JsonString("2.0"))
        response.put("error", error)
        
        if (requestIdOpt.isSome()) {
            response.put("id", requestIdOpt.getOrThrow())
        }
        
        LogUtils.error("WebMCP error response: ${message}")
        return response.toString()
    }
    
    private func createErrorResponse(message: String): String {
        return createErrorResponse(message, None)
    }
}
