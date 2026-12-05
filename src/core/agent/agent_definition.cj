/*
 * Copyright (c) 2026. All rights reserved.
 */
public package magic.core.agent

import std.collection.ArrayList
import std.io.IOException
import std.fs.{File, Path}
import std.time.DateTime
import stdx.encoding.json.*
import magic.jsonable.JsonUtils
import magic.log.LogUtils
import magic.skill.infrastructure.utils.MarkdownUtils

/**
 * Agent 类型枚举
 */
public enum AgentType {
    /** 主 Agent，负责任务分解和协调 */
    | MAIN
    /** 子 Agent，执行特定任务 */
    | SUB
    /** 分析 Agent，分析结果并生成建议 */
    | ANALYZER
    /** 比较 Agent，盲评比较输出 */
    | COMPARATOR
    /** 评估 Agent，评估期望是否达成 */
    | GRADER
    
    public func ordinal(): Int64 {
        match (this) {
            case MAIN => 0
            case SUB => 1
            case ANALYZER => 2
            case COMPARATOR => 3
            case GRADER => 4
        }
    }
    
    public func toString(): String {
        match (this) {
            case MAIN => "MAIN"
            case SUB => "SUB"
            case ANALYZER => "ANALYZER"
            case COMPARATOR => "COMPARATOR"
            case GRADER => "GRADER"
        }
    }
    
    public operator func ==(other: AgentType): Bool {
        this.ordinal() == other.ordinal()
    }
}

/**
 * Agent 权限定义
 */
public struct AgentPermission {
    public let resource: String
    public let action: String
    
    public init(resource: String, action: String) {
        this.resource = resource
        this.action = action
    }
    
    /**
     * 将能力声明规范化为 RBAC 三段式谓词（T-09 / design §4.4）。
     * - 单星号 / 斜杠星号旧写法 => "*:*:*"（后者记 warning）
     * - "tool:*" / "menu:*" => "tool:*:*" / "menu:*:*"
     * - 已三段式    => 原样
     * - 其余两段式  => 原样保留，由存量迁移任务（T-31）单独处理，不在本函数改语义
     * 返回 None 表示格式非法，调用方按默认拒绝处理。
     */
    public static func normalizeCapability(raw: String): Option<String> {
        let trimmed = raw.trimAscii()
        if (trimmed.isEmpty()) {
            return None<String>
        }
        if (trimmed == "*") {
            return Some("*:*:*")
        }
        if (trimmed == "/*") {
            LogUtils.warn("[AgentPermission] legacy wildcard capability normalized to full access: ${raw}")
            return Some("*:*:*")
        }
        let parts = trimmed.split(":")
        if (parts.size == 2) {
            let resource = parts.get(0).getOrThrow()
            let action = parts.get(1).getOrThrow()
            if (resource.isEmpty() || action.isEmpty()) {
                return None<String>
            }
            if (action == "*" && (resource == "tool" || resource == "menu")) {
                return Some("${resource}:*:*")
            }
            return Some("${resource}:${action}")
        }
        if (parts.size == 3) {
            let p0 = parts.get(0).getOrThrow()
            let p1 = parts.get(1).getOrThrow()
            let p2 = parts.get(2).getOrThrow()
            if (p0.isEmpty() || p1.isEmpty() || p2.isEmpty()) {
                return None<String>
            }
            return Some("${p0}:${p1}:${p2}")
        }
        // 一段（非通配）或四段以上一律视为非法，默认拒绝
        None<String>
    }

    /**
     * 解析权限字符串，支持两段式存量声明与三段式 RBAC 名（含通配）。
     * 三段式在内部折叠为 resource="前两段"、action="末段"，
     * toString() 仍还原为原三段式，保证序列化与 DataMapper 往返一致。
     */
    public static func parse(permissionStr: String): Option<AgentPermission> {
        if (let Some(normalized) <- normalizeCapability(permissionStr)) {
            let parts = normalized.split(":")
            if (parts.size == 2) {
                return Some(AgentPermission(parts.get(0).getOrThrow(), parts.get(1).getOrThrow()))
            }
            if (parts.size == 3) {
                let resource = "${parts.get(0).getOrThrow()}:${parts.get(1).getOrThrow()}"
                return Some(AgentPermission(resource, parts.get(2).getOrThrow()))
            }
        }
        return None
    }
    
    /**
     * 转换为字符串表示
     */
    public func toString(): String {
        return "${resource}:${action}"
    }
}

/**
 * Agent 内存范围
 */
public enum AgentMemory {
    /** 用户级内存 */
    | USER
    /** 项目级内存 */
    | PROJECT
    /** 本地内存 */
    | LOCAL
    
