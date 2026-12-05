package magic.app

import magic.app.core.server.HTTPServer
import magic.app.core.router.Router
import magic.app.registry.AutoRouteRegistry
import magic.app.core.middleware.{Middleware, OperateLogMiddleware}
import magic.app.core.log.{LoggerFactory, Logger}
import magic.app.core.cache.{CacheManager, CacheConfig}
import magic.app.core.database.{DatabaseConnection, DatabaseConfig, DatabaseConnectionPool}
import magic.app.middlewares.auth.{DeserializeUserMiddleware, RequirePermissionMiddleware}
import magic.app.middlewares.permission.RowLevelPermissionMiddleware
import magic.app.middlewares.CORSMiddleware
import magic.app.services.uctoo.{PermissionsService, UserHasRolesService, RoleHasPermissionService, UctooSessionService, UctooPermissionProvider, ConfigService}
import magic.app.services.uctoo.{EffectivePermissionResolver, AgentToolPermissionGate}
import magic.app.services.uctoo.{AgentsService, AgentInstanceService}
import magic.app.utils.auth.{JWTUtil, CookieUtil}
import magic.app.routes.skill.SkillRoutes
import magic.app.routes.tool.ToolRoutes
import magic.app.routes.webmcp.WebMCPRoutes
import magic.app.routes.uctoo.ai.AIRoutes
import magic.app.routes.aip.AipRoute
import magic.app.routes.mcpopen.McpOpenRoutes
import magic.app.controllers.uctoo.mcpopen.McpOpenController
import magic.app.services.mcp.McpOpenService
import magic.tool.{ToolDispatcher, BuiltinToolsRegistry, SimpleToolManager}
// Ch13.4：人在回路审批结果落库。审批工具在 tool 层产出 ApprovalDecisionRecord 快照，
// 组合根在此把「写入 agent_approvals」的实现注入给它（同 v15 决策点校验的回调注入模式，
// 避免 tool.webmcp → app.services.uctoo 的反向依赖）。
import magic.tool.webmcp.{WebRequestApprovalTool, ApprovalDecisionRecord}
import magic.app.services.uctoo.AgentApprovalsService
import magic.app.services.tool.ToolAuditService
import magic.app.services.uctoo.OperateLogService
import magic.app.services.ops.{RuntimeLogService, RuntimeCapabilityCollector}
import magic.config.{Config as AppConfig}
import magic.app.models.uctoo.ConfigPO
// 提示词可视化配置（组合根注入，避免 compactor 反向依赖 config；见 PromptConfig 类注释）
import magic.compactor.PromptConfig
import magic.core.skill.SkillManager
import magic.skill.CompositeSkillToolManager
import magic.skill.application.{ProgressiveSkillLoader, SkillManagementService}
import magic.skill.domain.models.{SecurityPolicy, ResourceLimits}
import magic.log.LogUtils
import magic.model.ModelManager
import magic.model.LazyChatModel
import magic.model.channel.{ChannelService, ChannelRegistry, ChannelProbe, PluginAdapterBridge}
// 启动卡死定位：stdout 走 4KB 缓冲管道，被 kill 时尾部整段丢失；
// traceStartup 直接落盘 logs/startup-trace.txt，给「最后一条执行到的语句」。
import magic.utils.traceStartup
import magic.core.model.ChatModel
import magic.app.services.crontab.SchedulerEngine
import magic.app.services.crontab.model.SchedulerStatus
// 依赖倒置：LRT 需要"新建 crontab 后注册进引擎"，但 lrt 不能反向 import crontab
// （crontab.executor -> lrt 已存在，反向即成包环）。故由组合根在这里注入实现。
import magic.app.services.lrt.LrtScheduleBridge
import magic.app.services.bridge.SddScheduleBridge
import magic.app.dao.uctoo.{CrontabDAO, CrontabLogDAO, CrontabTaskRegistryDAO}
import magic.plugins.hello.HelloPlugin
import magic.plugins.doc_helper.{DocHelperPlugin, DocHelperRoute}
import magic.plugins.GeneratedPluginAnchors // L1 自动反射锚点（build-sync 数据驱动生成，新插件上线零框架改动）
import std.convert.*
import std.collection.ArrayList
import std.env.{getWorkingDirectory, getVariable}
import std.fs.*
import stdx.encoding.json.JsonObject
import std.fs.Path
import std.database.sql.DriverManager
import f_orm.*
import f_config.Config
import f_orm.wrap.ORMConfig
import pgsql.PostgresDriver // 导入 PostgreSQL 驱动
import magic.core.agent.{AgentLoadManager, AgentLoader} // 导入 Agent 加载模块
import magic.app.services.sync.SyncManager // 导入同步管理器
import magic.app.services.sync.model.TriggerSource // 导入同步触发源
import magic.app.services.uctoo.ConfigSyncHandler // 导入配置同步处理器
import magic.app.services.uctoo.EnvFileService // 配置同步的 .env 路径来源
import magic.app.routes.uctoo.sync.SyncRoute // 导入同步路由
import magic.app.services.billing.{BillingEventHandler, QuotaCheckHandler} // 导入计费事件处理器
import magic.app.services.bridge.{WebSocketEventBridge, AgentRuntimeBridge, LrtEventBridge} // 导入桥接层
import magic.app.services.bridge.AgentPersistenceEventHandler // 导入持久化事件处理器
import magic.plugin.{PluginHostManager, PluginRegistry, PluginLoader, PluginEventBus, PluginRouteScanner, SkillBridge, PluginAgentTools, PluginInspectTool, PluginActivateTool, PluginDeactivateTool, PluginRefreshTool, PluginSyncBridge, LlmChannelAgentTools, LlmChannelListTool, LlmChannelTestTool, LlmChannelProbeTool, LlmChannelSwitchTool, LightweightDepHelper} // 导入插件系统（含轻量化方案宿主侧助手）
import std.core.Duration

/**
 * 从 cjpm.toml 读取 package.version 字段，供健康检查/应用信息端点使用。
 * 解析失败时返回默认值 "0.0.0"，避免阻塞 runtime 启动。
 */
func getVersionFromCjpm(): String {
    let cjpmPath = Path("./cjpm.toml")
    if (exists(cjpmPath)) {
        try {
            let contentBytes = File.readFrom(cjpmPath)
            let content = String.fromUtf8(contentBytes)
            let lines = content.split('\n')
            for (line in lines) {
                if (line.trimAscii().startsWith("version = ")) {
                    let versionPart = line.trimAscii()["version = ".size..]
                    let version = versionPart.trimAscii().replace("\"", "")
                    return version
                }
            }
        } catch (e: Exception) {
            LogUtils.warn("Application", "Failed to read version from cjpm.toml: ${e.message}")
        }
    }
    return "0.0.0"
}

public class Application {
    private var server: HTTPServer
    private var router: Router = Router()
    private var logger: Logger
    private var dbPool: DatabaseConnectionPool
    private var cacheManager: CacheManager
    private let _skillManager: SkillManager
    private let _progressiveSkillLoader: ProgressiveSkillLoader
    private let _skillInstallPath: String
    private var _chatModel: Option<ChatModel> = None
    private var schedulerEngineInitialized: Bool = false
    private var _agentLoadManager: AgentLoadManager
    private var _pluginManager: Option<PluginHostManager> = None // 插件系统总控（阶段一双轨接入）
    private let _requestTimeout: Duration  // 请求超时时间
    /**
     * P3-T25：能力交集解析器。由组合根创建并**共享**给中间件与工具闸门
     * ——两者必须共用同一实例，否则 60s 缓存无法在两侧命中。
     */
    private let _effectivePermissionResolver: EffectivePermissionResolver

    /**
     * P3-T25：创建能力交集解析器（HTTP / HTTPS 两个 init 重载共用）。
     *
     * 每个 Application 实例内**必须只有一份** resolver：中间件（路由级）
     * 与工具闸门（工具级）共用同一实例，60s 缓存才能在两侧命中，
     * 否则会出现「中间件已失效、工具侧仍用旧缓存」的不一致。
     */
    private static func createEffectivePermissionResolver(): EffectivePermissionResolver {
        EffectivePermissionResolver(
            UserHasRolesService(),
            RoleHasPermissionService(),
            AgentsService(),
            AgentInstanceService()
        )
    }

    // 默认超时时间：120秒（2分钟）
    private static var DEFAULT_REQUEST_TIMEOUT: Duration = Duration.second * 120
    
