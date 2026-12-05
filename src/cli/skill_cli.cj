/*
 * Copyright (c) UCToo Co., Ltd. 2026. All rights reserved.
 */
package magic.cli

import std.collection.HashMap
import std.env.getStdOut
import std.convert.*
import std.fs.Path
import magic.skill.application.SkillManagementService
import magic.skill.application.ProgressiveSkillLoader
import magic.skill.application.{SkillPackageManager, DependencyResolver, GitManager, SkillRegistry}
import magic.core.skill.SkillManager
import magic.skill.CompositeSkillToolManager
import magic.log.LogUtils
import magic.skill.domain.models.{SecurityPolicy, ResourceLimits}
import magic.config.Config

/**
 * Main CLI command structure for the agent skill runtime
 * Implements uctoo-inspired commands with enhanced functionality
 */
public class SkillCLI {
    private let _skillManagementService: SkillManagementService
    private let _progressiveSkillLoader: ProgressiveSkillLoader
    private let _skillManager: SkillManager
    private let _skillRegistry: SkillRegistry

    public init() {
        // Load environment variables from .env file
        // ⚠️ K11：`.env` 加载结果里是键名清单，不再打进日志。
        // 真正的泄漏点就在这一行 —— 此前 `LogUtils.info("Environment loaded: ${envLoadResult}")`
        // 会把 `.env` 每一行（含密钥明文）写进日志文件。
        let _ = Config.env.load(Path("./.env"))
        LogUtils.info("Environment loaded from .env")

        _skillManagementService = SkillManagementService()
        _progressiveSkillLoader = ProgressiveSkillLoader(
            skillBaseDirectories: [], 
            defaultSecurityPolicy: SecurityPolicy.default(), 
            defaultResourceLimits: ResourceLimits.default()
        )
        _skillManager = CompositeSkillToolManager()
        _skillRegistry = _skillManagementService.getSkillRegistry()
    }

    /**
     * Parse and execute CLI commands
     */
    public func executeCommand(args: Array<String>): Unit {
        if (args.size == 0) {
            printUsage()
            return
        }

        let command = args[0]
        let subArgs = if (args.size > 1) { args[1..args.size] } else { Array<String>() }

        match (command) {
            case "run" => executeRunCommand(subArgs)
            case "list" => executeListCommand(subArgs)
            case "get-skill" => executeGetSkillCommand(subArgs)
            case "install" => executeInstallCommand(subArgs)
            case "uninstall" => executeUninstallCommand(subArgs)
            case "find" => executeFindCommand(subArgs)
            case "serve" => executeServeCommand(subArgs)
            case "enhance" => executeEnhanceCommand(subArgs)
            case "setup" => executeSetupCommand(subArgs)
            case "claude" => executeClaudeCommand(subArgs)
            case "auth" => executeAuthCommand(subArgs)
            case "web" => executeWebCommand(subArgs)
            case "search" => executeSearchCommand(subArgs)
            case "crontab" => executeCrontabCommand(subArgs)
            case "config"  => executeConfigCommand(subArgs)
            case "mcp-call" => executeMcpCallCommand(subArgs)
            case "help" => printUsage()
            case "--help" => printUsage()
            case "-h" => printUsage()
            case _ => getStdOut().writeln("Unknown command: ${command}"); printUsage()
        }

        return
    }