    public func toString(): String {
        match (this) {
            case USER => "USER"
            case PROJECT => "PROJECT"
            case LOCAL => "LOCAL"
        }
    }
}

/**
 * Agent 定义
 * 
 * 从 Markdown 文件的 frontmatter 解析得到
 */
public class AgentDefinition {
    /** Agent 名称 */
    public let name: String
    
    /** 所属技能名（子 agent 必填，主 agent 为空）；对应 agents.skill_name 列 */
    public let skillName: Option<String>

    /** 引用的 profile 技能名列表（仅存引用，不存提示词正文）；对应 agents.profile_skills 关联（TG25 T099） */
    public let profiles: ArrayList<String>
    
    /** Agent 类型 */
    public let agentType: AgentType
    
    /** Agent 描述 */
    public let description: String
    
    /** 版本号 */
    public let version: String
    
    /** 作者 */
    public let author: Option<String>
    
    /** 可用工具列表 */
    public let tools: Array<String>
    
    /** 使用的模型 */
    public let model: Option<String>
    
    /** 最大对话轮数 */
    public let maxTurns: Int64
    
    /** 内存范围 */
    public let memory: AgentMemory
    
    /** 是否后台运行 */
    public let background: Bool
    
    /** 权限列表 */
    public let permissions: Array<AgentPermission>
    
    /** 显示颜色 */
    public let color: Option<String>
    
    /** 隔离模式 */
    public let isolation: Option<String>
    
    /** 智能体身份码(AIC)，符合GB/Z 185.2 OID格式 */
    public let aic: Option<String>
    
    /** AIP身份状态：none-未注册，active-已激活，locked-已锁定，revoked-已注销 */
    public let identityStatus: String
    
    /** AIP身份注册时间 */
    public let aipRegisteredAt: Option<DateTime>
    
    /** 辅助功能描述(ACS)，符合GB/Z 185.4 */
    public let capabilities: Option<String>
    
    /** 默认输入类型(ACS)，符合GB/Z 185.4 */
    public let defaultInputTypes: Option<String>
    
    /** 默认输出类型(ACS)，符合GB/Z 185.4 */
    public let defaultOutputTypes: Option<String>
    
    /** 是否允许被智能体发现，符合GB/Z 185.5 */
    public let discoverable: Bool
    
    /** 编程语言（如cangjie, typescript, python） */
    public let language: Option<String>
    
    /** 语言上下文来源（技能名列表，逗号分隔） */
    public let languageContext: Option<String>
    
    /** 系统提示词 */
    public let systemPrompt: String
    
    /** 源文件路径 */
    public let sourcePath: Path
    
    /** 基础目录 */
    public let baseDir: Path
    
    public init(
        name: String,
        agentType: AgentType,
        description: String,
        version: String,
        author: Option<String>,
        tools: Array<String>,
        model: Option<String>,
        maxTurns: Int64,
        memory: AgentMemory,
        background: Bool,
        permissions: Array<AgentPermission>,
        color: Option<String>,
        isolation: Option<String>,
        aic: Option<String>,
        identityStatus: String,
        aipRegisteredAt: Option<DateTime>,
        capabilities: Option<String>,
        defaultInputTypes: Option<String>,
        defaultOutputTypes: Option<String>,
        discoverable: Bool,
        language: Option<String>,
        languageContext: Option<String>,
        systemPrompt: String,
        sourcePath: Path,
        baseDir: Path,
        skillName: Option<String>,
        profiles!: ArrayList<String> = ArrayList<String>()
    ) {
        this.name = name
        this.agentType = agentType
        this.description = description
        this.version = version
        this.author = author
        this.tools = tools
        this.model = model
        this.maxTurns = maxTurns
        this.memory = memory
        this.background = background
        this.permissions = permissions
        this.color = color
        this.isolation = isolation
        this.aic = aic
        this.identityStatus = identityStatus
        this.aipRegisteredAt = aipRegisteredAt
        this.capabilities = capabilities
        this.defaultInputTypes = defaultInputTypes
        this.defaultOutputTypes = defaultOutputTypes
        this.discoverable = discoverable
        this.language = language
        this.languageContext = languageContext
        this.systemPrompt = systemPrompt
        this.sourcePath = sourcePath
        this.baseDir = baseDir
        this.skillName = skillName
        this.profiles = profiles
    }
    
    /**
     * 构建 AgentDefinition
     */
    public static func builder(): AgentDefinitionBuilder {
        return AgentDefinitionBuilder()
    }
    