    public init(port: Int32, host: String) {
        this(port, host, DEFAULT_REQUEST_TIMEOUT)
    }
    
    public init(port: Int32, host: String, requestTimeout: Duration) {
        logger = LoggerFactory.getInstance().getLogger("uctoo.app")
        this._requestTimeout = requestTimeout

        // P3-T25：能力交集解析器在此创建，供中间件（路由级）与工具闸门（工具级）
        // 共用同一实例 —— 两处共用才能命中同一份 60s 缓存。
        this._effectivePermissionResolver = Application.createEffectivePermissionResolver()

        // §11.3 磁盘水位告警出口注入：magic.log 不反向依赖桥接层（避免包环），
        // 由组合根把 LrtEventBridge.pushMonitorAlert 挂上去。系统级告警无会话，
        // sessionId 传空 → dispatch 仅走 WebSocket 广播。
        LogUtils.setWatermarkAlerter({ msg: String, used: Int64, limit: Int64 =>
            LrtEventBridge.instance.pushMonitorAlert(
                "", "", "", "log_disk_watermark",
                Float64(used), Float64(limit), "warning", msg, 0, ""
            )
        })

        let dbConfig = DatabaseConfig.fromEnv()
        let databaseUrl = dbConfig.url
        LogUtils.info("Database URL: ${databaseUrl}")
        
        // 手动注册 PostgreSQL 驱动
        try {
            let driver = DriverManager.getDriver("postgres")
            if (driver.isNone()) {
                let pgDriver = PostgresDriver()
                DriverManager.register("postgres", pgDriver)
            }
        } catch (e: Exception) {
            LogUtils.error("Failed to register PostgreSQL driver: ${e.message}")
        }
        
        // 使用 ORM.initialize() 初始化 ORM
        try {
            LogUtils.info("Attempting to initialize ORM")
            ORM.initialize()
            LogUtils.info("ORM initialized successfully")
            // 测试ORM连接
            let connection = ORM.connection()
            LogUtils.info("Successfully connected to database")
            connection.close()
        } catch (e: Exception) {
            LogUtils.error("Failed to initialize ORM: ${e.message}")
            LogUtils.info("Database features will be disabled")
        }
        
        // Log ORM status after initialization
        try {
            let testConnection = ORM.connection()
            testConnection.close()
        } catch (e: Exception) {
            LogUtils.warn("ORM connection failed after initialization: ${e.message}")
        }
        dbPool = DatabaseConnectionPool.getInstance(dbConfig)

        let cacheConfig = CacheConfig.fromEnv()
        cacheManager = CacheManager.getInstance(cacheConfig)

        _skillManager = CompositeSkillToolManager()

        let currentDir = getWorkingDirectory().toString()
        let skillInstallPath = if (let Some(configuredPath) <- getVariable("SKILL_INSTALL_PATH")) {
            if (!configuredPath.isEmpty()) {
                LogUtils.info("Using SKILL_INSTALL_PATH from environment: ${configuredPath}")
                configuredPath
            } else {
                "${currentDir}/skills"
            }
        } else {
            "${currentDir}/skills"
        }
        _skillInstallPath = skillInstallPath

        let skillDirs = [
            skillInstallPath,
            "${currentDir}/src/examples"
        ]
        _progressiveSkillLoader = ProgressiveSkillLoader(
            skillBaseDirectories: skillDirs,
            defaultSecurityPolicy: SecurityPolicy.default(),
            defaultResourceLimits: ResourceLimits.default()
        )

        try {
            let loadedSkills = _progressiveSkillLoader.loadSkillsToManager(_skillManager)
            LogUtils.info("Successfully loaded ${loadedSkills.size} skills from directories")
        } catch (ex: Exception) {
            LogUtils.error("Failed to load skills: ${ex.message}")
        }

        // Plan A（2026-10-14）：默认聊天通道的真相唯一来自 DB llm_channel.is_default。
        // 已彻底移除 .env 的 MODEL_* 兜底（大模型通道配置统一由 llm_channel 表承载，
        // api_key 经 web 管理界面加密写入 llm_channel.api_key）。断库逃生舱改为内置种子通道
        // 断库逃生舱改为内置种子通道；播种时的默认取 deepseek（2026-10-16 起不再偏袒 arcbench，
        // 详见 ChannelService.seedIfEmpty），进库后一律以 llm_channel.is_default 为准。
        let envModelSpec = ""
        LogUtils.info("Chat default source=DB(llm_channel.is_default); .env MODEL_CONFIG fallback removed")
        // T010：构造永不抛错，真实 ChatModel 在请求边界解析。
        // 哨兵 DB_DEFAULT_SPEC 表示「取 DB 默认通道」；无 .env 兜底（fallbackSpec 为空）。
        _chatModel = Some(LazyChatModel(LazyChatModel.DB_DEFAULT_SPEC, fallbackSpec: envModelSpec))
        LogUtils.info("Chat model resolver (lazy, DB-default) prepared")

        // T010/M2：启动装配通道注册表（DB 优先，空/失败退化为内置种子，保证断库仍可用 V7）。
        // 与 LazyChatModel 配合：注册表就绪后，下一请求按注册表解析真实通道实例。
        try {
            ChannelService.shared().seedIfEmpty()
            ChannelRegistry.shared().load()
            ChannelService.shared().loadRouteRules()
            // T030：把通道服务注入 Agent 工具，并按 config 表开关决定 Agent 能否自动切通道
            injectChannelAgentTools()
            LogUtils.info("ChannelRegistry bootstrap done: ${ChannelRegistry.shared().listSnapshots().size} channels, default=${ChannelRegistry.shared().getDefaultCode()}")
        } catch (e: Exception) {
            LogUtils.error("ChannelRegistry bootstrap failed (lazy resolution will fall back to legacy providers): ${e.message}")
        }

        // T011 / T042-H：兜底定时轮询（事件总线覆盖不到的写路径 → 兜底刷新，满足 V1）。
        // 实现收敛到顶层 startChannelRegistryPoller()，两个 init 重载共用一份。
        startChannelRegistryPoller()

        // T026 / T042：周期健康探活调度（周期见 AppConfig.channelProbeInterval，
        // 默认 1 小时）。实现收敛到顶层 startChannelProbeScheduler()，两个 init 重载共用一份。
        startChannelProbeScheduler()

        // 初始化并加载 Agent
        let agentsDirs = [
            "${currentDir}/agents",
            "${currentDir}/src/agents",
            "${currentDir}/AGENTS.md"
        ]
        _agentLoadManager = AgentLoadManager("${currentDir}")
        _agentLoadManager.loadFromDirs(agentsDirs)
        LogUtils.info("Agent definitions loaded from agents.md")

        // 打印加载的主 Agent 信息
        match (_agentLoadManager.getMainAgent()) {
            case Some(mainAgent) =>
                LogUtils.info("Main Agent loaded: ${mainAgent.name}, type: ${mainAgent.agentType.toString()}")
            case None =>
                LogUtils.warn("No main agent found in agents.md")
        }

        server = HTTPServer(port, host, _requestTimeout)
        setupMiddlewares()
        setupRoutes()
        
        // 初始化同步管理器
        let agentBasePath = getVariable("SYNC_AGENT_BASE_PATH").getOrDefault({ => "./" })
        let skillBasePath = getVariable("SYNC_SKILL_BASE_PATH").getOrDefault({ => "./skills" })
        let syncManager = SyncManager.initialize(agentBasePath, skillBasePath)
        // 组合根注入 config handler：避免 sync 顶层包反向 import uctoo 形成包循环依赖。
        syncManager.registerHandler("config", ConfigSyncHandler(envFilePath: EnvFileService().getEnvFilePath()))
        LogUtils.info("SyncManager initialized with agentBasePath: ${agentBasePath}, skillBasePath: ${skillBasePath}")

        // 启动同步：**单 spawn 块内串行完成两件事**（T-025：config 已注册进 SyncManager）
        //
        // ① syncAll(Startup)                    —— 唯一编排路径，覆盖 agent / agent_skill / config
        // ② ConfigSyncHandler.reconcileStartup() —— N1 启动全量对账
        //                                          **必须在 ① 的逐键投影全部完成后执行**
        //
        // ⚠️ 两步必须同块串行：拆成多个 spawn 会让对账与投影并行，
        //    被复位的 pending_restart 会被随后完成的投影再次置 true ⇒ N1 竞态复发。
        spawn {
            // ① 唯一编排路径
            try {
                let result = SyncManager.instance?.syncAll(TriggerSource.Startup)
                match (result) {
                    case Some(batchResult) =>
                        LogUtils.info("Initial sync completed - total:${batchResult.totalCount}, success:${batchResult.successCount}, failed:${batchResult.failedCount}")
                    case None =>
                        LogUtils.warn("SyncManager not initialized, skipping initial sync")
                }
            } catch (e: Exception) {
                LogUtils.error("Initial sync failed: ${e.message}")
            }

            // ② N1 启动全量对账：必须在上面的逐键投影全部完成后串行执行
            if (!ConfigSyncHandler.reconcileStartup()) {
                LogUtils.warn("Config startup reconcile did not complete")
            }
        }

        LogUtils.info("Application init complete")
    }
    