    /**
     * Print CLI usage information
     */
    private func printUsage(): Unit {
        getStdOut().writeln("CangjieMagic Agent Skill Runtime CLI")
        getStdOut().writeln("")
        getStdOut().writeln("Usage:")
        getStdOut().writeln("  skill [command] [options]")
        getStdOut().writeln("")
        getStdOut().writeln("Commands:")
        getStdOut().writeln("  run <skill:tool> [args...]    Execute a skill tool with arguments")
        getStdOut().writeln("  list                          List all installed skills")
        getStdOut().writeln("  get-skill <name> [--section s] Get skill full content (SKILL.md)")
        getStdOut().writeln("  install [options]             Install a skill from local path or Git repository")
        getStdOut().writeln("  uninstall <skill-name>        Uninstall a skill")
        getStdOut().writeln("  find <query>                  Semantic search for tools with usage examples")
        getStdOut().writeln("  serve [options]               Start MCP server with HTTP streaming")
        getStdOut().writeln("  enhance [options]             AI-powered example generation")
        getStdOut().writeln("  setup [options]               Interactive configuration wizard")
        getStdOut().writeln("  claude [options]              Claude Code integration commands")
        getStdOut().writeln("  auth [options]                Authentication management for external services")
        getStdOut().writeln("  web [options]                 Launch web interface for skill management")
        getStdOut().writeln("  search [options]              Advanced semantic search with filtering options")
        getStdOut().writeln("  config <command> [options]    System config management (get/set/list/export/import/sync)")
        getStdOut().writeln("  mcp-call --alias <a> --tool <t> [--args '<json>']  Call external MCP via open service")
        getStdOut().writeln("  help                          Show this help message")
        getStdOut().writeln("")
        getStdOut().writeln("Install Options:")
        getStdOut().writeln("  --path <value>                Install from local skill project path")
        getStdOut().writeln("  --root <value>                Install to specific directory (default: ~/.skill)")
        getStdOut().writeln("  --name <value>                Specify final installed skill name")
        getStdOut().writeln("  --git <value>                 Install from Git repository URL")
        getStdOut().writeln("  --branch <value>              Git branch to install from")
        getStdOut().writeln("  --tag <value>                 Git tag to install from")
        getStdOut().writeln("  --commit <value>              Git commit to install from")
        getStdOut().writeln("  --list                        List installed skills")
        getStdOut().writeln("  --skip-build                  Skip compilation, install directly")
        getStdOut().writeln("  -j, --jobs <N>                Max compilation jobs")
        getStdOut().writeln("  --cfg                         Custom configuration")
        getStdOut().writeln("  --skip-script                 Skip build script execution")
        getStdOut().writeln("")
        getStdOut().writeln("Examples:")
        getStdOut().writeln("  skill install --path ./my-skill")
        getStdOut().writeln("  skill install --git https://github.com/user/skill.git")
        getStdOut().writeln("  skill install --git https://github.com/user/skill.git --branch develop")
        getStdOut().writeln("  skill run hello-world:greet name=Alice")
        getStdOut().writeln("  skill find \"manage kubernetes pods\"")
        getStdOut().writeln("  skill serve --http --port 3000")
    }