    /**
     * 转换为 JSON 对象
     */
    public func toJson(): JsonObject {
        let items = ArrayList<(String, JsonValue)>()
        
        items.add(("name", JsonString(name)))
        if (let Some(sn) <- skillName) {
            items.add(("skill_name", JsonString(sn)))
        }
        items.add(("agent_type", JsonString(agentType.toString())))
        items.add(("description", JsonString(description)))
        items.add(("version", JsonString(version)))
        
        if (let Some(authorVal) <- author) {
            items.add(("author", JsonString(authorVal)))
        }
        
        items.add(("tools", JsonUtils.buildJsonArray(tools)))
        
        if (let Some(modelVal) <- model) {
            items.add(("model", JsonString(modelVal)))
        }
        
        items.add(("maxTurns", JsonInt(maxTurns)))
        items.add(("memory", JsonString(memory.toString())))
        items.add(("background", JsonBool(background)))
        
        let permArray = Array<JsonValue>(permissions.size, { i: Int64 =>
            JsonString(permissions[i].toString())
        })
        items.add(("permissions", JsonArray(permArray)))
        
        if (let Some(colorVal) <- color) {
            items.add(("color", JsonString(colorVal)))
        }
        
        if (let Some(isolationVal) <- isolation) {
            items.add(("isolation", JsonString(isolationVal)))
        }
        
        if (let Some(aicVal) <- aic) {
            items.add(("aic", JsonString(aicVal)))
        }
        
        items.add(("identity_status", JsonString(identityStatus)))
        
        if (let Some(capabilitiesVal) <- capabilities) {
            items.add(("capabilities", JsonString(capabilitiesVal)))
        }
        
        if (let Some(inputTypesVal) <- defaultInputTypes) {
            items.add(("default_input_types", JsonString(inputTypesVal)))
        }
        
        if (let Some(outputTypesVal) <- defaultOutputTypes) {
            items.add(("default_output_types", JsonString(outputTypesVal)))
        }
        
        items.add(("discoverable", JsonBool(discoverable)))
        
        if (let Some(langVal) <- language) {
            items.add(("language", JsonString(langVal)))
        }
        
        if (let Some(langCtxVal) <- languageContext) {
            items.add(("language_context", JsonString(langCtxVal)))
        }

        if (profiles.size > 0) {
            items.add(("profiles", JsonUtils.buildJsonArray(profiles.toArray())))
        }

        return JsonUtils.buildJsonObject(items.toArray())
    }
}

/**
 * AgentDefinition 构建器
 */
public class AgentDefinitionBuilder {
    private var name: Option<String> = None
    private var agentType: Option<AgentType> = None
    private var description: Option<String> = None
    private var version: String = "1.0.0"
    private var author: Option<String> = None
    private var tools: Array<String> = []
    private var model: Option<String> = None
    private var maxTurns: Int64 = 200
    private var memory: AgentMemory = AgentMemory.USER
    private var background: Bool = false
    private var permissions: Array<AgentPermission> = []
    private var color: Option<String> = None
    private var isolation: Option<String> = None
    private var aic: Option<String> = None
    private var identityStatus: String = "none"
    private var aipRegisteredAt: Option<DateTime> = None<DateTime>
    private var capabilities: Option<String> = None
    private var defaultInputTypes: Option<String> = None
    private var defaultOutputTypes: Option<String> = None
    private var discoverable: Bool = true
    private var language: Option<String> = None<String>
    private var languageContext: Option<String> = None<String>
    private var skillName: Option<String> = None<String>
    private var systemPrompt: Option<String> = None
    private var profiles: ArrayList<String> = ArrayList<String>()
    private var sourcePath: Option<Path> = None
    private var baseDir: Option<Path> = None
    
    public func setName(name: String): AgentDefinitionBuilder {
        this.name = Some(name)
        return this
    }
    
    public func setAgentType(agentType: AgentType): AgentDefinitionBuilder {
        this.agentType = Some(agentType)
        return this
    }
    
    public func setAgentType(agentType: String): AgentDefinitionBuilder {
        this.agentType = Some(parseAgentType(agentType))
        return this
    }
    
    public func setDescription(description: String): AgentDefinitionBuilder {
        this.description = Some(description)
        return this
    }
    
    public func setVersion(version: String): AgentDefinitionBuilder {
        this.version = version
        return this
    }
    
    public func setAuthor(author: String): AgentDefinitionBuilder {
        this.author = Some(author)
        return this
    }
    
    public func setTools(tools: Array<String>): AgentDefinitionBuilder {
        this.tools = tools
        return this
    }
    
    public func setModel(model: String): AgentDefinitionBuilder {
        this.model = Some(model)
        return this
    }
    