    /// HTTPS构造函数
    public init(port: Int32, host: String, certPath: String, keyPath: String) {
        this(port, host, certPath, keyPath, DEFAULT_REQUEST_TIMEOUT)
    }
    
    public init(port: Int32, host: String, certPath: String, keyPath: String, requestTimeout: Duration) {
        logger = LoggerFactory.getInstance().getLogger("uctoo.app")
        this._requestTimeout = requestTimeout

        // P3-T25：HTTPS 分支同样必须初始化能力交集解析器
        // —— `private let` 字段在所有 init 路径上都要完成初始化，
        // 且该分支的 setupMiddlewares() 也要用同一实例（缓存一致性）。
        this._effectivePermissionResolver = Application.createEffectivePermissionResolver()

        let dbConfig = DatabaseConfig.fromEnv()
        let databaseUrl = dbConfig.url
        LogUtils.info("Database URL: ${databaseUrl}")
        
        // 手动注册 PostgreSQL 驱动
        try {
            let driver = DriverManager.getDriver("postgres")
            if (driver.isNone()) {
                let pgDriver = PostgresDriver()
                DriverManager.register("postgres", pgDriver)
                LogUtils.info("PostgreSQL driver registered manually")
            } else {
                LogUtils.info("PostgreSQL driver already registered")
            }
        } catch (e: Exception) {
            LogUtils.error("Failed to register PostgreSQL driver: ${e.message}")
        }
        
        // 初始化ORM
        try {
            LogUtils.info("Attempting to initialize ORM")
            ORM.initialize()
            LogUtils.info("ORM initialized successfully")
            let connection = ORM.connection()
            LogUtils.info("Successfully connected to database")
            connection.close()
        } catch (e: Exception) {
            LogUtils.error("Failed to initialize ORM: ${e.message}")
        }
        
        dbPool = DatabaseConnectionPool.getInstance(dbConfig)
        let cacheConfig = CacheConfig.fromEnv()
        cacheManager = CacheManager.getInstance(cacheConfig)
        _skillManager = CompositeSkillToolManager()

        let currentDir = getWorkingDirectory().toString()
        let skillInstallPath = if (let Some(configuredPath) <- getVariable("SKILL_INSTALL_PATH")) {
            if (!configuredPath.isEmpty()) {
                LogUtils.info("Using SKILL_INSTALL_PATH from environment: ${configuredPath}")
                configuredPath
            } else {
                "${currentDir}/skills"
            }
        } else {
            "${currentDir}/skills"
        }
        _skillInstallPath = skillInstallPath

        let skillDirs = [
            skillInstallPath,
            "${currentDir}/src/examples"
        ]
        _progressiveSkillLoader = ProgressiveSkillLoader(
            skillBaseDirectories: skillDirs,
            defaultSecurityPolicy: SecurityPolicy.default(),
            defaultResourceLimits: ResourceLimits.default()
        )

        try {
            let loadedSkills = _progressiveSkillLoader.loadSkillsToManager(_skillManager)
            LogUtils.info("Successfully loaded ${loadedSkills.size} skills from directories")
        } catch (ex: Exception) {
            LogUtils.error("Failed to load skills: ${ex.message}")
        }

        // Plan A（2026-10-14）：默认聊天通道的真相唯一来自 DB llm_channel.is_default。
        // 已彻底移除 .env 的 MODEL_* 兜底（大模型通道配置统一由 llm_channel 表承载，
        // api_key 经 web 管理界面加密写入 llm_channel.api_key）。断库逃生舱改为内置种子通道
        // 断库逃生舱改为内置种子通道；播种时的默认取 deepseek（2026-10-16 起不再偏袒 arcbench，
        // 详见 ChannelService.seedIfEmpty），进库后一律以 llm_channel.is_default 为准。
        let envModelSpec = ""
        LogUtils.info("Chat default source=DB(llm_channel.is_default); .env MODEL_CONFIG fallback removed")
        // T010：构造永不抛错，真实 ChatModel 在请求边界解析。
        // 哨兵 DB_DEFAULT_SPEC 表示「取 DB 默认通道」；无 .env 兜底（fallbackSpec 为空）。
        _chatModel = Some(LazyChatModel(LazyChatModel.DB_DEFAULT_SPEC, fallbackSpec: envModelSpec))
        LogUtils.info("Chat model resolver (lazy, DB-default) prepared")

        // T010/M2：启动装配通道注册表（DB 优先，空/失败退化为内置种子，保证断库仍可用 V7）。
        // 与 LazyChatModel 配合：注册表就绪后，下一请求按注册表解析真实通道实例。
        try {
            ChannelService.shared().seedIfEmpty()
            ChannelRegistry.shared().load()
            ChannelService.shared().loadRouteRules()
            // T030：把通道服务注入 Agent 工具，并按 config 表开关决定 Agent 能否自动切通道
            injectChannelAgentTools()
            LogUtils.info("ChannelRegistry bootstrap done: ${ChannelRegistry.shared().listSnapshots().size} channels, default=${ChannelRegistry.shared().getDefaultCode()}")
        } catch (e: Exception) {
            LogUtils.error("ChannelRegistry bootstrap failed (lazy resolution will fall back to legacy providers): ${e.message}")
        }

        // T011 / T042-H：兜底定时轮询（事件总线覆盖不到的写路径 → 兜底刷新，满足 V1）。
        // 实现收敛到顶层 startChannelRegistryPoller()，两个 init 重载共用一份。
        startChannelRegistryPoller()

        // T026 / T042：周期健康探活调度（周期见 AppConfig.channelProbeInterval，
        // 默认 1 小时）。实现收敛到顶层 startChannelProbeScheduler()，两个 init 重载共用一份。
        startChannelProbeScheduler()

        // 初始化并加载 Agent
        let agentsDirs = [
            "${currentDir}/agents",
            "${currentDir}/src/agents",
            "${currentDir}/AGENTS.md"
        ]
        _agentLoadManager = AgentLoadManager("${currentDir}")
        _agentLoadManager.loadFromDirs(agentsDirs)
        LogUtils.info("Agent definitions loaded from agents.md")
        
        // 打印加载的主 Agent 信息
        match (_agentLoadManager.getMainAgent()) {
            case Some(mainAgent) =>
                LogUtils.info("Main Agent loaded: ${mainAgent.name}, type: ${mainAgent.agentType.toString()}")
            case None =>
                LogUtils.warn("No main agent found in agents.md")
        }

        // 使用HTTPS服务器
        server = HTTPServer(port, host, certPath, keyPath, _requestTimeout)
        
        setupMiddlewares()
        setupRoutes()
        
        // 初始化同步管理器
        let agentBasePath = getVariable("SYNC_AGENT_BASE_PATH").getOrDefault({ => "./" })
        let skillBasePath = getVariable("SYNC_SKILL_BASE_PATH").getOrDefault({ => "./skills" })
        let syncManager = SyncManager.initialize(agentBasePath, skillBasePath)
        // 组合根注入 config handler：避免 sync 顶层包反向 import uctoo 形成包循环依赖。
        syncManager.registerHandler("config", ConfigSyncHandler(envFilePath: EnvFileService().getEnvFilePath()))
        LogUtils.info("SyncManager initialized with agentBasePath: ${agentBasePath}, skillBasePath: ${skillBasePath}")

        // 启动同步：**单 spawn 块内串行完成两件事**（T-025：config 已注册进 SyncManager）
        //
        // ① syncAll(Startup)                    —— 唯一编排路径，覆盖 agent / agent_skill / config
        // ② ConfigSyncHandler.reconcileStartup() —— N1 启动全量对账
        //                                          **必须在 ① 的逐键投影全部完成后执行**
        //
        // ⚠️ 两步必须同块串行：拆成多个 spawn 会让对账与投影并行，
        //    被复位的 pending_restart 会被随后完成的投影再次置 true ⇒ N1 竞态复发。
        spawn {
            // ① 唯一编排路径
            try {
                let result = SyncManager.instance?.syncAll(TriggerSource.Startup)
                match (result) {
                    case Some(batchResult) =>
                        LogUtils.info("Initial sync completed - total:${batchResult.totalCount}, success:${batchResult.successCount}, failed:${batchResult.failedCount}")
                    case None =>
                        LogUtils.warn("SyncManager not initialized, skipping initial sync")
                }
            } catch (e: Exception) {
                LogUtils.error("Initial sync failed: ${e.message}")
            }

            // ② N1 启动全量对账：必须在上面的逐键投影全部完成后串行执行
            if (!ConfigSyncHandler.reconcileStartup()) {
                LogUtils.warn("Config startup reconcile did not complete")
            }
        }

        LogUtils.info("Application init complete")
    }