    /**
     * Execute the run command
     */
    private func executeRunCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill run <skill:tool> [args...]")
            return
        }

        let skillToolRef = args[0]
        let colonIndexOpt = skillToolRef.indexOf(':')
        
        if (colonIndexOpt.isNone()) {
            getStdOut().writeln("Error: Invalid skill:tool format. Use 'skill:tool'")
            return
        }

        let colonIndex = colonIndexOpt.getOrThrow()
        let skillName = skillToolRef[0..colonIndex]
        let toolName = skillToolRef[(colonIndex + 1)..skillToolRef.size]

        // Parse additional arguments
        let params = HashMap<String, String>()
        for (i in 1..args.size) {
            let arg = args[i]
            let equalsIndexOpt = arg.indexOf('=')
            if (equalsIndexOpt.isSome()) {
                let idx = equalsIndexOpt.getOrThrow()
                let key = arg[0..idx]
                let value = arg[(idx + 1)..arg.size]
                params.add(key, value)
            }
        }

        getStdOut().writeln("Running skill '${skillName}', tool '${toolName}' with parameters: ${params}")
        // In a real implementation, this would execute of skill
    }

    /**
     * Execute the list command
     */
    private func executeListCommand(args: Array<String>): Unit {
        getStdOut().writeln("Listing installed skills...")
        let skills = _skillManager.availableSkills.values().toArray()
        if (skills.isEmpty()) {
            getStdOut().writeln("No skills installed.")
            return
        }
        for (skill in skills) {
            getStdOut().writeln("  - ${skill.name}: ${skill.description}")
        }
    }

    /**
     * Execute the get-skill command
     * Usage: agentskills get-skill <name> [--section <section>]
     */
    private func executeGetSkillCommand(args: Array<String>): Unit {
        if (args.size == 0) {
            getStdOut().writeln("Usage: agentskills get-skill <name> [--section <section>]")
            return
        }

        let skillName = args[0]
        var section = ""

        var i = 1
        while (i < args.size) {
            if (args[i] == "--section" && i + 1 < args.size) {
                section = args[i + 1]
                i += 2
            } else {
                i += 1
            }
        }

        match (_skillManager.getSkill(skillName)) {
            case Some(skill) =>
                getStdOut().writeln("=== Skill: ${skill.name} ===")
                getStdOut().writeln("Description: ${skill.description}")
                if (let Some(license) <- skill.license) {
                    getStdOut().writeln("License: ${license}")
                }
                if (let Some(compatibility) <- skill.compatibility) {
                    getStdOut().writeln("Compatibility: ${compatibility}")
                }
                getStdOut().writeln("Path: ${skill.skillPath}")
                getStdOut().writeln("---")
                if (section.isEmpty()) {
                    getStdOut().writeln(skill.instructions)
                } else {
                    getStdOut().writeln("(Section filter '${section}' - showing full content)")
                    getStdOut().writeln(skill.instructions)
                }
            case None =>
                getStdOut().writeln("Skill '${skillName}' not found.")
                let available = _skillManager.availableSkills.keys().toArray()
                getStdOut().writeln("Available skills: ${String.join(available, delimiter: ", ")}")
        }
    }

    /**
     * Execute the install command
     */
    private func executeInstallCommand(args: Array<String>): Unit {
        getStdOut().writeln("Installing skill...")
        
        // Parse install options
        var sourcePath: Option<String> = None
        var gitUrl: Option<String> = None
        var branch: Option<String> = None
        var tag: Option<String> = None
        var commit: Option<String> = None
        var installPath: Option<String> = None
        var listOnly = false
        
        var i = 0
        while (i < args.size) {
            let arg = args[i]
            
            if (arg == "--path" && i + 1 < args.size) {
                sourcePath = Some(args[i + 1])
                i += 2
            } else if (arg == "--root" && i + 1 < args.size) {
                installPath = Some(args[i + 1])
                i += 2
            } else if (arg == "--git" && i + 1 < args.size) {
                gitUrl = Some(args[i + 1])
                i += 2
            } else if (arg == "--branch" && i + 1 < args.size) {
                branch = Some(args[i + 1])
                i += 2
            } else if (arg == "--tag" && i + 1 < args.size) {
                tag = Some(args[i + 1])
                i += 2
            } else if (arg == "--commit" && i + 1 < args.size) {
                commit = Some(args[i + 1])
                i += 2
            } else if (arg == "--list") {
                listOnly = true
                i += 1
            } else {
                getStdOut().writeln("Unknown option: ${arg}")
                i += 1
            }
        }
        
        if (listOnly) {
            getStdOut().writeln("Listing installed skills...")
            let packageManager = _createSkillPackageManager("")
            let skills = packageManager.listInstalledSkills()
            for (skill in skills) {
                getStdOut().writeln("  - ${skill.name} (${skill.version}) at ${skill.path}")
            }
        } else if (sourcePath.isSome()) {
            let path = sourcePath.getOrThrow()
            getStdOut().writeln("Installing skill from path: ${path}")
            
            let packageManager = _createSkillPackageManager(installPath.getOrDefault({=>""}))
            let result = packageManager.installFromPath(path, true)
            
            if (result.success) {
                let installedPath = result.path.getOrDefault({=>"unknown"})
                getStdOut().writeln("✅ Skill installed successfully to: ${installedPath}")
            } else {
                let errorMsg = result.error.getOrDefault({=>"Unknown error"})
                getStdOut().writeln("❌ Failed to install skill: ${errorMsg}")
            }
        } else if (gitUrl.isSome()) {
            let url = gitUrl.getOrThrow()
            getStdOut().writeln("Installing skill from Git: ${url}")
            if (branch.isSome()) {
                getStdOut().writeln("  Branch: ${branch.getOrThrow()}")
            }
            if (tag.isSome()) {
                getStdOut().writeln("  Tag: ${tag.getOrThrow()}")
            }
            if (commit.isSome()) {
                getStdOut().writeln("  Commit: ${commit.getOrThrow()}")
            }
            
            let packageManager = _createSkillPackageManager(installPath.getOrDefault({=>""}))
            let result = packageManager.installFromGit(url, branch, tag, commit, None)
            
            if (result.success) {
                let installedPath = result.path.getOrDefault({=>"unknown"})
                getStdOut().writeln("✅ Skill installed successfully to: ${installedPath}")
            } else {
                let errorMsg = result.error.getOrDefault({=>"Unknown error"})
                getStdOut().writeln("❌ Failed to install skill: ${errorMsg}")
            }
        } else {
            getStdOut().writeln("Error: Must specify either --path or --git for installation")
        }
    }
    
    /**
     * Create a SkillPackageManager with the specified installation path
     * Uses the unified path priority logic from SkillPackageManager
     */
    private func _createSkillPackageManager(installPath: String): SkillPackageManager {
        let dependencyResolver = DependencyResolver()
        let gitManager = GitManager()
        
        return SkillPackageManager(
            installationPath: installPath,
            dependencyResolver: dependencyResolver,
            skillRegistry: _skillRegistry,
            gitManager: gitManager
        )
    }

    /**
     * Execute the uninstall command
     */
    private func executeUninstallCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill uninstall <skill-name>")
            return
        }

        let skillName = args[0]
        getStdOut().writeln("Uninstalling skill: ${skillName}")
        // In a real implementation, this would uninstall of skill
    }

    /**
     * Execute the find command (semantic search)
     */
    private func executeFindCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill find <query>")
            return
        }

        let query = String.join(args, delimiter: " ")
        getStdOut().writeln("Searching for skills matching: ${query}")
        // In a real implementation, this would perform semantic search
    }

    /**
     * Execute the serve command (MCP server)
     */
    private func executeServeCommand(args: Array<String>): Unit {
        getStdOut().writeln("Starting MCP server...")
        var httpStreaming = false
        var port: Int32 = 3000
        
        var i = 0
        while (i < args.size) {
            let arg = args[i]
            
            if (arg == "--http") {
                httpStreaming = true
                i += 1
            } else if (arg == "--port" && i + 1 < args.size) {
                try {
                    port = Int32.parse(args[i + 1])
                    i += 2
                } catch (ex: Exception) {
                    getStdOut().writeln("Invalid port number: ${args[i + 1]}")
                    i += 2
                }
            } else {
                getStdOut().writeln("Unknown option: ${arg}")
                i += 1
            }
        }
        
        getStdOut().writeln("MCP server starting on port ${port}")
        if (httpStreaming) {
            getStdOut().writeln("HTTP streaming mode enabled")
        }
        // In a real implementation, this would start of MCP server
    }

    /**
     * Execute the enhance command (AI-powered example generation)
     */
    private func executeEnhanceCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill enhance <skill-name>")
            return
        }

        let skillName = args[0]
        getStdOut().writeln("Enhancing skill with AI-powered examples: ${skillName}")
        // In a real implementation, this would enhance of skill with AI-generated examples
    }

    /**
     * Execute the setup command (interactive configuration)
     */
    private func executeSetupCommand(args: Array<String>): Unit {
        getStdOut().writeln("Starting interactive setup...")
        // In a real implementation, this would start an interactive configuration wizard
    }

    /**
     * Execute the claude command (Claude Code integration)
     */
    private func executeClaudeCommand(args: Array<String>): Unit {
        getStdOut().writeln("Executing Claude Code integration command...")
        // In a real implementation, this would handle Claude Code integration
    }

    /**
     * Execute the auth command (authentication management)
     */
    private func executeAuthCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill auth <action> [options]")
            getStdOut().writeln("Actions: login, logout, status")
            return
        }

        let action = args[0]
        getStdOut().writeln("Managing authentication: ${action}")
        // In a real implementation, this would handle authentication management
    }

    /**
     * Execute the web command (launch web interface)
     */
    private func executeWebCommand(args: Array<String>): Unit {
        var port: Int32 = 3000
        var openBrowser = true
        
        var i = 0
        while (i < args.size) {
            let arg = args[i]
            
            if (arg == "--port" && i + 1 < args.size) {
                try {
                    port = Int32.parse(args[i + 1])
                    i += 2
                } catch (ex: Exception) {
                    getStdOut().writeln("Invalid port number: ${args[i + 1]}")
                    i += 2
                }
            } else if (arg == "--no-browser") {
                openBrowser = false
                i += 1
            } else {
                getStdOut().writeln("Unknown option: ${arg}")
                i += 1
            }
        }
        
        getStdOut().writeln("Launching web interface on port ${port}")
        if (openBrowser) {
            getStdOut().writeln("Opening browser...")
        }
        // In a real implementation, this would launch of web interface
    }

    /**
     * Execute the search command (advanced semantic search)
     */
    private func executeSearchCommand(args: Array<String>): Unit {
        if (args.size < 1) {
            getStdOut().writeln("Usage: skill search <query> [options]")
            return
        }

        let query = String.join(args, delimiter: " ")
        getStdOut().writeln("Performing advanced semantic search for: ${query}")
        // In a real implementation, this would perform advanced semantic search
    }

    private func executeCrontabCommand(args: Array<String>): Unit {
        let cli = CrontabCLI()
        cli.execute(args)
    }

    private func executeConfigCommand(args: Array<String>): Unit {
        let cli = ConfigCLI()
        cli.execute(args)
    }

    private func executeMcpCallCommand(args: Array<String>): Unit {
        let cli = McpCallCLI()
        cli.execute(args)
    }
}