    public func setMaxTurns(maxTurns: Int64): AgentDefinitionBuilder {
        this.maxTurns = maxTurns
        return this
    }
    
    public func setMemory(memory: AgentMemory): AgentDefinitionBuilder {
        this.memory = memory
        return this
    }
    
    public func setMemory(memory: String): AgentDefinitionBuilder {
        this.memory = parseAgentMemory(memory)
        return this
    }
    
    public func setBackground(background: Bool): AgentDefinitionBuilder {
        this.background = background
        return this
    }
    
    public func setPermissions(permissions: Array<AgentPermission>): AgentDefinitionBuilder {
        this.permissions = permissions
        return this
    }
    
    public func setColor(color: String): AgentDefinitionBuilder {
        this.color = Some(color)
        return this
    }
    
    public func setIsolation(isolation: String): AgentDefinitionBuilder {
        this.isolation = Some(isolation)
        return this
    }
    
    public func setAic(aic: String): AgentDefinitionBuilder {
        this.aic = Some(aic)
        return this
    }
    
    public func setIdentityStatus(identityStatus: String): AgentDefinitionBuilder {
        this.identityStatus = identityStatus
        return this
    }
    
    public func setAipRegisteredAt(aipRegisteredAt: DateTime): AgentDefinitionBuilder {
        this.aipRegisteredAt = Some(aipRegisteredAt)
        return this
    }
    
    public func setCapabilities(capabilities: String): AgentDefinitionBuilder {
        this.capabilities = Some(capabilities)
        return this
    }
    
    public func setDefaultInputTypes(defaultInputTypes: String): AgentDefinitionBuilder {
        this.defaultInputTypes = Some(defaultInputTypes)
        return this
    }
    
    public func setDefaultOutputTypes(defaultOutputTypes: String): AgentDefinitionBuilder {
        this.defaultOutputTypes = Some(defaultOutputTypes)
        return this
    }
    
    public func setDiscoverable(discoverable: Bool): AgentDefinitionBuilder {
        this.discoverable = discoverable
        return this
    }
    
    public func setLanguage(language: String): AgentDefinitionBuilder {
        this.language = Some(language)
        return this
    }
    
    public func setLanguageContext(languageContext: String): AgentDefinitionBuilder {
        this.languageContext = Some(languageContext)
        return this
    }

    public func setSkillName(skillName: String): AgentDefinitionBuilder {
        this.skillName = Some(skillName)
        return this
    }

    public func setProfiles(profiles: ArrayList<String>): AgentDefinitionBuilder {
        this.profiles = profiles
        return this
    }
    
    public func setSystemPrompt(systemPrompt: String): AgentDefinitionBuilder {
        this.systemPrompt = Some(systemPrompt)
        return this
    }
    
    public func setSourcePath(sourcePath: Path): AgentDefinitionBuilder {
        this.sourcePath = Some(sourcePath)
        return this
    }
    
    public func setBaseDir(baseDir: Path): AgentDefinitionBuilder {
        this.baseDir = Some(baseDir)
        return this
    }
    
    public func build(): Option<AgentDefinition> {
        if (name.isNone() || agentType.isNone() || description.isNone() || systemPrompt.isNone()) {
            return None
        }
        
        return Some(AgentDefinition(
            name.getOrThrow(),
            agentType.getOrThrow(),
            description.getOrThrow(),
            version,
            author,
            tools,
            model,
            maxTurns,
            memory,
            background,
            permissions,
            color,
            isolation,
            aic,
            identityStatus,
            aipRegisteredAt,
            capabilities,
            defaultInputTypes,
            defaultOutputTypes,
            discoverable,
            language,
            languageContext,
            systemPrompt.getOrThrow(),
            sourcePath.getOrThrow(),
            baseDir.getOrThrow(),
            skillName,
            profiles: profiles
        ))
    }
    
    private func parseAgentType(typeStr: String): AgentType {
        match (typeStr.toAsciiLower()) {
            case "main" => AgentType.MAIN
            case "sub" => AgentType.SUB
            case "analyzer" => AgentType.ANALYZER
            case "comparator" => AgentType.COMPARATOR
            case "grader" => AgentType.GRADER
            case _ => AgentType.SUB // 默认为子 Agent
        }
    }
    
    private func parseAgentMemory(memoryStr: String): AgentMemory {
        match (memoryStr.toAsciiLower()) {
            case "user" => AgentMemory.USER
            case "project" => AgentMemory.PROJECT
            case "local" => AgentMemory.LOCAL
            case _ => AgentMemory.USER // 默认为用户级
        }
    }
}