    private func setupMiddlewares(): Unit {
        // 0. CORS 中间件 - 处理跨域请求
        let corsMiddleware = CORSMiddleware()
        server.use(corsMiddleware)
        
        let jwtSecret = AppConfig.jwtSecret

        // 创建JWT工具和Cookie工具
        let jwtUtil = JWTUtil(jwtSecret, 1728000, 6048000)  // access_token: 20天, refresh_token: 70天
        let cookieUtil = CookieUtil(true, None<String>)
        let sessionService = UctooSessionService()

        // 1. Token反序列化中间件 - 解析Token但不阻止请求
        let deserializeUserMiddleware = DeserializeUserMiddleware(jwtUtil, sessionService, cookieUtil)
        server.use(deserializeUserMiddleware)

        // 2. V4标准RBAC权限检查中间件 - 检查用户权限
        let permissionsService = PermissionsService()
        let userHasRolesService = UserHasRolesService()
        let roleHasPermissionService = RoleHasPermissionService()
        let requirePermissionMiddleware = RequirePermissionMiddleware(
            permissionsService,
            userHasRolesService,
            roleHasPermissionService,
            // P3-T27：仅 agent_instance 主体启用能力交集判定；
            // 人类 / agent_service 路径完全绕过，行为与接入前一致。
            // 带 ! 的可选参数必须用命名实参传入（不带 !）
            effectivePermissionResolver: Some(this._effectivePermissionResolver)
        )
        server.use(requirePermissionMiddleware)

        // 3. 行级数据权限中间件 - 检查数据行级别的访问控制
        let rowLevelPermissionMiddleware = RowLevelPermissionMiddleware("entity")
        server.use(rowLevelPermissionMiddleware)

        // 4. 操作日志中间件 - 记录所有API请求
        let operateLogMiddleware = OperateLogMiddleware()
        server.use(operateLogMiddleware)

        logger.info("Middlewares configured: CORS -> DeserializeUser -> RequirePermission (V4 RBAC) -> RowLevelPermission -> OperateLog")
    }

    private func setupRoutes(): Unit {
        // 注册全局Router引用（供loadRouteFromApp等接口在运行时获取所有路由）
        router.registerAsGlobal()

        // Ch13.4：为 `web_request_approval` 注入「审批结果写入 agent_approvals」的实现。
        // 与 v15 注入决策点校验器同构：工具在 tool 层只产出 ApprovalDecisionRecord 快照，
        // 由宿主在此提供真正落库的一侧，从而不新增 tool.webmcp → app.services.uctoo 的反向依赖。
        // 刻意放在路由注册**之前**且不受 ChatModel 是否配置影响：
        // 审批可能经 WS 聊天、WebMCP、Agent 自运行等不同通道触发，任何一条都要能落库。
        let approvalsService = AgentApprovalsService()
        WebRequestApprovalTool.setApprovalRecorder({ record: ApprovalDecisionRecord =>
            approvalsService.recordDecision(record)
        })
        LogUtils.info("Approval decision recorder wired into web_request_approval (Ch13.4)")
        
        // 使用自动路由注册器注册所有路由
        let routeRegistry = AutoRouteRegistry(router)
        routeRegistry.registerAllRoutes()
        
        // 注册技能管理路由（独立，不与CRUD混合）
        let skillManagementService = SkillManagementService()
        let skillRoutes = SkillRoutes(
            router,
            _skillManager,
            skillManagementService,
            _progressiveSkillLoader
        )
        skillRoutes.register()
        
        // 注册工具管理路由
        let userHasRolesService = UserHasRolesService()
        let roleHasPermissionService = RoleHasPermissionService()
        let permissionProvider = UctooPermissionProvider(userHasRolesService, roleHasPermissionService)
        let operateLogService = OperateLogService()
        let toolAuditService = ToolAuditService(operateLogService)
        let toolManager = SimpleToolManager()
        BuiltinToolsRegistry.registerAll(toolManager)
        // 插件系统自引用工具（PS-T010；PluginManager 延迟注入，见下方插件系统启动段）
        toolManager.addTool(PluginInspectTool())
        toolManager.addTool(PluginActivateTool())
        toolManager.addTool(PluginDeactivateTool())
        // T025：运行时增量发现（新增 skills/<name>/ 后免重启，工具为手动入口）
        toolManager.addTool(PluginRefreshTool())
        // 大模型通道工具（T030；ChannelService 延迟注入 + 自动切换开关，见下方通道系统启动段）
        toolManager.addTool(LlmChannelListTool())
        toolManager.addTool(LlmChannelTestTool())
        toolManager.addTool(LlmChannelProbeTool())
        toolManager.addTool(LlmChannelSwitchTool())
        let toolDispatcher = ToolDispatcher(
            toolManager,
            permissionProvider,
            toolAuditService,
            // P3-T28：工具级能力交集闸门（仅 agent_instance 主体生效）。
            // 经 AgentCapabilityProvider 接口注入，避免 magic.tool 反向依赖
            // magic.app.services.uctoo 造成包循环依赖。
            agentCapabilityProvider: Some(AgentToolPermissionGate(this._effectivePermissionResolver))
        )
        let toolRoutes = ToolRoutes(router, toolDispatcher)
        toolRoutes.register()
        LogUtils.info("Tool routes registered successfully")
        
        // 注册聊天相关路由（ChatModel 配置错误时跳过，仅禁用 AI 聊天功能，框架其余部分照常运行）
        if (let Some(chatModel) <- _chatModel) {
            // 注册 WebMCP 路由（支持前端 webmcp-sdk 通信，真正的 agent 聊天链路）
            let webmcpRoutes = WebMCPRoutes(router, _skillManager, chatModel, _agentLoadManager)
            webmcpRoutes.register()
            LogUtils.info("WebMCP routes registered successfully")

            // 注册 WebMCP WebSocket 路由（需要特殊处理）
            let webmcpController = webmcpRoutes.getController()
            server.registerWebSocketRoute("/api/v1/uctoo/webmcp/mcp", webmcpController.handleConnection)
            server.registerWebSocketRoute("/api/v1/webmcp/mcp", webmcpController.handleConnection)

            // 注册 AI 聊天路由（OpenAI 兼容 API）
            let aiRoutes = AIRoutes(router, _skillManager, chatModel)
            aiRoutes.register()
            LogUtils.info("AI routes registered successfully")
        } else {
            LogUtils.warn("Chat routes skipped (AI features disabled): no usable default channel in llm_channel (configure api_key + set is_default via web UI)")
            println("WARN: Chat routes skipped - AI features disabled until a default llm_channel is configured. Other framework features work normally.")
        }
        
        // 注册同步管理路由
        let syncRoute = SyncRoute(router)
        syncRoute.register()
        LogUtils.info("Sync routes registered successfully")
        
        // 注册 MCP 开放服务路由（天眼查等外部 MCP 统一调用入口）
        let mcpOpenService = McpOpenService()
        let mcpOpenController = McpOpenController(mcpOpenService)
        let mcpOpenRoutes = McpOpenRoutes(router, mcpOpenController)
        mcpOpenRoutes.register()
        LogUtils.info("MCP open routes registered successfully")
        
        // 注册 AIP 智能体互联路由
        let aipRoute = AipRoute(router)
        aipRoute.register()
        LogUtils.info("AIP routes registered successfully")
        
        // 注册健康检查和应用信息接口（version 从 cjpm.toml 读取）
        let runtimeVersion = getVersionFromCjpm()
        router.get("/api/v1/health", { req, res =>
            var schedulerJson = "\"scheduler\":{\"running\":false}"
            match (SchedulerEngine.instance) {
                case Some(engine) =>
                    let status = engine.getStatus()
                    schedulerJson = "\"scheduler\":{\"running\":${status.isRunning},\"totalTasks\":${status.totalTasks},\"activeTasks\":${status.activeTasks},\"runningTasks\":${status.runningTasks}}"
                case None =>
                    schedulerJson = "\"scheduler\":{\"running\":false,\"error\":\"not initialized\"}"
            }
            // 暴露 ChatModel 真实可用性（AC-273 / R-41）：不再用 LazyChatModel 是否"拿到一个值"
            // 冒充可用性，改为反映通道注册表与默认通道的真实健康状态。
            var chatModelJson = "\"chatModel\":{\"available\":true}"
            var chatAvailable = false
            var chatDetail = ""
            try {
                let registry = ChannelRegistry.shared()
                if (!registry.isLoaded()) {
                    chatDetail = "通道注册表未加载（无可用模型通道，检查 llm_channel 表与种子配置）"
                } else {
                    match (registry.getDefault()) {
                        case Some(snap) =>
                            if (snap.status == "disabled") {
                                chatDetail = "默认模型通道 ${snap.code} 已被禁用（status=disabled）"
                            } else if (snap.status == "degraded") {
                                chatDetail = "默认模型通道 ${snap.code} 已被探活降级（status=degraded，连续健康探测失败）"
                            } else {
                                chatAvailable = true
                            }
                        case None =>
                            chatDetail = "未配置默认模型通道（llm_channel 中无 is_default=true 的通道）"
                    }
                }
            } catch (e: Exception) {
                chatDetail = "通道可用性评估异常：${e.message}"
            }
            if (!chatAvailable) {
                let safeErrMsg = chatDetail.replace("\"", "\\\"").replace("\n", "\\n").replace("\r", "\\r")
                chatModelJson = "\"chatModel\":{\"available\":false,\"error\":\"${safeErrMsg}\"}"
            }
            res.status(200).json("{\"status\":\"ok\",\"version\":\"${runtimeVersion}\",${schedulerJson},${chatModelJson}}")
        })
        // todo:从cjpm.toml配置文件读取系统信息
        router.get("/api/v1/info", { req, res =>
            res.status(200).json("{\"name\":\"uctoo-backend-v4\",\"version\":\"${runtimeVersion}\",\"language\":\"cangjie\"}")
        })

        // ===== T054 / T055（M2 冻结区豁免 1/2）：运维只读端点 =====
        // 实例化系统运行日志读取服务与环境能力采集器（复用同包唯一实现，R-42）。
        let runtimeLogService = RuntimeLogService()
        let capabilityCollector = RuntimeCapabilityCollector()
        // 启动即采集能力清单并落盘 ./runtime/capabilities.json（失败仅记录，不阻断，spec §5 / R-42）。
        try {
            capabilityCollector.collectAndPersist()
            LogUtils.info("RuntimeCapabilityCollector startup collect done")
        } catch (e: Exception) {
            LogUtils.warn("RuntimeCapabilityCollector", "启动采集失败（不阻断）: ${e.message}")
        }

        // T054：运行系统自身日志读取端点。防目录穿越（参数绝不作为路径）、不查业务表（AC-267/270）。
        router.get("/api/v1/uctoo/ops/logs", { req, res =>
            let file = match (req.queryParam("file")) {
                case Some(f) => f
                case None => ""
            }
            var lines: Int64 = -1
            let linesStr = req.queryParam("lines")
            if (linesStr.isSome()) {
                let parsed = Int64.tryParse(linesStr.getOrThrow())
                if (parsed.isSome()) {
                    lines = parsed.getOrThrow()
                }
            }
            let json = runtimeLogService.readLog(file, lines, -1).toJsonString()
            res.status(200).json(json)
        })

        // T055：系统与环境能力采集端点。复用唯一采集器（R-42）；严禁 Node.js（R-40）。
        router.get("/api/v1/uctoo/ops/env", { req, res =>
            try {
                let json = capabilityCollector.buildOpsResponse()
                res.status(200).json(json)
            } catch (e: Exception) {
                res.status(500).json("{\"ok\":false,\"error\":\"${e.message}\"}")
            }
        })
        
        // 初始化调度引擎
        try {
            let sqlExecutor = ORM.executor()
            let crontabDAO = sqlExecutor as CrontabDAO
            let crontabLogDAO = sqlExecutor as CrontabLogDAO
            let crontabTaskRegistryDAO = sqlExecutor as CrontabTaskRegistryDAO
            if (crontabDAO.isSome() && crontabLogDAO.isSome() && crontabTaskRegistryDAO.isSome()) {
                SchedulerEngine.initialize(crontabDAO.getOrThrow(), crontabLogDAO.getOrThrow(), crontabTaskRegistryDAO.getOrThrow())
                schedulerEngineInitialized = true
                LogUtils.info("SchedulerEngine initialized successfully")

                // 组合根注入：长程任务新建 crontab 行后要立刻注册进引擎，否则只能等进程重启
                // 才被加载（表现：只跑提交时手动触发的首回合）。lambda 体内现取 SchedulerEngine.instance，
                // 因此注册时机早于/晚于实例创建都不影响正确性。
                LrtScheduleBridge.setCrontabReloader({ crontabId: String =>
                    match (SchedulerEngine.instance) {
                        case Some(engine) =>
                            engine.reloadTask(crontabId)
                            LogUtils.info("[main] 调度已注册到引擎: crontabId=${crontabId}")
                        case None =>
                            LogUtils.warn("[main] 调度引擎未初始化，跳过注册: crontabId=${crontabId}")
                    }
                })

                // 组合根注入（取消自动续跑 · 2026-09-23）：
                // LrtPluginExecutor 不再驱动长程任务回合，改为把历史 lrt-* 调度行停掉。
                // 停表要同时做两件事 —— 引擎摘除（本回调）+ 库里置 status=2（执行器内做），
                // 只做前者的话进程重启后会按 status=1 重新注册，自动续跑复活。
                LrtScheduleBridge.setCrontabStopper({ crontabId: String =>
                    match (SchedulerEngine.instance) {
                        case Some(engine) =>
                            engine.removeTask(crontabId)
                            LogUtils.info("[main] 调度已从引擎摘除（停止 LRT 自动续跑）: crontabId=${crontabId}")
                        case None =>
                            LogUtils.warn("[main] 调度引擎未初始化，跳过摘除: crontabId=${crontabId}")
                    }
                })

                // 组合根注入：SDD 六步编排（scheme=sdd）的调度注册/摘除出口。
                // 与 LrtScheduleBridge 同一套依赖倒置机制——crontab.executor 不能反向
                // import crontab（会成环），故由这里把实现注入 bridge 包的函数槽。
                SddScheduleBridge.setCrontabReloader({ crontabId: String =>
                    match (SchedulerEngine.instance) {
                        case Some(engine) =>
                            engine.reloadTask(crontabId)
                            LogUtils.info("[main] SDD 编排调度已注册到引擎: crontabId=${crontabId}")
                        case None =>
                            LogUtils.warn("[main] 调度引擎未初始化，跳过注册: crontabId=${crontabId}")
                    }
                })
                SddScheduleBridge.setCrontabStopper({ crontabId: String =>
                    match (SchedulerEngine.instance) {
                        case Some(engine) =>
                            engine.removeTask(crontabId)
                            LogUtils.info("[main] SDD 编排调度已从引擎摘除: crontabId=${crontabId}")
                        case None =>
                            LogUtils.warn("[main] 调度引擎未初始化，跳过摘除: crontabId=${crontabId}")
                    }
                })
            } else {
                LogUtils.error("Failed to cast SqlExecutor to DAO interfaces")
            }
        } catch (e: Exception) {
            LogUtils.error("Failed to initialize SchedulerEngine: ${e.message}")
        }

        // 注册全局事件处理器（数据流闭环关键步骤）
        try {
            let billingHandler = BillingEventHandler()
            billingHandler.registerGlobalHandlers()
            LogUtils.info("BillingEventHandler registered to EventHandlerManager.global")
        } catch (e: Exception) {
            LogUtils.error("Failed to register BillingEventHandler: ${e.message}")
        }
        
        try {
            let quotaHandler = QuotaCheckHandler()
            quotaHandler.registerGlobalHandlers()
            LogUtils.info("QuotaCheckHandler registered to EventHandlerManager.global")
        } catch (e: Exception) {
            LogUtils.error("Failed to register QuotaCheckHandler: ${e.message}")
        }
        
        try {
            WebSocketEventBridge.instance.registerGlobalHandlers()
            LogUtils.info("WebSocketEventBridge registered to EventHandlerManager.global")
        } catch (e: Exception) {
            LogUtils.error("Failed to register WebSocketEventBridge: ${e.message}")
        }
        
        try {
            let persistenceHandler = AgentPersistenceEventHandler()
            persistenceHandler.registerGlobalHandlers()
            LogUtils.info("AgentPersistenceEventHandler registered to EventHandlerManager.global")
        } catch (e: Exception) {
            LogUtils.error("Failed to register AgentPersistenceEventHandler: ${e.message}")
        }
        
        // 预加载数据库中的 Agent 到运行时
        try {
            let agents = AgentRuntimeBridge.instance.loadAllFromDatabase()
            LogUtils.info("Loaded ${agents.size.toString()} agents from database into runtime")
        } catch (e: Exception) {
            LogUtils.error("Failed to load agents from database: ${e.message}")
        }

        // 插件系统启动（双轨接入：在全部存量路由之后，只追加不修改）
        // 去中心化自动发现：扫描 skills/ 目录子目录的 plugin.yaml，单插件失败不阻断启动
        try {
            let pluginRegistry = PluginRegistry()
            let pluginEventBus = PluginEventBus()
            let pluginSkillBridge = SkillBridge(skillManagementService, _skillManager)
            let pluginLoader = PluginLoader(pluginRegistry)
            let pluginManager = PluginHostManager(
                registry: pluginRegistry,
                loader: pluginLoader,
                eventBus: pluginEventBus,
                skillBridge: pluginSkillBridge,
                pluginsRoot: "./plugins",
                router: Some(router)
            )
            // PluginSyncBridge：订阅生命周期事件，插件运行态回写 agent_skills（须在 loadAll 前 bind）
            // 观测面非控制面：回写失败仅记日志，不阻断插件生命周期
            let pluginSyncBridge = PluginSyncBridge()
            pluginSyncBridge.bind(pluginEventBus)

            // ★ 轻量化方案：L2 动态库轨 DLL 搜索目录一次性设置（design.md §3.3.3 / REQ-LW-002）
            // 在宿主启动早期（首次 PackageInfo.load 之前）调用 SetDllDirectory。
            // Windows 调 kernel32 SetDllDirectoryW，Linux/macOS 设 LD_LIBRARY_PATH/DYLD_LIBRARY_PATH。
            // cordis launchStdio 内部 PATH 注入是子进程级的（L3 轨），这里是宿主进程级（L2 轨），互补。
            try {
                let lwHelper = LightweightDepHelper()
                let hostBin = lwHelper.getHostBinPathOrPanic()
                let ok = lwHelper.setDllSearchDir(hostBin)
                LogUtils.info("[main] L2 DLL 搜索目录初始化: hostBin=${hostBin}, ok=${ok}")
            } catch (e: Exception) {
                LogUtils.warn("[main] L2 DLL 搜索目录初始化跳过（不阻断宿主启动）: ${e.message}")
            }

            let currentDir = getWorkingDirectory().toString()
            let skillDirs = [
                _skillInstallPath,
                "${currentDir}/src/examples"
            ]
            traceStartup("TRACE[main.configureRoutes] >>> call pluginManager.loadAll (scan skills/ + src/examples)")
            let loadResult = pluginManager.loadAll(skillDirs)
            traceStartup("TRACE[main.configureRoutes] <<< pluginManager.loadAll returned: ${loadResult.summary()}")
            this._pluginManager = Some(pluginManager)
            // 注入插件管理器供 Agent 自引用工具调用（plugin_inspect/activate/deactivate）
            PluginAgentTools.setPluginManager(pluginManager)
            // T023：把插件实例解析器注入通道适配器桥，使 protocol=plugin:<name> 的通道
            // 能通过 stdio JSON-RPC 调 L3 插件（模式B）。用函数槽注入而非直接 import
            // magic.plugin —— 避免 channel → plugin → channel 的包循环。
            PluginAdapterBridge.shared().setInstanceResolver({ name =>
                // 实例在 CordisHostManager 上（返回 ?PluginInstance）；
                // PluginHostManager 只暴露 cordisHost()，None = 未启用 L3 进程轨
                match (pluginManager.cordisHost()) {
                    case Some(hostMgr) => hostMgr.getInstance(name)
                    case None => None
                }
            })

            // L1 反射锚点：确保示例插件类被静态链接进本可执行文件
            // （cjpm/LTO 只保留可达代码；L2 动态库加载落地后可移除）
            let _anchorHello = HelloPlugin()
            let _anchorDocHelper = DocHelperPlugin()
            let _anchorDocRoute = DocHelperRoute()
            // skills/ 同步插件的锚点（build-sync 生成的 generated_anchors.cj，
            // entry/routes 数据驱动；新插件上线无需再改 main.cj）
            GeneratedPluginAnchors.touch()

            // 插件轨路由注册（存量 AutoRouteRegistry.registerAllRoutes() 之后）
            traceStartup("TRACE[main.configureRoutes] >>> call routeScanner.scanAndRegister")
            let routeScanner = PluginRouteScanner()
            eprintln("[DIAG] main: about to scanAndRegister")
            routeScanner.scanAndRegister(router, pluginManager)
            eprintln("[DIAG] main: scanAndRegister DONE")
            traceStartup("TRACE[main.configureRoutes] <<< scanAndRegister returned")

            LogUtils.info("Plugin system loaded: ${loadResult.summary()}")
            traceStartup("TRACE[main.configureRoutes] >>> LogUtils.info(Plugin system loaded) done")
            eprintln("[DIAG] main: pluginManager.loadAll RETURNED; next = PluginRouteScanner + server.start")

            // T025：运行时增量发现。启动后新增 skills/<name>/ 目录（或改 plugin.yaml 加条目）
            // 无需重启即可被发现、加载并注册路由。reconcile 内部幂等——已加载的一律跳过，
            // 目录被删掉的插件不卸载（下线走 plugin_deactivate / pluginuninstall）。
            // 间隔由 PLUGIN_RECONCILE_INTERVAL_SECONDS 控制，默认 60s；设 0 关闭周期调谐
            // （此时仍可用 plugin_refresh 工具手动触发）。
            // Int64.parse 对非法输入抛异常，启动关键路径必须 try 兜住：
            // 配错一个 .env 值不该让整个宿主起不来，退回默认 60s 即可。
            var reconcileInterval: Int64 = 60
            match (getVariable("PLUGIN_RECONCILE_INTERVAL_SECONDS")) {
                case Some(v) =>
                    try {
                        reconcileInterval = Int64.parse(v)
                    } catch (_: Exception) {
                        LogUtils.warn(
                            "[main] invalid PLUGIN_RECONCILE_INTERVAL_SECONDS='${v}', fallback to 60s")
                        reconcileInterval = 60
                    }
                case None => ()
            }
            if (reconcileInterval < 0) {
                LogUtils.warn(
                    "[main] negative PLUGIN_RECONCILE_INTERVAL_SECONDS=${reconcileInterval}, fallback to 60s")
                reconcileInterval = 60
            }
            if (reconcileInterval > 0) {
                let reconcileManager = pluginManager
                // spawn 的 lambda 不允许捕获可变变量（仓颉：capturing mutable variables
                // needs to be called directly），先固化成不可变局部值再进闭包
                let intervalSeconds = reconcileInterval
                LogUtils.info(
                    "[main] plugin runtime reconcile enabled, interval=${reconcileInterval}s " +
                    "(new plugin dirs are picked up without restart; manual trigger: plugin_refresh tool)")
                spawn {
                    while (true) {
                        sleep(Duration.second * intervalSeconds)
                        try {
                            let r = reconcileManager.reconcile()
                            if (!r.loaded.isEmpty()) {
                                LogUtils.info(
                                    "[main] plugin reconcile loaded new plugin(s): " +
                                    String.join(r.loaded.toArray(), delimiter: ", "))
                            }
                            if (!r.failed.isEmpty()) {
                                LogUtils.error(
                                    "[main] plugin reconcile failure(s): " +
                                    String.join(r.failed.toArray(), delimiter: ", "))
                            }
                        } catch (e: Exception) {
                            // 调谐是观测/加载辅助面，异常不得影响宿主主循环
                            LogUtils.error("[main] plugin reconcile error: ${e.message}")
                        }
                    }
                }
            } else {
                LogUtils.info(
                    "[main] plugin runtime reconcile DISABLED (PLUGIN_RECONCILE_INTERVAL_SECONDS=0); " +
                    "use plugin_refresh tool to load new plugins manually")
            }
        } catch (e: Exception) {
            LogUtils.error("Plugin system startup failed (framework continues): ${e.message}")
        }

        traceStartup("TRACE[main.configureRoutes] >>> call server.setRouter")
        server.setRouter(router)
        traceStartup("TRACE[main.configureRoutes] <<< server.setRouter returned")
        logger.info("All routes configured successfully")
    }

    public func start(): Unit {
        traceStartup("TRACE[main.start] >>> entering Application.start()")
        logger.info("Starting uctoo-backend-v4 on ${server.getHost()}:${server.getPort()}")
        eprintln("[DIAG] main: about to server.start() (this BLOCKS in accept loop if actually serving)")
        server.start()
        eprintln("[DIAG] main: server.start() RETURNED (unexpected - server exited)")
    }

    public func stop(): Unit {
        logger.info("Stopping uctoo-backend-v4")
        
        // 优雅关闭调度引擎
        if (schedulerEngineInitialized) {
            match (SchedulerEngine.instance) {
                case Some(engine) =>
                    try {
                        engine.gracefulShutdown()
                        LogUtils.info("SchedulerEngine shutdown completed")
                    } catch (e: Exception) {
                        LogUtils.error("SchedulerEngine shutdown error: ${e.message}")
                    }
                case None =>
                    LogUtils.info("SchedulerEngine not initialized, skip shutdown")
            }
        }
        
        server.stop()
        dbPool.closeAll()
        cacheManager.close()
    }
}

/// 发现所有「技能内 prompts 目录」：遍历技能基目录的每个子目录，
/// 若其子目录含 `prompts/` 则加入结果；枚举顺序即跨技能优先级（先枚举者优先）。
///
/// 技能基目录与 ProgressiveSkillLoader 保持一致：
///   - ${SKILL_INSTALL_PATH} 或 ${currentDir}/skills
///   - ${currentDir}/src/examples
/**
 * T030：把 ChannelService 注入 Agent 通道工具，并设置「允许 Agent 自动切换通道」开关。
 *
 * 开关来源：.env 的 LLM_CHANNEL_AUTO_SWITCH（默认 false = 禁止 Agent 自行切默认通道）。
 * 读取时机：启动装配期（Config 静态 var 已就绪），改 .env 须重启。
 *
 * 单独抽成函数的原因：HTTP / WebSocket 两条 init 路径都要调，内容必须一致。
 */
func injectChannelAgentTools(): Unit {
    try {
        LlmChannelAgentTools.setChannelService(ChannelService.shared())
        // 开关真相源已迁移至 config 表（LLM_CHANNEL_AUTO_SWITCH），默认 false；
        // 兼容过渡期：若 config 表无此行，再回退读 .env（已废弃，后续移除）。
        var autoSwitch = "false"
        try {
            let cfgResult = ConfigService().getConfigByKey("LLM_CHANNEL_AUTO_SWITCH")
            if (cfgResult.success) {
                let po = cfgResult.data.getOrThrow()
                if (let Some(v) <- po.value) {
                    if (!v.isEmpty()) { autoSwitch = v }
                }
            }
        } catch (_: Exception) {}
        if (autoSwitch == "false") {
            if (let Some(v) <- getVariable("LLM_CHANNEL_AUTO_SWITCH")) {
                if (!v.isEmpty()) { autoSwitch = v }
            }
        }
        let enabled = autoSwitch == "true" || autoSwitch == "1" || autoSwitch == "TRUE"
        LlmChannelAgentTools.setAutoSwitchEnabled(enabled)
        if (enabled) {
            LogUtils.warn("LLM_CHANNEL_AUTO_SWITCH 已开启：Agent 工具可自行切换默认大模型通道（写审计 source=agent）")
        } else {
            LogUtils.info("LLM_CHANNEL_AUTO_SWITCH 未开启：Agent 工具仅可只读/探测，切换需管理员在界面操作")
        }
    } catch (e: Exception) {
        LogUtils.error("injectChannelAgentTools 失败（通道工具将不可用）：${e.message}")
    }
}

/**
 * 启动大模型通道的周期健康探活调度（dynamic-model-channel T042-A / T042-E-②）。
 *
 * 【为什么是顶层函数而不是实例方法】两个 init 重载都在**成员变量尚未全部初始化**
 * 的阶段就要启动这个调度器（`_agentLoadManager` / `server` 等在那之后才赋值）。
 * 仓颉禁止在成员变量初始化完成前访问实例方法，会报
 * `'xxx' is not allowed to be accessed before all member variables are initialized`。
 * 本函数只用 `AppConfig` / `ChannelRegistry` / `ChannelProbe` 三个静态来源，
 * 不触碰任何实例成员 ⇒ 放成顶层函数最自然。
 * 同文件的 `injectChannelAgentTools()` 已是同样形态（顶层函数 + init 内调用）。
 *
 * 【为什么抽成一份】此前这段 spawn 循环在两个 init 重载里各抄了一份
 * （`init(port, host, requestTimeout)` 与 `init(port, host, certPath, keyPath, requestTimeout)`），
 * 改周期要改两处 —— 漏一处就会让探活频率翻倍。现在只有这一份。
 *
 * 【周期为什么从 60s 降到 1 小时】见 `AppConfig.channelProbeInterval` 的注释：
 * 60 秒一轮 ⇒ 日均 30,240 次 `UPDATE llm_channel` + 2,880 次真实大模型请求
 * + 2,880 行健康历史 + 27,360 行日志噪音。健康状态的**主来源已改为事件驱动**
 * （设 key / 启动 / 聊天失败 / 后台任务失败），周期探活只作低频兜底，
 * 防止「通道已挂但暂时没人用」时状态一直停在绿灯，直到用户下次用它才炸。
 */
func startChannelProbeScheduler(): Unit {
    // P2/T-031（R5）：周期不可固化在闭包。热刷新改了 AppConfig.channelProbeInterval
    // 后，运行中的循环必须每轮重读新值，否则首键热刷新只更新配置、不重启不生效。
    // 读的是静态变量（非可变局部），不触发"闭包捕获 mutable var"限制。
    spawn {
        while (true) {
            // 每轮 sleep 前重读，热刷新下一轮即生效。
            let intervalSeconds = AppConfig.channelProbeInterval
            sleep(Duration.second * intervalSeconds)
            try {
                if (ChannelRegistry.shared().isLoaded()) {
                    ChannelProbe.shared().probeHealthAll()
                }
            } catch (_: Exception) {}
        }
    }
    // 注：启动时的全量健康校正由 ChannelRegistry 的配置指纹机制承担
    // （首次 load 视全部通道为「变化」⇒ 逐个通道探一次，含配置缺失通道的失败快照），
    // 此处不再重复，否则启动会探两轮。
}

/**
 * 通道注册表兜底轮询（T042-H / P0-3 + P0-4）。
 *
 * 【为什么从 2 秒拉长到 5 分钟】原实现每 2 秒一次全表 `select *`（21 通道 ≈ 9 KB），
 * 并整份重建快照 + 打一行 INFO ⇒ 日均 43,200 次全表 SELECT ≈ 389 MB、43,200 行日志噪音
 * （实测占 runtime 日志 31.3% 字节 / 34.5% 行数）。
 * 变更生效的**主来源是事件总线**（管理端写路径 publish ChannelChanged），
 * 本轮询只兜底「绕过事件总线的写路径」（crudgen 通用 CRUD / 手工 SQL）。
 *
 * 【两级探测（P1）】`refreshIfChanged()` 先只读 `code + updated_at` 窄行；
 * 行集合与所有变更戳都没变 ⇒ 直接返回（零全表读取、零重建、零日志）；
 * 有变化才读 12 列快照行，逐字段比较内容，内容也没变就只更新变更戳。
 *
 * 【周期不可固化在闭包】与探活调度同理：每轮重读 `AppConfig.channelRegistryRefreshInterval`，
 * 这样 config 表热刷新改了周期后，下一轮即生效（读的是静态变量，不触发闭包捕获限制）。
 */
func startChannelRegistryPoller(): Unit {
    spawn {
        while (true) {
            // 每轮 sleep 前重读，热刷新下一轮即生效。
            var intervalSeconds = AppConfig.channelRegistryRefreshInterval
            // 兜底：周期小于 1 秒会变成忙循环，按 1 秒处理。
            if (intervalSeconds < 1) {
                intervalSeconds = 1
            }
            sleep(Duration.second * intervalSeconds)
            try {
                ChannelRegistry.shared().refreshIfChanged()
            } catch (_: Exception) {}
        }
    }
}

func discoverSkillPromptDirs(): ArrayList<String> {
    let currentDir = getWorkingDirectory().toString()
    let skillInstallPath = if (let Some(configuredPath) <- getVariable("SKILL_INSTALL_PATH")) {
        if (!configuredPath.isEmpty()) { configuredPath } else { "${currentDir}/skills" }
    } else {
        "${currentDir}/skills"
    }
    let skillBaseDirs = [skillInstallPath, "${currentDir}/src/examples"]

    let result = ArrayList<String>()
    for (base in skillBaseDirs) {
        if (!exists(base)) {
            continue
        }
        try {
            let entries = Directory.readFrom(base)
            for (fileInfo in entries) {
                if (fileInfo.isDirectory()) {
                    let subName = fileInfo.path.fileName
                    let promptsDir = "${base}/${subName}/prompts"
                    if (exists(promptsDir)) {
                        result.add(promptsDir)
                    }
                }
            }
        } catch (e: Exception) {
            LogUtils.warn("PromptConfig", "枚举技能提示词目录失败（跳过）: ${base}, ${e.message}")
        }
    }
    result
}

main() {
    let envPaths = [Path("./.env"), Path("../.env")]
    for (envPath in envPaths) {
        let result = AppConfig.env.load(envPath)
        if (!result.contains("does not exist")) {
            break
        }
    }

    // 将 .env 中的 ORM 配置同步到 fountain 的 Config 中
    let ormDrivers = AppConfig.env["orm_drivers"].getOrDefault({ => "postgres" })
    let ormDefaultDriver = AppConfig.env["orm_defaultDriver"].getOrDefault({ => "postgres" })
    let ormConnectionUrl = AppConfig.env["orm_connectionUrl"].getOrDefault({ => "postgresql://postgres:uctoo123@127.0.0.1:5432/nuanshou" })
    let postgresOrmConnectionUrl = AppConfig.env["postgres_orm_connectionUrl"].getOrDefault({ => ormConnectionUrl })
    
    let ormConfigs: Array<(String, String)> = [
        ("orm_drivers", ormDrivers),
        ("orm_defaultDriver", ormDefaultDriver),
        ("orm_connectionUrl", ormConnectionUrl),
        ("postgres_orm_connectionUrl", postgresOrmConnectionUrl)
    ]
    
    // 设置到 fountain 的 Config 中
    Config.set(ormConfigs)
    
    // 刷新 ORMConfig
    ORMConfig.refresh {
    }

    AppConfig.logLevel = AppConfig.env["LOG_LEVEL"].getOrDefault({ => "debug" })  //warn
    AppConfig.logFile = AppConfig.env["LOG_FILE"].getOrDefault({ => "./logs/agentskills-runtime.log" })
    // Ch0.3（spec 5.18 / design 2.5.1）：日志可回溯。
    //   LOG_FILE_TIMESTAMPED=true → 实际写入 <basename>-<yyyyMMdd>-<HHmmss>.log，历史不覆盖
    //   LOG_RETENTION_DAYS=14     → 启动时清理超期的带时间戳日志（只删符合模板的文件）
    AppConfig.logFileTimestamped = AppConfig.env["LOG_FILE_TIMESTAMPED"].getOrDefault({ => "true" }) != "false"
    // Int64.parse 返回 Result；沿用本文件既有范式（Result 与 Int64 的重载运算符可直接参与运算）。
    // LOG_RETENTION_DAYS 解析失败时取兜底值 14；填 0 或负数则关闭清理。
    AppConfig.logRetentionDays = Int64.parse(AppConfig.env["LOG_RETENTION_DAYS"].getOrDefault({ => "14" }))

    // 提示词可视化配置（设计哲学：尽量可视化配置而不硬编码）。
    // 多目录扫描，优先级从高到低：各 skills/<name>/prompts（技能内配置）→ PROMPTS_DIR（默认 ./prompts）。
    // 机制对齐 AgentLoadManager.loadFromDirs（有序目录列表依次加载，首个命中即生效）。
    // 覆盖文件：
    //   tool-summarize.system.md                   工具结果压缩 system
    //   tool-summarize.user.md                     工具结果压缩 user（须保留 {tool_call}/{tool_result}）
    //   tool-summarize.user.<profile>.md           按 profile（通常是 agent.name / 技能名）覆盖 user
    //   conversation-summary.system.md             会话压缩 system
    // 详见 magic.compactor.PromptConfig 与 skills/long-running-task/OPS.md §2.5。
    let promptsDir = AppConfig.env["PROMPTS_DIR"].getOrDefault({ => "./prompts" })
    let skillPromptDirs = discoverSkillPromptDirs()
    let orderedPromptDirs = ArrayList<String>()
    for (d in skillPromptDirs) { orderedPromptDirs.add(d) }
    orderedPromptDirs.add(promptsDir)   // 全局兜底放最后（最低优先级）
    PromptConfig.loadFromDirs(orderedPromptDirs.toArray())

    // 读取端口配置
    let portStr = AppConfig.env["PORT"]
    let port = if (let Some(p) <- portStr) {
        Int32.parse(p)
    } else {
        Int32(8080)
    }

    // 读取主机配置
    let hostStr = AppConfig.env["HOST"]
    let host = if (let Some(h) <- hostStr) {
        h
    } else {
        "0.0.0.0"
    }
    
    // 读取请求超时配置（秒）
    let timeoutStr = AppConfig.env["WEBMCP_REQUEST_TIMEOUT"]
    let requestTimeout = if (let Some(t) <- timeoutStr) {
        let seconds = Int64.parse(t)
        Duration.second * seconds
    } else {
        Duration.second * 300  // 默认300秒（5分钟），Agent执行技能需要更长时间
    }
    
    // 检查是否启用HTTPS
    let backendUrlOpt = AppConfig.env["BACKEND_URL"]
    let useHttps = if (let Some(url) <- backendUrlOpt) {
        url.startsWith("https://")
    } else {
        false
    }
    
    if (useHttps) {
        // HTTPS模式 - 读取SSL证书配置
        let certFileName = AppConfig.env["CERT_FILE_NAME"].getOrDefault({ => "ssl/server.crt" })
        let keyFileName = AppConfig.env["KEY_FILE_NAME"].getOrDefault({ => "ssl/server.key" })
        
        // 如果配置的不是绝对路径，则相对于当前工作目录
        let certPath = if (certFileName.startsWith("/") || certFileName.startsWith("./") || certFileName.contains(":/") || certFileName.contains(":\\\\")) {
            certFileName
        } else {
            "./${certFileName}"
        }
        
        let keyPath = if (keyFileName.startsWith("/") || keyFileName.startsWith("./") || keyFileName.contains(":/") || keyFileName.contains(":\\\\")) {
            keyFileName
        } else {
            "./${keyFileName}"
        }
        
        println("Starting HTTPS server on ${host}:${port}")
        println("SSL Certificate: ${certPath}")
        println("SSL Private Key: ${keyPath}")
        try {
            let app = Application(port, host, certPath, keyPath, requestTimeout)
            app.start()
        } catch (ex: Exception) {
            println("FATAL: Application failed: ${ex.message}")
            ex.printStackTrace()
        }
    } else {
        // HTTP模式
        println("Starting HTTP server on ${host}:${port}")
        try {
            let app = Application(port, host, requestTimeout)
            app.start()
        } catch (ex: Exception) {
            println("FATAL: Application failed: ${ex.message}")
            ex.printStackTrace()
        }
    }
}
